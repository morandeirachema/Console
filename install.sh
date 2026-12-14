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
#                   and skip the curl-installer fallbacks, release binaries, and font download
#    --xdg          XDG layout: put .zshrc under ZDOTDIR=~/.config/zsh (keeps $HOME tidy)
#    --no-nvim      don't install Neovim/LazyVim or touch ~/.config/nvim
#    --no-fabric    don't install fabric (the AI-patterns CLI)
#    --no-ghostty   don't install the Ghostty terminal or link its config
#    --no-alacritty don't link the Alacritty terminal config
#    --no-kitty     don't link the kitty terminal config
#    --no-font      don't download the Nerd Font
#    --no-chsh      don't change the default login shell
#    -y|--yes       non-interactive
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
wsl_terminal_fragment() {
  local lad dir
  have cmd.exe && have wslpath || return 0
  lad="$(cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')"
  [ -n "$lad" ] || return 0
  dir="$(wslpath -u "$lad" 2>/dev/null)/Microsoft/Windows Terminal/Fragments/console"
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
  awk -v a="\"name\": \"$2\"" 'index($0, a) { f = 1 }
       f && /"digest":/ { sub(/.*"sha256:/, ""); sub(/".*/, ""); print; exit }' "$1"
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
install_lazygit_release() {   # https://github.com/jesseduffield/lazygit
  local arch tmp ver want got rel
  dry && { info "[dry-run] download + install lazygit (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="linux_x86_64" ;;   # assets were renamed to lowercase in 2026 (checksums.txt always was)
    aarch64) arch="linux_arm64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api jesseduffield/lazygit)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" jesseduffield/lazygit; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/lg.tgz" \
    "https://github.com/jesseduffield/lazygit/releases/download/v${ver}/lazygit_${ver}_${arch}.tar.gz" \
    || { rm -rf "$tmp"; return 1; }
  # verify SHA256 against the release's published checksums.txt before trusting it
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/jesseduffield/lazygit/releases/download/v${ver}/checksums.txt"; then
    want="$(grep -iE "  lazygit_${ver}_${arch}\.tar\.gz$" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/lg.tgz")"
    if [ -z "$want" ]; then
      warn "lazygit: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "lazygit checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch lazygit checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/lg.tgz" -C "$tmp" lazygit || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/lazygit" "$HOME/.local/bin/lazygit"
  rm -rf "$tmp"
}

install_atuin_release() {     # https://github.com/atuinsh/atuin/releases
  local arch tmp ver want got asset rel
  dry && { info "[dry-run] download + install atuin (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="x86_64" ;;
    aarch64) arch="aarch64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api atuinsh/atuin)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" atuinsh/atuin; rm -rf "$tmp"; return 1; }
  asset="atuin-${arch}-unknown-linux-gnu.tar.gz"
  curl -sSfL -o "$tmp/atuin.tgz" \
    "https://github.com/atuinsh/atuin/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  # each asset ships a sibling .sha256 ("<hash>  <file>") — verify before trusting it
  if curl -sSfL -o "$tmp/sum" \
       "https://github.com/atuinsh/atuin/releases/download/v${ver}/${asset}.sha256"; then
    want="$(awk '{print $1}' "$tmp/sum" | head -1)"
    got="$(sha256_of "$tmp/atuin.tgz")"
    if [ -z "$want" ]; then
      warn "atuin: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "atuin checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch atuin checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/atuin.tgz" -C "$tmp" || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"
  install "$(find "$tmp" -type f -name atuin | head -1)" "$HOME/.local/bin/atuin" || { rm -rf "$tmp"; return 1; }
  rm -rf "$tmp"
}

