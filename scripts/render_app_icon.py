#!/usr/bin/env python3
"""Generate the NutriVision app icon ("macro aperture").

Concept: a six-blade camera aperture whose blades carry the app's three macro
gradients (protein / fat / carbs), opening onto a plate of food. The camera
iris doubles as a macro ring -- "see your meal, see its macros".

The geometry is computed here (not hand-drawn) so the blades always tile the
lens exactly: each blade is bounded by one hexagon edge extended out to the
lens circle, the next edge's extension, and the arc between them.

Usage:
    python scripts/render_app_icon.py            # writes SVG + renders PNGs
    python scripts/render_app_icon.py --svg-only # just the SVG

Outputs:
    assets/brand/app-icon.svg                                   (source of truth)
    ios/NutriVisionAI/Supporting/Assets.xcassets/AppIcon.appiconset/icon-1024.png
    app/static/favicon.svg, app/static/apple-touch-icon.png     (web)
"""
from __future__ import annotations

import argparse
import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SVG_OUT = ROOT / "assets" / "brand" / "app-icon.svg"
IOS_PNG = ROOT / "ios/NutriVisionAI/Supporting/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
WEB_SVG = ROOT / "app" / "static" / "favicon.svg"
WEB_TOUCH = ROOT / "app" / "static" / "apple-touch-icon.png"

SIZE = 1024
CX = CY = SIZE / 2
R_OPEN = 236      # circumradius of the hexagonal opening
R_LENS = 396      # outer radius of the blade ring
R_BARREL = 424    # outer radius of the lens barrel
HEX_ROT = -8      # degrees; a slight twist reads as "in motion"

# Blade colours follow the in-app macro gradients (Theme.swift), ordered so
# neighbouring blades blend: protein -> fat -> carbs -> back to protein.
BLADES = [
    ("#38bdf8", "#0e7490"),  # protein: sky
    ("#818cf8", "#4338ca"),  # protein: indigo
    ("#e879f9", "#a21caf"),  # fat: fuchsia
    ("#fb7185", "#be123c"),  # fat: rose
    ("#fb923c", "#c2410c"),  # carbs: orange
    ("#facc15", "#b45309"),  # carbs: amber
]


def pt(r: float, deg: float) -> tuple[float, float]:
    a = math.radians(deg)
    return CX + r * math.cos(a), CY + r * math.sin(a)


def ray_circle(p: tuple[float, float], d: tuple[float, float], radius: float) -> tuple[float, float]:
    """First intersection (t > 0) of ray p + t*d with the circle centred on the icon."""
    px, py = p[0] - CX, p[1] - CY
    b = 2 * (px * d[0] + py * d[1])
    c = px * px + py * py - radius * radius
    t = (-b + math.sqrt(b * b - 4 * c)) / 2
    return p[0] + t * d[0], p[1] + t * d[1]


def f(v: float) -> str:
    return f"{v:.2f}".rstrip("0").rstrip(".")


def aperture() -> tuple[str, str]:
    """Return (defs, body) SVG fragments for the six blades."""
    verts = [pt(R_OPEN, HEX_ROT + 60 * k) for k in range(6)]
    hits = []
    for k in range(6):
        a, b = verts[k], verts[(k + 1) % 6]
        dx, dy = b[0] - a[0], b[1] - a[1]
        n = math.hypot(dx, dy)
        hits.append(ray_circle(b, (dx / n, dy / n), R_LENS))

    defs, body, seams = [], [], []
    for k in range(6):
        v = verts[(k + 1) % 6]          # the blade's tip at the opening
        p0, p1 = hits[k], hits[(k + 1) % 6]
        light, dark = BLADES[k]
        gid = f"blade{k}"
        # Light along the leading edge, dark where the next blade overlaps it:
        # that fall-off is what makes flat wedges read as stacked metal leaves.
        defs.append(
            f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" '
            f'x1="{f(p0[0])}" y1="{f(p0[1])}" x2="{f((v[0] + p1[0]) / 2)}" y2="{f((v[1] + p1[1]) / 2)}">'
            f'<stop offset="0" stop-color="{light}"/>'
            f'<stop offset="1" stop-color="{dark}"/></linearGradient>'
        )
        d = (f"M{f(v[0])} {f(v[1])} L{f(p0[0])} {f(p0[1])} "
             f"A{R_LENS} {R_LENS} 0 0 1 {f(p1[0])} {f(p1[1])} Z")
        defs.append(f'<clipPath id="bladeClip{k}"><path d="{d}"/></clipPath>')
        body.append(f'<path fill="url(#{gid})" d="{d}"/>')
        seams.append((v, p0))

    # Seam k is shared by blade k (on top) and blade k-1 (underneath). The
    # shadow is clipped to the lower blade and the highlight to the upper one,
    # so each leaf appears to sit on its neighbour rather than butt against it.
    for k, (v, p0) in enumerate(seams):
        seg = f'x1="{f(v[0])}" y1="{f(v[1])}" x2="{f(p0[0])}" y2="{f(p0[1])}"'
        body.append(
            f'<g clip-path="url(#bladeClip{(k - 1) % 6})"><line {seg} stroke="#000" '
            f'stroke-opacity=".5" stroke-width="40" filter="url(#seamBlur)"/></g>'
        )
        body.append(
            f'<g clip-path="url(#bladeClip{k})"><line {seg} stroke="#fff" '
            f'stroke-opacity=".45" stroke-width="7"/></g>'
        )
    for v, p0 in seams:
        body.append(
            f'<line x1="{f(v[0])}" y1="{f(v[1])}" x2="{f(p0[0])}" y2="{f(p0[1])}" '
            f'stroke="#120a20" stroke-width="5" stroke-linecap="round"/>'
        )

    hexagon = " ".join(f"{f(x)},{f(y)}" for x, y in verts)
    return "\n".join(defs), "\n".join(body), hexagon


