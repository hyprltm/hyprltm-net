<h1 align="center">
  <img src="hyprltm-net.svg" width="80" alt="HyprLTM-Net Logo"/>
  <br>
  HyprLTM-Net
</h1>

<p align="center">
  <strong>A keyboard-first network menu for Hyprland, powered by Rofi and NetworkManager.</strong>
</p>

<p align="center">
  <img alt="Version" src="https://img.shields.io/badge/Version-v0.6.0-f1fa8c?style=for-the-badge&labelColor=282a36"/>
  <a href="https://github.com/hyprltm/hyprltm-net/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/hyprltm/hyprltm-net?style=for-the-badge&color=bd93f9&labelColor=282a36"/></a>
  <a href="https://github.com/hyprltm/hyprltm-net/commits/stable"><img alt="Last Commit" src="https://img.shields.io/github/last-commit/hyprltm/hyprltm-net?style=for-the-badge&color=50fa7b&labelColor=282a36"/></a>
  <a href="https://github.com/hyprltm/hyprltm-net"><img alt="Repo Size" src="https://img.shields.io/github/repo-size/hyprltm/hyprltm-net?style=for-the-badge&color=8be9fd&labelColor=282a36"/></a>
</p>

<p align="center">
  <a href="https://youtu.be/i5n4PNoHLig">
    <img src="https://img.youtube.com/vi/i5n4PNoHLig/maxresdefault.jpg" alt="HyprLTM-Net demo: five themes and the main menu" width="100%">
  </a>
  <br>
  <em>Demo (YouTube)</em>
</p>

![Gradient](assets/gradient.svg)

## Features

<table>
<tr>
<td width="50%" valign="top">

### Wi-Fi Management
- Scan for nearby networks and connect to hidden SSIDs
- Manage saved profiles, passwords, and MAC randomization
- Share a saved profile as a QR code

<img src="assets/wifi_menu.png" width="100%" alt="Wi-Fi menu"/>

</td>
<td width="50%" valign="top">

### Wired Profiles
- Switch between Ethernet configurations
- Set IPv4, IPv6, and autoconnect
- Connect or disconnect a saved profile

<img src="assets/wired_menu.png" width="100%" alt="Wired menu"/>

</td>
</tr>
<tr>
<td width="50%" valign="top">

### VPN Support
- Import OpenVPN and WireGuard profiles
- Toggle, rename, autoconnect, or forget a profile
- Read type, state, autoconnect, routes, and DNS

<img src="assets/vpn_menu.png" width="100%" alt="VPN menu"/>

</td>
<td width="50%" valign="top">

### Hotspot and Advanced Controls
- Create WPA2, WPA3, or open hotspots
- Connect through Bluetooth tether
- Airplane Mode and captive portal detection

<img src="assets/hotspot_manager.png" width="100%" alt="Hotspot manager"/>

</td>
</tr>
</table>

### Robust Feedback

HyprLTM-Net uses semantic dialogs for error, warning, success, and info. Each dialog reads the status tokens of the active theme, so one theme change restyles all four together. Critical errors block until acknowledged, and when no notification service is running the app falls back to Rofi dialogs.

#### Feedback Gallery

<div align="center">
  <table width="80%">
    <tr>
      <td align="center">
        <img src="assets/error_dialog.png" width="100%"><br>
        <sub><b>Error (red)</b>: critical failures such as a wrong password or a failed connection, shown in a blocking dialog so the error is never missed.</sub>
      </td>
    </tr>
  </table>
  <br>
  <table width="80%">
    <tr>
      <td align="center">
        <img src="assets/warning_dialog.png" width="100%"><br>
        <sub><b>Warning (orange)</b>: an important state or a destructive action, such as "No Notification Service found," with Cancel first.</sub>
      </td>
    </tr>
  </table>
  <br>
  <table width="80%">
    <tr>
      <td align="center">
        <img src="assets/success_dialog.png" width="100%"><br>
        <sub><b>Success (green)</b>: confirmation that a connection or a profile change completed.</sub>
      </td>
    </tr>
  </table>
  <br>
  <table width="80%">
    <tr>
      <td align="center">
        <img src="assets/info_dialog.png" width="100%"><br>
        <sub><b>Info (blue)</b>: contextual detail, such as an enabled Airplane Mode or the absence of a configured VPN.</sub>
      </td>
    </tr>
  </table>
