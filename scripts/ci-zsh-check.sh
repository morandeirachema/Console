#!/usr/bin/env bash
# CI helper — prove the interactive shell really works, not just that `zsh -ic exit` returns 0
# (which exits before the first prompt, so zinit's turbo waves never run and nothing is asserted).
# Checks: zinit cloned, the turbo plugins loaded (their widgets exist), the documented bindings
# (Ctrl-T → fzf, Tab → fzf-tab, Ctrl-R → atuin or fzf), starship renders.
# Usage: scripts/ci-zsh-check.sh [--offline]
#   --offline: zinit cannot clone, so only the `compinit -i` fallback path is asserted.
set -uo pipefail
mode="${1:-}"
# CI steps run without TERM; zle cannot start without one, and zinit notices its background plugin
# installs through zle, so the turbo waves would never load (reproduced locally with `env -u TERM`).
# (bash itself sets TERM=dumb when it starts without one, so treat dumb as unset)
case "${TERM:-}" in ""|dumb) export TERM=xterm-256color ;; esac
zsh -ic '
  zinit_home="${XDG_DATA_HOME:-$HOME/.local/share}/zinit/zinit.git"
  if [[ "$1" == --offline ]]; then
    [[ -e "${zinit_home:h}/.clone-failed" ]] || { echo "::error::offline: expected the .clone-failed marker"; exit 1; }
    (( ${+functions[_main_complete]} ))     || { echo "::error::offline: compinit did not run"; exit 1; }
    echo "zsh OK (offline: plain compinit path, no plugins)"; exit 0
  fi
  [[ -r "$zinit_home/zinit.zsh" ]] || { echo "::error::zinit not cloned"; exit 1; }
  # run the turbo waves now instead of after the first prompt. On a fresh box zinit clones the
  # plugins in background processes and loads each one on a LATER scheduler tick, and CI runners
  # are slow, so keep ticking for up to ~2 minutes and stop as soon as the widgets exist.
  sched_log="$(mktemp)"
  for i in {1..60}; do
    @zinit-scheduler burst >>"$sched_log" 2>&1 || true
    (( ${+widgets[fzf-tab-complete]} && ${+widgets[history-substring-search-up]} && ${+widgets[autosuggest-accept]} )) && { echo "turbo plugins loaded after ~$(( i * 2 ))s"; break; }
    sleep 2
  done
  for w in fzf-tab-complete history-substring-search-up autosuggest-accept; do
    if (( ! ${+widgets[$w]} )); then
      echo "::error::widget $w missing — its plugin did not load"
      echo "--- diagnostics ---"; zinit list 2>&1 | head -20; ls -1 "${zinit_home:h}/plugins" 2>&1
      echo "TERM=$TERM  widgets: ${(k)widgets[(I)*fzf*|*autosuggest*|*substring*]}"
      echo "--- scheduler output ---"; sed "s/\x1b\[[0-9;?]*[A-Za-z]//g" "$sched_log" | grep -v "^\s*$" | tail -40; exit 1
    fi
  done
  for t in starship zoxide fzf; do command -v "$t" >/dev/null || { echo "::error::$t missing"; exit 1; }; done
  bind_fail() {
    echo "::error::$1"; echo "--- binding diagnostics ---"
    echo "fzf: $(fzf --version 2>&1 | head -1)   atuin: $(atuin --version 2>&1 | head -1)"
    bindkey | grep -E "^\"\^(T|R|I)\"|\^\[c" ; echo "widgets: ${(k)widgets[(I)fzf*|atuin*]}"
    ls /usr/share/doc/fzf/examples /usr/share/fzf /usr/share/fzf/shell 2>&1 | head -12; exit 1
  }
  bindkey | grep -q "\"^T\" fzf-file-widget"  || bind_fail "Ctrl-T is not fzf-file-widget"
  bindkey | grep -q "\"^I\" fzf-tab-complete" || bind_fail "Tab is not fzf-tab-complete"
  # Up must reach history-substring-search in both cursor modes (application mode sends terminfo kcuu1)
  bindkey | grep -qF "\"^[[A\" history-substring-search-up" || bind_fail "Up (^[[A) is not history-substring-search-up"
  [[ -z ${terminfo[kcuu1]} ]] || bindkey | grep -qF "\"${(V)terminfo[kcuu1]}\" history-substring-search-up" \
    || bind_fail "Up in application mode (${(V)terminfo[kcuu1]}) is not history-substring-search-up"
  if command -v atuin >/dev/null; then
    bindkey | grep -q "\"^R\" atuin-search" || bind_fail "Ctrl-R is not atuin-search"
  else
    bindkey | grep -q "\"^R\" fzf-history-widget" || bind_fail "Ctrl-R is not fzf (no atuin)"
  fi
  starship prompt >/dev/null || { echo "::error::starship cannot render the prompt"; exit 1; }
  echo "zsh OK: zinit + turbo plugins + bindings + starship"
' zsh-check "$mode"
