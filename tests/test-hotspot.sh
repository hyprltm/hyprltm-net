#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare hotspot-flow hotspot-menu hotspot-dialog

eq() { assert_equal "$@"; }
has() { assert_fixed_count "$1" 1 "$2" "$3"; }
no() { assert_fixed_count "$1" 0 "$2" "$3"; }
rows() { assert_regex_count "$@"; }
empty() { assert_empty_file "$@"; }
contains() { assert_literal_line_substring "$@"; }
next_count() { test_increment "$1"; cat "$1"; }
menu_setup() { mkdir -p "$MENU_DIR"; menu_reset; }
menu_reset() {
    test_reset_files "$MENU_LOG" "$MENU_QUEUE"; rm -f "$MENU_DIR"/call*
    printf '0\n' > "$MENU_COUNT"; test_queue_init "$MENU_QUEUE"; test_queue_append "$MENU_QUEUE" "$@"
}
menu_capture() {
    local rows_text number; rows_text=$(cat); number=$(next_count "$MENU_COUNT")
    printf '%s\n' "$rows_text" > "$MENU_DIR/call$number"; printf '%s\n' "$1" >> "$MENU_LOG"; MENU_ROWS="$rows_text"
}
menu_reply() { test_queue_next "$MENU_QUEUE" 2>/dev/null || true; }
answer_once() {
    local count_file="$1" value="$2" seen; seen=$(next_count "$count_file")
    if [ "$seen" -eq 1 ]; then printf '%s\n' "$value"; else printf '\n'; fi
}

