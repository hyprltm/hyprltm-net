# =============================================================================
#                          SHARED PARSING HELPERS
# =============================================================================

# nmcli terse rows escape `:` and `\` inside a value, so a colon in an SSID or a
# device name no longer marks a field boundary. Callers ask for `--escape yes`;
# the last field absorbs any remaining separator because it has no next boundary.
# Usage: read_terse_fields <line> <field-count> <array-name>
read_terse_fields() {
    local -n out_fields=$3
    local rest="$1" count="$2"
    local value="" char field=0 i escaped=no
    out_fields=()

    (( count > 0 )) || return 1

    for (( i = 0; i < ${#rest}; i++ )); do
        char="${rest:i:1}"
        if [ "$escaped" = yes ]; then
            case "$char" in
                ':'|\\ ) value+="$char" ;;
                *) value+="\\$char" ;;
            esac
            escaped=no
            continue
        fi

        case "$char" in
            \\ ) escaped=yes ;;
            ':')
                if (( field < count - 1 )); then
                    out_fields+=("$value")
                    value=""
                    field=$((field + 1))
                else
                    value+=":"
                fi
                ;;
            *) value+="$char" ;;
        esac
    done

    [ "$escaped" = no ] || return 1

    out_fields+=("$value")
    (( ${#out_fields[@]} == count ))
}

# A rofi row is one line, but a connection name from NetworkManager can carry a
# newline. Replace the line breaks for display; the UUID remains the identity and
# the raw name stays in notifications and JSON.
# Usage: single_line_text <value>
single_line_text() {
    local value="$1"
    value="${value//$'\n'/ }"
    value="${value//$'\r'/ }"
    printf '%s' "$value"
}

# The menu message content fits 59 monospace cells at the default 640 px window
# and 12 pt font. Keep one cell of margin so a rendered line never wraps.
status_message_columns=58

# Usage: shorten_text <text> <max-characters>
# Flattens the value to one line and keeps complete words that fit with one
# trailing ellipsis. A trailing word of three characters or fewer is dropped so
# the cut does not dangle on an article or a preposition ("The", "في"); an
# uppercase ASCII acronym such as VPN is kept. Only a first word longer than the
# limit is cut by character.
shorten_text() {
    local text="$1"
    local max_characters="${2:-40}"
    local result="" word candidate trailing_word

    text=$(single_line_text "$text")
    [ "${max_characters:-0}" -ge 1 ] 2>/dev/null || max_characters=1
    if [ "${#text}" -le "$max_characters" ]; then
        printf '%s\n' "$text"
        return 0
    fi

    read -r -a words <<< "$text"
    for word in "${words[@]}"; do
        if [ -z "$result" ]; then
            candidate="$word"
        else
            candidate="$result $word"
        fi
        if [ "$((${#candidate} + 1))" -gt "$max_characters" ]; then
            break
        fi
        result="$candidate"
    done

    if [ -z "$result" ]; then
        printf '%s…\n' "${text:0:$((max_characters - 1))}"
        return 0
    fi

    # English articles and Arabic prepositions are short, so a length test drops
    # them without a word list. Repeating the test also clears a run such as
    # "For The" that would otherwise leave "For" exposed at the cut.
    while [ "${result% *}" != "$result" ]; do
        trailing_word="${result##* }"
        if [ "${#trailing_word}" -gt 3 ] || [[ "$trailing_word" =~ ^[A-Z]+$ ]]; then
            break
        fi
        result="${result% *}"
    done

    printf '%s…\n' "$result"
}

# Usage: fill_message <template> [name=value ...]
# Replaces {name} tokens so a translated sentence can order its variables
# itself instead of concatenating an English tail.
fill_message() {
    local template="$1" pair name value prefix suffix
    shift
    for pair in "$@"; do
        name="${pair%%=*}"
        value="${pair#*=}"
        prefix="${template%%\{"$name"\}*}"
        [ "$prefix" != "$template" ] || continue
        suffix="${template#*\{"$name"\}}"
        template="$prefix$value$suffix"
    done
    printf '%s\n' "$template"
}

# rofi -format i answers with the index of the row it was given. A non-number or a
# number past the last row means the menu was dismissed or answered oddly. The
# Back row sits one past the last item, so callers also compare a valid index
# against the item count before indexing their arrays.
# Usage: is_valid_index <answer> <row-count>
is_valid_index() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( $1 < $2 ))
}

