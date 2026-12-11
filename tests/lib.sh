#!/usr/bin/env bash
# Shared infrastructure for the Bash test suite. Each case runs in a fresh child
# process so module globals, traps, PATH changes, and shell options cannot leak.

# shellcheck disable=SC2329

set -u

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$TESTS_DIR/.." && pwd)"
TEST_CASE_IDS=()
TEST_CASE_ID=""
TEST_DOMAIN_ROOT="${HYPRLTM_TEST_DOMAIN_ROOT:-}"
TEST_WORK=""
TEST_RESULT_DIR=""
TEST_PASS_FILE=""
TEST_FAIL_FILE=""
TEST_SKIP_FILE=""
TEST_QUIET=0
TEST_CASE_ACTIVE=0
TEST_STANDALONE_CASE=0
TEST_IS_DOMAIN_PARENT=0
TEST_KEEP_ROOT="${HYPRLTM_TEST_KEEP_ROOT:-0}"
TEST_CHILD_PIDS=()

test_domain_declare() {
    TEST_CASE_IDS=("$@")
}

test_case_start() {
    local candidate_case="$1"
    if [[ ! "$candidate_case" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
        printf 'test_case_start: unsafe case ID: %s\n' "$candidate_case" >&2
        return 1
    fi
    local declared_case found=0
    for declared_case in "${TEST_CASE_IDS[@]}"; do
        [ "$declared_case" = "$candidate_case" ] && found=1
    done
    if [ "$found" -ne 1 ]; then
        printf 'test_case_start: undeclared case ID: %s\n' "$candidate_case" >&2
        return 1
    fi

    TEST_CASE_ID="$candidate_case"
    TEST_WORK="$TEST_DOMAIN_ROOT/cases/$TEST_CASE_ID"
    TEST_RESULT_DIR="$TEST_DOMAIN_ROOT/results/$TEST_CASE_ID"
    case "$TEST_WORK" in
        "$TEST_DOMAIN_ROOT"/cases/*) ;;
        *) printf 'test_case_start: case path escapes the test root\n' >&2; return 1 ;;
    esac
    mkdir -p "$TEST_WORK/home" "$TEST_WORK/tmp" "$TEST_WORK/bin" "$TEST_RESULT_DIR"

    TEST_PASS_FILE="$TEST_RESULT_DIR/passed"
    TEST_FAIL_FILE="$TEST_RESULT_DIR/failed"
    TEST_SKIP_FILE="$TEST_RESULT_DIR/skipped"
    printf '0\n' > "$TEST_PASS_FILE"
    printf '0\n' > "$TEST_FAIL_FILE"
    printf '0\n' > "$TEST_SKIP_FILE"
    : > "$TEST_RESULT_DIR/labels"
    : > "$TEST_RESULT_DIR/failed-labels"
    : > "$TEST_RESULT_DIR/skips"

    export HOME="$TEST_WORK/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_DATA_HOME="$HOME/.local/share"
    export XDG_CACHE_HOME="$HOME/.cache"
    export TMPDIR="$TEST_WORK/tmp"
    export HYPRLTM_TEST_WORK="$TEST_WORK"
    export HYPRLTM_TEST_STUBS="$TESTS_DIR/stubs"
    TEST_CASE_ACTIVE=1
    test_rearm_cleanup
}

test_rearm_cleanup() {
    if [ "$TEST_CASE_ACTIVE" -eq 1 ]; then
        trap 'test_case_finish' EXIT
    else
        trap 'test_cleanup "$?"' EXIT
    fi
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
}

test_child_is_owned() {
    local child_pid="$1" parent_pid
    parent_pid=$(ps -o ppid= -p "$child_pid" 2>/dev/null | tr -d ' ')
    [ "$parent_pid" = "$$" ]
}

test_cleanup() {
    local status="${1:-0}"
    if [ "${BASH_SUBSHELL:-0}" -ne 0 ]; then
        return "$status"
    fi

    if [ "$TEST_CASE_ACTIVE" -eq 1 ]; then
        test_write_result "$status"
    fi

    local child_pid attempt alive
    for child_pid in "${TEST_CHILD_PIDS[@]}"; do
        if test_child_is_owned "$child_pid"; then
            kill "$child_pid" 2>/dev/null || true
        fi
    done
    for attempt in {1..20}; do
        alive=0
        for child_pid in "${TEST_CHILD_PIDS[@]}"; do
            if test_child_is_owned "$child_pid"; then
                alive=1
            fi
        done
        [ "$alive" -eq 0 ] && break
        sleep 0.05
    done
    for child_pid in "${TEST_CHILD_PIDS[@]}"; do
        if test_child_is_owned "$child_pid"; then
            kill -KILL "$child_pid" 2>/dev/null || true
        fi
    done
    for child_pid in "${TEST_CHILD_PIDS[@]}"; do
        wait "$child_pid" 2>/dev/null || true
    done
    TEST_CHILD_PIDS=()

    if [ "$TEST_KEEP_ROOT" -eq 0 ] && [ -n "$TEST_WORK" ] && [ -d "$TEST_WORK" ]; then
        rm -rf -- "$TEST_WORK"
    fi
    if [ "$TEST_IS_DOMAIN_PARENT" -eq 1 ] && [ "$TEST_KEEP_ROOT" -eq 0 ] && [ -n "$TEST_DOMAIN_ROOT" ] && [ -d "$TEST_DOMAIN_ROOT" ]; then
        rm -rf -- "$TEST_DOMAIN_ROOT"
    fi
    return "$status"
}

test_write_result() {
    local status="$1"
    [ -n "$TEST_RESULT_DIR" ] || return 0
    [ -f "$TEST_PASS_FILE" ] || return 0
    {
        printf 'status=%d\n' "$status"
        printf 'passed=%d\n' "$(cat "$TEST_PASS_FILE")"
        printf 'failed=%d\n' "$(cat "$TEST_FAIL_FILE")"
        printf 'skipped=%d\n' "$(cat "$TEST_SKIP_FILE")"
    } > "$TEST_RESULT_DIR/result"
}

test_increment() {
    local counter_file="$1"
    local current
    current=$(cat "$counter_file")
    printf '%d\n' "$((current + 1))" > "$counter_file"
}

test_pass() {
    local label="$1"
    test_increment "$TEST_PASS_FILE"
    printf '%s\n' "$label" >> "$TEST_RESULT_DIR/labels"
    if [ "$TEST_QUIET" -eq 0 ]; then
        printf 'PASS %s\n' "$label"
    fi
}

test_fail() {
    local label="$1" detail="${2:-}"
    test_increment "$TEST_FAIL_FILE"
    printf '%s\n' "$label" >> "$TEST_RESULT_DIR/failed-labels"
    if [ -n "$detail" ]; then
        printf 'FAIL %s: %s\n' "$label" "$detail"
    else
        printf 'FAIL %s\n' "$label"
    fi
}

test_skip() {
    local label="$1" reason="${2:-}"
    test_increment "$TEST_SKIP_FILE"
    printf '%s\t%s\n' "$label" "$reason" >> "$TEST_RESULT_DIR/skips"
    if [ -n "$reason" ]; then
        printf 'SKIP %s: %s\n' "$label" "$reason"
    else
        printf 'SKIP %s\n' "$label"
    fi
}

test_abort() {
    local label="$1" detail="${2:-}"
    test_fail "$label" "$detail"
    exit 1
}

test_case_quiet() {
    TEST_QUIET=1
}

assert_equal() {
    local label="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        test_pass "$label"
    else
        test_fail "$label" "expected [$expected] got [$actual]"
    fi
}

assert_status() {
    local label="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        test_pass "$label"
    else
        test_fail "$label" "expected status $expected got $actual"
    fi
}

# Rofi draws the message in one row of a 58-cell budget. Count characters in a
# UTF-8 locale because an ellipsis is one cell, not the three bytes a C locale
# would report.
assert_fits_cells() {
    local label="$1" max_cells="$2" text="$3"
    (
        local locale_name="${LC_ALL:-${LANG:-C}}"
        case "$locale_name" in
            *UTF-8*|*utf8*|*UTF8*) ;;
            *) locale_name=C.UTF-8 ;;
        esac
        export LC_ALL="$locale_name"
        if [ "${#text}" -le "$max_cells" ]; then
            test_pass "$label"
        else
            test_fail "$label" "${#text} cells: $text"
        fi
    )
}

assert_nonzero_status() {
    local label="$1" actual="$2"
    if [ "$actual" -ne 0 ]; then
        test_pass "$label"
    else
        test_fail "$label" "expected nonzero status got $actual"
    fi
}

assert_literal_line_substring() {
    local label="$1" needle="$2" file="$3"
    if grep -qF -- "$needle" "$file" 2>/dev/null; then
        test_pass "$label"
    else
        test_fail "$label" "[$needle] not in $file"
    fi
}

assert_whole_text_substring() {
    local label="$1" needle="$2" file="$3"
    local content
    if [ ! -f "$file" ]; then
        test_fail "$label" "missing file $file"
        return 0
    fi
    content=$(cat -- "$file")
    case "$content" in
        *"$needle"*) test_pass "$label" ;;
        *) test_fail "$label" "[$needle] not in whole text of $file" ;;
    esac
}

assert_lacks_literal_line() {
    local label="$1" needle="$2" file="$3"
    if grep -qF -- "$needle" "$file" 2>/dev/null; then
        test_fail "$label" "[$needle] unexpectedly in $file"
    else
        test_pass "$label"
    fi
}

assert_lacks_whole_text() {
    local label="$1" needle="$2" file="$3"
    local content
    if [ ! -f "$file" ]; then
        test_fail "$label" "missing file $file"
        return 0
    fi
    content=$(cat -- "$file")
    case "$content" in
        *"$needle"*) test_fail "$label" "[$needle] unexpectedly in whole text of $file" ;;
        *) test_pass "$label" ;;
    esac
}

assert_byte_equal() {
    local label="$1" expected_file="$2" actual_file="$3"
    if cmp -s -- "$expected_file" "$actual_file"; then
        test_pass "$label"
    else
        test_fail "$label" "$actual_file differs from $expected_file"
    fi
}

assert_path_exists() {
    local label="$1" path="$2"
    if [ -e "$path" ] || [ -L "$path" ]; then
        test_pass "$label"
    else
        test_fail "$label" "missing path $path"
    fi
}

assert_path_absent() {
    local label="$1" path="$2"
    if [ ! -e "$path" ] && [ ! -L "$path" ]; then
        test_pass "$label"
    else
        test_fail "$label" "unexpected path $path"
    fi
}

assert_executable() {
    local label="$1" path="$2"
    if [ -x "$path" ]; then
        test_pass "$label"
    else
        test_fail "$label" "$path is not executable"
    fi
}

assert_symlink_target() {
    local label="$1" expected="$2" path="$3"
    local actual
    actual=$(readlink "$path" 2>/dev/null || true)
    assert_equal "$label" "$expected" "$actual"
}

# Cleanup assertions treat a missing path as empty.
assert_empty_file() {
    local label="$1" file="$2"
    if [ ! -s "$file" ]; then
        test_pass "$label"
    else
        test_fail "$label" "$file is not empty"
    fi
}

assert_line_count() {
    local label="$1" expected="$2" file="$3"
    local actual
    actual=$(wc -l < "$file" | tr -d ' ')
    assert_equal "$label" "$expected" "$actual"
}

assert_fixed_count() {
    local label="$1" expected="$2" needle="$3" file="$4" actual
    actual=$(grep -cF -- "$needle" "$file" 2>/dev/null || true)
    assert_equal "$label" "$expected" "${actual:-0}"
}

assert_regex_count() {
    local label="$1" expected="$2" pattern="$3" file="$4" actual
    actual=$(grep -cE -- "$pattern" "$file" 2>/dev/null || true)
    assert_equal "$label" "$expected" "${actual:-0}"
}

assert_command_status() {
    local label="$1" expected="$2"
    shift 2
    "$@" >/dev/null 2>&1
    local status=$?
    assert_status "$label" "$expected" "$status"
}

assert_command_output() {
    local label="$1" expected="$2"
    shift 2
    local actual
    actual=$("$@" 2>/dev/null)
    assert_equal "$label" "$expected" "$actual"
}

test_count_lines() {
    wc -l < "$1" | tr -d ' '
}

test_run_tracked() {
    "$@" &
    local child_pid=$!
    test_track_pid "$child_pid"
    test_wait_tracked "$child_pid"
}

test_noop_spinner() {
    show_loading_notification() { :; }
    kill_loading_notification() { :; }
}

test_load_ui_fixture() {
    source "$REPO_DIR/modules/i18n.sh" || return 1
    local icon_name icon_suffix
    while IFS= read -r icon_name; do
        icon_suffix="${icon_name#icon_}"
        printf -v "$icon_name" 'ICON_%s' "${icon_suffix^^}"
    done < <(grep -oE '^icon_[a-z_]+=' "$REPO_DIR/modules/core.sh" | cut -d= -f1)
}

test_source_core() {
    local app_dir="${1:-$REPO_DIR}"
    printf '_script_dir=%q\n' "$app_dir"
    cat <<'EOF'
source "$REPO_DIR/modules/lib.sh" || return 1
source "$REPO_DIR/modules/i18n.sh" || return 1
source "$REPO_DIR/modules/core.sh" || return 1
cleanup
TEMP_DIR="$TEST_WORK/tempdir"
mkdir -p "$TEMP_DIR"
test_rearm_cleanup
EOF
}

test_load_function() {
    local source_file="$1" function_name="$2" definitions
    definitions=$(grep -cE "^${function_name}\(\)[[:space:]]*\{" "$source_file" || true)
    if [ "$definitions" -ne 1 ]; then
        printf 'test_load_function: expected one definition of %s in %s, found %s\n' \
            "$function_name" "$source_file" "$definitions" >&2
        unset -f "$function_name" 2>/dev/null || true
        return 1
    fi
    unset -f "$function_name" 2>/dev/null || true
    # shellcheck disable=SC1090
    source <(awk -v name="$function_name" '
        $0 ~ "^" name "\\(\\)[[:space:]]*\\{" { printing = 1 }
        printing { print }
        printing && /^}/ { exit }
    ' "$source_file")
}

test_load_functions() {
    local source_file="$1"
    shift
    local function_name
    for function_name in "$@"; do
        test_load_function "$source_file" "$function_name" || return 1
    done
}

test_load_assignment() {
    local source_file="$1" assignment_name="$2" definitions declaration
    definitions=$(grep -cE "^${assignment_name}=" "$source_file" || true)
    if [ "$definitions" -ne 1 ]; then
        printf 'test_load_assignment: expected one assignment of %s in %s, found %s\n' \
            "$assignment_name" "$source_file" "$definitions" >&2
        unset "$assignment_name" 2>/dev/null || true
        return 1
    fi
    declaration=$(awk -v name="$assignment_name" '
        $0 ~ "^" name "=" {
            starts++
            printing = 1
            if ($0 !~ /\([[:space:]]*$/) {
                scalar = 1
                print
                exit
            }
        }
        printing { print }
        printing && /^[[:space:]]*\)[[:space:]]*$/ {
            closed = 1
            exit
        }
        END {
            if (starts != 1 || (!scalar && !closed)) exit 1
        }
    ' "$source_file") || {
        printf 'test_load_assignment: incomplete declaration of %s in %s\n' \
            "$assignment_name" "$source_file" >&2
        unset "$assignment_name" 2>/dev/null || true
        return 1
    }
    unset "$assignment_name" 2>/dev/null || true
    source /dev/stdin <<< "$declaration"
}

test_reset_files() {
    local file
    for file in "$@"; do
        mkdir -p "$(dirname "$file")"
        : > "$file"
    done
}

test_prepend_path() {
    export PATH="$1:$PATH"
}

test_install_stub() {
    local stub_relative="$1" tool_name="${2:-$(basename "$1")}"
    mkdir -p "$(dirname "$TEST_WORK/bin/$tool_name")"
    install -m 755 -T -- "$TESTS_DIR/stubs/$stub_relative" "$TEST_WORK/bin/$tool_name"
    test_prepend_path "$TEST_WORK/bin"
}

test_install_noop_stubs() {
    local tool_name stub_dir="$TEST_WORK/noop-stubs"
    mkdir -p "$stub_dir"
    for tool_name in "$@"; do
        printf '#!/bin/sh\nexit 0\n' > "$stub_dir/$tool_name"
        chmod +x "$stub_dir/$tool_name"
    done
    test_prepend_path "$stub_dir"
}

test_queue_init() {
    : > "$1"
}

test_queue_append() {
    local queue_file="$1"
    shift
    printf '%s\n' "$@" >> "$queue_file"
}

test_queue_next() {
    local queue_file="$1" first remaining
    [ -s "$queue_file" ] || return 1
    IFS= read -r first < "$queue_file" || true
    mapfile -t remaining < <(tail -n +2 "$queue_file")
    if [ "${#remaining[@]}" -eq 0 ]; then
        : > "$queue_file"
    else
        printf '%s\n' "${remaining[@]}" > "$queue_file"
    fi
    printf '%s\n' "$first"
}

test_track_pid() {
    TEST_CHILD_PIDS+=("$1")
}

test_untrack_pid() {
    local target_pid="$1" index
    for index in "${!TEST_CHILD_PIDS[@]}"; do
        if [ "${TEST_CHILD_PIDS[$index]}" = "$target_pid" ]; then
            unset "TEST_CHILD_PIDS[$index]"
        fi
    done
    if [ "${#TEST_CHILD_PIDS[@]}" -gt 0 ]; then
        TEST_CHILD_PIDS=("${TEST_CHILD_PIDS[@]}")
    else
        TEST_CHILD_PIDS=()
    fi
}

test_wait_tracked() {
    local target_pid="$1" status
    wait "$target_pid" 2>/dev/null
    status=$?
    test_untrack_pid "$target_pid"
    return "$status"
}

test_case_finish() {
    local status=$?
    if [ "${BASH_SUBSHELL:-0}" -ne 0 ]; then
        return "$status"
    fi
    TEST_CASE_ACTIVE=0
    test_write_result "$status"
    local passed failed skipped
    passed=$(cat "$TEST_PASS_FILE")
    failed=$(cat "$TEST_FAIL_FILE")
    skipped=$(cat "$TEST_SKIP_FILE")
    printf '\n%d passed, %d failed' "$passed" "$failed"
    if [ "$skipped" -ne 0 ]; then
        printf ', %d skipped' "$skipped"
    fi
    printf '\n'
    test_cleanup "$status"
    if [ "$TEST_STANDALONE_CASE" -eq 1 ] && [ -n "$TEST_DOMAIN_ROOT" ]; then
        if [ "$TEST_KEEP_ROOT" -eq 1 ]; then
            printf 'TEST_ROOT=%s\n' "$TEST_DOMAIN_ROOT"
        else
            rm -rf -- "$TEST_DOMAIN_ROOT"
        fi
    fi
    [ "$failed" -eq 0 ]
}

test_domain_run() {
    if [ "${1:-}" = "--case" ]; then
        [ "$#" -eq 2 ] || exit 2
        if [ -n "$TEST_DOMAIN_ROOT" ]; then
            case "$TEST_DOMAIN_ROOT" in
                "${TMPDIR:-/tmp}"/hyprltm-tests.*) ;;
                *) printf 'test domain root is outside the private temporary area\n' >&2; exit 2 ;;
            esac
            if [ ! -f "$TEST_DOMAIN_ROOT/.owner" ] || \
                [ "$(cat "$TEST_DOMAIN_ROOT/.owner")" != "$TEST_DOMAIN_ROOT" ] || \
                [ "$(stat -c '%a' "$TEST_DOMAIN_ROOT")" != "700" ]; then
                printf 'test domain root was not created by the harness\n' >&2
                exit 2
            fi
        else
            TEST_DOMAIN_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/hyprltm-tests.XXXXXX")
            chmod 700 "$TEST_DOMAIN_ROOT"
            printf '%s\n' "$TEST_DOMAIN_ROOT" > "$TEST_DOMAIN_ROOT/.owner"
            export HYPRLTM_TEST_DOMAIN_ROOT="$TEST_DOMAIN_ROOT"
            TEST_STANDALONE_CASE=1
        fi
        test_case_start "$2" || exit 2
        shift 2
        trap 'test_case_finish' EXIT
        "test_case_${TEST_CASE_ID//-/_}"
        case_status=$?
        if [ "$(cat "$TEST_FAIL_FILE")" -ne 0 ]; then
            exit 1
        fi
        exit "$case_status"
    fi

    [ "$#" -eq 0 ] || exit 2
    TEST_DOMAIN_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/hyprltm-tests.XXXXXX")
    chmod 700 "$TEST_DOMAIN_ROOT"
    printf '%s\n' "$TEST_DOMAIN_ROOT" > "$TEST_DOMAIN_ROOT/.owner"
    export HYPRLTM_TEST_ORIGINAL_PATH="$PATH"
    TEST_IS_DOMAIN_PARENT=1
    test_rearm_cleanup

    local case_id output status result_file output_file child_pid
    local total_passed=0 total_failed=0 total_skipped=0
    local passed_cases=0 failed_cases=0
    for case_id in "${TEST_CASE_IDS[@]}"; do
        result_file="$TEST_DOMAIN_ROOT/results/$case_id/result"
        output_file="$TEST_DOMAIN_ROOT/results/$case_id/output"
        mkdir -p "$(dirname "$output_file")"
        HYPRLTM_TEST_DOMAIN_ROOT="$TEST_DOMAIN_ROOT" bash "$0" --case "$case_id" > "$output_file" 2>&1 &
        child_pid=$!
        test_track_pid "$child_pid"
        wait "$child_pid"
        status=$?
        test_untrack_pid "$child_pid"
        output=$(cat "$output_file")

        if [ -f "$result_file" ]; then
            local case_passed case_failed case_skipped
            case_passed=$(sed -n 's/^passed=//p' "$result_file")
            case_failed=$(sed -n 's/^failed=//p' "$result_file")
            case_skipped=$(sed -n 's/^skipped=//p' "$result_file")
            total_passed=$((total_passed + case_passed))
            total_failed=$((total_failed + case_failed))
            total_skipped=$((total_skipped + case_skipped))
        else
            case_failed=1
            total_failed=$((total_failed + 1))
        fi

        if [ "$status" -eq 0 ] && [ -f "$result_file" ] && [ "$case_failed" -eq 0 ]; then
            passed_cases=$((passed_cases + 1))
        else
            printf 'FAIL %s case %s (exit %d)\n' "$(basename "$0")" "$case_id" "$status"
            printf '%s\n' "$output" | sed 's/^/    /'
            failed_cases=$((failed_cases + 1))
        fi
    done

    printf '%d cases passed, %d failed\n' "$passed_cases" "$failed_cases"
    printf '%d passed, %d failed' "$total_passed" "$total_failed"
    if [ "$total_skipped" -ne 0 ]; then
        printf ', %d skipped' "$total_skipped"
    fi
    printf '\n'
    [ "$failed_cases" -eq 0 ] && [ "$total_failed" -eq 0 ]
}
