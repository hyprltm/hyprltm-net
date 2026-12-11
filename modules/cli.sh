# =============================================================================
#                          COMMAND-LINE INTERFACE
# =============================================================================
#
# hyprltm-net.sh sources this after lib.sh and i18n.sh and before the UI modules,
# so `--help`, `--version`, and `status` work on a host without rofi, and `status`
# never needs a display. The menu keeps using the translated strings; this module
# answers in English because its output is meant for scripts and status bars.

# =============================================================================
#                              JSON OUTPUT
# =============================================================================

# JSON strings are UTF-8 and require the five escapes below plus a \u form for
# the remaining control characters. A connection name is arbitrary text that may
# carry a quote, so every value goes through here instead of being spliced in raw.
# Usage: json_string <value>
json_string() {
    local value="$1" encoded="" char code i

    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"

    for (( i = 0; i < ${#value}; i++ )); do
        char="${value:i:1}"
        case "$char" in
            $'\n') encoded+='\n' ;;
            $'\r') encoded+='\r' ;;
            $'\t') encoded+='\t' ;;
            [[:cntrl:]])
                printf -v code '\\u%04x' "'$char"
                encoded+="$code"
                ;;
            *) encoded+="$char" ;;
        esac
    done

    printf '"%s"' "$encoded"
}

# Text status is meant for a terminal. nmcli's tabular output can carry control
# bytes from a connection name, so render them visibly instead of forwarding them.
# Usage: terminal_safe_text <value>
terminal_safe_text() {
    local text="$1" escaped="" char code i

    for (( i = 0; i < ${#text}; i++ )); do
        char="${text:i:1}"
        case "$char" in
            $'\t') escaped+='\t' ;;
            [[:cntrl:]])
                printf -v code '\\x%02x' "'$char"
                escaped+="$code"
                ;;
            *)
                if LC_ALL=C printf -v code '%d' "'$char" 2>/dev/null &&
                    [ "$code" -ge 128 ] && [ "$code" -le 159 ]; then
                    printf -v code '\\x%02x' "$code"
                    escaped+="$code"
                else
                    escaped+="$char"
                fi
                ;;
        esac
    done

    printf '%s' "$escaped"
}

# nmcli prints -- in place of a connection name when the device carries none, so
# that one value becomes null instead of a quoted sentinel. An empty value is
# null too, which is what a failed field read leaves behind.
# Usage: json_optional_string <value>
json_optional_string() {
    if [ -z "$1" ] || [ "$1" = "--" ]; then
        printf 'null'
    else
        json_string "$1"
    fi
}

# The active and device rows are collected as arrays, so a free-text name
# never crosses a terse row and a newline stays inside json_string.
# Usage: json_active_connections
json_active_connections() {
    local i separator="no"

    for i in "${!_status_active_names[@]}"; do
        if [ "$separator" = "yes" ]; then
            printf ',\n'
        fi
        separator="yes"
        printf '    {"name": %s, "type": %s, "device": %s}' \
            "$(json_string "${_status_active_names[$i]}")" \
            "$(json_string "${_status_active_types[$i]}")" \
            "$(json_string "${_status_active_devices[$i]}")"
    done

    if [ "$separator" = "yes" ]; then
        printf '\n'
    fi
}

# Usage: json_devices
json_devices() {
    local i separator="no"

    for i in "${!_status_device_names[@]}"; do
        if [ "$separator" = "yes" ]; then
            printf ',\n'
        fi
        separator="yes"
        printf '    {"device": %s, "type": %s, "state": %s, "connection": %s}' \
            "$(json_string "${_status_device_names[$i]}")" \
            "$(json_string "${_status_device_types[$i]}")" \
            "$(json_string "${_status_device_states[$i]}")" \
            "$(json_optional_string "${_status_device_connections[$i]}")"
    done

    if [ "$separator" = "yes" ]; then
        printf '\n'
    fi
}

