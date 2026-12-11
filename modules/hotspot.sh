# =============================================================================
#                             HOTSPOT MODULE
# =============================================================================

# A station disconnected for a hotspot attempt is brought back when the attempt
# fails after the disconnect. The caller passes the failure text by name so the
# reconnect error travels with the original one.
# Usage: hotspot_restore_station <station-uuid> <failure-var>
hotspot_restore_station() {
    local station_uuid="$1"
    local -n out_failure=$2
    local reconnect_output

    [ -n "$station_uuid" ] || return 0
    if ! reconnect_output=$(LC_ALL=C nmcli connection up uuid "$station_uuid" 2>&1); then
        out_failure+=" ($tr_not_available${reconnect_output:+: $reconnect_output})"
    fi
}

# =============================================================================
#                           HOTSPOT MODE HELPERS
# =============================================================================

# Usage: hotspot_security_mode
# WEP and enterprise stay client-only in this program: an access point offers
# WPA2, WPA3, or open.
hotspot_security_mode() {
    local chosen
    local -a labels=(
        "$icon_wifi_secure $tr_hotspot_security_wpa2"
        "$icon_wifi_secure $tr_hotspot_security_wpa3"
        "$icon_wifi_open $tr_hotspot_security_open"
        "$icon_close $tr_cancel"
    )
    local -a values=(wpa-psk sae open cancel)

    chosen=$(printf '%s\n' "${labels[@]}" | display_menu 1 "$tr_hotspot_security_prompt" "$icon_hotspot" -format i -only-match)
    if ! is_valid_index "$chosen" "${#values[@]}"; then
        return 1
    fi
    [ "${values[$chosen]}" != "cancel" ] || return 1
    printf '%s\n' "${values[$chosen]}"
}

# Usage: hotspot_security_label <mode>
# The label is also used in the creation summary, so it stays translated.
hotspot_security_label() {
    case "$1" in
        wpa-psk) printf '%s\n' "$tr_hotspot_security_wpa2" ;;
        sae) printf '%s\n' "$tr_hotspot_security_wpa3" ;;
        open) printf '%s\n' "$tr_hotspot_security_open" ;;
        *) return 1 ;;
    esac
}

# Usage: hotspot_device_supports_band <2ghz|5ghz>
# One property per query: a combined query would shift when a property is absent
# on an older nmcli.
hotspot_device_supports_band() {
    local property
    case "$1" in
        2ghz) property="WIFI-PROPERTIES.2GHZ" ;;
        5ghz) property="WIFI-PROPERTIES.5GHZ" ;;
        *) return 1 ;;
    esac
    [ "$(nmcli -t -g "$property" device show "$interface_to_use" 2>/dev/null)" = "yes" ]
}

# Usage: hotspot_band_choice
# Sets hotspot_band to bg, a, or empty for automatic. Returns 1 when canceled.
# A device that reports neither band keeps automatic without a prompt.
hotspot_band_choice() {
    local supports_2ghz="no" supports_5ghz="no"
    hotspot_band=""

    hotspot_device_supports_band 2ghz && supports_2ghz="yes"
    hotspot_device_supports_band 5ghz && supports_5ghz="yes"

    if [ "$supports_2ghz" = "no" ] && [ "$supports_5ghz" = "no" ]; then
        return 0
    fi

    local -a labels=("$icon_check $tr_hotspot_band_auto")
    local -a values=("")
    if [ "$supports_2ghz" = "yes" ]; then
        labels+=("$icon_wifi_prompt $tr_hotspot_band_2ghz")
        values+=("bg")
    fi
    if [ "$supports_5ghz" = "yes" ]; then
        labels+=("$icon_wifi_prompt $tr_hotspot_band_5ghz")
        values+=("a")
    fi
    labels+=("$icon_close $tr_cancel")
    values+=("cancel")

    local chosen
    chosen=$(printf '%s\n' "${labels[@]}" | display_menu 1 "$tr_hotspot_band_prompt" "$icon_hotspot" -format i -only-match)
    if ! is_valid_index "$chosen" "${#values[@]}"; then
        return 1
    fi
    hotspot_band="${values[$chosen]}"
    [ "$hotspot_band" != "cancel" ] || return 1
    return 0
}

