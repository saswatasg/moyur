#!/usr/bin/env python3
"""Moyur's mark, built from its geometry: a mor pankh, the peacock feather
Krishna wears in his crown, its eye near the tip. Writes the SVG masters next
to this file and prints the paths for Icon/icon.swift and Design.swift's
Logomark.

Construction, on a 256 grid, drawn upright and then turned 40° clockwise
about the centre:
- the vane: an egg 108 wide, round at the top (y 6) and coming to a soft
  point at the quill (y 206), with two splits cut into each side of its
  lower half, as a real feather parts there;
- the eye: a ring cut out of the vane (an egg 72 wide, y 28 to 124) and a
  pupil inside it (an egg 38 wide, y 50 to 104), the pupil gold where the
  mark has two colours;
- the quill: 8 wide, from inside the vane's point down to y 252, round-ended.
The small cut (16 to 24 px) keeps one split, opens the ring and enlarges the
pupil, so the gaps stay a whole pixel; its quill is 12 wide.

Every shape runs clockwise on screen and every hole the other way, so the
files fill with the nonzero rule, and the quill may overlap the vane.

Usage: python3 Icon/brand/make_mark.py
"""
import math
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
K = 0.5523  # a quarter circle as one cubic
# Mor pankh, Moyur's default theme: the feather's teal-green, its gold eye.
TEAL, TEAL_DARK, GOLD, GOLD_DARK = "#0b7a6e", "#3cc2a8", "#b8862c", "#d4a84b"
INK, PAPER, NIGHT = "#0e2a27", "#fafcfa", "#0a1a18"
TURN = 40


def n(v):
    s = f"{v:.2f}".rstrip("0").rstrip(".")
    return "0" if s == "-0" else s


# A path is a list of closed contours; a contour is a start point and a list
# of segments, each ("L", p) or ("C", c1, c2, p).
def contour_points(c, steps=12):
    start, segs = c
    pts, cur = [start], start
    for s in segs:
        if s[0] == "L":
            cur = s[1]
            pts.append(cur)
        else:
            _, c1, c2, p = s
            for k in range(1, steps + 1):
                t = k / steps
                u = 1 - t
                pts.append((u ** 3 * cur[0] + 3 * u * u * t * c1[0] + 3 * u * t * t * c2[0] + t ** 3 * p[0],
                            u ** 3 * cur[1] + 3 * u * u * t * c1[1] + 3 * u * t * t * c2[1] + t ** 3 * p[1]))
            cur = p
    return pts


def area(c):
    """Positive when clockwise on screen (y grows downward)."""
    p = contour_points(c)
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) / 2


def reverse(c):
    start, segs = c
    nodes = [start] + [s[-1] for s in segs]
    out, cur = [], nodes[-1]
    for i in range(len(segs) - 1, -1, -1):
        s, prev = segs[i], nodes[i]
        out.append(("L", prev) if s[0] == "L" else ("C", s[2], s[1], prev))
    return (cur, out)


def oriented(c, hole=False):
    return reverse(c) if (area(c) < 0) != hole else c


def mapped(c, f):
    start, segs = c
    return (f(start), [(s[0],) + tuple(f(p) for p in s[1:]) for s in segs])


def d_of(contours):
    d = ""
    for start, segs in contours:
        d += f"M{n(start[0])} {n(start[1])}"
        for s in segs:
            d += ("L" if s[0] == "L" else "C") + " ".join(f"{n(x)} {n(y)}" for x, y in s[1:])
        d += "Z"
    return d


def egg(cx, yt, yb, rx, top_ry, tip=0.38):
    ym, dr = yt + top_ry, yb - yt - top_ry
    return ((cx, yb), [
        ("C", (cx + tip * rx, yb - .18 * dr), (cx + rx, ym + .55 * dr), (cx + rx, ym)),
        ("C", (cx + rx, ym - K * top_ry), (cx + K * rx, yt), (cx, yt)),
        ("C", (cx - K * rx, yt), (cx - rx, ym - K * top_ry), (cx - rx, ym)),
        ("C", (cx - rx, ym + .55 * dr), (cx - tip * rx, yb - .18 * dr), (cx, yb))])


def arc(cx, cy, r, a0, a1):
    """Cubics along a circle from angle a0 to a1 (degrees, y down), at most 90° each."""
    segs, steps = [], max(1, math.ceil(abs(a1 - a0) / 90 - 1e-9))
    for i in range(steps):
        s = math.radians(a0 + (a1 - a0) * i / steps)
        e = math.radians(a0 + (a1 - a0) * (i + 1) / steps)
        k = 4 / 3 * math.tan((e - s) / 4) * r
        p0 = (cx + r * math.cos(s), cy + r * math.sin(s))
        p3 = (cx + r * math.cos(e), cy + r * math.sin(e))
        segs.append(("C", (p0[0] - k * math.sin(s), p0[1] + k * math.cos(s)),
                     (p3[0] + k * math.sin(e), p3[1] - k * math.cos(e)), p3))
    return segs


def pt(cx, cy, r, a):
    return (cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a)))