install_sesh_release() {      # https://github.com/joshmedeski/sesh/releases
  local arch tmp ver want got rel
  dry && { info "[dry-run] download + install sesh (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="Linux_x86_64" ;;
    aarch64) arch="Linux_arm64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api joshmedeski/sesh)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" joshmedeski/sesh; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/sesh.tgz" \
    "https://github.com/joshmedeski/sesh/releases/download/v${ver}/sesh_${arch}.tar.gz" \
    || { rm -rf "$tmp"; return 1; }
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/joshmedeski/sesh/releases/download/v${ver}/sesh_${ver}_checksums.txt"; then
    want="$(grep -E "  sesh_${arch}\.tar\.gz$" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/sesh.tgz")"
    if [ -z "$want" ]; then
      warn "sesh: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "sesh checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch sesh checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/sesh.tgz" -C "$tmp" sesh || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/sesh" "$HOME/.local/bin/sesh"
  rm -rf "$tmp"
}

install_superfile_release() { # https://github.com/yorukot/superfile/releases
  local arch tmp ver want got asset bin rel
  dry && { info "[dry-run] download + install superfile (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="amd64" ;;
    aarch64) arch="arm64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api yorukot/superfile)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" yorukot/superfile; rm -rf "$tmp"; return 1; }
  asset="superfile-linux-v${ver}-${arch}.tar.gz"
  curl -sSfL -o "$tmp/spf.tgz" \
    "https://github.com/yorukot/superfile/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/yorukot/superfile/releases/download/v${ver}/superfile-v${ver}-checksums.txt"; then
    want="$(grep -F "$asset" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/spf.tgz")"
    if [ -z "$want" ]; then
      warn "superfile: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "superfile checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch superfile checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/spf.tgz" -C "$tmp" || { rm -rf "$tmp"; return 1; }
  bin="$(find "$tmp" -type f -name spf | head -1)"
  [ -n "$bin" ] || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$bin" "$HOME/.local/bin/spf"
  rm -rf "$tmp"
}

install_fzf_release() {       # https://github.com/junegunn/fzf/releases
  local arch tmp ver want got asset rel
  dry && { info "[dry-run] download + install fzf (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="linux_amd64" ;;
    aarch64) arch="linux_arm64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api junegunn/fzf)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" junegunn/fzf; rm -rf "$tmp"; return 1; }
  asset="fzf-${ver}-${arch}.tar.gz"
  curl -sSfL -o "$tmp/fzf.tgz" \
    "https://github.com/junegunn/fzf/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/junegunn/fzf/releases/download/v${ver}/fzf_${ver}_checksums.txt"; then
    want="$(grep -F "$asset" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/fzf.tgz")"
    if [ -z "$want" ]; then
      warn "fzf: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "fzf checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch fzf checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/fzf.tgz" -C "$tmp" fzf || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/fzf" "$HOME/.local/bin/fzf"
  rm -rf "$tmp"
}
# fzf older than 0.48 has no `fzf --zsh`; the shell then needs the distro's key-bindings files,
# which minimal/cloud/container images strip with /usr/share/doc — so Ctrl-T/Alt-C would be dead.
fzf_too_old() {
  local v; v="$(fzf --version 2>/dev/null | awk '{print $1}')"
  [ -n "$v" ] || return 0
  [ "$(printf '%s\n0.48.0\n' "$v" | sort -V | head -1)" != "0.48.0" ]
}

install_carapace_release() {  # https://github.com/carapace-sh/carapace-bin
  local arch tmp ver want got rel
  dry && { info "[dry-run] download + install carapace (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  arch="amd64" ;;
    aarch64) arch="arm64" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api carapace-sh/carapace-bin)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" carapace-sh/carapace-bin; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/cb.tgz" \
    "https://github.com/carapace-sh/carapace-bin/releases/download/v${ver}/carapace-bin_${ver}_linux_${arch}.tar.gz" \
    || { rm -rf "$tmp"; return 1; }
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/carapace-sh/carapace-bin/releases/download/v${ver}/carapace-bin_${ver}_checksums.txt"; then
    want="$(grep -F "carapace-bin_${ver}_linux_${arch}.tar.gz" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/cb.tgz")"
    if [ -z "$want" ]; then
      warn "carapace: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "carapace checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch carapace checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/cb.tgz" -C "$tmp" carapace || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/carapace" "$HOME/.local/bin/carapace"
  rm -rf "$tmp"
}

