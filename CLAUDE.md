# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal **zsh dotfiles** repo, cloned onto multiple Linux machines. There is no build, no test
runner, and no application code — the "product" is shell configuration applied via symlinks. The stack
is zinit (plugins) + starship (prompt) + fzf + zoxide + eza/bat.

## Commands

```bash
./install.sh                 # apply config on this machine (idempotent — safe to re-run)
./install.sh --minimal       # zsh + plugins + prompt + fzf/bat/fd/rg; skips eza, the extras block, terminals, nvim, font
./install.sh --no-font       # skip the Nerd Font download
./install.sh --no-chsh       # don't change the default login shell
./install.sh --doctor        # health check; exit 1 when something needs fixing (CI asserts this)
./uninstall.sh --dry-run     # preview the undo
exec zsh                     # reload the shell after editing config

# Validate before committing (there are no unit tests — syntax-check instead):
zsh  -n zsh/.zshrc
zsh  -n zsh/aliases.zsh
bash -n install.sh
python3 -c "import tomllib; tomllib.load(open('starship/starship.toml','rb'))"   # TOML parses
python3 -I scripts/ci-invariants-check.py   # terminal palette/font parity, atuin, glyphs, security posture, JSON/YAML
bash scripts/ci-checksum-check.sh           # every release helper refuses a bad SHA256 and reports an API rate limit (offline)
```

Do **not** run bare `starship config` to validate the prompt — it opens `$EDITOR` and hangs a
non-interactive session. Use the `tomllib` check above, or `starship print-config`.

## How it fits together (the important part)

**Symlink model.** `install.sh` symlinks repo files into `$HOME`, it does not copy them:

- `zsh/.zshrc` → `~/.zshrc`
- `starship/starship.toml` → `~/.config/starship.toml`

Consequence: **after `install.sh` has run once, editing a file in this repo edits the live shell.**
There is no rebuild step — just `exec zsh`. When applying, install.sh moves any pre-existing real
`~/.zshrc` to `~/.zshrc.pre-console.<timestamp>` before linking.

**Self-location.** `zsh/.zshrc` finds its own repo directory at runtime with
`ZDOTREPO="${${(%):-%x}:A:h}"` (resolves the symlink) and sources `aliases.zsh` from there. Because of
this, **`aliases.zsh` must stay in `zsh/` next to `.zshrc`** — moving it breaks the source path.

**Plugins load via zinit TURBO mode (async).** zinit bootstraps by cloning itself into
`~/.local/share/zinit` on first launch, then plugins load *after* the first prompt via
`zinit wait lucid` — startup is instant, but autosuggestions/highlighting activate a few ms
in. Consequences that must be preserved when editing the plugin block:

- `compinit` runs **once**, inside the first turbo wave's `atinit` (`zicompinit; zicdreplay`).
  Do **not** add a synchronous `compinit`/`zinit cdreplay` too, or it runs twice.
  The one exception is the `else` branch taken when zinit is missing (clone failed/offline):
  it runs a plain `compinit -i` so the shell still has completion.
