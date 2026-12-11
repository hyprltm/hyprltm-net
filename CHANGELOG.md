# Changelog

All notable changes to this project will be documented in this file.

## [v0.6.0] - 2026-12-09

### Added
- Adds four themes and reworks LTMNight: LTMPaper, LTMAmber, LTMIce, and LTMJade join the existing LTMNight, each selectable through `ROFI_THEME_NAME`
- Adds wallpaper-generated themes: `ROFI_THEME_NAME=auto` follows matugen, Wallust, or Omarchy output and falls back to the bundled set
- Adds generated transparency: values 1% through 99% apply one `rgba()` window background to every generated theme and Rofi surface; 100 disables the override
- Adds CLI commands: `--help`, `--version`, and `status [--json]` work without Rofi or a display; JSON uses a versioned `schema` key
- Adds Wi-Fi keyboard actions: Ctrl+Q shares a QR code, Ctrl+R renames, Ctrl+S edits a password, Ctrl+X forgets a connection, and Ctrl+O shows details; F5 rescans
- Adds QR sharing for saved profiles: open and OWE networks use a `nopass` payload with no password in the QR data
- Adds VPN details: a read-only view of type, state, autoconnect, routes, and DNS
- Adds a VPN status line: the VPN menu reports the active VPN or the disconnected state, matching the Wi-Fi and Wired menus
- Adds a VPN profile browser for OpenVPN and WireGuard: toggle, autoconnect, rename, and forget work for either type
- Adds compositor corner radius and a text-only fallback: menus read Hyprland `decoration:rounding`, and when the font lacks the icon glyphs every icon is dropped
- Adds WPA3 hotspot support with SAE passphrase rules: any nonempty single-line passphrase is accepted, while WPA2 keeps the 8-to-63-character printable ASCII rule and the 64-hex-digit rule
- Adds a two-column hotspot success dialog with a QR code and Show Password: the connection details sit beside the QR, and Show Password reveals the stored key
- Adds explicit installer source mode: `bash setup.sh --checkout` installs the current local tree; bootstrap installs use the `stable` branch by default, and `--branch beta` selects the beta clone
- Adds a test suite for parser, secret, menu, installer-rollback, and release-metadata regressions: automated checks cover each class, and the required manual tests still run

### Changed
- Reworks the theme system: per-surface colors, environment-first controls, `ROFI_THEME_NAME=auto` by default, one font family in the shared default theme that every bundled theme loads, and a bold-underline match cue
- Reworks the menu layout: a fixed Available Networks submenu, Cancel-first warnings, one context icon per selection menu, and a documented keyboard path
- Unifies the menu status line: Wi-Fi, Wired, VPN, and Hotspot use a text-only `Status:` line, and a running hotspot reads `Status: Broadcasting '<ssid>'`
- Shortens a long VPN name or SSID at a word boundary: the whole status line is budgeted to the message width, so it stays on one row, and the full name remains in the profile details
- **Breaking:** Moves the bundled theme set under `~/.local/share/hyprltm-net/themes` and stops installing into `~/.config/rofi/themes`: `~/.config/hyprltm/themes` remains the customization path
- Changes uninstall behavior: a normal uninstall keeps themes, generated inputs, configuration, and the uninstaller; `--purge` removes those files, and a reinstall keeps your configuration
- Keeps a file you edited after install when `--purge` runs: a failed deletion is reported
- Reworks dependency installation: the installer follows `ID_LIKE` derivatives and installs `rofi` on Arch, Debian, Fedora, and SUSE
- **Breaking:** Requires Rofi 2.0 or later: the installer refuses older versions because Wayland support begins with 2.0
- Asks before destructive actions: active VPN disconnect, managed VPN disconnect, and full Airplane Mode use Cancel-first confirmations
- Fails command-line status as a whole: a rejected query prints one English stderr error, emits no partial snapshot, and exits 1

