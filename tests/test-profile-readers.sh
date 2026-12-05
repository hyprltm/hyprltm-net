#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare profile-rows wifi-identity profile-field-fallback profile-field-failures

fixture_values() {
    local entry
    for entry in "$@"; do printf -v "${entry%%=*}" '%s' "${entry#*=}"; done
}

test_case_profile_rows() {
    local mac name connection_rows_status
    local -a rows_uuids=() rows_types=() rows_states=() rows_names=()
    export NMCLI_CONNECTION_ROWS="$TEST_WORK/connections" NMCLI_ACTIVE_UUIDS="$TEST_WORK/active-uuids"
    export NMCLI_CONNECTION_RC=0
    export NMCLI_BDADDR_DIR="$TEST_WORK/bdaddr" NMCLI_BDADDR_RC=0
    export NMCLI_MODE_DIR="$TEST_WORK/mode" NMCLI_CALLS="$TEST_WORK/nmcli-calls"
    export NMCLI_UP_LOG="$TEST_WORK/up" NMCLI_UP_ADDS="yes" NMCLI_UP_RC="0" NMCLI_ACTIVE_RC="0"
    mkdir -p "$NMCLI_MODE_DIR" "$NMCLI_BDADDR_DIR"
    test_install_stub profile-readers/nmcli-rows nmcli
    test_load_function "$REPO_DIR/modules/core.sh" parse_bluetooth_device_line || return 1
    test_load_function "$REPO_DIR/modules/core.sh" find_bluetooth_profile_uuid || return 1
    source "$REPO_DIR/modules/lib.sh"
    source "$REPO_DIR/modules/profiles.sh"
    LANGUAGE= LC_ALL=C LANG=C test_load_ui_fixture
    fixture_values icon_close=CLOSE icon_saved=SAVED icon_wireless=WIFI icon_wireguard=WG \
        icon_ethernet=ETH icon_vpn=VPN icon_bluetooth=BT icon_config=CONFIG icon_refresh=R \
        tr_known_connections_message=Known saved_connections_menu_prompt=Saved vpn_menu_prompt=VPNs \
        tr_manage_wired_connections=ManageWired tr_no_saved_connections=NO_SAVED tr_back=Back \
        tr_wifi=Wi-Fi tr_wired=Wired tr_vpn_short=VPN tr_bt_label=Bluetooth \
        tr_connect_wired_connection=ConnectWired tr_no_saved_wired=NO_WIRED \
        tr_connecting_to=Connecting tr_please_wait='...' tr_try_again='Try Again' \
        tr_edit_password_message='Edit Password' tr_notice_connected_summary=CONNECTED \
        tr_notice_connected_body=ConnectedBody tr_notice_error_summary=ERROR tr_notice_error_body=ErrorBody \
        tr_not_available=N/A
    DO_EXIT=false
    MENU_STDIN="$TEST_WORK/menu-stdin" MENU_ARGV="$TEST_WORK/menu-argv" MENU_QUEUE="$TEST_WORK/menu-answers"
    MENU_COUNTER="$TEST_WORK/menu-counter"
    CONNECT_LOG="$TEST_WORK/connect" WG_LOG="$TEST_WORK/wireguard" INFO_LOG="$TEST_WORK/info"
    CAPTIVE_LOG="$TEST_WORK/captive" SEND_LOG="$TEST_WORK/send" ERROR_LOG="$TEST_WORK/error" MESSAGE_LOG="$TEST_WORK/message"
    display_menu() {
        printf '%s\n' "$@" > "$MENU_ARGV"
        cat > "$MENU_STDIN"
        printf 'x\n' >> "$MENU_COUNTER"
        test_queue_next "$MENU_QUEUE" || true
    }
    menu_connection() { printf '%s\n' "$1|$2" >> "$CONNECT_LOG"; DO_EXIT=true; }
    menu_vpn_connection() { printf '%s\n' "$1|$2|$3" >> "$WG_LOG"; DO_EXIT=true; }
    display_info_message() { printf '%s\n' "$1|$2" >> "$INFO_LOG"; }
    test_noop_spinner
    show_error_dialog() { printf '%s\n' "$1" >> "$ERROR_LOG"; }
    show_message() { printf '%s\n' "$1" >> "$MESSAGE_LOG"; }
    check_captive_portal() { printf '%s\n' "$1" >> "$CAPTIVE_LOG"; return 1; }
    send_notification() { printf '%s\n' "$1|$2" >> "$SEND_LOG"; }
    clear_logs() {
        test_reset_files "$CONNECT_LOG" "$WG_LOG" "$INFO_LOG" "$CAPTIVE_LOG" "$SEND_LOG" "$ERROR_LOG" "$MESSAGE_LOG" "$NMCLI_UP_LOG"
    }
    write_main_rows() {
        cp -- "$TESTS_DIR/data/profile-readers/connections.txt" "$NMCLI_CONNECTION_ROWS"
        printf 'infrastructure\n' > "$NMCLI_MODE_DIR/u-wifi-1"
        printf 'infrastructure\n' > "$NMCLI_MODE_DIR/u-wifi-2"
        printf 'ap\n' > "$NMCLI_MODE_DIR/u-wifi-ap"
        printf '%s\n' u-wifi-1 u-vpn-1 u-eth-1 > "$NMCLI_ACTIVE_UUIDS"
    }
    reset_menu() {
        test_queue_init "$MENU_QUEUE"
        test_queue_init "$MENU_COUNTER"
        test_queue_append "$MENU_QUEUE" "$@"
    }
    run_browser() {
        clear_logs; reset_menu "$1"; DO_EXIT=false
        menu_known_connections "$2"
    }
    activate_saved() {
        write_main_rows; clear_logs
        NMCLI_UP_ADDS="yes"; NMCLI_UP_RC="0"; NMCLI_ACTIVE_RC="0"
        case "$1" in inactive) NMCLI_UP_ADDS="no" ;; failed) NMCLI_UP_RC="1" ;; query-fail) NMCLI_ACTIVE_RC="9" ;; esac
        DO_EXIT=false
        connect_connection_profile u-wifi-2 "Home:Net"
        NMCLI_UP_ADDS="yes"; NMCLI_UP_RC="0"; NMCLI_ACTIVE_RC="0"
    }
    activate_wired() {
        write_main_rows; clear_logs; reset_menu "${2:-1}"
        NMCLI_UP_ADDS="yes"; NMCLI_UP_RC="0"
        case "$1" in inactive) NMCLI_UP_ADDS="no" ;; failed) NMCLI_UP_RC="1" ;; esac
        DO_EXIT=false
        menu_connect_wired_connection
        NMCLI_UP_ADDS="yes"; NMCLI_UP_RC="0"
    }
    run_wired_reply() {
        clear_logs; reset_menu "$1"; DO_EXIT=false
        menu_connect_wired_connection
    }

    write_main_rows
    printf 'garbage\n' >> "$NMCLI_CONNECTION_ROWS"
    nmcli_connection_rows rows_uuids rows_types rows_states rows_names
    connection_rows_status=$?
    assert_status "a malformed connection row fails the whole query" "2" "$connection_rows_status"
    assert_equal "every valid connection row is read" "10" "${#rows_uuids[@]}"
    assert_equal "rows before a malformed row remain available" "10" "${#rows_names[@]}"
    assert_equal "a colon inside a profile name stays in the last field" "Home:Net" "${rows_names[0]}"
    assert_equal "a backslash sequence in a name is untouched" 'Work\VPN' "${rows_names[3]}"
    assert_equal "an apostrophe in a name is untouched" "Abu al-Mu'tasim" "${rows_names[5]}"
    assert_equal "an active row carries its state" "activated" "${rows_states[0]}"
    assert_equal "an inactive row has an empty state" "" "${rows_states[1]}"
    assert_equal "the type column stays exact" "802-3-ethernet" "${rows_types[6]}"
    assert_equal "the second type spelling stays exact" "ethernet" "${rows_types[7]}"
    NMCLI_CONNECTION_RC=7
    rows_uuids=(stale) rows_types=(stale) rows_states=(stale) rows_names=(stale)
    nmcli_connection_rows rows_uuids rows_types rows_states rows_names
    connection_rows_status=$?
    assert_status "a failed connection query returns unknown" "2" "$connection_rows_status"
    assert_equal "a failed connection query clears UUIDs" "0" "${#rows_uuids[@]}"
    assert_equal "a failed connection query clears types" "0" "${#rows_types[@]}"
    assert_equal "a failed connection query clears states" "0" "${#rows_states[@]}"
    assert_equal "a failed connection query clears names" "0" "${#rows_names[@]}"
    NMCLI_CONNECTION_RC=0
    assert_command_status "an active uuid is reported active" "0" connection_is_active u-wifi-1
    connection_is_active u-wifi; assert_nonzero_status "a uuid prefix is not a match" "$?"
    connection_is_active u-wifi-1-extra; assert_nonzero_status "a longer uuid is not a match" "$?"
    test_reset_files "$NMCLI_ACTIVE_UUIDS"
    connection_is_active u-wifi-1; assert_nonzero_status "an empty active list reports nothing active" "$?"
    NMCLI_ACTIVE_RC=7
    connection_is_active u-wifi-1
    assert_status "a failed active query reports unknown state" "2" "$?"
    connection_is_inactive u-wifi-1
    assert_status "a failed active query is not proof of inactivity" "1" "$?"
    NMCLI_ACTIVE_RC=0
    write_main_rows

    printf 'AA:BB:CC:DD:EE:FF\n' > "$NMCLI_BDADDR_DIR/u-bt-1"
    assert_equal "a matching Bluetooth address resolves its profile" "u-bt-1" \
        "$(find_bluetooth_profile_uuid 'AA:BB:CC:DD:EE:FF')"
    find_bluetooth_profile_uuid '00:00:00:00:00:00'
    assert_status "a missing Bluetooth address is not found" "1" "$?"
    NMCLI_BDADDR_RC=7
    find_bluetooth_profile_uuid 'AA:BB:CC:DD:EE:FF'
    assert_status "a failed Bluetooth address query returns unknown" "2" "$?"
    NMCLI_BDADDR_RC=0

    activate_saved active
    assert_regex_count "an active saved profile joins the active list" 1 '^u-wifi-2$' "$NMCLI_ACTIVE_UUIDS"
    assert_equal "an active saved profile notifies success" "CONNECTED|ConnectedBody 'Home:Net'" "$(cat "$SEND_LOG")"
    assert_equal "an active saved profile sets the exit flag" "true" "$DO_EXIT"
    assert_empty_file "an active saved profile shows no error" "$ERROR_LOG"
    activate_saved inactive
    assert_regex_count "a zero-exit inactive saved profile stays inactive" 0 '^u-wifi-2$' "$NMCLI_ACTIVE_UUIDS"
    assert_empty_file "a zero-exit inactive saved profile skips the portal check" "$CAPTIVE_LOG"
    assert_regex_count "a zero-exit inactive saved profile sends no success" 0 '^CONNECTED\|' "$SEND_LOG"
    assert_equal "a zero-exit inactive saved profile keeps the menu open" "false" "$DO_EXIT"
    assert_equal "a zero-exit inactive saved profile follows the error path" \
        "$tr_notice_error_body 'Home:Net'" "$(cat "$ERROR_LOG")"
    activate_saved failed
    assert_equal "a failed saved-profile activation was attempted" "u-wifi-2" "$(cat "$NMCLI_UP_LOG")"
    assert_regex_count "a failed saved-profile activation sends no success" 0 '^CONNECTED\|' "$SEND_LOG"
    assert_equal "a failed saved-profile activation keeps the menu open" "false" "$DO_EXIT"
    assert_line_count "a failed saved-profile activation follows the error path" "1" "$ERROR_LOG"
    activate_saved query-fail
    assert_equal "an unknown saved-profile state reports not available" "N/A" "$(cat "$MESSAGE_LOG")"
    assert_regex_count "an unknown saved-profile state sends no success" 0 '^CONNECTED\|' "$SEND_LOG"
    assert_equal "an unknown saved-profile state keeps the menu open" "false" "$DO_EXIT"

    write_main_rows; run_browser 1 wifi
    assert_line_count "the wifi list skips the access point profile" "3" "$MENU_STDIN"
    assert_fixed_count "an access point profile is not offered" "0" 'Cafe AP' "$MENU_STDIN"
    assert_equal "the first wifi row is the wireless icon and the raw name" "WIFI  Home:Net (Connected)" "$(sed -n '1p' "$MENU_STDIN")"
    assert_equal "the last wifi row is Back" "CLOSE Back" "$(sed -n '$p' "$MENU_STDIN")"
    assert_equal "the second duplicate name maps to the second uuid" "Home:Net|u-wifi-2" "$(cat "$CONNECT_LOG")"
    write_main_rows; run_browser 0 wifi
    assert_equal "the first duplicate name maps to the first uuid" "Home:Net|u-wifi-1" "$(cat "$CONNECT_LOG")"
    write_main_rows; run_browser 2 wifi
    assert_empty_file "the Back row closes the wifi list" "$CONNECT_LOG"
    write_main_rows; run_browser "" wifi
    assert_empty_file "a dismissed menu closes the wifi list" "$CONNECT_LOG"
    write_main_rows; run_browser 3 wifi
    assert_empty_file "a row past the list closes the wifi list" "$CONNECT_LOG"

    printf '%s\n' 'u-wifi-1:802-11-wireless::Home:Net' 'u-wifi-mesh:802-11-wireless::Home:Net' > "$NMCLI_CONNECTION_ROWS"
    printf 'infrastructure\n' > "$NMCLI_MODE_DIR/u-wifi-1"
    printf 'mesh\n' > "$NMCLI_MODE_DIR/u-wifi-mesh"
    run_browser "" wifi
    assert_line_count "an unsupported Wi-Fi profile is skipped" 2 "$MENU_STDIN"
    assert_equal "the supported Wi-Fi profile remains" "WIFI  Home:Net" "$(sed -n '1p' "$MENU_STDIN")"
    run_browser "" all
    assert_line_count "the all list skips an unsupported Wi-Fi profile" 2 "$MENU_STDIN"
    assert_equal "the all list keeps the supported Wi-Fi profile" "WIFI  Home:Net (Wi-Fi)" "$(sed -n '1p' "$MENU_STDIN")"
    assert_empty_file "the all list does not abort on the unsupported profile" "$MESSAGE_LOG"

    write_main_rows; run_browser "" all
    assert_line_count "the all list keeps eight profiles" "9" "$MENU_STDIN"
    assert_equal "the all list labels a wireless profile with its type" "WIFI  Home:Net (Wi-Fi) (Connected)" "$(sed -n '1p' "$MENU_STDIN")"
    assert_equal "the all list labels a wireguard profile with its type" 'VPN  Work\VPN (VPN)' "$(sed -n '3p' "$MENU_STDIN")"
    assert_equal "the all list keeps the apostrophe in a vpn name" "VPN  Abu al-Mu'tasim (VPN)" "$(sed -n '5p' "$MENU_STDIN")"
    assert_equal "the all list labels a wired profile with its type" "ETH  Wired:1 (Wired) (Connected)" "$(sed -n '6p' "$MENU_STDIN")"
    assert_equal "the all list keeps both wired type spellings" "ETH  Wired duplicate (Wired)" "$(sed -n '7p' "$MENU_STDIN")"
    assert_equal "the all list labels a bluetooth profile with its type" "BT  Phone (Bluetooth)" "$(sed -n '8p' "$MENU_STDIN")"
    assert_fixed_count "the all list skips the loopback profile" "0" 'loopback' "$MENU_STDIN"
    assert_fixed_count "the all list skips the access point profile" "0" 'Cafe AP' "$MENU_STDIN"
    assert_equal "the all list ends with Back" "CLOSE Back" "$(sed -n '$p' "$MENU_STDIN")"
    write_main_rows; run_browser 2 all
    assert_equal "the all list routes a VPN row to the VPN menu" 'Work\VPN|u-wg-1|wireguard' "$(cat "$WG_LOG")"
    reset_menu ""; rename_connection u-wifi-1 >/dev/null
    assert_status "cancelling rename returns a cancel status" "2" "$?"

    write_main_rows; run_browser 0 vpn
    assert_line_count "the VPN filter offers every saved VPN" "4" "$MENU_STDIN"
    assert_equal "the VPN filter keeps the raw WireGuard name" 'WG  Work\VPN' "$(sed -n '1p' "$MENU_STDIN")"
    assert_equal "the VPN filter includes an OpenVPN profile" 'VPN  Office VPN (Connected)' "$(sed -n '2p' "$MENU_STDIN")"
    assert_equal "the VPN filter includes the second OpenVPN profile" "VPN  Abu al-Mu'tasim" "$(sed -n '3p' "$MENU_STDIN")"
    assert_equal "a WireGuard row maps to its uuid and type" 'Work\VPN|u-wg-1|wireguard' "$(cat "$WG_LOG")"
    write_main_rows; run_browser 1 vpn
    assert_equal "an OpenVPN row maps to its uuid and type" 'Office VPN|u-vpn-1|vpn' "$(cat "$WG_LOG")"
    write_main_rows; run_browser "" ethernet
    assert_line_count "the wired filter keeps both type spellings" "3" "$MENU_STDIN"
    assert_equal "the wired filter keeps the colon in a name" "ETH  Wired:1 (Connected)" "$(sed -n '1p' "$MENU_STDIN")"
    assert_equal "the wired filter keeps a duplicate name" "ETH  Wired duplicate" "$(sed -n '2p' "$MENU_STDIN")"
    printf 'u-loop-1:loopback::lo\n' > "$NMCLI_CONNECTION_ROWS"; run_browser "" wifi
    assert_equal "an empty filter shows the info message" "NO_SAVED|Known" "$(cat "$INFO_LOG")"
    assert_line_count "an empty filter opens no menu" "0" "$MENU_COUNTER"

    activate_wired active 1
    assert_equal "the second wired row maps to its uuid" "u-eth-2" "$(cat "$NMCLI_UP_LOG")"
    assert_equal "the raw name reaches the captive portal check" "Wired duplicate" "$(cat "$CAPTIVE_LOG")"
    assert_equal "the connected notice names the raw profile" "CONNECTED|ConnectedBody 'Wired duplicate'" "$(cat "$SEND_LOG")"
    assert_equal "a successful wired connect sets the exit flag" "true" "$DO_EXIT"
    activate_wired inactive 1
    assert_equal "a zero-exit inactive wired profile was activated" "u-eth-2" "$(cat "$NMCLI_UP_LOG")"
    assert_empty_file "a zero-exit inactive wired profile skips the portal check" "$CAPTIVE_LOG"
    assert_regex_count "a zero-exit inactive wired profile sends no success" 0 '^CONNECTED\|' "$SEND_LOG"
    assert_equal "a zero-exit inactive wired profile reports an error" \
        "$tr_notice_error_summary|$tr_notice_error_body 'Wired duplicate'" "$(cat "$SEND_LOG")"
    assert_equal "a zero-exit inactive wired profile keeps the menu open" "false" "$DO_EXIT"
    activate_wired failed 1
    assert_empty_file "a failed wired activation skips the portal check" "$CAPTIVE_LOG"
    assert_regex_count "a failed wired activation sends no success" 0 '^CONNECTED\|' "$SEND_LOG"
    assert_equal "a failed wired activation reports an error" \
        "$tr_notice_error_summary|$tr_notice_error_body 'Wired duplicate'" "$(cat "$SEND_LOG")"
    assert_equal "a failed wired activation keeps the menu open" "false" "$DO_EXIT"
    run_wired_reply 0
    assert_equal "the first wired row maps to its uuid" "u-eth-1" "$(cat "$NMCLI_UP_LOG")"
    assert_equal "a colon in the wired name survives to the portal check" "Wired:1" "$(cat "$CAPTIVE_LOG")"
    run_wired_reply 2
    assert_empty_file "the Back row connects nothing" "$NMCLI_UP_LOG"
    assert_equal "the Back row leaves the exit flag clear" "false" "$DO_EXIT"
    run_wired_reply "x"
    assert_empty_file "a word connects nothing" "$NMCLI_UP_LOG"
    printf 'u-wifi-1:802-11-wireless:activated:Home:Net\n' > "$NMCLI_CONNECTION_ROWS"
    run_wired_reply ""
    assert_equal "an empty wired list shows the info message" "NO_WIRED|ConnectWired" "$(cat "$INFO_LOG")"
    assert_line_count "an empty wired list opens no menu" "0" "$MENU_COUNTER"

    mac=""; name=""
    assert_command_status "a device line is accepted" "0" parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF Pixel 9" mac name
    assert_equal "the address and the name are split" "AA:BB:CC:DD:EE:FF|Pixel 9" "$mac|$name"
    parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF Pixel  9 Pro" mac name
    assert_equal "a double space inside the name is preserved" "Pixel  9 Pro" "$name"
    parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF Device Name" mac name
    assert_equal "the word Device inside the name is preserved" "Device Name" "$name"
    parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF John's Phone" mac name
    assert_equal "an apostrophe is preserved" "John's Phone" "$name"
    parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF Phone  " mac name
    assert_equal "a trailing space is preserved" "Phone  " "$name"
    assert_command_status "a device without a name is accepted" "0" parse_bluetooth_device_line "Device AA:BB:CC:DD:EE:FF" mac name
    assert_equal "the missing name is empty" "AA:BB:CC:DD:EE:FF|" "$mac|$name"
    parse_bluetooth_device_line "AA:BB:CC:DD:EE:FF Pixel 9" mac name
    assert_nonzero_status "a line without the Device prefix is rejected" "$?"
    parse_bluetooth_device_line "Device " mac name
    assert_nonzero_status "a line without an address is rejected" "$?"
}

