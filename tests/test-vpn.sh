#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare vpn-import vpn-menu

eq() { assert_equal "$@"; }
has() { assert_fixed_count "$1" 1 "$2" "$3"; }
no() { assert_fixed_count "$1" 0 "$2" "$3"; }
rows() { assert_regex_count "$@"; }
empty() { assert_empty_file "$@"; }
contains() { assert_literal_line_substring "$@"; }
lacks() { assert_lacks_literal_line "$@"; }
next_count() { test_increment "$1"; cat "$1"; }
menu_setup() { mkdir -p "$MENU_DIR"; menu_reset; }
menu_reset() {
    test_reset_files "$MENU_LOG" "$MENU_QUEUE"; rm -f "$MENU_DIR"/call*
    printf '0\n' > "$MENU_COUNT"; test_queue_init "$MENU_QUEUE"; test_queue_append "$MENU_QUEUE" "$@"
}
menu_capture() {
    local rows_text number; rows_text=$(cat); number=$(next_count "$MENU_COUNT")
    printf '%s\n' "$rows_text" > "$MENU_DIR/call$number"; printf '%s\n' "$1" >> "$MENU_LOG"; MENU_ROWS="$rows_text"
}
menu_reply() { test_queue_next "$MENU_QUEUE" 2>/dev/null || true; }

