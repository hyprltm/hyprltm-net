#!/usr/bin/env bash
# Literal dollar signs and indirect stubs are intentional.
# shellcheck disable=SC2016,SC2329

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare config-parser data-translations key-parity locale-precedence docs-consistency

dump_translations() (
    unset LC_ALL LC_MESSAGES LANGUAGE
    export LANG=C
    source "$REPO_DIR/modules/i18n.sh"
    [ -z "${1:-}" ] || load_translation_file "$1"
    for name in ${!tr_@}; do
        value="${!name}"
        printf '%s=%s\n' "$name" "${value//$'\n'/\\n}"
    done
)

load_translation_error() {
    env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG=C \
        bash -c 'source "$1/modules/i18n.sh"; load_translation_file "$2"' _ "$REPO_DIR" "$1" 2> "$2"
}

test_case_config_parser() {
    local repo="$REPO_DIR" work="$TEST_WORK" core="$REPO_DIR/modules/core.sh" lib="$REPO_DIR/modules/lib.sh"
    local pwned literal_conf literal reject_conf reject reject_errors bom_conf bom bom_errors
    local mid_bom_conf mid_bom mid_bom_expected internal_conf internal internal_errors duplicate_conf duplicate
    local example example_values old_example changed_icon_keys old_icon_keys new_icon_keys kept_icon_keys
    local old_values new_values corrected old_search retired_warnings
    local int_home int_config integration integration_config integration_icon core_defaults example_defaults
    local default_keys allowed_keys allowed_theme_keys

    read_values() {
        local file="$1"
        shift
        bash -c '
            set -u
            unset ROFI_THEME_NAME ROFI_NETWORK_MANAGER_THEME ROFI_THEME_OPACITY
            source "$1"
            load_config_file "$2" 2>"$3"
            shift 3
            for name in "$@"; do
                if [ -n "${!name+x}" ]; then printf "%s=%s\n" "$name" "${!name}"; else printf "%s=UNSET\n" "$name"; fi
            done
        ' _ "$lib" "$file" "$work/errors" "$@"
    }
    value_of() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
    has_line() { case "$1" in *"$2"*) printf 'yes' ;; *) printf 'no' ;; esac; }
    config_load_error() { bash -c 'source "$1"; load_config_file "$2"' _ "$lib" "$1" 2> "$2"; }
    run_config_child() {
        test_run_tracked env -u LC_ALL -u LC_MESSAGES -u LANGUAGE -u ROFI_NETWORK_MANAGER_THEME \
            -u ROFI_THEME_NAME -u icon_close -u icon_refresh HOME="$int_home" XDG_CONFIG_HOME="$int_config" \
            _script_dir="$repo" TMPDIR="$work/tmp" PATH="$TEST_WORK/bin:$PATH" LANG=C "$@"
    }

    pwned="$work/pwned"
    literal_conf="$work/literal.conf"
    cat > "$literal_conf" <<'CONF'
# a comment, then a blank line