# --- input validation ----------------------------------------------------------

# inet_pton rejects leading zeros, so the octet pattern does too.
_ipv4_octet_regex='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
_ipv4_address_regex="(${_ipv4_octet_regex}\\.){3}${_ipv4_octet_regex}"
_ipv4_prefix_regex='(3[0-2]|[12]?[0-9])'

# IPv6 forms include ::, an embedded IPv4 address, and ::ffff:0:0/96. Each
# alternative stays on its own line for readability.
_ipv6_group_regex='[0-9A-Fa-f]{1,4}'
_ipv6_address_regex="(((${_ipv6_group_regex}:){7}${_ipv6_group_regex})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,7}:)"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,6}:${_ipv6_group_regex})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,5}(:${_ipv6_group_regex}){1,2})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,4}(:${_ipv6_group_regex}){1,3})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,3}(:${_ipv6_group_regex}){1,4})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,2}(:${_ipv6_group_regex}){1,5})"
_ipv6_address_regex+="|(${_ipv6_group_regex}:((:${_ipv6_group_regex}){1,6}))"
_ipv6_address_regex+="|(:((:${_ipv6_group_regex}){1,7}|:))"
_ipv6_address_regex+="|(::(ffff(:0{1,4}){0,1}:){0,1}${_ipv4_address_regex})"
_ipv6_address_regex+="|((${_ipv6_group_regex}:){1,4}:${_ipv4_address_regex}))"
_ipv6_prefix_regex='(12[0-8]|1[01][0-9]|[1-9]?[0-9])'

# An SSID is a byte string of 1 to 32 octets, not characters. A pasted line break
# would end the rofi row and cannot be part of a name.
# Usage: is_valid_ssid <ssid>
is_valid_ssid() {
    case "$1" in
        ''|*$'\n'*|*$'\r'*) return 1 ;;
    esac

    [ "$(printf '%s' "$1" | wc -c)" -le 32 ]
}

# A WPA-PSK passphrase is 8 to 63 printable ASCII characters, or 64
# hexadecimal digits for a raw key. WPA3 SAE accepts any nonempty single-line
# value.
# Usage: is_valid_wpa_psk <value>
is_valid_wpa_psk() {
    local byte_count

    case "$1" in
        *$'\n'*|*$'\r'*) return 1 ;;
    esac

    if [[ "$1" =~ ^[0-9A-Fa-f]{64}$ ]]; then
        return 0
    fi

    # 802.11i defines the passphrase as printable ASCII, so a non-ASCII value
    # is rejected even when its UTF-8 length fits.
    [ -z "$(printf '%s' "$1" | LC_ALL=C tr -d '\040-\176')" ] || return 1

    byte_count=$(printf '%s' "$1" | wc -c)
    [ "$byte_count" -ge 8 ] && [ "$byte_count" -le 63 ]
}

# Usage: is_valid_sae_password <value>
is_valid_sae_password() {
    case "$1" in
        ''|*$'\n'*|*$'\r'*) return 1 ;;
    esac

    return 0
}

# Usage: is_valid_ipv4_address <value>
is_valid_ipv4_address() {
    [[ "$1" =~ ^${_ipv4_address_regex}$ ]]
}

# Usage: is_valid_ipv4_cidr <value>
is_valid_ipv4_cidr() {
    [[ "$1" =~ ^${_ipv4_address_regex}/(${_ipv4_prefix_regex})$ ]]
}

# Usage: is_valid_ipv6_address <value>
is_valid_ipv6_address() {
    [[ "$1" =~ ^${_ipv6_address_regex}$ ]]
}

# Usage: is_valid_ipv6_cidr <value>
is_valid_ipv6_cidr() {
    [[ "$1" =~ ^${_ipv6_address_regex}/(${_ipv6_prefix_regex})$ ]]
}

