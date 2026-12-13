#!/usr/bin/env bash
# vendor-plugins.sh — pre-seed zinit + all plugins so a host can run OFFLINE.
# Run this on a CONNECTED machine; copy the result to air-gapped hosts, then
# run `./install.sh --offline` there (the plugins are already present, so the
# first zsh launch needs no network).
#
#   ./scripts/vendor-plugins.sh             # populate ~/.local/share/zinit
#   ./scripts/vendor-plugins.sh --tarball   # also produce a copyable bundle
set -euo pipefail

ZINIT_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/zinit"
LOCK="$(cd "$(dirname "$0")/.." && pwd)/pins.lock"

# The plugin list and their commits come from pins.lock (the same file zsh/.zshrc reads), so the bundle
# matches what a connected machine would clone. CONSOLE_PINS=latest bundles the branch tips instead.
PLUGINS=(); while IFS= read -r p; do PLUGINS+=("$p"); done < <(awk '$1 == "zsh" { print $2 }' "$LOCK")   # no mapfile: bash 3.2
pin() { [ "${CONSOLE_PINS:-}" = latest ] || awk -v r="$1" '($1 == "zsh" || $1 == "zinit") && $2 == r && $3 != "-" { print $3; exit }' "$LOCK"; }

clone() {  # clone <user/repo> <dest> — at its pins.lock commit when there is one
  local repo="$1" dest="$2" ref
  ref="$(pin "$repo")"
  [ -d "$dest/.git" ] || git clone -q --depth 1 "https://github.com/$repo.git" "$dest"
  if [ -n "$ref" ]; then
    git -C "$dest" fetch -q --depth 1 origin "$ref" && git -C "$dest" checkout -q FETCH_HEAD
  else
    git -C "$dest" pull --ff-only -q || true
  fi
}

mkdir -p "$ZINIT_ROOT/plugins"
echo "▶ vendoring zinit into $ZINIT_ROOT"
clone "zdharma-continuum/zinit" "$ZINIT_ROOT/zinit.git"
for repo in "${PLUGINS[@]}"; do
  clone "$repo" "$ZINIT_ROOT/plugins/${repo/\//---}"   # zinit's user---repo layout
  echo "  ✓ $repo @ $(git -C "$ZINIT_ROOT/plugins/${repo/\//---}" rev-parse --short HEAD)"
done

if [ "${1:-}" = "--tarball" ]; then
  out="$PWD/zinit-bundle.tar.gz"
  tar czf "$out" -C "$(dirname "$ZINIT_ROOT")" "$(basename "$ZINIT_ROOT")"
  echo "▶ bundle: $out"
  echo "  On the air-gapped host:  tar xzf zinit-bundle.tar.gz -C ~/.local/share/"
fi
echo "✓ Done. Air-gapped host: ensure ~/.local/share/zinit exists, then ./install.sh --offline"
