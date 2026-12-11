# =============================================================================
#                                  CORE MODULE
# =============================================================================

# --- Dependencies Check ---
if ! tool_exists rofi; then
    echo "$tr_startup_no_rofi" >&2
    install_hint "$(distro_family)" rofi >&2
    exit 2
fi
if ! tool_exists nmcli; then
    echo "$tr_startup_no_nmcli" >&2
    install_hint "$(distro_family)" nmcli >&2
    exit 2
fi

detect_capabilities

# =============================================================================
#                           CONFIGURATION & THEMING
# =============================================================================

# The user config is data; load it before the defaults below so a configured
# value wins over the built-in one.
_hyprltm_config_file="${XDG_CONFIG_HOME:-$HOME/.config}/hyprltm/hyprltm-net.conf"
if [ -f "$_hyprltm_config_file" ]; then
    load_config_file "$_hyprltm_config_file"
fi
unset _hyprltm_config_file

ROFI_THEME_NAME="${ROFI_THEME_NAME:-auto}"

# Values 1-99 rewrite an opaque generated background; 100 disables the override
# and preserves the palette's own alpha. Bundled palettes keep their file's alpha.
ROFI_THEME_OPACITY="${ROFI_THEME_OPACITY:-94}"

# `auto` follows whichever generator is installed and falls back to the bundled
# palette. Resolving it here keeps the menu free of a generator call, and a
# missing palette simply stays on the bundled one.
_theme_auto=no
_theme_generated=no
if [ "$ROFI_THEME_NAME" = "auto" ]; then
    _theme_auto=yes
    ROFI_THEME_NAME="hyprltm-net"
fi

if [[ -n "${ROFI_NETWORK_MANAGER_THEME:-}" && ! -r "$ROFI_NETWORK_MANAGER_THEME" ]]; then
    fill_message "$tr_startup_bad_theme" "value=$ROFI_NETWORK_MANAGER_THEME" >&2
    unset ROFI_NETWORK_MANAGER_THEME
fi

# A path the user named wins over the auto switch, so the two settings never
# fight over the same run.
_theme_explicit=no
[ -n "${ROFI_NETWORK_MANAGER_THEME:-}" ] && _theme_explicit=yes

# Prints the file a theme name resolves to, or nothing.
#
# The app's own directories come first: a stale copy in the shared rofi theme
# directory must not shadow the themes the installer placed for this version.
# After them, search rofi's config directory and try .rasi before .rasinc.
# Usage: resolve_theme_file <name>
resolve_theme_file() {
    local name="$1" directory suffix
    local -a suffixes=()

    # Bare names are resolved only through trusted theme directories. A filename
    # in the caller's working directory is accepted only when the user names it
    # as a path explicitly.
    case "$name" in
        /*|./*|../*|~/*|*/*)
            if [[ -f "$name" && -r "$name" ]]; then
                printf '%s\n' "$name"
                return 0
            fi
            ;;
    esac

    case "$name" in
        *.rasi|*.rasinc) suffixes=("") ;;
        *) suffixes=(".rasi" ".rasinc") ;;
    esac

    for directory in "${XDG_CONFIG_HOME:-$HOME/.config}/hyprltm/themes" \
                     "$_script_dir/themes" \
                     "${XDG_DATA_HOME:-$HOME/.local/share}/hyprltm-net/themes" \
                     "${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes" \
                     "${XDG_CONFIG_HOME:-$HOME/.config}/rofi" \
                     "${XDG_DATA_HOME:-$HOME/.local/share}/rofi/themes" \
                     "/usr/share/rofi/themes" \
                     "/etc/xdg/rofi/themes" \
                     "$HOME/.local/share/rofi/themes" \
                     "$_script_dir"; do
        for suffix in "${suffixes[@]}"; do
            if [[ -r "$directory/$name$suffix" ]]; then
                printf '%s\n' "$directory/$name$suffix"
                return 0
            fi
        done
    done

    return 1
}

if [[ -z "${ROFI_NETWORK_MANAGER_THEME:-}" ]]; then
    if _resolved_theme="$(resolve_theme_file "$ROFI_THEME_NAME")"; then
        ROFI_NETWORK_MANAGER_THEME="$_resolved_theme"
    elif [[ "$ROFI_THEME_NAME" != "hyprltm-net" ]] &&
         _resolved_theme="$(resolve_theme_file hyprltm-net)"; then
        # A typo, or a variant whose file was removed, must not leave rofi on
        # its built-in theme: the bundled palette keeps the layout.
        fill_message "$tr_startup_unknown_theme" "value=$ROFI_THEME_NAME" >&2
        ROFI_NETWORK_MANAGER_THEME="$_resolved_theme"
    else
        ROFI_NETWORK_MANAGER_THEME="${ROFI_THEME_NAME}"
    fi
    unset _resolved_theme
fi

# One generated palette per producer. Omarchy chooses the output name itself,
# so a single shared name would leave no provenance; separate names also let
# the warning below say which generator wrote what. The order is the tie-break.
readonly _theme_producers=(hyprltm-net-omarchy hyprltm-net-dynamic hyprltm-net-wallust)

# Usage: is_generated_palette <file>
# A producer writes a complete theme but no alpha, so the name alone decides
# whether the window background is rewritten.
is_generated_palette() {
    local name="${1##*/}" producer

    name="${name%.rasi}"
    for producer in "${_theme_producers[@]}"; do
        [ "$producer" = "$name" ] && return 0
    done
    return 1
}

# Prints rofi's rgba() form of a generated palette's window background, or
# nothing when the palette already carries alpha or names no hex color.
# Usage: generated_theme_background <file> <opacity-percent>
generated_theme_background() {
    local file="$1" opacity="$2" line value=""

    is_generated_palette "$file" || return 1
    case "$opacity" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ "$opacity" -ge 1 ] && [ "$opacity" -le 99 ] || return 1
    opacity=$((10#$opacity))

    while IFS= read -r line; do
        # A declaration may follow the opening brace on the same line.
        line="${line##*[{]}"
        line="${line##*[}]}"
        line="${line#"${line%%[![:space:]]*}"}"
        case "$line" in
            background:*) value="${line#background:}" ; break ;;
        esac
    done < "$file"

    value="${value%%;*}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    case "$value" in
        '#'[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]) ;;
        *) return 1 ;;
    esac

    printf 'rgba(%d,%d,%d,0.%02d)\n' \
        "$((16#${value:1:2}))" "$((16#${value:3:2}))" "$((16#${value:5:2}))" \
        "$opacity"
}

if [ "$_theme_auto" = "yes" ] && [ "$_theme_explicit" = "no" ] && [ -n "${ROFI_NETWORK_MANAGER_THEME:-}" ]; then
    _producer_winner=""
    _producer_rest=""
    for _producer in "${_theme_producers[@]}"; do
        if _producer_file="$(resolve_theme_file "$_producer")" && [ -f "$_producer_file" ]; then
            if [ -z "$_producer_winner" ]; then
                _producer_winner="$_producer_file"
            else
                _producer_rest="$_producer_rest $_producer_file"
            fi
        fi
    done
    if [ -n "$_producer_winner" ]; then
        ROFI_NETWORK_MANAGER_THEME="$_producer_winner"
        _theme_generated=yes
        if [ -n "$_producer_rest" ]; then
            fill_message "$tr_warn_theme_producers" "value=$ROFI_NETWORK_MANAGER_THEME" "others=${_producer_rest# }" >&2
        fi
    fi
    unset _producer_winner _producer_rest _producer _producer_file
fi

if [[ "$ROFI_NETWORK_MANAGER_THEME" != "${ROFI_THEME_NAME}" ]]; then
    theme_dir="$(dirname "$ROFI_NETWORK_MANAGER_THEME")"
    # Only the bundled entry point and palettes resolve to ltmnight; a
    # self-contained custom theme must not be told its colors are missing.
    case "$(basename "$ROFI_NETWORK_MANAGER_THEME")" in
        hyprltm-net.rasi|ltmamber.rasi|ltmice.rasi|ltmjade.rasi|ltmpaper.rasi)
            if [[ ! -r "$theme_dir/ltmnight.rasi" ]]; then
                echo "$tr_warn_missing_rasi $ROFI_NETWORK_MANAGER_THEME$tr_warn_missing_rasi_colors" >&2
            fi
            ;;
    esac
fi

# A generated palette named directly gets the same treatment as one the auto
# chain picked, so pinning the name is not a second code path.
if is_generated_palette "$ROFI_NETWORK_MANAGER_THEME"; then
    _theme_generated=yes
fi

_rofi_window_background=""
if [ "$_theme_generated" = "yes" ]; then
    _rofi_window_background="$(generated_theme_background "$ROFI_NETWORK_MANAGER_THEME" "$ROFI_THEME_OPACITY")"
fi

# Every surface starts with the selected theme and its generated opacity override.
# Surface-specific snippets follow this array, and compositor radius arguments are
# appended last, so neither can be shadowed by the shared defaults.
rofi_theme_args=(-theme "$ROFI_NETWORK_MANAGER_THEME")
if [ -n "$_rofi_window_background" ]; then
    rofi_theme_args+=(-theme-str "window { background-color: ${_rofi_window_background}; }")
fi

HOTSPOT_DIALOG_LAYOUT_FILE=""
if _hotspot_dialog_layout=$(resolve_theme_file hotspot-dialog-layout); then
    HOTSPOT_DIALOG_LAYOUT_FILE="$_hotspot_dialog_layout"
fi
unset _hotspot_dialog_layout

unset _script_dir theme_dir _theme_auto _theme_generated

# rofi draws a layer surface, so Hyprland never rounds it; mirror an explicitly
# configured compositor radius instead of guessing from the theme alone.
detect_rofi_radius

# =============================================================================
#                                  ICONS
# =============================================================================

