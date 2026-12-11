#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare cli notification-fallback

assert_json_checks() {
    local kind expected label pattern
    while IFS=$'\t' read -r kind expected label pattern; do
        case "$kind" in
            F) assert_fixed_count "$label" "$expected" "$pattern" "$TEST_WORK/status.json" ;;
            E) assert_regex_count "$label" "$expected" "$pattern" "$TEST_WORK/status.json" ;;
        esac
    done < "$TESTS_DIR/data/cli-capabilities/status-json-checks.txt"
}

test_case_cli() {
    local tool header_version real_python format failed_query failure_label format_label json_flat name_fail_status
    mkdir -p "$TEST_WORK/min"
    for tool in bash dirname readlink cat head mktemp rm; do ln -sf "$(command -v "$tool")" "$TEST_WORK/min/$tool"; done
    source "$REPO_DIR/modules/lib.sh"
    source "$REPO_DIR/modules/cli.sh"
    assert_equal "C1 controls are escaped in the C locale" 'A\x9bB' "$(LC_ALL=C terminal_safe_text $'A\x9bB')"
    test_install_stub cli-capabilities/nmcli nmcli
    export HYPRLTM_NMCLI_MODE="status" NMCLI_CALL_LOG="$TEST_WORK/nmcli.calls"
    run_minimal() { PATH="$TEST_WORK/min" "$TEST_WORK/min/bash" "$REPO_DIR/hyprltm-net.sh" "$@"; }
    run_with_nmcli() { PATH="$TEST_WORK/bin:$TEST_WORK/min" "$TEST_WORK/min/bash" "$REPO_DIR/hyprltm-net.sh" "$@"; }
    assert_status_failure() {
        local failure_label="$1" output_format="$2" query_name="$3" command_status expected_error
        local -a status_format_args=()
        [ -z "$output_format" ] || status_format_args=("$output_format")
        case "$query_name" in
            radio|all) expected_error="Error: radio query failed" ;;
            devices) expected_error="Error: devices query failed" ;;
            active) expected_error="Error: active query failed" ;;
            table) expected_error="Error: table query failed" ;;
        esac
        test_reset_files "$NMCLI_CALL_LOG"
        NMCLI_FAIL_QUERY="$query_name" run_with_nmcli status "${status_format_args[@]}" \
            > "$TEST_WORK/status.out" 2> "$TEST_WORK/status.err"
        command_status=$?
        assert_status "$failure_label exits nonzero" "1" "$command_status"
        assert_empty_file "$failure_label prints no snapshot" "$TEST_WORK/status.out"
        assert_equal "$failure_label prints one English error" \
            "Error: failed to query NetworkManager status: $expected_error" \
            "$(cat "$TEST_WORK/status.err")"
        assert_line_count "$failure_label prints one stderr line" "1" "$TEST_WORK/status.err"
        assert_line_count "$failure_label attempts all four snapshot queries" "4" "$NMCLI_CALL_LOG"
        assert_equal "$failure_label attempts four distinct queries" "4" \
            "$(sort -u "$NMCLI_CALL_LOG" | wc -l | tr -d ' ')"
    }

    run_minimal --help > "$TEST_WORK/help.out" 2> "$TEST_WORK/help.err"
    assert_command_status "--help exits 0 without UI tools" "0" run_minimal --help
    assert_regex_count "--help prints usage" "1" '^Usage: hyprltm-net' "$TEST_WORK/help.out"
    assert_fixed_count "--help documents status --json" "1" 'status --json' "$TEST_WORK/help.out"
    assert_empty_file "--help prints no error" "$TEST_WORK/help.err"
    assert_command_status "the minimal PATH has no rofi or nmcli" "1" env PATH="$TEST_WORK/min" \
        "$TEST_WORK/min/bash" -c 'command -v rofi || command -v nmcli'
    header_version=$(sed -n 's/^# Version: //p' "$REPO_DIR/hyprltm-net.sh")
    run_minimal --version > "$TEST_WORK/version.out" 2> "$TEST_WORK/version.err"
    assert_command_status "--version exits 0 without UI tools" "0" run_minimal --version
    assert_equal "--version prints the header version" "hyprltm-net $header_version" "$(cat "$TEST_WORK/version.out")"
    assert_empty_file "--version prints no error" "$TEST_WORK/version.err"
    run_minimal --bogus > "$TEST_WORK/unknown.out" 2> "$TEST_WORK/unknown.err"
    assert_command_status "an unknown top-level argument exits 1 without UI tools" "1" run_minimal --bogus
    assert_fixed_count "an unknown top-level argument names itself" "1" 'unrecognized argument: --bogus' "$TEST_WORK/unknown.err"
    assert_regex_count "an unknown top-level argument prints usage" "1" '^Usage: hyprltm-net' "$TEST_WORK/unknown.err"
    assert_empty_file "an unknown top-level argument prints no stdout" "$TEST_WORK/unknown.out"

    assert_equal "json_string escapes a newline" '"line\nbreak"' "$(json_string $'line\nbreak')"
    assert_equal "json_string escapes a tab" '"col\there"' "$(json_string $'col\there')"
    assert_equal "json_string escapes a C0 control" '"unit\u0001"' "$(json_string $'unit\x01')"

    test_reset_files "$NMCLI_CALL_LOG"
    run_with_nmcli status > "$TEST_WORK/status.out" 2>/dev/null
    assert_equal "status reports the wifi interface" "Wi-Fi      connected on wl0" "$(head -n1 "$TEST_WORK/status.out")"
    assert_regex_count "status carries the nmcli table" 1 '^  DEVICE' "$TEST_WORK/status.out"
    assert_fixed_count "text status renders ESC visibly" 1 '\x1b' "$TEST_WORK/status.out"
    assert_fixed_count "text status renders BEL visibly" 1 '\x07' "$TEST_WORK/status.out"
    assert_equal "text status forwards no raw ESC byte" "0" \
        "$(LC_ALL=C grep -c "$(printf '\033')" "$TEST_WORK/status.out" || true)"
    assert_equal "text status forwards no raw BEL byte" "0" \
        "$(LC_ALL=C grep -c "$(printf '\007')" "$TEST_WORK/status.out" || true)"
    assert_line_count "text status collects the snapshot and resolves three names" "7" "$NMCLI_CALL_LOG"

    test_reset_files "$NMCLI_CALL_LOG"
    run_with_nmcli status --json > "$TEST_WORK/status.json" 2>/dev/null
    json_flat=$(tr -d '[:space:]' < "$TEST_WORK/status.json")
    test_reset_files "$NMCLI_CALL_LOG"
    assert_command_status "status --json exits 0" "0" run_with_nmcli status --json
    assert_line_count "JSON status collects the snapshot and resolves three names" "7" "$NMCLI_CALL_LOG"
    assert_equal "the document opens with a brace" "{" "$(printf '%s' "$json_flat" | cut -c1)"
    assert_equal "the document closes with a brace" "}" "$(printf '%s' "$json_flat" | rev | cut -c1)"
    assert_equal "the brace count balances" "$(tr -cd '{' < "$TEST_WORK/status.json" | wc -c | tr -d ' ')" \
        "$(tr -cd '}' < "$TEST_WORK/status.json" | wc -c | tr -d ' ')"
    assert_json_checks
    real_python=$(command -v python3 || true)
    if [ -n "$real_python" ]; then
        assert_command_output "a JSON parser accepts the document" "ok" "$real_python" \
            -c 'import json,sys; json.load(open(sys.argv[1])); print("ok")' "$TEST_WORK/status.json"
    else
        assert_skip "a JSON parser accepts the document" "no python3"
    fi
    assert_command_status "status rejects an unknown flag" "1" run_with_nmcli status --xml

    HYPRLTM_NMCLI_MODE="multi-adapter" run_with_nmcli status > "$TEST_WORK/multi.status" 2>/dev/null
    assert_equal "text status describes the first Wi-Fi interface" "Wi-Fi      not connected on wl0" \
        "$(head -n1 "$TEST_WORK/multi.status")"
    HYPRLTM_NMCLI_MODE="multi-adapter" run_with_nmcli status --json > "$TEST_WORK/multi.json" 2>/dev/null
    assert_regex_count "JSON status names the first Wi-Fi interface" "1" '^    "interface": "wl0",' "$TEST_WORK/multi.json"
    assert_regex_count "JSON status does not borrow another adapter's connection" "1" '^    "connected": false$' "$TEST_WORK/multi.json"
    assert_regex_count "the second Wi-Fi adapter is connected in the fixture" "1" '"state": "connected"' "$TEST_WORK/multi.json"
    HYPRLTM_NMCLI_MODE="colon-device" run_with_nmcli status --json > "$TEST_WORK/colon.json" 2>/dev/null
    assert_regex_count "JSON status names the colon device interface" "1" '^    "interface": "wl:0",' "$TEST_WORK/colon.json"
    assert_fixed_count "JSON status keeps the colon device in both arrays" "2" '"device": "wl:0"' "$TEST_WORK/colon.json"
    assert_fixed_count "JSON status keeps the colon connection name" "2" 'Cafe:Guest \"quoted\" \\ back' "$TEST_WORK/colon.json"

    HYPRLTM_NMCLI_MODE="newline-name" run_with_nmcli status --json > "$TEST_WORK/newline.json" 2>/dev/null
    assert_fixed_count "JSON status keeps the newline in the active name" 1 '"name": "Line\nBreak"' "$TEST_WORK/newline.json"
    assert_fixed_count "JSON status keeps the newline in the device connection" 1 '"connection": "Line\nBreak"' "$TEST_WORK/newline.json"
    assert_fixed_count "JSON status keeps one active and two device rows" 3 '"device":' "$TEST_WORK/newline.json"
    assert_fixed_count "JSON status keeps one active entry" 1 '"name":' "$TEST_WORK/newline.json"
    HYPRLTM_NMCLI_MODE="newline-name" run_with_nmcli status > "$TEST_WORK/newline.status" 2>/dev/null
    assert_fixed_count "text status renders a newline name as one escaped row" 1 'Line\x0aBreak' "$TEST_WORK/newline.status"
    assert_equal "text status keeps one row per device when a name has a newline" "3" \
        "$(grep -c '^  ' "$TEST_WORK/newline.status")"

    while IFS='|' read -r format failed_query failure_label; do
        format_label="text"; [ -z "$format" ] || format_label="JSON"
        assert_status_failure "$format_label $failure_label" "$format" "$failed_query"
    done < "$TESTS_DIR/data/cli-capabilities/status-query-failures.txt"

    test_reset_files "$NMCLI_CALL_LOG"
    NMCLI_FAIL_QUERY=name run_with_nmcli status > "$TEST_WORK/name-fail.out" 2> "$TEST_WORK/name-fail.err"
    name_fail_status=$?
    assert_status "a failed connection-name query exits 1" "1" "$name_fail_status"
    assert_empty_file "a failed connection-name query prints no snapshot" "$TEST_WORK/name-fail.out"
    assert_equal "a failed connection-name query names the cause" \
        "Error: failed to query NetworkManager status: Error: name query failed" \
        "$(cat "$TEST_WORK/name-fail.err")"

    test_reset_files "$NMCLI_CALL_LOG"
    LC_ALL= LANG=fr_FR.UTF-8 NMCLI_FAIL_QUERY=name run_with_nmcli status > "$TEST_WORK/name-locale.out" 2> "$TEST_WORK/name-locale.err"
    name_fail_status=$?
    assert_status "a failed connection-name query stays English under a French locale" "1" "$name_fail_status"
    assert_equal "a failed connection-name query keeps the English cause" \
        "Error: failed to query NetworkManager status: Error: name query failed" \
        "$(cat "$TEST_WORK/name-locale.err")"

    run_minimal status > "$TEST_WORK/missing.out" 2> "$TEST_WORK/missing.err"
    assert_command_status "status exits 2 when nmcli is absent" "2" run_minimal status
    assert_fixed_count "the missing nmcli message names the tool" "1" 'nmcli' "$TEST_WORK/missing.err"
    assert_empty_file "the missing tool prints nothing to stdout" "$TEST_WORK/missing.out"
}

