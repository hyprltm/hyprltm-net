#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare install distro-family

assert_paths_state() {
    local label="$1" expected="$2" flag="$3" actual=present path
    shift 3
    for path in "$@"; do
        case "$flag" in
            e) [ -e "$path" ] || actual=absent ;;
            f) [ -f "$path" ] || actual=absent ;;
            L) [ -L "$path" ] || actual=absent ;;
            d) [ -d "$path" ] || actual=absent ;;
        esac
    done
    assert_equal "$label" "$expected" "$actual"
}

files_match() { cmp -s -- "$1" "$2" && printf same || printf changed; }
assert_byte_equal() { assert_command_output "$1" same files_match "$2" "$3"; }
snapshot_manifest() {
    local manifest="$1" kind checksum path
    while IFS=$'\t' read -r kind checksum path; do
        [ -n "$path" ] || continue
        case "$kind" in
            symlink) printf 'symlink\t%s\t%s\n' "$(readlink "$path")" "$path" ;;
            *) printf 'file\t%s\t%s\n' "$(sha256sum < "$path" | cut -d' ' -f1)" "$path" ;;
        esac
    done < "$manifest"
}
backup_file_for() { awk -F '\t' -v path="$1" '$1 == path { print $3; exit }' "$2/paths"; }
assert_no_bak_files() {
    assert_equal "$1" "0" "$(find "$2" -name '*.bak' | test_count_lines /dev/stdin)"
}
assert_no_install_backups() {
    assert_equal "$1" "0" "$(find "$TMPDIR" -maxdepth 1 -name 'hyprltm-net-install-backup.*' | test_count_lines /dev/stdin)"
}