test_case_wifi_identity() {
    local duplicate_output duplicate_status failure_output failure_status
    export NMCLI_CONNECTION_ROWS="$TEST_WORK/connections" NMCLI_ACTIVE_ROWS="$TEST_WORK/active-rows"
    export NMCLI_SSID_DIR="$TEST_WORK/ssid" NMCLI_MODE_DIR="$TEST_WORK/mode" NMCLI_CALLS="$TEST_WORK/nmcli-calls"
    mkdir -p "$NMCLI_SSID_DIR" "$NMCLI_MODE_DIR"
    test_install_stub profile-readers/nmcli-rows nmcli
    cp -- "$TESTS_DIR/data/profile-readers/station-and-ap.txt" "$NMCLI_CONNECTION_ROWS"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-ap"; printf 'ap\n' > "$NMCLI_MODE_DIR/uuid-ap"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-station"; printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-station"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-station-two"; printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-station-two"
    printf '%s\n' 'uuid-decoy:ethernet:wlan0' 'uuid-ap:802-11-wireless:wlan0' \
        'uuid-station:802-11-wireless:wlan0' 'uuid-other:802-11-wireless:wlan1' > "$NMCLI_ACTIVE_ROWS"
    source "$REPO_DIR/modules/lib.sh"
    source "$REPO_DIR/modules/wifi.sh"
    test_load_functions "$REPO_DIR/modules/core.sh" \
        find_profile_uuid find_wifi_profile_uuid find_hotspot_profile_uuid || return 1

    assert_command_output "the station finder skips the same-SSID access point" uuid-station \
        find_wifi_profile_uuid 'Same:5G'
    _wifi_profile_modes=()
    assert_command_output "the hotspot finder selects the same-SSID access point" uuid-ap \
        find_hotspot_profile_uuid 'Same:5G'
    printf '%s\n' 'uuid-mesh:wifi::Same:5G' 'uuid-station:wifi::Same:5G' > "$NMCLI_CONNECTION_ROWS"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-mesh"; printf 'mesh\n' > "$NMCLI_MODE_DIR/uuid-mesh"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-station"; printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-station"
    assert_command_output "a supported station wins over an unsupported mesh profile" uuid-station \
        find_wifi_profile_uuid 'Same:5G'
    printf '%s\n' 'uuid-mesh:wifi::MeshOnly' > "$NMCLI_CONNECTION_ROWS"
    printf 'MeshOnly\n' > "$NMCLI_SSID_DIR/uuid-mesh"; printf 'mesh\n' > "$NMCLI_MODE_DIR/uuid-mesh"
    failure_output=$(find_wifi_profile_uuid 'MeshOnly'); failure_status=$?
    assert_status "an unsupported-only match reports status 4" "4" "$failure_status"
    assert_equal "an unsupported-only match prints no UUID" "" "$failure_output"
    cp -- "$TESTS_DIR/data/profile-readers/duplicate-ssid.txt" "$NMCLI_CONNECTION_ROWS"
    duplicate_output=$(find_wifi_profile_uuid 'Same:5G')
    duplicate_status=$?
    assert_status "duplicate station profiles make the SSID ambiguous" "2" "$duplicate_status"
    assert_equal "an ambiguous station lookup prints no UUID" "" "$duplicate_output"
    export NMCLI_CONNECTION_RC=7
    failure_output=$(find_wifi_profile_uuid 'Same:5G')
    failure_status=$?
    assert_status "a failed connection list query makes the lookup unavailable" "3" "$failure_status"
    assert_equal "a failed connection list query prints no UUID" "" "$failure_output"
    unset NMCLI_CONNECTION_RC
    printf '%s\n' 'uuid-match:wifi::Same:5G' 'uuid-broken:wifi::Other' > "$NMCLI_CONNECTION_ROWS"
    printf 'Same:5G\n' > "$NMCLI_SSID_DIR/uuid-match"; printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-match"
    printf 'Other\n' > "$NMCLI_SSID_DIR/uuid-broken"; printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-broken"
    export NMCLI_FAIL_UUID=uuid-broken
    failure_output=$(find_profile_uuid 'Same:5G' station)
    failure_status=$?
    assert_status "a failed candidate field query makes the lookup unavailable" "3" "$failure_status"
    assert_equal "a failed candidate field query prints no UUID" "" "$failure_output"
    unset NMCLI_FAIL_UUID
    assert_command_output "the active finder ignores a non-Wi-Fi row on the requested device" uuid-ap \
        find_active_wifi_uuid wlan0
    assert_command_output "the active finder keeps the first Wi-Fi identity without a device filter" uuid-ap \
        find_active_wifi_uuid
    assert_command_output "the active finder selects another adapter by exact device" uuid-other \
        find_active_wifi_uuid wlan1
    find_active_wifi_uuid wlan2 > /dev/null
    assert_nonzero_status "the active finder rejects an absent device" "$?"
}

