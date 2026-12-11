# =============================================================================
#                              WI-FI MODULE
# =============================================================================

# Filled by perform_wifi_scan; the rofi answer indexes these arrays, so a row is
# never looked up by the text it was rendered as.
scan_labels=()
scan_ssids=()
scan_securities=()
scan_active=()

# Both Wi-Fi menus bind the same keys, so one list keeps the labels and the status
# mapping in display_menu_key from drifting apart. None of the six chords is a rofi
# default; Ctrl+D and Ctrl+E stay free for rofi's own text editing.
wifi_menu_key_args=(
    -kb-custom-1 "Ctrl+q"
    -kb-custom-2 "Ctrl+r"
    -kb-custom-3 "Ctrl+s"
    -kb-custom-4 "Ctrl+x"
    -kb-custom-5 "Ctrl+o"
    -kb-custom-6 "F5"
)

# =============================================================================
#                         SECURITY MODE HELPERS
# =============================================================================

# Usage: wifi_security_mode <scan-security>
# Prints open, wep, wpa-psk, transition, sae, owe, enterprise, or unknown.
# The scan field is the only mode source before a profile exists. 802.1X is checked
# before WPA3, and a network advertising both WPA2 and WPA3 is left as a choice
# instead of being silently downgraded.
wifi_security_mode() {
    local security="${1:-}"
    security="${security^^}"

    case "$security" in
        *802.1X*|*ENTERPRISE*) printf 'enterprise' ;;
        *WPA3*WPA2*|*WPA2*WPA3*) printf 'transition' ;;
        *WPA3*|*SAE*) printf 'sae' ;;
        *WPA2*|*WPA*) printf 'wpa-psk' ;;
        *OWE*) printf 'owe' ;;
        *WEP*) printf 'wep' ;;
        ""|--|NONE) printf 'open' ;;
        *) printf 'unknown' ;;
    esac
}

# Usage: wifi_security_is_encrypted <scan-security>
# WEP is encrypted but broken, so it keeps the open icon instead of looking safe.
wifi_security_is_encrypted() {
    local security="${1:-}"
    security="${security^^}"

    case "$security" in
        *WPA*|*SAE*|*OWE*|*802.1X*|*ENTERPRISE*) return 0 ;;
        *) return 1 ;;
    esac
}

# Usage: wifi_mode_has_secret <mode>
wifi_mode_has_secret() {
    case "$1" in
        wpa-psk|sae|wep|enterprise) return 0 ;;
        *) return 1 ;;
    esac
}

# Usage: wifi_secret_property <mode>
# Prints the one profile property that the passwd-file supplies.
wifi_secret_property() {
    case "$1" in
        wpa-psk|sae) printf '802-11-wireless-security.psk' ;;
        wep) printf '802-11-wireless-security.wep-key0' ;;
        enterprise) printf '802-1x.password' ;;
        *) return 1 ;;
    esac
}

# Usage: wifi_mode_secret_label <mode>
# The row for a secret that is still held in memory, because no stored profile
# survived the attempt that failed.
wifi_mode_secret_label() {
    case "$1" in
        wep) printf '%s\n' "$tr_edit_wep_key_message" ;;
        *) printf '%s\n' "$tr_edit_password_message" ;;
    esac
}

# Usage: wifi_wep_key_kind <key>
wifi_wep_key_kind() {
    local key="$1"

    case "${#key}" in
        5|13) printf 'key' ;;
        10|26)
            if [[ "$key" =~ ^[0-9A-Fa-f]+$ ]]; then
                printf 'key'
            else
                printf 'passphrase'
            fi
            ;;
        *) printf 'passphrase' ;;
    esac
}

# Usage: wifi_transition_mode
# Prints wpa-psk or sae. Compatibility is the default row because it serves both
# WPA2 and WPA3 clients; SAE is available when the user wants WPA3 only.
wifi_transition_mode() {
    local chosen
    local -a labels=(
        "$icon_check $tr_wifi_transition_compat"
        "$icon_wifi_secure $tr_wifi_transition_sae"
        "$icon_close $tr_cancel"
    )

    chosen=$(printf '%s\n' "${labels[@]}" | display_menu 1 "$tr_wifi_transition_prompt" "$icon_wifi_secure" -format i -only-match)

    case "$chosen" in
        0) printf 'wpa-psk' ;;
        1) printf 'sae' ;;
        *) return 1 ;;
    esac
}

# Usage: wifi_profile_add <ssid> <mode> <hidden> [connection-id]
# Prints the nmcli output. The profile is created without a secret; activation
# supplies it through a passwd-file. A unique connection-id lets the caller clean
# up exactly the profile it created. No ifname is set: a station profile stays
# portable between adapters, and NetworkManager picks a compatible device.
wifi_profile_add() {
    local ssid="$1"
    local mode="$2"
    local hidden="$3"
    local connection_id="${4:-$ssid}"
    local -a args=(connection add type wifi con-name "$connection_id" ssid "$ssid")

    case "$mode" in
        open) ;;
        owe) args+=(wifi-sec.key-mgmt owe) ;;
        wpa-psk|sae) args+=(wifi-sec.key-mgmt "$mode") ;;
        wep)
            args+=(wifi-sec.key-mgmt none)
            args+=(wifi-sec.wep-key-type "$wifi_wep_key_type")
            ;;
        enterprise)
            args+=(wifi-sec.key-mgmt wpa-eap)
            args+=(802-1x.eap "$wifi_eap_method")
            args+=(802-1x.identity "$wifi_identity")
            if [ -n "$wifi_anonymous_identity" ]; then
                args+=(802-1x.anonymous-identity "$wifi_anonymous_identity")
            fi
            args+=(802-1x.phase2-auth "$wifi_phase2_auth")
            if [ -n "$wifi_ca_cert" ]; then
                args+=(802-1x.ca-cert "$wifi_ca_cert")
            else
                args+=(802-1x.system-ca-certs yes)
            fi
            ;;
        *) return 2 ;;
    esac

    if [ "$hidden" = "yes" ]; then
        args+=(802-11-wireless.hidden yes)
    fi

    nmcli "${args[@]}"
}

