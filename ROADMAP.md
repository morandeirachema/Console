# Roadmap — hardening for production sysadmin / DevOps / PAM use

This repo started as a personal desktop shell. This file tracks what was done to
make it safe and pleasant on servers and privileged workstations, and what's
still worth doing. Priority: **P1 = do next**, P2 = nice, P3 = later.

## ✅ Done (this pass)

- **compinit `-C` → `-i`** — no longer bypasses the insecure-completion-dir
  security check (completion-injection / privesc risk on shared hosts).
- **`~/.zshrc.local` is only sourced if owned by you** — blocks another account
  from planting a file that runs in your shell.
- **git-delta via `include.path`, not global-key overwrites** — additive and
  revertible; never rewrites an admin's existing `~/.gitconfig`.
- **Prefer signed packages over `curl | sh`** — starship/zoxide install from the
  distro/brew package first; the piped installer is only a labelled fallback.
- **Prompt tells you WHERE you are** — `user@host` shows over SSH (root in red),
  and Kubernetes context + AWS profile/region show when set. Prevents
  "ran it on the wrong box / wrong cluster / wrong account".
- **`--server`** flag skips the Nerd Font and every terminal config on headless boxes
  (WSL does the same automatically).
- **Cross-platform** installer (Linux apt/dnf/pacman/zypper + macOS Homebrew).
- **CI** — GitHub Actions: shellcheck + `bash -n`/`zsh -n` + toml/gitconfig/lua
  validation, and a smoke test that runs `./install.sh --minimal` in
  ubuntu/fedora/arch containers.
- **Supply-chain: verify downloads** — lazygit & neovim release binaries are now
  SHA256-checked against their published checksums before install; refuse on
  mismatch. `ZINIT_PIN` env var pins zinit to a commit/tag for reproducible builds.
- **Fixed** a latent bug (found by CI): `.zshrc` left `$?=1` with no
  `~/.zshrc.local`, which showed a false error on the first prompt.
- **`--offline` mode** — skips every internet fetch (curl installers, release
  binaries, font); packages come from your mirror.
- **Secrets hygiene** — `SECURITY.md` documents history/secret handling; `GPG_TTY`
  is set for signing; `zsh/zshrc.local.example` is a starter template; ssh-agent
  is left to the platform with an opt-in snippet.

## ✅ Done (P2 batch)

- **tmux config** (`tmux/tmux.conf`, symlinked) — mouse, vi copy, cwd-preserving
  splits, Catppuccin status bar matching the prompt.
- **`jq` / `yq`**, **direnv** (hooked in `.zshrc`), **carapace** (guarded
  completion hook) — added to the installer's extras.
- **Air-gapped plugin vendoring** — `scripts/vendor-plugins.sh` pre-seeds zinit +
  all plugins so `--offline` needs zero network on first launch.
- **XDG layout** — opt-in `--xdg` puts `.zshrc` under `ZDOTDIR=~/.config/zsh`.
- **Gate-able prompt** — `kubernetes`/`aws` segments ship with commented
  `detect_*` filters to scope them to infra dirs.

## ✅ Done (P1 — deeper pinning, 2026-12)

- **`pins.lock`** pins everything Console fetches from GitHub: the release tag of every downloaded tool
  (lazygit, atuin, sesh, superfile, fzf, carapace, fabric, neovim, tree-sitter, starship, zoxide) and the
  Nerd Font, and the exact commit of zinit, the six zsh plugins (`ver` ices) and the three tmux plugins.
  `scripts/update-pins.sh` refreshes it (`--check` reports drift); `vendor-plugins.sh` bundles the pinned
  commits; the invariants check proves every fetch is covered. Pushes test the pins, the weekly run tests
  upstream `latest`.
- Distro and Homebrew packages are deliberately not pinned here: their versions are fixed by the distro
  release you run, and `--offline` with your own mirror is the byte-reproducible path for them.

## ✅ Done (P3 batch)

- **Audit log** — `install.sh` records every step to
  `~/.local/state/console/install-<ts>.log` for change-management/review.