test_case_notification_fallback() {
    export LC_ALL=C HYPRLTM_NMCLI_MODE="wifi"
    test_install_stub cli-capabilities/nmcli nmcli
    test_install_noop_stubs rofi
    unset HYPRLAND_INSTANCE_SIGNATURE
    source <(test_source_core)
    export NOTIFY_LOG="$TEST_WORK/notify" DIALOG_LOG="$TEST_WORK/dialog"
    NOTIFY_STATUS=0
    notify-send() { printf '%s\n' "$*" >> "$NOTIFY_LOG"; return "$NOTIFY_STATUS"; }
    show_error_message() { printf 'error:%s\n' "$1" >> "$DIALOG_LOG"; }
    show_success_message() { printf 'success:%s\n' "$1" >> "$DIALOG_LOG"; }
    icon_error="E"
    export GDBUS_MODE="markup"
    gdbus() {
        case "$GDBUS_MODE" in
            markup) printf "(['actions', 'body', 'body-markup'],)\n" ;;
            plain) printf "(['actions', 'body'],)\n" ;;
            fail) return 1 ;;
        esac
    }
    dbus-send() { printf 'array [\n  string "body"\n  string "body-markup"\n]\n'; }
    _tool_available["gdbus"]="yes"; _tool_available["dbus-send"]="no"

    _tool_available["notify-send"]="yes"; _notification_service_state="no"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "error"
    assert_empty_file "an absent notification service starts no notify process" "$NOTIFY_LOG"
    assert_regex_count "an absent notification service falls back to the error dialog" "1" '^error:E Body$' "$DIALOG_LOG"

    _tool_available["notify-send"]="no"; _notification_service_state="yes"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "error"
    assert_empty_file "a missing notify-send starts no process" "$NOTIFY_LOG"
    assert_regex_count "a missing notify-send falls back to the error dialog" "1" '^error:E Body$' "$DIALOG_LOG"

    _tool_available["notify-send"]="yes"; _notification_service_state="yes"; NOTIFY_STATUS=1
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "error"
    assert_line_count "a failed notification still reaches notify-send" "1" "$NOTIFY_LOG"
    assert_regex_count "a failed notification falls back to the error dialog" "1" '^error:E Body$' "$DIALOG_LOG"

    _tool_available["notify-send"]="yes"; _notification_service_state="yes"; NOTIFY_STATUS=0
    GDBUS_MODE="markup"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary & <tag>" "Body <b>&</b>" "error"
    assert_line_count "a successful notification reaches notify-send once" "1" "$NOTIFY_LOG"
    assert_fixed_count "the summary stays plain text" 1 'Summary & <tag>' "$NOTIFY_LOG"
    assert_fixed_count "the body is escaped for markup once" 1 'Body &lt;b&gt;&amp;&lt;/b&gt;' "$NOTIFY_LOG"
    assert_fixed_count "the summary follows the option terminator" 1 '-- Summary & <tag>' "$NOTIFY_LOG"
    assert_empty_file "a successful notification shows no dialog" "$DIALOG_LOG"

    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "--looks-like-an-option"
    assert_fixed_count "a body that starts with a dash stays data" 1 '-- Summary --looks-like-an-option' "$NOTIFY_LOG"

    # The capability is read per notification, so a daemon that changes its
    # answer between calls must change the escaping without a restart.
    GDBUS_MODE="plain"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary & <tag>" "Body <b>&</b>" "error"
    assert_line_count "a plain-text daemon still receives the notification" "1" "$NOTIFY_LOG"
    assert_fixed_count "a daemon that drops body-markup gets the raw body next time" 1 'Body <b>&</b>' "$NOTIFY_LOG"
    assert_fixed_count "a plain-text daemon gets no entities" 0 '&lt;b&gt;' "$NOTIFY_LOG"

    GDBUS_MODE="fail"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body <b>" "error"
    assert_fixed_count "a failed capability query still escapes the body" 1 'Body &lt;b&gt;' "$NOTIFY_LOG"

    _tool_available["gdbus"]="no"; _tool_available["dbus-send"]="yes"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body <b>" "error"
    assert_fixed_count "the dbus-send fallback escapes a markup body" 1 'Body &lt;b&gt;' "$NOTIFY_LOG"
    _tool_available["gdbus"]="yes"; _tool_available["dbus-send"]="no"

    NOTIFY_STATUS=1
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body <b>" "error"
    assert_regex_count "a fallback body is not pre-escaped" "1" '^error:E Body <b>$' "$DIALOG_LOG"

    _tool_available["notify-send"]="no"; _notification_service_state="yes"; NOTIFY_STATUS=0
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "normal" "no"
    assert_empty_file "fallback=no suppresses the success dialog" "$DIALOG_LOG"
    _tool_available["notify-send"]="yes"; _notification_service_state="no"
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "normal" "no"
    assert_empty_file "fallback=no suppresses the absent-service dialog" "$DIALOG_LOG"
    _tool_available["notify-send"]="yes"; _notification_service_state="yes"; NOTIFY_STATUS=1
    test_reset_files "$NOTIFY_LOG" "$DIALOG_LOG"; send_notification "Summary" "Body" "error" "no"
    assert_line_count "fallback=no still attempts notify-send" "1" "$NOTIFY_LOG"
    assert_empty_file "fallback=no suppresses the failed-notification dialog" "$DIALOG_LOG"
}

test_domain_run "$@"
