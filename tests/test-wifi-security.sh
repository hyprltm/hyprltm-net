#!/usr/bin/env bash
# Covers security-mode profile mapping, secret channels, and hidden-network routing.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$REPO_DIR/modules/lib.sh"
source "$REPO_DIR/modules/wifi.sh"
source "$REPO_DIR/modules/profiles.sh"
test_load_functions "$REPO_DIR/modules/core.sh" \
    nmcli_write_secret_file nmcli_activate_with_secret ask_valid_ssid
test_rearm_cleanup

fixture_values() {
    local entry
    for entry in "$@"; do printf -v "${entry%%=*}" '%s' "${entry#*=}"; done
}

test_domain_declare wifi-security saved-secret-retry secret-kind wifi-qr-guards

test_case_wifi_security() {
    test_load_ui_fixture || return 1
    tr_wifi_transition_prompt=Transition tr_wifi_transition_compat=Compatibility tr_wifi_transition_sae="WPA3 only" tr_cancel=Cancel
    tr_wifi_security_prompt=Security tr_wifi_security_open=Open tr_wifi_security_personal="WPA2/WPA3" tr_wifi_security_sae="WPA3 only"
    tr_wifi_security_wep=WEP tr_wifi_security_enterprise=Enterprise tr_connect_hidden_prompt="Hidden name"
    tr_wifi_profile_ambiguous="Ambiguous profile"
    tr_connecting_to="Connecting to" tr_please_wait=", please wait" tr_cancelled_no_password=cancelled
    tr_wifi_wep_title="WEP warning" tr_wifi_wep_warning="WEP is insecure" tr_wifi_wep_key_prompt="WEP key"
    tr_wifi_enterprise_prompt="EAP method" tr_wifi_eap_peap=PEAP tr_wifi_eap_ttls_pap="TTLS PAP" tr_wifi_eap_ttls_mschapv2="TTLS MSCHAPv2"
    tr_wifi_identity_prompt=Identity tr_wifi_anonymous_identity_prompt="Anonymous identity" tr_wifi_ca_cert_prompt="CA path"
    tr_wifi_ca_cert_missing="CA missing" tr_wifi_identity_required="Identity required" tr_wifi_security_unsupported="Unsupported security"
    tr_notice_error_summary="Connection Error" tr_notice_error_body="Failed to connect to"
    tr_notice_connected_summary=Connected tr_notice_connected_body="Connected to" tr_try_again="Try Again"
    tr_not_available=N/A
    tr_edit_password_message="Edit Password" tr_hotspot_password_length="Password must be 8 to 63 ASCII characters, or 64 hexadecimal digits."
    tr_hotspot_ssid_length="Network name must be 1 to 32 octets."
    icon_check=CHECK icon_wifi_secure=SEC icon_close=CLOSE icon_unlock=OPEN icon_warning=WARN icon_password=PW icon_refresh=R
    interface_to_use=wlan0 DO_EXIT=false

    export TEMP_DIR="$TEST_WORK/tempdir"
    mkdir -p "$TEMP_DIR"
    NMLOG="$TEST_WORK/nmcli.log" CMDLOG="$TEST_WORK/nmcli.cmd" SECLOG="$TEST_WORK/secret.log" DIALOGLOG="$TEST_WORK/dialog.log"
    ACTIVE_FILE="$TEST_WORK/active" ADDED_MARKER="$TEST_WORK/added"
    MENU_QUEUE="$TEST_WORK/menu.queue" MENU_COUNT="$TEST_WORK/menu.count" ASK_QUEUE="$TEST_WORK/ask.queue" ASK_COUNT="$TEST_WORK/ask.count"
    DIALOG_QUEUE="$TEST_WORK/dialog.queue" DIALOG_COUNT="$TEST_WORK/dialog.count" UP_QUEUE="$TEST_WORK/up.queue" UP_COUNT="$TEST_WORK/up.count"
    ADD_COUNT="$TEST_WORK/add.count" DELETE_COUNT="$TEST_WORK/delete.count" MODIFY_COUNT="$TEST_WORK/modify.count"
    PROFILE_LOOKUP_COUNT="$TEST_WORK/profile-lookups"
    test_install_stub wifi-security/nmcli nmcli
    cp --remove-destination "$TESTS_DIR/stubs/wifi-security/nmcli" "$TEST_WORK/bin/nmcli"
    chmod +x "$TEST_WORK/bin/nmcli"

    temporary_connection_id() { printf '%s-temp\n' "$1"; }
    queue() { test_queue_init "$MENU_QUEUE"; test_queue_append "$MENU_QUEUE" "$@"; test_queue_init "$MENU_COUNT"; }
    ask_queue() { test_queue_init "$ASK_QUEUE"; test_queue_append "$ASK_QUEUE" "$@"; test_queue_init "$ASK_COUNT"; }
    dialog_queue() { test_queue_init "$DIALOG_QUEUE"; test_queue_append "$DIALOG_QUEUE" "$@"; test_queue_init "$DIALOG_COUNT"; }
    up_queue() { test_queue_init "$UP_QUEUE"; test_queue_append "$UP_QUEUE" "$@"; test_queue_init "$UP_COUNT"; }
    next_answer() { local n; n=$(test_count_lines "$2"); printf 'x\n' >> "$2"; sed -n "$((n + 1))p" "$1"; }
    display_menu() { next_answer "$MENU_QUEUE" "$MENU_COUNT"; }
    ask_password() { next_answer "$ASK_QUEUE" "$ASK_COUNT"; }
    show_warning_dialog() { printf 'warning=[%s]\n' "$1" >> "$DIALOGLOG"; return "${WARNING_RC:-0}"; }
    show_message() { printf 'message=[%s]\n' "$*" >> "$DIALOGLOG"; }
    show_error_message() { printf 'errormsg=[%s]\n' "$*" >> "$DIALOGLOG"; }
    send_notification() { printf 'notify=[%s] [%s]\n' "$1" "$2" >> "$DIALOGLOG"; }
    test_noop_spinner
    check_captive_portal() { return 1; }
    show_error_dialog() {
        : >> "$DIALOGLOG"; printf 'dialog=[%s]\ndialog_flag=[%s]\n' "$1" "$2" >> "$DIALOGLOG"
        next_answer "$DIALOG_QUEUE" "$DIALOG_COUNT"
    }
    menu_connection() { printf 'menu=%s %s\n' "$1" "$2" >> "$DIALOGLOG"; }
    connection_secret_kind() { return 1; }
    find_active_wifi_uuid() { [ -n "${ACTIVE_UUID:-}" ] && printf '%s\n' "$ACTIVE_UUID"; }
    PROFILE_MODE=none
    find_wifi_profile_uuid() {
        case "$PROFILE_MODE" in
            saved) printf 'uuid-saved\n' ;; existing) printf 'uuid-existing\n' ;; ambiguous) return 2 ;;
            unsupported) return 4 ;;
            retry-ambiguous)
                local lookup_count=0
                [ ! -f "$PROFILE_LOOKUP_COUNT" ] || lookup_count=$(cat "$PROFILE_LOOKUP_COUNT")
                lookup_count=$((lookup_count + 1))
                printf '%s\n' "$lookup_count" > "$PROFILE_LOOKUP_COUNT"
                [ "$lookup_count" -lt 3 ] || return 2
                return 1 ;;
            retry-unsupported)
                local lookup_count=0
                [ ! -f "$PROFILE_LOOKUP_COUNT" ] || lookup_count=$(cat "$PROFILE_LOOKUP_COUNT")
                lookup_count=$((lookup_count + 1))
                printf '%s\n' "$lookup_count" > "$PROFILE_LOOKUP_COUNT"
                [ "$lookup_count" -lt 3 ] || return 4
                return 1 ;;
            retry-query-failure)
                local lookup_count=0
                [ ! -f "$PROFILE_LOOKUP_COUNT" ] || lookup_count=$(cat "$PROFILE_LOOKUP_COUNT")
                lookup_count=$((lookup_count + 1))
                printf '%s\n' "$lookup_count" > "$PROFILE_LOOKUP_COUNT"
                [ "$lookup_count" -lt 2 ] || return 3
                return 1 ;;
            *) if [ -f "$ADDED_MARKER" ]; then printf 'uuid-created\n'; else return 1; fi ;;
        esac
    }
    arg_value_count() { grep -F -A1 -- "ARG:$1" "$NMLOG" | grep -Fxc -- "ARG:$2"; }
    assert_exact_fixed_count() { local actual; actual=$(grep -cFx -- "$3" "$4" 2>/dev/null || true); assert_equal "$1" "$2" "${actual:-0}"; }
    secret_file_state() { find "$TEMP_DIR" -maxdepth 1 -name 'nmcli-secret.*' | grep -q . && printf present || printf absent; }
    assert_command_rejected() { local label="$1"; shift; "$@" >/dev/null 2>&1; assert_nonzero_status "$label" "$?"; }
    reset_case() {
        test_reset_files "$NMLOG" "$CMDLOG" "$SECLOG" "$DIALOGLOG" "$ACTIVE_FILE" "$ADD_COUNT" "$DELETE_COUNT" "$MODIFY_COUNT" "$PROFILE_LOOKUP_COUNT"
        rm -f "$ADDED_MARKER"; queue; ask_queue secret; dialog_queue; up_queue 0; DO_EXIT=false
        export ADD_RC=0 UUID_BY_ID_RC=0 MODIFY_RC=0 DELETE_RC=0 UP_ADDS=yes ACTIVE_QUERY_RC=0
        WARNING_RC=0 PROFILE_MODE=none ACTIVE_UUID=""
        wifi_secret_value="" wifi_wep_key_type="" wifi_eap_method="" wifi_phase2_auth=""
        wifi_identity="" wifi_anonymous_identity="" wifi_ca_cert=""
    }
    profile_add_case() {
        local success="$1" key_label="$2" mode="$3" ssid="$4" hidden="$5" key="${6:-}"
        local eap="${7:-}" phase="${8:-}" identity="${9:-}" anonymous="${10:-}" ca="${11:-}"
        reset_case; wifi_secret_value=s3cret wifi_wep_key_type=key wifi_eap_method="$eap" wifi_phase2_auth="$phase"
        wifi_identity="$identity" wifi_anonymous_identity="$anonymous" wifi_ca_cert="$ca"
        assert_command_status "$success" 0 wifi_profile_add "$ssid" "$mode" "$hidden"
        [ -z "$key_label" ] || assert_equal "$key_label key management" 1 "$(arg_value_count wifi-sec.key-mgmt "$key")"
    }
    activate_case() {
        local success="$1" mode="$2" hidden="$3" secret="$4"
        reset_case; wifi_secret_value="$secret"
        if [ -n "$success" ]; then assert_command_status "$success" 0 wifi_profile_activate uuid-1 "$mode" "$hidden"
        else wifi_profile_activate uuid-1 "$mode" "$hidden" >/dev/null; fi
    }
    prompt_case() {
        local mode="$1" warning_rc="$2"; shift 2; local -a menu=() ask=()
        while [ "$#" -gt 0 ] && [ "$1" != -- ]; do menu+=("$1"); shift; done; shift; ask=("$@")
        [ "${#ask[@]}" -gt 0 ] || ask=(secret)
        reset_case; WARNING_RC="$warning_rc"; queue "${menu[@]}"; ask_queue "${ask[@]}"; prompt_wifi_credentials "$mode"
    }
    inactive_outcome() {
        local prefix="$1" name="$2" action="$3" expected="$4"
        assert_equal "$prefix does not exit" false "$DO_EXIT"
        assert_fixed_count "$prefix sends no success" 0 'notify=[Connected]' "$DIALOGLOG"
        assert_exact_fixed_count "$prefix follows the error path" 1 "dialog=[$tr_notice_error_body '$name']" "$DIALOGLOG"
        assert_equal "$prefix is $action" "$expected" "$(test_count_lines "$DELETE_COUNT")"
    }

    mode_cases=( "" open -- open NONE open WEP wep WPA wpa-psk WPA2 wpa-psk
        "WPA2 WPA3" transition "WPA3 WPA2" transition "WPA2/WPA3" transition WPA3 sae SAE sae OWE owe
        "WPA2 802.1X" enterprise "WPA3 802.1X" enterprise 802.1X enterprise 802.1x enterprise
        "WPA2 WPA3 802.1X" enterprise "WPA2 WPA3 OWE" transition wpa3 sae VENDOR unknown )
    for ((i = 0; i < ${#mode_cases[@]}; i += 2)); do
        assert_equal "mode [${mode_cases[$i]}]" "${mode_cases[$((i + 1))]}" "$(wifi_security_mode "${mode_cases[$i]}")"
    done
    encrypted_cases=( "WPA2" yes "WPA3" yes SAE yes OWE yes 802.1X yes "WPA2 WPA3" yes WEP no "" no -- no VENDOR no )
    for ((i = 0; i < ${#encrypted_cases[@]}; i += 2)); do
        if wifi_security_is_encrypted "${encrypted_cases[$i]}"; then result=yes; else result=no; fi
        assert_equal "encrypted [${encrypted_cases[$i]}]" "${encrypted_cases[$((i + 1))]}" "$result"
    done
    for mode in wpa-psk sae wep enterprise open owe unknown; do
        case "$mode" in wpa-psk|sae|wep|enterprise) expected=yes; label="has a secret" ;; *) expected=no; label="has no secret" ;; esac
        if wifi_mode_has_secret "$mode"; then result=yes; else result=no; fi
        assert_equal "mode $mode $label" "$expected" "$result"
    done
    for spec in "wpa-psk|psk|802-11-wireless-security.psk" "sae|sae|802-11-wireless-security.psk" \
        "wep|wep|802-11-wireless-security.wep-key0" "enterprise|enterprise|802-1x.password"; do
        IFS='|' read -r mode label property <<< "$spec"; assert_equal "$label property" "$property" "$(wifi_secret_property "$mode")"
    done
    assert_command_rejected "open has no property" wifi_secret_property open
    for spec in "abcde|5 character key|key" "abcdefghijklm|13 character key|key" "0123456789|10 digit hex key|key" \
        "0123456789abcdef0123456789|26 digit hex key|key" "abcdefghij|10 character passphrase|passphrase" "a-long-passphrase|long passphrase|passphrase"; do
        IFS='|' read -r value label expected <<< "$spec"; assert_equal "$label" "$expected" "$(wifi_wep_key_kind "$value")"
    done
    for spec in "0|wpa-psk|transition compatibility" "1|sae|transition SAE"; do
        IFS='|' read -r choice expected label <<< "$spec"; reset_case; queue "$choice"
        assert_equal "$label" "$expected" "$(wifi_transition_mode)"
    done
    reset_case; queue 2; assert_command_rejected "transition cancel is rejected" wifi_transition_mode

    profile_add_case "psk add succeeds" psk wpa-psk 'my net:5G' no wpa-psk
    assert_exact_fixed_count "psk name keeps spaces and colon" 2 'ARG:my net:5G' "$NMLOG"
    assert_exact_fixed_count "a station profile is not bound to one interface" 0 'ARG:ifname' "$NMLOG"
    assert_exact_fixed_count "visible profile has no hidden flag" 0 'ARG:802-11-wireless.hidden' "$NMLOG"
    assert_exact_fixed_count "secret is not an add argument" 0 'ARG:s3cret' "$NMLOG"
    profile_add_case "sae add succeeds" sae sae net no sae
    profile_add_case "owe add succeeds" owe owe net no owe
    assert_exact_fixed_count "owe has no psk" 0 'ARG:802-11-wireless-security.psk' "$NMLOG"
    profile_add_case "open add succeeds" "" open net no
    assert_regex_count "open has no security block" 0 'ARG:wifi-sec' "$NMLOG"
    profile_add_case "wep add succeeds" wep wep net no none
    assert_equal "wep key type" 1 "$(arg_value_count wifi-sec.wep-key-type key)"
    profile_add_case "enterprise add succeeds" enterprise enterprise net no wpa-eap peap mschapv2 user@example anonymous "$TEST_WORK/ca cert.pem"
    assert_equal "enterprise eap" 1 "$(arg_value_count 802-1x.eap peap)"
    assert_equal "enterprise identity" 1 "$(arg_value_count 802-1x.identity user@example)"
    assert_equal "enterprise anonymous identity" 1 "$(arg_value_count 802-1x.anonymous-identity anonymous)"
    assert_equal "enterprise phase 2" 1 "$(arg_value_count 802-1x.phase2-auth mschapv2)"
    assert_exact_fixed_count "enterprise CA path with space" 1 "ARG:$TEST_WORK/ca cert.pem" "$NMLOG"
    assert_exact_fixed_count "enterprise CA suppresses system CAs" 0 'ARG:802-1x.system-ca-certs' "$NMLOG"
    profile_add_case "enterprise without anonymous and CA" "" enterprise net no "" ttls pap user
    assert_exact_fixed_count "empty anonymous identity is omitted" 0 'ARG:802-1x.anonymous-identity' "$NMLOG"
    assert_equal "empty CA uses system CAs" 1 "$(arg_value_count 802-1x.system-ca-certs yes)"
    profile_add_case "hidden profile add succeeds" "" open net yes
    assert_exact_fixed_count "hidden flag is present once" 1 'ARG:802-11-wireless.hidden' "$NMLOG"
    assert_equal "hidden flag value" 1 "$(arg_value_count 802-11-wireless.hidden yes)"
    reset_case; assert_command_rejected "unknown mode is rejected by the builder" wifi_profile_add net unknown no
    assert_line_count "unknown mode creates no profile" 0 "$ADD_COUNT"

    activate_case "psk activation succeeds" wpa-psk no s3cret
    assert_equal "psk passwd-file mode" "mode=600" "$(grep '^mode=' "$SECLOG")"
    assert_equal "psk passwd-file property" "content=802-11-wireless-security.psk:s3cret" "$(grep '^content=' "$SECLOG")"
    assert_exact_fixed_count "visible psk has no wait" 0 'ARG:--wait' "$NMLOG"
    assert_exact_fixed_count "visible psk uses passwd-file" 1 'ARG:passwd-file' "$NMLOG"
    assert_equal "secret file is removed" absent "$(secret_file_state)"
    assert_exact_fixed_count "activation secret is not an argument" 0 'ARG:s3cret' "$NMLOG"
    activate_case "" wpa-psk yes s3cret
    assert_exact_fixed_count "hidden psk waits" 1 'ARG:--wait' "$NMLOG"
    assert_equal "hidden psk wait is 15" 1 "$(arg_value_count --wait 15)"
    activate_case "" wep no abcde
    assert_equal "wep passwd-file property" "content=802-11-wireless-security.wep-key0:abcde" "$(grep '^content=' "$SECLOG")"
    activate_case "" enterprise no eappass
    assert_equal "enterprise passwd-file property" "content=802-1x.password:eappass" "$(grep '^content=' "$SECLOG")"
    activate_case "open activation succeeds" open no ""
    assert_line_count "open activation has no secret" 0 "$SECLOG"
    assert_exact_fixed_count "open activation waits" 1 'ARG:--wait' "$NMLOG"
    assert_exact_fixed_count "open activation has no passwd-file" 0 'ARG:passwd-file' "$NMLOG"
    activate_case "owe activation succeeds" owe no ""
    assert_line_count "owe activation has no secret" 0 "$SECLOG"

    prompt_case open 0 --
    assert_line_count "open credentials need no prompt" 0 "$ASK_COUNT"
    assert_equal "open secret stays empty" "" "$wifi_secret_value"
    prompt_case owe 0 --; assert_line_count "owe credentials need no prompt" 0 "$ASK_COUNT"
    prompt_case wpa-psk 0 -- s3cret12
    assert_equal "psk prompt returns the secret" s3cret12 "$wifi_secret_value"; assert_line_count "psk prompt asks once" 1 "$ASK_COUNT"
    prompt_case wpa-psk 0 -- s3cret s3cret12
    assert_line_count "short psk is retried" 2 "$ASK_COUNT"; assert_equal "short psk keeps the retry answer" s3cret12 "$wifi_secret_value"
    assert_fixed_count "short psk reports the rule" 1 'message=[Password must be' "$DIALOGLOG"
    hex64=$(printf 'a%.0s' {1..64}); prompt_case wpa-psk 0 -- "$hex64"
    assert_line_count "a 64 digit hexadecimal psk is accepted" 1 "$ASK_COUNT"; assert_equal "the raw psk is kept" "$hex64" "$wifi_secret_value"
    prompt_case wpa-psk 0 -- ""; assert_nonzero_status "empty psk is rejected" "$?"
    assert_fixed_count "empty psk reports cancellation" 1 'message=[cancelled]' "$DIALOGLOG"
    prompt_case wep 0 abcde
    assert_equal "wep prompt returns the key" abcde "$wifi_secret_value"; assert_equal "wep prompt sets the key type" key "$wifi_wep_key_type"
    assert_fixed_count "wep prompt warns once" 1 'warning=[WARN WEP warning]' "$DIALOGLOG"
    prompt_case wep 1 --; assert_nonzero_status "cancelled WEP warning is rejected" "$?"
    prompt_case wep 0 -- ""; assert_nonzero_status "empty WEP key is rejected" "$?"
    prompt_case enterprise 0 0 user@example anonymous "" -- eappass
    assert_equal "enterprise PEAP method" peap "$wifi_eap_method"; assert_equal "enterprise PEAP inner method" mschapv2 "$wifi_phase2_auth"
    assert_equal "enterprise identity" user@example "$wifi_identity"; assert_equal "enterprise anonymous identity" anonymous "$wifi_anonymous_identity"
    assert_equal "enterprise system CA" "" "$wifi_ca_cert"; assert_equal "enterprise password" eappass "$wifi_secret_value"
    prompt_case enterprise 0 1 user "" "" -- eappass
    assert_equal "enterprise TTLS PAP method" ttls "$wifi_eap_method"; assert_equal "enterprise TTLS PAP inner method" pap "$wifi_phase2_auth"
    prompt_case enterprise 0 2 user "" "" -- eappass
    assert_equal "enterprise TTLS MSCHAPv2 inner method" mschapv2 "$wifi_phase2_auth"
    prompt_case enterprise 0 0 "" "" ""
    assert_nonzero_status "empty enterprise identity is rejected" "$?"
    assert_fixed_count "empty identity is reported" 1 'message=[Identity required]' "$DIALOGLOG"
    prompt_case enterprise 0 0 user "" /no/such/ca.pem
    assert_nonzero_status "missing CA is rejected" "$?"
    assert_fixed_count "missing CA is reported" 1 'message=[CA missing /no/such/ca.pem]' "$DIALOGLOG"
    printf cert > "$HOME/ca.pem"; prompt_case enterprise 0 0 user "" "~/ca.pem" -- eappass
    assert_equal "leading tilde expands" "$HOME/ca.pem" "$wifi_ca_cert"
    prompt_case enterprise 0 0 user "" "" -- ""
    assert_nonzero_status "empty enterprise password is rejected" "$?"
    prompt_case enterprise 0 3 --; assert_nonzero_status "cancelled EAP menu is rejected" "$?"
    reset_case; ask_queue newsecret; prompt_wifi_secret wpa-psk
    assert_equal "retry psk replaces the secret" newsecret "$wifi_secret_value"
    reset_case; queue 0123456789; prompt_wifi_secret wep
    assert_equal "retry WEP replaces the key" 0123456789 "$wifi_secret_value"; assert_equal "retry WEP sets the type" key "$wifi_wep_key_type"

    scan_ssids=(net); scan_active=("")
    reset_case; PROFILE_MODE=ambiguous; scan_securities=(WPA2); connect_wifi 0
    assert_line_count "an ambiguous profile is refused before credentials" 0 "$ASK_COUNT"
    assert_fixed_count "an ambiguous profile is reported before credentials" 1 "message=[$tr_wifi_profile_ambiguous]" "$DIALOGLOG"
    assert_equal "an ambiguous profile creates, activates, deletes, and modifies nothing" "0 0 0 0" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT") $(test_count_lines "$MODIFY_COUNT")"
    assert_fixed_count "an ambiguous profile opens no retry dialog" 0 'dialog=[' "$DIALOGLOG"
    assert_equal "an ambiguous profile keeps the menu open" false "$DO_EXIT"

    reset_case; PROFILE_MODE=unsupported; scan_securities=(WPA2); connect_wifi 0
    assert_line_count "an unsupported-mode profile is refused before credentials" 0 "$ASK_COUNT"
    assert_fixed_count "an unsupported-mode profile is reported as unavailable" 1 "message=[$tr_not_available]" "$DIALOGLOG"
    assert_equal "an unsupported-mode profile creates, activates, deletes, and modifies nothing" "0 0 0 0" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT") $(test_count_lines "$MODIFY_COUNT")"
    assert_equal "an unsupported-mode profile keeps the menu open" false "$DO_EXIT"

    reset_case; PROFILE_MODE=retry-unsupported; scan_securities=(WPA2); ask_queue s3cret12; up_queue 4 0; dialog_queue "R Try Again"; connect_wifi 0
    assert_equal "a retry-time unsupported mode stops after one failed attempt" "1 1 1" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT")"
    assert_fixed_count "a retry-time unsupported mode reports not available" 1 "message=[$tr_not_available]" "$DIALOGLOG"
    assert_equal "a retry-time unsupported mode keeps the menu open" false "$DO_EXIT"

    reset_case; PROFILE_MODE=retry-ambiguous; scan_securities=(WPA2); ask_queue s3cret12; up_queue 4 0; dialog_queue "R Try Again"; connect_wifi 0
    assert_line_count "a retry-time ambiguity does not prompt for credentials again" 1 "$ASK_COUNT"
    assert_equal "a retry-time ambiguity stops after one failed attempt" "1 1 1" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT")"
    assert_fixed_count "a retry-time ambiguity is reported" 1 "message=[$tr_wifi_profile_ambiguous]" "$DIALOGLOG"
    assert_fixed_count "a retry-time ambiguity sends no connection error notification" 0 'notify=[Connection Error]' "$DIALOGLOG"
    assert_equal "a retry-time ambiguity keeps the menu open" false "$DO_EXIT"

    reset_case; PROFILE_MODE=retry-query-failure; scan_securities=(WPA2); ask_queue s3cret12; connect_wifi 0
    assert_equal "a retry-time profile query failure creates, activates, and deletes nothing" "0 0 0" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT")"
    assert_fixed_count "a retry-time profile query failure is reported" 1 "message=[$tr_not_available]" "$DIALOGLOG"
    assert_equal "a retry-time profile query failure keeps the menu open" false "$DO_EXIT"

    reset_case; scan_securities=(WPA3); ask_queue s3cret; connect_wifi 0
    assert_equal "WPA3 connects" true "$DO_EXIT"; assert_line_count "WPA3 creates one profile" 1 "$ADD_COUNT"
    assert_line_count "WPA3 activates once" 1 "$UP_COUNT"; assert_equal "WPA3 uses SAE" 1 "$(arg_value_count wifi-sec.key-mgmt sae)"
    assert_regex_count "WPA3 stores the psk property" 1 '^content=802-11-wireless-security.psk:s3cret' "$SECLOG"
    assert_fixed_count "WPA3 notifies the connection" 1 'notify=[Connected]' "$DIALOGLOG"
    assert_exact_fixed_count "WPA3 keeps the secret out of argv" 0 'ARG:s3cret' "$NMLOG"
    assert_exact_fixed_count "WPA3 creates a uniquely named temporary profile" 2 'ARG:net-temp' "$NMLOG"
    assert_exact_fixed_count "WPA3 resolves the temporary profile UUID" 1 'ARG:id' "$NMLOG"
    assert_exact_fixed_count "WPA3 renames only the created UUID" 1 'ARG:connection.id' "$NMLOG"
    reset_case; scan_securities=(--); UUID_BY_ID_RC=8; dialog_queue Cancel; connect_wifi 0
    assert_line_count "a failed UUID lookup removes only the temporary ID" 1 "$DELETE_COUNT"
    assert_exact_fixed_count "a failed UUID lookup never deletes by SSID name" 0 'connection delete id net' "$CMDLOG"
    assert_exact_fixed_count "a failed UUID lookup names the temporary ID for deletion" 1 'connection delete id net-temp' "$CMDLOG"
    assert_line_count "a failed UUID lookup activates nothing" 0 "$UP_COUNT"
    reset_case; scan_securities=(--); UUID_BY_ID_RC=8; DELETE_RC=7; dialog_queue Cancel; connect_wifi 0
    assert_fixed_count "a failed cleanup is included in the connection error" 1 "dialog=[Connection Error: Failed to connect to 'net' (cleanup failed)]" "$DIALOGLOG"
    reset_case; scan_securities=(--); MODIFY_RC=1; dialog_queue Cancel; connect_wifi 0
    assert_exact_fixed_count "a failed rename deletes only the created UUID" 1 'connection delete uuid uuid-created' "$CMDLOG"
    assert_exact_fixed_count "a failed rename never deletes a saved UUID" 0 'connection delete uuid uuid-saved' "$CMDLOG"
    assert_line_count "a failed rename activates nothing" 0 "$UP_COUNT"
    reset_case; scan_securities=(--); connect_wifi 0
    assert_equal "open connects" true "$DO_EXIT"; assert_line_count "open asks for no password" 0 "$ASK_COUNT"
    assert_regex_count "open creates no security block" 0 'ARG:wifi-sec' "$NMLOG"; assert_exact_fixed_count "open activates directly" 0 'ARG:passwd-file' "$NMLOG"
    reset_case; scan_securities=(OWE); connect_wifi 0
    assert_equal "OWE connects" true "$DO_EXIT"; assert_line_count "OWE asks for no password" 0 "$ASK_COUNT"
    assert_equal "OWE uses key management" 1 "$(arg_value_count wifi-sec.key-mgmt owe)"
    reset_case; scan_securities=(--); UP_ADDS=no; dialog_queue Cancel; connect_wifi 0
    inactive_outcome "a zero-exit inactive new profile" net removed 1
    reset_case; scan_securities=(--); PROFILE_MODE=saved; UP_ADDS=no; dialog_queue Cancel; connect_wifi 0
    inactive_outcome "a zero-exit inactive saved profile" net kept 0
    reset_case; scan_securities=(--); ACTIVE_QUERY_RC=9; connect_wifi 0
    assert_fixed_count "an unknown Wi-Fi active state reports not available" 1 'message=[N/A]' "$DIALOGLOG"
    assert_equal "an unknown Wi-Fi active state keeps the created profile" "0" "$(test_count_lines "$DELETE_COUNT")"
    assert_regex_count "an unknown Wi-Fi active state sends no success" 0 'Connected' "$DIALOGLOG"
    reset_case; scan_securities=(--); PROFILE_MODE=saved; ACTIVE_QUERY_RC=9; connect_wifi 0
    assert_fixed_count "an unknown saved Wi-Fi active state reports not available" 1 'message=[N/A]' "$DIALOGLOG"
    assert_regex_count "an unknown saved Wi-Fi active state sends no success" 0 'Connected' "$DIALOGLOG"
    reset_case; scan_securities=(WEP); queue abcde; connect_wifi 0
    assert_equal "WEP connects" true "$DO_EXIT"; assert_line_count "WEP asks for no account password" 0 "$ASK_COUNT"
    assert_equal "WEP uses key management none" 1 "$(arg_value_count wifi-sec.key-mgmt none)"
    assert_regex_count "WEP sends the key through the passwd-file" 1 '^content=802-11-wireless-security.wep-key0:abcde' "$SECLOG"
    assert_exact_fixed_count "WEP key is not an argument" 0 'ARG:abcde' "$NMLOG"
    reset_case; scan_securities=("WPA2 WPA3"); queue 0; ask_queue s3cret12; connect_wifi 0
    assert_equal "transition compatibility uses wpa-psk" 1 "$(arg_value_count wifi-sec.key-mgmt wpa-psk)"
    reset_case; scan_securities=("WPA2 WPA3"); queue 1; ask_queue s3cret; connect_wifi 0
    assert_equal "transition SAE uses sae" 1 "$(arg_value_count wifi-sec.key-mgmt sae)"
    reset_case; scan_securities=("WPA2 WPA3"); queue 2; connect_wifi 0
    assert_line_count "cancelled transition creates nothing" 0 "$ADD_COUNT"; assert_equal "cancelled transition does not exit" false "$DO_EXIT"
    reset_case; scan_securities=("WPA2 802.1X"); queue 0 user@example "" ""; ask_queue eappass; connect_wifi 0
    assert_equal "enterprise connects" true "$DO_EXIT"; assert_equal "enterprise uses wpa-eap" 1 "$(arg_value_count wifi-sec.key-mgmt wpa-eap)"
    assert_exact_fixed_count "enterprise passes the identity" 1 'ARG:user@example' "$NMLOG"
    assert_equal "enterprise uses system CAs" 1 "$(arg_value_count 802-1x.system-ca-certs yes)"
    assert_regex_count "enterprise sends the password through the passwd-file" 1 '^content=802-1x.password:eappass' "$SECLOG"
    assert_exact_fixed_count "enterprise password is not an argument" 0 'ARG:eappass' "$NMLOG"
    reset_case; scan_securities=(VENDOR); connect_wifi 0
    assert_line_count "unknown security creates nothing" 0 "$ADD_COUNT"
    assert_fixed_count "unknown security is reported" 1 'errormsg=[Unsupported security VENDOR]' "$DIALOGLOG"
    reset_case; scan_securities=(WPA2); ADD_RC=2; ask_queue s3cret12; dialog_queue Cancel; connect_wifi 0
    assert_line_count "add failure creates no activation" 0 "$UP_COUNT"; assert_equal "add failure does not exit" false "$DO_EXIT"
    assert_fixed_count "add failure reports an error" 1 'notify=[Connection Error]' "$DIALOGLOG"
    reset_case; scan_securities=(WPA2); ask_queue s3cret12; up_queue 4 4; dialog_queue "R Try Again" Cancel; connect_wifi 0
    assert_equal "retry rebuilds both attempts" "2 2 2" "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT")"
    assert_fixed_count "retry ends with an error" 1 'notify=[Connection Error]' "$DIALOGLOG"; assert_equal "retry does not exit" false "$DO_EXIT"
    reset_case; scan_securities=(WPA2); ask_queue wrongpass rightpass; up_queue 4 0; dialog_queue "PW  Edit Password"; connect_wifi 0
    assert_regex_count "edited secret is used on the next attempt" 1 '^content=802-11-wireless-security.psk:rightpass' "$SECLOG"
    assert_equal "edit retry exits on success" true "$DO_EXIT"; assert_line_count "edit retry deletes the failed profile" 1 "$DELETE_COUNT"

    reset_case; queue hiddennet 0; connect_hidden
    assert_equal "hidden open connects" true "$DO_EXIT"; assert_line_count "hidden open asks for no password" 0 "$ASK_COUNT"
    assert_regex_count "hidden open has no security block" 0 'ARG:wifi-sec' "$NMLOG"
    assert_equal "hidden open sets the flag" 1 "$(arg_value_count 802-11-wireless.hidden yes)"; assert_exact_fixed_count "hidden open waits" 1 'ARG:--wait' "$NMLOG"
    reset_case; queue hiddennet 0; UP_ADDS=no; dialog_queue Cancel; connect_hidden
    inactive_outcome "a zero-exit inactive hidden profile" hiddennet removed 1
    reset_case; queue hiddennet 0; ACTIVE_QUERY_RC=9; connect_hidden
    assert_fixed_count "an unknown hidden active state reports not available" 1 'message=[N/A]' "$DIALOGLOG"
    assert_equal "an unknown hidden active state keeps the created profile" "0" "$(test_count_lines "$DELETE_COUNT")"
    assert_regex_count "an unknown hidden active state sends no success" 0 'Connected' "$DIALOGLOG"
    hidden_secret='pr obe"pw'
    reset_case; queue hiddennet 1; ask_queue "$hidden_secret"; connect_hidden
    assert_equal "hidden psk connects" true "$DO_EXIT"; assert_equal "hidden psk uses wpa-psk" 1 "$(arg_value_count wifi-sec.key-mgmt wpa-psk)"
    assert_exact_fixed_count "the secret stays out of every nmcli argument" 0 "ARG:$hidden_secret" "$NMLOG"
    assert_equal "the secret travels through a 0600 file" "mode=600" "$(grep '^mode=' "$SECLOG")"
    assert_equal "the file carries the psk property" "content=802-11-wireless-security.psk:$hidden_secret" "$(grep '^content=' "$SECLOG")"
    assert_equal "the secret file is removed afterwards" absent "$(secret_file_state)"
    assert_fixed_count "activation is bounded" 1 '--wait 15 connection up uuid' "$CMDLOG"
    assert_exact_fixed_count "activation uses passwd-file" 1 'ARG:passwd-file' "$NMLOG"
    reset_case; queue hiddennet 1; ask_queue "$hidden_secret"; up_queue 4; dialog_queue Cancel; connect_hidden
    assert_equal "failed activation creates one profile and one activation" "1 1" "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT")"
    assert_line_count "failed activation removes the profile it created" 1 "$DELETE_COUNT"
    assert_equal "failed activation does not exit" false "$DO_EXIT"
    reset_case; queue hiddennet 2; ask_queue s3cret; connect_hidden
    assert_equal "hidden SAE uses sae" 1 "$(arg_value_count wifi-sec.key-mgmt sae)"
    reset_case; queue hiddennet 3 abcde; connect_hidden
    assert_equal "hidden WEP uses key management none" 1 "$(arg_value_count wifi-sec.key-mgmt none)"
    assert_regex_count "hidden WEP sends the key through the passwd-file" 1 '^content=802-11-wireless-security.wep-key0:abcde' "$SECLOG"
    reset_case; queue hiddennet 4 0 user anon ""; ask_queue eappass; connect_hidden
    assert_equal "hidden enterprise uses wpa-eap" 1 "$(arg_value_count wifi-sec.key-mgmt wpa-eap)"
    assert_exact_fixed_count "hidden enterprise keeps the hidden flag" 1 'ARG:802-11-wireless.hidden' "$NMLOG"
    assert_regex_count "hidden enterprise sends the password through the passwd-file" 1 '^content=802-1x.password:eappass' "$SECLOG"
    reset_case; PROFILE_MODE=saved; queue hiddennet; connect_hidden
    assert_fixed_count "saved hidden profile opens the menu" 1 'menu=hiddennet uuid-saved' "$DIALOGLOG"
    assert_line_count "saved hidden profile creates nothing" 0 "$ADD_COUNT"
    reset_case; PROFILE_MODE=ambiguous; queue hiddennet; connect_hidden
    assert_fixed_count "an ambiguous hidden profile is refused" 1 "message=[$tr_wifi_profile_ambiguous]" "$DIALOGLOG"
    assert_fixed_count "an ambiguous hidden profile opens no profile menu" 0 'menu=' "$DIALOGLOG"
    assert_equal "an ambiguous hidden profile creates, activates, deletes, and modifies nothing" "0 0 0 0" \
        "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT") $(test_count_lines "$MODIFY_COUNT")"
    assert_equal "an ambiguous hidden profile keeps the menu open" false "$DO_EXIT"
    reset_case; PROFILE_MODE=unsupported; queue hiddennet; connect_hidden
    assert_fixed_count "an unsupported hidden profile is refused as unavailable" 1 "message=[$tr_not_available]" "$DIALOGLOG"
    assert_fixed_count "an unsupported hidden profile opens no profile menu" 0 'menu=' "$DIALOGLOG"
    assert_line_count "an unsupported hidden profile creates nothing" 0 "$ADD_COUNT"
    reset_case; PROFILE_MODE=unsupported; scan_ssids=(net); handle_wifi_network_action connect 0
    assert_fixed_count "an unsupported scan action is reported as unavailable" 1 "message=[$tr_not_available]" "$DIALOGLOG"
    reset_case; queue ""; connect_hidden; assert_line_count "cancelled hidden name creates nothing" 0 "$ADD_COUNT"
    ssid33=$(printf 'A%.0s' {1..33}); reset_case; queue "$ssid33" ""; connect_hidden
    assert_line_count "an over-long hidden name creates nothing" 0 "$ADD_COUNT"
    assert_fixed_count "an over-long hidden name reports the rule" 1 "$tr_hotspot_ssid_length" "$DIALOGLOG"
    assert_line_count "an over-long hidden name asks twice" 2 "$MENU_COUNT"
    reset_case; queue hiddennet 1; ask_queue s3cret ""; connect_hidden
    assert_equal "a short hidden psk creates and activates nothing" "0 0" "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT")"
    assert_line_count "a short hidden psk asks twice" 2 "$ASK_COUNT"
    assert_fixed_count "a short hidden psk reports the rule" 1 "$tr_hotspot_password_length" "$DIALOGLOG"
    reset_case; queue hiddennet 5; connect_hidden; assert_line_count "cancelled hidden security creates nothing" 0 "$ADD_COUNT"
    reset_case; queue hiddennet 1; ask_queue s3cret12; ADD_RC=2; connect_hidden
    assert_line_count "hidden add failure activates nothing" 0 "$UP_COUNT"; assert_regex_count "hidden add failure reports the command output" 1 'errormsg=' "$DIALOGLOG"
    reset_case; queue hiddennet 1; ask_queue s3cret12; up_queue 4 4; dialog_queue "R Try Again" Cancel; connect_hidden
    assert_equal "hidden retry rebuilds both attempts" "2 2 2" "$(test_count_lines "$ADD_COUNT") $(test_count_lines "$UP_COUNT") $(test_count_lines "$DELETE_COUNT")"
    assert_fixed_count "hidden retry ends with an error" 1 'notify=[Connection Error]' "$DIALOGLOG"
    reset_case; queue hiddennet 1; ask_queue wrongpass rightpass; up_queue 4 0; dialog_queue "PW  Edit Password"; connect_hidden
    assert_regex_count "hidden edit uses the new secret" 1 '^content=802-11-wireless-security.psk:rightpass' "$SECLOG"
    assert_equal "hidden edit exits on success" true "$DO_EXIT"
    assert_regex_count "no eval in wifi.sh" 0 'eval ' "$REPO_DIR/modules/wifi.sh"
}

