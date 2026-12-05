#!/usr/bin/env python3
"""Erzeugt das Ordnerwerk-Siegel (Text als Umrisse). Aufruf:
   python3 logo/erzeugen.py <Schriftordner mit OTF> <Ausgabeordner>
Schriften: lurohome/src/fonts/otf (Instrument Serif, Geist Mono), OFL-1.1."""
import sys, os
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

fdir, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
def font(n): return TTFont(os.path.join(fdir, n))
SERIF, ITAL, MONO = font("InstrumentSerif-Regular.otf"), font("InstrumentSerif-Italic.otf"), font("GeistMono-Medium.otf")

def run(f, text, size, x, y, track=0.0):
    """Text als Pfad; gibt (d, Endposition) zurück. y = Grundlinie."""
    gs, cmap, upm = f.getGlyphSet(), f.getBestCmap(), f["head"].unitsPerEm
    s, d = size / upm, []
    for ch in text:
        g = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        gs[g].draw(TransformPen(pen, (s, 0, 0, -s, x, y)))
        d.append(pen.getCommands())
        x += gs[g].width * s + track
    return " ".join(d), x

def width(f, text, size, track=0.0):
    return run(f, text, size, 0, 0, track)[1] - (track if text else 0)

FOLDER = "M0 8Q0 0 8 0H27L35 9H68Q76 9 76 17V52Q76 60 68 60H8Q0 60 0 52Z"

def siegel(c):
    ink, acc, mut = c
    p = []
    p.append(f'<circle cx="170" cy="170" r="160" fill="none" stroke="{acc}" stroke-width="6"/>')
    p.append(f'<circle cx="170" cy="170" r="144" fill="none" stroke="{acc}" stroke-width="2.5"/>')
    # zwei Ordner nebeneinander (zwei Fenster, wie der Commander)
    p.append(f'<path transform="translate(84 86)" d="{FOLDER}" fill="none" stroke="{ink}" stroke-width="4.5" stroke-linejoin="round"/>')
    p.append(f'<path transform="translate(180 86)" d="{FOLDER}" fill="none" stroke="{acc}" stroke-width="4.5" stroke-linejoin="round"/>')
    p.append(f'<path d="M163 112H177M172 106L178 112L172 118" fill="none" stroke="{mut}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
    # Wortmarke
    sz = 54
    w1, w2 = width(SERIF, "Ordner", sz), width(ITAL, "werk", sz)
    x = 170 - (w1 + w2) / 2
    d1, x2 = run(SERIF, "Ordner", sz, x, 218)
    d2, _ = run(ITAL, "werk", sz, x2, 218)
    p.append(f'<path d="{d1}" fill="{ink}"/><path d="{d2}" fill="{acc}"/>')
    # Haarlinie
    p.append(f'<path d="M120 236H220" stroke="{acc}" stroke-width="1" opacity=".6"/>')
    # powered by luro
    a, b, c2, h = "POWERED BY ", "lu", "ro", " HOMELAB"
    s1, s2 = 10.5, 22
    wa, wb, wc = width(MONO, a, s1, 1.2) + 1.2, width(SERIF, b, s2), width(ITAL, c2, s2)
    wh = width(MONO, h, s1, 1.2) + 1.2
    x = 170 - (wa + wb + wc + wh) / 2
    da, x = run(MONO, a, s1, x, 272, 1.2)
    db, x = run(SERIF, b, s2, x, 274)
    dc, x = run(ITAL, c2, s2, x, 274)
    dh, _ = run(MONO, h, s1, x + 1.2, 272, 1.2)
    du, _ = run(MONO, "lurohome.de", 10, 170 - width(MONO, "lurohome.de", 10, 0.6) / 2, 296, 0.6)
    p.append(f'<path d="{dh}{du}" fill="{mut}"/>')
    p.append(f'<path d="{da}" fill="{mut}"/><path d="{db}" fill="{ink}"/><path d="{dc}" fill="{acc}"/>')
    return "".join(p)

HELL, DUNKEL = ("#242321", "#c75d3b", "#77736c"), ("#f6f0e8", "#e47a55", "#b8aea4")
head = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 340 340" role="img" aria-label="Ordnerwerk · powered by luro"%s>'
for name, col in (("hell", HELL), ("dunkel", DUNKEL)):
    open(f"{out}/ordnerwerk-siegel-{name}.svg", "w").write(head % "" + siegel(col) + "</svg>")
# farbvariabel: Farben kommen aus der Seite/App (--ink, --accent, --muted)
fv = siegel(("var(--ink)", "var(--accent)", "var(--muted)"))
open(f"{out}/ordnerwerk-siegel-farbvariabel.svg", "w").write(head % ' class="ordnerwerk-siegel"' + fv + "</svg>")