# =============================================================================
#                              STATUS COLLECTION
# =============================================================================

_status_wifi_hardware=""
_status_wifi_software=""
_status_wifi_interface=""
_status_wifi_connected="false"
_status_radio=""
_status_devices=""
_status_active_connections=""
_status_device_table=""
_status_active_names=()
_status_active_types=()
_status_active_devices=()
_status_device_names=()
_status_device_types=()
_status_device_states=()
_status_device_connections=()

# Every query is captured and checked before either format prints. The text table
# is collected for both forms so a single status invocation has one complete
# NetworkManager snapshot and a failed query can never leave a partial success.
# The connection names are read one value at a time; --escape yes handles colons
# but not newlines, and a name is free text.
# Usage: status_collect
status_collect() {
    local row collection_status=0 error_line="" error_captured=no
    local stderr_file name i
    local -a fields

    _status_wifi_hardware=""
    _status_wifi_software=""
    _status_wifi_interface=""
    _status_wifi_connected="false"
    _status_radio=""
    _status_devices=""
    _status_active_connections=""
    _status_device_table=""
    _status_active_names=()
    _status_active_types=()
    _status_active_devices=()
    _status_device_names=()
    _status_device_types=()
    _status_device_states=()
    _status_device_connections=()

    stderr_file=$(mktemp "${TMPDIR:-/tmp}/hyprltm-status.XXXXXX") || stderr_file=/dev/null

    _status_radio=$(LC_ALL=C nmcli --colors no --escape yes --terse --fields WIFI-HW,WIFI radio 2>"$stderr_file") || {
        collection_status=1
        if [ "$error_captured" = no ]; then
            error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
            error_captured=yes
        fi
    }
    _status_devices=$(LC_ALL=C nmcli --colors no --escape yes --terse --fields DEVICE,TYPE,STATE device status 2>"$stderr_file") || {
        collection_status=1
        if [ "$error_captured" = no ]; then
            error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
            error_captured=yes
        fi
    }
    _status_active_connections=$(LC_ALL=C nmcli --colors no --escape yes --terse --fields UUID,TYPE,DEVICE connection show --active 2>"$stderr_file") || {
        collection_status=1
        if [ "$error_captured" = no ]; then
            error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
            error_captured=yes
        fi
    }
    _status_device_table=$(LC_ALL=C nmcli --colors no device status 2>"$stderr_file") || {
        collection_status=1
        if [ "$error_captured" = no ]; then
            error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
            error_captured=yes
        fi
    }

    if [ "$collection_status" -ne 0 ]; then
        if [ -n "$error_line" ]; then
            printf 'Error: failed to query NetworkManager status: %s\n' "$(terminal_safe_text "$error_line")" >&2
        else
            printf '%s\n' 'Error: failed to query NetworkManager status.' >&2
        fi
        [ "$stderr_file" = /dev/null ] || rm -f -- "$stderr_file"
        return 1
    fi

    while IFS= read -r row; do
        read_terse_fields "$row" 2 fields || continue
        _status_wifi_hardware="${fields[0]}"
        _status_wifi_software="${fields[1]}"
    done <<< "$_status_radio"

    while IFS= read -r row; do
        [ -n "$row" ] || continue
        read_terse_fields "$row" 3 fields || continue
        _status_device_names+=("${fields[0]}")
        _status_device_types+=("${fields[1]}")
        _status_device_states+=("${fields[2]}")
    done <<< "$_status_devices"

    while IFS= read -r row; do
        [ -n "$row" ] || continue
        read_terse_fields "$row" 3 fields || continue
        if ! name=$(LC_ALL=C nmcli -e no -g connection.id connection show uuid "${fields[0]}" 2>"$stderr_file"); then
            collection_status=1
            if [ "$error_captured" = no ]; then
                error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
                error_captured=yes
            fi
            continue
        fi
        _status_active_types+=("${fields[1]}")
        _status_active_devices+=("${fields[2]}")
        _status_active_names+=("$name")
    done <<< "$_status_active_connections"

    for i in "${!_status_device_names[@]}"; do
        if ! name=$(LC_ALL=C nmcli -e no -g GENERAL.CONNECTION device show "${_status_device_names[$i]}" 2>"$stderr_file"); then
            collection_status=1
            if [ "$error_captured" = no ]; then
                error_line=$(head -n 1 -- "$stderr_file" 2>/dev/null)
                error_captured=yes
            fi
            name=""
        fi
        _status_device_connections+=("$name")
    done

    [ "$stderr_file" = /dev/null ] || rm -f -- "$stderr_file"

    if [ "$collection_status" -ne 0 ]; then
        if [ -n "$error_line" ]; then
            printf 'Error: failed to query NetworkManager status: %s\n' "$(terminal_safe_text "$error_line")" >&2
        else
            printf '%s\n' 'Error: failed to query NetworkManager status.' >&2
        fi
        return 1
    fi

    for i in "${!_status_device_names[@]}"; do
        if [ "${_status_device_types[$i]}" = "wifi" ]; then
            [ -n "$_status_wifi_interface" ] || _status_wifi_interface="${_status_device_names[$i]}"
            if [ "${_status_device_names[$i]}" = "$_status_wifi_interface" ] && [ "${_status_device_states[$i]}" = "connected" ]; then
                _status_wifi_connected="true"
            fi
        fi
    done
}