test_case_saved_secret_retry() {
    test_load_functions "$REPO_DIR/modules/core.sh" \
        nmcli_write_secret_file nmcli_activate_secret_file nmcli_clear_stored_secret \
        nmcli_read_stored_secret nmcli_secret_permission redact_secrets || return 1
    LANGUAGE= LC_ALL=C LANG=C test_load_ui_fixture
    fixture_values icon_password=PW icon_refresh=R tr_edit_password_message='Edit Password' \
        tr_connecting_to='Connecting to' tr_please_wait=', please wait' tr_try_again='Try Again' \
        tr_notice_connected_summary=Connected tr_notice_connected_body='Connected to' \
        tr_notice_error_summary='Connection Error' tr_notice_error_body='Failed to connect to'
    fixture_values NMLOG="$TEST_WORK/nmcli.log" CMDLOG="$TEST_WORK/nmcli.cmd" SECLOG="$TEST_WORK/secret.log" \
        DIALOGLOG="$TEST_WORK/dialog.log" ACTIVE_FILE="$TEST_WORK/active" ADD_COUNT="$TEST_WORK/add.count" \
        UP_COUNT="$TEST_WORK/up.count" DELETE_COUNT="$TEST_WORK/delete.count" MODIFY_COUNT="$TEST_WORK/modify.count" \
        ASK_QUEUE="$TEST_WORK/ask.queue" ASK_COUNT="$TEST_WORK/ask.count" DIALOG_QUEUE="$TEST_WORK/dialog.queue" \
        DIALOG_COUNT="$TEST_WORK/dialog.count" UP_QUEUE="$TEST_WORK/up.queue" SECRET_VALUE="$TEST_WORK/secret-value"
    export TEMP_DIR="$TEST_WORK/tempdir"
    mkdir -p "$TEMP_DIR"
    test_install_stub wifi-security/nmcli nmcli
    next_answer() { local n; n=$(test_count_lines "$2"); printf 'x\n' >> "$2"; sed -n "$((n + 1))p" "$1"; }
    ask_password() { next_answer "$ASK_QUEUE" "$ASK_COUNT"; }
    show_warning_dialog() { return 0; }
    show_error_dialog() {
        printf 'dialog=[%s]\ndialog_flag=[%s]\n' "$1" "$2" >> "$DIALOGLOG"
        next_answer "$DIALOG_QUEUE" "$DIALOG_COUNT"
    }
    show_message() { printf 'message=[%s]\n' "$*" >> "$DIALOGLOG"; }
    send_notification() { printf 'notify=[%s] [%s]\n' "$1" "$2" >> "$DIALOGLOG"; }
    test_noop_spinner

    test_reset_files "$NMLOG" "$CMDLOG" "$SECLOG" "$DIALOGLOG" "$ACTIVE_FILE" "$ADD_COUNT" \
        "$UP_COUNT" "$DELETE_COUNT" "$MODIFY_COUNT" "$ASK_QUEUE" "$ASK_COUNT" "$DIALOG_QUEUE" \
        "$DIALOG_COUNT" "$UP_QUEUE" "$SECRET_VALUE"
    printf 'oldpass\n' > "$SECRET_VALUE"
    test_queue_append "$ASK_QUEUE" newpass123
    test_queue_append "$DIALOG_QUEUE" 'PW  Edit Password'
    test_queue_append "$UP_QUEUE" 4 0 0
    export ADD_RC=0 UUID_BY_ID_RC=0 MODIFY_RC=0 DELETE_RC=0 UP_ADDS=yes
    DO_EXIT=false
    connect_connection_profile uuid-saved "Saved Net"

    assert_equal "saved-secret retry exits on observed active state" true "$DO_EXIT"
    assert_line_count "saved-secret retry creates no replacement profile" 0 "$ADD_COUNT"
    assert_line_count "saved-secret retry never deletes the saved UUID" 0 "$DELETE_COUNT"
    assert_equal "saved-secret retry leaves the saved UUID active" uuid-saved "$(cat "$ACTIVE_FILE")"
    assert_line_count "saved-secret retry uses one failed and two successful activations" 3 "$UP_COUNT"
    assert_fixed_count "saved-secret retry activates only the saved UUID" 3 'connection up uuid uuid-saved' "$CMDLOG"
    assert_fixed_count "saved-secret retry never issues a delete command" 0 'connection delete' "$CMDLOG"
    assert_fixed_count "saved-secret retry clears flags only on the saved UUID" 2 \
        'connection modify uuid uuid-saved 802-11-wireless-security.psk-flags' "$CMDLOG"
    assert_fixed_count "saved-secret retry offers the stored-secret edit row" 1 \
        'dialog_flag=[PW  Edit Password]' "$DIALOGLOG"
    assert_regex_count "saved-secret retry writes the new secret through passwd-file" 1 \
        '^content=802-11-wireless-security.psk:newpass123$' "$SECLOG"
    assert_fixed_count "saved-secret retry keeps the new secret out of argv" 0 'ARG:newpass123' "$NMLOG"
    assert_equal "saved-secret retry reads back the edited secret" newpass123 "$(cat "$SECRET_VALUE")"
    assert_fixed_count "saved-secret retry notifies active-state success" 1 \
        "notify=[Connected] [Connected to 'Saved Net']" "$DIALOGLOG"
    assert_fixed_count "saved-secret retry sends no connection error" 0 'notify=[Connection Error]' "$DIALOGLOG"
}

