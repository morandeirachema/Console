#!/usr/bin/env bash
# screenshots.sh — regenerate docs/screenshots/*.png from real captures, without personal data.
#
#   scripts/screenshots.sh                 # every shot that has a spec below
#   scripts/screenshots.sh doctor dry-run  # just these
#   SHOTS_KEEP=1 scripts/screenshots.sh …  # keep /tmp/console-demo for inspection
#
# How: a throw-away HOME at /tmp/console-demo (generic paths in the output, no username) holds a fresh
# clone of this repo at HEAD — commit first; the prompt then shows a clean `main` — set up by
# install.sh itself. The installed tools are borrowed read-only: your ~/.local/bin through PATH (never
# a symlinked dir — install.sh writes links into the demo's ~/.local/bin, which must not be yours), the
# zinit and nvim data dirs and the fonts by symlink. atuin and zoxide get fresh databases seeded from
# the curated history below, so nothing from your own history leaks. Each shot types its command into a headless
# `tmux -L shots` pane running that zsh; `capture-pane -e` → scripts/ansi2html.py → headless Chrome.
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
  if [ -e "$SH" ]; then
    [ -f "$SH/.console-shots" ] || die "$SH exists and was not made by this script — remove it yourself"
    rm -rf "$SH"
  fi
  mkdir -p "$SH/code" "$SH/.local/share"
  : > "$SH/.console-shots"
  git clone -q "$REPO" "$SH/code/console"
  # borrow the installed tools; atuin/zoxide data stay local to $SH. ~/.local/bin is NOT symlinked:
  # install.sh links scripts into it, which would rewrite the real one (demo_env puts it on PATH instead)
  mkdir -p "$SH/.local/bin"
  for d in zinit nvim; do
    [ -d "$HOME/.local/share/$d" ] && ln -s "$HOME/.local/share/$d" "$SH/.local/share/$d"
  done
  if [ -d "$HOME/Library/Fonts" ]; then mkdir -p "$SH/Library"; ln -s "$HOME/Library/Fonts" "$SH/Library/Fonts"; fi
  local t=1700000000 c
  for c in "${HISTORY_CMDS[@]}"; do printf ': %s:0;%s\n' "$t" "$c"; t=$((t + 97)); done > "$SH/.zsh_history"
  echo "▶ setting up $SH with install.sh (links only; tools come from this machine)…"
  ( cd "$SH/code/console" && demo_env ./install.sh --no-chsh -y >"$SH/install.log" 2>&1 ) \
    || die "install.sh failed in $SH — see $SH/install.log"
  demo_env zoxide add "$SH/code/console" 2>/dev/null || true
}

REAL_BIN="$HOME/.local/bin"
demo_env() {
  env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME -u ZDOTDIR \
      -u ATUIN_SESSION -u TMUX -u ZINIT_PIN -u CONSOLE_PINS \
      PATH="$SH/.local/bin:$REAL_BIN:$PATH" HOME="$SH" TERM=xterm-256color COLORTERM=truecolor LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 "$@"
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

# safety net: the demo must never write outside $SH; compare the real ~/.local/bin before and after
real_bin_state() { ls -la "$REAL_BIN" 2>/dev/null | awk '{print $1, $NF, $(NF-1), $(NF-2)}'; }
before="$(real_bin_state)"
setup_home
[ "$(real_bin_state)" = "$before" ] || die "setup changed your real $REAL_BIN — aborting (please report)"
for n in "${names[@]}"; do
  # a spec sets COLS/ROWS and then types: a dry pass (no-op typing) reads the size, then the real one
  COLS=100; ROWS=50; DRYSPEC=1; "shot_${n//-/_}"; DRYSPEC=0
  start_pane "$COLS" "$ROWS"
  "shot_${n//-/_}"
  render "$n"
done
tm kill-server 2>/dev/null || true
[ "$(real_bin_state)" = "$before" ] || die "the shots changed your real $REAL_BIN — check it"
[ "${SHOTS_KEEP:-0}" = 1 ] && echo "▶ kept $SH" || rm -rf "$SH"
echo "✓ done — review the images before committing"