icon_close="${icon_close:-""}"
icon_check="${icon_check:-""}"
icon_on="${icon_on:-""}"
icon_off="${icon_off:-""}"
icon_info="${icon_info:-""}"
icon_refresh="${icon_refresh:-"󰑐"}"
icon_config="${icon_config:-""}"

icon_network="${icon_network:-"󱂇"}"
icon_wifi_prompt="${icon_wifi_prompt:-"󱚾"}"
icon_ethernet="${icon_ethernet:-"󰈀"}"
icon_vpn="${icon_vpn:-"󰖂"}"
icon_wireguard="${icon_wireguard:-"󰕥"}"
icon_bluetooth="${icon_bluetooth:-"󰂯"}"
icon_hotspot="${icon_hotspot:-"󱄙"}"
icon_airplane="${icon_airplane:-"󰀝"}"
icon_airplane_on="${icon_airplane_on:-"󱡻"}"
icon_airplane_off="${icon_airplane_off:-"󱢂"}"

icon_wifi_full="${icon_wifi_full:-"󰤨"}"
icon_wifi_good="${icon_wifi_good:-"󰤥"}"
icon_wifi_medium="${icon_wifi_medium:-"󰤢"}"
icon_wifi_fair="${icon_wifi_fair:-"󰤟"}"
icon_wifi_low="${icon_wifi_low:-"󰤯"}"
icon_wifi_disconnected="${icon_wifi_disconnected:-"󰤫"}"
icon_wifi_enable="${icon_wifi_enable:-"󰖩"}"
icon_wifi_disable="${icon_wifi_disable:-"󰖪"}"

icon_wifi_secure="${icon_wifi_secure:-""}"
icon_wifi_open="${icon_wifi_open:-"󰤠"}"
icon_unlock="${icon_unlock:-""}"
icon_password="${icon_password:-""}"
icon_eye="${icon_eye:-"󰛐"}"
icon_eye_closed="${icon_eye_closed:-"󰛑"}"
icon_bookmark_saved="${icon_bookmark_saved:-"󰢭"}"
icon_saved="${icon_saved:-"󰢭"}"

icon_connect="${icon_connect:-"󰌘"}"
icon_trash="${icon_trash:-""}"
icon_pen="${icon_pen:-"󰑕"}"
icon_import="${icon_import:-"󰋺"}"
icon_qrcode="${icon_qrcode:-"󰐲"}"

icon_active_details="${icon_active_details:-"󰋼"}"
icon_status_chart="${icon_status_chart:-"󱖫"}"
icon_interface="${icon_interface:-"󰌗"}"
icon_devices="${icon_devices:-"󰾰"}"
icon_chip="${icon_chip:-"󰢮"}"
icon_ipv4_config="${icon_ipv4_config:-"󰒓"}"
icon_ipv4_dns="${icon_ipv4_dns:-"󰒍"}"
icon_ipv6_config="${icon_ipv6_config:-"󰒓"}"
icon_ipv6_dns="${icon_ipv6_dns:-"󰒍"}"
icon_auto_ip="${icon_auto_ip:-"󰑘"}"
icon_auto_dns="${icon_auto_dns:-"󰒍"}"
icon_address="${icon_address:-"󱦂"}"
icon_gateway="${icon_gateway:-"󱇢"}"
icon_plug="${icon_plug:-"󱘖"}"
icon_wireless="${icon_wireless:-"󰑩"}"
icon_automatic="${icon_automatic:-"󰑘"}"

icon_hidden_network="${icon_hidden_network:-"󰲊"}"
icon_connect_wired="${icon_connect_wired:-"󱂇"}"
icon_browser="${icon_browser:-"󰖟"}"
icon_speedtest="${icon_speedtest:-"󰓅"}"

icon_error="${icon_error:-"󰅖"}"
icon_warning="${icon_warning:-""}"
icon_incorrect_password="${icon_incorrect_password:-"󰣮"}"
icon_network_not_found="${icon_network_not_found:-"󰐷"}"
icon_cancelled="${icon_cancelled:-"󰍶"}"
icon_timeout="${icon_timeout:-"󰔟"}"
icon_download="${icon_download:-"󰁅"}"
icon_upload="${icon_upload:-"󰁝"}"
icon_ping="${icon_ping:-"󰅐"}"

# Set to yes when prepare_icon_font drops the icons for this run. The Wi-Fi scan
# row reads it to replace its security glyph with a word.
icons_dropped=no

