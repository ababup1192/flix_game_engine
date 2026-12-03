# 面に穴と凹みを作る（ブーリアンでなく、平らな面を穴の輪つきで張り直して壁を立てる）。
#   extrude の holes（突き抜ける穴）・box と extrude の recess（凹み）・gear の軸の穴と肉抜き。
import bmesh
from mathutils import Vector
from shape_core import *
from shape_paths import outline_2d

# 面の向き → (外向き, 面の上の横 u, 面の上の縦 v)。面を外から見て u が右・v が上
FACE_FRAMES = {
    "+z": ((0, 0, 1), (1, 0, 0), (0, 1, 0)),
    "-z": ((0, 0, -1), (-1, 0, 0), (0, 1, 0)),
    "+x": ((1, 0, 0), (0, 0, -1), (0, 1, 0)),
    "-x": ((-1, 0, 0), (0, 0, 1), (0, 1, 0)),
    "+y": ((0, 1, 0), (1, 0, 0), (0, 0, -1)),
    "-y": ((0, -1, 0), (1, 0, 0), (0, 0, 1)),
}

def cap_face(bm, n):
    """向きが n の平らな面のうち、一番外にある物（箱の 1 面・押し出しの蓋）。"""
    best = None
    for f in bm.faces:
        if f.normal.dot(n) > 0.999:
            d = f.calc_center_median().dot(n)
            if best is None or d > best[0] + 1e-9:
                best = (d, f)
    return None if best is None else best[1]

def face_uv_bounds(face, u, v):
    us = [p.co.dot(u) for p in face.verts]
    vs = [p.co.dot(v) for p in face.verts]
    return min(us), max(us), min(vs), max(vs)

def inside(bounds, pts2):
    u0, u1, v0, v1 = bounds
    return all(u0 - 1e-6 <= a <= u1 + 1e-6 and v0 - 1e-6 <= b <= v1 + 1e-6 for a, b in pts2)

def refill_with_holes(bm, face, loops3d):
    """face を消し、その縁と loops3d（穴の輪）の間を三角で張り直す。穴の輪の頂点の列を返す。"""
    n, mi = face.normal.copy(), face.material_index
    edges = list(face.edges)
    bmesh.ops.delete(bm, geom=[face], context='FACES_ONLY')
    rings = []
    for loop in loops3d:
        vs = [bm.verts.new(p) for p in loop]
        edges += [bm.edges.new((vs[i], vs[(i + 1) % len(vs)])) for i in range(len(vs))]
        rings.append(vs)
    made = bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=True, edges=edges, normal=n)
    for f in made["geom"]:
        if isinstance(f, bmesh.types.BMFace):
            f.material_index, f.smooth = mi, False
    return rings

def check_rings(rings, paths):
    """張り直した面に入らなかった輪（穴どうしが重なる・面からはみ出る）を誤りにする。"""
    for ring, p in zip(rings, paths):
        if any(not e.link_faces for v in ring for e in v.link_edges):
            err(p, "穴の輪が面に入らなかった（ほかの穴と重なっているか、面の縁にかかっている）")

def wall(bm, a, b, mi):
    m = len(a)
    for k in range(m):
        f = bm.faces.new((a[k], a[(k + 1) % m], b[(k + 1) % m], b[k]))
        f.material_index, f.smooth = mi, False

def clean_loop(pts):
    """続けて同じ所にある点を 1 つにする（角の半径が辺の半分ちょうどの rounded_rect は角どうしが重なる）。"""
    out = []
    for p in pts:
        if not out or abs(p[0] - out[-1][0]) + abs(p[1] - out[-1][1]) > 1e-7:
            out.append(p)
    if len(out) > 2 and abs(out[0][0] - out[-1][0]) + abs(out[0][1] - out[-1][1]) <= 1e-7:
        out.pop()
    return out

def hole_loops(holes, path):
    """[{outline, at}] → [(穴の名前の場所, [(u, v)…])]（at は輪郭の原点を置く [u, v]）。"""
    out = []
    for i, h in enumerate(holes):
        H = Fields(h, f"{path}[{i}]", "hole")
        pts = outline_2d(H.raw("outline"), f"{path}[{i}].outline")
        at = H.vec("at", 2)
        if pts is not None:
            out.append((f"{path}[{i}]", clean_loop([(x + at[0], y + at[1]) for x, y in pts])))
    return out

