"""Writes the final CreativeVault icon files ("Kept card") into NOTES/icon.

python3 final.py <NOTES/icon dir>
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kept import squircle_poly, squircle_path, crescent, poly_d, rounded_poly  # noqa: E402

OUT = sys.argv[1]


def glyph_d(ox, oy, ow, oh, ro, S, dx, dy, rib_cx, rib_w, rib_bottom, notch, rib_r, n=24, prec=1, sm=0.6):
    """Compound path, nonzero fill. (ox, oy, ow, oh) is the front card's OUTER edge, ro its outer radius.

    Front card ring (outer clockwise, inner counter clockwise), the back card (same card moved by
    dx, dy) where the front card does not cover it, and the ribbon from the top outer edge down to
    rib_bottom with a notch. Nothing is filled white, so the glyph works alone (tinted, clear).
    """
    ri = max(ro - S, 0.5)
    outer = squircle_poly(ox, oy, ow, oh, ro, sm, n=n)
    inner = squircle_poly(ox + S, oy + S, ow - 2 * S, oh - 2 * S, ri, sm, n=n)[::-1]
    back = squircle_poly(ox + dx, oy + dy, ow, oh, ro, sm, n=n)
    mid = squircle_poly(ox + S / 2, oy + S / 2, ow - S, oh - S, max(ro - S / 2, 0.5), sm, n=n)
    d = poly_d(outer, prec) + poly_d(inner, prec) + poly_d(crescent(back, mid), prec)
    rx = rib_cx - rib_w / 2
    pts = [(rx, oy), (rx + rib_w, oy), (rx + rib_w, rib_bottom), (rib_cx, rib_bottom - notch), (rx, rib_bottom)]
    d += rounded_poly(pts, [0, 0, rib_r, rib_r * 0.6, rib_r])
    return d


# ---------------------------------------------------------------- the 1024 master
# Front card outer edge 420 x 516, outer radius 110, stroke 60, back card offset 48 right 52 down.
# Block (card plus back card) 468 x 568, centred on the canvas.
M = dict(ow=420, oh=516, ro=110, S=60, dx=48, dy=52, rib_w=108, rib_len=250, notch=52, rib_r=12, rib_at=0.62)
M["ox"] = 512 - (M["ow"] + M["dx"]) / 2
M["oy"] = 512 - (M["oh"] + M["dy"]) / 2


def master_d(scale=1.0, tx=0.0, ty=0.0, prec=1):
    s = scale
    ox, oy = M["ox"] * s + tx, M["oy"] * s + ty
    return glyph_d(ox, oy, M["ow"] * s, M["oh"] * s, M["ro"] * s, M["S"] * s, M["dx"] * s, M["dy"] * s,
                   ox + M["ow"] * s * M["rib_at"], M["rib_w"] * s, oy + M["rib_len"] * s, M["notch"] * s, M["rib_r"] * s,
                   prec=prec)


INK = {"light": ("#FFFFFF", "#000000"), "dark": ("#000000", "#FFFFFF")}
EDGE = {"light": ("#000000", 0.10), "dark": ("#FFFFFF", 0.18)}


def wrap(size, body, title, desc=""):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">\n'
        f"  <title>{title}</title>\n" + (f"  <desc>{desc}</desc>\n" if desc else "") + body + "</svg>\n"
    )


def tile_icon(size, body_x, body_w, body_r, glyph, mode, shadow, edge_w, title, desc="", edge_op=None):
    paper, ink = INK[mode]
    ec, eo = EDGE[mode]
    eo = edge_op if edge_op is not None else eo
    body = squircle_path(body_x, body_x, body_w, body_w, body_r)
    out = ""
    if shadow:
        dy, blur, op = shadow
        out += (f'  <defs><filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">'
                f'<feDropShadow dx="0" dy="{dy}" stdDeviation="{blur}" flood-color="#000000" flood-opacity="{op}"/></filter></defs>\n')
    out += f'  <path d="{body}" fill="{paper}"' + (' filter="url(#shadow)"' if shadow else "") + "/>\n"
    out += f'  <path d="{glyph}" fill="{ink}"/>\n'
    # the edge sits inside the tile: inset by half its width
    inset = edge_w / 2
    edge = squircle_path(body_x + inset, body_x + inset, body_w - edge_w, body_w - edge_w, body_r - inset)
    out += f'  <path d="{edge}" fill="none" stroke="{ec}" stroke-opacity="{eo}" stroke-width="{edge_w}"/>\n'
    return wrap(size, out, title, desc)


def write(rel, text):
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(text)


DESC = "Kept card: a save with a second save behind it and a bookmark in its top edge. Apple macOS grid: 824 px body, 185.4 px continuous corners."
for mode in ("light", "dark"):
    write(f"icon-{mode}.svg", tile_icon(1024, 100, 824, 185.4, master_d(), mode, (10, 10, 0.3), 2,
                                        f"CreativeVault app icon, {mode}", DESC))
    # flat tile, no shadow, no margin: for in page marks (landing, OG image) at 20 px and up
    s = 1024 / 824
    write(f"icon-flat-{mode}.svg", tile_icon(1024, 0, 1024, 185.4 * s, master_d(s, -100 * s, -100 * s), mode, None, 2 * s,
                                             f"CreativeVault icon, flat tile, {mode}"))

write("icon-glyph.svg", wrap(1024, f'  <path d="{master_d()}" fill="#000000"/>\n', "CreativeVault glyph",
                             "Glyph alone on the old macOS grid (824 px tile at 100). Reference only: Icon Composer takes icon-glyph-flat.svg."))
# Icon Composer: the 1024 canvas IS the tile (the system masks it edge to edge), so the glyph is
# scaled by 1024/824 and moved by -100 * 1024/824, the same transform as icon-flat. Card left edge at 21.6 percent.
s = 1024 / 824
write("icon-glyph-flat.svg", wrap(1024, f'  <path d="{master_d(s, -100 * s, -100 * s)}" fill="#000000"/>\n', "CreativeVault glyph, full tile",
                                  "Glyph alone on a canvas that is the whole tile: the Icon Composer layer. Import at 100 percent, offset 0."))


# ---------------------------------------------------------------- pixel tuned small sizes
def small(size, body_x, body_w, body_r, g, shadow, edge_w, name, title, edge_op=None):
    for mode in ("light", "dark"):
        write(name.format(mode=mode), tile_icon(size, body_x, body_w, body_r, g, mode, shadow, edge_w, title.format(mode=mode), edge_op=edge_op))


# 32 px (icon_32x32 and icon_16x16@2x): body 26 at 3, stroke 2, back card 2 right 2 down
G32 = glyph_d(9, 7, 13, 16, 3.6, 2, 2, 2, rib_cx=17, rib_w=3, rib_bottom=14.5, notch=1.5, rib_r=0.4, n=12, prec=2)
small(32, 3, 26, 5.85, G32, (0.5, 0.5, 0.3), 0.5, "icon-32-{mode}.svg", "CreativeVault icon, 32 px, {mode}")
# 16 px (icon_16x16): body 14 at 1, stroke 1, back card 1 right 1 down
G16 = glyph_d(4, 3, 7, 9, 1.5, 1, 1, 1, rib_cx=8, rib_w=2, rib_bottom=7, notch=0.75, rib_r=0.1, n=8, prec=2, sm=0)
small(16, 1, 14, 3.15, G16, None, 0.5, "icon-16-{mode}.svg", "CreativeVault icon, 16 px, {mode}")

# ---------------------------------------------------------------- web
# favicon: full bleed light tile on a 32 grid, stroke 2, back card 2, for app/icon.svg
GFAV = glyph_d(8, 6, 15, 18, 4, 2, 2, 2, rib_cx=17.5, rib_w=4, rib_bottom=14.5, notch=2, rib_r=0.5, n=12, prec=2)
write("web/icon.svg", tile_icon(32, 0, 32, 7.2, GFAV, "light", None, 1, "CreativeVault", edge_op=0.14))
# apple-icon: 180 square, no corners (iOS masks it), no shadow; glyph at 60 percent like the 1024 master
s = 180 / 824
write("web/apple-icon.svg", wrap(180,
      f'  <rect width="180" height="180" fill="#FFFFFF"/>\n  <path d="{master_d(s, -100 * s, -100 * s, prec=2)}" fill="#000000"/>\n',
      "CreativeVault"))

# ---------------------------------------------------------------- Chrome extension
# 16 and 32: the pixel tuned Mac sizes, no shadow, a stronger edge so the white tile holds on a white toolbar
write("extension/icon-16.svg", tile_icon(16, 1, 14, 3.15, G16, "light", None, 1, "CreativeVault", edge_op=0.22))
write("extension/icon-32.svg", tile_icon(32, 1, 30, 6.75, glyph_d(8, 6, 15, 18, 4, 2, 2, 2, rib_cx=17.5, rib_w=4, rib_bottom=14.5, notch=2, rib_r=0.5, n=12, prec=2),
                                         "light", None, 1, "CreativeVault", edge_op=0.22))
# 48 (extensions page) and 128 (Web Store: 96 px art inside 16 px of transparent margin), from the master
for size, art in ((48, 40), (128, 96)):
    s = art / 824
    m = (size - art) / 2
    write(f"extension/icon-{size}.svg", tile_icon(size, m, art, 185.4 * s, master_d(s, m - 100 * s, m - 100 * s, prec=2), "light",
                                                  None, max(1, 2 * s), "CreativeVault", edge_op=0.14))

# ---------------------------------------------------------------- compact form, for code (SwiftUI, React, the extension UI)
# Three shapes on the tile, in tile units (824), painted in order: the back card, the front card
# (tile colour fill and its ink stroke, both centred on the stroke's centre line), the ribbon.
# Circular card corners; at 80 px and below that is within a pixel of the master's continuous corners.
# The ribbon keeps the master's rounded foot (rib_r) and notch (0.6 rib_r).
def ribbon_compact_d():
    ox, oy = M["ox"] - 100, M["oy"] - 100
    cx = ox + M["ow"] * M["rib_at"]
    rx0, rx1 = cx - M["rib_w"] / 2, cx + M["rib_w"] / 2
    bot = oy + M["rib_len"]
    pts = [(rx0, oy), (rx1, oy), (rx1, bot), (cx, bot - M["notch"]), (rx0, bot)]
    d = rounded_poly(pts, [0, 0, M["rib_r"], M["rib_r"] * 0.6, M["rib_r"]])
    # rounded_poly repeats the point of a corner with no radius: drop a line to where the path already is
    out, last = [], None
    for cmd, args in re.findall(r"([MLAZ])([^MLAZ]*)", d):
        end = tuple(args.split()[-2:]) if cmd != "Z" else last
        if cmd == "L" and end == last:
            continue
        out.append(cmd + args)
        last = end
    return "".join(out)


def compact(size_attr, paper, ink, edge_op, title=None):
    ox, oy = M["ox"] - 100, M["oy"] - 100
    S = M["S"]
    g = lambda v: f"{v:g}"
    edge = (f'  <rect x="0.5" y="0.5" width="823" height="823" rx="185" fill="none" stroke="{ink}" stroke-opacity="{edge_op}"/>\n'
            if edge_op else "")
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size_attr}" height="{size_attr}" viewBox="0 0 824 824">\n'
        + (f"  <title>{title}</title>\n" if title else "")
        + f'  <rect width="824" height="824" rx="185.4" fill="{paper}"/>\n'
        f'  <rect x="{g(ox + M["dx"])}" y="{g(oy + M["dy"])}" width="{M["ow"]}" height="{M["oh"]}" rx="{M["ro"]}" fill="{ink}"/>\n'
        # the front card: paper only up to the stroke's centre line, so no paper edge can show as a
        # light seam between the stroke and the back card (anti aliasing of two shapes with one outline)
        f'  <rect x="{g(ox + S / 2)}" y="{g(oy + S / 2)}" width="{M["ow"] - S}" height="{M["oh"] - S}" rx="{g(M["ro"] - S / 2)}" fill="{paper}" stroke="{ink}" stroke-width="{S}"/>\n'
        f'  <path d="{ribbon_compact_d()}" fill="{ink}"/>\n'
        + edge + "</svg>\n"
    )


write("icon-compact.svg", compact(824, "#FFFFFF", "#000000", EDGE["light"][1], "CreativeVault icon, compact form for code"))
# No <title>: the file is injected with innerHTML, and a title would show as a tooltip next to the h1.
write("extension/app-icon.svg", compact(26, "#FFFFFF", "#000000", EDGE["light"][1]))

# ---------------------------------------------------------------- numbers for SwiftUI and React (fractions of the tile)
# Every key except master_1024 has the name of its AppIconGeometry constant, so the Mac test decodes it as it is.
B = 824
frac = {
    "tileCornerRadius": round(185.4 / B, 4),
    "card": {"x": round((M["ox"] - 100) / B, 4), "y": round((M["oy"] - 100) / B, 4), "width": round(M["ow"] / B, 4),
             "height": round(M["oh"] / B, 4)},
    "cardCornerRadius": round(M["ro"] / B, 4),
    "stroke": round(M["S"] / B, 4),
    "backOffset": {"width": round(M["dx"] / B, 4), "height": round(M["dy"] / B, 4)},
    "ribbonCentreX": round((M["ox"] - 100 + M["ow"] * M["rib_at"]) / B, 4),
    "ribbonWidth": round(M["rib_w"] / B, 4),
    "ribbonLength": round(M["rib_len"] / B, 4),
    "ribbonNotch": round(M["notch"] / B, 4),
    "ribbonCornerRadius": round(M["rib_r"] / B, 4),
    "ribbonNotchRadius": round(M["rib_r"] * 0.6 / B, 4),
    "edgeOpacityLight": EDGE["light"][1],
    "edgeOpacityDark": EDGE["dark"][1],
    "master_1024": dict({k: (round(v, 2) if isinstance(v, float) else v) for k, v in M.items()},
                        tile_x=100, tile_size=824, tile_r=185.4, edge_width=2,
                        shadow_dy=10, shadow_blur=10, shadow_opacity=0.3),
}
write("geometry.json", json.dumps(frac, indent=2) + "\n")
print(json.dumps(frac, indent=2))
