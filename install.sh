#!/usr/bin/env bash
# ============================================================
#  install.sh — bootstrap Console (chema's zsh setup) on any Linux or macOS box
#  Usage: ./install.sh [--dry-run] [--doctor] [--minimal] [--server] [--offline] [--xdg] [--no-nvim] [--no-fabric] [--no-ghostty] [--no-alacritty] [--no-kitty] [--no-font] [--no-chsh] [-y]
#    --dry-run      show every package/symlink/change this run WOULD make — touch nothing
#    --doctor       health check: tools, symlinks, font, git config — exit 1 if anything needs fixing
#                   (combine with --no-font/--no-nvim/--no-fabric to mark those as optional)
#    --minimal      zsh + plugins + prompt + fzf/bat/fd/rg only (skip eza/delta/tldr/lazygit/atuin/sesh/spf/tmux/nvim/terminals/font)
#    --server       headless box: skip the Nerd Font + all terminal configs (they live on your client)
#    --offline      air-gapped: no internet fetches — packages must come from your mirror,
#                   and skip the GitHub release-binary fallbacks and the font download
#    --xdg          XDG layout: put .zshrc under ZDOTDIR=~/.config/zsh (keeps $HOME tidy)
#    --no-nvim      don't install Neovim/LazyVim or touch ~/.config/nvim
#    --no-fabric    don't install fabric (the AI-patterns CLI)
#    --no-ghostty   don't install the Ghostty terminal or link its config
#    --no-alacritty don't link the Alacritty terminal config
#    --no-kitty     don't link the kitty terminal config
#    --no-font      don't download the Nerd Font
#    --no-chsh      don't change the default login shell
#    -y|--yes       accepted for scripts; the run never asks questions itself (sudo, chsh and
#                   brew may still ask for your password — pass --no-chsh on unattended boxes)
# ============================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOGDIR="${XDG_STATE_HOME:-$HOME/.local/state}/console"
LOGFILE="$LOGDIR/install-$STAMP.log"   # audit trail of everything this run changed
BACKUP_DIR="$HOME/backup/zsh/$STAMP"   # consolidated snapshot of configs this run replaces (visible path)
CFG="${XDG_CONFIG_HOME:-$HOME/.config}" # every config symlink honours XDG_CONFIG_HOME, like the tools do
# release-binary fallbacks install into ~/.local/bin; .zshrc adds it for the shell, this run needs it too
export PATH="$HOME/.local/bin:$PATH"
NO_FONT=0; NO_CHSH=0; MINIMAL=0; NO_NVIM=0; NO_FABRIC=0; NO_GHOSTTY=0; NO_ALACRITTY=0; NO_KITTY=0; OFFLINE=0; XDG=0; DRY=0; DOCTOR=0

for a in "$@"; do
  case "$a" in
    --dry-run)      DRY=1;;
    --doctor)       DOCTOR=1;;
    --no-font)      NO_FONT=1;;
    --server)       NO_FONT=1; NO_GHOSTTY=1; NO_ALACRITTY=1; NO_KITTY=1;;
    --offline)      OFFLINE=1; NO_FONT=1;;
    --xdg)          XDG=1;;
    --no-chsh)      NO_CHSH=1;;
    --no-nvim)      NO_NVIM=1;;
    --no-fabric)    NO_FABRIC=1;;
    --no-ghostty)   NO_GHOSTTY=1;;
    --no-alacritty) NO_ALACRITTY=1;;
    --no-kitty)     NO_KITTY=1;;
    --minimal)      MINIMAL=1; NO_FONT=1;;
    -y|--yes)       : ;;
    -h|--help)      sed -n '2,/^set -euo/{/^#/s/^# \{0,1\}//p;}' "$0"; exit 0;;   # header block only
    *) echo "unknown option: $a"; exit 1;;
  esac
done
# WSL: the terminal, its font and the clipboard live on the Windows side — treat it like
# --server for those pieces, and drop a Windows Terminal scheme/profile fragment instead.
IS_WSL=0
if [ -r /proc/version ] && grep -qi microsoft /proc/version 2>/dev/null; then IS_WSL=1; fi
[ "$IS_WSL" -eq 1 ] && { NO_FONT=1; NO_GHOSTTY=1; NO_ALACRITTY=1; NO_KITTY=1; }
# Create the audit-log dir only for a real run (dry-run / doctor change nothing).
[ "$DRY" -eq 1 ] || [ "$DOCTOR" -eq 1 ] || mkdir -p "$LOGDIR" 2>/dev/null || true

c()    { printf '\033[%sm' "$1"; }
log()  { [ "$DRY" -eq 1 ] && return 0; printf '%s %s\n' "$STAMP" "$*" >> "$LOGFILE" 2>/dev/null || true; }
info() { printf '%s▶%s %s\n' "$(c '1;36')" "$(c 0)" "$*"; log ">  $*"; }
ok()   { printf '%s✓%s %s\n' "$(c '1;32')" "$(c 0)" "$*"; log "OK $*"; }
WARNED=""   # every warning of this run — replayed as a recap at the end, because they scroll past
warn() { printf '%s!%s %s\n' "$(c '1;33')" "$(c 0)" "$*"; log "!! $*"; WARNED="${WARNED}${*}"$'\n'; }
have() { command -v "$1" >/dev/null 2>&1; }
# atuin >= 18.28 keeps its config and data under ~/.atuin (ATUIN_HOME); older releases use the XDG dirs.
# Its config there wins over ~/.config/atuin, so the repo config is linked at both places.
ATUIN_DIR="${ATUIN_HOME:-$HOME/.atuin}"
atuin_db() { local p; for p in "$ATUIN_DIR/data/history.db" "${XDG_DATA_HOME:-$HOME/.local/share}/atuin/history.db"; do
  [ -f "$p" ] && { echo "$p"; return 0; }; done; return 1; }