# Usage: hotspot_channel_valid <band> <channel>
# The ranges are the regulatory band edges, not the channels the current domain
# allows; a blocked channel fails at activation and its profile is removed.
hotspot_channel_valid() {
    local band="$1" channel="$2" channel_number

    [[ "$channel" =~ ^[0-9]{1,3}$ ]] || return 1
    channel_number=$((10#$channel))

    case "$band" in
        bg) [ "$channel_number" -ge 1 ] && [ "$channel_number" -le 14 ] ;;
        a) [ "$channel_number" -ge 32 ] && [ "$channel_number" -le 177 ] ;;
        *) return 1 ;;
    esac
}

# Usage: hotspot_profile_add <ssid> <mode> <band> <channel> [connection-id]
# The profile carries no secret; activation supplies the psk through a passwd-file.
# A unique connection-id lets the caller clean up exactly the profile it created.
hotspot_profile_add() {
    local ssid="$1"
    local security="$2"
    local band="$3"
    local channel="$4"
    local connection_id="${5:-$ssid}"
    local -a args=(connection add type wifi ifname "$interface_to_use" con-name "$connection_id" ssid "$ssid" wifi.mode ap)

    [ -n "$band" ] && args+=(wifi.band "$band")
    [ -n "$channel" ] && args+=(wifi.channel "$channel")

    case "$security" in
        wpa-psk) args+=(wifi-sec.key-mgmt wpa-psk) ;;
        # A SAE access point requires protected management frames.
        sae) args+=(wifi-sec.key-mgmt sae wifi-sec.pmf 3) ;;
        open) ;;
        *) return 2 ;;
    esac

    args+=(ipv4.method shared ipv6.method shared connection.autoconnect no)
    nmcli "${args[@]}"
}