# Usage: print_status_json
print_status_json() {
    status_collect || return 1

    printf '{\n'
    printf '  "schema": 1,\n'
    printf '  "wifi": {\n'
    printf '    "hardware": %s,\n' "$(json_optional_string "$_status_wifi_hardware")"
    printf '    "software": %s,\n' "$(json_optional_string "$_status_wifi_software")"
    printf '    "interface": %s,\n' "$(json_optional_string "$_status_wifi_interface")"
    printf '    "connected": %s\n' "$_status_wifi_connected"
    printf '  },\n'
    printf '  "active": [\n'
    json_active_connections
    printf '  ],\n'
    printf '  "devices": [\n'
    json_devices
    printf '  ]\n'
    printf '}\n'
}

# Fallback device table built from the collected fields when the raw nmcli
# table has an extra line.
print_device_table() {
    local i name_width=6 type_width=4 state_width=5 connection

    for i in "${!_status_device_names[@]}"; do
        [ "${#_status_device_names[$i]}" -le "$name_width" ] || name_width="${#_status_device_names[$i]}"
        [ "${#_status_device_types[$i]}" -le "$type_width" ] || type_width="${#_status_device_types[$i]}"
        [ "${#_status_device_states[$i]}" -le "$state_width" ] || state_width="${#_status_device_states[$i]}"
    done

    printf '  %-*s  %-*s  %-*s  %s\n' \
        "$name_width" "DEVICE" "$type_width" "TYPE" "$state_width" "STATE" "CONNECTION"
    for i in "${!_status_device_names[@]}"; do
        connection="${_status_device_connections[$i]}"
        [ -n "$connection" ] || connection="--"
        printf '  %-*s  %-*s  %-*s  %s\n' \
            "$name_width" "$(terminal_safe_text "${_status_device_names[$i]}")" \
            "$type_width" "$(terminal_safe_text "${_status_device_types[$i]}")" \
            "$state_width" "$(terminal_safe_text "${_status_device_states[$i]}")" \
            "$(terminal_safe_text "$connection")"
    done
}

