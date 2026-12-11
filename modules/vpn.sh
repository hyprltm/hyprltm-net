# =============================================================================
#                               VPN MODULE
# =============================================================================

# Import output is localized, but the C locale keeps the UUID extractable. A UUID is
# accepted only when it is not present in the pre-import set.
vpn_uuid_set() {
    local rows sorted_rows

    rows=$(LC_ALL=C nmcli -t -f UUID connection show) || return 1
    sorted_rows=$(printf '%s\n' "$rows" | LC_ALL=C sort) || return 1
    printf '%s\n' "$sorted_rows"
}

vpn_uuid_from_output() {
    local before_uuids="$1" import_output="$2" uuid
    local uuid_regex='[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}'
    local -a candidates=()

    while IFS= read -r uuid; do
        [ -n "$uuid" ] || continue
        grep -qxF -- "$uuid" <<< "$before_uuids" && continue
        candidates+=("$uuid")
    done < <(printf '%s\n' "$import_output" | grep -Eo "$uuid_regex" | LC_ALL=C sort -u)
    [ "${#candidates[@]}" -eq 1 ] || return 1
    printf '%s\n' "${candidates[0]}"
}

vpn_select_import_uuid() {
    local before_uuids="$1" after_uuids="$2" output_uuid="$3" candidate
    local -a added_uuids=()

    if [ -n "$after_uuids" ]; then
        mapfile -t added_uuids < <(LC_ALL=C comm -13 \
            <(printf '%s\n' "$before_uuids") <(printf '%s\n' "$after_uuids"))
    fi
    if [ "${#added_uuids[@]}" -eq 1 ]; then
        printf '%s\n' "${added_uuids[0]}"
        return 0
    fi
    [ -n "$output_uuid" ] || return 1
    if [ "${#added_uuids[@]}" -eq 0 ]; then
        printf '%s\n' "$output_uuid"
        return 0
    fi
    for candidate in "${added_uuids[@]}"; do
        if [ "$candidate" = "$output_uuid" ]; then
            printf '%s\n' "$output_uuid"
            return 0
        fi
    done
    return 1
}

vpn_delete_imported_uuid() {
    local uuid="$1" output
    if output=$(nmcli connection delete uuid "$uuid" 2>&1); then
        return 0
    fi
    printf '%s' "$output"
    return 1
}

import_vpn() {
    local vpn_file_path
    vpn_file_path=$(echo "" | display_menu 5 "$tr_import_vpn_prompt" "")

    if [ -z "$vpn_file_path" ]; then
        return
    fi

    # The prompt is free text, so a leading tilde arrives exactly as typed and is not
    # expanded by bash. Only "~" and "~/..." are handled; "~user" is left for the
    # file check to reject.
    if [ "${vpn_file_path%%/*}" = "~" ]; then
        vpn_file_path="$HOME${vpn_file_path:1}"
    fi

    if [ ! -f "$vpn_file_path" ]; then
        send_notification "$tr_notice_import_error_summary" "$tr_notice_file_not_found_body" "error"
        return
    fi

    local vpn_type=""
    case "$vpn_file_path" in
        *.conf) vpn_type="wireguard" ;;
        *.ovpn) vpn_type="openvpn" ;;
        *)
            send_notification "$tr_notice_import_error_summary" "$tr_notice_unknown_vpn_type_body" "error"
            return
            ;;
    esac

    # A .conf file needs no plugin, but an OpenVPN profile needs the plugin that
    # registers the type. Naming the package beats a raw nmcli failure.
    if [ "$vpn_type" = "openvpn" ] && ! vpn_plugin_available openvpn; then
        send_notification "$tr_notice_import_error_summary" "$tr_vpn_no_openvpn" "error"
        return
    fi

    local before_uuids after_uuids new_uuid output_uuid import_output modify_output cleanup_output leftover_body
    if ! before_uuids=$(vpn_uuid_set); then
        send_notification "$tr_notice_import_error_summary" "$tr_notice_import_error_body" "error"
        return
    fi

    if import_output=$(LC_ALL=C nmcli connection import type "$vpn_type" file "$vpn_file_path" 2>&1); then
        output_uuid=$(vpn_uuid_from_output "$before_uuids" "$import_output") || output_uuid=""
        if ! after_uuids=$(vpn_uuid_set); then
            if [ -n "$output_uuid" ]; then
                if cleanup_output=$(vpn_delete_imported_uuid "$output_uuid"); then
                    send_notification "$tr_notice_import_error_summary" "$tr_notice_import_error_body" "error"
                else
                    leftover_body="$tr_notice_import_error_body ($tr_vpn_import_leftover: $cleanup_output)"
                    send_notification "$tr_notice_import_error_summary" "$leftover_body" "error"
                fi
            else
                leftover_body="$tr_notice_import_error_body ($tr_vpn_import_unidentified)"
                send_notification "$tr_notice_import_error_summary" "$leftover_body" "error"
            fi
            return
        fi

        if ! new_uuid=$(vpn_select_import_uuid "$before_uuids" "$after_uuids" "$output_uuid"); then
            # If no UUID is established safely, report the leftover without deleting by name.
            if [ -n "$output_uuid" ]; then
                if cleanup_output=$(vpn_delete_imported_uuid "$output_uuid"); then
                    send_notification "$tr_notice_import_error_summary" "$tr_notice_import_error_body" "error"
                else
                    leftover_body="$tr_notice_import_error_body ($tr_vpn_import_leftover: $cleanup_output)"
                    send_notification "$tr_notice_import_error_summary" "$leftover_body" "error"
                fi
            else
                leftover_body="$tr_notice_import_error_body ($tr_vpn_import_unidentified)"
                send_notification "$tr_notice_import_error_summary" "$leftover_body" "error"
            fi
            return
        fi
        if ! modify_output=$(nmcli connection modify uuid "$new_uuid" connection.autoconnect no 2>&1); then
            if cleanup_output=$(vpn_delete_imported_uuid "$new_uuid"); then
                send_notification "$tr_notice_import_error_summary" \
                    "$tr_notice_import_error_body${modify_output:+ ($modify_output)}" "error"
            else
                leftover_body="$tr_notice_import_error_body ($tr_vpn_import_leftover: $cleanup_output)"
                send_notification "$tr_notice_import_error_summary" "$leftover_body" "error"
            fi
            return
        fi

        send_notification "$tr_notice_import_success_summary" "$tr_notice_import_success_body"
    else
        send_notification "$tr_notice_import_error_summary" "$tr_notice_import_error_body${import_output:+ ($import_output)}" "error"
    fi
}