# Usage: wifi_profile_activate <uuid> <mode> <hidden>
# Open and OWE activate directly. The other modes supply one secret through a
# 0600 passwd-file, so no password reaches the process arguments.
wifi_profile_activate() {
    local connection_uuid="$1"
    local mode="$2"
    local hidden="$3"
    local wait_seconds=""

    if [ "$hidden" = "yes" ] || ! wifi_mode_has_secret "$mode"; then
        wait_seconds=15
    fi

    if wifi_mode_has_secret "$mode"; then
        local secret_property
        secret_property=$(wifi_secret_property "$mode") || return 2
        nmcli_activate_with_secret "$connection_uuid" "$secret_property" "$wifi_secret_value" "$wait_seconds"
    else
        local -a wait_args=()
        if [ -n "$wait_seconds" ]; then
            wait_args=(--wait "$wait_seconds")
        fi
        nmcli "${wait_args[@]}" connection up uuid "$connection_uuid"
    fi
}

# Usage: prompt_wifi_secret <mode>
# Re-prompts only the secret after a failed activation. The created profile was
# deleted, so the value is held in memory and the next attempt rebuilds it.
prompt_wifi_secret() {
    local mode="$1"

    case "$mode" in
        wpa-psk)
            while true; do
                wifi_secret_value=$(ask_password) || return 1
                [ -n "$wifi_secret_value" ] || return 1
                if is_valid_wpa_psk "$wifi_secret_value"; then
                    return 0
                fi
                show_message "$tr_hotspot_password_length"
            done
            ;;
        sae|enterprise)
            wifi_secret_value=$(ask_password) || return 1
            [ -n "$wifi_secret_value" ] || return 1
            ;;
        wep)
            wifi_secret_value=$(echo "" | display_menu 3 "$tr_wifi_wep_key_prompt" "") || return 1
            [ -n "$wifi_secret_value" ] || return 1
            wifi_wep_key_type=$(wifi_wep_key_kind "$wifi_secret_value")
            ;;
        *) return 1 ;;
    esac
}

# Usage: prompt_wifi_credentials <mode>
# Sets the secret and the enterprise fields. Returns 1 when the user cancels.
prompt_wifi_credentials() {
    local mode="$1"
    local chosen

    wifi_secret_value=""

    case "$mode" in
        open|owe)
            return 0
            ;;
        wpa-psk)
            while true; do
                wifi_secret_value=$(ask_password) || return 1
                if [ -z "$wifi_secret_value" ]; then
                    show_message "$tr_cancelled_no_password"
                    return 1
                fi
                if is_valid_wpa_psk "$wifi_secret_value"; then
                    break
                fi
                show_message "$tr_hotspot_password_length"
            done
            ;;
        sae)
            wifi_secret_value=$(ask_password) || return 1
            if [ -z "$wifi_secret_value" ]; then
                show_message "$tr_cancelled_no_password"
                return 1
            fi
            ;;
        wep)
            if ! show_warning_dialog "$icon_warning $tr_wifi_wep_title" "$tr_wifi_wep_warning" >/dev/null; then
                return 1
            fi
            wifi_secret_value=$(echo "" | display_menu 3 "$tr_wifi_wep_key_prompt" "") || return 1
            if [ -z "$wifi_secret_value" ]; then
                show_message "$tr_cancelled_no_password"
                return 1
            fi
            wifi_wep_key_type=$(wifi_wep_key_kind "$wifi_secret_value")
            ;;
        enterprise)
            local -a eap_labels=(
                "$icon_wifi_secure $tr_wifi_eap_peap"
                "$icon_wifi_secure $tr_wifi_eap_ttls_pap"
                "$icon_wifi_secure $tr_wifi_eap_ttls_mschapv2"
                "$icon_close $tr_cancel"
            )
            chosen=$(printf '%s\n' "${eap_labels[@]}" | display_menu 1 "$tr_wifi_enterprise_prompt" "$icon_wifi_secure" -format i -only-match)
            case "$chosen" in
                0) wifi_eap_method="peap"; wifi_phase2_auth="mschapv2" ;;
                1) wifi_eap_method="ttls"; wifi_phase2_auth="pap" ;;
                2) wifi_eap_method="ttls"; wifi_phase2_auth="mschapv2" ;;
                *) return 1 ;;
            esac

            wifi_identity=$(echo "" | display_menu 5 "$tr_wifi_identity_prompt" "")
            if [ -z "$wifi_identity" ]; then
                show_message "$tr_wifi_identity_required"
                return 1
            fi

            wifi_anonymous_identity=$(echo "" | display_menu 5 "$tr_wifi_anonymous_identity_prompt" "")

            wifi_ca_cert=$(echo "" | display_menu 5 "$tr_wifi_ca_cert_prompt" "")
            if [ -n "$wifi_ca_cert" ]; then
                wifi_ca_cert="${wifi_ca_cert/#\~/$HOME}"
                if [ ! -f "$wifi_ca_cert" ]; then
                    show_message "$tr_wifi_ca_cert_missing $wifi_ca_cert"
                    return 1
                fi
            fi

            wifi_secret_value=$(ask_password) || return 1
            if [ -z "$wifi_secret_value" ]; then
                show_message "$tr_cancelled_no_password"
                return 1
            fi
            ;;
        *)
            return 1
            ;;
    esac
}

