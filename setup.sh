#!/usr/bin/env bash

set -u -o pipefail
shopt -s nullglob
umask 077

GREEN='\033[0;32m'   # ltmnight7 (#50fa7b)
RED='\033[0;31m'     # ltmnight4 (#ff5555)
YELLOW='\033[1;33m'  # ltmnight6 (#f1fa8c)
PURPLE='\033[0;35m'  # ltmnight9 (#bd93f9)
CYAN='\033[0;36m'    # ltmnight8 (#8be9fd)
NC='\033[0m'         # No Color

manifest_stage=""
desktop_tmp=""
bootstrap_dir=""
transaction_dir=""
transaction_active=no
transaction_mutated=no
transaction_committed=no
transaction_keep=no
transaction_paths=()
transaction_new_directories=()
declare -A transaction_backup_names=()
declare -A transaction_existed=()

transaction_track_new() {
    local path="$1"
    [ "$transaction_active" = yes ] || return 0
    [ -z "${transaction_backup_names[$path]+set}" ] || return 0
    transaction_paths+=("$path")
    transaction_backup_names["$path"]=""
    transaction_existed["$path"]=no
    printf '%s\tno\t\n' "$path" >> "$transaction_dir/paths"
}

transaction_prepare_path() {
    local path="$1" backup_name
    [ "$transaction_active" = yes ] || return 0
    [ -z "${transaction_backup_names[$path]+set}" ] || return 0
    if [ -e "$path" ] || [ -L "$path" ]; then
        printf -v backup_name '%s/files/%06d' "$transaction_dir" "${#transaction_paths[@]}"
        if ! cp -a -- "$path" "$backup_name"; then
            printf '  %b\n' "${RED}Error: could not back up $path.${NC}" >&2
            return 1
        fi
        transaction_paths+=("$path")
        transaction_backup_names["$path"]="$backup_name"
        transaction_existed["$path"]=yes
        printf '%s\tyes\t%s\n' "$path" "$backup_name" >> "$transaction_dir/paths"
    else
        transaction_track_new "$path"
    fi
}

transaction_mkdir() {
    local path="$1" current parent index
    local -a missing=()
    [ "$transaction_active" = yes ] || { mkdir -p -- "$path"; return $?; }
    current="$path"
    while [ ! -d "$current" ]; do
        if [ -e "$current" ] || [ -L "$current" ]; then
            break
        fi
        missing+=("$current")
        parent=$(dirname -- "$current")
        [ "$parent" != "$current" ] || break
        current="$parent"
    done
    for ((index=${#missing[@]} - 1; index >= 0; index--)); do
        transaction_new_directories+=("${missing[$index]}")
    done
    mkdir -p -- "$path"
}

transaction_restore_path() {
    local path="$1" existed backup_name
    existed="${transaction_existed[$path]:-no}"
    backup_name="${transaction_backup_names[$path]:-}"
    if [ "$existed" = yes ]; then
        rm -rf -- "$path" || return 1
        cp -a -- "$backup_name" "$path" || return 1
    else
        rm -rf -- "$path" 2>/dev/null || {
            [ ! -e "$path" ] && [ ! -L "$path" ] || return 1
        }
    fi
}

transaction_rollback() {
    local restore_failed=no path index directory
    if [ -n "${transaction_backup_names[$MANIFEST]+set}" ]; then
        transaction_restore_path "$MANIFEST" || restore_failed=yes
    fi
    for path in "${transaction_paths[@]}"; do
        [ "$path" = "$MANIFEST" ] && continue
        transaction_restore_path "$path" || restore_failed=yes
    done
    for ((index=${#transaction_new_directories[@]} - 1; index >= 0; index--)); do
        directory="${transaction_new_directories[$index]}"
        if ! rmdir -- "$directory" 2>/dev/null && { [ -e "$directory" ] || [ -L "$directory" ]; }; then
            restore_failed=yes
        fi
    done
    if [ "$restore_failed" = yes ]; then
        transaction_keep=yes
        printf '  %b\n' "${RED}Error: install rollback failed. The previous install backup was kept at $transaction_dir.${NC}" >&2
        return 1
    fi
}

cleanup() {
    if [ "$transaction_active" = yes ] && [ "$transaction_mutated" = yes ] && [ "$transaction_committed" = no ]; then
        transaction_rollback || true
    fi
    [ -z "$manifest_stage" ] || rm -f -- "$manifest_stage"
    [ -z "$desktop_tmp" ] || rm -f -- "$desktop_tmp"
    [ -z "$bootstrap_dir" ] || rm -rf -- "$bootstrap_dir"
    if [ "$transaction_keep" != yes ] && [ -n "$transaction_dir" ]; then
        if ! rm -rf -- "$transaction_dir"; then
            printf '  %b\n' "${YELLOW}Warning: could not remove the install backup at $transaction_dir.${NC}" >&2
        fi
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

die() {
    printf '%b\n' "$*" >&2
    exit 1
}

# Usage: ask_yes_no <prompt>
# --yes accepts without reading; a non-TTY stdin uses the safe answer no and
# never consumes the remaining script stream. A TTY keeps Enter meaning yes.
ask_yes_no() {
    local prompt="$1" answer

    if [ "$assume_yes" = true ]; then
        printf 'yes'
        return
    fi
    if [ ! -t 0 ]; then
        printf 'no'
        return
    fi

    read -r -p "$prompt" answer || answer=""
    case "$answer" in
        [Nn]|[Nn][Oo]) printf 'no' ;;
        *) printf 'yes' ;;
    esac
}

usage() {
    printf '%s\n' \
        'Usage: bash setup.sh [--checkout] [--yes] [--branch <name>]' \
        '  --checkout       install from this checkout instead of cloning the repository' \
        '  --yes            answer yes to the dependency, desktop-entry, and instruction prompts' \
        '  --branch <name>  branch cloned in bootstrap mode (default: stable); not valid with --checkout' >&2
    exit 2
}

install_branch=stable
branch_given=false
checkout_mode=false
assume_yes=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --checkout) checkout_mode=true ;;
        --yes|--non-interactive) assume_yes=true ;;
        --branch)
            [ "$#" -ge 2 ] || die "  ${RED}Error: --branch requires a branch name.${NC}"
            case "$2" in
                ''|-*) die "  ${RED}Error: --branch requires a branch name, not an option.${NC}" ;;
            esac
            install_branch="$2"
            branch_given=true
            shift
            ;;
        *) usage ;;
    esac
    shift