icon_close=#
ROFI_THEME_NAME=custom
icon_timeout=plain
icon_refresh=$HOME
icon_trash=${HOME}
icon_eye=a\nb
icon_eye_closed=a=b
icon_bookmark_saved="double value"
icon_unlock='single value'
icon_connect="a"b"
CONF
    {
        printf "icon_pen=\$(touch %s)\n" "$pwned"
        printf "icon_import=\`touch %s\`\n" "$pwned"
        printf 'icon_saved= lead and trail \n'
        printf 'icon_speedtest="\n'
    } >> "$literal_conf"
    literal=$(read_values "$literal_conf" icon_close ROFI_THEME_NAME icon_timeout icon_refresh icon_trash \
        icon_eye icon_eye_closed icon_bookmark_saved icon_unlock icon_connect icon_pen icon_import icon_saved icon_speedtest)
    assert_equal "a hash value is literal" "#" "$(value_of "$literal" icon_close)"
    assert_equal "a theme key loads" "custom" "$(value_of "$literal" ROFI_THEME_NAME)"
    assert_equal "a plain value loads" "plain" "$(value_of "$literal" icon_timeout)"
    assert_equal "a variable reference stays literal" "\$HOME" "$(value_of "$literal" icon_refresh)"
    assert_equal "a braced variable stays literal" "\${HOME}" "$(value_of "$literal" icon_trash)"
    assert_equal "backslash-n is not decoded" 'a\nb' "$(value_of "$literal" icon_eye)"
    assert_equal "only the first equals splits" "a=b" "$(value_of "$literal" icon_eye_closed)"
    assert_equal "a double quote pair is stripped" "double value" "$(value_of "$literal" icon_bookmark_saved)"
    assert_equal "a single quote pair is stripped" "single value" "$(value_of "$literal" icon_unlock)"
    assert_equal "one quote pair is stripped, inner quotes stay" 'a"b' "$(value_of "$literal" icon_connect)"
    assert_equal "a command substitution stays literal" "\$(touch $pwned)" "$(value_of "$literal" icon_pen)"
    assert_command_status "no command ran from the config" 0 test ! -e "$pwned"
    assert_equal "a backtick command stays literal" "\`touch $pwned\`" "$(value_of "$literal" icon_import)"
    assert_equal "spaces are preserved" " lead and trail " "$(value_of "$literal" icon_saved)"
    assert_equal "a lone quote is not a pair" '"' "$(value_of "$literal" icon_speedtest)"
    assert_equal "a clean file has no warnings" "" "$(cat "$work/errors")"

    unset BASH_ENV
    reject_conf="$work/reject.conf"
    printf "PATH=/tmp/evil\nBASH_ENV=x\nfoo=bar\nicon_=x\nrofi_theme_name=lower\nicon_x=\$(id)\nicon_wifi_full=kept\nicon_missing\nicon_wifi_good=value\r\nicon_wifi_medium=also-kept\n" > "$reject_conf"
    reject=$(read_values "$reject_conf" PATH BASH_ENV foo icon_x icon_wifi_full icon_wifi_good icon_wifi_medium)
    reject_errors=$(cat "$work/errors")
    assert_equal "PATH is reported with its line" "yes" "$(has_line "$reject_errors" "reject.conf:1: ignoring unknown key 'PATH'")"
    assert_equal "PATH keeps its value" "$PATH" "$(value_of "$reject" PATH)"
    assert_equal "BASH_ENV is reported with its line" "yes" "$(has_line "$reject_errors" "reject.conf:2: ignoring unknown key 'BASH_ENV'")"
    assert_equal "BASH_ENV is not set" "UNSET" "$(value_of "$reject" BASH_ENV)"
    assert_equal "an unknown key is reported with its line" "yes" "$(has_line "$reject_errors" "reject.conf:3: ignoring unknown key 'foo'")"
    assert_equal "an unknown key is not set" "UNSET" "$(value_of "$reject" foo)"
    assert_equal "an empty icon name is reported" "yes" "$(has_line "$reject_errors" "reject.conf:4: ignoring unknown key 'icon_'")"
    assert_equal "a lowercase ROFI key is reported" "yes" "$(has_line "$reject_errors" "reject.conf:5: ignoring unknown key 'rofi_theme_name'")"
    assert_equal "an undefined icon name is reported" "yes" "$(has_line "$reject_errors" "reject.conf:6: ignoring unknown key 'icon_x'")"
    assert_equal "an undefined icon name is not set" "UNSET" "$(value_of "$reject" icon_x)"
    assert_equal "a known key after an unknown key loads" "kept" "$(value_of "$reject" icon_wifi_full)"
    assert_equal "a line without equals is reported" "yes" "$(has_line "$reject_errors" "reject.conf:8: ignoring malformed line")"
    assert_equal "a CRLF line ending is not reported" "no" "$(has_line "$reject_errors" "reject.conf:9")"
    assert_equal "the CRLF line keeps its value" "value" "$(value_of "$reject" icon_wifi_good)"
    assert_equal "the line after a bad line still loads" "also-kept" "$(value_of "$reject" icon_wifi_medium)"

    bom_conf="$work/bom.conf"
    printf '\xEF\xBB\xBFicon_wifi_full=bad\nicon_wifi_good=ok\n' > "$bom_conf"
    bom=$(read_values "$bom_conf" icon_wifi_full icon_wifi_good)
    bom_errors=$(cat "$work/errors")
    assert_equal "a byte-order mark is reported" "yes" "$(has_line "$bom_errors" "bom.conf:1: ignoring byte-order mark")"
    assert_equal "the signed line keeps its setting" "bad" "$(value_of "$bom" icon_wifi_full)"
    assert_equal "the line after a BOM still loads" "ok" "$(value_of "$bom" icon_wifi_good)"
    assert_fixed_count "a byte-order mark is reported once" 1 'byte-order mark' "$work/errors"
    mid_bom_conf="$work/mid-bom.conf"
    printf '# a comment\nicon_wifi_full=be\xEF\xBB\xBFfore\nicon_wifi_good=ok\n' > "$mid_bom_conf"
    mid_bom=$(read_values "$mid_bom_conf" icon_wifi_full icon_wifi_good)
    mid_bom_expected="be"$'\xEF\xBB\xBF'"fore"
    assert_equal "a byte-order mark after the first line is not reported" "" "$(cat "$work/errors")"
    assert_equal "a byte-order mark inside a value is kept as data" "$mid_bom_expected" "$(value_of "$mid_bom" icon_wifi_full)"
    assert_equal "the line after an internal byte-order mark loads" "ok" "$(value_of "$mid_bom" icon_wifi_good)"
    internal_conf="$work/internal-cr.conf"
    printf 'icon_wifi_full=be\rfore\nicon_wifi_good=ok\n' > "$internal_conf"
    internal=$(read_values "$internal_conf" icon_wifi_full icon_wifi_good)
    internal_errors=$(cat "$work/errors")
    assert_equal "a carriage return inside a line is reported" "yes" "$(has_line "$internal_errors" "internal-cr.conf:1: ignoring carriage return inside a line")"
    assert_equal "the line with an internal carriage return is skipped" "UNSET" "$(value_of "$internal" icon_wifi_full)"
    assert_equal "the line after an internal carriage return loads" "ok" "$(value_of "$internal" icon_wifi_good)"
    duplicate_conf="$work/duplicate.conf"
    printf 'icon_close=first\nicon_close=second\n' > "$duplicate_conf"
    duplicate=$(read_values "$duplicate_conf" icon_close)
    assert_equal "a duplicate key keeps the last value" "second" "$(value_of "$duplicate" icon_close)"
    assert_equal "a duplicate key is not reported" "" "$(cat "$work/errors")"
    assert_command_status "a missing file returns 1" 1 config_load_error "$work/missing.conf" "$work/missing.errors"
    assert_equal "a missing file is reported" "yes" "$(has_line "$(cat "$work/missing.errors")" "configuration file not found:")"

    example="$repo/hyprltm-net.conf.example"
    grep '^# icon_' "$example" | sed 's/^# //' > "$work/example.conf"
    example_values=$(read_values "$work/example.conf" icon_refresh icon_ping)
    assert_equal "the uncommented example has no warnings" "" "$(cat "$work/errors")"
    assert_command_status "the example icon loads" 0 test -n "$(value_of "$example_values" icon_refresh)"
    assert_fixed_count "the example has no quoted values" 0 '="' "$example"
    assert_regex_count "the example keeps every icon line" 67 '^# icon_' "$example"
    assert_fixed_count "the example documents the literal rule" 1 'used literally' "$example"
    assert_fixed_count "the example documents the unknown key rule" 1 'reported and ignored' "$example"
    assert_fixed_count "the example documents the quote rule" 1 'surrounding quotes' "$example"
    assert_regex_count "the example shows the theme keys" 3 '^# ROFI_(THEME_NAME|NETWORK_MANAGER_THEME|THEME_OPACITY)=' "$example"
    old_example="$TESTS_DIR/data/config-i18n/legacy-example.conf"
    changed_icon_keys='icon_vpn|icon_wireguard|icon_connect|icon_interface|icon_devices|icon_address|icon_gateway'
    old_icon_keys=$(sed -n 's/^# \(icon_[a-z0-9_]*\)=.*/\1/p' "$old_example")
    new_icon_keys=$(grep '^# icon_' "$example" | sed -n 's/^# \(icon_[a-z0-9_]*\)=.*/\1/p')
    kept_icon_keys=$(comm -12 <(printf '%s\n' "$old_icon_keys" | sort) <(printf '%s\n' "$new_icon_keys" | sort) | grep -vE "^($changed_icon_keys)$")
    old_values=$(grep '^# icon_' "$old_example" | sed -E 's/^# //; s/="(.*)"$/=\1/' | grep -E "^($(printf '%s\n' "$kept_icon_keys" | paste -sd '|' -))=")
    new_values=$(grep '^# icon_' "$example" | sed 's/^# //' | grep -E "^($(printf '%s\n' "$kept_icon_keys" | paste -sd '|' -))=")
    assert_equal "every untouched example icon value is unchanged" "same" "$([ "$old_values" = "$new_values" ] && printf 'same' || printf 'different')"
    assert_regex_count "the retired icon keys are gone from the example" 0 '^# icon_(disconnect|search|vpn_disconnect|wired_status)=' "$example"
    corrected=$(printf '%s\n' '# icon_vpn=󰖂' '# icon_wireguard=󰕥' '# icon_connect=󰌘' '# icon_interface=󰌗' \
        '# icon_devices=󰾰' '# icon_address=󱦂' '# icon_gateway=󱇢' |
        while IFS= read -r line; do grep -qxF "$line" "$example" && printf 'ok\n'; done | test_count_lines /dev/stdin)
    assert_equal "the corrected example glyphs are the approved ones" "7" "$corrected"
    grep '^# icon_' "$old_example" | sed 's/^# //' > "$work/old-example.conf"
    old_values=$(read_values "$work/old-example.conf" icon_refresh icon_ping)
    old_search=$(sed -n 's/^# icon_refresh="\(.*\)"$/\1/p' "$old_example")
    retired_warnings=$(grep 'ignoring unknown key' "$work/errors" | sed -E "s/.*unknown key '([^']*)'.*/\1/" | sort | paste -sd ' ' -)
    assert_equal "an old example reports only the retired keys" "icon_disconnect icon_search icon_vpn_disconnect icon_wired_status" "$retired_warnings"
    assert_equal "an old example reports no other warning" "0" "$(grep -vc 'ignoring unknown key' "$work/errors")"
    assert_equal "an old quoted value loses its quotes" "$old_search" "$(value_of "$old_values" icon_refresh)"
    assert_command_status "an old quoted example keeps every key" 0 test -n "$(value_of "$old_values" icon_ping)"
    int_home="$work/home"
    int_config="$work/xdg"
    mkdir -p "$int_config/hyprltm" "$int_config/rofi/themes"
    printf 'icon_close=CONFIG\nicon_refresh="FROM CONFIG"\nROFI_THEME_NAME=custom\n' > "$int_config/hyprltm/hyprltm-net.conf"
    printf 'theme\n' > "$int_config/rofi/themes/custom.rasi"
    printf 'theme\n' > "$int_config/rofi/themes/env.rasi"
    printf 'theme\n' > "$int_config/rofi/themes/ltmnight.rasi"
    test_install_stub config-i18n/nmcli
    test_install_stub config-i18n/rofi
    cat > "$work/integration-child.sh" <<'CHILD'