</div>

![Gradient](assets/gradient.svg)

## Menu Structure

```text
Main Menu
├── Wi-Fi
│   ├── Interface (only when several Wi-Fi devices exist)
│   ├── Available Networks
│   │   ├── Refresh Scan (row 0, F5)
│   │   ├── [New network] -> connect; open and OWE need no secret, while WPA2,
│   │   │   WPA3, 802.1X, and WEP ask for credentials
│   │   ├── [Saved network] -> connect, or disconnect the active network after
│   │   │   confirmation
│   │   ├── Ctrl+Q / Ctrl+R / Ctrl+S / Ctrl+X on a saved row -> Share via QR
│   │   │   Code, Rename connection, Edit Password or Edit WEP Key,
│   │   │   Forget connection
│   │   ├── Ctrl+O -> active connection details
│   │   └── Back
│   ├── Hotspot Manager
│   │   ├── Create New Hotspot: SSID, WPA2 / WPA3 / Open, password, band,
│   │   │   channel when a band is chosen
│   │   ├── Manage Saved Hotspots
│   │   │   └── [Hotspot Profile] -> Enable Hotspot / Stop Hotspot,
│   │   │       Connected devices (when active), Rename connection, Edit Password,
│   │   │       Share via QR Code, Delete Hotspot Profile, Back
│   │   └── Back
│   ├── Connection Details (when connected)
│   ├── Connect to Bluetooth Tether -> [Device] -> Pair & Connect or Connect,
│   │   Rescan, Back
│   ├── Known connections
│   │   ├── [Saved Wi-Fi Profile] -> Autoconnect, Connect Now / Disconnect Now,
│   │   │   IPv4 Configuration, IPv6 Configuration, MAC Randomization,
│   │   │   Rename connection, Edit Password or Edit WEP Key,
│   │   │   Share via QR Code, Forget connection, Back
│   │   └── Back
│   ├── Connect to a hidden network -> SSID and credentials
│   ├── Disable Wi-Fi / Enable Wi-Fi
│   └── Back
├── Wired
│   ├── Connect to Wired Connection -> [Saved Wired Profile] -> connect
│   ├── Manage Wired Connections
│   │   ├── [Saved Wired Profile] -> Autoconnect, Connect Now / Disconnect Now,
│   │   │   IPv4 Configuration, IPv6 Configuration, Rename connection,
│   │   │   Forget connection, Back
│   │   └── Back
│   └── Back
├── VPN
│   ├── Available VPN Profiles
│   │   ├── [VPN Profile] -> Toggle VPN
│   │   └── Back
│   ├── Manage VPN profiles
│   │   ├── [OpenVPN Profile] -> Toggle VPN, Autoconnect, Rename connection,
│   │   │   Forget connection, Back
│   │   ├── [WireGuard Profile] -> Toggle VPN, Autoconnect, Rename connection,
│   │   │   Edit Private Key, Forget connection, Back
│   │   └── Back
│   ├── Show VPN details
│   │   ├── [VPN Profile] -> read-only type, state, autoconnect, routes, DNS
│   │   └── Back
│   ├── Import VPN from file
│   └── Back
├── Saved Connections
│   ├── [All saved profiles] -> Autoconnect, Connect Now / Disconnect Now,
│   │   IPv4 Configuration, IPv6 Configuration, Rename connection,
│   │   Edit Password / Edit WEP Key / Edit Private Key, Forget connection;
│   │   Wi-Fi adds MAC Randomization and Share via QR Code, Back
│   └── Back
├── Status
│   ├── Active Connection Details
│   ├── All Device Status
│   ├── Speed Test
│   └── Back
└── Airplane Mode
    ├── Full Airplane Mode -> Cancel-first confirmation, then turn every radio
    │   off, or on when every radio is already off
    ├── Enable Wi-Fi / Disable Wi-Fi Only
    └── Back
```

