#!/usr/bin/env bash
# Uses the real launcher so inherited traps and signal exits are exercised.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare qr-signals

test_case_qr_signals() {
    local work="$TEST_WORK"
    mkdir -p "$work/home" "$work/config" "$work/runtime" "$work/tmp"
    export HOME="$work/home" XDG_CONFIG_HOME="$work/config" TMPDIR="$work/tmp"
    export XDG_RUNTIME_DIR="$work/runtime" LANG=C LC_ALL=C
    export ROFI_STATE="$work/rofi-state" QR_ENCODE_STATE="$work/encode-state" QR_SIGNAL_CASE=normal
    export QR_PATH_LOG="$work/qr-paths"

    test_install_stub system/qr-signals-nmcli nmcli
    test_install_stub system/qr-signals-busctl busctl
    test_install_stub system/qr-signals-fc-list fc-list
    test_install_stub system/qr-signals-rofi rofi
    test_install_stub system/qr-signals-qrencode qrencode

    image_present() { [ -n "$(find "$XDG_RUNTIME_DIR" -name qr.png -print -quit 2>/dev/null)" ] && printf '1' || printf '0'; }
    clear_images() { find "$XDG_RUNTIME_DIR" -name qr.png -delete 2>/dev/null; find "$XDG_RUNTIME_DIR" -maxdepth 1 -type d -name 'hyprltm-net.*' -empty -delete 2>/dev/null; }
    reset_launcher() {
        printf '0\n' > "$ROFI_STATE"
        rm -f "$QR_ENCODE_STATE"
        test_reset_files "$work/launcher.out" "$work/launcher.err"
    }
    run_launcher() {
        export QR_SIGNAL_CASE="$1"
        # Asynchronous shells inherit ignored SIGINT; reset it before the real launcher.
        test_run_tracked env --default-signal=INT --default-signal=TERM bash "$REPO_DIR/hyprltm-net.sh" \
            > "$work/launcher.out" 2> "$work/launcher.err"
    }

    test_run_tracked bash -c '
        _script_dir="$1"
        source "$1/modules/lib.sh"
        source "$1/modules/i18n.sh"
        source "$1/modules/core.sh"
        prepare_qr_dir || exit 20
        printf "PNG" > "$QR_DIR/qr.png"
        exit 0
    ' _ "$REPO_DIR"
    assert_status "normal app exit keeps its conventional status" "0" "$?"
    assert_equal "normal app exit removes the QR image" "0" "$(image_present)"

    clear_images
    mkdir -p "$XDG_RUNTIME_DIR/hyprltm-net.other"
    printf 'stale\n' > "$XDG_RUNTIME_DIR/hyprltm-net.other/qr.png"
    reset_launcher; run_launcher no-qr
    assert_status "a launch without QR sharing exits cleanly" "0" "$?"
    assert_equal "a launch without QR sharing leaves another run's image alone" "1" "$(image_present)"
    assert_path_absent "a launch without QR sharing never starts the encoder" "$QR_ENCODE_STATE"
    clear_images

    local row signal expected_status expected_image clear status_label image_label
    local -a signal_cases=(
        'INT|130|0|yes|SIGINT exits with status 130|SIGINT removes its QR image'
        'TERM|143|0|yes|SIGTERM exits with status 143|SIGTERM removes its QR image'
        'KILL|137|1|yes|SIGKILL keeps its conventional status|SIGKILL leaves its QR image behind'
        'normal|0|1|no|the next app run completes without touching the leftover|the next app run leaves the previous image alone'
    )
    for row in "${signal_cases[@]}"; do
        IFS='|' read -r signal expected_status expected_image clear status_label image_label <<< "$row"
        [ "$clear" = no ] || clear_images
        reset_launcher
        run_launcher "$signal"
        assert_status "$status_label" "$expected_status" "$?"
        if [ "$signal" = normal ]; then
            assert_equal "the next encoder sees no stale image" "absent" "$(cat "$QR_ENCODE_STATE")"
        fi
        assert_equal "$image_label" "$expected_image" "$(image_present)"
    done
}

test_domain_run "$@"