# prune/list refuse to run without $ATUIN_SESSION, which only an interactive shell with atuin loaded sets
atuin_s() { ATUIN_SESSION="$(atuin uuid 2>/dev/null)" atuin "$@"; }
# Is the git-delta include already in ~/.gitconfig? A here-string, not `git … | grep -q`: under
# pipefail an early grep exit can SIGPIPE git and read as "absent" — re-runs would then add a duplicate.
has_delta_include() { grep -qxF "$REPO_DIR/git/delta.gitconfig" <<<"$(git config --global --get-all include.path 2>/dev/null)"; }
dry()  { [ "$DRY" -eq 1 ]; }                     # true in --dry-run
# Run a command with its output copied into the audit log and its exit status recorded there.
# The log used to hold step titles only, so a package step that "ran" but left nothing behind
# could not be diagnosed afterwards. Without a writable log the command just runs.
logged() {
  local rc=0
  [ -w "$LOGFILE" ] || { "$@"; return; }
  log "\$  $*"
  "$@" 2>&1 | tee -a "$LOGFILE" || rc="${PIPESTATUS[0]}"
  log "   exit $rc"
  return "$rc"
}
# run a mutating command, or (in dry-run) just print what it would do
run()  { if dry; then info "[dry-run] $*"; else logged "$@"; fi; }
# Ghostty's macOS cask ships an app bundle and (depending on the cask version) no PATH symlink —
# treat the bundle as installed so --doctor and the install step don't fetch it twice.
have_ghostty() { have ghostty || [ -d "/Applications/Ghostty.app" ] || [ -d "$HOME/Applications/Ghostty.app" ]; }
# The Nerd Font, wherever it was installed: fontconfig on Linux, the font folders on macOS (where
# fc-list is usually absent). grep -c reads all input — grep -q would exit early and SIGPIPE fc-list
# under pipefail, giving a false "not found".
font_present() {
  if have fc-list && [ "$(fc-list 2>/dev/null | grep -ci 'JetBrainsMono Nerd Font')" -gt 0 ]; then return 0; fi
  local f
  for f in "$HOME/Library/Fonts"/JetBrainsMonoNerdFont-* /Library/Fonts/JetBrainsMonoNerdFont-*; do
    [ -e "$f" ] && return 0   # an unmatched glob stays literal and fails -e
  done
  return 1
}
# WSL: install the Windows Terminal fragment (Catppuccin scheme + a "Console (WSL)" profile with the
# Nerd Font) into %LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\console\. Fragments are additive
# and never touch the user's own settings.json. Everything is guarded — a missing cmd.exe just skips it.
wsl_fragment_dir() {   # prints the fragment dir, or fails when the Windows side can't be reached
  local lad
  have cmd.exe && have wslpath || return 1
  lad="$(cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')"
  [ -n "$lad" ] || return 1
  printf '%s/Microsoft/Windows Terminal/Fragments/console' "$(wslpath -u "$lad" 2>/dev/null)"
}
wsl_terminal_fragment() {
  local dir
  dir="$(wsl_fragment_dir)" || return 0
  if dry; then info "[dry-run] copy windows-terminal/console.json → $dir/console.json"; return 0; fi
  mkdir -p "$dir" 2>/dev/null || { warn "Windows Terminal fragment: cannot write $dir"; return 0; }
  if cp "$REPO_DIR/windows-terminal/console.json" "$dir/console.json" 2>/dev/null; then
    ok "Windows Terminal: 'Console (WSL)' profile + Catppuccin scheme installed (restart Windows Terminal)"
    log "wrote $dir/console.json"
  else warn "Windows Terminal fragment: copy failed"; fi
}
# superfile reads its config from XDG on Linux but ~/Library/Application Support on macOS
spf_cfg_dir() { if [ "$(uname -s)" = Darwin ]; then echo "$HOME/Library/Application Support/superfile"; else echo "${XDG_CONFIG_HOME:-$HOME/.config}/superfile"; fi; }
sha256_of() { if have sha256sum; then sha256sum "$1" | awk '{print $1}'; else shasum -a 256 "$1" | awk '{print $1}'; fi; }
# GitHub API calls, authenticated when a token is present (GITHUB_TOKEN/GH_TOKEN)
# → lifts the 60-req/hour unauthenticated rate limit that bites on shared IPs / CI.
# Only the api.github.com version lookups use this; release downloads don't (the
# token must not follow the cross-host redirect to the CDN).
gh_curl() {
  local tok="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if [ -n "$tok" ]; then curl -sSL -H "Authorization: Bearer $tok" "$@"
  else curl -sSL "$@"; fi
}
# pins.lock — the exact upstream version of everything fetched from GitHub (release tags, plugin
# commits). CONSOLE_PINS=latest ignores it for one run. A "-" ref, or no lock, means latest.
pin_of() {      # <kind> <owner/repo> → the pinned ref, or nothing
  [ "${CONSOLE_PINS:-}" = latest ] && return 0
  local f="${REPO_DIR:-.}/pins.lock"; [ -r "$f" ] || return 0
  awk -v k="$1" -v r="$2" '$1 == k && $2 == r && $3 != "-" { print $3; exit }' "$f"
}
release_api() { # <owner/repo> → API URL of the pinned release, else of the latest one
  local t; t="$(pin_of release "$1")"
  if [ -n "$t" ]; then echo "https://api.github.com/repos/$1/releases/tags/$t"
  else echo "https://api.github.com/repos/$1/releases/latest"; fi
}
# The SHA256 GitHub computes for a release asset: the first "digest" after the asset's "name" in a
# saved releases API response. For projects that publish no checksum file (tree-sitter; neovim since
# it dropped its .sha256sum sidecars). Prints nothing when the asset or its digest is absent.
gh_asset_digest() {   # <release.json> <asset name>
  tr ',' '\n' < "$1" | awk -v n="\"name\": \"$2\"" -v m="\"name\":\"$2\"" '
    done { next }   # read to the end: exiting early would SIGPIPE tr under pipefail
    index($0, n) || index($0, m) { f = 1; next }
    f && /"digest":/ { if (match($0, /sha256:[0-9a-f]+/)) print substr($0, RSTART + 7, RLENGTH - 7); done = 1 }'
}
# A release lookup that yields no tag must say why, not fail silently: curl without -f saves GitHub's
# error JSON (a 403 rate limit, a 404 for a bad pin) as if it were the release. Unauthenticated calls
# share 60/hour per IP (CI runners, NAT), so a rate limit is the usual cause; GITHUB_TOKEN lifts it.
api_fail() {   # <saved API response> <owner/repo>
  local m; m="$(sed -n 's/.*"message": *"\([^"]*\)".*/\1/p' "$1" 2>/dev/null | head -1)"
  case "$m" in
    *"rate limit"*) warn "$2: GitHub API rate limit hit — set GITHUB_TOKEN (any token, no scopes) and re-run" ;;
    *) warn "$2: no release from the GitHub API (${m:-empty response}) — $(release_api "$2")" ;;
  esac
}

# --- release-binary fallbacks (used when a tool isn't in the repos) ---
# One code path for every GitHub download, at the pins.lock tag. The SHA256 comes from the release's
# metadata (the API's per-asset `digest`); a release without one falls back to the project's own checksum
# file where it publishes one. No hash, a mismatch or a failed fetch → refuse, install nothing.
# Asset templates: @V@ = the version (tag minus a leading v), @A@ = the resolved asset name.
rel_arch() { case "$(uname -m)" in x86_64|amd64) echo "$1";; aarch64|arm64) echo "$2";; *) return 1;; esac; }   # <x86_64 spelling> <arm64 spelling>
rel_os()   { if [ "$(uname -s)" = Darwin ]; then echo "$2"; else echo "$1"; fi; }                           # <Linux spelling> <macOS spelling>
# gh_release_fetch <label> <owner/repo> <asset> <out-file> [<checksum-file>]  → sets REL_ASSET
gh_release_fetch() {
  local label="$1" repo="$2" asset="$3" out="$4" sums="${5:-}" rel="$4.json" tag ver want got
  gh_curl -o "$rel" "$(release_api "$repo")" || { warn "$label: could not reach the GitHub API"; return 1; }
  tag="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$tag" ] || { api_fail "$rel" "$repo"; return 1; }
  ver="${tag#v}"; asset="${asset//@V@/$ver}"; sums="${sums//@V@/$ver}"; sums="${sums//@A@/$asset}"
  REL_ASSET="$asset"
  want="$(gh_asset_digest "$rel" "$asset")"
  curl -sSfL -o "$out" "https://github.com/$repo/releases/download/$tag/$asset" \
    || { warn "$label: download of $asset failed"; return 1; }
  if [ -z "$want" ] && [ -n "$sums" ] \
     && curl -sSfL -o "$out.sums" "https://github.com/$repo/releases/download/$tag/$sums"; then
    # "<hash>  <file>" lines (optionally "*file" or a path), or a per-asset file holding just the hash
    want="$(awk -v a="$asset" 'NF == 1 { print $1; exit }
            { f = $NF; sub(/^\*/, "", f); n = split(f, p, "/"); if (p[n] == a) { print $1; exit } }' "$out.sums")"
  fi
  rm -f "$out.sums"
  got="$(sha256_of "$out")"
  if [ -z "$want" ]; then warn "$label: no published SHA256 for $asset — refusing to install"; rm -f "$out"; return 1
  elif [ "$want" != "$got" ]; then warn "$label checksum mismatch — refusing to install"; rm -f "$out"; return 1; fi
}
# gh_release_install <label> <owner/repo> <asset> <binary> [<checksum-file>] — fetch, verify, unpack,
# and install <binary> into ~/.local/bin
gh_release_install() {
  local label="$1" repo="$2" asset="$3" bin="$4" sums="${5:-}" tmp f rc=1
  dry && { info "[dry-run] download + install $label (GitHub release)"; return 0; }
  tmp="$(mktemp -d)"
  if gh_release_fetch "$label" "$repo" "$asset" "$tmp/dl" "$sums"; then
    mkdir -p "$tmp/x"
    case "$REL_ASSET" in
      *.tar.gz|*.tgz) tar xzf "$tmp/dl" -C "$tmp/x" ;;
      *.gz)           gunzip -c "$tmp/dl" > "$tmp/x/$bin" ;;
      *)              false ;;
    esac && f="$(find "$tmp/x" -type f -name "$bin" | head -1)" && [ -n "$f" ] \
      && mkdir -p "$HOME/.local/bin" && install "$f" "$HOME/.local/bin/$bin" && rc=0
  fi
  rm -rf "$tmp"; return "$rc"
}