toggle_vpn_connection() {
    local uuid="$1"
    local name="$2"
    local state="$3"
    local output active_status

    if [ "$state" = "activated" ]; then
        show_loading_notification "$tr_disconnecting_from '$name'$tr_please_wait"
        if output=$(LC_ALL=C nmcli connection down uuid "$uuid" 2>&1); then
            kill_loading_notification
            connection_is_active "$uuid"
            active_status=$?
            if [ "$active_status" -eq 1 ]; then
                send_notification "$tr_notice_disconnected_summary" "$tr_notice_disconnected_body '$name'"
                DO_EXIT=true
                return
            fi
            if [ "$active_status" -eq 2 ]; then
                send_notification "$tr_notice_error_summary" "$tr_not_available" "error"
                return
            fi
            send_notification "$tr_notice_error_summary" "$tr_vpn_still_active" "error"
            return
        fi
        kill_loading_notification
        send_notification "$tr_notice_error_summary" "$tr_notice_error_disconnect_body '$name'${output:+ ($output)}" "error"
    else
        while true; do
            show_loading_notification "$tr_connecting_to '$name'$tr_please_wait"

            local failure_text=""
            local default_text=""
            if output=$(LC_ALL=C nmcli connection up uuid "$uuid" 2>&1); then
                connection_is_active "$uuid"
                active_status=$?
                if [ "$active_status" -eq 0 ]; then
                    kill_loading_notification
                    send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$name'"
                    DO_EXIT=true
                    return
                fi
                if [ "$active_status" -eq 2 ]; then
                    failure_text="$tr_not_available"
                else
                    failure_text="$tr_vpn_not_active"
                fi
            else
                default_text="$tr_notice_error_body '$name'"
                failure_text="${output:-$default_text}"
            fi

            kill_loading_notification

            local choice
            choice=$(show_error_dialog "$failure_text")
            case "$choice" in
                *"$tr_try_again") continue ;;
                *)
                    send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$name'" "error" "no"
                    break
                    ;;
            esac
        done
    fi
}

# The details list and the toggle list read the same saved rows, so the profile
# selection lives in one place.
# Usage: collect_vpn_profiles <uuid-array> <name-array> <state-array>
collect_vpn_profiles() {
    local -n out_uuids=$1 out_names=$2 out_states=$3
    local -a all_uuids=() all_types=() all_states=() all_names=()
    local i

    out_uuids=()
    out_names=()
    out_states=()

    nmcli_connection_rows all_uuids all_types all_states all_names || return 2

    for i in "${!all_uuids[@]}"; do
        case "${all_types[$i]}" in
            vpn|wireguard)
                out_uuids+=("${all_uuids[$i]}")
                out_names+=("${all_names[$i]}")
                out_states+=("${all_states[$i]}")
                ;;
        esac
    done
}