install_fabric_release() {    # https://github.com/danielmiessler/fabric
  local os arch asset tmp ver want got rel
  case "$(uname -s)" in
    Linux)  os="Linux" ;;
    Darwin) os="Darwin" ;;
    *) return 1 ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64)  arch="x86_64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) return 1 ;;
  esac
  dry && { info "[dry-run] download + install fabric (GitHub release)"; return 0; }
  asset="fabric_${os}_${arch}.tar.gz"
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api danielmiessler/fabric)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" danielmiessler/fabric; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/fabric.tgz" \
    "https://github.com/danielmiessler/fabric/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  # verify SHA256 against the release's published checksums before trusting it
  if curl -sSfL -o "$tmp/sums" \
       "https://github.com/danielmiessler/fabric/releases/download/v${ver}/fabric_${ver}_checksums.txt"; then
    want="$(grep -F "$asset" "$tmp/sums" | awk '{print $1}' | head -1)"
    got="$(sha256_of "$tmp/fabric.tgz")"
    if [ -z "$want" ]; then
      warn "fabric: asset not listed in the release checksums — refusing to install"; rm -rf "$tmp"; return 1
    elif [ "$want" != "$got" ]; then
      warn "fabric checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "could not fetch fabric checksums — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/fabric.tgz" -C "$tmp" fabric || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/fabric" "$HOME/.local/bin/fabric"
  rm -rf "$tmp"
}

install_neovim_release() {    # https://github.com/neovim/neovim/releases
  local asset tmp rel ver want got
  dry && { info "[dry-run] download + install Neovim (GitHub release)"; return 0; }
  case "$(uname -m)" in
    x86_64)  asset="nvim-linux-x86_64.tar.gz" ;;
    aarch64) asset="nvim-linux-arm64.tar.gz" ;;
    *) return 1 ;;
  esac
  tmp="$(mktemp -d)"
  # one API response pins the release: the tag we download and the digest we check come from it
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api neovim/neovim)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" neovim/neovim; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/nvim.tgz" "https://github.com/neovim/neovim/releases/download/${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  # SHA256: GitHub's per-asset digest (neovim stopped publishing <asset>.sha256sum files, which is
  # what this used to fetch — so the fallback refused every install); the sidecar file, if a
  # release still has one, is the second source.
  want="$(gh_asset_digest "$rel" "$asset")"
  if [ -z "$want" ] && curl -sSfL -o "$tmp/nvim.sha" \
       "https://github.com/neovim/neovim/releases/download/${ver}/${asset}.sha256sum" 2>/dev/null; then
    want="$(awk '{print $1}' "$tmp/nvim.sha" | head -1)"
  fi
  got="$(sha256_of "$tmp/nvim.tgz")"
  if [ -z "$want" ]; then
    warn "neovim: no SHA256 published for $asset ($ver) — refusing to install"; rm -rf "$tmp"; return 1
  elif [ "$want" != "$got" ]; then
    warn "neovim checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/nvim.tgz" -C "$tmp" || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; rm -rf "$HOME/.local/nvim-dist"
  mv "$tmp/${asset%.tar.gz}" "$HOME/.local/nvim-dist"   # the tarball unpacks to its own basename
  ln -sf "$HOME/.local/nvim-dist/bin/nvim" "$HOME/.local/bin/nvim"
  rm -rf "$tmp"
}