source "$1/modules/lib.sh"
source "$1/modules/i18n.sh"
source "$1/modules/core.sh"
printf "%s|%s|%s|%s\n" "$icon_close" "$icon_refresh" "$ROFI_NETWORK_MANAGER_THEME" "$ROFI_THEME_NAME"
CHILD
    integration=$(run_config_child ROFI_THEME_NAME=env bash "$work/integration-child.sh" "$repo" 2> "$work/integration.errors")
    assert_equal "a configured icon wins over the default" "CONFIG" "$(printf '%s' "$integration" | cut -d'|' -f1)"
    assert_equal "a quoted configured icon loads" "FROM CONFIG" "$(printf '%s' "$integration" | cut -d'|' -f2)"
    assert_equal "an environment theme name drives the lookup" "$int_config/rofi/themes/env.rasi" "$(printf '%s' "$integration" | cut -d'|' -f3)"
    assert_equal "an environment theme name wins over the config" "env" "$(printf '%s' "$integration" | cut -d'|' -f4)"
    integration_config=$(run_config_child bash "$work/integration-child.sh" "$repo" 2> "$work/integration-config.errors")
    assert_equal "a configured theme name drives the lookup when the environment is unset" "$int_config/rofi/themes/custom.rasi" "$(printf '%s' "$integration_config" | cut -d'|' -f3)"
    assert_equal "a configured theme name is used when the environment is unset" "custom" "$(printf '%s' "$integration_config" | cut -d'|' -f4)"
    integration_icon=$(run_config_child icon_close=ENV bash "$work/integration-child.sh" "$repo" 2> "$work/integration-icon.errors")
    assert_equal "the config still owns an icon over the environment" "CONFIG" "$(printf '%s' "$integration_icon" | cut -d'|' -f1)"
    cat > "$work/defaults-child.sh" <<'CHILD'