install_lazygit_release() {     # https://github.com/jesseduffield/lazygit
  local a; a="$(rel_arch x86_64 arm64)" || return 1
  gh_release_install lazygit jesseduffield/lazygit "lazygit_@V@_$(rel_os linux darwin)_${a}.tar.gz" lazygit checksums.txt
}
install_atuin_release() {       # https://github.com/atuinsh/atuin
  local a; a="$(rel_arch x86_64 aarch64)" || return 1
  gh_release_install atuin atuinsh/atuin "atuin-${a}-$(rel_os unknown-linux-gnu apple-darwin).tar.gz" atuin "@A@.sha256"
}
install_sesh_release() {        # https://github.com/joshmedeski/sesh
  local a; a="$(rel_arch x86_64 arm64)" || return 1
  gh_release_install sesh joshmedeski/sesh "sesh_$(rel_os Linux Darwin)_${a}.tar.gz" sesh "sesh_@V@_checksums.txt"
}
install_superfile_release() {   # https://github.com/yorukot/superfile
  local a; a="$(rel_arch amd64 arm64)" || return 1
  gh_release_install superfile yorukot/superfile "superfile-$(rel_os linux darwin)-v@V@-${a}.tar.gz" spf "superfile-v@V@-checksums.txt"
}
install_fzf_release() {         # https://github.com/junegunn/fzf
  local a; a="$(rel_arch amd64 arm64)" || return 1
  gh_release_install fzf junegunn/fzf "fzf-@V@-$(rel_os linux darwin)_${a}.tar.gz" fzf "fzf_@V@_checksums.txt"
}
install_carapace_release() {    # https://github.com/carapace-sh/carapace-bin
  local a; a="$(rel_arch amd64 arm64)" || return 1
  gh_release_install carapace carapace-sh/carapace-bin "carapace-bin_@V@_$(rel_os linux darwin)_${a}.tar.gz" carapace "carapace-bin_@V@_checksums.txt"
}
install_fabric_release() {      # https://github.com/danielmiessler/fabric
  local a; a="$(rel_arch x86_64 arm64)" || return 1
  gh_release_install fabric danielmiessler/fabric "fabric_$(rel_os Linux Darwin)_${a}.tar.gz" fabric "fabric_@V@_checksums.txt"
}
install_zoxide_release() {      # https://github.com/ajeetdsouza/zoxide (replaces the piped installer)
  local a; a="$(rel_arch x86_64 aarch64)" || return 1
  gh_release_install zoxide ajeetdsouza/zoxide "zoxide-@V@-${a}-$(rel_os unknown-linux-musl apple-darwin).tar.gz" zoxide
}
install_starship_release() {    # https://github.com/starship/starship (replaces the piped installer)
  local a; a="$(rel_arch x86_64 aarch64)" || return 1
  gh_release_install starship starship/starship "starship-${a}-$(rel_os unknown-linux-musl apple-darwin).tar.gz" starship "@A@.sha256"
}
install_tree_sitter_release() { # https://github.com/tree-sitter/tree-sitter
  # nvim-treesitter's `main` branch shells out to the tree-sitter CLI to build parsers
  local a; a="$(rel_arch x64 arm64)" || return 1
  gh_release_install "the tree-sitter CLI" tree-sitter/tree-sitter "tree-sitter-$(rel_os linux macos)-${a}.gz" tree-sitter
}
install_neovim_release() {      # https://github.com/neovim/neovim — a whole runtime dir, not one binary
  local a d tmp rc=1
  a="$(rel_arch x86_64 arm64)" || return 1
  dry && { info "[dry-run] download + install Neovim (GitHub release)"; return 0; }
  d="nvim-$(rel_os linux macos)-${a}"; tmp="$(mktemp -d)"
  if gh_release_fetch neovim neovim/neovim "${d}.tar.gz" "$tmp/nvim.tgz" "@A@.sha256sum" \
     && tar xzf "$tmp/nvim.tgz" -C "$tmp" && [ -x "$tmp/$d/bin/nvim" ]; then
    mkdir -p "$HOME/.local/bin"; rm -rf "$HOME/.local/nvim-dist"
    mv "$tmp/$d" "$HOME/.local/nvim-dist" && ln -sf "$HOME/.local/nvim-dist/bin/nvim" "$HOME/.local/bin/nvim" && rc=0
  fi
  rm -rf "$tmp"; return "$rc"
}

# Release binaries never update through a package manager, so a re-run moves the ones in ~/.local/bin up
# to their pins.lock version (never down, and never a tool that comes from anywhere else on PATH).
# <install_*_release name> <owner/repo> <binary>
RELEASE_TOOLS="lazygit jesseduffield/lazygit lazygit
atuin atuinsh/atuin atuin
sesh joshmedeski/sesh sesh
superfile yorukot/superfile spf
fzf junegunn/fzf fzf
carapace carapace-sh/carapace-bin carapace
fabric danielmiessler/fabric fabric
zoxide ajeetdsouza/zoxide zoxide
starship starship/starship starship
tree_sitter tree-sitter/tree-sitter tree-sitter
neovim neovim/neovim nvim"
# release_outdated <owner/repo> <binary> → prints "<installed> <pinned>" when ours is older than the pin
release_outdated() {
  local bin="$HOME/.local/bin/$2" pin cur h
  [ "$(command -v "$2" 2>/dev/null)" = "$bin" ] || return 1
  if [ -L "$bin" ]; then   # someone else's link, except our own nvim → nvim-dist
    [ "$(readlink "$bin")" = "$HOME/.local/nvim-dist/bin/nvim" ] || return 1
  fi
  pin="$(pin_of release "$1")"; pin="${pin#v}"; [ -n "$pin" ] || return 1
  # the first x.y.z printed, or lazygit's leading `version=` field (its line also has a `git version=`).
  # A throw-away HOME: some of these create state dirs even for --version (dry-run/doctor write nothing)
  h="$(mktemp -d)"
  cur="$(env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME HOME="$h" "$bin" --version </dev/null 2>/dev/null \
         | awk '!v { if (match($0, /(^|[ ,])version=[0-9][0-9.]*/) || match($0, /[0-9]+\.[0-9][0-9.]*/)) {
                      v = substr($0, RSTART, RLENGTH); sub(/.*=/, "", v); print v } }')" || cur=""
  rm -rf "$h"
  [ -n "$cur" ] && [ "$cur" != "$pin" ] || return 1
  [ "$(printf '%s\n%s\n' "$cur" "$pin" | sort -V | sed -n 1p)" = "$cur" ] || return 1
  echo "$cur $pin"
}
release_skipped() { case "$1" in fabric) [ "$NO_FABRIC" -eq 1 ];; neovim|tree_sitter) [ "$NO_NVIM" -eq 1 ];; *) return 1;; esac; }

TMUX_PLUGINS="tmux-plugins/tpm tmux-plugins/tmux-resurrect tmux-plugins/tmux-continuum"   # commits: pins.lock
# tmux_plugin_sync <owner/repo> <commit or ""> <dest> — clone, or move an existing clone, to exactly
# <commit> and verify HEAD is it ("" = the branch tip, new clones only). The checkout sits on `master`
# tracking origin, so tpm's own update (prefix U) can still pull later.
tmux_plugin_sync() {
  local repo="$1" sha="$2" dest="$3" new=0
  if [ ! -d "$dest" ]; then
    new=1; mkdir -p "$dest" && git -C "$dest" init -q && git -C "$dest" remote add origin "https://github.com/$repo" \
      || { rm -rf "$dest"; return 1; }
  fi
  git -C "$dest" fetch -q --depth 1 origin "${sha:-HEAD}" \
    && git -C "$dest" checkout -q -B master FETCH_HEAD \
    && git -C "$dest" config branch.master.remote origin \
    && git -C "$dest" config branch.master.merge refs/heads/master \
    && { [ -z "$sha" ] || [ "$(git -C "$dest" rev-parse HEAD)" = "$sha" ]; } \
    || { [ "$new" -eq 0 ] || rm -rf "$dest"; return 1; }
}

# tmux < 3.1 (RHEL/Rocky/Alma 8 ship 2.7) never looks in ~/.config/tmux — only ~/.tmux.conf. An
# unknown/unparsable version counts as new.
tmux_too_old() {
  local v; v="$(tmux -V 2>/dev/null | awk '{print $2}' | sed 's/^next-//; s/[^0-9.].*$//')"
  [ -n "$v" ] || return 1
  [ "$(printf '%s\n3.1\n' "$v" | sort -V | head -1)" != "3.1" ]
}
# ~/.tmux.conf state: "ours" (our link), "none", or "foreign" (a real file / someone else's link —
# tmux reads it BEFORE ~/.config/tmux/tmux.conf, so it silently shadows ours)
tmux_home_conf() {
  local f="$HOME/.tmux.conf"
  if [ -L "$f" ] && [ "$(readlink "$f")" = "$REPO_DIR/tmux/tmux.conf" ]; then echo ours
  elif [ -e "$f" ] || [ -L "$f" ]; then echo foreign
  else echo none; fi
}

# fzf older than 0.48 has no `fzf --zsh`; the shell then needs the distro's key-bindings files,
# which minimal/cloud/container images strip with /usr/share/doc — so Ctrl-T/Alt-C would be dead.
fzf_too_old() {
  local v; v="$(fzf --version 2>/dev/null | awk '{print $1}')"
  [ -n "$v" ] || return 0
  [ "$(printf '%s\n0.48.0\n' "$v" | sort -V | head -1)" != "0.48.0" ]
}

ts_version() { tree-sitter --version 2>/dev/null | sed -n '1s/^tree-sitter \([0-9][0-9.]*\).*/\1/p'; }
ts_recent() {                 # true if the tree-sitter CLI on PATH is >= 0.26.1 (nvim-treesitter main);
  have tree-sitter || return 1  # Debian/Ubuntu ship 0.20.x, which cannot build its parsers
  local v; v="$(ts_version)"
  [ -n "$v" ] && [ "$(printf '%s\n0.26.1\n' "$v" | sort -V | head -1)" = "0.26.1" ]
}

