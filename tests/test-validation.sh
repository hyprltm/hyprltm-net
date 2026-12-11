#!/usr/bin/env bash
# Extracted functions call stubs indirectly.
# shellcheck disable=SC2329

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare input-validation wifi-rows

assert_predicate_values() {
    local action="$1" predicate="$2" expected="$3" value verb
    shift 3
    case "$expected" in accepted) verb=accepts ;; rejected) verb=rejects ;; esac
    for value in "$@"; do
        assert_equal "$action $verb [$value]" "$expected" "$(rejected_or_accepted "$predicate" "$value")"
    done
}

test_case_input_validation() {
    local repo="$REPO_DIR" work="$TEST_WORK"
    local NM_LOG="$work/nmcli.log" MSG_LOG="$work/message.log" MENU_LOG="$work/menu.log"
    local MENU_QUEUE="$work/menu.queue" MENU_COUNT="$work/menu.count" MENU_ROWS="$work/menu.rows"
    local METHOD_FILE="$work/method" ADDRESS_VALUES="$work/address-values" DNS_VALUES="$work/dns-values"
    local value auto_row autodns_row gateway_row ssid32 ssid33 cjk16 cjk10 en_lang key token
    local label predicate encoded expected menu_command menu_ipv method addresses dns
    local -a ipv4_valid=(1.0.0.0 192.168.1.5 10.0.0.1 172.16.254.3 203.0.113.9 127.0.0.1 8.8.8.8 169.254.1.2 100.64.0.1 255.255.255.255)
    local -a ipv4_invalid=(256.1.1.1 010.1.1.1 192.168.1 1.2.3.4.5 192.168..1 .1.2.3 -1.2.3.4 1.2.3.-4 " 1.1.1.1" "1.1.1.1 " 999.999.999.999 1.1.1.1/24)
    local -a ipv4_cidr_valid=(0.0.0.0/0 192.168.1.10/24 10.0.0.1/8 172.16.0.1/12 192.168.1.5/32 100.64.0.1/10)
    local -a ipv4_cidr_invalid=(192.168.1.5 192.168.1.5/33 192.168.1.5/-1 192.168.1.5/024 010.1.1.1/24 192.168.1.5/ /24 192.168.1.5/24/8)
    local -a ipv6_valid=(:: ::1 2001:db8::1 fe80::1 1:2:3:4:5:6:7:8 2001:db8:0:0:0:0:2:1 ::ffff:192.168.1.1 64:ff9b::192.0.2.33)
    local -a ipv6_invalid=(2001:db8:0:0:0:0:2 1:2:3:4:5:6:7:8:9 2001:db8:::1 12345::1 :1:2:3:4:5:6:7 fe80::1%eth0 2001:db8::1/64 192.168.1.1 ::ffff:999.1.1.1 ::ffff:1.2.3.4.5 1::2::3 gggg::1)
    local -a ipv6_cidr_valid=(::/0 ::1/128 2001:db8::1/64 fe80::1/10 1:2:3:4:5:6:7:8/128 ::ffff:192.168.1.1/128)
    local -a ipv6_cidr_invalid=(2001:db8::1 2001:db8::1/129 ::1/-1 ::1/0128 2001:db8::1/64/8 fe80::1%eth0/64)
    local -a dns_v4_valid=(1.1.1.1 8.8.8.8 1.1.1.1#cloudflare-dns.com 8.8.4.4#dns.google 192.0.2.53#a-b_c.example)
    local -a dns_v4_invalid=(1.1.1.1/24 dns+tls://1.1.1.1 dns+udp://1.1.1.1 1.1.1.1# "1.1.1.1#bad name" 1.1.1.1#bad/name 300.1.1.1 "")

    test_reset_files "$NM_LOG" "$MSG_LOG" "$MENU_LOG" "$MENU_QUEUE" "$MENU_COUNT" "$MENU_ROWS" "$ADDRESS_VALUES" "$DNS_VALUES"
    printf 'auto\n' > "$METHOD_FILE"
    rejected_or_accepted() {
        local predicate="$1" value="$2"
        if "$predicate" "$value"; then printf 'accepted'; else printf 'rejected'; fi
    }
    icon_on="ON"; icon_off="OFF"; icon_check="CHECK"; icon_close="CLOSE"; icon_warning="WARN"
    tr_back="Back"; tr_remove="Remove"
    icon_auto_ip="AUTOIP"; tr_autoip_message="Automatic IP"; icon_auto_dns="AUTODNS"; tr_autodns_message="Automatic DNS"
    icon_address="ADDR"; tr_address_message="Addresses"; icon_gateway="GW"; tr_gateway_message="Gateway"; tr_not_available="N/A"
    icon_ipv4_dns="DNS"; icon_ipv6_dns="DNS6"; tr_dns_config_message="DNS servers"; icon_ipv4_config="IP4CFG"; icon_ipv6_config="IP6CFG"
    tr_enter_ip="Address ("; tr_enter_gateway="Gateway ("; tr_enter_dns="DNS ("; tr_enter_dns_simple="DNS ("
    tr_menu_ip_config_gateway_prompt="Gateway:"; tr_menu_addresses_prompt="Addresses:"
    tr_menu_addresses_sure_prompt_1="Remove "; tr_menu_addresses_sure_prompt_2="?"
    tr_menu_addresses_last_sure="Last address warning for "
    tr_menu_ip_auto_clear_sure="Clearing the manual addresses"
    tr_proceed="Proceed"
    tr_menu_dns_prompt="DNS:"; tr_menu_dns_sure_prompt_1="Remove "; tr_menu_dns_sure_prompt_2="?"
    tr_invalid_ipv4_address="Enter a valid IPv4 address with a prefix length."
    tr_invalid_ipv6_address="Enter a valid IPv6 address with a prefix length."
    tr_invalid_gateway="Enter a valid gateway address without a prefix length."
    tr_invalid_dns_server="Enter a plain DNS server IP address."
    tr_hotspot_ssid_length="Network name must be 1 to 32 octets."
    auto_row="$icon_auto_ip  $tr_autoip_message  $icon_on"; autodns_row="$icon_auto_dns  $tr_autodns_message  $icon_on"
    gateway_row="$icon_gateway  $tr_gateway_message N/A"
    source "$repo/modules/lib.sh"
    test_load_functions "$repo/modules/core.sh" trim_text ask_validated_value ask_valid_ssid
    source "$repo/modules/profiles.sh"

    queue() {
        : > "$MENU_QUEUE"; : > "$MENU_COUNT"
        if [ "$#" -gt 0 ]; then printf '%s\n' "$@" > "$MENU_QUEUE"; fi
    }
    display_menu() {
        local form="$1" prompt="$2" flags="" n
        shift 2
        flags="$*"
        n=$(test_count_lines "$MENU_COUNT")
        printf 'x\n' >> "$MENU_COUNT"
        printf 'CALL %s|%s|%s\n' "$form" "$prompt" "$flags" >> "$MENU_LOG"
        cat >> "$MENU_ROWS"
        sed -n "$((n + 1))p" "$MENU_QUEUE"
    }
    show_message() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    show_error_dialog() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    nmcli() {
        printf '%s\n' "$*" >> "$NM_LOG"
        if [ "${1:-}" = "connection" ] && [ "${2:-}" = "modify" ]; then
            [ "${NMCLI_MODIFY_RC:-0}" -eq 0 ] || { printf 'modify failed\n' >&2; return "$NMCLI_MODIFY_RC"; }
            return 0
        fi
        case "${1:-}" in
            "-e") case "${4:-}" in ipv*.addresses) cat "$ADDRESS_VALUES" ;; ipv*.dns) cat "$DNS_VALUES" ;; esac ;;
            "--get-values") case "${2:-}" in ipv*.method) cat "$METHOD_FILE" ;; ipv*.ignore-auto-dns) printf 'no\n' ;; esac ;;
        esac
    }
    reset_case() {
        test_reset_files "$NM_LOG" "$MSG_LOG" "$MENU_LOG" "$MENU_ROWS" "$ADDRESS_VALUES" "$DNS_VALUES"
        queue
        printf 'auto\n' > "$METHOD_FILE"
    }
    prompt_case() { reset_case; queue "$@"; }
    menu_case() {
        reset_case
        local method=auto addresses='' dns=''
        while [ "$1" != -- ]; do
            case "$1" in --method) method="$2" ;; --addresses) addresses="$2" ;; --dns) dns="$2" ;; esac
            shift 2
        done
        shift
        menu_command="$1"; menu_ipv="$2"; shift 2; shift
        printf '%s\n' "$method" > "$METHOD_FILE"
        [ -z "$addresses" ] || printf '%s\n' "$addresses" > "$ADDRESS_VALUES"
        [ -z "$dns" ] || printf '%s\n' "$dns" > "$DNS_VALUES"
        queue "$@"
        if [ "$menu_command" = menu_ip_config ]; then "$menu_command" Home uuid-test "$menu_ipv"; else "$menu_command" uuid-test "$menu_ipv"; fi
    }

    assert_predicate_values IPv4 is_valid_ipv4_address accepted "${ipv4_valid[@]}"
    assert_predicate_values IPv4 is_valid_ipv4_address rejected "${ipv4_invalid[@]}"
    assert_predicate_values 'IPv4 CIDR' is_valid_ipv4_cidr accepted "${ipv4_cidr_valid[@]}"
    assert_predicate_values 'IPv4 CIDR' is_valid_ipv4_cidr rejected "${ipv4_cidr_invalid[@]}"
    assert_predicate_values IPv6 is_valid_ipv6_address accepted "${ipv6_valid[@]}"
    assert_predicate_values IPv6 is_valid_ipv6_address rejected "${ipv6_invalid[@]}"
    assert_predicate_values 'IPv6 CIDR' is_valid_ipv6_cidr accepted "${ipv6_cidr_valid[@]}"
    assert_predicate_values 'IPv6 CIDR' is_valid_ipv6_cidr rejected "${ipv6_cidr_invalid[@]}"
    assert_predicate_values 'IPv4 DNS' is_valid_ipv4_dns_server accepted "${dns_v4_valid[@]}"
    assert_predicate_values 'IPv4 DNS' is_valid_ipv4_dns_server rejected "${dns_v4_invalid[@]}"
    ssid32=$(printf 'A%.0s' {1..32}); ssid33=$(printf 'A%.0s' {1..33})
    cjk16=$(printf '密%.0s' {1..16}); cjk10=$(printf '密%.0s' {1..10})
    local -A generated=(
        [@SSID32@]="$ssid32" [@SSID33@]="$ssid33" [@CJK16@]="$cjk16" [@CJK10@]="$cjk10"
        [@A63@]="$(printf 'a%.0s' {1..63})" [@A64@]="$(printf 'A%.0s' {1..64})" [@G64@]="$(printf 'g%.0s' {1..64})"
        [@CJK30@]="$(printf '密%.0s' {1..30})" [@CJK21@]="$(printf '密%.0s' {1..21})" [@CJK22@]="$(printf '密%.0s' {1..22})"
        [@A70@]="$(printf 'a%.0s' {1..70})"
    )
    while IFS=$'\x1f' read -r label predicate encoded expected; do
        for token in "${!generated[@]}"; do encoded="${encoded//"$token"/${generated[$token]}}"; done
        printf -v value '%b' "$encoded"
        assert_equal "$label" "$expected" "$(rejected_or_accepted "$predicate" "$value")"
    done < "$TESTS_DIR/data/validation/predicate-cases.fixtures"

    prompt_case " 1.1.1.1 "
    assert_command_output "a valid value is returned trimmed" "1.1.1.1" ask_validated_value "Address:" is_valid_ipv4_address "Invalid."
    prompt_case "bad" "1.1.1.1"
    assert_command_output "a rejected value is re-prompted and returned" "1.1.1.1" ask_validated_value "Address:" is_valid_ipv4_address "Invalid address."
    assert_fixed_count "the rejected value is prefilled" 1 '-filter bad' "$MENU_LOG"
    assert_fixed_count "the error is shown once" 1 'Invalid address.' "$MSG_LOG"
    prompt_case ""
    assert_command_status "a cancelled prompt fails" 1 ask_validated_value "Address:" is_valid_ipv4_address "Invalid."
    prompt_case "   " ""
    assert_command_status "a blank value fails" 1 ask_validated_value "Address:" is_valid_ipv4_address "Invalid."
    assert_fixed_count "a blank value asks twice" 2 'CALL 5|Address:' "$MENU_LOG"
    prompt_case " my net "
    assert_command_output "an SSID keeps its spaces" " my net " ask_valid_ssid "SSID:" "Title"
    prompt_case "$ssid33" "$ssid32"
    assert_command_output "an over-long SSID is re-prompted" "$ssid32" ask_valid_ssid "SSID:" "Title"
    assert_fixed_count "the over-long SSID is prefilled" 1 "-filter $ssid33" "$MENU_LOG"
    assert_fixed_count "the SSID rule is reported once" 1 "$tr_hotspot_ssid_length" "$MSG_LOG"
    prompt_case ""
    assert_command_status "a cancelled SSID prompt fails" 1 ask_valid_ssid "SSID:" "Title"

    menu_case -- menu_addresses 4 -- "192.168.1.10/33" "192.168.1.10/24" ""
    assert_fixed_count "an invalid CIDR is reported once" 1 "$tr_invalid_ipv4_address" "$MSG_LOG"
    assert_regex_count "the invalid CIDR never reaches modify" 0 'connection modify.*addresses 192.168.1.10/33' "$NM_LOG"
    assert_regex_count "the corrected CIDR is applied once" 1 'connection modify.*\+ipv4.addresses 192.168.1.10/24' "$NM_LOG"
    assert_regex_count "the method is set to manual once" 1 'connection modify.*ipv4.method manual' "$NM_LOG"
    menu_case -- menu_addresses 4 -- "10.0.0.1" ""
    assert_regex_count "a cancel after the error changes nothing" 0 'connection modify' "$NM_LOG"
    assert_fixed_count "the cancelled correction still reports the rule" 1 "$tr_invalid_ipv4_address" "$MSG_LOG"
    menu_case -- menu_addresses 6 -- "2001:db8::1/129" "2001:db8::1/64" ""
    assert_fixed_count "an invalid IPv6 CIDR is reported once" 1 "$tr_invalid_ipv6_address" "$MSG_LOG"
    assert_regex_count "the corrected IPv6 CIDR is applied once" 1 'connection modify.*\+ipv6.addresses 2001:db8::1/64' "$NM_LOG"
    menu_case -- menu_dns 4 -- "1.1.1.1/24" "1.1.1.1" ""
    assert_fixed_count "an invalid DNS entry is reported once" 1 "$tr_invalid_dns_server" "$MSG_LOG"
    assert_regex_count "the invalid DNS entry never reaches modify" 0 'connection modify.*dns 1.1.1.1/24' "$NM_LOG"
    assert_regex_count "the corrected DNS entry is applied once" 1 'connection modify.*\+ipv4.dns 1.1.1.1$' "$NM_LOG"
    menu_case -- menu_dns 4 -- "1.1.1.1#cloudflare-dns.com" ""
    assert_regex_count "an SNI entry asks for no correction" 0 '.' "$MSG_LOG"
    assert_regex_count "an SNI entry is applied once" 1 'connection modify.*\+ipv4.dns 1.1.1.1#cloudflare-dns.com$' "$NM_LOG"
    menu_case -- menu_dns 6 -- "2001:db8::53" ""
    assert_command_status "the IPv6 DNS prompt carries the IPv6 icon" 0 grep -qF "|$icon_ipv6_dns" "$MENU_LOG"
    menu_case --addresses '192.168.1.10/24' -- menu_addresses 4 -- "192.168.1.10/24" "$icon_check $tr_remove" ""
    assert_regex_count "the confirmed address removal reaches modify once" 1 'connection modify.*-ipv4.addresses 192.168.1.10/24' "$NM_LOG"
    assert_regex_count "the address confirmation names its action" 1 "^$icon_check $tr_remove$" "$MENU_ROWS"
    assert_regex_count "the last-address confirmation uses the message card" 1 \
        "^CALL 4\|Last address warning for +192\.168\.1\.10/24\|$" "$MENU_LOG"
    assert_regex_count "no address menu row is a bare glyph" 0 "^($icon_check|$icon_close)$" "$MENU_ROWS"
    menu_case --addresses '192.168.1.10/24,192.168.1.11/24' -- menu_addresses 4 -- "192.168.1.10/24" "$icon_check $tr_remove" ""
    assert_regex_count "a shared-address confirmation keeps the input-bar prompt" 1 \
        "^CALL 1\|Remove 192\.168\.1\.10/24\?\|$icon_warning$" "$MENU_LOG"
    icon_check=""; icon_close=""
    menu_case --addresses '192.168.1.10/24' -- menu_addresses 4 -- "192.168.1.10/24" "not the remove row" ""
    assert_regex_count "a typed answer does not confirm the address removal" 0 'connection modify.*-ipv4.addresses' "$NM_LOG"
    icon_check="CHECK"; icon_close="CLOSE"
    menu_case --dns '1.1.1.1' -- menu_dns 4 -- "1.1.1.1" "$icon_close $tr_back" ""
    assert_regex_count "a refused DNS removal changes nothing" 0 'connection modify.*-ipv4.dns' "$NM_LOG"
    assert_regex_count "the DNS confirmation names its action" 1 "^$icon_check $tr_remove$" "$MENU_ROWS"
    assert_fixed_count "the DNS confirmation carries the warning icon" 1 "|$icon_warning" "$MENU_LOG"
    icon_check=""; icon_close=""
    menu_case --dns '1.1.1.1' -- menu_dns 4 -- "1.1.1.1" "not the remove row" ""
    assert_regex_count "a typed answer does not confirm the DNS removal" 0 'connection modify.*-ipv4.dns' "$NM_LOG"
    icon_check="CHECK"; icon_close="CLOSE"
    menu_case -- menu_ip_config 4 -- "$auto_row" "10.0.0.5" ""
    assert_fixed_count "the manual switch reports the address rule" 1 "$tr_invalid_ipv4_address" "$MSG_LOG"
    assert_regex_count "a cancelled manual switch applies nothing" 0 'connection modify' "$NM_LOG"
    menu_case -- menu_ip_config 4 -- "$auto_row" "10.0.0.5/24" "" ""
    assert_regex_count "the manual switch applies the address and method once" 1 'connection modify.*ipv4.method manual ipv4.addresses 10.0.0.5/24' "$NM_LOG"
    assert_regex_count "an empty gateway is skipped" 0 'connection modify.*ipv4.gateway' "$NM_LOG"
    assert_regex_count "an empty DNS is skipped" 0 'connection modify.*ipv4.dns' "$NM_LOG"
    menu_case --method manual --addresses '10.0.0.5/24,10.0.0.6/24' -- menu_ip_config 4 -- ""
    assert_fixed_count "multiple addresses stay on one labelled row" 1 '10.0.0.5/24, 10.0.0.6/24' "$MENU_ROWS"
    assert_regex_count "multiple addresses add no bare address rows" 0 '^10\.0\.0\.6/24$' "$MENU_ROWS"
    menu_case --method manual -- menu_ip_config 4 -- "$gateway_row" "192.168.1.1/24" "192.168.1.1" ""
    assert_fixed_count "the manual switch reports the gateway rule" 1 "$tr_invalid_gateway" "$MSG_LOG"
    assert_regex_count "the gateway is corrected and applied once" 1 'connection modify.*ipv4.gateway 192.168.1.1$' "$NM_LOG"
    assert_regex_count "the invalid gateway never reaches modify" 0 'connection modify.*ipv4.gateway 192.168.1.1/24' "$NM_LOG"
    menu_case -- menu_ip_config 4 -- "$auto_row" "10.0.0.5/24" "" "1.1.1.1/24" ""
    assert_fixed_count "the DNS field reports the DNS rule" 1 "$tr_invalid_dns_server" "$MSG_LOG"
    assert_regex_count "the cancelled DNS field applies no dns property" 0 'connection modify.*ipv4.dns' "$NM_LOG"
    menu_case -- menu_ip_config 4 -- "$autodns_row" "1.1.1.1/24" "1.1.1.1" ""
    assert_fixed_count "the automatic DNS field reports the DNS rule" 1 "$tr_invalid_dns_server" "$MSG_LOG"
    assert_regex_count "the corrected automatic DNS is applied once" 1 'connection modify.*ipv4.dns 1.1.1.1$' "$NM_LOG"
    assert_regex_count "the invalid automatic DNS never reaches modify" 0 'connection modify.*ipv4.dns 1.1.1.1/24' "$NM_LOG"
    menu_case -- menu_ip_config 6 -- "$icon_close $tr_back"
    assert_command_status "the IPv6 config menu labels DNS with the IPv6 icon" 0 grep -qF "$icon_ipv6_dns  $tr_dns_config_message" "$MENU_ROWS"
    icon_on=""; icon_off=""
    menu_case --method manual -- menu_ip_config 4 -- "$icon_auto_ip $tr_autoip_message" "$icon_check $tr_proceed" ""
    assert_regex_count "a manual profile switches to auto with no icons" 1 'connection modify.*ipv4.method auto' "$NM_LOG"
    assert_regex_count "the switch does not stay manual with no icons" 0 'connection modify.*ipv4.method manual' "$NM_LOG"
    NMCLI_MODIFY_RC=1 menu_case --addresses '192.168.1.10/24' -- menu_addresses 4 -- "192.168.1.10/24" "$icon_check $tr_remove" ""
    assert_fixed_count "a failed address removal is reported" 1 'modify failed' "$MSG_LOG"
    assert_regex_count "a failed address removal never clears the method" 0 'connection modify.*ipv4.method' "$NM_LOG"
    NMCLI_MODIFY_RC=1 menu_case --method manual -- menu_ip_config 4 -- "$gateway_row" "192.168.1.1" ""
    assert_fixed_count "a failed gateway change is reported" 1 'modify failed' "$MSG_LOG"
    NMCLI_MODIFY_RC=1 menu_case --dns '1.1.1.1' -- menu_dns 4 -- "2.2.2.2" ""
    assert_fixed_count "a failed DNS addition is reported" 1 'modify failed' "$MSG_LOG"
    icon_on="ON"; icon_off="OFF"
    en_lang="$repo/modules/i18n/en.lang"
    for key in tr_invalid_ipv4_address tr_invalid_ipv6_address tr_invalid_gateway tr_invalid_dns_server; do
        assert_fixed_count "en.lang defines $key" 1 "$key=" "$en_lang"
    done
}