# A DNS entry is a plain family address, optionally followed by # and the SNI
# server name. nmcli also accepts dns+udp:// and dns+tls:// URIs, but this menu
# offers plain servers only, so a URI gets a clear error instead of a half check.
# Usage: is_valid_dns_server <family> <entry>
is_valid_dns_server() {
    local family="$1" entry="$2" address="${2%%#*}"

    if [ "$address" != "$entry" ]; then
        case "${entry#*#}" in
            ''|*[!A-Za-z0-9._-]*) return 1 ;;
        esac
    fi

    case "$family" in
        4) is_valid_ipv4_address "$address" ;;
        6) is_valid_ipv6_address "$address" ;;
        *) return 1 ;;
    esac
}

# Usage: is_valid_ipv4_dns_server <entry>
is_valid_ipv4_dns_server() {
    is_valid_dns_server 4 "$1"
}

# Usage: is_valid_ipv6_dns_server <entry>
is_valid_ipv6_dns_server() {
    is_valid_dns_server 6 "$1"
}

# Splits on commas and validates every non-empty trimmed entry. nmcli skips an
# empty slot, so "1.1.1.1,,8.8.8.8" is accepted, but a list with no entry is not.
# Usage: is_valid_entry_list <text> <validator>
is_valid_entry_list() {
    local text="$1" validator="$2" entry validated=0
    local -a entries=()

    [ -n "$text" ] || return 1
    IFS=',' read -r -a entries <<< "$text"

    for entry in "${entries[@]}"; do
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        [ -n "$entry" ] || continue
        "$validator" "$entry" || return 1
        validated=$((validated + 1))
    done

    [ "$validated" -gt 0 ]
}

# Usage: is_valid_ipv4_cidr_list <text>
is_valid_ipv4_cidr_list() {
    is_valid_entry_list "$1" is_valid_ipv4_cidr
}

# Usage: is_valid_ipv6_cidr_list <text>
is_valid_ipv6_cidr_list() {
    is_valid_entry_list "$1" is_valid_ipv6_cidr
}

# Usage: is_valid_ipv4_dns_list <text>
is_valid_ipv4_dns_list() {
    is_valid_entry_list "$1" is_valid_ipv4_dns_server
}

# Usage: is_valid_ipv6_dns_list <text>
is_valid_ipv6_dns_list() {
    is_valid_entry_list "$1" is_valid_ipv6_dns_server
}

# Usage: temporary_connection_id <base-name>
# A creation flow needs an identity it can clean up without guessing from an SSID.
# Bash provides both values, so this adds no external dependency.
temporary_connection_id() {
    printf '%s [hyprltm-%s-%s]\n' "$1" "$BASHPID" "$RANDOM"
}

# Usage: connection_uuid_by_id <connection-id>
# The id selector disambiguates a temporary profile from saved profiles that share
# its SSID or display name.
connection_uuid_by_id() {
    nmcli -e no -g connection.uuid connection show id "$1"
}

# Usage: nmcli_devices_by_type <type-pattern>
# Returns 2 when the device query fails or a row is malformed.
nmcli_devices_by_type() {
    local wanted_type="$1" row rows query_status
    local -a fields matches=()

    rows=$(nmcli --colors no --escape yes --terse --fields TYPE,DEVICE device status)
    query_status=$?
    [ "$query_status" -eq 0 ] || return 2
    [ -n "$rows" ] || return 0

    while IFS= read -r row; do
        read_terse_fields "$row" 2 fields || return 2
        [[ "${fields[0]}" =~ $wanted_type ]] && matches+=("${fields[1]}")
    done <<< "$rows"

    [ "${#matches[@]}" -eq 0 ] || printf '%s\n' "${matches[@]}"
}