### Removed
- Removes the repository-root theme files: `ltmnight.rasi` and `hyprltm-net.rasi` now live under `themes/`
- Removes unused active-row and urgent-row styling, and three unused palette tokens: `surface`, `on-surface`, and `shadow`

### Fixed
- Hardens the installer: a failed install or upgrade restores the previous installation; a per-user `flock` serializes concurrent runs; the completion banner waits for every step
- Keeps the old hotspot profile until the replacement is active: a failed replacement removes only the new profile, and an inactive activation is reported as a failure
- Bounds the Airplane Mode Wi-Fi query: a hung radio query cannot mislead the action
- Checks the VPN state before a profile change: a failed or stale snapshot cannot mislead the action
- Shows the full captive portal message and identifies the IP addresses being removed: destructive confirmations carry the warning icon
- Reads the active WEP transmit key slot instead of always slot 0: QR sharing and password editing use the key slot set by `wep-tx-keyidx`, including slots 1 to 3
- Keeps a no-selection custom key from rescanning the network list: only F5, Refresh, and state-changing actions rescan
- Enforces the documented WPA2 printable-ASCII passphrase rule and reports SSID length in octets: a non-ASCII passphrase no longer passes only because its UTF-8 byte count fits
- Translates the complete startup theme warnings: each locale presents the theme name in a fully translated sentence
- Sets the launcher and uninstaller to `755` and modules, translations, themes, and configuration to `644` under any caller umask: the installed command is executable, and a reinstall repairs a mode changed by hand

### Security
- Moves Wi-Fi, WEP, 802.1X, and WireGuard secrets off the command line: activation uses a `0600` passwd-file deleted when `nmcli` returns, the password goes to `qrencode` on standard input, and QR images are `0600` inside a `0700` per-run directory
- Parses configuration and translations as data instead of sourcing them: allowlist parsers reject executable content, the 18 non-English locales ship as `.lang` data alongside the English translation files, and a missing value falls back to English
- Passes SSIDs, profile names, and backend output as menu rows or escaped message text instead of Rofi markup: these values are displayed as literal text with markup disabled

## [v0.5.0] - 2026-06-19

### Added
- **Modular scripting** — split into smaller modules (`modules/wifi.sh`, `modules/vpn.sh`, etc.)
- **Bluetooth Tethering**: Added full auto-pair and connect flow from the Wi-Fi menu
- **Full i18n support** — all user-facing strings translatable via `modules/i18n.sh`

## [v0.4.2] - 2026-06-14

### Changed
- Updated keybinding instructions in README, setup.sh, and uninstall.sh for Hyprland 0.55+ Lua config syntax

## [v0.4.1] - 2026-06-02

### Added
- Ping latency to speedtest results

### Fixed
- Airplane Mode no longer hangs — removed `rfkill block all` and added 5-second timeout on all radio commands
- Airplane Mode now shows a loading dialog while disabling radios instead of sitting there silently
- Theme detection now uses `-r` instead of `-f` (catches permission issues, not just missing files)
- `ROFI_NETWORK_MANAGER_THEME` pointing to a broken path now logs a warning and falls back gracefully instead of crashing

### Changed
- Removed `rfkill` dependency entirely — airplane mode uses `nmcli` for Wi-Fi/WWAN and `bluetoothctl` for Bluetooth
- `ltmnight.rasi` warnings no longer override your custom theme path — self-contained themes work as-is
- Rasi files can now be installed to `~/.config/hyprltm/themes/` when `~/.config/rofi` is a file instead of a directory (some dotfiles installer add rofi file at that path, blocking mkdir)

## [v0.4.0] - 2026-04-16

