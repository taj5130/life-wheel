#!/usr/bin/env python3
"""Draws the Life Wheel icon and writes every size the three apps use.

The icon is the app's own chart: wedges as wide as their importance, filled
as far as their score, one in red (the area to focus on) and one in orange (worth working on too). All geometry is
here, so every platform's icon is the same drawing.

    python3 icon/make_icons.py        (needs rsvg-convert: brew install librsvg)
"""
import math
import os
import shutil
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HERE = os.path.join(ROOT, "icon")

# Spec section 6 colours.
# On the navy tile the app's own blue (#126995) and red (#A10000) are too dark to read, so the
# light icon uses their dark-mode versions; orange is the app's own.
LIGHT = dict(bg_top="#135A80", bg_bottom="#0C4767", pet="#3F9BCB", acc="#EF5B50", warm="#EC953B", well="#FFFFFF", well_alpha=0.10, hole="#0C4767")
DARK = dict(bg_top="#1A1E2C", bg_bottom="#0B0D14", pet="#3F9BCB", acc="#EF5B50", warm="#F5AE62", well="#FFFFFF", well_alpha=0.08, hole="#10121A")

# (importance, score); the red one is the low score at high importance.
WEDGES = [(5, 9.0), (5, 5.4), (3, 8.4), (4, 7.0), (2, 9.6), (3, 6.2), (3, 8.6)]
HOT = 1
WARM = 5  # saffron: worth working on too


def petals(cx, cy, R, r0, gap_deg, round_px):
    """Yields (kind, path d) in SVG coordinates. kind: well, pet or hot."""
    total = sum(w for w, _ in WEDGES)
    a = -math.pi / 2 - 2 * math.pi * WEDGES[0][0] / total / 2  # first wedge centred at the top
    out = []
    for i, (w, s) in enumerate(WEDGES):
        span = 2 * math.pi * w / total
        g = math.radians(gap_deg) / 2
        a0, a1 = a + g, a + span - g
        a += span
        for kind, ro in (("well", R), ("hot" if i == HOT else "warm" if i == WARM else "pet", r0 + (R - r0) * s / 10)):
            out.append((kind, sector(cx, cy, r0, ro, a0, a1, round_px)))
    return out


def sector(cx, cy, ri, ro, a0, a1, rr):
    """An annular sector with its four corners rounded by rr."""
    P = lambda r, t: (cx + r * math.cos(t), cy + r * math.sin(t))
    f = lambda p: f"{p[0]:.2f} {p[1]:.2f}"
    rr = min(rr, (ro - ri) / 2.2)
    do, di = rr / ro, rr / ri  # angle a corner's rounding takes at each radius
    large = lambda x0, x1: 1 if x1 - x0 > math.pi else 0
    d = [f"M{f(P(ri + rr, a0))}", f"L{f(P(ro - rr, a0))}",
         f"Q{f(P(ro, a0))} {f(P(ro, a0 + do))}",
         f"A{ro:.2f} {ro:.2f} 0 {large(a0 + do, a1 - do)} 1 {f(P(ro, a1 - do))}",
         f"Q{f(P(ro, a1))} {f(P(ro - rr, a1))}",
         f"L{f(P(ri + rr, a1))}",
         f"Q{f(P(ri, a1))} {f(P(ri, a1 - di))}",
         f"A{ri:.2f} {ri:.2f} 0 {large(a0 + di, a1 - di)} 0 {f(P(ri, a0 + di))}",
         f"Q{f(P(ri, a0))} {f(P(ri + rr, a0))}", "Z"]
    return "".join(d)


def wheel_svg(c, size=1024, R=360, r0=74, gap=2.6, rr=14, background=True, shadow=True):
    cx = cy = size / 2
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">',
             "<defs>",
             f'<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg_top"]}"/><stop offset="1" stop-color="{c["bg_bottom"]}"/></linearGradient>',
             '<filter id="sh" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="8" stdDeviation="12" flood-color="#0B1440" flood-opacity="0.22"/></filter>',
             "</defs>"]
    if background:
        parts.append(f'<rect width="{size}" height="{size}" fill="url(#bg)"/>')
    shapes = petals(cx, cy, R, r0, gap, rr)
    for kind, d in shapes:
        if kind == "well":
            parts.append(f'<path d="{d}" fill="{c["well"]}" fill-opacity="{c["well_alpha"]}"/>')
    parts.append(f'<g{" filter=\"url(#sh)\"" if shadow and c is LIGHT else ""}>')
    for kind, d in shapes:
        if kind != "well":
            parts.append(f'<path d="{d}" fill="{c["acc"] if kind == "hot" else c["warm"] if kind == "warm" else c["pet"]}"/>')
    parts.append("</g>")
    parts.append("</svg>")
    return "\n".join(parts)


def tinted_svg(size=1024, R=360, r0=74, gap=2.6, rr=14):
    """iOS 18's tinted icon: greyscale on black; the system colours it."""
    cx = cy = size / 2
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">',
             f'<rect width="{size}" height="{size}" fill="#000"/>']
    for kind, d in petals(cx, cy, R, r0, gap, rr):
        fill = {"well": "#FFFFFF\" fill-opacity=\"0.14", "pet": "#B8B8B8", "warm": "#DCDCDC", "hot": "#FFFFFF"}[kind]
        parts.append(f'<path d="{d}" fill="{fill}"/>')
    parts.append("</svg>")
    return "\n".join(parts)