install_tree_sitter_release() {  # https://github.com/tree-sitter/tree-sitter/releases
  # nvim-treesitter's `main` branch shells out to the tree-sitter CLI to build
  # parsers; without it :TSInstall can't compile anything.
  local os arch asset tmp ver rel want got
  case "$(uname -s)" in
    Linux)  os="linux" ;;
    Darwin) os="macos" ;;
    *) return 1 ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64)  arch="x64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) return 1 ;;
  esac
  dry && { info "[dry-run] download + install the tree-sitter CLI (GitHub release)"; return 0; }
  asset="tree-sitter-${os}-${arch}.gz"
  tmp="$(mktemp -d)"
  rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api tree-sitter/tree-sitter)" \
    || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" tree-sitter/tree-sitter; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/ts.gz" \
    "https://github.com/tree-sitter/tree-sitter/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  # tree-sitter ships no checksum file; verify against GitHub's per-asset digest
  want="$(gh_asset_digest "$rel" "$asset")"
  if [ -n "$want" ]; then
    got="$(sha256_of "$tmp/ts.gz")"
    if [ "$want" != "$got" ]; then
      warn "tree-sitter checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
    fi
  else
    warn "no SHA256 digest for $asset in the release metadata — refusing to install"; rm -rf "$tmp"; return 1
  fi
  gunzip -c "$tmp/ts.gz" > "$tmp/tree-sitter" || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/tree-sitter" "$HOME/.local/bin/tree-sitter"
  rm -rf "$tmp"
}

# starship / zoxide: static musl tarballs, verified against GitHub's per-asset digest (starship's
# .sha256 sidecar as the second source). Return 2 on an architecture with no release asset — the only
# case where the caller may still use the project's piped installer; 1 on any other failure,
# including a checksum mismatch (never retried through `curl | sh`).
install_starship_release() {  # https://github.com/starship/starship/releases
  local arch asset tmp rel ver want got
  case "$(uname -m)" in
    x86_64|amd64)  arch="x86_64" ;;
    aarch64|arm64) arch="aarch64" ;;
    *) return 2 ;;
  esac
  dry && { info "[dry-run] download + install starship (GitHub release)"; return 0; }
  asset="starship-${arch}-unknown-linux-musl.tar.gz"
  tmp="$(mktemp -d)"; rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api starship/starship)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" starship/starship; rm -rf "$tmp"; return 1; }
  curl -sSfL -o "$tmp/st.tgz" "https://github.com/starship/starship/releases/download/${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  want="$(gh_asset_digest "$rel" "$asset")"
  if [ -z "$want" ] && curl -sSfL -o "$tmp/st.sha" \
       "https://github.com/starship/starship/releases/download/${ver}/${asset}.sha256" 2>/dev/null; then
    want="$(awk '{print $1}' "$tmp/st.sha" | head -1)"
  fi
  got="$(sha256_of "$tmp/st.tgz")"
  if [ -z "$want" ]; then
    warn "starship: no SHA256 published for $asset ($ver) — refusing to install"; rm -rf "$tmp"; return 1
  elif [ "$want" != "$got" ]; then
    warn "starship checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
  fi
  tar xzf "$tmp/st.tgz" -C "$tmp" starship || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/starship" "$HOME/.local/bin/starship"
  rm -rf "$tmp"
}

