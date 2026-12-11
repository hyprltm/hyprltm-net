#!/usr/bin/env bash
# Secret edits and reveals preserve file-only transport, permissions, rollback, and UI layout.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$REPO_DIR/modules/lib.sh"
source "$REPO_DIR/modules/profiles.sh"
test_load_functions "$REPO_DIR/modules/core.sh" \
    nmcli_write_secret_file nmcli_activate_secret_file nmcli_read_stored_secret \
    nmcli_secret_permission nmcli_clear_stored_secret nmcli_store_secret redact_secrets \
    escape_pango_text expand_newlines rofi_notice show_error_dialog \
    show_secret_unavailable show_secret_message
test_rearm_cleanup

test_domain_declare secret-edit secret-reveal

state_get() { cat "$1" 2>/dev/null; }
state_set() { printf '%s\n' "$2" > "$1"; }
next_answer() { local n; n=$(test_count_lines "$2"); printf 'x\n' >> "$2"; sed -n "$((n + 1))p" "$1"; }
install_secret_stub() {
    test_install_stub "$1" nmcli
    cp --remove-destination "$TESTS_DIR/stubs/$1" "$TEST_WORK/bin/nmcli"
    chmod +x "$TEST_WORK/bin/nmcli"
}

test_case_secret_edit() {
    test_load_ui_fixture || return 1
    tr_edit_password_message="Edit Password" tr_edit_password_prompt="Enter new password:" tr_edit_wep_key_message="Edit WEP Key"
    tr_edit_private_key_message="Edit Private Key" tr_ask_password_prompt="Enter password:" tr_wifi_wep_key_prompt="Enter the WEP key:"
    tr_8021x_password_prompt="Enter the 802.1X password:" tr_wireguard_private_key_prompt="Enter the WireGuard private key:"
    tr_wpa_psk_invalid="PSK invalid" tr_wep_key_type_mismatch="WEP mismatch" tr_wireguard_key_invalid="WG invalid"
    tr_secret_invalid_character="secret line break" tr_secret_required="secret required" tr_secret_not_stored="The new secret was not stored."
    tr_password_updated_summary="Password Updated" tr_password_updated_body="Password updated successfully for"
    tr_password_update_failed_summary="Update Failed" tr_password_update_failed_body="Failed to update password for"
    tr_wep_key_updated_summary="WEP Key Updated" tr_wep_key_updated_body="WEP key updated successfully for"
    tr_wep_key_update_failed_summary="WEP Key Update Failed" tr_wep_key_update_failed_body="Failed to update the WEP key for"
    tr_private_key_updated_summary="Private Key Updated" tr_private_key_updated_body="Private key updated successfully for"
    tr_private_key_update_failed_summary="Private Key Update Failed" tr_private_key_update_failed_body="Failed to update the private key for"
    tr_secret_reactivate_title="Replace Saved Secret"
    tr_secret_reactivate_body="Saving a new secret activates the connection once. Continue to update the secret for"
    tr_secret_reactivate_hotspot_body="Saving a new secret starts or restarts the hotspot. Continue to update the secret for"
    tr_secret_saved_activation_failed="saved but not activated" tr_secret_restored="previous secret restored"
    tr_secret_restore_failed="previous secret not restored" tr_try_again="Try Again" tr_cancel=Cancel
    tr_connection_failed="Connection Failed" tr_clean_incorrect_pwd="Incorrect password or missing credentials."
    icon_password=PW icon_refresh=R icon_close=X icon_warning=W icon_error=E ROFI_NETWORK_MANAGER_THEME=test-theme

    export TEMP_DIR="$TEST_WORK/temp"; mkdir -p "$TEMP_DIR"
    TYPE_FILE="$TEST_WORK/type" FIELDS="$TEST_WORK/fields" STORED_FILE="$TEST_WORK/stored"
    UP_RC_FILE="$TEST_WORK/up-rc" READ_RC_FILE="$TEST_WORK/read-rc" CLEAR_RC_FILE="$TEST_WORK/clear-rc"
    SKIP_STORE_FILE="$TEST_WORK/skip-store" STORE_ON_UP_FILE="$TEST_WORK/store-on-up"
    LAST_SECRET_FILE="$TEST_WORK/last-secret" UP_COUNT="$TEST_WORK/up-count"
    NM_LOG="$TEST_WORK/nmcli.log" MODIFY_LOG="$TEST_WORK/modify.log" SECLOG="$TEST_WORK/secret.log"
    NOTIFY_LOG="$TEST_WORK/notify.log" MSG_LOG="$TEST_WORK/message.log" WARN_LOG="$TEST_WORK/warning.log"
    ASK_LOG="$TEST_WORK/ask.log" MENU_LOG="$TEST_WORK/menu.log" ASK_QUEUE="$TEST_WORK/ask.queue" ASK_COUNT="$TEST_WORK/ask.count"
    MENU_QUEUE="$TEST_WORK/menu.queue" MENU_COUNT="$TEST_WORK/menu.count" ROFI_STDIN="$TEST_WORK/rofi.stdin" ROFI_ARGV="$TEST_WORK/rofi.argv"
    install_secret_stub secrets/nmcli-edit

    field_value() { awk -F= -v key="$1" '$1 == key { print substr($0, length(key) + 2); exit }' "$FIELDS"; }
    set_field() { printf '%s=%s\n' "$1" "$2" >> "$FIELDS"; }
    queue_ask() { test_queue_init "$ASK_QUEUE"; test_queue_append "$ASK_QUEUE" "$@"; test_queue_init "$ASK_COUNT"; }
    queue_menu() { test_queue_init "$MENU_QUEUE"; test_queue_append "$MENU_QUEUE" "$@"; test_queue_init "$MENU_COUNT"; }
    ask_password() { printf 'ask=%s|%s\n' "${1:-}" "${2:-}" >> "$ASK_LOG"; next_answer "$ASK_QUEUE" "$ASK_COUNT"; }
    display_menu() { printf 'menu=%s|%s\n' "${1:-}" "${2:-}" >> "$MENU_LOG"; next_answer "$MENU_QUEUE" "$MENU_COUNT"; }
    show_warning_dialog() { printf '%s|%s\n' "$1" "$2" >> "$WARN_LOG"; return "$WARN_RC"; }
    show_message() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    send_notification() { printf '%s|%s|%s\n' "$1" "$2" "${3:-normal}" >> "$NOTIFY_LOG"; }
    clean_error_message() { printf '%s\n' "$1"; }
    reset_case() {
        test_reset_files "$TYPE_FILE" "$FIELDS" "$STORED_FILE" "$NM_LOG" "$MODIFY_LOG" "$SECLOG" "$NOTIFY_LOG" \
            "$MSG_LOG" "$WARN_LOG" "$ASK_LOG" "$MENU_LOG" "$UP_COUNT" "$ASK_QUEUE" "$ASK_COUNT" "$MENU_QUEUE" "$MENU_COUNT"
        rm -f "$LAST_SECRET_FILE"
        state_set "$UP_RC_FILE" 0; state_set "$READ_RC_FILE" 0; state_set "$CLEAR_RC_FILE" 0
        state_set "$SKIP_STORE_FILE" 0; state_set "$STORE_ON_UP_FILE" 1; WARN_RC=0
    }
    wifi_profile() { state_set "$TYPE_FILE" 802-11-wireless; set_field 802-11-wireless-security.key-mgmt "$1"; }
    wireguard_profile() { state_set "$TYPE_FILE" wireguard; set_field wireguard.private-key-flags "$1"; }
    prepare_psk_edit() { reset_case; wifi_profile wpa-psk; set_field 802-11-wireless-security.psk-flags 0; }
    secret_file_state() { find "$TEMP_DIR" -maxdepth 1 -name 'nmcli-secret.*' | grep -q . && printf present || printf absent; }
    if nmcli_write_secret_file $'802-1x.identity:foo\n802-1x.password:injected' >/dev/null 2>&1; then
        crlf_state=accepted
    else
        crlf_state=rejected
    fi
    assert_equal "a passwd-file rejects a line break" "rejected" "$crlf_state"
    assert_equal "a rejected passwd-file leaves no file" "absent" "$(secret_file_state)"
    arg_value_count() { grep -A1 -Fx -- "ARG:$1" "$NM_LOG" | grep -Fxc -- "ARG:$2"; }
    assert_exact_fixed_count() { local actual; actual=$(grep -cFx -- "$3" "$4" 2>/dev/null || true); assert_equal "$1" "$2" "${actual:-0}"; }
    secret_kind_case() {
        local label="$1" type="$2" key="$3" eap="$4" identity="$5" flags="$6" wep="$7" expected="$8"
        reset_case; state_set "$TYPE_FILE" "$type"
        case "$type" in
            802-11-wireless)
                set_field 802-11-wireless-security.key-mgmt "$key"
                [ -z "$eap" ] || set_field 802-1x.eap "$eap"; [ -z "$identity" ] || set_field 802-1x.identity "$identity"
                [ -z "$wep" ] || set_field 802-11-wireless-security.wep-key-type "$wep"
                if [ "$flags" != - ]; then
                    case "$key" in wpa-psk|sae) set_field 802-11-wireless-security.psk-flags "$flags" ;;
                        none) set_field 802-11-wireless-security.wep-key-flags "$flags" ;;
                        wpa-eap) set_field 802-1x.password-flags "$flags" ;; esac
                fi ;;
            wireguard) set_field wireguard.private-key-flags "$flags" ;;
        esac
        assert_equal "$label" "$expected" "$(connection_secret_kind uuid-test)"
    }

    secret_kind_case "WPA-PSK is editable" 802-11-wireless wpa-psk "" "" 0 "" wifi-psk
    secret_kind_case "SAE is editable" 802-11-wireless sae "" "" 0 "" wifi-psk
    secret_kind_case "an agent-owned psk is not editable" 802-11-wireless wpa-psk "" "" 2 "" ""
    secret_kind_case "an open network has no secret" 802-11-wireless "" "" "" - "" ""
    secret_kind_case "OWE has no secret" 802-11-wireless owe "" "" - "" ""
    secret_kind_case "WEP is editable when the key type is known" 802-11-wireless none "" "" 0 key wifi-wep
    secret_kind_case "an agent-owned WEP key is not editable" 802-11-wireless none "" "" 2 key ""
    secret_kind_case "an open key-mgmt profile without a WEP type is not editable" 802-11-wireless none "" "" - "" ""
    secret_kind_case "802.1X PEAP with an identity is editable" 802-11-wireless wpa-eap peap user@example 0 "" wifi-8021x
    secret_kind_case "802.1X without an identity is not editable" 802-11-wireless wpa-eap peap "" 0 "" ""
    secret_kind_case "an EAP method without a password is not editable" 802-11-wireless wpa-eap tls user@example 0 "" ""
    secret_kind_case "an agent-owned 802.1X password is not editable" 802-11-wireless wpa-eap ttls user@example 2 "" ""
    secret_kind_case "a stored WireGuard key is editable" wireguard "" "" "" 0 "" wireguard-private-key
    secret_kind_case "an agent-owned WireGuard key is not editable" wireguard "" "" "" 2 "" ""
    secret_kind_case "an ethernet profile has no editable secret" 802-3-ethernet "" "" "" - "" ""

    reset_case; set_field 802-11-wireless-security.wep-tx-keyidx 2
    assert_equal "a WEP slot 2 profile uses its own key property" "802-11-wireless-security.wep-key2" \
        "$(connection_secret_property wifi-wep uuid-test)"
    reset_case; set_field 802-11-wireless-security.wep-tx-keyidx 9
    connection_secret_property wifi-wep uuid-test >/dev/null
    assert_status "an out-of-range WEP slot is refused" 1 "$?"

    reset_case
    secret_specs=(
        "wifi-psk|psk|802-11-wireless-security.psk|802-11-wireless-security.psk-flags|$tr_edit_password_message|$tr_ask_password_prompt"
        "wifi-wep|wep|802-11-wireless-security.wep-key0|802-11-wireless-security.wep-key-flags|$tr_edit_wep_key_message|$tr_wifi_wep_key_prompt"
        "wifi-8021x|802.1X|802-1x.password|802-1x.password-flags|$tr_edit_password_message|$tr_8021x_password_prompt"
        "wireguard-private-key|WireGuard|wireguard.private-key|wireguard.private-key-flags|$tr_edit_private_key_message|$tr_wireguard_private_key_prompt"
    )
    for attribute in property flags label prompt; do
        for spec in "${secret_specs[@]}"; do
            IFS='|' read -r kind prefix property flags label prompt <<< "$spec"
            case "$attribute" in
                property) assert_equal "$prefix property" "$property" "$(connection_secret_property "$kind" uuid-test)" ;;
                flags) assert_equal "$prefix flags property" "$flags" "$(connection_secret_flags_property "$kind")" ;;
                label) assert_equal "$prefix label" "$label" "$(connection_secret_label "$kind")" ;;
                prompt) assert_equal "$prefix prompt" "$prompt" "$(connection_secret_prompt "$kind")" ;;
            esac
        done
    done

    wg_key="$(printf 'A%.0s' {1..43})="
    validation_case() {
        local label="$1" type="$2" key="$3" wep="$4" kind="$5" token="$6" expected="$7" value actual status
        case "$token" in
            @a63) value=$(printf 'a%.0s' {1..63}) ;; @a64) value=$(printf 'a%.0s' {1..64}) ;;
            @g64) value=$(printf 'g%.0s' {1..64}) ;; @cjk30) value=$(printf '\u5bc6%.0s' {1..30}) ;;
            @wg) value="$wg_key" ;; @a44) value=$(printf 'A%.0s' {1..44}) ;; @break) value=$'12345678\nmore' ;; *) value="$token" ;;
        esac
        case "$expected" in @psk) expected="$tr_wpa_psk_invalid" ;; @wep) expected="$tr_wep_key_type_mismatch" ;;
            @required) expected="$tr_secret_required" ;; @wg) expected="$tr_wireguard_key_invalid" ;;
            @character) expected="$tr_secret_invalid_character" ;; esac
        reset_case
        case "$kind" in
            wifi-psk) wifi_profile "$key"; set_field 802-11-wireless-security.psk-flags 0 ;;
            wifi-wep) wifi_profile none; set_field 802-11-wireless-security.wep-key-type "$wep"; set_field 802-11-wireless-security.wep-key-flags 0 ;;
            wifi-8021x) wifi_profile wpa-eap; set_field 802-1x.eap peap; set_field 802-1x.identity user@example; set_field 802-1x.password-flags 0 ;;
            wireguard-private-key) wireguard_profile 0 ;;
        esac
        if [ "$expected" = accepted ]; then
            connection_secret_validate uuid-test "$kind" "$value" >/dev/null; status=$?
            if [ "$status" -eq 0 ]; then actual=accepted; else actual=rejected; fi
        else actual=$(connection_secret_validate uuid-test "$kind" "$value"); fi
        assert_equal "$label" "$expected" "$actual"
    }
    validation_case "a short WPA password is rejected" 802-11-wireless wpa-psk "" wifi-psk short @psk
    validation_case "8 characters are accepted" 802-11-wireless wpa-psk "" wifi-psk 12345678 accepted
    validation_case "an empty WPA password is rejected" 802-11-wireless wpa-psk "" wifi-psk "" @psk
    validation_case "SAE accepts a short password" 802-11-wireless sae "" wifi-psk short accepted
    validation_case "SAE still rejects an empty password" 802-11-wireless sae "" wifi-psk "" @psk
    validation_case "a 5 character WEP key is accepted" 802-11-wireless none key wifi-wep abcde accepted
    validation_case "a 10 digit hexadecimal WEP key is accepted" 802-11-wireless none key wifi-wep 0123456789 accepted
    validation_case "a 10 character non-hex WEP value is rejected" 802-11-wireless none key wifi-wep abcdefghij @wep
    validation_case "a 7 character WEP key is rejected" 802-11-wireless none key wifi-wep abcdefg @wep
    validation_case "a WEP passphrase is accepted" 802-11-wireless none passphrase wifi-wep abcdefgh accepted
    validation_case "an empty WEP passphrase is rejected" 802-11-wireless none passphrase wifi-wep "" @wep
    validation_case "an empty 802.1X password is rejected" 802-11-wireless wpa-eap "" wifi-8021x "" @required
    validation_case "a non-empty 802.1X password is accepted" 802-11-wireless wpa-eap "" wifi-8021x x accepted
    validation_case "a 32 byte base64 WireGuard key is accepted" wireguard "" "" wireguard-private-key @wg accepted
    validation_case "a short WireGuard value is rejected" wireguard "" "" wireguard-private-key abc @wg
    validation_case "a 44 character non-base64 WireGuard value is rejected" wireguard "" "" wireguard-private-key @a44 @wg
    validation_case "a line break is rejected for every kind" 802-11-wireless wpa-psk "" wifi-psk @break @character

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; queue_ask new-secret; edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "psk edit succeeds" 0 "$result"
    assert_equal "psk edit asks the default prompt" "ask=|" "$(head -n1 "$ASK_LOG")"
    assert_literal_line_substring "psk edit warns before the activation" \
        "$icon_warning $tr_secret_reactivate_title|$tr_secret_reactivate_body 'Home Net'" "$WARN_LOG"
    assert_regex_count "psk edit clears with flags 2 then 0" 2 'psk-flags' "$MODIFY_LOG"
    assert_literal_line_substring "psk edit discards the stored value first" \
        "connection modify uuid uuid-test 802-11-wireless-security.psk-flags 2" "$MODIFY_LOG"
    assert_literal_line_substring "psk edit hands the value back to the profile" \
        "connection modify uuid uuid-test 802-11-wireless-security.psk-flags 0" "$MODIFY_LOG"
    assert_line_count "psk edit activates once" 1 "$UP_COUNT"
    assert_literal_line_substring "psk edit bounds the activation" "ARG:--wait" "$NM_LOG"
    assert_equal "the activation wait is 10 seconds" 1 "$(arg_value_count --wait 10)"
    assert_literal_line_substring "psk edit uses passwd-file" "ARG:passwd-file" "$NM_LOG"
    assert_equal "psk edit writes a 0600 file" "mode=600" "$(grep '^mode=' "$SECLOG")"
    assert_equal "psk edit writes the psk property" "802-11-wireless-security.psk:new-secret" "$(cat "$LAST_SECRET_FILE")"
    assert_equal "psk edit removes the file afterwards" absent "$(secret_file_state)"
    assert_equal "psk edit stores the new value" new-secret "$(state_get "$STORED_FILE")"
    assert_regex_count "the new secret never reaches argv" 0 'ARG:new-secret' "$NM_LOG"
    assert_regex_count "the old secret never reaches argv" 0 'ARG:old-secret' "$NM_LOG"
    assert_literal_line_substring "psk edit notifies the update" \
        "$tr_password_updated_summary|$tr_password_updated_body 'Home Net'|normal" "$NOTIFY_LOG"

    reset_case; wifi_profile none; set_field 802-11-wireless-security.wep-key-type key
    set_field 802-11-wireless-security.wep-key-flags 0; state_set "$STORED_FILE" abcde; queue_menu vwxyz
    edit_connection_secret uuid-test "Old Router"; result=$?
    assert_status "wep edit succeeds" 0 "$result"
    assert_equal "wep edit uses the hidden prompt" "menu=3|$tr_wifi_wep_key_prompt" "$(head -n1 "$MENU_LOG")"
    assert_equal "wep edit writes the key property" "802-11-wireless-security.wep-key0:vwxyz" "$(cat "$LAST_SECRET_FILE")"
    assert_equal "wep edit clears the wep flags" 802-11-wireless-security.wep-key-flags "$(awk '{print $5}' "$MODIFY_LOG" | head -n1)"
    assert_literal_line_substring "wep edit notifies its own summary" \
        "$tr_wep_key_updated_summary|$tr_wep_key_updated_body 'Old Router'|normal" "$NOTIFY_LOG"

    reset_case; wifi_profile none; set_field 802-11-wireless-security.wep-key-type key
    set_field 802-11-wireless-security.wep-tx-keyidx 2
    set_field 802-11-wireless-security.wep-key-flags 0; state_set "$STORED_FILE" abcde; queue_menu vwxyz
    edit_connection_secret uuid-test "Old Router"; result=$?
    assert_status "wep slot 2 edit succeeds" 0 "$result"
    assert_equal "wep slot 2 edit writes its own key property" \
        "802-11-wireless-security.wep-key2:vwxyz" "$(cat "$LAST_SECRET_FILE")"

    reset_case; wifi_profile wpa-eap; set_field 802-1x.eap peap; set_field 802-1x.identity user@example
    set_field 802-1x.password-flags 0; state_set "$STORED_FILE" old-eap; queue_ask eappass
    edit_connection_secret uuid-test Campus; result=$?
    assert_status "802.1X edit succeeds" 0 "$result"
    assert_equal "802.1X edit asks its own prompt" "ask=$tr_8021x_password_prompt|$tr_8021x_password_prompt" "$(head -n1 "$ASK_LOG")"
    assert_equal "802.1X writes the identity first" "802-1x.identity:user@example" "$(sed -n 1p "$LAST_SECRET_FILE")"
    assert_equal "802.1X writes the password second" "802-1x.password:eappass" "$(sed -n 2p "$LAST_SECRET_FILE")"
    assert_equal "802.1X stores the password" eappass "$(state_get "$STORED_FILE")"
    assert_regex_count "the 802.1X password never reaches argv" 0 'ARG:eappass' "$NM_LOG"

    reset_case; wireguard_profile 0; state_set "$STORED_FILE" old-key; queue_ask "$wg_key"
    edit_connection_secret uuid-test Office; result=$?
    assert_status "WireGuard edit succeeds" 0 "$result"
    assert_equal "WireGuard edit asks its own prompt" "ask=$tr_wireguard_private_key_prompt|$tr_wireguard_private_key_prompt" "$(head -n1 "$ASK_LOG")"
    assert_equal "WireGuard writes the private key property" "wireguard.private-key:$wg_key" "$(cat "$LAST_SECRET_FILE")"
    assert_literal_line_substring "WireGuard notifies its own summary" \
        "$tr_private_key_updated_summary|$tr_private_key_updated_body 'Office'|normal" "$NOTIFY_LOG"
    assert_fixed_count "the private key never reaches argv" 0 "ARG:$wg_key" "$NM_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; queue_ask new-secret
    edit_connection_secret uuid-test MySpot hotspot; result=$?
    assert_status "hotspot edit succeeds" 0 "$result"
    assert_literal_line_substring "hotspot edit warns about the restart" \
        "$icon_warning $tr_secret_reactivate_title|$tr_secret_reactivate_hotspot_body 'MySpot'" "$WARN_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; state_set "$UP_RC_FILE" 4; queue_ask new-secret
    edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a saved secret reports success even when the activation fails" 0 "$result"
    assert_equal "the stored value is the new one" new-secret "$(state_get "$STORED_FILE")"
    assert_literal_line_substring "the notification says the activation failed" \
        "$tr_password_updated_summary|$tr_secret_saved_activation_failed|normal" "$NOTIFY_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; state_set "$SKIP_STORE_FILE" 1; queue_ask new-secret
    edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a value that did not stay fails" 1 "$result"
    assert_equal "the old secret is back" old-secret "$(state_get "$STORED_FILE")"
    assert_literal_line_substring "the failure names the missing store" "$tr_secret_not_stored" "$NOTIFY_LOG"
    assert_literal_line_substring "the failure reports the restore" "$tr_secret_restored" "$NOTIFY_LOG"
    assert_literal_line_substring "the failure uses the error urgency" "$tr_password_update_failed_summary|" "$NOTIFY_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; state_set "$CLEAR_RC_FILE" 1; queue_ask new-secret
    edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a failed clear fails the edit" 1 "$result"
    assert_equal "the old secret survives the failed clear" old-secret "$(state_get "$STORED_FILE")"
    assert_literal_line_substring "the failed clear reports the restore" "$tr_secret_restored" "$MSG_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; WARN_RC=1; queue_ask new-secret
    edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a declined reactivation fails the edit" 1 "$result"
    assert_line_count "a declined reactivation warns once" 1 "$WARN_LOG"
    assert_line_count "a declined reactivation clears or modifies nothing" 0 "$MODIFY_LOG"
    assert_regex_count "a declined reactivation activates nothing" 0 '^ARG:up$' "$NM_LOG"
    assert_equal "a declined reactivation preserves the old secret" old-secret "$(state_get "$STORED_FILE")"
    assert_equal "a declined reactivation creates no secret file" absent "$(secret_file_state)"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; queue_ask new-secret
    local path_before_failure="$PATH"
    test_install_stub secrets/failing-mktemp fail-secret-mktemp/mktemp
    test_prepend_path "$TEST_WORK/bin/fail-secret-mktemp"
    hash -r
    edit_connection_secret uuid-test "Home Net"; result=$?
    PATH="$path_before_failure"
    hash -r
    assert_status "a secret-file mktemp failure fails the edit" 1 "$result"
    assert_equal "a secret-file mktemp failure preserves the old secret" old-secret "$(state_get "$STORED_FILE")"
    assert_equal "a secret-file mktemp failure leaves no temp file" absent "$(secret_file_state)"
    assert_line_count "a secret-file mktemp failure modifies nothing" 0 "$MODIFY_LOG"
    assert_regex_count "a secret-file mktemp failure activates nothing" 0 '^ARG:up$' "$NM_LOG"
    assert_literal_line_substring "a secret-file mktemp failure reports the missing store" "$tr_secret_not_stored" "$MSG_LOG"

    prepare_psk_edit; state_set "$STORED_FILE" old-secret; state_set "$READ_RC_FILE" 2; queue_ask new-secret
    edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "an unreadable old secret aborts" 1 "$result"
    assert_line_count "an unreadable old secret modifies nothing" 0 "$MODIFY_LOG"
    assert_line_count "an unreadable old secret activates nothing" 0 "$UP_COUNT"

    prepare_psk_edit; queue_ask ""; edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a cancelled prompt fails" 1 "$result"; assert_line_count "a cancelled prompt does not warn" 0 "$WARN_LOG"
    assert_line_count "a cancelled prompt modifies nothing" 0 "$MODIFY_LOG"
    prepare_psk_edit; queue_ask short; edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "an invalid value fails" 1 "$result"
    assert_literal_line_substring "an invalid value reports the rule" "$tr_wpa_psk_invalid" "$MSG_LOG"
    assert_line_count "an invalid value does not warn" 0 "$WARN_LOG"; assert_line_count "an invalid value modifies nothing" 0 "$MODIFY_LOG"
    reset_case; wifi_profile ""; edit_connection_secret uuid-test "Home Net"; result=$?
    assert_status "a profile without an editable secret fails" 1 "$result"
    assert_line_count "a profile without an editable secret does not prompt" 0 "$ASK_LOG"
    assert_literal_line_substring "a profile without an editable secret reports the failure" "$tr_password_update_failed_summary|" "$NOTIFY_LOG"

    assert_equal "a secret is redacted" "Error: ******** rejected" "$(redact_secrets "Error: new-secret rejected" new-secret)"
    assert_equal "an empty value is skipped" "unchanged text" "$(redact_secrets "unchanged text" "")"
    rofi() { printf '%s\n' "$@" > "$ROFI_ARGV"; cat > "$ROFI_STDIN"; }
    show_error_dialog "raw error" "PW  Edit Password"
    assert_line_count "the dialog lists three rows with an edit row" 3 "$ROFI_STDIN"
    assert_equal "the dialog offers the shared edit row first" "PW  Edit Password" "$(sed -n 2p "$ROFI_STDIN")"
    assert_exact_fixed_count "the dialog sizes the list for three rows" 1 'listview { lines: 3; }' "$ROFI_ARGV"
    show_error_dialog "raw error"
    assert_line_count "the dialog lists two rows without an edit row" 2 "$ROFI_STDIN"
    assert_exact_fixed_count "the dialog sizes the list for two rows" 1 'listview { lines: 2; }' "$ROFI_ARGV"
    clean_error_message() { printf '%s\n' "$tr_clean_incorrect_pwd"; }
    : > "$ROFI_STDIN"; show_error_dialog "wrong password" "PW  Edit Password"
    assert_equal "an incorrect password puts the edit row first" "PW  Edit Password" "$(sed -n 1p "$ROFI_STDIN")"
    assert_line_count "an incorrect password still lists three rows" 3 "$ROFI_STDIN"

    local signal_temp="$TEST_WORK/signal-temp" signal_status signal_file
    mkdir -p "$signal_temp"
    test_reset_files "$TEST_WORK/signal-passwd" "$TEST_WORK/signal-file-present" "$NM_LOG"
    install_secret_stub secrets/nmcli-signal
    test_run_tracked env --default-signal=INT --default-signal=TERM bash -c '
        source "$1/tests/lib.sh"
        trap "exit 143" TERM
        test_load_functions "$1/modules/core.sh" \
            cleanup nmcli_write_secret_file nmcli_activate_secret_file nmcli_store_secret
        QR_DIR=""; LOADING_ROFI_PID=""; ACTIVE_SECRET_FILE=""
        TEMP_DIR="$2/signal-temp"
        trap cleanup EXIT
        nmcli_store_secret uuid-signal 802-11-wireless-security.psk signal-secret
    ' _ "$REPO_DIR" "$TEST_WORK"
    signal_status=$?
    signal_file=$(cat "$TEST_WORK/signal-passwd" 2>/dev/null || true)
    assert_status "a catchable signal keeps the conventional activation status" 143 "$signal_status"
    assert_equal "signal activation sees the passwd file" yes "$(cat "$TEST_WORK/signal-file-present" 2>/dev/null || true)"
    assert_equal "signal activation records the passwd path" "$signal_temp" "$(dirname "$signal_file")"
    assert_path_absent "a catchable signal removes the passwd file" "$signal_file"
    assert_equal "a catchable signal leaves no secret temp file" "" "$(find "$signal_temp" -maxdepth 1 -name 'nmcli-secret.*' -print)"
}