# The active row is a toggle, so Enter must not disconnect a working VPN without
# an explicit choice. Cancel is first and the profile being disconnected is named.
# Usage: confirm_disconnect_vpn <name>
confirm_disconnect_vpn() {
    local name="$1" answer

    answer=$(printf '%s\n' "$icon_close $tr_cancel" "$icon_check $tr_disconnect_message" |
        display_menu 4 "$tr_disconnect_sure_prompt_1'$(single_line_text "$name")'$tr_disconnect_sure_prompt_2" "")
    [ "$answer" = "$icon_check $tr_disconnect_message" ]
}

# The saved list and the active states come from one call. The rofi answer is a
# row index into the UUID, name, and state arrays, so no name is compared as text.
menu_available_vpns() {
    while true; do
        local -a vpn_uuids=() vpn_names=() vpn_states=() options=()
        local i state_icon

        collect_vpn_profiles vpn_uuids vpn_names vpn_states || {
            show_message "$tr_not_available"
            return
        }

        if [ "${#vpn_uuids[@]}" -eq 0 ]; then
            display_info_message "$tr_no_configured_vpns" "$tr_available_vpn_profiles_message"
            return
        fi

        for i in "${!vpn_uuids[@]}"; do
            state_icon="$([ "${vpn_states[$i]}" = "activated" ] && echo "$icon_on" || echo "$icon_off")"
            options+=("$state_icon  $(single_line_text "${vpn_names[$i]}")")
        done
        options+=("$icon_close $tr_back")

        local chosen
        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_available_vpn_profiles_message" "$icon_vpn" -format i -only-match)

        if ! is_valid_index "$chosen" "${#options[@]}" || [ "$chosen" -ge "${#vpn_uuids[@]}" ]; then
            return
        fi

        if [ "${vpn_states[$chosen]}" = "activated" ] && ! confirm_disconnect_vpn "${vpn_names[$chosen]}"; then
            continue
        fi

        toggle_vpn_connection "${vpn_uuids[$chosen]}" "${vpn_names[$chosen]}" "${vpn_states[$chosen]}"
        $DO_EXIT && return
    done
}

# Usage: vpn_service_label <uuid>
# WireGuard is a connection type; a classic VPN profile names its plugin in the
# service type, whose last component is the readable part.
vpn_service_label() {
    local uuid="$1" connection_type service_type

    connection_type=$(nmcli -e no -g connection.type connection show "$uuid")
    if [ "$connection_type" = "wireguard" ]; then
        printf '%s\n' "$tr_vpn_type_wireguard"
        return
    fi

    service_type=$(nmcli -e no -g vpn.service-type connection show "$uuid")
    if [ -n "$service_type" ]; then
        printf '%s (%s)\n' "$tr_vpn_short" "${service_type##*.}"
    else
        printf '%s\n' "$tr_vpn_short"
    fi
}

# Usage: vpn_detail_value <value>
# Device lists join their items with " | "; the dialog shows one item per line,
# and an empty list is named instead of leaving a blank line.
vpn_detail_value() {
    local value="$1"

    if [ -z "$value" ]; then
        printf '%s\n' "$tr_vpn_none"
        return
    fi

    printf '%s\n' "${value// | /$'\n'}"
}

# Usage: vpn_details_body <uuid> <name>
# Read-only. WireGuard peers are never read because a peer can carry a preshared
# key. Inactive profiles show configured routes and DNS; active profiles prefer
# live device values.
vpn_details_body() {
    local uuid="$1"
    local name="$2"
    local state autoconnect_label autoconnect_value device="" active_status
    local profile_routes4 profile_routes6 profile_dns4 profile_dns6
    local routes4 routes6 dns4 dns6

    connection_is_active "$uuid"
    active_status=$?
    if [ "$active_status" -eq 0 ]; then
        state="$tr_status_connected"
        active_connection_device "$uuid" device
    elif [ "$active_status" -eq 1 ]; then
        state="$tr_status_disconnected"
    else
        state="$tr_not_available"
    fi

    if ! autoconnect_value=$(nmcli -e no -g connection.autoconnect connection show "$uuid"); then
        autoconnect_label="$tr_not_available"
    elif [ "$autoconnect_value" = "yes" ]; then
        autoconnect_label="$tr_on"
    else
        autoconnect_label="$tr_off"
    fi

    profile_routes4=$(nmcli -e no -g ipv4.routes connection show "$uuid")
    profile_routes6=$(nmcli -e no -g ipv6.routes connection show "$uuid")
    profile_dns4=$(nmcli -e no -g ipv4.dns connection show "$uuid")
    profile_dns6=$(nmcli -e no -g ipv6.dns connection show "$uuid")

    if [ -n "$device" ]; then
        routes4=$(nmcli -e no -g IP4.ROUTE device show "$device")
        routes6=$(nmcli -e no -g IP6.ROUTE device show "$device")
        dns4=$(nmcli -e no -g IP4.DNS device show "$device")
        dns6=$(nmcli -e no -g IP6.DNS device show "$device")
    fi

    # The device value reflects the live link, but a profile can still store a
    # route or DNS entry the device has not reported yet.
    routes4="${routes4:-$profile_routes4}"
    routes6="${routes6:-$profile_routes6}"
    dns4="${dns4:-$profile_dns4}"
    dns6="${dns6:-$profile_dns6}"

    printf '%s\n' "$name"
    printf '%s %s\n' "$tr_vpn_type_label" "$(vpn_service_label "$uuid")"
    printf '%s %s\n' "$tr_status_message" "$state"
    printf '%s %s\n' "$tr_vpn_autoconnect_label" "$autoconnect_label"
    printf '%s\n' "$tr_vpn_routes4_label" "$(vpn_detail_value "$routes4")"
    printf '%s\n' "$tr_vpn_routes6_label" "$(vpn_detail_value "$routes6")"
    printf '%s\n' "$tr_vpn_dns4_label" "$(vpn_detail_value "$dns4")"
    printf '%s\n' "$tr_vpn_dns6_label" "$(vpn_detail_value "$dns6")"
}

