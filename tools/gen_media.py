#!/usr/bin/env python3
"""Draw BiS Path's own art: its icons and a band for each look.

Everything here is drawn from simple shapes, so the add-on's look is its
own and doesn't change when another add-on updates its art. Icons are white
on transparent, 32x32 (the game tints them); the band is 1024x128, cropped
in the game to the size shown (BP.BandCoords), never stretched.

    python3 tools/gen_media.py        # writes media/ui/*.tga

Standard library only. The star field is seeded, so a rerun gives the same
files.
"""

import math
import os
import random
import struct

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "media", "ui")
SIZE = 32
SS = 6  # samples per pixel edge (anti-aliasing)


# -- TGA ------------------------------------------------------------------

def write_tga(path, w, h, rgba):
    """rgba: rows top to bottom, each a list of (r, g, b, a) floats 0..1."""
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28)
    body = bytearray()
    for row in rgba:
        for r, g, b, a in row:
            body += bytes((clamp8(b), clamp8(g), clamp8(r), clamp8(a)))
    with open(path, "wb") as f:
        f.write(head + bytes(body))


def clamp8(v):
    return max(0, min(255, int(round(v * 255))))


# -- Shapes: each answers "is this point inside?" ----------------------------

def seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    t = 0 if l2 == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / l2))
    cx, cy = ax + t * dx, ay + t * dy
    return math.hypot(px - cx, py - cy)


def stroke(points, w):
    half = w / 2
    segs = list(zip(points, points[1:]))
    return lambda x, y: any(seg_dist(x, y, a[0], a[1], b[0], b[1]) <= half for a, b in segs)


def disc(cx, cy, r):
    return lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def ring(cx, cy, r, w, start=None, end=None):
    """An outline circle; start/end (degrees, 0 = right, clockwise on screen) for an arc."""
    def inside(x, y):
        d = math.hypot(x - cx, y - cy)
        if abs(d - r) > w / 2:
            return False
        if start is None:
            return True
        a = math.degrees(math.atan2(y - cy, x - cx)) % 360
        s, e = start % 360, end % 360
        return (s <= a <= e) if s <= e else (a >= s or a <= e)
    return inside


def poly(points):
    def inside(x, y):
        hit = False
        n = len(points)
        for i in range(n):
            x1, y1 = points[i]
            x2, y2 = points[(i + 1) % n]
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                hit = not hit
        return hit
    return inside


def rect(x1, y1, x2, y2, r=0):
    def inside(x, y):
        if not (x1 <= x <= x2 and y1 <= y <= y2):
            return False
        if r <= 0:
            return True
        cx = min(max(x, x1 + r), x2 - r)
        cy = min(max(y, y1 + r), y2 - r)
        return (x - cx) ** 2 + (y - cy) ** 2 <= r * r
    return inside


def rect_outline(x1, y1, x2, y2, w, r=0):
    outer = rect(x1, y1, x2, y2, r)
    inner = rect(x1 + w, y1 + w, x2 - w, y2 - w, max(0, r - w))
    return lambda x, y: outer(x, y) and not inner(x, y)


def star_points(cx, cy, ro, ri, n=5, rot=-90):
    pts = []
    for i in range(n * 2):
        r = ro if i % 2 == 0 else ri
        a = math.radians(rot + i * 180 / n)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def rotate(points, deg, cx=16, cy=16):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in points]


def arc_points(cx, cy, r, a0, a1, steps=24):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / steps)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / steps))) for i in range(steps + 1)]


# -- Icons: (shapes to fill, shapes to cut) ----------------------------------

def chevron(deg):
    return [stroke(rotate([(9, 12.5), (16, 19.5), (23, 12.5)], deg), 3.2)], []


def sword(flip):
    # Hilt at a bottom corner, the blade up across to the far top corner.
    m = (lambda p: [(32 - x, y) for x, y in p]) if flip else (lambda p: p)
    return [stroke(m([(10.5, 21.5), (26, 6)]), 3.0), stroke(m([(7, 18), (14, 25)]), 2.8),
            stroke(m([(10.5, 21.5), (6.5, 25.5)]), 3.0), disc(*m([(5.6, 26.4)])[0], 1.9)]