nvim_recent() {               # true if an installed nvim is >= 0.11.2 (LazyVim v16)
  have nvim || return 1
  local v; v="$(nvim --version 2>/dev/null | sed -n '1s/.*v\([0-9][0-9.]*\).*/\1/p')"
  [ -n "$v" ] && [ "$(printf '%s\n0.11.2\n' "$v" | sort -V | head -1)" = "0.11.2" ]
}

# --- package manager detection ---
PM=""
if   have brew;    then PM=brew        # macOS (or Linuxbrew)
elif have apt-get; then PM=apt
elif have dnf;     then PM=dnf
elif have pacman;  then PM=pacman
elif have zypper;  then PM=zypper
fi
SUDO=""
# Homebrew must NOT run under sudo; the native package managers need it.
[ "$PM" != brew ] && [ "$(id -u)" -ne 0 ] && have sudo && SUDO="sudo"

pkg_install() {
  dry && { info "[dry-run] install package(s): $*"; return 0; }
  # shellcheck disable=SC2086  # $SUDO is intentionally empty (root/brew) → word-split
  case "$PM" in
    brew)   logged brew install "$@";;
    apt)    logged $SUDO apt-get install -y "$@";;
    dnf)    logged $SUDO dnf install -y "$@";;
    pacman) logged $SUDO pacman -S --needed --noconfirm "$@";;   # the one -Syu ran up front
    zypper) logged $SUDO zypper install -y "$@";;
    *) return 1;;
  esac
}

# --- snapshot: before a REAL run, copy the configs we may replace into one dated
#     backup folder, so a bad config / error / change of mind is one restore away.
#     Skips paths that are already OUR symlinks (nothing of yours to save). ---
snapshot() {
  dry && return 0
  local src rel dest tgt any=0
  local paths=(
    "$HOME/.zshrc"
    "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/.zshrc"
    "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml"
    "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf"
    "$HOME/.tmux.conf"                    # linked only for tmux < 3.1
    "${XDG_CONFIG_HOME:-$HOME/.config}/ghostty/config"
    "${XDG_CONFIG_HOME:-$HOME/.config}/atuin/config.toml"
    "$ATUIN_DIR/config.toml"              # atuin >= 18.28 writes a default here (enter_accept = true)
    "${XDG_CONFIG_HOME:-$HOME/.config}/sesh/sesh.toml"
    "${XDG_CONFIG_HOME:-$HOME/.config}/superfile/config.toml"
    "$HOME/Library/Application Support/superfile/config.toml"
    "$HOME/.local/bin/sesh-picker"
    "${XDG_CONFIG_HOME:-$HOME/.config}/alacritty/alacritty.toml"
    "${XDG_CONFIG_HOME:-$HOME/.config}/kitty/kitty.conf"
    "${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml"
    "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
    "$HOME/.local/bin/tmux-sessionizer"
    "$HOME/.local/bin/nas-sync"
    "$HOME/.gitconfig"                    # edited (delta include)
    "$HOME/.zshenv"                       # edited (--xdg ZDOTDIR)
  )
  for src in "${paths[@]}"; do
    [ -e "$src" ] || [ -L "$src" ] || continue
    if [ -L "$src" ]; then
      tgt="$(readlink "$src")"
      case "$tgt" in "$REPO_DIR"/*) continue ;; esac   # already ours — skip
    fi
    rel="${src#"$HOME"/}"; dest="$BACKUP_DIR/$rel"
    mkdir -p "$(dirname "$dest")"
    # backups hold .gitconfig/.zshrc with whatever tokens they carry: owner-only, and a partial
    # copy is discarded so link() never treats a half-saved config as "safe to replace"
    if cp -a "$src" "$dest" 2>/dev/null; then any=1; chmod -R go-rwx "$dest" 2>/dev/null; log "backed up $src -> $dest"
    else warn "could not back up $src (left in place)"; rm -rf "$dest"; fi
  done
  chmod 700 "$HOME/backup" "$HOME/backup/zsh" "$BACKUP_DIR" 2>/dev/null || true
  if [ "$any" -eq 1 ]; then ok "Backed up your current config → $BACKUP_DIR"
  else info "No existing config to back up (fresh setup)."; fi
}

# --- doctor: report what's installed / linked, then exit (no changes) ---
doctor() {
  local cfg="${XDG_CONFIG_HOME:-$HOME/.config}" issues=0
  local G Y R B Z; G="$(c '1;32')"; Y="$(c '1;33')"; R="$(c '1;31')"; B="$(c '1;36')"; Z="$(c 0)"
  dg() { printf '  %s✓%s %s\n' "$G" "$Z" "$*"; }
  dn() { printf '  %s!%s %s\n' "$Y" "$Z" "$*"; issues=$((issues+1)); }
  dx() { printf '  %s✗%s %s\n' "$R" "$Z" "$*"; issues=$((issues+1)); }
  do_() { printf '  %s·%s %s\n' "$B" "$Z" "$*"; }   # optional — informational, not counted
  dh() { printf '\n%s%s%s\n' "$B" "$*" "$Z"; }
  short() { printf '%s' "${1/#$HOME/\~}"; }
  dlink() {   # $1 = path, $2 = repo-relative expected target
    local dst="$1" want="$REPO_DIR/$2" tgt
    if [ -L "$dst" ]; then
      tgt="$(readlink "$dst")"
      if [ "$tgt" = "$want" ]; then dg "$(short "$dst") → repo"
      else dn "$(short "$dst") → $tgt (not this repo)"; fi
    elif [ -e "$dst" ]; then dn "$(short "$dst") is a real file (not linked)"
    else dn "$(short "$dst") not linked"; fi
  }

  printf '%sConsole doctor%s  ·  repo: %s  ·  pkg: %s\n' "$B" "$Z" "$REPO_DIR" "${PM:-none}"

  dh "Core"
  for t in zsh git curl starship; do have "$t" && dg "$t ($(command -v "$t"))" || dx "$t missing"; done
  if [ -d "${XDG_DATA_HOME:-$HOME/.local/share}/zinit/zinit.git" ]; then dg "zinit cloned"
  elif [ -e "${XDG_DATA_HOME:-$HOME/.local/share}/zinit/.clone-failed" ]; then
    dx "zinit clone failed earlier — plugins off (retry: rm ${XDG_DATA_HOME:-$HOME/.local/share}/zinit/.clone-failed)"
  else dn "zinit not cloned yet (installs on first zsh launch)"; fi

  dh "CLI tools"
  for t in fzf zoxide eza rg delta tldr lazygit atuin sesh spf jq yq direnv rsync carapace tmux pass fabric; do
    if have "$t"; then dg "$t"
    elif [ "$t" = fabric ] && [ "$NO_FABRIC" -eq 1 ]; then do_ "fabric not installed (optional: --no-fabric)"
    elif [ "$MINIMAL" -eq 1 ] && ! case "$t" in fzf|zoxide|rg) false ;; *) true ;; esac; then dn "$t missing"
    elif [ "$MINIMAL" -eq 1 ]; then do_ "$t not installed (optional: --minimal)"
    else dn "$t missing"; fi
  done
  # Debian/Ubuntu ship bat as `batcat` and fd as `fdfind`; count either as present.
  have bat && dg "bat" || { have batcat && dg "bat (batcat)" || dn "bat missing"; }
  have fd  && dg "fd"  || { have fdfind && dg "fd (fdfind)"  || dn "fd missing"; }
  local fn repo tbin old
  while read -r fn repo tbin; do
    release_skipped "$fn" && continue
    old="$(release_outdated "$repo" "$tbin")" && dn "$tbin ${old% *} is older than its pin ${old#* } — re-run ./install.sh"
  done <<<"$RELEASE_TOOLS"
  if have tmux; then   # resurrect/continuum: session persistence (cloned by install, or vendored for --offline)
    local tp
    for tp in $TMUX_PLUGINS; do
      if [ -d "$HOME/.tmux/plugins/${tp#*/}" ]; then dg "tmux plugin ${tp#*/}"
      elif [ "$MINIMAL" -eq 1 ]; then do_ "tmux plugin ${tp#*/} not installed (optional: --minimal)"
      elif [ "$OFFLINE" -eq 1 ]; then do_ "tmux plugin ${tp#*/} not installed (--offline: bring it with scripts/vendor-plugins.sh)"
      else dn "tmux plugin ${tp#*/} missing (re-run ./install.sh)"; fi
    done
  fi
  # installs before 0.2.0 imported shell history into atuin without pruning secret-looking lines
  if [ "$MINIMAL" -eq 0 ] && have atuin && atuin_db >/dev/null; then
    if [ -f "$LOGDIR/atuin-pruned" ]; then dg "atuin history pruned of secret-looking lines"
    else dn "atuin history not pruned of secret-looking lines yet — re-run ./install.sh"; fi
  fi

  dh "Editor & terminal"
  if have nvim; then
    # route nvim's state to a throwaway dir so `doctor` never writes to your $HOME
    local nst; nst="$(mktemp -d)"
    dg "nvim ($(XDG_STATE_HOME="$nst" nvim --version 2>/dev/null | sed -n 1p))"
    rm -rf "$nst"
  elif [ $(( MINIMAL | NO_NVIM )) -ne 0 ]; then do_ "nvim not installed (optional: --no-nvim / --minimal)"
  else dn "nvim missing"; fi
  if ts_recent; then dg "tree-sitter CLI $(ts_version)"
  elif have tree-sitter; then dn "tree-sitter CLI $(ts_version) is older than 0.26.1 (nvim-treesitter can't build parsers) — re-run ./install.sh"
  elif [ $(( MINIMAL | NO_NVIM )) -ne 0 ]; then do_ "tree-sitter CLI not installed (optional: --no-nvim / --minimal)"
  else dn "tree-sitter CLI missing (nvim can't build parsers)"; fi
  have_ghostty && dg "ghostty" || do_ "ghostty not installed (optional; expected on servers)"
  have alacritty && dg "alacritty" || do_ "alacritty not installed (optional; config still linked if you use it)"
  have kitty && dg "kitty" || do_ "kitty not installed (optional; config still linked if you use it)"

  dh "Symlinks → repo"
  # a link that the given flags legitimately skip is reported as optional, not as a problem,
  # so `--doctor --minimal` / `--doctor --server` / `--doctor --no-nvim` can come out clean
  dlink_opt() { local skip="$1" why="$2"; shift 2
    if [ "$skip" -ne 0 ]; then do_ "${1/#"$HOME"/\~} not linked (optional: $why)"; else dlink "$@"; fi; }
  if [ -L "$cfg/zsh/.zshrc" ]; then dlink "$cfg/zsh/.zshrc" "zsh/.zshrc"   # --xdg layout
  else dlink "$HOME/.zshrc" "zsh/.zshrc"; fi
  dlink "$cfg/starship.toml"                "starship/starship.toml"
  dlink_opt "$MINIMAL" "--minimal" "$cfg/tmux/tmux.conf"               "tmux/tmux.conf"
  if [ "$MINIMAL" -eq 0 ] && have tmux; then
    if tmux_too_old; then dlink "$HOME/.tmux.conf" "tmux/tmux.conf"   # the only file an old tmux reads
    elif [ "$(tmux_home_conf)" = foreign ]; then
      dn "$HOME/.tmux.conf exists and tmux reads it first — the linked tmux.conf is ignored (move it aside)"
    fi
  fi
  dlink_opt "$MINIMAL" "--minimal" "$HOME/.local/bin/tmux-sessionizer" "scripts/tmux-sessionizer.sh"
  dlink_opt "$MINIMAL" "--minimal" "$HOME/.local/bin/nas-sync"         "scripts/nas-sync.sh"
  dlink_opt $(( MINIMAL | NO_GHOSTTY ))   "--no-ghostty / --server"   "$cfg/ghostty/config"           "ghostty/config"
  dlink_opt "$MINIMAL" "--minimal" "$cfg/atuin/config.toml"            "atuin/config.toml"
  dlink_opt "$MINIMAL" "--minimal" "$ATUIN_DIR/config.toml"            "atuin/config.toml"
  dlink_opt "$MINIMAL" "--minimal" "$cfg/sesh/sesh.toml"               "sesh/sesh.toml"
  dlink_opt "$MINIMAL" "--minimal" "$(spf_cfg_dir)/config.toml"        "superfile/config.toml"
  dlink_opt "$MINIMAL" "--minimal" "$HOME/.local/bin/sesh-picker"      "scripts/sesh-picker.sh"
  dlink_opt $(( MINIMAL | NO_ALACRITTY )) "--no-alacritty / --server" "$cfg/alacritty/alacritty.toml" "alacritty/alacritty.toml"
  dlink_opt $(( MINIMAL | NO_KITTY ))     "--no-kitty / --server"     "$cfg/kitty/kitty.conf"         "kitty/kitty.conf"
  dlink_opt "$MINIMAL" "--minimal" "$cfg/lazygit/config.yml"           "lazygit/config.yml"
  dlink_opt $(( MINIMAL | NO_NVIM ))      "--no-nvim"                 "$cfg/nvim"                     "nvim"

  dh "Font & git"
  [ "$IS_WSL" -eq 1 ] && do_ "WSL: the Nerd Font must be installed on Windows (winget install DEVCOM.JetBrainsMonoNerdFont) and set in Windows Terminal"
  if font_present; then dg "JetBrainsMono Nerd Font installed"
  elif ! have fc-list && [ "$(uname -s)" != Darwin ]; then do_ "fc-list unavailable — can't verify the Nerd Font"
  elif [ "$NO_FONT" -eq 1 ]; then do_ "JetBrainsMono Nerd Font not installed (optional: --no-font / --server)"
  else dn "JetBrainsMono Nerd Font not found (set your terminal font, or re-run without --no-font)"
  fi
  if has_delta_include; then
    dg "git-delta include active"
  elif [ "$MINIMAL" -eq 1 ] && ! have delta; then do_ "git-delta include not set (optional: --minimal)"
  else dn "git-delta include not set (delta not installed, or install not run)"; fi

  if [ "$IS_WSL" -eq 1 ]; then
    local wtd
    if ! wtd="$(wsl_fragment_dir)"; then do_ "Windows Terminal fragment: can't reach the Windows side (cmd.exe/wslpath) to check"
    elif [ ! -f "$wtd/console.json" ]; then
      if [ "$MINIMAL" -eq 1 ]; then do_ "Windows Terminal fragment not installed (optional: --minimal)"
      else dn "Windows Terminal fragment not installed (run ./install.sh)"; fi
    elif cmp -s "$wtd/console.json" "$REPO_DIR/windows-terminal/console.json"; then dg "Windows Terminal fragment installed"
    else dn "Windows Terminal fragment differs from the repo (re-run ./install.sh to refresh it)"; fi
  fi

  dh "Local overrides"
  if [ -f "$HOME/.zshrc.local" ]; then
    if [ ! -O "$HOME/.zshrc.local" ]; then dx "wrong owner on ~/.zshrc.local → .zshrc will refuse to source it"
    elif [ -n "$(find "$HOME/.zshrc.local" -perm -o+w -o -perm -g+w 2>/dev/null)" ]; then
      dx "group/world-writable ~/.zshrc.local → .zshrc will refuse to source it (chmod 600)"
    else dg "found ~/.zshrc.local — owned by you, not writable by others"; fi
  else do_ "no ~/.zshrc.local yet (optional; template: zsh/zshrc.local.example)"; fi

  dh "Summary"
  if [ "$issues" -eq 0 ]; then printf '  %sall good — nothing to fix%s\n' "$G" "$Z"; return 0
  else printf '  %s%d item(s) worth a look%s — run ./install.sh to fix most\n' "$Y" "$issues" "$Z"; return 1; fi
}
# exit 1 when something needs fixing, so scripts and CI can assert on it
if [ "$DOCTOR" -eq 1 ]; then set +e; doctor; exit $?; fi

