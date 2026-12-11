#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare loading-spinner

pid_alive() { ps -p "$1" >/dev/null 2>&1 && printf yes || printf no; }

test_case_loading_spinner() {
    test_load_function "$REPO_DIR/modules/core.sh" kill_loading_notification
    LOADING_ROFI_PID=""
    assert_command_status "no spinner is a no-op" "0" kill_loading_notification

    local spinner_pid
    sleep 30 &
    spinner_pid=$!
    test_track_pid "$spinner_pid"
    LOADING_ROFI_PID="$spinner_pid"
    assert_command_output "the stand-in spinner is running" "yes" pid_alive "$spinner_pid"
    kill_loading_notification
    assert_command_output "the spinner is gone when the function returns" "no" pid_alive "$spinner_pid"
    assert_equal "the pid is cleared" "" "$LOADING_ROFI_PID"
    test_wait_tracked "$spinner_pid" || true

    local stubborn_pid stubborn_status start elapsed
    bash -c 'trap "" TERM; exec sleep 30' &
    stubborn_pid=$!
    test_track_pid "$stubborn_pid"
    sleep 0.2
    LOADING_ROFI_PID="$stubborn_pid"
    start=$(date +%s)
    kill_loading_notification
    elapsed=$(( $(date +%s) - start ))
    assert_command_output "a stubborn spinner is cleared" "no" pid_alive "$stubborn_pid"
    assert_equal "the wait stays bounded" "yes" "$([ "$elapsed" -le 3 ] && echo yes || echo no)"
    test_wait_tracked "$stubborn_pid"
    stubborn_status=$?
    assert_status "a stubborn spinner is reaped after SIGKILL" 137 "$stubborn_status"
}

test_domain_run "$@"
