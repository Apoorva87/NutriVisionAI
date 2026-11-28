#!/usr/bin/env python3
"""Generate the NutriVision app icon ("macro aperture").

Concept: a thin six-blade camera aperture whose blades carry the app's three
macro gradients (protein / fat / carbs), opening onto a place setting -- a
burger on a plate with a fork and spoon. The camera iris doubles as a macro
ring -- "see your meal, see its macros".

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
HEX_ROT = -90     # pointy top: flat left/right sides

# Two compositions. "outside": the thin aperture is the plate's rim and a fork
# and knife flank it like a place setting. "inside": a wide aperture frames a
# plate with fork and spoon beside it inside the lens.
LAYOUTS = {
    "outside": dict(R_OPEN=290, R_LENS=328, R_BARREL=346, PLATE_R=244, BURGER_SCALE=1.32,
                    CUTLERY="outside", CUTLERY_X=418, CUTLERY_SCALE=1.5),
    "inside": dict(R_OPEN=356, R_LENS=410, R_BARREL=430, PLATE_R=186, BURGER_SCALE=1.0,
                   CUTLERY="inside", CUTLERY_X=250, CUTLERY_SCALE=1.0),
}
DEFAULT_LAYOUT = "outside"
R_OPEN = R_LENS = R_BARREL = PLATE_R = CUTLERY_X = 0
BURGER_SCALE = CUTLERY_SCALE = 1.0
CUTLERY = "outside"


def use_layout(name: str) -> None:
    globals().update(LAYOUTS[name])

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
            f'stroke-opacity=".5" stroke-width="26" filter="url(#seamBlur)"/></g>'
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


# Utensil handle shared by fork and spoon (local coords, y grows downwards).
HANDLE = ("M-7 {top} L7 {top} C9 20 13 80 13 138 C13 155 7 164 0 164 "
          "C-7 164 -13 155 -13 138 C-13 80 -9 20 -7 {top} Z")


def burger() -> str:
    """Side-view burger, centred on (0, 0) in local coordinates."""
    seeds = [(-62, -74, -25), (-18, -92, 8), (30, -88, -14), (72, -64, 22),
             (-92, -44, -38), (8, -58, 0), (52, -36, 16), (-40, -46, 30)]
    seed_svg = "".join(
        f'<ellipse cx="{x}" cy="{y}" rx="9" ry="4.8" transform="rotate({r} {x} {y})" fill="#fff7e2"/>'
        for x, y, r in seeds
    )
    # Lettuce: a frilly band whose lower edge is a run of small scallops.
    frill = " ".join(f"Q{f(x + 9)} 22 {f(x + 18)} 10" for x in range(-134, 134, 18))
    lettuce = f"M-138 -10 L138 -10 L136 10 L-134 10 {frill}".replace("L-134 10 Q", "L-134 10 Q")
    lettuce = (f"M-138 -10 L138 -10 Q140 4 134 10 "
               + " ".join(f"Q{f(x - 9)} 24 {f(x - 18)} 10" for x in range(134, -134, -18))
               + " Q-142 4 -138 -10 Z")
    cheese = ("M-130 6 L130 6 L130 22 L104 22 L92 46 L80 22 L18 22 L4 52 L-10 22 "
              "L-70 22 L-84 42 L-98 22 L-130 22 Z")
    return f"""
<ellipse cx="0" cy="104" rx="134" ry="15" fill="#000" opacity=".28" filter="url(#soft)"/>
<path d="M-118 52 L118 52 L118 74 Q118 102 90 102 L-90 102 Q-118 102 -118 74 Z" fill="url(#bunLow)"/>
<rect x="-128" y="12" width="256" height="46" rx="23" fill="url(#patty)"/>
<path d="M-112 30 h18 M-60 40 h22 M10 30 h24 M70 42 h20" stroke="#3a1c0c" stroke-width="4" stroke-linecap="round" opacity=".55"/>
<path d="{cheese}" fill="url(#cheese)" stroke-linejoin="round"/>
<path d="{lettuce}" fill="url(#lettuce)"/>
<path d="M-126 -14 C-126 -80 -72 -114 0 -114 C72 -114 126 -80 126 -14 Q126 -2 112 -2 L-112 -2 Q-126 -2 -126 -14 Z" fill="url(#bunTop)"/>
<ellipse cx="-58" cy="-84" rx="34" ry="12" transform="rotate(-24 -58 -84)" fill="#fff" opacity=".28"/>
{seed_svg}
"""


def fork() -> str:
    tines = "".join(
        f'<rect x="{f(-21.5 + i * 12)}" y="-164" width="7" height="68" rx="3.5"/>' for i in range(4)
    )
    head = "M-21.5 -104 L21.5 -104 L21.5 -86 C21.5 -64 10 -56 7 -40 L-7 -40 C-10 -56 -21.5 -64 -21.5 -86 Z"
    return f'<g fill="url(#silver)">{tines}<path d="{head}"/><path d="{HANDLE.format(top=-44)}"/></g>'


def knife() -> str:
    blade = ("M-11 -40 L-11 -150 Q-11 -166 3 -163 Q24 -152 24 -72 L24 -40 Q24 -34 16 -34 "
             "L-6 -34 Q-11 -34 -11 -40 Z")
    return (
        f'<g fill="url(#silver)"><path d="{blade}"/><path d="{HANDLE.format(top=-38)}"/></g>'
        '<path d="M14 -150 Q20 -120 20 -60" stroke="#fff" stroke-width="4" fill="none" '
        'stroke-linecap="round" opacity=".6"/>'
    )


def spoon() -> str:
    return (
        '<g fill="url(#silver)">'
        '<ellipse cx="0" cy="-112" rx="30" ry="50"/>'
        f'<path d="{HANDLE.format(top=-66)}"/></g>'
        '<ellipse cx="-6" cy="-118" rx="16" ry="32" fill="#fff" opacity=".45"/>'
    )


def plate_and_food() -> tuple[str, str]:
    defs = """