# Usage: show_hotspot_clients
# The station table is a snapshot per click; no polling loop is started.
show_hotspot_clients() {
    if ! has_tool iw; then
        show_message "$tr_hotspot_no_iw" "$tr_hotspot_clients"
        return
    fi

    local dump rows
    if ! dump=$(run_with_timeout 5 iw dev "$interface_to_use" station dump 2>&1); then
        show_message "$tr_hotspot_clients_failed" "$tr_hotspot_clients"
        return
    fi

    rows=$(printf '%s\n' "$dump" | awk '
        /^Station / { mac = $2 }
        /signal:/ { signal = $2 }
        /connected time:/ { printf "%s  %s dBm  %s s\n", mac, signal, $3 }
    ')

    if [ -z "$rows" ]; then
        show_message "$tr_hotspot_clients_none" "$tr_hotspot_clients"
        return
    fi

    display_info_message "$rows" "$tr_hotspot_clients" "$icon_devices"
}

menu_manage_hotspot_profile() {
    local uuid="$1"
    local name="$2"

    while true; do

        local is_active="no" active_status
        connection_is_active "$uuid"
        active_status=$?
        if [ "$active_status" -eq 2 ]; then
            show_message "$tr_not_available"
            return
        fi
        [ "$active_status" -eq 0 ] && is_active="yes"
        local toggle_icon
        toggle_icon="$([ "$is_active" = "yes" ] && echo "$icon_on" || echo "$icon_off")"
        local toggle_text
        toggle_text="$([ "$is_active" = "yes" ] && echo "$tr_stop_hotspot" || echo "$tr_enable_hotspot")"

        local secret_kind secret_label=""
        secret_kind=$(connection_secret_kind "$uuid")
        if [ -n "$secret_kind" ]; then
            secret_label=$(connection_secret_label "$secret_kind")
        fi

        local -a options=()
        options+=("$icon_hotspot  $toggle_text  $toggle_icon")
        if [ "$is_active" = "yes" ]; then
            options+=("$icon_devices  $tr_hotspot_clients")
        fi
        # Settings before secrets, then sharing, destructive, Back: the same order
        # the Wi-Fi and WireGuard profile menus use, so row position is learnable.
        options+=("$icon_pen  $tr_rename_connection_message")
        if [ -n "$secret_label" ]; then
            options+=("$icon_password  $secret_label")
        fi
        options+=("$icon_qrcode  $tr_qrcode_message")
        options+=("$icon_trash  $tr_delete_hotspot_profile")
        options+=("$icon_close $tr_back")

        local chosen
        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_manage '$(single_line_text "$name")'" "$icon_hotspot")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$chosen" in
            *"$tr_hotspot_clients"*)
                show_hotspot_clients
                ;;
            *"$toggle_text"*)
                if [ "$is_active" = "yes" ]; then
                    if ! show_warning_dialog "$icon_warning $tr_stop_hotspot" "$tr_hotspot_active $name"; then
                        continue
                    fi
                    show_loading_notification "$tr_hotspot_stopping"
                    if nmcli connection down uuid "$uuid" 2>/dev/null; then
                        connection_is_active "$uuid"
                        active_status=$?
                        kill_loading_notification
                        if [ "$active_status" -eq 2 ]; then
                            show_message "$tr_not_available"
                        elif [ "$active_status" -eq 0 ]; then
                            show_message "$tr_failed_disconnect"
                        fi
                    else
                        kill_loading_notification
                        show_message "$tr_failed_disconnect"
                    fi
                else
                    local active_wifi_uuid station_disconnected="no" failure_text
                    active_wifi_uuid=$(find_active_wifi_uuid "$interface_to_use")
                    active_status=$?
                    if [ "$active_status" -eq 2 ]; then
                        show_message "$tr_not_available"
                        continue
                    fi
                    if [ -n "$active_wifi_uuid" ]; then
                        if ! show_warning_dialog "$icon_wifi_disable $tr_wifi_disconnect_title" "$tr_hotspot_will_disconnect"; then continue; fi
                        nmcli device disconnect "$interface_to_use" &> /dev/null
                        station_disconnected="yes"
                    fi

                    show_loading_notification "$tr_hotspot_starting"
                    if nmcli connection up uuid "$uuid" 2>/dev/null; then
                        connection_is_active "$uuid"
                        active_status=$?
                        kill_loading_notification
                        if [ "$active_status" -eq 0 ]; then
                            send_notification "$tr_hotspot_started" "$tr_hotspot_active $name"
                        else
                            if [ "$active_status" -eq 2 ]; then
                                failure_text="$tr_not_available"
                            else
                                failure_text="$tr_failed_start_hotspot"
                            fi
                            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_wifi_uuid" failure_text
                            show_message "$failure_text"
                        fi
                    else
                        kill_loading_notification
                        failure_text="$tr_failed_start_hotspot"
                        [ "$station_disconnected" = no ] || hotspot_restore_station "$active_wifi_uuid" failure_text
                        show_message "$failure_text"
                    fi
                fi
                ;;
            "$icon_password  $secret_label")
                edit_connection_secret "$uuid" "$name" "hotspot"
                name=$(nmcli -e no -g connection.id connection show "$uuid")
                ;;
            *"$tr_rename_connection_message"*)
                 if rename_connection "$uuid"; then
                    name=$(nmcli -e no -g connection.id connection show "$uuid")
                 fi
                ;;
            *"$tr_qrcode_message"*)
                local ssid key_mgmt hidden pass="" wep_key="" read_status=0 wep_status wep_index
                ssid=$(nmcli -e no -g 802-11-wireless.ssid connection show "$uuid") || {
                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                    continue
                }
                key_mgmt=$(nmcli -e no -g 802-11-wireless-security.key-mgmt connection show "$uuid") || {
                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                    continue
                }
                hidden=$(nmcli -e no -g 802-11-wireless.hidden connection show "$uuid") || {
                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                    continue
                }
                [ -n "$ssid" ] || {
                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                    continue
                }
                case "$key_mgmt" in
                    ""|owe) ;;
                    none)
                        wifi_profile_has_wep_key "$uuid"
                        wep_status=$?
                        if [ "$wep_status" -eq 2 ]; then
                            show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                            continue
                        fi
                        if [ "$wep_status" -eq 0 ]; then
                            wep_index=$(wep_key_index "$uuid") || {
                                show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                                continue
                            }
                            wep_key=$(nmcli_read_stored_secret "$uuid" \
                                "802-11-wireless-security.wep-key$wep_index" "802-11-wireless-security.wep-key-flags")
                            read_status=$?
                            if [ "$read_status" -ne 0 ] || [ -z "$wep_key" ]; then
                                if [ "$read_status" -eq 2 ]; then
                                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                                elif [ "$read_status" -eq 3 ]; then
                                    show_secret_message "$tr_secret_held_elsewhere"
                                else
                                    show_message "$tr_qrcode_no_password" "$tr_qrcode_message"
                                fi
                                continue
                            fi
                        fi
                        ;;
                    *)
                        case "$key_mgmt" in
                            wpa-psk|sae)
                                pass=$(nmcli_read_stored_secret "$uuid" \
                                    "802-11-wireless-security.psk" "802-11-wireless-security.psk-flags")
                                read_status=$?
                                ;;
                        esac
                        ;;
                esac
                if [ "$read_status" -eq 2 ]; then
                    show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$name"
                    continue
                fi
                if [ "$read_status" -eq 3 ]; then
                    show_secret_message "$tr_secret_held_elsewhere"
                    continue
                fi
                show_qrcode "$ssid" "$key_mgmt" "$pass" "$hidden" "$wep_key"
                ;;
            *"$tr_delete_hotspot_profile"*)
                local forget_output forget_status
                forget_output=$(forget_connection "$name" "$uuid")
                forget_status=$?
                if [ "$forget_status" -eq 0 ]; then
                    show_message "$tr_hotspot_profile_deleted"
                    return
                fi
                [ "$forget_status" -ne 2 ] || show_error_dialog "$forget_output"
                ;;
        esac
    done
}