![Gradient](assets/gradient.svg)

## Prerequisites

| Package | Purpose |
| :--- | :--- |
| `networkmanager` | Backend connection management (`nmcli`) |
| `rofi` | Menu engine, 2.0 or later for built-in Wayland support |
| `qrencode` | Wi-Fi QR codes |
| `dnsmasq` | Hotspot DHCP |
| `flock` | Serializes installs and uninstalls; ships with util-linux |
| `Nerd Fonts` | Recommended for icons; without one the UI falls back to text |
| `libnotify` | Optional desktop notifications via `notify-send` |
| `iw` | Optional hotspot client list |

![Gradient](assets/gradient.svg)

## Installation

### One-Line Installation

The installer detects your distribution, installs dependencies, and creates the launcher. Download it first so its prompts stay on your terminal:

```bash
bash -c 'temporary_dir=$(mktemp -d) || exit 1; curl -fsSL https://raw.githubusercontent.com/hyprltm/hyprltm-net/beta/setup.sh -o "$temporary_dir/setup.sh" && bash "$temporary_dir/setup.sh"; installer_status=$?; rm -rf "$temporary_dir"; exit "$installer_status"'
```

A direct pipe uses the same private temporary checkout:

```bash
curl -fsSL https://raw.githubusercontent.com/hyprltm/hyprltm-net/beta/setup.sh | bash
```

Use `--checkout` to install a trusted local tree:

```bash
bash setup.sh --checkout
```

Installs and uninstalls take a per-user `flock` lock, so two runs cannot interleave their manifest changes. A second run waits up to 30 seconds, then stops without touching the installation.

### Manual Installation

<details>
<summary><strong>Manual installation steps</strong></summary>

```bash
mkdir -p ~/.local/bin ~/.local/share/hyprltm-net/themes
cp hyprltm-net.sh ~/.local/share/hyprltm-net/hyprltm-net
cp -r modules ~/.local/share/hyprltm-net/
chmod +x ~/.local/share/hyprltm-net/hyprltm-net
ln -sfn ~/.local/share/hyprltm-net/hyprltm-net ~/.local/bin/hyprltm-net
cp themes/*.rasi themes/*.rasi.template ~/.local/share/hyprltm-net/themes/
```

The launcher finds its modules next to the resolved file; the copy in `~/.local/bin` is only a symlink. `uninstall.sh` removes a `setup.sh` installation from its manifest; a manual install is removed by deleting the files above.

</details>

### Keybind and Waybar

Hyprland 0.57 and later use Lua in `~/.config/hypr/hyprland.lua`:

```lua
hl.bind("SUPER + N", hl.dsp.exec_cmd("hyprltm-net"))
```

Older Hyprland releases use the hyprlang config at `~/.config/hypr/hyprland.conf`:

```ini
bind = SUPER, N, exec, hyprltm-net
```

For Waybar, add this to the `network` module in `~/.config/waybar/config.jsonc`:

```json
"on-click": "hyprltm-net"
```

### Uninstall

The installed copy at `~/.local/share/hyprltm-net/uninstall.sh` removes the runtime, launcher, and desktop entry, then deletes itself. It keeps your configuration and bundled themes. To remove those too, run `uninstall.sh --purge` from the repository; the manifest the first run leaves lets it finish.

![Gradient](assets/gradient.svg)

## Menus

