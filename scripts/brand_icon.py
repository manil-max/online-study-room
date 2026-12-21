#!/usr/bin/env python3
"""Odak Kampi uygulama ikonu: tamamen kodla cizilen ozgun kamp atesi isareti.

Stok gorsel yok, girdi dosyasi yok. Yalniz geometri (Bezier egrileri, dikdortgen,
daire) ve uygulamanin kendi kamp atesi paletinden renkler.

Kullanim (depo kokunden):
  python3 scripts/brand_icon.py                 # secili isareti yazar
  python3 scripts/brand_icon.py --variant B --out /tmp/b.png

Cikti: references/app icon/odak-kampi-isaret-1024.png (1024x1024, seffaf zemin).
Platform ikonlari bu dosyadan app/generate_icons.py ile uretilir.
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "references" / "app icon" / "odak-kampi-isaret-1024.png"
SELECTED = "A"

# Palet: scripts/build_store_art.py ve tema presetlerinin sicak tonlari.
NIGHT = (26, 30, 46)
FLAME_OUTER = (245, 120, 40)   # turuncu
FLAME_MID = (245, 165, 36)     # amber (tema accent #F5A524)
FLAME_CORE = (255, 228, 150)   # sicak krem
LOG = (122, 70, 40)
LOG_END = (214, 160, 102)
RING = (245, 165, 36)

SS = 4  # supersample


def bezier(p0, p1, p2, p3, steps=48):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        x = u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def path(start, segments):
    """segments: [(c1, c2, end), ...] birim koordinatlarda."""
    pts = [start]
    cur = start
    for c1, c2, end in segments:
        pts.extend(bezier(cur, c1, c2, end)[1:])
        cur = end
    return pts


def flame_outline(cx, base, w, h):
    """Iki dilli alev: sagda ana uc, solda kisa ikinci dil."""
    def p(x, y):
        return (cx + x * w, base - y * h)

    return path(
        p(0.05, 1.00),  # ana uc
        [
            (p(0.20, 0.80), p(0.50, 0.62), p(0.48, 0.34)),
            (p(0.46, 0.10), p(0.24, 0.00), p(0.00, 0.00)),
            (p(-0.26, 0.00), p(-0.48, 0.12), p(-0.48, 0.36)),
            (p(-0.48, 0.52), p(-0.38, 0.64), p(-0.26, 0.72)),  # ikinci dil ucu
            (p(-0.24, 0.60), p(-0.18, 0.52), p(-0.10, 0.50)),
            (p(-0.10, 0.70), p(-0.04, 0.86), p(0.05, 1.00)),
        ],
    )


def inner_flame(cx, base, w, h):
    def p(x, y):
        return (cx + x * w, base - y * h)

    return path(
        p(0.02, 1.00),
        [
            (p(0.20, 0.72), p(0.46, 0.50), p(0.44, 0.28)),
            (p(0.42, 0.08), p(0.22, 0.00), p(0.00, 0.00)),
            (p(-0.22, 0.00), p(-0.44, 0.10), p(-0.42, 0.32)),
            (p(-0.40, 0.56), p(-0.14, 0.70), p(0.02, 1.00)),
        ],
    )


def draw_log(img, center, length, thick, angle_deg):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = center
    x0, x1 = cx - length / 2, cx + length / 2
    d.rounded_rectangle([x0, cy - thick / 2, x1, cy + thick / 2], radius=thick / 2, fill=LOG + (255,))
    r = thick * 0.30
    end_x = x1 - thick / 2
    d.ellipse([end_x - r, cy - r, end_x + r, cy + r], fill=LOG_END + (255,))
    layer = layer.rotate(angle_deg, resample=Image.BICUBIC, center=center)
    img.alpha_composite(layer)


def scaled(points, s):
    return [(x * s, y * s) for x, y in points]


def mark(variant: str, size: int = 1024) -> Image.Image:
    S = size * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = S / 1000.0  # 1000 birimlik tuval

    if variant == "A":
        # Alev + capraz kutuk. Kutukler alevin altinda X yapar.
        logs_y = 770
        draw_log(img, (500 * u, logs_y * u), 620 * u, 120 * u, 18)
        draw_log(img, (500 * u, logs_y * u), 620 * u, 120 * u, 180 - 18)
        d = ImageDraw.Draw(img)
        d.polygon(scaled(flame_outline(500, 790, 520, 700), u), fill=FLAME_OUTER + (255,))
        d.polygon(scaled(inner_flame(505, 790, 330, 440), u), fill=FLAME_MID + (255,))
        d.polygon(scaled(inner_flame(508, 790, 170, 230), u), fill=FLAME_CORE + (255,))
    elif variant == "B":
        # Odak halkasi icinde alev: "odak" + "kamp atesi".
        ring_w = 70 * u
        d.ellipse([60 * u, 60 * u, 940 * u, 940 * u], outline=RING + (255,), width=int(ring_w))
        d.polygon(scaled(flame_outline(500, 800, 470, 620), u), fill=FLAME_OUTER + (255,))
        d.polygon(scaled(inner_flame(505, 800, 300, 400), u), fill=FLAME_MID + (255,))
        d.polygon(scaled(inner_flame(508, 800, 150, 205), u), fill=FLAME_CORE + (255,))
        d.rounded_rectangle([300 * u, 800 * u, 700 * u, 860 * u], radius=30 * u, fill=LOG + (255,))
    else:
        raise ValueError(variant)

    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", default=SELECTED)
    ap.add_argument("--out", type=Path, default=MASTER)
    args = ap.parse_args()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    mark(args.variant).save(args.out, optimize=True)
    print(args.out)


if __name__ == "__main__":
    main()