- A keybinding for an async plugin (e.g. history-substring-search's Up/Down/Ctrl-P/N) must be
  set in that plugin's `atload` hook — the widget does not exist until the async load finishes.
  Binding it at top level silently no-ops.
- `fzf-tab` sits in the second wave so it loads after compinit and after the widget-wrapping
  plugins (fast-syntax-highlighting, autosuggestions), per its load-order requirement.

**Graceful degradation is a hard rule.** Every external tool in `.zshrc` and `aliases.zsh` is guarded
with `command -v <tool>` so a fresh box with nothing installed still starts. Keep this pattern for any
new tool. Note `bat` is installed as `batcat` on Debian/Ubuntu — `aliases.zsh` already handles both names.

**Machine-specific config never goes in the repo.** Local paths, secrets, and per-host aliases belong
in `~/.zshrc.local`, which `.zshrc` sources last and `.gitignore` excludes. Don't hardcode host-specific
values into the tracked files.

**install.sh portability.** It detects the package manager (**brew** on macOS, else apt/dnf/pacman/zypper)
via a `pkg_install` wrapper and installs user-local where possible (starship and zoxide into `~/.local/bin`
on Linux, or via brew on macOS). `SUDO` is empty for brew (Homebrew must not run under sudo). New
dependencies should route through `pkg_install` with a graceful `warn` fallback rather than assuming apt.
macOS specifics already handled: font via `--cask font-jetbrains-mono-nerd-font`, neovim via brew (the
`install_neovim_release` Linux-tarball fallback is Linux-only), no `gcc/make` (Xcode CLT provides `cc`),
and the chsh step is skipped when the login shell is already any `*/zsh` (so brew-zsh doesn't fight
system-zsh). Debian's `fdfind`/`batcat` binary names are handled in `aliases.zsh`; brew ships real
`fd`/`bat`, so both paths work.
The terminal install.sh installs is **Ghostty** (`ghostty/config`; brew cask on macOS, `pkg_install` on
Arch/Fedora, a `warn` pointing at ghostty.org/download on Debian/Ubuntu, which have no official package).
Alacritty and kitty configs are shipped and symlinked but never installed. All three presets must keep the
same Catppuccin Mocha hexes and font; the Ghostty one must keep `ssh-terminfo` enabled or `TERM=xterm-ghostty`
breaks on servers.
**atuin owns Ctrl-R.** `.zshrc` runs `atuin init zsh --disable-up-arrow` *after* the fzf block so its
binding wins; fzf keeps Ctrl-T/Alt-C and is the Ctrl-R fallback when atuin is absent. Keep
`enter_accept = false`, `update_check = false` and `auto_sync = false` in `atuin/config.toml` (nothing runs
on Enter, no network at startup). atuin 18.28+ reads `~/.atuin/config.toml` (`ATUIN_HOME`) before
`~/.config/atuin/` and writes a default there (`enter_accept = true`) if it runs before install.sh, so the config
is linked at both places, and the history DB is looked up in both (`atuin_db`). Imported history is pruned once
per machine (`~/.local/state/console/atuin-pruned`); call atuin's prune/list through `atuin_s` (they need
`$ATUIN_SESSION`). **sesh** is reached only through `scripts/sesh-picker.sh` (symlinked to
`~/.local/bin/sesh-picker`): tmux's `prefix f` and the `proj` function both call it, and it falls back to
`tmux-sessionizer` when sesh is missing, so never bind sesh directly in `tmux.conf`. **superfile**'s config
path differs per OS; use `spf_cfg_dir` in install.sh rather than hardcoding `~/.config/superfile`.
**Config links honour `XDG_CONFIG_HOME`** through `$CFG` in install.sh (snapshot, doctor, uninstall and the
tools themselves already did) — never write a literal `$HOME/.config` in a new `link` line. install.sh also puts
`~/.local/bin` on its own PATH so a release-binary fallback is visible to the same run (and to CI's checks).
**Nerd Font glyphs in config files are easy to lose**: some editors/tools strip private-use characters.
`starship/starship.toml` must contain its pill caps (U+E0B6/U+E0B4) and icons; check with
`python3 -c "t=open('starship/starship.toml',encoding='utf-8').read(); print(len([c for c in t if ord(c)>=0xE000]))"`
(expect ~56). The README prompt sample and MANUAL screenshots depend on them.
**Screenshots** in `docs/screenshots/` are real captures, made by `scripts/screenshots.sh` (+ `scripts/ansi2html.py`):
a headless `tmux -L shots` pane running the repo's zsh in a throw-away HOME at `/tmp/console-demo` (a clone of HEAD,
the installed tools borrowed by symlink, fresh atuin/zoxide DBs seeded from a curated history, so nothing private
leaks; an empty environment plus a whitelist, package managers blocked during setup), `capture-pane -e` → HTML
→ headless Chrome. Commit first (the clone is of HEAD), run `scripts/screenshots.sh <name>…`, review the PNGs.
Each shot is a `shot_<name>` spec in the script; only `doctor` and `dry-run` have one so far — add a spec when
another shot needs regenerating, never paste a terminal screenshot.
Tools that are often absent from distro repos (lazygit, neovim, atuin, sesh, superfile, carapace, fabric, starship,
zoxide, tree-sitter, fzf) have
a few-line `install_*_release` wrapper around one shared `gh_release_install`/`gh_release_fetch`: it picks the
asset for this OS/arch (`rel_os`/`rel_arch`), downloads the `pins.lock` tag, verifies it against GitHub's
per-asset SHA256 `digest` (else the project's checksum file) and installs into `~/.local/bin`. A new tool is one
wrapper, a `RELEASE_TOOLS` line (re-runs update from it) and a row in `scripts/ci-checksum-check.sh` — never a
hand-rolled download, and never a piped installer. Keep each wrapper's closing `}` on its own line (the CI test
extracts functions with `sed`). Bash 3.2 compatible (macOS `/bin/bash`): no `${x^^}`, `mapfile`, assoc arrays.
**tmux**: the config must stay tmux-2.7-safe; install.sh also links `~/.tmux.conf` when tmux < 3.1 (that's the
only file old tmux reads); the `old-tmux` CI job runs it on AlmaLinux 8's 2.7. The
plugins are listed in `TMUX_PLUGINS` (install.sh), their commits in `pins.lock`.
**Arch**: one `pacman -Syu` per run, then `pacman -S --needed` per package — never `-Sy`.

