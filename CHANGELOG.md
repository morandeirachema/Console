# Changelog

All notable changes to **Console**. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
machines apply the repo with `git pull`, so entries are grouped by the day they landed on `main`, and a day
that was tagged as a release carries its version (the first tag is `0.1.1`). Newest first.

## Unreleased

### Fixed

- `prefix f` did nothing on tmux < 3.2 (RHEL 8), which has no popups: the project picker now opens in a window
  there. The `old-tmux` CI job runs it.
- fzf was never installed where the distro has no package for it (RHEL 8): the release fallback only replaced an
  fzf that was too old. It now also covers a missing one.

## 0.2.3 — 2026-12-23

Run `git pull && ./install.sh`, then reload tmux (`prefix r`, or restart it) to get session persistence.

### Changed

- **A re-run updates release binaries and tmux plugins to `pins.lock`.** install.sh skipped any tool already
  present, so a new pin never reached an installed machine, though the README said it did. Tools in
  `~/.local/bin` older than their pin are updated (never downgraded, and nothing installed elsewhere is
  touched), and `--doctor` reports them.
- One verified download path (`gh_release_fetch`/`gh_release_install`) replaces 11 near-copies. The piped
  starship and zoxide installers are gone: a CPU with no release build gets a warning instead.
- Arch: one `pacman -Syu` per run, then `pacman -S --needed`, instead of a full upgrade per package.
- `vendor-plugins.sh` also bundles the tmux plugins. `--doctor` also checks tldr, rsync, the tmux plugins and
  the WSL fragment.
- CI runs the tmux config on a real tmux 2.7 (AlmaLinux 8, the `old-tmux` job).

### Fixed

- **The documented restore recipe could copy `/` into your home.** `ls -1dt` fails under the shipped `ls` → `eza`
  alias, which left `$b` empty and turned the last step into `cp -a "/." ~/`. It now avoids the alias and stops
  when no backup is found.
- The restore recipe and `uninstall.sh` pointed at the newest backup, which after a second run holds only
  `~/.gitconfig`; both now pick the newest one with a `.zshrc`.
- `please` broke on quotes, pipes and redirects; it now runs the whole line in a root shell.
- `--doctor --minimal` always failed after a clean minimal install (nvim, tree-sitter, the delta include).
- tmux < 3.1 (RHEL 8) never read the config: `~/.tmux.conf` is linked there, and one that shadows ours on newer
  tmux is reported. `prefix r` honours `XDG_CONFIG_HOME`.
- Up/Down history search in application cursor mode (Debian/Ubuntu).
- `uninstall.sh` removes the WSL Windows Terminal fragment, and finds the git-delta include when the clone path
  has regex characters or a symlinked directory.
- **tmux session persistence never loaded.** tpm looks for plugins next to the config
  (`~/.config/tmux/plugins/`), but install.sh clones them into `~/.tmux/plugins/`, so tpm ran and loaded
  nothing: no `prefix Ctrl-s` / `Ctrl-r`, no 15-minute auto-save. `tmux.conf` now sets
  `TMUX_PLUGIN_MANAGER_PATH`, and CI asserts that tmux-resurrect loads.
- `scripts/update-pins.sh` aborted on the first failed lookup (rate limit, network) and left a temp file;
  it now keeps that pin and carries on, as its message always said, and `--check` exits 0.
- `--xdg` skipped its `ZDOTDIR` line when `~/.zshenv` contained the text `ZDOTDIR=` anywhere (a comment,
  another value), so zsh never read the linked `.zshrc`. It now looks for its own line, and warns when it
  overrides a different `ZDOTDIR`.

## 0.2.2 — 2026-12-14

Nothing to re-run: installed machines pick this up with `git pull`. It changes what `install.sh` reports
when a GitHub release lookup fails, and how CI runs.

### Fixed

- **A release-binary fallback failed silently when the GitHub API refused the lookup.** The version
  lookup saved GitHub's error reply (a rate limit, or a 404 for a bad pin) as if it were the release, found
  no tag, and gave up with only "starship install failed". All 11 `install_*_release` helpers now print the
  cause, and for a rate limit they say to set `GITHUB_TOKEN`; `scripts/ci-checksum-check.sh` asserts it.