# The active Wi-Fi profile, optionally limited to one device. The type and device
# columns are compared exactly, so a name or UUID that contains the pattern cannot
# be mistaken for the active connection.
# Usage: find_active_wifi_uuid [device]
find_active_wifi_uuid() {
    local wanted_device="${1:-}" row rows query_status
    local -a fields

    rows=$(nmcli --colors no --escape yes --terse --fields UUID,TYPE,DEVICE connection show --active)
    query_status=$?
    [ "$query_status" -eq 0 ] || return 2
    [ -n "$rows" ] || return 1

    while IFS= read -r row; do
        read_terse_fields "$row" 3 fields || return 2
        [ "${fields[1]}" = "802-11-wireless" ] || continue
        if [ -n "$wanted_device" ] && [ "${fields[2]}" != "$wanted_device" ]; then
            continue
        fi
        printf '%s\n' "${fields[0]}"
        return 0
    done <<< "$rows"

    return 1
}

# Usage: wifi_active_ssid
# Prints the SSID of the active Wi-Fi profile, or its connection name when the profile
# stores none, and returns 1 when nothing is active. Both Wi-Fi menus name the same
# network for the details key, so the lookup lives here instead of in each menu.
wifi_active_ssid() {
    local active_uuid active_ssid active_mode

    active_uuid=$(find_active_wifi_uuid "$interface_to_use") || return "$?"
    nmcli_wifi_profile_fields "$active_uuid" active_ssid active_mode || return 2
    [ -n "$active_ssid" ] || active_ssid=$(nmcli -e no -g connection.id connection show "$active_uuid") || return 2
    [ -n "$active_ssid" ] || return 1
    printf '%s\n' "$active_ssid"
}

perform_wifi_scan() {
    show_loading_notification "$tr_scanning_networks"

    scan_labels=()
    scan_ssids=()
    scan_securities=()
    scan_active=()

    local row signal_icon status_icon ssid signal security bssid
    local current_active previous_active row_count
    local -a fields bssid_order=()
    local active_label="" active_ssid="" active_security=""
    local expected_active_ssid=""
    local scan_file="$TEMP_DIR/wifi-scan" ssid_file="$TEMP_DIR/wifi-ssid"
    local malformed=no expected_active_status
    local -A seen_count=() row_inuse=() row_signal=() row_security=()
    expected_active_ssid=$(wifi_active_ssid 2>/dev/null)
    expected_active_status=$?
    if [ "$expected_active_status" -eq 2 ]; then
        kill_loading_notification
        show_message "$tr_not_available"
        return 1
    fi
    [ "$expected_active_status" -eq 0 ] || expected_active_ssid=""

    # SSID is the only free-text field, and --escape yes does not escape a newline,
    # so it is read one BSSID at a time. The scan is scoped to the selected
    # interface, so one BSSID is one AP and the list matches the active lookup.
    if ! nmcli --colors no --escape yes --terse --fields IN-USE,SIGNAL,SECURITY,BSSID device wifi list --rescan yes ifname "$interface_to_use" > "$scan_file"; then
        kill_loading_notification
        show_message "$tr_wifi_scan_failed" "$tr_wifi"
        return 1
    fi

    while IFS= read -r row; do
        [ -n "$row" ] || continue
        if ! read_terse_fields "$row" 4 fields; then
            malformed=yes
            break
        fi
        bssid="${fields[3]}"
        if [[ ! "$bssid" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
            malformed=yes
            break
        fi

        current_active=no
        [ "${fields[0]}" = "*" ] && current_active=yes
        row_count="${seen_count[$bssid]:-0}"
        if [ "$row_count" -gt 0 ]; then
            [ "$row_count" -eq 1 ] || malformed=yes
            previous_active="${row_inuse[$bssid]}"
            [ "${row_security[$bssid]}" = "${fields[2]}" ] || malformed=yes
            [ "$previous_active" != "$current_active" ] || malformed=yes
            [ "$malformed" = no ] || break
            if [ "$previous_active" = no ] && [ "$current_active" = yes ]; then
                row_inuse["$bssid"]="$current_active"
                row_signal["$bssid"]="${fields[1]:-0}"
                row_security["$bssid"]="${fields[2]}"
            fi
            seen_count["$bssid"]=$((row_count + 1))
            continue
        fi

        bssid_order+=("$bssid")
        seen_count["$bssid"]=1
        row_inuse["$bssid"]="$current_active"
        row_signal["$bssid"]="${fields[1]:-0}"
        row_security["$bssid"]="${fields[2]}"
    done < "$scan_file"

    if [ "$malformed" = yes ]; then
        scan_labels=()
        scan_ssids=()
        scan_securities=()
        scan_active=()
        kill_loading_notification
        show_message "$tr_wifi_scan_invalid" "$tr_wifi"
        return 1
    fi

    for bssid in "${bssid_order[@]}"; do
        if ! nmcli -e no -g SSID device wifi list --rescan no ifname "$interface_to_use" bssid "$bssid" > "$ssid_file"; then
            scan_labels=()
            scan_ssids=()
            scan_securities=()
            scan_active=()
            kill_loading_notification
            show_message "$tr_wifi_scan_failed" "$tr_wifi"
            return 1
        fi
        # Read the value without command substitution, then drop exactly the
        # newline nmcli adds. The interface scope gives one row per BSSID; a
        # multi-line result means the SSID itself contains a line break, and
        # is_valid_ssid rejects it below. A trailing newline stays in the value
        # for the same reason instead of being trimmed into a different name.
        ssid=""
        IFS= read -r -d '' ssid < "$ssid_file" || true
        ssid="${ssid%$'\n'}"
        # A hidden AP has no SSID, and a line-oriented menu cannot show a name
        # with a newline; skip that AP instead of rejecting every other network.
        is_valid_ssid "$ssid" || continue

        signal="${row_signal[$bssid]}"
        security="${row_security[$bssid]}"

        if [ "${row_inuse[$bssid]}" = yes ] && [ "$ssid" != "$expected_active_ssid" ]; then
            continue
        fi

        signal_icon="$icon_wifi_low"
        if [ "$signal" -gt 80 ]; then
            signal_icon="$icon_wifi_full"
        elif [ "$signal" -gt 60 ]; then
            signal_icon="$icon_wifi_good"
        elif [ "$signal" -gt 40 ]; then
            signal_icon="$icon_wifi_medium"
        elif [ "$signal" -gt 20 ]; then
            signal_icon="$icon_wifi_fair"
        fi

        if [ "${icons_dropped:-no}" = yes ]; then
            status_icon="$tr_open_short"
            if [ "${row_inuse[$bssid]}" = yes ]; then
                status_icon="$tr_active_short"
            elif wifi_security_is_encrypted "$security"; then
                status_icon="$tr_secured_short"
            fi
        else
            status_icon="$icon_unlock"
            if [ "${row_inuse[$bssid]}" = yes ]; then
                status_icon="$icon_check"
            elif wifi_security_is_encrypted "$security"; then
                status_icon="$icon_wifi_secure"
            fi
        fi

        if [ "${row_inuse[$bssid]}" = yes ]; then
            active_label="$signal_icon $status_icon $ssid ($signal%)"
            active_ssid="$ssid"
            active_security="$security"
        else
            scan_labels+=("$signal_icon $status_icon $ssid ($signal%)")
            scan_ssids+=("$ssid")
            scan_securities+=("$security")
            scan_active+=("")
        fi
    done

    kill_loading_notification

    if [ -n "$active_label" ]; then
        scan_labels=("$active_label" "${scan_labels[@]}")
        scan_ssids=("$active_ssid" "${scan_ssids[@]}")
        scan_securities=("$active_security" "${scan_securities[@]}")
        scan_active=("*" "${scan_active[@]}")
    fi
}

# Usage: handle_wifi_profile_action <action> <uuid> <name>
# The four profile actions in one place: a scan row and the active row both resolve a
# profile first, so they cannot drift apart.
handle_wifi_profile_action() {
    local action="$1" connection_uuid="$2" name="$3"

    case "$action" in
        qr) show_wifi_profile_qrcode "$connection_uuid" "$name" ;;
        rename)
            if rename_connection "$connection_uuid"; then
                show_message "$tr_connection_renamed"
            else
                [ $? -eq 2 ] || show_message "$tr_failed_rename"
            fi
            ;;
        edit) edit_connection_secret "$connection_uuid" "$name" ;;
        forget)
            local forget_output forget_status
            forget_output=$(forget_connection "$name" "$connection_uuid")
            forget_status=$?
            [ "$forget_status" -ne 2 ] || show_error_dialog "$forget_output"
            ;;
        *) return 1 ;;
    esac
}

