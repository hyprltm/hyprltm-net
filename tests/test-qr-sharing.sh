#!/usr/bin/env bash
# QR payloads, secret-read refusals, and image lifecycle in isolated child cases.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare qr-payload qr-refusal

eq() { assert_equal "$@"; }
has() { assert_fixed_count "$1" 1 "$2" "$3"; }
no() { assert_fixed_count "$1" 0 "$2" "$3"; }
no_line() { eq "$1" 0 "$(grep -cFx -- "$2" "$3" || true)"; }
rows() { assert_regex_count "$@"; }
empty() { assert_empty_file "$@"; }
status() { assert_status "$@"; }
text_has() { assert_whole_text_substring "$@"; }
text_lacks() { assert_lacks_whole_text "$@"; }
put() { printf '%s\n' "$2" > "$TEST_WORK/$1"; }
get() { cat "$TEST_WORK/$1" 2>/dev/null; }

test_case_qr_payload() {
    source "$REPO_DIR/modules/lib.sh"
    export TEMP_DIR="$TEST_WORK/tempdir" XDG_RUNTIME_DIR="$TEST_WORK/runtime"
    export CAPTURE="$TEST_WORK/payload"
    export QR_CAPTURE="$CAPTURE" QR_STATUS=0 QR_ENCODE_STATE="$TEST_WORK/encode-state"
    export MESSAGE_LOG="$TEST_WORK/messages" ROFI_LOG="$TEST_WORK/rofi"
    mkdir -p "$TEMP_DIR" "$XDG_RUNTIME_DIR"
    test_reset_files "$MESSAGE_LOG" "$ROFI_LOG"
    test_install_stub qr-sharing/qrencode qrencode
    _script_dir="$REPO_DIR"
    ROFI_NETWORK_MANAGER_THEME="$REPO_DIR/themes/ltmnight.rasi"
    rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME") rofi_radius_args=()
    HOTSPOT_DIALOG_THEME_ARGS=(); _rofi_window_background=""
    tr_qrcode_error="QR error" tr_qrcode_message="QR dialog" tr_qrcode_no_password="No password"
    tr_qrcode_unsupported="QR unsupported" tr_qrcode_generating="Generating" tr_scan_to_connect="Scan to connect"
    tr_done="Done" icon_qrcode=QR icon_close=X
    local reserved_ssid='my:net;x,y"z\w' escaped_ssid='my\:net\;x\,y\"z\\w'
    local escaped_secret='pa\;ss\:word' payload_prefix="WIFI:T"
    local fixture_secret; fixture_secret=$(printf 'sample%.0s' {1..2})

    show_message() { printf '%s\n' "$*" >> "$MESSAGE_LOG"; }
    test_noop_spinner
    rofi() { printf 'CALL\n' >> "$ROFI_LOG"; cat >/dev/null; printf '%s\n' "X Done"; }
    detect_capabilities
    test_load_functions "$REPO_DIR/modules/core.sh" resolve_theme_file rasi_quote prepare_qr_dir \
        prepare_hotspot_dialog_theme rofi_hotspot_dialog wifi_qr_escape wifi_qr_security_type wifi_qr_encode show_qrcode

    eq "escapes the five reserved characters" "$escaped_ssid" "$(wifi_qr_escape "$reserved_ssid" yes)"
    eq "quotes an even hex SSID" '"ABCD"' "$(wifi_qr_escape 'ABCD' yes)"
    eq "leaves an odd hex SSID alone" 'ABC' "$(wifi_qr_escape 'ABC' yes)"
    eq "leaves a normal SSID alone" 'Open Net' "$(wifi_qr_escape 'Open Net' yes)"
    eq "leaves an even hex password alone" 'ABCD' "$(wifi_qr_escape 'ABCD')"
    eq "an open hotspot is encoded as nopass" "nopass" "$(wifi_qr_security_type open "")"

    qr_value() {
        case "$1" in
            reserved-ssid) printf '%s' "$reserved_ssid" ;;
            reserved-secret) printf 'pa;ss:%s' word ;;
            escaped-ssid) printf '%s' "$escaped_ssid" ;;
            escaped-secret) printf '%s' "$escaped_secret" ;;
            fixture) printf '%s' "$fixture_secret" ;;
            empty) ;;
            *) printf '%s' "$1" ;;
        esac
    }
    reset_case() { test_reset_files "$CAPTURE" "$MESSAGE_LOG" "$ROFI_LOG" "$QR_ENCODE_STATE"; rm -f "$TEMP_DIR"/*; }
    run_qr_payload() {
        local label="$1" ssid="$2" key_mgmt="$3" password="$4" hidden="$5" wep_key="$6"
        local security="$7" expected_ssid="$8" expected_password="$9" hidden_field="${10}"
        local expected="${payload_prefix}:${security};S:$(qr_value "$expected_ssid");"
        [ "$security" = nopass ] || expected+="P:$(qr_value "$expected_password");"
        expected+="${hidden_field};"
        reset_case
        show_qrcode "$(qr_value "$ssid")" "$key_mgmt" "$(qr_value "$password")" "$hidden" "$(qr_value "$wep_key")"
        eq "$label" "$expected" "$(cat "$CAPTURE")"
    }
    while IFS='|' read -r label ssid key_mgmt password hidden wep_key security expected_ssid expected_password hidden_field; do
        run_qr_payload "$label" "$ssid" "$key_mgmt" "$password" "$hidden" "$wep_key" \
            "$security" "$expected_ssid" "$expected_password" "$hidden_field"
    done < "$TESTS_DIR/data/qr-sharing/payloads.txt"

    reset_case; show_qrcode Office wpa-eap "$fixture_secret" no
    eq "enterprise mode reports the unsupported message" "QR unsupported QR dialog" "$(cat "$MESSAGE_LOG")"
    eq "enterprise mode encodes nothing" 0 "$([ -s "$CAPTURE" ] && echo 1 || echo 0)"
    reset_case; show_qrcode Home wpa-psk "" no
    eq "personal mode without a secret is refused" "No password QR dialog" "$(cat "$MESSAGE_LOG")"
    eq "refused mode encodes nothing" 0 "$([ -s "$CAPTURE" ] && echo 1 || echo 0)"

    reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "the payload sidecar is never created" 0 "$(find "$TEMP_DIR" "$XDG_RUNTIME_DIR" -name qr_data | wc -l | tr -d ' ')"
    eq "the image is removed after the dialog" 0 "$(find "$XDG_RUNTIME_DIR" -name qr.png | wc -l | tr -d ' ')"
    has "the dialog was shown" CALL "$ROFI_LOG"
    reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    case "$QR_DIR" in
        "$XDG_RUNTIME_DIR"/hyprltm-net.*) eq "the QR directory carries the per-run name" yes yes ;;
        *) eq "the QR directory carries the per-run name" yes no ;;
    esac
    eq "the image directory is private" 700 "$(stat -c %a "$QR_DIR" 2>/dev/null)"
    rofi() { printf 'CALL\n' >> "$ROFI_LOG"; cat >/dev/null; stat -c %a "$QR_DIR/qr.png" > "$TEST_WORK/mode" 2>/dev/null; printf '%s\n' "X Done"; }
    reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "the image is unreadable to other users" 600 "$(cat "$TEST_WORK/mode" 2>/dev/null)"
    rofi() { printf 'CALL\n' >> "$ROFI_LOG"; cat >/dev/null; printf '%s\n' "X Done"; }
    mkdir -p "$QR_DIR"; printf 'stale' > "$QR_DIR/qr.png"
    reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "a stale image is cleared at encoder entry" absent "$(cat "$QR_ENCODE_STATE")"
    _rofi_window_background="rgba(12,34,56,0.94)"
    rofi_radius_args=(-theme-str "window { border-radius: 14px; }")
    rofi() { printf 'CALL\n' >> "$ROFI_LOG"; printf '%s\n' "$@" > "$TEST_WORK/rofi-argv"; cat >/dev/null; printf '%s\n' "X Done"; }
    reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "the QR dialog uses the generated hotspot dialog theme" "$QR_DIR/hotspot-dialog.rasi" \
        "$(sed -n '/^-theme$/{n;p;}' "$TEST_WORK/rofi-argv")"
    has "the QR dialog keeps the generated opacity override" \
        'window { background-color: rgba(12,34,56,0.94); }' "$TEST_WORK/rofi-argv"
    has "the QR dialog keeps the radius override" 'window { border-radius: 14px; }' "$TEST_WORK/rofi-argv"
    eq "the QR dialog selects the Done row" "1" \
        "$(sed -n '/^-selected-row$/{n;p;}' "$TEST_WORK/rofi-argv")"
    has "the QR dialog uses the hotspot dialog theme, not a width override" 'hotspot-dialog.rasi' "$TEST_WORK/rofi-argv"
    no "the QR dialog no longer ships its old width override" 'window { width: 500px; }' "$TEST_WORK/rofi-argv"
    no "the QR dialog shows no empty message band" '-mesg' "$TEST_WORK/rofi-argv"
    has "the QR dialog disables the message widget" 'message { enabled: false; }' "$TEST_WORK/rofi-argv"
    _rofi_window_background=""; rofi_radius_args=()
    reset_case; QR_STATUS=2; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "a failed encode reports the error" "QR error QR dialog" "$(cat "$MESSAGE_LOG")"
    eq "a failed encode leaves no sidecar" 0 "$(find "$TEMP_DIR" "$XDG_RUNTIME_DIR" -name qr_data | wc -l | tr -d ' ')"
    eq "a failed encode leaves no image" 0 "$(find "$XDG_RUNTIME_DIR" -name qr.png | wc -l | tr -d ' ')"
    no "a failed encode shows no dialog" CALL "$ROFI_LOG"

    QR_STATUS=0; QR_DIR=""; unset XDG_RUNTIME_DIR; reset_case; show_qrcode Home wpa-psk "$fixture_secret" no
    eq "QR fallback uses the private temporary directory" "$TEMP_DIR" "$QR_DIR"
    eq "the fallback QR directory is private" 700 "$(stat -c %a "$TEMP_DIR")"
    eq "the fallback encoder sees no stale image" absent "$(cat "$QR_ENCODE_STATE")"
    eq "the fallback QR image is removed after the dialog" 0 "$(find "$TEMP_DIR" -maxdepth 1 -name qr.png | wc -l | tr -d ' ')"
}

test_case_qr_refusal() {
    test_load_ui_fixture
    load_translation_file "$REPO_DIR/modules/i18n/en.lang"
    export TEMP_DIR="$TEST_WORK/temp" XDG_RUNTIME_DIR="$TEST_WORK/runtime"
    export QR_CAPTURE="$TEST_WORK/qr-payload.log" QR_STATUS=0 QR_ENCODE_STATE="$TEST_WORK/encode-state"
    local NM_LOG="$TEST_WORK/nmcli.log" MSG_LOG="$TEST_WORK/messages.log" ROFI_ARGV_LOG="$TEST_WORK/rofi-argv.log"
    mkdir -p "$TEMP_DIR" "$XDG_RUNTIME_DIR"
    test_install_stub qr-sharing/qrencode qrencode
    local cafe_fixture wep_fixture
    cafe_fixture=$(printf 'cafe-fixture%.0s' {1..2}); wep_fixture=$(printf 'wep%.0s' {1..2})

    nmcli() {
        local arg; for arg in "$@"; do printf 'ARG:%s\n' "$arg" >> "$NM_LOG"; done
        case "${1:-} ${2:-} ${3:-} ${4:-} ${5:-}" in
            "-e no -g connection.permissions connection") get permissions ;;
            "-e no -g 802-11-wireless-security.psk-flags connection") get flags ;;
            "-e no -g 802-11-wireless-security.wep-key-type connection") get wep-type ;;
            "-e no -g 802-11-wireless-security.wep-tx-keyidx connection") get wep-tx-keyidx ;;
            "-e no -g 802-11-wireless-security.wep-key-flags connection") get wep-flags ;;
            "-e no -g 802-11-wireless.ssid connection") printf 'Cafe WiFi\n' ;;
            "-e no -g 802-11-wireless-security.key-mgmt connection") get keymgmt ;;
            "-e no -g 802-11-wireless.hidden connection") printf 'no\n' ;;
            *) case "${1:-}" in
                   -s) [ "$(get read-rc)" -eq 0 ] || return "$(get read-rc)"; get value ;;
                   --colors) printf 'org.freedesktop.NetworkManager.settings.modify.own:%s\n' "$(get system)"
                             printf 'org.freedesktop.NetworkManager.settings.modify.system:%s\n' "$(get system)" ;;
               esac ;;
        esac
    }
    has_tool() { [ "$1" = qrencode ]; }
    show_message() { printf '%s\n' "$1" >> "$MSG_LOG"; }
    rofi_notice() { printf 'notice|%s\n' "$2" >> "$MSG_LOG"; cat >/dev/null; }
    test_noop_spinner
    rofi() { printf '%s\n' "$@" >> "$ROFI_ARGV_LOG"; cat >/dev/null; printf '%s\n' "X Done"; }
    rofi_radius_args=(); ROFI_NETWORK_MANAGER_THEME="$TEST_WORK/theme.rasi"
    rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME")
    HOTSPOT_DIALOG_THEME_ARGS=(); _rofi_window_background=""; _script_dir="$REPO_DIR"
    tr_done="Done" icon_qrcode=QR icon_close=X
    test_load_functions "$REPO_DIR/modules/core.sh" resolve_theme_file rasi_quote prepare_qr_dir \
        prepare_hotspot_dialog_theme rofi_hotspot_dialog wifi_qr_escape nmcli_secret_permission \
        nmcli_read_stored_secret wifi_qr_security_type wifi_qr_encode shell_quote_value show_secret_unavailable \
        show_secret_message show_qrcode
    test_load_functions "$REPO_DIR/modules/lib.sh" wifi_profile_has_wep_key wep_key_index
    test_load_function "$REPO_DIR/modules/profiles.sh" show_wifi_profile_qrcode

    reset_case() {
        test_reset_files "$NM_LOG" "$QR_CAPTURE" "$MSG_LOG" "$ROFI_ARGV_LOG" "$QR_ENCODE_STATE" "$TEST_WORK/value" "$TEST_WORK/permissions" "$TEST_WORK/wep-type"
        put flags 0; put keymgmt wpa-psk; put wep-type 0; put wep-flags 0; put wep-tx-keyidx 0; put read-rc 0; put system yes
    }
    run_refusal() {
        local scenario="$1" key_mgmt="$2" flags="$3" wep_flags="$4" read_rc="$5" system="$6" value="$7" name="$8" wep_type="$9"
        reset_case; put keymgmt "$key_mgmt"; put read-rc "$read_rc"; put system "$system"
        [ "$flags" = EMPTY ] && : > "$TEST_WORK/flags" || put flags "$flags"
        put wep-flags "$wep_flags"; put wep-type "$wep_type"
        case "$value" in CAFE) put value "$cafe_fixture" ;; WEP) put value "$wep_fixture" ;; esac
        show_wifi_profile_qrcode uuid-w "$name"
        case "$scenario" in
            readable) text_has "a readable secret is encoded" "P:${cafe_fixture};" "$QR_CAPTURE" ;;
            refused) local rc=$?; status "a refused read fails the QR" 1 "$rc"
                rows "a refused read encodes nothing" 0 . "$QR_CAPTURE"
                text_has "a refused read says why" "$tr_secret_refused_auth" "$MSG_LOG"
                text_has "a refused read names the profile" "'Cafe WiFi'" "$MSG_LOG" ;;
            quoted) text_has "a quoted name is escaped for the shell" "'John'\\''s WiFi'" "$MSG_LOG"
                text_lacks "a refusal is not reported as missing password" "$tr_qrcode_no_password" "$MSG_LOG" ;;
            agent) rows "an agent-owned secret encodes nothing" 0 . "$QR_CAPTURE"
                text_has "an agent-owned secret says the daemon holds no copy" "$tr_secret_held_elsewhere" "$MSG_LOG"
                text_lacks "an agent-owned secret is not reported as missing" "$tr_qrcode_no_password" "$MSG_LOG"
                text_lacks "an agent-owned secret is not called a refusal" "$tr_secret_refused_auth" "$MSG_LOG" ;;
            failed) rows "a failed read encodes nothing" 0 . "$QR_CAPTURE"
                text_has "a failed read says why" "$tr_secret_refused" "$MSG_LOG"
                text_lacks "a failed read is not reported as missing password" "$tr_qrcode_no_password" "$MSG_LOG" ;;
            empty-p) text_lacks "no payload carries an empty P field" "P:;" "$QR_CAPTURE" ;;
            open-none)
                local rc=$?
                status "an explicit none open profile succeeds" 0 "$rc"
                text_has "an explicit none open profile encodes nopass" 'T:nopass;' "$QR_CAPTURE"
                text_lacks "an explicit none open profile has no password field" 'P:' "$QR_CAPTURE"
                no_line "an explicit none open profile reads no PSK flags" 'ARG:802-11-wireless-security.psk-flags' "$NM_LOG"
                no_line "an explicit none open profile reads no WEP flags" 'ARG:802-11-wireless-security.wep-key-flags' "$NM_LOG"
                no_line "an explicit none open profile performs no secret read" 'ARG:-s' "$NM_LOG" ;;
            open-unknown)
                local rc=$?
                status "an unknown WEP key type succeeds as open" 0 "$rc"
                text_has "an unknown WEP key type encodes nopass" 'T:nopass;' "$QR_CAPTURE"
                text_lacks "an unknown WEP key type has no password field" 'P:' "$QR_CAPTURE"
                no_line "an unknown WEP key type reads no WEP flags" 'ARG:802-11-wireless-security.wep-key-flags' "$NM_LOG"
                no_line "an unknown WEP key type performs no secret read" 'ARG:-s' "$NM_LOG" ;;
            open-refused|owe-refused)
                local rc=$?
                if [ "$scenario" = open-refused ]; then label=Open; else label=OWE; fi
                status "$label refused case succeeds" 0 "$rc"
                text_has "$label refused case encodes nopass" 'T:nopass;' "$QR_CAPTURE"
                text_lacks "$label refused case has no password field" 'P:' "$QR_CAPTURE"
                no_line "$label refused case reads no PSK flags" 'ARG:802-11-wireless-security.psk-flags' "$NM_LOG"
                no_line "$label refused case never shows secrets" 'ARG:-s' "$NM_LOG" ;;
            open-agent|owe-agent)
                local rc=$?
                if [ "$scenario" = open-agent ]; then label=Open; else label=OWE; fi
                status "$label agent-owned case succeeds" 0 "$rc"
                text_has "$label agent-owned case encodes nopass" 'T:nopass;' "$QR_CAPTURE"
                text_lacks "$label agent-owned case has no password field" 'P:' "$QR_CAPTURE"
                no_line "$label agent-owned case reads no PSK flags" 'ARG:802-11-wireless-security.psk-flags' "$NM_LOG"
                no_line "$label agent-owned case never shows secrets" 'ARG:-s' "$NM_LOG" ;;
            open) rows "an open network still reaches the encoder" 1 . "$QR_CAPTURE"
                text_lacks "an open network is not called held elsewhere" "$tr_secret_held_elsewhere" "$MSG_LOG"
                has "an open QR dialog uses the hotspot dialog theme" 'hotspot-dialog.rasi' "$ROFI_ARGV_LOG" ;;
            owe) rows "an OWE network still reaches the encoder" 1 . "$QR_CAPTURE"
                has "an OWE QR dialog uses the hotspot dialog theme" 'hotspot-dialog.rasi' "$ROFI_ARGV_LOG" ;;
            wep) rows "a WEP network reaches the encoder" 1 . "$QR_CAPTURE"
                text_has "a WEP network encodes its key" "$wep_fixture" "$QR_CAPTURE" ;;
            wep-missing|wep-unreadable)
                local rc=$?
                if [ "$scenario" = wep-missing ]; then label="a WEP profile with no stored key"; else label="an unreadable WEP key"; fi
                status "$label fails the QR" 1 "$rc"
                rows "$label encodes nothing" 0 . "$QR_CAPTURE"
                text_lacks "$label is not downgraded to nopass" 'T:nopass;' "$QR_CAPTURE"
                has "$label reads the WEP flags" 'ARG:802-11-wireless-security.wep-key-flags' "$NM_LOG"
                has "$label attempts the secret read" 'ARG:-s' "$NM_LOG"
                if [ "$scenario" = wep-missing ]; then text_has "$label reports the missing key" "$tr_qrcode_no_password" "$MSG_LOG"
                else text_has "$label reports the refusal" "$tr_secret_refused" "$MSG_LOG"; fi ;;
            agent-wep) rows "an agent-owned WEP key encodes nothing" 0 . "$QR_CAPTURE"
                text_has "an agent-owned WEP key says the daemon holds no copy" "$tr_secret_held_elsewhere" "$MSG_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario key_mgmt flags wep_flags read_rc system value name wep_type; do
        run_refusal "$scenario" "$key_mgmt" "$flags" "$wep_flags" "$read_rc" "$system" "$value" "$name" "$wep_type"
    done < "$TESTS_DIR/data/qr-sharing/refusals.txt"

    reset_case; put keymgmt none; put wep-type key; put wep-tx-keyidx 2; put value WEP
    show_wifi_profile_qrcode uuid-w "Old Router"
    text_has "a WEP profile reads the active key slot" 'ARG:802-11-wireless-security.wep-key2' "$NM_LOG"
    text_lacks "a WEP profile does not read slot 0" 'ARG:802-11-wireless-security.wep-key0' "$NM_LOG"
}

test_domain_run "$@"