test_case_profile_field_fallback() {
    export NMCLI_SSID_DIR="$TEST_WORK/ssid" NMCLI_MODE_DIR="$TEST_WORK/mode" NMCLI_CALLS="$TEST_WORK/nmcli-calls"
    mkdir -p "$NMCLI_SSID_DIR" "$NMCLI_MODE_DIR"
    test_install_stub profile-readers/nmcli-rows nmcli
    source "$REPO_DIR/modules/lib.sh"
    printf 'Cafe:5G\\Net\n' > "$NMCLI_SSID_DIR/uuid-legacy"
    printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-legacy"
    export NMCLI_LEGACY=1
    ssid=stale mode=stale
    nmcli_wifi_profile_fields uuid-legacy ssid mode
    assert_equal "the legacy fallback preserves the SSID" 'Cafe:5G\Net' "$ssid"
    assert_equal "the legacy fallback reads the mode" infrastructure "$mode"
    assert_fixed_count "the legacy fallback attempts the paired query once" 1 \
        '-t -f 802-11-wireless.ssid,802-11-wireless.mode' "$NMCLI_CALLS"
    assert_fixed_count "the legacy fallback queries the SSID once" 1 \
        '-g 802-11-wireless.ssid' "$NMCLI_CALLS"
    assert_fixed_count "the legacy fallback queries the mode once" 1 \
        '-g 802-11-wireless.mode' "$NMCLI_CALLS"
    assert_line_count "the legacy fallback costs exactly three nmcli calls" 3 "$NMCLI_CALLS"
    assert_equal "the legacy fallback warms the mode memo" infrastructure "${_wifi_profile_modes[uuid-legacy]}"
    mode=""
    wifi_profile_mode uuid-legacy mode
    assert_equal "the memoized legacy mode avoids another query" infrastructure "$mode"
    assert_line_count "the memoized legacy mode keeps the three-call cost" 3 "$NMCLI_CALLS"
}