ICONS = {
    "check": ([stroke([(7, 16.5), (13, 22.5), (25, 9.5)], 3.4)], []),
    "chevron-down": chevron(0),
    "chevron-up": chevron(180),
    "chevron-right": chevron(-90),
    "chevron-left": chevron(90),
    "close": ([stroke([(9, 9), (23, 23)], 3.2), stroke([(23, 9), (9, 23)], 3.2)], []),
    "circle": ([ring(16, 16, 9.5, 3.0)], []),
    "ring": ([ring(16, 16, 9, 2.6)], []),
    "disc-16": ([disc(16, 16, 6.5)], []),
    "disc-32": ([disc(16, 16, 13.5)], []),
    "star": ([poly(star_points(16, 17, 13.5, 5.6))], []),
    "info": ([ring(16, 16, 12, 2.6), disc(16, 10.2, 2.0), stroke([(16, 14.5), (16, 22.5)], 3.0)], []),
    "menu": ([stroke([(8, 10), (24, 10)], 2.8), stroke([(8, 16), (24, 16)], 2.8), stroke([(8, 22), (24, 22)], 2.8)], []),
    "search": ([ring(14, 14, 7.5, 3.0), stroke([(19.8, 19.8), (25.5, 25.5)], 3.6)], []),
    "lock": ([rect(8, 15, 24, 27, 2.5), stroke(arc_points(16, 14.5, 5.8, 180, 360), 2.8),
              stroke([(10.2, 14.5), (10.2, 16)], 2.8), stroke([(21.8, 14.5), (21.8, 16)], 2.8)],
             [disc(16, 20.5, 1.8), rect(15.2, 20.5, 16.8, 24)]),
    "layers": ([poly([(16, 5), (27, 11), (16, 17), (5, 11)]),
                stroke([(5.5, 16.5), (16, 22.5), (26.5, 16.5)], 2.6),
                stroke([(5.5, 21.5), (16, 27.5), (26.5, 21.5)], 2.6)], []),
    "window": ([rect_outline(5, 7, 27, 25, 2.4, 2.5), rect(5, 7, 27, 12.5, 2.5)], []),
    "reload": ([stroke(arc_points(16, 16, 9, -60, 230), 3.0),
                poly([(21.5, 4.5), (26.5, 12.5), (17.5, 12.0)])], []),
    "resize": ([stroke([(27, 13), (13, 27)], 2.4), stroke([(27, 20), (20, 27)], 2.4)], []),
    "icon-accept": ([stroke([(16, 6), (16, 18.5)], 4.6), disc(16, 25, 2.8)], []),
    "icon-buy": ([ring(16, 16, 11, 2.6), disc(16, 16, 5.5)], []),
    "icon-collect": ([disc(16, 19.5, 9), rect(12, 6, 20, 11.5, 1.5), poly([(11, 11), (21, 11), (19, 14), (13, 14)])],
                     [stroke([(12.5, 11.8), (19.5, 11.8)], 1.4)]),
    "icon-craft": ([poly(rotate([(12, 7.5), (28, 7.5), (28, 15), (12, 15)], 40, 20, 11.2)),
                    stroke([(7.5, 27), (18.5, 13.5)], 3.6)], []),
    "icon-dungeon": ([rect(5, 25, 27, 28)] + [poly([(7, 25), (7, 14)] + arc_points(16, 14, 9, 180, 360) + [(25, 14), (25, 25)])],
                     [poly([(11.5, 25.1), (11.5, 15)] + arc_points(16, 15, 4.5, 180, 360) + [(20.5, 15), (20.5, 25.1)])]),
    "icon-elite": ([disc(16, 13.5, 10), rect(10.5, 17, 21.5, 27, 2)],
                   [disc(12.2, 13.5, 2.9), disc(19.8, 13.5, 2.9), poly([(16, 17), (14.3, 20), (17.7, 20)]),
                    stroke([(13.5, 23.2), (13.5, 27.5)], 1.3), stroke([(16, 23.2), (16, 27.5)], 1.3), stroke([(18.5, 23.2), (18.5, 27.5)], 1.3)]),
    "icon-kill": (sword(False) + sword(True), []),
    "icon-explore": ([ring(16, 16, 12, 2.4), poly([(16, 7), (19.5, 16), (16, 25), (12.5, 16)])], [disc(16, 16, 1.4)]),
    "icon-goto": ([disc(16, 13, 8.5), poly([(8.6, 15.5), (23.4, 15.5), (16, 28.5)])], [disc(16, 13, 3.4)]),
    "icon-group": ([disc(11.5, 10.5, 4.3), disc(11.5, 26, 8.5), disc(22, 12, 3.6), disc(22, 26, 7)],
                   [rect(0, 26, 32, 32), ring(11.5, 26, 9.6, 1.6, 180, 360)]),
    "icon-level": ([poly([(16, 4.5), (27, 16), (20, 16), (20, 27.5), (12, 27.5), (12, 16), (5, 16)])], []),
    "icon-note": ([rect_outline(7, 4.5, 25, 27.5, 2.4, 2.5), stroke([(11.5, 11), (20.5, 11)], 2.2),
                   stroke([(11.5, 16), (20.5, 16)], 2.2), stroke([(11.5, 21), (17.5, 21)], 2.2)], []),
    "icon-rep": ([poly([(16, 4), (26.5, 8), (25.5, 18), (16, 28), (6.5, 18), (5.5, 8)])],
                 [poly(star_points(16, 15.5, 6.2, 2.6))]),
    "icon-skill": ([ring(16, 16, 7.5, 4.4)] + [stroke([(16 + 8 * math.cos(math.radians(a)), 16 + 8 * math.sin(math.radians(a))),
                                                       (16 + 12.2 * math.cos(math.radians(a)), 16 + 12.2 * math.sin(math.radians(a)))], 4.2)
                                               for a in range(0, 360, 45)], []),
    "icon-vendor": ([poly([(5, 13), (27, 13), (23.5, 27), (8.5, 27)]), stroke(arc_points(16, 13, 7, 180, 360), 2.4)],
                    [stroke([(12, 17), (12.6, 23.5)], 1.6), stroke([(16, 17), (16, 23.5)], 1.6), stroke([(20, 17), (19.4, 23.5)], 1.6)]),
    "sparkle": ([poly(star_points(16, 16, 14, 3.6, n=4, rot=-90))], []),  # an enchant
    "flag": ([stroke([(9, 5), (9, 28)], 2.6), poly([(10, 5.5), (26, 10), (10, 16.5)])], []),
    "qol-upgrade": ([stroke([(8, 17), (16, 9), (24, 17)], 3.2), stroke([(8, 24.5), (16, 16.5), (24, 24.5)], 3.2)], []),
}