test_case_vpn_import() {
    local UUID_FILE="$TEST_WORK/uuids" NMCLI_LOG="$TEST_WORK/nmcli" NOTIFY_LOG="$TEST_WORK/notify" REPLY_QUEUE="$TEST_WORK/replies"
    local PREEXISTING_FILE="$TESTS_DIR/data/vpn/preexisting-uuids.txt"
    IMPORT_MODE=ok; UUID_QUERY_MODE=ok; MODIFY_MODE=ok; DELETE_MODE=ok
    NEW_UUID="11111111-2222-3333-4444-555555555555"; OTHER_UUID="22222222-3333-4444-5555-666666666666"
    IMPORT_OUTPUT_UUID="$NEW_UUID"; REPLY_TEXT=""
    tr_import_vpn_prompt="VPN file" tr_notice_import_error_summary="Import failed" tr_notice_import_success_summary="Imported"
    tr_notice_import_success_body="The profile was imported" tr_notice_import_error_body="The profile could not be imported"
    tr_notice_file_not_found_body="File not found" tr_notice_unknown_vpn_type_body="Unknown VPN type" tr_vpn_no_openvpn="OpenVPN plugin missing"
    tr_vpn_import_leftover="Imported profile remains after failed rollback"
    tr_vpn_import_unidentified="Imported profile remains because its new UUID could not be identified"
    display_menu() { cat >/dev/null; test_queue_next "$REPLY_QUEUE" 2>/dev/null || true; }
    send_notification() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}" >> "$NOTIFY_LOG"; }
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"; local uuid
        case "$*" in
            *"-t -f UUID connection show"*) local query_count=0
                [ -f "$TEST_WORK/uuid-query-count" ] && query_count=$(cat "$TEST_WORK/uuid-query-count")
                query_count=$((query_count + 1)); printf '%s\n' "$query_count" > "$TEST_WORK/uuid-query-count"
                if { [ "$UUID_QUERY_MODE" = pre-fail ] && [ "$query_count" -eq 1 ]; } ||
                   { [ "$UUID_QUERY_MODE" = post-fail ] && [ "$query_count" -eq 2 ]; }; then return 1; fi
                cat "$UUID_FILE" ;;
            *"connection import"*) if [ "$IMPORT_MODE" = fail ]; then printf 'Erreur : impossible d importer le fichier.\n' >&2; return 8; fi
                case "$IMPORT_MODE" in
                    no-new-uuid) ;;
                    multi-new) printf '%s\n' "$NEW_UUID" "$OTHER_UUID" >> "$UUID_FILE" ;;
                    *) printf '%s\n' "$NEW_UUID" >> "$UUID_FILE" ;;
                esac
                if [ "$IMPORT_OUTPUT_UUID" = EMPTY ]; then printf 'Connection saved.\n'
                else printf "Connection 'fixture' (%s) saved.\n" "$IMPORT_OUTPUT_UUID"; fi ;;
            *"connection modify"*) if [ "$MODIFY_MODE" = fail ]; then printf 'modify failed\n' >&2; return 1; fi ;;
            *"connection delete uuid "*) uuid="${*: -1}"
                if [ "$DELETE_MODE" = fail ]; then printf 'delete failed\n' >&2; return 1; fi
                grep -vxF -- "$uuid" "$UUID_FILE" > "$UUID_FILE.tmp" || true; mv "$UUID_FILE.tmp" "$UUID_FILE" ;;
        esac; return 0
    }
    VPN_PLUGIN=yes; vpn_plugin_available() { [ "$VPN_PLUGIN" = yes ]; }
    test_load_functions "$REPO_DIR/modules/vpn.sh" vpn_uuid_set vpn_uuid_from_output vpn_select_import_uuid vpn_delete_imported_uuid import_vpn
    reset_case() {
        test_reset_files "$NMCLI_LOG" "$NOTIFY_LOG" "$TEST_WORK/uuid-query-count" "$REPLY_QUEUE"
        cp "$PREEXISTING_FILE" "$UUID_FILE"
        IMPORT_MODE=ok; UUID_QUERY_MODE=ok; MODIFY_MODE=ok; DELETE_MODE=ok; IMPORT_OUTPUT_UUID="$NEW_UUID"; REPLY_TEXT=""; VPN_PLUGIN=yes
        test_queue_init "$REPLY_QUEUE"
    }
    set_reply() {
        case "$1" in HOME/*) REPLY_TEXT="$HOME/${1#HOME/}" ;; WORK/*) REPLY_TEXT="$TEST_WORK/${1#WORK/}" ;; EMPTY) REPLY_TEXT="" ;; *) REPLY_TEXT="$1" ;; esac
        test_queue_init "$REPLY_QUEUE"; test_queue_append "$REPLY_QUEUE" "$REPLY_TEXT"
    }
    assert_preexisting_preserved() {
        eq "pre-existing profile one is preserved" 1 "$(grep -cxF aaaaaaaa-0000-0000-0000-000000000001 "$UUID_FILE")"
        eq "pre-existing profile two is preserved" 1 "$(grep -cxF aaaaaaaa-0000-0000-0000-000000000002 "$UUID_FILE")"
    }
    run_import() {
        local scenario="$1" file="$2" reply="$3" output_token="$8" delete_mode="$9"
        local expected_summary="${10}" expected_body="${11}" expected_type="${12}" leftover_body
        reset_case; IMPORT_MODE="$4"; UUID_QUERY_MODE="$5"; MODIFY_MODE="$6"; VPN_PLUGIN="$7"; DELETE_MODE="$delete_mode"
        case "$output_token" in NEW) IMPORT_OUTPUT_UUID="$NEW_UUID" ;; OTHER) IMPORT_OUTPUT_UUID="$OTHER_UUID" ;; EMPTY) IMPORT_OUTPUT_UUID="" ;; esac
        if [ "$file" != - ]; then
            case "$file" in HOME/*) file="$HOME/${file#HOME/}" ;; WORK/*) file="$TEST_WORK/${file#WORK/}" ;; esac
            if [ "$scenario" = unknown ]; then printf 'text\n' > "$file"; else printf 'fixture-profile\n' > "$file"; fi
        fi
        set_reply "$reply"; import_vpn
        case "$scenario" in
            success) contains "the tilde is expanded from HOME" "file $HOME/wg0.conf" "$NMCLI_LOG"
                contains "the import runs under a fixed locale" 'connection import type wireguard file' "$NMCLI_LOG"
                contains "the new profile gets autoconnect no" "connection modify uuid $NEW_UUID connection.autoconnect no" "$NMCLI_LOG"
                contains "a localized success message still leads to the success path" 'Imported|The profile was imported|' "$NOTIFY_LOG" ;;
            output-fallback) contains "import output identifies an unchanged UUID set" "connection modify uuid $NEW_UUID connection.autoconnect no" "$NMCLI_LOG"
                contains "import output fallback reports success" 'Imported|The profile was imported|' "$NOTIFY_LOG"; assert_preexisting_preserved ;;
            import-fail) contains "a failed import reports the error" "$expected_summary|$tr_notice_import_error_body" "$NOTIFY_LOG"
                contains "a failed import carries the nmcli text" "$expected_body|$expected_type" "$NOTIFY_LOG"
                no "a failed import modifies nothing" 'connection modify' "$NMCLI_LOG"; assert_byte_equal "a failed import preserves every profile" "$PREEXISTING_FILE" "$UUID_FILE" ;;
            pre-fail) contains "a failed pre-import UUID query reports failure" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"
                no "a failed pre-import UUID query starts no import" 'connection import' "$NMCLI_LOG"; no "a failed pre-import UUID query modifies nothing" 'connection modify' "$NMCLI_LOG" ;;
            post-fail) contains "a failed post-import UUID query reports failure" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"
                no "a failed post-import UUID query modifies nothing" 'connection modify' "$NMCLI_LOG"
                has "post-import failure deletes only the known new UUID" "connection delete uuid $NEW_UUID" "$NMCLI_LOG"
                no "post-import rollback never deletes by name" 'connection delete id' "$NMCLI_LOG"
                assert_byte_equal "post-import rollback preserves pre-existing profiles" "$PREEXISTING_FILE" "$UUID_FILE" ;;
            post-fail-unknown) leftover_body="$tr_notice_import_error_body ($tr_vpn_import_unidentified)"
                contains "an unidentified post-import profile reports the leftover" "$leftover_body|$expected_type" "$NOTIFY_LOG"
                no "an unidentified post-import profile modifies nothing" 'connection modify' "$NMCLI_LOG"
                no "an unidentified post-import profile deletes nothing" 'connection delete' "$NMCLI_LOG"
                assert_preexisting_preserved; eq "an unidentified post-import profile remains" 1 "$(grep -cxF "$NEW_UUID" "$UUID_FILE")" ;;
            modify-fail) contains "a failed autoconnect update reports failure" "$expected_body|$expected_type" "$NOTIFY_LOG"
                no "a failed autoconnect update sends no success notification" 'Imported|' "$NOTIFY_LOG"
                has "autoconnect failure deletes only the known new UUID" "connection delete uuid $NEW_UUID" "$NMCLI_LOG"
                no "autoconnect rollback never deletes by name" 'connection delete id' "$NMCLI_LOG"
                assert_byte_equal "autoconnect rollback preserves pre-existing profiles" "$PREEXISTING_FILE" "$UUID_FILE" ;;
            modify-fail-cleanup-fail) leftover_body="$tr_notice_import_error_body ($tr_vpn_import_leftover: delete failed)"
                contains "a failed rollback reports the leftover" "$leftover_body|$expected_type" "$NOTIFY_LOG"
                no "a failed rollback sends no success notification" 'Imported|' "$NOTIFY_LOG"
                has "a failed rollback targets only the known new UUID" "connection delete uuid $NEW_UUID" "$NMCLI_LOG"
                assert_preexisting_preserved; eq "a failed rollback leaves the new profile" 1 "$(grep -cxF "$NEW_UUID" "$UUID_FILE")" ;;
            ambiguous) leftover_body="$tr_notice_import_error_body ($tr_vpn_import_unidentified)"
                contains "an ambiguous UUID set reports the leftover" "$leftover_body|$expected_type" "$NOTIFY_LOG"
                no "an ambiguous UUID set modifies nothing" 'connection modify' "$NMCLI_LOG"; no "an ambiguous UUID set deletes nothing" 'connection delete' "$NMCLI_LOG"
                assert_preexisting_preserved; eq "an ambiguous UUID set keeps the first new profile" 1 "$(grep -cxF "$NEW_UUID" "$UUID_FILE")"
                eq "an ambiguous UUID set keeps the second new profile" 1 "$(grep -cxF "$OTHER_UUID" "$UUID_FILE")" ;;
            ambiguous-output) contains "import output disambiguates multiple new UUIDs" "connection modify uuid $NEW_UUID connection.autoconnect no" "$NMCLI_LOG"
                no "a disambiguated import deletes nothing" 'connection delete' "$NMCLI_LOG"; assert_preexisting_preserved ;;
            unknown) contains "an unknown extension is refused" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"; no "an unknown extension imports nothing" 'connection import' "$NMCLI_LOG" ;;
            plugin-missing) contains "a missing OpenVPN plugin names the package" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"; no "a missing OpenVPN plugin starts no import" 'connection import' "$NMCLI_LOG" ;;
            openvpn-success) contains "an installed OpenVPN plugin lets the import run" "connection import type openvpn file $HOME/home.ovpn" "$NMCLI_LOG" ;;
            missing) contains "a missing file reports file not found" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"; no "a missing file starts no import" 'connection import' "$NMCLI_LOG" ;;
            bare-tilde) contains "a bare tilde resolves to the home directory and is not a file" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG" ;;
            user-tilde) contains "a user tilde is not rewritten into a home path" "$expected_summary|$expected_body|$expected_type" "$NOTIFY_LOG"; no "a user tilde starts no import" 'connection import' "$NMCLI_LOG" ;;
            cancel) eq "cancelling the prompt does nothing" 0 "$(test_count_lines "$NMCLI_LOG")" ;;
        esac
    }
    while IFS='|' read -r scenario file reply import_mode uuid_mode modify_mode plugin output_uuid delete_mode expected_summary expected_body expected_type; do
        run_import "$scenario" "$file" "$reply" "$import_mode" "$uuid_mode" "$modify_mode" "$plugin" "$output_uuid" "$delete_mode" "$expected_summary" "$expected_body" "$expected_type"
    done < "$TESTS_DIR/data/vpn/imports.txt"
}

test_case_vpn_menu() {
    source "$REPO_DIR/modules/lib.sh"; test_load_ui_fixture; icon_vpn=VPN icon_close=CLOSE icon_check=CHECK
    export LC_ALL=C.UTF-8
    local NOTIFY_LOG="$TEST_WORK/notify" DIALOG_LOG="$TEST_WORK/dialog" INFO_LOG="$TEST_WORK/info" NMCLI_LOG="$TEST_WORK/nmcli"
    local MENU_LOG="$TEST_WORK/menu.log" MENU_DIR="$TEST_WORK/menu" MENU_COUNT="$TEST_WORK/counter" MENU_QUEUE="$TEST_WORK/replies"
    local DIALOG_REPLY_FILE="$TEST_WORK/dialog-replies" ACTIVE_UUIDS="$TEST_WORK/active" ACTIVE_ROWS="$TEST_WORK/active-rows" SAVED_ROWS="$TEST_WORK/saved"
    menu_setup; test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG" "$INFO_LOG" "$NMCLI_LOG" "$DIALOG_REPLY_FILE" "$ACTIVE_UUIDS" "$ACTIVE_ROWS" "$SAVED_ROWS"
    tr_available_vpn_profiles_message="Available VPN Profiles" vpn_menu_prompt=VPN tr_manage_vpn_profiles="Manage VPN profiles"
    tr_import_vpn_message="Import VPN" tr_vpn_details_message="Show VPN details" tr_connection_details_message="Connection Details"
    tr_no_configured_vpns="No VPN connections configured." tr_wireguard_enable_message="Toggle VPN" tr_autoconnect_message="Autoconnect"
    tr_rename_connection_message="Rename connection" tr_forget_message="Forget connection" tr_disconnecting_from=Disconnecting tr_connecting_to=Connecting tr_please_wait="..."
    tr_notice_disconnected_summary=Disconnected tr_notice_disconnected_body=Disconnected tr_notice_connected_summary=Connected tr_notice_connected_body=Connected
    tr_notice_error_summary=Error tr_notice_error_body="Could not connect" tr_notice_error_disconnect_body="Could not disconnect"
    tr_notice_import_success_summary=Imported tr_notice_import_success_body=Imported tr_notice_import_error_summary="Import Error" tr_notice_import_error_body="Failed to import"
    tr_notice_unknown_vpn_type_body="Unknown type" tr_notice_file_not_found_body="File not found" tr_import_vpn_prompt="VPN file" tr_try_again="Try Again"
    tr_vpn_type_label="Type:" tr_vpn_type_wireguard=WireGuard tr_vpn_autoconnect_label="Autoconnect:" tr_back=Back tr_vpn_short=VPN
    tr_vpn_routes4_label="IPv4 routes:" tr_vpn_routes6_label="IPv6 routes:" tr_vpn_dns4_label="IPv4 DNS:" tr_vpn_dns6_label="IPv6 DNS:" tr_vpn_none=None
    tr_vpn_not_active="The VPN did not become active." tr_vpn_still_active="The VPN is still active." tr_status_message="Status:"
    tr_status_connected=Connected tr_status_connected_to="Connected to" tr_status_disconnected=Disconnected tr_not_available="N/A" tr_cancel=Cancel tr_disconnect_message="Disconnect Now"
    tr_disconnect_sure_prompt_1="Disconnect from " tr_disconnect_sure_prompt_2=? tr_on=ON tr_off=OFF
    DO_EXIT=false; DOWN_STATUS=0; DOWN_OUTPUT=""; DOWN_STAYS=no; UP_STATUS=0; UP_OUTPUT=""; UP_ADDS=yes
    DOWN_MARKER="$TEST_WORK/down-called" UP_MARKER="$TEST_WORK/up-called"
    DOWN_CALLED=false; POST_DOWN_QUERY_RC=0; POST_UP_QUERY_RC=0; ACTIVE_QUERY_RC=0; SAVED_QUERY_RC=0
    declare -A F=(
        ["u-vpn-1|type"]=vpn ["u-vpn-1|service"]="org.freedesktop.NetworkManager.openvpn" ["u-vpn-1|autoconnect"]=no ["u-vpn-1|ipv4.routes"]="10.8.0.0/24"
        ["u-vpn-1|ipv6.routes"]="fd00:8::/64" ["u-vpn-1|ipv4.dns"]="10.8.0.1" ["u-vpn-1|ipv6.dns"]="fd00:8::1" ["u-vpn-2|type"]=vpn
        ["u-vpn-2|service"]="org.freedesktop.NetworkManager.vpnc" ["u-vpn-2|autoconnect"]=yes ["u-wg-1|type"]=wireguard ["u-wg-1|autoconnect"]=yes
        ["u-wg-1|ipv4.routes"]="192.168.0.0/16" ["u-wg-1|ipv6.routes"]="fd00:9::/64" ["u-wg-1|ipv4.dns"]="192.168.0.1" ["u-wg-1|ipv6.dns"]="fd00:9::1"
        ["u-wifi-1|type"]="802-11-wireless" ["u-wifi-1|autoconnect"]=yes ["tun0|ip4route"]="dst = 10.8.0.0/24, nh = 0.0.0.0, mt = 100 | dst = 0.0.0.0/0, nh = 10.8.0.1, mt = 100"
        ["tun0|ip6route"]="" ["tun0|ip4dns"]="10.8.0.53" ["tun0|ip6dns"]="" ["tun1|ip4route"]="dst = 10.9.0.0/24, nh = 0.0.0.0, mt = 100"
        ["tun1|ip6route"]="" ["tun1|ip4dns"]="10.9.0.53" ["tun1|ip6dns"]=""
    )
    field_value() { printf '%s\n' "${F["$1|$2"]-}"; }
    add_active() { local uuid="$1" device="$2"; grep -qxF -- "$uuid" "$ACTIVE_UUIDS" || printf '%s\n' "$uuid" >> "$ACTIVE_UUIDS"; grep -q "^$uuid:" "$ACTIVE_ROWS" || printf '%s:%s\n' "$uuid" "$device" >> "$ACTIVE_ROWS"; }
    remove_active() {
        local uuid="$1"; grep -vxF -- "$uuid" "$ACTIVE_UUIDS" > "$ACTIVE_UUIDS.tmp" || true; mv "$ACTIVE_UUIDS.tmp" "$ACTIVE_UUIDS"
        grep -v "^$uuid:" "$ACTIVE_ROWS" > "$ACTIVE_ROWS.tmp" || true; mv "$ACTIVE_ROWS.tmp" "$ACTIVE_ROWS"
    }
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"; local uuid device
        case "$*" in
            "--colors no --escape yes --terse --fields UUID,TYPE,STATE connection show") [ "$SAVED_QUERY_RC" -eq 0 ] || return "$SAVED_QUERY_RC"; awk -F: 'NF >= 3 { print $1":"$2":"$3; next } { print }' "$SAVED_ROWS" ;;
            "-e no -g connection.id connection show uuid "*) uuid="${*: -1}"; grep -F "$uuid:" "$SAVED_ROWS" | head -n 1 | cut -d: -f4- ;;
            "--colors no --escape no --terse --fields UUID connection show --active")
                [ "$ACTIVE_QUERY_RC" -eq 0 ] || return "$ACTIVE_QUERY_RC"
                if [ -f "$UP_MARKER" ] && [ "$POST_UP_QUERY_RC" -ne 0 ]; then return "$POST_UP_QUERY_RC"; fi
                if [ -f "$DOWN_MARKER" ] && [ "$POST_DOWN_QUERY_RC" -ne 0 ]; then return "$POST_DOWN_QUERY_RC"; fi
                cat "$ACTIVE_UUIDS" ;;
            "--colors no --escape yes --terse --fields UUID,DEVICE connection show --active") cat "$ACTIVE_ROWS" ;;
            "-e no -g connection.type connection show "*) uuid="${*: -1}"; field_value "$uuid" type ;;
            "-e no -g vpn.service-type connection show "*) uuid="${*: -1}"; field_value "$uuid" service ;;
            "-e no -g connection.autoconnect connection show "*|"--get-values connection.autoconnect connection show "*) uuid="${*: -1}"; field_value "$uuid" autoconnect ;;
            "-e no -g ipv4.routes connection show "*) uuid="${*: -1}"; field_value "$uuid" ipv4.routes ;;
            "-e no -g ipv6.routes connection show "*) uuid="${*: -1}"; field_value "$uuid" ipv6.routes ;;
            "-e no -g ipv4.dns connection show "*) uuid="${*: -1}"; field_value "$uuid" ipv4.dns ;;
            "-e no -g ipv6.dns connection show "*) uuid="${*: -1}"; field_value "$uuid" ipv6.dns ;;
            "-e no -g IP4.ROUTE device show "*) device="${*: -1}"; field_value "$device" ip4route ;;
            "-e no -g IP6.ROUTE device show "*) device="${*: -1}"; field_value "$device" ip6route ;;
            "-e no -g IP4.DNS device show "*) device="${*: -1}"; field_value "$device" ip4dns ;;
            "-e no -g IP6.DNS device show "*) device="${*: -1}"; field_value "$device" ip6dns ;;
            "connection down uuid "*) uuid="${*: -1}"; if [ "$DOWN_STATUS" -ne 0 ]; then printf '%s\n' "$DOWN_OUTPUT"; return "$DOWN_STATUS"; fi
                : > "$DOWN_MARKER"
                DOWN_CALLED=true
                [ "$DOWN_STAYS" = yes ] || remove_active "$uuid"; printf 'Connection %s successfully deactivated.\n' "$uuid" ;;
            "connection up uuid "*) uuid="${*: -1}"; if [ "$UP_STATUS" -ne 0 ]; then printf '%s\n' "$UP_OUTPUT"; return "$UP_STATUS"; fi
                : > "$UP_MARKER"
                if [ "$UP_ADDS" = yes ]; then device=tun0; [ "$uuid" != u-wg-1 ] || device=tun1; add_active "$uuid" "$device"; fi
                printf 'Connection successfully activated.\n' ;;
        esac; return 0
    }
    display_menu() {
        local prompt="$2" icon="${3:-}" mesg="" reply matched_line call_args="$*"
        shift 3 2>/dev/null || shift $#
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --mesg) mesg="${2:-}"; shift 2 2>/dev/null || shift $# ;;
                *) shift ;;
            esac
        done
        menu_capture "CALL $prompt|$icon|$mesg"; reply=$(menu_reply); [ -n "$reply" ] || return 1
        matched_line=$(printf '%s\n' "$MENU_ROWS" | grep -nF -- "$reply" | head -n1 | cut -d: -f1); [ -n "$matched_line" ] || return 1
        if [[ "$call_args" == *"-format i"* ]]; then printf '%s\n' "$((matched_line - 1))"; else printf '%s\n' "$MENU_ROWS" | sed -n "${matched_line}p"; fi
    }
    test_noop_spinner
    send_notification() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}" >> "$NOTIFY_LOG"; }
    show_message() { printf 'message|%s\n' "$1" >> "$DIALOG_LOG"; }
    show_error_dialog() {
        local reply=""; printf '%s\n' "$1" >> "$DIALOG_LOG"
        if [ -s "$DIALOG_REPLY_FILE" ]; then reply=$(head -n1 "$DIALOG_REPLY_FILE"); : > "$DIALOG_REPLY_FILE"; fi
        printf '%s\n' "$reply"
    }
    display_info_message() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}" >> "$INFO_LOG"; }
    import_vpn() { :; }
    test_load_functions "$REPO_DIR/modules/vpn.sh" collect_vpn_profiles confirm_disconnect_vpn toggle_vpn_connection menu_available_vpns \
        vpn_service_label vpn_detail_value vpn_details_body show_vpn_details menu_vpn_details vpn_menu
    test_load_functions "$REPO_DIR/modules/profiles.sh" menu_vpn_connection connection_autoconnect_state connection_secret_kind
    reset_case() {
        local saved="$1"; shift || true; test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG" "$INFO_LOG" "$NMCLI_LOG" "$DIALOG_REPLY_FILE" "$ACTIVE_UUIDS" "$ACTIVE_ROWS"
        rm -f -- "$DOWN_MARKER" "$UP_MARKER"
        menu_reset "$@"; printf '%s\n' "$saved" > "$SAVED_ROWS"; add_active u-vpn-1 tun0; add_active u-wifi-1 wlan0
        DO_EXIT=false; DOWN_STATUS=0; DOWN_OUTPUT=""; DOWN_STAYS=no; UP_STATUS=0; UP_OUTPUT=""; UP_ADDS=yes
        DOWN_CALLED=false; POST_DOWN_QUERY_RC=0; POST_UP_QUERY_RC=0; ACTIVE_QUERY_RC=0; SAVED_QUERY_RC=0
    }
    default_saved() { printf '%s\n' "u-vpn-1:vpn:activated:Office VPN" "u-vpn-2:vpn::Home: VPN" "u-wg-1:wireguard::Work VPN" "u-wifi-1:802-11-wireless:activated:My WiFi"; }
    run_toggle() {
        local scenario="$1" uuid="$2" name="$3" state="$4" dialog_reply="${11}"
        reset_case "$(default_saved)"; DOWN_STATUS="$5"; DOWN_OUTPUT="$6"; DOWN_STAYS="$7"; UP_STATUS="$8"; UP_OUTPUT="$9"; UP_ADDS="${10}"
        [ "$scenario" != down-query-fail ] || POST_DOWN_QUERY_RC=9
        [ "$scenario" != up-query-fail ] || POST_UP_QUERY_RC=9
        [ -z "$dialog_reply" ] || test_queue_append "$DIALOG_REPLY_FILE" "$dialog_reply"
        toggle_vpn_connection "$uuid" "$name" "$state"
        case "$scenario" in
            deactivate) eq "a deactivation removes the uuid" 0 "$(grep -cxF u-vpn-1 "$ACTIVE_UUIDS")"; contains "a deactivation notifies success" 'Disconnected|' "$NOTIFY_LOG"; eq "a deactivation asks the menu to exit" true "$DO_EXIT" ;;
            down-fail) contains "a deactivation failure carries the nmcli text" "Could not disconnect 'Office VPN' (Error: down failed)" "$NOTIFY_LOG"
                lacks "a deactivation failure sends no success" 'Disconnected|' "$NOTIFY_LOG"; eq "a deactivation failure keeps the menu open" false "$DO_EXIT" ;;
            down-stays) contains "a still-active profile is reported" "$tr_vpn_still_active" "$NOTIFY_LOG"; lacks "a still-active profile sends no success" 'Disconnected|' "$NOTIFY_LOG"; eq "a still-active profile keeps the menu open" false "$DO_EXIT" ;;
            down-zero-still-active) contains "a zero-exit still-active deactivation is reported" "$tr_vpn_still_active" "$NOTIFY_LOG"
                lacks "a zero-exit still-active deactivation sends no success" 'Disconnected|' "$NOTIFY_LOG"; eq "a zero-exit still-active deactivation keeps the menu open" false "$DO_EXIT"
                eq "a zero-exit still-active deactivation leaves the uuid active" 1 "$(grep -cxF u-vpn-1 "$ACTIVE_UUIDS")" ;;
            down-query-fail) contains "a failed post-down VPN query reports not available" "$tr_not_available" "$NOTIFY_LOG"
                lacks "a failed post-down VPN query sends no success" 'Disconnected|' "$NOTIFY_LOG"
                eq "a failed post-down VPN query keeps the menu open" false "$DO_EXIT"
                eq "a failed post-down VPN query leaves the uuid active" 1 "$(grep -cxF u-vpn-1 "$ACTIVE_UUIDS")" ;;
            activate) eq "an activation adds the uuid" 1 "$(grep -cxF u-vpn-2 "$ACTIVE_UUIDS")"; contains "an activation notifies success" 'Connected|' "$NOTIFY_LOG"
                eq "an activation asks the menu to exit" true "$DO_EXIT"; empty "a successful activation shows no error dialog" "$DIALOG_LOG" ;;
            up-fail) contains "an activation failure shows the nmcli text" 'Error: missing plugin' "$DIALOG_LOG"; contains "an activation failure notifies an error" 'Could not connect' "$NOTIFY_LOG"
                lacks "an activation failure sends no success" 'Connected|' "$NOTIFY_LOG" ;;
            retry) eq "try again asks the dialog a second time" 2 "$(test_count_lines "$DIALOG_LOG")"; contains "a cancelled retry notifies an error" "Could not connect 'Home: VPN'|error" "$NOTIFY_LOG"
                lacks "a cancelled retry sends no success" 'Connected|' "$NOTIFY_LOG" ;;
            up-inactive) contains "an inactive profile after a zero exit is reported" "$tr_vpn_not_active" "$DIALOG_LOG"; lacks "an inactive profile sends no success" 'Connected|' "$NOTIFY_LOG"; eq "an inactive profile keeps the menu open" false "$DO_EXIT" ;;
            up-query-fail) contains "an unknown VPN active state reports not available" "$tr_not_available" "$DIALOG_LOG"
                lacks "an unknown VPN active state sends no success" 'Connected|' "$NOTIFY_LOG"
                eq "an unknown VPN active state keeps the menu open" false "$DO_EXIT" ;;
            up-silent) contains "a silent activation failure names the profile" "Could not connect 'Home: VPN'" "$DIALOG_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario uuid name state down_status down_output down_stays up_status up_output up_adds dialog_reply; do
        run_toggle "$scenario" "$uuid" "$name" "$state" "$down_status" "$down_output" "$down_stays" "$up_status" "$up_output" "$up_adds" "$dialog_reply"
    done < "$TESTS_DIR/data/vpn/toggles.txt"

    reset_case "$(default_saved)" "Office VPN" "$icon_close $tr_cancel" Back; menu_available_vpns
    eq "the VPN confirmation puts Cancel first" "$icon_close $tr_cancel" "$(sed -n 1p "$MENU_DIR/call2")"
    eq "the VPN confirmation labels the action Disconnect" "$icon_check $tr_disconnect_message" "$(sed -n 2p "$MENU_DIR/call2")"
    contains "the VPN confirmation names the profile" "$tr_disconnect_sure_prompt_1'Office VPN'$tr_disconnect_sure_prompt_2" "$MENU_LOG"
    no "cancelling VPN Disconnect runs no down command" 'connection down' "$NMCLI_LOG"; no "cancelling VPN Disconnect sends no notification" . "$NOTIFY_LOG"
    eq "cancelling VPN Disconnect keeps the menu open" false "$DO_EXIT"
    reset_case "$(default_saved)" "Office VPN" "" Back; menu_available_vpns
    no "dismissing VPN Disconnect runs no down command" 'connection down' "$NMCLI_LOG"; eq "dismissing VPN Disconnect keeps the menu open" false "$DO_EXIT"
    reset_case "$(default_saved)" "Office VPN" "$icon_check $tr_disconnect_message"; menu_available_vpns
    contains "confirming VPN Disconnect brings the profile down" 'connection down uuid u-vpn-1' "$NMCLI_LOG"; contains "confirming VPN Disconnect notifies success" 'Disconnected|' "$NOTIFY_LOG"
    eq "confirming VPN Disconnect asks the menu to exit" true "$DO_EXIT"
    reset_case "$(default_saved)" "Home: VPN"; menu_available_vpns
    eq "an inactive VPN selection opens no confirmation" 1 "$(cat "$MENU_COUNT")"; contains "an inactive VPN selection activates directly" 'connection up uuid u-vpn-2' "$NMCLI_LOG"
    reset_case "$(default_saved)" "Show VPN details" Back; vpn_menu
    contains "the VPN menu carries the VPN icon" "$vpn_menu_prompt|$icon_vpn" "$MENU_LOG"; contains "the VPN menu offers the details row" "$tr_vpn_details_message" "$MENU_DIR/call1"
    contains "the details list offers the first VPN" 'Office VPN' "$MENU_DIR/call2"; contains "the details list offers the WireGuard profile" 'Work VPN' "$MENU_DIR/call2"
    contains "the details list ends with Back" 'CLOSE Back' "$MENU_DIR/call2"
    reset_case "$(default_saved)" "Manage VPN profiles" Back; rm -f "$TEST_WORK/known"; menu_known_connections() { printf '%s\n' "$1" >> "$TEST_WORK/known"; }; vpn_menu
    eq "the VPN menu opens the VPN profile browser" vpn "$(cat "$TEST_WORK/known")"
    reset_case "$(default_saved)" Back; vpn_menu
    contains "an active VPN menu names the connected profile" "|$tr_status_message $tr_status_connected_to 'Office VPN'" "$MENU_LOG"
    eq "an active VPN status keeps the VPN menu rows" 5 "$(test_count_lines "$MENU_DIR/call1")"
    contains "an active VPN status keeps the available profiles row" "$icon_vpn  $tr_available_vpn_profiles_message" "$MENU_DIR/call1"
    contains "an active VPN status keeps the import row" "$icon_import  $tr_import_vpn_message" "$MENU_DIR/call1"
    reset_case "$(printf 'u-vpn-1:vpn:activated:Office\rVPN\nu-vpn-2:vpn::Home: VPN\nu-wg-1:wireguard::Work VPN\nu-wifi-1:802-11-wireless:activated:My WiFi\n')" Back; vpn_menu
    contains "a control character in a VPN name is flattened into the status line" "|$tr_status_message $tr_status_connected_to 'Office VPN'" "$MENU_LOG"
    no "the VPN status line carries no carriage return" $'\r' "$MENU_LOG"
    local long_vpn_name="Very Long Corporate VPN Profile Name For The Amsterdam Office 0123456789"
    reset_case "u-vpn-1:vpn:activated:$long_vpn_name
u-vpn-2:vpn::Home: VPN
u-wg-1:wireguard::Work VPN
u-wifi-1:802-11-wireless:activated:My WiFi" Back; vpn_menu
    contains "a long VPN name keeps the status line on one row" "|$tr_status_message $tr_status_connected_to 'Very Long Corporate VPN Profile…'" "$MENU_LOG"
    no "a long VPN name is not printed in full in the status line" "$long_vpn_name" "$MENU_LOG"
    no "a long VPN name drops the word that does not fit" "Profile Name…" "$MENU_LOG"
    local captured_status
    captured_status=$(sed -n 's/^CALL [^|]*|[^|]*|//p' "$MENU_LOG" | tail -n 1)
    assert_equal "the captured VPN status line is the budgeted cut" "$tr_status_message $tr_status_connected_to 'Very Long Corporate VPN Profile…'" "$captured_status"
    assert_fits_cells "the long VPN status line fits the 58-cell message width" 58 "$captured_status"
    local long_arabic_vpn_name="اسم ملف تعريف شبكة خاصة طويل جدا للاختبار مع كلمات عربية متعددة"
    reset_case "u-vpn-1:vpn:activated:$long_arabic_vpn_name
u-vpn-2:vpn::Home: VPN
u-wg-1:wireguard::Work VPN
u-wifi-1:802-11-wireless:activated:My WiFi" Back; vpn_menu
    contains "an Arabic VPN name keeps the status line on one row" "|$tr_status_message $tr_status_connected_to 'اسم ملف تعريف شبكة خاصة طويل…'" "$MENU_LOG"
    no "the Arabic VPN name is not printed in full in the status line" "$long_arabic_vpn_name" "$MENU_LOG"
    no "the Arabic VPN status has no broken glyph" $'\xEF\xBF\xBD' "$MENU_LOG"
    captured_status=$(sed -n 's/^CALL [^|]*|[^|]*|//p' "$MENU_LOG" | tail -n 1)
    assert_fits_cells "the long Arabic VPN status line fits the 58-cell message width" 58 "$captured_status"
    reset_case "$(default_saved)" Back; remove_active u-vpn-1; printf '%s\n' "u-vpn-1:vpn::Office VPN" "u-vpn-2:vpn::Home: VPN" "u-wg-1:wireguard::Work VPN" "u-wifi-1:802-11-wireless:activated:My WiFi" > "$SAVED_ROWS"; vpn_menu
    contains "an inactive VPN menu reports disconnected" "|$tr_status_message $tr_status_disconnected" "$MENU_LOG"
    eq "an inactive VPN status keeps the VPN menu rows" 5 "$(test_count_lines "$MENU_DIR/call1")"
    reset_case "$(default_saved)" Back; SAVED_QUERY_RC=7; vpn_menu
    contains "a failed VPN status query reports not available" "|$tr_status_message $tr_not_available" "$MENU_LOG"
    lacks "a failed VPN status query does not report disconnected" "$tr_status_message $tr_status_disconnected" "$MENU_LOG"
    eq "a failed VPN status query still opens the menu" 1 "$(test_count_lines "$MENU_LOG")"
    eq "a failed VPN status query keeps the VPN menu rows" 5 "$(test_count_lines "$MENU_DIR/call1")"
    reset_case "u-wifi-1:802-11-wireless:activated:My WiFi"; menu_vpn_details; contains "an empty details list is reported" "$tr_no_configured_vpns" "$INFO_LOG"
    reset_case "$(default_saved)"; SAVED_QUERY_RC=7; menu_available_vpns
    contains "a failed VPN list is reported as unavailable" "message|$tr_not_available" "$DIALOG_LOG"
    empty "a failed VPN list opens no menu" "$MENU_LOG"
    no "a failed VPN list is not reported as empty" "$tr_no_configured_vpns" "$INFO_LOG"
    reset_case "$(default_saved)"; SAVED_QUERY_RC=7; menu_vpn_details
    contains "a failed VPN details list is reported as unavailable" "message|$tr_not_available" "$DIALOG_LOG"
    empty "a failed VPN details list opens no menu" "$MENU_LOG"
    run_details() {
        local scenario="$1" uuid="$2" name="$3" active="$4"; reset_case "$(default_saved)" "$name"; [ "$active" != yes ] || add_active u-wg-1 tun1
        case "$scenario" in office|home) menu_vpn_details ;; *) show_vpn_details "$uuid" "$name" ;; esac
        case "$scenario" in
            office) contains "the details name the profile" 'Office VPN' "$INFO_LOG"; contains "the details label the plugin" 'Type: VPN (openvpn)' "$INFO_LOG"
                contains "the details show the connected state" 'Status: Connected' "$INFO_LOG"; contains "the details show autoconnect off" 'Autoconnect: OFF' "$INFO_LOG"
                contains "the details show the live route" 'dst = 10.8.0.0/24' "$INFO_LOG"; contains "the details split a route list" 'dst = 0.0.0.0/0' "$INFO_LOG"
                contains "the details fall back to the stored ipv6 route" 'fd00:8::/64' "$INFO_LOG"; contains "the details show the live dns" '10.8.0.53' "$INFO_LOG"
                contains "the details title uses the shared key" '|Connection Details|' "$INFO_LOG" ;;
            home) contains "an inactive profile is labelled disconnected" 'Status: Disconnected' "$INFO_LOG"; contains "an inactive profile shows autoconnect on" 'Autoconnect: ON' "$INFO_LOG"
                contains "an empty list is named" None "$INFO_LOG"; contains "the vpnc service is named" 'Type: VPN (vpnc)' "$INFO_LOG" ;;
            wireguard) contains "a wireguard profile is labelled" 'Type: WireGuard' "$INFO_LOG"; contains "an inactive wireguard shows its stored route" '192.168.0.0/16' "$INFO_LOG" ;;
            active-wireguard) contains "an active wireguard shows the live device route" '10.9.0.0/24' "$INFO_LOG"; lacks "an active wireguard hides the stored route" '192.168.0.0/16' "$INFO_LOG"
                contains "an active wireguard shows the live device dns" '10.9.0.53' "$INFO_LOG"; contains "an active wireguard keeps the stored ipv6 route" 'fd00:9::/64' "$INFO_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario uuid name active; do run_details "$scenario" "$uuid" "$name" "$active"; done < "$TESTS_DIR/data/vpn/details.txt"
    reset_case "$(default_saved)"; ACTIVE_QUERY_RC=9; show_vpn_details u-vpn-2 "Home: VPN"
    contains "a failed VPN detail state query is attempted" '--fields UUID connection show --active' "$NMCLI_LOG"
    contains "VPN details render an unknown state as unavailable" "$tr_status_message $tr_not_available" "$INFO_LOG"
    lacks "VPN details do not render an unknown state as disconnected" "$tr_status_message $tr_status_disconnected" "$INFO_LOG"
    eq "vpn.sh reads no secret property" 0 "$(grep -cE 'wireguard\.private-key|vpn\.secrets|\.psk' "$REPO_DIR/modules/vpn.sh")"
    no "the details path passes no secret flag" ' -s ' "$NMCLI_LOG"; no "the details path never reads peer keys" 'wireguard.peers' "$NMCLI_LOG"
    run_wireguard_toggle() {
        local scenario="$1" active="$2"
        if [ "$active" = yes ]; then
            reset_case "$(default_saved)" "Toggle VPN" "$icon_check $tr_disconnect_message" Back
            add_active u-wg-1 tun1
        else
            reset_case "$(default_saved)" "Toggle VPN" Back
        fi
        DOWN_STATUS="$3"; DOWN_OUTPUT="$4"; DOWN_STAYS="$5"; UP_STATUS="$6"; UP_OUTPUT="$7"; UP_ADDS="$8"
        [ "$scenario" != down-query-fail ] || POST_DOWN_QUERY_RC=9
        [ "$scenario" != up-query-fail ] || POST_UP_QUERY_RC=9
        menu_vpn_connection "Work VPN" u-wg-1 wireguard
        case "$scenario" in
            still-active) contains "a still-active wireguard is reported" "$tr_vpn_still_active" "$DIALOG_LOG" ;;
            down-fail) contains "a failed wireguard down shows the nmcli text" "$DOWN_OUTPUT" "$DIALOG_LOG" ;;
            down-silent) contains "a silent wireguard down names the profile" "Could not disconnect 'Work VPN'" "$DIALOG_LOG" ;;
            down-query-fail) contains "a failed post-down WireGuard query still targets the profile" 'connection down uuid u-wg-1' "$NMCLI_LOG"
                contains "a failed post-down WireGuard query reports not available" "$tr_not_available" "$DIALOG_LOG"
                lacks "a failed post-down WireGuard query sends no disconnect success" 'Disconnected|' "$NOTIFY_LOG"
                eq "a failed post-down WireGuard query keeps the menu open" false "$DO_EXIT" ;;
            up-inactive) contains "a wireguard that never activates is reported" "$tr_vpn_not_active" "$DIALOG_LOG" ;;
            up-query-fail) contains "an unknown wireguard active state reports not available" "$tr_not_available" "$DIALOG_LOG"
                lacks "an unknown wireguard active state sends no success" 'Connected|' "$NOTIFY_LOG"
                eq "an unknown wireguard active state keeps the menu open" false "$DO_EXIT" ;;
            up-fail) contains "a failed wireguard up shows the nmcli text" "$UP_OUTPUT" "$DIALOG_LOG" ;;
            up-silent) contains "a silent wireguard up names the profile" "Could not connect 'Work VPN'" "$DIALOG_LOG" ;;
            up-success) eq "a successful wireguard up adds the uuid" 1 "$(grep -cxF u-wg-1 "$ACTIVE_UUIDS")"; empty "a successful wireguard up shows no dialog" "$DIALOG_LOG" ;;
            down-success) eq "a successful wireguard down removes the uuid" 0 "$(grep -cxF u-wg-1 "$ACTIVE_UUIDS")"; empty "a successful wireguard down shows no dialog" "$DIALOG_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario active down_status down_output down_stays up_status up_output up_adds; do
        run_wireguard_toggle "$scenario" "$active" "$down_status" "$down_output" "$down_stays" "$up_status" "$up_output" "$up_adds"
    done < "$TESTS_DIR/data/vpn/wireguard-toggles.txt"
}

test_domain_run "$@"
