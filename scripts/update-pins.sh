#!/usr/bin/env bash
# update-pins.sh — refresh pins.lock: the exact version of everything install.sh and .zshrc fetch from
# GitHub (release-binary tags, zinit + zsh/tmux plugin commits). Commit the result; CI tests it.
#
#   scripts/update-pins.sh            # rewrite pins.lock with each project's current release / tip
#   scripts/update-pins.sh --check    # report drift only (exit 0); CI's weekly run prints it
#
# Uses GITHUB_TOKEN / GH_TOKEN when set (API rate limit). Needs curl, git, awk.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
LOCK=pins.lock
check=0; [ "${1:-}" = "--check" ] && check=1

api() {
  local tok="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if [ -n "$tok" ]; then curl -fsSL -H "Authorization: Bearer $tok" "$1"; else curl -fsSL "$1"; fi
}
latest_tag() { api "https://api.github.com/repos/$1/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1; }
tip_commit() { git ls-remote "https://github.com/$1.git" HEAD | awk '{print $1}'; }

[ -f "$LOCK" ] || { echo "no $LOCK"; exit 1; }
out="$(mktemp)"; drift=0
trap 'rm -f "$out"' EXIT
while IFS= read -r line; do
  case "$line" in ''|'#'*) printf '%s\n' "$line" >>"$out"; continue;; esac
  read -r kind repo ref _ <<<"$line"
  case "$kind" in
    # `|| new=""`: a failed lookup (rate limit, network) must reach the "keeping" fallback below —
    # under set -e + pipefail the bare assignment aborted the whole script on the first failure
    release) new="$(latest_tag "$repo")" || new="";;
    zinit|zsh|tmux) new="$(tip_commit "$repo")" || new="";;
    *) echo "unknown kind '$kind' in $LOCK" >&2; exit 1;;
  esac
  [ -n "$new" ] || { echo "  ! $repo: could not resolve — keeping $ref" >&2; new="$ref"; }
  if [ "$new" != "$ref" ]; then drift=1; echo "  ~ $kind $repo: ${ref:0:12} → ${new:0:12}"; fi
  printf '%-8s %-44s %s\n' "$kind" "$repo" "$new" >>"$out"
done <"$LOCK"

if [ "$check" -eq 1 ]; then
  rm -f "$out"
  [ "$drift" -eq 0 ] && echo "pins.lock is current" || echo "pins.lock has newer upstream versions (run scripts/update-pins.sh, test, commit)"
  exit 0
fi
mv "$out" "$LOCK"
[ "$drift" -eq 0 ] && echo "pins.lock already current" || echo "pins.lock updated — run CI before committing"
