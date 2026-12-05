# Contributing

HyprLTM-Net is a Bash program, a set of rofi themes, and a test suite. There is
no build step: the files in the repository are the program. This guide covers how
to run a checkout, what has to pass before a change lands, and the rules that are
not visible from reading the code.

## Run a checkout

Requirements:

- bash 4.3 or newer, for `local -n`
- rofi 2.0
- NetworkManager and `nmcli`
- `qrencode` for Wi-Fi QR codes, `dnsmasq` for the hotspot
- `git` and `jq`, which the tests call directly
- ShellCheck, for the lint pass

```bash
git clone https://github.com/hyprltm/hyprltm-net.git
cd hyprltm-net
bash hyprltm-net.sh
```

Develop against the checkout. To install that checkout explicitly, run
`bash setup.sh --checkout`. `setup.sh` installs a copy under
`~/.local/share/hyprltm-net`, and a later install replaces that copy, so an edit made
there is not the code you are testing.

`ROFI_THEME_NAME` and `ROFI_NETWORK_MANAGER_THEME` override the palette for one
launch, which is how a theme change is tested without touching the config.

## The gate

```bash
for script in hyprltm-net.sh modules/*.sh setup.sh uninstall.sh scripts/*.sh tests/lib.sh tests/run-all.sh tests/test-*.sh; do
    bash -n "$script"
done
find tests/stubs -type f -print0 | xargs -0 -r -n1 bash -n
shellcheck hyprltm-net.sh modules/*.sh setup.sh uninstall.sh scripts/*.sh
bash tests/run-all.sh
```

These commands run on every push and pull request, in that order. The tests are
not linted on purpose: they stub the tools they exercise and assert constant
conditions, so ShellCheck's findings there are noise. A green local run is the
same check CI makes.

## Write a test

A domain file is named `tests/test-<domain>.sh`. It sources `tests/lib.sh`,
declares its case IDs with `test_domain_declare`, defines one
`test_case_<id>()` function per case, and calls `test_domain_run "$@"`. The runner
discovers every `tests/test-*.sh` file, so a new domain needs no registration.

- Use lowercase hyphenated case IDs. The harness converts hyphens to underscores
  when it dispatches the case function.
- Keep each behavior in its own case. The harness launches every case in
  a fresh Bash process with a private workspace, environment, PATH, traps, and
  counters.
- Put every external tool on an explicit stub path (`nmcli`, `rofi`, `qrencode`,
  `hyprctl`, the package managers) and assert on what the stub recorded.
- Use the assertion helpers in `tests/lib.sh`. They preserve the difference
  between exact equality, line substring matching, whole-text matching, byte
  comparison, path and symlink state, and status checks.
- Write only inside `$TEST_WORK`. The harness removes case workspaces and tracks
  background PIDs with `test_track_pid`.
- A case that `source`s `modules/core.sh` into its own shell must call
  `test_rearm_cleanup` afterward. `core.sh` installs its own EXIT, INT, and TERM
  traps.
- Do not maintain manual pass/fail counters or print a final summary. The harness
  records both and forwards the complete trace of a failing case.
- Test the failure path as well: a missing tool, a rejected command, an empty
  result. Most defects in this repository lived there.

## Code

- State the contract above a function that has one, in the form already used
  throughout: `# Usage: nmcli_store_secret <uuid> <setting.property> <secret> [identity]`.
- Declare every function variable `local`. The entry script sets `set -o pipefail`
  and not `set -u`, so an unset variable expands to an empty string: a guard is
  written out rather than relying on the shell to abort. The tests run with
  `set -u`, which is why they catch the unguarded read that the app would survive.
- Quote every expansion. Prefer `printf` over `echo` for anything that is data.
- No `eval`. If a value has to reach a command, pass it as an argument.
- Data from outside (an SSID, a profile name, `nmcli` output, a VPN file) is
  never spliced into `-theme-str`, theme source, or a format string. Pass it as
  escaped `-mesg` data or a `dmenu` row and let `display_menu` quote it.
- A comment explains the decision, not the statement. A comment that restates
  the next line is removed in review.
- Read a stored secret only through `nmcli_read_stored_secret`, and pass the
  secret's flags property as the third argument. The flags are unprivileged and
  say whether the daemon holds a copy at all; the value read is privileged and
  can come back empty either because nothing is stored or because the session
  was refused. That function is the only place that tells those apart, and
  `tests/test-secrets.sh` fails if another `nmcli -s` call appears.

## Text and translations

Every user-facing string comes from a `tr_*` key. The 19 files under
`modules/i18n/` are data, not code, and `en.lang` loads first, so a key missing
from another locale falls back to English instead of printing the key name.

- Add the key to `en.lang` and to every other locale in the same change.
- A duplicate `tr_*` key is rejected: the loader names the second line and rejects
  the whole file. A malformed non-English locale falls back to English instead of
  running with a partial language. Keep one definition per key, and let the
  key-parity check catch a missing or extra key.