done

if [ "$branch_given" = true ] && [ "$checkout_mode" = true ]; then
    die "  ${RED}Error: --branch only applies to bootstrap mode and cannot be combined with --checkout.${NC}"
fi

# A downloaded script cannot prove that files beside it came from this project.
# Only an explicit --checkout selects the script's own tree. Every other entry
# point, including standard input, installs from a fresh private clone.
if [ "$checkout_mode" = false ]; then
    echo -e "${PURPLE}╔══════════════════════════════════════════╗${NC}"
    echo -e "${PURPLE}║      ${CYAN}HyprLTM-Net Installer${PURPLE}               ║${NC}"
    echo -e "${PURPLE}╚══════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${YELLOW}Running in bootstrap mode...${NC}"

    if ! command -v git &> /dev/null; then
        die "  ${RED}Error: 'git' is required to clone the repository.${NC}\nPlease install git and try again."
    fi

    bootstrap_dir=$(mktemp -d "${TMPDIR:-/tmp}/hyprltm-net-bootstrap.XXXXXXXXXX") \
        || die "  ${RED}Error: could not create a private temporary directory.${NC}"
    echo -e "${CYAN}Cloning repository to a private temporary directory...${NC}"
    if ! git clone --branch "$install_branch" https://github.com/hyprltm/hyprltm-net.git "$bootstrap_dir/hyprltm-net"; then
        die "${RED}Failed to clone repository.${NC}"
    fi

    bootstrap_args=(--checkout)
    [ "$assume_yes" = false ] || bootstrap_args+=(--yes)
    if ! bash "$bootstrap_dir/hyprltm-net/setup.sh" "${bootstrap_args[@]}"; then
        die "${RED}Installer bootstrap failed.${NC}"
    fi
    exit 0
fi

if [ -z "${BASH_SOURCE[0]:-}" ]; then
    die "  ${RED}Error: --checkout requires setup.sh from a local file.${NC}"
fi
setup_path=$(readlink -f -- "${BASH_SOURCE[0]}") \
    || die "  ${RED}Error: could not resolve the setup script path.${NC}"
