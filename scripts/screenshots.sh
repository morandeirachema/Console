#!/usr/bin/env bash
# screenshots.sh — regenerate docs/screenshots/*.png from real captures, without personal data.
#
#   scripts/screenshots.sh                 # every shot that has a spec below
#   scripts/screenshots.sh doctor dry-run  # just these
#   SHOTS_KEEP=1 scripts/screenshots.sh …  # keep /tmp/console-demo for inspection
#
# How: a throw-away HOME at /tmp/console-demo (generic paths in the output, no username) holds a fresh
# clone of this repo at HEAD — commit first; the prompt then shows a clean `main` — set up by
# install.sh itself (`--no-nvim --no-font`, links only). The installed tools are borrowed read-only: your
# ~/.local/bin through PATH (never a symlinked dir — install.sh writes links into the demo's ~/.local/bin,
# which must not be yours), the zinit data dir and the fonts by symlink. Isolation:
#   - every command runs in an EMPTY environment plus a short whitelist (demo_env), so HISTFILE, ATUIN_*,
#     _ZO_DATA_DIR, XDG_* and friends from your shell can't point the demo at your own data;
#   - during setup, sudo and every package manager on PATH are stand-ins that refuse, so a missing or
#     outdated tool is a warning in $SH/install.log, never a system-wide install or upgrade;
#   - $SH is created with a plain mkdir (fails if anything — e.g. a planted symlink — is already there);
#   - your real ~/.local/bin, ~/.config, ~/.local/share/nvim and dotfiles are compared before and after.
# atuin and zoxide get fresh databases seeded from the curated history below, so nothing from your own
# history leaks. Each shot types its command into a headless `tmux -L shots` pane running that zsh;
# `capture-pane -e` → scripts/ansi2html.py → headless Chrome.
#
# Needs: tmux, zsh, git, python3, Chrome/Chromium (CHROME=/path overrides the lookup), and a machine
# where ./install.sh has run (the tools the shots show must exist).
#
# Adding a shot: write shot_<name> (dashes become underscores) that sets COLS/ROWS, calls
# `type_cmd "<command>"` and `wait_s <seconds>`; the file is docs/screenshots/<name>.png.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
OUT="$REPO/docs/screenshots"
SH=/tmp/console-demo
SOCK=shots

die() { echo "screenshots: $*" >&2; exit 1; }
for t in tmux zsh git python3; do command -v "$t" >/dev/null || die "$t is required"; done
CHROME="${CHROME:-}"
if [ -z "$CHROME" ]; then
  for c in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
           "/Applications/Chromium.app/Contents/MacOS/Chromium" google-chrome chromium chromium-browser; do
    if [ -x "$c" ] || command -v "$c" >/dev/null 2>&1; then CHROME="$c"; break; fi
  done
fi
[ -n "$CHROME" ] || die "Chrome/Chromium not found (set CHROME=/path/to/chrome)"
[ -z "$(git -C "$REPO" status --porcelain)" ] || echo "screenshots: note — uncommitted changes are NOT in the shots (they use a clone of HEAD)" >&2

# ---------------------------------------------------------------------------------------------------
# shot specs
# ---------------------------------------------------------------------------------------------------
shot_doctor()  { COLS=100; ROWS=80; type_cmd "./install.sh --doctor"; wait_s 6; }
shot_dry_run() { COLS=100; ROWS=80; type_cmd "./install.sh --dry-run | head -60"; wait_s 8; }

# commands a demo user plausibly ran — the only history atuin/zoxide/autosuggestions can show
HISTORY_CMDS=(
  "git status" "git log --oneline -5" "lazygit" "nvim README.md" "tmux new -s work"
  "kubectl get pods -A" "docker compose up -d" "terraform plan" "ssh web-01" "make test"
  "./install.sh --doctor" "z console" "eza -la --git" "bat install.sh" "rg TODO"
)