def cut_through(bm, n, u, v, loops):
    """向き n と −n の蓋に同じ穴を開け、間を壁でつなぐ（突き抜ける穴）。"""
    top, bot = cap_face(bm, n), cap_face(bm, -n)
    if top is None or bot is None:
        return False
    dt, db = top.calc_center_median().dot(n), bot.calc_center_median().dot(n)
    mi = top.material_index
    rt = refill_with_holes(bm, top, [[n * dt + u * a + v * b for a, b in pts] for _, pts in loops])
    bot = cap_face(bm, -n)
    rb = refill_with_holes(bm, bot, [[n * db + u * a + v * b for a, b in pts] for _, pts in loops])
    check_rings(rt + rb, [p for p, _ in loops] * 2)
    for a, b in zip(rt, rb):
        wall(bm, a, b, mi)
    return True

def recess_entries(rs, path):
    """recess の列 → 面ごとの [(場所, [(u, v)…], 深さ, 材質)]。count と spacing で格子に並べる。"""
    by_face = {}
    for i, r in enumerate(rs):
        R = Fields(r, f"{path}[{i}]", "recess")
        pts = outline_2d(R.raw("outline"), f"{path}[{i}].outline")
        if pts is None:
            continue
        pts = clean_loop(pts)
        at, cnt, sp = R.vec("at", 2), R.vec("count", 2), R.vec("spacing", 2)
        for j in range(int(cnt[1])):
            for k in range(int(cnt[0])):
                du = at[0] + (k - (cnt[0] - 1) / 2) * sp[0]
                dv = at[1] - (j - (cnt[1] - 1) / 2) * sp[1]
                by_face.setdefault(R.str_("face"), []).append(
                    (f"{path}[{i}]", [(x + du, y + dv) for x, y in pts], R.num("depth"), R.str_("material", None)))
    return by_face

def mat_index(mats, name):
    if name not in mats:
        mats.append(name)
    return mats.index(name)

def cut_recess(bm, mats, face_key, entries):
    n, u, v = (Vector(x) for x in FACE_FRAMES[face_key])
    top = cap_face(bm, n)
    if top is None:
        err(entries[0][0], f"面 {face_key} に平らな面が無い")
        return
    bounds = face_uv_bounds(top, u, v)
    ok = []
    for e in entries:
        if inside(bounds, e[1]):
            ok.append(e)
        else:
            err(e[0], f"凹みが面 {face_key} からはみ出る（面の大きさ u {bounds[0]:.3f}〜{bounds[1]:.3f}・v {bounds[2]:.3f}〜{bounds[3]:.3f}）")
    if not ok:
        return
    d0, mi = top.calc_center_median().dot(n), top.material_index
    rings = refill_with_holes(bm, top, [[n * d0 + u * a + v * b for a, b in pts] for _, pts, _, _ in ok])
    check_rings(rings, [e[0] for e in ok])
    for ring, (_, _, depth, mat) in zip(rings, ok):
        floor = [bm.verts.new(p.co - n * depth) for p in ring]
        pm = mi if mat is None else mat_index(mats, mat)
        wall(bm, ring, floor, pm)
        f = bm.faces.new(floor)
        f.material_index, f.smooth = pm, False

def geo_with_cuts(g, holes=None, recess=None):
    """Geo に穴（holes: (n, u, v, loops)）と凹み（recess: 面 → 列）を入れた Geo を返す。張り直した面は平らに塗る。"""
    from shape_prims import geo_to_bm, bm_to_geo
    bm, mats = geo_to_bm(g)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if holes is not None:
        n, u, v, loops = holes
        if loops and not cut_through(bm, Vector(n), Vector(u), Vector(v), loops):
            err(loops[0][0], "穴を開ける上下の蓋が無い")
    for face_key, entries in (recess or {}).items():
        cut_recess(bm, mats, face_key, entries)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm_to_geo(bm, mats, None)
