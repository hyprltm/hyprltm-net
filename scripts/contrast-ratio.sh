#!/usr/bin/env bash
# Usage: contrast-ratio.sh <foreground-hex> <background-hex>
# Prints the WCAG 2.x contrast ratio with two decimals. The inputs are opaque
# #rrggbb values; palette alpha is ignored because the ratio describes the ink
# against the surface, not the compositor blend.
set -u

usage() {
    printf 'Usage: %s <foreground> <background>\n' "${0##*/}" >&2
    exit 2
}

[ "$#" -eq 2 ] || usage

foreground="${1#\#}"
background="${2#\#}"

[[ "$foreground" =~ ^[0-9A-Fa-f]{6}$ ]] || {
    printf 'Invalid color: %s\n' "$1" >&2
    exit 2
}
[[ "$background" =~ ^[0-9A-Fa-f]{6}$ ]] || {
    printf 'Invalid color: %s\n' "$2" >&2
    exit 2
}

awk -v fg="$foreground" -v bg="$background" '
function hex_value(char) {
    return index("0123456789abcdef", tolower(char)) - 1
}
function channel(hex, position) {
    return hex_value(substr(hex, position, 1)) * 16 + hex_value(substr(hex, position + 1, 1))
}
function luminance(hex,   red, green, blue) {
    red = channel(hex, 1) / 255
    green = channel(hex, 3) / 255
    blue = channel(hex, 5) / 255
    red = (red <= 0.03928) ? red / 12.92 : ((red + 0.055) / 1.055) ^ 2.4
    green = (green <= 0.03928) ? green / 12.92 : ((green + 0.055) / 1.055) ^ 2.4
    blue = (blue <= 0.03928) ? blue / 12.92 : ((blue + 0.055) / 1.055) ^ 2.4
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue
}
BEGIN {
    first = luminance(fg)
    second = luminance(bg)
    if (first < second) {
        swap = first
        first = second
        second = swap
    }
    printf "%.2f\n", (first + 0.05) / (second + 0.05)
}'
