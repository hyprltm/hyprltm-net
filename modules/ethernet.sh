# =============================================================================
#                             WIRED MODULE
# =============================================================================

# The active connection on a wired device. A bridge, bond, or Bluetooth PAN can be
# active for a device without being a wired profile, so the type column is compared
# exactly instead of matching text inside the row.
# Usage: find_active_ethernet_device
find_active_ethernet_device() {
    local row rows query_status
    local -a fields

    rows=$(nmcli --colors no --escape yes --terse --fields UUID,TYPE,DEVICE connection show --active)
    query_status=$?
    [ "$query_status" -eq 0 ] || return 2
    [ -n "$rows" ] || return 1

    while IFS= read -r row; do
        read_terse_fields "$row" 3 fields || return 2
        case "${fields[1]}" in
            ethernet|802-3-ethernet) printf '%s\n' "${fields[2]}"; return 0 ;;
        esac
    done <<< "$rows"

    return 1
}

menu_wired() {
    if [ "${interfaces_query_failed:-no}" = yes ]; then
        show_message "$tr_not_available"
        return
    fi
    if [ -z "${ethernet_interfaces[0]:-}" ]; then
        show_error_message "$tr_no_ethernet_device"
        return
    fi

    while true; do
        local active_device active_status
        active_device=$(find_active_ethernet_device)
        active_status=$?
        if [ "$active_status" -eq 2 ]; then
            show_message "$tr_not_available"
            return
        fi
        local status_line=""
        if [ -n "$active_device" ]; then
            status_line="$icon_ethernet $tr_status_message $tr_status_connected ($active_device)"
        else
            status_line="$icon_ethernet $tr_status_message $tr_status_disconnected"
        fi

        local -a options=("$icon_connect_wired $tr_connect_wired")
        options+=("$icon_config $tr_manage_wired_connections")
        options+=("$icon_close $tr_back")

        local choice
        choice=$(printf '%s\n' "${options[@]}" |
            display_menu 1 "$wired_menu_prompt" "$icon_ethernet" --mesg "$status_line")

        if [ -z "$choice" ] || [[ "$choice" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$choice" in
            *"$tr_connect_wired"*)
                menu_connect_wired_connection
                $DO_EXIT && return
                ;;
            *"$tr_manage_wired_connections"*)
                menu_known_connections "ethernet"
                $DO_EXIT && return
                ;;
            *)
                show_message "$tr_invalid_option $choice" "$wired_menu_prompt"
                ;;
        esac
    done
}