def favicon_svg():
    """Small sizes: fewer, bolder wedges on a round plate; follows dark mode."""
    global WEDGES, HOT
    keep = WEDGES, HOT
    WEDGES, HOT = [(5, 9.2), (5, 5.4), (4, 8.2), (4, 6.8), (4, 9.0)], 1
    body = "".join(
        f'<path class="{k}" d="{d}"/>' for k, d in petals(32, 32, 29, 7, 5, 1.6))
    WEDGES, HOT = keep
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
            "<style>.well{fill:#0C4767;fill-opacity:.12}.pet{fill:#126995}.warm{fill:#EC953B}.hot{fill:#A10000}"
            "@media (prefers-color-scheme:dark){.well{fill:#fff;fill-opacity:.12}.pet{fill:#3F9BCB}.warm{fill:#F5AE62}.hot{fill:#EF5B50}}</style>"
            f"{body}</svg>")


def android_vector(kinds, colours, alphas=None):
    """An adaptive-icon foreground: 108 dp, the wheel inside the 66 dp safe circle."""
    alphas = alphas or {}
    lines = ['<?xml version="1.0" encoding="utf-8"?>',
             "<!-- Made by icon/make_icons.py; edit that, not this. -->",
             '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
             '    android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">']
    for kind, d in petals(54, 54, 31, 6.5, 2.6, 1.3):
        if kind not in kinds:
            continue
        alpha = f' android:fillAlpha="{alphas[kind]}"' if kind in alphas else ""
        lines.append(f'    <path android:fillColor="{colours[kind]}"{alpha} android:pathData="{d}" />')
    lines.append("</vector>")
    return "\n".join(lines) + "\n"


def png(svg, path, size):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as t:
        t.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", path, t.name], check=True)
    os.unlink(t.name)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def main():
    if not shutil.which("rsvg-convert"):
        raise SystemExit("needs rsvg-convert: brew install librsvg")

    # Masters, kept beside this script.
    write(os.path.join(HERE, "icon-light.svg"), wheel_svg(LIGHT))
    write(os.path.join(HERE, "icon-dark.svg"), wheel_svg(DARK))
    write(os.path.join(HERE, "icon-tinted.svg"), tinted_svg())
    png(wheel_svg(LIGHT), os.path.join(HERE, "icon-light.png"), 1024)
    png(wheel_svg(DARK), os.path.join(HERE, "icon-dark.png"), 1024)

    # iOS: one 1024 icon per appearance; Xcode makes the other sizes.
    ios = os.path.join(ROOT, "ios/LifeWheel/Assets.xcassets")
    icon_set = os.path.join(ios, "AppIcon.appiconset")
    png(wheel_svg(LIGHT, shadow=True), os.path.join(icon_set, "icon-light.png"), 1024)
    png(wheel_svg(DARK, background=False), os.path.join(icon_set, "icon-dark.png"), 1024)
    png(tinted_svg(), os.path.join(icon_set, "icon-tinted.png"), 1024)
    write(os.path.join(ios, "Contents.json"), '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
    write(os.path.join(icon_set, "Contents.json"), """{
  "images" : [
    { "filename" : "icon-light.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "icon-dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ], "filename" : "icon-tinted.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
""")

    # Android: adaptive icon (vector) with its own monochrome layer for themed icons.
    res = os.path.join(ROOT, "android/app/src/main/res")
    write(os.path.join(res, "drawable/ic_launcher_foreground.xml"),
          android_vector({"well", "pet", "warm", "hot"}, {"well": "#FFFFFF", "pet": LIGHT["pet"], "warm": LIGHT["warm"], "hot": LIGHT["acc"]}, {"well": "0.10"}))
    write(os.path.join(res, "drawable/ic_launcher_monochrome.xml"),
          android_vector({"pet", "warm", "hot"}, {"pet": "#FFFFFFFF", "warm": "#FFFFFFFF", "hot": "#FFFFFFFF"}))
    write(os.path.join(res, "drawable/ic_launcher_background.xml"), """<?xml version="1.0" encoding="utf-8"?>
<!-- Made by icon/make_icons.py; edit that, not this. -->
<shape xmlns:android="http://schemas.android.com/apk/res/android">
    <gradient android:angle="270" android:startColor="#135A80" android:endColor="#0C4767" />
</shape>
""")
    write(os.path.join(res, "mipmap-anydpi-v26/ic_launcher.xml"), """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
""")
    # Play Store listing icon.
    png(wheel_svg(LIGHT), os.path.join(HERE, "play-store-512.png"), 512)

    # Web: favicon, home-screen icons and a manifest.
    pub = os.path.join(ROOT, "web/public")
    write(os.path.join(pub, "favicon.svg"), favicon_svg())
    png(wheel_svg(LIGHT), os.path.join(pub, "apple-touch-icon.png"), 180)
    png(wheel_svg(LIGHT), os.path.join(pub, "icon-192.png"), 192)
    png(wheel_svg(LIGHT), os.path.join(pub, "icon-512.png"), 512)
    # Maskable: the wheel smaller, so a round or squircle crop keeps all of it.
    png(wheel_svg(LIGHT, R=300, r0=78, shadow=False), os.path.join(pub, "icon-maskable-512.png"), 512)
    print("icons written")


if __name__ == "__main__":
    main()
