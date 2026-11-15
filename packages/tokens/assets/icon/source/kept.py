"""CreativeVault icon, "Kept card": a card with depth and a bookmark tucked in its top edge.

The glyph is one flattened compound path (nonzero fill), so it works as a single
Icon Composer layer and in tinted mode: no white fills hide anything.

python3 -I kept.py <out dir> <variant>   (variant names in VARIANTS)
"""
import json
import math
import os
import sys

SMOOTH = 0.6


def f(v):
    s = f"{v:.2f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


# ------------------------------------------------------------ continuous corner rects
def _corner_params(r, s, w, h):
    r = min(r, w / 2, h / 2)
    p = min((1 + s) * r, min(w, h) / 2)
    arc = 90 * (1 - s)
    L = math.sin(math.radians(arc / 2)) * r * math.sqrt(2)
    alpha = (90 - arc) / 2
    p34 = r * math.tan(math.radians(alpha / 2))
    beta = 45 * s
    c = p34 * math.cos(math.radians(beta))
    d = c * math.tan(math.radians(beta))
    b = (p - L - c - d) / 3
    a = 2 * b
    return r, p, a, b, c, d, L


def _cubic(p0, c1, c2, p1, n):
    out = []
    for i in range(1, n + 1):
        t = i / n
        mt = 1 - t
        out.append((
            mt ** 3 * p0[0] + 3 * mt * mt * t * c1[0] + 3 * mt * t * t * c2[0] + t ** 3 * p1[0],
            mt ** 3 * p0[1] + 3 * mt * mt * t * c1[1] + 3 * mt * t * t * c2[1] + t ** 3 * p1[1],
        ))
    return out


def squircle_poly(x, y, w, h, r, s=SMOOTH, n=10):
    """Clockwise (screen) polygon of a continuous corner rounded rect."""
    r, p, a, b, c, d, L = _corner_params(r, s, w, h)
    # top right corner, relative to the corner point, from (-p, 0) to (0, p)
    P0 = (-p, 0)
    P1 = (P0[0] + a + b + c, d)
    local = [P0] + _cubic(P0, (P0[0] + a, 0), (P0[0] + a + b, 0), P1, n)
    cx, cy = -r, r
    a0 = math.atan2(P1[1] - cy, P1[0] - cx)
    P2 = (P1[0] + L, P1[1] + L)
    a1 = math.atan2(P2[1] - cy, P2[0] - cx)
    for i in range(1, n + 1):
        t = a0 + (a1 - a0) * i / n
        local.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    P3 = (P2[0] + d, P2[1] + a + b + c)
    local += _cubic(P2, (P2[0] + d, P2[1] + c), (P2[0] + d, P2[1] + b + c), P3, n)
    rots = [lambda u, v: (u, v), lambda u, v: (-v, u), lambda u, v: (-u, -v), lambda u, v: (v, -u)]
    corners = [(x + w, y), (x + w, y + h), (x, y + h), (x, y)]
    pts = []
    for (ox, oy), rot in zip(corners, rots):
        for u, v in local:
            du, dv = rot(u, v)
            pts.append((ox + du, oy + dv))
    return pts


def squircle_path(x, y, w, h, r, s=SMOOTH):
    """The same shape as an exact path (for the tile)."""
    r, p, a, b, c, d, L = _corner_params(r, s, w, h)
    A, AB, ABC, BC, C, D, Lf, R = f(a), f(a + b), f(a + b + c), f(b + c), f(c), f(d), f(L), f(r)
    return (
        f"M{f(x + w - p)} {f(y)}"
        f"c{A} 0 {AB} 0 {ABC} {D}a{R} {R} 0 0 1 {Lf} {Lf}c{D} {C} {D} {BC} {D} {ABC}"
        f"L{f(x + w)} {f(y + h - p)}"
        f"c0 {A} 0 {AB} -{D} {ABC}a{R} {R} 0 0 1 -{Lf} {Lf}c-{C} {D} -{BC} {D} -{ABC} {D}"
        f"L{f(x + p)} {f(y + h)}"
        f"c-{A} 0 -{AB} 0 -{ABC} -{D}a{R} {R} 0 0 1 -{Lf} -{Lf}c-{D} -{C} -{D} -{BC} -{D} -{ABC}"
        f"L{f(x)} {f(y + p)}"
        f"c0 -{A} 0 -{AB} {D} -{ABC}a{R} {R} 0 0 1 {Lf} -{Lf}c{C} -{D} {BC} -{D} {ABC} -{D}Z"
    )