source "$1/modules/lib.sh"
source "$1/modules/i18n.sh"
source "$1/modules/core.sh"
for name in ${!icon_@}; do printf '%s=%s\n' "$name" "${!name}"; done
CHILD
    int_home="$work/defaults-home"
    int_config="$work/defaults-config"
    mkdir -p "$int_home" "$int_config"
    core_defaults=$(run_config_child bash "$work/defaults-child.sh" "$repo" 2>/dev/null | sort)
    example_defaults=$(grep '^# icon_' "$example" | sed 's/^# //' | sort)
    assert_equal "the example matches every core default" "same" "$([ "$core_defaults" = "$example_defaults" ] && printf 'same' || printf 'different')"
    assert_regex_count "core no longer sources the config" 0 'source .*hyprltm-net.conf' "$core"
    assert_fixed_count "core calls the parser once" 1 'load_config_file' "$core"
    assert_regex_count "the parser is defined once" 1 '^load_config_file\(\) \{' "$lib"
    assert_regex_count "the parser does not eval" 0 '\beval\b' "$lib"
    default_keys=$(grep -oE '^icon_[a-z0-9_]+=' "$core" | tr -d '=' | sort)
    allowed_keys=$(sed -n '/^load_config_file()/,/^}/p' "$lib" | grep -oE 'icon_[a-z0-9_]+' | sort -u)
    assert_equal "the allowlist covers every core icon default" "same" "$([ "$default_keys" = "$allowed_keys" ] && printf 'same' || printf 'different')"
    assert_fixed_count "the allowlist rejects the internal ROFI_PID" 0 'ROFI_PID' "$lib"
}