# A scan row has an SSID, not a profile id; resolve the profile before acting.
# Usage: handle_wifi_network_action <action> <scan-index>
handle_wifi_network_action() {
    local action="$1" scan_index="$2"
    local ssid="${scan_ssids[$scan_index]}"
    local connection_uuid profile_status

    connection_uuid=$(find_wifi_profile_uuid "$ssid")
    profile_status=$?
    if [ "$profile_status" -eq 2 ]; then
        show_message "$tr_wifi_profile_ambiguous"
        return 1
    elif [ "$profile_status" -eq 3 ] || [ "$profile_status" -eq 4 ]; then
        show_message "$tr_not_available"
        return 1
    fi
    if [ -z "$connection_uuid" ]; then
        show_message "$tr_no_saved_profile"
        return 1
    fi

    handle_wifi_profile_action "$action" "$connection_uuid" "$ssid"
}

# dmenu has no hierarchy, so scans live in a child menu and the parent keeps
# fixed control rows.
# Usage: menu_available_wifi_networks
menu_available_wifi_networks() {
    local chosen rescan=yes

    while true; do
        if [ "$rescan" = yes ]; then
            if ! perform_wifi_scan; then
                return
            fi
            rescan=no
        fi

        local network_count="${#scan_labels[@]}"
        local -a labels=("$icon_refresh  $tr_refresh_scan_message")
        if [ "$network_count" -eq 0 ]; then
            labels+=("$icon_wifi_disconnected  $tr_no_wifi_networks_found")
        else
            labels+=("${scan_labels[@]}")
        fi
        labels+=("$icon_close $tr_back")

        local -a scroll_args=()
        if [ "$network_count" -gt 16 ]; then
            scroll_args=(--theme-str "listview { scrollbar: true; }")
        fi

        chosen=$(printf '%s\n' "${labels[@]}" |
            display_menu 1 "$tr_available_networks_message" "$icon_wireless" \
                -format i -only-match \
                "${wifi_menu_key_args[@]}" "${scroll_args[@]}")
        local menu_status=$?
        local key_action
        key_action=$(display_menu_key "$menu_status")

        # A custom key with a filter that matches no row leaves no selection. Only
        # Enter and Escape leave the submenu in that case.
        if [ -z "$chosen" ] || ! is_valid_index "$chosen" "${#labels[@]}"; then
            if [ "$key_action" = "cancel" ] || [ "$key_action" = "accept" ]; then
                return
            fi
            continue
        fi

        local network_index=$((chosen - 1))
        local row_is_network="no"
        if [ "$network_index" -ge 0 ] && [ "$network_index" -lt "$network_count" ]; then
            row_is_network="yes"
        fi

        case "$key_action" in
            cancel)
                return
                ;;
            refresh)
                rescan=yes
                continue
                ;;
            details)
                local details_ssid details_status
                details_ssid=$(wifi_active_ssid)
                details_status=$?
                if [ "$details_status" -eq 0 ]; then
                    show_connection_details "$details_ssid" "${interface_to_use}"
                elif [ "$details_status" -eq 2 ]; then
                    show_message "$tr_not_available"
                else
                    show_message "$tr_no_active_connection"
                fi
                continue
                ;;
            qr|rename|edit|forget)
                if [ "$row_is_network" = "yes" ]; then
                    handle_wifi_network_action "$key_action" "$network_index"
                    [ "$key_action" = "qr" ] || rescan=yes
                fi
                continue
                ;;
            accept) ;;
            *)
                return
                ;;
        esac

        if [ "$chosen" -eq 0 ]; then
            rescan=yes
            continue
        fi
        if [ "$chosen" -eq $(( ${#labels[@]} - 1 )) ]; then
            return
        fi
        if [ "$row_is_network" = "no" ]; then
            continue
        fi

        local row_ssid="${scan_ssids[$network_index]}"
        if [ "${scan_active[$network_index]}" = "*" ]; then
            local row_uuid
            row_uuid=$(find_active_wifi_uuid "$interface_to_use")
            if [ "$?" -eq 2 ]; then
                show_message "$tr_not_available"
                continue
            fi
            if [ -n "$row_uuid" ] && confirm_disconnect_wifi "$row_ssid"; then
                disconnect_connection_profile "$row_uuid" "$row_ssid"
                rescan=yes
            fi
            continue
        fi

        connect_wifi "$network_index"
        $DO_EXIT && return
        rescan=yes
    done
}

# Enter on the active row is the only destructive default, so it asks first. The prompt
# is built from existing keys, and form 4 draws it as a message above the two answers,
# so the network being disconnected is named on screen.
# Usage: confirm_disconnect_wifi <name>
confirm_disconnect_wifi() {
    local name="$1" answer
    answer=$(printf '%s\n' "$icon_close $tr_back" "$icon_check $tr_disconnect_message" |
        display_menu 4 "$tr_disconnect_sure_prompt_1'$(single_line_text "$name")'$tr_disconnect_sure_prompt_2" "")
    [[ "$answer" =~ ^"$icon_check $tr_disconnect_message" ]]
}

select_interface() {
    local chosen interface
    local -a labels=()

    for interface in "${interfaces[@]}"; do
        labels+=("$icon_interface  $interface")
    done
    labels+=("$icon_close $tr_back")

    chosen=$(printf '%s\n' "${labels[@]}" | display_menu 1 "$tr_select_interface_prompt" "$icon_interface" -format i -only-match)

    if ! is_valid_index "$chosen" "${#labels[@]}" || [ "$chosen" -eq "${#interfaces[@]}" ]; then
        return
    fi

    interface_to_use="${interfaces[$chosen]}"
}

connect_hidden() {
    local wifi_name
    wifi_name=$(ask_valid_ssid "$tr_connect_hidden_prompt") || return

    # A saved profile is handled by the regular connection menu, which can activate it
    # and edit its stored secret. A second profile for the same SSID would only make the
    # name ambiguous.
    local existing_uuid profile_status
    existing_uuid=$(find_wifi_profile_uuid "$wifi_name")
    profile_status=$?
    if [ "$profile_status" -eq 2 ]; then
        show_message "$tr_wifi_profile_ambiguous"
        return
    elif [ "$profile_status" -eq 3 ] || [ "$profile_status" -eq 4 ]; then
        show_message "$tr_not_available"
        return
    fi
    if [ -n "$existing_uuid" ]; then
        menu_connection "$wifi_name" "$existing_uuid"
        return
    fi

    # The scan cannot see a hidden network, so its security is a user decision rather
    # than something that can be read from a SECURITY field.
    local security_choice
    local -a security_labels=(
        "$icon_unlock $tr_wifi_security_open"
        "$icon_wifi_secure $tr_wifi_security_personal"
        "$icon_wifi_secure $tr_wifi_security_sae"
        "$icon_unlock $tr_wifi_security_wep"
        "$icon_wifi_secure $tr_wifi_security_enterprise"
        "$icon_close $tr_cancel"
    )
    security_choice=$(printf '%s\n' "${security_labels[@]}" | display_menu 1 "$tr_wifi_security_prompt" "$icon_wifi_secure" -format i -only-match)

    local mode
    case "$security_choice" in
        0) mode="open" ;;
        1) mode="wpa-psk" ;;
        2) mode="sae" ;;
        3) mode="wep" ;;
        4) mode="enterprise" ;;
        *) return ;;
    esac

    if ! prompt_wifi_credentials "$mode"; then
        return
    fi

    local created_uuid temporary_id output add_status activate_status active_status rename_output cleanup_output failure_output
    while true; do
        show_loading_notification "$tr_connecting_to '$wifi_name'$tr_please_wait"

        # The profile is created without a secret and activated through passwd-file, so
        # the secret never reaches the process arguments. A hidden network needs the
        # flag, because the scan cannot prove the SSID exists. The temporary ID makes
        # post-add cleanup independent of SSID lookups.
        temporary_id=$(temporary_connection_id "$wifi_name")
        output=$(wifi_profile_add "$wifi_name" "$mode" "yes" "$temporary_id" 2>&1)
        add_status=$?
        activate_status=1
        created_uuid=""

        if [ "$add_status" -eq 0 ]; then
            if ! created_uuid=$(connection_uuid_by_id "$temporary_id") || [ -z "$created_uuid" ]; then
                failure_output="$tr_notice_error_summary: $tr_notice_error_body '$wifi_name'"
                if ! cleanup_output=$(nmcli connection delete id "$temporary_id" 2>&1); then
                    failure_output+=" ($cleanup_output)"
                fi
                created_uuid=""
                output="$failure_output"
            elif rename_output=$(nmcli connection modify uuid "$created_uuid" connection.id "$wifi_name" 2>&1); then
                output=$(wifi_profile_activate "$created_uuid" "$mode" "yes" 2>&1)
                activate_status=$?
            else
                failure_output="$rename_output"
                if ! cleanup_output=$(nmcli connection delete uuid "$created_uuid" 2>&1); then
                    failure_output+=" ($cleanup_output)"
                fi
                created_uuid=""
                output="$failure_output"
            fi
        fi

        kill_loading_notification

        if [ "$activate_status" -eq 0 ]; then
            connection_is_active "$created_uuid"
            active_status=$?
            if [ "$active_status" -eq 0 ]; then
                if ! check_captive_portal "$wifi_name"; then
                    send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$wifi_name'"
                fi
                DO_EXIT=true
                return
            fi
            if [ "$active_status" -eq 2 ]; then
                show_message "$tr_not_available"
                return
            fi
            activate_status=1
            output="$tr_notice_error_body '$wifi_name'"
        fi

        # The next attempt builds the profile again, so removing it keeps a typo from
        # leaving one profile behind per try.
        if [ -n "$created_uuid" ]; then
            if ! cleanup_output=$(nmcli connection delete uuid "$created_uuid" 2>&1); then
                output+=" ($cleanup_output)"
            fi
        fi

        if [ "$add_status" -ne 0 ]; then
            show_error_message "$output"
            return
        fi

        # The profile was deleted above, so the only editable copy of the secret is
        # the one in memory. The row is the same shared edit row either way.
        local secret_row=""
        if wifi_mode_has_secret "$mode"; then
            secret_row="$icon_password  $(wifi_mode_secret_label "$mode")"
        fi

        local choice
        choice=$(show_error_dialog "$output" "$secret_row")
        if [ "$choice" = "$icon_refresh $tr_try_again" ]; then
            continue
        fi
        if [ -n "$secret_row" ] && [ "$choice" = "$secret_row" ]; then
            if ! prompt_wifi_secret "$mode"; then
                show_message "$tr_cancelled_no_password"
                break
            fi
            continue
        fi
        send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$wifi_name'" "error" "no"
        break
    done
}