info "Repo:            $REPO_DIR"
[ "$IS_WSL" -eq 1 ] && info "WSL detected:    Nerd Font + terminal live on Windows — see README › Windows (WSL)"
info "Package manager: ${PM:-none detected}"
if [ -z "$PM" ]; then
  if [ "$(uname -s)" = Darwin ]; then
    warn "Homebrew not found — no package will be installed, configs are only linked. Install https://brew.sh and re-run."
  else
    warn "no supported package manager (apt/dnf/pacman/zypper/brew) — no package will be installed, configs are only linked."
  fi
fi
[ "$OFFLINE" -eq 1 ] && info "Offline mode: no internet fetches (packages assumed from your mirror)."

# Back up whatever is there BEFORE touching anything (real runs only).
snapshot

# Refresh the package index once. Arch has no safe "index only" refresh — `-Sy` then `-S` is a partial
# upgrade, which breaks systems — so it gets ONE full `-Syu` here and plain `-S --needed` per package
# (it used to run `-Syu` on every package: ~20 full upgrades a run).
# shellcheck disable=SC2086  # $SUDO may be empty
case "$PM" in
  apt)    if dry; then info "[dry-run] apt-get update"; else logged $SUDO apt-get update -y || true; fi ;;
  pacman) if dry; then info "[dry-run] pacman -Syu (one full upgrade, so later installs aren't partial upgrades)"
          else info "Syncing and upgrading Arch packages once (pacman -Syu)…"
               logged $SUDO pacman -Syu --noconfirm || warn "pacman -Syu failed — package installs may fail"; fi ;;
esac