def capsule(x, y0, y1, w):
    """A vertical stroke from y0 down to y1, w wide, its lower end round."""
    r = w / 2
    return ((x - r, y0), [("L", (x + r, y0)), ("L", (x + r, y1 - r))] + arc(x, y1 - r, r, 0, 180) + [("L", (x - r, y0))])


def cubic_pts(p0, p1, p2, p3, steps=40):
    return [((1 - t) ** 3 * p0[0] + 3 * (1 - t) ** 2 * t * p1[0] + 3 * (1 - t) * t * t * p2[0] + t ** 3 * p3[0],
             (1 - t) ** 3 * p0[1] + 3 * (1 - t) ** 2 * t * p1[1] + 3 * (1 - t) * t * t * p2[1] + t ** 3 * p3[1])
            for t in (k / steps for k in range(steps))]


def vane(cx, yt, yb, rx, top_ry, tip, cuts, depth, gap):
    """The vane's outline with splits cut in from each edge, their points
    running in and down toward the quill. The right edge is monotonic in y,
    so each cut is found by height; the left is its mirror."""
    ym, dr = yt + top_ry, yb - yt - top_ry
    right = (cubic_pts((cx, yb), (cx + tip * rx, yb - .18 * dr), (cx + rx, ym + .55 * dr), (cx + rx, ym))
             + cubic_pts((cx + rx, ym), (cx + rx, ym - K * top_ry), (cx + K * rx, yt), (cx, yt)) + [(cx, yt)])

    def x_at(y):
        for (x0, y0), (x1, y1) in zip(right, right[1:]):
            if (y0 - y) * (y1 - y) <= 0 and y0 != y1:
                return x0 + (x1 - x0) * (y - y0) / (y1 - y0)

    out = []
    for cy in sorted(cuts, reverse=True):
        lo, up = cy + gap, cy
        out += [q for q in right if q[1] > lo and (not out or q[1] < out[-1][1])]
        out += [(x_at(lo), lo), (x_at(up) - depth, up + depth * 0.75), (x_at(up), up)]
    out += [q for q in right if q[1] < out[-1][1]]
    left = [(2 * cx - x, y) for x, y in out]
    pts = out + left[::-1][1:-1]
    return (pts[0], [("L", q) for q in pts[1:]] + [("L", pts[0])])


def turn(deg, about=(128, 128), dx=0.0, dy=0.0):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)

    def f(p):
        x, y = p[0] - about[0], p[1] - about[1]
        return (about[0] + x * ca - y * sa + dx, about[1] + x * sa + y * ca + dy)
    return f


def feather(small=False):
    """(the feather with its eye cut out, the pupil), each a list of contours."""
    if small:
        body = vane(128, 6, 206, 58, 62, 0.30, (150,), 30, 16)
        ring = egg(128, 32, 118, 30, 34)
        pupil = egg(128, 52, 102, 21, 23, tip=0.5)
        quill = capsule(128, 190, 252, 12)
    else:
        body = vane(128, 6, 206, 54, 62, 0.30, (132, 164), 28, 13)
        ring = egg(128, 28, 124, 36, 40)
        pupil = egg(128, 50, 104, 19, 21, tip=0.5)
        quill = capsule(128, 194, 252, 8)
    return [oriented(body), oriented(quill), oriented(ring, hole=True)], [oriented(pupil)]


def placed(small=False):
    """Turned, then centred on the 256 canvas: the bounding box's middle a
    touch above the canvas's, where the eye reads the middle to be."""
    feather_, eye = feather(small)
    f = turn(TURN)
    feather_ = [mapped(c, f) for c in feather_]
    eye = [mapped(c, f) for c in eye]
    xs = [p[0] for c in feather_ for p in contour_points(c)]
    ys = [p[1] for c in feather_ for p in contour_points(c)]
    dx, dy = 128 - (min(xs) + max(xs)) / 2, 126 - (min(ys) + max(ys)) / 2
    g = lambda p: (p[0] + dx, p[1] + dy)
    return [mapped(c, g) for c in feather_], [mapped(c, g) for c in eye]


# The wordmark: moyur in a geometric lowercase drawn to go with the mark,
# its strokes 24 wide, x-height 120, the bowls true circles.
W, XH = 24, 120


def ring_arc(cx, cy, R, a0, a1):
    """A band of the ring R..R-W from a0 to a1, clockwise on screen."""
    r = R - W
    return (pt(cx, cy, R, a0), arc(cx, cy, R, a0, a1) + [("L", pt(cx, cy, r, a1))] + arc(cx, cy, r, a1, a0)
            + [("L", pt(cx, cy, R, a0))])


def rect(x0, y0, x1, y1):
    return ((x0, y0), [("L", (x1, y0)), ("L", (x1, y1)), ("L", (x0, y1)), ("L", (x0, y0))])


