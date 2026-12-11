#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare release-metadata

test_case_release_metadata() {
    local launcher_version
    local current_older_hash expected_older_hash release_bullets
    launcher_version=$(sed -n 's/^# Version: //p' "$REPO_DIR/hyprltm-net.sh")
    assert_regex_count "the launcher has one version" 1 '^# Version: ' "$REPO_DIR/hyprltm-net.sh"
    assert_fixed_count "the README badge names the launcher version" 1 \
        "Version-v${launcher_version}-f1fa8c" "$REPO_DIR/README.md"
    assert_regex_count "the changelog dates the launcher version" 1 \
        "^## \\[v${launcher_version//./\\.}\\] - 2026-12-09$" "$REPO_DIR/CHANGELOG.md"
    assert_regex_count "the current release has a publication date" 1 \
        "^## \\[v${launcher_version//./\\.}\\] - [0-9]{4}-[0-9]{2}-[0-9]{2}$" "$REPO_DIR/CHANGELOG.md"
    current_older_hash="$(sed -n '/^## \[v0\.5\.0\]/,$p' "$REPO_DIR/CHANGELOG.md" | sha256sum | cut -d' ' -f1)"
    expected_older_hash=$(cat "$TESTS_DIR/data/release-metadata/older-releases.sha256")
    assert_equal "the older release sections are byte-for-byte unchanged" "$expected_older_hash" "$current_older_hash"
    awk -v heading="## [v$launcher_version] - 2026-12-09" \
        '$0 == heading {in_release = 1; next} /^## / {in_release = 0} in_release {print}' \
        "$REPO_DIR/CHANGELOG.md" > "$TEST_WORK/release-section"
    release_bullets=$(grep -c '^- ' "$TEST_WORK/release-section" || true)
    assert_regex_count "every 0.6.0 bullet uses the colon contract" "$release_bullets" '^- .*:' "$TEST_WORK/release-section"
    assert_fixed_count "the 0.6.0 section contains no em dash" 0 '—' "$TEST_WORK/release-section"
}

test_domain_run "$@"
