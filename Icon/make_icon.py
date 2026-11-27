#!/usr/bin/env python3
"""Generate the Mission Finder app icon.

Writes Icon/AppIcon.svg (the source of truth) and, when rsvg-convert and Pillow are available,
Icon/AppIcon.png (1024 px) and Icon/AppIcon.icns.

    python3 Icon/make_icon.py
"""
import math
import os
import random
import shutil
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
S = 1024
# macOS Big Sur icon grid: an 824 px rounded square centred on the canvas.
BODY = 824
OFF = (S - BODY) / 2
RADIUS = 185

rng = random.Random(20261127)

# Star systems (x, y) in body-relative units 0..1, and the hyperlanes between them.
systems = [
    (0.17, 0.30), (0.33, 0.18), (0.30, 0.47), (0.52, 0.33), (0.47, 0.62),
    (0.72, 0.22), (0.73, 0.46), (0.22, 0.72), (0.40, 0.84), (0.64, 0.78),
    (0.86, 0.70),
]
lanes = [(0, 1), (0, 2), (1, 3), (2, 3), (2, 4), (3, 5), (3, 6), (5, 6), (4, 7), (7, 8),
         (4, 9), (8, 9), (6, 10), (9, 10), (4, 6)]
TARGET = 6  # the undiscovered system the reticle points at


def px(p):
    return OFF + p[0] * BODY, OFF + p[1] * BODY


def svg():
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">']
    out.append("""<defs>
  <linearGradient id="bg" x1="0" y1="0" x2="0.35" y2="1">
    <stop offset="0" stop-color="#1b2d63"/>
    <stop offset="0.55" stop-color="#0d1736"/>
    <stop offset="1" stop-color="#070c1f"/>
  </linearGradient>
  <radialGradient id="nebula" cx="0.30" cy="0.70" r="0.55">
    <stop offset="0" stop-color="#7a4fd1" stop-opacity="0.55"/>
    <stop offset="0.6" stop-color="#4b2f8f" stop-opacity="0.18"/>
    <stop offset="1" stop-color="#4b2f8f" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="nebula2" cx="0.85" cy="0.15" r="0.45">
    <stop offset="0" stop-color="#2fb3c9" stop-opacity="0.35"/>
    <stop offset="1" stop-color="#2fb3c9" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="glow" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0" stop-color="#ffe08a" stop-opacity="0.95"/>
    <stop offset="0.25" stop-color="#ffc24a" stop-opacity="0.55"/>
    <stop offset="1" stop-color="#ff9d2e" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="node" cx="0.4" cy="0.35" r="0.65">
    <stop offset="0" stop-color="#ffffff"/>
    <stop offset="1" stop-color="#8fb0f5"/>
  </radialGradient>
  <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#ffffff" stop-opacity="0.35"/>
    <stop offset="0.5" stop-color="#ffffff" stop-opacity="0.04"/>
    <stop offset="1" stop-color="#ffffff" stop-opacity="0.12"/>
  </linearGradient>
  <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
    <feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000" flood-opacity="0.35"/>
  </filter>
  <filter id="soft"><feGaussianBlur stdDeviation="2.2"/></filter>""")
    out.append(f'  <clipPath id="body"><rect x="{OFF}" y="{OFF}" width="{BODY}" height="{BODY}" rx="{RADIUS}"/></clipPath>')
    out.append("</defs>")

    # Body
    out.append(f'<g filter="url(#shadow)"><rect x="{OFF}" y="{OFF}" width="{BODY}" height="{BODY}" rx="{RADIUS}" fill="url(#bg)"/></g>')
    out.append('<g clip-path="url(#body)">')
    out.append(f'<rect x="{OFF}" y="{OFF}" width="{BODY}" height="{BODY}" fill="url(#nebula)"/>')
    out.append(f'<rect x="{OFF}" y="{OFF}" width="{BODY}" height="{BODY}" fill="url(#nebula2)"/>')

    # Background stars
    for _ in range(140):
        x = OFF + rng.random() * BODY
        y = OFF + rng.random() * BODY
        r = rng.choice([0.9, 1.1, 1.3, 1.6, 2.0, 2.6])
        o = rng.uniform(0.25, 0.85)
        out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="#ffffff" opacity="{o:.2f}"/>')

    # Hyperlanes
    for a, b in lanes:
        (x1, y1), (x2, y2) = px(systems[a]), px(systems[b])
        lit = TARGET in (a, b)
        color, width, op = ("#ffd27a", 5, 0.9) if lit else ("#7f9be0", 4, 0.55)
        dash = ' stroke-dasharray="14 10"' if lit else ""
        out.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{color}" '
                   f'stroke-width="{width}" stroke-linecap="round" opacity="{op}"{dash}/>')

    # Systems
    for i, p in enumerate(systems):
        if i == TARGET:
            continue
        x, y = px(p)
        out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="22" fill="#8fb0f5" opacity="0.18"/>')
        out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="12" fill="url(#node)"/>')

    # Target: glow, star, and a scanning reticle
    tx, ty = px(systems[TARGET])
    out.append(f'<circle cx="{tx:.1f}" cy="{ty:.1f}" r="150" fill="url(#glow)"/>')
    out.append(f'<circle cx="{tx:.1f}" cy="{ty:.1f}" r="22" fill="#fff6d8"/>')
    # four-point sparkle
    k = 46
    out.append(f'<path d="M {tx} {ty-k} Q {tx+6} {ty-6} {tx+k} {ty} Q {tx+6} {ty+6} {tx} {ty+k} '
               f'Q {tx-6} {ty+6} {tx-k} {ty} Q {tx-6} {ty-6} {tx} {ty-k} Z" fill="#ffffff" opacity="0.95"/>')
    ring = 92
    out.append(f'<circle cx="{tx:.1f}" cy="{ty:.1f}" r="{ring}" fill="none" stroke="#ffd27a" stroke-width="9" opacity="0.95"/>')
    out.append(f'<circle cx="{tx:.1f}" cy="{ty:.1f}" r="{ring+34}" fill="none" stroke="#ffd27a" stroke-width="4" '
               f'stroke-dasharray="6 16" opacity="0.6"/>')
    # reticle ticks
    for ang in (0, 90, 180, 270):
        a = math.radians(ang)
        x1, y1 = tx + math.cos(a) * (ring - 26), ty + math.sin(a) * (ring - 26)
        x2, y2 = tx + math.cos(a) * (ring + 18), ty + math.sin(a) * (ring + 18)
        out.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="#ffe7a8" '
                   f'stroke-width="9" stroke-linecap="round"/>')
    # sweep arc (radar)
    a0, a1 = math.radians(-60), math.radians(10)
    r2 = ring + 60
    out.append(f'<path d="M {tx + math.cos(a0)*r2:.1f} {ty + math.sin(a0)*r2:.1f} A {r2} {r2} 0 0 1 '
               f'{tx + math.cos(a1)*r2:.1f} {ty + math.sin(a1)*r2:.1f}" fill="none" stroke="#ffd27a" '
               f'stroke-width="6" stroke-linecap="round" opacity="0.45"/>')
    out.append("</g>")

    # Glass rim
    out.append(f'<rect x="{OFF+1.5}" y="{OFF+1.5}" width="{BODY-3}" height="{BODY-3}" rx="{RADIUS-1.5}" '
               f'fill="none" stroke="url(#rim)" stroke-width="3"/>')
    out.append("</svg>")
    return "\n".join(out)