<radialGradient id="plate" cx="46%" cy="40%" r="62%">
  <stop offset="0" stop-color="#ffffff"/><stop offset=".78" stop-color="#f3efe8"/>
  <stop offset="1" stop-color="#d6cfc4"/></radialGradient>
<radialGradient id="well" cx="50%" cy="45%" r="55%">
  <stop offset="0" stop-color="#fbf9f5"/><stop offset="1" stop-color="#ece6dc"/></radialGradient>
<linearGradient id="bunTop" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#fcc46a"/><stop offset=".6" stop-color="#f0a040"/>
  <stop offset="1" stop-color="#d4812a"/></linearGradient>
<linearGradient id="bunLow" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#f7b555"/><stop offset="1" stop-color="#c9772a"/></linearGradient>
<linearGradient id="patty" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#8a5030"/><stop offset="1" stop-color="#4a2414"/></linearGradient>
<linearGradient id="cheese" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#fde047"/><stop offset="1" stop-color="#f5b30b"/></linearGradient>
<linearGradient id="lettuce" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#6ee7a0"/><stop offset="1" stop-color="#16a34a"/></linearGradient>
<linearGradient id="silver" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#cbd5e1"/><stop offset=".45" stop-color="#f8fafc"/>
  <stop offset="1" stop-color="#94a3b8"/></linearGradient>
"""
    def utensil(x: float, shape: str) -> str:
        place = f"translate({f(x)} {CY}) scale({CUTLERY_SCALE})"
        shadow = shape.replace("url(#silver)", "#000").replace('fill="#fff"', 'fill="#000"').replace('stroke="#fff"', 'stroke="#000"')
        return (
            f'<g transform="translate(6 12)" opacity=".5" filter="url(#soft)">'
            f'<g transform="{place}">{shadow}</g></g>'
            f'<g transform="{place}">{shape}</g>'
        )

    well = PLATE_R * 0.79
    food = f"""
<circle cx="{CX}" cy="{CY + 12}" r="{PLATE_R}" fill="#000" opacity=".5" filter="url(#soft)"/>
<circle cx="{CX}" cy="{CY}" r="{PLATE_R}" fill="url(#plate)"/>
<circle cx="{CX}" cy="{CY}" r="{f(well)}" fill="url(#well)"/>
<circle cx="{CX}" cy="{CY}" r="{f(well)}" fill="none" stroke="#d6cec2" stroke-width="3"/>
<g transform="translate({CX} {CY + 8 * BURGER_SCALE}) scale({BURGER_SCALE})">{burger()}</g>
"""
    second = knife() if CUTLERY == "outside" else spoon()
    cutlery = utensil(CX - CUTLERY_X, fork()) + utensil(CX + CUTLERY_X, second)
    return defs, food, cutlery


def build_svg() -> str:
    blade_defs, blades, hexagon = aperture()
    food_defs, food, cutlery = plate_and_food()
    inside_cutlery = cutlery if CUTLERY == "inside" else ""
    outside_cutlery = cutlery if CUTLERY == "outside" else ""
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
<filter id="soft" filterUnits="userSpaceOnUse" x="-{SIZE}" y="-{SIZE}" width="{3 * SIZE}" height="{3 * SIZE}"><feGaussianBlur stdDeviation="9"/></filter>
<filter id="seamBlur" filterUnits="userSpaceOnUse" x="0" y="0" width="{SIZE}" height="{SIZE}"><feGaussianBlur stdDeviation="5"/></filter>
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
{inside_cutlery}
</g>
<polygon points="{hexagon}" fill="none" stroke="#0b0713" stroke-width="6" stroke-linejoin="round"/>
<circle cx="{CX}" cy="{CY}" r="{R_LENS}" fill="url(#sheen)" pointer-events="none"/>
{outside_cutlery}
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
    ap.add_argument("--layout", choices=sorted(LAYOUTS), default=DEFAULT_LAYOUT)
    ap.add_argument("--out", type=Path, help="Write only a 1024px preview PNG here.")
    args = ap.parse_args()

    use_layout(args.layout)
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