checkout_dir=$(dirname -- "$setup_path") \
    || die "  ${RED}Error: could not resolve the checkout directory.${NC}"
cd -- "$checkout_dir" \
    || die "  ${RED}Error: could not enter the checkout directory.${NC}"

echo -e "${PURPLE}╔══════════════════════════════════════════╗${NC}"
echo -e "${PURPLE}║      ${CYAN}HyprLTM-Net Installer${PURPLE}               ║${NC}"
echo -e "${PURPLE}╚══════════════════════════════════════════╝${NC}"
echo ""

# Reuse the runtime probe so the installer and the startup hints agree on
# ID_LIKE families.
[ -r modules/lib.sh ] || die "  ${RED}Error: required source is unavailable: modules/lib.sh${NC}"
# shellcheck source=modules/lib.sh
. modules/lib.sh

DISTRO="unknown"
if [ -f /etc/os-release ]; then
    . /etc/os-release
    DISTRO=$(distro_family "${ID:-}" "${ID_LIKE:-}")
fi
echo -e "${CYAN}Detected Distribution:${NC} $DISTRO"

PKGS_ARCH_REQ=(rofi networkmanager qrencode dnsmasq ttf-jetbrains-mono-nerd)
PKGS_FEDORA_REQ=(rofi NetworkManager qrencode dnsmasq)
PKGS_SUSE_REQ=(rofi NetworkManager qrencode dnsmasq)
PKGS_DEBIAN_REQ=(rofi network-manager qrencode dnsmasq)

PKGS_ARCH_OPT=(libnotify)
PKGS_FEDORA_OPT=(libnotify)
PKGS_SUSE_OPT=(libnotify)
PKGS_DEBIAN_OPT=(libnotify-bin)

DEPENDENCIES=("rofi" "nmcli" "qrencode" "dnsmasq")
MISSING_DEPS=()

echo ""
if [ "$assume_yes" = false ] && [ ! -t 0 ]; then
    echo -e "${YELLOW}No terminal input detected: prompts use the safe answer no. Run the script interactively or pass --yes to accept them.${NC}"
fi
echo -e "${YELLOW}Checking required dependencies...${NC}"
for dep in "${DEPENDENCIES[@]}"; do
    if ! command -v "$dep" &> /dev/null; then
        echo -e "  ${RED}✗ '$dep' is not installed.${NC}"
        MISSING_DEPS+=("$dep")
    else
        echo -e "  ${GREEN}✓ '$dep' found.${NC}"
    fi
done

if [ ${#MISSING_DEPS[@]} -gt 0 ]; then
    echo ""
    if [ "$DISTRO" = "nixos" ]; then
        echo -e "${YELLOW}NixOS Detected.${NC} Please add the following to your configuration.nix:"
        echo -e "  ${GREEN}environment.systemPackages = with pkgs; [ rofi networkmanager qrencode dnsmasq libnotify (nerdfonts.override { fonts = [ \"JetBrainsMono\" ]; }) ];${NC}"
    elif [ "$DISTRO" != "unknown" ]; then
        choice_install=$(ask_yes_no "Install missing dependencies using your package manager? [Y/n] ")
        if [ "$choice_install" != "no" ]; then
            case "$DISTRO" in
                arch)
                    echo -e "${CYAN}Running: sudo pacman -S --needed --noconfirm ${PKGS_ARCH_REQ[*]} ${PKGS_ARCH_OPT[*]}${NC}"
                    if ! sudo pacman -S --needed --noconfirm "${PKGS_ARCH_REQ[@]}" "${PKGS_ARCH_OPT[@]}"; then
                        die "  ${RED}Dependency installation failed. Install the packages manually, then run setup again.${NC}"
                    fi
                    ;;
                fedora)
                    echo -e "${CYAN}Running: sudo dnf install -y ${PKGS_FEDORA_REQ[*]} ${PKGS_FEDORA_OPT[*]}${NC}"
                    if ! sudo dnf install -y "${PKGS_FEDORA_REQ[@]}" "${PKGS_FEDORA_OPT[@]}"; then
                        die "  ${RED}Dependency installation failed. Install the packages manually, then run setup again.${NC}"
                    fi
                    echo -e "${YELLOW}Note: For Nerd Fonts on Fedora, you may need to enable a COPR repo or install manually.${NC}"
                    ;;
                    suse)
                        echo -e "${CYAN}Running: sudo zypper --non-interactive install ${PKGS_SUSE_REQ[*]} ${PKGS_SUSE_OPT[*]}${NC}"
                        if ! sudo zypper --non-interactive install "${PKGS_SUSE_REQ[@]}" "${PKGS_SUSE_OPT[@]}"; then
                            die "  ${RED}Dependency installation failed. Install the packages manually, then run setup again.${NC}"
                        fi
                        echo -e "${YELLOW}Note: For Nerd Fonts on openSUSE, you may need to add a community repo or install manually.${NC}"
                        ;;
                    debian)
                        echo -e "${CYAN}Running: sudo apt install -y ${PKGS_DEBIAN_REQ[*]} ${PKGS_DEBIAN_OPT[*]}${NC}"
                        if ! sudo apt install -y "${PKGS_DEBIAN_REQ[@]}" "${PKGS_DEBIAN_OPT[@]}"; then
                            die "  ${RED}Dependency installation failed. Install the packages manually, then run setup again.${NC}"
                        fi
                        echo -e "${YELLOW}Note: For Nerd Fonts on Debian/Ubuntu, install manually from https://www.nerdfonts.com${NC}"
                        ;;
            esac
        fi
    else
        echo -e "${YELLOW}Could not detect your distribution.${NC}"
        echo "Please install the following packages manually: rofi, networkmanager, qrencode, dnsmasq, and a Nerd Font."
    fi