test_case_hotspot_flow() {
    source "$REPO_DIR/modules/lib.sh"; test_load_ui_fixture
    icon_on=ON icon_off=OFF icon_password=PW
    icon_check=CHK icon_hotspot=HOT icon_wifi_open=WO icon_wifi_disable=WD icon_warning=WARN
    local NMCLI_LOG="$TEST_WORK/nmcli" MSG_LOG="$TEST_WORK/message" WARN_LOG="$TEST_WORK/warning"
    local SUCCESS_LOG="$TEST_WORK/success" NOTIFY_LOG="$TEST_WORK/notify" QR_TYPE_LOG="$TEST_WORK/qr-type"
    local MENU_LOG="$TEST_WORK/menu" MENU_DIR="$TEST_WORK/calls" MENU_COUNT="$TEST_WORK/counter" MENU_QUEUE="$TEST_WORK/replies"
    local SSID_COUNT="$TEST_WORK/ssid-count" PASSWORD_COUNT="$TEST_WORK/password-count" CHANNEL_COUNT="$TEST_WORK/channel-count"
    menu_setup; test_reset_files "$NMCLI_LOG" "$MSG_LOG" "$WARN_LOG" "$SUCCESS_LOG" "$NOTIFY_LOG" "$QR_TYPE_LOG" \
        "$SSID_COUNT" "$PASSWORD_COUNT" "$CHANNEL_COUNT"
    printf '0\n' > "$SSID_COUNT"; printf '0\n' > "$PASSWORD_COUNT"; printf '0\n' > "$CHANNEL_COUNT"
    tr_hotspot_message="Create Hotspot" tr_hotspot_ssid_prompt="Enter Hotspot SSID:"
    tr_hotspot_password_prompt="Enter Hotspot Password:" tr_hotspot_creating="Creating Hotspot..."
    tr_hotspot_starting="Starting Hotspot..." tr_hotspot_stopping="Stopping Hotspot..."
    tr_hotspot_success="Hotspot created successfully!" tr_hotspot_error="Failed to create hotspot." tr_ssid="SSID"
    tr_hotspot_no_dnsmasq="Missing dnsmasq" tr_hotspot_ssid_length="Network name must be 1 to 32 octets."
    tr_hotspot_password_length="Password must be 8 to 63 ASCII characters, or 64 hexadecimal digits."
    tr_hotspot_active="Active:" tr_hotspot_status_label="Wi-Fi Hotspot" tr_status_disabled="Disabled"
    tr_status_message="Status:" tr_hotspot_broadcasting="Broadcasting"
    tr_wifi_disconnect_title="Disconnect Wi-Fi" tr_hotspot_disconnect_msg="This disconnects the current Wi-Fi."
    tr_disconnecting_wifi="Disconnecting Wi-Fi..." tr_hotspot_menu_prompt="Hotspot Manager"
    tr_manage_saved_hotspots="Manage saved hotspots" tr_create_hotspot="Create Hotspot"
    tr_hotspot_created="Hotspot Created" tr_cancel="Cancel" tr_back=""
    tr_hotspot_security_prompt="Select the hotspot security:" tr_hotspot_security_wpa2="WPA2 Personal"
    tr_hotspot_security_wpa3="WPA3 Personal" tr_hotspot_security_open="Open network (no password)"
    tr_hotspot_open_warning_title="Open Hotspot"
    tr_hotspot_open_warning_msg="Anyone nearby can join an open network and read its traffic."
    tr_hotspot_band_prompt="Select the hotspot band:" tr_hotspot_band_auto="Automatic"
    tr_hotspot_band_2ghz="2.4 GHz" tr_hotspot_band_5ghz="5 GHz" tr_hotspot_channel_prompt="Channel (empty for automatic):"
    tr_hotspot_channel_invalid="Channel must be 1 to 14 on 2.4 GHz or 32 to 177 on 5 GHz."
    tr_hotspot_channel_auto="Automatic" tr_hotspot_security_label="Security:"
    tr_hotspot_band_label="Band:" tr_hotspot_channel_label="Channel:"
    tr_hotspot_not_running="The access point did not come up. The profile was removed."
    tr_hotspot_not_access_point="Not an access point profile."
    tr_not_available="N/A"
    interface_to_use="wlan0"; wifi_interfaces=(wlan0)
    ACTIVE_ROW=""; WARN_REPLY=0; BAND_2GHZ=yes; BAND_5GHZ=yes; CREATED_MODE=ap
    ACTIVATE_STATUS=0; ADD_STATUS=0; DELETE_OLD_STATUS=0; UUID_BY_ID_STATUS=0; RENAME_STATUS=0
    DELETE_NEW_STATUS=0; CONNECTION_ACTIVE=yes; REPLY_SSID=""; REPLY_SECURITY=0; REPLY_BAND=0; REPLY_CHANNEL=""; REPLY_MENU=""
    local fixture_psk short_fixture; fixture_psk=$(printf 'fixture%.0s' {1..3})value; short_fixture=$(printf 'x%.0s' {1..7})
    REPLY_PASSWORD="$fixture_psk"

    display_menu() {
        local form="$1" prompt="$2" flags="" mesg=""; shift 3 2>/dev/null || shift $#
        while [ "$#" -gt 0 ]; do
            case "$1" in --mesg) mesg="${2:-}"; shift 2 2>/dev/null || shift $# ;; *) flags+="${flags:+ }$1"; shift ;; esac
        done
        menu_capture "CALL $form|$prompt|$flags|$mesg"
        case "$prompt" in
            "$tr_hotspot_ssid_prompt") answer_once "$SSID_COUNT" "$REPLY_SSID" ;;
            "$tr_hotspot_security_prompt") printf '%s\n' "$REPLY_SECURITY" ;;
            "$tr_hotspot_password_prompt") answer_once "$PASSWORD_COUNT" "$REPLY_PASSWORD" ;;
            "$tr_hotspot_band_prompt") printf '%s\n' "$REPLY_BAND" ;;
            "$tr_hotspot_channel_prompt") answer_once "$CHANNEL_COUNT" "$REPLY_CHANNEL" ;;
            "$tr_hotspot_menu_prompt") printf '%s\n' "$REPLY_MENU" ;;
            *) printf '\n' ;;
        esac
    }
    show_warning_dialog() { printf '%s\n' "$*" >> "$WARN_LOG"; return "$WARN_REPLY"; }
    show_message() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    show_success_dialog() { printf 'text-only\n%s\n' "$*" >> "$SUCCESS_LOG"; }
    wifi_qr_encode() {
        local security_type
        security_type=$(wifi_qr_security_type "$2") || return 1
        printf '%s\n' "$security_type" >> "$QR_TYPE_LOG"
        [ "${QR_ENCODE_STATUS:-0}" -eq 0 ] || return "$QR_ENCODE_STATUS"
        QR_FILE="$TEST_WORK/qr.png"; : > "$QR_FILE"; return 0
    }
    prepare_hotspot_dialog_theme() { HOTSPOT_DIALOG_THEME_FILE="$TEST_WORK/hotspot-dialog.rasi"; HOTSPOT_DIALOG_THEME_ARGS=(-theme "$HOTSPOT_DIALOG_THEME_FILE"); return 0; }
    show_hotspot_success() {
        local qr_file="$1" ssid="$2" key_mgmt="$3" security_label="$4" band_label="$5" channel_label="$6"
        printf '%s\n' "$tr_hotspot_success" "$qr_file" "SSID: $ssid" "Security: $security_label" \
            "Band: $band_label" "Channel: $channel_label" >> "$SUCCESS_LOG"
    }
    show_error_dialog() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    send_notification() { printf '%s|%s|%s|%s\n' "$1" "$2" "${3:-}" "${4:-}" >> "$NOTIFY_LOG"; }
    test_noop_spinner; dnsmasq() { :; }
    find_hotspot_profile_uuid() { [ "${LOOKUP_STATUS:-0}" -eq 0 ] || return "$LOOKUP_STATUS"; [ -f "$TEST_WORK/profile-uuid" ] && cat "$TEST_WORK/profile-uuid"; }
    nmcli_activate_with_secret() {
        printf 'activate %s %s %s\n' "$1" "$2" "$3" >> "$NMCLI_LOG"
        [ "$ACTIVATE_STATUS" = 0 ] && return 0; printf 'Error: activation failed\n'; return 1
    }
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"
        case "$*" in
            "--colors no --escape yes --terse --fields UUID,TYPE,DEVICE connection show --active") [ -n "$ACTIVE_ROW" ] && printf '%s\n' "$ACTIVE_ROW" ;;
            "--colors no --escape no --terse --fields UUID connection show --active") [ "$CONNECTION_ACTIVE" = yes ] && printf 'uuid-new\n' ;;
            "-e no -g connection.uuid connection show id "*) [ "$UUID_BY_ID_STATUS" = 0 ] || return 1; printf 'uuid-new\n' ;;
            "-e no -t -f 802-11-wireless.ssid,802-11-wireless.mode connection show uuid-new") printf '802-11-wireless.ssid:%s\n802-11-wireless.mode:%s\n' "$REPLY_SSID" "$CREATED_MODE" ;;
            "-e no -g 802-11-wireless.ssid connection show uuid-new") printf '%s\n' "$REPLY_SSID" ;;
            "-t -g WIFI-PROPERTIES.2GHZ device show wlan0") printf '%s\n' "$BAND_2GHZ" ;;
            "-t -g WIFI-PROPERTIES.5GHZ device show wlan0") printf '%s\n' "$BAND_5GHZ" ;;
            "connection add "*) if [ "$ADD_STATUS" = 0 ]; then printf 'uuid-new\n' > "$TEST_WORK/profile-uuid"; printf 'uuid-new\n'; elif [ "$ADD_STATUS" = empty ]; then :; else printf 'Error: add failed\n'; return 1; fi ;;
            "connection modify uuid uuid-new connection.id "*) [ "$RENAME_STATUS" = 0 ] || { printf 'Error: rename failed\n'; return 1; } ;;
            "-e no -g 802-11-wireless.mode connection show uuid-new") [ "${MODE_QUERY_RC:-0}" -eq 0 ] || return "$MODE_QUERY_RC"; printf '%s\n' "$CREATED_MODE" ;;
            "--wait 15 connection up uuid uuid-new"|"connection up uuid uuid-new") [ "$ACTIVATE_STATUS" = 0 ] && return 0; printf 'Error: activation failed\n'; return 1 ;;
            "-e no -t -f 802-11-wireless.ssid,802-11-wireless.mode connection show uuid-h1") printf '802-11-wireless.ssid:%s\n802-11-wireless.mode:ap\n' "${ACTIVE_SPOT_SSID:-MySpot}" ;;
            "-e no -g 802-11-wireless.mode connection show uuid-h1") printf 'ap\n' ;;
            "-e no -g 802-11-wireless.ssid connection show uuid-h1") printf '%s\n' "${ACTIVE_SPOT_SSID:-MySpot}" ;;
            "connection delete uuid uuid-new"|"connection delete id "*) [ "$DELETE_NEW_STATUS" = 0 ] || { printf 'Error: cleanup failed\n'; return 1; } ;;
            "connection delete uuid uuid-old") [ "$DELETE_OLD_STATUS" = 0 ] || { printf 'Error: old profile deletion failed\n'; return 1; } ;;
        esac; return 0
    }
    detect_capabilities
    test_load_functions "$REPO_DIR/modules/core.sh" trim_text ask_valid_ssid wifi_qr_security_type
    test_load_functions "$REPO_DIR/modules/wifi.sh" find_active_wifi_uuid wifi_mode_has_secret wifi_secret_property wifi_profile_activate
    test_load_functions "$REPO_DIR/modules/hotspot.sh" hotspot_security_mode hotspot_security_label hotspot_device_supports_band \
        hotspot_band_choice hotspot_channel_valid hotspot_profile_add create_hotspot menu_hotspot hotspot_restore_station
    temporary_connection_id() { printf '%s-temp\n' "$1"; }
    reset() {
        REPLY_SSID="$1"; REPLY_SECURITY="${2-0}"; REPLY_PASSWORD="${3-$fixture_psk}"; REPLY_BAND="${4-0}"; REPLY_CHANNEL="${5-}"
        test_reset_files "$NMCLI_LOG" "$MSG_LOG" "$WARN_LOG" "$SUCCESS_LOG" "$NOTIFY_LOG" "$QR_TYPE_LOG"; rm -f "$TEST_WORK/profile-uuid"
        menu_reset; printf '0\n' > "$SSID_COUNT"; printf '0\n' > "$PASSWORD_COUNT"; printf '0\n' > "$CHANNEL_COUNT"
        ACTIVE_ROW=""; WARN_REPLY=0; REPLY_MENU=""; BAND_2GHZ=yes; BAND_5GHZ=yes; CREATED_MODE=ap
        ACTIVATE_STATUS=0; ADD_STATUS=0; CONNECTION_ACTIVE=yes; DELETE_OLD_STATUS=0; UUID_BY_ID_STATUS=0; RENAME_STATUS=0; DELETE_NEW_STATUS=0
        LOOKUP_STATUS=0; MODE_QUERY_RC=0; QR_ENCODE_STATUS=0
        _wifi_profile_modes=()
    }
    add_count() { grep 'connection add' "$NMCLI_LOG" | grep -c -- "$1"; }
    run_preflight() {
        local scenario="$1" ssid="$2" security="$3" password="$4" active="$5"
        [ "$ssid" != LONG ] || ssid=$(printf 'A%.0s' {1..33}); [ "$password" != SHORT ] || password="$short_fixture"; [ "$password" != EMPTY ] || password=""
        reset "$ssid" "$security" "$password"; [ "$active" != HOME ] || ACTIVE_ROW="Home:802-11-wireless:wlan0"
        create_hotspot
        case "$scenario" in
            cancel-ssid) no "cancelling the SSID prompt never warns" . "$WARN_LOG"; no "cancelling the SSID prompt never disconnects" 'device disconnect' "$NMCLI_LOG" ;;
            long-ssid) contains "an SSID over 32 octets is refused" "$tr_hotspot_ssid_length" "$MSG_LOG"
                no "an over-long SSID is rejected before the security prompt" "|$tr_hotspot_security_prompt|" "$MENU_LOG"
                no "an over-long SSID never disconnects" 'device disconnect' "$NMCLI_LOG" ;;
            cancel-security) no "cancelling the security menu never warns" . "$WARN_LOG"
                no "cancelling the security menu asks for no password" "|$tr_hotspot_password_prompt|" "$MENU_LOG"
                no "cancelling the security menu creates no profile" 'connection add' "$NMCLI_LOG"
                no "cancelling the security menu never disconnects" 'device disconnect' "$NMCLI_LOG" ;;
            short-password) contains "a short password is refused" "$tr_hotspot_password_length" "$MSG_LOG"
                no "a short password is rejected before the warning" . "$WARN_LOG"; no "a short password never disconnects" 'device disconnect' "$NMCLI_LOG"
                no "a short password creates no profile" 'connection add' "$NMCLI_LOG" ;;
            cancel-password) no "cancelling the password prompt keeps the link up" 'device disconnect' "$NMCLI_LOG"
                no "cancelling the password prompt never warns" . "$WARN_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario ssid security password active; do
        run_preflight "$scenario" "$ssid" "$security" "$password" "$active"
    done < "$TESTS_DIR/data/hotspot/preflight.txt"

    reset MySpot 2; create_hotspot
    has "an open hotspot warns once" 'Open Hotspot' "$WARN_LOG"
    has "the open hotspot warning begins with the open Wi-Fi glyph" \
        "$icon_wifi_open $tr_hotspot_open_warning_title" "$WARN_LOG"
    no "the open hotspot warning does not use the warning glyph" "$icon_warning" "$WARN_LOG"
    no "an open hotspot asks for no password" "|$tr_hotspot_password_prompt|" "$MENU_LOG"
    eq "an open profile has no key management" 0 "$(add_count wifi-sec)"
    contains "an open hotspot activates without a passwd file" 'connection up uuid uuid-new' "$NMCLI_LOG"
    rows "an open hotspot passes no secret to activation" 0 '^activate ' "$NMCLI_LOG"
    contains "an open hotspot reports its security" 'Security: Open network (no password)' "$SUCCESS_LOG"
    has "an open hotspot reaches the two-column dialog" "$TEST_WORK/qr.png" "$SUCCESS_LOG"
    has "an open hotspot is encoded as nopass" nopass "$QR_TYPE_LOG"
    no "an open hotspot avoids the text-only dialog" text-only "$SUCCESS_LOG"
    reset MySpot 2; WARN_REPLY=1; create_hotspot
    no "declining the open warning keeps the link up" 'device disconnect' "$NMCLI_LOG"
    no "declining the open warning creates no profile" 'connection add' "$NMCLI_LOG"
    no "declining the open warning ends before the band prompt" "|$tr_hotspot_band_prompt|" "$MENU_LOG"

    local ssid32; ssid32=$(printf 'A%.0s' {1..32}); reset "$ssid32" 0; create_hotspot
    contains "a 32 octet SSID is accepted" "con-name $ssid32-temp ssid $ssid32" "$NMCLI_LOG"
    contains "the WPA2 profile uses wpa-psk" 'wifi-sec.key-mgmt wpa-psk' "$NMCLI_LOG"
    eq "WPA2 sets no PMF" 0 "$(add_count 'wifi-sec.pmf')"
    contains "the psk reaches the profile through the passwd file" "activate uuid-new 802-11-wireless-security.psk $fixture_psk" "$NMCLI_LOG"
    eq "the automatic band sets no band" 0 "$(add_count 'wifi.band')"; eq "the automatic band sets no channel" 0 "$(add_count 'wifi.channel')"
    contains "the success dialog names the SSID" "SSID: $ssid32" "$SUCCESS_LOG"
    contains "the success dialog names the security" 'Security: WPA2 Personal' "$SUCCESS_LOG"
    contains "the success dialog names the automatic band" 'Band: Automatic' "$SUCCESS_LOG"
    contains "the success dialog names the automatic channel" 'Channel: Automatic' "$SUCCESS_LOG"
    no "the success dialog hides the password" "$fixture_psk" "$SUCCESS_LOG"; no "the notification hides the password" "$fixture_psk" "$NOTIFY_LOG"
    rows "the hotspot notification body breaks before the SSID" 1 "^SSID: $ssid32[|]normal[|]no$" "$NOTIFY_LOG"
    no "the hotspot notification carries no literal backslash-n" '\n' "$NOTIFY_LOG"
    assert_fixed_count "a created hotspot notification suppresses the fallback" 1 '|normal|no' "$NOTIFY_LOG"
    eq "the password never enters the connection add arguments" 0 "$(add_count "$fixture_psk")"
    no "no hotspot prompt arrives with a pre-filled value" '-filter' "$MENU_LOG"
    eq "the profile is created in access point mode" 1 "$(add_count 'wifi.mode ap')"
    reset MySpot 1; create_hotspot
    contains "the WPA3 profile uses sae" 'wifi-sec.key-mgmt sae' "$NMCLI_LOG"; contains "the WPA3 profile requires PMF" 'wifi-sec.pmf 3' "$NMCLI_LOG"
    contains "the WPA3 success names the security" 'Security: WPA3 Personal' "$SUCCESS_LOG"
    contains "the WPA3 psk reaches the profile through the passwd file" "activate uuid-new 802-11-wireless-security.psk $fixture_psk" "$NMCLI_LOG"
    local sae_64; sae_64=$(printf 'p%.0s' {1..64}); reset MySpot 1 "$sae_64"; create_hotspot
    contains "a 64 character WPA3 passphrase is accepted" "activate uuid-new 802-11-wireless-security.psk $sae_64" "$NMCLI_LOG"
    no "a 64 character WPA3 passphrase is not refused" 'Password must be' "$MSG_LOG"
    reset MySpot 0 "$(printf 'p%.0s' {1..64})"; create_hotspot
    contains "a 64 character non-hex password is refused" 'Password must be 8 to 63 ASCII characters' "$MSG_LOG"
    local hex_64; hex_64=$(printf '0123456789abcdef%.0s' {1..4}); reset MySpot 0 "$hex_64"; create_hotspot
    contains "a 64 digit hexadecimal key is accepted" "activate uuid-new 802-11-wireless-security.psk ${hex_64:0:16}" "$NMCLI_LOG"

    reset MySpot 0 "$fixture_psk" 2 36; create_hotspot
    contains "a 5 GHz hotspot uses band a" 'wifi.band a' "$NMCLI_LOG"; contains "the chosen channel reaches the profile" 'wifi.channel 36' "$NMCLI_LOG"
    contains "the success dialog names the 5 GHz band" 'Band: 5 GHz' "$SUCCESS_LOG"; contains "the success dialog names the channel" 'Channel: 36' "$SUCCESS_LOG"
    reset MySpot 0 "$fixture_psk" 1 ""; create_hotspot
    contains "a 2.4 GHz hotspot uses band bg" 'wifi.band bg' "$NMCLI_LOG"; eq "an empty channel stays automatic" 0 "$(add_count 'wifi.channel')"
    contains "the success dialog names the 2.4 GHz band" 'Band: 2.4 GHz' "$SUCCESS_LOG"
    reset MySpot 0 "$fixture_psk" 1 ' 6 '; create_hotspot; contains "a padded channel is trimmed" 'wifi.channel 6' "$NMCLI_LOG"
    reset MySpot 0 "$fixture_psk" 1 40; ACTIVE_ROW="Home:802-11-wireless:wlan0"; create_hotspot
    contains "a channel outside the 2.4 GHz range is refused" 'Channel must be 1 to 14' "$MSG_LOG"
    eq "an invalid channel asks again" 2 "$(grep -c "|$tr_hotspot_channel_prompt|" "$MENU_LOG")"
    no "an invalid channel never disconnects" 'device disconnect' "$NMCLI_LOG"; no "an invalid channel creates no profile" 'connection add' "$NMCLI_LOG"
    reset MySpot 0 "$fixture_psk" 1 abc; create_hotspot; contains "a non-numeric channel is refused" 'Channel must be 1 to 14' "$MSG_LOG"
    reset MySpot 0 "$fixture_psk"; BAND_2GHZ=no; create_hotspot
    no "a device without 2.4 GHz is offered no 2.4 GHz row" "$tr_hotspot_band_2ghz" "$MENU_DIR/call4"
    contains "the remaining band is offered" "$tr_hotspot_band_5ghz" "$MENU_DIR/call4"
    reset MySpot 0 "$fixture_psk"; BAND_2GHZ=no; BAND_5GHZ=no; create_hotspot
    no "a device with no reported band gets no band prompt" "|$tr_hotspot_band_prompt|" "$MENU_LOG"
    eq "a device with no reported band sets no band" 0 "$(add_count 'wifi.band')"
    reset MySpot; ACTIVE_ROW="Home:802-11-wireless:wlan0"; WARN_REPLY=1; create_hotspot
    eq "declining the warning shows it once" 1 "$(test_count_lines "$WARN_LOG")"; no "declining the warning keeps the link up" 'device disconnect' "$NMCLI_LOG"
    no "declining the warning creates no profile" 'connection add' "$NMCLI_LOG"
    reset MySpot; ACTIVE_ROW="Home:802-11-wireless:wlan0"; create_hotspot
    contains "a confirmed station disconnect proceeds" 'device disconnect wlan0' "$NMCLI_LOG"
    eq "accepting the warning disconnects once" 1 "$(grep -c 'device disconnect' "$NMCLI_LOG")"
    has "the hotspot disconnect warning begins with the Wi-Fi off glyph" \
        "$icon_wifi_disable $tr_wifi_disconnect_title" "$WARN_LOG"
    no "the hotspot disconnect warning does not use the warning glyph" "$icon_warning" "$WARN_LOG"
    contains "the profile is created for the chosen SSID" 'connection add type wifi ifname wlan0 con-name MySpot-temp ssid MySpot' "$NMCLI_LOG"
    reset MySpot 0 "$fixture_psk"; QR_ENCODE_STATUS=1; create_hotspot
    eq "the no-QR fallback reports only the success summary" \
        'Hotspot created successfully!\nSSID: MySpot\nSecurity: WPA2 Personal\nBand: Automatic\nChannel: Automatic' \
        "$(sed -n 2p "$SUCCESS_LOG")"
    no "the no-QR fallback drops the prompt title" 'Create Hotspot:' "$SUCCESS_LOG"
    no "the no-QR fallback hides the password" "$fixture_psk" "$SUCCESS_LOG"
    reset MySpot; ACTIVE_ROW="Home:802-11-wireless:wlan0"; LOOKUP_STATUS=3; create_hotspot
    assert_fixed_count "a failed hotspot lookup disconnects nothing" 0 'device disconnect wlan0' "$NMCLI_LOG"
    assert_empty_file "a failed hotspot lookup shows no disconnect warning" "$WARN_LOG"
    contains "a failed hotspot lookup reports not available" "$tr_not_available" "$MSG_LOG"

    reset MySpot; printf 'uuid-old\n' > "$TEST_WORK/profile-uuid"; create_hotspot
    contains "an existing access point profile is replaced by UUID" 'connection delete uuid uuid-old' "$NMCLI_LOG"
    eq "a successful replacement deletes the old profile once" 1 "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
    no "a successful replacement keeps the new profile" 'connection delete uuid uuid-new' "$NMCLI_LOG"
    eq "replacement add, rename, and activation precede old-profile deletion" add-rename-activate-delete \
        "$(awk '/connection add / { add = NR } /connection modify uuid uuid-new/ { rename = NR } /^activate / { activate = NR } /connection delete uuid uuid-old/ { delete_old = NR } END { if (add && rename && activate && delete_old && add < rename && rename < activate && activate < delete_old) print "add-rename-activate-delete"; else print "wrong-order" }' "$NMCLI_LOG")"
    reset MySpot; printf 'uuid-old\n' > "$TEST_WORK/profile-uuid"; DELETE_OLD_STATUS=1; create_hotspot
    eq "old-profile deletion failure keeps the replacement active" 1 "$(grep -c '^activate uuid-new' "$NMCLI_LOG")"
    has "old-profile deletion failure still reports hotspot success" 'Hotspot created successfully' "$SUCCESS_LOG"
    contains "old-profile deletion failure is reported without hiding success" 'Error: old profile deletion failed' "$MSG_LOG"

    run_replacement_failure() {
        local scenario="$1" assignments="$2" old_profile="$3" expected="$4" new_count="$5" old_count="$6" activate_count="$7" success_count="$8"
        local assignment; reset MySpot; [ "$old_profile" != yes ] || printf 'uuid-old\n' > "$TEST_WORK/profile-uuid"
        for assignment in $assignments; do printf -v "${assignment%%=*}" '%s' "${assignment#*=}"; done
        create_hotspot
        case "$scenario" in
            add) contains "an add failure reaches the error dialog" "$expected" "$MSG_LOG"; rows "an add failure activates nothing" "$activate_count" '^activate ' "$NMCLI_LOG"
                eq "an add failure preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                eq "an add failure deletes no new profile" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")" ;;
            uuid) contains "a UUID lookup failure reaches the error dialog" "$expected" "$MSG_LOG"
                eq "a UUID lookup failure removes only the temporary profile" 1 "$(grep -c 'connection delete id MySpot-temp' "$NMCLI_LOG")"
                eq "a UUID lookup failure preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                rows "a UUID lookup failure activates nothing" "$activate_count" '^activate ' "$NMCLI_LOG" ;;
            rename) contains "a rename failure reaches the error dialog" "$expected" "$MSG_LOG"
                eq "a rename failure deletes only the new profile" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")"
                eq "a rename failure preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                rows "a rename failure activates nothing" "$activate_count" '^activate ' "$NMCLI_LOG" ;;
            activation) contains "an activation failure reaches the error dialog" "$expected" "$MSG_LOG"
                eq "an activation failure deletes the new profile once" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")"
                eq "an activation failure preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                empty "an activation failure shows no success dialog" "$SUCCESS_LOG" ;;
            cleanup) contains "a failed hotspot cleanup is reported" "$expected" "$MSG_LOG" ;;
            inactive) contains "a profile that never becomes active is reported" "$expected" "$MSG_LOG"
                eq "an inactive replacement deletes the new profile once" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")"
                eq "an inactive replacement preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                empty "an inactive access point shows no success dialog" "$SUCCESS_LOG" ;;
            wrong-mode) contains "a profile that is not an access point is refused" "$expected" "$MSG_LOG"
                eq "a wrong-mode replacement deletes the new profile once" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")"
                eq "a wrong-mode replacement preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                rows "a wrong-mode profile is never activated" "$activate_count" '^activate ' "$NMCLI_LOG" ;;
            mode-query) contains "a mode query failure is reported as not available" "$expected" "$MSG_LOG"
                eq "a mode query failure deletes the new profile once" "$new_count" "$(grep -c 'connection delete uuid uuid-new' "$NMCLI_LOG")"
                eq "a mode query failure preserves the old profile" "$old_count" "$(grep -c 'connection delete uuid uuid-old' "$NMCLI_LOG")"
                rows "a mode query failure activates nothing" "$activate_count" '^activate ' "$NMCLI_LOG"
                empty "a mode query failure shows no success dialog" "$SUCCESS_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario assignments old_profile expected new_count old_count activate_count success_count; do
        run_replacement_failure "$scenario" "$assignments" "$old_profile" "$expected" "$new_count" "$old_count" "$activate_count" "$success_count"
    done < "$TESTS_DIR/data/hotspot/replacement-failures.txt"
    reset ""; ACTIVE_ROW="uuid-h1:802-11-wireless:wlan0"; REPLY_MENU=""; menu_hotspot
    contains "a running access point is reported as active" "CALL 1|Hotspot Manager||Status: Broadcasting 'MySpot' (wlan0)" "$MENU_LOG"
    local long_spot_ssid="Very Long Hotspot Network Name That Exceeds The Status Row"
    reset ""; ACTIVE_ROW="uuid-h1:802-11-wireless:wlan0"; ACTIVE_SPOT_SSID="$long_spot_ssid"; REPLY_MENU=""; menu_hotspot
    contains "a long hotspot SSID keeps the status line on one row" "CALL 1|Hotspot Manager||Status: Broadcasting 'Very Long Hotspot Network…' (wlan0)" "$MENU_LOG"
    no "a long hotspot SSID is not printed in full in the status line" "$long_spot_ssid" "$MENU_LOG"
    local captured_status
    captured_status=$(sed -n 's/^CALL [^|]*|[^|]*|[^|]*|//p' "$MENU_LOG" | tail -n 1)
    assert_fits_cells "the long hotspot status line fits the 58-cell message width" 58 "$captured_status"
    unset ACTIVE_SPOT_SSID
    reset ""; REPLY_MENU=""; menu_hotspot
    contains "an idle hotspot is reported as disabled" "CALL 1|Hotspot Manager||Status: Disabled (wlan0)" "$MENU_LOG"
    eq "the hotspot manager offers Create first" "$icon_hotspot  $tr_create_hotspot" "$(sed -n '1p' "$MENU_DIR/call1")"
    reset ""; interfaces_query_failed=yes; REPLY_MENU=""; menu_hotspot
    contains "a failed device query is reported in the hotspot menu" "$tr_not_available" "$MSG_LOG"
    no "a failed device query opens no hotspot menu" "CALL" "$MENU_LOG"
    interfaces_query_failed=no
}

