#!/usr/bin/env bash
# Covers checkout trust and private bootstrap clones for every entry path.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare setup-source

test_case_setup_source() {
    local work="$TEST_WORK"
    mkdir -p "$work/private-tmp"
    test_install_noop_stubs rofi nmcli qrencode dnsmasq
    test_install_stub system/sudo sudo
    test_install_stub system/setup-source-git git
    export SYSTEM_SUDO_LOG="$work/sudo.log"

    local checkout="$work/checkout" clone_source="$work/clone-source" piped="$work/piped" decoy="$work/decoy"
    local sibling="$work/malicious-sibling"
    mkdir -p "$checkout" "$clone_source" "$piped" "$decoy" "$sibling"
    local item
    for item in hyprltm-net.sh hyprltm-net.svg modules themes setup.sh uninstall.sh hyprltm-net.conf.example; do
        cp -a "$REPO_DIR/$item" "$checkout/"
    done
    cp -a "$checkout"/. "$clone_source/"
    cp "$clone_source/setup.sh" "$piped/setup.sh"
    printf '# install-source-marker=local-checkout\n' >> "$checkout/hyprltm-net.sh"
    printf '# install-source-marker=bootstrap-clone\n' >> "$clone_source/hyprltm-net.sh"
    cp -a "$checkout"/. "$decoy/"
    cp -a "$checkout"/. "$sibling/"
    printf '# install-source-marker=decoy-cwd\n' >> "$decoy/hyprltm-net.sh"
    printf '# install-source-marker=malicious-sibling\n' >> "$sibling/hyprltm-net.sh"

    local row name cwd home script input args clone_fail status_label status_expected
    local git_label git_mode marker_label marker_expected git_log status
    local -a setup_args setup_env
    local -a setup_cases=(
        "local|home-local/cwd|home-local|checkout/setup.sh|prompt|--checkout|0|--checkout from an unrelated directory succeeds|0|--checkout installs without calling git|absent|the launcher came from the explicit local checkout|local-checkout"
        "sibling|home-sibling|home-sibling|malicious-sibling/setup.sh|prompt||0|a downloaded setup.sh with a malicious sibling succeeds|0|the malicious sibling forces one clone|clone|the malicious sibling is not installed|bootstrap-clone"
        "clone|piped|home-clone|piped/setup.sh|prompt||0|a bare setup.sh bootstraps|0|the bootstrap calls git clone once|clone|the launcher came from the clone|bootstrap-clone"
        "beta|piped|home-beta|piped/setup.sh|prompt|--branch beta|0|--branch beta bootstraps|0|the --branch beta bootstrap calls git clone once|clone|the launcher came from the clone|bootstrap-clone"
        "decoy|decoy|home-decoy|piped/setup.sh|prompt||0|a bare setup.sh from a planted cwd succeeds|0||none|the planted cwd checkout is not installed|bootstrap-clone"
        "stdin|decoy|home-stdin|piped/setup.sh|stdin||0|actual standard-input setup bootstraps|0|standard-input setup calls git clone once|clone|standard-input setup installs the clone|bootstrap-clone"
        "no-checkout|piped|home-no-checkout|piped/setup.sh|none|--checkout|0|--checkout without a source tree fails|1|--checkout without a source tree does not clone|absent||"
        "branch-checkout|piped|home-branch-checkout|checkout/setup.sh|none|--checkout --branch beta|0|--checkout with --branch fails|1|--checkout with --branch calls no git clone|absent||"
        "stdin-checkout|decoy|home-stdin-checkout|piped/setup.sh|stdin|--checkout|0|--checkout on standard input fails|1|--checkout on standard input does not clone|absent||"
        "clone-fail|piped|home-clone-fail|piped/setup.sh|none||1|a failed clone exits non-zero|1||none||"
        "yes|piped|home-yes|piped/setup.sh|prompt|--yes|0|--yes installs without prompting|0|the --yes bootstrap calls git clone once|clone|the launcher came from the clone|bootstrap-clone"
        "yes-checkout|piped|home-yes-checkout|checkout/setup.sh|none|--yes --checkout|0|--yes --checkout installs from the checkout|0|--yes --checkout calls no git clone|absent|the launcher came from the explicit local checkout|local-checkout"
    )
    for row in "${setup_cases[@]}"; do
        IFS='|' read -r name cwd home script input args clone_fail status_label status_expected \
            git_label git_mode marker_label marker_expected <<< "$row"
        mkdir -p "$work/$home" "$work/$cwd"
        git_log="$work/git-$name.log"
        setup_args=()
        [ -z "$args" ] || read -r -a setup_args <<< "$args"
        setup_env=("HOME=$work/$home" XDG_DATA_HOME= XDG_CONFIG_HOME= TMPDIR="$work/private-tmp"
            SYSTEM_GIT_LOG="$git_log" SYSTEM_GIT_DIRS="$work/clone-dirs.log"
            SYSTEM_CLONE_SOURCE="$clone_source" SYSTEM_CLONE_FAIL="$clone_fail")
        case "$input" in
            prompt)
                (cd "$work/$cwd" && printf 'n\nn\nn\n' | env "${setup_env[@]}" \
                    bash "$work/$script" "${setup_args[@]}") > "$work/$name.log" 2>&1
                ;;
            stdin)
                if [ "${#setup_args[@]}" -eq 0 ]; then
                    (cd "$work/$cwd" && cat "$work/$script" | env "${setup_env[@]}" bash) \
                        > "$work/$name.log" 2>&1
                else
                    (cd "$work/$cwd" && cat "$work/$script" | env "${setup_env[@]}" bash -s -- "${setup_args[@]}") \
                        > "$work/$name.log" 2>&1
                fi
                ;;
            none)
                (cd "$work/$cwd" && env "${setup_env[@]}" bash "$work/$script" "${setup_args[@]}") \
                    > "$work/$name.log" 2>&1
                ;;
        esac
        status=$?
        assert_status "$status_label" "$status_expected" "$status"
        case "$git_mode" in
            absent) assert_path_absent "$git_label" "$git_log" ;;
            clone) assert_regex_count "$git_label" "1" '^clone ' "$git_log" ;;
            none) ;;
        esac
        if [ "$git_mode" = clone ] && [ "$name" != beta ]; then
            assert_regex_count "the $name bootstrap clone uses the default stable branch" "1" \
                '^clone --branch stable ' "$git_log"
        fi
        if [ "$name" = beta ]; then
            assert_regex_count "--branch beta clones the beta branch" "1" \
                '^clone --branch beta ' "$git_log"
        fi
        if [ -n "$marker_label" ]; then
            assert_command_output "$marker_label" "$marker_expected" sed -n \
                's/.*install-source-marker=//p' "$work/$home/.local/share/hyprltm-net/hyprltm-net"
        fi
        if [ "$status_expected" = 0 ] && [ "$name" != yes ] && [ "$name" != yes-checkout ]; then
            assert_fixed_count "$name reports the non-interactive defaults" 1 \
                'prompts use the safe answer no' "$work/$name.log"
        fi
        case "$name" in
            stdin)
                assert_fixed_count "standard-input setup ignores the planted cwd" "0" \
                    'install-source-marker=decoy-cwd' "$work/$home/.local/share/hyprltm-net/hyprltm-net"
                ;;
            clone-fail)
                assert_fixed_count "a failed clone prints no completion banner" "0" \
                    'Installation Complete!' "$work/$name.log"
                assert_equal "a failed clone installs nothing" "absent" \
                    "$([ -e "$work/$home/.local/share/hyprltm-net/.installed-files" ] && echo present || echo absent)"
                ;;
            branch-checkout)
                assert_fixed_count "--checkout with --branch names the conflict" "1" \
                    'cannot be combined with --checkout' "$work/$name.log"
                ;;
        esac
    done

    local private_modes=yes clone_dirs_removed=yes clone_dir clone_mode
    while IFS=$'\t' read -r clone_dir clone_mode; do
        [ "$clone_mode" = "700" ] || private_modes=no
        [ ! -e "$clone_dir" ] || clone_dirs_removed=no
    done < "$work/clone-dirs.log"
    assert_equal "every bootstrap clone uses a private directory" "yes" "$private_modes"
    assert_equal "every bootstrap clone directory is cleaned up" "yes" "$clone_dirs_removed"
}

test_domain_run "$@"