def word(x, base):
    top = base - XH
    out = []
    # m: three stems under two arches, sharing the middle stem.
    R = 48
    c1, c2 = x + R, x + 3 * R - W
    out += [ring_arc(c1, top + R, R, 180, 360), ring_arc(c2, top + R, R, 180, 360)]
    out += [rect(x, top + R, x + W, base), rect(c1 + R - W, top + R, c1 + R, base), rect(c2 + R - W, top + R, c2 + R, base)]
    x = c2 + R + 18
    # o: a ring.
    Ro = 61
    cx = x + Ro
    out += [ring_arc(cx, base - XH / 2, Ro, 0, 180), ring_arc(cx, base - XH / 2, Ro, 180, 360)]
    x = cx + Ro + 16
    # y: a u whose right stem runs on below the line, turns a quarter and
    # ends level, pointing back under the word.
    Ru = 50
    cx = x + Ru
    hook = 40
    out += [rect(x, top, x + W, base - Ru), ring_arc(cx, base - Ru, Ru, 0, 180), rect(x + 2 * Ru - W, top, x + 2 * Ru, base + 14)]
    out += [ring_arc(x + 2 * Ru - hook, base + 14, hook, 0, 90),
            rect(x + 2 * Ru - hook - 22, base + 14 + hook - W, x + 2 * Ru - hook, base + 14 + hook)]
    x = x + 2 * Ru + 18
    # u: the same u, its right stem standing on the line.
    cx = x + Ru
    out += [rect(x, top, x + W, base - Ru), ring_arc(cx, base - Ru, Ru, 0, 180), rect(x + 2 * Ru - W, top, x + 2 * Ru, base)]
    x = x + 2 * Ru + 18
    # r: a stem and a shoulder, a quarter of the m's arch.
    out += [rect(x, top + R, x + W, base), ring_arc(x + R, top + R, R, 180, 290)]
    right = x + R + R * math.cos(math.radians(290))
    return [oriented(c) for c in out], max(right, x + R)


def svg(paths, title, w=256, h=256, bg=None):
    body = "".join(f'<path fill="{fill}" d="{d}"/>' for d, fill in paths)
    ground = f'<rect width="{w}" height="{h}" fill="{bg}"/>' if bg else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" '
            f'aria-labelledby="t"><title id="t">{title}</title>{ground}{body}</svg>\n')


def main():
    f, e = placed()
    fs, es = placed(small=True)
    F, E, FS, ES = d_of(f), d_of(e), d_of(fs), d_of(es)
    files = {
        "moyur-mark.svg": svg([(F, TEAL), (E, GOLD)], "Moyur"),
        "moyur-mark-small.svg": svg([(FS, TEAL), (ES, GOLD)], "Moyur"),
        "moyur-mark-ink.svg": svg([(F + E, INK)], "Moyur"),
        "moyur-mark-black.svg": svg([(F + E, "#000000")], "Moyur"),
        "moyur-mark-white.svg": svg([(F + E, "#ffffff")], "Moyur"),
        "moyur-mark-on-dark.svg": svg([(F, TEAL_DARK), (E, GOLD_DARK)], "Moyur", bg=NIGHT),
    }
    # The lockup: the mark, then the word, its x-height level with the eye.
    base = 176
    letters, right = word(268, base)
    L = d_of(letters)
    width = math.ceil(right + 24)
    files["moyur-lockup.svg"] = svg([(F, TEAL), (E, GOLD), (L, INK)], "Moyur", w=width)
    files["moyur-lockup-ink.svg"] = svg([(F + E + L, INK)], "Moyur", w=width)
    files["moyur-lockup-white.svg"] = svg([(F + E + L, "#ffffff")], "Moyur", w=width)
    # For a website: the icon as the app has it, a favicon that follows the
    # visitor's light or dark, and a maskable one with room round the mark.
    plate = f'<rect width="256" height="256" rx="57.27" fill="{TEAL}"/>'
    inset = '<g transform="translate(25.6 25.6) scale(0.8)">'
    files["web/moyur-app-icon.svg"] = (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256"><title>Moyur</title>'
        f'{plate}{inset}<path fill="{PAPER}" d="{FS}"/><path fill="{GOLD_DARK}" d="{ES}"/></g></svg>\n')
    files["web/moyur-maskable.svg"] = (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256"><title>Moyur</title>'
        f'<rect width="256" height="256" fill="{TEAL}"/><g transform="translate(51.2 51.2) scale(0.6)">'
        f'<path fill="{PAPER}" d="{F}"/><path fill="{GOLD_DARK}" d="{E}"/></g></svg>\n')
    files["web/moyur-favicon.svg"] = (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256"><title>Moyur</title>'
        f'<style>.f{{fill:{TEAL}}}.e{{fill:{GOLD}}}@media (prefers-color-scheme:dark){{.f{{fill:{TEAL_DARK}}}.e{{fill:{GOLD_DARK}}}}}</style>'
        f'<path class="f" d="{FS}"/><path class="e" d="{ES}"/></svg>\n')
    files["web/moyur-square.svg"] = svg([(F, TEAL), (E, GOLD)], "Moyur", bg=PAPER)
    for name, text in files.items():
        (HERE / name).write_text(text)
    print("wrote", ", ".join(files))
    print("\nfeatherData (Icon/icon.swift, Design.swift):\n" + F)
    print("\neyeData:\n" + E)
    print("\nsmallFeatherData:\n" + FS)
    print("\nsmallEyeData:\n" + ES)


if __name__ == "__main__":
    main()