install_zoxide_release() {    # https://github.com/ajeetdsouza/zoxide/releases
  local arch asset tmp rel ver want got
  case "$(uname -m)" in
    x86_64|amd64)  arch="x86_64" ;;
    aarch64|arm64) arch="aarch64" ;;
    *) return 2 ;;
  esac
  dry && { info "[dry-run] download + install zoxide (GitHub release)"; return 0; }
  tmp="$(mktemp -d)"; rel="$tmp/release.json"
  gh_curl -o "$rel" "$(release_api ajeetdsouza/zoxide)" || { rm -rf "$tmp"; return 1; }
  ver="$(sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' "$rel" | head -1)"
  [ -n "$ver" ] || { api_fail "$rel" ajeetdsouza/zoxide; rm -rf "$tmp"; return 1; }
  asset="zoxide-${ver}-${arch}-unknown-linux-musl.tar.gz"
  curl -sSfL -o "$tmp/zx.tgz" "https://github.com/ajeetdsouza/zoxide/releases/download/v${ver}/${asset}" \
    || { rm -rf "$tmp"; return 1; }
  want="$(gh_asset_digest "$rel" "$asset")"; got="$(sha256_of "$tmp/zx.tgz")"
  if [ -z "$want" ]; then
    warn "zoxide: no SHA256 published for $asset — refusing to install"; rm -rf "$tmp"; return 1
  elif [ "$want" != "$got" ]; then
    warn "zoxide checksum mismatch — refusing to install"; rm -rf "$tmp"; return 1
  fi
  mkdir "$tmp/x" && tar xzf "$tmp/zx.tgz" -C "$tmp/x" || { rm -rf "$tmp"; return 1; }
  [ -f "$tmp/x/zoxide" ] || { rm -rf "$tmp"; return 1; }
  mkdir -p "$HOME/.local/bin"; install "$tmp/x/zoxide" "$HOME/.local/bin/zoxide"
  rm -rf "$tmp"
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
    pacman) logged $SUDO pacman -Syu --needed --noconfirm "$@";;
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
  for t in fzf zoxide eza rg delta lazygit atuin sesh spf jq yq direnv carapace tmux pass fabric; do
    if have "$t"; then dg "$t"
    elif [ "$t" = fabric ] && [ "$NO_FABRIC" -eq 1 ]; then do_ "fabric not installed (optional: --no-fabric)"
    elif [ "$MINIMAL" -eq 1 ] && ! case "$t" in fzf|zoxide|rg) false ;; *) true ;; esac; then dn "$t missing"
    elif [ "$MINIMAL" -eq 1 ]; then do_ "$t not installed (optional: --minimal)"
    else dn "$t missing"; fi
  done
  # Debian/Ubuntu ship bat as `batcat` and fd as `fdfind`; count either as present.
  have bat && dg "bat" || { have batcat && dg "bat (batcat)" || dn "bat missing"; }
  have fd  && dg "fd"  || { have fdfind && dg "fd (fdfind)"  || dn "fd missing"; }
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
  elif [ "$NO_NVIM" -eq 1 ]; then do_ "nvim not installed (optional: --no-nvim)"
  else dn "nvim missing"; fi
  if ts_recent; then dg "tree-sitter CLI $(ts_version)"
  elif have tree-sitter; then dn "tree-sitter CLI $(ts_version) is older than 0.26.1 (nvim-treesitter can't build parsers) — re-run ./install.sh"
  elif [ "$NO_NVIM" -eq 1 ]; then do_ "tree-sitter CLI not installed (optional: --no-nvim)"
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
  if grep -qxF "$REPO_DIR/git/delta.gitconfig" < <(git config --global --get-all include.path 2>/dev/null); then
    dg "git-delta include active"
  else dn "git-delta include not set (delta not installed, or install not run)"; fi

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

if [ "$PM" = apt ]; then
  # shellcheck disable=SC2086  # $SUDO may be empty
  if dry; then info "[dry-run] apt-get update"; else logged $SUDO apt-get update -y || true; fi
fi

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
have fzf || { info "Installing fzf…"; pkg_install fzf || warn "fzf failed"; }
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
  # tmux plugins: tpm + resurrect + continuum (session persistence across reboots)
  if have tmux && [ "$OFFLINE" -eq 0 ]; then
    for tp in tmux-plugins/tpm tmux-plugins/tmux-resurrect tmux-plugins/tmux-continuum; do
      dest="$HOME/.tmux/plugins/${tp#*/}"
      if [ -d "$dest" ]; then :
      elif dry; then info "[dry-run] clone tmux plugin ${tp#*/}"
      else info "Cloning tmux plugin ${tp#*/}…"
        if git clone --depth 1 "https://github.com/$tp" "$dest" >/dev/null 2>&1; then
          # a --depth 1 clone holds only the tip: fetch the pinned commit (pins.lock) and check it out
          pin="$(pin_of tmux "$tp")"
          if [ -n "$pin" ] && ! { git -C "$dest" fetch -q --depth 1 origin "$pin" 2>/dev/null \
                                  && git -C "$dest" checkout -q FETCH_HEAD 2>/dev/null; }; then
            warn "tmux plugin ${tp#*/}: pinned commit ${pin:0:12} not fetchable — left at the branch tip"
          fi
        else warn "tmux plugin ${tp#*/} clone failed"; fi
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

