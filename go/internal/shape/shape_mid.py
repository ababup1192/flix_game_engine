# 中くらいの部品。どれも細かい部品の JSON（dict）へ開き、組み立ては build_item に任せる。
import math, random
from mathutils import Vector
from shape_core import *
from shape_paths import *

# ───────────────────────── 中くらいの部品（細かい部品の JSON へ開く） ─────────────────────────
def mid_tower(F):
    r, h = F.num("radius") or 2, F.num("height") or 6
    R = Fields(F.raw("roof"), f"{F.path}.roof", "tower.roof")
    rh = R.num("height", r * 1.6)
    mat, trim = F.str_("material"), F.str_("trim_material")
    parts = [{"type": "lathe", "material": mat, "segments": 40,
              "profile": [[0, 0], [r + 0.25, 0], [r + 0.25, 0.4], [r, 0.6], [r, h], [0, h]]}]
    for y in F.raw("bands", [h]):
        parts.append({"type": "lathe", "material": trim, "segments": 40,
                      "profile": [[r - 0.05, y - 0.1], [r + 0.15, y - 0.1], [r + 0.22, y + 0.05], [r + 0.15, y + 0.15], [r - 0.05, y + 0.15]]})
    parts.append(roof_part(R.str_("style"), r + R.num("overhang"), rh, h, R.str_("material"), None))
    if F.raw("finial"):
        parts.append({"type": "sphere", "radius": max(0.15, r * 0.1), "material": "gold", "at": [0, h + rh + 0.1, 0]})
    if F.has("windows"):
        W = Fields(F.raw("windows"), f"{F.path}.windows", "tower.windows")
        parts.append({"type": "arch_window", "width": W.num("width"), "height": W.num("height"),
                      "on_cylinder": {"radius": r, "angles": W.raw("angles"), "y": W.raw("rows", [h * 0.4])}})
    return {"type": "group", "children": parts}

def roof_profile(style, r, h, y0):
    n = 14
    ts = [k / n for k in range(n + 1)]
    if style == "cone":
        return [[r, y0], [0, y0 + h]]
    if style == "dome":
        return [[r * math.cos(math.pi / 2 * t), y0 + h * math.sin(math.pi / 2 * t)] for t in ts]
    if style == "bell":
        return [[r * (1 - t) ** 1.3 * (1 + 0.15 * math.sin(math.pi * t)), y0 + h * t] for t in ts]
    if style == "onion":
        return [[r * (1 + 0.35 * math.sin(math.pi * min(1, t * 1.6))) * (1 - t) ** 0.9, y0 + h * t] for t in ts]
    return [[r, y0], [r, y0 + 0.2], [0, y0 + 0.2]]

def roof_part(style, r, h, y0, mat, footprint):
    prof = roof_profile(style, r, h, y0)
    prof[-1][0] = 0.0
    p = {"type": "lathe", "material": mat, "segments": 40, "profile": [[0, y0]] + prof}
    if footprint:
        p["footprint"] = footprint
        p["profile"] = [[0, y0]] + [[pr[0] / r, pr[1]] for pr in prof]
    return p

def mid_roof(F):
    fp, r = F.vec("footprint", 3), F.num("radius")
    if fp is None and r is None:
        err(F.path, "'radius'（丸）か 'footprint':[幅,奥行,角の半径]（角の丸い四角）を書く")
        r = 3
    return roof_part(F.str_("style"), 1.0 if fp else r, F.num("height"), F.num("base_y"), F.str_("material"), fp)

def on_cylinder_placements(oc, path):
    O = Fields(oc, path, "arch_window.on_cylinder")
    c, r = O.vec("center", 3), O.num("radius")
    ys = O.raw("y")
    ys = ys if isinstance(ys, list) else [ys]
    pts = []
    for y in ys:
        for a in O.raw("angles"):
            d = dir_of(a)
            pts.append({"at": [c[0] + d.x * r, c[1] + y, c[2] + d.z * r], "yaw": a})
    return {"placements": pts}

def mid_arch_window(F):
    w, h, fr = F.num("width"), F.num("height"), F.num("frame")
    glass, fmat = F.str_("glass_material"), F.str_("frame_material")
    outline = arch_outline(w, h)
    frame_pts = [[x, y, 0.04] for (x, y) in [(w / 2, 0)] + outline[2:] + [(-w / 2, 0)]]
    parts = [
        {"type": "extrude", "axis": "z", "outline": [[x, y] for x, y in outline], "depth": 0.04, "material": glass},
        {"type": "sweep", "path": frame_pts, "radius": fr, "material": fmat},
    ]
    if F.raw("mullion"):
        parts.append({"type": "box", "size": [fr, h + w / 2, fr], "at": [0, (h + w / 2) / 2, 0.05], "material": fmat})
        parts.append({"type": "box", "size": [w, fr, fr], "at": [0, h, 0.05], "material": fmat})
    if F.raw("sill"):
        parts.append({"type": "box", "size": [w + 0.35, 0.1, 0.25], "at": [0, -0.05, 0.1], "bevel": 0.03, "material": fmat})
    g = {"type": "group", "children": parts}
    if F.has("on_cylinder"):
        g["repeat"] = on_cylinder_placements(F.raw("on_cylinder"), f"{F.path}.on_cylinder")
    return g

