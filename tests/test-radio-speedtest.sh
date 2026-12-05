#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare airplane

eq() { assert_equal "$@"; }
rows() { assert_regex_count "$@"; }
empty() { assert_empty_file "$@"; }
contains() { assert_literal_line_substring "$@"; }
status() { assert_status "$@"; }

test_case_airplane() {
    source "$REPO_DIR/modules/lib.sh"; test_load_ui_fixture
    icon_on=ON icon_off=OFF icon_airplane=AP icon_airplane_on=APON icon_airplane_off=APOFF
    icon_wifi_full=WF icon_wifi_enable=WE icon_wifi_disable=WD icon_bluetooth=BT icon_wireless=WW icon_close=X icon_check=CHECK icon_warning=WARN
    export NM_STATE="$TEST_WORK/radio"
    export BT_STATE="$NM_STATE/bt" BT_REFUSE="$TEST_WORK/bt-refuse" BT_SILENT=""
    export NMCLI_LOG="$TEST_WORK/nmcli" BT_LOG="$TEST_WORK/bluetooth" TIMEOUT_LOG="$TEST_WORK/timeout"
    export EVENT_LOG="$TEST_WORK/events" WARN_LOG="$TEST_WORK/warnings" WARN_ROWS="$TEST_WORK/warning-rows"
    local INFO_LOG="$TEST_WORK/info" MSG_LOG="$TEST_WORK/message"
    mkdir -p "$NM_STATE"; test_reset_files "$NMCLI_LOG" "$BT_LOG" "$TIMEOUT_LOG" "$EVENT_LOG" "$WARN_LOG" "$WARN_ROWS" "$INFO_LOG" "$MSG_LOG"
    test_install_stub radio-speedtest/nmcli nmcli; test_install_stub radio-speedtest/bluetoothctl bluetoothctl; test_install_stub radio-speedtest/timeout timeout
    HANG_WIFI_QUERY=no; WARN_CONFIRM=no; export HANG_WIFI_QUERY DEVICE_QUERY_RC
    HANG_WIFI_QUERY=no; WARN_CONFIRM=no; DEVICE_QUERY_RC=0
    tr_cancel=Cancel tr_proceed=Proceed tr_back="" tr_off=Off tr_on=On tr_wifi="Wi-Fi" tr_bt_label=Bluetooth
    tr_mobile_label="Cellular (WWAN)" tr_no_adapter="No adapter" tr_no_modem="No modem" tr_full_airplane="Full Airplane Mode"
    tr_enable_wifi="Enable Wi-Fi" tr_disable_wifi_only="Disable Wi-Fi Only" tr_airplane_options="Airplane Mode Options"
    tr_airplane_mode_message="Airplane Mode" tr_airplane_on="Airplane Mode On" tr_airplane_off="Airplane Mode Off"
    tr_not_available="N/A"
    tr_checking_radio_states="Checking radio states..." tr_disabling_radios="Disabling all radios..." tr_enabling_radios="Enabling all radios..."
    tr_disabling_wifi="Disabling Wi-Fi..." tr_enabling_wifi="Enabling Wi-Fi..." tr_wifi_turned_off="Wi-Fi Turned Off"
    tr_wifi_turned_on="Wi-Fi Turned On" tr_radio_change_failed="Could not change these radios:"
    detect_capabilities; test_noop_spinner
    display_menu() { printf '%s\n' "$MENU_REPLY"; }
    display_info_message() { printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$INFO_LOG"; }
    show_message() { printf '%s|%s\n' "$1" "$2" >> "$MSG_LOG"; }
    rofi_notice() {
        printf 'notice|%s|%s\n' "$1" "$2" >> "$WARN_LOG"; printf 'confirm|%s\n' "$2" >> "$EVENT_LOG"; cat > "$WARN_ROWS"
        [ "$WARN_CONFIRM" != yes ] || printf '%s\n' "$icon_check $tr_proceed"
    }
    test_load_function "$REPO_DIR/modules/core.sh" show_warning_dialog
    test_load_functions "$REPO_DIR/modules/airplane.sh" radio_state_matches airplane_radio_failures confirm_full_airplane_mode toggle_airplane_mode
    set_state() {
        printf '%s\n' "$1" > "$NM_STATE/wifi-hw"; printf '%s\n' "$2" > "$NM_STATE/wifi-sw"
        printf '%s\n' "$3" > "$NM_STATE/wan-hw"; printf '%s\n' "$4" > "$NM_STATE/wan-sw"; printf '%s\n' "$5" > "$BT_STATE"
        printf '%b' "${6:-wifi\nethernet}" > "$NM_STATE/devices"; rm -f "$NM_STATE/refuse" "$BT_REFUSE"
        test_reset_files "$INFO_LOG" "$MSG_LOG" "$NMCLI_LOG" "$BT_LOG" "$TIMEOUT_LOG" "$EVENT_LOG" "$WARN_LOG" "$WARN_ROWS"
        HANG_WIFI_QUERY=no; WARN_CONFIRM=no; DEVICE_QUERY_RC=0
    }
    event_before() {
        local first second; first=$(grep -nE -- "$1" "$EVENT_LOG" | head -n1); second=$(grep -nE -- "$2" "$EVENT_LOG" | head -n1)
        if [ -n "$first" ] && [ -n "$second" ] && [ "${first%%:*}" -lt "${second%%:*}" ]; then printf yes; else printf no; fi
    }
    while IFS='|' read -r label expected hardware software expected_status; do
        [ "$hardware" != EMPTY ] || hardware=""; [ "$software" != EMPTY ] || software=""
        radio_state_matches "$expected" "$hardware" "$software"; status "$label" "$expected_status" "$?"
    done < "$TESTS_DIR/data/radio-speedtest/predicates.txt"
    while IFS='|' read -r label expected wifi_count modem_count has_bt wifi_hw wifi_sw wan_hw wan_sw bt silent expected_failures; do
        set_state "$wifi_hw" "$wifi_sw" "$wan_hw" "$wan_sw" "$bt"; if [ "$silent" = yes ]; then BT_SILENT=1; else BT_SILENT=""; fi
        eq "$label" "$expected_failures" "$(airplane_radio_failures "$expected" "$wifi_count" "$modem_count" "$has_bt")"
    done < "$TESTS_DIR/data/radio-speedtest/failures.txt"
    BT_SILENT=""
    show_rows() {
        : > "$TEST_WORK/menu"; : > "$TEST_WORK/menu-args"; MENU_REPLY=""
        display_menu() { printf '%s\n' "$*" >> "$TEST_WORK/menu-args"; cat >> "$TEST_WORK/menu"; printf '%s\n' "$MENU_REPLY"; }
        toggle_airplane_mode; display_menu() { printf '%s\n' "$MENU_REPLY"; }
    }
    bluetooth_adapter_present() { return 0; }
    set_state enabled enabled missing disabled no; show_rows
    eq "a live radio leaves the airplane switch off" 'APOFF  Full Airplane Mode  OFF' "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu")"
    eq "a live radio lights the Wi-Fi switch, which is the radio" 'WD  Disable Wi-Fi Only  ON' "$(grep -F 'Wi-Fi Only' "$TEST_WORK/menu")"
    set_state disabled disabled missing disabled no; show_rows
    eq "all radios off engages the airplane switch" 'APON  Full Airplane Mode  ON' "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu")"
    eq "all radios off leaves the Wi-Fi switch off" 'WE  Enable Wi-Fi  OFF' "$(grep -F 'Enable Wi-Fi' "$TEST_WORK/menu")"
    set_state enabled enabled missing disabled no; HANG_WIFI_QUERY=yes; MENU_REPLY=""; toggle_airplane_mode
    contains "the initial Wi-Fi query runs under a three-second timeout" 'timeout|3|nmcli radio wifi' "$TIMEOUT_LOG"
    rows "a hanging initial query changes no radio" 0 '^radio (wifi|wwan) (on|off)$' "$NMCLI_LOG"
    set_state enabled enabled missing disabled no; HANG_WIFI_QUERY=yes; show_rows
    contains "a failed Wi-Fi query reports not available" "$tr_not_available" "$TEST_WORK/menu-args"
    eq "a failed Wi-Fi query offers no full-airplane toggle" "" "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu" || true)"
    eq "a failed Wi-Fi query offers no Wi-Fi toggle" "" "$(grep -F 'Wi-Fi Only' "$TEST_WORK/menu" || true)"
    set_state enabled enabled missing disabled no; DEVICE_QUERY_RC=7; show_rows
    contains "a failed device query reports not available" "$tr_not_available" "$TEST_WORK/menu-args"
    eq "a failed device query offers no full-airplane toggle" "" "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu" || true)"
    DEVICE_QUERY_RC=0
    set_state enabled enabled missing disabled no $'wifi\nwwan'; rm -f "$NM_STATE/wan-sw"; show_rows
    contains "a failed WWAN-only query reports not available" "$tr_not_available" "$TEST_WORK/menu-args"
    eq "a failed WWAN-only query offers no full-airplane toggle" "" "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu" || true)"
    eq "a failed WWAN-only query still offers the Wi-Fi toggle" 'WD  Disable Wi-Fi Only  ON' "$(grep -F 'Wi-Fi Only' "$TEST_WORK/menu")"
    set_state enabled enabled missing disabled unknown; show_rows
    contains "an unknown Bluetooth state reports not available" "Bluetooth:  N/A" "$TEST_WORK/menu-args"
    eq "an unknown Bluetooth state offers no full-airplane toggle" "" "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu" || true)"
    eq "an unknown Bluetooth state keeps the Wi-Fi toggle" 'WD  Disable Wi-Fi Only  ON' "$(grep -F 'Wi-Fi Only' "$TEST_WORK/menu")"
    set_state enabled enabled missing disabled no; BT_SILENT=1; show_rows
    contains "a silent Bluetooth daemon reports not available" "Bluetooth:  N/A" "$TEST_WORK/menu-args"
    eq "a silent Bluetooth daemon offers no full-airplane toggle" "" "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu" || true)"
    BT_SILENT=""
    bluetooth_adapter_present() { return 1; }
    set_state enabled enabled missing disabled no; show_rows
    contains "a missing Bluetooth adapter reports no adapter" "Bluetooth:  No adapter" "$TEST_WORK/menu-args"
    eq "a missing Bluetooth adapter still offers full airplane" \
        'APOFF  Full Airplane Mode  OFF' "$(grep -F 'Full Airplane Mode' "$TEST_WORK/menu")"
    bluetooth_adapter_present() { return 0; }
    set_state enabled enabled missing disabled yes; MENU_REPLY="Full Airplane Mode"; toggle_airplane_mode
    eq "the airplane confirmation puts Cancel first" "$icon_close $tr_cancel" "$(sed -n 1p "$WARN_ROWS")"
    eq "the airplane confirmation puts Proceed second" "$icon_check $tr_proceed" "$(sed -n 2p "$WARN_ROWS")"
    contains "the airplane confirmation names every affected radio" "$tr_full_airplane: $tr_wifi, $tr_mobile_label, $tr_bt_label" "$WARN_LOG"
    rows "canceling airplane mode changes no NetworkManager radio" 0 '^radio (wifi|wwan) (on|off)$' "$NMCLI_LOG"
    rows "canceling airplane mode changes no Bluetooth radio" 0 '^power (on|off)$' "$BT_LOG"
    empty "canceling airplane mode claims no success" "$INFO_LOG"; empty "canceling airplane mode reports no radio failure" "$MSG_LOG"
    set_state disabled disabled missing disabled no; MENU_REPLY="Full Airplane Mode"; toggle_airplane_mode
    rows "canceling airplane mode enables no radio" 0 '^radio (wifi|wwan) (on|off)$' "$NMCLI_LOG"
    empty "canceling airplane mode enables no success notice" "$INFO_LOG"
    run_radio_action() {
        local scenario="$1" wifi_hw="$2" wifi_sw="$3" bt="$4" refuse="$5"
        set_state "$wifi_hw" "$wifi_sw" missing disabled "$bt"; [ "$refuse" != yes ] || : > "$NM_STATE/refuse"
        MENU_REPLY="$6"; WARN_CONFIRM=yes; toggle_airplane_mode
        case "$scenario" in
            off-success) eq "the airplane confirmation precedes every radio change" yes \
                    "$(event_before '^confirm\|' '^nmcli\|radio (wifi|wwan) (on|off)$|^bt\|power (on|off)$')"
                contains "turning everything off reports success" 'Airplane Mode On|Airplane Mode|APON' "$INFO_LOG"; empty "turning everything off reports no failure" "$MSG_LOG" ;;
            off-refused) contains "a radio that ignores the off request is named" 'Could not change these radios: Wi-Fi' "$MSG_LOG"; empty "a failed off request claims no success" "$INFO_LOG" ;;
            on-hard-block) contains "a hard block keeps the radio off the success path" 'Could not change these radios: Wi-Fi' "$MSG_LOG"; empty "a hard block claims no success" "$INFO_LOG" ;;
            on-missing) contains "a missing rfkill switch still allows success" 'Airplane Mode Off|Airplane Mode|APOFF' "$INFO_LOG"; empty "a missing rfkill switch reports no failure" "$MSG_LOG" ;;
            wifi-off) contains "turning Wi-Fi off reports success" 'Wi-Fi Turned Off' "$INFO_LOG"; empty "turning Wi-Fi off reports no failure" "$MSG_LOG"
                empty "Wi-Fi Only opens no full-airplane confirmation" "$WARN_LOG" ;;
            wifi-off-refused) contains "Wi-Fi that ignores the off request is named" 'Could not change these radios: Wi-Fi' "$MSG_LOG"; empty "a failed Wi-Fi off request claims no success" "$INFO_LOG" ;;
            wifi-on-blocked) contains "a hard blocked Wi-Fi is named when enabling" 'Could not change these radios: Wi-Fi' "$MSG_LOG"; empty "a failed Wi-Fi on request claims no success" "$INFO_LOG" ;;
            wifi-on-missing) contains "Wi-Fi with no rfkill switch turns on" 'Wi-Fi Turned On' "$INFO_LOG"; empty "Wi-Fi with no rfkill switch reports no failure" "$MSG_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario wifi_hw wifi_sw bt refuse reply; do run_radio_action "$scenario" "$wifi_hw" "$wifi_sw" "$bt" "$refuse" "$reply"; done < "$TESTS_DIR/data/radio-speedtest/actions.txt"
}
test_domain_run "$@"