- **CI's Fedora smoke leg failed at random** (3 of 5 runs, including both release tags): Fedora has no
  starship package, so that leg always takes the release fallback, and the smoke job made its API calls
  unauthenticated from a shared runner IP. The smoke containers now get `GITHUB_TOKEN`, like the other jobs.

## 0.2.1 — 2026-12-14

**Upgrading from an earlier version: run `git pull && ./install.sh` on every machine.** The re-run prunes
secret-looking lines that older installers imported into atuin, and puts atuin back on the repo config.

### Fixed

- **atuin 18.28+ ignored the repo config.** It reads `~/.atuin/config.toml` before `~/.config/atuin/`, and
  writes a default there with `enter_accept = true` (Enter runs the picked command) if it runs before
  install.sh. install.sh now links the config at both places (the default is backed up), and doctor,
  uninstall and CI know the new path; CI asserts that the config atuin reports is the repo's.
- **History imported by an installer before 0.2.0 was never pruned**, and re-runs skipped it for good:
  install.sh now prunes an existing atuin history once (marker `~/.local/state/console/atuin-pruned`) and
  after every import attempt, including a partial one; `--doctor` flags a history that hasn't been pruned.
  The history DB is found in atuin's new `~/.atuin/data` too (install.sh looked only at the XDG path, so
  it re-imported on every run), and "empty" now means no history rather than an empty file.
- MANUAL §5.4 said `atuin import zsh` repeats the installer's import; it now adds `atuin history prune`.
- `scripts/screenshots.sh` isolation: the demo runs in an empty environment plus a whitelist (your
  `HISTFILE`, `ATUIN_*` or `_ZO_DATA_DIR` could point it at your own history); setup runs with
  `--no-nvim --no-font` and with `sudo`/package managers replaced by stand-ins that refuse (no system-wide
  install or brew upgrade); the nvim data dir is no longer borrowed; `/tmp/console-demo` is created with a
  plain `mkdir` (no planted symlink); the before/after check covers links in `~/.config`, the nvim data dir
  and the dotfiles, not just `~/.local/bin`.

## 0.2.0 — 2026-12-13

### Added

- **MIT license** (`LICENSE`), with a README badge.
- install.sh installs the LazyVim plugins itself, **at the commits pinned in `nvim/lazy-lock.json`**
  (once, on a machine that has none yet; skipped by `--offline`).
- CI: `scripts/ci-invariants-check.py` enforces what the docs promise: identical Catppuccin hexes, font
  and size across Ghostty/Alacritty/kitty/Windows Terminal; Ghostty's `ssh-terminfo`; atuin's
  `enter_accept`/`auto_sync`/`update_check` off; the starship glyphs and safety segments; `compinit -i`,
  the `~/.zshrc.local` ownership guard and atuin-after-fzf; `$CFG` in link lines; every JSON/YAML parses.
- CI: a `nvim` job (Neovim + tree-sitter release fallbacks, every plugin at its locked commit, LazyVim
  loads), a simulated-WSL job (fake `/proc/version` + Windows interop stubs: the Windows Terminal
  fragment is installed, the Linux font and terminal presets are skipped, `winhome`/`pbcopy` exist),
  Debian in smoke and extras, openSUSE and an **arm64** Ubuntu leg in extras, and a weekly scheduled run.
- **`pins.lock`: everything fetched from GitHub is pinned** — the release tag of each downloaded tool
  (lazygit, atuin, sesh, superfile, fzf, carapace, fabric, neovim, tree-sitter, starship, zoxide) and of
  the Nerd Font, and the exact commit of zinit, every zsh plugin (zinit `ver` ice) and the tmux plugins.
  `scripts/update-pins.sh` refreshes it (`--check` reports drift); `vendor-plugins.sh` bundles the pinned
  commits and takes its plugin list from it; `CONSOLE_PINS=latest` opts out. Pushes test the pins, the
  weekly CI run tests upstream `latest`, and the invariants check fails if a fetch is not pinned.