test_case_profile_field_failures() {
    local field_ssid field_mode field_status invalid_mode
    export NMCLI_SSID_DIR="$TEST_WORK/ssid" NMCLI_MODE_DIR="$TEST_WORK/mode" NMCLI_CALLS="$TEST_WORK/nmcli-calls"
    export NMCLI_PAIR_RC=0 NMCLI_SSID_RC=0 NMCLI_MODE_RC=0
    mkdir -p "$NMCLI_SSID_DIR" "$NMCLI_MODE_DIR"
    test_install_stub profile-readers/nmcli-rows nmcli
    source "$REPO_DIR/modules/lib.sh"
    printf 'Cafe:5G\n' > "$NMCLI_SSID_DIR/uuid-fields"
    printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-fields"
    _wifi_profile_modes=()

    NMCLI_PAIR_RC=7
    field_ssid=stale field_mode=stale
    nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
    field_status=$?
    assert_status "a rejected paired query falls back to single-property reads" "0" "$field_status"
    assert_equal "the fallback SSID survives a rejected paired query" 'Cafe:5G' "$field_ssid"
    assert_equal "the fallback mode survives a rejected paired query" infrastructure "$field_mode"

    NMCLI_PAIR_RC=7 NMCLI_SSID_RC=7
    field_ssid=stale field_mode=stale
    nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
    field_status=$?
    assert_status "a failed SSID property query returns unknown" "2" "$field_status"
    assert_equal "a failed SSID property query clears the SSID" "" "$field_ssid"
    assert_equal "a failed SSID property query leaves the mode empty" "" "$field_mode"

    NMCLI_SSID_RC=0 NMCLI_MODE_RC=7
    field_ssid=stale field_mode=stale
    nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
    field_status=$?
    assert_status "a failed mode property query returns unknown" "2" "$field_status"
    assert_equal "a successful SSID query is kept when the mode query fails" 'Cafe:5G' "$field_ssid"
    assert_equal "a failed mode property query clears the mode" "" "$field_mode"

    NMCLI_MODE_RC=0
    for invalid_mode in mesh adhoc unknown ''; do
        printf '%s\n' "$invalid_mode" > "$NMCLI_MODE_DIR/uuid-fields"
        _wifi_profile_modes=()
        nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
        field_status=$?
        assert_status "Wi-Fi fields keep the raw mode [$invalid_mode]" "0" "$field_status"
        assert_equal "Wi-Fi fields return the raw mode [$invalid_mode]" "$invalid_mode" "$field_mode"
        assert_equal "Wi-Fi mode [$invalid_mode] is not cached" "" "${_wifi_profile_modes[uuid-fields]-}"
        _wifi_profile_modes=()
        wifi_profile_mode uuid-fields field_mode
        field_status=$?
        assert_status "wifi_profile_mode reports an unsupported mode [$invalid_mode]" "3" "$field_status"
        assert_equal "wifi_profile_mode returns the raw mode [$invalid_mode]" "$invalid_mode" "$field_mode"
    done

    printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-fields"
    _wifi_profile_modes=()
    wifi_profile_mode uuid-fields field_mode
    assert_status "wifi_profile_mode accepts infrastructure" "0" "$?"
    assert_equal "wifi_profile_mode returns infrastructure" "infrastructure" "$field_mode"
    NMCLI_MODE_RC=7
    _wifi_profile_modes=()
    wifi_profile_mode uuid-fields field_mode
    assert_status "wifi_profile_mode reports a query failure" "2" "$?"
    assert_equal "wifi_profile_mode clears the mode on a query failure" "" "$field_mode"
    NMCLI_MODE_RC=0

    printf 'ap\n' > "$NMCLI_MODE_DIR/uuid-fields"
    nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
    field_status=$?
    assert_status "an access-point mode is accepted" "0" "$field_status"
    assert_equal "the access-point mode reaches the caller" ap "$field_mode"
    assert_equal "the access-point mode is cached" ap "${_wifi_profile_modes[uuid-fields]-}"
    printf 'infrastructure\n' > "$NMCLI_MODE_DIR/uuid-fields"
    nmcli_wifi_profile_fields uuid-fields field_ssid field_mode
    field_status=$?
    assert_status "an infrastructure mode is accepted" "0" "$field_status"
    assert_equal "the infrastructure mode reaches the caller" infrastructure "$field_mode"
}

test_domain_run "$@"
