# 細かい部品（図形）。どれも Fields と材質の名前を受け取り、Geo を返す。
import bmesh, math, random
from mathutils import Vector, Matrix
from shape_core import *
from shape_paths import *
from shape_cut import geo_with_cuts, hole_loops, recess_entries

# ───────────────────────── bmesh との受け渡し ─────────────────────────
def bm_geo(bm, mat, smooth=True):
    g = Geo()
    bm.verts.ensure_lookup_table()
    g.v = [v.co.copy() for v in bm.verts]
    for f in bm.faces:
        g.face([v.index for v in f.verts], mat, smooth)
    bm.free()
    return g

def geo_to_bm(g):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in g.v]
    mats = sorted(set(g.m), key=str)
    for f, m, sm in zip(g.f, g.m, g.sm):
        try_face(bm, [vs[i] for i in f], mats.index(m), sm)
    return bm, mats

def bm_to_geo(bm, mats, smooth):
    """smooth が None なら面ごとの smooth を引き継ぐ。"""
    out = Geo()
    bm.verts.ensure_lookup_table()
    out.v = [v.co.copy() for v in bm.verts]
    for f in bm.faces:
        out.face([v.index for v in f.verts], mats[f.material_index], f.smooth if smooth is None else smooth)
    bm.free()
    return out

def try_face(bm, verts, mi, smooth=True):
    # 同じ頂点の組の面が 2 度来た時（重なった輪郭）だけ捨てる。ほかの誤りは上へ投げる
    if len(set(verts)) < 3:
        return
    if bm.faces.get(verts) is not None:
        return
    f = bm.faces.new(verts)
    f.material_index = mi
    f.smooth = smooth

def fix_normals(g, smooth=None):
    bm, mats = geo_to_bm(g)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    keep = (g.sm[0] if g.sm else False) if smooth is None else smooth
    return bm_to_geo(bm, mats, keep)

def bevel_geo(g, w):
    bm, mats = geo_to_bm(g)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(30)]
    if sharp:
        bmesh.ops.bevel(bm, geom=sharp, offset=w, segments=2, affect='EDGES', profile=0.5, clamp_overlap=True)
    return bm_to_geo(bm, mats, True)

# ───────────────────────── 細かい部品（図形） ─────────────────────────
def g_box(F, mat):
    s = F.vec("size", 3) or [1, 1, 1]
    bev, seg = F.num("bevel"), F.int_("bevel_segments")
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(s), verts=bm.verts)
    if bev > 0:
        bev = min(bev, min(s) * 0.49)
        bmesh.ops.bevel(bm, geom=list(bm.verts) + list(bm.edges), offset=bev, segments=seg, affect='EDGES', profile=0.5)
    g = bm_geo(bm, mat, smooth=bev > 0)
    return with_cuts(F, g)

def with_cuts(F, g, holes=None):
    """recess（凹み）と holes（突き抜ける穴）を書いた部品だけ、面を張り直す。"""
    rs = F.raw("recess")
    if not rs and not (holes and holes[3]):
        return g
    return geo_with_cuts(g, holes=holes, recess=recess_entries(rs or [], f"{F.path}.recess"))

def g_cylinder(F, mat):
    r = F.num("radius")
    if r is None:
        return Geo()
    r2 = F.num("radius_top", r)
    seg = F.int_("segments")
    if F.has("from") or F.has("to"):
        a, b = Vector(F.vec("from", 3, [0, 0, 0])), Vector(F.vec("to", 3, [0, 1, 0]))
    else:
        h = F.num("height")
        if h is None:
            err(F.path, "'height' か 'from'・'to' を書く")
            return Geo()
        a, b = Vector((0, -h / 2, 0)), Vector((0, h / 2, 0))
    g = lathe_geo([(0, 0), (r, 0), (r2, 1), (0, 1)], seg, 0, 360, mat, smooth=True, scale_y=(b - a).length)
    d = b - a
    R = Vector((0, 1, 0)).rotation_difference(d.normalized()).to_matrix().to_4x4() if d.length > 1e-9 else Matrix.Identity(4)
    return Geo().add(g, Matrix.Translation(a) @ R)

def g_sphere(F, mat):
    r = F.num("radius")
    if r is None:
        return Geo()
    smooth = F.str_("surface") == "smooth"
    return sphere_geo(r, F.vec("squash", 3), F.int_("detail"), F.num("noise"), F.int_("seed"), mat, smooth)