test_case_hotspot_menu() {
    source "$REPO_DIR/modules/lib.sh"; test_load_ui_fixture; icon_password=PW
    local MSG_LOG="$TEST_WORK/message" INFO_LOG="$TEST_WORK/info" QR_LOG="$TEST_WORK/qr" NMCLI_LOG="$TEST_WORK/nmcli" NOTIFY_LOG="$TEST_WORK/notify"
    local QR_CAPTURE="$TEST_WORK/qr-payload"
    local MENU_LOG="$TEST_WORK/menu" MENU_DIR="$TEST_WORK/calls" MENU_COUNT="$TEST_WORK/counter" MENU_QUEUE="$TEST_WORK/replies"
    menu_setup; test_reset_files "$MSG_LOG" "$INFO_LOG" "$QR_LOG" "$NMCLI_LOG" "$NOTIFY_LOG" "$QR_CAPTURE"
    tr_stop_hotspot="Stop Hotspot" tr_enable_hotspot="Start Hotspot" tr_hotspot_stopping="Stopping Hotspot..." tr_hotspot_starting="Starting Hotspot..."
    tr_hotspot_started="Hotspot Started" tr_hotspot_active="Active:" tr_failed_start_hotspot="Failed to start hotspot" tr_failed_disconnect="Failed to disconnect"
    tr_wifi_disconnect_title="Disconnect Wi-Fi" tr_hotspot_will_disconnect="This disconnects the current Wi-Fi."
    tr_edit_password_message="Edit Password" tr_rename_connection_message="Rename Connection" tr_qrcode_message="Share via QR Code"
    tr_delete_hotspot_profile="Delete Hotspot Profile" tr_hotspot_profile_deleted="Hotspot profile deleted" tr_manage="Manage" tr_back=""
    tr_hotspot_clients="Connected devices" tr_hotspot_clients_none="No devices are connected."
    tr_hotspot_clients_failed="Could not read the connected devices." tr_hotspot_no_iw="Install iw to list connected devices." tr_not_available="N/A"
    interface_to_use=wlan0; ACTIVE=no; ACTIVE_ROW=""; WARN_REPLY=0; UP_STATUS=0; KEYMGMT=wpa-psk; POST_UP_ACTIVE=yes; UP_CALLED=false; IW_STATUS=0; IW_DUMP=""
    SECRET_FLAGS=0; READ_RC=0; PERMISSION=yes; DOWN_CALLED=false; POST_DOWN_ACTIVE=yes
    POST_DOWN_QUERY_RC=0; ACTIVE_QUERY_RC=0; WEP_KEY_TYPE=0; PROPERTY_FAILURE=""
    local spot_fixture; spot_fixture=$(printf 'spot-fixture%.0s' {1..2})
    display_menu() {
        local prompt="$2" reply; menu_capture "CALL $prompt"; reply=$(menu_reply)
        [ -z "$reply" ] || printf '%s\n' "$MENU_ROWS" | grep -F -- "$reply" | head -n1
    }
    show_message() { printf '%s|%s\n' "$1" "${2:-}" >> "$MSG_LOG"; }
    rofi_notice() { printf 'notice|%s\n' "$2" >> "$MSG_LOG"; cat >/dev/null; }
    display_info_message() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}" >> "$INFO_LOG"; }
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
    show_warning_dialog() { return "$WARN_REPLY"; }; test_noop_spinner
    send_notification() { printf '%s|%s\n' "$1" "$2" >> "$NOTIFY_LOG"; }
    edit_connection_secret() { printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$TEST_WORK/edit"; }
    rename_connection() { return 1; }; forget_connection() { return 1; }
    iw() { printf '%s\n' "$*" >> "$TEST_WORK/iw"; [ "$IW_STATUS" = 0 ] || return 1; printf '%s' "$IW_DUMP"; }
    nmcli() {
        printf '%s\n' "$*" >> "$NMCLI_LOG"
        case "$*" in
            "--colors no --escape no --terse --fields UUID connection show --active") [ "$ACTIVE_QUERY_RC" -eq 0 ] || return "$ACTIVE_QUERY_RC"; if [ "$UP_CALLED" = true ]; then [ "$POST_UP_QUERY_RC" -eq 0 ] || return "$POST_UP_QUERY_RC"; [ "$POST_UP_ACTIVE" = yes ] && printf 'uuid-h1\n'; elif [ "$DOWN_CALLED" = true ]; then [ "$POST_DOWN_QUERY_RC" -eq 0 ] || return "$POST_DOWN_QUERY_RC"; [ "$POST_DOWN_ACTIVE" = yes ] && printf 'uuid-h1\n'; else [ "$ACTIVE" = yes ] && printf 'uuid-h1\n'; fi ;;
            "--colors no --escape yes --terse --fields UUID,TYPE,DEVICE connection show --active") [ -n "$ACTIVE_ROW" ] && printf '%s\n' "$ACTIVE_ROW" ;;
            "-g connection.type connection show uuid-h1") printf '802-11-wireless\n' ;;
            "-e no -g 802-11-wireless-security.key-mgmt connection show uuid-h1") [ "$PROPERTY_FAILURE" != key-mgmt ] || return 7; printf '%s\n' "$KEYMGMT" ;;
            "-e no -g 802-11-wireless-security.wep-key-type connection show uuid-h1") [ "$PROPERTY_FAILURE" != wep-key-type ] || return 7; printf '%s\n' "$WEP_KEY_TYPE" ;;
            "-e no -g 802-11-wireless-security.psk-flags connection show uuid-h1") printf '%s\n' "$SECRET_FLAGS" ;;
            "-e no -g 802-11-wireless-security.wep-key-flags connection show uuid-h1") printf '%s\n' "$SECRET_FLAGS" ;;
            "-e no -g 802-11-wireless.ssid connection show uuid-h1") [ "$PROPERTY_FAILURE" != ssid ] || return 7; printf 'MySpot\n' ;;
            "-e no -g 802-11-wireless.hidden connection show uuid-h1") [ "$PROPERTY_FAILURE" != hidden ] || return 7; printf 'no\n' ;;
            "-s -g 802-11-wireless-security.psk connection show uuid-h1") [ "$READ_RC" -eq 0 ] || return "$READ_RC"; printf '%s\n' "$spot_fixture" ;;
            "-s -g 802-11-wireless-security.wep-key0 connection show uuid-h1") [ "$READ_RC" -eq 0 ] || return "$READ_RC"; printf '%s\n' "$spot_fixture" ;;
            "-e no -g connection.permissions connection show uuid-h1") ;;
            "--colors no --escape no --terse --fields PERMISSION,VALUE general permissions") printf 'org.freedesktop.NetworkManager.settings.modify.own:%s\norg.freedesktop.NetworkManager.settings.modify.system:%s\n' "$PERMISSION" "$PERMISSION" ;;
            "connection up uuid uuid-h1") [ "$UP_STATUS" -eq 0 ] || return "$UP_STATUS"; UP_CALLED=true ;;
            "connection down uuid uuid-h1") DOWN_CALLED=true ;;
        esac; return 0
    }
    test_load_function "$REPO_DIR/modules/wifi.sh" find_active_wifi_uuid
    test_load_functions "$REPO_DIR/modules/profiles.sh" connection_secret_kind connection_secret_label
    test_load_functions "$REPO_DIR/modules/core.sh" nmcli_secret_permission nmcli_read_stored_secret show_secret_unavailable show_secret_message
    test_load_functions "$REPO_DIR/modules/hotspot.sh" show_hotspot_clients menu_manage_hotspot_profile hotspot_restore_station
    reset_menu() {
        test_reset_files "$MSG_LOG" "$INFO_LOG" "$QR_LOG" "$NMCLI_LOG" "$NOTIFY_LOG" "$QR_CAPTURE" "$TEST_WORK/iw" "$TEST_WORK/edit"; menu_reset "$@"
        ACTIVE=no; ACTIVE_ROW=""; WARN_REPLY=0; UP_STATUS=0; KEYMGMT=wpa-psk; POST_UP_ACTIVE=yes; UP_CALLED=false; IW_STATUS=0; IW_DUMP=""; _tool_available[iw]=yes
        SECRET_FLAGS=0; READ_RC=0; PERMISSION=yes; DOWN_CALLED=false; POST_DOWN_ACTIVE=yes
        POST_DOWN_QUERY_RC=0; ACTIVE_QUERY_RC=0; WEP_KEY_TYPE=0; PROPERTY_FAILURE=""
        POST_UP_QUERY_RC=0
    }
    local station_dump; printf -v station_dump 'Station aa:bb:cc:dd:ee:01 (on wlan0)\n\tinactive time:\t120 ms\n\tsignal:  \t-45 [-46, -48] dBm\n\tconnected time:\t120 seconds\nStation aa:bb:cc:dd:ee:02 (on wlan0)\n\tsignal:  \t-70 [-71, -73] dBm\n\tconnected time:\t30 seconds\n'
    run_client_scenario() {
        local scenario="$1" active="$2" iw_status="$3" tool="$4" dump="$5"
        reset_menu "$tr_hotspot_clients" ""; ACTIVE="$active"; IW_STATUS="$iw_status"; _tool_available[iw]="$tool"; [ "$dump" != DUMP ] || IW_DUMP="$station_dump"
        menu_manage_hotspot_profile uuid-h1 MySpot
        case "$scenario" in
            active) contains "an active hotspot offers the client row" "$tr_hotspot_clients" "$MENU_DIR/call1"
                contains "the client list reads the access point interface" 'dev wlan0 station dump' "$TEST_WORK/iw"
                contains "the first station row carries its signal and time" 'aa:bb:cc:dd:ee:01  -45 dBm  120 s' "$INFO_LOG"
                contains "the second station row carries its signal and time" 'aa:bb:cc:dd:ee:02  -70 dBm  30 s' "$INFO_LOG"
                eq "two station blocks become two rows" 2 "$(grep -c dBm "$INFO_LOG")"
                contains "the client list uses the translated title" "|$tr_hotspot_clients|" "$INFO_LOG" ;;
            idle) no "an idle hotspot offers no client row" "$tr_hotspot_clients" "$MENU_DIR/call1"; no "an idle hotspot never reads the station table" . "$TEST_WORK/iw" ;;
            empty) contains "an empty station table is reported" "$tr_hotspot_clients_none" "$MSG_LOG" ;;
            failed) contains "a failed station read is reported" "$tr_hotspot_clients_failed" "$MSG_LOG" ;;
            missing) contains "a missing iw is reported" "$tr_hotspot_no_iw" "$MSG_LOG"; no "a missing iw starts no process" . "$TEST_WORK/iw" ;;
        esac
    }
    while IFS='|' read -r scenario active iw_status tool dump; do run_client_scenario "$scenario" "$active" "$iw_status" "$tool" "$dump"; done < "$TESTS_DIR/data/hotspot/clients.txt"
    run_qr_row() {
        local scenario="$1" key_mgmt="$2" flags="$3" read_rc="$4" permission="$5" wep_type="${6:-0}"
        reset_menu "$tr_qrcode_message" ""; ACTIVE=no; KEYMGMT="$key_mgmt"; SECRET_FLAGS="$flags"; READ_RC="$read_rc"; PERMISSION="$permission"; WEP_KEY_TYPE="$wep_type"
        menu_manage_hotspot_profile uuid-h1 Lab
        case "$scenario" in
            saved) contains "the QR row passes the profile SSID" "MySpot|wpa-psk|$spot_fixture|no" "$QR_LOG"; has "the QR row is offered for a saved hotspot" "$tr_qrcode_message" "$MENU_DIR/call1" ;;
            open) contains "an open hotspot QR carries no password" 'MySpot|||no' "$QR_LOG"; no "an open hotspot QR reads no psk flags" 'psk-flags' "$NMCLI_LOG"
                rows "an open hotspot QR reads no secret" 0 'nmcli.*-s\|-s -g' "$NMCLI_LOG" ;;
            owe) contains "an OWE hotspot QR carries no password" 'MySpot|owe||no' "$QR_LOG"; no "an OWE hotspot QR reads no psk flags" 'psk-flags' "$NMCLI_LOG"
                rows "an OWE hotspot QR reads no secret" 0 'nmcli.*-s\|-s -g' "$NMCLI_LOG" ;;
            open-none) contains "a none hotspot with key type zero is open" 'MySpot|none||no' "$QR_LOG"
                no "an open none hotspot reads no WEP flags" 'wep-key-flags' "$NMCLI_LOG"
                rows "an open none hotspot reads no secret" 0 'nmcli.*-s\|-s -g' "$NMCLI_LOG" ;;
            wep) contains "a nonzero hotspot WEP key type carries the key" "MySpot|none||no|$spot_fixture" "$QR_LOG"
                contains "a WEP hotspot QR reads the WEP flags" 'wep-key-flags' "$NMCLI_LOG"
                has "a WEP hotspot QR reads the WEP key" '-s -g 802-11-wireless-security.wep-key0' "$NMCLI_LOG" ;;
            refused) no "a refused hotspot QR encodes nothing" . "$QR_LOG"
                contains "a refused hotspot QR reports the refusal" "$tr_secret_refused" "$MSG_LOG"
                has "a refused hotspot QR attempts the secret read" '-s -g' "$NMCLI_LOG" ;;
            agent) no "an agent-owned hotspot QR encodes nothing" . "$QR_LOG"
                contains "an agent-owned hotspot QR reports no daemon copy" "$tr_secret_held_elsewhere" "$MSG_LOG"
                no "an agent-owned hotspot QR skips the secret read" '-s -g' "$NMCLI_LOG" ;;
            enterprise) no "an enterprise hotspot QR reads no psk flags" 'psk-flags' "$NMCLI_LOG"
                rows "an enterprise hotspot QR reads no secret" 0 'nmcli.*-s\|-s -g' "$NMCLI_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario key_mgmt flags read_rc permission wep_type; do run_qr_row "$scenario" "$key_mgmt" "$flags" "$read_rc" "$permission" "$wep_type"; done < "$TESTS_DIR/data/hotspot/qr-rows.txt"
    for property in ssid key-mgmt hidden wep-key-type; do
        reset_menu "$tr_qrcode_message" ""; ACTIVE=no; KEYMGMT=none; WEP_KEY_TYPE=1; PROPERTY_FAILURE="$property"
        menu_manage_hotspot_profile uuid-h1 Lab
        contains "a failed hotspot QR $property query is attempted" "$property" "$NMCLI_LOG"
        empty "a failed hotspot QR $property query never calls show_qrcode" "$QR_LOG"
        empty "a failed hotspot QR $property query never calls qrencode" "$QR_CAPTURE"
    done
    reset_menu ""; ACTIVE_QUERY_RC=9; menu_manage_hotspot_profile uuid-h1 MySpot
    contains "an unknown hotspot state is reported as unavailable" "$tr_not_available|" "$MSG_LOG"
    assert_path_absent "an unknown hotspot state renders no disconnected menu" "$MENU_DIR/call1"
    no "an unknown hotspot state reports no disconnect failure" "$tr_failed_disconnect" "$MSG_LOG"
    reset_menu "$tr_enable_hotspot" ""; ACTIVE=no; ACTIVE_ROW="Home:802-11-wireless:wlan0"; POST_UP_QUERY_RC=9
    menu_manage_hotspot_profile uuid-h1 MySpot
    contains "an unknown hotspot start state reports not available" "$tr_not_available" "$MSG_LOG"
    contains "an unknown hotspot start state reconnects the station" 'connection up uuid Home' "$NMCLI_LOG"
    empty "an unknown hotspot start state sends no success notification" "$NOTIFY_LOG"
    reset_menu "$tr_edit_password_message" ""; ACTIVE=no; menu_manage_hotspot_profile uuid-h1 MySpot
    contains "a stored psk offers the shared edit row" "$icon_password  $tr_edit_password_message" "$MENU_DIR/call1"
    contains "the edit row passes the hotspot context" 'uuid-h1|MySpot|hotspot' "$TEST_WORK/edit"
    reset_menu "$tr_edit_password_message" ""; ACTIVE=no; menu_manage_hotspot_profile uuid-h1 MySpot
    no "no copy row is offered" 'Copy Password' "$MENU_DIR/call1"
    run_toggle() {
        local scenario="$1" active="$2" post_active="$3" up_status="$4" reply
        case "$scenario" in stop|stop-inactive|stop-query-fail) reply="$tr_stop_hotspot" ;; *) reply="$tr_enable_hotspot" ;; esac
        reset_menu "$reply" ""; ACTIVE="$active"; POST_UP_ACTIVE="$post_active"; POST_DOWN_ACTIVE="$post_active"; UP_STATUS="$up_status"
        POST_UP_QUERY_RC=0; POST_DOWN_QUERY_RC=0
        [ "$scenario" != stop-query-fail ] || POST_DOWN_QUERY_RC=9
        [ "$scenario" != start-query-fail ] || POST_UP_QUERY_RC=9
        menu_manage_hotspot_profile uuid-h1 MySpot
        case "$scenario" in
            stop) contains "stopping the hotspot brings the profile down" 'connection down uuid uuid-h1' "$NMCLI_LOG"
                no "a successful hotspot stop reports no failure" "$tr_failed_disconnect" "$MSG_LOG" ;;
            stop-inactive) contains "a zero-exit hotspot stop still runs the active check" 'connection down uuid uuid-h1' "$NMCLI_LOG"
                contains "a zero-exit still-active hotspot stop reports failure" "$tr_failed_disconnect" "$MSG_LOG" ;;
            stop-query-fail) contains "a failed post-down hotspot query still targets the profile" 'connection down uuid uuid-h1' "$NMCLI_LOG"
                contains "a failed post-down hotspot query reports not available" "$tr_not_available" "$MSG_LOG"
                empty "a failed post-down hotspot query sends no success notification" "$NOTIFY_LOG" ;;
            start) contains "starting the hotspot brings the profile up" 'connection up uuid uuid-h1' "$NMCLI_LOG"
                contains "starting the hotspot notifies with its name" 'Hotspot Started|Active: MySpot' "$NOTIFY_LOG"
                no "starting with no client link shows no disconnect warning" . "$MSG_LOG" ;;
            start-query-fail) contains "starting the hotspot brings the profile up" 'connection up uuid uuid-h1' "$NMCLI_LOG"
                contains "an unknown hotspot start state reports not available" "$tr_not_available" "$MSG_LOG"
                empty "an unknown hotspot start state sends no success notification" "$NOTIFY_LOG" ;;
            inactive) contains "a zero-exit inactive hotspot reports failure" "$tr_failed_start_hotspot" "$MSG_LOG"
                no "a zero-exit inactive hotspot sends no success" . "$NOTIFY_LOG"; no "a zero-exit inactive hotspot stays inactive" "$tr_hotspot_clients" "$MENU_DIR/call2" ;;
            failed) contains "a failed start is reported" "$tr_failed_start_hotspot" "$MSG_LOG" ;;
        esac
    }
    while IFS='|' read -r scenario active post_active up_status; do run_toggle "$scenario" "$active" "$post_active" "$up_status"; done < "$TESTS_DIR/data/hotspot/toggles.txt"
    reset_menu "$tr_stop_hotspot" ""; ACTIVE=yes; WARN_REPLY=1; menu_manage_hotspot_profile uuid-h1 MySpot
    no "cancelling a hotspot stop leaves the profile up" 'connection down uuid uuid-h1' "$NMCLI_LOG"
    empty "cancelling a hotspot stop reports no failure" "$MSG_LOG"
}

