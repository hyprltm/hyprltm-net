# =============================================================================
#                            SPEEDTEST MODULE
# =============================================================================

run_speedtest() {
    if ! has_tool curl; then
        show_error_message "$tr_speedtest_no_curl"
        return
    fi

    if ! has_tool ping; then
        show_error_message "$tr_speedtest_no_ping"
        return
    fi

    show_loading_notification "$tr_speedtest_running"

    # Both transfers are bounded: a black-holed link must not leave the loading dialog up
    # for as long as the network stays broken.
    local dl_rate
    dl_rate=$(curl -s --connect-timeout 5 --max-time 30 -w "%{speed_download}" -o /dev/null \
        "https://speed.cloudflare.com/__down?bytes=5000000" 2>/dev/null)

    local up_test_file="$TEMP_DIR/up_test.dat"
    dd if=/dev/zero of="$up_test_file" bs=1M count=5 &>/dev/null
    local ul_rate
    ul_rate=$(curl -s --connect-timeout 5 --max-time 30 -w "%{speed_upload}" -o /dev/null \
        -X POST --data-binary @"$up_test_file" "https://speed.cloudflare.com/__up" 2>/dev/null)
    rm -f "$up_test_file"

    local dl_mbps ul_mbps
    dl_mbps=$(awk -v rate="$dl_rate" 'BEGIN { printf "%.2f", rate / 125000 }')
    # A failed or timed out upload reports a question mark instead of a plausible zero.
    if [ -n "$ul_rate" ] && [ "$ul_rate" != "0" ] && [ "$ul_rate" != "0.000" ]; then
        ul_mbps=$(awk -v rate="$ul_rate" 'BEGIN { printf "%.2f", rate / 125000 }')
    else
        ul_mbps="?"
    fi

    local ping_target="${SPEEDTEST_PING_HOST:-1.1.1.1}"
    local ping_result
    # The deadline bounds the whole ping phase, and C keeps the decimal mark stable.
    ping_result=$(LC_ALL=C ping -c 4 -W 2 -w 20 "$ping_target" 2>/dev/null | awk -F'/' '/rtt/ { printf "%.1f", $5 }')

    kill_loading_notification

    if [ -z "$dl_rate" ] || [ "$dl_rate" = "0.000" ] || [ "$dl_rate" = "0" ]; then
        show_error_message "$tr_speedtest_error"
        return
    fi

    local formatted_result="$icon_download  $dl_mbps Mbps  ($tr_download)\n$icon_upload  $ul_mbps Mbps  ($tr_upload)\n$icon_ping  ${ping_result:-?} ms  ($tr_ping)"
    display_info_message "$formatted_result" "$tr_speedtest_menu" "$icon_speedtest"
}