def deck_beam(pts, s, w, thick):
    off = []
    for i, p in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        side = frame_along(b - a).col[2].xyz
        q = p + side * s * (w / 2 - 0.25) - Vector((0, thick / 2 + 0.1, 0))
        off.append([q.x, q.y, q.z])
    return off

def mid_plank_deck(F):
    path, w = F.raw("path"), F.num("width")
    pl, gap = F.vec("plank", 2), F.num("gap")
    parts = [{"type": "box", "size": [pl[0], pl[1], w], "material": F.str_("material"), "bevel": 0.01,
              "repeat": {"along": path, "spacing": pl[0] + gap, "follow": True},
              "vary": {"seed": F.int_("seed"), "yaw": [-1.2, 1.2], "offset": [0.0, 0.006, 0.05]}}]
    if F.raw("beams"):
        pts = path_pts(path, f"{F.path}.path") or []
        for s in (-1, 1):
            off = deck_beam(pts, s, w, pl[1])
            if len(off) >= 2:
                parts.append({"type": "sweep", "path": off, "section": [0.16, 0.2], "material": F.str_("beam_material")})
    return {"type": "group", "children": parts}

def mid_post_row(F):
    r, top, bottom = F.num("radius"), F.num("height"), F.num("depth")
    cap, mat = F.str_("cap"), F.str_("material")
    kids = [{"type": "cylinder", "from": [0, -bottom, 0], "to": [0, top, 0], "radius": r, "segments": 10, "material": mat}]
    if cap == "sphere":
        kids.append({"type": "sphere", "radius": r * 1.15, "squash": [1, 0.55, 1], "at": [0, top, 0], "detail": 2, "material": mat})
    elif cap == "cone":
        kids.append({"type": "cylinder", "from": [0, top, 0], "to": [0, top + r * 2, 0], "radius": r * 1.2, "radius_top": 0.01, "material": mat})
    return {"type": "group", "children": kids, "repeat": {"along": F.raw("path"), "spacing": F.num("spacing")}}

def mid_rope(F):
    sag, r, mat = F.num("sag"), F.num("radius"), F.str_("material")
    if F.has("from"):
        path = {"catenary": {"from": F.vec("from", 3), "to": F.vec("to", 3), "sag": sag, "points": 16}}
    else:
        path = {"chain": {"points": F.raw("points"), "sag": sag}}
    return {"type": "sweep", "path": path, "radius": r, "segments": 6, "material": mat}

def tree_palm(h, tr, crown, rng, bark, leaf):
    d = dir_of(rng.uniform(0, 360))
    trunk = [[d.x * 1.2 * t * t, h * t, d.z * 1.2 * t * t] for t in (k / 10 for k in range(11))]
    top = Vector(trunk[-1])
    parts = [{"type": "sweep", "path": trunk, "radius": tr, "segments": 10, "material": bark}]
    for k in range(9):
        dd = dir_of(360 * k / 9 + rng.uniform(-12, 12))
        blade = [[top.x + dd.x * s * crown * 1.6, top.y + 0.4 * s - 1.4 * s * s, top.z + dd.z * s * crown * 1.6] for s in (j / 6 for j in range(7))]
        parts.append({"type": "sweep", "path": blade, "section": [0.5, 0.05], "material": leaf})
    return parts

def tree_conifer(h, tr, crown, bark, leaf):
    parts = [{"type": "cylinder", "from": [0, -0.2, 0], "to": [0, h * 0.35, 0], "radius": tr, "radius_top": tr * 0.7, "material": bark}]
    for k in range(3):
        y, rr = h * (0.25 + 0.22 * k), crown * (1.25 - 0.3 * k)
        parts.append({"type": "lathe", "profile": [[0, y], [rr, y + 0.1], [rr * 0.15, y + h * 0.4], [0, y + h * 0.42]],
                      "segments": 12, "material": leaf, "surface": "faceted"})
    return parts

def tree_round(h, tr, crown, blobs, seed, rng, bark, leaf):
    parts = [{"type": "lathe", "segments": 12, "material": bark,
              "profile": [[0, -0.2], [tr * 1.6, -0.2], [tr * 1.2, 0.4], [tr, h * 0.55], [tr * 0.6, h * 0.75], [0, h * 0.75]]}]
    for k in range(blobs):
        a = rng.uniform(0, 360)
        rr = 0 if k == 0 else rng.uniform(0.3, 0.8) * crown
        d = dir_of(a)
        parts.append({"type": "sphere", "radius": crown * rng.uniform(0.7, 1.0) * (1.0 if k == 0 else 0.8), "squash": [1, 0.85, 1],
                      "noise": 0.12, "seed": seed * 10 + k, "at": [d.x * rr, h * rng.uniform(0.68, 0.9), d.z * rr], "material": leaf})
    return parts