# Usage: first_codepoint <text>
# Prints the first Unicode code point in uppercase hex, or nothing when the text
# starts with ASCII. The UTF-8 bytes are decoded here instead of using the
# locale-dependent printf "'<char>" form, because the check also has to work when
# the app is started with LC_ALL=C.
first_codepoint() {
    local bytes b0 b1 b2 b3
    bytes=$(printf '%s' "$1" | od -An -tx1 | tr -d ' \n')
    [ -n "$bytes" ] || return 1
    b0=$((16#${bytes:0:2}))
    if [ "$b0" -lt 128 ]; then
        return 0
    fi
    if [ "$b0" -lt 224 ]; then
        [ "${#bytes}" -ge 4 ] || return 1
        b1=$((16#${bytes:2:2}))
        printf '%X\n' "$(( ((b0 & 0x1F) << 6) | (b1 & 0x3F) ))"
    elif [ "$b0" -lt 240 ]; then
        [ "${#bytes}" -ge 6 ] || return 1
        b1=$((16#${bytes:2:2}))
        b2=$((16#${bytes:4:2}))
        printf '%X\n' "$(( ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F) ))"
    else
        [ "${#bytes}" -ge 8 ] || return 1
        b1=$((16#${bytes:2:2}))
        b2=$((16#${bytes:4:2}))
        b3=$((16#${bytes:6:2}))
        printf '%X\n' "$(( ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F) ))"
    fi
}

# Usage: prepare_icon_font
# Private-use glyphs need full font coverage; drop all icons for this run when
# any configured glyph is missing so the menus stay readable.
prepare_icon_font() {
    local codepoint family name value icon_name
    if ! tool_exists fc-list; then
        for icon_name in "${!icon_@}"; do
            printf -v "$icon_name" '%s' ''
        done
        icons_dropped=yes
        icon_on="$tr_on"
        icon_off="$tr_off"
        printf '%s\n' "$tr_warn_missing_icon_font" >&2
        return 0
    fi

    for name in "${!icon_@}"; do
        value="${!name}"
        codepoint=$(first_codepoint "$value") || continue
        [ -n "$codepoint" ] || continue
        family=$(fc-list ":charset=$codepoint" family 2>/dev/null | head -n 1)
        if [ -z "$family" ]; then
            for icon_name in "${!icon_@}"; do
                printf -v "$icon_name" '%s' ''
            done
            icons_dropped=yes
            icon_on="$tr_on"
            icon_off="$tr_off"
            printf '%s\n' "$tr_warn_missing_icon_font" >&2
            return 0
        fi
    done
}

compose_menu_prompts() {
    main_menu_prompt="$tr_network_manager_prompt"
    wifi_menu_prompt="$tr_wifi_menu_prompt"
    wired_menu_prompt="$tr_wired_menu_prompt"
    vpn_menu_prompt="$tr_vpn_menu_prompt"
    saved_connections_menu_prompt="$tr_saved_connections_menu_prompt"
    status_menu_prompt="$tr_status_menu_prompt"
}
compose_menu_prompts

# --- Global Variables ---
program_name="$(basename "$0")"
LOADING_ROFI_PID=""
# Set while a bluetooth scan is running so cleanup can stop it after a signal.
BT_SCAN_PID=""
# Set while a passwd-file exists so cleanup can remove it after an interrupt.
ACTIVE_SECRET_FILE=""
DO_EXIT=false
TEMP_DIR=""
# QR_DIR is this run's private image directory. It is set at startup when
# XDG_RUNTIME_DIR exists, or by prepare_qr_dir from the temporary directory.
QR_DIR=""
QR_FILE=""
HOTSPOT_DIALOG_THEME_FILE=""
HOTSPOT_DIALOG_THEME_ARGS=()
cleanup() {
    if [ -n "${QR_DIR:-}" ] && [ "$QR_DIR" != "$TEMP_DIR" ]; then
        rm -rf -- "$QR_DIR"
    fi
    [ -z "$ACTIVE_SECRET_FILE" ] || rm -f -- "$ACTIVE_SECRET_FILE"
    if [ -n "${BT_SCAN_PID:-}" ]; then
        kill "$BT_SCAN_PID" 2>/dev/null || true
        wait "$BT_SCAN_PID" 2>/dev/null || true
    fi
    if [ -n "$LOADING_ROFI_PID" ]; then
        if declare -F kill_loading_notification >/dev/null 2>&1; then
            kill_loading_notification
        else
            kill "$LOADING_ROFI_PID" 2>/dev/null || true
        fi
    fi
    [ -n "$TEMP_DIR" ] && rm -rf -- "$TEMP_DIR"
}
# Bash defers a signal handler while a command substitution runs, so a kill during
# an open menu lands when rofi returns.
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap 'exit 131' QUIT

if ! TEMP_DIR=$(mktemp -d); then
    echo "$program_name: $tr_startup_temp_dir" >&2
    exit 1
fi

# Every run gets its own runtime directory, so two menus cannot remove each
# other's image. XDG_RUNTIME_DIR is cleared at logout.
if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    QR_DIR=$(mktemp -d "$XDG_RUNTIME_DIR/hyprltm-net.XXXXXXXXXX") || QR_DIR=""
fi

# Usage: prepare_qr_dir
# Reuse this run's private directory. Without a runtime directory at startup, the
# run's temporary directory holds the image instead.
prepare_qr_dir() {
    if [ -z "${QR_DIR:-}" ]; then
        if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
            QR_DIR=$(mktemp -d "$XDG_RUNTIME_DIR/hyprltm-net.XXXXXXXXXX") || QR_DIR=""
        fi
        [ -n "${QR_DIR:-}" ] || QR_DIR="$TEMP_DIR"
    fi

    mkdir -p "$QR_DIR" || return 1
    chmod 700 "$QR_DIR" 2>/dev/null
    rm -f "$QR_DIR/qr.png"
    return 0
}

# Usage: rasi_quote <raw-value>
rasi_quote() {
    local raw_value="$1"

    raw_value="${raw_value//\\/\\\\}"
    raw_value="${raw_value//\"/\\\"}"
    printf '"%s"' "$raw_value"
}

# Usage: prepare_hotspot_dialog_theme [feedback-token]
prepare_hotspot_dialog_theme() {
    local layout palette
    local feedback="${1:-@info-message}"

    case "$feedback" in
        @success-message|@info-message) ;;
        *) feedback="@info-message" ;;
    esac

    if [ -z "${QR_DIR:-}" ]; then
        prepare_qr_dir || return 1
    fi
    mkdir -p "$QR_DIR" || return 1

    layout="${HOTSPOT_DIALOG_LAYOUT_FILE:-}"
    if [ -z "$layout" ] || [ ! -r "$layout" ]; then
        [ -n "${_script_dir:-}" ] || return 1
        if ! layout=$(resolve_theme_file hotspot-dialog-layout); then
            return 1
        fi
    fi

    palette="$ROFI_NETWORK_MANAGER_THEME"
    [ -n "$palette" ] || return 1
    if [ -f "$palette" ]; then
        palette=$(readlink -f -- "$palette") || return 1
    fi

    HOTSPOT_DIALOG_THEME_FILE="$QR_DIR/hotspot-dialog.rasi"
    {
        printf '@import %s\n' "$(rasi_quote "$palette")"
        printf '* { qr-card: #ffffff; feedback: %s; }\n' "$feedback"
        printf '@import %s\n' "$(rasi_quote "$layout")"
    } > "$HOTSPOT_DIALOG_THEME_FILE" || return 1
    chmod 600 "$HOTSPOT_DIALOG_THEME_FILE" 2>/dev/null || true

    HOTSPOT_DIALOG_THEME_ARGS=(-theme "$HOTSPOT_DIALOG_THEME_FILE")
    if [ -n "${_rofi_window_background:-}" ]; then
        HOTSPOT_DIALOG_THEME_ARGS+=(-theme-str "window { background-color: ${_rofi_window_background}; }")
    fi
    return 0
}

# Usage: rofi_hotspot_dialog <prompt> <selected-row> [feedback-token] [message]
rofi_hotspot_dialog() {
    local prompt="$1"
    local selected_row="$2"
    local feedback="${3:-@info-message}"
    local message="${4:-}"
    local -a message_args=()

    if [ -n "$message" ]; then
        message_args=(-mesg "$(escape_pango_text "$message")")
    else
        message_args=(-theme-str 'message { enabled: false; }')
    fi

    prepare_hotspot_dialog_theme "$feedback" || return 1
    rofi -dmenu -i -show-icons -p "$prompt" -selected-row "$selected_row" \
        "${message_args[@]}" "${HOTSPOT_DIALOG_THEME_ARGS[@]}" "${rofi_radius_args[@]}"
}

# nmcli documents passwd-file on connection up only, which makes it the one channel
# that keeps a secret out of the process arguments. mktemp creates the file with
# mode 600, and its random name keeps two concurrent edits apart.
# Usage: nmcli_write_secret_file <line>...
# Prints the path of a 0600 file holding one property:value line per argument. The
# activate helpers remove it once nmcli has read it.
nmcli_write_secret_file() {
    local secret_file line

    [ "$#" -gt 0 ] || return 1
    for line in "$@"; do
        case "$line" in
            *$'\n'*|*$'\r'*) return 1 ;;
        esac
    done
    secret_file=$(mktemp "$TEMP_DIR/nmcli-secret.XXXXXX") || return 1
    chmod 600 "$secret_file" 2>/dev/null
    if ! printf '%s\n' "$@" > "$secret_file"; then
        rm -f "$secret_file"
        return 1
    fi
    printf '%s\n' "$secret_file"
}

# Usage: nmcli_activate_secret_file <uuid> <passwd-file> [wait_seconds]
# The file is consumed here; a caller's rm is redundant and harmless.
nmcli_activate_secret_file() {
    local connection_uuid="$1"
    local secret_file="$2"
    local wait_seconds="${3:-10}"

    ACTIVE_SECRET_FILE="$secret_file"
    nmcli --wait "$wait_seconds" connection up uuid "$connection_uuid" passwd-file "$secret_file"
    status=$?
    rm -f "$secret_file"
    ACTIVE_SECRET_FILE=""
    return "$status"
}

# Activates a profile with its secret read from a file. A supplied secret is stored
# in the profile like any other, so autoconnect keeps working once the profile exists.
# Usage: nmcli_activate_with_secret <uuid> <setting.property> <secret> [wait_seconds]
nmcli_activate_with_secret() {
    local connection_uuid="$1"
    local secret_property="$2"
    local secret_value="$3"
    local wait_seconds="${4:-}"
    local secret_file status
    local -a wait_args=()

    # A known network may take its time; a hidden one that is not present would
    # otherwise keep the loading dialog up for the full default timeout.
    [ -z "$wait_seconds" ] || wait_args=(--wait "$wait_seconds")

    secret_file=$(nmcli_write_secret_file "$secret_property:$secret_value") || return 1
    ACTIVE_SECRET_FILE="$secret_file"
    nmcli "${wait_args[@]}" connection up uuid "$connection_uuid" passwd-file "$secret_file"
    status=$?
    rm -f "$secret_file"
    ACTIVE_SECRET_FILE=""
    return "$status"
}

# Usage: nmcli_secret_permission <uuid>
# Query settings.modify.own for a single-entry permissions list and
# settings.modify.system otherwise, then report this session's resolved permission.
nmcli_secret_permission() {
    local connection_uuid="$1"
    local permissions owned action current_user
    current_user=$(id -un)

    permissions=$(nmcli -e no -g connection.permissions connection show "$connection_uuid" 2>/dev/null) || return 1
    owned=0
    # nmcli prints the whole array on one line, comma separated, so counting lines
    # would call a two-user profile "one user" and query the wrong action.
    [ -z "$permissions" ] || owned=$(printf '%s\n' "$permissions" | tr ',' '\n' | grep -c .)

    if [ "$owned" -eq 1 ] && [[ "$permissions" == "user:$current_user:"* ]]; then
        action="org.freedesktop.NetworkManager.settings.modify.own"
    else
        action="org.freedesktop.NetworkManager.settings.modify.system"
    fi

    nmcli --colors no --escape no --terse --fields PERMISSION,VALUE general permissions 2>/dev/null |
        awk -F: -v action="$action" '$1 == action { value = $2 } END { if (value == "") exit 1; print value }'
}

# Usage: nmcli_read_stored_secret <uuid> <setting.property> [flags.property]
# Prints the stored value and returns 0, 1 when no value exists, 2 when unreadable,
# or 3 when a nonempty secret-flags field is nonzero without reading the value.
# Agent-owned and not-saved are the common no-copy cases; an empty field means the
# profile has no such property.
#
# An empty answer can mean absent or refused; the resolved permission decides.
nmcli_read_stored_secret() {
    local connection_uuid="$1"
    local secret_property="$2"
    local flags_property="${3:-}"
    local secret_flags value status

    if [ -n "$flags_property" ]; then
        secret_flags=$(nmcli -e no -g "$flags_property" connection show "$connection_uuid" 2>/dev/null) || return 2
        if [ -n "$secret_flags" ] && [ "$secret_flags" != "0" ]; then
            return 3
        fi
    fi

    value=$(nmcli -s -g "$secret_property" connection show "$connection_uuid" 2>/dev/null)
    status=$?
    [ "$status" -eq 0 ] || return 2

    if [ -n "$value" ]; then
        printf '%s\n' "$value"
        return 0
    fi

    [ "$(nmcli_secret_permission "$connection_uuid")" = "yes" ] || return 2
    return 1
}

# Usage: nmcli_clear_stored_secret <uuid> <flags.property> <setting.property>
# Discards the stored value through the documented secret flags. not-saved drops
# the value and the final 0 hands ownership back to the profile. Returns 0 only
# when the read-back is empty.
nmcli_clear_stored_secret() {
    local connection_uuid="$1"
    local flags_property="$2"
    local secret_property="$3"
    local status

    nmcli connection modify uuid "$connection_uuid" "$flags_property" 2 || return 1
    nmcli connection modify uuid "$connection_uuid" "$flags_property" 0 || return 1

    nmcli_read_stored_secret "$connection_uuid" "$secret_property" >/dev/null
    status=$?
    # A refusal must not pass as a successful clear, and a value that is still
    # there means the clear did not take.
    [ "$status" -eq 1 ] || return 2
    return 0
}

# Usage: nmcli_store_secret <uuid> <setting.property> <secret> [identity]
# Writes the passwd-file, activates the profile so nmcli stores the value, and
# removes the file. Prints the activation output and returns the nmcli status.
# The caller decides success by reading the value back, because activation can
# time out after the secret was stored.
nmcli_store_secret() {
    local connection_uuid="$1"
    local secret_property="$2"
    local secret_value="$3"
    local identity="${4:-}"
    local secret_file status
    local -a secret_lines=()

    # 802.1X needs the identity line as well, otherwise nmcli cannot satisfy the
    # request and NetworkManager asks a desktop secret agent instead.
    [ -z "$identity" ] || secret_lines+=("802-1x.identity:$identity")
    secret_lines+=("$secret_property:$secret_value")

    secret_file=$(nmcli_write_secret_file "${secret_lines[@]}") || return 1
    nmcli_activate_secret_file "$connection_uuid" "$secret_file"
    status=$?
    rm -f "$secret_file"
    return "$status"
}

# NetworkManager accepts duplicate connection names, so a name is a label and the stored
# property is the identity. These finders return 0 with one UUID, 1 when no supported
# profile matches, 2 when the supported match is ambiguous, 3 when a query fails, and
# 4 when the SSID matches only a profile whose mode is not infrastructure or ap.

# Usage: find_profile_uuid <ssid> <station|ap>
# A station profile joins the network; an access point profile serves it. Both carry
# the same SSID, so the mode is the only field that separates them.
find_profile_uuid() {
    local wanted_ssid="$1" wanted_kind="$2" found_uuid="" unsupported_match=no
    local -a candidate_uuids=() candidate_types=() candidate_states=() candidate_names=()
    local i candidate_ssid candidate_mode

    nmcli_connection_rows candidate_uuids candidate_types candidate_states candidate_names || return 3
    for i in "${!candidate_uuids[@]}"; do
        case "${candidate_types[$i]}" in
            wifi|802-11-wireless) ;;
            *) continue ;;
        esac

        nmcli_wifi_profile_fields "${candidate_uuids[$i]}" candidate_ssid candidate_mode || return 3
        [ "$candidate_ssid" = "$wanted_ssid" ] || continue
        case "$candidate_mode" in
            infrastructure|ap) ;;
            *) unsupported_match=yes; continue ;;
        esac
        if [ "$wanted_kind" = "ap" ]; then
            [ "$candidate_mode" = "ap" ] || continue
        else
            [ "$candidate_mode" = "infrastructure" ] || continue
        fi
        if [ -n "$found_uuid" ]; then
            return 2
        fi
        found_uuid="${candidate_uuids[$i]}"
    done

    if [ -n "$found_uuid" ]; then
        printf '%s\n' "$found_uuid"
        return 0
    fi
    [ "$unsupported_match" = no ] || return 4
    return 1
}

# Usage: find_wifi_profile_uuid <ssid>
find_wifi_profile_uuid() {
    find_profile_uuid "$1" station
}

# Usage: find_hotspot_profile_uuid <ssid>
find_hotspot_profile_uuid() {
    find_profile_uuid "$1" ap
}

# nmcli stores the address in upper case, which is also the form bluetoothctl prints, so
# the comparison needs no case folding. The address survives a device rename, a name does not.
# Usage: find_bluetooth_profile_uuid <bdaddr>
find_bluetooth_profile_uuid() {
    local wanted_address="$1"
    local -a candidate_uuids=() candidate_types=() candidate_states=() candidate_names=()
    local i candidate_address

    nmcli_connection_rows candidate_uuids candidate_types candidate_states candidate_names || return 2
    for i in "${!candidate_uuids[@]}"; do
        [ "${candidate_types[$i]}" = "bluetooth" ] || continue
        if ! candidate_address=$(nmcli -e no -g bluetooth.bdaddr connection show "${candidate_uuids[$i]}"); then
            return 2
        fi
        [ "$candidate_address" = "$wanted_address" ] || continue
        printf '%s\n' "${candidate_uuids[$i]}"
        return 0
    done

    return 1
}

# Usage: refresh_network_interfaces
# Re-reads the adapter lists at startup and on every menu entry, so a radio that was
# just enabled, a docked adapter, or a removed device is seen without a restart. An
# interface the user picked survives while its device is still present. Returns 2
# when the device query fails, clears the lists, and marks the state unknown.
refresh_network_interfaces() {
    local previous_interface="${interface_to_use:-}" candidate
    local wifi_devices ethernet_devices

    if ! wifi_devices=$(nmcli_devices_by_type '^wifi$') ||
        ! ethernet_devices=$(nmcli_devices_by_type '^(ethernet|802-3-ethernet)$'); then
        interfaces_query_failed=yes
        wifi_interfaces=()
        ethernet_interfaces=()
        interfaces=()
        interface_to_use=""
        return 2
    fi
    interfaces_query_failed=no

    wifi_interfaces=()
    [ -z "$wifi_devices" ] || mapfile -t wifi_interfaces <<< "$wifi_devices"
    ethernet_interfaces=()
    [ -z "$ethernet_devices" ] || mapfile -t ethernet_interfaces <<< "$ethernet_devices"

    if [ -n "${wifi_interfaces[0]:-}" ]; then
        interfaces=("${wifi_interfaces[@]}")
    else
        interfaces=("${ethernet_interfaces[@]}")
    fi

    interface_to_use="${interfaces[0]:-}"
    for candidate in "${interfaces[@]}"; do
        if [ "$candidate" = "$previous_interface" ]; then
            interface_to_use="$previous_interface"
            break
        fi
    done
}

refresh_network_interfaces

# =============================================================================
#                               ROFI WRAPPERS
# =============================================================================

# rofi reads -mesg as Pango markup. Network names, passwords and error text are
# data, so the characters that start markup are escaped before the value is
# handed over. Nothing user-supplied reaches a theme string.
# Usage: escape_pango_text <text>
escape_pango_text() {
    local text="$1"
    # The ampersand is replaced first, otherwise the entities introduced below would be
    # escaped again. sed is used rather than parameter expansion because bash 5.2 and
    # later treat an ampersand in the replacement as the matched text.
    printf '%s' "$text" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# Expands the deliberate newline marker without interpreting printf's other
# backslash escapes. An SSID or profile name can legitimately contain a
# backslash, and %b would turn \c into "stop output" and truncate the message.
# Usage: expand_newlines <text> <output-variable>
expand_newlines() {
    local text="$1"
    local -n expanded_text="$2"

    expanded_text="${text//\\n/$'\n'}"
}

# Usage: display_menu <form> <prompt> [icon] [--mesg <text>] [rofi arguments...]
# Every rofi argument is passed as its own argv element. A menu entry, a prompt,
# or a message that contains spaces therefore never turns into extra options,
# and a flag that arrives as data cannot be split apart by the shell.
# Form 4 has no text entry, so its prompt is drawn as a message above the rows
# rather than in the input bar that the form switches off.
# Returns the rofi exit status: 0 accepted, 1 canceled, and 10 + (N - 1) for
# -kb-custom-N, so custom-1 is 10 and custom-6 is 15. The selected row is printed
# before the status is returned, so a caller can capture both.
display_menu() {
    local form="$1"
    local prompt_text="$2"
    local prompt_icon=""
    local mesg_text=""
    local rofi_prompt options_list mesg_processed
    local -a rofi_base_args=()
    local -a extra_args=()
    local -a form_args=()
    local -a theme_args=()

    if [ "$#" -ge 2 ]; then
        shift 2
    else
        shift "$#"
    fi

    if [ "$#" -gt 0 ] && [ "${1#-}" = "$1" ]; then
        prompt_icon="$1"
        shift
    fi

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --mesg)
                if [ "$#" -ge 2 ]; then
                    mesg_text="$2"
                    shift 2
                else
                    shift
                fi
                ;;
            # Appended after -theme, so a per-menu snippet wins over the theme file
            # instead of racing the order rofi loads them in.
            --theme-str)
                if [ "$#" -ge 2 ]; then
                    theme_args+=(-theme-str "$2")
                    shift 2
                else
                    shift
                fi
                ;;
            *)
                extra_args+=("$1")
                shift
                ;;
        esac
    done

    if [ -n "$prompt_icon" ]; then
        rofi_prompt="$prompt_icon $prompt_text"
    else
        rofi_prompt="$prompt_text"
    fi

    # The prompt is literal text. Forcing markup off after the caller's snippets
    # keeps an SSID's ampersand from rendering as an entity in a custom theme.
    theme_args+=(-theme-str 'prompt { markup: false; }')

    if [ -n "$mesg_text" ]; then
        expand_newlines "$mesg_text" mesg_processed
        rofi_base_args=(-mesg "$(escape_pango_text "$mesg_processed")")
    fi

    case $form in
        1)
            form_args=(-dmenu -i)
            ;;
        2)
            form_args=(-dmenu)
            ;;
        3)
            form_args=(-dmenu -password)
            theme_args+=(-theme-str '#listview { enabled: false; }')
            ;;
        4)
            form_args=(-dmenu -i)
            theme_args+=(-theme-str '#inputbar { enabled: false; }')
            if [ -z "$mesg_text" ]; then
                rofi_base_args=(-mesg "$(escape_pango_text "$rofi_prompt")")
            fi
            ;;
        5)
            form_args=(-dmenu)
            theme_args+=(-theme-str '#listview { enabled: false; }')
            ;;
    esac

    local result rofi_status=0

    case $form in
        1|2|4)
            options_list=$(cat)
            # A list past the theme's 18-row cap needs its scrollbar, or the rows
            # below the fold are unreachable. A caller that already enabled one
            # keeps its own snippet so the argv is not duplicated.
            if [ "$(printf '%s\n' "$options_list" | wc -l)" -gt 18 ] &&
                ! printf '%s\n' "${extra_args[@]}" "${theme_args[@]}" | grep -qF 'scrollbar: true'; then
                theme_args+=(-theme-str 'listview { scrollbar: true; }')
            fi
            # Rows are literal lines. A network name may contain a backslash, and
            # echo -e would interpret it (or end the row at \c) before rofi sees it.
            result=$(printf '%s\n' "$options_list" | rofi "${form_args[@]}" "${rofi_base_args[@]}" "${extra_args[@]}" -p "$rofi_prompt" "${rofi_theme_args[@]}" "${theme_args[@]}" "${rofi_radius_args[@]}") || rofi_status=$?
            ;;
        *)
            result=$(rofi "${form_args[@]}" "${rofi_base_args[@]}" "${extra_args[@]}" -p "$rofi_prompt" "${rofi_theme_args[@]}" "${theme_args[@]}" "${rofi_radius_args[@]}") || rofi_status=$?
            ;;
    esac
    printf '%s\n' "$result"
    return "$rofi_status"
}

