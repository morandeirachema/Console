#!/usr/bin/env bash
# CI helper — offline unit test of install.sh's GitHub-release path (gh_release_fetch/_install and every
# install_*_release wrapper). curl and uname are stubbed with a fake GitHub that serves real archives,
# so this runs in a few seconds with no network. Four scenarios, each for every tool:
#   good        the API digest matches      → the tool is installed and runs
#   good-sums   no API digest, the project's checksum file matches  → installed and runs
#   bad-digest  the API digest is wrong     → refused, nothing installed
#   bad-sums    no API digest, the project's checksum file is wrong → refused, nothing installed
#   no-hash     no API digest, no checksum file                     → refused, nothing installed
#   ratelimit   the API refuses the lookup   → nothing installed, and the warning says to set GITHUB_TOKEN
# Then: which release binaries a re-run updates (older than the pin, and ours).
# Run from anywhere: scripts/ci-checksum-check.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT="$(mktemp -d)"; FIX="$ROOT/fixtures"; mkdir -p "$FIX"
fail=0; BAD="$(printf '0%.0s' {1..64})"
# pull only the release code (and the helpers it calls) out of install.sh
eval "$(sed -n '/^sha256_of()/p; /^rel_[a-z]*()/p; /^gh_curl() {/,/^}/p; /^pin_of() {/,/^}/p; /^release_api() {/,/^}/p; /^gh_asset_digest() {/,/^}/p; /^api_fail() {/,/^}/p; /^release_outdated() {/,/^}/p; /^gh_release_[a-z]*() {/,/^}/p; /^install_[a-z_]*_release() {/,/^}/p' install.sh)"
dry()  { return 1; }
info() { :; }
warn() { LASTWARN="$*"; }   # the refusal must have the right cause, not an earlier failure
have() { command -v "$1" >/dev/null 2>&1; }
uname() { case "${1:-}" in -m) echo x86_64;; -s) echo Linux;; *) command uname "$@";; esac; }

# tool | asset at version 9.9.9 on Linux x86_64 | binary it installs | its checksum file ("" = none)
TOOLS="lazygit|lazygit_9.9.9_linux_x86_64.tar.gz|lazygit|checksums.txt
atuin|atuin-x86_64-unknown-linux-gnu.tar.gz|atuin|atuin-x86_64-unknown-linux-gnu.tar.gz.sha256
sesh|sesh_Linux_x86_64.tar.gz|sesh|sesh_9.9.9_checksums.txt
superfile|superfile-linux-v9.9.9-amd64.tar.gz|spf|superfile-v9.9.9-checksums.txt
fzf|fzf-9.9.9-linux_amd64.tar.gz|fzf|fzf_9.9.9_checksums.txt
carapace|carapace-bin_9.9.9_linux_amd64.tar.gz|carapace|carapace-bin_9.9.9_checksums.txt
fabric|fabric_Linux_x86_64.tar.gz|fabric|fabric_9.9.9_checksums.txt
zoxide|zoxide-9.9.9-x86_64-unknown-linux-musl.tar.gz|zoxide|
starship|starship-x86_64-unknown-linux-musl.tar.gz|starship|starship-x86_64-unknown-linux-musl.tar.gz.sha256
tree_sitter|tree-sitter-linux-x64.gz|tree-sitter|
neovim|nvim-linux-x86_64.tar.gz|nvim|nvim-linux-x86_64.tar.gz.sha256sum"

# real archives, shaped like each project's: a binary at the top or in a subdirectory, a bare .gz,
# and Neovim's whole runtime dir
while IFS='|' read -r t asset bin _; do
  s="$ROOT/src-$t"; mkdir -p "$s"
  case "$asset" in
    nvim-*)   mkdir -p "$s/nvim-linux-x86_64/bin"; printf '#!/bin/sh\necho %s\n' "$t" > "$s/nvim-linux-x86_64/bin/nvim"
              chmod +x "$s/nvim-linux-x86_64/bin/nvim"; tar czf "$FIX/$asset" -C "$s" nvim-linux-x86_64 ;;
    *.tar.gz) mkdir -p "$s/pkg"; printf '#!/bin/sh\necho %s\n' "$t" > "$s/pkg/$bin"; chmod +x "$s/pkg/$bin"
              tar czf "$FIX/$asset" -C "$s" pkg ;;
    *.gz)     printf '#!/bin/sh\necho %s\n' "$t" | gzip -c > "$FIX/$asset" ;;
  esac
done <<<"$TOOLS"