- **Wi-Fi**: available networks, saved profiles, hotspot manager, Bluetooth tether, hidden network, and radio toggle.
- **Wired**: saved wired profiles and their connect, IP, autoconnect, rename, and forget actions.
- **VPN**: available and saved profiles, details, and import.
- **Saved Connections**: every saved profile with connect, autoconnect, rename, and forget; Wi-Fi and wired profiles add IP configuration, and Wi-Fi profiles add QR sharing.
- **Status**: active connection, device status, and speed test.
- **Airplane Mode**: full airplane mode and Wi-Fi only.

### Wi-Fi Keyboard

Available Networks lists the scan one level below the Wi-Fi menu. Refresh Scan is row 0, networks start at row 1, and the list scrolls after sixteen rows.

| Key | Action |
|---|---|
| `Enter` | Connect the selected network; on the connected network, disconnect after confirmation |
| `Ctrl+Q` | Share the selected saved profile as a QR code |
| `Ctrl+R` | Rename the selected saved profile |
| `Ctrl+S` | Edit the stored password of the selected saved profile |
| `Ctrl+X` | Forget the selected saved profile, after confirmation |
| `Ctrl+O` | Show the active connection details |
| `F5` | Rescan |
| `Escape` | Back |

Except `Ctrl+O`, which shows the active connection, and `F5`, which rescans, the chords act on the highlighted row in Available Networks and on the status-line network in the Wi-Fi menu. They are unbound in rofi's default map, and the same list is printed by `hyprltm-net --help`.

A profile menu also has Share via QR Code. The payload goes to `qrencode` on standard input, so no plaintext password is written to disk; the image is `0600` inside a `0700` per-run directory under `XDG_RUNTIME_DIR` and is removed on close, exit, SIGINT, and SIGTERM. A hard kill cannot run the trap, so logout clears the private runtime directory. The dialog never prints the password; use `nmcli --show-secrets connection show '<name>'` to read it as text. Open and OWE networks use a `nopass` payload without a secret read.

## Command Line

The launcher answers without a menu, so a status bar or script can read the network state without drawing anything. These commands need neither rofi nor a display, and they answer in English regardless of locale.

| Command | Output |
| :--- | :--- |
| `hyprltm-net` | The network menu |
| `hyprltm-net status` | Wi-Fi state, radio state, and the `nmcli` device table |
| `hyprltm-net status --json` | The same snapshot as JSON |
| `hyprltm-net --help`, `-h` | Usage, environment variables, and exit status |
| `hyprltm-net --version`, `-V` | The version stamped in the script header |

