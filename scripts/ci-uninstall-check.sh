#!/usr/bin/env bash
# CI helper — assert ./uninstall.sh removed every symlink install.sh created.
# Run inside a container from the repo root, AFTER: install → ./uninstall.sh.
# Usage: scripts/ci-uninstall-check.sh <distro-name>
#
# Matches a non-minimal `--no-nvim` install (what the extras job runs), so the
# nvim symlink is intentionally absent and not checked here.
set -uo pipefail

name="${1:-?}"
fail=0
ok()  { printf '  \xe2\x9c\x93 %s\n' "$1"; }
bad() { printf '  \xe2\x9c\x97 %s\n' "$1"; fail=1; }
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
# superfile reads ~/Library/Application Support on macOS, XDG elsewhere (install.sh's spf_cfg_dir)
if [ "$(uname -s)" = Darwin ]; then spf_cfg="$HOME/Library/Application Support/superfile"; else spf_cfg="$cfg/superfile"; fi

for p in \
  "$HOME/.zshrc" \
  "$cfg/zsh/.zshrc" \
  "$cfg/starship.toml" \
  "$cfg/tmux/tmux.conf" \
  "$HOME/.tmux.conf" \
  "$HOME/.local/bin/tmux-sessionizer" \
  "$HOME/.local/bin/nas-sync" \
  "$cfg/ghostty/config" \
  "$cfg/atuin/config.toml" \
  "$HOME/.atuin/config.toml" \
  "$cfg/sesh/sesh.toml" \
  "$spf_cfg/config.toml" \
  "$HOME/.local/bin/sesh-picker" \
  "$cfg/alacritty/alacritty.toml" \
  "$cfg/kitty/kitty.conf" \
  "$cfg/lazygit/config.yml" \
  "$cfg/nvim"; do
  # -L catches a leftover (even dangling) symlink; -e catches any leftover file.
  if [ -L "$p" ] || [ -e "$p" ]; then bad "still present after uninstall: $p"
  else ok "removed: ${p#"$HOME"/}"; fi
done

# The list above only covers the links someone remembered to add to it. This one doesn't depend on
# any list: after uninstall, no symlink anywhere under $HOME may still point into this repo.
repo="$(pwd)"; repo_p="$(pwd -P)"
left="$(find "$HOME" -xdev -type l 2>/dev/null | while IFS= read -r l; do
          t="$(readlink "$l")"
          case "$t" in "$repo"/*|"$repo"|"$repo_p"/*|"$repo_p") printf '%s -> %s\n' "$l" "$t" ;; esac
        done)"
if [ -z "$left" ]; then ok "no symlink under \$HOME points into the repo"
else bad "symlinks into the repo left after uninstall (add them to uninstall.sh):"; printf '      %s\n' "$left"; fi

if [ "$fail" -eq 0 ]; then
  echo "uninstall clean on $name"; exit 0
else
  echo "uninstall INCOMPLETE on $name"; exit 1
fi