def hull(points):
    pts = sorted(set((round(px, 3), round(py, 3)) for px, py in points))

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for q in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], q) <= 0:
            lower.pop()
        lower.append(q)
    for q in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], q) <= 0:
            upper.pop()
        upper.append(q)
    h = lower[:-1] + upper[:-1]
    # monotone chain gives counter clockwise in y up axes, which is clockwise on screen? check area
    area = sum(h[i][0] * h[(i + 1) % len(h)][1] - h[(i + 1) % len(h)][0] * h[i][1] for i in range(len(h)))
    return h if area > 0 else h[::-1]  # positive shoelace area = clockwise on screen (y down)


def inside_convex(pt, poly):
    """poly is clockwise on screen (y down)."""
    n = len(poly)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]
        if (b[0] - a[0]) * (pt[1] - a[1]) - (b[1] - a[1]) * (pt[0] - a[0]) < 0:
            return False
    return True


def crescent(back, front):
    """back minus front, both convex and clockwise; the part of back that front does not cover."""
    out_flags = [not inside_convex(q, front) for q in back]
    n = len(back)
    start = next(i for i in range(n) if out_flags[i] and not out_flags[i - 1])
    run_b = []
    i = start
    while out_flags[i % n]:
        run_b.append(back[i % n]); i += 1
    in_flags = [inside_convex(q, back) for q in front]
    m = len(front)
    s2 = next(j for j in range(m) if in_flags[j] and not in_flags[j - 1])
    run_f = []
    j = s2
    while in_flags[j % m]:
        run_f.append(front[j % m]); j += 1
    poly = run_b + run_f[::-1]
    area = sum(poly[k][0] * poly[(k + 1) % len(poly)][1] - poly[(k + 1) % len(poly)][0] * poly[k][1] for k in range(len(poly)))
    return poly if area > 0 else poly[::-1]


def poly_d(pts, prec=1):
    fmt = (lambda v: f"{v:.{prec}f}".rstrip("0").rstrip("."))
    out = f"M{fmt(pts[0][0])} {fmt(pts[0][1])}"
    for px, py in pts[1:]:
        out += f"L{fmt(px)} {fmt(py)}"
    return out + "Z"


def rounded_poly(pts, radii):
    n = len(pts)
    segs = []
    for i in range(n):
        p0, p1, p2 = pts[i - 1], pts[i], pts[(i + 1) % n]
        v1 = (p0[0] - p1[0], p0[1] - p1[1]); v2 = (p2[0] - p1[0], p2[1] - p1[1])
        l1 = math.hypot(*v1); l2 = math.hypot(*v2)
        u1 = (v1[0] / l1, v1[1] / l1); u2 = (v2[0] / l2, v2[1] / l2)
        ang = math.acos(max(-1, min(1, u1[0] * u2[0] + u1[1] * u2[1])))
        r = radii[i]
        t = min(r / math.tan(ang / 2) if r > 0 else 0, l1 / 2, l2 / 2)
        re = t * math.tan(ang / 2)
        a = (p1[0] + u1[0] * t, p1[1] + u1[1] * t); b = (p1[0] + u2[0] * t, p1[1] + u2[1] * t)
        cross = (-u1[0]) * u2[1] - (-u1[1]) * u2[0]
        segs.append((a, b, re, 1 if cross > 0 else 0))
    d = f"M{f(segs[0][0][0])} {f(segs[0][0][1])}"
    for i, (a, b, r, sw) in enumerate(segs):
        if i:
            d += f"L{f(a[0])} {f(a[1])}"
        d += f"A{f(r)} {f(r)} 0 0 {sw} {f(b[0])} {f(b[1])}" if r > 0.01 else f"L{f(b[0])} {f(b[1])}"
    return d + "Z"


def rect_d(x, y, w, h, ccw=False):
    pts = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
    return poly_d(pts[::-1] if ccw else pts, 2)