test_case_hotspot_dialog() {
    source "$REPO_DIR/modules/lib.sh"; test_load_ui_fixture
    icon_hotspot=HOT icon_password=PW icon_close=X icon_check=CHK
    tr_hotspot_success="Hotspot created successfully!" tr_ssid="SSID"
    tr_hotspot_security_label="Security:" tr_hotspot_band_label="Band:" tr_hotspot_channel_label="Channel:"
    tr_hotspot_status_label="Wi-Fi Hotspot"
    tr_show_password_message="Show Password" tr_done="Done"
    tr_password_label="Password:"
    tr_hotspot_created="Hotspot Created" tr_qrcode_no_password="No password"
    tr_secret_held_elsewhere="Held elsewhere" tr_secret_unavailable_title="Secret unavailable"
    local ARGV_LOG="$TEST_WORK/argv" MESG_LOG="$TEST_WORK/mesg" STDIN_LOG="$TEST_WORK/stdin" ROFI_COUNT="$TEST_WORK/rofi-count"
    local ROFI_QUEUE="$TEST_WORK/rofi-queue" NM_LOG="$TEST_WORK/nmcli" MSG_LOG="$TEST_WORK/messages"
    local FEEDBACK_LOG="$TEST_WORK/feedback"
    local QR="$TEST_WORK/qr.png" fixture_secret="LTMtest12345"
    _script_dir="$REPO_DIR"
    printf '0\n' > "$ROFI_COUNT"; test_queue_init "$ROFI_QUEUE"; : > "$NM_LOG"; : > "$MSG_LOG"; : > "$QR"
    HOTSPOT_DIALOG_THEME_ARGS=(-theme "$TEST_WORK/hotspot-dialog.rasi"); rofi_radius_args=()
    rofi() {
        local number mesg="" arg queue_mesg=no
        number=$(test_increment "$ROFI_COUNT"; cat "$ROFI_COUNT")
        printf '%s\n' "$@" > "$ARGV_LOG.$number"
        for arg in "$@"; do
            if [ "$queue_mesg" = yes ]; then
                mesg="$arg"
                queue_mesg=no
            elif [ "$arg" = "-mesg" ]; then
                queue_mesg=yes
            fi
        done
        printf '%s' "$mesg" > "$MESG_LOG.$number"
        cat > "$STDIN_LOG.$number"
        local reply; reply=$(test_queue_next "$ROFI_QUEUE" 2>/dev/null || true)
        [ -z "$reply" ] || printf '%s\n' "$reply"
    }
    nmcli() {
        printf '%s\n' "$*" >> "$NM_LOG"
        case "$*" in
            "-e no -g 802-11-wireless-security.psk-flags connection show uuid-x") printf '0\n' ;;
            "-s -g 802-11-wireless-security.psk connection show uuid-x") printf '%s\n' "$fixture_secret" ;;
        esac
        return 0
    }
    show_message() { printf '%s\n' "$*" >> "$MSG_LOG"; }
    show_secret_unavailable() { printf 'unavailable|%s\n' "$*" >> "$MSG_LOG"; }
    show_secret_message() { printf 'held|%s\n' "$*" >> "$MSG_LOG"; }
    test_load_function "$REPO_DIR/modules/core.sh" rofi_hotspot_dialog
    test_load_functions "$REPO_DIR/modules/core.sh" escape_pango_text resolve_theme_file rasi_quote prepare_hotspot_dialog_theme \
        nmcli_read_stored_secret nmcli_secret_permission
    test_load_functions "$REPO_DIR/modules/hotspot.sh" \
        show_hotspot_password_dialog show_hotspot_password_flow show_hotspot_success

    prepare_hotspot_dialog_theme() {
        printf '%s\n' "${1:-@info-message}" >> "$FEEDBACK_LOG"
        HOTSPOT_DIALOG_THEME_FILE="$TEST_WORK/hotspot-dialog.rasi"
        HOTSPOT_DIALOG_THEME_ARGS=(-theme "$HOTSPOT_DIALOG_THEME_FILE")
        return 0
    }

    reset_hotspot_dialog() {
        rm -f "$ARGV_LOG".* "$MESG_LOG".* "$STDIN_LOG".*; : > "$NM_LOG"; : > "$MSG_LOG"; : > "$FEEDBACK_LOG"
        printf '0\n' > "$ROFI_COUNT"; test_queue_init "$ROFI_QUEUE"
    }
    rofi_reply() { test_queue_append "$ROFI_QUEUE" "$1"; }
    no_stdin() { [ "$(grep -acF -- "$1" "$2" 2>/dev/null || true)" -eq 0 ]; }
    row_at() {
        tr '\0' '\n' < "$1" |
            awk -v want="$2" '/^icon/ { count++; if (count == want) { print previous_row; exit } } { previous_row = $0 }'
    }
    mesg_has() { [ "$(grep -cF -- "$1" "$2" 2>/dev/null || true)" -eq 1 ]; }
    mesg_lacks() { [ "$(grep -cF -- "$1" "$2" 2>/dev/null || true)" -eq 0 ]; }

    reset_hotspot_dialog
    rofi_reply "$icon_password  $tr_show_password_message"
    rofi_reply "$icon_close $tr_done"
    rofi_reply "$icon_close $tr_done"
    show_hotspot_success "$QR" "LTM-Real-060" "wpa-psk" "WPA2 Personal" "2.4 GHz" "6" "uuid-x"

    assert_equal "the success dialog opens three dialogs" "3" "$(cat "$ROFI_COUNT")"
    assert_equal "the success dialog carries the success feedback token" "@success-message" \
        "$(sed -n 1p "$FEEDBACK_LOG")"
    assert_equal "the password state carries the info feedback token" "@info-message" \
        "$(sed -n 2p "$FEEDBACK_LOG")"
    assert_equal "returning to the success dialog restores the success token" "@success-message" \
        "$(sed -n 3p "$FEEDBACK_LOG")"
    assert_equal "the success dialog lists two rows" "2" \
        "$(tr -cd '\0' < "$STDIN_LOG.1" | wc -c | tr -d ' ')"
    assert_fixed_count "the success dialog offers Show Password" 1 \
        "PW  $tr_show_password_message" "$STDIN_LOG.1"
    assert_fixed_count "the success dialog offers Done" 1 \
        "X $tr_done" "$STDIN_LOG.1"
    assert_equal "the success dialog defaults to Done" "1" \
        "$(sed -n '/^-selected-row$/{n;p;}' "$ARGV_LOG.1")"
    assert_fixed_count "the success dialog uses the hotspot dialog theme" 1 \
        "$TEST_WORK/hotspot-dialog.rasi" "$ARGV_LOG.1"
    assert_equal "the success message names the result" "yes" \
        "$(mesg_has "$tr_hotspot_success" "$MESG_LOG.1" && echo yes || echo no)"
    assert_equal "the success message names the SSID" "yes" \
        "$(mesg_has "SSID: LTM-Real-060" "$MESG_LOG.1" && echo yes || echo no)"
    assert_equal "the success message names the security" "yes" \
        "$(mesg_has "Security: WPA2 Personal" "$MESG_LOG.1" && echo yes || echo no)"
    assert_equal "the success message names the band" "yes" \
        "$(mesg_has "Band: 2.4 GHz" "$MESG_LOG.1" && echo yes || echo no)"
    assert_equal "the success message names the channel" "yes" \
        "$(mesg_has "Channel: 6" "$MESG_LOG.1" && echo yes || echo no)"
    assert_equal "the success message begins with the check icon" "$icon_check  $tr_hotspot_success" \
        "$(sed -n 1p "$MESG_LOG.1")"
    assert_equal "the success message carries no secret" "yes" \
        "$(mesg_lacks "$fixture_secret" "$MESG_LOG.1" && echo yes || echo no)"
    no_stdin "$tr_hotspot_success" "$STDIN_LOG.1"
    assert_equal "every success row carries the QR icon" "2" \
        "$(tr -cd '\0' < "$STDIN_LOG.1" | wc -c | tr -d ' ')"
    assert_equal "Show Password opens the password state" "2" \
        "$(tr -cd '\0' < "$STDIN_LOG.2" | wc -c | tr -d ' ')"
    assert_equal "the password state lists the password first" "PW  $tr_password_label $fixture_secret" \
        "$(row_at "$STDIN_LOG.2" 1)"
    assert_equal "the password state lists Done second" "X $tr_done" \
        "$(row_at "$STDIN_LOG.2" 2)"
    assert_equal "the password state defaults to Done" "1" \
        "$(sed -n '/^-selected-row$/{n;p;}' "$ARGV_LOG.2")"
    assert_equal "the password message begins with the hotspot icon" \
        "$icon_hotspot  $tr_hotspot_status_label: LTM-Real-060" \
        "$(cat "$MESG_LOG.2")"
    assert_equal "the password message does not use the password label" "0" \
        "$(grep -cF -- "$tr_password_label" "$MESG_LOG.2" || true)"
    assert_equal "the password message does not repeat the details" "0" \
        "$(grep -cF -- "$tr_hotspot_security_label" "$MESG_LOG.2" || true)"
    assert_equal "the password message carries no secret" "yes" \
        "$(mesg_lacks "$fixture_secret" "$MESG_LOG.2" && echo yes || echo no)"
    assert_equal "the secret read follows Show Password" "1" \
        "$(grep -cF -- '-s -g 802-11-wireless-security.psk connection show uuid-x' "$NM_LOG" || true)"
    assert_equal "the secret is absent from every argv" "0" \
        "$(grep -alF -- "$fixture_secret" "$ARGV_LOG".* 2>/dev/null | wc -l | tr -d ' ')"
    assert_equal "the secret is absent from every -mesg argument" "0" \
        "$(grep -alF -- "$fixture_secret" "$MESG_LOG".* 2>/dev/null | wc -l | tr -d ' ')"
    assert_equal "the password dialog is the only stdin carrying the secret" "1" \
        "$(grep -alF -- "$fixture_secret" "$STDIN_LOG".* 2>/dev/null | wc -l | tr -d ' ')"
    assert_fixed_count "the password stdin is the second dialog" 1 \
        "PW  $tr_password_label $fixture_secret" "$STDIN_LOG.2"
    no_stdin "the secret is not in the success stdin" "$STDIN_LOG.1"
    assert_empty_file "a successful password reveal reports no failure" "$MSG_LOG"

    reset_hotspot_dialog
    rofi_reply "$icon_close $tr_done"
    show_hotspot_success "$QR" "OpenSpot" "open" "Open network (no password)" "2.4 GHz" "6" "uuid-o"
    assert_equal "the open hotspot lists one row" "1" \
        "$(tr -cd '\0' < "$STDIN_LOG.1" | wc -c | tr -d ' ')"
    no_stdin "the open hotspot offers no Show Password" "$STDIN_LOG.1"
    assert_equal "the open hotspot defaults to Done" "0" \
        "$(sed -n '/^-selected-row$/{n;p;}' "$ARGV_LOG.1")"
    assert_equal "the open hotspot message names the SSID" "yes" \
        "$(mesg_has "SSID: OpenSpot" "$MESG_LOG.1" && echo yes || echo no)"

    test_load_function "$REPO_DIR/modules/core.sh" prepare_hotspot_dialog_theme
    QR_DIR="$TEST_WORK/qr-run"; mkdir -p "$QR_DIR"
    ROFI_NETWORK_MANAGER_THEME="$REPO_DIR/themes/ltmpaper.rasi"; _rofi_window_background=""
    prepare_hotspot_dialog_theme "@success-message"
    assert_status "the hotspot dialog theme renders" 0 $?
    assert_fixed_count "the wrapper imports the selected palette" 1 \
        "$REPO_DIR/themes/ltmpaper.rasi" "$QR_DIR/hotspot-dialog.rasi"
    assert_fixed_count "the wrapper adds the white QR card and the success message color" 1 \
        '* { qr-card: #ffffff; feedback: @success-message; }' "$QR_DIR/hotspot-dialog.rasi"
    assert_fixed_count "the wrapper imports the hotspot dialog layout" 1 \
        "$REPO_DIR/themes/hotspot-dialog-layout.rasi" "$QR_DIR/hotspot-dialog.rasi"
    assert_equal "the wrapper is private" "600" "$(stat -c %a "$QR_DIR/hotspot-dialog.rasi")"
    assert_equal "the hotspot dialog uses the wrapper theme" "$QR_DIR/hotspot-dialog.rasi" \
        "$(sed -n '/^-theme$/{n;p;}' <<< "$(printf '%s\n' "${HOTSPOT_DIALOG_THEME_ARGS[@]}")")"
    local LAYOUT="$REPO_DIR/themes/hotspot-dialog-layout.rasi"
    assert_fixed_count "the QR preview column is 328px" 1 \
        'width: 328px;' "$LAYOUT"
    assert_fixed_count "the QR card is 280px" 1 \
        'size: 280px;' "$LAYOUT"
    assert_fixed_count "the old 348px preview width is gone" 0 \
        'width: 348px;' "$LAYOUT"
    assert_fixed_count "the old 300px card size is gone" 0 \
        'size: 300px;' "$LAYOUT"
    assert_fixed_count "the window and QR card use the palette frame" 2 \
        'border-color: @window-frame;' "$LAYOUT"
    assert_equal "the window block carries no feedback color" "no" \
        "$(awk '/^window \{/ { in_window = 1; next } in_window && /^\}/ { in_window = 0 } in_window && /feedback/ { found = 1 } END { print (found ? "yes" : "no") }' "$LAYOUT")"
    assert_fixed_count "the message border uses the feedback token" 1 \
        'border-color: @feedback;' "$LAYOUT"
    assert_fixed_count "the message text uses the feedback token" 1 \
        'text-color: @feedback;' "$LAYOUT"
    assert_fixed_count "the content box stacks the message above the rows" 1 \
        'children: [ message, listview ];' "$LAYOUT"
    assert_fixed_count "the dialog box keeps the QR beside the content column" 1 \
        'children: [ content-box, qr-column ];' "$LAYOUT"
    prepare_hotspot_dialog_theme
    assert_fixed_count "the wrapper defaults to the info border" 1 \
        'feedback: @info-message;' "$QR_DIR/hotspot-dialog.rasi"
    rofi_hotspot_dialog "QR Code" 1 "@info-message"
    assert_fixed_count "a dialog without a message disables the message widget" 1 \
        'message { enabled: false; }' "$ARGV_LOG.2"
    assert_equal "a dialog without a message passes no -mesg" "0" \
        "$(grep -c '^-mesg$' "$ARGV_LOG.2" || true)"
    _rofi_window_background="rgba(12,34,56,0.94)"
    prepare_hotspot_dialog_theme "@success-message"
    assert_equal "a generated palette keeps its opacity override" "yes" \
        "$(printf '%s\n' "${HOTSPOT_DIALOG_THEME_ARGS[@]}" | grep -qF 'window { background-color: rgba(12,34,56,0.94); }' && echo yes || echo no)"
    _rofi_window_background=""; ROFI_NETWORK_MANAGER_THEME="$REPO_DIR/themes/ltmnight.rasi"
}

test_domain_run "$@"
