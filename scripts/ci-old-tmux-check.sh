#!/usr/bin/env bash
# CI helper — tmux < 3.1 (RHEL/Rocky/Alma 8 ship 2.7) reads only ~/.tmux.conf, so install.sh links it
# there too. Prove it on a real old tmux: the link exists, a server started WITHOUT -f picks the config
# up, the config has no command that tmux rejects, tpm loads the plugins,
# the prefix+f picker opens (tmux < 3.2 has no popups), and uninstall removes the link.
# Run from the repo root AFTER a non-minimal ./install.sh; it uninstalls at the end.
# Usage: scripts/ci-old-tmux-check.sh <distro-name>
# Only tmux is asserted: many of the other extras are not packaged for EL8 without EPEL.
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
export TMUX_TMPDIR="${TMUX_TMPDIR:-/tmp}"
name="${1:-?}"
fail=0
ok()  { printf '  \xe2\x9c\x93 %s\n' "$1"; }
bad() { printf '  \xe2\x9c\x97 %s\n' "$1"; fail=1; }
t() { tmux -L ci-old "$@"; }

command -v tmux >/dev/null || { echo "::error::tmux missing"; exit 1; }
v="$(tmux -V | awk '{print $2}')"
if [ "$(printf '%s\n3.1\n' "$v" | sort -V | head -1)" = "3.1" ]; then
  echo "::error::tmux $v is not older than 3.1 — this job no longer proves anything; use an older image"; exit 1
fi
ok "tmux $v is older than 3.1"

[ "$(readlink "$HOME/.tmux.conf")" = "$PWD/tmux/tmux.conf" ] \
  && ok "$HOME/.tmux.conf → repo" || bad "$HOME/.tmux.conf is not linked to the repo"

# no -f: the server has to find the config by itself
t new-session -d -s ci 'sleep 60' || bad "tmux did not start"
grep -q sesh-picker < <(t list-keys 2>/dev/null) \
  && ok "config read without -f (prefix+f → sesh-picker)" || bad "tmux did not read ~/.tmux.conf"

# loaded from a client, tmux reports a bad option or command on the terminal instead of inside a pane
out="$(t source-file "$HOME/.tmux.conf" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "tmux $v accepts every line of the config" \
  || bad "tmux $v rejects part of the config (exit $rc): $out"

# tpm runs in the background after the config is read, so poll briefly
loaded=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q resurrect < <(t list-keys 2>/dev/null) && { loaded=1; break; }; sleep 1
done
[ "$loaded" -eq 1 ] && ok "tpm loads tmux-resurrect" || bad "tpm did not load tmux-resurrect"

# what prefix+f runs: no popups before tmux 3.2, so the picker must open in a window of its own
for c in fzf sesh; do command -v "$c" >/dev/null && ok "$c installed" || bad "$c missing (the picker needs it)"; done
said="$(t run-shell "$HOME/.local/bin/sesh-picker" 2>&1)"
picker=0; pane=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pane="$(t capture-pane -p -t ci:sesh 2>&1)"
  grep -q 'sesh>' <<<"$pane" && { picker=1; break; }; sleep 1
done
[ "$picker" -eq 1 ] && ok "sesh-picker opens in a window (no popups in tmux $v)" \
  || bad "sesh-picker did not open: $pane; it said: ${said:-nothing}; windows: $(t list-windows -a 2>&1)"
t kill-server 2>/dev/null

# doctor's own exit code is not asserted (see the header), only its line about this link
doc="$(./install.sh --doctor --no-nvim --no-font --no-chsh 2>/dev/null)"
grep -qF '.tmux.conf → repo' <<<"$doc" && ok "--doctor reports the link" || bad "--doctor does not report ~/.tmux.conf as linked"

./uninstall.sh >/dev/null 2>&1 || bad "uninstall failed"
[ -L "$HOME/.tmux.conf" ] || [ -e "$HOME/.tmux.conf" ] && bad "uninstall left ~/.tmux.conf" || ok "uninstall removed ~/.tmux.conf"

if [ "$fail" -eq 0 ]; then echo "old tmux OK on $name"; exit 0; else echo "old tmux FAILED on $name"; exit 1; fi