- `scripts/screenshots.sh` regenerates `docs/screenshots/` the way CLAUDE.md always described (throw-away
  HOME, clone of HEAD, fresh atuin/zoxide history, headless tmux → HTML → Chrome); it was never in the
  repo. `doctor.png` and `dry-run.png` are regenerated with it — the old `dry-run.png` showed a private
  scratch path and the pre-0.2 output.
- starship and zoxide install from a **SHA256-verified GitHub release** when the distro has no package
  (Ubuntu has no starship), instead of their `curl | sh` installers, which remain only for a CPU with no
  release build.
- Dependabot keeps the SHA-pinned actions current; markdownlint now runs through its SHA-pinned action
  so it is covered too.

### Changed

- The project is called **Console** (capitalised) in the docs, the doctor header, install/uninstall
  messages and the Windows Terminal fragment ("Console (WSL)" profile, "Catppuccin Mocha (Console)"
  scheme). The GitHub repo was renamed to `Console`; GitHub resolves names case-insensitively, so
  existing clones, `bootstrap.sh` URLs and the badge keep working. Paths are unchanged
  (`~/code/console`, `~/.local/state/console`, `.pre-console.*` backups, the fragment folder).
  On WSL, re-running install.sh replaces the fragment; if Windows Terminal still lists the old
  lowercase "console (WSL)" profile afterwards, delete it in its Settings.

### Fixed

- **Neovim's Linux release fallback refused every install** ("could not fetch neovim checksums"):
  neovim no longer publishes `<asset>.sha256sum` files. The tarball is now verified against GitHub's
  per-asset SHA256 digest and downloaded by the tag from the same API response. Distros whose own
  nvim is older than 0.11.2 (Ubuntu 24.04, Debian) got no editor.
- **A new machine got unpinned plugins and a dirty checkout:** lazy.nvim's startup auto-install checks
  plugins out at their branch tips and rewrites `lazy-lock.json` (in the repo, through the symlink).
  install.sh now does the first install and restores the pins (see Added).