test_case_secret_reveal() {
    test_load_ui_fixture || return 1; load_translation_file "$REPO_DIR/modules/i18n/en.lang"
    icon_eye=EYE icon_check=OK icon_warning=WARN
    FLAGS_FILE="$TEST_WORK/flags" VALUE_FILE="$TEST_WORK/value" READ_RC_FILE="$TEST_WORK/read-rc"
    OWN_FILE="$TEST_WORK/own" SYSTEM_FILE="$TEST_WORK/system" PERMISSIONS_FILE="$TEST_WORK/permissions"
    NM_LOG="$TEST_WORK/nmcli.log" ROFI_ARGV="$TEST_WORK/rofi.argv" ROFI_STDIN="$TEST_WORK/rofi.stdin"
    MSG_LOG="$TEST_WORK/messages.log" NOTIFY_LOG="$TEST_WORK/notify.log"
    install_secret_stub secrets/nmcli-reveal
    display_menu() { printf 'ARG:%s\n' "$@" >> "$ROFI_ARGV"; cat > "$ROFI_STDIN"; }
    show_message() { printf '%s|%s\n' "$1" "${2:-}" >> "$MSG_LOG"; }
    send_notification() { printf '%s|%s|%s\n' "$1" "${2:-}" "${3:-normal}" >> "$NOTIFY_LOG"; }
    rofi_notice() {
        printf 'notice|%s\nnotice-title|%s\n' "$2" "${4:-}" >> "$MSG_LOG"
        printf '%s\n' "$@" >> "$ROFI_ARGV"; cat > /dev/null
    }
    reset_case() {
        test_reset_files "$NM_LOG" "$ROFI_ARGV" "$ROFI_STDIN" "$MSG_LOG" "$NOTIFY_LOG" "$VALUE_FILE" "$PERMISSIONS_FILE"
        state_set "$FLAGS_FILE" 0; state_set "$READ_RC_FILE" 0; state_set "$OWN_FILE" yes; state_set "$SYSTEM_FILE" yes
    }
    reveal_read_case() {
        local status_label="$1" output_label="$2" expected_status="$3" expected_output="$4" flags="$5" read_rc="$6" system="$7" value status
        reset_case; state_set "$FLAGS_FILE" "$flags"; state_set "$READ_RC_FILE" "$read_rc"; state_set "$SYSTEM_FILE" "$system"
        value=$(nmcli_read_stored_secret uuid-x 802-11-wireless-security.psk 802-11-wireless-security.psk-flags); status=$?
        assert_equal "$status_label" "$expected_status" "$status"; assert_equal "$output_label" "$expected_output" "$value"
    }
    reveal_read_case "agent-owned reports the secret is held elsewhere" "agent-owned prints nothing" 3 "" 1 99 yes
    assert_regex_count "agent-owned makes no privileged read" 0 'ARG:-s' "$NM_LOG"
    reveal_read_case "not-saved reports the secret is held elsewhere" "not-saved prints nothing" 3 "" 2 0 yes
    assert_regex_count "not-saved makes no privileged read" 0 'ARG:-s' "$NM_LOG"
    reveal_read_case "an allowed empty read reports no stored value" "an allowed empty read prints nothing" 1 "" 0 0 yes
    reveal_read_case "a denied empty read reports not readable" "a denied empty read prints nothing" 2 "" 0 0 auth
    reveal_read_case "a forbidden empty read reports not readable" "a forbidden empty read prints nothing" 2 "" 0 0 no
    reveal_read_case "a failed read reports not readable" "a failed read prints nothing" 2 "" 0 10 yes

    reset_case; printf 'correct horse battery staple\n' > "$VALUE_FILE"
    read_value=$(nmcli_read_stored_secret uuid-x 802-11-wireless-security.psk 802-11-wireless-security.psk-flags)
    assert_equal "a stored value is returned" "correct horse battery staple" "$read_value"
    assert_equal "a stored value reports success" 0 "$?"
    assert_lacks_whole_text "a stored value needs no permission query" "general permissions" "$NM_LOG"

    permission_case() {
        local label="$1" permissions="$2" own="$3" system="$4" expected="$5"
        reset_case; if [ -n "$permissions" ]; then printf '%s\n' "$permissions" > "$PERMISSIONS_FILE"; else : > "$PERMISSIONS_FILE"; fi
        state_set "$OWN_FILE" "$own"; state_set "$SYSTEM_FILE" "$system"
        assert_equal "$label" "$expected" "$(nmcli_secret_permission uuid-x)"
    }
    local current_user other_user
    current_user=$(id -un)
    other_user="${current_user}-other"
    permission_case "an unowned profile resolves the system action" "" yes yes yes
    assert_whole_text_substring "the permission table is queried" "ARG:general" "$NM_LOG"
    assert_whole_text_substring "the permission table is requested by field" "ARG:PERMISSION,VALUE" "$NM_LOG"
    permission_case "an owned profile resolves the own action" "user:$current_user:" auth yes auth
    permission_case "a single other-user profile resolves the system action" "user:$other_user:" auth yes yes
    permission_case "a two-user profile resolves the system action" user:tester,user:nobody auth yes yes
    reset_case; state_set "$SYSTEM_FILE" ""; nmcli_secret_permission uuid-x >/dev/null
    assert_equal "a missing action answer fails the query" 1 "$?"

    reset_case; show_secret_message $'first line\nsecond line'
    assert_whole_text_substring "a secret message uses the notice layout" "notice|" "$MSG_LOG"
    assert_whole_text_substring "a secret message keeps its title" "Secret Not Available" "$MSG_LOG"
    assert_regex_count "a secret message opens no list" 0 '.' "$ROFI_STDIN"

    unchecked=""
    while IFS= read -r hit; do [ -n "$hit" ] || continue; unchecked="$unchecked $hit"; done < <(
        for module in "$REPO_DIR"/modules/*.sh; do
            awk -v name="$(basename "$module")" '
                /^[a-z_]+\(\) \{/ { fn = $0; sub(/\(\).*/, "", fn) }
                /^[[:space:]]*#/ { next }
                /nmcli (-s|--show-secrets)/ && fn != "nmcli_read_stored_secret" { printf "%s:%d:%s\n", name, NR, $0 }
            ' "$module"
        done
    )
    assert_equal "no module calls nmcli -s outside the checked reader" "" "${unchecked# }"
}

test_domain_run "$@"