# One saved-connection list per render. STATE is empty for an inactive profile,
# which saves a lookup per profile; each name is read by UUID so a colon or
# newline in it never reaches a terse row.
# Usage: nmcli_connection_rows <uuid-array> <type-array> <state-array> <name-array>
nmcli_connection_rows() {
    local -n out_uuids=$1 out_types=$2 out_states=$3 out_names=$4
    local row rows query_status name
    local -a fields

    out_uuids=()
    out_types=()
    out_states=()
    out_names=()

    # NAME can contain a newline, which --escape yes does not escape. Read the
    # safe fields as a row and resolve each name on its own, where a newline is
    # data instead of a row delimiter.
    rows=$(nmcli --colors no --escape yes --terse --fields UUID,TYPE,STATE connection show)
    query_status=$?
    [ "$query_status" -eq 0 ] || return 2
    [ -n "$rows" ] || return 0

    while IFS= read -r row; do
        read_terse_fields "$row" 3 fields || return 2
        name=$(nmcli -e no -g connection.id connection show uuid "${fields[0]}") || return 2
        out_uuids+=("${fields[0]}")
        out_types+=("${fields[1]}")
        out_states+=("${fields[2]}")
        out_names+=("$name")
    done <<< "$rows"
}

# A UUID is unique, but a substring test would also match a row that merely
# contains it, so the active list is compared row by row. The contract is
# 0 active, 1 inactive, 2 unknown; unknown is never treated as inactive.
# Usage: connection_is_active <uuid>
connection_is_active() {
    local wanted_uuid="$1" active_uuid active_rows query_status

    active_rows=$(nmcli --colors no --escape no --terse --fields UUID connection show --active)
    query_status=$?
    [ "$query_status" -eq 0 ] || return 2

    while IFS= read -r active_uuid; do
        [ "$active_uuid" = "$wanted_uuid" ] && return 0
    done <<< "$active_rows"

    return 1
}

# Only a successful active-list query that does not contain the UUID proves
# inactivity. A status-2 query returns false here, so a caller that must tell
# unknown from inactive checks connection_is_active directly.
connection_is_inactive() {
    local status
    connection_is_active "$1"
    status=$?
    [ "$status" -eq 1 ]
}

# The active list carries the device on the same row, so a caller that already
# knows the UUID does not have to search rendered device output.
# Usage: active_connection_device <uuid> <device-var>
active_connection_device() {
    local -n out_device=$2
    local wanted_uuid="$1" row
    local -a fields

    out_device=""

    while IFS= read -r row; do
        read_terse_fields "$row" 2 fields || continue
        [ "${fields[0]}" = "$wanted_uuid" ] || continue
        out_device="${fields[1]}"
        return 0
    done < <(nmcli --colors no --escape yes --terse --fields UUID,DEVICE connection show --active)

    return 1
}

# One mode per UUID for the life of the process; see wifi_profile_mode.
declare -A _wifi_profile_modes=()

# A stored profile's mode is fixed for the life of the profile: this program
# creates and deletes profiles, and a UUID is never reused, so one read per UUID
# per run is enough. The caller passes the variable name because a command
# substitution would run the helper in a subshell and drop the cache.
# Returns 0 for infrastructure or ap, 2 for a failed query, and 3 for any other
# mode; an unsupported mode is skipped instead of aborting the caller's list.
# Usage: wifi_profile_mode <uuid> <mode-var>
wifi_profile_mode() {
    local uuid="$1" resolved_mode
    local -n out_mode=$2

    out_mode=""
    if [ -z "${_wifi_profile_modes[$uuid]+set}" ]; then
        if ! resolved_mode=$(nmcli -e no -g 802-11-wireless.mode connection show "$uuid" 2>/dev/null); then
            return 2
        fi
        case "$resolved_mode" in
            infrastructure|ap) _wifi_profile_modes["$uuid"]="$resolved_mode" ;;
            *) out_mode="$resolved_mode"; return 3 ;;
        esac
    fi
    out_mode="${_wifi_profile_modes[$uuid]}"
    return 0
}