AVOCADO_SKIN = (
    "M0 -84 C27 -84 38 -54 46 -28 C54 -4 64 12 64 36 C64 70 35 90 0 90 "
    "C-35 90 -64 70 -64 36 C-64 12 -54 -4 -46 -28 C-38 -54 -27 -84 0 -84 Z"
)
LEAF = "M0 0 C26 -34 74 -40 112 -6 C74 26 28 26 0 0 Z"


def plate_and_food() -> tuple[str, str]:
    defs = """
<radialGradient id="plate" cx="46%" cy="40%" r="62%">
  <stop offset="0" stop-color="#ffffff"/><stop offset=".78" stop-color="#f3efe8"/>
  <stop offset="1" stop-color="#d9d2c7"/></radialGradient>
<radialGradient id="well" cx="50%" cy="45%" r="55%">
  <stop offset="0" stop-color="#fbf9f5"/><stop offset="1" stop-color="#ebe5db"/></radialGradient>
<radialGradient id="flesh" cx="50%" cy="58%" r="60%">
  <stop offset="0" stop-color="#f4f7b5"/><stop offset=".55" stop-color="#cfe47a"/>
  <stop offset="1" stop-color="#7fb04a"/></radialGradient>
<radialGradient id="pit" cx="38%" cy="34%" r="70%">
  <stop offset="0" stop-color="#c98a52"/><stop offset=".6" stop-color="#8a4b24"/>
  <stop offset="1" stop-color="#5e2f14"/></radialGradient>
<radialGradient id="tomato" cx="36%" cy="32%" r="72%">
  <stop offset="0" stop-color="#ff8a7a"/><stop offset=".45" stop-color="#ef4444"/>
  <stop offset="1" stop-color="#991b1b"/></radialGradient>
<linearGradient id="leaf" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#4ade80"/><stop offset="1" stop-color="#15803d"/></linearGradient>
<radialGradient id="yolk" cx="40%" cy="36%" r="70%">
  <stop offset="0" stop-color="#fde68a"/><stop offset=".6" stop-color="#fbbf24"/>
  <stop offset="1" stop-color="#d97706"/></radialGradient>
"""

    def tomato(x: float, y: float, r: float, rot: float) -> str:
        calyx = " ".join(
            f"{f(r * 0.34 * math.cos(math.radians(a)))},{f(r * 0.34 * math.sin(math.radians(a)))} "
            f"{f(r * 0.1 * math.cos(math.radians(a + 36)))},{f(r * 0.1 * math.sin(math.radians(a + 36)))}"
            for a in range(-90, 270, 72)
        )
        return (
            f'<g transform="translate({f(x)} {f(y)})">'
            f'<circle r="{f(r)}" cy="5" fill="#000" opacity=".18" filter="url(#soft)"/>'
            f'<circle r="{f(r)}" fill="url(#tomato)"/>'
            f'<ellipse cx="{f(-r * .32)}" cy="{f(-r * .38)}" rx="{f(r * .22)}" ry="{f(r * .13)}" '
            f'transform="rotate(-35 {f(-r * .32)} {f(-r * .38)})" fill="#fff" opacity=".55"/>'
            f'<g transform="translate({f(r * .18)} {f(-r * .2)}) rotate({rot})">'
            f'<polygon points="{calyx}" fill="#16a34a"/></g></g>'
        )

    def leaf(x: float, y: float, rot: float, s: float) -> str:
        return (
            f'<g transform="translate({f(x)} {f(y)}) rotate({rot}) scale({s})">'
            f'<path d="{LEAF}" fill="url(#leaf)"/>'
            f'<path d="M4 0 C40 -6 76 -6 104 -6" stroke="#bbf7d0" stroke-opacity=".75" '
            f'stroke-width="3.5" fill="none" stroke-linecap="round"/></g>'
        )

    def lemon(x: float, y: float, r: float) -> str:
        # A citrus wheel's radial segments rhyme with the aperture blades.
        segs = []
        for i in range(8):
            a0, a1 = math.radians(i * 45 + 5), math.radians(i * 45 + 40)
            ri, ro = r * 0.12, r * 0.74
            segs.append(
                f'<path d="M{f(ri * math.cos(a0))} {f(ri * math.sin(a0))} '
                f'L{f(ro * math.cos(a0))} {f(ro * math.sin(a0))} '
                f'A{f(ro)} {f(ro)} 0 0 1 {f(ro * math.cos(a1))} {f(ro * math.sin(a1))} '
                f'L{f(ri * math.cos(a1))} {f(ri * math.sin(a1))} Z" fill="#fde047"/>'
            )
        return (
            f'<g transform="translate({f(x)} {f(y)})">'
            f'<circle r="{f(r)}" cy="5" fill="#000" opacity=".16" filter="url(#soft)"/>'
            f'<circle r="{f(r)}" fill="#eab308"/>'
            f'<circle r="{f(r * .86)}" fill="#fefce8"/>'
            + "".join(segs) + "</g>"
        )

    body = f"""
<circle cx="{CX}" cy="{CY + 10}" r="196" fill="#000" opacity=".45" filter="url(#soft)"/>
<circle cx="{CX}" cy="{CY}" r="196" fill="url(#plate)"/>
<circle cx="{CX}" cy="{CY}" r="150" fill="url(#well)"/>
<circle cx="{CX}" cy="{CY}" r="150" fill="none" stroke="#d6cec2" stroke-width="3"/>
{lemon(CX - 92, CY + 96, 40)}
{leaf(CX + 6, CY - 70, -28, 1.0)}
{leaf(CX + 14, CY - 52, 14, 0.82)}
<g transform="translate({CX - 52} {CY + 8}) rotate(-24)">
  <path d="{AVOCADO_SKIN}" fill="#000" opacity=".2" transform="translate(4 8)" filter="url(#soft)"/>
  <path d="{AVOCADO_SKIN}" fill="#2f5d1f"/>
  <path d="{AVOCADO_SKIN}" fill="url(#flesh)" transform="translate(0 6) scale(.86)"/>
  <circle cy="34" r="30" fill="url(#pit)"/>
  <ellipse cx="-9" cy="24" rx="9" ry="5.5" fill="#fff" opacity=".35" transform="rotate(-30 -9 24)"/>
</g>
{tomato(CX + 78, CY + 40, 36, 10)}
{tomato(CX + 40, CY + 96, 31, -20)}
"""
    return defs, body