# --- core ---
info "Installing core packages…"
if [ "$PM" = brew ]; then
  pkg_install zsh git curl || warn "some core packages failed; continuing"
else
  # The install_*_release helpers unpack with tar/gzip, locate binaries with find and parse checksums
  # with awk; minimal images (openSUSE Tumbleweed) lack find and awk. Ask only for what is missing:
  # an awk may come from busybox-gawk, which conflicts with gawk and would abort the whole transaction.
  core="zsh git curl unzip fontconfig"
  have tar  || core="$core tar"
  have gzip || core="$core gzip"
  have find || core="$core findutils"
  have awk  || core="$core gawk"
  # shellcheck disable=SC2086  # word-split on purpose: one package per word
  pkg_install $core || warn "some core packages failed; continuing"
fi

# --- fzf ---
if ! have fzf; then
  info "Installing fzf…"
  if pkg_install fzf; then :
  elif [ "$OFFLINE" -eq 1 ] || [ "$PM" = brew ]; then warn "fzf failed"
  else install_fzf_release || warn "fzf failed — see https://github.com/junegunn/fzf/releases"; fi   # not packaged on RHEL 8
fi
# Debian/Ubuntu (and older Fedora/RHEL) ship an fzf without `--zsh`: fetch a current release (Linux only)
if have fzf && fzf_too_old && [ "$PM" != brew ] && [ "$OFFLINE" -eq 0 ]; then
  info "fzf $(fzf --version | awk '{print $1}') is older than 0.48 (no 'fzf --zsh') — installing a current release into ~/.local/bin…"
  install_fzf_release || warn "fzf release install failed — Ctrl-T/Alt-C need the distro's key-bindings files"
fi

# --- bat ---
if ! have bat && ! have batcat; then
  info "Installing bat…"; pkg_install bat || warn "bat failed"
fi

# --- fd (find) — Debian/Ubuntu package is 'fd-find', binary 'fdfind' ---
if ! have fd && ! have fdfind; then
  info "Installing fd…"
  if [ "$PM" = brew ]; then pkg_install fd || warn "fd failed"
  else pkg_install fd-find || pkg_install fd || warn "fd failed"; fi
fi

# --- ripgrep (rg) — fast grep ---
have rg || { info "Installing ripgrep…"; pkg_install ripgrep || warn "ripgrep failed"; }

# --- extras (skipped by --minimal) ---
if [ "$MINIMAL" -eq 0 ]; then
  # git-delta — syntax-highlighting pager for git diff/log/show
  if ! have delta; then
    info "Installing git-delta…"
    pkg_install git-delta || warn "git-delta not in your repos — see https://github.com/dandavison/delta/releases"
  fi
  # tealdeer (tldr) — simplified, offline command examples
  if ! have tldr; then
    info "Installing tealdeer (tldr)…"
    # Fedora dropped tealdeer; its `tldr` package (the official Python client) is the same command
    pkg_install tealdeer || pkg_install tldr || warn "tldr not installed — see https://github.com/tealdeer-rs/tealdeer"
  fi
  if [ "$OFFLINE" -eq 0 ] && ! dry && have tldr; then tldr --update >/dev/null 2>&1 || true; fi
  # lazygit — terminal UI for git
  if ! have lazygit; then
    info "Installing lazygit…"
    if pkg_install lazygit; then :
    elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install lazygit from your mirror"
    else install_lazygit_release || warn "lazygit failed — see https://github.com/jesseduffield/lazygit/releases"
    fi
  fi
  # atuin — shell history database (Ctrl-R). Packaged on brew/Arch/Fedora; release binary elsewhere.
  if ! have atuin; then
    info "Installing atuin…"
    if pkg_install atuin; then :
    elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install atuin from your mirror"
    elif [ "$PM" = brew ]; then warn "atuin brew install failed — see https://atuin.sh"
    else install_atuin_release || warn "atuin failed — see https://github.com/atuinsh/atuin/releases"
    fi
  fi
  # sesh — tmux session manager behind prefix+f (brew; release binary on Linux — AUR only otherwise)
  if ! have sesh; then
    info "Installing sesh…"
    if pkg_install sesh; then :
    elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install sesh from your mirror"
    elif [ "$PM" = brew ]; then warn "sesh brew install failed — see https://github.com/joshmedeski/sesh"
    else install_sesh_release || warn "sesh failed — prefix+f falls back to tmux-sessionizer"
    fi
  fi
  # superfile (spf) — TUI file manager (brew; release binary on Linux)
  if ! have spf; then
    info "Installing superfile…"
    if pkg_install superfile; then :
    elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install superfile from your mirror"
    elif [ "$PM" = brew ]; then warn "superfile brew install failed — see https://superfile.dev"
    else install_superfile_release || warn "superfile failed — see https://github.com/yorukot/superfile/releases"
    fi
  fi
  # jq / yq — JSON & YAML processing (ops staples)
  have jq || { info "Installing jq…"; pkg_install jq || warn "jq failed"; }
  have yq || { info "Installing yq…"; pkg_install yq || warn "yq not packaged — see https://github.com/mikefarah/yq"; }
  # direnv — per-directory env (.envrc, with allowlist)
  have direnv || { info "Installing direnv…"; pkg_install direnv || warn "direnv failed — see https://direnv.net"; }
  # rsync — used by the nas-sync backup helper (usually already present)
  have rsync || { info "Installing rsync…"; pkg_install rsync || warn "rsync failed"; }
  # carapace — unified completions for kubectl/aws/docker/terraform/gh, etc.
  if ! have carapace; then
    info "Installing carapace…"
    if pkg_install carapace; then :
    elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install carapace from your mirror"
    else install_carapace_release || warn "carapace failed — see https://carapace.sh"
    fi
  fi
  # tmux — persistent terminal sessions (essential over SSH)
  have tmux || { info "Installing tmux…"; pkg_install tmux || warn "tmux failed"; }
  # tmux plugins: tpm + resurrect + continuum (session persistence across reboots), each at its pins.lock
  # commit and checked against it; a re-run moves an existing clone to a pin that changed
  if have tmux && [ "$OFFLINE" -eq 0 ]; then
    for tp in $TMUX_PLUGINS; do
      dest="$HOME/.tmux/plugins/${tp#*/}"; pin="$(pin_of tmux "$tp")"
      if [ -d "$dest" ]; then
        # nothing to do without a pin, on a copy that isn't a git clone, or when already there
        [ -n "$pin" ] && [ -d "$dest/.git" ] && [ "$(git -C "$dest" rev-parse HEAD 2>/dev/null)" != "$pin" ] || continue
      fi
      if dry; then info "[dry-run] tmux plugin ${tp#*/} @ ${pin:-latest}"
      else info "tmux plugin ${tp#*/} @ ${pin:-latest}…"
        tmux_plugin_sync "$tp" "$pin" "$dest" >/dev/null 2>&1 || warn "tmux plugin ${tp#*/}: could not fetch ${pin:-the branch tip}"
      fi
    done
  fi
  # pass — GPG-encrypted Unix password store (needs your own GPG key; see SECURITY.md)
  if ! have pass; then
    info "Installing pass…"
    pkg_install pass || pkg_install password-store || warn "pass failed — see https://www.passwordstore.org"
  fi
  # fabric — run AI "patterns" as Unix filters (skip with --no-fabric; add an API
  # key afterwards via `fabric --setup`, kept in ~/.zshrc.local — never the repo)
  if [ "$NO_FABRIC" -eq 0 ] && ! have fabric; then
    info "Installing fabric…"
    if [ "$OFFLINE" -eq 1 ]; then warn "offline: install fabric from your mirror"
    else install_fabric_release || warn "fabric failed — see https://github.com/danielmiessler/fabric/releases"
    fi
  fi
  # ghostty — GPU-accelerated, platform-native terminal (client-side; skipped by --server/--no-ghostty)
  # Packaged officially on Arch and Fedora 42+; Debian/Ubuntu/openSUSE have no official package,
  # so the warn fallback points at the download page instead of piping an installer.
  if [ "$NO_GHOSTTY" -eq 0 ] && ! have_ghostty; then
    info "Installing ghostty…"
    ghostty_rc=0
    if [ "$PM" = brew ]; then run brew install --cask ghostty || ghostty_rc=$?
    else pkg_install ghostty || ghostty_rc=$?; fi
    # Judge the step by its result, not by the exit status alone: a package manager can
    # report success and still leave no terminal behind.
    if dry; then :
    elif have_ghostty; then ok "ghostty installed"
    elif [ "$ghostty_rc" -eq 0 ]; then
      warn "ghostty: the install step reported success but Ghostty is not there — see $LOGFILE or https://ghostty.org/download"
    elif [ "$PM" = brew ]; then warn "ghostty cask failed — see https://ghostty.org/download"
    else warn "ghostty not packaged here — see https://ghostty.org/download"
    fi
  fi