test_case_install() {
    local work="$TEST_WORK"
    export TMPDIR="$work/tmp"
    test_install_noop_stubs rofi nmcli qrencode dnsmasq
    test_install_stub system/sudo sudo
    export SYSTEM_SUDO_LOG="$work/sudo.log"

    install_into() {
        local home="$1"
        (cd "$REPO_DIR" && env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
            bash setup.sh --checkout --yes > "$work/install.log" 2>&1)
    }
    install_without_yes() {
        local home="$1" log="$2"
        (cd "$REPO_DIR" && env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
            bash setup.sh --checkout < /dev/null > "$log" 2>&1)
    }
    install_desktop_into() {
        local home="$1" log="$2"
        (cd "$REPO_DIR" && env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
            bash setup.sh --checkout --yes > "$log" 2>&1)
    }
    install_with_stubs() {
        local home="$1" stub_dir="$2" log="$3"
        local destination="${4:-$1/.local/share/applications/hyprltm-net.desktop}"
        (cd "$REPO_DIR" && env PATH="$stub_dir:$PATH" HOME="$home" \
            XDG_DATA_HOME= XDG_CONFIG_HOME= PROBE_FAILURE_LOG="$work/failure-tools.log" \
            PROBE_FAIL_DESTINATION="$destination" PROBE_REAL_CP="$(command -v cp)" \
            PROBE_REAL_INSTALL="$(command -v install)" bash setup.sh --checkout --yes > "$log" 2>&1)
    }
    uninstall_from() {
        local home="$1"
        shift
        (cd "$REPO_DIR" && printf 'y\n' | env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
            bash uninstall.sh "$@" > "$work/uninstall.log" 2>&1)
    }
    uninstall_with_stubs() {
        local home="$1" stub_dir="$2" log="$3" fail_path="$4"
        shift 4
        (cd "$REPO_DIR" && printf 'y\n' | env PATH="$stub_dir:$PATH" HOME="$home" \
            XDG_DATA_HOME= XDG_CONFIG_HOME= PROBE_FAIL_PATH="$fail_path" \
            PROBE_REAL_RM="$(command -v rm)" bash uninstall.sh "$@" > "$log" 2>&1)
    }
    check_failed_install() {
        local label="$1" status="$2" home="$3" log="$4"
        local data="$home/.local/share/hyprltm-net"
        assert_status "$label exits non-zero" "1" "$status"
        assert_fixed_count "$label prints no completion banner" "0" 'Installation Complete!' "$log"
        assert_command_output "$label preserves the old manifest" same files_match \
            "$data/.installed-files" "$work/expected-manifest"
        assert_equal "$label removes its staged manifest" "0" \
            "$(find "$data" -maxdepth 1 -name '.installed-files.tmp.*' | test_count_lines /dev/stdin)"
        assert_no_install_backups "$label removes its rollback backup"
    }
    manifest_matches() {
        local home="$1" manifest="$1/.local/share/hyprltm-net/.installed-files"
        local kind checksum path output matches=yes
        while IFS=$'\t' read -r kind checksum path; do
            [ -n "$path" ] || continue
            case "$kind" in
                symlink) [ "$(readlink "$path")" = "$checksum" ] || matches=no ;;
                *) output=$(sha256sum < "$path") || matches=no; [ "${output%% *}" = "$checksum" ] || matches=no ;;
            esac
        done < "$manifest"
        printf '%s\n' "$matches"
    }

    local home="$work/home1" data install_status expected_modules expected_translations installed_paths
    mkdir -p "$home/.local/bin/modules" "$home/.config/rofi/themes"
    printf '#!/bin/sh\n# unrelated\n' > "$home/.local/bin/modules/notes.sh"
    printf 'user custom theme\n' > "$home/.config/rofi/themes/hyprltm-net.rasi"
    install_into "$home"
    install_status=$?
    data="$home/.local/share/hyprltm-net"
    assert_status "installer exit status" "0" "$install_status"
    assert_fixed_count "fresh install prints the completion banner" "1" 'Installation Complete!' "$work/install.log"
    assert_equal "fresh install leaves no staged manifest" "0" \
        "$(find "$data" -maxdepth 1 -name '.installed-files.tmp.*' | test_count_lines /dev/stdin)"
    assert_executable "runtime launcher installed" "$data/hyprltm-net"
    assert_symlink_target "launcher is a symlink" "$data/hyprltm-net" "$home/.local/bin/hyprltm-net"
    expected_modules=$(find "$REPO_DIR/modules" -maxdepth 1 -name '*.sh' | test_count_lines /dev/stdin)
    assert_equal "modules installed" "$expected_modules" \
        "$(find "$data/modules" -maxdepth 1 -name '*.sh' | test_count_lines /dev/stdin)"
    expected_translations=$(find "$REPO_DIR/modules/i18n" -maxdepth 1 -name '*.lang' | test_count_lines /dev/stdin)
    assert_equal "translations installed" "$expected_translations" \
        "$(find "$data/modules/i18n" -maxdepth 1 -name '*.lang' | test_count_lines /dev/stdin)"
    installed_paths=$(find "$data" -mindepth 1 \( -type f -o -type l \) ! -name '.installed-files' \
        | test_count_lines /dev/stdin)
    assert_equal "manifest recorded every path" "$((installed_paths + 4))" "$(test_count_lines "$data/.installed-files")"
    assert_executable "the installed uninstaller is executable" "$data/uninstall.sh"
    assert_equal "the launcher is 755" "755" "$(stat -c %a "$data/hyprltm-net")"
    assert_equal "the uninstaller is 755" "755" "$(stat -c %a "$data/uninstall.sh")"
    assert_equal "a module is 644" "644" "$(stat -c %a "$data/modules/core.sh")"
    assert_equal "a theme is 644" "644" "$(stat -c %a "$data/themes/ltmnight.rasi")"
    assert_equal "every manifest checksum matches disk" "yes" "$(manifest_matches "$home")"
    assert_equal "themes installed beside the runtime" "8" \
        "$(find "$data/themes" -maxdepth 1 -name '*.rasi' | test_count_lines /dev/stdin)"
    assert_paths_state "the hotspot dialog layout is installed" present f \
        "$data/themes/hotspot-dialog-layout.rasi"
    assert_paths_state "the dynamic palette template is installed" present f "$data/themes/hyprltm-net-dynamic.rasi.template"
    assert_paths_state "producer inputs stay out of the data directory" absent e "$data/themes/producers"
    assert_command_output "modified legacy theme is kept" 'user custom theme' head -n1 \
        "$home/.config/rofi/themes/hyprltm-net.rasi"
    assert_paths_state "unrelated notes.sh untouched" present f "$home/.local/bin/modules/notes.sh"
    assert_paths_state "no sudo call" absent e "$work/sudo.log"
    assert_command_status "launcher sources its modules and exits cleanly" "0" env \
        HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= bash "$home/.local/bin/hyprltm-net"
    assert_no_install_backups "successful install removes its rollback backup"

    local home_safe="$work/home-safe" safe_status home_keep="$work/home-keep"
    mkdir -p "$home_safe"
    install_without_yes "$home_safe" "$work/safe-install.log"
    safe_status=$?
    assert_status "a non-TTY install without --yes succeeds" "0" "$safe_status"
    assert_fixed_count "a non-TTY install reports the safe default" "1" 'safe answer no' "$work/safe-install.log"
    assert_paths_state "a non-TTY install creates no desktop entry" absent f \
        "$home_safe/.local/share/applications/hyprltm-net.desktop"
    assert_paths_state "a non-TTY install creates no desktop icon" absent f \
        "$home_safe/.local/share/icons/hicolor/scalable/apps/hyprltm-net.svg"

    mkdir -p "$home_keep"
    install_into "$home_keep"
    install_without_yes "$home_keep" "$work/keep-reinstall.log"
    assert_fixed_count "declining the desktop entry keeps its manifest record" "1" \
        "$home_keep/.local/share/applications/hyprltm-net.desktop" "$home_keep/.local/share/hyprltm-net/.installed-files"
    uninstall_from "$home_keep" --purge
    assert_paths_state "purge removes a desktop entry retained by a reinstall" absent f \
        "$home_keep/.local/share/applications/hyprltm-net.desktop"
    assert_paths_state "purge removes a desktop icon retained by a reinstall" absent f \
        "$home_keep/.local/share/icons/hicolor/scalable/apps/hyprltm-net.svg"

    local home_old_rofi="$work/home-old-rofi" old_rofi_status
    mkdir -p "$home_old_rofi"
    printf '#!/bin/sh\n[ "$1" = "-version" ] && printf "Version: 1.7.5\\n"\nexit 0\n' > "$work/bin/rofi"
    chmod +x "$work/bin/rofi"
    install_without_yes "$home_old_rofi" "$work/old-rofi.log"
    old_rofi_status=$?
    cp "$work/noop-stubs/rofi" "$work/bin/rofi"
    assert_status "an old rofi stops the installer" "1" "$old_rofi_status"
    assert_fixed_count "an old rofi is named" "1" 'rofi 2.0 or later is required' "$work/old-rofi.log"
    assert_paths_state "an old rofi installs no runtime" absent e \
        "$home_old_rofi/.local/share/hyprltm-net"

    local kept_entries before installed_uninstall_status local_purge_status
    kept_entries=$(grep -cE '^(theme|config)' "$data/.installed-files")
    (cd "$REPO_DIR" && printf 'y\n' | env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash "$data/uninstall.sh" > "$work/uninstall.log" 2>&1)
    installed_uninstall_status=$?
    assert_status "the installed uninstaller runs" "0" "$installed_uninstall_status"
    assert_paths_state "the installed uninstaller is kept for a later purge" present f "$data/uninstall.sh"
    assert_paths_state "uninstall removes the runtime modules" absent e "$data/modules"
    assert_paths_state "uninstall removes the symlink" absent e "$home/.local/bin/hyprltm-net"
    assert_paths_state "uninstall keeps the installed themes" present f "$data/themes/ltmnight.rasi"
    assert_paths_state "uninstall keeps the configuration" present f "$home/.config/hyprltm/hyprltm-net.conf"
    assert_command_output "uninstall leaves the legacy rofi directory alone" 'user custom theme' head -n1 \
        "$home/.config/rofi/themes/hyprltm-net.rasi"
    assert_paths_state "uninstall never touches the old module directory" present f "$home/.local/bin/modules/notes.sh"
    assert_regex_count "uninstall reports the kept files" "1" "kept $((kept_entries + 1))." "$work/uninstall.log"
    assert_fixed_count "normal uninstall names the retained producer inputs" "1" \
        'Omarchy and Wallust producer inputs' "$work/uninstall.log"
    assert_fixed_count "normal uninstall prints the local purge command" "1" \
        "$data/uninstall.sh --purge" "$work/uninstall.log"
    before=$(find "$home" | sort)
    uninstall_from "$home"
    assert_equal "second uninstall changes nothing" "$before" "$(find "$home" | sort)"
    assert_paths_state "second uninstall keeps the purge path open" present f "$home/.local/share/hyprltm-net/.installed-files"
    (cd "$REPO_DIR" && printf 'y\n' | env HOME="$home" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash "$data/uninstall.sh" --purge > "$work/uninstall-purge-local.log" 2>&1)
    local_purge_status=$?
    assert_status "the kept uninstaller purges without the repository" "0" "$local_purge_status"
    assert_paths_state "purge after a normal uninstall removes the themes" absent f "$data/themes/hyprltm-net.rasi"
    assert_paths_state "purge after a normal uninstall removes the configuration" absent f "$home/.config/hyprltm/hyprltm-net.conf"
    assert_paths_state "purge removes the manifest" absent f "$home/.local/share/hyprltm-net/.installed-files"
    assert_paths_state "purge removes the kept uninstaller" absent f "$data/uninstall.sh"

    local home2="$work/home2" data2
    mkdir -p "$home2"
    install_into "$home2"
    printf '# local edit\n' >> "$home2/.local/share/hyprltm-net/modules/wifi.sh"
    uninstall_from "$home2"
    data2="$home2/.local/share/hyprltm-net"
    assert_paths_state "modified runtime file is kept" present f "$data2/modules/wifi.sh"
    assert_paths_state "unchanged runtime files are removed" absent f "$data2/modules/core.sh"

    local home_changed_link="$work/home-changed-link" changed_target=/custom/hyprltm-target
    mkdir -p "$home_changed_link"
    install_into "$home_changed_link"
    ln -sfn "$changed_target" "$home_changed_link/.local/bin/hyprltm-net"
    uninstall_from "$home_changed_link"
    assert_symlink_target "changed launcher symlink target is preserved on uninstall" \
        "$changed_target" "$home_changed_link/.local/bin/hyprltm-net"
    assert_fixed_count "changed launcher symlink target is reported as kept" "1" \
        'not the symlink this install created' "$work/uninstall.log"
    assert_paths_state "changed launcher symlink target keeps the manifest" present f \
        "$home_changed_link/.local/share/hyprltm-net/.installed-files"

    local home_rm="$work/home-rm-fail" data_rm runtime_file status
    mkdir -p "$home_rm"
    install_into "$home_rm"
    data_rm="$home_rm/.local/share/hyprltm-net"
    runtime_file="$data_rm/modules/wifi.sh"
    test_install_stub system/install-fail-rm fail-rm/rm
    uninstall_with_stubs "$home_rm" "$work/bin/fail-rm" "$work/uninstall-rm-fail.log" "$runtime_file"
    status=$?
    assert_status "a failed runtime removal exits non-zero" "1" "$status"
    assert_paths_state "a failed runtime removal leaves the file" present f "$runtime_file"
    assert_paths_state "a failed runtime removal keeps the manifest" present f "$data_rm/.installed-files"
    assert_fixed_count "a failed runtime removal prints no completion banner" "0" \
        'Uninstallation Complete!' "$work/uninstall-rm-fail.log"
    uninstall_with_stubs "$home_rm" "$work/bin/fail-rm" "$work/purge-rm-fail.log" "$data_rm/themes/ltmnight.rasi" --purge
    status=$?
    assert_status "a failed purge removal exits non-zero" "1" "$status"
    assert_paths_state "a failed purge keeps the manifest" present f "$data_rm/.installed-files"
    assert_fixed_count "a failed purge prints no completion banner" "0" 'Uninstallation Complete!' "$work/purge-rm-fail.log"

    local home3="$work/home3" data3 config3c home3b="$work/home3b" home3c="$work/home3c"
    mkdir -p "$home3"
    install_into "$home3"
    data3="$home3/.local/share/hyprltm-net"
    printf 'user theme edit\n' > "$data3/themes/ltmnight.rasi"
    uninstall_from "$home3" --purge
    assert_paths_state "purge removes an unmodified theme" absent f "$data3/themes/hyprltm-net.rasi"
    assert_paths_state "purge keeps a modified theme" present f "$data3/themes/ltmnight.rasi"
    assert_paths_state "purge removes the configuration file" absent f "$home3/.config/hyprltm/hyprltm-net.conf"
    assert_paths_state "purge removes the runtime modules" absent e "$data3/modules"
    mkdir -p "$home3c"
    install_into "$home3c"
    config3c="$home3c/.config/hyprltm/hyprltm-net.conf"
    printf 'user setting\n' >> "$config3c"
    uninstall_from "$home3c" --purge
    assert_paths_state "purge keeps an edited configuration" present f "$config3c"
    assert_regex_count "purge reports the edited configuration" "1" \
        'Kept .*hyprltm-net.conf \(modified since install\)' "$work/uninstall.log"
    mkdir -p "$home3b"
    install_into "$home3b"
    uninstall_from "$home3b" --purge
    assert_paths_state "clean purge removes the data directory" absent d "$home3b/.local/share/hyprltm-net"
    assert_paths_state "clean purge removes the config directory" absent d "$home3b/.config/hyprltm"

    local home_unread="$work/home-unread" unread_status
    mkdir -p "$home_unread"
    install_into "$home_unread"
    chmod 000 "$home_unread/.local/share/hyprltm-net/.installed-files"
    (cd "$REPO_DIR" && printf 'y\n' | env HOME="$home_unread" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash uninstall.sh --purge > "$work/unread-manifest.log" 2>&1)
    unread_status=$?
    chmod 600 "$home_unread/.local/share/hyprltm-net/.installed-files"
    assert_status "an unreadable manifest stops uninstallation" "1" "$unread_status"
    assert_fixed_count "an unreadable manifest prints no completion banner" "0" \
        'Uninstallation Complete!' "$work/unread-manifest.log"
    assert_paths_state "an unreadable manifest is kept" present f \
        "$home_unread/.local/share/hyprltm-net/.installed-files"
    assert_paths_state "an unreadable manifest keeps the runtime" present f \
        "$home_unread/.local/share/hyprltm-net/modules/core.sh"

    local home_help="$work/home-help" help_status unknown_status
    mkdir -p "$home_help"
    (cd "$REPO_DIR" && env HOME="$home_help" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash uninstall.sh --help > "$work/uninstall-help.log" 2>&1)
    help_status=$?
    assert_status "uninstall --help exits successfully" "0" "$help_status"
    assert_fixed_count "uninstall --help prints usage" "1" 'Usage: uninstall.sh' "$work/uninstall-help.log"
    (cd "$REPO_DIR" && env HOME="$home_help" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash uninstall.sh --unknown > "$work/uninstall-unknown.log" 2>&1)
    unknown_status=$?
    assert_status "an unknown uninstall option is rejected" "2" "$unknown_status"
    assert_fixed_count "an unknown uninstall option prints usage" "1" 'Usage: uninstall.sh' "$work/uninstall-unknown.log"

    local home_nonl="$work/home-no-newline" nonl_status
    mkdir -p "$home_nonl"
    install_into "$home_nonl"
    truncate -s -1 "$home_nonl/.local/share/hyprltm-net/.installed-files"
    uninstall_from "$home_nonl"
    nonl_status=$?
    assert_status "uninstall reads a manifest without a final newline" "0" "$nonl_status"
    assert_paths_state "a manifest without a final newline removes its last path" absent f \
        "$home_nonl/.local/share/applications/hyprltm-net.desktop"

    # Public v0.5.0 installs may lack a manifest or retain .sh locales and retired theme IDs.
    local home4="$work/home4"
    mkdir -p "$home4/.local/bin/modules"
    printf '#!/bin/sh\n' > "$home4/.local/bin/modules/notes.sh"
    printf '#!/bin/sh\n' > "$home4/.local/bin/hyprltm-net"
    uninstall_from "$home4"
    assert_paths_state "legacy layout is left untouched" present f \
        "$home4/.local/bin/modules/notes.sh" "$home4/.local/bin/hyprltm-net"
    assert_fixed_count "legacy layout explains the manual steps" "1" 'Nothing was removed' "$work/uninstall.log"

    local home_rofi="$work/home-shared-rofi" shared_theme expected_shared_theme
    shared_theme="$home_rofi/.config/rofi/themes/hyprltm-net.rasi"
    expected_shared_theme="$work/expected-shared-theme.rasi"
    mkdir -p "$(dirname "$shared_theme")"
    cp "$REPO_DIR/themes/hyprltm-net.rasi" "$shared_theme"
    cp "$shared_theme" "$expected_shared_theme"
    install_into "$home_rofi"
    assert_status "install with an exact shared rofi theme succeeds" "0" "$?"
    assert_byte_equal "exact shared rofi theme copy is untouched" "$expected_shared_theme" "$shared_theme"
    assert_no_bak_files "shared rofi theme install leaves no .bak files" "$home_rofi"

    local legacy="$work/home-v050" legacy_launcher legacy_core legacy_i18n legacy_locale
    local legacy_config legacy_theme legacy_desktop legacy_icon
    legacy_launcher="$legacy/.local/bin/hyprltm-net"
    legacy_core="$legacy/.local/bin/modules/core.sh"
    legacy_i18n="$legacy/.local/bin/modules/i18n.sh"
    legacy_locale="$legacy/.local/bin/modules/i18n/de.sh"
    legacy_config="$legacy/.config/hyprltm/hyprltm-net.conf"
    legacy_theme="$legacy/.config/rofi/themes/hyprltm-net.rasi"
    legacy_desktop="$legacy/.local/share/applications/hyprltm-net.desktop"
    legacy_icon="$legacy/.local/share/icons/hicolor/scalable/apps/hyprltm-net.svg"
    mkdir -p "$(dirname "$legacy_launcher")" "$(dirname "$legacy_locale")" \
        "$(dirname "$legacy_config")" "$(dirname "$legacy_theme")" \
        "$(dirname "$legacy_desktop")" "$(dirname "$legacy_icon")"
    printf '#!/bin/sh\n# v0.5.0 launcher\n' > "$legacy_launcher"
    printf '# v0.5.0 core\n' > "$legacy_core"
    printf '# v0.5.0 loader\n' > "$legacy_i18n"
    printf '# v0.5.0 locale\n' > "$legacy_locale"
    printf '# v0.5.0 config\n' > "$legacy_config"
    printf '# v0.5.0 shared theme\n' > "$legacy_theme"
    printf '[Desktop Entry]\nName=Old HyprLTM-Net\n' > "$legacy_desktop"
    printf '<svg>old icon</svg>\n' > "$legacy_icon"
    chmod +x "$legacy_launcher"
    cp "$legacy_launcher" "$work/v050-expected-launcher"
    cp "$legacy_core" "$work/v050-expected-core"
    cp "$legacy_i18n" "$work/v050-expected-i18n"
    cp "$legacy_locale" "$work/v050-expected-locale"
    cp "$legacy_config" "$work/v050-expected-config"
    cp "$legacy_theme" "$work/v050-expected-theme"
    cp "$legacy_desktop" "$work/v050-expected-desktop"
    cp "$legacy_icon" "$work/v050-expected-icon"
    assert_paths_state "v0.5.0 old layout has no manifest" absent e "$legacy/.local/share/hyprltm-net/.installed-files"
    test_install_stub system/install-fail-late-copy fail-v050-copy/cp
    install_with_stubs "$legacy" "$work/bin/fail-v050-copy" "$work/v050-fail.log"
    status=$?
    assert_status "v0.5.0 late upgrade failure exits non-zero" "1" "$status"
    assert_paths_state "v0.5.0 failed upgrade publishes no manifest" absent e "$legacy/.local/share/hyprltm-net/.installed-files"
    assert_paths_state "v0.5.0 failed upgrade removes the new runtime" absent e "$legacy/.local/share/hyprltm-net"
    assert_paths_state "v0.5.0 failed upgrade restores a regular launcher" present f "$legacy_launcher"
    assert_paths_state "v0.5.0 failed upgrade does not leave a launcher symlink" absent L "$legacy_launcher"
    assert_byte_equal "v0.5.0 failed upgrade restores the launcher bytes" "$work/v050-expected-launcher" "$legacy_launcher"
    assert_byte_equal "v0.5.0 failed upgrade preserves old modules" "$work/v050-expected-core" "$legacy_core"
    assert_byte_equal "v0.5.0 failed upgrade preserves the old loader" "$work/v050-expected-i18n" "$legacy_i18n"
    assert_byte_equal "v0.5.0 failed upgrade preserves .sh locales" "$work/v050-expected-locale" "$legacy_locale"
    assert_byte_equal "v0.5.0 failed upgrade preserves configuration" "$work/v050-expected-config" "$legacy_config"
    assert_byte_equal "v0.5.0 failed upgrade preserves shared themes" "$work/v050-expected-theme" "$legacy_theme"
    assert_byte_equal "v0.5.0 failed upgrade restores the desktop entry" "$work/v050-expected-desktop" "$legacy_desktop"
    assert_byte_equal "v0.5.0 failed upgrade restores the icon" "$work/v050-expected-icon" "$legacy_icon"
    assert_no_install_backups "v0.5.0 failed upgrade removes its backup"
    assert_no_bak_files "v0.5.0 failed upgrade leaves no .bak files" "$legacy"

    (cd "$REPO_DIR" && printf 'y\nn\nn\n' | env HOME="$legacy" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash setup.sh --checkout --yes > "$work/v050-success.log" 2>&1)
    status=$?
    assert_status "real v0.5.0 old-layout upgrade succeeds" "0" "$status"
    assert_symlink_target "v0.5.0 upgrade replaces the regular launcher with the runtime symlink" \
        "$legacy/.local/share/hyprltm-net/hyprltm-net" "$legacy_launcher"
    assert_byte_equal "v0.5.0 upgrade leaves old modules in place" "$work/v050-expected-core" "$legacy_core"
    assert_byte_equal "v0.5.0 upgrade leaves the old loader in place" "$work/v050-expected-i18n" "$legacy_i18n"
    assert_byte_equal "v0.5.0 upgrade leaves .sh locales in place" "$work/v050-expected-locale" "$legacy_locale"
    assert_byte_equal "v0.5.0 upgrade preserves configuration" "$work/v050-expected-config" "$legacy_config"
    assert_byte_equal "v0.5.0 upgrade leaves shared themes in place" "$work/v050-expected-theme" "$legacy_theme"
    assert_literal_line_substring "v0.5.0 upgrade refreshes the desktop entry" "Exec=$legacy_launcher" "$legacy_desktop"
    assert_byte_equal "v0.5.0 upgrade refreshes the icon" "$REPO_DIR/hyprltm-net.svg" "$legacy_icon"
    assert_equal "v0.5.0 upgrade publishes a matching manifest" "yes" "$(manifest_matches "$legacy")"
    assert_no_install_backups "v0.5.0 successful upgrade removes its backup"
    assert_no_bak_files "v0.5.0 successful upgrade leaves no .bak files" "$legacy"

    local home_directory_link="$work/home-directory-link" directory_link
    directory_link="$home_directory_link/.local/bin/hyprltm-net"
    mkdir -p "$directory_link"
    printf 'keep directory\n' > "$directory_link/marker"
    install_into "$home_directory_link"
    status=$?
    assert_status "directory-at-symlink refusal exits non-zero" "1" "$status"
    assert_fixed_count "directory-at-symlink refusal is reported" "1" \
        'refusing to replace the directory' "$work/install.log"
    assert_paths_state "directory-at-symlink refusal keeps the directory" present d "$directory_link"
    assert_paths_state "directory-at-symlink refusal creates no symlink" absent L "$directory_link"
    assert_command_output "directory-at-symlink refusal keeps its marker" 'keep directory' cat "$directory_link/marker"
    assert_paths_state "directory-at-symlink refusal publishes no manifest" absent e \
        "$home_directory_link/.local/share/hyprltm-net/.installed-files"
    assert_paths_state "directory-at-symlink refusal removes the new runtime" absent e \
        "$home_directory_link/.local/share/hyprltm-net"
    assert_no_install_backups "directory-at-symlink refusal removes its backup"
    assert_no_bak_files "directory-at-symlink refusal leaves no .bak files" "$home_directory_link"

    local home5="$work/home5" data5 config5b data5b home5b="$work/home5b" home6="$work/home6" data6
    mkdir -p "$home5"
    install_into "$home5"
    data5="$home5/.local/share/hyprltm-net"
    printf '#!/bin/sh\n# old installed locale\n' > "$data5/modules/i18n/de.sh"
    printf 'file\t%s\t%s\n' "$(sha256sum < "$data5/modules/i18n/de.sh" | cut -d' ' -f1)" \
        "$data5/modules/i18n/de.sh" >> "$data5/.installed-files"
    printf '#!/bin/sh\n# old installed locale\n' > "$data5/modules/i18n/es.sh"
    printf 'file\t%s\t%s\n' "$(sha256sum < "$data5/modules/i18n/es.sh" | cut -d' ' -f1)" \
        "$data5/modules/i18n/es.sh" >> "$data5/.installed-files"
    printf '# customized after install\n' >> "$data5/modules/i18n/es.sh"
    printf '#!/bin/sh\n# customized unrecorded locale\n' > "$data5/modules/i18n/fr.sh"
    printf '# user note\n' > "$data5/modules/i18n/notes.sh"
    install_into "$home5"
    install_status=$?
    assert_status "reinstall exits successfully" "0" "$install_status"
    assert_paths_state "reinstall removes the recorded stale .sh locale" absent e "$data5/modules/i18n/de.sh"
    assert_paths_state "reinstall keeps a customized recorded locale" present f "$data5/modules/i18n/es.sh"
    assert_fixed_count "reinstall reports the customized recorded locale" "1" \
        'modules/i18n/es.sh (modified since the previous install)' "$work/install.log"
    assert_paths_state "reinstall keeps a customized unrecorded locale" present f "$data5/modules/i18n/fr.sh"
    assert_fixed_count "reinstall reports the unrecorded locale" "1" \
        'modules/i18n/fr.sh (not recorded by the previous install)' "$work/install.log"
    assert_paths_state "reinstall keeps an unrelated .sh file" present f "$data5/modules/i18n/notes.sh"
    assert_equal "reinstall installed every .lang file" "$expected_translations" \
        "$(find "$data5/modules/i18n" -maxdepth 1 -name '*.lang' | test_count_lines /dev/stdin)"
    assert_regex_count "manifest records no translation .sh file" "0" 'modules/i18n/.*\.sh' "$data5/.installed-files"
    local home5b="$work/home5b" config5b_sum
    mkdir -p "$home5b"
    install_into "$home5b"
    data5b="$home5b/.local/share/hyprltm-net"
    config5b="$home5b/.config/hyprltm/hyprltm-net.conf"
    config5b_sum=$(awk -F '\t' -v path="$config5b" '$1 == "config" && $3 == path {print $2}' "$data5b/.installed-files")
    printf '# user setting\n' >> "$config5b"
    printf '# local runtime edit\n' >> "$data5b/modules/wifi.sh"
    install_into "$home5b"
    assert_status "reinstall over an existing install succeeds" "0" "$?"
    assert_command_output "reinstall refreshes the runtime" same files_match "$REPO_DIR/modules/wifi.sh" "$data5b/modules/wifi.sh"
    assert_literal_line_substring "reinstall preserves the configuration" '# user setting' "$config5b"
    assert_equal "reinstall keeps the configuration ownership record" "1" \
        "$(awk -F '\t' -v path="$config5b" '$1 == "config" && $3 == path {print $2}' "$data5b/.installed-files" | test_count_lines /dev/stdin)"
    assert_equal "reinstall keeps the original configuration checksum" "$config5b_sum" \
        "$(awk -F '\t' -v path="$config5b" '$3 == path {print $2}' "$data5b/.installed-files")"
    uninstall_from "$home5b" --purge
    assert_paths_state "purge after a reinstall keeps an edited configuration" present f "$config5b"

    mkdir -p "$home6"
    install_into "$home6"
    data6="$home6/.local/share/hyprltm-net"
    mv "$data6/themes/ltmamber.rasi" "$data6/themes/hyprltm-net-amber.rasi"
    printf 'theme\t%s\t%s\n' "$(sha256sum "$data6/themes/hyprltm-net-amber.rasi" | cut -d' ' -f1)" \
        "$data6/themes/hyprltm-net-amber.rasi" >> "$data6/.installed-files"
    cp "$data6/themes/ltmice.rasi" "$data6/themes/hyprltm-net-ice.rasi"
    printf 'theme\t%s\t%s\n' "$(sha256sum "$data6/themes/ltmice.rasi" | cut -d' ' -f1)" \
        "$data6/themes/hyprltm-net-ice.rasi" >> "$data6/.installed-files"
    printf '    custom-token: #123456;\n' >> "$data6/themes/hyprltm-net-ice.rasi"
    install_into "$home6"
    assert_paths_state "reinstall removes a retired theme" absent e "$data6/themes/hyprltm-net-amber.rasi"
    assert_paths_state "reinstall keeps an edited retired theme" present f "$data6/themes/hyprltm-net-ice.rasi"
    assert_regex_count "reinstall reports the kept retired theme" "1" 'Kept .*hyprltm-net-ice.rasi \(modified\)' "$work/install.log"
    assert_regex_count "the manifest no longer records a retired theme" "0" 'hyprltm-net-(amber|ice)\.rasi' "$data6/.installed-files"
    assert_paths_state "the shipped palette is installed under its new ID" present f "$data6/themes/ltmamber.rasi"

    local home7="$work/home7" data7 omarchy_template wallust_template
    mkdir -p "$home7/.config/omarchy/themed" "$home7/.config/wallust/templates"
    install_into "$home7"
    data7="$home7/.local/share/hyprltm-net"
    omarchy_template="$home7/.config/omarchy/themed/hyprltm-net-omarchy.rasi.tpl"
    wallust_template="$home7/.config/wallust/templates/hyprltm-net.rasi"
    assert_paths_state "Omarchy producer input is installed" present f "$omarchy_template"
    assert_paths_state "Wallust producer input is installed" present f "$wallust_template"
    assert_equal "Omarchy producer input is recorded as a theme" "theme" \
        "$(awk -F '\t' -v path="$omarchy_template" '$3 == path {print $1}' "$data7/.installed-files")"
    assert_equal "Wallust producer input is recorded as a theme" "theme" \
        "$(awk -F '\t' -v path="$wallust_template" '$3 == path {print $1}' "$data7/.installed-files")"
    assert_equal "producer manifest checksums match disk" "yes" "$(manifest_matches "$home7")"
    uninstall_from "$home7"
    assert_paths_state "normal uninstall keeps the Omarchy producer input" present f "$omarchy_template"
    assert_paths_state "normal uninstall keeps the Wallust producer input" present f "$wallust_template"
    assert_paths_state "normal uninstall removes the Omarchy runtime symlink" absent L "$data7/themes/hyprltm-net-omarchy.rasi"
    printf '# customized producer input\n' >> "$omarchy_template"
    uninstall_from "$home7" --purge
    assert_paths_state "purge removes an unmodified producer input" absent f "$wallust_template"
    assert_paths_state "purge keeps a modified producer input" present f "$omarchy_template"
    assert_fixed_count "purge reports the modified producer input" "1" \
        'hyprltm-net-omarchy.rasi.tpl (modified since install)' "$work/uninstall.log"
    assert_paths_state "purge removes the manifest after producer cleanup" absent f "$data7/.installed-files"

    local home_fail="$work/home-fail" home_fresh_fail="$work/home-fresh-fail"
    mkdir -p "$home_fail/.config/omarchy/themed" "$home_fail/.config/wallust/templates"
    install_desktop_into "$home_fail" "$work/full-install.log"
    assert_status "full rollback fixture installs" "0" "$?"
    assert_equal "full rollback fixture publishes a matching manifest" "yes" "$(manifest_matches "$home_fail")"
    cp "$home_fail/.local/share/hyprltm-net/.installed-files" "$work/expected-manifest"
    cp "$home_fail/.local/share/applications/hyprltm-net.desktop" "$work/expected-desktop"
    cp "$home_fail/.local/share/icons/hicolor/scalable/apps/hyprltm-net.svg" "$work/expected-icon"
    snapshot_manifest "$home_fail/.local/share/hyprltm-net/.installed-files" > "$work/expected-install.snapshot"
    : > "$work/failure-tools.log"
    local row label tool stub_dir stub log_name log
    local -a failure_cases=(
        'directory failure|mkdir|fail-mkdir|system/install-fail|fail-mkdir'
        'install failure|install|fail-install|system/install-fail|fail-install'
        'checksum failure|sha256sum|fail-checksum|system/install-fail|fail-checksum'
        'symlink failure|ln|fail-symlink|system/install-fail|fail-symlink'
        'late desktop copy failure|cp|fail-late-copy|system/install-fail-late-copy|fail-late-copy'
        'manifest publish failure|mv|fail-manifest|system/install-fail|fail-manifest'
    )
    for row in "${failure_cases[@]}"; do
        IFS='|' read -r label tool stub_dir stub log_name <<< "$row"
        test_install_stub "$stub" "$stub_dir/$tool"
        stub_dir="bin/$stub_dir"
        log="$work/$log_name.log"
        install_with_stubs "$home_fail" "$work/$stub_dir" "$log"
        status=$?
        check_failed_install "$label" "$status" "$home_fail" "$log"
        if [ "$label" = 'late desktop copy failure' ]; then
            assert_fixed_count "late failure happens after runtime installation" "1" \
                'late copy failure:' "$work/failure-tools.log"
            snapshot_manifest "$home_fail/.local/share/hyprltm-net/.installed-files" > "$work/late-install.snapshot"
            assert_equal "late failure restores every previously owned path" "same" \
                "$(files_match "$work/expected-install.snapshot" "$work/late-install.snapshot")"
            assert_byte_equal "late failure restores the previously owned icon" \
                "$work/expected-icon" "$home_fail/.local/share/icons/hicolor/scalable/apps/hyprltm-net.svg"
            assert_byte_equal "late failure restores the previously owned desktop entry" \
                "$work/expected-desktop" "$home_fail/.local/share/applications/hyprltm-net.desktop"
            assert_no_bak_files "late failure leaves no .bak files" "$home_fail"
        fi
    done
    mkdir -p "$home_fresh_fail"
    test_install_stub system/install-fail fail-fresh/install
    install_with_stubs "$home_fresh_fail" "$work/bin/fail-fresh" "$work/fail-fresh.log"
    status=$?
    assert_status "failed fresh install exits non-zero" "1" "$status"
    assert_fixed_count "failed fresh install prints no completion banner" "0" 'Installation Complete!' "$work/fail-fresh.log"
    assert_paths_state "failed fresh install publishes no manifest" absent e \
        "$home_fresh_fail/.local/share/hyprltm-net/.installed-files"
    assert_equal "failed fresh install removes its staged manifest" "0" \
        "$(find "$home_fresh_fail/.local/share/hyprltm-net" -maxdepth 1 -name '.installed-files.tmp.*' \
            | test_count_lines /dev/stdin)"

    local home_loader="$work/home-loader-fail" data_loader destination label log_name
    mkdir -p "$home_loader"
    install_into "$home_loader"
    data_loader="$home_loader/.local/share/hyprltm-net"
    test_install_stub system/install-fail-destination fail-loader/install
    local -a loader_failures=(
        'i18n.sh|loader|fail-loader'
        'i18n/en.lang|translation|fail-translation'
    )
    for row in "${loader_failures[@]}"; do
        IFS='|' read -r destination label log_name <<< "$row"
        printf '# old loader\n' > "$data_loader/modules/i18n.sh"
        rm -f "$data_loader/modules/i18n/en.lang"
        printf '# old locale\n' > "$data_loader/modules/i18n/de.sh"
        install_with_stubs "$home_loader" "$work/bin/fail-loader" "$work/$log_name.log" "$data_loader/modules/$destination"
        status=$?
        assert_status "$label failure exits non-zero" "1" "$status"
        assert_command_output "$label failure keeps the old loader" '# old loader' head -n1 "$data_loader/modules/i18n.sh"
        assert_paths_state "$label failure keeps legacy locale data" present f "$data_loader/modules/i18n/de.sh"
        assert_fixed_count "$label failure prints no completion banner" "0" 'Installation Complete!' "$work/$log_name.log"
    done

    local home_rollback="$work/home-runtime-rollback" data_rollback home_restore_fail="$work/home-restore-fail"
    local data_restore_fail kept_backup
    mkdir -p "$home_rollback"
    install_into "$home_rollback"
    data_rollback="$home_rollback/.local/share/hyprltm-net"
    printf '#!/bin/sh\nexit 0\n' > "$data_rollback/hyprltm-net"
    printf '# previous core\n' > "$data_rollback/modules/core.sh"
    chmod +x "$data_rollback/hyprltm-net"
    install_with_stubs "$home_rollback" "$work/bin/fail-loader" "$work/runtime-rollback.log" "$data_rollback/modules/ethernet.sh"
    status=$?
    assert_status "a mid-runtime failure exits non-zero" "1" "$status"
    assert_command_status "a mid-runtime failure restores the previous launcher" "0" env \
        HOME="$home_rollback" XDG_DATA_HOME= XDG_CONFIG_HOME= "$data_rollback/hyprltm-net"
    assert_command_output "a mid-runtime failure restores the previous core module" '# previous core' \
        head -n1 "$data_rollback/modules/core.sh"
    assert_equal "a mid-runtime failure removes its rollback directory" "0" \
        "$(find "$TMPDIR" -maxdepth 1 -name 'hyprltm-net-install-backup.*' | test_count_lines /dev/stdin)"

    mkdir -p "$home_restore_fail"
    install_into "$home_restore_fail"
    data_restore_fail="$home_restore_fail/.local/share/hyprltm-net"
    printf '#!/bin/sh\nexit 0\n' > "$data_restore_fail/hyprltm-net"
    printf '# restore backup core\n' > "$data_restore_fail/modules/core.sh"
    chmod +x "$data_restore_fail/hyprltm-net"
    test_install_stub system/install-fail-restore-cp fail-restore-cp/cp
    (cd "$REPO_DIR" && printf 'y\nn\nn\n' | env PATH="$work/bin/fail-restore-cp:$work/bin/fail-loader:$PATH" \
        HOME="$home_restore_fail" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        PROBE_RESTORE_DESTINATION="$data_restore_fail/modules/core.sh" \
        PROBE_REAL_CP="$(command -v cp)" PROBE_FAIL_DESTINATION="$data_restore_fail/modules/ethernet.sh" \
        PROBE_FAILURE_LOG="$work/failure-tools.log" PROBE_REAL_INSTALL="$(command -v install)" \
        bash setup.sh --checkout > "$work/restore-fail.log" 2>&1)
    status=$?
    local -a kept_backups
    local kept_backup launcher_backup core_backup
    mapfile -t kept_backups < <(find "$TMPDIR" -maxdepth 1 -name 'hyprltm-net-install-backup.*' -print)
    [ "${#kept_backups[@]}" -le 1 ] || exit 1
    kept_backup="${kept_backups[0]:-}"
    launcher_backup=$(backup_file_for "$data_restore_fail/hyprltm-net" "$kept_backup" 2>/dev/null)
    core_backup=$(backup_file_for "$data_restore_fail/modules/core.sh" "$kept_backup" 2>/dev/null)
    assert_status "a failed rollback exits non-zero" "1" "$status"
    assert_equal "a failed rollback preserves its backup" "yes" \
        "$([ -n "$kept_backup" ] && [ -f "$launcher_backup" ] && echo yes || echo no)"
    assert_command_output "the preserved backup holds the previous core module" '# restore backup core' \
        head -n1 "$core_backup"
    assert_fixed_count "a failed rollback reports the preserved backup path" "1" \
        'previous install backup was kept at' "$work/restore-fail.log"
    [ -z "$kept_backup" ] || rm -rf -- "$kept_backup"

    local minimal_bin="$work/minimal-bin" tool home_missing="$work/home-missing-dependency"
    mkdir -p "$minimal_bin" "$home_missing"
    for tool in bash dirname readlink mktemp mkdir install sha256sum cp cmp ln cat rm mv rmdir basename sort; do
        ln -s "$(command -v "$tool")" "$minimal_bin/$tool"
    done
    for tool in rofi qrencode dnsmasq; do
        printf '#!/bin/sh\nexit 0\n' > "$minimal_bin/$tool"
        chmod +x "$minimal_bin/$tool"
    done
    (cd "$REPO_DIR" && printf 'n\n' | env PATH="$minimal_bin" HOME="$home_missing" \
        XDG_DATA_HOME= XDG_CONFIG_HOME= bash setup.sh --checkout > "$work/missing-dependency.log" 2>&1)
    status=$?
    assert_status "missing required commands stop the installer" "1" "$status"
    assert_fixed_count "missing required commands print no completion banner" "0" \
        'Installation Complete!' "$work/missing-dependency.log"
    assert_paths_state "missing required commands publish no manifest" absent e \
        "$home_missing/.local/share/hyprltm-net/.installed-files"

    local home_lock_fail="$work/home-lock-fail" lock_stub="$work/lock-stub"
    mkdir -p "$home_lock_fail" "$lock_stub"
    printf '#!/bin/sh\nexit 1\n' > "$lock_stub/flock"
    chmod +x "$lock_stub/flock"
    (cd "$REPO_DIR" && env PATH="$lock_stub:$PATH" HOME="$home_lock_fail" \
        XDG_DATA_HOME= XDG_CONFIG_HOME= bash setup.sh --checkout --yes > "$work/lock-fail.log" 2>&1)
    status=$?
    assert_status "a held install lock stops the installer" 1 "$status"
    assert_fixed_count "a held install lock is named" 1 \
        'another install or uninstall is still running' "$work/lock-fail.log"
    assert_paths_state "a held install lock publishes no manifest" absent e \
        "$home_lock_fail/.local/share/hyprltm-net/.installed-files"

    local home_lock_wait="$work/home-lock-wait"
    local lock_dir="$home_lock_wait/.local/state/hyprltm-net"
    mkdir -p "$lock_dir"
    flock -x "$lock_dir/install.lock" sleep 1 &
    local lock_pid=$!
    sleep 0.1
    (cd "$REPO_DIR" && env HOME="$home_lock_wait" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash setup.sh --checkout --yes > "$work/lock-wait.log" 2>&1)
    status=$?
    wait "$lock_pid"
    assert_status "an install waits for a short lock" 0 "$status"
    assert_fixed_count "a waiting install completes" 1 'Installation Complete!' "$work/lock-wait.log"

    local home_lock_uninstall="$work/home-lock-uninstall"
    install_into "$home_lock_uninstall"
    (cd "$REPO_DIR" && printf 'y\n' | env PATH="$lock_stub:$PATH" HOME="$home_lock_uninstall" \
        XDG_DATA_HOME= XDG_CONFIG_HOME= bash uninstall.sh > "$work/uninstall-lock.log" 2>&1)
    status=$?
    assert_status "a held uninstall lock stops the uninstaller" 1 "$status"
    assert_fixed_count "a held uninstall lock is named" 1 \
        'another install or uninstall is still running' "$work/uninstall-lock.log"
    assert_paths_state "the runtime survives a held uninstall lock" present f \
        "$home_lock_uninstall/.local/share/hyprltm-net/hyprltm-net"

    local home_umask="$work/home-umask"
    (cd "$REPO_DIR" && umask 000 && env HOME="$home_umask" XDG_DATA_HOME= XDG_CONFIG_HOME= \
        bash setup.sh --checkout --yes > "$work/umask.log" 2>&1)
    status=$?
    assert_status "an install under umask 000 succeeds" 0 "$status"
    assert_equal "the launcher stays 755 under umask 000" "755" \
        "$(stat -c %a "$home_umask/.local/share/hyprltm-net/hyprltm-net")"
    assert_equal "a module stays 644 under umask 000" "644" \
        "$(stat -c %a "$home_umask/.local/share/hyprltm-net/modules/core.sh")"

    assert_no_bak_files "installer transaction leaves no .bak files" "$work"
    assert_no_install_backups "installer transaction leaves no rollback backups"
}

