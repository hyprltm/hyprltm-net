# =============================================================================
#                             AIRPLANE MODE MODULE
# =============================================================================

# Usage: radio_state_matches <enabled|disabled> <hardware_field> <software_field>
# A radio is on only when its hardware switch is not blocking it and its software switch
# is enabled. NetworkManager prints "missing" when no rfkill switch exists, which does not
# block the radio, while an empty reply proves nothing either way.
radio_state_matches() {
    local expected="$1"
    local hardware_field="$2"
    local software_field="$3"

    if [ "$expected" = "enabled" ]; then
        [ "$hardware_field" != "disabled" ] && [ "$software_field" = "enabled" ]
    else
        [ "$hardware_field" = "disabled" ] || [ "$software_field" = "disabled" ]
    fi
}

# Usage: airplane_radio_failures <enabled|disabled> <wifi_count> <modem_count> <has_bt>
# Prints the translated labels of the radios that did not reach the requested state, each
# with a leading space, or nothing when every radio got there. A hard rfkill block is
# reported instead of a false success.
airplane_radio_failures() {
    local expected="$1"
    local wifi_count="$2"
    local modem_count="$3"
    local has_bt="$4"
    local failures=""

    if [ "$wifi_count" -gt 0 ]; then
        local wifi_fields wifi_hardware wifi_software
        if ! wifi_fields=$(run_with_timeout 3 nmcli -t -f WIFI-HW,WIFI radio 2>/dev/null) || [ -z "$wifi_fields" ]; then
            failures+=" $tr_wifi"
        else
            wifi_hardware="${wifi_fields%%:*}"
            wifi_software="${wifi_fields##*:}"
            if ! radio_state_matches "$expected" "$wifi_hardware" "$wifi_software"; then
                failures+=" $tr_wifi"
            fi
        fi
    fi

    if [ "$modem_count" -gt 0 ]; then
        local wwan_fields wwan_hardware wwan_software
        if ! wwan_fields=$(run_with_timeout 3 nmcli -t -f WWAN-HW,WWAN radio 2>/dev/null) || [ -z "$wwan_fields" ]; then
            failures+=" $tr_mobile_label"
        else
            wwan_hardware="${wwan_fields%%:*}"
            wwan_software="${wwan_fields##*:}"
            if ! radio_state_matches "$expected" "$wwan_hardware" "$wwan_software"; then
                failures+=" $tr_mobile_label"
            fi
        fi
    fi

    if [ "$has_bt" = "true" ] && has_tool bluetoothctl; then
        local wanted_state="Powered: yes"
        [ "$expected" = "disabled" ] && wanted_state="Powered: no"
        if ! run_with_timeout 3 bluetoothctl show 2>/dev/null | grep -q "$wanted_state"; then
            failures+=" $tr_bt_label"
        fi
    fi

    printf '%s' "$failures"
}

# Full Airplane Mode changes every radio at once, including radios whose adapters
# were not detected. Name all three before the first change and keep Cancel first.
# Usage: confirm_full_airplane_mode
confirm_full_airplane_mode() {
    show_warning_dialog "$tr_full_airplane" "$tr_wifi, $tr_mobile_label, $tr_bt_label"
}

# Usage: bluetooth_adapter_present
# Returns 0 when sysfs lists at least one Bluetooth adapter.
bluetooth_adapter_present() {
    [ -d /sys/class/bluetooth ] && [ -n "$(ls -A /sys/class/bluetooth 2>/dev/null)" ]
}