`--help` also lists the environment variables. Besides the three theme controls under [Theming](#theming), `SPEEDTEST_PING_HOST` names the host the speed test pings, `1.1.1.1` by default.

Exit status is `0` on success, `1` for a usage or NetworkManager query error, and `2` when a required tool is missing. In the last case `status` names the package to install.

### JSON Status

`status --json` prints one document with four top-level keys:

```json
{
  "schema": 1,
  "wifi": {
    "hardware": "enabled",
    "software": "enabled",
    "interface": "wlp0s20f3",
    "connected": true
  },
  "active": [
    {"name": "Home", "type": "802-11-wireless", "device": "wlp0s20f3"}
  ],
  "devices": [
    {"device": "wlp0s20f3", "type": "wifi", "state": "connected", "connection": "Home"},
    {"device": "eno0", "type": "ethernet", "state": "unavailable", "connection": null}
  ]
}
```

- `schema` is the contract version and changes only when a key changes meaning.
- `hardware` and `software` are the `nmcli radio` states; `interface` is the first Wi-Fi device, and `connected` describes that device.
- `active` lists every active connection, including VPNs; `connection` is `null` when a device has no profile. Names are escaped as JSON requires.

## Configuration

### Custom Icons

1. Copy the example configuration:
   ```bash
   mkdir -p ~/.config/hyprltm
   cp hyprltm-net.conf.example ~/.config/hyprltm/hyprltm-net.conf
   ```
2. Edit `~/.config/hyprltm/hyprltm-net.conf` and uncomment the `icon_...` values you want to change.
3. Relaunch HyprLTM-Net.

The defaults are Material Design Icons from the JetBrains Nerd Font family. If any configured non-ASCII icon has no covering installed family, the app drops every icon for that run and renders text-only menus instead of partial glyph substitution.

![Gradient](assets/gradient.svg)

### Theming

HyprLTM-Net ships five themes built on the LTMNight color system: the original charcoal, LTMPaper (warm light), LTMAmber (warm dark), LTMIce (blue-black), and LTMJade (moss-black). Every surface reads semantic tokens, so one theme restyles the menus, input bar, and status dialogs together.

#### Built-in Themes

Each named theme is a complete rofi theme. The four variants load the entry point, which resolves to LTMNight, then override its colors.

<table>
<tr>
<th>Preview</th>
<th>Theme</th>
<th><code>ROFI_THEME_NAME</code></th>
<th>Character</th>
</tr>
<tr>
<td><img src="assets/wifi_menu.png" width="240" alt="The LTMNight theme"></td>
<td>LTMNight</td>
<td><code>ltmnight</code></td>
<td>Original charcoal with a muted prompt</td>
</tr>
<tr>
<td><img src="assets/palette_paper.png" width="240" alt="The LTMPaper theme"></td>
<td>LTMPaper</td>
<td><code>ltmpaper</code></td>
<td>Warm light paper with dark ink</td>
</tr>
<tr>
<td><img src="assets/palette_amber.png" width="240" alt="The LTMAmber theme"></td>
<td>LTMAmber</td>
<td><code>ltmamber</code></td>
<td>Warm charcoal with a firelight prompt</td>
</tr>
<tr>
<td><img src="assets/palette_ice.png" width="240" alt="The LTMIce theme"></td>
<td>LTMIce</td>
<td><code>ltmice</code></td>
<td>Blue-black with an ice-blue prompt</td>
</tr>
<tr>
<td><img src="assets/palette_jade.png" width="240" alt="The LTMJade theme"></td>
<td>LTMJade</td>
<td><code>ltmjade</code></td>
<td>Moss-black with a jade prompt</td>
</tr>
</table>

```bash
ROFI_THEME_NAME=ltmpaper ./hyprltm-net.sh
export ROFI_THEME_NAME="ltmamber"
```

The set must stay in one directory because rofi resolves includes relative to the file that carries them. The installer places it in `~/.local/share/hyprltm-net/themes/`. To customize, copy the whole set into `~/.config/hyprltm/themes/`, which is searched first.

#### Environment Variables

An exported value wins over the same key in `~/.config/hyprltm/hyprltm-net.conf`; the config value applies when the variable is unset or empty.

| Variable | Purpose | Default |
| :--- | :--- | :--- |
| `ROFI_THEME_NAME` | Theme name or `auto` to follow a generated theme | `auto` |
| `ROFI_NETWORK_MANAGER_THEME` | Full path to a `.rasi` theme | auto-detected |
| `ROFI_THEME_OPACITY` | Generated theme opacity, 1-99; 100 disables the generated background override | `94` |

```bash
# Use a custom theme name
export ROFI_THEME_NAME="my-custom-theme"

# Or point directly to a theme file
export ROFI_NETWORK_MANAGER_THEME="$HOME/.config/hyprltm/themes/my-theme.rasi"

./hyprltm-net.sh
```

Search order: environment path, `~/.config/hyprltm/themes/`, the installed themes directory or `themes/` in a checkout, the rofi theme directories, then the script directory. A missing or broken path falls back through the chain; an unknown `ROFI_THEME_NAME` warns and uses `hyprltm-net`, so a typo never leaves rofi on its built-in theme.

#### Generated Themes

`auto` reads generated themes in this order and falls back to the bundled set:

| Order | File | Written by |
| :--- | :--- | :--- |
| 1 | `hyprltm-net-omarchy.rasi` | Omarchy's theme renderer |
| 2 | `hyprltm-net-dynamic.rasi` | matugen or another generator |
| 3 | `hyprltm-net-wallust.rasi` | wallust |
| 4 | `hyprltm-net.rasi` and the five themes | the bundled set |

A generated file is a complete theme that loads `hyprltm-net`, so it must sit beside the installed theme files. When more than one exists, `auto` uses the first and prints one warning naming the winner and the others.

**matugen.** Add this to `~/.config/matugen/config.toml`:

```toml
[config]
version_check = false

[templates.hyprltm]
input_path = "/home/you/.local/share/hyprltm-net/themes/hyprltm-net-dynamic.rasi.template"
output_path = "/home/you/.local/share/hyprltm-net/themes/hyprltm-net-dynamic.rasi"
```

Then every `matugen image wallpaper.png` repaints the menu. Pass `--prefer` when matugen runs from a hook or keybinding, so it does not stop at a prompt.

**wallust.** The installer copies the input to `~/.config/wallust/templates/hyprltm-net.rasi`. Add this under `[templates]` in `~/.config/wallust/wallust.toml`:

```toml
hyprltm-net = { template = 'hyprltm-net.rasi', target = '/home/you/.local/share/hyprltm-net/themes/hyprltm-net-wallust.rasi' }
```

**Omarchy.** The installer copies the template and links the renderer's output into the installed themes directory; every theme switch repaints the menu.

**Transparency.** Every bundled theme writes alpha `0.94`, and the layout asks rofi for `transparency: "real"`, the compositor path. `ROFI_THEME_OPACITY` only rewrites generated themes: values 1 through 99 pass one `rgba()` background to rofi, and `100` disables the override. A template that already emits alpha is left alone.

Wallust has no semantic status roles, so its four dialogs use `foreground` on `background`. The measured pair is 3.42:1 or better in the earlier dark and light palette corpus and 14.48:1 in the validated VM palette; those are historical external-palette measurements, not values the bundled palettes reproduce. The 3.42:1 result is below 4.5:1 for normal text, a documented measured exception.

#### Focus and Contrast

The selected-row fill is the only keyboard-focus treatment. The app adds no outline and no stronger fill. The bundled palettes measure 1.56:1 for LTMNight, 1.19:1 for LTMAmber, 1.28:1 for LTMIce and LTMJade, and 1.38:1 for LTMPaper against the panel, all below 3:1 for a non-text indicator. The Matugen 1.99:1 and Omarchy 1.27:1 values come from the earlier external-palette corpus; Wallust measured 5.85:1 in the validated VM palette.

The match cue is not a token. `element-text` sets `highlight: bold underline`, so a matched run keeps the row ink on any selection band. In the historical Wallust poppy palette, the tint measured 1.13:1 while the underline kept the row's own ink at 6.19:1. Those are historical external-palette measurements, not values the bundled palettes reproduce.

#### Theme Tokens

Edit your copy of `ltmnight.rasi` or `ltm<palette>.rasi` to retune a palette. The installed copies are replaced on reinstall, so customize in `~/.config/hyprltm/themes/`.

| Token | Where it shows |
| :--- | :--- |
| `@background` | Window surface |
| `@foreground` | Menu row text |
| `@window-frame` | Window border |
| `@search-field` | Input bar background |
| `@search-field-text` | Text typed into the input bar |
| `@prompt`, `@placeholder` | Input bar label and placeholder |
| `@selected-row` | Highlighted row fill |
| `@selected-row-text` | Text of the highlighted row |
| `@scrollbar-track` | Scrollbar track |
| `@scrollbar-handle` | Scrollbar handle |
| `@message-background`, `@message-border`, `@message-text` | Message card above the list |
| `@error-message` | Error dialog border and text |
| `@warning-message` | Warning dialog border and text |
| `@success-message` | Success dialog border and text |
| `@info-message` | Info dialog border and text, caret |
| `@accent` | Reserved for a secondary accent, not painted today |

The dialog functions restyle the message card with the status tokens, so one palette change reaches Error, Warning, Success, and Info together. Desktop notifications keep the notification daemon's theme; the app only marks errors as critical.

#### Typography

The shared default theme names `JetBrainsMono Nerd Font 12` in its `*` block, and every named theme resolves through `hyprltm-net` to `ltmnight`, so row text and icon glyphs share one family. The installer ships the family as `ttf-jetbrains-mono-nerd` on Arch; on Fedora, SUSE, and Debian it prints a manual note. The NixOS hint asks for `nerdfonts` with `JetBrainsMono`.

The icons are text, so they follow the row color. When any configured non-ASCII icon has no covering font, the app prints one line at startup and renders that run in text-only mode: labels stay, toggles read `ON`/`OFF`, and scanned networks read `Active`, `Secured`, or `Open`.

#### Window Corners

Rofi draws a layer surface, which Hyprland does not round on its own. When `decoration:rounding` is set explicitly in your Hyprland config, HyprLTM-Net passes that value to rofi as `window { border-radius }`, so menus follow your window corners. Without it, the theme keeps its 10px radius.

## Security

Connecting to a new network never puts the password on a command line, including the hidden-network prompt. The profile is created without a secret and activated with `nmcli connection up ... passwd-file`; the file is `0600` inside a `0700` directory and is deleted when nmcli returns. Password entries are never pre-filled.

Network names are limited to 32 octets. A WPA2 passphrase is 8 to 63 printable ASCII characters, or 64 hexadecimal digits; WPA3 SAE accepts any nonempty passphrase.

Editing a saved secret uses the same channel, verifies the read-back, and restores the previous value when it was readable. This covers Wi-Fi, WEP, 802.1X, and WireGuard keys.

Reading a stored secret uses `nmcli --show-secrets` and polkit; the app reports a refusal and never escalates. QR codes are never built from an unread value: open and OWE networks use `nopass`, and a `key-mgmt=none` profile is WEP only when its key type says so.

The QR password goes to `qrencode` on standard input; the image is `0600` inside a `0700` per-run directory and is removed on close, exit, SIGINT, and SIGTERM. A hard kill cannot run the trap; logout clears the private runtime directory.

Supported versions, private reporting, and the vulnerability scope are in [SECURITY.md](SECURITY.md).

## Development

The launcher is `hyprltm-net.sh`; menus live in `modules/` and shared behavior in `core.sh`, `lib.sh`, `i18n.sh`, and `cli.sh`. Run the suite with `bash tests/run-all.sh`. The gate, test conventions, and theme contract are in [CONTRIBUTING.md](CONTRIBUTING.md).

![Gradient](assets/gradient.svg)

## Support

If HyprLTM-Net is useful, you can support development through:

<a href="https://liberapay.com/sniper1720/"><img src="https://img.shields.io/badge/Liberapay-8be9fd?style=for-the-badge&logo=liberapay&logoColor=282a36&labelColor=8be9fd" height="36" /></a>
<a href="https://www.buymeacoffee.com/linuxtechmore"><img src="https://img.shields.io/badge/Fuel%20the%20next%20commit-f1fa8c?style=for-the-badge&logo=buy-me-a-coffee&logoColor=282a36" height="36" /></a>
<a href="https://github.com/sponsors/sniper1720"><img src="https://img.shields.io/badge/Become%20a%20Sponsor-bd93f9?style=for-the-badge&logo=github&logoColor=white" height="36" /></a>

Other ways to help:

- Star the repository.
- Report bugs.
- Suggest features.
- Share the project.

## License

Created by [Djalel Oukid (sniper1720)](https://github.com/sniper1720) and distributed under the GPL-3.0 License.

More Linux and open source content: [linuxtechmore.com](https://www.linuxtechmore.com).
