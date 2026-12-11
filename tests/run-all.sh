#!/usr/bin/env bash
# Failures forward case output; cases write only in private temporary directories.

set -u

tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# git and jq are the non-coreutils prerequisites; the tests also use standard
# shell utilities directly. nmcli, rofi, qrencode, and the package managers are
# provided on PATH by the case that needs them.
for tool in git jq; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'run-all: %s is required by the tests\n' "$tool" >&2
        exit 2
    fi
done

shopt -s nullglob
test_scripts=("$tests_dir"/test-*.sh)
if [ "${#test_scripts[@]}" -eq 0 ]; then
    printf 'run-all: no test scripts found in %s\n' "$tests_dir" >&2
    exit 2
fi

passed=0
failed=0
failed_names=()

for test_script in "${test_scripts[@]}"; do
    name=$(basename "$test_script")
    output=$(bash "$test_script" 2>&1)
    status=$?
    summary=$(printf '%s\n' "$output" | tail -n 1)

    if [ "$status" -eq 0 ]; then
        printf 'PASS %s: %s\n' "$name" "$summary"
        passed=$((passed + 1))
    else
        printf 'FAIL %s (exit %d)\n' "$name" "$status"
        printf '%s\n' "$output" | sed 's/^/    /'
        failed=$((failed + 1))
        failed_names+=("$name")
    fi
done

printf '\n%d tests passed, %d failed\n' "$passed" "$failed"

if [ "$failed" -ne 0 ]; then
    printf 'Failed: %s\n' "${failed_names[*]}"
    exit 1
fi
