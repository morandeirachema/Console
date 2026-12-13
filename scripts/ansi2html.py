#!/usr/bin/env python3
"""ansi2html.py — turn a `tmux capture-pane -e -p` dump into a self-contained HTML page styled like the
repo's terminal presets (Catppuccin Mocha, JetBrainsMono Nerd Font). Used by scripts/screenshots.sh.

  python3 -I scripts/ansi2html.py <capture.txt> <out.html> <cols>

Stdlib only. Handles the SGR codes tmux emits: bold/dim/italic/underline/reverse and their resets,
16/256/truecolor foreground and background.
"""
import html
import re
import sys

# 16 base colours = the ANSI palette in ghostty/config (kept identical by ci-invariants-check.py)
BASE = ["#45475a", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#bac2de",
        "#585b70", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#a6adc8"]
BG, FG = "#1e1e2e", "#cdd6f4"
FONT_PX, LINE_PX, PAD_X, PAD_TOP, PAD_BOTTOM = 14, 17.5, 29, 40, 30


def xterm256(n):
    if n < 16:
        return BASE[n]
    if n < 232:
        n -= 16
        steps = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (steps[n // 36], steps[(n // 6) % 6], steps[n % 6])
    v = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (v, v, v)


class State:
    def __init__(self):
        self.reset()

    def reset(self):
        self.fg = self.bg = None
        self.bold = self.dim = self.italic = self.under = self.rev = False

    def css(self):
        fg, bg = self.fg, self.bg
        if self.rev:
            fg, bg = (bg or BG), (fg or FG)
        out = []
        if fg:
            out.append("color:" + fg)
        if bg:
            out.append("background:" + bg)
        if self.bold:
            out.append("font-weight:700")
        if self.dim:
            out.append("opacity:.6")
        if self.italic:
            out.append("font-style:italic")
        if self.under:
            out.append("text-decoration:underline")
        return ";".join(out)

    def apply(self, params):
        p = [int(x) if x else 0 for x in params.split(";")] if params else [0]
        i = 0
        while i < len(p):
            c = p[i]
            if c == 0:
                self.reset()
            elif c == 1:
                self.bold = True
            elif c == 2:
                self.dim = True
            elif c == 3:
                self.italic = True
            elif c == 4:
                self.under = True
            elif c == 7:
                self.rev = True
            elif c == 22:
                self.bold = self.dim = False
            elif c == 23:
                self.italic = False
            elif c == 24:
                self.under = False
            elif c == 27:
                self.rev = False
            elif 30 <= c <= 37:
                self.fg = BASE[c - 30]
            elif 90 <= c <= 97:
                self.fg = BASE[c - 90 + 8]
            elif c == 39:
                self.fg = None
            elif 40 <= c <= 47:
                self.bg = BASE[c - 40]
            elif 100 <= c <= 107:
                self.bg = BASE[c - 100 + 8]
            elif c == 49:
                self.bg = None
            elif c in (38, 48) and i + 1 < len(p):
                if p[i + 1] == 5 and i + 2 < len(p):
                    col = xterm256(p[i + 2]); i += 2
                elif p[i + 1] == 2 and i + 4 < len(p):
                    col = "#%02x%02x%02x" % tuple(p[i + 2:i + 5]); i += 4
                else:
                    col = None
                if c == 38:
                    self.fg = col
                else:
                    self.bg = col
            i += 1


SGR = re.compile(r"\x1b\[([0-9;]*)m")
OTHER = re.compile(r"\x1b(\[[0-9;?]*[A-Za-ln-z]|\][^\x07\x1b]*(\x07|\x1b\\)|[()][0-9A-Za-z])")


def convert(text):
    st, out = State(), []
    for line in text.split("\n"):
        line = OTHER.sub("", line)
        pos, spans = 0, []
        for m in SGR.finditer(line):
            if m.start() > pos:
                spans.append((st.css(), line[pos:m.start()]))
            st.apply(m.group(1))
            pos = m.end()
        if pos < len(line):
            spans.append((st.css(), line[pos:]))
        out.append("".join(f'<span style="{c}">{html.escape(t)}</span>' if c else html.escape(t)
                           for c, t in spans))
    return out


def main():
    src, dst, cols = sys.argv[1], sys.argv[2], int(sys.argv[3])
    lines = convert(open(src, encoding="utf-8", errors="replace").read().rstrip("\n"))
    while lines and not re.sub(r"<[^>]+>", "", lines[-1]).strip():
        lines.pop()                                   # trailing blank rows of the pane
    width = round(cols * FONT_PX * 0.6 + 2 * PAD_X)
    height = round(len(lines) * LINE_PX + PAD_TOP + PAD_BOTTOM)
    page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>
html,body{{margin:0;background:transparent}}
.term{{box-sizing:border-box;width:{width}px;height:{height}px;padding:{PAD_TOP}px {PAD_X}px {PAD_BOTTOM}px;
background:{BG};color:{FG};border-radius:12px;border:1px solid #313244;overflow:hidden;
font:{FONT_PX}px/{LINE_PX}px "JetBrainsMono Nerd Font","JetBrainsMono NF",monospace;white-space:pre;
font-variant-ligatures:none}}
</style></head><body><div class="term">{"<br>".join(lines)}</div></body></html>"""
    open(dst, "w", encoding="utf-8").write(page)
    print(f"{width} {height}")


if __name__ == "__main__":
    main()