# nmcli cannot list a setting property, so the SSID still costs one call per
# wireless profile. The two properties travel together in that call, which halves
# the reads, and a caller in the main shell also warms the mode cache. The output
# is self-describing, so a missing line leaves its variable empty instead of
# moving the other value into the wrong position. Returns 0 with the raw mode when
# the query succeeds, and 2 only when the query fails.
# Usage: nmcli_wifi_profile_fields <uuid> <ssid-var> <mode-var>
nmcli_wifi_profile_fields() {
    local uuid="$1"
    local -n out_ssid=$2 out_mode=$3
    local row rows query_status

    out_ssid=""
    out_mode=""

    rows=$(nmcli -e no -t -f 802-11-wireless.ssid,802-11-wireless.mode connection show "$uuid" 2>/dev/null)
    query_status=$?
    while IFS= read -r row; do
        case "$row" in
            '802-11-wireless.ssid:'*) out_ssid="${row#802-11-wireless.ssid:}" ;;
            '802-11-wireless.mode:'*) out_mode="${row#802-11-wireless.mode:}" ;;
        esac
    done <<< "$rows"

    # An nmcli too old for the multi-field form answers nothing or rejects the
    # fields; the two single-field calls keep the profile usable at the old cost.
    if [ "$query_status" -ne 0 ] || [ -z "$out_mode" ]; then
        out_ssid=$(nmcli -e no -g 802-11-wireless.ssid connection show "$uuid" 2>/dev/null) || return 2
        out_mode=$(nmcli -e no -g 802-11-wireless.mode connection show "$uuid" 2>/dev/null) || return 2
    fi
    case "$out_mode" in
        infrastructure|ap) _wifi_profile_modes["$uuid"]="$out_mode" ;;
    esac
    return 0
}

# Returns 0 for a WEP profile, 1 for an open profile, and 2 when the key type is
# unknown or the query fails. A status-2 answer keeps the edit path closed.
wifi_profile_has_wep_key() {
    local uuid="$1" wep_key_type
    if ! wep_key_type=$(nmcli -e no -g 802-11-wireless-security.wep-key-type connection show "$uuid"); then
        return 2
    fi
    case "$wep_key_type" in
        ''|0|unknown) return 1 ;;
        key|passphrase|1|2) return 0 ;;
        *) return 2 ;;
    esac
}

# =============================================================================
#                       CAPABILITY AND TIMEOUT HELPERS
# =============================================================================

# The tools this program probes once at startup, including the required rofi and
# nmcli, so a menu render never repeats a PATH lookup.
declare -A _tool_available=()

# Usage: tool_exists <name>
tool_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Usage: detect_capabilities
detect_capabilities() {
    local tool

    for tool in nmcli rofi qrencode notify-send busctl bluetoothctl iw dnsmasq curl ping xdg-open timeout gdbus dbus-send; do
        if tool_exists "$tool"; then
            _tool_available["$tool"]="yes"
        else
            _tool_available["$tool"]="no"
        fi
    done
}

# A caller that runs before detection gets "no", so an optional feature stays off
# instead of failing on a command that was never checked.
# Usage: has_tool <name>
has_tool() {
    [ "${_tool_available[$1]:-no}" = "yes" ]
}