toggle_airplane_mode() {
    show_loading_notification "$tr_checking_radio_states"

    local wifi_state wifi_state_status wwan_state wwan_state_status
    wifi_state=$(run_with_timeout 3 nmcli radio wifi 2>/dev/null)
    wifi_state_status=$?
    wwan_state=$(run_with_timeout 3 nmcli radio wwan 2>/dev/null)
    wwan_state_status=$?
    kill_loading_notification

    local device_types device_types_status has_wifi has_modem adapters_unknown=no
    device_types=$(nmcli -t -f TYPE device 2>/dev/null)
    device_types_status=$?
    [ "$device_types_status" -eq 0 ] || adapters_unknown=yes
    has_wifi=$(printf '%s\n' "$device_types" | grep -c "wifi")
    has_modem=$(printf '%s\n' "$device_types" | grep -cE "gsm|wwan")
    local has_bt=false
    if bluetooth_adapter_present; then has_bt=true; fi

    local bt_on=false bt_known=no bt_output=""
    if $has_bt && has_tool bluetoothctl; then
        bt_output=$(run_with_timeout 3 bluetoothctl show 2>/dev/null)
        case "$bt_output" in
            *"Powered: yes"*) bt_on=true; bt_known=yes ;;
            *"Powered: no"*) bt_known=yes ;;
        esac
    fi

    local wifi_known=yes wwan_known=yes
    if [ "$has_wifi" -gt 0 ]; then
        case "$wifi_state" in
            enabled|disabled) [ "$wifi_state_status" -eq 0 ] || wifi_known=no ;;
            *) wifi_known=no ;;
        esac
    fi
    if [ "$has_modem" -gt 0 ]; then
        case "$wwan_state" in
            enabled|disabled) [ "$wwan_state_status" -eq 0 ] || wwan_known=no ;;
            *) wwan_known=no ;;
        esac
    fi
    [ "$adapters_unknown" = no ] || { wifi_known=no; wwan_known=no; }

    local wifi_on=false
    if [ "$has_wifi" -gt 0 ] && [ "$wifi_known" = yes ] && [ "$wifi_state" = "enabled" ]; then
        wifi_on=true
    fi
    local wwan_on=false
    if [ "$has_modem" -gt 0 ] && [ "$wwan_known" = yes ] && [ "$wwan_state" = "enabled" ]; then
        wwan_on=true
    fi
    local any_on=false
    if { [ "$has_wifi" -gt 0 ] && [ "$wifi_known" = yes ] && $wifi_on; } ||
       { [ "$has_modem" -gt 0 ] && [ "$wwan_known" = yes ] && $wwan_on; } ||
       { $has_bt && $bt_on; }; then
        any_on=true
    fi
    local state_unknown=no
    { [ "$has_wifi" -gt 0 ] && [ "$wifi_known" = no ]; } && state_unknown=yes
    { [ "$has_modem" -gt 0 ] && [ "$wwan_known" = no ]; } && state_unknown=yes
    { $has_bt && [ "$bt_known" = no ]; } && state_unknown=yes
    [ "$adapters_unknown" = no ] || state_unknown=yes

    local bt_text="$tr_not_available"
    if $has_bt && [ "$bt_known" = yes ]; then
        bt_text="$tr_off"; $bt_on && bt_text="$tr_on"
    fi

    local wifi_status="$icon_off"; $wifi_on && wifi_status="$icon_on"
    # A switch beside a mode reports the mode, not the radios. Airplane mode is engaged only when
    # no radio is live, so the row lights up when they are all off and agrees with its own label
    # and with the plane glyph in front of it.
    local ap_status="$icon_on"; $any_on && ap_status="$icon_off"

    local wifi_icon="$icon_wifi_enable"
    local wifi_label="$tr_enable_wifi"
    if $wifi_on; then
        wifi_icon="$icon_wifi_disable"
        wifi_label="$tr_disable_wifi_only"
    fi

    local ap_icon="$icon_airplane_on"
    $any_on && ap_icon="$icon_airplane_off"

    local status_text=""
    if [ "$adapters_unknown" = yes ]; then
        status_text="$icon_wifi_full  $tr_wifi:  $tr_not_available"
    elif [ "$has_wifi" -gt 0 ]; then
        local wifi_text="$tr_off"
        [ "$wifi_known" = no ] && wifi_text="$tr_not_available"
        $wifi_on && wifi_text="$tr_on"
        status_text="$icon_wifi_full  $tr_wifi:  $wifi_text"
    else
        status_text="$icon_wifi_full  $tr_wifi:  $tr_no_adapter"
    fi
    if $has_bt; then
        status_text="$status_text\n$icon_bluetooth  $tr_bt_label:  $bt_text"
    else
        status_text="$status_text\n$icon_bluetooth  $tr_bt_label:  $tr_no_adapter"
    fi
    if [ "$has_modem" -gt 0 ]; then
        local wwan_text="$tr_off"
        [ "$wwan_known" = no ] && wwan_text="$tr_not_available"
        $wwan_on && wwan_text="$tr_on"
        status_text="$status_text\n$icon_wireless  $tr_mobile_label:  $wwan_text"
    else
        status_text="$status_text\n$icon_wireless  $tr_mobile_label:  $tr_no_modem"
    fi

    local -a options=()
    if [ "$state_unknown" = no ] && { [ "$has_wifi" -gt 0 ] || $has_bt || [ "$has_modem" -gt 0 ]; }; then
        options+=("$ap_icon  $tr_full_airplane  $ap_status")
    fi
    if [ "$has_wifi" -gt 0 ] && [ "$wifi_known" = yes ]; then
        options+=("$wifi_icon  $wifi_label  $wifi_status")
    fi
    options+=("$icon_close $tr_back")

    local choice
    choice=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_airplane_options" "$icon_airplane" --mesg "$status_text")

    if [[ "$choice" == *"$tr_full_airplane"* ]]; then
        confirm_full_airplane_mode || return

        local failed_radios
        if $any_on; then
            show_loading_notification "$icon_airplane_on $tr_disabling_radios"
            run_with_timeout 5 nmcli radio wifi off 2>/dev/null
            run_with_timeout 5 nmcli radio wwan off 2>/dev/null
            if has_tool bluetoothctl; then run_with_timeout 5 bluetoothctl power off &>/dev/null; fi
            kill_loading_notification
            failed_radios=$(airplane_radio_failures disabled "$has_wifi" "$has_modem" "$has_bt")
            if [ -z "$failed_radios" ]; then
                display_info_message "$tr_airplane_on" "$tr_airplane_mode_message" "$icon_airplane_on"
            else
                show_message "$tr_radio_change_failed$failed_radios" "$tr_airplane_mode_message"
            fi
        else
            show_loading_notification "$icon_airplane_off $tr_enabling_radios"
            run_with_timeout 5 nmcli radio wifi on 2>/dev/null
            run_with_timeout 5 nmcli radio wwan on 2>/dev/null
            if has_tool bluetoothctl; then run_with_timeout 5 bluetoothctl power on &>/dev/null; fi
            kill_loading_notification
            failed_radios=$(airplane_radio_failures enabled "$has_wifi" "$has_modem" "$has_bt")
            if [ -z "$failed_radios" ]; then
                display_info_message "$tr_airplane_off" "$tr_airplane_mode_message" "$icon_airplane_off"
            else
                show_message "$tr_radio_change_failed$failed_radios" "$tr_airplane_mode_message"
            fi
        fi

    elif [[ "$choice" == *"$tr_enable_wifi"* ]] || [[ "$choice" == *"$tr_disable_wifi_only"* ]]; then
        local failed_radios
        if $wifi_on; then
            show_loading_notification "$icon_wifi_disable $tr_disabling_wifi"
            run_with_timeout 5 nmcli radio wifi off 2>/dev/null
            kill_loading_notification
            failed_radios=$(airplane_radio_failures disabled "$has_wifi" 0 false)
            if [ -z "$failed_radios" ]; then
                display_info_message "$tr_wifi_turned_off" "$tr_airplane_mode_message" "$icon_wifi_disable"
            else
                show_message "$tr_radio_change_failed$failed_radios" "$tr_airplane_mode_message"
            fi
        else
            show_loading_notification "$icon_wifi_enable $tr_enabling_wifi"
            run_with_timeout 5 nmcli radio wifi on 2>/dev/null
            kill_loading_notification
            failed_radios=$(airplane_radio_failures enabled "$has_wifi" 0 false)
            if [ -z "$failed_radios" ]; then
                display_info_message "$tr_wifi_turned_on" "$tr_airplane_mode_message" "$icon_wifi_enable"
            else
                show_message "$tr_radio_change_failed$failed_radios" "$tr_airplane_mode_message"
            fi
        fi
    fi
}
