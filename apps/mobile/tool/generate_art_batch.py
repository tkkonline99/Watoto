"""Generate flat kid-friendly illustrations from image_manifest.csv and library slots.

Matches the shipped house art direction: 512x512 PNG (supersampled at 768x768
and Lanczos-downsampled for crisp anti-aliased curves), warm savanna pastels,
bold #023047 outlines, no embedded text, and exact semantic matching for
quantities, spatial positions, states, animals, and scenes.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from brief_classifier import classify, strip_prompt_boilerplate

try:
    from PIL import Image, ImageDraw, ImageFilter
except ImportError as e:
    sys.exit("Pillow required: python -m pip install --user pillow\n" + str(e))

MOBILE = Path(__file__).resolve().parents[1]
REPO = MOBILE.parents[1]
MANIFEST = REPO / "content" / "production" / "images" / "image_manifest.csv"
HERO_README = Path(__file__).resolve().parent / "HERO_ART_README.md"
OUT_ROOT = MOBILE / "assets" / "images"

SIZE = 512
SCALE = 1.5
RAW_SIZE = int(SIZE * SCALE)

# Watoto brand-adjacent pastels
CREAM = (255, 250, 240, 255)
WARM_CREAM = (255, 243, 224, 255)
SKY = (135, 206, 235, 255)
SOFT_SKY = (176, 224, 245, 255)
DEEP_SKY = (33, 158, 188, 255)
NAVY = (2, 48, 71, 255)
NIGHT_BG = (28, 52, 88, 255)
TWILIGHT_BG = (56, 78, 120, 255)
GOLD = (255, 200, 87, 255)
MANGO = (251, 133, 0, 255)
CORAL = (238, 108, 90, 255)
TEAL = (43, 179, 163, 255)
MINT = (129, 216, 168, 255)
LAVENDER = (186, 170, 230, 255)
PEACH = (255, 183, 148, 255)
PINK = (255, 158, 181, 255)
BROWN = (166, 110, 72, 255)
DARK_BROWN = (108, 68, 42, 255)
SOFT_BROWN = (200, 154, 110, 255)
SAND_GROUND = (247, 229, 198, 255)
GRASS_GROUND = (184, 230, 172, 255)
GREEN = (82, 183, 136, 255)
LEAF = (116, 198, 110, 255)
WHITE = (255, 255, 255, 255)
SOFT_GRAY = (214, 222, 230, 255)
SLATE = (132, 146, 166, 255)
DARK = (40, 50, 60, 255)

STAGE_BG = {
    1: CREAM,
    2: WARM_CREAM,
    3: (236, 248, 255, 255),
    4: (255, 248, 235, 255),
    5: (240, 248, 255, 255),
    6: (246, 242, 255, 255),
    7: (236, 250, 245, 255),
    8: (255, 246, 240, 255),
    9: (240, 246, 255, 255),
    10: (246, 247, 255, 255),
}

ACCENTS = [CORAL, TEAL, GOLD, MINT, LAVENDER, PEACH, PINK, GREEN, SKY, MANGO]


class _ScaledDraw:
    """Thin coordinate-scaling wrapper around ImageDraw for supersampled AA."""

    def __init__(self, raw: ImageDraw.ImageDraw, scale: float = SCALE):
        self._raw = raw
        self._s = scale

    def _pt(self, p):
        return (p[0] * self._s, p[1] * self._s)

    def _box(self, b):
        return [b[0] * self._s, b[1] * self._s, b[2] * self._s, b[3] * self._s]

    def _w(self, w: int | float) -> int:
        return max(1, int(round(w * self._s))) if w else 0

    def ellipse(self, xy, fill=None, outline=None, width=0):
        self._raw.ellipse(self._box(xy), fill=fill, outline=outline, width=self._w(width))

    def rectangle(self, xy, fill=None, outline=None, width=0):
        self._raw.rectangle(self._box(xy), fill=fill, outline=outline, width=self._w(width))

    def rounded_rectangle(self, xy, radius=0, fill=None, outline=None, width=0):
        self._raw.rounded_rectangle(
            self._box(xy),
            radius=int(round(radius * self._s)),
            fill=fill,
            outline=outline,
            width=self._w(width),
        )

    def polygon(self, xy, fill=None, outline=None, width=0):
        pts = [self._pt(p) for p in xy]
        if width:
            self._raw.polygon(pts, fill=fill, outline=outline, width=self._w(width))
        else:
            self._raw.polygon(pts, fill=fill, outline=outline)

    def line(self, xy, fill=None, width=1):
        pts = [self._pt(p) for p in xy]
        self._raw.line(pts, fill=fill, width=self._w(width))

    def arc(self, xy, start, end, fill=None, width=1):
        self._raw.arc(self._box(xy), start, end, fill=fill, width=self._w(width))

    def pieslice(self, xy, start, end, fill=None, outline=None, width=0):
        self._raw.pieslice(
            self._box(xy), start, end, fill=fill, outline=outline, width=self._w(width)
        )


def _load_protected_heroes() -> set[str]:
    if not HERO_README.exists():
        return set()
    txt = HERO_README.read_text(encoding="utf-8")
    out: set[str] = set()
    cur_prefix = ""
    for line in txt.splitlines():
        m_dir = re.search(r"`(img/s\d{2}/)([a-z0-9_]+\.png)`", line)
        if m_dir:
            cur_prefix = m_dir.group(1)
        for m in re.finditer(r"`((?:img/s\d{2}/)?[a-z0-9_]+\.png)`", line):
            val = m.group(1)
            if "/" in val:
                out.add(val)
            elif cur_prefix:
                out.add(cur_prefix + val)
    return out


HERO_REFS = _load_protected_heroes()


def _hash(s: str) -> int:
    return int(hashlib.md5(s.encode("utf-8")).hexdigest()[:8], 16)


def _accent(seed: str, i: int = 0) -> tuple:
    return ACCENTS[(_hash(seed) + i) % len(ACCENTS)]


def _parse_stages(raw: str) -> list[int]:
    return [int(x.strip()) for x in raw.split(",") if x.strip().isdigit()]


def _stage_primary(raw: str) -> int:
    parts = _parse_stages(raw)
    return parts[0] if parts else 1


def _circle(draw, cx, cy, r, fill, outline=None, width=0):
    if (
        outline is None
        and isinstance(fill, tuple)
        and len(fill) == 4
        and fill[3] == 255
        and r >= 18
        and fill not in (NAVY, DARK, NIGHT_BG, TWILIGHT_BG)
    ):
        outline, width = NAVY, 4
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill, outline=outline, width=width)


def _ellipse(draw, box, fill, outline=None, width=0):
    w = abs(box[2] - box[0])
    h = abs(box[3] - box[1])
    if (
        outline is None
        and isinstance(fill, tuple)
        and len(fill) == 4
        and fill[3] == 255
        and min(w, h) >= 32
        and fill not in (NAVY, DARK, NIGHT_BG, TWILIGHT_BG)
    ):
        outline, width = NAVY, 4
    draw.ellipse(box, fill=fill, outline=outline, width=width)


def _soft_shadow(draw, cx, cy, rx, ry=None, alpha=34):
    ry = rx * 0.28 if ry is None else ry
    draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(2, 48, 71, alpha))


def _paint_backdrop(draw, stage: int, seed: str, *, night: bool = False, grass: bool = False):
    if night:
        draw.rectangle([0, 0, SIZE, SIZE], fill=NIGHT_BG)
        draw.ellipse([-90, 395, SIZE + 90, 560], fill=(18, 36, 66, 255))
        for i in range(10):
            sx = 40 + (_hash(seed + f"ns{i}") % 432)
            sy = 35 + ((i * 33 + _hash(seed)) % 210)
            _circle(draw, sx, sy, 3 + (i % 3), (255, 232, 140, 170), outline=None, width=0)
        return

    ground = GRASS_GROUND if grass else SAND_GROUND
    draw.ellipse([-80, 392, SIZE + 80, 560], fill=(*ground[:3], 170))
    dot_col = (*GOLD[:3], 42) if stage <= 5 else (*SKY[:3], 38)
    for corner_x, corner_y in [(0, 0), (SIZE, 0)]:
        draw.ellipse([corner_x - 68, corner_y - 68, corner_x + 68, corner_y + 68], fill=dot_col)
    for idx in range(5):
        dx = 52 + ((_hash(seed + f"x{idx}")) % 408)
        dy = 48 + ((_hash(seed + f"y{idx}")) % 290)
        if abs(dx - SIZE // 2) > 135 or abs(dy - SIZE // 2) > 125:
            draw.ellipse([dx - 10, dy - 10, dx + 10, dy + 10], fill=dot_col)


# ---------------------------------------------------------- shared primitives

def draw_sun(draw, cx, cy, r, color=GOLD):
    for a in range(0, 360, 30):
        rad = math.radians(a)
        inner = r + 10
        outer = r + (32 if a % 60 == 0 else 22)
        draw.line(
            [
                (cx + math.cos(rad) * inner, cy + math.sin(rad) * inner),
                (cx + math.cos(rad) * outer, cy + math.sin(rad) * outer),
            ],
            fill=MANGO if a % 60 == 0 else color,
            width=7,
        )
    _circle(draw, cx, cy, r, color, outline=NAVY, width=5)
    _circle(draw, cx - r * 0.28, cy - r * 0.1, r * 0.08, NAVY, outline=None)
    _circle(draw, cx + r * 0.28, cy - r * 0.1, r * 0.08, NAVY, outline=None)
    draw.arc([cx - r * 0.26, cy - r * 0.05, cx + r * 0.26, cy + r * 0.32], 20, 160, fill=NAVY, width=5)


def draw_star(draw, cx, cy, r, color=GOLD, dim: bool = False):
    pts = []
    for i in range(10):
        ang = math.radians(-90 + i * 36)
        rad = r if i % 2 == 0 else r * 0.45
        pts.append((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
    if not dim and r >= 45:
        draw.ellipse([cx - r * 1.3, cy - r * 1.3, cx + r * 1.3, cy + r * 1.3], fill=(*GOLD[:3], 55))
    draw.polygon(pts, fill=(170, 180, 210, 255) if dim else color, outline=NAVY, width=4)


def draw_cloud(draw, cx, cy, s, color=WHITE):
    _soft_shadow(draw, cx, cy + s * 0.62, s * 0.85, s * 0.16)
    draw.rounded_rectangle(
        [cx - s * 0.92, cy - s * 0.05, cx + s * 0.92, cy + s * 0.52],
        radius=int(s * 0.28),
        fill=color,
        outline=NAVY,
        width=5,
    )
    _circle(draw, cx - s * 0.44, cy - s * 0.04, s * 0.44, color, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.40, cy + s * 0.02, s * 0.40, color, outline=NAVY, width=5)
    _circle(draw, cx - s * 0.02, cy - s * 0.26, s * 0.54, color, outline=NAVY, width=5)
    # Clean interior joins
    draw.rounded_rectangle(
        [cx - s * 0.82, cy - s * 0.04, cx + s * 0.82, cy + s * 0.45],
        radius=int(s * 0.2),
        fill=color,
    )
    draw.ellipse([cx - s * 0.48, cy - s * 0.72, cx + s * 0.44, cy + s * 0.35], fill=color)


def draw_ball(draw, cx, cy, r, color=CORAL, highlight=GOLD):
    _soft_shadow(draw, cx, cy + r + 8, r * 0.78)
    _circle(draw, cx, cy, r, color, outline=NAVY, width=6)
    draw.arc([cx - r * 0.85, cy - r * 0.45, cx + r * 0.85, cy + r * 0.45], 10, 170, fill=highlight, width=8)
    _circle(draw, cx - r * 0.32, cy - r * 0.32, r * 0.16, (255, 255, 255, 190), outline=None)


def draw_face(draw, cx, cy, r, skin=SOFT_BROWN, sleeping: bool = False):
    _soft_shadow(draw, cx, cy + r + 10, r * 0.75)
    # Curly hair puffs
    for dx, dy, hr in [(-0.62, -0.52, 0.36), (0.0, -0.78, 0.42), (0.62, -0.52, 0.36)]:
        _circle(draw, cx + r * dx, cy + r * dy, r * hr, DARK_BROWN, outline=NAVY, width=4)
    _circle(draw, cx, cy, r, skin, outline=NAVY, width=5)
    if sleeping:
        draw.arc([cx - r * 0.44, cy - r * 0.18, cx - r * 0.12, cy + r * 0.06], 15, 165, fill=NAVY, width=5)
        draw.arc([cx + r * 0.12, cy - r * 0.18, cx + r * 0.44, cy + r * 0.06], 15, 165, fill=NAVY, width=5)
    else:
        _circle(draw, cx - r * 0.28, cy - r * 0.1, r * 0.11, NAVY, outline=None)
        _circle(draw, cx + r * 0.28, cy - r * 0.1, r * 0.11, NAVY, outline=None)
        _circle(draw, cx - r * 0.24, cy - r * 0.14, r * 0.04, WHITE, outline=None)
        _circle(draw, cx + r * 0.32, cy - r * 0.14, r * 0.04, WHITE, outline=None)
    draw.arc(
        [cx - r * 0.32, cy - r * 0.02, cx + r * 0.32, cy + r * 0.42],
        20,
        160,
        fill=CORAL if not sleeping else NAVY,
        width=max(5, int(r * 0.08)),
    )
    draw.ellipse([cx - r * 0.58, cy + r * 0.05, cx - r * 0.34, cy + r * 0.25], fill=(*PINK[:3], 170))
    draw.ellipse([cx + r * 0.34, cy + r * 0.05, cx + r * 0.58, cy + r * 0.25], fill=(*PINK[:3], 170))


def _draw_sleep_bubbles(draw, cx, cy):
    for i, (dx, dy, r) in enumerate([(42, -55, 12), (72, -92, 18), (108, -135, 25)]):
        _circle(draw, cx + dx, cy + dy, r, (255, 255, 255, 220), outline=NAVY, width=3)


def _draw_motion_arcs(draw, cx, cy, r):
    for side in (-1, 1):
        box = [
            cx + side * r - 28,
            cy - 44,
            cx + side * r + 28,
            cy + 44,
        ]
        if side < 0:
            draw.arc(box, 125, 235, fill=MANGO, width=6)
        else:
            draw.arc(box, -55, 55, fill=MANGO, width=6)


def draw_hands(draw, cx, cy, s, skin=SOFT_BROWN):
    _soft_shadow(draw, cx, cy + s * 0.78, s * 0.85)
    for side in (-1, 1):
        px = cx + side * s * 0.48
        for f in range(4):
            fx = px - s * 0.27 + f * s * 0.18
            draw.rounded_rectangle(
                [fx - s * 0.08, cy - s * 0.76, fx + s * 0.08, cy - s * 0.22],
                radius=int(s * 0.08),
                fill=skin,
                outline=NAVY,
                width=4,
            )
        tx = px + side * s * 0.38
        _ellipse(draw, [tx - s * 0.12, cy - s * 0.18, tx + s * 0.12, cy + s * 0.22], skin, outline=NAVY, width=4)
        _ellipse(draw, [px - s * 0.38, cy - s * 0.42, px + s * 0.38, cy + s * 0.46], skin, outline=NAVY, width=5)
    draw_star(draw, cx, cy - s * 0.88, s * 0.18, GOLD)


def draw_body(draw, cx, cy, s, skin=SOFT_BROWN):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.52)
    for side in (-1, 1):
        draw.rounded_rectangle(
            [cx + side * s * 0.18 - s * 0.11, cy + s * 0.36, cx + side * s * 0.18 + s * 0.11, cy + s * 0.92],
            radius=int(s * 0.1),
            fill=skin,
            outline=NAVY,
            width=4,
        )
        draw.rounded_rectangle(
            [cx + side * s * 0.46 - s * 0.11, cy - s * 0.18, cx + side * s * 0.46 + s * 0.11, cy + s * 0.32],
            radius=int(s * 0.1),
            fill=skin,
            outline=NAVY,
            width=4,
        )
    draw.rounded_rectangle(
        [cx - s * 0.34, cy - s * 0.24, cx + s * 0.34, cy + s * 0.44],
        radius=int(s * 0.16),
        fill=TEAL,
        outline=NAVY,
        width=5,
    )
    draw_face(draw, cx, cy - s * 0.58, s * 0.34, skin)


def draw_drum_and_notes(draw, cx, cy, s):
    _soft_shadow(draw, cx - 20, cy + s * 0.72, s * 0.78)
    # Warm African djembe / festival drum
    body_pts = [
        (cx - s * 0.62, cy - s * 0.2),
        (cx + s * 0.34, cy - s * 0.2),
        (cx + s * 0.22, cy + s * 0.68),
        (cx - s * 0.50, cy + s * 0.68),
    ]
    draw.polygon(body_pts, fill=CORAL, outline=NAVY, width=6)
    # Zigzag woven lacing
    zig = [
        (cx - s * 0.54, cy + s * 0.02),
        (cx - s * 0.34, cy + s * 0.32),
        (cx - s * 0.14, cy + s * 0.02),
        (cx + s * 0.06, cy + s * 0.32),
        (cx + s * 0.24, cy + s * 0.02),
    ]
    draw.line(zig, fill=GOLD, width=5)
    _ellipse(
        draw,
        [cx - s * 0.66, cy - s * 0.38, cx + s * 0.38, cy - s * 0.02],
        WARM_CREAM,
        outline=NAVY,
        width=6,
    )
    # Beamed musical notes floating above right
    nx, ny = cx + s * 0.55, cy - s * 0.32
    _circle(draw, nx - 28, ny + 38, 18, LAVENDER, outline=NAVY, width=4)
    _circle(draw, nx + 26, ny + 26, 18, MINT, outline=NAVY, width=4)
    draw.line([(nx - 12, ny + 36), (nx - 12, ny - 36)], fill=NAVY, width=6)
    draw.line([(nx + 42, ny + 24), (nx + 42, ny - 48)], fill=NAVY, width=6)
    draw.line([(nx - 12, ny - 36), (nx + 42, ny - 48)], fill=NAVY, width=10)


def draw_bird(draw, cx, cy, s, body=CORAL, duck: bool = False):
    col = GOLD if duck else body
    _soft_shadow(draw, cx, cy + s * 0.72, s * 0.75)
    _ellipse(draw, [cx - s * 0.85, cy - s * 0.42, cx + s * 0.55, cy + s * 0.55], col, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.48, cy - s * 0.22, s * 0.40, col, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.60, cy - s * 0.30, s * 0.08, NAVY, outline=None)
    _circle(draw, cx + s * 0.62, cy - s * 0.33, s * 0.03, WHITE, outline=None)
    beak_col = MANGO if duck else GOLD
    draw.polygon(
        [
            (cx + s * 0.84, cy - s * 0.22),
            (cx + s * 1.22, cy - s * 0.12),
            (cx + s * 0.84, cy - s * 0.02),
        ],
        fill=beak_col,
        outline=NAVY,
        width=4,
    )
    _ellipse(
        draw,
        [cx - s * 0.48, cy - s * 0.08, cx + s * 0.16, cy + s * 0.38],
        MANGO if duck else _accent("wing", 1),
        outline=NAVY,
        width=4,
    )


def draw_bear(draw, cx, cy, s, *, waving: bool = False, clapping: bool = False, sleeping: bool = False):
    _soft_shadow(draw, cx, cy + s * 1.05, s * 0.85)
    # Body
    _ellipse(draw, [cx - s * 0.72, cy + s * 0.12, cx + s * 0.72, cy + s * 1.05], BROWN, outline=NAVY, width=5)
    _ellipse(draw, [cx - s * 0.42, cy + s * 0.28, cx + s * 0.42, cy + s * 0.92], SOFT_BROWN, outline=None)
    # Paws
    if waving:
        _ellipse(draw, [cx - s * 0.95, cy + s * 0.25, cx - s * 0.58, cy + s * 0.65], BROWN, outline=NAVY, width=5)
        _ellipse(draw, [cx + s * 0.58, cy - s * 0.48, cx + s * 0.98, cy + s * 0.12], BROWN, outline=NAVY, width=5)
        draw.arc([cx + s * 0.85, cy - s * 0.65, cx + s * 1.22, cy - s * 0.1], -60, 60, fill=MANGO, width=6)
    elif clapping:
        _ellipse(draw, [cx - s * 0.48, cy + s * 0.22, cx - s * 0.04, cy + s * 0.62], BROWN, outline=NAVY, width=5)
        _ellipse(draw, [cx + s * 0.04, cy + s * 0.22, cx + s * 0.48, cy + s * 0.62], BROWN, outline=NAVY, width=5)
        _draw_motion_arcs(draw, cx, cy + s * 0.4, s * 0.62)
        draw_star(draw, cx, cy + s * 0.02, s * 0.18, GOLD)
    else:
        for side in (-1, 1):
            _ellipse(
                draw,
                [cx + side * s * 0.68 - s * 0.18, cy + s * 0.3, cx + side * s * 0.68 + s * 0.18, cy + s * 0.72],
                BROWN,
                outline=NAVY,
                width=5,
            )
    # Head & ears
    _circle(draw, cx - s * 0.52, cy - s * 0.66, s * 0.26, BROWN, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.52, cy - s * 0.66, s * 0.26, BROWN, outline=NAVY, width=5)
    _circle(draw, cx - s * 0.52, cy - s * 0.66, s * 0.13, SOFT_BROWN, outline=None)
    _circle(draw, cx + s * 0.52, cy - s * 0.66, s * 0.13, SOFT_BROWN, outline=None)
    _circle(draw, cx, cy - s * 0.22, s * 0.64, BROWN, outline=NAVY, width=5)
    _circle(draw, cx, cy - s * 0.08, s * 0.26, SOFT_BROWN, outline=None)
    if sleeping:
        draw.arc([cx - s * 0.34, cy - s * 0.34, cx - s * 0.10, cy - s * 0.18], 15, 165, fill=NAVY, width=5)
        draw.arc([cx + s * 0.10, cy - s * 0.34, cx + s * 0.34, cy - s * 0.18], 15, 165, fill=NAVY, width=5)
        _draw_sleep_bubbles(draw, cx + s * 0.35, cy - s * 0.45)
    else:
        _circle(draw, cx - s * 0.22, cy - s * 0.28, s * 0.08, NAVY, outline=None)
        _circle(draw, cx + s * 0.22, cy - s * 0.28, s * 0.08, NAVY, outline=None)
    _circle(draw, cx, cy - s * 0.14, s * 0.08, DARK, outline=None)
    draw.arc([cx - s * 0.18, cy - s * 0.1, cx + s * 0.18, cy + s * 0.1], 20, 160, fill=NAVY, width=4)


def draw_bunny(draw, cx, cy, s, *, clapping: bool = False, sleeping: bool = False):
    _soft_shadow(draw, cx, cy + s * 0.98, s * 0.72)
    # Ears
    for side in (-1, 1):
        ex = cx + side * s * 0.28
        _ellipse(draw, [ex - s * 0.16, cy - s * 1.32, ex + s * 0.16, cy - s * 0.32], WHITE, outline=NAVY, width=5)
        _ellipse(draw, [ex - s * 0.08, cy - s * 1.16, ex + s * 0.08, cy - s * 0.44], PINK, outline=None)
    # Body
    _ellipse(draw, [cx - s * 0.56, cy + s * 0.12, cx + s * 0.56, cy + s * 0.95], WHITE, outline=NAVY, width=5)
    if clapping:
        _ellipse(draw, [cx - s * 0.38, cy + s * 0.22, cx - s * 0.03, cy + s * 0.54], WHITE, outline=NAVY, width=4)
        _ellipse(draw, [cx + s * 0.03, cy + s * 0.22, cx + s * 0.38, cy + s * 0.54], WHITE, outline=NAVY, width=4)
        _draw_motion_arcs(draw, cx, cy + s * 0.38, s * 0.54)
        draw_star(draw, cx, cy + s * 0.02, s * 0.16, GOLD)
    # Head
    _circle(draw, cx, cy - s * 0.18, s * 0.54, WHITE, outline=NAVY, width=5)
    if sleeping:
        draw.arc([cx - s * 0.30, cy - s * 0.26, cx - s * 0.08, cy - s * 0.12], 15, 165, fill=NAVY, width=5)
        draw.arc([cx + s * 0.08, cy - s * 0.26, cx + s * 0.30, cy - s * 0.12], 15, 165, fill=NAVY, width=5)
        _draw_sleep_bubbles(draw, cx + s * 0.28, cy - s * 0.45)
    else:
        _circle(draw, cx - s * 0.19, cy - s * 0.22, s * 0.075, NAVY, outline=None)
        _circle(draw, cx + s * 0.19, cy - s * 0.22, s * 0.075, NAVY, outline=None)
    _circle(draw, cx, cy - s * 0.08, s * 0.06, PINK, outline=None)


def draw_puppy(draw, cx, cy, s, *, sleeping: bool = False):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.85)
    coat = (242, 184, 92, 255)
    ear_col = (186, 120, 52, 255)
    # Cushion bed when sleeping
    if sleeping:
        _ellipse(draw, [cx - s * 1.05, cy + s * 0.35, cx + s * 1.05, cy + s * 1.02], LAVENDER, outline=NAVY, width=5)
    # Body & wagging tail
    draw.arc([cx + s * 0.35, cy - s * 0.05, cx + s * 0.95, cy + s * 0.65], -80, 60, fill=ear_col, width=14)
    _ellipse(draw, [cx - s * 0.62, cy + s * 0.14, cx + s * 0.62, cy + s * 0.88], coat, outline=NAVY, width=5)
    # Floppy ears & head
    _ellipse(draw, [cx - s * 0.76, cy - s * 0.46, cx - s * 0.34, cy + s * 0.14], ear_col, outline=NAVY, width=5)
    _ellipse(draw, [cx + s * 0.34, cy - s * 0.46, cx + s * 0.76, cy + s * 0.14], ear_col, outline=NAVY, width=5)
    _circle(draw, cx, cy - s * 0.18, s * 0.56, coat, outline=NAVY, width=5)
    _ellipse(draw, [cx - s * 0.25, cy - s * 0.08, cx + s * 0.25, cy + s * 0.20], WARM_CREAM, outline=None)
    if sleeping:
        draw.arc([cx - s * 0.32, cy - s * 0.30, cx - s * 0.08, cy - s * 0.14], 15, 165, fill=NAVY, width=5)
        draw.arc([cx + s * 0.08, cy - s * 0.30, cx + s * 0.32, cy - s * 0.14], 15, 165, fill=NAVY, width=5)
        _draw_sleep_bubbles(draw, cx + s * 0.34, cy - s * 0.45)
    else:
        _circle(draw, cx - s * 0.20, cy - s * 0.24, s * 0.08, NAVY, outline=None)
        _circle(draw, cx + s * 0.20, cy - s * 0.24, s * 0.08, NAVY, outline=None)
        _circle(draw, cx - s * 0.17, cy - s * 0.27, s * 0.03, WHITE, outline=None)
        _circle(draw, cx + s * 0.23, cy - s * 0.27, s * 0.03, WHITE, outline=None)
    _circle(draw, cx, cy - s * 0.05, s * 0.085, DARK, outline=None)
    draw.arc([cx - s * 0.18, cy - s * 0.02, cx + s * 0.18, cy + s * 0.16], 20, 160, fill=NAVY, width=4)


def draw_cat(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.78)
    fur = (244, 162, 97, 255)
    draw.arc([cx + s * 0.32, cy + s * 0.05, cx + s * 0.98, cy + s * 0.78], -70, 95, fill=fur, width=14)
    _ellipse(draw, [cx - s * 0.56, cy + s * 0.16, cx + s * 0.56, cy + s * 0.90], fur, outline=NAVY, width=5)
    for side in (-1, 1):
        draw.polygon(
            [
                (cx + side * s * 0.48, cy - s * 0.32),
                (cx + side * s * 0.44, cy - s * 0.86),
                (cx + side * s * 0.10, cy - s * 0.58),
            ],
            fill=fur,
            outline=NAVY,
            width=5,
        )
    _circle(draw, cx, cy - s * 0.16, s * 0.54, fur, outline=NAVY, width=5)
    _circle(draw, cx - s * 0.20, cy - s * 0.22, s * 0.075, NAVY, outline=None)
    _circle(draw, cx + s * 0.20, cy - s * 0.22, s * 0.075, NAVY, outline=None)
    _circle(draw, cx, cy - s * 0.08, s * 0.06, CORAL, outline=None)
    for side in (-1, 1):
        for dy in (-0.08, -0.01):
            draw.line(
                [(cx + side * s * 0.18, cy + s * dy), (cx + side * s * 0.52, cy + s * (dy - 0.03))],
                fill=NAVY,
                width=3,
            )


def draw_cow(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.86)
    _ellipse(draw, [cx - s * 0.75, cy + s * 0.08, cx + s * 0.75, cy + s * 0.92], WHITE, outline=NAVY, width=5)
    _circle(draw, cx - s * 0.25, cy + s * 0.42, s * 0.20, DARK, outline=None)
    _circle(draw, cx + s * 0.28, cy + s * 0.52, s * 0.16, DARK, outline=None)
    # Ears & horns
    for side in (-1, 1):
        _ellipse(
            draw,
            [cx + side * s * 0.58 - s * 0.18, cy - s * 0.46, cx + side * s * 0.58 + s * 0.18, cy - s * 0.22],
            DARK,
            outline=NAVY,
            width=4,
        )
        draw.polygon(
            [
                (cx + side * s * 0.30, cy - s * 0.62),
                (cx + side * s * 0.42, cy - s * 0.88),
                (cx + side * s * 0.16, cy - s * 0.68),
            ],
            fill=GOLD,
            outline=NAVY,
            width=4,
        )
    _circle(draw, cx, cy - s * 0.22, s * 0.52, WHITE, outline=NAVY, width=5)
    draw.rounded_rectangle(
        [cx - s * 0.38, cy - s * 0.10, cx + s * 0.38, cy + s * 0.22],
        radius=int(s * 0.16),
        fill=PINK,
        outline=NAVY,
        width=4,
    )
    _circle(draw, cx - s * 0.14, cy + s * 0.05, s * 0.045, NAVY, outline=None)
    _circle(draw, cx + s * 0.14, cy + s * 0.05, s * 0.045, NAVY, outline=None)
    _circle(draw, cx - s * 0.18, cy - s * 0.32, s * 0.075, NAVY, outline=None)
    _circle(draw, cx + s * 0.18, cy - s * 0.32, s * 0.075, NAVY, outline=None)


def draw_sheep(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.82)
    for dx, dy, r in [(-0.45, 0.28, 0.36), (0.45, 0.28, 0.36), (0.0, 0.12, 0.46), (0.0, 0.48, 0.42)]:
        _circle(draw, cx + s * dx, cy + s * dy, s * r, WHITE, outline=NAVY, width=5)
    _circle(draw, cx, cy + s * 0.28, s * 0.38, WHITE, outline=None)
    _circle(draw, cx, cy - s * 0.20, s * 0.42, DARK, outline=NAVY, width=5)
    for dx in (-0.20, 0.0, 0.20):
        _circle(draw, cx + s * dx, cy - s * 0.56, s * 0.18, WHITE, outline=NAVY, width=4)
    _circle(draw, cx - s * 0.14, cy - s * 0.22, s * 0.06, WHITE, outline=None)
    _circle(draw, cx + s * 0.14, cy - s * 0.22, s * 0.06, WHITE, outline=None)


def draw_elephant(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.95, s * 0.90)
    gray = (164, 182, 198, 255)
    ear = (138, 158, 178, 255)
    _ellipse(draw, [cx - s * 0.82, cy + s * 0.05, cx + s * 0.82, cy + s * 0.92], gray, outline=NAVY, width=5)
    for side in (-1, 1):
        _ellipse(
            draw,
            [cx + side * s * 0.58 - s * 0.30, cy - s * 0.58, cx + side * s * 0.58 + s * 0.30, cy + s * 0.12],
            ear,
            outline=NAVY,
            width=5,
        )
    _circle(draw, cx, cy - s * 0.22, s * 0.52, gray, outline=NAVY, width=5)
    draw.rounded_rectangle(
        [cx - s * 0.14, cy - s * 0.12, cx + s * 0.14, cy + s * 0.48],
        radius=int(s * 0.14),
        fill=gray,
        outline=NAVY,
        width=5,
    )
    _circle(draw, cx - s * 0.18, cy - s * 0.30, s * 0.075, NAVY, outline=None)
    _circle(draw, cx + s * 0.18, cy - s * 0.30, s * 0.075, NAVY, outline=None)


def draw_lion(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.95, s * 0.82)
    _ellipse(draw, [cx - s * 0.62, cy + s * 0.18, cx + s * 0.62, cy + s * 0.92], GOLD, outline=NAVY, width=5)
    for a in range(0, 360, 36):
        rad = math.radians(a)
        _circle(
            draw,
            cx + math.cos(rad) * s * 0.50,
            cy - s * 0.20 + math.sin(rad) * s * 0.50,
            s * 0.24,
            MANGO,
            outline=NAVY,
            width=4,
        )
    _circle(draw, cx, cy - s * 0.20, s * 0.48, GOLD, outline=NAVY, width=5)
    _circle(draw, cx - s * 0.17, cy - s * 0.26, s * 0.075, NAVY, outline=None)
    _circle(draw, cx + s * 0.17, cy - s * 0.26, s * 0.075, NAVY, outline=None)
    _circle(draw, cx, cy - s * 0.10, s * 0.075, DARK_BROWN, outline=None)
    draw.arc([cx - s * 0.18, cy - s * 0.06, cx + s * 0.18, cy + s * 0.12], 20, 160, fill=NAVY, width=4)


def draw_snake(draw, cx, cy, length_w: float, color=GREEN):
    _soft_shadow(draw, cx, cy + 44, length_w * 0.52, 16)
    segs = max(3, int(length_w // 38))
    x0 = cx - length_w / 2
    step = length_w / max(1, segs - 1)
    for i in range(segs):
        sx = x0 + i * step
        sy = cy + math.sin(i * 1.2) * 18
        _circle(draw, sx, sy, 26, color, outline=NAVY, width=4)
    hx = x0 + length_w
    _circle(draw, hx, cy - 6, 32, color, outline=NAVY, width=5)
    _circle(draw, hx + 10, cy - 14, 6, NAVY, outline=None)
    draw.line([(hx + 30, cy - 4), (hx + 48, cy - 4)], fill=CORAL, width=4)


def draw_tree(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.92, s * 0.65)
    draw.rounded_rectangle(
        [cx - s * 0.16, cy - s * 0.05, cx + s * 0.16, cy + s * 0.9],
        radius=10,
        fill=BROWN,
        outline=NAVY,
        width=5,
    )
    _circle(draw, cx - s * 0.36, cy + s * 0.02, s * 0.38, GREEN, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.36, cy + s * 0.02, s * 0.38, GREEN, outline=NAVY, width=5)
    _circle(draw, cx, cy - s * 0.22, s * 0.54, LEAF, outline=NAVY, width=5)


def draw_bush(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.45, s * 0.85, s * 0.18)
    _circle(draw, cx - s * 0.46, cy + s * 0.06, s * 0.38, GREEN, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.46, cy + s * 0.06, s * 0.38, GREEN, outline=NAVY, width=5)
    _circle(draw, cx, cy - s * 0.10, s * 0.48, LEAF, outline=NAVY, width=5)


def draw_flower(draw, cx, cy, s, petal=PINK, stem: bool = True):
    if stem:
        draw.line([(cx, cy + s * 0.2), (cx, cy + s * 1.15)], fill=GREEN, width=10)
        _ellipse(draw, [cx + 4, cy + s * 0.58, cx + s * 0.54, cy + s * 0.86], LEAF, outline=NAVY, width=4)
    for a in range(0, 360, 60):
        rad = math.radians(a)
        _circle(
            draw,
            cx + math.cos(rad) * s * 0.45,
            cy + math.sin(rad) * s * 0.45,
            s * 0.30,
            petal,
            outline=NAVY,
            width=4,
        )
    _circle(draw, cx, cy, s * 0.26, GOLD, outline=NAVY, width=4)


def draw_house(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 1.04, s * 1.05)
    draw.rectangle([cx - s, cy - s * 0.2, cx + s, cy + s], fill=PEACH, outline=NAVY, width=6)
    draw.polygon(
        [(cx - s * 1.18, cy - s * 0.15), (cx, cy - s * 1.08), (cx + s * 1.18, cy - s * 0.15)],
        fill=CORAL,
        outline=NAVY,
        width=6,
    )
    draw.rounded_rectangle(
        [cx - s * 0.24, cy + s * 0.22, cx + s * 0.24, cy + s],
        radius=10,
        fill=BROWN,
        outline=NAVY,
        width=5,
    )
    _circle(draw, cx + s * 0.52, cy + s * 0.18, s * 0.20, SKY, outline=NAVY, width=4)


def draw_castle(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 1.06, s * 1.18)
    stone = (196, 204, 214, 255)
    tower = (174, 184, 198, 255)
    # Main wall
    draw.rectangle([cx - s * 0.85, cy - s * 0.22, cx + s * 0.85, cy + s], fill=stone, outline=NAVY, width=6)
    # Left & right towers
    for side in (-1, 1):
        tx = cx + side * s * 0.85
        draw.rectangle([tx - s * 0.28, cy - s * 0.72, tx + s * 0.28, cy + s], fill=tower, outline=NAVY, width=6)
        draw.polygon(
            [(tx - s * 0.34, cy - s * 0.72), (tx, cy - s * 1.16), (tx + s * 0.34, cy - s * 0.72)],
            fill=CORAL,
            outline=NAVY,
            width=5,
        )
    # Battlements
    for i in range(4):
        bx = cx - s * 0.50 + i * s * 0.28
        draw.rectangle([bx, cy - s * 0.40, bx + s * 0.18, cy - s * 0.22], fill=stone, outline=NAVY, width=4)
    # Arched wooden gate
    draw.rounded_rectangle(
        [cx - s * 0.28, cy + s * 0.22, cx + s * 0.28, cy + s],
        radius=int(s * 0.26),
        fill=BROWN,
        outline=NAVY,
        width=5,
    )


def draw_car(draw, cx, cy, s, color=CORAL):
    _soft_shadow(draw, cx, cy + s * 0.68, s * 1.05)
    draw.rounded_rectangle(
        [cx - s * 0.56, cy - s * 0.68, cx + s * 0.40, cy - s * 0.12],
        radius=18,
        fill=SOFT_SKY,
        outline=NAVY,
        width=5,
    )
    draw.rounded_rectangle(
        [cx - s, cy - s * 0.24, cx + s, cy + s * 0.36],
        radius=22,
        fill=color,
        outline=NAVY,
        width=6,
    )
    for wx in (-0.56, 0.56):
        _circle(draw, cx + s * wx, cy + s * 0.40, s * 0.28, NAVY, outline=NAVY, width=4)
        _circle(draw, cx + s * wx, cy + s * 0.40, s * 0.12, SOFT_GRAY, outline=None)


def draw_train(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.75, s * 1.25)
    # Tracks
    draw.line([(cx - 190, cy + s * 0.68), (cx + 190, cy + s * 0.68)], fill=DARK_BROWN, width=8)
    # Cab & boiler
    draw.rounded_rectangle([cx - s * 1.05, cy - s * 0.65, cx - s * 0.18, cy + s * 0.38], radius=14, fill=TEAL, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - s * 0.85, cy - s * 0.45, cx - s * 0.38, cy - s * 0.05], radius=10, fill=SOFT_SKY, outline=NAVY, width=4)
    draw.rounded_rectangle([cx - s * 0.22, cy - s * 0.28, cx + s * 0.95, cy + s * 0.38], radius=18, fill=CORAL, outline=NAVY, width=6)
    # Smokestack & steam puffs
    draw.rectangle([cx + s * 0.48, cy - s * 0.72, cx + s * 0.74, cy - s * 0.26], fill=GOLD, outline=NAVY, width=5)
    for dx, dy, r in [(0.55, -0.96, 18), (0.30, -1.14, 24), (0.02, -1.26, 20)]:
        _circle(draw, cx + s * dx, cy + s * dy, r, WHITE, outline=NAVY, width=3)
    for wx in (-0.65, 0.05, 0.62):
        _circle(draw, cx + s * wx, cy + s * 0.44, s * 0.24, NAVY, outline=NAVY, width=4)
        _circle(draw, cx + s * wx, cy + s * 0.44, s * 0.10, GOLD, outline=None)


def draw_fish(draw, cx, cy, s, color=TEAL):
    _soft_shadow(draw, cx, cy + s * 0.75, s * 0.85)
    draw.polygon(
        [(cx - s * 0.78, cy), (cx - s * 1.38, cy - s * 0.46), (cx - s * 1.38, cy + s * 0.46)],
        fill=MANGO,
        outline=NAVY,
        width=5,
    )
    _ellipse(draw, [cx - s * 0.92, cy - s * 0.50, cx + s * 0.76, cy + s * 0.50], color, outline=NAVY, width=5)
    _circle(draw, cx + s * 0.36, cy - s * 0.10, s * 0.10, NAVY, outline=None)
    _circle(draw, cx + s * 0.39, cy - s * 0.13, s * 0.035, WHITE, outline=None)
    draw.arc([cx + s * 0.26, cy + s * 0.02, cx + s * 0.54, cy + s * 0.24], 20, 150, fill=NAVY, width=4)


def draw_book(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.86, s * 1.15)
    # Cover
    draw.rounded_rectangle(
        [cx - s * 1.12, cy - s * 0.68, cx + s * 1.12, cy + s * 0.72],
        radius=16,
        fill=CORAL,
        outline=NAVY,
        width=6,
    )
    # Left & right open pages
    draw.rounded_rectangle([cx - s * 1.0, cy - s * 0.58, cx - 3, cy + s * 0.60], radius=10, fill=WHITE, outline=NAVY, width=4)
    draw.rounded_rectangle([cx + 3, cy - s * 0.58, cx + s * 1.0, cy + s * 0.60], radius=10, fill=WHITE, outline=NAVY, width=4)
    # Bookmark ribbon
    draw.polygon([(cx - 10, cy + s * 0.55), (cx + 10, cy + s * 0.55), (cx + 10, cy + s * 0.92), (cx, cy + s * 0.80), (cx - 10, cy + s * 0.92)], fill=GOLD, outline=NAVY, width=3)
    # Picture & lines on pages
    _circle(draw, cx - s * 0.50, cy - s * 0.12, s * 0.22, SKY, outline=NAVY, width=3)
    draw_star(draw, cx - s * 0.50, cy - s * 0.12, s * 0.14, GOLD)
    for y in (-0.28, -0.02, 0.24):
        draw.line([(cx + s * 0.22, cy + s * y), (cx + s * 0.80, cy + s * y)], fill=TEAL, width=6)


def draw_apple(draw, cx, cy, s):
    _soft_shadow(draw, cx, cy + s * 0.96, s * 0.72)
    draw.ellipse([cx - s, cy - s * 0.92, cx + s, cy + s * 0.95], fill=CORAL, outline=NAVY, width=6)
    draw.ellipse([cx - s * 0.58, cy - s * 0.55, cx - s * 0.18, cy - s * 0.15], fill=(255, 224, 214, 190))
    draw.rounded_rectangle([cx - 7, cy - s - 22, cx + 7, cy - s + 10], radius=4, fill=BROWN, outline=NAVY, width=4)
    draw.ellipse([cx + 4, cy - s - 16, cx + s * 0.58, cy - s * 0.52], fill=LEAF, outline=NAVY, width=4)


def draw_cup(draw, cx, cy, s, *, fill_level: float = 0.72, color=TEAL, upside_down: bool = False):
    _soft_shadow(draw, cx, cy + s * 0.95, s * 0.68)
    if upside_down:
        pts = [
            (cx - s * 0.48, cy - s * 0.72),
            (cx + s * 0.48, cy - s * 0.72),
            (cx + s * 0.68, cy + s * 0.78),
            (cx - s * 0.68, cy + s * 0.78),
        ]
        draw.polygon(pts, fill=color, outline=NAVY, width=6)
        draw.rounded_rectangle([cx - s * 0.76, cy + s * 0.68, cx + s * 0.76, cy + s * 0.88], radius=8, fill=GOLD, outline=NAVY, width=5)
        return

    # Handle
    draw.arc([cx + s * 0.36, cy - s * 0.35, cx + s * 0.96, cy + s * 0.45], -80, 80, fill=NAVY, width=10)
    # Cup body
    draw.rounded_rectangle(
        [cx - s * 0.62, cy - s * 0.62, cx + s * 0.62, cy + s * 0.82],
        radius=18,
        fill=WHITE if fill_level < 0.2 else SOFT_SKY,
        outline=NAVY,
        width=6,
    )
    if fill_level > 0.05:
        top_y = cy + s * 0.74 - (s * 1.26) * min(fill_level, 0.95)
        draw.rounded_rectangle(
            [cx - s * 0.52, top_y, cx + s * 0.52, cy + s * 0.72],
            radius=12,
            fill=color,
            outline=NAVY,
            width=4,
        )


def draw_cookie(draw, cx, cy, r):
    _circle(draw, cx, cy, r, (214, 158, 96, 255), outline=NAVY, width=4)
    for dx, dy in [(-0.35, -0.25), (0.28, -0.22), (-0.12, 0.30), (0.32, 0.25), (0.0, 0.0)]:
        _circle(draw, cx + r * dx, cy + r * dy, max(4, r * 0.14), DARK_BROWN, outline=None)


def draw_number_badge(draw, cx, cy, n: str, color=TEAL):
    _soft_shadow(draw, cx, cy + 106, 82)
    _circle(draw, cx, cy, 98, color, outline=NAVY, width=6)
    _circle(draw, cx, cy, 76, WHITE, outline=NAVY, width=4)
    try:
        val = int(n)
    except ValueError:
        val = 3
    val = max(0, min(val, 9))
    positions = {
        0: [],
        1: [(0, 0)],
        2: [(-0.35, -0.35), (0.35, 0.35)],
        3: [(-0.38, -0.38), (0, 0), (0.38, 0.38)],
        4: [(-0.35, -0.35), (0.35, -0.35), (-0.35, 0.35), (0.35, 0.35)],
        5: [(-0.35, -0.35), (0.35, -0.35), (0, 0), (-0.35, 0.35), (0.35, 0.35)],
        6: [(-0.35, -0.38), (0.35, -0.38), (-0.35, 0), (0.35, 0), (-0.35, 0.38), (0.35, 0.38)],
        7: [(-0.35, -0.38), (0.35, -0.38), (-0.35, 0), (0.35, 0), (-0.35, 0.38), (0.35, 0.38), (0, -0.38)],
        8: [(-0.35, -0.38), (0.35, -0.38), (-0.35, 0), (0.35, 0), (-0.35, 0.38), (0.35, 0.38), (0, -0.38), (0, 0.38)],
        9: [(-0.35, -0.38), (0.35, -0.38), (-0.35, 0), (0.35, 0), (-0.35, 0.38), (0.35, 0.38), (0, -0.38), (0, 0), (0, 0.38)],
    }
    for dx, dy in positions.get(val, [(0, 0)]):
        _circle(draw, cx + dx * 52, cy + dy * 52, 13, color, outline=NAVY, width=3)


# ------------------------------------------- exact semantic scene composition

def paint_semantic_scene(
    draw,
    image_ref: str,
    stage: int,
    seed: str,
    brief: str,
    part_text: str,
    options_text: str,
) -> str | None:
    """High-precision scene composer for questions, steps, and story pages that
    require spatial contrast, state contrast, exact quantities, or specific
    named subjects. Returns a label if drawn, else None to fall through.
    """
    stem = Path(image_ref).stem.lower()
    is_slot_auto = stem.startswith("step_") or stem.startswith("q_")
    stem_words = "" if is_slot_auto else stem.replace("_", " ")
    scene_txt = strip_prompt_boilerplate(brief)
    blob = f" {stem_words} {scene_txt} {part_text} {options_text} ".lower()
    cx, cy = SIZE // 2, SIZE // 2 + 8

    # 1. Condensation pan ("lid on a pan of hot water and watch where the drops form")
    if "condensation" in blob or ("pan" in blob and "lid" in blob and "drop" in blob):
        _paint_backdrop(draw, stage, seed)
        _soft_shadow(draw, cx, cy + 120, 145)
        # Pan body + hot water
        draw.rounded_rectangle([cx - 125, cy - 10, cx + 125, cy + 115], radius=18, fill=SLATE, outline=NAVY, width=6)
        draw.rectangle([cx + 122, cy + 8, cx + 195, cy + 28], fill=DARK_BROWN, outline=NAVY, width=5)
        draw.rounded_rectangle([cx - 112, cy + 35, cx + 112, cy + 102], radius=12, fill=SKY, outline=NAVY, width=4)
        # Steam wisps rising
        for sx in (-65, 0, 65):
            draw.arc([cx + sx - 18, cy - 35, cx + sx + 18, cy + 25], 80, 260, fill=WHITE, width=6)
        # Lid with droplets clinging underneath
        draw.rounded_rectangle([cx - 135, cy - 52, cx + 135, cy - 28], radius=10, fill=SOFT_GRAY, outline=NAVY, width=6)
        _circle(draw, cx, cy - 64, 16, CORAL, outline=NAVY, width=4)
        for dx in (-80, -40, 0, 42, 82):
            _circle(draw, cx + dx, cy - 18, 9, DEEP_SKY, outline=NAVY, width=3)
        return "semantic:condensation"

    # 2. Left vs Right hiding (Teddy behind cup, duck behind bush, kitten under blanket)
    if ("left cup" in blob or "right cup" in blob) and ("teddy" in blob or "hid" in blob):
        _paint_backdrop(draw, stage, seed)
        on_right = "other cup" in part_text.lower()
        peek_x = cx + 105 if on_right else cx - 105
        # Teddy ears & eyes peeking behind target cup
        _circle(draw, peek_x - 32, cy - 72, 20, BROWN, outline=NAVY, width=4)
        _circle(draw, peek_x + 32, cy - 72, 20, BROWN, outline=NAVY, width=4)
        _circle(draw, peek_x, cy - 48, 42, BROWN, outline=NAVY, width=5)
        _circle(draw, peek_x - 14, cy - 58, 6, NAVY, outline=None)
        _circle(draw, peek_x + 14, cy - 58, 6, NAVY, outline=None)
        draw_cup(draw, cx - 105, cy + 20, 74, color=CORAL, upside_down=True)
        draw_cup(draw, cx + 105, cy + 20, 74, color=TEAL, upside_down=True)
        return "semantic:hiding_cups"

    if ("left bush" in blob or "right bush" in blob) and "duck" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        on_right = "other bush" in part_text.lower()
        peek_x = cx + 110 if on_right else cx - 110
        draw_bird(draw, peek_x + (25 if on_right else -25), cy - 38, 48, duck=True)
        draw_bush(draw, cx - 110, cy + 28, 78)
        draw_bush(draw, cx + 110, cy + 28, 78)
        return "semantic:hiding_bushes"

    if ("left blanket" in blob or "right blanket" in blob) and "kitten" in blob:
        _paint_backdrop(draw, stage, seed)
        on_right = "on the right" in part_text.lower()
        peek_x = cx + 108 if on_right else cx - 108
        draw_cat(draw, peek_x, cy - 32, 54)
        for bx, col in [(cx - 108, LAVENDER), (cx + 108, PEACH)]:
            _soft_shadow(draw, bx, cy + 84, 82)
            draw.rounded_rectangle([bx - 82, cy - 12, bx + 82, cy + 82], radius=24, fill=col, outline=NAVY, width=5)
        return "semantic:hiding_blankets"

    # 3. Open door vs Shut/Closed door
    if "door that is open" in blob or "door that is shut" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        is_open = "door that is open" in blob
        _soft_shadow(draw, cx, cy + 142, 110)
        # Door frame
        draw.rounded_rectangle([cx - 96, cy - 142, cx + 96, cy + 138], radius=12, fill=SOFT_SKY if is_open else DARK_BROWN, outline=NAVY, width=6)
        if is_open:
            draw_sun(draw, cx + 18, cy - 72, 32, GOLD)
            draw.rectangle([cx - 90, cy + 68, cx + 90, cy + 132], fill=GRASS_GROUND)
            # Swung-open door leaf on left
            draw.polygon(
                [(cx - 94, cy - 138), (cx - 24, cy - 116), (cx - 24, cy + 116), (cx - 94, cy + 136)],
                fill=BROWN,
                outline=NAVY,
                width=6,
            )
            _circle(draw, cx - 36, cy + 4, 9, GOLD, outline=NAVY, width=3)
        else:
            draw.rounded_rectangle([cx - 84, cy - 130, cx + 84, cy + 130], radius=8, fill=BROWN, outline=NAVY, width=5)
            draw.rectangle([cx - 56, cy - 98, cx + 56, cy - 16], fill=SOFT_BROWN, outline=NAVY, width=4)
            draw.rectangle([cx - 56, cy + 14, cx + 56, cy + 98], fill=SOFT_BROWN, outline=NAVY, width=4)
            _circle(draw, cx + 56, cy + 6, 12, GOLD, outline=NAVY, width=4)
        return "semantic:door_state"

    # 4. Two plates / two groups quantity comparison (cookies, apples, flowers, stars)
    if ("plate with 3" in blob and "plate with 1" in blob) or ("more cookies" in blob or "fewer cookies" in blob):
        _paint_backdrop(draw, stage, seed)
        for px, cnt in [(cx - 112, 3), (cx + 112, 1)]:
            _soft_shadow(draw, px, cy + 52, 86, 22)
            _ellipse(draw, [px - 88, cy - 18, px + 88, cy + 56], WHITE, outline=NAVY, width=5)
            _ellipse(draw, [px - 66, cy - 6, px + 66, cy + 42], SOFT_SKY, outline=TEAL, width=3)
            offsets = [(-28, 10), (26, 12), (0, -6)] if cnt == 3 else [(0, 8)]
            for ox, oy in offsets:
                draw_cookie(draw, px + ox, cy + oy, 22)
        return "semantic:cookie_plates"

    if ("four apples" in blob and "two apples" in blob) or ("plate has more apples" in blob):
        _paint_backdrop(draw, stage, seed)
        for px, cnt in [(cx - 114, 4), (cx + 114, 2)]:
            _soft_shadow(draw, px, cy + 62, 88, 22)
            _ellipse(draw, [px - 90, cy - 14, px + 90, cy + 62], WHITE, outline=NAVY, width=5)
            offsets = [(-36, 16), (0, 22), (36, 16), (0, -12)] if cnt == 4 else [(-24, 12), (24, 12)]
            for ox, oy in offsets:
                draw_apple(draw, px + ox, cy + oy, 22)
        return "semantic:apple_plates"

    if "one flower" in blob and "many flowers" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw.line([(cx, cy - 110), (cx, cy + 125)], fill=(2, 48, 71, 60), width=4)
        draw_flower(draw, cx - 118, cy - 10, 46, PINK)
        for fx, fy, col in [
            (cx + 68, cy - 42, CORAL),
            (cx + 148, cy - 36, GOLD),
            (cx + 108, cy + 12, LAVENDER),
            (cx + 64, cy + 46, PINK),
            (cx + 154, cy + 44, TEAL),
        ]:
            draw_flower(draw, fx, fy, 30, col, stem=False)
        return "semantic:one_vs_many_flowers"

    if "group of 4" in blob and "group of 2" in blob and "star" in blob:
        _paint_backdrop(draw, stage, seed, night=True)
        draw.line([(cx, cy - 110), (cx, cy + 110)], fill=(255, 255, 255, 70), width=4)
        for ox, oy in [(-150, -38), (-78, -38), (-150, 38), (-78, 38)]:
            draw_star(draw, cx + ox, cy + oy, 30, GOLD)
        for ox, oy in [(84, 0), (156, 0)]:
            draw_star(draw, cx + ox, cy + oy, 30, GOLD)
        return "semantic:star_groups"

    # 5. Full cup vs Empty cup
    if "full cup" in blob and "empty cup" in blob:
        _paint_backdrop(draw, stage, seed)
        draw_cup(draw, cx - 105, cy + 10, 82, fill_level=0.86, color=DEEP_SKY)
        draw_cup(draw, cx + 105, cy + 10, 82, fill_level=0.0, color=WHITE)
        return "semantic:full_empty_cups"

    # 6. Size & length comparisons (long/short snake, big/small bear, big/small elephant & mouse, tall tree/short bush)
    if ("long snake" in blob and "short snake" in blob) or stem == "snake_short" or "snake is longer" in blob or "snake that is shorter" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_snake(draw, cx, cy - 58, 290, GREEN)
        draw_snake(draw, cx - 35, cy + 68, 115, MINT)
        return "semantic:long_short_snakes"

    if "big bear" in blob and "small bear" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_bear(draw, cx - 82, cy - 10, 108)
        draw_bear(draw, cx + 118, cy + 42, 56)
        return "semantic:big_small_bears"

    if "elephant" in blob and "mouse" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_elephant(draw, cx - 64, cy - 8, 115)
        # Cute little mouse on right
        mx, my = cx + 132, cy + 72
        _soft_shadow(draw, mx, my + 26, 32)
        _ellipse(draw, [mx - 28, my - 16, mx + 24, my + 22], SLATE, outline=NAVY, width=4)
        _circle(draw, mx - 18, my - 20, 12, PINK, outline=NAVY, width=3)
        _circle(draw, mx + 14, my - 4, 4, NAVY, outline=None)
        return "semantic:elephant_and_mouse"

    # 7. Awake vs Sleeping & Clapping / Waving vs Still
    if "teddy is clapping" in blob and "bunny" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_bear(draw, cx - 98, cy + 6, 86, clapping=True)
        draw_bunny(draw, cx + 102, cy + 16, 82, clapping=True)
        return "semantic:teddy_and_bunny_clapping"

    if "bunny" in blob and ("clapping" in blob or "asleep" in blob or "sleeping" in blob):
        asleep = "asleep" in part_text.lower() or "is sleeping" in part_text.lower()
        _paint_backdrop(draw, stage, seed, night=asleep, grass=not asleep)
        draw_bunny(draw, cx, cy + 20, 112, clapping=not asleep, sleeping=asleep)
        return "semantic:bunny_state"

    if ("bear" in blob or "teddy" in blob) and ("waving" in blob or "holding still" in blob or "sitting still" in blob):
        is_waving = "waving" in part_text.lower()
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_bear(draw, cx, cy + 6, 112, waving=is_waving)
        return "semantic:bear_state"

    if ("puppy" in blob or "dog" in blob) and ("sleeping" in part_text.lower() or "awake" in part_text.lower()):
        asleep = "is sleeping" in part_text.lower()
        _paint_backdrop(draw, stage, seed, night=asleep, grass=not asleep)
        if not asleep:
            draw_sun(draw, cx + 135, cy - 135, 42, GOLD)
        draw_puppy(draw, cx, cy + 16, 112, sleeping=asleep)
        return "semantic:puppy_state"

    if "fall asleep" in blob or ("eyes are closing" in blob):
        _paint_backdrop(draw, stage, seed, night=True)
        draw_face(draw, cx - 25, cy + 25, 108, SOFT_BROWN, sleeping=True)
        _draw_sleep_bubbles(draw, cx + 55, cy - 35)
        return "semantic:fall_asleep"

    # 8. Bright / Glowing / Ringing / Loud vs Dim / Quiet / Dark / New Moon / Wiggly fish
    if "cannot see the lit moon" in blob or "new moon" in blob:
        _paint_backdrop(draw, stage, seed, night=True)
        _circle(draw, cx, cy - 10, 106, (18, 30, 56, 255), outline=(120, 155, 205, 255), width=5)
        return "semantic:new_moon"

    if "bright star" in blob and "dim star" in blob:
        is_dim = "dim" in part_text.lower() or "resting" in part_text.lower()
        _paint_backdrop(draw, stage, seed, night=True)
        draw_star(draw, cx, cy - 8, 108 if not is_dim else 82, GOLD, dim=is_dim)
        return "semantic:star_brightness"

    if ("light on" in blob and "light off" in blob) or "lamp that is glowing" in blob:
        is_off = "dark one" in part_text.lower()
        _paint_backdrop(draw, stage, seed, night=is_off)
        if not is_off:
            draw.ellipse([cx - 150, cy - 175, cx + 150, cy + 95], fill=(*GOLD[:3], 85))
        draw.polygon(
            [(cx - 65, cy - 110), (cx + 65, cy - 110), (cx + 105, cy + 10), (cx - 105, cy + 10)],
            fill=SLATE if is_off else GOLD,
            outline=NAVY,
            width=6,
        )
        draw.rectangle([cx - 14, cy + 10, cx + 14, cy + 112], fill=SOFT_GRAY, outline=NAVY, width=5)
        draw.rounded_rectangle([cx - 62, cy + 106, cx + 62, cy + 132], radius=12, fill=CORAL, outline=NAVY, width=5)
        return "semantic:lamp_state"

    if "ringing bell" in blob or "quiet bell" in blob:
        ringing = "rang" in part_text.lower() or "ringing" in part_text.lower()
        _paint_backdrop(draw, stage, seed)
        _soft_shadow(draw, cx, cy + 118, 86)
        col = GOLD if ringing else SOFT_GRAY
        draw.rounded_rectangle([cx - 18, cy - 122, cx + 18, cy - 72], radius=8, fill=BROWN, outline=NAVY, width=5)
        _ellipse(draw, [cx - 88, cy - 82, cx + 88, cy + 78], col, outline=NAVY, width=6)
        draw.rounded_rectangle([cx - 104, cy + 52, cx + 104, cy + 84], radius=12, fill=col, outline=NAVY, width=6)
        _circle(draw, cx, cy + 94, 20, CORAL if ringing else SLATE, outline=NAVY, width=5)
        if ringing:
            _draw_motion_arcs(draw, cx, cy - 10, 118)
            draw_star(draw, cx - 120, cy - 85, 20, GOLD)
            draw_star(draw, cx + 120, cy - 85, 20, GOLD)
        return "semantic:bell_state"

    if "music button" in blob and "quiet button" in blob:
        plays = "plays music" in part_text.lower()
        _paint_backdrop(draw, stage, seed)
        _soft_shadow(draw, cx, cy + 115, 110)
        _circle(draw, cx, cy, 112, CORAL if plays else SLATE, outline=NAVY, width=6)
        _circle(draw, cx, cy, 88, GOLD if plays else SOFT_GRAY, outline=NAVY, width=5)
        if plays:
            draw.polygon([(cx - 24, cy - 38), (cx - 24, cy + 38), (cx + 42, cy)], fill=NAVY)
            draw_star(draw, cx + 125, cy - 95, 24, GOLD)
            draw_star(draw, cx - 125, cy - 85, 20, TEAL)
        else:
            draw.rounded_rectangle([cx - 28, cy - 28, cx + 28, cy + 28], radius=8, fill=NAVY)
        return "semantic:music_button"

    if "wiggly fish" in blob and "still rock" in blob:
        is_rock = "stayed still" in part_text.lower()
        _paint_backdrop(draw, stage, seed)
        if is_rock:
            _soft_shadow(draw, cx, cy + 88, 118)
            draw.polygon(
                [(cx - 115, cy + 75), (cx - 82, cy - 38), (cx + 12, cy - 68), (cx + 98, cy - 22), (cx + 118, cy + 75)],
                fill=SLATE,
                outline=NAVY,
                width=6,
            )
        else:
            draw_fish(draw, cx, cy - 6, 108, TEAL)
            for wy in (78, 106):
                draw.line([(cx - 125, cy + wy), (cx + 125, cy + wy)], fill=DEEP_SKY, width=6)
        return "semantic:fish_vs_rock"

    if "drum" in blob and "feather" in blob:
        wants_feather = "soft, quiet" in part_text.lower()
        _paint_backdrop(draw, stage, seed)
        if wants_feather:
            _soft_shadow(draw, cx, cy + 105, 95)
            draw.polygon(
                [(cx - 95, cy + 75), (cx - 30, cy - 55), (cx + 95, cy - 95), (cx + 45, cy + 35)],
                fill=SOFT_SKY,
                outline=NAVY,
                width=5,
            )
            draw.line([(cx - 110, cy + 92), (cx + 88, cy - 88)], fill=NAVY, width=6)
        else:
            draw_drum_and_notes(draw, cx, cy, 150)
        return "semantic:drum_vs_feather"

    # 9. Specific animal species (cow + calf, sheep, duck, puppy, cat, lion, elephant)
    if "calf" in blob and ("mama" in blob or "cow" in blob):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_cow(draw, cx - 68, cy - 10, 102)
        draw_cow(draw, cx + 106, cy + 38, 58)
        return "semantic:cow_and_calf"

    if re.search(r"\b(cow|moo)\b", part_text.lower()) or stem.startswith("cow"):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_cow(draw, cx, cy + 4, 118)
        return "semantic:cow"

    if re.search(r"\b(sheep|lamb|baa)\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_sheep(draw, cx, cy + 4, 116)
        return "semantic:sheep"

    if re.search(r"\b(duck|duckling|quack)\b", part_text.lower()) or "duck" in stem_words:
        _paint_backdrop(draw, stage, seed)
        _ellipse(draw, [cx - 160, cy + 42, cx + 160, cy + 122], SKY, outline=NAVY, width=4)
        draw_bird(draw, cx, cy - 6, 98, duck=True)
        return "semantic:duck"

    if re.search(r"\b(puppy|dog|woof|bark)\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_puppy(draw, cx, cy + 10, 114)
        return "semantic:puppy"

    if re.search(r"\b(cat|kitten|meow)\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_cat(draw, cx, cy + 10, 114)
        return "semantic:cat"

    if re.search(r"\b(lion|roar)\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_lion(draw, cx, cy + 8, 116)
        return "semantic:lion"

    if re.search(r"\belephant\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_elephant(draw, cx, cy + 8, 116)
        return "semantic:elephant"

    # 10. Specific named filenames & concepts (train, fractions, variables, castle, story pages)
    if "train" in stem_words or re.search(r"\btrain\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_train(draw, cx, cy + 8, 118)
        return "semantic:train"

    if "fraction" in stem_words or re.search(r"\b(1/2|1/3|1/4|2/4|3/4|fractions?)\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed)
        # Two crisp fraction bars (1/2 and 3/4)
        for row_i, (parts, shaded, col) in enumerate([(2, 1, TEAL), (4, 3, MANGO)]):
            top = cy - 92 + row_i * 96
            pw = 300 / parts
            for p in range(parts):
                x0 = cx - 150 + p * pw
                draw.rectangle(
                    [x0, top, x0 + pw, top + 58],
                    fill=col if p < shaded else WHITE,
                    outline=NAVY,
                    width=5,
                )
        return "semantic:fractions"

    if "variable" in stem_words or re.search(r"\bvariables?\b", part_text.lower()):
        _paint_backdrop(draw, stage, seed)
        _paint_box(draw, cx, cy + 16, stage, seed)
        draw_star(draw, cx - 32, cy - 55, 28, GOLD)
        _circle(draw, cx + 36, cy - 48, 24, TEAL, outline=NAVY, width=4)
        return "semantic:variables"

    if "castle" in blob or "defend against attackers" in blob:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_castle(draw, cx, cy + 4, 118)
        return "semantic:castle"

    if "compass" in blob and "key" in blob and "map" in blob:
        _paint_backdrop(draw, stage, seed)
        # Unfolded map with compass rose + legend key box
        draw.rounded_rectangle([cx - 150, cy - 115, cx + 150, cy + 115], radius=16, fill=WARM_CREAM, outline=NAVY, width=6)
        _ellipse(draw, [cx - 120, cy - 75, cx + 15, cy + 65], LEAF, outline=NAVY, width=4)
        # Legend key card on right
        draw.rounded_rectangle([cx + 36, cy - 82, cx + 126, cy + 20], radius=10, fill=WHITE, outline=NAVY, width=4)
        for ky, kc in [(-56, GREEN), (-26, DEEP_SKY), (4, CORAL)]:
            _circle(draw, cx + 56, cy + ky, 7, kc, outline=NAVY, width=2)
            draw.line([(cx + 72, cy + ky), (cx + 112, cy + ky)], fill=NAVY, width=4)
        # Mini compass rose bottom right
        _circle(draw, cx + 82, cy + 68, 30, WHITE, outline=NAVY, width=4)
        draw.polygon([(cx + 82, cy + 42), (cx + 74, cy + 68), (cx + 90, cy + 68)], fill=CORAL, outline=NAVY, width=2)
        return "semantic:map_and_key"

    if "breakfast" in stem_words:
        _paint_backdrop(draw, stage, seed)
        _paint_health(draw, cx, cy, stage, seed)
        return "semantic:breakfast"

    if "morning sun" in stem_words or "sky sun" in stem_words or "sun warm" in stem_words:
        _paint_backdrop(draw, stage, seed, grass=True)
        draw_sun(draw, cx, cy - 22, 98, GOLD)
        return "semantic:morning_sun"

    if stem_words in ("clouds",):
        _paint_backdrop(draw, stage, seed)
        draw.rectangle([0, 0, SIZE, SIZE], fill=(186, 230, 252, 255))
        draw_cloud(draw, cx - 64, cy - 36, 78, WHITE)
        draw_cloud(draw, cx + 68, cy + 36, 86, WHITE)
        return "semantic:clouds"

    if stem_words == "moon":
        _paint_backdrop(draw, stage, seed, night=True)
        _paint_moon(draw, cx, cy - 10, stage, seed, night_bg=True)
        return "semantic:moon"

    if "seed flower" in stem_words:
        _paint_backdrop(draw, stage, seed, grass=True)
        _paint_plant(draw, cx, cy, stage, seed)
        return "semantic:seed_flower"

    if "apple red" in stem_words or "bear apples" in stem_words or "five apples" in stem_words:
        _paint_backdrop(draw, stage, seed, grass=True)
        if "bear" in stem_words:
            draw_bear(draw, cx, cy + 42, 92)
            for i in range(3):
                draw_apple(draw, cx, cy - 52 - i * 42, 22)
        elif "five" in stem_words:
            for i, (ax, ay) in enumerate([(-110, 25), (-55, -25), (0, 25), (55, -25), (110, 25)]):
                draw_apple(draw, cx + ax, cy + ay, 38)
        else:
            draw_apple(draw, cx, cy, 104)
        return "semantic:apples_story"

    if "grass green" in stem_words:
        _paint_backdrop(draw, stage, seed, grass=True)
        for gx in range(-140, 150, 28):
            draw.polygon([(cx + gx - 12, cy + 95), (cx + gx, cy - 35 - (abs(gx) % 30)), (cx + gx + 12, cy + 95)], fill=GREEN, outline=NAVY, width=4)
        draw_flower(draw, cx - 55, cy + 15, 34, GOLD, stem=False)
        draw_flower(draw, cx + 65, cy + 28, 30, PINK, stem=False)
        return "semantic:grass"

    if "ball box" in stem_words:
        _paint_backdrop(draw, stage, seed)
        _paint_box(draw, cx, cy + 28, stage, seed)
        draw_ball(draw, cx, cy - 42, 54, CORAL, GOLD)
        return "semantic:ball_box"

    if "cup shelf" in stem_words:
        _paint_backdrop(draw, stage, seed)
        draw.rounded_rectangle([cx - 155, cy + 62, cx + 155, cy + 84], radius=8, fill=BROWN, outline=NAVY, width=5)
        draw_cup(draw, cx, cy - 12, 72, fill_level=0.6, color=TEAL)
        return "semantic:cup_shelf"

    if "hug" in stem_words or "mama" in stem_words or "family wave" in stem_words:
        _paint_backdrop(draw, stage, seed)
        draw_face(draw, cx - 64, cy + 10, 74, SOFT_BROWN)
        draw_face(draw, cx + 64, cy + 26, 58, BROWN)
        _paint_heart(draw, cx, cy - 110, stage, seed, scale=0.42)
        return "semantic:family_warmth"

    return None


# ------------------------------------------------------------- motif painters

def _paint_body(draw, cx, cy, stage, seed):
    draw_body(draw, cx, cy - 8, 175)


def _paint_hands(draw, cx, cy, stage, seed):
    draw_hands(draw, cx, cy + 10, 145)


def _paint_music(draw, cx, cy, stage, seed):
    draw_drum_and_notes(draw, cx, cy + 6, 148)


def _paint_face(draw, cx, cy, stage, seed):
    draw_face(draw, cx, cy, 124, SOFT_BROWN)


def _paint_bear(draw, cx, cy, stage, seed):
    draw_bear(draw, cx, cy + 4, 114)


def _paint_bunny(draw, cx, cy, stage, seed):
    draw_bunny(draw, cx, cy + 18, 110)


def _paint_bird(draw, cx, cy, stage, seed):
    draw_bird(draw, cx, cy, 98, _accent(seed))


def _paint_fish(draw, cx, cy, stage, seed):
    draw_fish(draw, cx, cy, 108, TEAL)


def _paint_animal(draw, cx, cy, stage, seed):
    # Rotate across recognizable friendly savanna/farm animals instead of a blob!
    pick = _hash(seed) % 4
    if pick == 0:
        draw_puppy(draw, cx, cy + 8, 112)
    elif pick == 1:
        draw_cat(draw, cx, cy + 8, 112)
    elif pick == 2:
        draw_lion(draw, cx, cy + 8, 112)
    else:
        draw_elephant(draw, cx, cy + 8, 112)


def _paint_night(draw, cx, cy, stage, seed):
    _paint_backdrop(draw, stage, seed, night=True)
    draw_star(draw, cx, cy - 16, 92, GOLD)
    for i in range(6):
        draw_star(
            draw,
            60 + (i * 68 + _hash(seed + str(i))) % 390,
            55 + (i * 39) % 190,
            14 + (i % 3) * 5,
            GOLD,
        )


def _paint_sun(draw, cx, cy, stage, seed):
    draw_sun(draw, cx, cy - 16, 96)


def _paint_moon(draw, cx, cy, stage, seed, *, night_bg: bool = False):
    if not night_bg:
        _paint_backdrop(draw, stage, seed, night=True)
    _circle(draw, cx, cy - 10, 108, GOLD, outline=NAVY, width=5)
    _circle(draw, cx + 38, cy - 30, 86, NIGHT_BG, outline=None)


def _paint_rain(draw, cx, cy, stage, seed):
    draw_cloud(draw, cx, cy - 46, 92)
    for i in range(6):
        x = cx - 78 + i * 31
        draw.line([(x, cy + 32), (x - 10, cy + 98)], fill=DEEP_SKY, width=7)


def _paint_cloud(draw, cx, cy, stage, seed):
    draw_cloud(draw, cx, cy - 16, 102)


def _paint_tree(draw, cx, cy, stage, seed):
    draw_tree(draw, cx, cy - 18, 122)


def _paint_flower(draw, cx, cy, stage, seed):
    draw_flower(draw, cx, cy - 22, 82, _accent(seed))


def _paint_bubble(draw, cx, cy, stage, seed):
    for i, (dx, dy, r) in enumerate([(-82, 36, 52), (22, -28, 76), (104, 48, 42), (-22, 92, 32)]):
        col = (*TEAL[:3], 135) if i % 2 else (*SKY[:3], 175)
        draw.ellipse([cx + dx - r, cy + dy - r, cx + dx + r, cy + dy + r], fill=col, outline=NAVY, width=4)
        _circle(draw, cx + dx - r * 0.32, cy + dy - r * 0.32, r * 0.18, WHITE, outline=None)


def _paint_ball(draw, cx, cy, stage, seed):
    draw_ball(draw, cx, cy, 116, _accent(seed), GOLD)


def _paint_bell(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 114, 84)
    draw.rounded_rectangle([cx - 16, cy - 116, cx + 16, cy - 68], radius=8, fill=BROWN, outline=NAVY, width=5)
    _ellipse(draw, [cx - 82, cy - 76, cx + 82, cy + 76], GOLD, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 96, cy + 50, cx + 96, cy + 80], radius=12, fill=GOLD, outline=NAVY, width=6)
    _circle(draw, cx, cy + 90, 18, CORAL, outline=NAVY, width=5)


def _paint_cup(draw, cx, cy, stage, seed):
    draw_cup(draw, cx, cy, 94, fill_level=0.68, color=TEAL)


def _paint_hat(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 88, 125)
    col = _accent(seed)
    draw.rounded_rectangle([cx - 76, cy - 86, cx + 76, cy + 44], radius=32, fill=col, outline=NAVY, width=6)
    draw.rectangle([cx - 76, cy + 4, cx + 76, cy + 28], fill=GOLD, outline=NAVY, width=4)
    _ellipse(draw, [cx - 134, cy + 20, cx + 134, cy + 78], col, outline=NAVY, width=6)


def _paint_door(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 140, 98)
    draw.rounded_rectangle([cx - 92, cy - 136, cx + 92, cy + 136], radius=12, fill=BROWN, outline=NAVY, width=6)
    draw.rectangle([cx - 60, cy - 104, cx + 60, cy - 16], fill=SOFT_BROWN, outline=NAVY, width=4)
    draw.rectangle([cx - 60, cy + 14, cx + 60, cy + 102], fill=SOFT_BROWN, outline=NAVY, width=4)
    _circle(draw, cx + 56, cy + 6, 13, GOLD, outline=NAVY, width=4)


def _paint_box(draw, cx, cy, stage, seed):
    # Open 3D storage box with flaps, dark interior & bold outlines (never a flat blob!)
    _soft_shadow(draw, cx, cy + 108, 124)
    col = _accent(seed)
    # Open back interior
    draw.polygon(
        [(cx - 106, cy - 36), (cx + 106, cy - 36), (cx + 84, cy - 72), (cx - 84, cy - 72)],
        fill=DARK_BROWN,
        outline=NAVY,
        width=5,
    )
    # Left & right open flaps
    draw.polygon(
        [(cx - 106, cy - 36), (cx - 144, cy - 68), (cx - 118, cy - 96), (cx - 84, cy - 72)],
        fill=SOFT_BROWN,
        outline=NAVY,
        width=5,
    )
    draw.polygon(
        [(cx + 106, cy - 36), (cx + 144, cy - 68), (cx + 118, cy - 96), (cx + 84, cy - 72)],
        fill=SOFT_BROWN,
        outline=NAVY,
        width=5,
    )
    # Front box face
    draw.rounded_rectangle([cx - 108, cy - 38, cx + 108, cy + 102], radius=16, fill=col, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 38, cy + 4, cx + 38, cy + 28], radius=12, fill=WARM_CREAM, outline=NAVY, width=4)


def _paint_vehicle(draw, cx, cy, stage, seed):
    draw_car(draw, cx, cy, 118, _accent(seed))


def _paint_house(draw, cx, cy, stage, seed):
    draw_house(draw, cx, cy, 108)


def _paint_book(draw, cx, cy, stage, seed):
    draw_book(draw, cx, cy, 108)


def _paint_apple(draw, cx, cy, stage, seed):
    draw_apple(draw, cx, cy, 98)


def _paint_cloth(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 106, 132)
    draw.rounded_rectangle([cx - 132, cy - 76, cx + 132, cy + 98], radius=26, fill=LAVENDER, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 94, cy - 42, cx + 94, cy + 64], radius=18, fill=PEACH, outline=NAVY, width=4)
    for sx in (-120, -90, -60, 60, 90, 120):
        draw.line([(cx + sx, cy + 98), (cx + sx, cy + 116)], fill=NAVY, width=4)


def _paint_shoe(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 88, 122)
    col = _accent(seed)
    draw.rounded_rectangle([cx - 95, cy - 78, cx + 15, cy + 42], radius=22, fill=col, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 105, cy - 10, cx + 115, cy + 68], radius=30, fill=col, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 108, cy + 50, cx + 118, cy + 76], radius=10, fill=WHITE, outline=NAVY, width=5)
    for ly in (-42, -18):
        draw.line([(cx - 12, cy + ly), (cx + 18, cy + ly)], fill=WHITE, width=6)


def _paint_lamp(draw, cx, cy, stage, seed):
    draw.ellipse([cx - 135, cy - 155, cx + 135, cy + 85], fill=(*GOLD[:3], 75))
    _soft_shadow(draw, cx, cy + 136, 75)
    draw.polygon(
        [(cx - 62, cy - 106), (cx + 62, cy - 106), (cx + 102, cy + 12), (cx - 102, cy + 12)],
        fill=GOLD,
        outline=NAVY,
        width=6,
    )
    draw.rectangle([cx - 14, cy + 12, cx + 14, cy + 112], fill=SOFT_GRAY, outline=NAVY, width=5)
    draw.rounded_rectangle([cx - 58, cy + 106, cx + 58, cy + 132], radius=12, fill=CORAL, outline=NAVY, width=5)


def _paint_colors(draw, cx, cy, stage, seed):
    for i, col in enumerate([CORAL, GOLD, TEAL, LAVENDER, MINT]):
        _circle(draw, cx, cy, 148 - i * 26, col, outline=NAVY, width=4)


def _paint_water(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 106, 152)
    _ellipse(draw, [cx - 158, cy - 12, cx + 158, cy + 104], SKY, outline=NAVY, width=5)
    # Splash droplets above
    for dx, dy, r in [(-52, -56, 18), (0, -86, 22), (54, -52, 16)]:
        _circle(draw, cx + dx, cy + dy, r, DEEP_SKY, outline=NAVY, width=4)


def _paint_heart(draw, cx, cy, stage, seed, *, scale: float = 1.0):
    r = int(64 * scale)
    pts = [
        (cx - int(112 * scale), cy - int(12 * scale)),
        (cx + int(112 * scale), cy - int(12 * scale)),
        (cx, cy + int(118 * scale)),
    ]
    draw.polygon(pts, fill=PINK, outline=NAVY, width=5)
    _circle(draw, cx - int(52 * scale), cy - int(24 * scale), r, PINK, outline=NAVY, width=5)
    _circle(draw, cx + int(52 * scale), cy - int(24 * scale), r, PINK, outline=NAVY, width=5)
    draw.ellipse(
        [cx - int(96 * scale), cy - int(52 * scale), cx + int(96 * scale), cy + int(24 * scale)],
        fill=PINK,
    )


def _paint_map(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 144, 118)
    _circle(draw, cx, cy, 134, SKY, outline=NAVY, width=6)
    _ellipse(draw, [cx - 86, cy - 68, cx + 18, cy + 36], GREEN, outline=NAVY, width=4)
    _ellipse(draw, [cx + 8, cy + 8, cx + 98, cy + 88], LEAF, outline=NAVY, width=4)


def _paint_shapes(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 96, 145)
    draw.rounded_rectangle([cx - 144, cy - 42, cx - 32, cy + 70], radius=14, fill=CORAL, outline=NAVY, width=5)
    _circle(draw, cx + 82, cy + 14, 62, TEAL, outline=NAVY, width=5)
    draw.polygon([(cx - 4, cy - 126), (cx - 64, cy - 30), (cx + 56, cy - 30)], fill=GOLD, outline=NAVY, width=5)


def _paint_number(draw, cx, cy, stage, seed, digits="3"):
    draw_number_badge(draw, cx, cy, digits, _accent(seed))


def _paint_robot(draw, cx, cy, stage, seed):
    col = _accent(seed, 2)
    _soft_shadow(draw, cx, cy + 144, 108)
    draw.line([(cx, cy - 168), (cx, cy - 115)], fill=NAVY, width=8)
    _circle(draw, cx, cy - 176, 16, GOLD, outline=NAVY, width=5)
    draw.rounded_rectangle([cx - 95, cy - 120, cx + 95, cy + 10], radius=28, fill=SKY, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 80, cy + 15, cx + 80, cy + 135], radius=24, fill=col, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 72, cy - 98, cx + 72, cy - 12], radius=18, fill=WHITE, outline=NAVY, width=4)
    _circle(draw, cx - 32, cy - 60, 14, NAVY, outline=None)
    _circle(draw, cx + 32, cy - 60, 14, NAVY, outline=None)
    _circle(draw, cx - 28, cy - 65, 5, WHITE, outline=None)
    _circle(draw, cx + 36, cy - 65, 5, WHITE, outline=None)
    draw.arc([cx - 28, cy - 52, cx + 28, cy - 22], 20, 160, fill=CORAL, width=6)
    for i, c in enumerate([GOLD, MINT, CORAL]):
        bx = cx - 50 + i * 36
        draw.rounded_rectangle([bx, cy + 45, bx + 28, cy + 95], radius=6, fill=c, outline=NAVY, width=3)


def _paint_tablet(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 150, 106)
    draw.rounded_rectangle([cx - 110, cy - 145, cx + 110, cy + 145], radius=26, fill=NAVY, outline=NAVY, width=5)
    draw.rounded_rectangle([cx - 94, cy - 120, cx + 94, cy + 108], radius=14, fill=SOFT_SKY, outline=NAVY, width=3)
    _circle(draw, cx, cy + 126, 10, SOFT_GRAY, outline=None)
    _circle(draw, cx, cy - 10, 56, WHITE, outline=TEAL, width=5)
    draw_star(draw, cx, cy - 10, 38, GOLD)
    for i, c in enumerate([CORAL, MINT, LAVENDER]):
        draw.rounded_rectangle([cx - 66 + i * 48, cy + 62, cx - 30 + i * 48, cy + 88], radius=8, fill=c, outline=NAVY, width=3)


def _paint_circuit(draw, cx, cy, stage, seed):
    draw.rounded_rectangle([cx - 130, cy - 40, cx + 130, cy + 120], radius=36, outline=CORAL, width=10)
    draw.rounded_rectangle([cx - 55, cy + 85, cx + 55, cy + 145], radius=12, fill=TEAL, outline=NAVY, width=5)
    draw.rectangle([cx - 25, cy + 85, cx + 25, cy + 145], fill=GOLD, outline=NAVY, width=4)
    draw.ellipse([cx - 82, cy - 147, cx + 82, cy + 17], fill=(*GOLD[:3], 85))
    _circle(draw, cx, cy - 65, 58, GOLD, outline=NAVY, width=6)
    draw.rounded_rectangle([cx - 26, cy - 12, cx + 26, cy + 20], radius=6, fill=SOFT_GRAY, outline=NAVY, width=5)
    for a in range(-150, -20, 30):
        rad = math.radians(a)
        draw.line(
            [(cx + math.cos(rad) * 70, cy - 65 + math.sin(rad) * 70), (cx + math.cos(rad) * 96, cy - 65 + math.sin(rad) * 96)],
            fill=GOLD,
            width=7,
        )


def _paint_magnet(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 122, 112)
    draw.arc([cx - 110, cy - 110, cx + 110, cy + 110], 0, 180, fill=CORAL, width=42)
    draw.rectangle([cx - 110, cy - 90, cx - 68, cy + 5], fill=CORAL, outline=NAVY, width=5)
    draw.rectangle([cx + 68, cy - 90, cx + 110, cy + 5], fill=TEAL, outline=NAVY, width=5)
    draw.rectangle([cx - 110, cy - 120, cx - 68, cy - 85], fill=SOFT_GRAY, outline=NAVY, width=5)
    draw.rectangle([cx + 68, cy - 120, cx + 110, cy - 85], fill=SOFT_GRAY, outline=NAVY, width=5)
    draw_star(draw, cx, cy - 110, 26, GOLD)
    draw_star(draw, cx - 35, cy - 145, 16, GOLD)
    draw_star(draw, cx + 35, cy - 145, 16, GOLD)


def _paint_butterfly(draw, cx, cy, stage, seed):
    col1 = _accent(seed, 0)
    col2 = _accent(seed, 3)
    _soft_shadow(draw, cx, cy + 116, 115)
    _ellipse(draw, [cx - 145, cy - 120, cx - 10, cy + 10], col1, outline=NAVY, width=5)
    _ellipse(draw, [cx + 10, cy - 120, cx + 145, cy + 10], col1, outline=NAVY, width=5)
    _ellipse(draw, [cx - 120, cy - 5, cx - 12, cy + 110], col2, outline=NAVY, width=5)
    _ellipse(draw, [cx + 12, cy - 5, cx + 120, cy + 110], col2, outline=NAVY, width=5)
    _circle(draw, cx - 78, cy - 58, 24, GOLD, outline=NAVY, width=3)
    _circle(draw, cx + 78, cy - 58, 24, GOLD, outline=NAVY, width=3)
    draw.rounded_rectangle([cx - 18, cy - 70, cx + 18, cy + 95], radius=18, fill=BROWN, outline=NAVY, width=5)
    _circle(draw, cx, cy - 82, 28, GOLD, outline=NAVY, width=5)
    _circle(draw, cx - 10, cy - 86, 5, NAVY, outline=None)
    _circle(draw, cx + 10, cy - 86, 5, NAVY, outline=None)


def _paint_plant(draw, cx, cy, stage, seed):
    _ellipse(draw, [cx - 150, cy + 75, cx + 150, cy + 165], BROWN, outline=NAVY, width=5)
    draw.line([(cx, cy + 95), (cx, cy - 75)], fill=GREEN, width=14)
    _ellipse(draw, [cx - 115, cy - 35, cx - 8, cy + 35], LEAF, outline=NAVY, width=5)
    _ellipse(draw, [cx + 8, cy - 65, cx + 115, cy + 5], LEAF, outline=NAVY, width=5)
    draw_flower(draw, cx, cy - 95, 62, _accent(seed, 1), stem=False)


def _paint_weather(draw, cx, cy, stage, seed):
    draw_sun(draw, cx - 68, cy - 65, 60, GOLD)
    draw_cloud(draw, cx + 38, cy - 12, 84, WHITE)
    for i in range(3):
        y = cy + 62 + i * 24
        draw.line([(cx - 105 + i * 16, y), (cx + 72 + i * 16, y)], fill=TEAL, width=6)


def _paint_science(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 108, 118)
    pts = [(cx - 35, cy - 95), (cx + 35, cy - 95), (cx + 110, cy + 95), (cx - 110, cy + 95)]
    draw.polygon(pts, fill=WHITE, outline=NAVY, width=6)
    liquid = [(cx - 65, cy + 5), (cx + 65, cy + 5), (cx + 102, cy + 88), (cx - 102, cy + 88)]
    draw.polygon(liquid, fill=MINT)
    draw.line(pts + [pts[0]], fill=NAVY, width=6)
    draw.rounded_rectangle([cx - 48, cy - 112, cx + 48, cy - 90], radius=8, fill=SKY, outline=NAVY, width=5)
    _circle(draw, cx - 20, cy + 45, 14, WHITE, outline=NAVY, width=3)
    _circle(draw, cx + 25, cy + 25, 10, WHITE, outline=NAVY, width=3)
    draw_star(draw, cx + 95, cy - 75, 24, GOLD)


def _paint_community(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 126, 142)
    draw.rectangle([cx - 135, cy - 35, cx + 135, cy + 120], fill=PEACH, outline=NAVY, width=6)
    draw.polygon([(cx - 150, cy - 35), (cx, cy - 135), (cx + 150, cy - 35)], fill=CORAL, outline=NAVY, width=6)
    _circle(draw, cx, cy - 72, 22, GOLD, outline=NAVY, width=4)
    for x in (-85, -30, 30, 85):
        draw.rectangle([cx + x - 12, cy - 20, cx + x + 12, cy + 115], fill=WHITE, outline=NAVY, width=4)
    draw.rounded_rectangle([cx - 28, cy + 35, cx + 28, cy + 120], radius=10, fill=BROWN, outline=NAVY, width=4)


def _paint_market(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 132, 136)
    draw.rectangle([cx - 130, cy + 20, cx + 130, cy + 125], fill=SOFT_BROWN, outline=NAVY, width=6)
    for i in range(5):
        col = CORAL if i % 2 == 0 else WHITE
        x0 = cx - 135 + i * 54
        draw.rounded_rectangle([x0, cy - 95, x0 + 54, cy - 30], radius=12, fill=col, outline=NAVY, width=4)
    draw_apple(draw, cx - 65, cy - 2, 28)
    _circle(draw, cx, cy + 2, 26, GOLD, outline=NAVY, width=4)
    _circle(draw, cx + 65, cy + 2, 26, MINT, outline=NAVY, width=4)
    _circle(draw, cx + 95, cy + 85, 34, GOLD, outline=NAVY, width=5)
    draw_star(draw, cx + 95, cy + 85, 18, BROWN)


def _paint_history(draw, cx, cy, stage, seed):
    draw_sun(draw, cx + 95, cy - 95, 45, GOLD)
    draw.polygon([(cx - 130, cy + 85), (cx - 20, cy - 85), (cx + 90, cy + 85)], fill=GOLD, outline=NAVY, width=6)
    draw.polygon([(cx + 10, cy + 85), (cx + 85, cy - 35), (cx + 150, cy + 85)], fill=PEACH, outline=NAVY, width=5)
    draw.line([(cx - 140, cy + 125), (cx + 140, cy + 125)], fill=TEAL, width=8)
    for x in (-100, 0, 100):
        _circle(draw, cx + x, cy + 125, 12, CORAL, outline=NAVY, width=4)


def _paint_compass(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 138, 118)
    _circle(draw, cx, cy, 130, WHITE, outline=NAVY, width=8)
    _circle(draw, cx, cy, 108, SOFT_SKY, outline=TEAL, width=4)
    draw.polygon([(cx, cy - 98), (cx - 24, cy), (cx + 24, cy)], fill=CORAL, outline=NAVY, width=3)
    draw.polygon([(cx, cy + 98), (cx - 24, cy), (cx + 24, cy)], fill=WHITE, outline=NAVY, width=3)
    draw.polygon([(cx - 98, cy), (cx, cy - 24), (cx, cy + 24)], fill=GOLD, outline=NAVY, width=3)
    draw.polygon([(cx + 98, cy), (cx, cy - 24), (cx, cy + 24)], fill=GOLD, outline=NAVY, width=3)
    _circle(draw, cx, cy, 16, NAVY, outline=None)


def _paint_writing(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx - 10, cy + 142, 118)
    draw.rounded_rectangle([cx - 120, cy - 135, cx + 85, cy + 135], radius=18, fill=WHITE, outline=NAVY, width=6)
    for i, col in enumerate([TEAL, CORAL, GOLD, MINT]):
        y = cy - 80 + i * 48
        draw.rounded_rectangle([cx - 90, y, cx + 45 - (i % 2) * 30, y + 16], radius=8, fill=col, outline=NAVY, width=3)
    draw.polygon([(cx + 55, cy - 95), (cx + 125, cy - 75), (cx + 75, cy + 95), (cx + 5, cy + 75)], fill=GOLD, outline=NAVY, width=5)
    draw.polygon([(cx + 5, cy + 75), (cx + 75, cy + 95), (cx + 28, cy + 135)], fill=PEACH, outline=NAVY, width=5)
    _circle(draw, cx + 28, cy + 132, 9, NAVY, outline=None)


def _paint_reading(draw, cx, cy, stage, seed):
    draw_book(draw, cx, cy + 14, 108)
    draw_star(draw, cx - 65, cy - 105, 28, GOLD)
    draw_star(draw, cx + 55, cy - 115, 22, MINT)


def _paint_math(draw, cx, cy, stage, seed):
    col1 = _accent(seed, 0)
    col2 = _accent(seed, 4)
    for i in range(4):
        y = cy + 85 - i * 46
        draw.rounded_rectangle([cx - 115, y - 38, cx - 25, y], radius=8, fill=col1, outline=NAVY, width=5)
    for i in range(2):
        y = cy + 85 - i * 46
        draw.rounded_rectangle([cx + 25, y - 38, cx + 115, y], radius=8, fill=col2, outline=NAVY, width=5)
    draw.line([(cx - 145, cy + 95), (cx + 145, cy + 95)], fill=NAVY, width=8)


def _paint_clock(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 136, 112)
    _circle(draw, cx, cy, 128, CORAL, outline=NAVY, width=6)
    _circle(draw, cx, cy, 104, WHITE, outline=NAVY, width=4)
    for a in range(0, 360, 30):
        rad = math.radians(a)
        r_dot = 8 if a % 90 == 0 else 5
        _circle(draw, cx + math.cos(rad) * 86, cy + math.sin(rad) * 86, r_dot, NAVY, outline=None)
    draw.line([(cx, cy), (cx, cy - 68)], fill=TEAL, width=9)
    draw.line([(cx, cy), (cx + 54, cy)], fill=CORAL, width=9)
    _circle(draw, cx, cy, 12, NAVY, outline=None)


def _paint_chart(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 132, 132)
    draw.rounded_rectangle([cx - 140, cy - 125, cx + 140, cy + 125], radius=20, fill=WHITE, outline=NAVY, width=6)
    heights = [75, 145, 110, 175]
    cols = [CORAL, TEAL, GOLD, LAVENDER]
    for i, (h, c) in enumerate(zip(heights, cols)):
        x0 = cx - 105 + i * 56
        draw.rounded_rectangle([x0, cy + 95 - h, x0 + 40, cy + 95], radius=8, fill=c, outline=NAVY, width=4)
    draw.line([(cx - 118, cy + 95), (cx + 118, cy + 95)], fill=NAVY, width=6)


def _paint_palette(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 122, 128)
    _ellipse(draw, [cx - 140, cy - 110, cx + 140, cy + 110], PEACH, outline=NAVY, width=6)
    _circle(draw, cx - 75, cy + 25, 24, STAGE_BG.get(stage, CREAM), outline=NAVY, width=5)
    for (dx, dy), col in zip(
        [(-65, -45), (-5, -68), (65, -45), (85, 20), (20, 58)],
        [CORAL, GOLD, TEAL, LAVENDER, GREEN],
    ):
        _circle(draw, cx + dx, cy + dy, 26, col, outline=NAVY, width=4)


def _paint_emotion(draw, cx, cy, stage, seed):
    draw_face(draw, cx, cy + 18, 112, SOFT_BROWN)
    _paint_heart(draw, cx, cy - 124, stage, seed, scale=0.38)


def _paint_health(draw, cx, cy, stage, seed):
    _soft_shadow(draw, cx, cy + 138, 118)
    _circle(draw, cx, cy, 130, WHITE, outline=NAVY, width=7)
    _circle(draw, cx, cy, 96, SOFT_SKY, outline=TEAL, width=4)
    draw_apple(draw, cx - 38, cy - 20, 40)
    _circle(draw, cx + 42, cy - 25, 34, GREEN, outline=NAVY, width=4)
    draw.rounded_rectangle([cx - 45, cy + 32, cx + 55, cy + 72], radius=16, fill=GOLD, outline=NAVY, width=4)


MOTIF_PAINTERS = {
    "body": _paint_body,
    "hands": _paint_hands,
    "music": _paint_music,
    "face": _paint_face,
    "bear": _paint_bear,
    "bunny": _paint_bunny,
    "bird": _paint_bird,
    "fish": _paint_fish,
    "animal": _paint_animal,
    "night": _paint_night,
    "sun": _paint_sun,
    "moon": _paint_moon,
    "rain": _paint_rain,
    "cloud": _paint_cloud,
    "tree": _paint_tree,
    "flower": _paint_flower,
    "bubble": _paint_bubble,
    "ball": _paint_ball,
    "bell": _paint_bell,
    "cup": _paint_cup,
    "hat": _paint_hat,
    "door": _paint_door,
    "box": _paint_box,
    "vehicle": _paint_vehicle,
    "house": _paint_house,
    "book": _paint_book,
    "apple": _paint_apple,
    "cloth": _paint_cloth,
    "shoe": _paint_shoe,
    "lamp": _paint_lamp,
    "colors": _paint_colors,
    "water": _paint_water,
    "heart": _paint_heart,
    "map": _paint_map,
    "shapes": _paint_shapes,
    "number": _paint_number,
    "robot": _paint_robot,
    "tablet": _paint_tablet,
    "circuit": _paint_circuit,
    "magnet": _paint_magnet,
    "butterfly": _paint_butterfly,
    "plant": _paint_plant,
    "weather": _paint_weather,
    "science": _paint_science,
    "community": _paint_community,
    "market": _paint_market,
    "history": _paint_history,
    "compass": _paint_compass,
    "writing": _paint_writing,
    "reading": _paint_reading,
    "math": _paint_math,
    "clock": _paint_clock,
    "chart": _paint_chart,
    "palette": _paint_palette,
    "emotion": _paint_emotion,
    "health": _paint_health,
}

_DIGIT_RE = re.compile(r"\b(\d{1,3})\b")


def scene_of(brief: str) -> str:
    return strip_prompt_boilerplate(brief)


def classify_and_draw(draw, brief: str, name: str, stage: int, seed: str, subject: str = "") -> str | None:
    verdict = classify(scene_of(brief), subject)
    if verdict.motif is None:
        return None
    painter = MOTIF_PAINTERS.get(verdict.motif)
    if painter is None:
        return None
    cx, cy = SIZE // 2, SIZE // 2 + 10
    if verdict.motif == "number":
        found = _DIGIT_RE.search(scene_of(brief))
        painter(draw, cx, cy, stage, seed, digits=found.group(1) if found else "3")
    else:
        painter(draw, cx, cy, stage, seed)
    return verdict.motif


def render_image(
    image_ref: str,
    stage_raw: str,
    art_brief: str,
    subject: str = "",
    part_text: str = "",
    options_text: str = "",
    fallback_text: str = "",
    skill: str = "",
) -> Image.Image | None:
    stage = _stage_primary(stage_raw)
    bg = STAGE_BG.get(stage, CREAM)
    img = Image.new("RGB", (RAW_SIZE, RAW_SIZE), bg[:3])
    raw_draw = ImageDraw.Draw(img, "RGBA")
    draw = _ScaledDraw(raw_draw, SCALE)
    name = Path(image_ref).stem
    seed = image_ref

    # 1. Exact semantic scene composer (handles contrasts, quantities, species, named story scenes)
    sem = paint_semantic_scene(draw, image_ref, stage, seed, art_brief, part_text, options_text)
    if sem is None:
        _paint_backdrop(draw, stage, seed)
        # 2. Classify the part's own brief & text first (before mixing in item title!)
        is_auto = name.lower().startswith("step_") or name.lower().startswith("q_")
        stem_hint = "" if is_auto else name.replace("_", " ")
        motif = classify_and_draw(draw, f"{art_brief} {stem_hint}".strip(), name, stage, seed, subject)
        if motif is None and part_text:
            motif = classify_and_draw(draw, f"{art_brief} {part_text} {options_text}", name, stage, seed, subject)
        if motif is None and fallback_text:
            motif = classify_and_draw(draw, f"{art_brief} {fallback_text}", name, stage, seed, subject)
        if motif is None:
            fallback_motif = SKILL_FALLBACK.get(skill) if skill else None
            if not fallback_motif and subject:
                fallback_motif = SUBJECT_FALLBACK.get(subject)
            if fallback_motif and fallback_motif in MOTIF_PAINTERS:
                cx, cy = SIZE // 2, SIZE // 2 + 10
                if fallback_motif == "number":
                    MOTIF_PAINTERS[fallback_motif](draw, cx, cy, stage, seed, digits="3")
                else:
                    MOTIF_PAINTERS[fallback_motif](draw, cx, cy, stage, seed)
                motif = fallback_motif
        if motif is None:
            return None

    # Downsample from 768x768 to 512x512 for silky supersampled anti-aliasing
    out = img.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    return out


SUBJECT_FALLBACK = {
    "Animals": "animal",
    "Body Parts": "body",
    "Cause & Effect": "ball",
    "Colors & Shapes": "shapes",
    "Counting & Numbers": "number",
    "Creative Arts": "palette",
    "Creativity & Coding": "robot",
    "Creativity & Tech": "tablet",
    "Digital Literacy & Coding": "tablet",
    "Early Language": "face",
    "Emotions": "emotion",
    "First Numbers": "number",
    "Health": "health",
    "Language & Literacy": "book",
    "Logic & Coding": "robot",
    "Math": "math",
    "Math & Logic": "math",
    "Motor Imitation": "hands",
    "Music & Routines": "music",
    "Object Permanence": "box",
    "Patterns & Opposites": "shapes",
    "Phonological Awareness": "reading",
    "Reading": "book",
    "Reading & Writing": "book",
    "Science": "science",
    "Science & Nature": "plant",
    "Sensory Exploration": "palette",
    "Simple Sorting": "box",
    "Social Studies": "community",
    "Social-Emotional": "emotion",
    "Technology & Logic": "robot",
    "Tracing & Stories": "writing",
    "Vocabulary": "reading",
    "Writing": "writing",
    "Writing & Grammar": "writing",
}

SKILL_FALLBACK = {
    "animals": "animal", "arts": "palette", "body": "body", "cause": "ball",
    "coding.algorithms": "robot", "coding.creative": "tablet",
    "coding.debugging": "robot", "coding.digital-literacy": "tablet",
    "coding.logic": "robot", "coding.loops": "robot",
    "coding.programs": "robot", "coding.variables": "robot",
    "colors": "palette", "counting": "number", "emotions": "emotion",
    "health": "health", "lang": "face", "literacy": "book",
    "math.arithmetic": "number", "math.comparison": "math",
    "math.counting": "number", "math.data": "chart", "math.decimals": "math",
    "math.fractions": "shapes", "math.measurement": "math",
    "math.money": "market", "math.multiplication-division": "number",
    "math.patterns": "shapes", "math.place-value": "number",
    "math.time": "clock", "motor": "body", "music": "music",
    "numbers": "number", "object": "box", "patterns": "shapes",
    "phono": "reading", "reading.comprehension": "book",
    "reading.literary": "book", "reading.mechanics": "writing",
    "reading.phonics": "reading", "reading.sight-words": "book",
    "reading.text-features": "book", "reading.vocabulary": "reading",
    "science.animals": "animal", "science.body": "health",
    "science.earth-space": "night", "science.ecosystems": "plant",
    "science.energy": "circuit", "science.forces": "magnet",
    "science.inquiry": "science", "science.life-cycles": "butterfly",
    "science.living-things": "plant", "science.matter": "weather",
    "science.plants": "plant", "science.weather": "weather",
    "semotional": "emotion", "sensory": "palette",
    "social.citizenship": "community", "social.community": "community",
    "social.culture": "history", "social.economics": "market",
    "social.family": "face", "social.government": "community",
    "social.history": "history", "social.maps": "compass",
    "sorting": "shapes", "tech.algorithms": "robot",
    "tech.creative": "tablet", "tech.debugging": "robot",
    "tech.digital-literacy": "tablet", "tech.logic": "robot",
    "tech.loops": "robot", "tech.patterns": "shapes",
    "tracing": "writing", "vocab": "book", "writing.composition": "writing",
    "writing.grammar": "writing", "writing.mechanics": "writing",
    "writing.transitions": "writing",
}


def load_rows(stages: set[int] | None) -> list[dict]:
    by_ref: dict[str, dict] = {}
    active_refs: set[str] = set()
    with MANIFEST.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            st = set(_parse_stages(row["stage"]))
            if stages is None or st & stages:
                ref = row["image_ref"].replace("\\", "/").lstrip("/")
                by_ref[ref] = dict(row)
    lib_path = MOBILE / "assets" / "content" / "watoto_content_library.json"
    if lib_path.exists():
        lib = json.loads(lib_path.read_text(encoding="utf-8"))
        for item in lib.get("content", []):
            st = int(item.get("stage", 1))
            if stages is not None and st not in stages:
                continue
            skills = item.get("skills") or []
            skill = skills[-1] if skills else ""
            title = item.get("title") or ""
            for field in ("steps", "questions", "pages"):
                for part in item.get(field, []):
                    vis = part.get("visual")
                    ref = ""
                    if isinstance(vis, dict) and vis.get("mode") == "slot":
                        ref = (vis.get("ref") or "").replace("\\", "/").lstrip("/")
                    elif field == "pages" and part.get("illustration"):
                        ref = part["illustration"].replace("\\", "/").lstrip("/")
                    if not ref:
                        continue
                    active_refs.add(ref)
                    own_text = " ".join(
                        filter(None, [part.get("narration") or "", part.get("prompt") or ""])
                    ).strip()
                    opts = []
                    for o in part.get("options", []):
                        if isinstance(o, dict) and o.get("label"):
                            opts.append(o["label"])
                    for c in part.get("choices", []):
                        if isinstance(c, str):
                            opts.append(c)
                    opts_text = " / ".join(opts)
                    context_text = " ".join(filter(None, [own_text, title]))
                    if ref in by_ref:
                        by_ref[ref].setdefault("part_text", own_text)
                        by_ref[ref].setdefault("options_text", opts_text)
                        by_ref[ref].setdefault("fallback_text", context_text)
                        by_ref[ref].setdefault("skill", skill)
                    else:
                        by_ref[ref] = {
                            "image_ref": ref,
                            "stage": str(st),
                            "subject": item.get("subject") or "",
                            "art_brief": (vis.get("alt") if isinstance(vis, dict) else "") or own_text or Path(ref).stem,
                            "part_text": own_text,
                            "options_text": opts_text,
                            "fallback_text": context_text,
                            "skill": skill,
                        }
    if active_refs:
        return [
            row
            for ref, row in by_ref.items()
            if ref in active_refs or (OUT_ROOT / ref).exists()
        ]
    return list(by_ref.values())


def main():
    ap = argparse.ArgumentParser(description="Generate Watoto illustration batch")
    ap.add_argument("--stages", default="1,2,3,4,5", help="Comma stages")
    ap.add_argument("--all", action="store_true", help="Generate every stage (1-10)")
    ap.add_argument("--force", action="store_true", help="Overwrite existing PNGs")
    ap.add_argument(
        "--force-procedural",
        action="store_true",
        help="Overwrite procedural PNGs (<25KB and not in HERO_ART_README), preserving rich AI hero art",
    )
    ap.add_argument("--out", default=str(OUT_ROOT), help="Output assets/images root")
    args = ap.parse_args()

    stages = None if args.all else set(int(x) for x in args.stages.split(",") if x.strip())
    out_root = Path(args.out)
    rows = load_rows(stages)
    if not rows:
        sys.exit(f"No rows for stages={stages}")

    written = skipped = abstained = 0
    for row in rows:
        ref = row["image_ref"].replace("\\", "/").lstrip("/")
        dest = out_root / ref
        if dest.exists() and not args.force:
            is_protected_hero = dest.stat().st_size >= 25000
            if not (args.force_procedural and not is_protected_hero):
                skipped += 1
                continue
        img = render_image(
            ref,
            row["stage"],
            row.get("art_brief") or Path(ref).stem,
            row.get("subject") or "",
            row.get("part_text") or "",
            row.get("options_text") or "",
            row.get("fallback_text") or "",
            row.get("skill") or "",
        )
        if img is None:
            abstained += 1
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        quantized = img.convert("RGB").quantize(colors=256, method=Image.Quantize.MEDIANCUT)
        quantized.save(dest, "PNG", optimize=True)
        written += 1
        if written % 250 == 0:
            print(f"  … {written} written")

    print(
        f"Art batch done: wrote {written}, skipped hero/existing {skipped}, "
        f"declined {abstained}, total rows {len(rows)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