# Usage: show_vpn_details <uuid> <name>
show_vpn_details() {
    local uuid="$1"
    local name="$2"
    local body

    body=$(vpn_details_body "$uuid" "$name")
    display_info_message "$body" "$tr_connection_details_message" "$icon_info"
}

menu_vpn_details() {
    local -a vpn_uuids=() vpn_names=() vpn_states=() options=()
    local i state_icon chosen

    collect_vpn_profiles vpn_uuids vpn_names vpn_states || {
        show_message "$tr_not_available"
        return
    }

    if [ "${#vpn_uuids[@]}" -eq 0 ]; then
        display_info_message "$tr_no_configured_vpns" "$tr_available_vpn_profiles_message"
        return
    fi

    for i in "${!vpn_uuids[@]}"; do
        state_icon="$([ "${vpn_states[$i]}" = "activated" ] && echo "$icon_on" || echo "$icon_off")"
        options+=("$state_icon  $(single_line_text "${vpn_names[$i]}")")
    done
    options+=("$icon_close $tr_back")

    chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_connection_details_message" "$icon_active_details" -format i -only-match)
    if ! is_valid_index "$chosen" "${#vpn_uuids[@]}"; then
        return
    fi

    show_vpn_details "${vpn_uuids[$chosen]}" "${vpn_names[$chosen]}"
}

vpn_menu() {
    while true; do
        local -a options=("$icon_vpn  $tr_available_vpn_profiles_message")
        options+=("$icon_config  $tr_manage_vpn_profiles")
        options+=("$icon_info  $tr_vpn_details_message")
        options+=("$icon_import  $tr_import_vpn_message")
        options+=("$icon_close $tr_back")

        local -a status_uuids=() status_types=() status_states=() status_names=()
        local i status_line status_prefix status_suffix name_budget active_vpn_name="" status_query_failed=no
        if ! nmcli_connection_rows status_uuids status_types status_states status_names; then
            status_query_failed=yes
            status_uuids=()
            status_types=()
            status_states=()
            status_names=()
        fi
        for i in "${!status_uuids[@]}"; do
            case "${status_types[$i]}" in
                vpn|wireguard)
                    [ "${status_states[$i]}" = "activated" ] || continue
                    active_vpn_name="${status_names[$i]}"
                    break
                    ;;
            esac
        done
        if [ "$status_query_failed" = yes ]; then
            status_line="$tr_status_message $tr_not_available"
        elif [ -n "$active_vpn_name" ]; then
            status_prefix="$tr_status_message $tr_status_connected_to '"
            status_suffix="'"
            name_budget=$((status_message_columns - ${#status_prefix} - ${#status_suffix}))
            [ "$name_budget" -ge 1 ] || name_budget=1
            status_line="$status_prefix$(shorten_text "$active_vpn_name" "$name_budget")$status_suffix"
        else
            status_line="$tr_status_message $tr_status_disconnected"
        fi

        local choice
        choice=$(printf '%s\n' "${options[@]}" | display_menu 1 "$vpn_menu_prompt" "$icon_vpn" --mesg "$status_line")

        if [ -z "$choice" ] || [[ "$choice" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$choice" in
            *"$tr_available_vpn_profiles_message"*)
                menu_available_vpns
                $DO_EXIT && return
                ;;
            *"$tr_manage_vpn_profiles"*)
                menu_known_connections "vpn"
                $DO_EXIT && return
                ;;
            *"$tr_vpn_details_message"*)
                menu_vpn_details
                ;;
            *"$tr_import_vpn_message"*)
                import_vpn
                ;;
        esac
    done
}