def sphere_geo(r, sc, sub, noise, seed, mat, smooth=True):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    rng = random.Random(seed)
    ph = [rng.uniform(0, 6.28) for _ in range(8)]
    for v in bm.verts:
        x, y, z = v.co
        k = 1.0
        if noise > 0:
            k += noise * (math.sin(3.1 * x + ph[0]) * math.sin(2.7 * y + ph[1]) + 0.6 * math.sin(5.3 * z + ph[2]) * math.cos(4.1 * x + ph[3]) + 0.35 * math.sin(9.1 * y + ph[4]) * math.sin(8.3 * z + ph[5]))
        v.co = Vector((x * sc[0] * r * k, y * sc[1] * r * k, z * sc[2] * r * k))
    return bm_geo(bm, mat, smooth)

def lathe_geo(profile, seg, a0, a1, mat, smooth=True, footprint=None, scale_y=1.0):
    full = abs(a1 - a0 - 360) < 1e-6
    n = seg if full else seg + 1
    ring = None
    if footprint is not None:
        ring = rrect(footprint[0], footprint[1], footprint[2], max(2, seg // 8))
        n, full = len(ring), True
    g = Geo()
    cols = []
    for (r, y) in profile:
        y *= scale_y
        if r < 1e-6:
            i = g.vert((0, y, 0))
            cols.append([i] * n)
        elif ring is not None:
            cols.append([g.vert((x * r, y, z * r)) for (x, z) in ring])
        else:
            cols.append([g.vert(tuple(dir_of(a0 + (a1 - a0) * k / seg) * r + Vector((0, y, 0)))) for k in range(n)])
    segs = n if full else n - 1
    for i in range(len(cols) - 1):
        A, B = cols[i], cols[i + 1]
        for k in range(segs):
            k2 = (k + 1) % n
            g.face([A[k], B[k], B[k2], A[k2]], mat, smooth)
    return g

def g_lathe(F, mat):
    prof = as_points(F.raw("profile"), 2, f"{F.path}.profile")
    seg, ang = F.int_("segments"), F.vec("angle", 2)
    fp = F.vec("footprint", 3)
    smooth = F.str_("surface") == "smooth"
    if prof is None:
        return Geo()
    return lathe_geo(prof, seg, ang[0], ang[1], mat, smooth, footprint=None if fp is None else (fp[0] / 2, fp[1] / 2, fp[2]))

def extrude_solid(g, pts, P, lo, hi, mat):
    b = [g.vert(P(x, y, lo)) for x, y in pts]
    t = [g.vert(P(x, y, hi)) for x, y in pts]
    n = len(pts)
    for k in range(n):
        k2 = (k + 1) % n
        g.face([b[k], b[k2], t[k2], t[k]], mat, False)
    g.face(b[::-1], mat, False)
    g.face(t, mat, False)

def extrude_wall(g, pts, th, P, lo, hi, mat):
    # 輪郭を重心へ寄せた内側（円・角の丸い四角なら厚みがほぼ一様）
    cx = sum(p[0] for p in pts) / len(pts)
    cy = sum(p[1] for p in pts) / len(pts)
    inner = []
    for (x, y) in pts:
        dx, dy = x - cx, y - cy
        L = math.hypot(dx, dy) or 1
        inner.append((x - dx / L * th, y - dy / L * th))
    o0 = [g.vert(P(x, y, lo)) for x, y in pts]
    o1 = [g.vert(P(x, y, hi)) for x, y in pts]
    i0 = [g.vert(P(x, y, lo)) for x, y in inner]
    i1 = [g.vert(P(x, y, hi)) for x, y in inner]
    n = len(pts)
    for k in range(n):
        k2 = (k + 1) % n
        g.face([o0[k], o0[k2], o1[k2], o1[k]], mat, False)
        g.face([i0[k2], i0[k], i1[k], i1[k2]], mat, False)
        g.face([o1[k], o1[k2], i1[k2], i1[k]], mat, False)
        g.face([i0[k], i0[k2], o0[k2], o0[k]], mat, False)

def g_extrude(F, mat):
    pts = outline_2d(F.raw("outline"), f"{F.path}.outline")
    depth, axis = F.num("depth"), F.str_("axis")
    bev, th = F.num("bevel"), F.num("wall")
    if pts is None or depth is None:
        return Geo()

    def P(x, y, d):
        return (x, d, y) if axis == "y" else (x, y, d)

    lo, hi = (0.0, depth) if axis == "y" else (-depth / 2, depth / 2)
    g = Geo()
    if th:
        extrude_wall(g, pts, th, P, lo, hi, mat)
    else:
        extrude_solid(g, pts, P, lo, hi, mat)
    # 床の平面図（x, -z）から作ると輪郭の向きで面が裏返る時がある
    g = fix_normals(g)
    loops = hole_loops(F.raw("holes") or [], f"{F.path}.holes")
    if loops and th:
        err(f"{F.path}.holes", "wall（中が空いた壁）には穴を開けられない")
        loops = []
    frame = ((0, 1, 0), (1, 0, 0), (0, 0, 1)) if axis == "y" else ((0, 0, 1), (1, 0, 0), (0, 1, 0))
    g = with_cuts(F, g, holes=(*frame, loops))
    return bevel_geo(g, bev) if bev > 0 else g

def g_sweep(F, mat):
    pts = path_pts(F.raw("path"), f"{F.path}.path")
    r = F.num("radius")
    seg, rect = F.int_("segments"), F.vec("section", 2)
    r2 = F.num("radius_end", r)
    if pts is None:
        return Geo()
    if F.has("outline") or F.has("taper"):
        ring = tube_ring(r, seg, rect)
        if F.has("outline"):
            ring = outline_2d(F.raw("outline"), f"{F.path}.outline")
        taper = read_taper(F.raw("taper") or [], f"{F.path}.taper")
        if ring is None or taper is None:
            return Geo()
        closed = len(pts) > 2 and (pts[0] - pts[-1]).length < 1e-6
        even = [p for p, _ in resample(pts, count=F.int_("points"))]
        if closed:
            even[-1] = even[0].copy()
        return profile_tube_geo(even, ring, taper, mat, F.str_("surface") == "smooth")
    return tube_geo(pts, r, seg, mat, rect, r2)

def read_taper(keys, path):
    """[[t, 倍率]…] か [[t, 横の倍率, 縦の倍率]…] → t の順の [(t, sx, sy)…]。"""
    out = []
    for i, k in enumerate(keys):
        if not isinstance(k, list) or len(k) not in (2, 3) or not all(is_num(x) for x in k):
            err(f"{path}[{i}]", "[t, 倍率] か [t, 横, 縦] にする")
            return None
        out.append((float(k[0]), float(k[1]), float(k[-1])))
    return sorted(out) or [(0.0, 1.0, 1.0)]

def taper_at(keys, t):
    """t（道の長さの割合）での倍率。鍵の間はなめらかにつなぐ。"""
    if t <= keys[0][0]:
        return keys[0][1:]
    for (t0, x0, y0), (t1, x1, y1) in zip(keys, keys[1:]):
        if t <= t1:
            s = smooth01((t - t0) / max(t1 - t0, 1e-9))
            return x0 + (x1 - x0) * s, y0 + (y1 - y0) * s
    return keys[-1][1:]

def smooth01(s):
    return s * s * (3 - 2 * s)

def transport_frames(pts, closed):
    """道の点ごとの (横, 上)。最初の点の向きから、曲がりの分だけ回して運ぶ（真上へ向かう道でも断面がねじれない）。"""
    n = len(pts)
    tans = []
    for i in range(n):
        a = pts[(i - 1) % n] if closed else pts[max(i - 1, 0)]
        b = pts[(i + 1) % n] if closed else pts[min(i + 1, n - 1)]
        t = b - a
        tans.append(t.normalized() if t.length > 1e-9 else Vector((1, 0, 0)))
    M = frame_along(tans[0])
    side, up = M.col[2].xyz, M.col[1].xyz
    out = [(side, up)]
    for i in range(1, n):
        q = tans[i - 1].rotation_difference(tans[i])
        side, up = q @ side, q @ up
        out.append((side, up))
    return out

def profile_tube_geo(pts, ring, taper, mat, smooth):
    """断面 ring [(横, 上)…] を道に沿わせ、taper で道の割合ごとに太さを変える（受話器の柄・しっぽ）。"""
    closed = len(pts) > 2 and (pts[0] - pts[-1]).length < 1e-6
    if closed:
        pts = pts[:-1]
    n, m = len(pts), len(ring)
    L = [0.0]
    for i in range(1, n):
        L.append(L[-1] + (pts[i] - pts[i - 1]).length)
    g = Geo()
    rings = []
    for (side, up), p, s in zip(transport_frames(pts, closed), pts, L):
        sx, sy = taper_at(taper, s / max(L[-1], 1e-9))
        rings.append([g.vert(p + side * (x * sx) + up * (y * sy)) for (x, y) in ring])
    for i in range(n if closed else n - 1):
        A, B = rings[i], rings[(i + 1) % n]
        for k in range(m):
            g.face([A[k], A[(k + 1) % m], B[(k + 1) % m], B[k]], mat, smooth)
    if not closed:
        g.face(rings[0][::-1], mat, False)
        g.face(rings[-1], mat, False)
    return fix_normals(g)

def tube_ring(r, seg, rect):
    if rect:
        return [(rect[0] / 2, rect[1] / 2), (-rect[0] / 2, rect[1] / 2), (-rect[0] / 2, -rect[1] / 2), (rect[0] / 2, -rect[1] / 2)]
    return [(r * math.cos(2 * math.pi * k / seg), r * math.sin(2 * math.pi * k / seg)) for k in range(seg)]

def tube_geo(pts, r, seg, mat, rect=None, r_end=None):
    g = Geo()
    closed = len(pts) > 2 and (pts[0] - pts[-1]).length < 1e-6
    if closed:
        pts = pts[:-1]
    n = len(pts)
    ring_local = tube_ring(r, seg, rect)
    m = len(ring_local)
    rings = []
    for i, p in enumerate(pts):
        if closed:
            a, b = pts[(i - 1) % n], pts[(i + 1) % n]
        else:
            a, b = pts[max(i - 1, 0)], pts[min(i + 1, n - 1)]
        t = b - a
        if t.length < 1e-9:
            t = Vector((1, 0, 0))
        M = frame_along(t)
        side, up = M.col[2].xyz, M.col[1].xyz
        k_ = 1.0 if r_end is None or r <= 0 else (r + (r_end - r) * (i / max(1, n - 1))) / r
        rings.append([g.vert(p + (side * x + up * y) * k_) for (x, y) in ring_local])
    for i in range(n if closed else n - 1):
        A, B = rings[i], rings[(i + 1) % n]
        for k in range(m):
            g.face([A[k], A[(k + 1) % m], B[(k + 1) % m], B[k]], mat, rect is None)
    if not closed:
        g.face(rings[0][::-1], mat, False)
        g.face(rings[-1], mat, False)
    return g

def g_quad(F, mat):
    """板 1 枚（絵を貼る面・テレビの画面）。uv は 0〜1。+z を向く。"""
    s = F.vec("size", 2) or [1, 1]
    g = Geo()
    w, h = s[0] / 2, s[1] / 2
    idx = [g.vert((-w, -h, 0)), g.vert((w, -h, 0)), g.vert((w, h, 0)), g.vert((-w, h, 0))]
    g.face(idx, mat, False)
    g.uv01 = True
    return g

def g_torus(F, mat):
    R, r = F.num("radius"), F.num("thickness")
    if R is None or r is None:
        return Geo()
    seg, rs, ang = F.int_("segments"), F.int_("ring_segments"), F.vec("angle", 2)
    pts = path_pts({"circle": {"radius": R, "start": ang[0], "end": ang[1], "points": seg}}, F.path)
    return tube_geo(pts, r, rs, mat)

def loft_ring(sc, p, n):
    S = Fields(sc, p, "loft.section")
    ol = outline_2d(S.raw("outline"), f"{p}.outline")
    if ol is None:
        return None
    at, size, yw, tl = Vector(S.vec("at", 3)), S.vec("scale", 2), S.num("yaw"), S.vec("tilt", 2)
    M = Matrix.Translation(at) @ yaw_m(yw) @ Matrix.Rotation(math.radians(tl[0]), 4, 'X') @ Matrix.Rotation(math.radians(tl[1]), 4, 'Z')
    return [M @ Vector((x * size[0], 0, y * size[1])) for (x, y) in resample_closed(ol, n)]

def g_loft(F, mat):
    secs, n = F.raw("sections"), F.int_("points")
    caps, smooth = F.raw("caps"), F.str_("surface") == "smooth"
    if not isinstance(secs, list) or len(secs) < 2:
        err(f"{F.path}.sections", "断面を 2 つ以上並べる")
        return Geo()
    g = Geo()
    rings = []
    for i, sc in enumerate(secs):
        pts = loft_ring(sc, f"{F.path}.sections[{i}]", n)
        if pts is None:
            return Geo()
        rings.append([g.vert(q) for q in pts])
    for i in range(len(rings) - 1):
        A, B = rings[i], rings[i + 1]
        for k in range(n):
            g.face([A[k], A[(k + 1) % n], B[(k + 1) % n], B[k]], mat, smooth)
    if caps:
        g.face(rings[0][::-1], mat, False)
        g.face(rings[-1], mat, False)
    out = fix_normals(g)
    out.sm = [smooth] * len(out.f)
    return out

def g_water(F, mat):
    """水面（上を向いた平らな板）。輪郭は [x, z]。at の y が水面の高さ。"""
    pts = outline_2d(F.raw("outline"), f"{F.path}.outline") if F.has("outline") else None
    if pts is None:
        w, d = F.vec("size", 2)
        pts = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]
    g = Geo()
    idx = [g.vert((x, 0.0, z)) for x, z in pts]
    g.face(idx, mat, False)
    return fix_normals_up(g)

def fix_normals_up(g):
    if g.f:
        a, b, c = (g.v[i] for i in g.f[0][:3])
        if (b - a).cross(c - a).y < 0:
            g.f[0] = tuple(reversed(g.f[0]))
    return g

PRIM = {"torus": g_torus, "loft": g_loft, "box": g_box, "cylinder": g_cylinder, "sphere": g_sphere,
        "lathe": g_lathe, "extrude": g_extrude, "sweep": g_sweep, "quad": g_quad, "water": g_water}