connect_wifi() {
    local index="$1"
    local wifi_ssid="${scan_ssids[$index]}"
    local security="${scan_securities[$index]}"

    # A stored profile activates with its stored secret instead of opening the menu.
    local saved_uuid profile_status
    saved_uuid=$(find_wifi_profile_uuid "$wifi_ssid")
    profile_status=$?
    if [ "$profile_status" -eq 2 ]; then
        show_message "$tr_wifi_profile_ambiguous"
        return
    elif [ "$profile_status" -eq 3 ] || [ "$profile_status" -eq 4 ]; then
        show_message "$tr_not_available"
        return
    fi

    if [ -n "$saved_uuid" ]; then
        connect_connection_profile "$saved_uuid" "$wifi_ssid"
        return
    fi

    # The mode is resolved after the saved-profile branch, because an existing profile
    # never needs a new security decision.
    local mode
    mode=$(wifi_security_mode "$security")
    case "$mode" in
        unknown)
            show_error_message "$tr_wifi_security_unsupported $security"
            return
            ;;
        transition)
            mode=$(wifi_transition_mode) || return
            ;;
    esac

    if ! prompt_wifi_credentials "$mode"; then
        return
    fi

    local use_stored_secret="no"
    while true; do
        local existing_uuid
        existing_uuid=$(find_wifi_profile_uuid "$wifi_ssid")
        profile_status=$?
        if [ "$profile_status" -eq 2 ]; then
            show_message "$tr_wifi_profile_ambiguous"
            return
        elif [ "$profile_status" -eq 3 ] || [ "$profile_status" -eq 4 ]; then
            show_message "$tr_not_available"
            return
        fi

        show_loading_notification "$tr_connecting_to '$wifi_ssid'$tr_please_wait"

        local output
        local connection_result active_status
        local created_uuid=""
        local activated_uuid=""
        local temporary_id rename_output cleanup_output failure_output

        if [ -n "$existing_uuid" ]; then
            activated_uuid="$existing_uuid"
            if [ "$use_stored_secret" = "yes" ]; then
                output=$(LC_ALL=C nmcli connection up uuid "$existing_uuid" 2>&1)
            else
                output=$(wifi_profile_activate "$existing_uuid" "$mode" "no" 2>&1)
            fi
            connection_result=$?
        else
            temporary_id=$(temporary_connection_id "$wifi_ssid")
            output=$(wifi_profile_add "$wifi_ssid" "$mode" "no" "$temporary_id" 2>&1)
            connection_result=$?
            if [ "$connection_result" -eq 0 ]; then
                if ! created_uuid=$(connection_uuid_by_id "$temporary_id") || [ -z "$created_uuid" ]; then
                    failure_output="$tr_notice_error_summary: $tr_notice_error_body '$wifi_ssid'"
                    if ! cleanup_output=$(nmcli connection delete id "$temporary_id" 2>&1); then
                        failure_output+=" ($cleanup_output)"
                    fi
                    created_uuid=""
                    output="$failure_output"
                    connection_result=1
                elif rename_output=$(nmcli connection modify uuid "$created_uuid" connection.id "$wifi_ssid" 2>&1); then
                    activated_uuid="$created_uuid"
                    output=$(wifi_profile_activate "$created_uuid" "$mode" "no" 2>&1)
                    connection_result=$?
                else
                    failure_output="$rename_output"
                    if ! cleanup_output=$(nmcli connection delete uuid "$created_uuid" 2>&1); then
                        failure_output+=" ($cleanup_output)"
                    fi
                    created_uuid=""
                    output="$failure_output"
                    connection_result=1
                fi
            fi
        fi

        kill_loading_notification

        if [ "$connection_result" -eq 0 ]; then
            connection_is_active "$activated_uuid"
            active_status=$?
            if [ "$active_status" -eq 0 ]; then
                if ! check_captive_portal "$wifi_ssid"; then
                    send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$wifi_ssid'"
                fi
                DO_EXIT=true
                return
            fi
            if [ "$active_status" -eq 2 ]; then
                show_message "$tr_not_available"
                return
            fi
            connection_result=1
            output="$tr_notice_error_body '$wifi_ssid'"
        fi

        # A profile created for this attempt is removed before the dialog, so the secret
        # stays in memory and the next attempt starts from a clean profile.
        if [ -n "$created_uuid" ]; then
            if ! cleanup_output=$(nmcli connection delete uuid "$created_uuid" 2>&1); then
                output+=" ($cleanup_output)"
            fi
        fi

        # A stored, editable secret is replaced in the profile. A profile created for
        # this attempt was deleted above and has no stored copy, so it is re-prompted
        # in memory instead.
        local secret_row="" stored_edit="no"
        if wifi_mode_has_secret "$mode"; then
            if [ -n "$existing_uuid" ] && [ -z "$created_uuid" ]; then
                local existing_kind
                existing_kind=$(connection_secret_kind "$existing_uuid")
                if [ -n "$existing_kind" ]; then
                    secret_row="$icon_password  $(connection_secret_label "$existing_kind")"
                    stored_edit="yes"
                fi
            fi
            if [ -z "$secret_row" ]; then
                secret_row="$icon_password  $(wifi_mode_secret_label "$mode")"
            fi
        fi

        local choice
        choice=$(show_error_dialog "$output" "$secret_row")
        if [ "$choice" = "$icon_refresh $tr_try_again" ]; then
            continue
        fi
        if [ -n "$secret_row" ] && [ "$choice" = "$secret_row" ]; then
            if [ "$stored_edit" = "yes" ]; then
                edit_connection_secret "$existing_uuid" "$wifi_ssid" || break
                # The next attempt activates the profile as it now stands. Passing the
                # old in-memory value would overwrite the new stored secret.
                use_stored_secret="yes"
            else
                if ! prompt_wifi_secret "$mode"; then
                    show_message "$tr_cancelled_no_password"
                    break
                fi
            fi
            continue
        fi
        send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$wifi_ssid'" "error" "no"
        break
    done
}