# Rofi exits 0 on accept, 1 on cancel, and 10 + (N - 1) for -kb-custom-N; the
# documented range is 10 to 28 for custom-1 to custom-19. The Wi-Fi menu binds
# custom-1 through custom-6, so 10 through 15 get names here. The arithmetic lives
# in one function, so a menu that adds a key only edits its own argument list.
# Usage: display_menu_key <rofi-status>
display_menu_key() {
    case "$1" in
        0) printf 'accept\n' ;;
        1) printf 'cancel\n' ;;
        10) printf 'qr\n' ;;
        11) printf 'rename\n' ;;
        12) printf 'edit\n' ;;
        13) printf 'forget\n' ;;
        14) printf 'details\n' ;;
        15) printf 'refresh\n' ;;
        *) printf 'none\n' ;;
    esac
}

show_loading_notification() {
    local message="$1"

    # The text travels as message data, so a quote, a brace, or a markup
    # character in an SSID cannot rewrite the theme or the box. The overrides
    # stay flat: -theme-str reads one block of properties, so a nested textbox
    # block is a parse error there even though a .rasi file accepts one.
    echo "" | rofi -dmenu -p "" \
        "${rofi_theme_args[@]}" \
        -mesg "$(escape_pango_text "$message")" \
        -theme-str 'mainbox { children: [message]; }' \
        -theme-str 'message { margin: 0px; padding: 8px 15px; border: 0px; background-color: transparent; }' \
        -theme-str 'textbox { background-color: transparent; text-color: @foreground; horizontal-align: 0.5; }' \
        "${rofi_radius_args[@]}" &
    LOADING_ROFI_PID=$!
}

