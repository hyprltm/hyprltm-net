#!/usr/bin/env bash
set -o pipefail
#    __  __                 __   ________  ___       _   __    __
#   / / / /_  ______  _____/ /  /_  __/  |/  /      / | / /___/ /_
#  / /_/ / / / / __ \/ ___/ /    / / / /|_/ /_____ /  |/ / _  / __/
# / __  / /_/ / /_/ / /  / /___ / / / /  / /_____ / /|  /  __/ /_
#/_/ /_/\__, / .___/_/  /_____//_/ /_/  /_/      /_/ |_/\___/\__/
#      /____/_/
#
# Copyright © 2025-2026 Djalel Oukid (sniper1720)

# Version: 0.6.0
# Description: A Rofi-based Network Manager for Hyprland (and others).

_mod_dir="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/modules"
_script_dir="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

# Each source carries a directive so ShellCheck can read the modules together
# with this script, which is what resolves the keys and helpers they share.
# shellcheck source=modules/lib.sh
source "$_mod_dir/lib.sh"
# shellcheck source=modules/i18n.sh
source "$_mod_dir/i18n.sh"
# shellcheck source=modules/cli.sh
source "$_mod_dir/cli.sh"

# The command line is answered before the UI modules load: --help and --version
# must work on a host without rofi or nmcli, and status must not need a display.
case "${1:-}" in
    -h|--help)
        print_help
        exit 0
        ;;
    -V|--version)
        print_version
        exit 0
        ;;
    status)
        shift
        run_status "$@"
        exit $?
        ;;
    "")
        ;;
    *)
        printf 'hyprltm-net: unrecognized argument: %s\n\n' "$1" >&2
        print_usage >&2
        exit 1
        ;;
    esac

# shellcheck source=modules/core.sh
source "$_mod_dir/core.sh"
# shellcheck source=modules/profiles.sh
source "$_mod_dir/profiles.sh"
# shellcheck source=modules/wifi.sh
source "$_mod_dir/wifi.sh"
# shellcheck source=modules/ethernet.sh
source "$_mod_dir/ethernet.sh"
# shellcheck source=modules/hotspot.sh
source "$_mod_dir/hotspot.sh"
# shellcheck source=modules/airplane.sh
source "$_mod_dir/airplane.sh"
# shellcheck source=modules/vpn.sh
source "$_mod_dir/vpn.sh"
# shellcheck source=modules/speedtest.sh
source "$_mod_dir/speedtest.sh"
unset _mod_dir

prepare_icon_font
main_menu