def draw_icon(fill, cut):
    rows = []
    for py in range(SIZE):
        row = []
        for px in range(SIZE):
            n = 0
            for sy in range(SS):
                y = py + (sy + 0.5) / SS
                for sx in range(SS):
                    x = px + (sx + 0.5) / SS
                    if any(f(x, y) for f in fill) and not any(c(x, y) for c in cut):
                        n += 1
            row.append((1.0, 1.0, 1.0, n / (SS * SS)))
        rows.append(row)
    return rows


# -- The band ----------------------------------------------------------------

BAND_W, BAND_H = 1024, 128
TOP, BOTTOM = (0.105, 0.150, 0.300), (0.060, 0.082, 0.175)


def gradient(top, bottom):
    return [[list(mix(top, bottom, y / (BAND_H - 1))) for _ in range(BAND_W)] for y in range(BAND_H)]


def splat(px, x, y, r, col, a):
    """A soft round dot of colour `col` at (x, y), radius r, strength a."""
    reach = int(r * 2) + 2
    for yy in range(max(0, int(y) - reach), min(BAND_H, int(y) + reach + 1)):
        for xx in range(max(0, int(x) - reach), min(BAND_W, int(x) + reach + 1)):
            d = math.hypot(xx + 0.5 - x, yy + 0.5 - y)
            k = max(0.0, 1 - d / (r + 0.6)) * a
            if k > 0:
                p = px[yy][xx]
                for c in range(3):
                    p[c] += (col[c] - p[c]) * min(1, k)


