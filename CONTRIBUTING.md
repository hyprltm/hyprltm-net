# Contributing

HyprLTM-Net is a keyboard-first network menu for Hyprland, built with Bash, Rofi,
and NetworkManager. It is also a set of Rofi themes and a test suite. There is no
build step: the files in the repository are the program. This guide covers the
checkout, the gate, code rules, tests, translations, themes, branches, and release.

## Run a checkout

Requirements:

- bash 4.3 or newer, for `local -n`
- rofi 2.0
- NetworkManager and `nmcli`
- `qrencode` for QR codes, `dnsmasq` for hotspots
- `git` and `jq`, used by the tests
- `diffutils` and `procps-ng`, for `cmp` and `ps` in the tests
- ShellCheck, for the lint pass

```bash
git clone https://github.com/hyprltm/hyprltm-net.git
cd hyprltm-net
bash hyprltm-net.sh
```

Develop against the checkout. `bash setup.sh --checkout` installs a copy under
`~/.local/share/hyprltm-net`; a later install replaces it, so an edit made there is
not the code under test.

The one-line installer defaults to `stable`; `--branch beta` installs the beta
clone; `--branch` is only valid in bootstrap mode.

`ROFI_THEME_NAME` and `ROFI_NETWORK_MANAGER_THEME` override the palette for one launch.

## The gate

```bash
for script in hyprltm-net.sh modules/*.sh setup.sh uninstall.sh tests/lib.sh tests/run-all.sh tests/test-*.sh; do
    bash -n "$script"
done
find tests/stubs -type f -print0 | xargs -0 -r -n1 bash -n
shellcheck hyprltm-net.sh modules/*.sh setup.sh uninstall.sh
bash tests/run-all.sh
```

These run in CI in that order. Test scripts are syntax-checked but not
ShellCheck-linted: they stub the tools they exercise and assert constant
conditions.

Third-party actions carry a full commit SHA and the release tag in a comment.
First-party actions may use the current major tag, for example
`actions/checkout@v7`. Before bumping either, check the action's `action.yml` for
`runs.using`; a green run with a deprecation warning is still a defect. Review the
references at each release and update them to the current release.

## Write a test

A domain file is `tests/test-<domain>.sh`. It sources `tests/lib.sh`, declares its
case IDs with `test_domain_declare`, defines one `test_case_<id>()` function per
case, and calls `test_domain_run "$@"`. The runner discovers every
`tests/test-*.sh` file.

- Use lowercase hyphenated case IDs; the harness maps hyphens to underscores.
- Keep one behavior per case. Each case runs in a fresh process with a private
  workspace.
- Put every external tool on an explicit stub path and assert on what the stub
  recorded.
- Use the assertion helpers for exact equality, substrings, whole text, bytes,
  paths, symlinks, and status.
- Write only inside `$TEST_WORK`, and test the failure path too.
- A case that `source`s `modules/core.sh` must call `test_rearm_cleanup` afterward.
- Test a user-visible or security boundary. Do not pin documentation prose, a
  log sentence, or an internal count that no caller depends on.
- Documentation checks cover install commands, asset paths, version, and date,
  not paragraphs.
- Tooling tests live with the tooling, not in the application suite.

## Code

- State the contract above a function that has one: `# Usage: nmcli_store_secret <uuid> <setting.property> <secret> [identity]`.
- Declare every function variable `local`. The entry script sets `set -o pipefail`
  and not `set -u`; the tests run with `set -u`.
- Quote every expansion. Prefer `printf` over `echo` for data.
- No `eval`; pass values as arguments.
- External data never enters `-theme-str`, theme source, or a format string. Pass it
  as escaped `-mesg` data or a `dmenu` row.
- A comment explains the decision, not the statement.
- Read a stored secret only through `nmcli_read_stored_secret`, with the secret's
  flags property as the third argument.

## Text and translations

Every user-facing string comes from a `tr_*` key. The 19 files under
`modules/i18n/` are data, and `en.lang` loads first, so a missing key falls back to
English.

- Add the key to `en.lang` and to every locale in the same change.
- A duplicate `tr_*` key is rejected: the loader names the second line and rejects
  the file. A malformed non-English locale falls back to English.