def main():
    svg_path = os.path.join(HERE, "AppIcon.svg")
    with open(svg_path, "w") as f:
        f.write(svg())
    print("wrote", svg_path)

    if not shutil.which("rsvg-convert"):
        print("rsvg-convert not found (brew install librsvg); skipping PNG/ICNS")
        return
    png = os.path.join(HERE, "AppIcon.png")
    subprocess.run(["rsvg-convert", "-w", "1024", "-h", "1024", svg_path, "-o", png], check=True)
    print("wrote", png)
    icns = os.path.join(HERE, "AppIcon.icns")

    if shutil.which("iconutil"):
        # macOS: build an .iconset and let Apple's iconutil pack it.
        iconset = os.path.join(HERE, "AppIcon.iconset")
        shutil.rmtree(iconset, ignore_errors=True)
        os.makedirs(iconset)
        for size in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
                px_size = str(size * scale)
                subprocess.run(["rsvg-convert", "-w", px_size, "-h", px_size, svg_path,
                                "-o", os.path.join(iconset, name)], check=True)
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icns], check=True)
        shutil.rmtree(iconset, ignore_errors=True)
        print("wrote", icns)
        return

    try:
        from PIL import Image
    except ImportError:
        print("Neither iconutil nor Pillow available; skipping ICNS")
        return
    img = Image.open(png).convert("RGBA")
    img.save(icns, format="ICNS",
             sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
    print("wrote", icns)


if __name__ == "__main__":
    main()