fi

MISSING_DEPS=()
for dep in "${DEPENDENCIES[@]}"; do
    command -v "$dep" &> /dev/null || MISSING_DEPS+=("$dep")
done
if [ ${#MISSING_DEPS[@]} -gt 0 ]; then
    die "  ${RED}Error: required commands are still missing: ${MISSING_DEPS[*]}.${NC}\nInstall them manually, then run setup again."
fi

rofi_version=$(rofi -version 2>/dev/null | head -n 1)
rofi_version="${rofi_version#Version: }"
rofi_major="${rofi_version%%.*}"
rofi_major="${rofi_major##* }"
case "$rofi_major" in
    0|1) die "  ${RED}Error: rofi 2.0 or later is required; found $rofi_version.${NC}" ;;
esac

DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/hyprltm-net"
BIN_DIR="$HOME/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hyprltm"
MANIFEST="$DATA_DIR/.installed-files"

omarchy_config="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy"
omarchy_templates="$omarchy_config/themed"
omarchy_state="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme"
omarchy_link="$DATA_DIR/themes/hyprltm-net-omarchy.rasi"
wallust_config="${XDG_CONFIG_HOME:-$HOME/.config}/wallust"

module_sources=(modules/*.sh)
translation_sources=(modules/i18n/*.lang)
theme_sources=(themes/*.rasi)
template_sources=(themes/*.rasi.template)
[ ${#module_sources[@]} -gt 0 ] || die "  ${RED}Error: no runtime modules were found in this checkout.${NC}"
[ ${#translation_sources[@]} -gt 0 ] || die "  ${RED}Error: no translation files were found in this checkout.${NC}"
[ ${#theme_sources[@]} -gt 0 ] || die "  ${RED}Error: no bundled themes were found in this checkout.${NC}"
[ ${#template_sources[@]} -gt 0 ] || die "  ${RED}Error: no theme templates were found in this checkout.${NC}"

required_sources=(hyprltm-net.sh hyprltm-net.conf.example hyprltm-net.svg
    "${module_sources[@]}" "${translation_sources[@]}" "${theme_sources[@]}" "${template_sources[@]}")
if [ -d "$omarchy_config" ]; then
    required_sources+=(themes/producers/omarchy.tpl)
fi
if [ -d "$wallust_config" ]; then
    required_sources+=(themes/producers/wallust.tpl)
fi
for source_file in "${required_sources[@]}"; do
    if [ ! -f "$source_file" ] || [ ! -r "$source_file" ]; then
        die "  ${RED}Error: required source is unavailable: $source_file${NC}"
    fi
done

# Serialize installs and uninstalls for this user. The lock lives in the state
# directory so purging the data directory cannot delete the file another process
# still holds.
if ! command -v flock >/dev/null 2>&1; then
    die "  ${RED}Error: flock is required to serialize installs. It ships with util-linux.${NC}"
fi
lock_dir="${XDG_STATE_HOME:-$HOME/.local/state}/hyprltm-net"
mkdir -p -- "$lock_dir" || die "  ${RED}Error: could not create $lock_dir.${NC}"
exec {install_lock_fd}>"$lock_dir/install.lock" || die "  ${RED}Error: could not open the install lock.${NC}"
flock -w 30 "$install_lock_fd" \
    || die "  ${RED}Error: another install or uninstall is still running.${NC}"

# Read ownership records before replacing the manifest. A legacy translation is
# removable only when this exact path has a recorded content checksum.
declare -A previous_file_checksums=()
declare -A previous_config_checksums=()
previous_themes=()
previous_manifest_paths=()
if [ -e "$MANIFEST" ] || [ -L "$MANIFEST" ]; then
    [ -f "$MANIFEST" ] && [ -r "$MANIFEST" ] \
        || die "  ${RED}Error: the previous install manifest is not a readable file.${NC}"
    while IFS=$'\t' read -r recorded_kind recorded_sum recorded_path || [ -n "$recorded_path" ]; do
        [ -n "$recorded_path" ] || continue
        previous_manifest_paths+=("$recorded_path")
        if [[ "$recorded_sum" =~ ^[0-9a-f]{64}$ ]] && [ "$recorded_kind" != "symlink" ]; then
            previous_file_checksums["$recorded_path"]="$recorded_sum"
        fi
        if [ "$recorded_kind" = "theme" ]; then
            previous_themes+=("$recorded_sum"$'\t'"$recorded_path")
        fi
        if [ "$recorded_kind" = "config" ] && [ -n "$recorded_sum" ]; then
            previous_config_checksums["$recorded_path"]="$recorded_sum"
        fi
    done < "$MANIFEST" || die "  ${RED}Error: could not read the previous install manifest.${NC}"
fi

# Capture every owned path before the first mutation so a failed install can restore it.
transaction_dir=$(mktemp -d "${TMPDIR:-/tmp}/hyprltm-net-install-backup.XXXXXXXXXX") \
    || die "  ${RED}Error: could not create a private install backup directory.${NC}"
transaction_active=yes
mkdir -- "$transaction_dir/files" || die "  ${RED}Error: could not initialize the install backup.${NC}"
: > "$transaction_dir/paths"
for recorded_path in "${previous_manifest_paths[@]}"; do
    transaction_prepare_path "$recorded_path" \
        || die "  ${RED}Error: could not back up the previous install path $recorded_path.${NC}"
done
transaction_prepare_path "$MANIFEST" || die "  ${RED}Error: could not back up the previous install manifest.${NC}"
transaction_mutated=yes

transaction_mkdir "$BIN_DIR" || die "  ${RED}Error: could not create $BIN_DIR.${NC}"
transaction_mkdir "$DATA_DIR/modules/i18n" || die "  ${RED}Error: could not create the runtime directories.${NC}"
transaction_mkdir "$DATA_DIR/themes" || die "  ${RED}Error: could not create the theme directory.${NC}"
transaction_mkdir "$CONFIG_DIR" || die "  ${RED}Error: could not create the configuration directory.${NC}"
manifest_stage=$(mktemp "$DATA_DIR/.installed-files.tmp.XXXXXXXXXX") \
    || die "  ${RED}Error: could not create the staged install manifest.${NC}"
transaction_track_new "$manifest_stage" || die "  ${RED}Error: could not record the staged manifest.${NC}"

checksum_file() {
    local path="$1" output

    if ! output=$(sha256sum < "$path"); then
        printf '  %b\n' "${RED}Error: could not hash $path.${NC}" >&2
        return 1
    fi
    output="${output%% *}"
    if [[ ! "$output" =~ ^[0-9a-f]{64}$ ]]; then
        printf '  %b\n' "${RED}Error: invalid checksum for $path.${NC}" >&2
        return 1
    fi
    printf '%s\n' "$output"
}

record_manifest() {
    local kind="$1" checksum="$2" path="$3"

    printf '%s\t%s\t%s\n' "$kind" "$checksum" "$path" >> "$manifest_stage" \
        || die "  ${RED}Error: could not write the staged manifest for $path.${NC}"
}

install_runtime() {
    local source="$1" destination="$2" kind="${3:-file}" mode="${4:-644}"
    local destination_sum

    transaction_mkdir "$(dirname -- "$destination")" \
        || die "  ${RED}Error: could not create $(dirname -- "$destination").${NC}"
    transaction_prepare_path "$destination" \
        || die "  ${RED}Error: could not back up $destination.${NC}"
    # install creates the destination from scratch and applies -m to the new file, so
    # a reinstall re-states the mode; cp writes into the existing file and keeps its bit.
    install -m "$mode" -T -- "$source" "$destination" \
        || die "  ${RED}Error: could not install $destination.${NC}"
    destination_sum=$(checksum_file "$destination") \
        || die "  ${RED}Error: could not record the checksum for $destination.${NC}"
    record_manifest "$kind" "$destination_sum" "$destination"
}

install_symlink() {
    local target="$1" link="$2" actual_target parent
    parent=$(dirname -- "$link")
    transaction_mkdir "$parent" || die "  ${RED}Error: could not create $parent.${NC}"
    if [ -d "$link" ] && [ ! -L "$link" ]; then
        die "  ${RED}Error: refusing to replace the directory at $link with a symlink.${NC}"
    fi
    transaction_prepare_path "$link" || die "  ${RED}Error: could not back up $link.${NC}"
    ln -sfn -- "$target" "$link" \
        || die "  ${RED}Error: could not create the symlink at $link.${NC}"
    actual_target=$(readlink -- "$link") \
        || die "  ${RED}Error: could not verify the symlink at $link.${NC}"
    [ "$actual_target" = "$target" ] \
        || die "  ${RED}Error: the symlink at $link has the wrong target.${NC}"
    record_manifest symlink "$target" "$link"
}

record_file() {
    local kind="$1" source="$2" destination="$3" destination_sum

    transaction_mkdir "$(dirname -- "$destination")" \
        || die "  ${RED}Error: could not create $(dirname -- "$destination").${NC}"
    transaction_prepare_path "$destination" || die "  ${RED}Error: could not back up $destination.${NC}"
    cp -T --remove-destination -- "$source" "$destination" \
        || die "  ${RED}Error: could not copy $source to $destination.${NC}"
    destination_sum=$(checksum_file "$destination") \
        || die "  ${RED}Error: could not record the checksum for $destination.${NC}"
    record_manifest "$kind" "$destination_sum" "$destination"
}

remove_legacy_translations() {
    local stale_translation locale_name recorded_sum current_sum

    for stale_translation in "$DATA_DIR"/modules/i18n/*.sh; do
        [ -e "$stale_translation" ] || [ -L "$stale_translation" ] || continue
        locale_name="$(basename -- "$stale_translation")"
        case "$locale_name" in
            [a-z][a-z].sh|[a-z][a-z][a-z].sh) ;;
            *) continue ;;
        esac
        if [ -L "$stale_translation" ] || [ ! -f "$stale_translation" ]; then
            echo -e "  ${YELLOW}Kept $stale_translation (not a regular file).${NC}"
            continue
        fi
        recorded_sum="${previous_file_checksums["$stale_translation"]:-}"
        if [ -z "$recorded_sum" ]; then
            echo -e "  ${YELLOW}Kept $stale_translation (not recorded by the previous install).${NC}"
            continue
        fi
        current_sum=$(checksum_file "$stale_translation") \
            || die "  ${RED}Error: could not verify the legacy translation at $stale_translation.${NC}"
        if [ "$current_sum" != "$recorded_sum" ]; then
            echo -e "  ${YELLOW}Kept $stale_translation (modified since the previous install).${NC}"
            continue
        fi
        rm -f -- "$stale_translation" \
            || die "  ${RED}Error: could not remove the legacy translation at $stale_translation.${NC}"
        echo -e "  Removed the legacy translation at $stale_translation"
    done
}

echo ""
echo "Installing runtime to $DATA_DIR..."
for module in "${module_sources[@]}"; do
    [ "$(basename -- "$module")" = "i18n.sh" ] && continue
    install_runtime "$module" "$DATA_DIR/modules/$(basename -- "$module")"
done
for translation in "${translation_sources[@]}"; do
    install_runtime "$translation" "$DATA_DIR/modules/i18n/$(basename -- "$translation")"
done
install_runtime modules/i18n.sh "$DATA_DIR/modules/i18n.sh"
install_runtime hyprltm-net.sh "$DATA_DIR/hyprltm-net" file 755
install_runtime uninstall.sh "$DATA_DIR/uninstall.sh" file 755
install_symlink "$DATA_DIR/hyprltm-net" "$BIN_DIR/hyprltm-net"
remove_legacy_translations

if [ -e "$BIN_DIR/modules" ]; then
    echo -e "  ${YELLOW}$BIN_DIR/modules is left over from an older install and is no longer used.${NC}"
    echo -e "  ${YELLOW}Remove it manually once you have confirmed it holds no other scripts.${NC}"
fi

echo "Installing themes to $DATA_DIR/themes..."
for theme in "${theme_sources[@]}"; do
    install_runtime "$theme" "$DATA_DIR/themes/$(basename -- "$theme")" theme
done
# The matugen input renders the generated palette. It is installed so a reinstall
# refreshes the token mapping together with the layout.
for template in "${template_sources[@]}"; do
    install_runtime "$template" "$DATA_DIR/themes/$(basename -- "$template")" theme
done

# Remove only checksum-matching themes this installer no longer ships; user-edited palettes survive reinstalls.
shipped_themes=" "
for theme in "${theme_sources[@]}" "${template_sources[@]}"; do
    shipped_themes+="$(basename -- "$theme") "
done
for recorded_theme in "${previous_themes[@]}"; do
    recorded_sum="${recorded_theme%%$'\t'*}"
    recorded_path="${recorded_theme#*$'\t'}"
    case "$recorded_path" in
        "$DATA_DIR/themes/"*) ;;
        *) continue ;;
    esac
    case "$shipped_themes" in
        *" ${recorded_path##*/} "*) continue ;;
    esac
    if [ -L "$recorded_path" ] || [ ! -f "$recorded_path" ]; then
        continue
    fi
    current_sum=$(checksum_file "$recorded_path") \
        || die "  ${RED}Error: could not verify the retired theme at $recorded_path.${NC}"
    if [ "$current_sum" = "$recorded_sum" ]; then
        rm -f -- "$recorded_path" \
            || die "  ${RED}Error: could not remove the retired theme at $recorded_path.${NC}"
        echo -e "  Removed the retired theme at $recorded_path"
    else
        echo -e "  ${YELLOW}Kept $recorded_path (modified).${NC}"
    fi
done

# Omarchy renders user templates into a path it owns, so the palette cannot sit
# in our directory. A symlink in the app-owned themes directory keeps the layout
# import working and follows every theme switch. The producer template is retained.
if [ -d "$omarchy_config" ]; then
    install_runtime themes/producers/omarchy.tpl \
        "$omarchy_templates/hyprltm-net-omarchy.rasi.tpl" theme
    if [ -e "$omarchy_link" ] && [ ! -L "$omarchy_link" ]; then
        echo -e "  ${YELLOW}Kept $omarchy_link (not a symlink).${NC}"
    else
        install_symlink "$omarchy_state/hyprltm-net-omarchy.rasi" "$omarchy_link"
    fi
    echo -e "  ${GREEN}Omarchy template installed.${NC} Your next theme switch renders it."
fi

# wallust has no drop-in directory and -C replaces the whole configuration, so
# only the template is installed; the one-line entry stays a documented edit.
# The template is a retained theme asset, not a bundled runtime file.
if [ -d "$wallust_config" ]; then
    install_runtime themes/producers/wallust.tpl \
        "$wallust_config/templates/hyprltm-net.rasi" theme
    echo -e "  ${GREEN}wallust template installed.${NC}"
    echo -e "  Add this line under [templates] in $wallust_config/wallust.toml:"
    echo -e "    hyprltm-net = { template = 'hyprltm-net.rasi', target = '$DATA_DIR/themes/hyprltm-net-wallust.rasi' }"
fi

echo "Installing default configuration..."
if [ ! -f "$CONFIG_DIR/hyprltm-net.conf" ]; then
    install_runtime hyprltm-net.conf.example "$CONFIG_DIR/hyprltm-net.conf" config
else
    # The file stays as it is, but its ownership record has to survive the
    # manifest rewrite; otherwise --purge forgets a configuration it created.
    # Keep the previous checksum rather than rehashing, so a user edit that
    # predates this reinstall is still kept by a later purge.
    installed_config_path="$CONFIG_DIR/hyprltm-net.conf"
    installed_config_sum="${previous_config_checksums[$installed_config_path]:-}"
    if [ -n "$installed_config_sum" ]; then
        record_manifest config "$installed_config_sum" "$installed_config_path"
    fi
    echo -e "  ${YELLOW}Config already exists, skipping.${NC}"
fi

echo ""
echo -e "${YELLOW}[Desktop Entry]${NC} Adds HyprLTM-Net to your application launcher."
ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"
APP_DIR="$HOME/.local/share/applications"
desktop_icon="$ICON_DIR/hyprltm-net.svg"
desktop_entry="$APP_DIR/hyprltm-net.desktop"
choice_desktop=$(ask_yes_no "Create a Desktop Entry? [Y/n] ")
if [ "$choice_desktop" != "no" ]; then
    install_runtime hyprltm-net.svg "$desktop_icon" file 644
    desktop_tmp=$(mktemp "${TMPDIR:-/tmp}/hyprltm-net-desktop.XXXXXXXXXX") \
        || die "  ${RED}Error: could not create the desktop entry staging file.${NC}"
    if ! cat > "$desktop_tmp" <<EOF
[Desktop Entry]
Name=HyprLTM-Net
Comment=Hyprland Network Manager
Exec=$BIN_DIR/hyprltm-net
Icon=hyprltm-net
Terminal=false
Type=Application
Categories=Network;System;
Keywords=network;manager;wi-fi;wireless;
EOF
    then
        die "  ${RED}Error: could not write the desktop entry staging file.${NC}"
    fi
    record_file file "$desktop_tmp" "$desktop_entry"
    rm -f -- "$desktop_tmp" \
        || die "  ${RED}Error: could not remove the desktop entry staging file.${NC}"
    desktop_tmp=""
    echo -e "${GREEN}Desktop Entry created.${NC}"
else
    for retained_path in "$desktop_icon" "$desktop_entry"; do
        retained_sum="${previous_file_checksums[$retained_path]:-}"
        [ -z "$retained_sum" ] || record_manifest file "$retained_sum" "$retained_path"
    done
fi

echo ""
echo -e "${YELLOW}[Keybinding]${NC} To open the menu with SUPER+N, add this to your Hyprland config."
choice_keybind=$(ask_yes_no "Show instructions? [Y/n] ")
if [ "$choice_keybind" != "no" ]; then
    echo -e "${YELLOW}>> Add to Hyprland 0.57+ config (${CYAN}~/.config/hypr/hyprland.lua${YELLOW}):${NC}"
    echo -e "   ${GREEN}hl.bind(\"SUPER + N\", hl.dsp.exec_cmd(\"hyprltm-net\"))${NC}"
fi

echo ""
echo -e "${YELLOW}[Waybar]${NC} To make the network module open this menu on click, add this to the Waybar config."
choice_waybar=$(ask_yes_no "Show instructions? [Y/n] ")
if [ "$choice_waybar" != "no" ]; then
    echo -e "${YELLOW}>> Add this to the 'network' module in ${CYAN}~/.config/waybar/config.jsonc${NC}:${NC}"
    echo -e "   ${GREEN}\"on-click\": \"hyprltm-net\"${NC}"
fi

# The staged manifest is complete and lives beside the destination, so rename is
# atomic. Until this succeeds, the previous manifest remains byte for byte intact.
mv -fT -- "$manifest_stage" "$MANIFEST" \
    || die "  ${RED}Error: could not publish the install manifest at $MANIFEST.${NC}"
manifest_stage=""
transaction_committed=yes

echo ""
echo -e "${PURPLE}╔══════════════════════════════════════════╗${NC}"
echo -e "${PURPLE}║      ${GREEN}Installation Complete!${PURPLE}              ║${NC}"
echo -e "${PURPLE}╚══════════════════════════════════════════╝${NC}"
echo ""
echo -e "${YELLOW}Run from Terminal:${NC} hyprltm-net"
echo -e "${YELLOW}Uninstall:${NC} $DATA_DIR/uninstall.sh"
if [ "$choice_desktop" != "no" ]; then
    echo -e "${YELLOW}Run from Launcher:${NC} Search for 'HyprLTM-Net'"
fi