- A prompt is plain text; `display_menu` adds the context icon.
- Every form-1 selection list supplies one context icon; forms 3 and 5 are text
  entry, and form 4 draws its question as a message.
- Every UI glyph is an `icon_*` key with a default and an example config entry.

## Themes

Four files split the contract: `hyprltm-net-layout.rasi` paints every menu widget
and names no color; `hotspot-dialog-layout.rasi` paints the two-column hotspot
dialog and imports the base layout; `ltmnight.rasi` supplies the default palette
and imports the base layout; `hyprltm-net.rasi` is the entry point that resolves to
LTMNight.

The app writes a per-run hotspot dialog theme that imports the selected palette,
adds `* { qr-card: #ffffff; }`, then imports `hotspot-dialog-layout.rasi`. The QR
card is the one fixed color because scanners need a white quiet zone; every other
dialog color comes from the palette. The per-run theme is not a second palette
copy, so a bundled, generated, or external theme all reach the same layout.

A palette is a complete theme that loads the entry point:

```rasi
@theme "hyprltm-net"
```

Naming the entry point keeps the LTMNight values underneath, so a palette overrides
only the tokens it lists. `@theme` discards what was parsed before it, so an
override comes after it; `@import` parses a second file and discards nothing.

The seven surface tokens are `window-frame`, `search-field`, `search-field-text`,
`selected-row`, `selected-row-text`, `scrollbar-track`, and `scrollbar-handle`. A
palette may omit tokens and keep the LTMNight value; a missing token never renders
black.

- Adding a token means the layout, the default palette, the producer inputs, the
  README token table, and a CHANGELOG line.
- Producer inputs sit where their tool reads them: wallust and Omarchy in
  `themes/producers/`, matugen beside the palettes as the `.template`; setup copies
  each to its tool path.
- A palette is named `ltm<name>` because that is the `ROFI_THEME_NAME` value;
  structural files keep the `hyprltm-` prefix.
- Renaming a shipped theme needs no migration: setup removes a file the manifest
  records and the checksum confirms, and keeps an edited file.
- The bundled themes use JetBrainsMono Nerd Font. The installer adds
  `ttf-jetbrains-mono-nerd` on Arch; elsewhere install a covering Nerd Font
  manually. Bundling a font is a future 0.6.1+ change, not part of this release.
- Visibility is the theme rule: every menu state must be visible in every palette
  at 12px; text and icons must remain legible against their surface; the selected
  row must be distinguishable; the match cue is bold underline. Do not add numeric
  contrast targets, WCAG claims, or forced measuring compromises unless an audit is
  requested.
- Producer inputs use only documented variables and leave alpha to the menu:
  `ROFI_THEME_OPACITY` 1 through 99 applies one `rgba()` override; 100 disables it.
- The installer globs `modules/*.sh` and `themes/*.rasi`, so a new module or theme
  needs no `setup.sh` edit. A new top-level file does.

## Branches and commits

`stable` and `beta` are long-lived. `beta` carries the current 0.x line; `stable`
is the previous release line. Work happens on a topic branch named `feat/<topic>`,
`fix/<topic>`, or `chore/<topic>`.

A release tag (`vX.Y.Z`) is created on `stable` after promotion, never on `beta`.

A commit subject is `<type>(<scope>): <summary>`. The summary is imperative,
completes "This commit will...", and stays under 72 characters. One intent per
commit; the body explains the problem, the constraint, and what changes for users
or maintainers.

## Changelog and docs

A user-visible change gets a line under the current release heading, for example
`## [v0.6.0] - 2026-12-09`. Present tense, colon for the explanation.

The version lives in the `# Version:` line of `hyprltm-net.sh`, and `--version`
reads it. A release heading carries its date, and the README badge matches that
release.

## What a change does not do

- A new runtime dependency with no fallback and no README mention.
- Anything that needs root at runtime.
- An undeclared write into another tool's directory, including `~/.config/rofi`.
  The manifest-recorded Omarchy and Wallust producer inputs are the exceptions.
- A theme that adds a second font dependency; the bundled themes keep the font
  arrangement described above.
- Hiding an `nmcli` exit status, or reporting success before the state is read back.

## License

HyprLTM-Net is GPL-3.0. By contributing you agree that your work ships under the
same license.