test_case_wifi_rows() {
    test_case_quiet
    local repo="$REPO_DIR" work="$TEST_WORK" short actual value row label expected duplicate_order duplicate_status duplicate_pairs_status
    local active_failure_status active_ssid_status malformed_active_status wired_failure_status device_status scan_command_status
    local CONNECT_LOG="$work/connect" basic_scan MSG_LOG="$work/message.log" TEMP_DIR="$work/temp"
    local -a fields=() interfaces=(wlan0 eth0) security_rows=() security_labels=() security_expected=() security_ssids=()
    local -a matrix=("my:net" "a;b" '"quoted"' 'back\slash' 'abc\cdef' ' space' 'space ' '802-11-wireless' 'Device 00:11:22:33:44:55' "Abu al-Mu'tasim" '名前')
    local in_use signal security ssid bssid trailing
    escape_terse() {
        local text="$1"
        text="${text//\\/\\\\}"
        printf '%s' "${text//:/\\:}"
    }
    scan_row() {
        printf '%s:%s:%s:%s\n' "$1" "$2" "$3" "$(escape_terse "$4")"
    }
    write_ssids() {
        local bssid ssid
        : > "$NMCLI_WIFI_SSIDS"
        while [ "$#" -ge 2 ]; do
            bssid="$1"; ssid="$2"; shift 2
            printf '%s:%s\n' "$bssid" "$ssid" >> "$NMCLI_WIFI_SSIDS"
        done
    }
    basic_ssids() {
        write_ssids \
            '02:00:00:00:00:01' 'back\slash' \
            '02:00:00:00:00:02' 'my-net' \
            '02:00:00:00:00:03' 'abc\cdef' \
            '02:00:00:00:00:04' ''
    }
    export NMCLI_WIFI_LIST="$work/wifi-list" NMCLI_WIFI_SSIDS="$work/wifi-ssids" NMCLI_ACTIVE="$work/active" NMCLI_DEVICE_STATUS="$work/device-status" NMCLI_CALL_LOG="$work/nmcli-calls"
    export ROFI_STDIN_LOG="$work/rofi-stdin" ROFI_REPLY_FILE="$work/rofi-reply"
    mkdir -p "$TEMP_DIR"
    show_message() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    tr_wifi_scan_invalid="Invalid scan"; tr_wifi_scan_failed="Scan failed"; tr_wifi="Wi-Fi"; tr_not_available="N/A"
    assert_scan_rejected() {
        local label="$1"
        : > "$MSG_LOG"
        assert_command_status "$label" 1 perform_wifi_scan
        assert_equal "$label clears scan_labels" 0 "${#scan_labels[@]}"
        assert_equal "$label clears scan_ssids" 0 "${#scan_ssids[@]}"
        assert_equal "$label clears scan_securities" 0 "${#scan_securities[@]}"
        assert_equal "$label clears scan_active" 0 "${#scan_active[@]}"
        assert_fixed_count "$label reports invalid data" 1 "$tr_wifi_scan_invalid" "$MSG_LOG"
    }
    : > "$ROFI_REPLY_FILE"
    cat > "$NMCLI_DEVICE_STATUS" <<'ROWS'
wifi:wlp0s20f3
wifi-p2p:p2p-dev-wlp0s20f3
loopback:lo
bt:00:C3:0A:9E:69:4D
ethernet:eno0
ROWS
    test_install_stub validation/nmcli
    test_install_stub validation/rofi
    test_load_functions "$repo/modules/core.sh" escape_pango_text expand_newlines display_menu
    ROFI_NETWORK_MANAGER_THEME="test-theme"
    test_noop_spinner
    source "$repo/modules/lib.sh"
    source "$repo/modules/wifi.sh"
    test_load_functions "$repo/modules/ethernet.sh" find_active_ethernet_device menu_wired
    icon_close=CLOSE; icon_interface=IFACE; tr_scanning_networks=Scanning; tr_select_interface_prompt=Interface; tr_back=Back; DO_EXIT=false
    read_terse_fields "*:63:WPA2:Abu Fatima" 4 fields
    assert_equal "a plain row splits into four fields" "4" "${#fields[@]}"
    assert_equal "the free-text field stays whole" "Abu Fatima" "${fields[3]}"
    read_terse_fields "*:60:WPA2:my:net" 4 fields
    assert_equal "a colon inside the SSID stays in the last field" "my:net" "${fields[3]}"
    assert_equal "the fields before the name are exact" "*|60|WPA2" "${fields[0]}|${fields[1]}|${fields[2]}"
    read_terse_fields 'a\:b:c' 2 fields
    assert_equal "an escaped colon stays inside the first field" "a:b|c" "${fields[0]}|${fields[1]}"
    read_terse_fields 'a\\b:c' 2 fields
    assert_equal "an escaped backslash stays in the field" 'a\b|c' "${fields[0]}|${fields[1]}"
    read_terse_fields 'a\s:c' 2 fields
    assert_equal "an unknown escape is preserved" 'a\s|c' "${fields[0]}|${fields[1]}"
    if read_terse_fields 'a\' 1 fields; then trailing=accepted; else trailing=rejected; fi
    assert_equal "a trailing lone backslash is rejected" "rejected" "$trailing"
    if read_terse_fields "a:b" 3 fields; then short=accepted; else short=rejected; fi
    assert_equal "a row with too few separators is rejected" "rejected" "$short"
    read_terse_fields "uuid:type:" 3 fields
    assert_equal "an empty free-text field is kept" "" "${fields[2]}"
    for value in "${matrix[@]}"; do
        read_terse_fields "uuid:type:${value}" 3 fields
        assert_equal "the name survives the split [$value]" "$value" "${fields[2]}"
    done
    assert_equal "a newline name becomes one menu line" "Line Break" "$(single_line_text $'Line\nBreak')"
    assert_equal "a carriage return name becomes one menu line" "Line Break" "$(single_line_text $'Line\rBreak')"
    (
        local test_locale="${LC_ALL:-${LANG:-C}}"
        local short_text exactly_forty english_name arabic_name single_token shortened
        case "$test_locale" in
            *UTF-8*|*utf8*|*UTF8*) ;;
            *) test_locale=C.UTF-8 ;;
        esac
        export LC_ALL="$test_locale"
        short_text="Office VPN"
        exactly_forty="1234567890123456789012345678901234567890"
        english_name="Very Long Corporate VPN Profile Name For The Amsterdam Office 0123456789"
        arabic_name="اسم ملف تعريف شبكة خاصة طويل جدا للاختبار مع كلمات عربية متعددة"
        single_token="VPN_0123456789_ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz_0123456789"

        assert_equal "the menu message budget is 58 cells" "58" "$status_message_columns"
        assert_equal "short text is not shortened" "$short_text" "$(shorten_text "$short_text" 40)"
        assert_equal "a 40-character value is unchanged" "$exactly_forty" "$(shorten_text "$exactly_forty" 40)"
        shortened=$(shorten_text "$english_name" 40)
        assert_equal "a long English name cuts at a word boundary" "Very Long Corporate VPN Profile Name…" "$shortened"
        assert_equal "the English cut ends with a complete word" "Name…" "${shortened##* }"
        assert_equal "the English cut fits the limit" "within" "$([ "${#shortened}" -le 40 ] && printf 'within' || printf 'over')"
        shortened=$(shorten_text "$english_name" 35)
        assert_equal "the VPN name budget keeps the longest complete word" "Very Long Corporate VPN Profile…" "$shortened"
        assert_equal "the VPN name cut ends on Profile" "Profile…" "${shortened##* }"
        assert_equal "the VPN name cut fits the 35-cell budget" "within" "$([ "${#shortened}" -le 35 ] && printf 'within' || printf 'over')"
        shortened=$(shorten_text "$english_name" 48)
        assert_equal "a trailing short word is dropped from the cut" "Very Long Corporate VPN Profile Name…" "$shortened"
        assert_equal "a run of short words is dropped to the last content word" "Name…" "${shortened##* }"
        shortened=$(shorten_text "Alpha Beta Gamma VPN Delta" 21)
        assert_equal "a trailing uppercase acronym is kept" "Alpha Beta Gamma VPN…" "$shortened"
        assert_equal "the acronym cut fits the limit" "21" "${#shortened}"
        shortened=$(shorten_text "$arabic_name" 40)
        assert_equal "a long Arabic name cuts at a word boundary" "اسم ملف تعريف شبكة خاصة طويل…" "$shortened"
        assert_equal "the Arabic cut ends with a complete word" "طويل…" "${shortened##* }"
        assert_equal "the Arabic cut fits the limit" "within" "$([ "${#shortened}" -le 40 ] && printf 'within' || printf 'over')"
        case "$shortened" in
            *$'\xEF\xBF\xBD'*) test_fail "a shortened Arabic value has no replacement character" ;;
            *) test_pass "a shortened Arabic value has no replacement character" ;;
        esac
        shortened=$(shorten_text "$single_token" 40)
        assert_equal "a single unbroken token uses the character fallback" "${single_token:0:39}…" "$shortened"
        assert_equal "a single unbroken token still fits the limit" "40" "${#shortened}"
        assert_equal "a newline is flattened before shortening" "Line Break" "$(shorten_text $'Line\nBreak' 40)"
        assert_equal "a carriage return is flattened before shortening" "Line Break" "$(shorten_text $'Line\rBreak' 40)"
        assert_equal "an empty value stays empty" "" "$(shorten_text '' 40)"
    )
    while IFS=$'\x1f' read -r label value expected; do
        if is_valid_index "$value" 3; then actual=ok; else actual=bad; fi
        assert_equal "$label" "$expected" "$actual"
    done < "$TESTS_DIR/data/validation/index-cases.fixtures"
    : > "$ROFI_STDIN_LOG"
    printf '%s\n' 'back\slash' 'abc\cdef' 'line\nbreak' | display_menu 1 "Rows" > /dev/null
    assert_equal "rofi receives literal backslashes" "$(printf 'back\\slash\nabc\\cdef\nline\\nbreak')" "$(cat "$ROFI_STDIN_LOG")"
    : > "$ROFI_STDIN_LOG"
    printf '%s\n' '\c' 'tail' | display_menu 1 "Rows" > /dev/null
    assert_equal "a row starting with an escape does not truncate the list" "$(printf '\\c\ntail')" "$(cat "$ROFI_STDIN_LOG")"
    : > "$ROFI_STDIN_LOG"
    printf '%s\n' 'first' '' 'third' | display_menu 1 "Rows" > /dev/null
    assert_equal "an empty row in the middle is preserved" "$(printf 'first\n\nthird')" "$(cat "$ROFI_STDIN_LOG")"
    icon_wifi_low=LOW; icon_wifi_fair=FAIR; icon_wifi_medium=MED; icon_wifi_good=GOOD; icon_wifi_full=FULL
    icon_unlock=OPEN; icon_check=CHECK; icon_wifi_secure=SEC
    basic_scan=$(
        scan_row ' ' 15 WPA2 '02:00:00:00:00:01'
        scan_row '*' 60 WPA2 '02:00:00:00:00:02'
        scan_row ' ' 10 -- '02:00:00:00:00:03'
        scan_row ' ' 50 WPA2 '02:00:00:00:00:04'
    )
    basic_ssids
    printf '%s\n' "$basic_scan" > "$NMCLI_WIFI_LIST"
    printf '%s\n' 'uuid-1:802-11-wireless:wlan0' > "$NMCLI_ACTIVE"
    interface_to_use=wlan0
    : > "$NMCLI_CALL_LOG"
    perform_wifi_scan
    assert_fixed_count "the scan query is scoped to the selected interface" 1 \
        '--fields IN-USE,SIGNAL,SECURITY,BSSID device wifi list --rescan yes ifname wlan0' "$NMCLI_CALL_LOG"
    assert_fixed_count "each SSID lookup is scoped to the selected interface" 4 \
        'ifname wlan0 bssid' "$NMCLI_CALL_LOG"
    test_load_function "$repo/modules/core.sh" show_connection_details || return 1
    icon_wifi_full=FULL icon_address=ADDR icon_gateway=GW icon_on=ON icon_wireless=WIFI
    icon_devices=DEVICES icon_chip=CHIP icon_close=CLOSE icon_active_details=DETAILS
    tr_gathering_details=Gathering tr_ssid=SSID tr_ip_addr=IP tr_gateway=Gateway tr_signal_strength=Signal
    tr_speed=Speed tr_frequency=Frequency tr_channel_short=Channel tr_mac_addr=MAC tr_device=Device
    tr_connection_details_message=Details tr_back=Back
    : > "$NMCLI_CALL_LOG"
    show_connection_details my-net wlan1 >/dev/null
    assert_fixed_count "connection details read the same interface" 1 \
        'device wifi list ifname wlan1' "$NMCLI_CALL_LOG"
    assert_equal "the active row comes first" "my-net" "${scan_ssids[0]}"
    assert_equal "the other rows keep the nmcli order" 'back\slash' "${scan_ssids[1]}"
    assert_equal "a backslash sequence in a name is untouched" 'abc\cdef' "${scan_ssids[2]}"
    assert_equal "the valid scan keeps three visible networks" "3" "${#scan_ssids[@]}"
    assert_fixed_count "an empty SSID adds no menu row" 0 '<hidden>' <(printf '%s\n' "${scan_ssids[@]}")
    assert_equal "the active row is flagged" "*" "${scan_active[0]}"
    assert_equal "the other rows are not flagged" "" "${scan_active[1]}"
    assert_equal "the label carries the exact name" 'LOW SEC back\slash (15%)' "${scan_labels[1]}"
    assert_equal "an open network keeps the open icon" 'LOW OPEN abc\cdef (10%)' "${scan_labels[2]}"
    assert_equal "the signal icon follows the threshold" 'MED CHECK my-net (60%)' "${scan_labels[0]}"
    assert_equal "the active profile is found by type and device" "uuid-1" "$(find_active_wifi_uuid wlan0)"
    assert_equal "another device finds no active profile" "" "$(find_active_wifi_uuid wlan1)"
    write_ssids '02:00:00:00:00:05' 'Cafe:Network'
    scan_row ' ' 80 WPA2 '02:00:00:00:00:05' > "$NMCLI_WIFI_LIST"
    perform_wifi_scan; scan_command_status=$?
    assert_status "a colon SSID scan succeeds" "0" "$scan_command_status"
    assert_equal "a colon SSID stays one field" "Cafe:Network" "${scan_ssids[0]}"
    assert_equal "a colon SSID keeps its label" "GOOD SEC Cafe:Network (80%)" "${scan_labels[0]}"
    write_ssids '02:00:00:00:00:06' '<hidden>'
    scan_row ' ' 50 WPA2 '02:00:00:00:00:06' > "$NMCLI_WIFI_LIST"
    perform_wifi_scan; scan_command_status=$?
    assert_status "a literal <hidden> SSID scan succeeds" "0" "$scan_command_status"
    assert_equal "a literal <hidden> SSID stays a normal row" "<hidden>" "${scan_ssids[0]}"
    : > "$MSG_LOG"
    NMCLI_WIFI_LIST_RC=7 perform_wifi_scan; scan_command_status=$?
    assert_status "a failed scan command exits 1" "1" "$scan_command_status"
    assert_fixed_count "a failed scan command reports the command failure" 1 "$tr_wifi_scan_failed" "$MSG_LOG"
    assert_fixed_count "a failed scan command does not claim malformed data" 0 "$tr_wifi_scan_invalid" "$MSG_LOG"
    printf '%s\n' "$basic_scan" > "$NMCLI_WIFI_LIST"
    basic_ssids
    export NMCLI_ACTIVE_QUERY_RC=7
    find_active_wifi_uuid wlan0; active_failure_status=$?
    assert_status "a failed active query reports unknown state" "2" "$active_failure_status"
    wifi_active_ssid > /dev/null; active_ssid_status=$?
    assert_status "a failed active query makes the SSID unknown" "2" "$active_ssid_status"
    printf '%s\n' "$basic_scan" > "$NMCLI_WIFI_LIST"
    basic_ssids
    assert_command_status "a failed active query rejects the scan" 1 perform_wifi_scan
    assert_fixed_count "a failed active query reports unavailable" 1 "$tr_not_available" "$MSG_LOG"
    unset NMCLI_ACTIVE_QUERY_RC
    printf '%s\n' 'malformed' > "$NMCLI_ACTIVE"
    find_active_wifi_uuid wlan0; malformed_active_status=$?
    assert_status "a malformed active row reports unknown state" "2" "$malformed_active_status"
    printf '%s\n' 'uuid-1:802-11-wireless:wlan0' > "$NMCLI_ACTIVE"
    printf '%s\n' "$basic_scan" garbage > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "a malformed row rejects the whole scan"
    printf '%s\n' \
        "$(scan_row ' ' 60 WPA2 '02:00:00:00:0f:01')" \
        "$(scan_row ' ' 50 WPA2 '02:00:00:00:0f:02')" > "$NMCLI_WIFI_LIST"
    write_ssids '02:00:00:00:0f:02' 'real'
    perform_wifi_scan; scan_command_status=$?
    assert_status "a newline SSID is skipped without rejecting the scan" "0" "$scan_command_status"
    assert_equal "the valid network remains after a newline SSID" "real" "${scan_ssids[0]}"
    assert_equal "one network remains after a newline SSID" "1" "${#scan_ssids[@]}"
    assert_regex_count "no forged SSID reaches scan_ssids" 0 'forged' <(printf '%s\n' "${scan_ssids[@]}")
    printf '%s\n' "$(scan_row ' ' 60 WPA2 '02:00:00:00:0f:03')" > "$NMCLI_WIFI_LIST"
    perform_wifi_scan; scan_command_status=$?
    assert_status "a trailing newline SSID is skipped" "0" "$scan_command_status"
    assert_equal "a trailing newline SSID adds no row" "0" "${#scan_ssids[@]}"
    assert_regex_count "the trimmed name never reaches scan_ssids" 0 'trailing' <(printf '%s\n' "${scan_ssids[@]}")
    printf '%s\n' "$(scan_row ' ' 60 WPA2 '02:00:00:00:0f:04')" > "$NMCLI_WIFI_LIST"
    write_ssids '02:00:00:00:0f:04' 'real'
    : > "$MSG_LOG"
    NMCLI_WIFI_SSID_RC=7 perform_wifi_scan; scan_command_status=$?
    assert_status "a failed SSID query exits 1" "1" "$scan_command_status"
    assert_fixed_count "a failed SSID query reports the command failure" 1 "$tr_wifi_scan_failed" "$MSG_LOG"
    assert_fixed_count "a failed SSID query does not claim malformed data" 0 "$tr_wifi_scan_invalid" "$MSG_LOG"
    printf '%s\n' \
        "$(scan_row ' ' 60 WPA2 '02:00:00:00:0f:05')" \
        "$(scan_row ' ' 50 WPA2 '02:00:00:00:0f:06')" > "$NMCLI_WIFI_LIST"
    write_ssids '02:00:00:00:0f:05' 'first'
    : > "$MSG_LOG"
    NMCLI_WIFI_SSID_FAIL_BSSID='02:00:00:00:0f:06' perform_wifi_scan; scan_command_status=$?
    assert_status "a mid-scan SSID failure exits 1" "1" "$scan_command_status"
    assert_equal "a mid-scan SSID failure clears labels" "0" "${#scan_labels[@]}"
    assert_equal "a mid-scan SSID failure clears SSIDs" "0" "${#scan_ssids[@]}"
    assert_equal "a mid-scan SSID failure clears securities" "0" "${#scan_securities[@]}"
    assert_equal "a mid-scan SSID failure clears active flags" "0" "${#scan_active[@]}"
    assert_fixed_count "a mid-scan SSID failure reports the command failure" 1 "$tr_wifi_scan_failed" "$MSG_LOG"
    {
        scan_row ' ' 60 WPA2 '02:00:00:00:02:01'
        scan_row ' ' 70 -- '02:00:00:00:02:01'
    } > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "a duplicate BSSID with conflicting security rejects the whole scan"
    {
        scan_row ' ' 60 WPA2 '02:00:00:00:02:01'
        scan_row ' ' 70 WPA2 '02:00:00:00:02:01'
    } > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "two inactive duplicate BSSID rows reject the whole scan"
    {
        scan_row '*' 60 WPA2 '02:00:00:00:02:01'
        scan_row '*' 70 WPA2 '02:00:00:00:02:01'
    } > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "two active duplicate BSSID rows reject the whole scan"
    {
        scan_row ' ' 60 WPA2 '02:00:00:00:02:01'
        scan_row '*' 70 WPA2 '02:00:00:00:02:01'
        scan_row ' ' 80 WPA2 '02:00:00:00:02:01'
    } > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "three duplicate BSSID rows reject the whole scan"

    printf '%s\n' 'uuid-1:802-11-wireless:wlan0' > "$NMCLI_ACTIVE"
    write_ssids '02:00:00:00:02:01' 'my-net'
    for duplicate_order in inactive-first active-first; do
        if [ "$duplicate_order" = inactive-first ]; then
            {
                scan_row ' ' 50 WPA2 '02:00:00:00:02:01'
                scan_row '*' 70 WPA2 '02:00:00:00:02:01'
            } > "$NMCLI_WIFI_LIST"
        else
            {
                scan_row '*' 70 WPA2 '02:00:00:00:02:01'
                scan_row ' ' 50 WPA2 '02:00:00:00:02:01'
            } > "$NMCLI_WIFI_LIST"
        fi
        perform_wifi_scan
        duplicate_status=$?
        assert_status "$duplicate_order duplicate rows with one active identity are accepted" "0" "$duplicate_status"
        assert_equal "$duplicate_order duplicate rows produce one network" "1" "${#scan_ssids[@]}"
        assert_equal "$duplicate_order duplicate rows keep the SSID" "my-net" "${scan_ssids[0]}"
        assert_equal "$duplicate_order duplicate rows keep the active state" "*" "${scan_active[0]}"
        assert_equal "$duplicate_order duplicate rows keep the active label" 'GOOD CHECK my-net (70%)' "${scan_labels[0]}"
    done
    write_ssids '02:00:00:00:02:01' 'my-net' '02:00:00:00:02:03' 'other-net'
    {
        scan_row ' ' 50 WPA2 '02:00:00:00:02:01'
        scan_row '*' 70 WPA2 '02:00:00:00:02:01'
        scan_row ' ' 10 -- '02:00:00:00:02:03'
    } > "$NMCLI_WIFI_LIST"
    perform_wifi_scan
    duplicate_pairs_status=$?
    assert_status "a duplicate pair next to another network is accepted" "0" "$duplicate_pairs_status"
    assert_equal "a duplicate pair produces one network plus its neighbor" "2" "${#scan_ssids[@]}"
    assert_equal "a duplicate pair keeps the active network first" "my-net|other-net" "$(paste -sd'|' <(printf '%s\n' "${scan_ssids[@]}"))"
    assert_equal "a duplicate pair keeps both active states" "*|" "$(paste -sd'|' <(printf '%s\n' "${scan_active[@]}"))"
    assert_equal "a duplicate pair keeps the active label and row order" 'GOOD CHECK my-net (70%)|LOW OPEN other-net (10%)' \
        "$(paste -sd'|' <(printf '%s\n' "${scan_labels[@]}"))"
    : > "$NMCLI_ACTIVE"
    scan_row ' ' 60 WPA2 'not-a-bssid' > "$NMCLI_WIFI_LIST"
    assert_scan_rejected "a malformed BSSID rejects the whole scan"
    : > "$NMCLI_ACTIVE"
    assert_command_status "no active profile returns failure" 1 find_active_wifi_uuid
    while IFS=$'\x1f' read -r row label expected; do
        IFS=: read -r in_use signal security ssid bssid <<< "$row"
        security_rows+=("$(scan_row "$in_use" "$signal" "$security" "$bssid")")
        security_labels+=("$label")
        security_expected+=("$expected")
        security_ssids+=("$bssid" "$ssid")
    done < "$TESTS_DIR/data/validation/security-scan.fixtures"
    printf '%s\n' "${security_rows[@]}" > "$NMCLI_WIFI_LIST"
    write_ssids "${security_ssids[@]}"
    perform_wifi_scan
    for value in "${!security_labels[@]}"; do assert_equal "${security_labels[$value]}" "${security_expected[$value]}" "${scan_labels[$value]}"; done
    printf '%s\n' "$basic_scan" > "$NMCLI_WIFI_LIST"
    basic_ssids
    scan_ssids=('a:1' 'b\c'); scan_securities=('WPA2' '--')
    find_wifi_profile_uuid() { printf 'uuid-%s\n' "$1"; }
    connect_connection_profile() { printf '%s|%s\n' "$1" "$2" >> "$CONNECT_LOG"; }
    prompt_wifi_credentials() { return 1; }
    : > "$CONNECT_LOG"
    connect_wifi 1
    assert_equal "the index resolves the stored profile and SSID" 'uuid-b\c|b\c' "$(cat "$CONNECT_LOG")"
    find_wifi_profile_uuid() { return 1; }
    : > "$CONNECT_LOG"
    connect_wifi 0
    assert_equal "a network with no stored profile is not activated" "0" "$(test_count_lines "$CONNECT_LOG")"
    devices_of() { nmcli_devices_by_type "$1" | paste -sd'|'; }
    assert_equal "the Wi-Fi query skips the P2P device" "wlp0s20f3" "$(devices_of '^wifi$')"
    assert_equal "the Ethernet query takes only the Ethernet device" "eno0" "$(devices_of '^(ethernet|802-3-ethernet)$')"
    assert_equal "a device name keeps its colons" "00:C3:0A:9E:69:4D" "$(devices_of '^bt$')"
    assert_equal "an absent type finds no device" "" "$(devices_of '^modem$')"
    printf '%s\n' 'garbage' >> "$NMCLI_DEVICE_STATUS"
    nmcli_devices_by_type '^wifi$' > "$work/device-list"; device_status=$?
    assert_status "a malformed device row fails the whole query" "2" "$device_status"
    assert_empty_file "a failed device query prints no devices" "$work/device-list"
    interface_to_use=wlan0
    reset_menu() { printf '%s\n' "$1" > "$ROFI_REPLY_FILE"; }
    run_interface_menu() { reset_menu "$@"; select_interface; }
    : > "$ROFI_STDIN_LOG"
    run_interface_menu 1
    assert_equal "each adapter is offered under its full name" "IFACE  wlan0|IFACE  eth0|CLOSE Back" "$(paste -sd'|' "$ROFI_STDIN_LOG")"
    run_interface_menu 1
    assert_equal "row 1 selects eth0" "eth0" "$interface_to_use"
    run_interface_menu 2
    assert_equal "the Back row keeps the current interface" "eth0" "$interface_to_use"
    run_interface_menu "x"
    assert_equal "a word keeps the current interface" "eth0" "$interface_to_use"
    wired_device() { find_active_ethernet_device || printf 'none\n'; }
    while IFS=$'\x1f' read -r label row expected; do
        printf '%s\n' "$row" > "$NMCLI_ACTIVE"
        assert_equal "$label" "$expected" "$(wired_device)"
    done < "$TESTS_DIR/data/validation/wired-types.fixtures"
    export NMCLI_ACTIVE_QUERY_RC=7
    find_active_ethernet_device; wired_failure_status=$?
    assert_status "a failed wired query reports unknown state" "2" "$wired_failure_status"
    ethernet_interfaces=(eth0)
    icon_ethernet=ETH icon_close=CLOSE icon_connect_wired=CONNECT icon_config=CONFIG
    tr_status_message="Status:" tr_status_connected=Connected tr_status_disconnected=Disconnected
    tr_connect_wired=Connect tr_manage_wired_connections=Manage tr_back=Back wired_menu_prompt=Wired
    : > "$MSG_LOG"
    : > "$ROFI_STDIN_LOG"
    : > "$ROFI_REPLY_FILE"
    menu_wired
    assert_fixed_count "a failed wired query is reported as unavailable" 1 "$tr_not_available" "$MSG_LOG"
    assert_empty_file "a failed wired query opens no menu" "$ROFI_STDIN_LOG"
    unset NMCLI_ACTIVE_QUERY_RC
    interfaces_query_failed=yes
    : > "$MSG_LOG"
    : > "$ROFI_STDIN_LOG"
    : > "$ROFI_REPLY_FILE"
    menu_wired
    assert_fixed_count "a failed device query is reported in the wired menu" 1 "$tr_not_available" "$MSG_LOG"
    assert_empty_file "a failed device query opens no wired menu" "$ROFI_STDIN_LOG"
    interfaces_query_failed=no
    local WIRED_MESG_LOG="$work/wired-mesg"
    display_menu() {
        local prompt="$2" mesg=""
        shift 3 2>/dev/null || shift $#
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --mesg) mesg="${2:-}"; shift 2 2>/dev/null || shift $# ;;
                *) shift ;;
            esac
        done
        printf '%s|%s\n' "$prompt" "$mesg" >> "$WIRED_MESG_LOG"
        cat >/dev/null
        cat "$ROFI_REPLY_FILE"
    }
    printf '%s\n' 'uuid-eth:802-3-ethernet:eth0' > "$NMCLI_ACTIVE"
    reset_menu "$icon_close $tr_back"
    : > "$WIRED_MESG_LOG"
    menu_wired
    assert_literal_line_substring "the wired status names the connected device without an icon" "Wired|$tr_status_message $tr_status_connected (eth0)" "$WIRED_MESG_LOG"
    : > "$NMCLI_ACTIVE"
    reset_menu "$icon_close $tr_back"
    : > "$WIRED_MESG_LOG"
    menu_wired
    assert_literal_line_substring "the wired status reports a disconnected link without an icon" "Wired|$tr_status_message $tr_status_disconnected" "$WIRED_MESG_LOG"
}

test_domain_run "$@"