menu_saved_hotspots() {
    while true; do
        local -a all_uuids=() all_types=() all_states=() all_names=()
        local -a hotspot_uuids=() hotspot_names=() options=()
        local i mode mode_status

        nmcli_connection_rows all_uuids all_types all_states all_names || {
            show_message "$tr_not_available"
            return
        }

        for i in "${!all_uuids[@]}"; do
            [ "${all_types[$i]}" = "802-11-wireless" ] || continue
            wifi_profile_mode "${all_uuids[$i]}" mode
            mode_status=$?
            if [ "$mode_status" -eq 2 ]; then
                show_message "$tr_not_available"
                return
            fi
            [ "$mode_status" -eq 3 ] && continue
            [ "$mode" = "ap" ] || continue
            hotspot_uuids+=("${all_uuids[$i]}")
            hotspot_names+=("${all_names[$i]}")
        done

        if [ "${#hotspot_uuids[@]}" -eq 0 ]; then
            display_info_message "$tr_no_saved_hotspots" "$tr_saved_hotspots_title"
            return
        fi

        for i in "${!hotspot_names[@]}"; do
            options+=("$icon_hotspot  $(single_line_text "${hotspot_names[$i]}")")
        done
        options+=("$icon_close $tr_back")

        local chosen_index
        chosen_index=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_saved_hotspots_title" "$icon_hotspot" -format i -only-match)

        if ! is_valid_index "$chosen_index" "${#options[@]}" || [ "$chosen_index" -ge "${#hotspot_uuids[@]}" ]; then
            return
        fi

        menu_manage_hotspot_profile "${hotspot_uuids[$chosen_index]}" "${hotspot_names[$chosen_index]}"
    done
}