**`pins.lock` pins everything fetched from GitHub** (release tags for the `install_*_release` tools and the Nerd
Font; commits for zinit, the zsh plugins and the tmux plugins). install.sh reads it through `pin_of`/`release_api`,
`.zshrc` through the `_cp` map (a `${_cp[repo]:+ver…}` ice per plugin), `vendor-plugins.sh` directly. A new
fetched tool or plugin needs a `pins.lock` line — `scripts/ci-invariants-check.py` fails otherwise. Refresh with
`scripts/update-pins.sh`; `CONSOLE_PINS=latest` opts out (CI's weekly run uses it to test upstream).

**Neovim / LazyVim is vendored, not cloned per machine.** `nvim/` holds the LazyVim *starter* (init.lua +
`lua/config/*` + `lua/plugins/*`); `install.sh` symlinks the whole dir to `~/.config/nvim`. The LazyVim
framework itself and all plugins are pulled from the internet by lazy.nvim — so `nvim/` stays tiny. lazy.nvim
reads and writes `lazy-lock.json` in `~/.config/nvim` (= in this repo, via the symlink); commit it to pin identical
plugin versions across machines. **Its startup auto-install ignores the lock** (plugins land at their branch tips
and the lock is rewritten), so install.sh does the first install itself: headless bootstrap, put the committed
lock back, `Lazy! restore`. Keep that sequence; the `nvim` CI job (`scripts/ci-nvim-check.sh`) asserts every
plugin ends at its locked commit with the lock unchanged. Editor extras go in
`nvim/lua/plugins/`. The whole nvim step is gated behind `--no-nvim` (and skipped by `--minimal`) so a
machine with its own nvim config isn't clobbered. `lazygit/config.yml` is symlinked as a single file (not the
whole dir) so lazygit's runtime `state.yml` stays local and out of the repo.

## Conventions

- Keep shell startup fast: no network calls at startup beyond zinit's one-time self-clone, and never
  link a remote webfont.
- `install.sh` adds one `include.path` entry to `~/.gitconfig` pointing at `git/delta.gitconfig` — the
  **only** state it changes outside `$HOME` dotfile symlinks. It is additive/revertible on purpose (do NOT
  switch back to writing individual global keys — that clobbers an admin's existing pager). The include is
  added only if not already present, so re-runs stay idempotent.
- **Production/security posture (see `ROADMAP.md`).** This is used on servers and privileged boxes, so keep
  these invariants when editing: `compinit` runs with `-i` (never `-C` — `-C` skips the insecure-fpath
  check); `~/.zshrc.local` is sourced only when `-O` (owned by the user); prefer `pkg_install` over
  `curl | sh` (there are none left — unpackaged tools come from verified GitHub releases); the prompt's
  `username`/`hostname` (SSH/root)
  and `kubernetes`/`aws` segments are safety features — don't remove them. `--server` skips the font and every
  terminal config on headless hosts; WSL (detected via `/proc/version`) does the same automatically and installs
  `windows-terminal/console.json` as a Windows Terminal fragment instead.
- Commits use no Claude author/co-author references.