fi

# --- Neovim + LazyVim (skipped by --minimal / --no-nvim) ---
if [ "$MINIMAL" -eq 0 ] && [ "$NO_NVIM" -eq 0 ]; then
  info "Setting up Neovim + LazyVim…"
  if dry; then
    # don't call nvim_recent here — invoking nvim would create ~/.local/state/nvim
    info "[dry-run] install build tools + ensure Neovim >= 0.11.2 (LazyVim) + the tree-sitter CLI"
  elif [ "$PM" = brew ]; then
    have cc || warn "run 'xcode-select --install' for a C compiler (nvim treesitter/telescope)"
    nvim_recent || pkg_install neovim || warn "neovim install failed — try: brew install neovim"
  else
    pkg_install gcc make || warn "build tools (gcc/make) failed — some nvim plugins need them"
    if ! nvim_recent; then
      if [ "$OFFLINE" -eq 1 ]; then
        pkg_install neovim || warn "offline: install neovim (>= 0.11.2) from your mirror"
      else
        info "Installing a recent Neovim (LazyVim needs >= 0.11.2)…"
        install_neovim_release || warn "neovim install failed — see https://github.com/neovim/neovim/releases"
      fi
    fi
  fi
  # nvim-treesitter's `main` branch (LazyVim v16) builds parsers with this CLI, and needs >= 0.26.1:
  # the distro package is tried first, the verified release (into ~/.local/bin, first on PATH) when
  # that is missing or too old — a present-but-old CLI used to count as installed
  if ! dry && ! ts_recent; then
    if have tree-sitter; then info "tree-sitter CLI $(ts_version) is older than 0.26.1 (nvim-treesitter needs it) — installing a newer one…"
    else info "Installing the tree-sitter CLI…"; fi
    { pkg_install tree-sitter-cli && ts_recent; } || {
      if [ "$OFFLINE" -eq 1 ]; then
        warn "offline: install tree-sitter CLI >= 0.26.1 from your mirror"
      else
        { install_tree_sitter_release && ts_recent; } \
          || warn "tree-sitter CLI >= 0.26.1 not installed — nvim can't build parsers; see https://github.com/tree-sitter/tree-sitter/releases"
      fi
    }
  fi
fi

# --- eza (skip in --minimal) ---
if [ "$MINIMAL" -eq 0 ] && ! have eza; then
  info "Installing eza…"
  pkg_install eza || warn "eza not in your repos — see https://github.com/eza-community/eza"
fi

# --- starship / zoxide — prefer a signed distro/brew package; else the project's GitHub release,
#     SHA256-verified like every other download (no piped installers).  https://starship.rs
if ! have starship; then
  info "Installing starship…"
  if pkg_install starship; then :
  elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install starship from your mirror"
  else install_starship_release || warn "starship install failed — see https://github.com/starship/starship/releases"
  fi
fi
# https://github.com/ajeetdsouza/zoxide
if ! have zoxide; then
  info "Installing zoxide…"
  if pkg_install zoxide; then :
  elif [ "$OFFLINE" -eq 1 ]; then warn "offline: install zoxide from your mirror"
  else install_zoxide_release || warn "zoxide install failed — see https://github.com/ajeetdsouza/zoxide/releases"
  fi
fi

# --- release binaries already in ~/.local/bin: bring the ones older than their pin up to it ---
if [ "$OFFLINE" -eq 0 ]; then
  while read -r fn repo tbin; do
    release_skipped "$fn" && continue
    old="$(release_outdated "$repo" "$tbin")" || continue
    info "Updating $tbin ${old% *} → ${old#* } (pins.lock)…"
    "install_${fn}_release" </dev/null || warn "$tbin update failed — still at ${old% *}"
  done <<<"$RELEASE_TOOLS"
fi

# --- Nerd Font — https://github.com/ryanoasis/nerd-fonts ---
if [ "$NO_FONT" -eq 0 ]; then
  if font_present; then ok "JetBrainsMono Nerd Font already installed"
  elif dry; then info "[dry-run] install JetBrainsMono Nerd Font"
  elif [ "$PM" = brew ]; then
    info "Installing JetBrainsMono Nerd Font (cask)…"
    logged brew install --cask font-jetbrains-mono-nerd-font \
      && ok "Font installed — set your terminal font to 'JetBrainsMono Nerd Font'." \
      || warn "font cask failed; rerun with --no-font to skip"
  else
    info "Installing JetBrainsMono Nerd Font…"
    tmp="$(mktemp -d)"
    if gh_release_fetch "Nerd Font" ryanoasis/nerd-fonts JetBrainsMono.zip "$tmp/JBM.zip" SHA-256.txt; then
      FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerd"; mkdir -p "$FONT_DIR"
      unzip -oq "$tmp/JBM.zip" -d "$FONT_DIR"
      fc-cache -f >/dev/null 2>&1 || true
      ok "Font installed — set your terminal font to 'JetBrainsMono Nerd Font'."
    else
      warn "Nerd Font not installed; rerun, or --no-font to skip"
    fi
    rm -rf "$tmp"
  fi
fi

# --- symlinks. Existing real files were already saved by snapshot() into the
#     consolidated backup, so we can replace them; if a snapshot is somehow
#     missing, fall back to an in-place rename rather than lose data. ---
link() {
  local src="$1" dst="$2" rel bak
  dry && { info "[dry-run] link $dst → $src"; return 0; }
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ]; then
    rm -f "$dst"                                  # a symlink — nothing of yours to preserve
  elif [ -e "$dst" ]; then
    rel="${dst#"$HOME"/}"; bak="$BACKUP_DIR/$rel"
    if [ -e "$bak" ] || [ -L "$bak" ]; then
      rm -rf "$dst"                               # already in the backup → safe to replace
    else
      warn "no snapshot for $dst — keeping an in-place copy at $dst.pre-console.$STAMP"
      mv "$dst" "$dst.pre-console.$STAMP"
    fi
  fi
  ln -s "$src" "$dst"; ok "linked $dst"
}

info "Linking config…"
if [ "$XDG" -eq 1 ]; then
  ZDOTDIR_PATH="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"
  if dry; then
    info "[dry-run] mkdir $ZDOTDIR_PATH; ensure 'export ZDOTDIR' in ~/.zshenv"
  else
    mkdir -p "$ZDOTDIR_PATH"
    # ~/.zshenv points zsh at the XDG location; append only if OUR line is not there yet. (Matching
    # any "ZDOTDIR=" skipped it for a comment or another value, and zsh then never read the .zshrc
    # linked below.) A different live ZDOTDIR is overridden by ours, which comes later — say so.
    if ! grep -qsF "export ZDOTDIR=\"$ZDOTDIR_PATH\"" "$HOME/.zshenv"; then
      grep -qsE '^[[:space:]]*(export[[:space:]]+)?ZDOTDIR=' "$HOME/.zshenv" \
        && warn "your .zshenv already sets ZDOTDIR — the line added for --xdg comes later and wins (uninstall.sh removes only ours)"
      printf '\nexport ZDOTDIR="%s"\n' "$ZDOTDIR_PATH" >> "$HOME/.zshenv"
    fi
  fi
  link "$REPO_DIR/zsh/.zshrc"            "$ZDOTDIR_PATH/.zshrc"
else
  link "$REPO_DIR/zsh/.zshrc"            "$HOME/.zshrc"
fi
link "$REPO_DIR/starship/starship.toml"  "$CFG/starship.toml"

# lazygit config (symlink the file only, so lazygit's own state.yml stays local)
[ "$MINIMAL" -eq 0 ] && link "$REPO_DIR/lazygit/config.yml" "$CFG/lazygit/config.yml"
# tmux config. tmux >= 3.1 reads it from $CFG/tmux; older tmux reads only ~/.tmux.conf, so link that too.
# On a new tmux an existing ~/.tmux.conf is left alone but reported: tmux reads it first, ignoring ours.
if [ "$MINIMAL" -eq 0 ]; then
  link "$REPO_DIR/tmux/tmux.conf" "$CFG/tmux/tmux.conf"
  if have tmux && tmux_too_old; then
    info "tmux $(tmux -V | awk '{print $2}') predates ~/.config/tmux support — also linking ~/.tmux.conf"
    link "$REPO_DIR/tmux/tmux.conf" "$HOME/.tmux.conf"
  elif [ "$(tmux_home_conf)" = foreign ]; then
    warn "$HOME/.tmux.conf exists and tmux reads it before $CFG/tmux/tmux.conf — move it aside to use this config"
  fi
fi
# tmux-sessionizer helper on PATH (bound to prefix+f in tmux.conf)
[ "$MINIMAL" -eq 0 ] && { dry || mkdir -p "$HOME/.local/bin"; \
  link "$REPO_DIR/scripts/tmux-sessionizer.sh" "$HOME/.local/bin/tmux-sessionizer"; }