def build_svg() -> str:
    blade_defs, blades, hexagon = aperture()
    food_defs, food = plate_and_food()
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">
<title>NutriVision</title>
<defs>
<radialGradient id="bg" cx="50%" cy="42%" r="75%">
  <stop offset="0" stop-color="#2a1550"/><stop offset=".55" stop-color="#160b2c"/>
  <stop offset="1" stop-color="#08040f"/></radialGradient>
<radialGradient id="glow" cx="50%" cy="50%" r="50%">
  <stop offset=".55" stop-color="#a855f7" stop-opacity=".55"/>
  <stop offset="1" stop-color="#a855f7" stop-opacity="0"/></radialGradient>
<linearGradient id="barrel" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#3b3150"/><stop offset=".5" stop-color="#16101f"/>
  <stop offset="1" stop-color="#0a0710"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#e9d5ff" stop-opacity=".9"/>
  <stop offset=".45" stop-color="#e9d5ff" stop-opacity=".05"/>
  <stop offset="1" stop-color="#c084fc" stop-opacity=".35"/></linearGradient>
<radialGradient id="opening" cx="50%" cy="50%" r="50%">
  <stop offset="0" stop-color="#1b1030"/><stop offset="1" stop-color="#06030b"/></radialGradient>
<radialGradient id="sheen" cx="32%" cy="24%" r="70%">
  <stop offset="0" stop-color="#fff" stop-opacity=".28"/>
  <stop offset=".5" stop-color="#fff" stop-opacity="0"/></radialGradient>
