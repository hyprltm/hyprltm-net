#!/usr/bin/env bash

# shellcheck disable=SC2329

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare assertions queues loading isolation counters helpers cleanup-rearm process-cleanup process-reaped

test_case_assertions() {
    local text_file="$TEST_WORK/text.txt"
    printf 'alpha\nbeta\n' > "$text_file"
    : > "$TEST_WORK/empty.txt"

    assert_equal "equal strings" "same" "same"
    assert_equal "equal multiline strings" $'alpha\nbeta' $'alpha\nbeta'
    assert_status "equal statuses" "0" "0"
    assert_nonzero_status "nonzero status" "7"
    assert_literal_line_substring "literal line substring" "beta" "$text_file"
    assert_whole_text_substring "whole text substring" $'alpha\nbeta' "$text_file"
    assert_lacks_literal_line "literal line absence" "gamma" "$text_file"
    assert_lacks_whole_text "whole text absence" "gamma" "$text_file"
    assert_path_exists "path existence" "$text_file"
    assert_path_absent "path absence" "$TEST_WORK/missing"
    assert_executable "executable file" "$(command -v bash)"
    ln -s "$text_file" "$TEST_WORK/link"
    assert_symlink_target "symlink target" "$text_file" "$TEST_WORK/link"
    assert_empty_file "empty file" "$TEST_WORK/empty.txt"
    assert_line_count "line count" "2" "$text_file"

    assert_equal "intentional mismatch" "expected" "actual"
    local mismatch_failures
    mismatch_failures=$(cat "$TEST_FAIL_FILE")
    if [ "$mismatch_failures" -eq 1 ]; then
        printf '0\n' > "$TEST_FAIL_FILE"
        test_pass "mismatch increments failure counter"
    else
        test_fail "mismatch increments failure counter" "expected 1 got $mismatch_failures"
    fi
    assert_lacks_whole_text "missing whole-text file fails" "needle" "$TEST_WORK/missing"
    local missing_failures
    missing_failures=$(cat "$TEST_FAIL_FILE")
    if [ "$missing_failures" -eq 1 ]; then
        printf '0\n' > "$TEST_FAIL_FILE"
        test_pass "missing file increments failure counter"
    else
        test_fail "missing file increments failure counter" "expected 1 got $missing_failures"
    fi
}

test_case_queues() {
    local queue_file="$TEST_WORK/queue"
    printf 'one\n\nthree\n' > "$queue_file"
    assert_equal "first queue value" "one" "$(test_queue_next "$queue_file")"
    assert_equal "empty middle queue value" "" "$(test_queue_next "$queue_file")"
    assert_equal "last queue value" "three" "$(test_queue_next "$queue_file")"
    if test_queue_next "$queue_file" >/dev/null; then
        test_fail "empty queue reports exhaustion"
    else
        test_pass "empty queue reports exhaustion"
    fi
    assert_empty_file "queue is empty after exhaustion" "$queue_file"
}

test_case_loading() {
    local source_file="$TEST_WORK/functions.sh"
    cat > "$source_file" <<'EOF'
sample_function() {
    printf 'loaded\n'
}
SAMPLE_ARRAY=(one two three)
EOF
    test_load_function "$source_file" sample_function
    assert_equal "function loader extracts one definition" "loaded" "$(sample_function)"
    test_load_assignment "$source_file" SAMPLE_ARRAY
    assert_equal "assignment loader extracts one declaration" "three" "${SAMPLE_ARRAY[2]}"

    cat > "$source_file" <<'EOF'
duplicate_function() { printf 'one\n'; }
duplicate_function() { printf 'two\n'; }
EOF
    duplicate_function() { printf 'stub\n'; }
    if test_load_function "$source_file" duplicate_function 2>/dev/null; then
        test_fail "duplicate function definition is rejected"
    else
        test_pass "duplicate function definition is rejected"
    fi
    if declare -F duplicate_function >/dev/null; then
        test_fail "failed function load removes the old stub"
    else
        test_pass "failed function load removes the old stub"
    fi
}

test_case_isolation() {
    if [ "${HARNESS_LEAKED_VALUE:-}" = "leaked" ]; then
        test_fail "child cases do not share shell variables"
    else
        test_pass "child cases do not share shell variables"
    fi
    export HARNESS_LEAKED_VALUE="leaked"
    assert_equal "case can set its own environment" "leaked" "$HARNESS_LEAKED_VALUE"
}

