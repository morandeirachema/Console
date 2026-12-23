#!/usr/bin/env bash
# vendor-plugins.sh — pre-seed zinit + its plugins and the tmux plugins so a host can run OFFLINE.
# Run this on a CONNECTED machine; copy the result to air-gapped hosts, then
# run `./install.sh --offline` there (the plugins are already present, so the
# first zsh launch needs no network and tmux keeps resurrect/continuum).
#
#   ./scripts/vendor-plugins.sh             # populate ~/.local/share/zinit and ~/.tmux/plugins
#   ./scripts/vendor-plugins.sh --tarball   # also produce two copyable bundles
set -euo pipefail

ZINIT_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/zinit"
TMUX_PLUGIN_DIR="$HOME/.tmux/plugins"
LOCK="$(cd "$(dirname "$0")/.." && pwd)/pins.lock"

# The plugin list and their commits come from pins.lock (the same file zsh/.zshrc reads), so the bundle
# matches what a connected machine would clone. CONSOLE_PINS=latest bundles the branch tips instead.
PLUGINS=(); while IFS= read -r p; do PLUGINS+=("$p"); done < <(awk '$1 == "zsh" { print $2 }' "$LOCK")   # no mapfile: bash 3.2
TMUX_PLUGINS=(); while IFS= read -r p; do TMUX_PLUGINS+=("$p"); done < <(awk '$1 == "tmux" { print $2 }' "$LOCK")
pin() { [ "${CONSOLE_PINS:-}" = latest ] || awk -v r="$1" '$1 != "release" && $2 == r && $3 != "-" { print $3; exit }' "$LOCK"; }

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

echo "▶ vendoring tmux plugins into $TMUX_PLUGIN_DIR"
mkdir -p "$TMUX_PLUGIN_DIR"
for repo in "${TMUX_PLUGINS[@]}"; do
  clone "$repo" "$TMUX_PLUGIN_DIR/${repo#*/}"
  echo "  ✓ $repo @ $(git -C "$TMUX_PLUGIN_DIR/${repo#*/}" rev-parse --short HEAD)"
done

if [ "${1:-}" = "--tarball" ]; then
  out="$PWD/zinit-bundle.tar.gz"
  tar czf "$out" -C "$(dirname "$ZINIT_ROOT")" "$(basename "$ZINIT_ROOT")"
  tout="$PWD/tmux-plugins-bundle.tar.gz"
  tar czf "$tout" -C "$TMUX_PLUGIN_DIR" "${TMUX_PLUGINS[@]#*/}"
  echo "▶ bundles: $out"
  echo "           $tout"
  echo "  On the air-gapped host:  tar xzf zinit-bundle.tar.gz -C ~/.local/share/"
  echo "                           mkdir -p ~/.tmux/plugins && tar xzf tmux-plugins-bundle.tar.gz -C ~/.tmux/plugins"
fi
echo "✓ Done. Air-gapped host: ensure ~/.local/share/zinit and ~/.tmux/plugins exist, then ./install.sh --offline"
