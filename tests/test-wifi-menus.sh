#!/usr/bin/env bash
# Menu selection and custom-key routing in fresh child shells.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare menu-selection profile-actions

fixture_values() {
    local entry
    for entry in "$@"; do printf -v "${entry%%=*}" '%s' "${entry#*=}"; done
}
assert_literal() { assert_literal_line_substring "$@"; }
assert_fixed() { assert_fixed_count "$@"; }
assert_regex() { assert_regex_count "$@"; }
assert_lines() { assert_line_count "$@"; }
assert_out() { assert_command_output "$@"; }

test_case_menu_selection() {
    fixture_values MENU_LOG="$TEST_WORK/menu" MENU_DIR="$TEST_WORK/calls" NMCLI_LOG="$TEST_WORK/nmcli" \
        NOTIFY_LOG="$TEST_WORK/notify" ACTION_LOG="$TEST_WORK/action" REPLIES="$TEST_WORK/replies" COUNTER="$TEST_WORK/counter" \
        PROFILE_FIND_LOG="$TEST_WORK/profile-find" ACTIVE_FIND_LOG="$TEST_WORK/active-find" \
        BT_ACTIVE_FILE="$TEST_WORK/bt-active"
    mkdir -p "$MENU_DIR"
    test_reset_files "$MENU_LOG" "$NMCLI_LOG" "$NOTIFY_LOG" "$ACTION_LOG" "$COUNTER" \
        "$PROFILE_FIND_LOG" "$ACTIVE_FIND_LOG" "$BT_ACTIVE_FILE"
    source "$REPO_DIR/modules/lib.sh"
    LANGUAGE= LC_ALL=C LANG=C test_load_ui_fixture
    fixture_values icon_bluetooth=BT icon_close=X icon_refresh=R icon_saved=S icon_hotspot=H \
        icon_wireless=W icon_ethernet=E icon_vpn=V icon_config=C icon_on=ON icon_off=OFF \
        tr_bt_select_device='Select device' tr_bt_rescan=Rescan tr_bt_no_devices='No devices' \
        tr_bt_pairing=Pairing tr_bt_connecting=Connecting tr_bt_pair_failed='Pair failed' tr_bt_scanning=Scanning \
        tr_bt_create_failed='Create failed' tr_bt_creating_profile='Creating a profile' tr_not_available='N/A' \
        tr_try_again='Try again' tr_edit_password_message='Edit password' \
        tr_notice_connected_summary=Connected tr_notice_connected_body='Connected to' tr_status_connected=Connected \
        tr_notice_error_summary=Error tr_notice_error_body='Could not connect' \
        tr_known_connections_message='Known connections' tr_no_saved_connections='No saved connections' \
        tr_saved_hotspots_title='Saved hotspots' tr_no_saved_hotspots='No saved hotspots' \
        saved_connections_menu_prompt='Saved connections' tr_back=Back

    display_menu() {
        local form="$1" prompt="$2" icon="${3:-}" flags="" mesg=""
        local -a rest=()
        shift 3 2>/dev/null || shift $#
        while [ $# -gt 0 ]; do
            case "$1" in
                --mesg) mesg="${2:-}"; shift 2 2>/dev/null || shift $# ;;
                *) rest+=("$1"); shift ;;
            esac
        done
        if [ "${#rest[@]}" -gt 0 ]; then flags="${rest[*]}"; fi
        test_queue_append "$COUNTER" x
        local number
        number=$(test_count_lines "$COUNTER")
        cat > "$MENU_DIR/call$number"
        printf 'CALL %s|%s|%s|%s\n' "$form" "$prompt" "$flags" "$mesg" >> "$MENU_LOG"
        test_queue_next "$REPLIES" || true
    }
    test_noop_spinner
    show_error_message() { printf '%s\n' "$*" >> "$ACTION_LOG"; }
    show_message() { printf 'MSG %s\n' "$*" >> "$ACTION_LOG"; }
    display_info_message() { printf 'INFO %s\n' "$*" >> "$ACTION_LOG"; }
    send_notification() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}" >> "$NOTIFY_LOG"; }
    show_error_dialog() { printf '\n'; }
    sleep() { :; }
    timeout() { shift; "$@"; }
    bluetoothctl() {
        case "$*" in
            "show") printf 'Controller 00:11:22:33:44:55\n\tPowered: yes\n' ;;
            "devices") printf 'Device 00:11:22:33:44:01 B\nDevice 00:11:22:33:44:02 AB\n' ;;
            "paired-devices") printf 'Device 00:11:22:33:44:01 B\nDevice 00:11:22:33:44:02 AB\n' ;;
        esac
        return 0
    }
    find_bluetooth_profile_uuid() {
        [ "${BT_LOOKUP_FAILURE:-0}" -eq 0 ] || return "$BT_LOOKUP_FAILURE"
        case "$1" in
            "00:11:22:33:44:01") printf 'uuid-b\n' ;;
            "00:11:22:33:44:02") printf 'uuid-ab\n' ;;
        esac
    }
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"
        case "$*" in
            "--colors no --escape yes --terse --fields UUID,TYPE,STATE connection show")
                printf 'uuid-1:802-11-wireless:\nuuid-2:802-11-wireless:\nuuid-h1:802-11-wireless:\nuuid-mesh:802-11-wireless:\n' ;;
            "-e no -g connection.id connection show uuid uuid-1") printf 'HomeNet\n' ;;
            "-e no -g connection.id connection show uuid uuid-2") printf 'Cafe\n' ;;
            "-e no -g connection.id connection show uuid uuid-h1") printf 'MySpot\n' ;;
            "-e no -g connection.id connection show uuid uuid-mesh") printf 'MeshSpot\n' ;;
            "--colors no --escape no --terse --fields UUID connection show --active")
                [ -n "${ACTIVE_UUIDS:-}" ] && printf '%s\n' "$ACTIVE_UUIDS"
                if [ -s "$BT_ACTIVE_FILE" ] && [ "${POST_UP_QUERY_RC:-0}" -ne 0 ]; then return "$POST_UP_QUERY_RC"; fi
                [ ! -s "$BT_ACTIVE_FILE" ] || cat "$BT_ACTIVE_FILE" ;;
            "-e no -g 802-11-wireless.mode connection show uuid-h1") printf 'ap\n' ;;
            "-e no -g 802-11-wireless.mode connection show uuid-1") printf 'infrastructure\n' ;;
            "-e no -g 802-11-wireless.mode connection show uuid-2") printf 'infrastructure\n' ;;
            "-e no -g 802-11-wireless.mode connection show uuid-mesh") printf 'mesh\n' ;;
            "connection up uuid "*)
                printf '%s\n' "${!#}" >> "$BT_ACTIVE_FILE"
                ;;
        esac
        return 0
    }
    menu_connection() { printf '%s|%s\n' "$1" "$2" >> "$ACTION_LOG"; DO_EXIT=true; }
    menu_manage_hotspot_profile() { printf '%s|%s\n' "$1" "$2" >> "$ACTION_LOG"; }
    detect_capabilities
    test_load_functions "$REPO_DIR/modules/core.sh" parse_bluetooth_device_line menu_bt_tether || return 1
    test_load_function "$REPO_DIR/modules/hotspot.sh" menu_saved_hotspots || return 1

    reset() {
        test_reset_files "$MENU_LOG" "$NMCLI_LOG" "$NOTIFY_LOG" "$ACTION_LOG" "$COUNTER" "$REPLIES" \
            "$PROFILE_FIND_LOG" "$ACTIVE_FIND_LOG" "$BT_ACTIVE_FILE"
        rm -f "$MENU_DIR"/call*
        test_queue_append "$REPLIES" "$@"
        DO_EXIT=false ACTIVE_UUIDS=""
        POST_UP_QUERY_RC=0
        _wifi_profile_modes=()
        BT_LOOKUP_FAILURE=0
    }
    reject_reply() {
        local label="$1" log_file="$2" needle="$3" reply="$4" menu_name="$5"
        shift 5
        reset "$reply"
        "$menu_name" "$@"
        assert_fixed "$label" "0" "$needle" "$log_file"
    }

    reset "1"; menu_bt_tether
    assert_literal "the Bluetooth menu returns a row number" "CALL 1|Select device|-format i -only-match|" "$MENU_LOG"
    assert_regex "the device rows have no empty row between them and the actions" "0" '^$' "$MENU_DIR/call1"
    assert_lines "the Bluetooth menu lists two devices, rescan, and back" "4" "$MENU_DIR/call1"
    assert_literal "the second row connects to the second device" "connection up uuid uuid-ab" "$NMCLI_LOG"
    assert_literal "the second row is the one reported as connected" "Connected|Connected to 'AB'|" "$NOTIFY_LOG"
    reset "1"; POST_UP_QUERY_RC=9; menu_bt_tether
    assert_literal "an unknown Bluetooth active state connects" "connection up uuid uuid-ab" "$NMCLI_LOG"
    assert_literal "an unknown Bluetooth active state reports not available" "MSG N/A" "$ACTION_LOG"
    assert_regex_count "an unknown Bluetooth active state sends no success" 0 'Connected' "$NOTIFY_LOG"
    reset "1"; ACTIVE_UUIDS="uuid-ab"; menu_bt_tether
    assert_literal "an active bluetooth profile is marked connected" "BT  AB (Connected)" "$MENU_DIR/call1"
    reject_reply "a negative row selects nothing" "$NMCLI_LOG" 'connection up' -1 menu_bt_tether
    reject_reply "a non-numeric row selects nothing" "$NMCLI_LOG" 'connection up' abc menu_bt_tether
    reject_reply "a row past the back row selects nothing" "$NMCLI_LOG" 'connection up' 7 menu_bt_tether
    reject_reply "the back row returns without connecting" "$NMCLI_LOG" 'connection up' 3 menu_bt_tether
    reset "2" ""; menu_bt_tether
    assert_regex "the rescan row reopens the menu" "2" '^CALL' "$MENU_LOG"
    assert_fixed "the rescan row connects to nothing" "0" 'connection up' "$NMCLI_LOG"
    reset "0"; BT_LOOKUP_FAILURE=2; menu_bt_tether
    assert_literal "a failed bluetooth lookup marks the device unavailable" "BT  B (N/A)" "$MENU_DIR/call1"
    assert_fixed "a failed bluetooth lookup creates no profile" "0" 'connection add' "$NMCLI_LOG"
    assert_fixed "a failed bluetooth lookup activates nothing" "0" 'connection up' "$NMCLI_LOG"
    assert_literal "a failed bluetooth lookup reports unavailable" "Create failed|N/A|error" "$NOTIFY_LOG"

    reset "0" ""; menu_saved_hotspots
    assert_literal "the saved hotspots menu returns a row number" "CALL 1|Saved hotspots|-format i -only-match|" "$MENU_LOG"
    assert_fixed_count "an unsupported hotspot profile is skipped" "0" 'MeshSpot' "$MENU_DIR/call1"
    assert_literal "the first row opens the first hotspot" "uuid-h1|MySpot" "$ACTION_LOG"
    reject_reply "a negative row opens no hotspot" "$ACTION_LOG" '|' -1 menu_saved_hotspots
    reject_reply "the back row opens no hotspot" "$ACTION_LOG" '|' 1 menu_saved_hotspots

    export ROFI_ROWS="$TEST_WORK/key-rows" ROFI_STATUSES="$TEST_WORK/key-statuses" ROFI_COUNT="$TEST_WORK/key-count"
    export ROFI_ARGV_DIR="$TEST_WORK/key-argv" ROFI_STDIN_DIR="$TEST_WORK/key-stdin" ROFI_ARGV_LOG="$TEST_WORK/key-argv.log"
    KEY_LOG="$TEST_WORK/key-action" KEY_SCAN_LOG="$TEST_WORK/key-scan"
    mkdir -p "$ROFI_ARGV_DIR" "$ROFI_STDIN_DIR"
    test_install_stub wifi-menus/rofi rofi
    test_load_functions "$REPO_DIR/modules/core.sh" escape_pango_text expand_newlines display_menu display_menu_key || return 1
    test_load_assignment "$REPO_DIR/modules/wifi.sh" wifi_menu_key_args || return 1
    test_load_functions "$REPO_DIR/modules/wifi.sh" \
        handle_wifi_profile_action handle_wifi_network_action wifi_active_ssid \
        confirm_disconnect_wifi menu_available_wifi_networks menu_wifi || return 1
    ROFI_NETWORK_MANAGER_THEME=test-theme
    fixture_values icon_wifi_disable=WDIS icon_wifi_enable=WEN icon_wifi_prompt=WIFI \
        icon_wifi_disconnected=WDISC icon_wifi_full=WFULL icon_wireless=W icon_refresh=R icon_hotspot=H \
        icon_bluetooth=BT icon_bookmark_saved=S icon_hidden_network=HIDDEN icon_info=INFO icon_interface=IFACE \
        icon_close=CLOSE icon_check=CHECK icon_pen=PEN tr_status_message='Status:' tr_checking_wifi_status=Checking \
        tr_status_disabled=Disabled tr_status_connected_to='Connected to' tr_hotspot_status_label=Hotspot \
        tr_hotspot_broadcasting=Broadcasting \
        tr_interface_message=Interface tr_available_networks_message=Available tr_hotspot_menu_prompt=Hotspot \
        tr_connection_details_message=Details tr_hidden_message=Hidden tr_bt_tether_menu=Bluetooth \
        tr_disable_message=Disable tr_enable_message=Enable tr_no_active_connection=NoActive \
        tr_refresh_scan_message=RefreshScan tr_no_wifi_networks_found=NoNetworks tr_no_saved_profile=NoProfile \
        tr_connection_renamed=Renamed tr_failed_rename=RenameFailed tr_disconnect_message=Disconnect \
        tr_disconnect_sure_prompt_1='Disconnect from ' tr_disconnect_sure_prompt_2='?' \
        tr_wifi_profile_ambiguous=AmbiguousProfile \
        wifi_menu_prompt=Wi-Fi tr_invalid_option='Invalid:'
    interface_to_use=wlan0 interfaces=(wlan0) wifi_interfaces=(wlan0) DO_EXIT=false
    KEY_SCAN_LABELS=("WFULL CHECK net1 (80%)" "WLOW OPEN net2 (20%)")
    KEY_SCAN_SSIDS=(net1 net2) KEY_SCAN_SECURITIES=(WPA2 --) KEY_SCAN_ACTIVE=("*" "")
    test_noop_spinner
    refresh_network_interfaces() { :; }
    show_message() { printf '%s\n' "$*" >> "$KEY_LOG"; }
    find_active_wifi_uuid() { printf 'active\n' >> "$ACTIVE_FIND_LOG"; [ -n "${KEY_ACTIVE_UUID:-}" ] && printf '%s\n' "$KEY_ACTIVE_UUID"; }
    find_wifi_profile_uuid() {
        printf '%s\n' "$1" >> "$PROFILE_FIND_LOG"
        case "$1" in
            net1) printf 'uuid-net1\n' ;;
            net2) printf 'uuid-net2\n' ;;
            duplicate-net) return 2 ;;
        esac
    }
    nmcli_wifi_profile_fields() { printf -v "$2" '%s' "${KEY_ACTIVE_SSID:-}"; printf -v "$3" '%s' infrastructure; }
    perform_wifi_scan() {
        printf 'scan\n' >> "$KEY_SCAN_LOG"
        scan_labels=("${KEY_SCAN_LABELS[@]}") scan_ssids=("${KEY_SCAN_SSIDS[@]}")
        scan_securities=("${KEY_SCAN_SECURITIES[@]}") scan_active=("${KEY_SCAN_ACTIVE[@]}")
    }
    show_wifi_profile_qrcode() { printf 'qr %s %s\n' "$1" "$2" >> "$KEY_LOG"; }
    rename_connection() { printf 'rename %s\n' "$1" >> "$KEY_LOG"; }
    edit_connection_secret() { printf 'edit %s %s\n' "$1" "$2" >> "$KEY_LOG"; }
    forget_connection() { printf 'forget %s %s\n' "$1" "$2" >> "$KEY_LOG"; }
    show_connection_details() { printf 'details %s %s\n' "$1" "$2" >> "$KEY_LOG"; }
    disconnect_connection_profile() { printf 'disconnect %s %s\n' "$1" "$2" >> "$KEY_LOG"; }
    connect_wifi() { printf 'connect %s\n' "$1" >> "$KEY_LOG"; }
    select_interface() { :; }; menu_hotspot() { :; }; menu_known_connections() { :; }; menu_bt_tether() { :; }; connect_hidden() { :; }
    nmcli() { case "$*" in "--colors no --get-values WIFI general") printf 'enabled\n' ;; esac; return 0; }
    key_reset() {
        test_reset_files "$ROFI_ROWS" "$ROFI_STATUSES" "$ROFI_COUNT" "$ROFI_ARGV_LOG" "$KEY_LOG" "$KEY_SCAN_LOG" \
            "$PROFILE_FIND_LOG" "$ACTIVE_FIND_LOG"
        rm -f "$ROFI_ARGV_DIR"/* "$ROFI_STDIN_DIR"/*
    }
    key_queue() { test_queue_append "$ROFI_ROWS" "$1"; test_queue_append "$ROFI_STATUSES" "$2"; }
    key_setup() { KEY_ACTIVE_UUID=uuid-active KEY_ACTIVE_SSID=net1 DO_EXIT=false; }
    key_parent() {
        local status="$1" row="${2:-0}"
        key_reset; key_setup; key_queue "$row" "$status"; key_queue "" 1; menu_wifi
    }
    key_list() {
        local status="$1" row="${2:-2}"
        key_reset; key_setup; key_queue 0 0; key_queue "$row" "$status"; key_queue "" 1; key_queue "" 1; menu_wifi
    }

    for spec in "10|qr" "11|rename" "12|edit" "13|forget" "14|details" "15|refresh"; do
        IFS='|' read -r key_status action <<< "$spec"
        assert_equal "$key_status is $action" "$action" "$(display_menu_key "$key_status")"
    done
    for spec in "10|qr|Ctrl+Q" "11|rename|Ctrl+R" "12|edit|Ctrl+S" "13|forget|Ctrl+X"; do
        IFS='|' read -r key_status action chord <<< "$spec"
        key_list "$key_status" 2
        case "$action" in
            qr) expected="qr uuid-net2 net2" ;; rename) expected="rename uuid-net2" ;;
            edit) expected="edit uuid-net2 net2" ;; forget) expected="forget net2 uuid-net2" ;;
        esac
        assert_literal "$chord routes $action in the network list" "$expected" "$KEY_LOG"
        key_parent "$key_status" 0
        case "$action" in
            qr) expected="qr uuid-active net1" ;; rename) expected="rename uuid-active" ;;
            edit) expected="edit uuid-active net1" ;; forget) expected="forget net1 uuid-active" ;;
        esac
        assert_literal "$chord routes $action for the active profile" "$expected" "$KEY_LOG"
    done
    for spec in "10|qr" "11|rename" "12|edit" "13|forget"; do
        IFS='|' read -r key_status action <<< "$spec"
        KEY_SCAN_LABELS=("WFULL CHECK net1 (80%)" "WLOW OPEN duplicate-net (20%)")
        KEY_SCAN_SSIDS=(net1 duplicate-net) KEY_SCAN_SECURITIES=(WPA2 --) KEY_SCAN_ACTIVE=("" "")
        key_list "$key_status" 2
        assert_out "$action refuses an ambiguous scan-row profile" "$tr_wifi_profile_ambiguous" cat "$KEY_LOG"
        assert_fixed_count "$action runs no profile command for an ambiguous scan row" "0" "$action" "$KEY_LOG"
    done
    KEY_SCAN_LABELS=("WFULL CHECK net1 (80%)" "WLOW OPEN net2 (20%)")
    KEY_SCAN_SSIDS=(net1 net2) KEY_SCAN_SECURITIES=(WPA2 --) KEY_SCAN_ACTIVE=("*" "")
    key_parent 14 0; assert_out "Ctrl+O shows the active details" "details net1 wlan0" cat "$KEY_LOG"
    key_list 14 2; assert_out "Ctrl+O in the network list shows active details" "details net1 wlan0" cat "$KEY_LOG"
    key_parent 15 0
    assert_lines "F5 refreshes the parent without scanning" "0" "$KEY_SCAN_LOG"
    assert_lines "F5 in the parent has no side effect" "0" "$KEY_LOG"
    key_list 15 ""
    assert_lines "F5 rescans inside the network list" "2" "$KEY_SCAN_LOG"
    assert_lines "F5 in the list has no side effect" "0" "$KEY_LOG"
    key_list 10 ""
    assert_lines "a custom key with no selection does not rescan" "1" "$KEY_SCAN_LOG"
    key_reset; KEY_ACTIVE_UUID=""; key_queue 0 13; key_queue "" 1; menu_wifi
    assert_out "a profile key with no active connection reports it" "NoActive" cat "$KEY_LOG"
    key_reset; KEY_ACTIVE_UUID=""; key_queue 0 14; key_queue "" 1; menu_wifi
    assert_out "Ctrl+O with no active connection reports it" "NoActive" cat "$KEY_LOG"
    local long_ssid="Very Long Wi-Fi Network Name That Exceeds The Status Row"
    key_reset; key_setup; KEY_ACTIVE_SSID="$long_ssid"; key_queue 0 0; key_queue "" 1; menu_wifi
    assert_literal "a long SSID keeps the Wi-Fi status line on one row" "Status: Connected to 'Very Long Wi-Fi Network…' (wlan0)" "$ROFI_ARGV_DIR/1"
    assert_fixed "a long SSID is not printed in full in the Wi-Fi status line" 0 "$long_ssid" "$ROFI_ARGV_DIR/1"
    local captured_status
    captured_status=$(awk 'previous == "-mesg" { print; exit } { previous = $0 }' "$ROFI_ARGV_DIR/1")
    assert_fits_cells "the long Wi-Fi status line fits the 58-cell message width" 58 "$captured_status"

    key_reset; key_setup; key_queue 0 0; key_queue 1 0; key_queue "CHECK Disconnect" 0; key_queue "" 1; key_queue "" 1
    menu_wifi
    assert_out "Cancel is the default disconnect answer" "CLOSE Back" sed -n '1p' "$ROFI_STDIN_DIR/3"
    assert_out "Disconnect is the second answer" "CHECK Disconnect" sed -n '2p' "$ROFI_STDIN_DIR/3"
    assert_literal "the confirmed active row disconnects" "disconnect uuid-active net1" "$KEY_LOG"
    assert_empty_file "the active scan row never resolves its SSID to a saved profile" "$PROFILE_FIND_LOG"
    grep -q '^active$' "$ACTIVE_FIND_LOG"
    assert_status "the active scan row performs a live active UUID lookup" "0" "$?"
    key_reset; key_queue "CHECK Disconnect" 0; confirm_disconnect_wifi net1
    assert_equal "the confirm row proceeds" "0" "$?"
    key_reset; key_queue "CLOSE Back" 0; confirm_disconnect_wifi net1
    assert_equal "Back refuses" "1" "$?"
    key_reset; key_queue "" 1; confirm_disconnect_wifi net1
    assert_equal "Escape refuses" "1" "$?"
}

test_case_profile_actions() {
    source "$REPO_DIR/modules/lib.sh"
    source "$REPO_DIR/modules/profiles.sh"
    source "$REPO_DIR/modules/vpn.sh"
    LANGUAGE= LC_ALL=C LANG=C test_load_ui_fixture
    fixture_values icon_close=CLOSE icon_check=CHECK icon_on=ON icon_off=OFF icon_plug=PLUG \
        icon_automatic=AUTO icon_connect=CONNECT icon_ipv4_config=IP4 icon_ipv6_config=IP6 \
        icon_pen=PEN icon_trash=TRASH icon_wireguard=WG icon_wifi_disconnected=WDISC \
        icon_devices=DEVICES icon_qrcode=QR \
        tr_back=Back tr_cancel=Cancel tr_disconnect_message=Disconnect tr_not_available="N/A" \
        tr_connect_now_message="Connect Now" tr_ipv4_config_message="IPv4" tr_ipv6_config_message="IPv6" \
        tr_mac_randomization="MAC Randomization" tr_qrcode_message="Share via QR Code" \
        tr_disconnect_sure_prompt_1='Disconnect from ' tr_disconnect_sure_prompt_2='?' \
        tr_forget_connection_confirm='Yes, forget' tr_forget_connection_sure_prompt_1='Forget ' \
        tr_forget_connection_sure_prompt_2='?' tr_notice_disconnected_summary=Disconnected \
        tr_failed_forget='Failed to forget the connection.' \
        tr_mac_failed='The MAC address setting did not change.' \
        tr_proceed=Proceed tr_menu_ip_auto_clear_sure='Clearing the manual addresses' \
        tr_menu_addresses_last_sure='Last address warning for '
        tr_disconnected_body='Disconnected from' tr_failed_disconnect='Failed to disconnect' \
        tr_wireguard_enable_message='Toggle VPN' tr_autoconnect_message=Autoconnect \
        tr_rename_connection_message=Rename tr_forget_message=Forget \
        tr_vpn_still_active='Still active' tr_vpn_not_active='Not active'
    fixture_values NMCLI_LOG="$TEST_WORK/nmcli.log" ACTIVE_FILE="$TEST_WORK/active" \
        NMCLI_CONNECTION_ROWS="$TEST_WORK/connections" DELETE_LOG="$TEST_WORK/delete" \
        DOWN_LOG="$TEST_WORK/down" UP_LOG="$TEST_WORK/up" MENU_QUEUE="$TEST_WORK/menu.queue" \
        MENU_COUNTER="$TEST_WORK/menu.count" MENU_DIR="$TEST_WORK/menu" ERROR_LOG="$TEST_WORK/error" \
        MESSAGE_LOG="$TEST_WORK/message" NOTIFY_LOG="$TEST_WORK/notify"
    export NMCLI_LOG ACTIVE_FILE NMCLI_CONNECTION_ROWS DELETE_LOG DOWN_LOG UP_LOG
    mkdir -p "$MENU_DIR"
    cp -- "$TESTS_DIR/data/wifi-menus/duplicate-connections.txt" "$NMCLI_CONNECTION_ROWS"
    test_install_stub wifi-menus/nmcli nmcli
    test_noop_spinner
    connection_secret_kind() { return 1; }
    show_error_dialog() { printf '%s\n' "$1" >> "$ERROR_LOG"; }
    show_message() { printf '%s\n' "$1" >> "$MESSAGE_LOG"; }
    send_notification() { printf '%s|%s\n' "$1" "$2" >> "$NOTIFY_LOG"; }
    display_menu() {
        printf '%s\n' "$@" > "$MENU_DIR/argv"
        cat > "$MENU_DIR/stdin"
        test_queue_append "$MENU_COUNTER" x
        local call_number
        call_number=$(test_count_lines "$MENU_COUNTER")
        cp -- "$MENU_DIR/argv" "$MENU_DIR/call$call_number.argv"
        cp -- "$MENU_DIR/stdin" "$MENU_DIR/call$call_number.stdin"
        test_queue_next "$MENU_QUEUE" || true
    }
    reset_state() {
        test_reset_files "$NMCLI_LOG" "$ACTIVE_FILE" "$DELETE_LOG" "$DOWN_LOG" "$UP_LOG" \
            "$MENU_QUEUE" "$MENU_COUNTER" "$ERROR_LOG" "$MESSAGE_LOG" "$NOTIFY_LOG"
        rm -f "$MENU_DIR"/call*
        export DOWN_RC DOWN_REMOVES UP_RC UP_ADDS DELETE_RC ACTIVE_QUERY_RC MODIFY_RC MAC_READBACK
        DOWN_RC=0 DOWN_REMOVES=no UP_RC=0 UP_ADDS=yes DELETE_RC=0 ACTIVE_QUERY_RC=0 MODIFY_RC=0 MAC_READBACK=""
    }
    queue_menu() {
        test_queue_init "$MENU_QUEUE"
        test_queue_init "$MENU_COUNTER"
        test_queue_append "$MENU_QUEUE" "$@"
    }

    reset_state; queue_menu ""
    forget_connection "Home:Net" uuid-second
    assert_nonzero_status "forget dismissal deletes nothing" "$?"
    assert_empty_file "forget dismissal sends no delete" "$DELETE_LOG"
    reset_state; queue_menu "$icon_close $tr_back"
    forget_connection "Home:Net" uuid-second
    assert_nonzero_status "forget Back deletes nothing" "$?"
    assert_empty_file "forget Back sends no delete" "$DELETE_LOG"
    reset_state; queue_menu "custom answer"
    forget_connection "Home:Net" uuid-second
    assert_nonzero_status "forget custom answer deletes nothing" "$?"
    assert_empty_file "forget custom answer sends no delete" "$DELETE_LOG"

    reset_state; queue_menu "$icon_check $tr_forget_connection_confirm"
    forget_connection "Home:Net" uuid-second
    assert_status "forget confirmation succeeds" "0" "$?"
    assert_equal "forget confirmation deletes exactly the selected UUID" \
        "connection delete uuid uuid-second" "$(cat "$DELETE_LOG")"

    reset_state; queue_menu "$icon_check $tr_forget_connection_confirm"; DELETE_RC=1
    local forget_output forget_status
    forget_output=$(forget_connection "Home:Net" uuid-second)
    forget_status=$?
    assert_status "a failed forget returns status 2" "2" "$forget_status"
    assert_fixed_count "a failed forget reports the failure" 1 "$tr_failed_forget" <(printf '%s\n' "$forget_output")

    reset_state; DELETE_RC=1
    queue_menu "$icon_trash  $tr_forget_message" "$icon_check $tr_forget_connection_confirm" "$icon_close $tr_back"
    menu_connection "Home:Net" uuid-second
    assert_fixed_count "a failed forget from the profile menu is reported" 1 "$tr_failed_forget" "$ERROR_LOG"

    reset_state
    queue_menu "$icon_trash  $tr_forget_message" "$icon_close $tr_back"
    menu_connection "Home:Net" uuid-second
    assert_empty_file "a cancelled forget from the profile menu shows no error" "$ERROR_LOG"

    reset_state; MODIFY_RC=1
    queue_menu "$icon_automatic  $tr_autoconnect_message  $icon_on" "$icon_close $tr_back"
    menu_connection "Home:Net" uuid-second
    assert_fixed_count "a failed autoconnect change is reported" 1 'modify failed' "$ERROR_LOG"
    assert_empty_file "a failed autoconnect change shows no success" "$MESSAGE_LOG"

    reset_state; MODIFY_RC=1
    queue_menu "$icon_devices  $tr_mac_randomization  $icon_off" "$icon_close $tr_back"
    menu_connection "Home:Net" uuid-second
    assert_fixed_count "a failed MAC change is reported" 1 'modify failed' "$ERROR_LOG"

    reset_state; MAC_READBACK=permanent
    queue_menu "$icon_devices  $tr_mac_randomization  $icon_off" "$icon_close $tr_back"
    menu_connection "Home:Net" uuid-second
    assert_fixed_count "a MAC read-back mismatch is reported" 1 "$tr_mac_failed" "$ERROR_LOG"

    reset_state
    local -a duplicate_uuids=() duplicate_types=() duplicate_states=() duplicate_names=()
    nmcli_connection_rows duplicate_uuids duplicate_types duplicate_states duplicate_names
    assert_equal "the duplicate-name fixture keeps both identities" "2" "${#duplicate_uuids[@]}"
    assert_equal "the duplicate-name fixture preserves the shared label" "Home:Net" "${duplicate_names[1]}"
    queue_menu "$icon_check $tr_forget_connection_confirm"
    forget_connection "${duplicate_names[1]}" "${duplicate_uuids[1]}"
    assert_status "duplicate-name deletion succeeds" "0" "$?"
    assert_equal "duplicate-name deletion never falls back to the name" \
        "connection delete uuid uuid-second" "$(cat "$DELETE_LOG")"

    reset_state; ACTIVE_QUERY_RC=9; queue_menu Back; menu_connection "Home:Net" uuid-second
    assert_equal "an unknown profile state is reported as unavailable" "N/A" "$(cat "$MESSAGE_LOG")"
    assert_path_absent "an unknown profile state renders no disconnected menu" "$MENU_DIR/call1"
    assert_empty_file "an unknown profile state activates nothing" "$UP_LOG"
    assert_empty_file "an unknown profile state disconnects nothing" "$DOWN_LOG"

    reset_state; ACTIVE_QUERY_RC=9; queue_menu Back; menu_vpn_connection "Work VPN" uuid-wg wireguard
    assert_equal "an unknown WireGuard state is reported as unavailable" "N/A" "$(cat "$MESSAGE_LOG")"
    assert_path_absent "an unknown WireGuard state renders no disconnected menu" "$MENU_DIR/call1"
    assert_empty_file "an unknown WireGuard state activates nothing" "$UP_LOG"
    assert_empty_file "an unknown WireGuard state disconnects nothing" "$DOWN_LOG"

    reset_state; printf 'uuid-second\n' > "$ACTIVE_FILE"; DOWN_REMOVES=no
    disconnect_connection_profile uuid-second "Home:Net"
    assert_nonzero_status "a zero-exit still-active disconnect fails" "$?"
    assert_equal "a zero-exit still-active disconnect reports failure" "Failed to disconnect" "$(cat "$MESSAGE_LOG")"
    assert_equal "a zero-exit still-active disconnect keeps the UUID active" uuid-second "$(cat "$ACTIVE_FILE")"
    assert_empty_file "a zero-exit still-active disconnect sends no success" "$NOTIFY_LOG"
    reset_state; printf 'uuid-second\n' > "$ACTIVE_FILE"; DOWN_REMOVES=yes
    disconnect_connection_profile uuid-second "Home:Net"
    assert_status "an observed inactive disconnect succeeds" "0" "$?"
    assert_empty_file "an observed inactive disconnect clears the active UUID" "$ACTIVE_FILE"
    assert_equal "an observed inactive disconnect notifies success" \
        "Disconnected|Disconnected from 'Home:Net'" "$(cat "$NOTIFY_LOG")"

    reset_state; printf 'uuid-second\n' > "$ACTIVE_FILE"; ACTIVE_QUERY_RC=9
    disconnect_connection_profile uuid-second "Home:Net"
    assert_status "a failed post-down active query makes profile disconnect fail" "1" "$?"
    assert_equal "a failed post-down query still targets the requested profile" uuid-second "$(cat "$DOWN_LOG")"
    assert_equal "a failed post-down query reports not available" "N/A" "$(cat "$MESSAGE_LOG")"
    assert_empty_file "a failed post-down query sends no disconnect success" "$NOTIFY_LOG"

    reset_state; printf 'uuid-wg\n' > "$ACTIVE_FILE"
    queue_menu "$icon_plug  $tr_wireguard_enable_message  $icon_on" "$icon_close $tr_cancel" "$icon_close $tr_back"
    menu_vpn_connection "Work VPN" uuid-wg wireguard
    assert_out "the WireGuard disconnect confirmation puts Cancel first" "$icon_close $tr_cancel" \
        sed -n '1p' "$MENU_DIR/call2.stdin"
    assert_out "the WireGuard disconnect confirmation puts Disconnect second" "$icon_check $tr_disconnect_message" \
        sed -n '2p' "$MENU_DIR/call2.stdin"
    assert_empty_file "cancelling the WireGuard toggle sends no down command" "$DOWN_LOG"

    reset_state; printf 'uuid-wg\n' > "$ACTIVE_FILE"; DOWN_REMOVES=no
    queue_menu "$icon_plug  $tr_wireguard_enable_message  $icon_on" "$icon_check $tr_disconnect_message" "$icon_close $tr_back"
    menu_vpn_connection "Work VPN" uuid-wg wireguard
    assert_equal "the confirmed WireGuard toggle targets its UUID" uuid-wg "$(cat "$DOWN_LOG")"
    assert_equal "a zero-exit still-active WireGuard reports the observed state" "Still active" "$(cat "$ERROR_LOG")"
    assert_equal "a zero-exit still-active WireGuard remains active" uuid-wg "$(cat "$ACTIVE_FILE")"
    assert_fixed_count "the still-active WireGuard rerenders as on" 1 \
        "$icon_plug  $tr_wireguard_enable_message  $icon_on" "$MENU_DIR/call3.stdin"

    reset_state; printf 'uuid-wg\n' > "$ACTIVE_FILE"; DOWN_REMOVES=yes
    queue_menu "$icon_plug  $tr_wireguard_enable_message  $icon_on" "$icon_check $tr_disconnect_message" "$icon_close $tr_back"
    menu_vpn_connection "Work VPN" uuid-wg wireguard
    assert_empty_file "an observed inactive WireGuard clears the active UUID" "$ACTIVE_FILE"
    assert_empty_file "an observed inactive WireGuard reports no state error" "$ERROR_LOG"
    assert_fixed_count "the inactive WireGuard rerenders as off" 1 \
        "$icon_plug  $tr_wireguard_enable_message  $icon_off" "$MENU_DIR/call3.stdin"

    reset_state; UP_ADDS=no
    queue_menu "$icon_plug  $tr_wireguard_enable_message  $icon_off" "$icon_close $tr_back"
    menu_vpn_connection "Work VPN" uuid-wg wireguard
    assert_equal "the WireGuard activation targets its UUID" uuid-wg "$(cat "$UP_LOG")"
    assert_equal "a zero-exit inactive WireGuard reports the observed state" "Not active" "$(cat "$ERROR_LOG")"
    assert_empty_file "a zero-exit inactive WireGuard does not invent active state" "$ACTIVE_FILE"
    assert_fixed_count "the inactive WireGuard activation rerenders as off" 1 \
        "$icon_plug  $tr_wireguard_enable_message  $icon_off" "$MENU_DIR/call2.stdin"
}

test_domain_run "$@"
