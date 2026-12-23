#!/usr/bin/env bash
# uninstall.sh — reverse what install.sh did: remove the symlinks it created and
# the git-delta include. Your ~/.zshrc.pre-console.<ts> backups are left in place.
# Does NOT uninstall packages (they may be used by other things).
#   --dry-run   print what would be removed, change nothing
set -euo pipefail
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1

# physical path (-P): readlink -f below resolves symlinks too, so a clone reached via a symlinked
# directory is still recognised as ours
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
c()    { printf '\033[%sm' "$1"; }
info() { printf '%s▶%s %s\n' "$(c '1;36')" "$(c 0)" "$*"; }
ok()   { printf '%s✓%s %s\n' "$(c '1;32')" "$(c 0)" "$*"; }
warn() { printf '%s!%s %s\n' "$(c '1;33')" "$(c 0)" "$*"; }

# Remove a symlink only if it points inside THIS repo (never touch real files).
unlink_if_ours() {
  local dst="$1" tgt
  if [ -L "$dst" ]; then
    tgt="$(readlink -f "$dst" 2>/dev/null || true)"
    case "$tgt" in
      "$REPO_DIR"/*) if [ "$DRY" -eq 1 ]; then info "[dry-run] would remove symlink $dst"; else rm -f "$dst"; ok "removed symlink $dst"; fi ;;
      *) warn "left $dst (points outside this repo)" ;;
    esac
  elif [ -e "$dst" ]; then
    warn "left $dst (a real file, not our symlink)"
  fi
}

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
info "Removing Console symlinks…"
unlink_if_ours "$HOME/.zshrc"
unlink_if_ours "$CONFIG/zsh/.zshrc"            # --xdg layout
unlink_if_ours "$CONFIG/starship.toml"
unlink_if_ours "$CONFIG/lazygit/config.yml"
unlink_if_ours "$CONFIG/tmux/tmux.conf"
unlink_if_ours "$HOME/.tmux.conf"                # linked only for tmux < 3.1
unlink_if_ours "$HOME/.local/bin/tmux-sessionizer"
unlink_if_ours "$HOME/.local/bin/nas-sync"
unlink_if_ours "$CONFIG/ghostty/config"
unlink_if_ours "$CONFIG/atuin/config.toml"
unlink_if_ours "${ATUIN_HOME:-$HOME/.atuin}/config.toml"   # atuin >= 18.28
unlink_if_ours "$CONFIG/sesh/sesh.toml"
unlink_if_ours "$CONFIG/superfile/config.toml"
unlink_if_ours "$HOME/Library/Application Support/superfile/config.toml"
unlink_if_ours "$HOME/.local/bin/sesh-picker"
unlink_if_ours "$CONFIG/alacritty/alacritty.toml"
unlink_if_ours "$CONFIG/kitty/kitty.conf"
unlink_if_ours "$CONFIG/nvim"

# WSL: install.sh copied a Windows Terminal fragment into %LOCALAPPDATA% (a copy, not a symlink —
# Windows can't follow one into the WSL filesystem). Remove it only while it is still identical to ours.
if [ -r /proc/version ] && grep -qi microsoft /proc/version 2>/dev/null \
   && command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
  lad="$(cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')"
  wt_dir="$( [ -n "$lad" ] && wslpath -u "$lad" 2>/dev/null)/Microsoft/Windows Terminal/Fragments/console"
  wt_frag="$wt_dir/console.json"
  if [ -n "$lad" ] && [ -f "$wt_frag" ]; then
    if ! cmp -s "$wt_frag" "$REPO_DIR/windows-terminal/console.json"; then
      warn "left $wt_frag (changed since install — delete it by hand if you no longer want it)"
    elif [ "$DRY" -eq 1 ]; then info "[dry-run] would remove the Windows Terminal fragment $wt_frag"
    else
      rm -f "$wt_frag"; rmdir "$wt_dir" 2>/dev/null || true
      ok "removed the Windows Terminal fragment (restart Windows Terminal)"
    fi
  fi
fi

# --xdg appended one `export ZDOTDIR="<config>/zsh"` line to ~/.zshenv — remove exactly that line
# so zsh goes back to reading ~/.zshrc (a restored backup, or nothing).
if [ -f "$HOME/.zshenv" ] && grep -qF "export ZDOTDIR=\"$CONFIG/zsh\"" "$HOME/.zshenv"; then
  if [ "$DRY" -eq 1 ]; then info "[dry-run] would remove the --xdg ZDOTDIR line from ~/.zshenv"
  else
    grep -vF "export ZDOTDIR=\"$CONFIG/zsh\"" "$HOME/.zshenv" > "$HOME/.zshenv.tmp" && mv "$HOME/.zshenv.tmp" "$HOME/.zshenv"
    ok "removed the --xdg ZDOTDIR line from ~/.zshenv"
  fi
fi

# Remove the git-delta include (leave the rest of ~/.gitconfig untouched).
# install.sh records the path as `pwd` saw it, which differs from the physical REPO_DIR when the clone
# is reached through a symlinked directory — try both spellings.
# (a here-string, not `git … | grep -q`: under pipefail an early grep exit can SIGPIPE git → false miss)
includes="$(git config --global --get-all include.path 2>/dev/null || true)"
for frag in "$REPO_DIR/git/delta.gitconfig" "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/git/delta.gitconfig"; do
  grep -qxF "$frag" <<<"$includes" || continue
  if [ "$DRY" -eq 1 ]; then
    info "[dry-run] would remove the git-delta include from ~/.gitconfig"
  # --unset-all takes a regex for the value: escape the path and anchor it, so only this exact entry goes
  elif git config --global --unset-all include.path "^$(printf '%s' "$frag" | sed 's/[][\.*^$+?(){}|]/\\&/g')\$" 2>/dev/null; then
    ok "removed git-delta include"
  else
    warn "could not auto-remove the include — edit ~/.gitconfig by hand"
  fi
  includes="$(grep -vxF "$frag" <<<"$includes" || true)"   # don't act twice when both spellings agree
done

echo
[ "$DRY" -eq 1 ] && { info "[dry-run] nothing was changed"; exit 0; }
ok "Uninstalled. Packages and plugins were left in place."
info "Restore your previous config from the newest Console backup that holds a .zshrc, if any:"
BACKUPS="$HOME/backup/zsh"
# Not simply the newest folder: every run backs up ~/.gitconfig, so later ones usually hold nothing else.
# Folder names are timestamps, so the glob's lexical order is chronological and the last match wins.
latest=""; rc=""
for d in "$BACKUPS"/*/; do
  for f in .zshrc .config/zsh/.zshrc; do
    if [ -e "$d$f" ] || [ -L "$d$f" ]; then latest="$d"; rc="$f"; break; fi
  done
done
if [ -n "$latest" ]; then
  info "  newest: $latest"
  info "  e.g.:   cp -a \"$latest$rc\" ~/$rc   # plus anything else under it"
else info "  (none found under $BACKUPS)"; fi
# Legacy in-place backups from older installs, if present.
# shellcheck disable=SC2012
ls -d "$HOME"/.zshrc.pre-console.* >/dev/null 2>&1 && \
  info "  legacy: $HOME/.zshrc.pre-console.*  (mv one back to ~/.zshrc)"
info "Then reload:  exec zsh   (or restart your terminal)"
exit 0