# =============================================================================
#                             HELPER FUNCTIONS
# =============================================================================

# xargs parses quotes and backslashes, so a network name such as John's WiFi is mangled
# before it can be used.
# Usage: trim_text <text>
trim_text() {
    local text="$1"
    text="${text#"${text%%[![:space:]]*}"}"
    text="${text%"${text##*[![:space:]]}"}"
    printf '%s\n' "$text"
}

# Activation commands run with LC_ALL=C because the fragments below are English.
clean_error_message() {
    local raw_msg="$1"
    local clean_msg=""
    local icon="$icon_error"

    raw_msg="${raw_msg%%Hint:*}"

    raw_msg="${raw_msg#Error: }"

    raw_msg="$(trim_text "$raw_msg")"

    case "$raw_msg" in
        *"Secrets were required"*)
            icon="$icon_incorrect_password"
            clean_msg="$tr_clean_incorrect_pwd"
            ;;
        *"No network with SSID"*|*"network could not be found"*)
            icon="$icon_network_not_found"
            clean_msg="$tr_clean_network_not_found"
            ;;
        *"activation failed"*)
             icon="$icon_warning"
             clean_msg="$tr_clean_refused"
             ;;
        *"Timeout"*)
             icon="$icon_timeout"
             clean_msg="$tr_clean_timeout"
             ;;
        *"cancelled"*)
             icon="$icon_cancelled"
             clean_msg="$tr_clean_cancelled"
             ;;
        *)
            clean_msg="$raw_msg"
            ;;
    esac

    echo "$icon $clean_msg"
}

# nmcli does not normally echo a secret, but the edit path does not rely on that.
# The quoted variable keeps each secret a literal pattern, not a glob.
# Usage: redact_secrets <text> <secret>...
redact_secrets() {
    local text="$1"
    local secret

    shift
    for secret in "$@"; do
        [ -n "$secret" ] || continue
        text="${text//"$secret"/********}"
    done
    printf '%s\n' "$text"
}

# Usage: rofi_notice <token> <message> [rows] [prompt] [name] [keep-input]
# One shape for the notice dialogs: a message above a short list of answers read
# from stdin. The token is the palette's semantic color reference, for example
# @error-message, so the palette keeps control of every color and no dialog
# writes a theme file. The message travels through -mesg, so a quote, a brace, or
# a markup character in it cannot rewrite a theme.
rofi_notice() {
    local token="$1"
    local message="$2"
    local rows="${3:-1}"
    local prompt="${4:-}"
    local name="${5:-}"
    local keep_input="${6:-}"
    local -a prompt_args=() name_args=() layout_args=()

    [ -z "$prompt" ] || prompt_args=(-p "$prompt")
    [ -z "$name" ] || name_args=(-name "$name")

    # A message is prose, so its line breaks are expanded here; menu rows are not.
    expand_newlines "$message" message

    layout_args+=(-theme-str "listview { lines: $rows; }")
    if [ -n "$keep_input" ]; then
        layout_args+=(-theme-str 'mainbox { children: [inputbar, message, listview]; }')
    else
        layout_args+=(-theme-str 'mainbox { children: [message, listview]; }')
        layout_args+=(-theme-str 'inputbar { enabled: false; }')
    fi
    layout_args+=(-theme-str "message { border-color: $token; }")
    layout_args+=(-theme-str "textbox { text-color: $token; }")

    rofi -dmenu -i "${name_args[@]}" "${prompt_args[@]}" \
        "${rofi_theme_args[@]}" \
        -mesg "$(escape_pango_text "$message")" \
        "${layout_args[@]}" \
        "${rofi_radius_args[@]}"
}

# Usage: show_error_dialog <raw_error> [edit_row]
# The edit row is the same string the connection menu uses, so the answer can be
# compared against one variable. It appears only when the caller has a secret it
# can actually replace, which keeps the dialog rule out of this function.
show_error_dialog() {
    local raw_error="$1"
    local edit_row="${2:-}"
    local options dialog_lines=2

    # A rejected secret cannot succeed on a retry: the caller still holds the same
    # value. Put the edit row first in that case so Enter opens the fix, not the
    # same failure. Other errors keep Try Again first for transient faults.
    if [ -n "$edit_row" ] && [[ "$(clean_error_message "$raw_error")" == *"$tr_clean_incorrect_pwd"* ]]; then
        options="$edit_row\n$icon_refresh $tr_try_again\n"
        dialog_lines=3
    else
        options="$icon_refresh $tr_try_again\n"
        if [ -n "$edit_row" ]; then
            options+="$edit_row\n"
            dialog_lines=3
        fi
    fi
    options+="$icon_close $tr_cancel"

    expand_newlines "$options" options
    printf '%s\n' "$options" |
        rofi_notice @error-message "$(clean_error_message "$raw_error")" "$dialog_lines" \
            "$icon_warning $tr_connection_failed" connection_dialog keep-input
}

show_warning_dialog() {
    local message chosen

    printf -v message '%s: %s' "$1" "$2"
    # Cancel is first so the Enter that dismisses a warning does not accept the
    # risky action; the destructive profile confirmations already do the same.
    chosen=$(printf '%s\n' "$icon_close $tr_cancel" "$icon_check $tr_proceed" |
        rofi_notice @warning-message "$message" 2 "" warning_dialog)
    [ "$chosen" = "$icon_check $tr_proceed" ]
}

show_success_dialog() {
    local message

    if [ -n "${2:-}" ]; then
        printf -v message '%s: %s' "$1" "$2"
    else
        message="$1"
    fi
    printf '%s\n' "$icon_check $tr_ok" |
        rofi_notice @success-message "$message" 1 "" success_dialog
}

# Usage: kill_loading_notification
# Wait for rofi's layer surface to disappear before opening another dialog; kill alone returns before teardown finishes.
kill_loading_notification() {
    local waited=0 spinner_pid="$LOADING_ROFI_PID"

    if [ -n "$spinner_pid" ] && ps -p "$spinner_pid" > /dev/null 2>&1; then
        kill "$LOADING_ROFI_PID" 2>/dev/null
        # Bounded: a rofi that refuses to exit must not hang the menu.
        while ps -p "$LOADING_ROFI_PID" > /dev/null 2>&1 && [ "$waited" -lt 20 ]; do
            sleep 0.05
            waited=$((waited + 1))
        done
        if ps -p "$spinner_pid" > /dev/null 2>&1; then
            kill -9 "$spinner_pid" 2>/dev/null
        fi
        wait "$spinner_pid" 2>/dev/null || true
        LOADING_ROFI_PID=""
    fi
}

# The notification spec says markup sent to a server without body-markup is
# shown as regular text, so the body is escaped only when the daemon advertises
# the capability. The capability is read for each notification: notifications
# are infrequent, and a daemon restart must not leave a stale answer. A failed
# read keeps escaping, because raw user data on a markup daemon is the case
# that matters.
notification_body_markup_supported() {
    local capabilities=""

    if has_tool gdbus; then
        capabilities=$(gdbus call --session \
            --dest org.freedesktop.Notifications \
            --object-path /org/freedesktop/Notifications \
            --method org.freedesktop.Notifications.GetCapabilities 2>/dev/null) || capabilities=""
    elif has_tool dbus-send; then
        capabilities=$(dbus-send --session --print-reply \
            --dest=org.freedesktop.Notifications /org/freedesktop/Notifications \
            org.freedesktop.Notifications.GetCapabilities 2>/dev/null) || capabilities=""
    fi

    case "$capabilities" in
        ''|*body-markup*) return 0 ;;
        *) return 1 ;;
    esac
}

send_notification() {
    local summary="$1"
    local body="$2"
    local type="${3:-normal}"
    local fallback="${4:-yes}"

    if is_notification_service_running && has_tool notify-send; then
        local urgency="normal" escaped_body="$body"
        if [ "$type" = "error" ]; then
             urgency="critical"
        fi
        if notification_body_markup_supported; then
            escaped_body=$(escape_pango_text "$body")
        fi
        # The body and summary are data. Without --, a body that starts with a
        # dash is parsed as another notify-send option and the notification fails.
        if notify-send -u "$urgency" -a "HyprLTM-Net" -i "network-wireless" -- "$summary" "$escaped_body"; then
            return 0
        fi
    fi

    # A caller that already rendered the result as a dialog passes no; a second
    # fallback dialog would duplicate the success or error surface.
    [ "$fallback" = "no" ] && return 0

    if [ "$type" = "error" ]; then
         show_error_message "$icon_error $body"
    else
         show_success_message "$icon_check $body"
    fi
}