test_case_secret_kind() {
    local NMCLI_LOG="$TEST_WORK/nmcli.log"
    local KEY_MGMT WEP_KEY_TYPE WEP_FLAGS FAIL_PROPERTY
    local spec label wep_type expected_status expected_kind output status
    test_reset_files "$NMCLI_LOG"
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"
        case "$*" in
            "-e no -g 802-11-wireless-security.key-mgmt connection show uuid-w")
                [ "$FAIL_PROPERTY" != key-mgmt ] || return 7
                printf '%s\n' "$KEY_MGMT" ;;
            "-e no -g 802-11-wireless-security.wep-key-type connection show uuid-w")
                [ "$FAIL_PROPERTY" != wep-key-type ] || return 7
                printf '%s\n' "$WEP_KEY_TYPE" ;;
            "-e no -g 802-11-wireless-security.wep-key-flags connection show uuid-w")
                printf '%s\n' "$WEP_FLAGS" ;;
        esac
        return 0
    }
    reset_secret_kind() {
        test_reset_files "$NMCLI_LOG"
        KEY_MGMT=none WEP_KEY_TYPE=0 WEP_FLAGS=0 FAIL_PROPERTY=""
    }

    for spec in "0|open-zero|1|" "1|numeric-nonzero|0|wifi-wep" "2|second-nonzero|0|wifi-wep" \
        "key|text-key|0|wifi-wep" "passphrase|text-passphrase|0|wifi-wep" \
        "unknown|unknown-key-type|1|" "bogus|bogus-key-type|1|"; do
        IFS='|' read -r wep_type label expected_status expected_kind <<< "$spec"
        reset_secret_kind; WEP_KEY_TYPE="$wep_type"
        output=$(connection_secret_kind uuid-w 802-11-wireless)
        status=$?
        assert_status "$label has the expected secret-kind status" "$expected_status" "$status"
        assert_equal "$label has the expected secret kind" "$expected_kind" "$output"
        case "$wep_type" in
            0|unknown|bogus) assert_fixed_count "$label skips WEP flag reads" 0 \
                '802-11-wireless-security.wep-key-flags' "$NMCLI_LOG" ;;
            *) assert_fixed_count "$label reads the WEP flags once" 1 \
                '802-11-wireless-security.wep-key-flags' "$NMCLI_LOG" ;;
        esac
    done
    for spec in "|empty|1" "0|zero|1" "unknown|unknown|1" "key|key|0" "passphrase|passphrase|0" \
        "1|one|0" "2|two|0" "bogus|bogus|2"; do
        IFS='|' read -r wep_type label expected_status <<< "$spec"
        reset_secret_kind; WEP_KEY_TYPE="$wep_type"
        wifi_profile_has_wep_key uuid-w
        assert_status "wifi_profile_has_wep_key: $label" "$expected_status" "$?"
    done
    reset_secret_kind; FAIL_PROPERTY=wep-key-type
    wifi_profile_has_wep_key uuid-w
    assert_status "wifi_profile_has_wep_key: query failure returns unknown" "2" "$?"
    reset_secret_kind; FAIL_PROPERTY=wep-key-type
    output=$(connection_secret_kind uuid-w 802-11-wireless)
    status=$?
    assert_status "a failed WEP key-type query has no editable secret" "1" "$status"
    assert_equal "a failed WEP key-type query prints no secret kind" "" "$output"
}

