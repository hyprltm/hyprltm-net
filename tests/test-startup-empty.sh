#!/usr/bin/env bash
# Startup and menu safety without a network adapter.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_domain_declare startup-empty missing-icon-font

test_case_startup_empty() {
    local work="$TEST_WORK"
    _script_dir="$REPO_DIR"
    export HOME="$work/home" XDG_CONFIG_HOME="$work/config" TMPDIR="$work/tmp"
    export NM_STATE="$work/state"
    unset ROFI_NETWORK_MANAGER_THEME ROFI_THEME_NAME
    mkdir -p "$XDG_CONFIG_HOME" "$NM_STATE"
    printf 'enabled\n' > "$NM_STATE/wifi-hw"
    printf 'enabled\n' > "$NM_STATE/wifi-sw"
    test_reset_files "$NM_STATE/devices" "$NM_STATE/active" "$NM_STATE/calls"
    test_install_stub system/startup-nmcli nmcli
    test_install_stub system/startup-rofi rofi

    source_empty_core() {
        source "$REPO_DIR/modules/lib.sh"
        source "$REPO_DIR/modules/i18n.sh"
        # The application does not enable nounset while refreshing empty arrays.
        set +u
        source "$REPO_DIR/modules/core.sh"
        set -u
    }
    (source_empty_core; printf 'reached\n') > "$work/source.out" 2> "$work/source.err"
    assert_equal "sourcing core with no adapter reaches the end" "reached" "$(cat "$work/source.out")"
    assert_empty_file "sourcing core with no adapter prints no error" "$work/source.err"

    test_install_stub system/startup-failing-mktemp no-tmp/mktemp
    test_run_tracked bash -c 'cd "$1" && PATH="$2:$PATH" exec bash hyprltm-net.sh' \
        _ "$REPO_DIR" "$TEST_WORK/bin/no-tmp" > "$work/launcher-tmp.out" 2>&1
    local launcher_status=$? launcher_output
    launcher_output=$(cat "$work/launcher-tmp.out")
    assert_status "a failed temp dir stops the launcher" "1" "$launcher_status"
    case "$launcher_output" in
        *"Failed to create a temporary directory"*) assert_equal "the launcher names the temp-dir failure" yes yes ;;
        *) assert_equal "the launcher names the temp-dir failure" yes "no ($launcher_output)" ;;
    esac

    local path_before_exit="$PATH" app_tmp="$work/app-tmp" spinner_pid_file="$work/spinner.pid"
    local spinner_material_file="$work/spinner-material.created" spinner_pid="" spinner_state attempt
    spinner_alive() { ps -p "$1" >/dev/null 2>&1 && printf yes || printf no; }
    mkdir -p "$app_tmp"
    printf 'wifi:wlan0\n' > "$NM_STATE/devices"
    test_reset_files "$spinner_pid_file" "$spinner_material_file" "$work/launcher-exit.out" "$work/launcher-exit.err"
    test_install_stub system/startup-exit-rofi rofi
    test_install_stub system/qr-signals-busctl busctl
    test_install_stub system/qr-signals-fc-list fc-list
    test_run_tracked env --default-signal=INT --default-signal=TERM \
        TMPDIR="$app_tmp" SPINNER_PID_FILE="$spinner_pid_file" SPINNER_MATERIAL_FILE="$spinner_material_file" \
        bash "$REPO_DIR/hyprltm-net.sh" > "$work/launcher-exit.out" 2> "$work/launcher-exit.err"
    launcher_status=$?
    test_install_stub system/startup-rofi rofi
    PATH="$path_before_exit"
    [ ! -s "$spinner_pid_file" ] || spinner_pid=$(cat "$spinner_pid_file")
    for attempt in {1..20}; do
        [ "$(spinner_alive "$spinner_pid")" = no ] && break
        sleep 0.05
    done
    spinner_state=$(spinner_alive "$spinner_pid")
    [ -z "$spinner_pid" ] || kill -KILL "$spinner_pid" 2>/dev/null || true
    assert_status "a catchable signal gives app EXIT status 143" 143 "$launcher_status"
    assert_path_exists "the launcher starts the stubborn spinner" "$spinner_pid_file"
    assert_equal "the stubborn spinner creates temp material" yes "$(cat "$spinner_material_file" 2>/dev/null || true)"
    assert_equal "app EXIT clears temporary material" "" "$(find "$app_tmp" -mindepth 1 -print)"
    assert_equal "app EXIT stops and reaps the stubborn spinner" no "$spinner_state"

    # Source in this case scope so module associative arrays remain available to the menus.
    printf 'wifi:wlan0\n' > "$NM_STATE/devices"
    source "$REPO_DIR/modules/lib.sh"
    source "$REPO_DIR/modules/i18n.sh"
    source "$REPO_DIR/modules/core.sh"
    test_rearm_cleanup
    source "$REPO_DIR/modules/profiles.sh"
    source "$REPO_DIR/modules/wifi.sh"
    source "$REPO_DIR/modules/ethernet.sh"
    source "$REPO_DIR/modules/hotspot.sh"
    source "$REPO_DIR/modules/airplane.sh"

    MENU_LOG="$work/menu.log" MENU_QUEUE="$work/replies"
    MSG_LOG="$work/message.log" ERROR_LOG="$work/error.log" INFO_LOG="$work/info.log" WARNING_LOG="$work/warning.log"
    WARNING_STATUS=0 NOTIFICATION_STATUS=0
    display_menu() {
        local reply rows row_index
        printf '%s\n' "$*" >> "$MENU_LOG"
        rows=$(cat)
        printf '%s\n' "$rows" >> "$MENU_LOG"
        reply=$(test_queue_next "$MENU_QUEUE") || true
        case " $* " in
            *" -format i "*)
                row_index=$(printf '%s\n' "$rows" | grep -n -F -x -- "$reply" | head -n 1 | cut -d: -f1)
                [ -z "$row_index" ] || printf '%s' "$((row_index - 1))"
                ;;
            *) printf '%s' "$reply" ;;
        esac
    }
    test_noop_spinner
    show_message() { printf '%s|%s\n' "$1" "${2:-}" >> "$MSG_LOG"; }
    show_error_message() { printf '%s\n' "$1" >> "$ERROR_LOG"; }
    display_info_message() { printf '%s\n' "$1" >> "$INFO_LOG"; }
    show_error_dialog() { :; }
    show_warning_dialog() { printf '%s|%s\n' "$1" "$2" >> "$WARNING_LOG"; return "$WARNING_STATUS"; }
    send_notification() { :; }
    is_notification_service_running() { return "$NOTIFICATION_STATUS"; }
    reset_menu() { test_reset_files "$MENU_LOG"; test_queue_init "$MENU_QUEUE"; test_queue_append "$MENU_QUEUE" "$@"; }
    reset_logs() { test_reset_files "$MSG_LOG" "$ERROR_LOG" "$INFO_LOG" "$WARNING_LOG"; }
    set_devices() {
        printf '%b' "${1:-}" > "$NM_STATE/devices"
        set +u
        refresh_network_interfaces
        set -u
    }

    set_devices 'wifi:wlan0\nethernet:eth0\n'
    assert_equal "wifi plus ethernet selects the wifi list" "wlan0" "${interfaces[0]}"
    assert_equal "wifi plus ethernet selects the wifi interface" "wlan0" "$interface_to_use"
    assert_equal "the wifi list holds one adapter" "1" "${#interfaces[@]}"
    set_devices 'ethernet:eth0\n'
    assert_equal "ethernet only selects the wired adapter" "eth0" "$interface_to_use"
    assert_equal "ethernet only keeps one interface" "1" "${#interfaces[@]}"
    set_devices ''
    assert_equal "no adapter leaves the interface empty" "" "$interface_to_use"
    assert_equal "no adapter leaves the list empty" "0" "${#interfaces[@]}"
    set_devices 'wifi:wlan0\nwifi:wlan1\n'
    interface_to_use="wlan1"
    set_devices 'wifi:wlan0\nwifi:wlan1\n'
    assert_equal "a selected interface survives a refresh" "wlan1" "$interface_to_use"
    set_devices 'wifi:wlan0\n'
    assert_equal "a removed interface falls back to the first adapter" "wlan0" "$interface_to_use"

    local header_file="$work/header" row name devices hardware software radio_empty
    local -a header_cases=(
        "working|wifi:wlan0\\n|enabled|enabled|no"
        "software|wifi:wlan0\\n|enabled|disabled|no"
        "hardware|wifi:wlan0\\n|disabled|enabled|no"
        "ethernet|ethernet:eth0\\n|enabled|enabled|no"
        "none||disabled|disabled|no"
        "empty-radio|wifi:wlan0\\n|enabled|disabled|yes"
    )
    for row in "${header_cases[@]}"; do
        IFS='|' read -r name devices hardware software radio_empty <<< "$row"
        printf '%s\n' "$hardware" > "$NM_STATE/wifi-hw"
        printf '%s\n' "$software" > "$NM_STATE/wifi-sw"
        set_devices "$devices"
        rm -f "$NM_STATE/radio-empty"
        [ "$radio_empty" = yes ] && : > "$NM_STATE/radio-empty"
        (set +u; network_status_header) > "$header_file"
        case "$name" in
            working) assert_empty_file "a working Wi-Fi adapter needs no header" "$header_file" ;;
            software) assert_literal_line_substring "a software-disabled radio is named" "$tr_status_disabled" "$header_file" ;;
            hardware) assert_literal_line_substring "a hardware-blocked radio is named" "$tr_status_disabled" "$header_file" ;;
            ethernet)
                assert_literal_line_substring "an ethernet-only machine explains the missing Wi-Fi adapter" "$tr_no_wifi_interface" "$header_file"
                assert_lacks_literal_line "an ethernet-only machine does not claim a missing Ethernet adapter" "$tr_no_ethernet_device" "$header_file"
                ;;
            none)
                assert_literal_line_substring "no adapter names the missing Wi-Fi adapter" "$tr_no_wifi_interface" "$header_file"
                assert_literal_line_substring "no adapter names the missing Ethernet adapter" "$tr_no_ethernet_device" "$header_file"
                ;;
            empty-radio) assert_lacks_literal_line "an empty radio reply is not shown as disabled" "$tr_status_disabled" "$header_file" ;;
        esac
    done
    rm -f "$NM_STATE/radio-empty"

    printf 'wifi:wlan0\n' > "$NM_STATE/devices"
    : > "$NM_STATE/device-fail"
    refresh_network_interfaces; refresh_failure_status=$?
    assert_status "a failed device query reports unknown state" "2" "$refresh_failure_status"
    assert_equal "a failed device query clears the Wi-Fi list" "0" "${#wifi_interfaces[@]}"
    assert_equal "a failed device query clears the Ethernet list" "0" "${#ethernet_interfaces[@]}"
    assert_equal "a failed device query clears the interface" "" "$interface_to_use"
    network_status_header > "$header_file"
    assert_literal_line_substring "a failed device query is named in the header" "$tr_not_available" "$header_file"
    assert_lacks_literal_line "a failed device query is not shown as a missing adapter" "$tr_no_wifi_interface" "$header_file"
    reset_menu "$icon_close $tr_exit"
    reset_logs
    (set +u; menu_wifi) > /dev/null 2>&1
    assert_fixed_count "a failed device query is reported in the Wi-Fi menu" 1 "$tr_not_available" "$MSG_LOG"
    assert_empty_file "a failed device query opens no Wi-Fi menu" "$MENU_LOG"
    rm -f "$NM_STATE/device-fail"
    set_devices 'wifi:wlan0\n'

    local warning notification
    local -a main_menu_cases=('plain|0|0' 'cancel|1|1' 'accept|0|1')
    for row in "${main_menu_cases[@]}"; do
        IFS='|' read -r name warning notification <<< "$row"
        set_devices ''
        reset_menu "$icon_close $tr_exit"
        reset_logs
        WARNING_STATUS="$warning" NOTIFICATION_STATUS="$notification"
        (set +u; main_menu) > /dev/null 2>&1
        local menu_status=$?
        case "$name" in
            plain)
                assert_status "the main menu exits cleanly with no adapter" "0" "$menu_status"
                assert_literal_line_substring "the main menu names the missing Wi-Fi adapter" "$tr_no_wifi_interface" "$MENU_LOG"
                assert_literal_line_substring "the main menu names the missing Ethernet adapter" "$tr_no_ethernet_device" "$MENU_LOG"
                ;;
            cancel)
                assert_status "canceling the notification warning returns cleanly" "0" "$menu_status"
                assert_literal_line_substring "the missing-notification warning is shown" "$tr_warn_no_notification" "$WARNING_LOG"
                assert_empty_file "canceling the notification warning opens no main menu" "$MENU_LOG"
                ;;
            accept)
                assert_status "accepting the notification warning continues" "0" "$menu_status"
                assert_equal "accepting the notification warning opens the main menu" "1" "$([ -s "$MENU_LOG" ] && echo 1 || echo 0)"
                ;;
        esac
    done
    NOTIFICATION_STATUS=0

    run_wifi_state() {
        local state_name="$1" state_devices="$2" state_hardware="$3" state_software="$4"
        local refuse="$5" active="$6" enable="$7"
        set_devices "$state_devices"
        printf '%s\n' "$state_hardware" > "$NM_STATE/wifi-hw"
        printf '%s\n' "$state_software" > "$NM_STATE/wifi-sw"
        rm -f "$NM_STATE/refuse" "$NM_STATE/profile-fields"
        [ "$refuse" = yes ] && touch "$NM_STATE/refuse"
        : > "$NM_STATE/calls"
        : > "$NM_STATE/active"
        case "$active" in
            client)
                printf 'uuid-station:802-11-wireless:wlan0\n' > "$NM_STATE/active"
                printf '802-11-wireless.ssid:linuxtechmore\n802-11-wireless.mode:infrastructure\n' > "$NM_STATE/profile-fields"
                ;;
            ap)
                printf 'uuid-access-point:802-11-wireless:wlan0\n' > "$NM_STATE/active"
                printf '802-11-wireless.ssid:linuxtechmore\n802-11-wireless.mode:ap\n' > "$NM_STATE/profile-fields"
                ;;
        esac
        if [ "$enable" = yes ]; then
            reset_menu "$icon_wifi_enable  $tr_enable_message" "$icon_close $tr_back"
        else
            reset_menu "$icon_close $tr_back"
        fi
        reset_logs
        (set +u; menu_wifi) > /dev/null 2>&1
        WIFI_STATUS=$?
    }
    local refuse active enable
    local -a wifi_cases=(
        "off-empty||enabled|disabled|no|none|yes"
        "refused||enabled|disabled|yes|none|yes"
        "on-empty||enabled|enabled|no|none|no"
        "off-adapter|wifi:wlan0\\n|enabled|disabled|no|none|no"
        "client|wifi:wlan0\\n|enabled|enabled|no|client|no"
        "ap|wifi:wlan0\\n|enabled|enabled|no|ap|no"
        "one-adapter|wifi:wlan0\\n|enabled|enabled|no|none|no"
        "two-adapters|wifi:wlan0\\nwifi:wlan1\\n|enabled|enabled|no|none|no"
    )
    for row in "${wifi_cases[@]}"; do
        IFS='|' read -r name devices hardware software refuse active enable <<< "$row"
        run_wifi_state "$name" "$devices" "$hardware" "$software" "$refuse" "$active" "$enable"
        case "$name" in
            off-empty)
                assert_status "the Wi-Fi menu can be entered without an adapter" "0" "$WIFI_STATUS"
                assert_literal_line_substring "the enable row is offered without an adapter" "$icon_wifi_enable  $tr_enable_message" "$MENU_LOG"
                assert_lacks_literal_line "the hotspot row is hidden without an adapter" "$tr_hotspot_menu_prompt" "$MENU_LOG"
                assert_lacks_literal_line "the hidden-network row is hidden without an adapter" "$tr_hidden_message" "$MENU_LOG"
                assert_literal_line_substring "known connections stay reachable without an adapter" "$tr_known_connections_message" "$MENU_LOG"
                assert_literal_line_substring "the second render names the missing adapter" "$tr_no_wifi_interface" "$MENU_LOG"
                assert_regex_count "the enable row switches the radio on" "1" '^radio wifi on$' "$NM_STATE/calls"
                assert_empty_file "a successful enable shows no failure" "$MSG_LOG"
                ;;
            refused) assert_literal_line_substring "a refused enable is reported" "$tr_radio_change_failed $tr_wifi" "$MSG_LOG" ;;
            on-empty)
                assert_literal_line_substring "the no-adapter state is named" "$tr_no_wifi_interface" "$MENU_LOG"
                assert_lacks_literal_line "no hotspot row in the no-adapter state" "$tr_hotspot_menu_prompt" "$MENU_LOG"
                assert_lacks_literal_line "no hidden row in the no-adapter state" "$tr_hidden_message" "$MENU_LOG"
                assert_literal_line_substring "known connections are still offered" "$tr_known_connections_message" "$MENU_LOG"
                assert_lacks_literal_line "no enable row while the radio is on" "$icon_wifi_enable  $tr_enable_message" "$MENU_LOG"
                ;;
            off-adapter)
                assert_literal_line_substring "an adapter with the radio off still offers enable" "$icon_wifi_enable  $tr_enable_message" "$MENU_LOG"
                assert_lacks_literal_line "no hotspot row while the radio is off" "$tr_hotspot_menu_prompt" "$MENU_LOG"
                assert_lacks_literal_line "no hidden row while the radio is off" "$tr_hidden_message" "$MENU_LOG"
                ;;
            client) assert_literal_line_substring "a client connection is named" "--mesg $tr_status_message $tr_status_connected_to 'linuxtechmore' (wlan0)" "$MENU_LOG" ;;
            ap)
                assert_literal_line_substring "a running access point is named" "--mesg $tr_status_message $tr_hotspot_broadcasting 'linuxtechmore' (wlan0)" "$MENU_LOG"
                assert_lacks_literal_line "a running access point is not reported as a client" "$tr_status_connected_to 'linuxtechmore'" "$MENU_LOG"
                ;;
            one-adapter) assert_lacks_literal_line "one adapter offers no interface row" "$tr_interface_message" "$MENU_LOG" ;;
            two-adapters) assert_literal_line_substring "a second adapter adds the interface row" "$icon_interface  $tr_interface_message wlan0" "$MENU_LOG" ;;
        esac
    done

    set_devices ''
    reset_menu "$icon_close $tr_back"
    reset_logs
    (set +u; menu_hotspot) > /dev/null 2>&1
    assert_status "the hotspot menu returns without an adapter" "0" "$?"
    assert_literal_line_substring "the hotspot menu names the missing adapter" "$tr_no_wifi_interface" "$ERROR_LOG"
    assert_empty_file "the hotspot menu opens no menu" "$MENU_LOG"

    local row state refuse expected status_label
    local -a radio_cases=('accepted|no|0|an accepted switch reports success' 'refused|yes|1|a refused switch reports failure')
    for row in "${radio_cases[@]}"; do
        IFS='|' read -r state refuse expected status_label <<< "$row"
        printf 'disabled\n' > "$NM_STATE/wifi-sw"
        rm -f "$NM_STATE/refuse"
        [ "$refuse" = yes ] && touch "$NM_STATE/refuse"
        set_wifi_radio enabled
        assert_status "$status_label" "$expected" "$?"
    done
    rm -f "$NM_STATE/refuse"
}

