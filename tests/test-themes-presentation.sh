#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare message-boundary prefill contrast

test_case_message_boundary() {
    local malicious message status
    test_install_stub themes-presentation/nmcli nmcli
    test_install_noop_stubs rofi
    unset ROFI_NETWORK_MANAGER_THEME ROFI_THEME_OPACITY HYPRLAND_INSTANCE_SIGNATURE
    export ROFI_THEME_NAME="ltmnight"
    source <(test_source_core)
    export ROFI_LOG="$TEST_WORK/rofi.log" ROFI_STDIN="$TEST_WORK/rofi.stdin"
    test_reset_files "$ROFI_LOG" "$ROFI_STDIN"
    ROFI_NETWORK_MANAGER_THEME="/themes/hyprltm-net.rasi"
    rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME"); rofi_radius_args=()
    icon_check="CHK"; icon_close="X"; icon_error="ERR"; icon_warning="WARN"; icon_info="INFO"
    icon_refresh="REFRESH"; icon_password="PASS"; icon_timeout="TIME"; icon_cancelled="CANCEL"
    icon_incorrect_password="WRONGPASS"; icon_network_not_found="NONET"
    tr_connection_failed="Connection failed"; tr_try_again="Try Again"; tr_edit_password_message="Edit Password"
    tr_error="Error"; tr_success="Success"; tr_clean_incorrect_pwd="Incorrect password or missing credentials."
    tr_clean_network_not_found="Network not found."; tr_ok="Valider"; tr_cancel="Annuler"
    tr_proceed="Continuer"; tr_back="Retour"; tr_info="Info"
    rofi() {
        { printf 'CALL\n'; local argument; for argument in "$@"; do printf '[%s]\n' "$argument"; done; } >> "$ROFI_LOG"
        cat >> "$ROFI_STDIN"
    }
    logged_rofi_argv() { sed -n 's/^\[\(.*\)\]$/\1/p' "$ROFI_LOG" | paste -sd'|'; }

    assert_equal "pango escapes markup characters" '&lt;b&gt;x&lt;/b&gt; &amp; y' "$(escape_pango_text '<b>x</b> & y')"
    printf '* { background: #112233; }\n' > "$TEST_WORK/hyprltm-net-dynamic.rasi"
    assert_command_output "a leading-zero opacity is a decimal value" "rgba(17,34,51,0.08)" \
        generated_theme_background "$TEST_WORK/hyprltm-net-dynamic.rasi" 08
    : > "$ROFI_LOG"
    printf 'row\n' | display_menu 1 '<b>Home</b> & Net' >/dev/null
    assert_literal_line_substring "profile prompt markup stays literal" '[<b>Home</b> & Net]' "$ROFI_LOG"
    assert_fixed_count "the prompt disables markup after the caller snippets" 1 'prompt { markup: false; }' "$ROFI_LOG"
    : > "$ROFI_LOG"
    printf 'row\n' | display_menu 4 '<b>Home</b> & Net' >/dev/null
    assert_literal_line_substring "a form 4 prompt is escaped when it becomes -mesg" '[&lt;b&gt;Home&lt;/b&gt; &amp; Net]' "$ROFI_LOG"
    assert_equal "a required secret uses the configured glyph" "WRONGPASS Incorrect password or missing credentials." \
        "$(clean_error_message 'Error: Secrets were required, but not provided.')"
    assert_equal "a missing network uses the configured glyph" "NONET Network not found." \
        "$(clean_error_message 'Error: No network with SSID Home could not be found')"

    malicious='evil"; } window { width: 100%; } #'
    show_loading_notification "$malicious"; test_track_pid "$LOADING_ROFI_PID"; sleep 0.2
    test_wait_tracked "$LOADING_ROFI_PID" || true
    assert_fixed_count "loading text goes through -mesg" 1 'evil"; } window { width: 100%; } #' "$ROFI_LOG"
    assert_equal "loading theme strings stay static" "0" "$(grep 'theme-str' "$ROFI_LOG" | grep -cF 'evil')"
    assert_equal "loading theme overrides stay flat" "0" \
        "$(awk '/^\[-theme-str\]$/{getline; if (gsub(/\{/, "{") > 1) nested++} END{print nested+0}' "$ROFI_LOG")"
    test_reset_files "$ROFI_LOG"
    show_loading_notification "Scanning <wifi> & co"; test_track_pid "$LOADING_ROFI_PID"; sleep 0.2
    test_wait_tracked "$LOADING_ROFI_PID" || true
    assert_fixed_count "loading text is escaped for pango" 1 'Scanning &lt;wifi&gt; &amp; co' "$ROFI_LOG"

    rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME" -theme-str "window { background-color: rgba(12,34,56,0.94); }")
    rofi_radius_args=(-theme-str "window { border-radius: 14px; }")
    test_reset_files "$ROFI_LOG"
    show_loading_notification "Wait"; test_track_pid "$LOADING_ROFI_PID"; sleep 0.2
    test_wait_tracked "$LOADING_ROFI_PID" || true
    assert_equal "loading argv orders shared theme, surface snippets, then radius" \
        "-dmenu|-p||-theme|/themes/hyprltm-net.rasi|-theme-str|window { background-color: rgba(12,34,56,0.94); }|-mesg|Wait|-theme-str|mainbox { children: [message]; }|-theme-str|message { margin: 0px; padding: 8px 15px; border: 0px; background-color: transparent; }|-theme-str|textbox { background-color: transparent; text-color: @foreground; horizontal-align: 0.5; }|-theme-str|window { border-radius: 14px; }" \
        "$(logged_rofi_argv)"
    test_reset_files "$ROFI_LOG"
    show_success_dialog "Done" "Saved"
    assert_equal "direct notice argv orders shared theme, surface snippets, then radius" \
        "-dmenu|-i|-name|success_dialog|-theme|/themes/hyprltm-net.rasi|-theme-str|window { background-color: rgba(12,34,56,0.94); }|-mesg|Done: Saved|-theme-str|listview { lines: 1; }|-theme-str|mainbox { children: [message, listview]; }|-theme-str|inputbar { enabled: false; }|-theme-str|message { border-color: @success-message; }|-theme-str|textbox { text-color: @success-message; }|-theme-str|window { border-radius: 14px; }" \
        "$(logged_rofi_argv)"
    rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME"); rofi_radius_args=()

    test_reset_files "$ROFI_LOG"
    message=$'Hotspot: SSID: Home\nPassword: pa"ss\\word'
    show_success_dialog "Hotspot" "$message"
    assert_equal "success dialog uses the normal theme" "/themes/hyprltm-net.rasi" \
        "$(sed -n '/^\[-theme\]$/{n;s/^\[\(.*\)\]$/\1/p;q}' "$ROFI_LOG")"
    assert_equal "success dialog writes no theme file" "0" "$(find "$TEMP_DIR" -name '*.rasi' | wc -l | tr -d ' ')"
    assert_fixed_count "success message goes through -mesg" 1 'Password: pa"ss\word' "$ROFI_LOG"
    assert_equal "success theme strings stay static" "0" "$(grep 'theme-str' "$ROFI_LOG" | grep -cF 'Password: pa')"

    test_reset_files "$ROFI_LOG"
    show_error_dialog "Error: Activation failed for <wifi> & co" ""
    assert_fixed_count "error text is escaped" 1 '&lt;wifi&gt; &amp; co' "$ROFI_LOG"
    test_reset_files "$ROFI_LOG"
    show_warning_dialog "Warning" "Disconnect <wifi> & co?"
    assert_fixed_count "warning text is escaped" 1 'Disconnect &lt;wifi&gt; &amp; co?' "$ROFI_LOG"
    test_reset_files "$ROFI_LOG"
    echo "" | display_info_message "Network <b>Home</b> connected" "Info"
    assert_fixed_count "menu message is escaped" 1 'Network &lt;b&gt;Home&lt;/b&gt; connected' "$ROFI_LOG"
    test_reset_files "$ROFI_LOG"
    printf 'one\n' | display_menu 1 "Msg" --mesg 'Home\cNet' > /dev/null
    assert_fixed_count "a backslash in an SSID stays literal in -mesg" 1 'Home\cNet' "$ROFI_LOG"

    test_reset_files "$ROFI_STDIN"
    show_success_dialog "Done" "Saved" > /dev/null
    assert_equal "the success row reads the ok key" "CHK Valider" "$(cat "$ROFI_STDIN")"
    test_reset_files "$ROFI_STDIN"
    show_warning_dialog "Warning" "Continue?" > /dev/null; status=$?
    assert_equal "the warning rows read the cancel and proceed keys" "X Annuler|CHK Continuer" "$(paste -sd '|' "$ROFI_STDIN")"
    assert_status "a warning without a selection returns failure" "1" "$status"
    test_reset_files "$ROFI_STDIN"
    show_error_dialog "Error" "" > /dev/null
    assert_equal "the error rows read the try again and cancel keys" "REFRESH Try Again|X Annuler" "$(paste -sd '|' "$ROFI_STDIN")"
    test_reset_files "$ROFI_STDIN"
    printf '\n' | display_info_message "Network connected" "Info" > /dev/null
    assert_equal "the info row reads the back key" "X Retour" "$(cat "$ROFI_STDIN")"
    test_reset_files "$ROFI_LOG"
    printf '\n' | display_info_message "Network connected" > /dev/null
    assert_regex_count "the info prompt defaults to the info key" 1 '^\[Info\]$' "$ROFI_LOG"
    test_reset_files "$ROFI_LOG" "$ROFI_STDIN"
    show_message "Prose <b>line</b> & more" "Info"
    assert_fixed_count "show_message puts the body in -mesg" 1 'Prose &lt;b&gt;line&lt;/b&gt; &amp; more' "$ROFI_LOG"
    assert_equal "show_message sends one OK row" "CHK Valider" "$(cat "$ROFI_STDIN")"
    assert_fixed_count "show_message uses the info dialog name" 1 'info_dialog' "$ROFI_LOG"
}

test_case_prefill() {
    local script="" call_file="$TEST_WORK/call-count" argument_log_file="$TEST_WORK/arguments.log"
    local rows_log_file="$TEST_WORK/rows.log" result edit_call status
    test_load_ui_fixture
    test_load_function "$REPO_DIR/modules/core.sh" ask_password
    tr_ask_password_prompt="Enter password:"; tr_password_actions="Password actions"
    tr_show_password_message="Show password"; tr_hide_password_message="Hide password"
    tr_edit_password_message="Edit Password"; tr_edit_password_prompt="Edit password:"
    tr_confirm_password_message="Confirm Password"; tr_back="Back"
    icon_eye="EYE"; icon_eye_closed="EYEC"; icon_pen="PEN"; icon_unlock="OPEN"; icon_close="CLOSE"
    reset_password_stub() { printf '0' > "$call_file"; test_reset_files "$argument_log_file" "$rows_log_file"; }
    display_menu() {
        local call_number argument rows
        call_number=$(cat "$call_file"); call_number=$((call_number + 1)); printf '%s' "$call_number" > "$call_file"
        { printf 'call%s:%s\n' "$call_number" "$#"; for argument in "$@"; do printf '  [%s]\n' "$argument"; done; } >> "$argument_log_file"
        rows=$(cat); { printf 'call%s\n' "$call_number"; printf '%s\n' "$rows"; } >> "$rows_log_file"
        printf '%s\n' "$script" | sed -n "${call_number}p"
    }
    rows_for_call() {
        awk -v wanted="call$1" '$0 == wanted {printing = 1; next} /^call[0-9]+$/ {printing = 0} printing {print}' \
            "$rows_log_file" | paste -sd'|'
    }
    script=$'old secret\nEdit Password\nedited secret\nConfirm Password'; reset_password_stub
    result=$(ask_password)
    assert_equal "edited password returned verbatim" "edited secret" "$result"
    assert_lacks_whole_text "no -filter in any call" "filter" "$argument_log_file"
    assert_lacks_whole_text "old password not in any argument" "[$'old secret']" "$argument_log_file"
    edit_call=$(sed -n '/^call3:/p' "$argument_log_file")
    assert_equal "edit call takes three arguments" "call3:3" "$edit_call"
    assert_equal "password actions start with confirm, edit, show, and back" \
        "OPEN Confirm Password|PEN Edit Password|EYE Show password: ••••••••••|CLOSE Back" "$(rows_for_call 2)"
    script=$'initial\nConfirm Password'; reset_password_stub; result=$(ask_password)
    assert_equal "the first action confirms the entered password" "initial" "$result"
    assert_equal "confirmation needs only the entry and action menus" "2" "$(cat "$call_file")"
    script=$'initial\nEdit Password\npa ss"word\nConfirm Password'; reset_password_stub; result=$(ask_password)
    assert_equal "space and quote survive the edit" 'pa ss"word' "$result"
    script=$'initial\nCLOSE Back'; reset_password_stub; ask_password > /dev/null; status=$?
    assert_status "cancel returns failure" "1" "$status"
}

test_case_contrast() {
    local script="$REPO_DIR/scripts/contrast-ratio.sh"
    assert_command_output "LTMNight selected fill on the page" "1.56" bash "$script" "#44475a" "#282a36"
    assert_command_output "LTMNight selected text on the fill" "8.59" bash "$script" "#f8f8f2" "#44475a"
    assert_command_output "LTMAmber selected fill on the page" "1.19" bash "$script" "#2e231a" "#191410"
    assert_command_output "LTMAmber selected text on the fill" "12.56" bash "$script" "#f3e7d7" "#2e231a"
    assert_command_output "LTMIce selected fill on the page" "1.28" bash "$script" "#1f2c3a" "#0f1620"
    assert_command_output "LTMIce selected text on the fill" "12.06" bash "$script" "#e3eef7" "#1f2c3a"
    assert_command_output "LTMJade selected fill on the page" "1.28" bash "$script" "#1f2e27" "#0f1713"
    assert_command_output "LTMJade selected text on the fill" "11.99" bash "$script" "#e2efe6" "#1f2e27"
    assert_command_output "LTMPaper selected fill on the page" "1.38" bash "$script" "#d8cfc0" "#f6f2ea"
    assert_command_output "LTMPaper selected text on the fill" "9.47" bash "$script" "#2a2733" "#d8cfc0"
    assert_command_status "a malformed color is rejected" "2" bash "$script" "red" "#282a36"
}

test_domain_run "$@"