test_case_data_translations() {
    local work="$TEST_WORK"
    local literal_map mid_bom atomic label needle kind name expected status_label error_label line error content
    {
        printf '%s\n' '# a comment is skipped' '' "tr_literal_quote=\"it's\" and 'quoted'" \
            'tr_literal_hash=# not a comment' 'tr_literal_equals=a=b=c' 'tr_literal_variable=${HOME}' \
            'tr_literal_newline=first\nsecond' 'tr_literal_tab=first\tsecond'
        printf 'tr_literal_dollar=$HOME and $(touch %s)\n' "$work/pwned"
        printf 'tr_literal_backtick=`touch %s`\n' "$work/pwned"
        printf 'tr_literal_semicolon=; touch %s\n' "$work/pwned"
    } > "$work/literal.lang"
    printf '%s\n' 'tr_literal_trailing=ends with a space ' >> "$work/literal.lang"
    literal_map=$(dump_translations "$work/literal.lang" | sort)
    while IFS=$'\x1f' read -r label needle kind; do
        if [ "$needle" = '@COMMAND@' ]; then
            assert_command_status "$label" 0 test ! -e "$work/pwned"
            continue
        fi
        needle="${needle//@WORK@/$work/pwned}"
        assert_equal "$label" "yes" "$(grep -qF -- "$needle" <<< "$literal_map" && echo yes || echo no)"
    done < "$TESTS_DIR/data/config-i18n/literal-translations.fixtures"

    rm -f "$work/pwned-code"
    while IFS=$'\x1f' read -r name expected status_label error_label line error content; do
        printf '%b' "${content//@PWNED@/$work/pwned-code}" > "$work/$name.lang"
        assert_command_status "$status_label" "$expected" load_translation_error "$work/$name.lang" "$work/err"
        case "$name" in
            bad-code) assert_command_status "$error_label" 0 test ! -e "$work/pwned-code" ;;
            crlf) assert_equal "$error_label" "" "$(cat "$work/err")" ;;
            *) assert_literal_line_substring "$error_label" "$work/$name.lang:$line: $error" "$work/err" ;;
        esac
    done < "$TESTS_DIR/data/config-i18n/malformed-translations.fixtures"
    printf '# a comment\ntr_mid_bom=a\xEF\xBB\xBFb\n' > "$work/mid-bom.lang"
    mid_bom=$(env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG=C bash -c '
        source "$1/modules/i18n.sh"; load_translation_file "$2" 2>"$3"; printf "%s" "${tr_mid_bom-unset}"
    ' _ "$REPO_DIR" "$work/mid-bom.lang" "$work/mid-bom.err")
    assert_equal "a byte-order mark inside a record is kept as data" "a"$'\xEF\xBB\xBF'"b" "$mid_bom"
    assert_equal "a byte-order mark inside a record reports nothing" "" "$(cat "$work/mid-bom.err")"
    printf 'tr_atomic_ok=1\ntr_atomic_bad\n' > "$work/bad-atomic.lang"
    atomic=$(env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG=C bash -c '
        source "$1/modules/i18n.sh"; load_translation_file "$2" 2>/dev/null; printf "%s" "${tr_atomic_ok-unset}"
    ' _ "$REPO_DIR" "$work/bad-atomic.lang")
    assert_equal "a rejected file assigns nothing" "unset" "$atomic"
    assert_command_status "a missing file fails" 1 load_translation_error "$work/does-not-exist.lang" "$work/err"
    assert_literal_line_substring "a missing file says so" 'translation file not found' "$work/err"
}

test_case_key_parity() {
    local en_keys locale lang keys
    en_keys=$(grep -oE '^tr_[a-z0-9_]+=' "$REPO_DIR/modules/i18n/en.lang" | tr -d '=' | sort)
    for locale in "$REPO_DIR"/modules/i18n/*.lang; do
        lang=$(basename "$locale" .lang)
        keys=$(grep -oE '^tr_[a-z0-9_]+=' "$locale" | tr -d '=' | sort)
        assert_equal "$lang has the same keys as en.lang" "$en_keys" "$keys"
        assert_equal "$lang has no duplicate tr_* keys" "" "$(printf '%s\n' "$keys" | uniq -d)"
    done
}

locale_saved_connections() {
    env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG=en_US.UTF-8 "$@" \
        bash -c 'source "$1/modules/i18n.sh" 2>/dev/null; printf "%s" "$tr_saved_connections"' \
        _ "$REPO_DIR"
}

test_case_locale_precedence() {
    local en fr de
    en=$(sed -n 's/^tr_saved_connections=//p' "$REPO_DIR/modules/i18n/en.lang")
    fr=$(sed -n 's/^tr_saved_connections=//p' "$REPO_DIR/modules/i18n/fr.lang")
    de=$(sed -n 's/^tr_saved_connections=//p' "$REPO_DIR/modules/i18n/de.lang")
    assert_equal "LANGUAGE wins over the base locale" "$fr" "$(locale_saved_connections LANGUAGE=fr LC_ALL=de)"
    assert_equal "a C base ignores LANGUAGE" "$en" "$(locale_saved_connections LC_ALL=C LANGUAGE=fr)"
    assert_equal "LC_MESSAGES sets the base when LC_ALL is empty" "$fr" "$(locale_saved_connections LC_MESSAGES=de LANGUAGE=fr)"
    assert_equal "LANGUAGE entries are tried in order" "$fr" "$(locale_saved_connections LANGUAGE=fr:de)"
    assert_equal "an unknown language falls back to English" "$en" "$(locale_saved_connections LANGUAGE=xx:yy LC_ALL=zz)"
    assert_equal "LANG is the last base source" "$de" "$(locale_saved_connections LANG=de)"
    assert_equal "a C.UTF-8 base ignores LANGUAGE" "$en" "$(locale_saved_connections LC_ALL=C.UTF-8 LANGUAGE=fr)"
}

test_case_docs_consistency() {
    local readme="$REPO_DIR/README.md" asset_ref asset_refs ref_status
    local -a required_images=(
        assets/wifi_menu.png assets/wired_menu.png assets/vpn_menu.png assets/hotspot_manager.png
        assets/error_dialog.png assets/warning_dialog.png assets/success_dialog.png assets/info_dialog.png
    )

    asset_refs="$(grep -oE 'assets/[A-Za-z0-9._/-]+\.(png|svg|jpg|jpeg|gif|webp)' "$readme" | sort -u)"
    while IFS= read -r asset_ref; do
        [ -n "$asset_ref" ] || continue
        if [ -f "$REPO_DIR/$asset_ref" ]; then ref_status=0; else ref_status=1; fi
        assert_status "README asset reference exists: $asset_ref" 0 "$ref_status"
    done <<< "$asset_refs"
    for asset_ref in "${required_images[@]}"; do
        if printf '%s\n' "$asset_refs" | grep -Fxq "$asset_ref"; then ref_status=0; else ref_status=1; fi
        assert_status "README references $asset_ref" 0 "$ref_status"
    done

    assert_regex_count "the saved WireGuard menu has no IP Configuration" 0 \
        'Saved WireGuard Profile.*IP Configuration' "$REPO_DIR/README.md"
    assert_fixed_count "the changelog names the shared default theme" 1 \
        'shared default theme' "$REPO_DIR/CHANGELOG.md"
    assert_fixed_count "the help documents the opacity range" 1 \
        'opacity, 1-99; 100 disables the override' "$REPO_DIR/modules/cli.sh"
    assert_fixed_count "the README records the LTMNight fill ratio" 1 '1.56:1' "$REPO_DIR/README.md"
    assert_fixed_count "the README qualifies the match-cue ratios as historical" 1 \
        'historical Wallust poppy palette' "$REPO_DIR/README.md"
    assert_fixed_count "the README focus section is not a limitation" 0 \
        'Focus and Contrast Limitations' "$REPO_DIR/README.md"
    assert_fixed_count "the README does not claim the fill clears 3:1" 0 \
        'clears 3:1' "$REPO_DIR/README.md"
    assert_fixed_count "the README drops user-approved" 0 'user-approved' "$REPO_DIR/README.md"
    assert_fixed_count "CONTRIBUTING drops user-approved" 0 'user-approved' "$REPO_DIR/CONTRIBUTING.md"
    assert_regex_count "the English catalog uses canceled" 0 '=.*cancelled' "$REPO_DIR/modules/i18n/en.lang"
    assert_fixed_count "the uninstaller uses canceled" 0 'cancelled' "$REPO_DIR/uninstall.sh"
    assert_fixed_count "the gitattributes rule avoids a count" 0 \
        'three prompt keys' "$REPO_DIR/.gitattributes"
    assert_fixed_count "CONTRIBUTING describes the duplicate rule" 1 \
        'duplicate `tr_*` key is rejected' "$REPO_DIR/CONTRIBUTING.md"
    assert_fixed_count "CONTRIBUTING no longer accepts duplicate keys" 0 \
        'last value wins' "$REPO_DIR/CONTRIBUTING.md"
    assert_fixed_count "CONTRIBUTING no longer claims an action-row test" 0 \
        'action row falls back' "$REPO_DIR/CONTRIBUTING.md"
    assert_regex_count "Arabic saved connections is translated" 0 \
        '^tr_saved_connections=Saved Connections$' "$REPO_DIR/modules/i18n/ar.lang"
    assert_regex_count "Arabic disconnect body is translated" 0 \
        '^tr_disconnected_body=Disconnected from$' "$REPO_DIR/modules/i18n/ar.lang"
    assert_regex_count "Arabic failed disconnect is translated" 0 \
        '^tr_failed_disconnect=Failed to disconnect\.$' "$REPO_DIR/modules/i18n/ar.lang"
    assert_regex_count "Arabic failed hotspot is translated" 0 \
        '^tr_failed_start_hotspot=Failed to start hotspot\.$' "$REPO_DIR/modules/i18n/ar.lang"
    assert_regex_count "Arabic cancel message is corrected" 1 \
        '^tr_cancelled_no_password=تم إلغاء الاتصال\. لم يتم تقديم كلمة مرور\.$' "$REPO_DIR/modules/i18n/ar.lang"
}

test_domain_run "$@"