show_message() {
    local msg="$1"
    local custom_prompt="${2:-$tr_info}"

    printf '%s\n' "$icon_check $tr_ok" | rofi_notice @info-message "$msg" 1 "$custom_prompt" info_dialog
}

display_info_message() {
    local icon="${3:-$icon_info}"
    local message

    expand_newlines "$icon $1" message
    printf '%s\n' "$icon_close $tr_back" |
        rofi_notice @info-message "$message" 1 "${2:-$tr_info}" info_dialog

    return 0
}

_notification_service_state=""

# The service list is read once per run: every notification would otherwise start a
# busctl client, and the answer does not change while this short-lived menu runs.
is_notification_service_running() {
    if [ -z "$_notification_service_state" ]; then
        if has_tool busctl && busctl --user list 2>/dev/null | grep -qE "org.freedesktop.Notifications"; then
            _notification_service_state="yes"
        else
            _notification_service_state="no"
        fi
    fi

    [ "$_notification_service_state" = "yes" ]
}

show_success_message() {
    printf '%s\n' "$icon_check $tr_ok" |
        rofi_notice @success-message "$1" 1 "$tr_success" success_dialog
}

show_error_message() {
    printf '%s\n' "$icon_close $tr_ok" |
        rofi_notice @error-message "$1" 1 "$tr_error" error_dialog
}

# Usage: ask_validated_value <prompt> <validator> <error-message> [initial-value]
# Form 5 only. A rejected value comes back through -filter, so a long address does
# not have to be typed again. A caller that passes an already rejected value gets
# the error before the re-prompt, because the dialog that showed the rule is gone.
# A secret must never use this helper: a prefilled rofi argument is visible in
# /proc for as long as the dialog is open.
ask_validated_value() {
    local prompt="$1" validator="$2" error_message="$3" value="${4:-}" trimmed
    local -a prefill=()

    value=$(trim_text "$value")
    if [ -n "$value" ] && ! "$validator" "$value"; then
        show_message "$error_message" >/dev/null
    fi

    while true; do
        prefill=()
        if [ -n "$value" ]; then
            prefill=(-filter "$value")
        fi

        value=$(echo "" | display_menu 5 "$prompt" "" "${prefill[@]}")
        [ -n "$value" ] || return 1

        # nmcli trims surrounding whitespace on addresses, gateways, and DNS, so
        # the value that is validated and stored is the trimmed one.
        trimmed=$(trim_text "$value")
        [ -n "$trimmed" ] || continue

        if "$validator" "$trimmed"; then
            printf '%s\n' "$trimmed"
            return 0
        fi

        show_message "$error_message" >/dev/null
        value="$trimmed"
    done
}

# An SSID is kept exactly as typed, because a leading or trailing space can be part
# of the name. A rejected name is re-prompted with its text prefilled.
# Usage: ask_valid_ssid <prompt> [dialog-prompt]
ask_valid_ssid() {
    local prompt="$1" dialog_prompt="${2:-}" ssid=""
    local -a prefill=()

    while true; do
        prefill=()
        if [ -n "$ssid" ]; then
            prefill=(-filter "$ssid")
        fi

        ssid=$(echo "" | display_menu 5 "$prompt" "" "${prefill[@]}")
        [ -n "$ssid" ] || return 1

        if is_valid_ssid "$ssid"; then
            printf '%s\n' "$ssid"
            return 0
        fi

        show_message "$tr_hotspot_ssid_length" "$dialog_prompt" >/dev/null
    done
}

# Usage: ask_password [initial-prompt] [edit-prompt]
# The prompts default to the shared password keys. A secret with its own name,
# such as an 802.1X password or a WireGuard private key, passes both.
ask_password() {
    local initial_prompt="${1:-$tr_ask_password_prompt}"
    local edit_prompt="${2:-$tr_edit_password_prompt}"
    local password_input
    local password_shown="false"

    password_input=$(echo "" | display_menu 3 "$initial_prompt" "")

    if [ -z "$password_input" ]; then
        return 1
    fi

    while true; do
        local -a options=()
        local password_display=""

        options+=("$icon_unlock $tr_confirm_password_message")
        options+=("$icon_pen $tr_edit_password_message")

        if [ "$password_shown" = "true" ]; then
            password_display="$password_input"
            options+=("$icon_eye_closed $tr_hide_password_message: $password_display")
        else
            password_display=$(printf '•%.0s' $(seq 1 ${#password_input}))
            options+=("$icon_eye $tr_show_password_message: $password_display")
        fi

        options+=("$icon_close $tr_back")

        local action_choice
        action_choice=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_password_actions" "$icon_password")

        if [ -z "$action_choice" ] || [[ "$action_choice" =~ ^"$icon_close $tr_back" ]]; then
            return 1
        fi

        case "$action_choice" in
            *"$tr_show_password_message"*|*"$tr_hide_password_message"*)
                if [ "$password_shown" = "true" ]; then
                    password_shown="false"
                else
                    password_shown="true"
                fi
                ;;
            *"$tr_edit_password_message"*)
                # No prefill: rofi arguments are visible in /proc for as long as the dialog is
                # open, so the entry starts empty and the secret is not placed in a Rofi argument.
                local new_password
                new_password=$(echo "" | display_menu 3 "$edit_prompt" "")
                if [ -n "$new_password" ]; then
                    password_input="$new_password"
                    password_shown="false"
                fi
                ;;
            *"$tr_confirm_password_message"*)
                printf '%s\n' "$password_input"
                return
                ;;
        esac
    done
}

show_connection_details() {
    local active_ssid="$1"
    local device="$2"
    local ipv4 gateway hwaddr wifi_row signal bars rate freq chan band

    show_loading_notification "$tr_gathering_details"

    # Each address is read on its own, because an IPv6 address contains the colon that a
    # combined listing uses as its field separator.
    if ! ipv4=$(nmcli -e no -g IP4.ADDRESS device show "$device" | head -n 1) ||
        ! gateway=$(nmcli -e no -g IP4.GATEWAY device show "$device" | head -n 1) ||
        ! hwaddr=$(nmcli -e no -g GENERAL.HWADDR device show "$device"); then
        kill_loading_notification
        show_message "$tr_not_available"
        return
    fi

    # None of these fields can contain a colon, and the SSID, which can, is not requested.
    # The list is read on the same adapter as the addresses; without ifname a second
    # adapter's active network could supply the signal, rate, and frequency.
    wifi_row=$(nmcli -e no -g IN-USE,SIGNAL,BARS,RATE,FREQ,CHAN device wifi list ifname "$device" | grep '^\*' | head -n 1 || true)
    IFS=':' read -r _ signal bars rate freq chan <<< "$wifi_row"

    # The channel number alone cannot separate 5 GHz from 6 GHz; the frequency can.
    band="?"
    freq="${freq%% *}"
    if [[ "$freq" =~ ^[0-9]+$ ]]; then
        if [ "$freq" -lt 3000 ]; then
            band="2.4 GHz"
        elif [ "$freq" -lt 5925 ]; then
            band="5 GHz"
        else
            band="6 GHz"
        fi
    fi

    kill_loading_notification

    local -a details=()
    details+=("$icon_wifi_full $tr_ssid: $active_ssid")
    details+=("$icon_address $tr_ip_addr: ${ipv4:-?}")
    details+=("$icon_gateway $tr_gateway: ${gateway:-?}")
    details+=("$icon_wifi_full $tr_signal_strength: ${signal:-?}% (${bars:-?})")
    details+=("$icon_on $tr_speed: ${rate:-?}")
    details+=("$icon_wireless $tr_frequency: $band${chan:+ ($tr_channel_short $chan)}")
    details+=("$icon_devices $tr_mac_addr: ${hwaddr:-?}")
    details+=("$icon_chip $tr_device: $device")

    printf '%s\n' "${details[@]}" "$icon_close $tr_back" | display_menu 1 "$tr_connection_details_message" "$icon_active_details"
}

show_active_connection_details() {
    local device="$1"
    local details_raw
    if ! details_raw=$(nmcli --colors no device show "$device"); then
        show_message "$tr_not_available"
        return
    fi

    local prompt_text="$tr_active_connection_details_prompt"
    printf '%s\n' "$details_raw" "${icon_close} $tr_back" | display_menu 1 "$prompt_text" "$icon_active_details"
}

check_captive_portal() {
    local ssid="$1"
    sleep 2
    local connectivity
    connectivity=$(nmcli networking connectivity check 2>/dev/null)

    if [ "$connectivity" = "portal" ]; then
        local -a options=("$icon_close $tr_dismiss")
        if has_tool xdg-open; then
            options=("$icon_browser $tr_open_browser" "${options[@]}")
        fi
        local chosen
        # The prompt is literal text, so the message goes through --mesg; a `\n`
        # in the prompt would render as two characters.
        chosen=$(printf '%s\n' "${options[@]}" |
            display_menu 1 "$tr_captive_portal_title" "$icon_info" --mesg "$ssid: $tr_captive_portal_message")

        if [[ "$chosen" == *"$tr_open_browser"* ]]; then
            local native_uri
            native_uri=$(NetworkManager --print-config 2>/dev/null | grep -i "^uri=" | cut -d'=' -f2-)
            if [ -n "$native_uri" ]; then
                xdg-open "$native_uri" &>/dev/null
            else
                xdg-open "http://nmcheck.gnome.org" &>/dev/null
            fi
        fi
        return 0
    fi
    return 1
}


# =============================================================================
#                                   STATUS
# =============================================================================