test_case_wifi_qr_guards() {
    local NMCLI_LOG="$TEST_WORK/nmcli.log" QR_LOG="$TEST_WORK/qr.log"
    local QR_CAPTURE="$TEST_WORK/qr-payload" SECRET_READ_LOG="$TEST_WORK/secret-reads" MESSAGE_LOG="$TEST_WORK/messages"
    local SSID KEY_MGMT WEP_KEY_TYPE FAIL_PROPERTY property status expected expected_reads wep_type
    test_reset_files "$NMCLI_LOG" "$QR_LOG" "$QR_CAPTURE" "$SECRET_READ_LOG" "$MESSAGE_LOG"
    test_load_functions "$REPO_DIR/modules/core.sh" wifi_qr_security_type || return 1
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"
        case "$*" in
            "-e no -g 802-11-wireless.ssid connection show uuid-w")
                [ "$FAIL_PROPERTY" != ssid ] || return 7
                printf '%s\n' "$SSID" ;;
            "-e no -g 802-11-wireless-security.key-mgmt connection show uuid-w")
                [ "$FAIL_PROPERTY" != key-mgmt ] || return 7
                printf '%s\n' "$KEY_MGMT" ;;
            "-e no -g 802-11-wireless.hidden connection show uuid-w")
                [ "$FAIL_PROPERTY" != hidden ] || return 7
                printf 'no\n' ;;
            "-e no -g 802-11-wireless-security.wep-key-type connection show uuid-w")
                [ "$FAIL_PROPERTY" != wep-key-type ] || return 7
                printf '%s\n' "$WEP_KEY_TYPE" ;;
            "-e no -g connection.permissions connection show uuid-w")
                printf 'user:%s:\n' "$(id -un)" ;;
        esac
        return 0
    }
    nmcli_read_stored_secret() {
        printf '%s|%s\n' "$1" "$2" >> "$SECRET_READ_LOG"
        printf 'wep-fixture\n'
    }
    nmcli_secret_permission() { printf 'user:%s:\n' "$(id -un)"; }
    show_secret_unavailable() { printf 'unavailable|%s\n' "$*" >> "$MESSAGE_LOG"; }
    show_secret_message() { printf 'secret-message|%s\n' "$*" >> "$MESSAGE_LOG"; }
    show_message() { printf 'message|%s\n' "$*" >> "$MESSAGE_LOG"; }
    qrencode() { cat > "$QR_CAPTURE"; }
    show_qrcode() {
        local wep_key="${5:-}"
        if [ -n "$wep_key" ]; then
            printf '%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$wep_key" >> "$QR_LOG"
        else
            printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$QR_LOG"
        fi
        printf '%s' "$1" | qrencode
    }
    reset_qr_guard() {
        test_reset_files "$NMCLI_LOG" "$QR_LOG" "$QR_CAPTURE" "$SECRET_READ_LOG" "$MESSAGE_LOG"
        SSID="Cafe WiFi" KEY_MGMT=none WEP_KEY_TYPE=0 FAIL_PROPERTY=""
    }

    for property in ssid key-mgmt hidden wep-key-type; do
        reset_qr_guard; KEY_MGMT=none WEP_KEY_TYPE=1 FAIL_PROPERTY="$property"
        show_wifi_profile_qrcode uuid-w "Cafe WiFi" >/dev/null 2>&1
        status=$?
        assert_status "a failed Wi-Fi QR $property query is refused" "1" "$status"
        assert_fixed_count "a failed Wi-Fi QR $property query is attempted" 1 "$property" "$NMCLI_LOG"
        assert_empty_file "a failed Wi-Fi QR $property query never calls show_qrcode" "$QR_LOG"
        assert_empty_file "a failed Wi-Fi QR $property query never calls qrencode" "$QR_CAPTURE"
    done
    reset_qr_guard; SSID=""
    show_wifi_profile_qrcode uuid-w "Cafe WiFi" >/dev/null 2>&1
    status=$?
    assert_status "an empty Wi-Fi QR SSID is refused" "1" "$status"
    assert_empty_file "an empty Wi-Fi QR SSID never calls show_qrcode" "$QR_LOG"
    assert_empty_file "an empty Wi-Fi QR SSID never calls qrencode" "$QR_CAPTURE"

    reset_qr_guard; KEY_MGMT=wpa-eap
    show_wifi_profile_qrcode uuid-w "Cafe WiFi" >/dev/null 2>&1
    status=$?
    assert_status "an enterprise Wi-Fi QR reaches the classifier" "0" "$status"
    assert_empty_file "an enterprise Wi-Fi QR reads no PSK" "$SECRET_READ_LOG"
    assert_equal "an enterprise Wi-Fi QR passes no password" "Cafe WiFi|wpa-eap||no" "$(cat "$QR_LOG")"

    for wep_type in 0 1 2 key passphrase; do
        reset_qr_guard; WEP_KEY_TYPE="$wep_type"
        show_wifi_profile_qrcode uuid-w "Cafe WiFi" >/dev/null 2>&1
        status=$?
        assert_status "Wi-Fi QR WEP key type $wep_type succeeds" "0" "$status"
        if [ "$wep_type" = 0 ]; then
            expected="Cafe WiFi|none||no" expected_reads=0
            assert_command_output "Wi-Fi QR key type zero maps to nopass" nopass wifi_qr_security_type none ""
        else
            expected="Cafe WiFi|none||no|wep-fixture" expected_reads=1
            assert_command_output "Wi-Fi QR key type $wep_type maps to WEP" WEP wifi_qr_security_type none wep-fixture
        fi
        assert_equal "Wi-Fi QR key type $wep_type passes the classified fields" "$expected" "$(cat "$QR_LOG")"
        assert_line_count "Wi-Fi QR key type $wep_type uses the expected secret reads" "$expected_reads" "$SECRET_READ_LOG"
        assert_equal "Wi-Fi QR key type $wep_type reaches qrencode only after classification" "Cafe WiFi" "$(cat "$QR_CAPTURE")"
    done
}

test_domain_run "$@"