# --- starship / zoxide — a signed distro/brew package first, else the SHA256-verified release
#     into ~/.local/bin. The projects' piped installers remain only for a CPU with no release
#     asset (helper rc 2), labelled as such.  https://starship.rs · https://github.com/ajeetdsouza/zoxide
if ! have starship; then
  info "Installing starship…"
  pkg_install starship || {
    if [ "$OFFLINE" -eq 1 ]; then
      warn "offline: install starship from your mirror"
    else
      rc=0; install_starship_release || rc=$?
      if [ "$rc" -eq 2 ]; then
        warn "starship: no release build for $(uname -m) — using the official installer (curl | sh)"
        mkdir -p "$HOME/.local/bin"   # the installer refuses a --bin-dir that does not exist yet
        curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" \
          || warn "starship install failed"
      elif [ "$rc" -ne 0 ]; then warn "starship install failed — see https://starship.rs"
      fi
    fi
  }
fi

if ! have zoxide; then
  info "Installing zoxide…"
  pkg_install zoxide || {
    if [ "$OFFLINE" -eq 1 ]; then
      warn "offline: install zoxide from your mirror"
    else
      rc=0; install_zoxide_release || rc=$?
      if [ "$rc" -eq 2 ]; then
        warn "zoxide: no release build for $(uname -m) — using the official installer (curl | sh)"
        curl -fsSL https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh | sh \
          || warn "zoxide install failed"
      elif [ "$rc" -ne 0 ]; then warn "zoxide install failed — see https://github.com/ajeetdsouza/zoxide"
      fi
    fi
  }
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
    FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerd"
    mkdir -p "$FONT_DIR"; tmp="$(mktemp -d)"
    nf_tag="$(pin_of release ryanoasis/nerd-fonts)"
    if [ -n "$nf_tag" ]; then nf="https://github.com/ryanoasis/nerd-fonts/releases/download/$nf_tag"
    else nf="https://github.com/ryanoasis/nerd-fonts/releases/latest/download"; fi
    if curl -sSfL -o "$tmp/JBM.zip" \
        "$nf/JetBrainsMono.zip"; then
      # nerd-fonts publishes SHA-256.txt per release — verify like the other downloads
      want=""; got="$(sha256_of "$tmp/JBM.zip")"
      if curl -sSfL -o "$tmp/SHA-256.txt" \
          "$nf/SHA-256.txt"; then
        want="$(grep -E 'JetBrainsMono\.zip$' "$tmp/SHA-256.txt" | awk '{print $1}' | head -1)"
      fi
      if [ -z "$want" ]; then
        warn "no checksum available for JetBrainsMono.zip — refusing to install (rerun, or --no-font)"
      elif [ "$want" != "$got" ]; then
        warn "Nerd Font checksum mismatch — refusing to install (rerun, or --no-font)"
      else
        unzip -oq "$tmp/JBM.zip" -d "$FONT_DIR"
        fc-cache -f >/dev/null 2>&1 || true
        ok "Font installed — set your terminal font to 'JetBrainsMono Nerd Font'."
      fi
    else
      warn "font download failed; rerun with --no-font to skip"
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
# tmux config
[ "$MINIMAL" -eq 0 ] && link "$REPO_DIR/tmux/tmux.conf" "$CFG/tmux/tmux.conf"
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
  if grep -qxF "$frag" < <(git config --global --get-all include.path 2>/dev/null); then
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