# ---------------------------------------------------------------------------------------------------
setup_home() {
  if [ -e "$SH" ] || [ -L "$SH" ]; then
    { [ -d "$SH" ] && [ ! -L "$SH" ] && [ -O "$SH" ] && [ -f "$SH/.console-shots" ]; } \
      || die "$SH exists and was not made by this script — remove it yourself"
    rm -rf "$SH"
  fi
  # /tmp is shared: no -p, so this fails if someone else got there first; sticky /tmp keeps it ours after
  ( umask 077; mkdir "$SH" ) || die "could not create $SH"
  mkdir -p "$SH/code" "$SH/.local/share" "$SH/.config"
  : > "$SH/.console-shots"
  git clone -q "$REPO" "$SH/code/console"
  # borrow the installed tools; atuin/zoxide data stay local to $SH. ~/.local/bin is NOT symlinked:
  # install.sh links scripts into it, which would rewrite the real one (demo_env puts it on PATH instead)
  mkdir -p "$SH/.local/bin"
  for d in zinit fonts; do
    [ -d "$HOME/.local/share/$d" ] && ln -s "$HOME/.local/share/$d" "$SH/.local/share/$d"
  done
  if [ -d "$HOME/Library/Fonts" ]; then mkdir -p "$SH/Library"; ln -s "$HOME/Library/Fonts" "$SH/Library/Fonts"; fi
  local t=1700000000 c
  for c in "${HISTORY_CMDS[@]}"; do printf ': %s:0;%s\n' "$t" "$c"; t=$((t + 97)); done > "$SH/.zsh_history"
  # stand-ins for sudo and the package managers, on PATH for the setup run only
  local guard="$SH/.shots-guard" g
  mkdir -p "$guard"
  for g in sudo brew apt-get apt dnf pacman zypper; do
    printf '#!/bin/sh\necho "screenshots: blocked: %s $*" >&2\nexit 1\n' "$g" > "$guard/$g"
    chmod +x "$guard/$g"
  done
  echo "▶ setting up $SH with install.sh (links only; tools come from this machine)…"
  ( cd "$SH/code/console" && DEMO_PATH="$guard:$DEMO_PATH" demo_env ./install.sh --no-chsh --no-nvim --no-font -y \
      >"$SH/install.log" 2>&1 ) || die "install.sh failed in $SH — see $SH/install.log"
  rm -rf "$guard"
  # the nvim config link without the nvim step (whose first install would fill an nvim data dir)
  ln -s "$SH/code/console/nvim" "$SH/.config/nvim"
  demo_env zoxide add "$SH/code/console" 2>/dev/null || true
}

REAL_BIN="$HOME/.local/bin"
DEMO_PATH="$SH/.local/bin:$REAL_BIN:$PATH"
# an empty environment plus a whitelist: nothing from your shell (HISTFILE, ATUIN_*, _ZO_*, XDG_*, ZDOTDIR,
# TMUX, ZINIT_PIN, CONSOLE_PINS…) reaches the demo. TMPDIR/TMUX_TMPDIR keep tm() on the same tmux socket.
demo_env() {
  local extra=()
  [ -n "${TMUX_TMPDIR:-}" ] && extra+=("TMUX_TMPDIR=$TMUX_TMPDIR")
  # PWD too: without it bash resolves /tmp to /private/tmp (macOS), and the links stop matching the repo path
  env -i PWD="$PWD" HOME="$SH" USER="${USER:-demo}" LOGNAME="${LOGNAME:-${USER:-demo}}" SHELL="${SHELL:-/bin/sh}" \
      TMPDIR="${TMPDIR:-/tmp}" PATH="$DEMO_PATH" TERM=xterm-256color COLORTERM=truecolor \
      LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 ${extra[@]+"${extra[@]}"} "$@"
}

tm() { tmux -L "$SOCK" "$@"; }