- **tree-sitter CLI too old for nvim-treesitter:** any `tree-sitter` counted as installed, so Debian/
  Ubuntu kept their 0.20.x package, which cannot build parsers (nvim-treesitter's `main` needs >= 0.26.1).
  An older CLI is now replaced by the verified release in `~/.local/bin`, and `--doctor` flags it.
- **openSUSE: release-binary installs failed** (superfile, and any helper parsing a checksum): the minimal
  image has no `find` and no `awk`. install.sh now installs whichever of tar/gzip/find/awk is missing —
  only those, since openSUSE's `busybox-gawk` conflicts with `gawk` and aborted the whole transaction.
- **Fedora: no `tldr`** — Fedora dropped the `tealdeer` package; its `tldr` package (the official
  client, same command) is now the fallback.
- **atuin: a good history import was reported as failed, and secrets were never pruned.** `atuin history
  prune` refuses to run without `$ATUIN_SESSION` (set only inside an interactive shell with atuin
  loaded); install.sh now gives it a session id and reports import and prune failures separately. CI's
  extras jobs now seed a history file and assert the import and the prune.
- `--dry-run` no longer announces a Nerd Font install when the font is already there, and `--doctor`
  finds the brew-installed font on macOS without `fc-list` (it used to say it could not verify it).
- Five `cmd | grep -q` checks (the git-delta include in install/uninstall, two CI assertions) could
  fail spuriously under `pipefail` when grep exits early (SC2337); they read from process substitution
  now. CI runs shellcheck v0.12.0 (pinned image) instead of Ubuntu's older package, which missed it.
- The offline checksum test now requires each release helper's own "checksum mismatch" refusal; before,
  a helper failing earlier for any reason (a missing function, a bad URL) also counted as a pass.
- `./uninstall.sh --dry-run` no longer prints "✓ removed git-delta include" after "would remove": an
  `a && b || c && d` chain ran the success message in a dry run. Nothing was ever changed; only the
  message was wrong.

## 0.1.1 — 2026-11-21

### Added

- The audit log records what the package steps actually did: every package-manager command and brew
  cask install is written to `~/.local/state/console/install-<ts>.log` with its output and exit code.
  It used to hold step titles only, so a step that ran but left nothing behind could not be diagnosed.
- The run ends with a recap of every warning (`N step(s) need attention`); they used to scroll past
  above a green "Done!".
- A machine with no package manager (a Mac without Homebrew, say) is told so up front instead of
  through a string of per-package warnings.
- CI: a non-minimal macOS job. The existing macOS job runs `--minimal`, which skips the whole extras
  block, so the Ghostty and Nerd Font casks were never executed. The new job asserts `Ghostty.app`
  exists after the install and runs the full `ghostty +validate-config`; the extras and uninstall
  checks know the macOS superfile path.

### Fixed

- The Ghostty step is judged by its result, not by the exit status alone: if the install command
  reports success and Ghostty is still missing, install.sh says so and points at the audit log.
- A fresh machine with no shell history no longer gets an "atuin import failed" warning: with nothing
  to import the step is skipped (the new recap made the false alarm obvious on CI's macOS runner).
- CI: the Arch jobs prepare the container with `pacman -Syu`; `-Sy` alone is a partial upgrade and
  stopped resolving when Arch moved to OpenSSL 4.

## 2026-10-19

### Added

- **WSL support**: install.sh detects WSL, skips the Linux font download and the terminal presets, and
  installs a Windows Terminal fragment (`windows-terminal/console.json`) with the Catppuccin scheme and a
  "console (WSL)" profile using the Nerd Font. WSL-only `open`, `pbcopy`, `pbpaste` and `winhome` helpers.
  README and MANUAL gained a Windows section.
- `Ctrl-→` / `Ctrl-←` move by word (and accept one word of an autosuggestion); `Alt-F`/`Alt-B` already did.
- fzf older than 0.48 (Debian/Ubuntu's package) is replaced by a checksum-verified GitHub release on Linux:
  without `fzf --zsh`, minimal and container images that strip `/usr/share/doc` left `Ctrl-T`/`Alt-C` unbound.
- Older atuin builds that reject `--disable-ai` (Fedora's 18.12) fall back to a plain init instead of losing `Ctrl-R`.
- CI now proves more: an offline unit test that every release helper refuses a bad checksum
  (`scripts/ci-checksum-check.sh`); a real interactive-zsh check (zinit cloned, turbo plugins loaded,
  `Ctrl-T`/`Tab`/`Ctrl-R` bound, starship renders) replacing `zsh -ic exit`; a lifecycle check (second
  install idempotent, `--doctor` clean after install, tmux/sesh-picker wired, uninstall twice, delta
  include removed, README restore recipe); an `--xdg` leg; a truly offline leg (all connections
  refused); an openSUSE/zypper leg; checkouts pinned by SHA with `persist-credentials: false`.
- `--doctor` reports links that `--minimal`, `--server`, `--no-nvim`, `--no-ghostty`, `--no-alacritty` or `--no-kitty`
  legitimately skip as optional, so a trimmed install can still come out clean (CI asserts this after every install).
- `./uninstall.sh --dry-run` previews the undo. `./install.sh --doctor` now exits 1 when something needs
  fixing (and treats font/nvim/fabric as optional under `--no-font`/`--no-nvim`/`--no-fabric`), so CI and
  scripts can assert on it; CI checks that an empty HOME yields exit 1.
- **Option-as-Alt on macOS** in all three terminal presets (Ghostty, Alacritty, kitty): without it `Alt-C`,
  `Alt-F` and tmux's `Alt`+arrows typed accented characters on a Mac.

- **Ghostty** is the terminal `install.sh` installs on desktops (`ghostty/config`, Catppuccin Mocha +
  JetBrainsMono Nerd Font, `ssh-terminfo` so `TERM=xterm-ghostty` works on servers). `--no-ghostty` skips it.
- **atuin** replaces fzf for `Ctrl-R`: history in a SQLite database, fuzzy search, secrets filter, leading-space
  commands never recorded, `Enter` edits instead of running. `atuin/config.toml`; no network at startup; sync is opt-in.
  Existing zsh history is imported once by the installer. `h` opens the same search from the command line.
- **sesh** behind `prefix f` (and `proj` from the shell): one fuzzy list of running tmux sessions, zoxide
  directories and `sesh/sesh.toml` sessions, in a tmux popup. `scripts/sesh-picker.sh` falls back to the
  bundled `tmux-sessionizer` where sesh is absent. `prefix S` flips to the previous session.
- **superfile** (`spf` / `fm`): TUI file manager themed to match, `bat` previews, zoxide jumps, cd-on-quit.
  `superfile/config.toml` is linked to the XDG dir on Linux and `~/Library/Application Support` on macOS.
- `MANUAL.md`: the full reference with real screenshots (`docs/screenshots/`), and this `CHANGELOG.md`.
- Release-binary fallbacks with SHA256 verification for atuin, sesh and superfile, following the lazygit pattern.
- CI validates the new TOML files, lints `ghostty/config` as `key = value`, runs `ghostty +validate-config`
  where the binary exists, and parses every script under `scripts/`.

### Changed

- The GitHub repo was renamed from `zsh` to **`console`**; clone, bootstrap and badge URLs updated
  (old URLs redirect).
- **Alacritty is link-only** now, like kitty: its preset is still shipped and symlinked, but the installer no
  longer installs it. `--no-alacritty` means "don't link".
- `--doctor` reports ghostty, atuin, sesh and spf; the pre-install snapshot, `uninstall.sh` and the CI
  uninstall check cover every new symlink.
- Upgraded the stack on the maintainer's machine (starship 1.27, fzf 0.74, bat 0.26, ripgrep 15.2,
  delta 0.20, Neovim 0.12.6, tmux 3.8) and refreshed `nvim/lazy-lock.json`.

### Fixed

- Security audit: release downloads **fail closed** (a missing or incomplete checksum file now refuses
  the install instead of warning); `ZINIT_PIN` actually works (the pin is fetched into the shallow clone;
  failures are reported); backups under `~/backup/zsh` are created `700`/owner-only and a partial backup is
  discarded so `link()` never replaces a config it could not fully save; `~/.zshrc.local` is refused when
  group/world-writable; tmux-resurrect saves only program names, not arguments; the imported history is
  pruned with atuin's filters; `uninstall.sh` resolves the repo path physically so a symlinked clone is
  still recognised.
- Two independent review passes after the terminal work: install.sh now puts `~/.local/bin` on its own
  PATH (release-binary fallbacks were invisible to the same run and to the CI checks); the one-time history
  import uses `atuin import zsh` (the installer runs from bash, so `auto` imported the wrong shell); atuin's
  init runs with `--disable-ai` so `?` stays a plain key; every config symlink honours `XDG_CONFIG_HOME`;
  `uninstall.sh` removes the `--xdg` ZDOTDIR line from `~/.zshenv`; the Nerd Font zip is SHA256-verified;
  Arch installs use `pacman -Syu --needed` (no partial upgrades); `prefix f` shows a message instead of
  "returned 127" when the picker is missing; sesh-picker explains a missing fzf and works without fzf-tmux;
  `fzf --zsh` is executed once at startup instead of twice; `zshrc` alias follows `--xdg`.
- Docs corrected: `--minimal` keeps fzf/bat/fd/rg; `--server` skips all terminal configs; superfile's real
  key bindings; atuin `Tab` behaviour; `ZINIT_PIN` belongs in `~/.zshenv`; resurrect callout markdown; stale
  ROADMAP/IDEAS statements; a NAS address removed from the docs.
- **The prompt never showed its icons.** Every Basic-Multilingual-Plane Nerd Font glyph in
  `starship/starship.toml` (pill caps, folder, branch, OS, language, docker, aws, clock, hourglass icons)
  had been stripped since the first commit, leaving empty strings; only the two supplementary-plane
  glyphs survived. Restored all 56. The README's prompt sample had the same problem.
- Inside a git repo starship renders `repo_root_format` instead of `format`, and it had never been given the
  pill caps or the folder icon, so the directory pill was bare exactly where it is seen most. Now set explicitly.
- CI's Ghostty validation used `--config-file <path>` (unsupported); the flag only accepts `--config-file=<path>`.
- `lazygit/config.yml` migrated by lazygit itself from `git.paging` to the new `git.diffRenderers` schema
  (lazygit rewrites the file on launch; committing it keeps every machine on the current schema).

## 2026-09-29

### Added

- `--doctor` lists optional items (kitty, alacritty, `~/.zshrc.local`, fc-list on macOS) without counting them
  as problems.
- SHA256 verification for the tree-sitter CLI download.
- A macOS CI job (brew path, zero-write dry-run/doctor check, real `--minimal` install) and markdownlint
  enforcement on the docs.

### Fixed

- fzf key bindings are found on Fedora/RHEL and Arch, not only Debian/Ubuntu.
- The shell degrades gracefully when the zinit clone fails: plain `compinit -i`, a `.clone-failed` marker
  stops retries, `--doctor` reports it with the retry command.
- `--help` prints only the usage header.
- The `nas-sync` link is covered by the snapshot and `--doctor`.

## 2026-08-24

### Added

- `bootstrap.sh`: install git, clone, hand off to `install.sh` on a bare box.
- tree-sitter CLI install; Neovim floor raised to 0.11.2.
- markdownlint configuration (MD013 at 120, tables and code exempt).

### Changed

- LazyVim upgraded v14.14 → v16.0.0; nvim-treesitter pinned to `master`; `lazy-lock.json` refreshed.
- `actions/checkout` v4 → v7; CI smoke assertions can actually fail.

### Fixed

- Every markdownlint diagnostic, including two real README mistakes.
- `--doctor` checks the kitty config symlink.

## 2026-07-13

### Added

- kitty terminal preset (`kitty/kitty.conf`), linked whether or not kitty is installed.
- `nas-sync`: rsync `~/backup` and the `pass` store to a NAS or any rsync target; SMB mount recipe.
- SSH port-forwarding helpers `fwd`, `rfwd`, `socks`.
- The README rewritten as a beginner-first guide.

### Changed

- The consolidated pre-change backup moved to `~/backup/zsh/<timestamp>`.

### Fixed

- A false-negative font check caused by `grep -q` SIGPIPE under `pipefail`.

## 2026-07-12

### Added

- `--dry-run` (preview, zero writes) and `--doctor` (health check).
- A consolidated pre-change backup before every real run.
- Alacritty terminal preset (Catppuccin Mocha + Nerd Font).
- CI tests uninstall reversibility and authenticates GitHub API lookups.

## 2026-07-11

### Added

- fabric (AI patterns CLI), pass (GPG password store), tmux-sessionizer, richer fzf previews.
- tmux session persistence via tpm + resurrect + continuum (pane contents off for safety); system-clipboard
  copy over OSC 52; repeatable resize; Alt-arrow pane switching.
- `--offline` air-gapped mode; `--xdg` layout; `scripts/vendor-plugins.sh` for air-gapped plugin seeding.
- jq, yq, direnv, carapace; tmux config with a Catppuccin status bar; LazyVim infra language extras.
- `uninstall.sh`, an install audit log, notes on external ssh agents (1Password, Vault).
- carapace release fallback, checksum-verified.
- CI: non-minimal "extras" job (pass, fabric, tmux-sessionizer); shellcheck for every script.

### Changed

- README restructured: hero, badges, callouts, collapsible deep-dives.

### Fixed

- Portability for old fzf releases and macOS bash 3.2.

## 2026-07-10

### Added

- First release: zinit (turbo mode) + starship + fzf + zoxide + eza + bat, one-command `install.sh`.
- fd, ripgrep, git-delta, tealdeer, zsh-you-should-use, lazygit, Neovim/LazyVim (vendored config).
- Native macOS/Homebrew support (brew packages, font cask, OS-aware `ports` and `chsh`).
- Production hardening (`SECURITY.md`, `zshrc.local.example`, `GPG_TTY`, `compinit -i`, `ZINIT_PIN`,
  checksum-verified neovim/lazygit binaries).
- GitHub Actions: shellcheck, lint, multi-distro smoke test.
- Prompt: rounded pill segments, Catppuccin Mocha palette, right-aligned command duration and clock,
  auto-hiding empty segments.
- `CLAUDE.md` with the repo's working rules.

### Fixed

- `$?` was 1 on a fresh shell (false first-prompt error); exit code of `install.sh --minimal`.