- **`uninstall.sh`** — reverses only the symlinks that point into this repo and
  the git-delta include; never touches real files or packages.
- **1Password / Vault SSH-agent** — documented in `SECURITY.md` (point
  `SSH_AUTH_SOCK` at the external agent; keys stay in the vault/HSM).
- **Per-host profiles** — `~/.zshrc.local` hook + `zshrc.local.example` show a
  prod-vs-staging prompt-accent pattern.

## ✅ Done (video-ideas P1 batch)

Ideas taken from three Mischa van den Burg videos (see
[`IDEAS-FROM-VIDEOS.md`](IDEAS-FROM-VIDEOS.md)):

- **tmux-sessionizer** — fzf-jumps to a project as a tmux session
  (`scripts/tmux-sessionizer.sh`, on `PATH`; roots via `TMUX_SESSIONIZER_PATHS`).
  Since 2026-10 `prefix f` runs `sesh-picker`, which falls back to this script.
- **fabric** — AI patterns as Unix filters; SHA256-verified release installer +
  `--no-fabric` gate; keys stay in `~/.zshrc.local` (`fab`/`fsum`/`fexplain`/`ytsum`).
- **pass** — GPG-encrypted password store (`pw`/`pwc`/`passf`); documented in `SECURITY.md`.
- **Deeper fzf previews** — bat for files, eza-tree for dirs in Ctrl-T / Alt-C /
  fzf-tab, `Ctrl-/` toggles the preview. Uses colon preview-window syntax so it
  never errors on old fzf (< 0.28), verified against fzf 0.24 / 0.29 / 0.67.
- **CI now covers the extras path** — a non-minimal `extras` job installs
  pass/fabric/tmux-sessionizer and the terminal presets on Ubuntu/Fedora/Arch and
  asserts them via `scripts/ci-extras-check.sh` (fabric + ghostty binaries are soft checks).
- **Alacritty** (P2) — `alacritty/alacritty.toml`, Catppuccin Mocha + JetBrainsMono
  Nerd Font, symlinked. Was installed by default until 2026-10; now link-only (Ghostty
  is the installed terminal), skipped by `--server`/`--no-alacritty`.

## ✅ Done (hardening pass)

- **CI now tests reversibility** — the `extras` job runs `./uninstall.sh` and
  asserts (via `scripts/ci-uninstall-check.sh`) that every symlink is gone, on
  Ubuntu/Fedora/Arch. Protects the "reversible" guarantee against regressions.
- **Authenticated GitHub API** — the release-binary version lookups
  (lazygit, carapace, fabric, neovim, tree-sitter, atuin, sesh, superfile)
  use `GITHUB_TOKEN`/`GH_TOKEN` when present to avoid the
  anonymous rate limit; CI passes a least-privilege (`contents: read`) token.
- **`--dry-run`** — prints every package/symlink/change a run would make and
  touches nothing (verified: zero filesystem writes in an isolated `$HOME`).
