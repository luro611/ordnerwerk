#!/usr/bin/env python3
"""Erzeugt das Programm-Icon (AppIcon.appiconset) aus den zwei Ordnern. Aufruf: python3 logo/icon.py <Ausgabeordner>"""
import sys, os, subprocess, json
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
F = "M0 8Q0 0 8 0H27L35 9H68Q76 9 76 17V52Q76 60 68 60H8Q0 60 0 52Z"
ink, acc, mut = "#242321", "#c75d3b", "#77736c"
s = 3.7; w = 76 * s; gap = 78; x0 = (1024 - (2 * w + gap)) / 2; y0 = 512 - 30 * s
svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<rect x="100" y="100" width="824" height="824" rx="185" fill="#fbf8f4"/>
<rect x="103" y="103" width="818" height="818" rx="183" fill="none" stroke="{acc}" stroke-width="6"/>
<g fill="none" stroke-width="4.8" stroke-linejoin="round" stroke-linecap="round">
<path transform="translate({x0} {y0}) scale({s})" d="{F}" stroke="{ink}"/>
<path transform="translate({x0+w+gap} {y0}) scale({s})" d="{F}" stroke="{acc}"/>
<path d="M{x0+w+16} {y0+34*s}H{x0+w+gap-16}M{x0+w+gap-42} {y0+34*s-26}L{x0+w+gap-14} {y0+34*s}L{x0+w+gap-42} {y0+34*s+26}" stroke="{mut}" stroke-width="14"/>
</g></svg>'''
open(f"{out}/icon.svg", "w").write(svg)
imgs = []
for pt in (16, 32, 128, 256, 512):
    for sc in (1, 2):
        fn = f"icon_{pt}x{pt}{'@2x' if sc == 2 else ''}.png"
        subprocess.run(["magick", "-background", "none", "-density", "600", f"{out}/icon.svg", "-resize", f"{pt*sc}x{pt*sc}", f"{out}/{fn}"], check=True)
        imgs.append({"filename": fn, "idiom": "mac", "scale": f"{sc}x", "size": f"{pt}x{pt}"})
json.dump({"images": imgs, "info": {"author": "xcode", "version": 1}}, open(f"{out}/Contents.json", "w"), indent=1)
