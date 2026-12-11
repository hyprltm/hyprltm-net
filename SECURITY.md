# Security Policy

HyprLTM-Net reads NetworkManager's state, connects and disconnects interfaces,
and handles the secrets those connections use. This policy covers which versions
get fixes, how to report a problem, and what the project does and does not treat
as a vulnerability.

## Supported versions

| Version | Supported |
| :--- | :--- |
| 0.6.x | Yes |
| 0.5.x and older | No |

Version 0.6.0 is the current release. `hyprltm-net --version` prints the version
you are running. Fixes for 0.6.x land on `beta`, which carries the current release;
`stable` remains the previous release line.

## Reporting a vulnerability

Use GitHub's private advisory form:

https://github.com/hyprltm/hyprltm-net/security/advisories/new

Do not open a public issue for a vulnerability. If the form is unavailable,
open an issue that says only that you have a security report and how to reach
you, then send the details privately.

Never put a real Wi-Fi password, WEP key, WireGuard private key, or passphrase in
a report. A placeholder that shows the shape of the value is enough to reproduce
the channel.

## What to include

- The version from `hyprltm-net --version`, and the commit if you run a checkout.
- The distribution and the rofi version, because the installer and the theme
  layer both differ between releases.
- The shortest sequence that shows the problem.
- What an attacker gains: a secret read, a command run, a file written outside
  the install, or a menu that can be made to lie.

## What happens next

This is a single-maintainer project, so expect a first reply within about a
week. A confirmed report is fixed on `stable` for a supported release, or on
`beta` for the next release candidate, and gets a CHANGELOG line that
names the class of problem without publishing the reproduction. You are credited
in the advisory unless you ask otherwise. There is no bug bounty.

## In scope

- **A secret outside its channel.** Passwords and keys are supposed to travel
  through a `0600` `passwd-file` that is removed as soon as `nmcli` returns. A
  value that reaches process arguments, the environment, a log, a notification,
  or a file that outlives the call is a vulnerability.
- **Leftover material.** A `passwd-file` or private temporary directory that
  survives a normal exit or catchable signal is a vulnerability. A QR image left
  by SIGKILL cannot be trapped. Each run uses its own private directory under
  `XDG_RUNTIME_DIR`, which logout clears; without it, the run uses a fresh
  temporary directory, so the image can remain until that directory is removed.
- **Injection through data the app does not control.** SSIDs, profile names, VPN
  file contents, and `nmcli` output are data. They travel as menu rows or escaped
  `-mesg` Pango text, and prompts carry literal text with markup disabled. They
  never enter theme source or `-theme-str` content. A value
  that escapes its row, injects markup or a theme rule, or is executed is a
  vulnerability.
- **Privilege beyond the documented install.** `setup.sh` calls `sudo` only for
  the package install it prints first. A runtime path that needs root, or a
  `sudo` call that is not that one, is a vulnerability.
- **Writes outside the manifest.** The installer records every persistent path with a
  content hash, and the uninstaller removes only files whose hash still matches. Before
  replacement, it snapshots every previously owned path in a private temporary
  backup. A pre-publication failure removes new paths and restores the snapshot;
  if restoration fails, the backup is kept and its path is printed. The app may write its own runtime, launcher, desktop, icon, and configuration paths.
  The only writes inside another tool's configuration directory are the
  manifest-recorded Omarchy template at
  `$XDG_CONFIG_HOME/omarchy/themed/hyprltm-net-omarchy.rasi.tpl` and Wallust template
  at `$XDG_CONFIG_HOME/wallust/templates/hyprltm-net.rasi`, where `XDG_CONFIG_HOME`
  defaults to `~/.config`. The app-owned themes directory may contain a symlink
  to Omarchy's rendered output. An undeclared write outside the manifest, or a
  recursive delete of a shared directory, is a vulnerability.

## Out of scope

- An attacker who already runs code as your user or as root.
- A compromised NetworkManager, polkit, rofi, notification daemon, or font stack.
- NetworkManager storing Wi-Fi secrets in its own files, or the login keyring
  being unlocked. The app reads through `nmcli` like any other client and does
  not choose that policy.
- A polkit decision the session cannot answer, or an agent the session does not
  run. Grants are the administrator's policy and the desktop's setup; the app
  reports the decision and never escalates to work around it.
- The speed test sending traffic to `speed.cloudflare.com`: reaching a known
  endpoint is the feature.
- A theme file you point `ROFI_NETWORK_MANAGER_THEME` at. That file is code you
  chose to load, and it can set any property rofi supports.
- A missing Nerd Font. The app probes every configured non-ASCII icon; when any
  glyph lacks font coverage, every icon is dropped and the run becomes text-only.
  The app does not rely on partial glyph substitution.
- Physical access to an open QR code.

## How secrets move

The README's Security section documents the channels. This list is the contract a
report is measured against.

- A new connection is created without a secret and activated with
  `nmcli connection up ... passwd-file`, where the file is `0600` inside a `0700`
  `mktemp -d` and is removed as soon as `nmcli` returns. SIGKILL cannot run the
  cleanup trap, so the file can remain in that private directory until the system
  removes it.
- Editing a stored secret writes the replacement to the same kind of file,
  clears the value through the documented secret flags, activates the profile, then
  reads the value back. If it did not stick, the previous value is restored when
  it was readable; otherwise the edit aborts before clearing the stored value.
- Password prompts are never prefilled, so no secret appears in rofi's arguments.
- Show Password is offered only for WPA2 and WPA3 hotspot profiles. Choosing it
  reads the stored secret immediately and prints it as a row on rofi's standard
  input. The password state identifies the hotspot as
  `Wi-Fi Hotspot: <name>` and keeps the secret out of `-mesg`. The message box
  and its text carry the palette feedback color as one group, while the window
  frame stays the palette window frame. The secret is never placed in rofi
  arguments, `-mesg`, a theme file, or a log. The QR remains the preferred
  handoff. The password row and its QR remain until Done or Escape, and the
  variable is cleared when the flow returns. Screen capture and same-user
  process memory remain exposure paths.
- A stored secret is read through `nmcli --show-secrets`, after its secret flags
  are checked. A nonempty nonzero flags field is reported as unavailable without
  reading the value. An empty answer is reported as not stored only when the
  resolved polkit permission for the profile is `yes`; otherwise it is reported
  as a refusal. No module reads a secret any other way.
- A QR code is a copy of the password and is built only from a value that was
  actually read. A refused or failed read produces a message, never an
  empty-password payload. Open and OWE
  networks use a `nopass` payload without reading a PSK. For `key-mgmt=none`,
  the WEP key type distinguishes WEP from open: open reads no key, and WEP
  without a readable key fails instead of downgrading to `nopass`. The payload is piped into
  `qrencode` on standard input and is never written to a file of its own, so no
  plaintext copy of it exists on disk. The resulting image is written `0600`
  inside a `0700` per-run directory under `$XDG_RUNTIME_DIR`. Dialog close,
  normal exit, SIGINT, and SIGTERM remove that directory and its image. SIGKILL
  cannot run the cleanup trap, so the image remains in that run's private
  directory until logout clears the runtime directory; without
  `XDG_RUNTIME_DIR`, the run's temporary directory holds it until removed.
  Because that image encodes the same secret, it is treated as secret material
  for its whole life.
- The config file at `~/.config/hyprltm/hyprltm-net.conf` holds glyph keys and
  theme names. It has no secret field, and a value placed there is treated as
  data.