test_case_missing_icon_font() {
    local work="$TEST_WORK" minimal_bin="$TEST_WORK/min" minimal_path tool checked_icon_name
    local prepare_status launcher_status expected_icon_count checked_icon_total
    export HOME="$work/home" XDG_CONFIG_HOME="$work/config" TMPDIR="$work/tmp"
    export NM_STATE="$work/state"
    export ROFI_ARGS_LOG="$work/rofi.args" ROFI_ROWS_LOG="$work/rofi.rows" ROFI_SELECTION_LOG="$work/rofi.selection"
    export LANG=C LC_ALL=C
    unset ROFI_NETWORK_MANAGER_THEME ROFI_THEME_NAME HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR
    mkdir -p "$XDG_CONFIG_HOME" "$NM_STATE" "$minimal_bin"

    # Keep the commands the launcher needs, but deliberately omit fc-list so the
    # host's fontconfig installation cannot satisfy the probe.
    for tool in bash basename cat dirname grep head mktemp readlink rm sed wc; do
        ln -sf "$(command -v "$tool")" "$minimal_bin/$tool"
    done
    test_install_stub system/startup-nmcli nmcli
    test_install_stub system/qr-signals-busctl busctl
    test_install_stub system/startup-text-only-rofi rofi
    test_reset_files "$NM_STATE/devices" "$NM_STATE/active" "$NM_STATE/calls"
    printf 'enabled\n' > "$NM_STATE/wifi-hw"
    printf 'enabled\n' > "$NM_STATE/wifi-sw"
    minimal_path="$work/bin:$minimal_bin"
    assert_command_status "the regression PATH has no fc-list" "1" \
        env PATH="$minimal_path" "$minimal_bin/bash" -c 'command -v fc-list'

    source "$REPO_DIR/modules/i18n.sh"
    test_reset_files "$work/prepare.out" "$work/prepare.err" "$work/icon-state" "$work/uncleared-icons"
    (
        PATH="$minimal_path"
        _script_dir="$REPO_DIR"
        for checked_icon_name in "${!icon_@}"; do
            unset "$checked_icon_name"
        done
        source "$REPO_DIR/modules/lib.sh"
        source "$REPO_DIR/modules/i18n.sh"
        # The application does not enable nounset while refreshing empty arrays.
        set +u
        source "$REPO_DIR/modules/core.sh"
        set -u
        source "$REPO_DIR/modules/profiles.sh"
        source "$REPO_DIR/modules/wifi.sh"
        source "$REPO_DIR/modules/ethernet.sh"
        source "$REPO_DIR/modules/hotspot.sh"
        source "$REPO_DIR/modules/airplane.sh"
        source "$REPO_DIR/modules/vpn.sh"
        source "$REPO_DIR/modules/speedtest.sh"

        prepare_status=0
        prepare_icon_font > "$work/prepare.out" 2> "$work/prepare.err" || prepare_status=$?
        printf 'prepare_status=%s\n' "$prepare_status" > "$work/icon-state"
        printf 'icons_dropped=%s\n' "$icons_dropped" >> "$work/icon-state"
        printf 'icon_on=%s\n' "$icon_on" >> "$work/icon-state"
        printf 'icon_off=%s\n' "$icon_off" >> "$work/icon-state"
        : > "$work/uncleared-icons"
        checked_icon_total=0
        for checked_icon_name in "${!icon_@}"; do
            checked_icon_total=$((checked_icon_total + 1))
            case "$checked_icon_name" in
                icon_on|icon_off) continue ;;
            esac
            if [ -n "${!checked_icon_name}" ]; then
                printf '%s\n' "$checked_icon_name" >> "$work/uncleared-icons"
            fi
        done
        printf 'icon_count=%s\n' "$checked_icon_total" >> "$work/icon-state"
    )
    prepare_status=$?

    assert_status "the icon-font fallback runs without fc-list" "0" "$prepare_status"
    assert_equal "prepare_icon_font returns success" "0" "$(sed -n 's/^prepare_status=//p' "$work/icon-state")"
    assert_equal "the fallback marks icons as dropped" "yes" "$(sed -n 's/^icons_dropped=//p' "$work/icon-state")"
    assert_equal "the ON toggle becomes text" "$tr_on" "$(sed -n 's/^icon_on=//p' "$work/icon-state")"
    assert_equal "the OFF toggle becomes text" "$tr_off" "$(sed -n 's/^icon_off=//p' "$work/icon-state")"
    expected_icon_count=$(grep -hE '^icon_[a-z0-9_]+=' "$REPO_DIR"/modules/*.sh | wc -l | tr -d ' ')
    assert_equal "the fallback inspects every declared icon" "$expected_icon_count" "$(sed -n 's/^icon_count=//p' "$work/icon-state")"
    assert_equal "every non-toggle icon is cleared" "" "$(cat "$work/uncleared-icons")"
    assert_empty_file "the fallback prints no stdout" "$work/prepare.out"
    assert_equal "the fallback prints the missing-font warning" "$tr_warn_missing_icon_font" "$(cat "$work/prepare.err")"

    export ROFI_EXIT_LABEL="$tr_exit"
    printf '%s\n' "  $tr_wifi" "  $tr_wired" "  $tr_vpn_short" "  $tr_saved_connections" \
        "  $tr_status_short" "  $tr_airplane_mode_message" " $tr_exit" > "$work/expected-rows"
    test_reset_files "$work/launcher.out" "$work/launcher.err" "$ROFI_ARGS_LOG" "$ROFI_ROWS_LOG" "$ROFI_SELECTION_LOG"
    test_run_tracked env --default-signal=INT --default-signal=TERM PATH="$minimal_path" \
        "$minimal_bin/bash" "$REPO_DIR/hyprltm-net.sh" > "$work/launcher.out" 2> "$work/launcher.err"
    launcher_status=$?

    assert_status "the text-only launcher exits cleanly" "0" "$launcher_status"
    assert_empty_file "the text-only launcher prints no stdout" "$work/launcher.out"
    assert_equal "the launcher prints the missing-font warning" "$tr_warn_missing_icon_font" "$(cat "$work/launcher.err")"
    assert_byte_equal "the launcher renders the complete main menu as text" "$work/expected-rows" "$ROFI_ROWS_LOG"
    assert_equal "the text-only Exit row remains selectable" " $tr_exit" "$(cat "$ROFI_SELECTION_LOG")"
    assert_fixed_count "the launcher uses an icon-free prompt" "1" "[$tr_network_manager_prompt]" "$ROFI_ARGS_LOG"
    assert_literal_line_substring "the launcher explains the text-only fallback" "$tr_icons_hidden" "$ROFI_ARGS_LOG"
}

test_domain_run "$@"