# Usage: set_wifi_radio <enabled|disabled>
# A hard rfkill block or a polkit denial would otherwise look like success, so the
# switch is verified the same way the airplane menu verifies its radio changes.
set_wifi_radio() {
    local expected="$1" command_word="on" fields hardware software

    [ "$expected" = "disabled" ] && command_word="off"

    run_with_timeout 5 nmcli radio wifi "$command_word" 2>/dev/null
    fields=$(run_with_timeout 3 nmcli -t -f WIFI-HW,WIFI radio 2>/dev/null)
    hardware="${fields%%:*}"
    software="${fields##*:}"

    [ -n "$hardware" ] && [ -n "$software" ] && radio_state_matches "$expected" "$hardware" "$software"
}

menu_wifi() {
    local connection_state chosen connection_query_status active_query_status

    while true; do
        if ! refresh_network_interfaces; then
            show_message "$tr_not_available"
            return
        fi
        show_loading_notification "$tr_checking_wifi_status"
        connection_state=$(nmcli --colors no --get-values WIFI general)
        connection_query_status=$?
        if [ "$connection_query_status" -ne 0 ]; then
            kill_loading_notification
            show_message "$tr_not_available"
            return
        fi

        local has_wifi_adapter="no"
        if [ -n "${wifi_interfaces[0]:-}" ]; then
            has_wifi_adapter="yes"
        fi

        local active_uuid=""
        if [ "$has_wifi_adapter" = "yes" ]; then
            active_uuid=$(find_active_wifi_uuid "$interface_to_use")
            active_query_status=$?
            if [ "$active_query_status" -eq 2 ]; then
                kill_loading_notification
                show_message "$tr_not_available"
                return
            fi
        fi

        local active_ssid=""
        local is_ap_mode="no"

        if [ -n "$active_uuid" ]; then
            local active_mode
            nmcli_wifi_profile_fields "$active_uuid" active_ssid active_mode || {
                kill_loading_notification
                show_message "$tr_not_available"
                return
            }
            if [ "$active_mode" = "ap" ]; then is_ap_mode="yes"; fi

            if [ -z "$active_ssid" ]; then active_ssid=$(nmcli -e no -g connection.id connection show "$active_uuid"); fi
        fi

        kill_loading_notification

        local wifi_usable="no"
        if [ "$has_wifi_adapter" = "yes" ] && [ "$connection_state" != "disabled" ]; then
            wifi_usable="yes"
        fi

        local status_line="" status_prefix="" status_suffix="" name_budget=0
        local -a menu_rows=()
        if [ "$connection_state" = "disabled" ]; then
            status_line="$tr_status_message $tr_status_disabled"
            menu_rows=("$icon_wifi_enable  $tr_enable_message")
        elif [ "$has_wifi_adapter" = "no" ]; then
            status_line="$tr_status_message $tr_no_wifi_interface"
        else
            if [ -n "$active_uuid" ]; then
                if [ "$is_ap_mode" = "yes" ]; then
                    status_prefix="$tr_status_message $tr_hotspot_broadcasting '"
                else
                    status_prefix="$tr_status_message $tr_status_connected_to '"
                fi
                status_suffix="' (${interface_to_use})"
                name_budget=$((status_message_columns - ${#status_prefix} - ${#status_suffix}))
                [ "$name_budget" -ge 1 ] || name_budget=1
                status_line="$status_prefix$(shorten_text "$active_ssid" "$name_budget")$status_suffix"
            else
                status_line="$tr_status_message $tr_status_disconnected"
            fi
            if [ "${#interfaces[@]}" -gt 1 ]; then
                menu_rows+=("$icon_interface  $tr_interface_message ${interface_to_use}")
            fi
        fi

        # The scan lives one level down, so this menu keeps a fixed set of rows: the
        # control rows cannot be pushed off the screen by a long list of networks.
        if [ "$wifi_usable" = "yes" ]; then
            menu_rows+=("$icon_wireless  $tr_available_networks_message")
            menu_rows+=("$icon_hotspot  $tr_hotspot_menu_prompt")
        fi
        if [ -n "$active_uuid" ]; then
            menu_rows+=("$icon_info  $tr_connection_details_message")
        fi
        menu_rows+=("$icon_bluetooth  $tr_bt_tether_menu")
        menu_rows+=("$icon_bookmark_saved  $tr_known_connections_message")
        if [ "$wifi_usable" = "yes" ]; then
            menu_rows+=("$icon_hidden_network  $tr_hidden_message")
        fi
        # The radio switch is last because Enter takes the first row. Turning the
        # radio off drops every connection, so it must not be the default action.
        if [ "$has_wifi_adapter" = "yes" ] && [ "$connection_state" != "disabled" ]; then
            menu_rows+=("$icon_wifi_disable  $tr_disable_message")
        fi
        menu_rows+=("$icon_close $tr_back")

        chosen=$(printf '%s\n' "${menu_rows[@]}" | display_menu 1 "$wifi_menu_prompt" "$icon_wifi_prompt" --mesg "$status_line" -format i -only-match "${wifi_menu_key_args[@]}")
        local menu_status=$?
        local key_action
        key_action=$(display_menu_key "$menu_status")

        # A custom key with a filter that matches no row leaves no selection. Only
        # Enter and Escape close the menu in that case.
        if [ -z "$chosen" ] || ! is_valid_index "$chosen" "${#menu_rows[@]}"; then
            if [ "$key_action" = "cancel" ] || [ "$key_action" = "accept" ]; then
                return
            fi
            continue
        fi

        local chosen_text="${menu_rows[$chosen]}"

        # No network row is highlighted here, so the profile keys act on the connection
        # the status line names. Without one they report that instead of doing nothing.
        case "$key_action" in
            cancel)
                return
                ;;
            refresh)
                continue
                ;;
            details)
                if [ -n "$active_uuid" ]; then
                    show_connection_details "$active_ssid" "${interface_to_use}"
                else
                    show_message "$tr_no_active_connection"
                fi
                continue
                ;;
            qr|rename|edit|forget)
                if [ -n "$active_uuid" ]; then
                    handle_wifi_profile_action "$key_action" "$active_uuid" "$active_ssid"
                else
                    show_message "$tr_no_active_connection"
                fi
                continue
                ;;
            accept) ;;
            *)
                return
                ;;
        esac

        case "$chosen_text" in
            "$icon_wifi_enable  $tr_enable_message")
                if ! set_wifi_radio enabled; then
                    show_message "$tr_radio_change_failed $tr_wifi"
                fi
                ;;
            "$icon_wifi_disable  $tr_disable_message")
                if ! set_wifi_radio disabled; then
                    show_message "$tr_radio_change_failed $tr_wifi"
                fi
                ;;
            "$icon_wireless  $tr_available_networks_message")
                menu_available_wifi_networks
                $DO_EXIT && return
                ;;
            "$icon_info  $tr_connection_details_message")
                show_connection_details "$active_ssid" "$interface_to_use"
                ;;
            *"$tr_interface_message"*) select_interface ;;
            *"$tr_known_connections_message"*)
                menu_known_connections "wifi"
                $DO_EXIT && return
                ;;
            *"$tr_hidden_message"*)
                connect_hidden
                $DO_EXIT && return
                ;;
            *"$tr_hotspot_menu_prompt"*)
                menu_hotspot
                $DO_EXIT && return
                ;;
            *"$tr_bt_tether_menu"*)
                menu_bt_tether
                $DO_EXIT && return
                ;;
            "$icon_close $tr_back")
                return
                ;;
            *)
                show_message "$tr_invalid_option $chosen_text"
                ;;
        esac
    done
}