DRYSPEC=0
type_cmd() { [ "$DRYSPEC" = 1 ] && return 0; tm send-keys -t shot -l "$1"; tm send-keys -t shot Enter; }
wait_s()   { [ "$DRYSPEC" = 1 ] && return 0; sleep "$1"; }

start_pane() {   # COLS ROWS
  tm kill-server 2>/dev/null || true
  local conf="$SH/tmux-shots.conf"
  printf '%s\n' 'set -g status off' 'set -g escape-time 0' 'set -g default-terminal "tmux-256color"' \
                'set -ga terminal-overrides ",*:Tc"' > "$conf"
  demo_env tmux -L "$SOCK" -f "$conf" new-session -d -s shot -x "$1" -y "$2" -c "$SH/code/console" "zsh -i"
  local _
  for _ in $(seq 1 40); do   # the prompt is up and zinit's turbo plugins had a moment to load
    grep -q '❯' < <(tm capture-pane -p -t shot) && break; sleep 0.5
  done
  sleep 3; tm send-keys -t shot C-l; sleep 1
}

render() {   # name
  local name="$1" cap="$SH/$1.ansi" page="$SH/$1.html" w h
  tm capture-pane -e -p -t shot > "$cap"
  read -r w h < <(python3 -I "$REPO/scripts/ansi2html.py" "$cap" "$page" "$COLS")
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --default-background-color=00000000 --window-size="$w,$h" --screenshot="$OUT/$name.png" \
    "file://$page" >/dev/null 2>&1 || die "Chrome could not render $name"
  echo "  ✓ docs/screenshots/$name.png ($((w * 2))x$((h * 2)))"
}

names=("$@")
if [ "${#names[@]}" -eq 0 ]; then
  while read -r f; do n="${f#shot_}"; names+=("${n//_/-}"); done < <(declare -F | awk '{print $3}' | grep '^shot_')
fi
for n in "${names[@]}"; do declare -F "shot_${n//-/_}" >/dev/null || die "no spec for '$n' (write shot_${n//-/_})"; done

# safety net: the demo must never write outside $SH. install.sh writes symlinks, ~/.gitconfig/~/.zshenv and,
# for nvim, a data dir: compare those in your real HOME before and after (not live data your shell updates)
real_state() {
  local d f
  for d in "$REAL_BIN" "${XDG_CONFIG_HOME:-$HOME/.config}" "$HOME/Library/Fonts"; do
    find "$d" -maxdepth 3 -type l 2>/dev/null | sort | while read -r f; do echo "$f -> $(readlink "$f")"; done
  done
  ls -1 "${XDG_DATA_HOME:-$HOME/.local/share}/nvim" "${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy" 2>/dev/null
  for f in .zshrc .zshenv .gitconfig .tmux.conf; do
    if [ -L "$HOME/$f" ]; then echo "$f -> $(readlink "$HOME/$f")"
    elif [ -f "$HOME/$f" ]; then echo "$f $(cksum < "$HOME/$f")"; fi
  done
}
before="$(real_state)"
setup_home
[ "$(real_state)" = "$before" ] || die "setup changed your real HOME — aborting (please report): $(diff <(echo "$before") <(real_state) | head -20)"
for n in "${names[@]}"; do
  # a spec sets COLS/ROWS and then types: a dry pass (no-op typing) reads the size, then the real one
  COLS=100; ROWS=50; DRYSPEC=1; "shot_${n//-/_}"; DRYSPEC=0
  start_pane "$COLS" "$ROWS"
  "shot_${n//-/_}"
  render "$n"
done
tm kill-server 2>/dev/null || true
[ "$(real_state)" = "$before" ] || die "the shots changed your real HOME — check it: $(diff <(echo "$before") <(real_state) | head -20)"
[ "${SHOTS_KEEP:-0}" = 1 ] && echo "▶ kept $SH" || rm -rf "$SH"
echo "✓ done — review the images before committing"