# The raw nmcli table keeps its alignment, but a connection name with a newline
# adds a line that is not a device. One line per device plus the header proves the
# table is intact; when it is not, the table is built from the safe fields.
# Usage: print_status_text
print_status_text() {
    local row table_rows
    local -a table_lines=()

    status_collect || return 1

    if [ -z "$_status_wifi_interface" ]; then
        printf 'Wi-Fi      no interface\n'
    elif [ "$_status_wifi_connected" = "true" ]; then
        printf 'Wi-Fi      connected on %s\n' "$(terminal_safe_text "$_status_wifi_interface")"
    else
        printf 'Wi-Fi      not connected on %s\n' "$(terminal_safe_text "$_status_wifi_interface")"
    fi

    printf 'Radio      hardware %s, software %s\n' \
        "${_status_wifi_hardware:-unknown}" "${_status_wifi_software:-unknown}"

    printf 'Devices\n'
    table_rows=$(( ${#_status_device_names[@]} + 1 ))
    [ -z "$_status_device_table" ] || mapfile -t table_lines <<< "$_status_device_table"
    if [ "${#table_lines[@]}" -eq "$table_rows" ]; then
        for row in "${table_lines[@]}"; do
            printf '  %s\n' "$(terminal_safe_text "$row")"
        done
    else
        print_device_table
    fi
}

# Usage: run_status [--json]
run_status() {
    local format="text"

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --json) format="json" ;;
            *)
                printf 'hyprltm-net: status: unrecognized argument: %s\n' "$1" >&2
                return 1
                ;;
        esac
        shift
    done

    if ! tool_exists nmcli; then
        # Status output is read by scripts, so this literal stays English like the
        # rest of the command line rather than using a translated menu string.
        printf '%s\n' "Error: nmcli is not installed." >&2
        install_hint "$(distro_family)" nmcli >&2
        return 2
    fi

    if [ "$format" = "json" ]; then
        print_status_json
    else
        print_status_text
    fi
}

# =============================================================================
#                              HELP AND VERSION
# =============================================================================

# Usage: print_usage
print_usage() {
    cat <<'EOF'
Usage: hyprltm-net [COMMAND | OPTION]

  (no argument)   Open the network menu
  status          Print the network state
  status --json   Print the network state as JSON

  -h, --help      Show this help
  -V, --version   Show the version
EOF
}

# Usage: print_help
print_help() {
    print_usage
    cat <<'EOF'

Keyboard:
  Ctrl+Q  Share via QR Code
  Ctrl+R  Rename connection
  Ctrl+S  Edit the stored secret
  Ctrl+X  Forget connection
  Ctrl+O  Connection details
  F5      Rescan

  The chords work in the Wi-Fi menu and in the available networks list. A saved
  Wi-Fi connection opened from Known connections shows the same actions as rows
  instead, so a menu is never the only way to reach them.

Environment:
  ROFI_THEME_NAME             Palette name, or auto to follow a generated palette
  ROFI_NETWORK_MANAGER_THEME  Full path to a theme file
  ROFI_THEME_OPACITY          Generated palette opacity, 1-99; 100 disables the override (default 94)
  SPEEDTEST_PING_HOST         Host the speed test pings (default 1.1.1.1)

Configuration: ~/.config/hyprltm/hyprltm-net.conf

The menus follow your locale. These commands answer in English, so a script can
read them without depending on the language of the machine.

Exit status: 0 success, 1 usage or NetworkManager query error, 2 a required tool is missing.
EOF
}

# The header comment is the only stamped version string, and a second constant
# would be one more place a release has to remember. The header lives in the
# entry script, which the installer copies as `hyprltm-net` without the .sh
# suffix, so it is read from the file that called this function rather than
# from a fixed name beside the modules. A missing file leaves the version
# unknown.
# Usage: print_version
print_version() {
    local line="" version=""
    local entry_script="${BASH_SOURCE[1]:-${_script_dir:-.}/hyprltm-net.sh}"

    if [ -r "$entry_script" ]; then
        while IFS= read -r line; do
            case "$line" in
                '# Version: '*) version="${line#\# Version: }"; break ;;
            esac
        done < "$entry_script"
    fi

    printf 'hyprltm-net %s\n' "${version:-unknown}"
}