def mid_tree(F):
    style, h = F.str_("style"), F.num("height")
    tr, crown = F.num("trunk_radius", h * 0.05), F.num("crown_radius", h * 0.3)
    seed = F.int_("seed")
    bark, leaf = F.str_("trunk_material"), F.str_("leaf_material")
    rng = random.Random(seed)
    if style == "palm":
        parts = tree_palm(h, tr, crown, rng, bark, leaf)
    elif style == "conifer":
        parts = tree_conifer(h, tr, crown, bark, leaf)
    else:
        parts = tree_round(h, tr, crown, F.int_("blobs"), seed, rng, bark, leaf)
    return {"type": "group", "children": parts}

def mid_rock(F):
    return {"type": "sphere", "radius": F.num("size"), "squash": [1.2, F.num("squash"), 1.0], "noise": F.num("roughness"),
            "seed": F.int_("seed"), "detail": 2, "surface": "faceted", "material": F.str_("material")}

# 歯 1 つの輪郭（歯の間隔を 1 とした割合, 0 = 歯の根元・1 = 歯の先）。台形の歯で、先と根元に平らな所を残す
TOOTH = ((0.0, 0.0), (0.12, 0.0), (0.34, 1.0), (0.56, 1.0), (0.78, 0.0))

def gear_radius(F):
    n = F.int_("teeth")
    r = F.num("radius", F.num("pitch") * n / (2 * math.pi))
    return n, r, 2 * math.pi * r / n

def mid_gear(F):
    n, r, spacing = gear_radius(F)
    depth = F.num("tooth_depth", spacing * 0.5)
    th = F.num("thickness", spacing * 0.25)
    root = r - depth / 2
    outline = []
    for k in range(n):
        for f, h in TOOTH:
            d = dir_of(360 * (k + f) / n)
            rr = root + depth * h
            outline.append([round(d.x * rr, 6), round(d.z * rr, 6)])
    holes = []
    if F.num("bore") > 0:
        holes.append({"outline": {"circle": F.num("bore")}})
    C = Fields(F.raw("cutouts"), f"{F.path}.cutouts", "gear.cutouts")
    if F.has("cutouts"):
        for k in range(C.int_("count")):
            d = dir_of(C.num("start") + 360 * k / C.int_("count"))
            holes.append({"outline": {"circle": C.num("radius")}, "at": [round(d.x * C.num("distance"), 6), round(d.z * C.num("distance"), 6)]})
    sub = {"type": "extrude", "axis": "y", "depth": th, "at": [0, -th / 2, 0], "outline": outline, "holes": holes}
    if F.has("material"):
        sub["material"] = F.str_("material")
    return sub

def nearest_below(p, pts):
    """道 pts の上で、p と xz が一番近い点（真下か真上の点）。"""
    best, out = 1e18, pts[0]
    for a, b in zip(pts, pts[1:]):
        d = b - a
        L2 = d.x * d.x + d.z * d.z
        t = 0.0 if L2 < 1e-12 else max(0.0, min(1.0, ((p.x - a.x) * d.x + (p.z - a.z) * d.z) / L2))
        q = a + d * t
        dist = (q.x - p.x) ** 2 + (q.z - p.z) ** 2
        if dist < best:
            best, out = dist, q
    return out

def mid_rungs(F):
    a = path_pts(F.raw("from"), f"{F.path}.from")
    b = path_pts(F.raw("to"), f"{F.path}.to")
    sp, cnt = F.num("spacing"), F.int_("count")
    if a is None or b is None:
        return {"type": "group", "children": []}
    if sp is None and cnt is None:
        err(F.path, "rungs には spacing か count を書く")
        sp = 1.0
    starts = [p for p, _ in resample(a, sp, cnt)]
    if F.raw("skip_ends") and len(starts) > 2:
        starts = starts[1:-1]
    if F.str_("match") == "vertical":
        ends = [nearest_below(p, b) for p in starts]
    else:
        ends = [p for p, _ in resample(b, count=len(starts))] if len(starts) > 1 else [b[0].lerp(b[-1], 0.5)]
    kids = []
    for p, q in zip(starts, ends):
        if F.has("section"):
            kids.append({"type": "sweep", "path": [list(p), list(q)], "section": F.vec("section", 2)})
        else:
            kids.append({"type": "cylinder", "from": list(p), "to": list(q), "radius": F.num("radius"), "segments": F.int_("segments")})
    g = {"type": "group", "children": kids}
    if F.has("material"):
        g["material"] = F.str_("material")
    return g

MID = {"tower": mid_tower, "roof": mid_roof, "arch_window": mid_arch_window, "plank_deck": mid_plank_deck,
       "post_row": mid_post_row, "rope": mid_rope, "tree": mid_tree, "rock": mid_rock, "gear": mid_gear, "rungs": mid_rungs}
# 開いた中身へ渡さず、外の group に付け直す欄（material は中くらいの部品が自分で読む）
PLACE_KEYS = ("name", "at", "rot", "scale", "yaw", "repeat", "vary", "mirror", "collider", "axis")