# NetworkManager loads each VPN type from a plugin that registers a .name file in
# its own VPN directory. WireGuard is built into NetworkManager, so only the
# OpenVPN import needs this probe. The patterns cover the lib, lib64, multiarch,
# and /usr/local layouts; nullglob keeps a missing file from looking like a hit.
# Usage: vpn_plugin_available <plugin-id>
vpn_plugin_available() {
    local plugin="$1"
    (
        shopt -s nullglob
        local -a registrations=(
            /usr/lib/NetworkManager/VPN/org.freedesktop.NetworkManager."$plugin".name
            /usr/lib64/NetworkManager/VPN/org.freedesktop.NetworkManager."$plugin".name
            /usr/lib/*/NetworkManager/VPN/org.freedesktop.NetworkManager."$plugin".name
            /usr/local/lib/NetworkManager/VPN/org.freedesktop.NetworkManager."$plugin".name
        )
        [ "${#registrations[@]}" -gt 0 ]
    )
}

# Hyprland rounds toplevel windows, not layer surfaces. Mirror an explicitly set
# decoration:rounding so rofi's window matches the rest of the desktop; an unset
# option leaves the bundled theme radius in place.
rofi_radius_args=()

# Usage: detect_rofi_radius
detect_rofi_radius() {
    rofi_radius_args=()

    [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || return 0
    tool_exists hyprctl || return 0

    local rounding_json rounding_radius
    rounding_json=$(hyprctl -j getoption decoration:rounding 2>/dev/null) || return 0
    printf '%s\n' "$rounding_json" | grep -Eq '"set"[[:space:]]*:[[:space:]]*true' || return 0

    rounding_radius=$(printf '%s\n' "$rounding_json" | sed -n 's/.*"int"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p')
    [[ "$rounding_radius" =~ ^[0-9]+$ ]] || return 0
    [ "$rounding_radius" -le 20 ] || return 0

    rofi_radius_args=(-theme-str "window { border-radius: ${rounding_radius}px; }")
}

# Usage: run_with_timeout <seconds> <command> [args...]
# timeout is part of coreutils and normally present. Without it the command still
# runs, just unguarded, instead of failing with "command not found".
run_with_timeout() {
    local seconds="$1"
    shift

    if has_tool timeout; then
        timeout "$seconds" "$@"
    else
        "$@"
    fi
}

# --- distribution install hint -------------------------------------------------

# Usage: distro_family [id] [id-like]
# Prints arch, fedora, debian, suse, nixos, or unknown. With no arguments the
# file is read in a subshell so its variables cannot leak into the program.
distro_family() {
    local os_release="" os_id="${1:-}" os_like="${2:-}"

    if [ -z "$os_id" ] && [ -z "$os_like" ] && [ -r /etc/os-release ]; then
        os_release=$(. /etc/os-release 2>/dev/null && printf '%s|%s' "${ID:-}" "${ID_LIKE:-}")
        os_id="${os_release%%|*}"
        os_like="${os_release#*|}"
    fi

    case "$os_id" in
        arch|manjaro|endeavouros|garuda) printf 'arch'; return 0 ;;
        fedora|rhel|centos) printf 'fedora'; return 0 ;;
        debian|ubuntu|pop|linuxmint|elementary) printf 'debian'; return 0 ;;
        opensuse*|suse|sles) printf 'suse'; return 0 ;;
        nixos) printf 'nixos'; return 0 ;;
    esac

    local token
    for token in $os_like; do
        case "$token" in
            arch) printf 'arch'; return 0 ;;
            fedora|rhel|centos) printf 'fedora'; return 0 ;;
            debian|ubuntu|pop|linuxmint|elementary) printf 'debian'; return 0 ;;
            suse|sles|opensuse*) printf 'suse'; return 0 ;;
            nixos) printf 'nixos'; return 0 ;;
        esac
    done

    printf 'unknown'
}

# Usage: wep_key_index <uuid>
# Prints the active WEP key slot, 0 through 3. NetworkManager defaults to 0 when
# the property is unset; a failed or invalid query returns 1.
wep_key_index() {
    local index
    index=$(nmcli -e no -g 802-11-wireless-security.wep-tx-keyidx connection show "$1") || return 1
    case "$index" in
        ""|0|1|2|3) printf '%s\n' "${index:-0}" ;;
        *) return 1 ;;
    esac
}

# Usage: install_hint <family> <tool>
# Prints one command for the detected family. An unknown family prints nothing,
# because the translated startup message already names the missing tool.
install_hint() {
    local family="$1" tool="$2"

    case "$family:$tool" in
        arch:rofi) printf '  sudo pacman -S rofi\n' ;;
        arch:nmcli) printf '  sudo pacman -S networkmanager\n' ;;
        fedora:rofi) printf '  sudo dnf install rofi\n' ;;
        fedora:nmcli) printf '  sudo dnf install NetworkManager\n' ;;
        debian:rofi) printf '  sudo apt install rofi\n' ;;
        debian:nmcli) printf '  sudo apt install network-manager\n' ;;
        suse:rofi) printf '  sudo zypper install rofi\n' ;;
        suse:nmcli) printf '  sudo zypper install NetworkManager\n' ;;
        nixos:rofi) printf '  nix-env -iA nixos.rofi\n' ;;
        nixos:nmcli) printf '  nix-env -iA nixos.networkmanager\n' ;;
    esac
}

# =============================================================================
#                          SHARED DATA FILE HELPERS
# =============================================================================

# The config file is data, not a script. Only the icon and theme keys the
# program defines are read, the value is everything after the first `=`, and
# nothing is expanded. One pair of surrounding quotes is stripped so a file
# written for the old sourced format keeps working. A CRLF line ending is read as
# the end of the line, so a config saved on another platform still loads, and an
# initial byte-order mark is read as a signature rather than as part of the first
# key. A bad line is reported with its number and skipped, so a typo cannot stop
# the menu.
# Usage: load_config_file <path>
load_config_file() {
    local file="$1"
    local line number=0 key value

    if [ ! -f "$file" ]; then
        printf 'configuration file not found: %s\n' "$file" >&2
        return 1
    fi

    while IFS= read -r line || [ -n "$line" ]; do
        number=$((number + 1))

        # `read` strips the newline but not a carriage return in front of it, so
        # one trailing CR is treated as the line ending it is. A CR anywhere else
        # stays content, and a value cannot be split in half by an invisible byte.
        line="${line%$'\r'}"

        # Strip a U+FEFF only at the start as a signature; elsewhere it remains content.
        if [ "$number" -eq 1 ] && [[ "$line" == $'\xEF\xBB\xBF'* ]]; then
            printf '%s:%d: ignoring byte-order mark\n' "$file" "$number" >&2
            line="${line#$'\xEF\xBB\xBF'}"
        fi

        case "$line" in
            *$'\r'*)
                printf '%s:%d: ignoring carriage return inside a line\n' "$file" "$number" >&2
                continue
                ;;
            ''|'#'*) continue ;;
        esac

        if [[ "$line" != *=* ]]; then
            printf '%s:%d: ignoring malformed line\n' "$file" "$number" >&2
            continue
        fi

        key="${line%%=*}"
        value="${line#*=}"

        # A prefix match would also accept an unused name, and the value would
        # sit in the shell as if it were a supported setting.
        case "$key" in
            ROFI_THEME_NAME|ROFI_NETWORK_MANAGER_THEME|ROFI_THEME_OPACITY) ;;
            icon_close|icon_check|icon_on|icon_off|icon_info|icon_refresh|icon_config) ;;
            icon_network|icon_wifi_prompt|icon_ethernet|icon_vpn|icon_wireguard|icon_bluetooth|icon_hotspot) ;;
            icon_airplane|icon_airplane_on|icon_airplane_off) ;;
            icon_wifi_full|icon_wifi_good|icon_wifi_medium|icon_wifi_fair|icon_wifi_low) ;;
            icon_wifi_disconnected|icon_wifi_enable|icon_wifi_disable|icon_wifi_secure|icon_wifi_open) ;;
            icon_unlock|icon_password|icon_eye|icon_eye_closed|icon_bookmark_saved|icon_saved) ;;
            icon_connect|icon_trash|icon_pen|icon_import|icon_qrcode) ;;
            icon_active_details|icon_status_chart|icon_interface|icon_devices|icon_chip) ;;
            icon_ipv4_config|icon_ipv4_dns|icon_ipv6_config|icon_ipv6_dns) ;;
            icon_auto_ip|icon_auto_dns|icon_address|icon_gateway|icon_plug|icon_wireless) ;;
            icon_automatic|icon_hidden_network|icon_connect_wired) ;;
            icon_browser|icon_speedtest|icon_error|icon_warning|icon_cancelled|icon_timeout) ;;
            icon_incorrect_password|icon_network_not_found) ;;
            icon_download|icon_upload|icon_ping) ;;
            *)
                printf "%s:%d: ignoring unknown key '%s'\n" "$file" "$number" "$key" >&2
                continue
                ;;
        esac

        # The theme controls are documented per-launch overrides. Their names
        # are namespaced with ROFI_, so the environment wins over the config;
        # the icon keys are not namespaced and stay with the config.
        case "$key" in
            ROFI_THEME_NAME|ROFI_NETWORK_MANAGER_THEME|ROFI_THEME_OPACITY)
                [ -n "${!key:-}" ] && continue
                ;;
        esac

        if [ "${#value}" -ge 2 ]; then
            case "$value" in
                \"*\") value="${value:1:${#value}-2}" ;;
                \'*\') value="${value:1:${#value}-2}" ;;
            esac
        fi

        printf -v "$key" '%s' "$value"
    done < "$file"
}