<filter id="soft" filterUnits="userSpaceOnUse" x="0" y="0" width="{SIZE}" height="{SIZE}"><feGaussianBlur stdDeviation="9"/></filter>
<filter id="seamBlur" filterUnits="userSpaceOnUse" x="0" y="0" width="{SIZE}" height="{SIZE}"><feGaussianBlur stdDeviation="7"/></filter>
<filter id="glowBlur" filterUnits="userSpaceOnUse" x="0" y="0" width="{SIZE}" height="{SIZE}"><feGaussianBlur stdDeviation="28"/></filter>
<clipPath id="lens"><circle cx="{CX}" cy="{CY}" r="{R_LENS}"/></clipPath>
<clipPath id="hex"><polygon points="{hexagon}"/></clipPath>
{blade_defs}
{food_defs}
</defs>
<rect width="{SIZE}" height="{SIZE}" fill="url(#bg)"/>
<circle cx="{CX}" cy="{CY}" r="{R_BARREL + 40}" fill="url(#glow)" filter="url(#glowBlur)"/>
<circle cx="{CX}" cy="{CY + 14}" r="{R_BARREL}" fill="#000" opacity=".5" filter="url(#soft)"/>
<circle cx="{CX}" cy="{CY}" r="{R_BARREL}" fill="url(#barrel)"/>
<circle cx="{CX}" cy="{CY}" r="{R_BARREL - 3}" fill="none" stroke="url(#rim)" stroke-width="5"/>
<g clip-path="url(#lens)">
{blades}
</g>
<circle cx="{CX}" cy="{CY}" r="{R_LENS}" fill="none" stroke="#0b0713" stroke-width="6"/>
<polygon points="{hexagon}" fill="url(#opening)"/>
<g clip-path="url(#hex)">
{food}
</g>
<polygon points="{hexagon}" fill="none" stroke="#0b0713" stroke-width="6" stroke-linejoin="round"/>
<circle cx="{CX}" cy="{CY}" r="{R_LENS}" fill="url(#sheen)" pointer-events="none"/>
</svg>
"""


def find_chrome() -> str | None:
    for c in (
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        shutil.which("google-chrome") or "",
        shutil.which("chromium") or "",
    ):
        if c and Path(c).exists():
            return c
    return None


def render_png(svg: str, out: Path, size: int) -> None:
    chrome = find_chrome()
    if not chrome:
        sys.exit("No Chrome/Chromium found; re-run with --svg-only or install Chrome.")
    with tempfile.TemporaryDirectory() as tmp:
        page = Path(tmp) / "icon.html"
        page.write_text(
            "<!doctype html><html><head><style>html,body{margin:0;padding:0;background:#000}"
            f"svg{{display:block;width:{size}px;height:{size}px}}</style></head><body>{svg}</body></html>"
        )
        shot = Path(tmp) / "shot.png"
        subprocess.run(
            [chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars",
             "--force-device-scale-factor=1", f"--window-size={size},{size}",
             f"--screenshot={shot}", page.as_uri()],
            check=True, capture_output=True,
        )
        out.parent.mkdir(parents=True, exist_ok=True)
        # iOS app icons must be opaque: flatten to RGB so App Store validation passes.
        try:
            from PIL import Image
            Image.open(shot).convert("RGB").crop((0, 0, size, size)).save(out, optimize=True)
        except ImportError:
            shutil.copy(shot, out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--svg-only", action="store_true")
    ap.add_argument("--out", type=Path, help="Write only a 1024px preview PNG here.")
    args = ap.parse_args()

    svg = build_svg()
    SVG_OUT.parent.mkdir(parents=True, exist_ok=True)
    SVG_OUT.write_text(svg)
    print(f"wrote {SVG_OUT.relative_to(ROOT)}")
    if args.svg_only:
        return
    if args.out:
        render_png(svg, args.out, SIZE)
        print(f"wrote {args.out}")
        return
    render_png(svg, IOS_PNG, SIZE)
    WEB_SVG.write_text(svg)
    render_png(svg.replace(f'width="{SIZE}" height="{SIZE}"', 'width="180" height="180"'), WEB_TOUCH, 180)
    for p in (IOS_PNG, WEB_SVG, WEB_TOUCH):
        print(f"wrote {p.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