def glows(px, rnd, tints, n=7, strength=0.22):
    for _ in range(n):
        cx, cy, r = rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H), rnd.uniform(60, 160)
        tint = rnd.choice(tints)
        for y in range(max(0, int(cy - r)), min(BAND_H, int(cy + r) + 1)):
            for x in range(max(0, int(cx - r)), min(BAND_W, int(cx + r) + 1)):
                d = math.hypot(x - cx, y - cy) / r
                if d < 1:
                    k = strength * (1 - d) ** 2
                    p = px[y][x]
                    for i in range(3):
                        p[i] += (tint[i] - p[i]) * k


def opaque(px):
    return [[(p[0], p[1], p[2], 1.0) for p in row] for row in px]


def draw_band_arcane():
    """Violet dusk with faint rune marks and a few motes."""
    rnd = random.Random(2203)
    px = gradient((0.215, 0.128, 0.395), (0.085, 0.058, 0.165))
    glows(px, rnd, [(0.34, 0.20, 0.55), (0.24, 0.14, 0.46)], 6, 0.25)
    rune = [[(0, 6), (3, 0), (6, 6)], [(0, 0), (6, 6)], [(3, 0), (3, 8)], [(0, 3), (6, 3)], [(0, 8), (6, 0)]]
    for i in range(70):
        x0, y0, sc = rnd.uniform(4, BAND_W - 14), rnd.uniform(6, BAND_H - 16), rnd.uniform(0.9, 1.4)
        a = rnd.uniform(0.05, 0.12)
        for _ in range(2):
            seg = rnd.choice(rune)
            for (ax, ay), (bx, by) in zip(seg, seg[1:]):
                steps = int(math.hypot(bx - ax, by - ay) * sc * 2) + 1
                for t in range(steps + 1):
                    f = t / steps
                    splat(px, x0 + (ax + (bx - ax) * f) * sc, y0 + (ay + (by - ay) * f) * sc, 0.35, (0.85, 0.72, 1.0), a)
    for _ in range(90):
        b = rnd.random() ** 2
        splat(px, rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H), 0.4 + b * 0.8, (0.92, 0.84, 1.0), 0.2 + 0.6 * b)
    return opaque(px)


def draw_band_forge():
    """Embers: dark at the top, a warm glow below, sparks rising."""
    rnd = random.Random(3307)
    px = gradient((0.090, 0.060, 0.045), (0.300, 0.130, 0.050))
    glows(px, rnd, [(0.45, 0.18, 0.05), (0.38, 0.12, 0.04)], 8, 0.3)
    for _ in range(160):
        x, y = rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H)
        b = rnd.random() ** 1.6
        col = rnd.choice([(1.0, 0.72, 0.35), (1.0, 0.55, 0.2), (1.0, 0.85, 0.55)])
        length = 2 + b * 7
        for t in range(int(length * 2) + 1):
            f = t / (length * 2)
            splat(px, x - f * length * 0.35, y + f * length, 0.35 + 0.4 * b * (1 - f), col, (0.25 + 0.7 * b) * (1 - f * 0.85))  # head on top, trail below: rising
    return opaque(px)


def draw_band_verdant():
    """Deep green, a dotted path winding along it, a few fireflies."""
    rnd = random.Random(4409)
    px = gradient((0.070, 0.245, 0.205), (0.040, 0.098, 0.085))
    glows(px, rnd, [(0.10, 0.32, 0.26), (0.08, 0.26, 0.24)], 7, 0.25)
    # The path: a gentle wave across the whole band, dots every few pixels.
    x = 0.0
    while x < BAND_W:
        y = 30 + 11 * math.sin(x / 150.0) + 4 * math.sin(x / 47.0 + 1.3)  # within the top 54 px the tracker shows
        splat(px, x, y, 0.9, (0.55, 0.92, 0.75), 0.55)
        x += 7.5
    for _ in range(45):
        b = rnd.random()
        fx, fy = rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H)
        splat(px, fx, fy, 2.2 + b * 1.5, (0.75, 1.0, 0.55), 0.12 + 0.1 * b)
        splat(px, fx, fy, 0.5 + b * 0.5, (0.92, 1.0, 0.75), 0.5 + 0.4 * b)
    return opaque(px)