# ------------------------------------------------------------ glyph
def glyph(v):
    """Returns the compound path d of the glyph for parameters v (1024 canvas units)."""
    w, h, r, S = v["w"], v["h"], v["r"], v["stroke"]
    dx, dy = v["depth"]
    # centre the whole block (card plus depth) on the canvas, then nudge
    x = v.get("cx", 512) - (w + dx) / 2
    y = v.get("cy", 512) - (h + dy) / 2 + v.get("ribbon_out", 0) / 2
    outer = squircle_poly(x - S / 2, y - S / 2, w + S, h + S, r + S / 2)
    inner = squircle_poly(x + S / 2, y + S / 2, w - S, h - S, max(r - S / 2, 4))[::-1]
    if v.get("mode", "stack") == "hull":
        moved = [(px + dx, py + dy) for px, py in outer]
        d = poly_d(hull(outer + moved)) + poly_d(inner)
    else:
        # the back card shows where it is not covered by the front card: a crescent.
        # It is cut along the stroke's centre line, so it overlaps the stroke and leaves no seam.
        back = squircle_poly(x - S / 2 + dx, y - S / 2 + dy, w + S, h + S, r + S / 2, n=24)
        mid = squircle_poly(x, y, w, h, r, n=24)
        d = poly_d(outer) + poly_d(inner) + poly_d(crescent(back, mid))
    rw, rl, notch = v["ribbon_w"], v["ribbon_len"], v["notch"]
    rx = x + w * v["ribbon_at"] - rw / 2
    top = y - S / 2 - v.get("ribbon_out", 0)
    bottom = y + rl
    rr = v.get("ribbon_r", 10)
    pts = [(rx, top), (rx + rw, top), (rx + rw, bottom), (rx + rw / 2, bottom - notch), (rx, bottom)]
    d += rounded_poly(pts, [rr if v.get("ribbon_out", 0) else 0, rr if v.get("ribbon_out", 0) else 0, rr, rr * 0.6, rr])
    slot = v.get("slot", 0)
    if slot:
        # cut a slot through the top stroke on each side of the ribbon (counter clockwise rects)
        band_top, band_h = y - S / 2 - 1, S + 2
        d += rect_d(rx - slot, band_top, slot, band_h, ccw=True)
        d += rect_d(rx + rw, band_top, slot, band_h, ccw=True)
    return d


TILE = dict(x=100, y=100, size=824, r=185.4)


def full_icon(v, mode, shadow=True, title="CreativeVault"):
    paper, ink = ("#FFFFFF", "#000000") if mode == "light" else ("#000000", "#FFFFFF")
    edge = "#000000" if mode == "light" else "#FFFFFF"
    edge_op = "0.10" if mode == "light" else "0.18"
    body = squircle_path(TILE["x"], TILE["y"], TILE["size"], TILE["size"], TILE["r"])
    filt = (
        '<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">'
        '<feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000000" flood-opacity="0.3"/></filter>'
    )
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        f"  <title>{title}</title>\n"
        f"  <defs>{filt}</defs>\n"
        f'  <path id="tile" d="{body}" fill="{paper}"' + (' filter="url(#shadow)"' if shadow else "") + "/>\n"
        f'  <path id="glyph" d="{glyph(v)}" fill="{ink}"/>\n'
        f'  <path id="edge" d="{body}" fill="none" stroke="{edge}" stroke-opacity="{edge_op}" stroke-width="2"/>\n'
        "</svg>\n"
    )


def glyph_only(v, colour="#000000"):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        "  <title>CreativeVault glyph</title>\n"
        f'  <path d="{glyph(v)}" fill="{colour}"/>\n'
        "</svg>\n"
    )


BASE = dict(w=372, h=468, r=84, stroke=60, depth=(40, 46), ribbon_w=100, ribbon_len=196, notch=46,
            ribbon_at=0.66, ribbon_out=0, ribbon_r=12)

VARIANTS = {
    "a3-stack": dict(BASE, w=360, h=456, r=80, depth=(48, 52), ribbon_at=0.62),
    "a4-stack-deep": dict(BASE, w=356, h=450, r=80, depth=(56, 60), ribbon_at=0.62, ribbon_w=104),
    "k1-flush": dict(BASE),
    "k2-out": dict(BASE, ribbon_out=48),
    "k3-out-slot": dict(BASE, ribbon_out=48, slot=18),
    "k4-down": dict(BASE, ribbon_out=48, depth=(0, 56)),
    "k5-centre": dict(BASE, ribbon_out=48, ribbon_at=0.5),
}

if __name__ == "__main__":
    out = sys.argv[1]
    names = sys.argv[2:] or list(VARIANTS)
    os.makedirs(out, exist_ok=True)
    for name in names:
        v = VARIANTS[name]
        for mode in ("light", "dark"):
            with open(os.path.join(out, f"concept-{name}-{mode}.svg"), "w") as fh:
                fh.write(full_icon(v, mode, title=f"CreativeVault icon concept {name} {mode}"))
    print("ok")