# the fake GitHub
MODE=good
curl() {
  local out="" url=""
  while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; -H) shift;; -*) ;; *) url="$1";; esac; shift; done
  local f="${url##*/}" a
  {
    case "$url" in
      *api.github.com*)
        [ "$MODE" = ratelimit ] && { printf '{"message":"API rate limit exceeded for 203.0.113.7.","documentation_url":"https://docs.github.com/rest"}'; return; }
        printf '{"tag_name": "v9.9.9", "assets": ['
        for a in "$FIX"/*; do
          a="${a##*/}"
          case "$MODE" in
            good)       printf '{"name": "%s", "size": 1, "digest": "sha256:%s"},' "$a" "$(sha256_of "$FIX/$a")" ;;
            bad-digest) printf '{"name": "%s", "size": 1, "digest": "sha256:%s"},' "$a" "$BAD" ;;
            *)          printf '{"name": "%s", "size": 1, "digest": null},' "$a" ;;
          esac
        done
        printf '{"name": "end"}]}' ;;
      */releases/download/*)
        if [ -f "$FIX/$f" ]; then cat "$FIX/$f"
        elif [ "$MODE" = bad-sums ]; then
          for a in "$FIX"/*; do printf '%s  %s\n' "$BAD" "${a##*/}"; done
        elif [ "$MODE" = good-sums ]; then
          for a in "$FIX"/*; do printf '%s  %s\n' "$(sha256_of "$a")" "${a##*/}"; done
        else return 22; fi ;;   # 404, like curl -f
      *) return 22 ;;
    esac
  } > "${out:-/dev/stdout}"
}

for MODE in good good-sums bad-digest bad-sums no-hash ratelimit; do
  case "$MODE" in bad-*) cause=mismatch;; no-hash) cause="no published SHA256";; *) cause=GITHUB_TOKEN;; esac
  echo "-- $MODE"
  while IFS='|' read -r t asset bin sums; do
    HOME="$ROOT/home"; export HOME; rm -rf "$HOME"; mkdir -p "$HOME"
    if ! declare -F "install_${t}_release" >/dev/null; then echo "  ✗ install_${t}_release missing"; fail=1; continue; fi
    case "$MODE" in *-sums) [ -z "$sums" ] && continue ;; esac   # a tool with no checksum file has nothing to test here
    LASTWARN=""; "install_${t}_release" >/dev/null 2>&1; rc=$?
    installed="$(ls -A "$HOME/.local/bin" 2>/dev/null | tr '\n' ' ')"
    if [ "${MODE#good}" != "$MODE" ]; then
      if [ "$rc" -eq 0 ] && [ "$("$HOME/.local/bin/$bin" 2>/dev/null)" = "$t" ]; then echo "  ✓ $t installed and runs"
      else echo "  ✗ $t: rc=$rc, installed: ${installed:-nothing}"; fail=1; fi
    elif [ "$rc" -ne 0 ] && [ -z "$installed" ] && [[ "$LASTWARN" == *"$cause"* ]]; then echo "  ✓ $t refused ($cause)"
    else echo "  ✗ $t: rc=$rc, installed: ${installed:-nothing}, last warning: ${LASTWARN:-none}"; fail=1; fi
  done <<<"$TOOLS"
done

echo "-- update to the pin"
HOME="$ROOT/home"; rm -rf "$HOME"; mkdir -p "$HOME/.local/bin"; PATH="$HOME/.local/bin:$PATH"
# shellcheck disable=SC2034  # read by pin_of, eval-ed in above
REPO_DIR="$ROOT"; printf 'release o/tool v1.10.0\n' > "$ROOT/pins.lock"; unset CONSOLE_PINS
outdated() {   # <what the binary prints> <expected output>
  printf '#!/bin/sh\necho "%s"\n' "$1" > "$HOME/.local/bin/ci-tool"; chmod +x "$HOME/.local/bin/ci-tool"; hash -r
  local got; got="$(release_outdated o/tool ci-tool)"
  if [ "$got" = "$2" ]; then echo "  ✓ '$1' → ${2:-left alone}"; else echo "  ✗ '$1' → '${got}', expected '$2'"; fail=1; fi
}
outdated "tool 1.9.0 (abc)" "1.9.0 1.10.0"
outdated "commit=abc, build date=2026, version=1.9.0, os=linux, git version=2.50.1" "1.9.0 1.10.0"
outdated "tool v1.10.0" ""
outdated "tool 1.11.0" ""
outdated "no version here" ""
mv "$HOME/.local/bin/ci-tool" "$ROOT/elsewhere"; printf '#!/bin/sh\necho 1.0.0\n' > "$ROOT/elsewhere"
ln -s "$ROOT/elsewhere" "$HOME/.local/bin/ci-tool"; hash -r
[ -z "$(release_outdated o/tool ci-tool)" ] && echo "  ✓ a symlink to someone else's binary is left alone" || { echo "  ✗ would overwrite a foreign symlink"; fail=1; }
rm -rf "$ROOT"
[ "$fail" -eq 0 ] && echo "release download + checksum refusal OK" || echo "release download + checksum refusal FAILED"
exit "$fail"
