#!/usr/bin/env bash
# CI helper — the install/uninstall lifecycle promises: a second run is idempotent (no duplicate
# git include, no second backup), tmux.conf loads with prefix+f wired, sesh-picker runs,
# uninstall is idempotent and removes the include, and the README restore recipe works.
# Run from the repo root AFTER ./install.sh and scripts/ci-extras-check.sh; it uninstalls at the end.
# Usage: scripts/ci-lifecycle-check.sh <distro-name> [install flags…]
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
name="${1:-?}"; shift || true
flags=("$@"); [ ${#flags[@]} -eq 0 ] && flags=(--no-nvim --no-font --no-chsh -y)
fail=0
ok()  { printf '  \xe2\x9c\x93 %s\n' "$1"; }
bad() { printf '  \xe2\x9c\x97 %s\n' "$1"; fail=1; }

# --- a machine first set up before 0.2.0: atuin holds imported history that was never pruned ---
apruned="${XDG_STATE_HOME:-$HOME/.local/state}/console/atuin-pruned"
legacy=0
if command -v atuin >/dev/null && [[ " ${flags[*]} " != *" --minimal "* ]]; then
  if [ -f "$HOME/.atuin/data/history.db" ] || [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/atuin/history.db" ]; then
    [ -f "$apruned" ] && ok "atuin prune marker written by the first run" || bad "first run left no atuin prune marker"
  fi
  rm -f "$apruned"
  hf="$(mktemp)"; printf ': 1700000100:0;export AWS_SECRET_ACCESS_KEY=AKIAIOSFODNN7LEGACY1\n' > "$hf"
  HISTFILE="$hf" atuin import zsh >/dev/null 2>&1 && legacy=1 || bad "could not seed an unpruned atuin line"
  rm -f "$hf"
fi

# --- second run: idempotent ---
./install.sh "${flags[@]}" >/dev/null 2>&1 || bad "second install run failed"
if [ "$legacy" -eq 1 ]; then
  if grep -qF AKIAIOSFODNN7LEGACY1 < <(ATUIN_SESSION="$(atuin uuid)" atuin search --cmd-only AKIAIOSFODNN7LEGACY1 2>/dev/null)
  then bad "re-run left an old unpruned secret in atuin"; else ok "re-run pruned an old unpruned atuin history"; fi
  [ -f "$apruned" ] && ok "atuin prune marker restored" || bad "re-run wrote no atuin prune marker"
fi
n="$(git config --global --get-all include.path 2>/dev/null | grep -c delta.gitconfig)"
[ "$n" -eq 1 ] && ok "git-delta include present exactly once after two runs" || bad "git-delta include count is $n"
# every run snapshots ~/.gitconfig and ~/.zshenv (the files it edits), so a second backup dir is
# expected — but it must not contain a config the first run already turned into a symlink
newest="$(ls -1dt "$HOME"/backup/zsh/*/ 2>/dev/null | head -1)"
if [ -e "$newest/.zshrc" ] || [ -L "$newest/.zshrc" ]; then bad "second run re-backed-up ~/.zshrc (it should be our symlink by then)"
else ok "second run backed up nothing it had already linked"; fi
# --doctor is clean right after an install with the same flags
if ./install.sh --doctor "${flags[@]}" >/dev/null 2>&1; then ok "--doctor exits 0 after install"
else bad "--doctor reports problems after install:"; ./install.sh --doctor "${flags[@]}" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -E "^\s+(!|✗)" | sed 's/^/      /'; fi

# --- tmux config loads and prefix+f is wired to the picker ---
if command -v tmux >/dev/null; then
  # openSUSE builds tmux with its socket dir under /run/tmux, which systemd-tmpfiles creates on a real
  # box but nothing creates in a container — point it at /tmp for this probe
  export TMUX_TMPDIR="${TMUX_TMPDIR:-/tmp}"
  tmux -L ci -f "$HOME/.config/tmux/tmux.conf" new-session -d -s ci 'sleep 30' 2>/dev/null
  if grep -q sesh-picker < <(tmux -L ci list-keys 2>/dev/null); then ok "tmux.conf loads; prefix+f → sesh-picker"
  else bad "tmux.conf: prefix+f not bound to sesh-picker"; fi
  # tpm must find the plugins install.sh cloned: resurrect binds its save/restore keys when it loads
  # (tpm runs in the background after the config is read, so poll briefly)
  if [ -d "$HOME/.tmux/plugins/tpm" ] && [ -d "$HOME/.tmux/plugins/tmux-resurrect" ]; then
    loaded=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      grep -q resurrect < <(tmux -L ci list-keys 2>/dev/null) && { loaded=1; break; }; sleep 1
    done
    [ "$loaded" -eq 1 ] && ok "tpm loads tmux-resurrect (session persistence is live)" \
      || bad "tpm did not load tmux-resurrect — TMUX_PLUGIN_MANAGER_PATH: $(tmux -L ci show-environment -g TMUX_PLUGIN_MANAGER_PATH 2>&1)"
  else echo "  · tmux plugins not cloned (network?) — load check skipped"; fi
  tmux -L ci kill-server 2>/dev/null
else bad "tmux missing"; fi
# sesh-picker without a TTY must exit cleanly (0 = no selection, 1 = fzf-absent guard)
"$HOME/.local/bin/sesh-picker" </dev/null >/dev/null 2>&1; ec=$?
[ "$ec" -le 1 ] && ok "sesh-picker runs cleanly without a TTY (exit $ec)" || bad "sesh-picker crashed (exit $ec)"

# --- uninstall twice: idempotent, include removed ---
uout="$(./uninstall.sh 2>&1)" || bad "uninstall failed"
# two runs made two backups and only the first holds the .zshrc: the hint must name that one
hint="$(sed -n 's/.*newest: //p' <<<"$uout")"
[ -n "$hint" ] && [ -e "$hint/.zshrc" ] && ok "uninstall's restore hint names a backup with a .zshrc" || bad "uninstall's restore hint is wrong: ${hint:-none}"
./uninstall.sh >/dev/null 2>&1 && ok "uninstall is idempotent (second run exits 0)" || bad "second uninstall failed"
grep -q delta.gitconfig < <(git config --global --get-all include.path 2>/dev/null) && bad "git-delta include still present" || ok "git-delta include removed"
bash scripts/ci-uninstall-check.sh "$name" >/dev/null || bad "ci-uninstall-check failed after uninstall"

# --- README restore recipe: the newest backup that holds a .zshrc, copied back over the now-empty paths ---
latest=""
dirs=("$HOME"/backup/zsh/*/)          # names are timestamps, so lexical order is chronological
for (( i=${#dirs[@]}-1; i>=0; i-- )); do [ -e "${dirs[$i]}/.zshrc" ] && { latest="${dirs[$i]}"; break; }; done
if [ -n "$latest" ] && cp -a "$latest/." "$HOME"/ && grep -q PRE-INSTALL-MARKER "$HOME/.zshrc" 2>/dev/null; then
  ok "restore recipe brings the pre-install ~/.zshrc back"
else bad "restore recipe failed (backup: ${latest:-none})"; fi

if [ "$fail" -eq 0 ]; then echo "lifecycle OK on $name"; exit 0; else echo "lifecycle FAILED on $name"; exit 1; fi
