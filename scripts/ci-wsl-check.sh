#!/usr/bin/env bash
# CI helper — exercise the WSL path on a plain Linux container, since GitHub has no WSL runner.
# Run as root inside a container started with `--cap-add SYS_ADMIN --security-opt apparmor=unconfined`
# from the repo root. It fakes the two things install.sh and aliases.zsh look at:
#   * /proc/version mentions "microsoft" — bind-mounted from inside the container (runc refuses a
#     mount under /proc at container creation, but allows it from a process with CAP_SYS_ADMIN)
#   * the Windows interop binaries — tiny cmd.exe / wslpath / clip.exe stubs mapping C:\ to /mnt/c
# then asserts what WSL must change: no Linux Nerd Font (even without --no-font), no Ghostty/
# Alacritty/kitty configs, the Windows Terminal fragment copied to %LOCALAPPDATA%, and the WSL-only
# helpers defined in an interactive zsh.
# Usage: scripts/ci-wsl-check.sh [extra install.sh args]
set -euo pipefail
fail() { echo "::error::wsl: $*"; exit 1; }
ok()   { echo "  ✓ $*"; }

printf 'Linux version 6.6.87.2-microsoft-standard-WSL2 (root@ci) #1 SMP\n' > /tmp/fake-proc-version
mount --bind /tmp/fake-proc-version /proc/version || fail "cannot bind-mount /proc/version (needs CAP_SYS_ADMIN)"
grep -qi microsoft /proc/version || fail "fake /proc/version not visible"

lad_win='C:\Users\ci\AppData\Local'
lad_unix=/mnt/c/Users/ci/AppData/Local
mkdir -p "$lad_unix" /mnt/c/Users/ci /usr/local/bin
cat > /usr/local/bin/cmd.exe <<EOF
#!/bin/sh
# stub: only the two queries install.sh / aliases.zsh make, with Windows CRLF endings
case "\$*" in
  *LOCALAPPDATA*) printf '%s\r\n' '$lad_win';;
  *USERPROFILE*)  printf '%s\r\n' 'C:\Users\ci';;
esac
EOF
cat > /usr/local/bin/wslpath <<'EOF'
#!/bin/sh
# stub: -u 'C:\a\b' → /mnt/c/a/b ; -w /x → \\wsl$\x
[ "$1" = -u ] && { printf '%s\n' "$2" | sed -e 's#^\([A-Za-z]\):#/mnt/\L\1#' -e 's#\\#/#g'; exit 0; }
[ "$1" = -w ] && { printf '\\\\wsl$%s\n' "$2"; exit 0; }
exit 1
EOF
printf '#!/bin/sh\ncat >/dev/null\n' > /usr/local/bin/clip.exe
chmod +x /usr/local/bin/cmd.exe /usr/local/bin/wslpath /usr/local/bin/clip.exe
[ "$(wslpath -u "$lad_win")" = "$lad_unix" ] || fail "wslpath stub maps to $(wslpath -u "$lad_win")"

out="$(./install.sh --no-chsh -y "$@" 2>&1)" || { printf '%s\n' "$out"; fail "install.sh exited non-zero"; }
printf '%s\n' "$out" | tail -n 25
grep -q 'WSL detected' <<<"$out" || fail "install.sh did not report WSL"
ok "install.sh detected WSL"

cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
for p in "$cfg/ghostty/config" "$cfg/alacritty/alacritty.toml" "$cfg/kitty/kitty.conf"; do
  [ ! -e "$p" ] || fail "terminal config linked on WSL: $p"
done
ok "no Ghostty / Alacritty / kitty config (the terminal is Windows Terminal)"

[ ! -e "${XDG_DATA_HOME:-$HOME/.local/share}/fonts/JetBrainsMonoNerd" ] || fail "Linux Nerd Font installed on WSL"
ok "no Linux Nerd Font (it belongs on Windows)"

frag="$lad_unix/Microsoft/Windows Terminal/Fragments/console/console.json"
[ -f "$frag" ] || fail "Windows Terminal fragment missing at $frag"
cmp -s "$frag" windows-terminal/console.json || fail "fragment differs from windows-terminal/console.json"
ok "Windows Terminal fragment installed in %LOCALAPPDATA%"

# shellcheck disable=SC2016  # single quotes on purpose: expanded by zsh, not here
TERM=xterm-256color zsh -ic '
  (( ${+functions[winhome]} )) || { echo "::error::wsl: winhome() not defined"; exit 1; }
  (( ${+aliases[pbcopy]} ))    || { echo "::error::wsl: pbcopy alias not defined"; exit 1; }
  winhome; [[ $PWD == /mnt/c/Users/ci ]] || { echo "::error::wsl: winhome went to $PWD"; exit 1; }
' 2>/dev/null </dev/null || fail "WSL-only zsh helpers"
ok "WSL-only helpers (winhome, pbcopy) defined in zsh"
./uninstall.sh >/dev/null || fail "uninstall.sh exited non-zero"
[ ! -e "$frag" ] || fail "uninstall left the Windows Terminal fragment"
ok "uninstall removed the Windows Terminal fragment"
echo "wsl OK"