- **`--doctor`** — health check for tools, symlinks (→ repo), Nerd Font, and the
  git-delta include; side-effect-free (routes nvim's state to a throwaway dir).
  Later fixed a `grep -q`/SIGPIPE-under-`pipefail` false-negative in the font check
  (also in the install-decision) — use `grep -c`; and made bat/fd report once
  (Debian names them batcat/fdfind).
- **kitty config** — `kitty/kitty.conf` (Catppuccin Mocha + JetBrainsMono Nerd Font,
  matching Alacritty), linked whether or not kitty is installed; `--no-kitty` to skip.

## ✅ Done (bootstrap pass)

- **`bootstrap.sh`** — closes the chicken-and-egg where `install.sh` installs `git`
  but you need `git` to clone the repo that holds `install.sh`. POSIX `sh` (runs
  before bash is guaranteed), installs git/curl/bash via the detected package
  manager, clones, then hands off. Download-then-run, not `curl | sh`; refuses to
  clobber a non-git directory; `--dry-run`, `--no-install`, `--dir`, `--repo`.
  CI proves it on **git-less** ubuntu/fedora/arch images.

## ✅ Done (terminal pass, 2026-10)

- **atuin replaces fzf for Ctrl-R** — `atuin/config.toml`: fuzzy search, compact inline UI,
  `enter_accept = false` (Enter edits, never runs), secrets filter, leading-space lines
  never recorded, no update check or sync at startup (sync is opt-in). install.sh imports
  the existing zsh history once; Up/Down stay with history-substring-search; fzf keeps
  Ctrl-T / Alt-C and is the Ctrl-R fallback. Release binary with per-asset `.sha256`.
- **sesh behind `prefix f`** (chosen over tmuxinator/tmuxp/sessionx after a comparison —
  single Go binary, merges tmux sessions + zoxide dirs + `sesh/sesh.toml`, fzf-tmux popup).
  `scripts/sesh-picker.sh` holds the picker and falls back to `tmux-sessionizer` without
  sesh; `proj` runs it from the shell; `prefix S` = previous session. resurrect/continuum
  stay for reboot survival (sesh doesn't persist state).
- **superfile** (`spf`/`fm`) — Catppuccin Mocha, bat previews, zoxide jumps, cd-on-quit via
  a shell wrapper; config linked to XDG on Linux, `~/Library/Application Support` on macOS.
- **The prompt's Nerd Font glyphs were missing since day one** — every BMP private-use glyph
  in `starship.toml` (pill caps, folder, branch, OS, lang, docker, aws, clock) had been
  stripped to `""`; restored all 56 (README sample too).
- **`MANUAL.md`** with real screenshots (`docs/screenshots/`, captured headless via
  tmux → ANSI → HTML → Chrome, see CLAUDE.md) and **`CHANGELOG.md`**; repo renamed
  `zsh` → `console`.
- **WSL support** — install.sh detects WSL, skips the Linux font and terminal presets,
  installs a Windows Terminal fragment (`windows-terminal/console.json`: Catppuccin scheme
  and a "console (WSL)" profile with the Nerd Font); WSL-only `open`/`pbcopy`/`pbpaste`/`winhome`.
- **Review pass after the terminal work** (two independent reviews): `~/.local/bin` on
  install.sh's own PATH (release fallbacks were invisible to the same run and to CI);
  `atuin import zsh` instead of `auto` (install runs from bash); `--disable-ai` for atuin;
  every config link honours `XDG_CONFIG_HOME`; `uninstall.sh` removes the `--xdg`
  ZDOTDIR line; Nerd Font zip SHA256-verified; `pacman -Syu --needed` (no partial
  upgrades); `Ctrl-→`/`Ctrl-←` bound; `prefix f` guarded when the picker is missing;
  sesh-picker explains a missing fzf and works without fzf-tmux; docs corrected
  (`--minimal`/`--server` wording, superfile keys, atuin Tab, ZINIT_PIN location).

- **Ghostty is the default terminal** — `ghostty/config` (Catppuccin Mocha + JetBrainsMono
  Nerd Font, explicit palette so it stays byte-identical to the Alacritty/kitty presets),
  installed on desktops (brew cask on macOS, `pkg_install` on Arch/Fedora, a labelled
  `warn` → ghostty.org/download where there is no official package) and symlinked to
  `~/.config/ghostty/config`; `--no-ghostty` / `--server` skip it. The config enables the
  `ssh-terminfo` + `ssh-env` shell-integration features so `TERM=xterm-ghostty` doesn't
  break `clear`/tmux/less on servers lacking the terminfo. **Alacritty is now link-only**
  (like kitty) so install.sh installs a single GUI terminal. Covered by snapshot, `--doctor`,
  `uninstall.sh`, both CI check scripts, and a `key = value` lint in CI (full
  `ghostty +validate-config` only where the binary exists).

## ✅ Done (review pass, 2026-09)

- **zinit clone failure degrades gracefully** — an offline box used to print
  `command not found: zinit`, get no completion at all, and retry the clone on every
  startup. Now plain `compinit -i` takes over and a `.clone-failed` marker stops the
  retries (`--doctor` reports it with the retry command).
- **`--help`** prints only the usage header, not every internal comment.
- **CI on macOS** — a `macos-latest` job runs the zero-writes dry-run/doctor check and
  a real `--minimal` brew install.
- **markdownlint in CI** — pinned `markdownlint-cli2`, same config as the editor.
- **`nas-sync`** is now covered by the pre-install snapshot and `--doctor`.
- **`--doctor` separates optional items** (kitty, alacritty, `~/.zshrc.local`,
  fc-list on macOS) so the issue count only counts real problems.
- **tree-sitter CLI is SHA256-verified** against the GitHub API's per-asset `digest`
  — every release binary is now checked.
- **Older fzf on Fedora/RHEL/Arch** gets its key bindings (distro paths added).

## ✅ Done (install-diagnostics pass, 2026-11)

Started from a Mac where Ghostty had to be installed by hand and the audit log could not say why.

- **The audit log is diagnostic** — package-manager and cask commands are logged with their output
  and exit code (`logged` in install.sh), not just the step title.
- **Results are verified** — the Ghostty step checks that the terminal is really there afterwards.
- **Warnings are replayed at the end** of the run, and a missing package manager is reported up front.
- **CI runs the non-minimal macOS path** (`macos-extras`): brew casks, `Ghostty.app` as a hard check,
  full `ghostty +validate-config`.

## ✅ Done (gap pass, 2026-12)

Closed every item of the 2026-11 audit's *Open gaps*; the new CI legs found three real bugs on the way.

- **Invariants are enforced** — `scripts/ci-invariants-check.py` (lint job): Catppuccin hexes, font family
  and size identical across Ghostty/Alacritty/kitty/Windows Terminal; Ghostty `ssh-terminfo`; atuin
  `enter_accept`/`auto_sync`/`update_check` false; starship glyphs and safety segments; `compinit -i`, the
  `-O` guard, atuin-after-fzf; `$CFG` in link lines; every JSON/YAML file parses; `kitty.conf` shape.
- **CI coverage** — weekly scheduled run; a `nvim` job (release fallback + pinned plugins); Debian in smoke
  and extras, openSUSE in extras, an arm64 Ubuntu extras leg; a simulated-WSL job (fake `/proc/version`
  and interop stubs) that asserts the fragment, the skipped font/terminals and the WSL helpers.
- **Bugs it surfaced** — neovim stopped publishing `.sha256sum` files, so the Linux fallback refused every
  install (now verified against GitHub's asset digest); lazy.nvim's startup install ignored
  `lazy-lock.json` and rewrote it, so new machines got unpinned plugins (install.sh now installs them
  pinned); Debian/Ubuntu's tree-sitter 0.20.x counted as installed though nvim-treesitter needs
  >= 0.26.1. Shellcheck is pinned to v0.12.0, whose SC2337 found five `cmd | grep -q` pipefail races.
- **Hardening found on the way** — starship and zoxide install from SHA256-verified releases instead
  of `curl | sh` (the last piped fallback, for a CPU with no release build, went in 0.2.3 and is now a
  warning); openSUSE's minimal image lacked `find` and `awk`, so release helpers (superfile) failed
  there — install.sh now installs whichever base tool is missing; Fedora dropped `tealdeer`, so its
  `tldr` package is the fallback.
- **Repo hygiene** — MIT LICENSE; the first tag and release (`0.1.1`); Dependabot for the SHA-pinned
  actions, with markdownlint moved to its SHA-pinned action so it is covered too.
- Not reachable from CI: a real WSL kernel and Windows Terminal itself (the simulation stops at the
  interop boundary).

## Future ideas

- **All video-idea P1/P2 items are done** (see [`IDEAS-FROM-VIDEOS.md`](IDEAS-FROM-VIDEOS.md)):
  fabric · pass · tmux-sessionizer · fzf previews · Alacritty · SSH port-forward
  helpers · **NAS sync** (`nas-sync` rsyncs `~/backup` + the `pass` store to a
  configurable `NAS_DEST`; SMB-mount recipe in `zshrc.local.example`).