# sesh: config + the prefix+f picker (falls back to tmux-sessionizer without sesh)
[ "$MINIMAL" -eq 0 ] && { link "$REPO_DIR/sesh/sesh.toml" "$CFG/sesh/sesh.toml"; \
  link "$REPO_DIR/scripts/sesh-picker.sh" "$HOME/.local/bin/sesh-picker"; }
# WSL: Windows Terminal scheme/profile fragment (the font itself is installed on Windows by hand)
[ "$IS_WSL" -eq 1 ] && [ "$MINIMAL" -eq 0 ] && wsl_terminal_fragment
# superfile config (location differs per OS — see spf_cfg_dir)
[ "$MINIMAL" -eq 0 ] && link "$REPO_DIR/superfile/config.toml" "$(spf_cfg_dir)/config.toml"
# nas-sync helper on PATH (rsync backups/pass → a NAS; set NAS_DEST in ~/.zshrc.local)
[ "$MINIMAL" -eq 0 ] && link "$REPO_DIR/scripts/nas-sync.sh" "$HOME/.local/bin/nas-sync"
# ghostty config (client-side terminal; skipped by --minimal/--server/--no-ghostty)
[ "$MINIMAL" -eq 0 ] && [ "$NO_GHOSTTY" -eq 0 ] && \
  link "$REPO_DIR/ghostty/config" "$CFG/ghostty/config"
# alacritty config (linked whether or not alacritty is installed; skipped by --minimal/--server/--no-alacritty)
[ "$MINIMAL" -eq 0 ] && [ "$NO_ALACRITTY" -eq 0 ] && \
  link "$REPO_DIR/alacritty/alacritty.toml" "$CFG/alacritty/alacritty.toml"
# atuin config + one-time import of the history you already have (skipped by --minimal)
if [ "$MINIMAL" -eq 0 ]; then
  link "$REPO_DIR/atuin/config.toml" "$CFG/atuin/config.toml"
  link "$REPO_DIR/atuin/config.toml" "$ATUIN_DIR/config.toml"
  # imported lines bypass atuin's record-time filters, so they get pruned with the same secrets/leading-space
  # rules. Installs before 0.2.0 imported without pruning: prune an existing history once (the marker), and
  # always right after an import attempt — a partial import leaves rows behind too.
  apruned="$LOGDIR/atuin-pruned"; aprune=0
  # import only into an empty history (a dry run doesn't open the DB: it only checks that one exists)
  if have atuin && { ! atuin_db >/dev/null || { ! dry && [ -z "$(atuin_s history list --cmd-only 2>/dev/null | head -n 1)" ]; }; }; then
    # a fresh box has no shell history at all — nothing to import is not a failed import
    src=""
    if [ -f "$HOME/.zsh_history" ]; then src=zsh
    elif [ -f "$HOME/.bash_history" ] || [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/fish/fish_history" ]; then src=auto
    fi
    if [ -z "$src" ]; then :
    elif dry; then run atuin import "$src"; run atuin history prune
    else
      info "Importing existing shell history into atuin (one time)…"
      atuin import "$src" >/dev/null 2>&1 \
        || warn "atuin import failed — in a new shell run: atuin import $src && atuin history prune"
      aprune=1
    fi
  fi
  if have atuin && atuin_db >/dev/null && { [ "$aprune" -eq 1 ] || [ ! -f "$apruned" ]; }; then
    if dry; then run atuin history prune
    else
      [ "$aprune" -eq 1 ] || info "Pruning secret-looking lines from atuin's history (one time)…"
      if atuin_s history prune >/dev/null 2>&1; then
        : > "$apruned" 2>/dev/null || true
      else
        warn "atuin: pruning secret-looking history lines failed — in a new shell run: atuin history prune"
      fi
    fi
  fi
fi
# kitty config (linked whether or not kitty is installed; skipped by --minimal/--server/--no-kitty)
[ "$MINIMAL" -eq 0 ] && [ "$NO_KITTY" -eq 0 ] && \
  link "$REPO_DIR/kitty/kitty.conf" "$CFG/kitty/kitty.conf"

# Neovim / LazyVim config (whole dir; lazy-lock.json lands in the repo for version pinning)
if [ "$MINIMAL" -eq 0 ] && [ "$NO_NVIM" -eq 0 ]; then
  link "$REPO_DIR/nvim" "$CFG/nvim"
  # First plugin install, at the pinned versions. lazy.nvim's startup auto-install checks every
  # plugin out at its branch tip and rewrites lazy-lock.json — in the repo, through the symlink — so
  # a new machine got unpinned plugins and a dirty checkout. `Lazy! restore` does honour the lock:
  # let the bootstrap run, put the committed pins back, restore. First time only (no lazy.nvim yet).
  lazy_dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy"
  lock="$REPO_DIR/nvim/lazy-lock.json"
  if dry; then
    [ -d "$lazy_dir/lazy.nvim" ] || info "[dry-run] install LazyVim plugins at the lazy-lock.json commits"
  elif [ "$OFFLINE" -eq 0 ] && nvim_recent && [ -f "$lock" ] && [ ! -d "$lazy_dir/lazy.nvim" ]; then
    info "Installing LazyVim plugins at the pinned versions (one time, a minute or two)…"
    pins="$(cat "$lock")"
    nvim_quiet() {   # headless nvim → the audit log (mason is chatty); bounded where `timeout` exists
      local out=/dev/null                      # (no arrays: macOS bash 3.2 + set -u rejects an empty one)
      [ -w "$LOGFILE" ] && { out="$LOGFILE"; log "\$  nvim $*"; }
      if have timeout; then timeout 900 nvim "$@" >>"$out" 2>&1; else nvim "$@" >>"$out" 2>&1; fi
    }
    nvim_quiet --headless +qa || true             # bootstrap: lazy.nvim + plugins (at branch tips)
    printf '%s\n' "$pins" > "$lock"               # the committed pins back
    if nvim_quiet --headless "+Lazy! restore" +qa && [ -d "$lazy_dir/lazy.nvim" ] \
       && [ "$(cat "$lock")" = "$pins" ]; then
      ok "LazyVim plugins installed at the lazy-lock.json commits"
    else
      printf '%s\n' "$pins" > "$lock"
      warn "LazyVim plugin install incomplete — open nvim and run :Lazy restore (details: $LOGFILE)"
    fi
  fi
fi

# --- point git at delta via an include (non-destructive & revertible: your
#     existing ~/.gitconfig keys are untouched; drop the include to undo) ---
if have delta; then
  frag="$REPO_DIR/git/delta.gitconfig"
  if has_delta_include; then
    ok "git-delta include already active"
  elif dry; then
    info "[dry-run] add git-delta include to ~/.gitconfig"
  else
    info "Configuring git to use delta…"
    git config --global --add include.path "$frag"
    ok "git uses delta (undo: git config --global --unset-all include.path '$frag')"
  fi
fi

# --- default shell (skip if the login shell is already some zsh) ---
if [ "$NO_CHSH" -eq 0 ]; then
  ZSH_BIN="$(command -v zsh || true)"
  case "${SHELL:-}" in
    */zsh) : ;;   # already a zsh — don't force a different one (brew vs system)
    *)
      if [ -n "$ZSH_BIN" ]; then
        if dry; then info "[dry-run] chsh -s $ZSH_BIN  (set default login shell)"
        else
          info "Setting default shell to $ZSH_BIN…"
          chsh -s "$ZSH_BIN" || warn "chsh failed — run manually: chsh -s $ZSH_BIN"
        fi
      fi
      ;;
  esac
fi

echo
if dry; then
  ok   "Dry run complete — nothing was installed, linked, or changed."
  info "Re-run without --dry-run to apply, or './install.sh --doctor' to inspect the current state."
else
  ok   "Done!  Start your new shell with:  exec zsh"
  info "First zsh launch auto-installs zinit + plugins (one-time, ~10s)."
  [ "$MINIMAL" -eq 0 ] && [ "$NO_NVIM" -eq 0 ] && [ ! -d "$lazy_dir/lazy.nvim" ] && \
    info "First 'nvim' launch bootstraps LazyVim + its plugins (one-time; then run :Lazy restore for the pinned versions)."
  [ -d "$BACKUP_DIR" ] && info "Previous config backed up in: $BACKUP_DIR"
  info "Audit log: $LOGFILE"
fi
# Warnings are non-fatal and scroll past during a long run — replay them where they get read.
if [ -n "$WARNED" ]; then
  echo
  printf '%s!%s %s step(s) need attention:\n' "$(c '1;33')" "$(c 0)" "$(printf '%s' "$WARNED" | grep -c '')"
  printf '%s' "$WARNED" | sed 's/^/    - /'
fi

# Failures above are non-fatal (they only `warn`); exit success so callers/CI
# don't trip over a trailing conditional's exit status.
exit 0
