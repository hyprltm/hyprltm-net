# =============================================================================
#                            TRANSLATION LOADER
# =============================================================================

# Usage: load_translation_file <path>
#
# Reads a data-only translation file. A record is split at the first `=`, so the
# value is literal text: quotes, `$`, backticks, and `#` are never interpreted.
# Only `\n` is decoded, to a newline. A CRLF line ending is read as the end of
# the line and an initial byte-order mark as a signature, so a file saved on
# another platform still loads. Every line is validated before anything is
# assigned, so a malformed file leaves the previous strings in place. A rejected
# file is reported as file:line on stderr.
load_translation_file() {
    local file="$1"
    local line number=0 key value
    local -A pending=()
    local -A seen=()

    if [ ! -f "$file" ]; then
        printf 'translation file not found: %s\n' "$file" >&2
        return 1
    fi

    while IFS= read -r line || [ -n "$line" ]; do
        number=$((number + 1))

        # The same trailing-CR rule as the config parser: one CR before the
        # newline is the line ending, not content. A CR anywhere else is
        # malformed. The config parser skips that line and reports it; the
        # translation loader refuses the whole file, because a half-loaded
        # language is worse than the English fallback.
        line="${line%$'\r'}"

        # Strip a U+FEFF only at the start as a signature; elsewhere it remains content.
        if [ "$number" -eq 1 ] && [[ "$line" == $'\xEF\xBB\xBF'* ]]; then
            printf 'translation %s:%d: ignoring byte-order mark\n' "$file" "$number" >&2
            line="${line#$'\xEF\xBB\xBF'}"
        fi

        case "$line" in
            *$'\r'*)
                printf 'invalid translation %s:%d: carriage return inside a line\n' "$file" "$number" >&2
                return 1
                ;;
        esac

        case "$line" in
            ''|'#'*) continue ;;
        esac

        case "$line" in
            *=*) ;;
            *)
                printf 'invalid translation %s:%d: missing =\n' "$file" "$number" >&2
                return 1
                ;;
        esac

        key="${line%%=*}"
        value="${line#*=}"

        if [[ ! "$key" =~ ^tr_[a-z0-9_]+$ ]]; then
            printf 'invalid translation %s:%d: bad key %s\n' "$file" "$number" "$key" >&2
            return 1
        fi

        if [ -n "${seen[$key]+x}" ]; then
            printf 'invalid translation %s:%d: duplicate key %s\n' "$file" "$number" "$key" >&2
            return 1
        fi

        seen[$key]=1
        pending[$key]="${value//\\n/$'\n'}"
    done < "$file"

    for key in "${!pending[@]}"; do
        printf -v "$key" '%s' "${pending[$key]}"
    done
}

# =============================================================================
#                     AUTO-LOAD SYSTEM LANGUAGE
# =============================================================================

# GNU gettext precedence: the base locale is LC_ALL, then LC_MESSAGES, then LANG.
# C and POSIX select English and suppress LANGUAGE; otherwise the LANGUAGE
# entries are tried first, then the base locale. Each value is reduced to a
# two- or three-letter language by dropping the encoding, the modifier, and the
# region, and the first value whose file exists wins.
_bt_i18n_dir="$(dirname "${BASH_SOURCE[0]}")/i18n"
if ! load_translation_file "$_bt_i18n_dir/en.lang"; then
    printf 'Error: cannot load English translations from %s\n' "$_bt_i18n_dir/en.lang" >&2
    exit 1
fi

_bt_try_locale() {
    local value="$1" lang

    [ -n "$value" ] || return 1
    lang="${value%%.*}"
    lang="${lang%%@*}"
    lang="${lang%%_*}"

    case "$lang" in
        C|POSIX|en) return 0 ;;
    esac
    [[ "$lang" =~ ^[a-z]{2,3}$ ]] || return 1
    [ -f "$_bt_i18n_dir/$lang.lang" ] || return 1
    if ! load_translation_file "$_bt_i18n_dir/$lang.lang"; then
        printf 'Error: cannot load translations from %s\n' "$_bt_i18n_dir/$lang.lang" >&2
        return 1
    fi
    return 0
}

_bt_base_locale="${LC_ALL:-}"
[ -n "$_bt_base_locale" ] || _bt_base_locale="${LC_MESSAGES:-}"
[ -n "$_bt_base_locale" ] || _bt_base_locale="${LANG:-}"
_bt_base_lang="${_bt_base_locale%%.*}"
_bt_base_lang="${_bt_base_lang%%@*}"
_bt_base_lang="${_bt_base_lang%%_*}"
case "$_bt_base_lang" in
    C|POSIX) _bt_base_lang="C" ;;
esac

_bt_loaded=no
if [ "$_bt_base_lang" != "C" ] && [ -n "${LANGUAGE:-}" ]; then
    IFS=':' read -r -a _bt_language_values <<< "$LANGUAGE"
    for _bt_locale_value in "${_bt_language_values[@]}"; do
        if _bt_try_locale "$_bt_locale_value"; then
            _bt_loaded=yes
            break
        fi
    done
fi
if [ "$_bt_loaded" = no ] && [ "$_bt_base_lang" != "C" ]; then
    _bt_try_locale "$_bt_base_locale"
fi
unset -f _bt_try_locale
unset _bt_base_lang _bt_base_locale _bt_i18n_dir _bt_language_values _bt_locale_value _bt_loaded
