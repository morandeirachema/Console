#!/usr/bin/env bash
# CI helper — prove the Neovim step works end to end, which every other job skips (--no-nvim /
# --minimal): a recent enough nvim and the tree-sitter CLI are installed, ~/.config/nvim points at
# the repo, lazy.nvim restores every plugin at the commit pinned in nvim/lazy-lock.json, LazyVim
# loads headless, and the lockfile is left untouched (a restore that rewrites it means the pins drifted).
# Run from the repo root AFTER `./install.sh --no-font --no-chsh -y` (any non-minimal run without --no-nvim).
# Usage: scripts/ci-nvim-check.sh
set -uo pipefail
fail() { echo "::error::nvim: $*"; exit 1; }
ok()   { echo "  ✓ $*"; }
export PATH="$HOME/.local/bin:$PATH"   # the release-tarball fallback installs here

command -v nvim >/dev/null || fail "nvim not installed"
ver="$(nvim --version | head -1 | sed -E 's/^NVIM v([0-9]+\.[0-9]+\.[0-9]+).*/\1/')"
IFS=. read -r ma mi pa <<<"$ver"
(( ma > 0 || mi > 11 || (mi == 11 && pa >= 2) )) || fail "nvim $ver is older than 0.11.2 (LazyVim needs it)"
ok "nvim $ver (>= 0.11.2)"
command -v tree-sitter >/dev/null || fail "tree-sitter CLI missing (nvim-treesitter main builds parsers with it)"
tsv="$(tree-sitter --version 2>/dev/null | awk '{print $2}')"
[ "$(printf '%s\n0.26.1\n' "$tsv" | sort -V | head -1)" = "0.26.1" ] \
  || fail "tree-sitter CLI $tsv is older than 0.26.1 (nvim-treesitter main cannot build parsers with it)"
ok "tree-sitter CLI $tsv (>= 0.26.1)"

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
[ -L "$cfg" ] && [ "$(readlink -f "$cfg")" = "$(pwd -P)/nvim" ] || fail "$cfg is not a symlink to the repo's nvim/"
ok "nvim config dir → repo"

lock_before="$(cat nvim/lazy-lock.json)"
# first launch bootstraps lazy.nvim itself, then restore checks every plugin out at its pinned commit
timeout 900 nvim --headless "+Lazy! restore" +qa >/tmp/nvim-restore.log 2>&1 \
  || { tail -40 /tmp/nvim-restore.log; fail "Lazy! restore failed"; }
ok "Lazy! restore — plugins at the lockfile commits"

[ "$(cat nvim/lazy-lock.json)" = "$lock_before" ] || { diff <(echo "$lock_before") nvim/lazy-lock.json; fail "restore rewrote lazy-lock.json"; }
ok "lazy-lock.json unchanged"

# every locked plugin must now be on disk at exactly its locked commit
data="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy"
bad=0
while IFS=$'\t' read -r name commit; do
  [ -d "$data/$name" ] || { echo "    missing: $name"; bad=1; continue; }
  have="$(git -C "$data/$name" rev-parse HEAD 2>/dev/null)"
  [ "$have" = "$commit" ] || { echo "    $name at ${have:0:7}, locked ${commit:0:7}"; bad=1; }
done < <(python3 -c 'import json,sys; [print(k+"\t"+v["commit"]) for k,v in json.load(open("nvim/lazy-lock.json")).items()]')
[ "$bad" -eq 0 ] || fail "plugins on disk do not match lazy-lock.json"
ok "all $(python3 -c 'import json; print(len(json.load(open("nvim/lazy-lock.json"))))') locked plugins present at their commits"

nvim --headless -c 'lua if not pcall(require, "lazyvim") then vim.cmd("cquit 3") end' -c qa >/tmp/nvim-load.log 2>&1 \
  || { cat /tmp/nvim-load.log; fail "LazyVim does not load"; }
ok "LazyVim loads headless"
echo "nvim OK"