### Added
- **New Airplane Mode Submenu**: Replaced the direct toggle with a submenu offering `rfkill block all` + `bluetoothctl power off` (Full blocking) or `nmcli radio wifi off` (Wi-Fi only).
- **Custom Icon Config**: Added support for overriding UI icons via `~/.config/hyprltm/hyprltm-net.conf` (template provided as `hyprltm-net.conf.example` in repo).
- **Custom Theme via Environment Variables** ([#9](https://github.com/hyprltm/hyprltm-net/issues/9)): Theme selection is now overridable via `ROFI_THEME_NAME` or `ROFI_NETWORK_MANAGER_THEME`, enabling dynamic theme switching and easier submodule usage in dotfiles repos.
- **MAC Randomization Toggle**: Added per-profile toggle for `wifi.cloned-mac-address` (random vs permanent) inside Wi-Fi connection properties.
- **Speed Test**: Implemented a universally native, zero-dependency Speed Test in the Status menu utilizing Cloudflare's Anycast API with memory buffering.
- **5-Tier Wi-Fi Signals**: Added `icon_wifi_fair` to support 5 signal strength buckets instead of 4.

### Improved
- **Ethernet Interfaces Parsing**: Updated `awk` regex to reliably match `802-3-ethernet` alongside `ethernet`.
- **Theme Fallback Logging**: Added missing `ltmnight.rasi` validation checks when evaluating overriding themes to prevent silent crashes.
- **Wi-Fi Scan Array Logic**: Replaced regex visual-string stripping in `connect_wifi` with native `;;;` delimited arrays (`Line;;;SSID;;;Security`) to prevent connection parsing errors. 
- **Sub-shell Optimization**: Replaced `\0` and `awk` string-splitting across Wired/VPN/Hotspot menus with native bash parameter expansion (`${var%%;;;*}`) to heavily reduce menu rendering latency.

## [v0.3.0] - 2026-03-22

### Added
-   **Global Theme Support** ([#6](https://github.com/hyprltm/hyprltm-net/pull/6)): Enabled loading the Rofi theme from global system paths (e.g., `/etc/xdg/rofi/themes`) in addition to local user configs.
-   **Ethernet-Only Mode** ([#5](https://github.com/hyprltm/hyprltm-net/pull/5)): Added support for starting the application on systems that only have Ethernet interfaces (no Wi-Fi).
-   **Hotspot Manager**: New full-featured hierarchical menu with **Multi-profile support**. Manage multiple saved hotspots (Create New, Toggle, Edit Password, Rename, Show QR, Delete) from a dedicated sub-menu.
-   **Tethering Support**: Added dedicated Bluetooth icon for tethering connections.
-   **Robust Error Handling**: Connection failures (Wi-Fi, VPN, Wired) now trigger blocking Rofi dialogs with "Try Again" / "Edit Password" options, ensuring issues are never silent.
-   **One-Line Installer**: New `setup.sh` with bootstrap logic allows installing via a single `curl | bash` command without manual cloning.
-   **Universal Semantic Styling**: All Rofi dialogs now follow a strict color code:
    -   🟥 **Error**: Red border/text (Connection failed).
    -   🟧 **Warning**: Orange border/text.
    -   🟦 **Info**: Blue/Cyan border/text.
    -   🟩 **Success**: Green border/text.
-   **Fallback Feedback**: If no system notification service (e.g., `dunst`) is running, the script automatically falls back to showing a Green Rofi Success dialog.
-   **Explicit Notification Logic**: Refactored internal notification system to use explicit properties (`type="error"`) instead of fragile text parsing.
-   **Documentation Gallery**: Refactored README to include a detailed Vertical Feedback Gallery with descriptive captions.

### Changed
-   **Code Quality** ([#2](https://github.com/hyprltm/hyprltm-net/pull/2)): Replaced unsafe `\0` delimiters with `;;;` and cleaned code comments.
-   **Terminology**: Standardized documentation to use "Notification Service" instead of "Daemon".
-   **Info Dialogs**: Refactored informational messages (e.g., Airplane Mode status) to use a dedicated visual style (Blue Box) instead of generic lists.
-   **Airplane Mode**: Now uses specific icons for Enabled and Disabled states.
-   **Error Messages**: Added specific detection for "Network not found" (Router down/out of range) to distinguish it from generic "Refused" errors.
-   **Dialog Layout & Polish**: Refined Error/Warning dialogs to remove unused input bars and prompts for a cleaner look. Changed confirmation button from generic "Continue" to "Proceed" for clearer warnings.
-   **UI Polish & Consistency**: Ensured 1px borders and consistent iconography across all message types. Replaced "Headphones" icon with "Bookmark Check" for saved items.
-   **Icons**: Fixed missing icons in Error dialogs and added distinct icons for "Network not found".
-   **Status Clarity**: Main Wi-Fi menu now explicitly says "Hotspot Active" instead of "Connected to" when running an Access Point.
-   **Hotspot Logic**: Completely rewrote creation logic (WPA2/2.4GHz), added "Disconnect Safety Check", and made `dnsmasq` a required dependency.

### Fixed
-   **Loopback**: Filtered out useless `lo` connections from the saved list.
-   **Hotspot Selection**: Fixed bug where selecting a saved hotspot caused a menu loop (implemented Index Matching).
-   **Hotspot Safety**: Fixed critical conflict where stopping one hotspot would auto-enable another (Added `autoconnect=no`).
-   **Safe Disconnect**: Fixed detection logic (`grep :802-11-wireless`) so the "Wi-Fi Disconnect Warning" correctly appears before creating a hotspot.
-   **UI Formatting**: Fixed issue where newlines in dialog messages were rendered as literal `\n` text.
-   **VPN Autoconnect**: Fixed critical issue where imported VPNs would auto-connect on boot/restart. New imports now default to `autoconnect=no`.
-   **Logic**: Fixed "Edit Password" incorrectly reporting "Successfully Connected" without attempting connection. Now correctly says "Password Updated".
-   **Silent Failures**: Fixed bug where cancelling a connection or failing a VPN import would fail silently or show a confusing Green success message.
-   **False Positives**: Resolved issue where "Failed to connect" messages were styled as Success (Green).
---

## [v0.2.1] - 2026-01-11

### Fixed
-   **VPN Menu**: Fixed parsing issue where null delimiters (`\0`) caused VPN entries to be mishandled by `awk`.

## [v0.2.0] - 2026-01-10


### Added
-   **In-Rofi QR Code Display**: Wi-Fi QR codes now appear directly inside the Rofi window as a large icon, eliminating the need for external image viewers.
-   **Airplane Mode**: New toggle in the main menu to disable/enable all networking radios.
-   **Hotspot Creation**: Ability to create a Wi-Fi hotspot directly from the menu.
-   **System Notifications**: Added optional support for `notify-send` for connection status updates.
-   **Password Management**: New "Edit Password" option and Smart Recovery prompt when connections fail due to authentication errors.
-   **Connection Details View**: Click on the "Connected to [SSID]" status line to view IP, Gateway, Link Speed, Frequency, and MAC details.
-   **Documentation**: Added a Menu Structure tree to the README.

### Changed
-   **Menu Layout**: moved DNS configuration inside the IPv4/IPv6 submenus for a cleaner interface.
-   **UI Prompts**: improved IP configuration prompts to explicitly state "IPv4" or "IPv6".
-   **Dependencies**: Removed `imv` and `feh`. Clarified `Nerd Fonts` as required. Added `libnotify` as optional.
-   **Badges**: Updated "New" badges to use LTMNight palette colors.
-   **Installation**: Updated `install.sh` to reflect dependency changes.
-   **Refinements**:
    -   **Clean Scan List**: Reduced icon clutter for a cleaner look.
    -   **Iconography**: Standardized to `[Signal] [Status] SSID` layout. Updated Secure () and Hotspot (󱄙) icons.
    -   **Smart Connection Menu**: Now offers "Disconnect" if you are already connected to that network.

### Fixed
-   **Saved Networks**: Fixed issue where selecting a saved network would wrongly ask for a password.
-   **Scanning**: Fixed issue where sometimes only the connected network was visible.
-   **Active Selection**: Fixed bug where selecting the currently active network (marked with ) showed an error or blinked. It now instantly opens the menu.
-   **Crashes**: Resolved specific `nmcli` and syntax errors.