test_case_distro_family() {
    test_load_function "$REPO_DIR/modules/lib.sh" distro_family || return 1
    assert_fixed_count "the installer reuses the runtime distribution probe" 1 '. modules/lib.sh' "$REPO_DIR/setup.sh"

    assert_equal "an exact Arch ID maps to pacman" "arch" "$(distro_family arch '')"
    assert_equal "an exact Fedora ID maps to dnf" "fedora" "$(distro_family fedora '')"
    assert_equal "an exact Debian ID maps to apt" "debian" "$(distro_family debian '')"
    assert_equal "an exact openSUSE ID maps to zypper" "suse" "$(distro_family opensuse-tumbleweed '')"
    assert_equal "an exact NixOS ID keeps its hint" "nixos" "$(distro_family nixos '')"
    assert_equal "an unlisted ID with no ID_LIKE stays unknown" "unknown" "$(distro_family custom '')"
    assert_equal "an Arch derivative follows ID_LIKE" "arch" "$(distro_family cachyos arch)"
    assert_equal "a Fedora derivative follows the first usable ID_LIKE" "fedora" "$(distro_family nobara 'rhel fedora')"
    assert_equal "a Debian derivative follows ID_LIKE" "debian" "$(distro_family kali 'debian')"
    assert_equal "an openSUSE derivative follows ID_LIKE" "suse" "$(distro_family slowroll 'opensuse-slowroll')"
    assert_equal "the exact ID wins over ID_LIKE" "fedora" "$(distro_family fedora debian)"
}

test_domain_run "$@"