status_menu() {
    local -a options=(
        "$icon_active_details $tr_active_connection_details"
        "$icon_devices $tr_all_device_status"
        "$icon_speedtest $tr_speedtest_menu"
        "$icon_close $tr_back"
    )

    while true; do
        local choice
        choice=$(printf '%s\n' "${options[@]}" | display_menu 1 "$status_menu_prompt" "$icon_status_chart")

        if [ -z "$choice" ] || [[ "$choice" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$choice" in
            *"$tr_active_connection_details")
                local active_conn_rows active_conn_device
                if ! active_conn_rows=$(nmcli -t -f DEVICE connection show --active); then
                    display_info_message "$tr_not_available"
                else
                    active_conn_device=$(printf '%s\n' "$active_conn_rows" | head -n 1)
                    if [ -z "$active_conn_device" ]; then
                        display_info_message "$tr_no_active_connection"
                    else
                        show_active_connection_details "$active_conn_device"
                    fi
                fi
                ;;
            *"$tr_all_device_status")
                local device_status
                if ! device_status=$(nmcli device status); then
                    display_info_message "$tr_not_available"
                else
                    printf '%s\n' "$device_status" "$icon_close $tr_back" | display_menu 1 "$status_menu_prompt" "$icon_status_chart"
                fi
                ;;
            *"$tr_speedtest_menu")
                run_speedtest
                ;;
        esac
    done
}

# =============================================================================
#                                 QR CODE
# =============================================================================

# Wi-Fi QR payloads use fields T, S, P and H, with backslash escapes for the five
# reserved characters. An all-hex SSID is quoted so a reader does not decode it as
# bytes. A password is never quoted: a 64-hex value is a raw PSK, and quoting it
# would turn the key into a different passphrase.
# Usage: wifi_qr_escape <value> [quote-hex]
wifi_qr_escape() {
    local value="$1"
    local quote_hex="${2:-no}"
    local quote_value="no"

    if [ "$quote_hex" = "yes" ] &&
        [[ "$value" =~ ^[0-9A-Fa-f]+$ ]] && [ $(( ${#value} % 2 )) -eq 0 ]; then
        quote_value="yes"
    fi

    # The backslash is escaped first, otherwise the escapes added below would grow.
    value="${value//\\/\\\\}"
    value="${value//;/\\;}"
    value="${value//,/\\,}"
    value="${value//:/\\:}"
    value="${value//\"/\\\"}"

    if [ "$quote_value" = "yes" ]; then
        value="\"$value\""
    fi

    printf '%s' "$value"
}

# Open and OWE map to nopass; personal modes map to WPA or WEP. Enterprise needs
# identity fields this function does not collect, so it is refused rather than mislabeled.
# Usage: wifi_qr_security_type <key-mgmt> [wep-key]
wifi_qr_security_type() {
    case "$1" in
        ""|None|none|open)
            if [ -n "${2:-}" ]; then printf 'WEP\n'; else printf 'nopass\n'; fi
            ;;
        wpa-psk|sae) printf 'WPA\n' ;;
        # Android maps nopass to both an open and an OWE configuration; T:OWE is
        # rejected as an unsupported security type.
        owe) printf 'nopass\n' ;;
        *) return 1 ;;
    esac
}

# Usage: wifi_qr_encode <ssid> <key-mgmt> <password> [hidden] [wep-key]
# Sets QR_FILE to the private image path. Returns 1 for an unsupported mode, 2
# for a missing secret, 3 for an encode failure, 4 for a runtime directory
# failure, and 5 when qrencode is missing.
wifi_qr_encode() {
    local ssid="$1"
    local key_mgmt="$2"
    local password="$3"
    local hidden="${4:-no}"
    local wep_key="${5:-}"
    local security_type qr_string qr_status

    QR_FILE=""

    has_tool qrencode || return 5

    if ! security_type=$(wifi_qr_security_type "$key_mgmt" "$wep_key"); then
        return 1
    fi

    if [ "$security_type" = "WEP" ]; then
        password="$wep_key"
    fi

    if [ "$security_type" != "nopass" ] && [ -z "$password" ]; then
        return 2
    fi

    qr_string="WIFI:T:${security_type};S:$(wifi_qr_escape "$ssid" yes);"
    if [ "$security_type" != "nopass" ]; then
        qr_string+="P:$(wifi_qr_escape "$password");"
    fi
    if [ "$hidden" = "yes" ]; then
        qr_string+="H:true;"
    fi
    qr_string+=";"

    prepare_qr_dir || return 4

    QR_FILE="$QR_DIR/qr.png"
    # The payload goes straight into the encoder on standard input, so it is never
    # written to a file of its own. Only the image exists, mode 0600 in a 0700 directory.
    printf '%s' "$qr_string" | qrencode -o "$QR_FILE" -s 10 -m 2
    qr_status=$?
    chmod 600 "$QR_FILE" 2>/dev/null || true

    if [ "$qr_status" -ne 0 ] || [ ! -s "$QR_FILE" ]; then
        rm -f -- "$QR_FILE"
        QR_FILE=""
        return 3
    fi

    return 0
}

# Usage: show_qrcode <ssid> <key-mgmt> <password> [hidden] [wep-key]
show_qrcode() {
    local ssid="$1"
    local key_mgmt="$2"
    local password="$3"
    local hidden="${4:-no}"
    local wep_key="${5:-}"
    local qr_file qr_status choice caption done_row selected_row

    show_loading_notification "$tr_qrcode_generating"
    wifi_qr_encode "$ssid" "$key_mgmt" "$password" "$hidden" "$wep_key"
    qr_status=$?
    qr_file="$QR_FILE"
    kill_loading_notification

    case "$qr_status" in
        0) ;;
        1) show_message "$tr_qrcode_unsupported" "$tr_qrcode_message"; return ;;
        2) show_message "$tr_qrcode_no_password" "$tr_qrcode_message"; return ;;
        5) show_message "$tr_qrcode_error" "$tr_qrcode_message"; return ;;
        *) show_message "$tr_qrcode_error" "$tr_qrcode_message"; return ;;
    esac

    if ! prepare_hotspot_dialog_theme "@info-message"; then
        show_message "$tr_qrcode_error" "$tr_qrcode_message"
        rm -f -- "$qr_file"
        return
    fi

    caption="$icon_qrcode  $tr_scan_to_connect"
    done_row="$icon_close $tr_done"
    selected_row=1

    while true; do
        choice=$(
            {
                printf '%s\0icon\x1f%s\n' "$caption" "$qr_file"
                printf '%s\0icon\x1f%s\n' "$done_row" "$qr_file"
            } | rofi_hotspot_dialog "$tr_qrcode_message" "$selected_row" "@info-message"
        )
        qr_status=$?
        [ "$qr_status" -eq 0 ] || break
        [ "$choice" != "$done_row" ] || break
        selected_row=1
    done

    rm -f -- "$qr_file" "$HOTSPOT_DIALOG_THEME_FILE"
}

# Usage: show_secret_message <message>
# The secret messages are prose and can be several lines, so they go through the
# same notice layout the warning and success dialogs use. The error token,
# keep-input mode, and secret_dialog name distinguish a refused secret read from
# the generic info message, which uses @info-message and hides the input bar.
show_secret_message() {
    local message="$1"

    printf '%s\n' "$icon_check $tr_ok" |
        rofi_notice @error-message "$message" 1 "$icon_warning $tr_secret_unavailable_title" secret_dialog keep-input
}

# Usage: shell_quote_value <text>
# Wraps a value in single quotes the way a shell expects, so a name containing a
# quote (John's WiFi) still produces a command the reader can paste and run.
shell_quote_value() {
    local value="$1"
    printf "'%s'\n" "${value//\'/\'\\\'\'}"
}

# Usage: show_secret_unavailable [resolved-permission] [connection-name]
# The message for a stored secret this session may not read. It states what can be
# observed instead of guessing a cause: NetworkManager gates the read through
# polkit, the profile decides which action it asks for, and "auth" means the
# question was never answered. The manual command is the same one the desktop
# editors end up calling, so it is the way through rather than a workaround.
show_secret_unavailable() {
    local permission="${1:-}"
    local connection_name="${2:-}"
    local detail

    if [ "$permission" = "auth" ]; then
        detail="$tr_secret_refused_auth"
        # The message ends with the command to run, so the profile name completes it
        # and is quoted the way the shell expects, so the line can be pasted as shown.
        if [ -n "$connection_name" ]; then
            detail="$detail $(shell_quote_value "$connection_name")"
        fi
    else
        # This branch is a full sentence ending in a period, and the caller reached it
        # from that profile's own menu, so the name is neither needed nor punctuated
        # in a way that would read well if appended.
        detail="$tr_secret_refused"
    fi

    show_secret_message "$detail"
}

# =============================================================================
#                            BT TETHER MENU
# =============================================================================

# bluetoothctl prints "Device <address> <name>". The prefix and the address are
# removed literally so a name keeps its own spacing; awk field splitting would
# collapse runs of spaces inside the name.
# Usage: parse_bluetooth_device_line <line> <mac-var> <name-var>
parse_bluetooth_device_line() {
    local line="$1"
    local -n out_mac=$2 out_name=$3

    case "$line" in
        "Device "*) line="${line#Device }" ;;
        *) return 1 ;;
    esac

    out_mac="${line%% *}"
    out_name=""
    [ "$line" = "$out_mac" ] || out_name="${line#* }"
    [ -n "$out_mac" ]
}

