#!/usr/bin/env python3
"""CI helper: enforce the repo invariants that CLAUDE.md and the docs promise but no other check
proves. Stdlib only (YAML goes through `yq` when PyYAML is absent), so it runs anywhere with python3.

  python3 -I scripts/ci-invariants-check.py      # from the repo root; exit 1 on any failure

Checked:
  * terminal parity: Ghostty, Alacritty, kitty and the Windows Terminal fragment carry the same
    Catppuccin Mocha hexes (bg/fg/cursor/selection + all 16 ANSI colours), font family and size
  * Ghostty keeps `ssh-terminfo` (or TERM=xterm-ghostty breaks on servers)
  * atuin: enter_accept / auto_sync / update_check stay false (nothing on Enter, no network)
  * starship: Nerd Font glyphs survived (pill caps + icons) and the safety segments are present
  * zsh security posture: compinit -i (never -C), ~/.zshrc.local only when owned (-O),
    atuin init after the fzf block so atuin wins Ctrl-R
  * tmux reaches the project picker only through sesh-picker; install.sh links honour $CFG
  * every tracked JSON / YAML file parses; kitty.conf is `key value` lines
  * pins.lock covers everything fetched from GitHub: each release lookup in install.sh, every zsh plugin
    .zshrc loads (with its ver ice) and every tmux plugin; commits are full 40-hex SHAs
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FAILS = []


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def check(cond, msg):
    print(("  ✓ " if cond else "  ✗ ") + msg)
    if not cond:
        FAILS.append(msg)


def norm(hexes):
    return {k: v.lower() for k, v in hexes.items()}


# --- terminal presets → one comparable dict each -------------------------------------------------
ANSI = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]


def ghostty():
    kv, pal = {}, {}
    for line in read("ghostty/config").splitlines():
        m = re.match(r"^\s*([a-z-]+)\s*=\s*(.+?)\s*$", line)
        if not m:
            continue
        key, val = m.groups()
        if key == "palette":
            i, hexv = val.split("=", 1)
            pal[int(i)] = hexv
        else:
            kv[key] = val
    colours = {"background": kv["background"], "foreground": kv["foreground"],
               "cursor": kv["cursor-color"], "selection_bg": kv["selection-background"]}
    colours.update({f"ansi{i}": pal[i] for i in range(16)})
    return norm(colours), kv.get("font-family"), float(kv.get("font-size", 0)), kv


def alacritty():
    t = tomllib.loads(read("alacritty/alacritty.toml"))
    c = t["colors"]
    colours = {"background": c["primary"]["background"], "foreground": c["primary"]["foreground"],
               "cursor": c["cursor"]["cursor"], "selection_bg": c["selection"]["background"]}
    for i, name in enumerate(ANSI):
        colours[f"ansi{i}"] = c["normal"][name]
        colours[f"ansi{i + 8}"] = c["bright"][name]
    f = t["font"]
    return norm(colours), f["normal"]["family"], float(f.get("size", 0))


def kitty():
    kv = {}
    for line in read("kitty/kitty.conf").splitlines():
        m = re.match(r"^\s*(\w+)\s+(.+?)\s*$", line)
        if m and not line.lstrip().startswith("#"):
            kv.setdefault(m.group(1), m.group(2))
    colours = {"background": kv["background"], "foreground": kv["foreground"],
               "cursor": kv["cursor"], "selection_bg": kv["selection_background"]}
    colours.update({f"ansi{i}": kv[f"color{i}"] for i in range(16)})
    return norm(colours), kv.get("font_family"), float(kv.get("font_size", 0))


def windows_terminal():
    j = json.loads(read("windows-terminal/console.json"))
    s = j["schemes"][0]
    wt = ["black", "red", "green", "yellow", "blue", "purple", "cyan", "white"]
    colours = {"background": s["background"], "foreground": s["foreground"],
               "cursor": s["cursorColor"], "selection_bg": s["selectionBackground"]}
    for i, name in enumerate(wt):
        colours[f"ansi{i}"] = s[name]
        colours[f"ansi{i + 8}"] = s["bright" + name[0].upper() + name[1:]]
    prof = j["profiles"][0]
    if prof.get("colorScheme") != s["name"]:
        FAILS.append("windows-terminal: the profile does not use the shipped scheme")
    return norm(colours), prof["font"]["face"], float(prof["font"]["size"])


print("Terminal presets (Catppuccin Mocha + font parity)")
g_col, g_font, g_size, g_kv = ghostty()
presets = {"ghostty": (g_col, g_font, g_size), "alacritty": alacritty(), "kitty": kitty(),
           "windows-terminal": windows_terminal()}
ref_name, (ref_col, ref_font, ref_size) = "ghostty", presets["ghostty"]
check(len(ref_col) == 20, f"ghostty defines all 20 colours (got {len(ref_col)})")
for name, (col, font, size) in presets.items():
    if name == ref_name:
        continue
    diff = sorted(k for k in ref_col if col.get(k) != ref_col[k])
    check(not diff, f"{name} colours match ghostty" + (f" — differ: {', '.join(diff)}" if diff else ""))
    check(font == ref_font, f"{name} font family is '{ref_font}' (got '{font}')")
    check(size == ref_size, f"{name} font size is {ref_size:g} (got {size:g})")
check(ref_font == "JetBrainsMono Nerd Font", "the shared font is the one install.sh installs")
check("ssh-terminfo" in g_kv.get("shell-integration-features", ""),
      "ghostty keeps ssh-terminfo in shell-integration-features")

print("atuin")
atuin = tomllib.loads(read("atuin/config.toml"))
for key in ("enter_accept", "auto_sync", "update_check"):
    check(atuin.get(key) is False, f"{key} = false")

print("starship")
star = read("starship/starship.toml")
glyphs = sum(1 for ch in star if ord(ch) >= 0xE000)
check(glyphs >= 50, f"Nerd Font glyphs present ({glyphs}, expect ~56)")
check("" in star and "" in star, "pill caps U+E0B6 / U+E0B4 present")
st = tomllib.loads(star)
for seg in ("username", "hostname", "kubernetes", "aws"):
    check(seg in st and st[seg].get("disabled") is not True, f"safety segment [{seg}] present and enabled")

print("zsh security posture")
zshrc = read("zsh/.zshrc")
check(not re.search(r"compinit[^\n]*\s-C\b|COMPINIT_OPTS\]=-C", zshrc), "compinit never runs with -C")
check("COMPINIT_OPTS]=-i" in zshrc and "compinit -i" in zshrc, "compinit -i on both the zinit and fallback paths")
check(re.search(r'-O "\$HOME/\.zshrc\.local"', zshrc) is not None, "~/.zshrc.local sourced only when -O (owned)")
fzf_at, atuin_at = zshrc.find("fzf --zsh"), zshrc.find("atuin init zsh")
check(0 <= fzf_at < atuin_at, "atuin init comes after the fzf block (atuin owns Ctrl-R)")
check("--disable-up-arrow" in zshrc, "atuin init keeps --disable-up-arrow")

print("tmux / install.sh")
tmux = read("tmux/tmux.conf")
binds_f = [l for l in tmux.splitlines() if re.search(r"\bbind f\b", l)]
check(binds_f and all("sesh-picker" in l for l in binds_f), "prefix f goes through sesh-picker only")
lit = [l.strip() for l in read("install.sh").splitlines()
       if re.match(r"\s*link\s", l) and "$HOME/.config" in l]
check(not lit, "no link line writes a literal $HOME/.config (use $CFG)" + (f": {lit}" if lit else ""))

print("pins.lock")
pins = {}
for line in read("pins.lock").splitlines():
    if line.strip() and not line.startswith("#"):
        kind, repo, ref = line.split()[:3]
        pins[(kind, repo)] = ref
check(all(ref != "-" for ref in pins.values()), "every entry is pinned (no '-' refs)")
bad_sha = [r for (k, r), ref in pins.items() if k in ("zinit", "zsh", "tmux") and not re.fullmatch(r"[0-9a-f]{40}", ref)]
check(not bad_sha, "plugin pins are full commit SHAs" + (f" — not: {bad_sha}" if bad_sha else ""))
inst = read("install.sh")
looked_up = set(re.findall(r'gh_release_(?:install|fetch) (?:"[^"]*"|\S+) ([\w.-]+/[\w.-]+) ', inst))
missing = sorted(r for r in looked_up if ("release", r) not in pins)
check(not missing, f"all {len(looked_up)} release lookups are pinned" + (f" — missing: {missing}" if missing else ""))
listed = set(re.findall(r"^(?:RELEASE_TOOLS=\")?\w+ ([\w.-]+/[\w.-]+) [\w-]+\"?$", inst, re.M))
check(listed == looked_up - {"ryanoasis/nerd-fonts"}, "RELEASE_TOOLS (what a re-run updates) lists every release tool"
      + (f" — differ: {sorted(listed ^ (looked_up - {'ryanoasis/nerd-fonts'}))}" if listed != looked_up - {"ryanoasis/nerd-fonts"} else ""))
check(not re.search(r"\|\s*(?:sh|bash)\b", re.sub(r"#.*", "", inst)), "install.sh pipes nothing into a shell")
stale = sorted(r for (k, r) in pins if k == "release" and r not in looked_up)
check(not stale, "no release pin is unused" + (f" — unused: {stale}" if stale else ""))
zblock = zshrc[zshrc.index("zinit wait lucid"):zshrc.index("else\n  # No zinit")]
zblock = re.sub(r"^\s*#.*$", "", zblock, flags=re.M)   # prose may contain a/b words
loaded = {t for t in zblock.split() if re.fullmatch(r"[A-Za-z][\w-]*/[\w.-]+", t)}   # bare owner/repo tokens
zpins = {r for (k, r) in pins if k == "zsh"}
check(loaded == zpins, f"zsh plugins in .zshrc ({len(loaded)}) == pins.lock zsh entries ({len(zpins)})"
      + (f" — only .zshrc: {sorted(loaded - zpins)}, only lock: {sorted(zpins - loaded)}" if loaded != zpins else ""))
no_ice = sorted(r for r in loaded if f"${{_cp[{r}]:+ver${{_cp[{r}]}}}}" not in zblock)
check(not no_ice, "each zsh plugin carries its ver ice" + (f" — missing: {no_ice}" if no_ice else ""))
check(("zinit", "zdharma-continuum/zinit") in pins and "ZINIT_PIN:=${_cp[zdharma-continuum/zinit]}" in zshrc,
      "zinit itself is pinned through ZINIT_PIN")
tmux_loop = set(re.findall(r"tmux-plugins/[\w-]+", re.search(r'^TMUX_PLUGINS="([^"]*)"', inst, re.M).group(1)))
tpins = {r for (k, r) in pins if k == "tmux"}
check(tmux_loop == tpins, f"tmux plugins in install.sh == pins.lock tmux entries ({len(tpins)})")

print("Parse checks")
tracked = subprocess.run(["git", "-C", ROOT, "ls-files"], capture_output=True, text=True,
                         check=True).stdout.split()
for p in (p for p in tracked if p.endswith(".json")):
    try:
        json.loads(read(p))
        check(True, f"{p} is valid JSON")
    except json.JSONDecodeError as e:
        check(False, f"{p} is valid JSON — {e}")

try:
    import yaml  # type: ignore
except ImportError:
    yaml = None
yq = shutil.which("yq")
for p in (p for p in tracked if p.endswith((".yml", ".yaml"))):
    if yaml:
        try:
            yaml.safe_load(read(p))
            ok = True
        except yaml.YAMLError:
            ok = False
    elif yq:
        ok = subprocess.run([yq, "e", ".", os.path.join(ROOT, p)], capture_output=True).returncode == 0
    else:
        check(False, f"{p}: no YAML parser (install PyYAML or yq)")
        continue
    check(ok, f"{p} is valid YAML")

bad = [l for l in read("kitty/kitty.conf").splitlines()
       if l.strip() and not l.lstrip().startswith("#") and not re.match(r"^\s*[a-z_0-9]+\s+\S", l)]
check(not bad, "kitty.conf lines are `key value`" + (f" — bad: {bad}" if bad else ""))

print()
if FAILS:
    print(f"✗ {len(FAILS)} invariant(s) broken")
    sys.exit(1)
print("✓ all invariants hold")