- A prompt is plain text. `display_menu` takes the context icon as its third
  argument and is the only place an icon is added, so never bake an icon into a
  prompt string.
- Every form-1 selection list supplies exactly one context icon, including a
  destructive confirmation, which uses `icon_warning`. Forms 3 and 5 are text
  entry and form 4 draws its question as a message, so those stay bare.
- Every UI glyph is an `icon_*` key with a default in `core.sh` and an entry in
  `hyprltm-net.conf.example`. The password mask bullet is a mask, not an icon.

## Themes

Three files split the contract. `hyprltm-net-layout.rasi` paints every widget
block and names no color. `ltmnight.rasi` supplies the default palette in one
global block and imports `hyprltm-net-layout.rasi` at the end, so selecting it
paints the whole menu. `hyprltm-net.rasi` is the one-line entry point that
resolves to `ltmnight.rasi`.

A palette is a complete theme that loads the entry point:

```rasi
@theme "hyprltm-net"
```

Naming the entry point rather than `hyprltm-net-layout` keeps the LTMNight
values underneath, so a palette overrides only the tokens it lists. The two
directives are not interchangeable: `@theme` discards what was parsed before it,
so an override must come after it, while `@import` parses a second file and
discards nothing, which is why the fragment uses it and the palettes do not.

The seven surface tokens are `window-frame`, `search-field`, `search-field-text`,
`selected-row`, `selected-row-text`, `scrollbar-track`, and `scrollbar-handle`. A
palette may paint only some of them: whatever it omits keeps the LTMNight value,
so a partial palette is valid and a missing token never renders black.

- Adding a token means the layout, the default palette, all three producer
  inputs, the README token table, and a CHANGELOG line.
- A producer input sits where its tool reads it. wallust and Omarchy read from
  their own config directories, so theirs live in `themes/producers/` and setup
  copies each to a tool path. Matugen writes to an `output_path`, so its input
  stays beside the palettes as `themes/hyprltm-net-dynamic.rasi.template`, and
  the `themes/*.rasi.template` glob installs it into the theme directory.
- A file name states its kind: a palette is `ltm<name>` because that is the
  value a user puts in `ROFI_THEME_NAME`, and the two structural files keep the
  `hyprltm-` prefix, so one glance separates what a user selects from what a
  palette loads.
- Renaming a shipped theme needs no migration step. setup reads the previous
  manifest, removes a file this release no longer ships while it still matches
  the checksum recorded for it, and keeps one the user edited.
- Contrast is measured, not eyeballed: 4.5:1 for text and 3:1 for a non-text
  indicator, each against the surface it is actually drawn on. The selected-fill
  and Wallust 12px values are measured and documented in the README, not targets
  for new palettes. A palette change states the measured pairs in its CHANGELOG
  line, as the existing entries do.
- A producer input uses only variables and filters its tool documents, and it
  leaves alpha to the menu: `ROFI_THEME_OPACITY` values 1 through 99 apply one
  `rgba()` override, while 100 disables that generated override. Omarchy resolves
  `muted` and `selection` to the same `color8`, so pointing both the track and the
  handle at a gray measures 1.00:1.
- The installer globs `modules/*.sh` and `themes/*.rasi`, so a new module or
  theme file needs no `setup.sh` edit. A new top-level file does.

## Branches and commits

`stable` and `beta` are the long-lived branches. Work happens on a topic branch
named `feat/<topic>`, `fix/<topic>`, or `chore/<topic>`.

A commit subject is imperative, sentence case, and carries no `type:` prefix. The
colon introduces the reason, not a category:

```
Keep the menu themed when a palette name resolves to nothing
Map rofi custom keys at 10 + (N - 1): the first -kb-custom key returns 10, so ...
```

One logical change per commit. The body names the failure, the fix, and the test
that proves it.

## Changelog and docs

A change a user can observe gets a line under the current release's heading,
for example `## [v0.6.0] - 2026-12-05`. Present tense, colon for the explanation:

```
- The search field loses its bottom rule: the 2px border measured 1.00:1 against the band
```

The version lives in one place, the `# Version:` line of `hyprltm-net.sh`, and
`--version` reads it from there. A release heading carries its date, and the
README badge matches that release.

## What a change does not do

These requests are declined, so they are worth knowing before the patch is
written:

- A new runtime dependency with no fallback and no README mention.
- Anything that needs root at runtime.
- An undeclared write into another tool's directory, including `~/.config/rofi`.
  The manifest-recorded Omarchy and Wallust producer inputs are the only
  exceptions inside another tool's configuration directory.
- A theme that adds a second font dependency. The bundled palettes already use
  JetBrainsMono Nerd Font, which the installer adds automatically only on Arch;
  elsewhere, install a covering Nerd Font manually. A contributed theme must
  reuse that family or a font the app already requires.
- Hiding an `nmcli` exit status, or reporting success before the state is read
  back.

## License

HyprLTM-Net is GPL-3.0. By contributing you agree that your work ships under the
same license.