def draw_band_classic():
    """The game's own windows: dark stone, mottled, a few gold flecks."""
    rnd = random.Random(5501)
    px = gradient((0.135, 0.120, 0.100), (0.055, 0.050, 0.045))
    glows(px, rnd, [(0.20, 0.17, 0.12), (0.10, 0.09, 0.08)], 10, 0.3)
    for row in px:
        for p in row:
            n = rnd.uniform(-0.018, 0.018)
            for c in range(3):
                p[c] = max(0.0, p[c] + n)
    for _ in range(40):
        splat(px, rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H), 0.45, (1.0, 0.82, 0.3), rnd.uniform(0.15, 0.45))
    return opaque(px)


def draw_band():
    rnd = random.Random(1117)
    px = gradient(TOP, BOTTOM)
    # A few soft glows, faint, so the sky isn't flat.
    for _ in range(7):
        cx, cy, r = rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H), rnd.uniform(60, 160)
        tint = rnd.choice([(0.16, 0.20, 0.42), (0.20, 0.16, 0.38), (0.12, 0.22, 0.40)])
        for y in range(max(0, int(cy - r)), min(BAND_H, int(cy + r) + 1)):
            for x in range(max(0, int(cx - r)), min(BAND_W, int(cx + r) + 1)):
                d = math.hypot(x - cx, y - cy) / r
                if d < 1:
                    k = 0.22 * (1 - d) ** 2
                    p = px[y][x]
                    for i in range(3):
                        p[i] += (tint[i] - p[i]) * k
    # Stars: many faint, a few bright with a soft halo.
    for i in range(420):
        x, y = rnd.uniform(0, BAND_W), rnd.uniform(0, BAND_H)
        bright = rnd.random() ** 2.2
        r = 0.45 + bright * 0.9
        halo = bright > 0.72
        col = rnd.choice([(1.0, 1.0, 1.0), (0.85, 0.90, 1.0), (1.0, 0.95, 0.85)])
        a = 0.25 + 0.75 * bright
        reach = int(r * (5 if halo else 2)) + 1
        for yy in range(max(0, int(y) - reach), min(BAND_H, int(y) + reach + 1)):
            for xx in range(max(0, int(x) - reach), min(BAND_W, int(x) + reach + 1)):
                d = math.hypot(xx + 0.5 - x, yy + 0.5 - y)
                k = max(0.0, 1 - d / (r + 0.6)) * a
                if halo:
                    k = max(k, a * 0.18 * math.exp(-d / (r * 1.6)))
                if k > 0:
                    p = px[yy][xx]
                    for c in range(3):
                        p[c] += (col[c] - p[c]) * min(1, k)
    return [[(p[0], p[1], p[2], 1.0) for p in row] for row in px]


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, (fill, cut) in sorted(ICONS.items()):
        write_tga(os.path.join(OUT, name + ".tga"), SIZE, SIZE, draw_icon(fill, cut))
    write_tga(os.path.join(OUT, "band.tga"), BAND_W, BAND_H, draw_band())  # Dusk
    write_tga(os.path.join(OUT, "band-arcane.tga"), BAND_W, BAND_H, draw_band_arcane())
    write_tga(os.path.join(OUT, "band-forge.tga"), BAND_W, BAND_H, draw_band_forge())
    write_tga(os.path.join(OUT, "band-verdant.tga"), BAND_W, BAND_H, draw_band_verdant())
    write_tga(os.path.join(OUT, "band-classic.tga"), BAND_W, BAND_H, draw_band_classic())
    print(f"{len(ICONS)} icons and 5 bands in {os.path.relpath(OUT)}")


if __name__ == "__main__":
    main()
