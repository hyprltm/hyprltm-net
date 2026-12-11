#!/usr/bin/env bash

GREEN='\033[0;32m'   # ltmnight7 (#50fa7b)
RED='\033[0;31m'     # ltmnight4 (#ff5555)
YELLOW='\033[1;33m'  # ltmnight6 (#f1fa8c)
PURPLE='\033[0;35m'  # ltmnight9 (#bd93f9)
CYAN='\033[0;36m'    # ltmnight8 (#8be9fd)
NC='\033[0m'         # No Color

echo -e "${PURPLE}╔══════════════════════════════════════════╗${NC}"
echo -e "${PURPLE}║      ${RED}HyprLTM-Net Uninstaller${PURPLE}             ║${NC}"
echo -e "${PURPLE}╚══════════════════════════════════════════╝${NC}"
echo ""

DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/hyprltm-net"
BIN_DIR="$HOME/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hyprltm"
MANIFEST="$DATA_DIR/.installed-files"

usage() {
    printf '%s\n' \
        'Usage: uninstall.sh [--purge]' \
        '  --purge   also remove retained themes, producer inputs, and configuration' >&2
}

PURGE=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --purge) PURGE=true ;;
        -h|--help)
            printf '%s\n' \
                'Usage: uninstall.sh [--purge]' \
                '  --purge   also remove retained themes, producer inputs, and configuration'
            exit 0
            ;;
        *)
            usage
            exit 2
            ;;
    esac
    shift
done

# Without a manifest there is nothing this script can remove safely. A manual install,
# or an install made by an older version, is left for the user to inspect and delete.
if [ ! -e "$MANIFEST" ]; then
    echo -e "${YELLOW}No install manifest found at $MANIFEST.${NC}"
    echo "Nothing was removed. If you installed manually, delete the files you copied:"
    echo "  $DATA_DIR"
    echo "  $BIN_DIR/hyprltm-net"
    echo "  any hyprltm-net*.rasi and ltmnight.rasi files an older version left in your rofi theme directory"
    exit 0
fi

if [ ! -f "$MANIFEST" ] || [ ! -r "$MANIFEST" ]; then
    echo -e "${RED}Error: the install manifest at $MANIFEST is not a readable file.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
fi

if [ "$PURGE" = true ]; then
    echo -e "${YELLOW}This removes HyprLTM-Net's bundled runtime files, bundled themes,"
    echo -e "Omarchy and Wallust producer inputs, and the configuration file it created."
    echo -e "Files you changed yourself are kept.${NC}"
else
    echo -e "${YELLOW}This removes HyprLTM-Net's bundled runtime files.${NC}"
    echo "Bundled themes, Omarchy and Wallust producer inputs, and configuration are kept."
    echo "The uninstaller and manifest are kept so --purge can run later."
fi
read -r -p "Continue? [y/N] " confirm
if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    echo -e "${CYAN}Uninstallation canceled.${NC}"
    exit 0
fi

# Serialize with the installer. The lock lives in the state directory so purging
# the data directory cannot delete a file another process still holds.
if ! command -v flock >/dev/null 2>&1; then
    echo -e "${RED}Error: flock is required to serialize installs. It ships with util-linux.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
fi
lock_dir="${XDG_STATE_HOME:-$HOME/.local/state}/hyprltm-net"
mkdir -p -- "$lock_dir" || {
    echo -e "${RED}Error: could not create $lock_dir.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
}
exec {install_lock_fd}>"$lock_dir/install.lock" || {
    echo -e "${RED}Error: could not open the install lock.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
}
flock -w 30 "$install_lock_fd" || {
    echo -e "${RED}Error: another install or uninstall is still running.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
}

echo ""
echo -e "${CYAN}Removing files...${NC}"

removed=0
kept=0
removal_failed=0
manifest_read_status=0

remove_verified_file() {
    local path="$1"
    local checksum="$2"

    if [ ! -e "$path" ]; then
        return 0
    fi
    if [ "$(sha256sum "$path" | cut -d' ' -f1)" = "$checksum" ]; then
        if rm -f -- "$path"; then
            removed=$((removed + 1))
            echo -e "  ${GREEN}✓${NC} Removed $path"
        else
            removal_failed=1
            echo -e "  ${RED}✗${NC} Could not remove $path"
            return 1
        fi
    else
        kept=$((kept + 1))
        echo -e "  ${YELLOW}!${NC} Kept $path (modified since install)"
    fi
}