menu_hotspot() {
    if [ "${interfaces_query_failed:-no}" = yes ]; then
        show_message "$tr_not_available"
        return
    fi
    if [ -z "${wifi_interfaces[0]:-}" ]; then
        show_error_message "$tr_no_wifi_interface"
        return
    fi

    while true; do
        local active_hotspot_uuid active_query_status
        active_hotspot_uuid=$(find_active_wifi_uuid "$interface_to_use")
        active_query_status=$?
        if [ "$active_query_status" -eq 2 ]; then
            show_message "$tr_not_available"
            return
        fi

        local is_ap_active="no"
        local active_ssid=""
        if [ -n "$active_hotspot_uuid" ]; then
            local active_mode
            nmcli_wifi_profile_fields "$active_hotspot_uuid" active_ssid active_mode || {
                show_message "$tr_not_available"
                return
            }
            if [ "$active_mode" = "ap" ]; then
                is_ap_active="yes"
            else
                active_ssid=""
            fi
        fi

        local -a options=()
        local status_line="" status_prefix="" status_suffix="" name_budget=0

        if [ "$is_ap_active" = "yes" ]; then
            status_prefix="$tr_status_message $tr_hotspot_broadcasting '"
            status_suffix="' (${interface_to_use})"
            name_budget=$((status_message_columns - ${#status_prefix} - ${#status_suffix}))
            [ "$name_budget" -ge 1 ] || name_budget=1
            status_line="$status_prefix$(shorten_text "$active_ssid" "$name_budget")$status_suffix"
        else
            status_line="$tr_status_message $tr_status_disabled (${interface_to_use})"
        fi

        options+=("$icon_hotspot  $tr_create_hotspot")
        options+=("$icon_bookmark_saved  $tr_manage_saved_hotspots")
        options+=("$icon_close $tr_back")

        local chosen
        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_hotspot_menu_prompt" "$icon_hotspot" --mesg "$status_line")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$chosen" in
            *"$tr_create_hotspot"*)
                create_hotspot
                ;;
            *"$tr_manage_saved_hotspots"*)
                menu_saved_hotspots
                ;;
        esac
    done
}

# Usage: show_hotspot_password_dialog <qr-file> <ssid> <secret>
show_hotspot_password_dialog() {
    local qr_file="$1"
    local ssid="$2"
    local secret="$3"
    local password_row="$icon_password  $tr_password_label $secret"
    local done_row="$icon_close $tr_done"
    local message
    local -a rows=(
        "$password_row"
        "$done_row"
    )
    local done_index choice status dialog_row
    done_index=$((${#rows[@]} - 1))

    printf -v message '%s  %s: %s' "$icon_hotspot" "$tr_hotspot_status_label" "$ssid"

    while true; do
        choice=$(
            {
                for dialog_row in "${rows[@]}"; do
                    printf '%s\0icon\x1f%s\n' "$dialog_row" "$qr_file"
                done
            } | rofi_hotspot_dialog "$tr_show_password_message" "$done_index" "@info-message" "$message"
        )
        status=$?
        [ "$status" -eq 0 ] || return 0
        case "$choice" in
            "$done_row"|"") return 0 ;;
        esac
    done
}

# Usage: show_hotspot_password_flow <qr-file> <uuid> <ssid>
show_hotspot_password_flow() {
    local qr_file="$1"
    local uuid="$2"
    local ssid="$3"
    local secret status

    secret=$(nmcli_read_stored_secret "$uuid" \
        "802-11-wireless-security.psk" "802-11-wireless-security.psk-flags")
    status=$?

    case "$status" in
        0)
            if [ -z "$secret" ]; then
                show_message "$tr_qrcode_no_password" "$tr_show_password_message"
                return 1
            fi
            ;;
        3)
            show_secret_message "$tr_secret_held_elsewhere"
            return 1
            ;;
        2)
            show_secret_unavailable "$(nmcli_secret_permission "$uuid")" "$ssid"
            return 1
            ;;
        *)
            show_message "$tr_qrcode_no_password" "$tr_show_password_message"
            return 1
            ;;
    esac

    show_hotspot_password_dialog "$qr_file" "$ssid" "$secret"
    secret=""
    return 0
}

