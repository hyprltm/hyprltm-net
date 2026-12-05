#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare project-stats

test_case_project_stats() {
    local work="$TEST_WORK"
    mkdir -p "$work/scripts" "$work/assets" "$work/fixtures" "$work/fixtures-fail"
    cp "$REPO_DIR/scripts/project-stats.sh" "$work/scripts/"
    export SYSTEM_STATS_ARGV_LOG="$work/curl-argv.log" SYSTEM_STATS_STDIN_LOG="$work/curl-stdin.log"
    export SYSTEM_STATS_FIXTURES="$work/fixtures" GITHUB_TOKEN="fixture-value"
    test_reset_files "$SYSTEM_STATS_ARGV_LOG" "$SYSTEM_STATS_STDIN_LOG"
    test_install_stub system/project-stats-curl curl
    cp "$TESTS_DIR/data/project-stats/"{repository,stars-first,stars-empty}.json "$SYSTEM_STATS_FIXTURES/"
    cp "$TESTS_DIR/data/project-stats/repository.json" "$work/fixtures-fail/"
    local light="$work/assets/project-stats.svg" dark="$work/assets/project-stats-dark.svg"
    run_script() { SYSTEM_STATS_FIXTURES="$1" bash "$work/scripts/project-stats.sh" > "$work/run.log" 2>&1; }

    env -u GITHUB_TOKEN SYSTEM_STATS_FIXTURES="$work/fixtures" bash "$work/scripts/project-stats.sh" > "$work/no-token.log" 2>&1
    local status=$?
    assert_nonzero_status "a missing token exits non-zero" "$status"
    assert_whole_text_substring "the missing token is explained" "GITHUB_TOKEN is required" "$work/no-token.log"
    assert_equal "a missing token sends no request" 0 "$(test_count_lines "$SYSTEM_STATS_ARGV_LOG")"
    assert_equal "a missing token writes no curl config" 0 "$(test_count_lines "$SYSTEM_STATS_STDIN_LOG")"

    run_script "$work/fixtures"; status=$?
    assert_status "the renderer exits cleanly" 0 "$status"
    assert_equal "the light variant is written" yes "$([ -s "$light" ] && echo yes || echo no)"
    assert_equal "the dark variant is written" yes "$([ -s "$dark" ] && echo yes || echo no)"
    local request_count; request_count=$(test_count_lines "$SYSTEM_STATS_ARGV_LOG")
    assert_lacks_whole_text "curl argv contains no token" "$GITHUB_TOKEN" "$SYSTEM_STATS_ARGV_LOG"
    assert_fixed_count "every curl invocation reads config from stdin" "$request_count" '--config -' "$SYSTEM_STATS_ARGV_LOG"
    assert_fixed_count "every request carries an Accept header on stdin" "$request_count" 'header = "Accept: ' "$SYSTEM_STATS_STDIN_LOG"
    assert_fixed_count "every request carries the token in config stdin" "$request_count" "Authorization: Bearer ${GITHUB_TOKEN}" "$SYSTEM_STATS_STDIN_LOG"
    assert_fixed_count "every request carries the API version in config stdin" "$request_count" 'X-GitHub-Api-Version: 2022-11-28' "$SYSTEM_STATS_STDIN_LOG"
    assert_whole_text_substring "the repository request uses the JSON Accept header" 'Accept: application/vnd.github+json' "$SYSTEM_STATS_STDIN_LOG"
    assert_whole_text_substring "the stargazers request uses the star Accept header" 'Accept: application/vnd.github.star+json' "$SYSTEM_STATS_STDIN_LOG"

    local before; before="$(md5sum "$light" "$dark")"
    run_script "$work/fixtures-fail"; status=$?
    assert_nonzero_status "a failed request exits non-zero" "$status"
    assert_equal "a failed request keeps the previous chart" "$before" "$(md5sum "$light" "$dark")"
    assert_equal "a failed request leaves no temporary file" none \
        "$(find "$work/assets" -name '*.tmp' -print -quit | grep -q . && echo leftover || echo none)"
}

test_domain_run "$@"