while IFS=$'\t' read -r kind checksum path || [ -n "$path" ]; do
    [ -n "$path" ] || continue

    case "$kind" in
        symlink)
            if [ -L "$path" ] && [ "$(readlink "$path")" = "$checksum" ]; then
                if rm -f -- "$path"; then
                    removed=$((removed + 1))
                    echo -e "  ${GREEN}✓${NC} Removed $path"
                else
                    removal_failed=1
                    echo -e "  ${RED}✗${NC} Could not remove $path"
                fi
            elif [ -e "$path" ] || [ -L "$path" ]; then
                kept=$((kept + 1))
                echo -e "  ${YELLOW}!${NC} Kept $path (not the symlink this install created)"
            fi
            ;;
        file)
            # Keep the uninstaller after a normal run: the retained manifest is
            # only useful when the script that reads it stays behind too.
            if [ "$PURGE" = false ] && [ "$path" = "$DATA_DIR/uninstall.sh" ]; then
                kept=$((kept + 1))
            else
                remove_verified_file "$path" "$checksum" || removal_failed=1
            fi
            ;;
        theme)
            if [ "$PURGE" = true ]; then
                remove_verified_file "$path" "$checksum" || removal_failed=1
            else
                kept=$((kept + 1))
            fi
            ;;
        config)
            if [ "$PURGE" = true ]; then
                remove_verified_file "$path" "$checksum" || removal_failed=1
            elif [ -e "$path" ]; then
                kept=$((kept + 1))
            fi
            ;;
    esac
done < "$MANIFEST" || manifest_read_status=$?

if [ "$manifest_read_status" -ne 0 ]; then
    echo -e "${RED}Error: could not read the install manifest at $MANIFEST.${NC}" >&2
    echo "Nothing was removed." >&2
    exit 1
fi

# Keep the manifest and this script after a non-purge run so --purge can remove
# retained assets locally; prune empty runtime directories now.
rmdir "$DATA_DIR/themes/producers" "$DATA_DIR/themes" "$DATA_DIR/modules/i18n" "$DATA_DIR/modules" 2>/dev/null
if [ "$PURGE" = true ]; then
    if [ "$removal_failed" -eq 0 ]; then
        if rm -f -- "$MANIFEST"; then
            rmdir "$DATA_DIR" 2>/dev/null
            rmdir "$CONFIG_DIR" 2>/dev/null && echo -e "  ${GREEN}✓${NC} Removed $CONFIG_DIR"
        else
            removal_failed=1
            echo -e "  ${RED}✗${NC} Could not remove $MANIFEST"
        fi
    fi
fi

echo ""
echo -e "${CYAN}Removed $removed files, kept $kept.${NC}"
if [ "$removal_failed" -ne 0 ]; then
    echo -e "  ${RED}✗${NC} Some files could not be removed. The install manifest was kept." >&2
    exit 1
fi
if [ "$kept" -gt 0 ]; then
    if [ "$PURGE" = true ]; then
        echo -e "${YELLOW}Kept files were modified after install.${NC}"
    else
        echo -e "${YELLOW}Kept files are retained themes, Omarchy or Wallust producer inputs,${NC}"
        echo -e "${YELLOW}configuration, or files modified after install.${NC}"
    fi
fi

if [ "$PURGE" = false ]; then
    echo ""
    echo -e "${YELLOW}To remove the retained themes, producer inputs, and configuration, run:${NC}"
    echo "  $DATA_DIR/uninstall.sh --purge"
fi

echo ""
echo -e "${PURPLE}╔══════════════════════════════════════════╗${NC}"
echo -e "${PURPLE}║      ${GREEN}Uninstallation Complete!${PURPLE}            ║${NC}"
echo -e "${PURPLE}╚══════════════════════════════════════════╝${NC}"
echo ""
echo -e "${YELLOW}Manual Cleanup Reminders:${NC}"
echo -e "  1. Remove keybind from Hyprland config${NC}:"
echo -e "     ${RED}# ~/.config/hypr/hyprland.lua:${NC}"
echo -e "     ${RED}hl.bind(\"SUPER + N\", hl.dsp.exec_cmd(\"hyprltm-net\"))${NC}"
echo ""
echo -e "  2. Remove on-click from ${CYAN}~/.config/waybar/config.jsonc${NC}:"
echo -e "     ${RED}\"on-click\": \"hyprltm-net\"${NC}"
echo ""
echo -e "${CYAN}Thank you for using HyprLTM-Net!${NC}"