test_case_counters() {
    local captured captured_count quiet_count
    TEST_QUIET=1
    captured=$(assert_equal "assertion inside command substitution" "counted" "counted")
    TEST_QUIET=0
    captured_count=$(cat "$TEST_PASS_FILE")
    assert_equal "command substitution returns no stdout" "" "$captured"
    assert_equal "file-backed counter survives command substitution" "1" "$captured_count"
    test_case_quiet
    assert_equal "quiet assertion still counts" "counted" "counted"
    quiet_count=$(cat "$TEST_PASS_FILE")
    assert_equal "quiet mode increments counter" "4" "$quiet_count"
}

test_case_helpers() {
    local text_file="$TEST_WORK/helpers.txt"
    printf 'alpha\nbeta\n' > "$text_file"
    assert_fixed_count "fixed-string count" "1" "alpha" "$text_file"
    assert_regex_count "regex count" "1" '^b.*a$' "$text_file"
    assert_command_status "successful command status" "0" true
    assert_command_status "failed command status" "1" bash -c 'exit 1'
    assert_command_output "command output" "value" printf '%s' "value"
    assert_equal "line counter" "2" "$(test_count_lines "$text_file")"
    test_noop_spinner
    assert_status "no-op spinner start" "0" "$(show_loading_notification; echo $?)"
    assert_status "no-op spinner stop" "0" "$(kill_loading_notification; echo $?)"
    test_run_tracked true
    assert_status "tracked command status" "0" "$?"
    LANGUAGE='' LC_ALL='' LANG='' test_load_ui_fixture
    assert_equal "UI fixture loads English" "Available Networks" "$tr_available_networks_message"
    assert_equal "UI fixture initializes icons" "ICON_WIFI_PROMPT" "$icon_wifi_prompt"
}

test_case_cleanup_rearm() {
    local original_case="$TEST_CASE_ID" original_work="$TEST_WORK" fake_root status
    test_rearm_cleanup
    assert_equal "cleanup can be re-armed inside a case" "ready" "ready"
    if test_case_start "../../../home/example" >/dev/null 2>&1; then
        test_fail "path-like case selector is rejected"
    else
        test_pass "path-like case selector is rejected"
    fi
    assert_equal "rejected selector leaves the workspace unchanged" "$original_work" "$TEST_WORK"
    assert_equal "rejected selector leaves the case ID unchanged" "$original_case" "$TEST_CASE_ID"
    if test_case_start not-declared >/dev/null 2>&1; then
        test_fail "undeclared case selector is rejected"
    else
        test_pass "undeclared case selector is rejected"
    fi

    fake_root="$TEST_WORK/fake-root"
    mkdir -m 700 "$fake_root"
    printf '%s\n' "$fake_root" > "$fake_root/.owner"
    HYPRLTM_TEST_DOMAIN_ROOT="$fake_root" bash "$TESTS_DIR/test-harness.sh" --case assertions >/dev/null 2>&1
    status=$?
    assert_status "unowned domain root is rejected" "2" "$status"
    assert_path_exists "rejected domain root is not deleted" "$fake_root"

    sleep 0 &
    local child_pid=$!
    test_track_pid "$child_pid"
    test_wait_tracked "$child_pid"
    assert_equal "reaped PID is removed from tracking" "0" "${#TEST_CHILD_PIDS[@]}"
}

test_case_process_cleanup() {
    sleep 30 &
    local child_pid=$!
    test_track_pid "$child_pid"
    printf '%s\n' "$child_pid" > "$TEST_DOMAIN_ROOT/cleanup.pid"
    assert_equal "tracked child starts" "0" "$(kill -0 "$child_pid" 2>/dev/null; echo $?)"
}

test_case_process_reaped() {
    local child_pid
    child_pid=$(cat "$TEST_DOMAIN_ROOT/cleanup.pid")
    if kill -0 "$child_pid" 2>/dev/null; then
        test_fail "tracked child is stopped and reaped"
    else
        test_pass "tracked child is stopped and reaped"
    fi
}

test_domain_run "$@"