menu_bt_tether() {
    if ! has_tool bluetoothctl; then
        show_error_message "$tr_btctl_not_found"
        return
    fi

    if ! bluetoothctl show 2>/dev/null | grep -q "Powered:"; then
        show_error_message "$tr_bt_no_adapter"
        return
    fi

    if ! bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
        local choice
        choice=$(printf '%s\n' "$icon_bluetooth  $tr_bt_power_on" "$icon_close $tr_cancel" | display_menu 1 "$tr_bt_is_off" "$icon_bluetooth")
        [[ "$choice" != *"$tr_bt_power_on"* ]] && return
        show_loading_notification "$icon_bluetooth $tr_bt_powering"
        run_with_timeout 5 bluetoothctl power on &>/dev/null
        kill_loading_notification
        if ! bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
            show_error_message "$tr_bt_power_failed"
            return
        fi
    fi

    local mac name line
    local -a bt_options=()
    local idx=0
    declare -a bt_addrs bt_names bt_paired

    while true; do
        show_loading_notification "$tr_bt_scanning"
        bluetoothctl -- scan on &>/dev/null &
        BT_SCAN_PID=$!
        disown "$BT_SCAN_PID" 2>/dev/null
        sleep 8
        kill "$BT_SCAN_PID" 2>/dev/null
        wait "$BT_SCAN_PID" 2>/dev/null
        BT_SCAN_PID=""
        kill_loading_notification

        bt_options=()
        idx=0
        bt_addrs=()
        bt_names=()
        bt_paired=()

        local all_devices
        all_devices=$(run_with_timeout 5 bluetoothctl devices 2>/dev/null | sort -u)
        local paired_list
        paired_list=$(run_with_timeout 5 bluetoothctl paired-devices 2>/dev/null | awk '{print $2}')

        while IFS= read -r line; do
            [ -z "$line" ] && continue
            parse_bluetooth_device_line "$line" mac name || continue

            local is_paired=0
            echo "$paired_list" | grep -qF "$mac" && is_paired=1

            # A device only has a profile once it has been paired, and resolving one costs a
            # read per profile, so the scan does not look one up for every nearby device.
            local existing_uuid="" active_status lookup_status=0
            if [ "$is_paired" -eq 1 ]; then
                existing_uuid=$(find_bluetooth_profile_uuid "$mac")
                lookup_status=$?
            fi

            if [ "$is_paired" -eq 1 ] && [ -n "$existing_uuid" ]; then
                local status=""
                connection_is_active "$existing_uuid"
                active_status=$?
                if [ "$active_status" -eq 0 ]; then
                    status=" ($tr_status_connected)"
                elif [ "$active_status" -eq 2 ]; then
                    status=" ($tr_not_available)"
                fi
                bt_options+=("$icon_bluetooth  $name$status")
            elif [ "$is_paired" -eq 1 ] && [ "$lookup_status" -eq 2 ]; then
                bt_options+=("$icon_bluetooth  $name ($tr_not_available)")
            elif [ "$is_paired" -eq 1 ]; then
                bt_options+=("$icon_bluetooth  $name: $tr_bt_connect")
            else
                bt_options+=("$icon_bluetooth  $name: $tr_bt_pair_connect")
            fi
            bt_addrs[idx]="$mac"
            bt_names[idx]="$name"
            bt_paired[idx]="$is_paired"
            ((idx++))
        done <<< "$all_devices"

        [ "${#bt_options[@]}" -eq 0 ] && { display_info_message "$tr_bt_no_devices" "" "$icon_bluetooth"; return; }
        bt_options+=("$icon_refresh $tr_bt_rescan" "$icon_close $tr_back")

        local chosen_row
        chosen_row=$(printf '%s\n' "${bt_options[@]}" | display_menu 1 "$tr_bt_select_device" "$icon_bluetooth" -format i -only-match)

        # With -format i the reply is the row number: the devices come first, then the
        # rescan action, then back. Anything else, including a canceled dialog, returns.
        case "$chosen_row" in
            ""|*[!0-9]*) return ;;
        esac
        [ "$chosen_row" -eq "$idx" ] && continue
        [ "$chosen_row" -gt "$idx" ] && return

        for ((i=0; i<idx; i++)); do
            if [ "$chosen_row" -eq "$i" ]; then
                mac="${bt_addrs[$i]}"
                name="${bt_names[$i]}"

                if [ "${bt_paired[$i]}" -eq 0 ]; then
                    while true; do
                        show_loading_notification "$tr_bt_pairing"
                        local pair_out
                        pair_out=$(echo -e "agent NoInputNoOutput\ndefault-agent\npair $mac\ntrust $mac\nquit" | run_with_timeout 20 bluetoothctl 2>&1)
                        kill_loading_notification
                        if bluetoothctl paired-devices 2>/dev/null | grep -qF "$mac"; then
                            break
                        fi
                        local choice
                        choice=$(show_error_dialog "$pair_out")
                        case "$choice" in
                            *"$tr_try_again"|*"$tr_edit_password_message") continue ;;
                            *) send_notification "$tr_bt_pair_failed" "$name" "error"; return ;;
                        esac
                    done
                fi

                local uuid bluetooth_lookup_status
                uuid=$(find_bluetooth_profile_uuid "$mac")
                bluetooth_lookup_status=$?
                if [ "$bluetooth_lookup_status" -eq 2 ]; then
                    send_notification "$tr_bt_create_failed" "$tr_not_available" "error"
                    return
                fi

                if [ -z "$uuid" ]; then
                    local profile_name="BT-$name"
                    while true; do
                        show_loading_notification "$icon_bluetooth $tr_bt_creating_profile"
                        local add_out
                        add_out=$(run_with_timeout 10 nmcli connection add type bluetooth con-name "$profile_name" bluetooth.type panu bluetooth.bdaddr "$mac" 2>&1)
                        local add_r=$?
                        kill_loading_notification
                        if [ $add_r -eq 0 ]; then
                            uuid=$(find_bluetooth_profile_uuid "$mac")
                            if [ "$?" -eq 2 ]; then
                                send_notification "$tr_bt_create_failed" "$tr_not_available" "error"
                                return
                            fi
                            break
                        fi
                        local choice
                        choice=$(show_error_dialog "$add_out")
                        case "$choice" in
                            *"$tr_try_again"|*"$tr_edit_password_message") continue ;;
                            *) send_notification "$tr_bt_create_failed" "$name" "error"; return ;;
                        esac
                    done
                fi

                while true; do
                    show_loading_notification "$tr_bt_connecting"
                    local up_out
                    up_out=$(LC_ALL=C run_with_timeout 10 nmcli connection up uuid "$uuid" 2>&1)
                    local r=$?
                    kill_loading_notification
                    if [ $r -eq 0 ]; then
                        local active_status
                        connection_is_active "$uuid"
                        active_status=$?
                        if [ "$active_status" -eq 0 ]; then
                            send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$name'"
                            return
                        fi
                        if [ "$active_status" -eq 2 ]; then
                            show_message "$tr_not_available"
                            return
                        fi
                        up_out="$tr_notice_error_body '$name'"
                    fi
                    local choice
                    choice=$(show_error_dialog "$up_out")
                    case "$choice" in
                        *"$tr_try_again"|*"$tr_edit_password_message") continue ;;
                        *) send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$name'" "error" "no"; return ;;
                    esac
                done
            fi
        done
    done
}

# =============================================================================
#                               MAIN MENU
# =============================================================================

# Usage: network_status_header
# Reports radio or adapter state. main_menu_header appends any icon-fallback notice.
network_status_header() {
    local -a lines=()
    local fields hardware software

    if [ "${interfaces_query_failed:-no}" = yes ]; then
        printf '%s' "$icon_wifi_disable  $tr_not_available"
        return
    fi

    if [ -z "${wifi_interfaces[0]:-}" ]; then
        lines+=("$icon_wifi_disable  $tr_no_wifi_interface")
    else
        fields=$(nmcli -t -f WIFI-HW,WIFI radio 2>/dev/null)
        hardware="${fields%%:*}"
        software="${fields##*:}"
        if [ -n "$hardware" ] && [ -n "$software" ] &&
           ! radio_state_matches enabled "$hardware" "$software"; then
            lines+=("$icon_wifi_disable  $tr_wifi:  $tr_status_disabled")
        fi
    fi

    if [ -z "${wifi_interfaces[0]:-}" ] && [ -z "${ethernet_interfaces[0]:-}" ]; then
        lines+=("$icon_ethernet  $tr_no_ethernet_device")
    fi

    local IFS=$'\n'
    printf '%s' "${lines[*]}"
}

# Usage: main_menu_header
# Prints the network status header and appends the icon fallback notice, so a
# user who launches from a keybind sees why the icons are missing.
main_menu_header() {
    local header
    header="$(network_status_header)"
    if [ "$icons_dropped" = yes ]; then
        header="${header:+$header }$tr_icons_hidden"
    fi
    printf '%s' "$header"
}

main_menu() {

    if ! is_notification_service_running; then
        if ! show_warning_dialog "$icon_warning $tr_warn_no_notification" "$tr_warn_no_notification_desc"; then
            return 0
        fi
    fi

    local -a options=(
        "$icon_wifi_full  $tr_wifi"
        "$icon_ethernet  $tr_wired"
        "$icon_vpn  $tr_vpn_short"
        "$icon_bookmark_saved  $tr_saved_connections"
        "$icon_status_chart  $tr_status_short"
        "$icon_airplane  $tr_airplane_mode_message"
        "$icon_close $tr_exit"
    )

    while true; do
        local choice
        refresh_network_interfaces
        choice=$(printf '%s\n' "${options[@]}" | display_menu 1 "$main_menu_prompt" "$icon_network" --mesg "$(main_menu_header)")

        if [ -z "$choice" ] || [[ "$choice" =~ ^"$icon_close $tr_exit" ]]; then
            exit 0
        fi

        case "$choice" in
            *"$tr_wifi")
                menu_wifi
                ;;
            *"$tr_wired")
                menu_wired
                ;;
            *"$tr_vpn_short")
                vpn_menu
                ;;
            *"$tr_saved_connections")
                menu_known_connections "all"
                ;;
            *"$tr_status_short")
                status_menu
                ;;
            *"$tr_airplane_mode_message")
                toggle_airplane_mode
                ;;
        esac
        $DO_EXIT && break
    done
    exit 0
}