# Usage: show_hotspot_success <qr-file> <ssid> <key-mgmt> <security-label> <band-label> <channel-label> <uuid>
show_hotspot_success() {
    local qr_file="$1"
    local ssid="$2"
    local key_mgmt="$3"
    local security_label="$4"
    local band_label="$5"
    local channel_label="$6"
    local uuid="$7"
    local show_row="" done_row="$icon_close $tr_done"
    local message
    local -a rows=()
    local done_index choice status dialog_row

    if [ "$key_mgmt" = "wpa-psk" ] || [ "$key_mgmt" = "sae" ]; then
        show_row="$icon_password  $tr_show_password_message"
        rows+=("$show_row")
    fi
    rows+=("$done_row")
    done_index=$((${#rows[@]} - 1))

    printf -v message '%s  %s\n%s: %s\n%s %s\n%s %s\n%s %s' \
        "$icon_check" "$tr_hotspot_success" \
        "$tr_ssid" "$ssid" \
        "$tr_hotspot_security_label" "$security_label" \
        "$tr_hotspot_band_label" "$band_label" \
        "$tr_hotspot_channel_label" "$channel_label"

    while true; do
        choice=$(
            {
                for dialog_row in "${rows[@]}"; do
                    printf '%s\0icon\x1f%s\n' "$dialog_row" "$qr_file"
                done
            } | rofi_hotspot_dialog "$tr_hotspot_created" "$done_index" "@success-message" "$message"
        )
        status=$?
        [ "$status" -eq 0 ] || return 0
        case "$choice" in
            "$done_row"|"") return 0 ;;
            "$show_row")
                [ -n "$show_row" ] || continue
                show_hotspot_password_flow "$qr_file" "$uuid" "$ssid" || true
                ;;
        esac
    done
}

create_hotspot() {

    if ! has_tool dnsmasq; then
        show_message "$icon_error $tr_hotspot_no_dnsmasq" "$tr_hotspot_message"
        return
    fi

    # The prompts and their checks come before the disconnect, so canceling or typing an
    # invalid value leaves the current connection up.
    local ssid
    ssid=$(ask_valid_ssid "$tr_hotspot_ssid_prompt" "$tr_hotspot_message") || return

    local security
    if ! security=$(hotspot_security_mode); then
        return
    fi

    if [ "$security" = "open" ]; then
        if ! show_warning_dialog "$icon_wifi_open $tr_hotspot_open_warning_title" "$tr_hotspot_open_warning_msg"; then
            return
        fi
    fi

    local password=""
    if [ "$security" != "open" ]; then
        while true; do
            password=$(echo "" | display_menu 3 "$tr_hotspot_password_prompt" "")
            if [ -z "$password" ]; then
                return
            fi
            if [ "$security" = "sae" ]; then
                if is_valid_sae_password "$password"; then
                    break
                fi
                show_message "$tr_secret_invalid_character" "$tr_hotspot_message"
            else
                if is_valid_wpa_psk "$password"; then
                    break
                fi
                show_message "$tr_hotspot_password_length" "$tr_hotspot_message"
            fi
        done
    fi

    local hotspot_band
    if ! hotspot_band_choice; then
        return
    fi

    local channel="" channel_attempts=0
    if [ -n "$hotspot_band" ]; then
        while true; do
            channel=$(echo "" | display_menu 5 "$tr_hotspot_channel_prompt" "")
            channel=$(trim_text "$channel")
            if [ -z "$channel" ]; then
                # Empty on the first ask means automatic. Empty after a rejected
                # value cancels, because the user has already declined the retry.
                [ "$channel_attempts" -eq 0 ] && break
                return
            fi
            if hotspot_channel_valid "$hotspot_band" "$channel"; then
                channel=$((10#$channel))
                break
            fi
            # An invalid optional field must not discard the SSID, security, and
            # password already entered. Ask for the channel again instead.
            channel_attempts=$((channel_attempts + 1))
            show_message "$tr_hotspot_channel_invalid" "$tr_hotspot_message"
        done
    fi

    local active_connection active_status existing_hotspot_uuid lookup_status station_disconnected="no"
    active_connection=$(find_active_wifi_uuid "$interface_to_use")
    active_status=$?
    if [ "$active_status" -eq 2 ]; then
        show_message "$tr_not_available"
        return
    fi

    # Resolve the saved profile before touching the station. A lookup failure must
    # leave the current connection in place instead of stranding the user offline.
    existing_hotspot_uuid=$(find_hotspot_profile_uuid "$ssid")
    lookup_status=$?
    if [ "$lookup_status" -eq 2 ]; then
        show_message "$tr_wifi_profile_ambiguous"
        return
    elif [ "$lookup_status" -eq 3 ] || [ "$lookup_status" -eq 4 ]; then
        show_message "$tr_not_available"
        return
    fi

    if [ -n "$active_connection" ]; then
        if ! show_warning_dialog "$icon_wifi_disable $tr_wifi_disconnect_title" "$tr_hotspot_disconnect_msg"; then
            return
        fi

        show_loading_notification "$tr_disconnecting_wifi"
        nmcli device disconnect "$interface_to_use" &> /dev/null
        station_disconnected="yes"
        kill_loading_notification
    fi

    show_loading_notification "$tr_hotspot_creating"
    local cleanup_output

    # Build and activate the replacement before touching the saved profile. A unique
    # temporary ID identifies exactly the profile this call created, so cleanup never
    # guesses from an SSID or deletes an unrelated saved profile.
    local add_output hotspot_uuid temporary_id rename_output failure_output
    temporary_id=$(temporary_connection_id "$ssid")
    if add_output=$(hotspot_profile_add "$ssid" "$security" "$hotspot_band" "$channel" "$temporary_id" 2>&1); then
        if ! hotspot_uuid=$(connection_uuid_by_id "$temporary_id") || [ -z "$hotspot_uuid" ]; then
            failure_output="$tr_hotspot_error"
            if ! cleanup_output=$(nmcli connection delete id "$temporary_id" 2>&1); then
                failure_output+=" ($cleanup_output)"
            fi
            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
            kill_loading_notification
            show_error_dialog "$failure_output"
            return
        fi
        if ! rename_output=$(nmcli connection modify uuid "$hotspot_uuid" connection.id "$ssid" 2>&1); then
            failure_output="$tr_hotspot_error${rename_output:+ ($rename_output)}"
            if ! cleanup_output=$(nmcli connection delete uuid "$hotspot_uuid" 2>&1); then
                failure_output+=" ($cleanup_output)"
            fi
            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
            kill_loading_notification
            show_error_dialog "$failure_output"
            return
        fi

        local created_mode created_mode_status
        wifi_profile_mode "$hotspot_uuid" created_mode
        created_mode_status=$?
        if [ "$created_mode_status" -eq 2 ]; then
            failure_output="$tr_hotspot_error ($tr_not_available)"
            if ! cleanup_output=$(nmcli connection delete uuid "$hotspot_uuid" 2>&1); then
                failure_output+=" ($cleanup_output)"
            fi
            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
            kill_loading_notification
            show_error_dialog "$failure_output"
            return
        fi
        if [ "$created_mode_status" -ne 0 ] || [ "$created_mode" != "ap" ]; then
            failure_output="$tr_hotspot_error ($tr_hotspot_not_access_point)"
            if ! cleanup_output=$(nmcli connection delete uuid "$hotspot_uuid" 2>&1); then
                failure_output+=" ($cleanup_output)"
            fi
            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
            kill_loading_notification
            show_error_dialog "$failure_output"
            return
        fi

        # wifi_profile_activate reads this for the modes that carry a secret.
        wifi_secret_value="$password"

        local activation_output activation_status
        if activation_output=$(wifi_profile_activate "$hotspot_uuid" "$security" "no" 2>&1); then
            connection_is_active "$hotspot_uuid"
            activation_status=$?
            if [ "$activation_status" -ne 0 ]; then
                failure_output="$tr_hotspot_not_running"
                if [ "$activation_status" -eq 1 ]; then
                    if ! cleanup_output=$(nmcli connection delete uuid "$hotspot_uuid" 2>&1); then
                        failure_output+=" ($cleanup_output)"
                    fi
                fi
                [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
                kill_loading_notification
                show_error_dialog "$failure_output"
                return
            fi

            # The replacement is usable, so the old profile can now be removed. If that
            # deletion fails, keeping a stale profile is safer than reporting the active
            # hotspot as a failed creation.
            local old_profile_error=""
            if [ -n "$existing_hotspot_uuid" ]; then
                if old_profile_error=$(nmcli connection delete uuid "$existing_hotspot_uuid" 2>&1); then
                    old_profile_error=""
                fi
            fi

            local security_label band_label channel_label
            security_label=$(hotspot_security_label "$security")
            case "$hotspot_band" in
                bg) band_label="$tr_hotspot_band_2ghz" ;;
                a) band_label="$tr_hotspot_band_5ghz" ;;
                *) band_label="$tr_hotspot_band_auto" ;;
            esac
            channel_label="${channel:-$tr_hotspot_channel_auto}"

            kill_loading_notification
            local qr_file qr_status
            show_loading_notification "$tr_qrcode_generating"
            QR_FILE=""
            wifi_qr_encode "$ssid" "$security" "$password" "no" ""
            qr_status=$?
            qr_file="$QR_FILE"
            kill_loading_notification

            if [ "$qr_status" -eq 0 ] && [ -n "$qr_file" ] && prepare_hotspot_dialog_theme "@success-message"; then
                show_hotspot_success "$qr_file" "$ssid" "$security" \
                    "$security_label" "$band_label" "$channel_label" "$hotspot_uuid"
                rm -f -- "$qr_file" "$HOTSPOT_DIALOG_THEME_FILE"
            else
                [ -z "$qr_file" ] || rm -f -- "$qr_file"
                show_success_dialog \
                    "$tr_hotspot_success\n$tr_ssid: $ssid\n$tr_hotspot_security_label $security_label\n$tr_hotspot_band_label $band_label\n$tr_hotspot_channel_label $channel_label"
            fi

            wifi_secret_value=""
            send_notification "$tr_hotspot_created" "$tr_hotspot_success"$'\n'"$tr_ssid: $ssid" "normal" "no"
            if [ -n "$old_profile_error" ]; then
                show_message "$old_profile_error" "$tr_hotspot_message"
            fi
        else
            failure_output="$tr_hotspot_error${activation_output:+ ($activation_output)}"
            if ! cleanup_output=$(nmcli connection delete uuid "$hotspot_uuid" 2>&1); then
                failure_output+=" ($cleanup_output)"
            fi
            [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
            kill_loading_notification
            show_error_dialog "$failure_output"
        fi
    else
        failure_output="$tr_hotspot_error${add_output:+ ($add_output)}"
        [ "$station_disconnected" = no ] || hotspot_restore_station "$active_connection" failure_output
        kill_loading_notification
        show_error_dialog "$failure_output"
    fi
}

