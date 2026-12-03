# 形のデータ（*.shape.json）を Blender で組み、glb・当たりの .col.glb・4 方向の絵・report.json を出す。
#   blender -b --factory-startup --python build.py -- <doc.json> <glb_dir> <report_dir> <base> <schema.json> [--expand] [--no-render]
# 渡す JSON は bin/fge shape が schema の既定値で埋め、誤りのある部品を除いた後の物。
# 座標は engine と同じ Y が上（x 右・y 上・z 手前）・m。方位角は 0 = +z（手前）・90 = +x。
import bpy, bmesh, json, math, random, sys, os, copy, difflib
from mathutils import Vector, Matrix

# ───────────────────────── 誤りの集め方 ─────────────────────────
ERRORS, WARNINGS = [], []

def err(path, msg):
    ERRORS.append(f"{path}: {msg}")

def warn(path, msg):
    WARNINGS.append(f"{path}: {msg}")

# ───────────────────────── schema から欄の決まりを引く ─────────────────────────
SPEC = {}

def load_spec(schema_path):
    with open(schema_path) as fh:
        sch = json.load(fh)
    defs = sch.get("definitions", {})
    for name, d in defs.items():
        SPEC[name] = merged_spec(d, defs)

def merged_spec(d, defs):
    props, req = {}, []
    for sub in d.get("allOf", []):
        ref = defs.get(sub.get("$ref", "").split("/")[-1], {})
        props.update(merged_spec(ref, defs)["props"])
    props.update(d.get("properties", {}))
    req += d.get("required", [])
    return {"props": props, "required": req}

class Fields:
    """1 つの部品（か入れ子の欄）を読む。既定値・下限・選べる値は schema の kind の定義から引く。"""

    def __init__(self, d, path, kind):
        self.d, self.path = d if isinstance(d, dict) else {}, path
        spec = SPEC.get(kind, {"props": {}, "required": []})
        self.props, self.required = spec["props"], spec["required"]

    def has(self, k):
        return k in self.d

    def _default(self, k, derived):
        p = self.props.get(k, {})
        if "default" in p:
            return copy.deepcopy(p["default"])
        return derived

    def _missing(self, k, derived, what):
        if k in self.required:
            err(self.path, f"'{k}' が要る（{what}）")
        return self._default(k, derived)

    def raw(self, k, derived=None):
        if k not in self.d:
            return self._missing(k, derived, "値")
        return self.d[k]

    def num(self, k, derived=None):
        if k not in self.d:
            return self._missing(k, derived, "数")
        v = self.d[k]
        if not is_num(v):
            err(f"{self.path}.{k}", f"数でない: {json.dumps(v)[:40]}")
            return self._default(k, derived)
        lo = self.props.get(k, {}).get("minimum")
        if lo is not None and v < lo:
            err(f"{self.path}.{k}", f"{v} は {lo} 以上にする")
            return self._default(k, derived)
        return float(v)

    def int_(self, k, derived=None):
        v = self.num(k, derived)
        return None if v is None else int(round(v))

    def vec(self, k, n, derived=None):
        if k not in self.d:
            v = self._missing(k, derived, f"{n} 個の数の列")
            return None if v is None else as_vec(v, n, f"{self.path}.{k}")
        return as_vec(self.d[k], n, f"{self.path}.{k}", self._default(k, derived))

    def str_(self, k, derived=None):
        if k not in self.d:
            return self._missing(k, derived, "文字")
        v = self.d[k]
        choices = self.props.get(k, {}).get("enum")
        if not isinstance(v, str):
            err(f"{self.path}.{k}", "文字でない")
            return self._default(k, derived)
        if choices and v not in choices:
            err(f"{self.path}.{k}", f"'{v}' は選べない（{' / '.join(choices)}）")
            return self._default(k, derived)
        return v

def is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)

def as_vec(v, n, path, default=None):
    if is_num(v) and n == 3:
        return [float(v)] * 3
    if not isinstance(v, list) or len(v) != n or not all(is_num(x) for x in v):
        err(path, f"{n} 個の数の列にする: {json.dumps(v)[:50]}")
        return default
    return [float(x) for x in v]

def as_points(v, dim, path, min_n=2):
    if not isinstance(v, list) or len(v) < min_n:
        err(path, f"{dim} 個の数の組を {min_n} 個以上並べる")
        return None
    out = []
    for i, p in enumerate(v):
        q = as_vec(p, dim, f"{path}[{i}]")
        if q is None:
            return None
        out.append(q)
    return out

# ───────────────────────── 形の入れ物 ─────────────────────────
class Geo:
    def __init__(self):
        self.v, self.f, self.m, self.sm = [], [], [], []
        self.uv01 = False

    def vert(self, p):
        self.v.append(Vector(p))
        return len(self.v) - 1

    def face(self, idx, mat, smooth=True):
        uniq = []
        for i in idx:
            if not uniq or (self.v[i] - self.v[uniq[-1]]).length > 1e-7:
                uniq.append(i)
        if len(uniq) > 2 and (self.v[uniq[0]] - self.v[uniq[-1]]).length < 1e-7:
            uniq.pop()
        if len(uniq) >= 3:
            self.f.append(tuple(uniq))
            self.m.append(mat)
            self.sm.append(smooth)

    def add(self, other, M=None):
        o = len(self.v)
        flip = M is not None and M.to_3x3().determinant() < 0
        self.v += [(M @ x) if M is not None else x.copy() for x in other.v]
        for f, m, s in zip(other.f, other.m, other.sm):
            idx = tuple(i + o for i in f)
            self.f.append(idx[::-1] if flip else idx)
            self.m.append(m)
            self.sm.append(s)
        return self

    def bbox(self):
        return bbox_of(self.v)

def bbox_of(pts):
    if not pts:
        return Vector((0, 0, 0)), Vector((0, 0, 0))
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi

def yaw_m(deg):
    return Matrix.Rotation(math.radians(deg), 4, 'Y')

def xform(at=None, rot=None, scale=None):
    M = Matrix.Translation(Vector(at or (0, 0, 0)))
    if rot:
        M = M @ yaw_m(rot[1]) @ Matrix.Rotation(math.radians(rot[0]), 4, 'X') @ Matrix.Rotation(math.radians(rot[2]), 4, 'Z')
    if scale:
        M = M @ Matrix.Diagonal((*scale, 1))
    return M

def axis_m(axis):
    """+y を axis へ向ける回転（円・回転体・並べ方の軸）。"""
    if axis == "x":
        return Matrix.Rotation(math.radians(-90), 4, 'Z')
    if axis == "z":
        return Matrix.Rotation(math.radians(90), 4, 'X')
    return Matrix.Identity(4)

def dir_of(az):
    a = math.radians(az)
    return Vector((math.sin(a), 0, math.cos(a)))

def frame_along(t):
    """+x を道の向き t へ合わせ、上を保つ（板や手すりを道に沿わせる）。"""
    t = t.normalized()
    up = Vector((0, 1, 0))
    if abs(t.dot(up)) > 0.98:
        up = Vector((0, 0, 1))
    z = t.cross(up).normalized()
    y = z.cross(t).normalized()
    M = Matrix.Identity(4)
    for i in range(3):
        M[i][0], M[i][1], M[i][2] = t[i], y[i], z[i]
    return M

# ───────────────────────── 輪郭 ─────────────────────────
def rrect(hx, hz, R, n=6):
    R = max(0.0, min(R, hx, hz))
    if R < 1e-6:
        return [(hx, hz), (-hx, hz), (-hx, -hz), (hx, -hz)][::-1]
    pts = []
    for (ox, oz, a0) in ((hx - R, hz - R, 0), (hx - R, -(hz - R), 90), (-(hx - R), -(hz - R), 180), (-(hx - R), hz - R, 270)):
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n)
            pts.append((ox + R * math.sin(a), oz + R * math.cos(a)))
    return pts[::-1]

def arch_outline(w, h, n=12):
    """幅 w・縦の辺 h・上が半円。下の真ん中が原点（x, y）。反時計回り。"""
    pts = [(-w / 2, 0.0), (w / 2, 0.0), (w / 2, h)]
    for k in range(1, n):
        a = math.pi * k / n
        pts.append((w / 2 * math.cos(a), h + w / 2 * math.sin(a)))
    pts.append((-w / 2, h))
    return pts

def ring_pts(rx, rz, n, wave=None):
    out = []
    for i in range(n):
        a = 2 * math.pi * i / n
        k = 1.0 if wave is None else 1.0 + wave[1] / rx * math.sin(wave[0] * a)
        out.append((rx * k * math.cos(a), rz * k * math.sin(a)))
    return out

def outline_rounded_rect(q):
    return [(x, z) for x, z in rrect(q[0] / 2, q[1] / 2, q[2])]

OUTLINES = {
    "rounded_rect": (3, outline_rounded_rect),
    "wave_circle": (3, lambda q: ring_pts(q[0], q[0], 96, (q[1], q[2]))),
    "ellipse": (2, lambda q: ring_pts(q[0], q[1], 32)),
    "arch": (2, lambda q: arch_outline(q[0], q[1])),
}

def outline_2d(spec, path):
    """{rounded_rect}・{circle}・{ellipse}・{wave_circle}・{arch}・[[x,y]…] → 点の列（反時計回り）。"""
    if isinstance(spec, list):
        return as_points(spec, 2, path, 3)
    if isinstance(spec, dict) and len(spec) == 1:
        k, v = next(iter(spec.items()))
        if k == "circle":
            if not is_num(v):
                err(f"{path}.circle", "半径の数を書く")
                return None
            return ring_pts(v, v, 32)
        if k in OUTLINES:
            n, fn = OUTLINES[k]
            q = as_vec(v, n, f"{path}.{k}")
            return None if q is None else fn(q)
    err(path, "輪郭は [[x,y]…]・{rounded_rect}・{circle}・{ellipse}・{wave_circle}・{arch} のどれか")
    return None

# ───────────────────────── 道（曲線） ─────────────────────────
def catenary_pts(a, b, sag, n):
    a, b = Vector(a), Vector(b)
    return [a.lerp(b, t) - Vector((0, sag * 4 * t * (1 - t), 0)) for t in (k / n for k in range(n + 1))]

def path_catenary(F):
    a = F.vec("from", 3)
    b = F.vec("to", 3)
    if a is None or b is None:
        return None
    return catenary_pts(a, b, F.num("sag"), F.int_("points"))

def path_chain(F):
    pts = as_points(F.raw("points"), 3, f"{F.path}.points")
    sag, n = F.num("sag"), F.int_("points_per_span")
    if pts is None:
        return None
    out = []
    for i in range(len(pts) - 1):
        seg = catenary_pts(pts[i], pts[i + 1], sag, n)
        out += seg if i == 0 else seg[1:]
    return out

def path_circle(F):
    c = Vector(F.vec("center", 3))
    r = F.num("radius")
    a0, a1, n = F.num("start"), F.num("end"), F.int_("points")
    A = axis_m(F.str_("axis")).to_3x3()
    if r is None:
        return None
    full = abs(a1 - a0 - 360) < 1e-6
    m = n if full else n + 1
    pts = [c + A @ (dir_of(a0 + (a1 - a0) * i / n) * r) for i in range(m)]
    return pts + ([c + A @ (dir_of(a0) * r)] if full else [])

def path_helix(F):
    c = Vector(F.vec("center", 3))
    r = F.num("radius")
    h, turns = F.num("height"), F.num("turns")
    if r is None or h is None or turns is None:
        return None
    ppt, a0 = F.int_("points_per_turn"), F.num("start")
    r2 = F.num("radius_end", r)
    A = axis_m(F.str_("axis")).to_3x3()
    n = max(2, int(turns * ppt))
    out = []
    for i in range(n + 1):
        t = i / n
        rr = r + (r2 - r) * t
        out.append(c + A @ (dir_of(a0 + 360 * turns * t) * rr + Vector((0, h * t, 0))))
    return out

def path_arc_up(F):
    a, b, h = F.vec("from", 3), F.vec("to", 3), F.num("height")
    if a is None or b is None or h is None:
        return None
    a, b, n = Vector(a), Vector(b), F.int_("points")
    return [a.lerp(b, t) + Vector((0, h * math.sin(math.pi * t), 0)) for t in (k / n for k in range(n + 1))]

PATHS = {"catenary": path_catenary, "chain": path_chain, "circle": path_circle, "helix": path_helix, "arc_up": path_arc_up}

def path_pts(spec, path):
    """道: [[x,y,z]…]・{catenary}・{chain}・{circle}・{helix}・{arc_up}"""
    if isinstance(spec, list):
        p = as_points(spec, 3, path)
        return None if p is None else [Vector(x) for x in p]
    if isinstance(spec, dict) and len(spec) == 1:
        k, v = next(iter(spec.items()))
        if k in PATHS:
            return PATHS[k](Fields(v, f"{path}.{k}", f"path.{k}"))
    err(path, "道は [[x,y,z]…]・{catenary}・{chain}・{circle}・{helix}・{arc_up} のどれか")
    return None

def resample(pts, spacing=None, count=None):
    """道の上に等間隔の点と向きを取る。"""
    L = [0.0]
    for i in range(1, len(pts)):
        L.append(L[-1] + (pts[i] - pts[i - 1]).length)
    total = L[-1]
    if total < 1e-9:
        return []
    if count is None:
        count = max(1, int(total / spacing + 1e-6)) + 1
    out = []
    for k in range(count):
        s = total * (k / (count - 1) if count > 1 else 0.5)
        j = 1
        while j < len(L) - 1 and L[j] < s:
            j += 1
        seg = max(L[j] - L[j - 1], 1e-9)
        p = pts[j - 1].lerp(pts[j], (s - L[j - 1]) / seg)
        out.append((p, (pts[j] - pts[j - 1]).normalized()))
    return out

def resample_closed(pts, n):
    P = [Vector((p[0], p[1], 0)) for p in pts] + [Vector((pts[0][0], pts[0][1], 0))]
    L = [0.0]
    for i in range(1, len(P)):
        L.append(L[-1] + (P[i] - P[i - 1]).length)
    out, j = [], 1
    for k in range(n):
        s = L[-1] * k / n
        while j < len(L) - 1 and L[j] < s:
            j += 1
        t = (s - L[j - 1]) / max(L[j] - L[j - 1], 1e-9)
        q = P[j - 1].lerp(P[j], t)
        out.append((q.x, q.y))
    return out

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
    for f, m in zip(g.f, g.m):
        try_face(bm, [vs[i] for i in f], mats.index(m))
    return bm, mats

def bm_to_geo(bm, mats, smooth):
    out = Geo()
    bm.verts.ensure_lookup_table()
    out.v = [v.co.copy() for v in bm.verts]
    for f in bm.faces:
        out.face([v.index for v in f.verts], mats[f.material_index], smooth)
    bm.free()
    return out

def try_face(bm, verts, mi):
    # 同じ頂点の組の面が 2 度来た時（重なった輪郭）だけ捨てる。ほかの誤りは上へ投げる
    if len(set(verts)) < 3:
        return
    if bm.faces.get(verts) is not None:
        return
    f = bm.faces.new(verts)
    f.material_index = mi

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
    return bm_geo(bm, mat, smooth=bev > 0)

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
    return bevel_geo(g, bev) if bev > 0 else g

def g_sweep(F, mat):
    pts = path_pts(F.raw("path"), f"{F.path}.path")
    r = F.num("radius")
    seg, rect = F.int_("segments"), F.vec("section", 2)
    r2 = F.num("radius_end", r)
    if pts is None:
        return Geo()
    return tube_geo(pts, r, seg, mat, rect, r2)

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

PRIM = {"torus": g_torus, "loft": g_loft, "box": g_box, "cylinder": g_cylinder, "sphere": g_sphere,
        "lathe": g_lathe, "extrude": g_extrude, "sweep": g_sweep, "quad": g_quad}

# ───────────────────────── 地形（高さの格子） ─────────────────────────
HEIGHTFIELDS = {}

def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a) if b != a else 0.0))
    return t * t * (3 - 2 * t)

def vnoise(x, z, seed):
    def h(i, j):
        n = (i * 374761393 + j * 668265263 + seed * 2147483647) & 0xffffffff
        n = (n ^ (n >> 13)) * 1274126177 & 0xffffffff
        return ((n ^ (n >> 16)) & 0xffff) / 65535.0
    xi, zi = math.floor(x), math.floor(z)
    fx, fz = x - xi, z - zi
    fx, fz = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
    a, b, c, d = h(xi, zi), h(xi + 1, zi), h(xi, zi + 1), h(xi + 1, zi + 1)
    return (a * (1 - fx) + b * fx) * (1 - fz) + (c * (1 - fx) + d * fx) * fz

def seg_dist(px, pz, pts):
    best = 1e9
    for i in range(len(pts) - 1):
        ax, az = pts[i][0], pts[i][1]
        bx, bz = pts[i + 1][0], pts[i + 1][1]
        dx, dz = bx - ax, bz - az
        L2 = dx * dx + dz * dz or 1e-9
        t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / L2))
        best = min(best, math.hypot(px - ax - t * dx, pz - az - t * dz))
    return best

def box_dist(qx, qz, R):
    return math.hypot(max(qx, 0), max(qz, 0)) + min(max(qx, qz), 0) - R

def shape_dist(shape, x, z):
    """area の輪郭から外へ出た距離（中は負）。"""
    if "circle" in shape:
        c = shape["circle"]
        return math.hypot(x - c[0], z - c[1]) - c[2]
    if "rounded_rect" in shape:
        cx, cz, w, d, R = shape["rounded_rect"]
        return box_dist(abs(x - cx) - (w / 2 - R), abs(z - cz) - (d / 2 - R), R)
    if "rect" in shape:
        x0, z0, x1, z1 = shape["rect"]
        return box_dist(abs(x - (x0 + x1) / 2) - abs(x1 - x0) / 2, abs(z - (z0 + z1) / 2) - abs(z1 - z0) / 2, 0.0)
    return 0.0

FEATURE_KINDS = ("island", "hill", "noise", "river", "flatten")

def read_features(F):
    out = []
    for i, ft in enumerate(F.raw("features")):
        p = f"{F.path}.features[{i}]"
        kind = ft.get("kind") if isinstance(ft, dict) else None
        if kind not in FEATURE_KINDS:
            err(p, f"kind は {' / '.join(FEATURE_KINDS)} のどれか")
            continue
        S = Fields(ft, p, f"feature.{kind}")
        out.append({k: S.raw(k) for k in S.props})
    return out

def island_height(ft, x, z):
    d = shape_dist(ft["shape"], x, z)
    mask = smoothstep(0.0, ft["shore"], -d)
    return ft["height"] * mask - ft["sea_depth"] * smoothstep(0.0, ft["shore"] * 1.5, d), mask

def add_height(ft, x, z, mask):
    if ft["kind"] == "hill":
        t = max(0.0, 1 - math.hypot(x - ft["at"][0], z - ft["at"][1]) / ft["radius"])
        return ft["height"] * t * t * (3 - 2 * t) * mask
    v, a, f, sc, seed = 0.0, 1.0, 1.0, ft["scale"], int(ft["seed"])
    for _ in range(int(ft["octaves"])):
        v += a * (vnoise(x / sc * f, z / sc * f, seed) - 0.5)
        a *= 0.5
        f *= 2.0
    return ft["amplitude"] * v * 2 * mask

def replace_height(ft, x, z, h):
    if ft["kind"] == "river":
        if len(ft["path"]) < 2:
            return h
        t = 1 - smoothstep(ft["width"] / 2, ft["width"] / 2 + ft["bank"], seg_dist(x, z, ft["path"]))
        return h * (1 - t) + (-ft["depth"]) * t
    t = 1 - smoothstep(ft["radius"], ft["radius"] + ft["blend"], math.hypot(x - ft["at"][0], z - ft["at"][1]))
    return h * (1 - t) + ft["height"] * t

def height_fn(feats, base):
    def height(x, z):
        h, mask = base, 1.0
        for ft in feats:
            if ft["kind"] == "island":
                dh, mask = island_height(ft, x, z)
                h += dh
        for ft in feats:
            if ft["kind"] in ("hill", "noise"):
                h += add_height(ft, x, z, mask)
        for ft in feats:
            if ft["kind"] in ("river", "flatten"):
                h = replace_height(ft, x, z, h)
        return h
    return height

def paint_ok(w, hm, slope, cx, cz, rivers):
    if "height_below" in w and not hm < w["height_below"]:
        return False
    if "height_above" in w and not hm > w["height_above"]:
        return False
    if "slope_above" in w and not slope > w["slope_above"]:
        return False
    if "near_river" in w and not any(len(rp) >= 2 and seg_dist(cx, cz, rp) < w["near_river"] for rp in rivers):
        return False
    return True

def read_paint(F):
    rules = []
    for i, pr in enumerate(F.raw("paint")):
        S = Fields(pr, f"{F.path}.paint[{i}]", "paint")
        m = S.str_("material")
        if m is not None:
            rules.append((m, S.raw("when")))
    return rules

def build_heightfield(F):
    size, center = F.vec("size", 2) or [50, 50], F.vec("center", 2)
    step = F.num("step")
    feats = read_features(F)
    rules, default_mat = read_paint(F), F.str_("material")
    height = height_fn(feats, F.num("base"))
    nx, nz = int(size[0] / step) + 1, int(size[1] / step) + 1
    x0, z0 = center[0] - size[0] / 2, center[1] - size[1] / 2
    g = Geo()
    H = [[height(x0 + i * step, z0 + j * step) for i in range(nx)] for j in range(nz)]
    idx = [[g.vert((x0 + i * step, H[j][i], z0 + j * step)) for i in range(nx)] for j in range(nz)]
    rivers = [ft["path"] for ft in feats if ft["kind"] == "river"]
    for j in range(nz - 1):
        for i in range(nx - 1):
            hs = [H[j][i], H[j][i + 1], H[j + 1][i + 1], H[j + 1][i]]
            slope, hm = (max(hs) - min(hs)) / step, sum(hs) / 4
            cx, cz = x0 + (i + 0.5) * step, z0 + (j + 0.5) * step
            m = next((mat for mat, w in rules if paint_ok(w, hm, slope, cx, cz, rivers)), default_mat)
            g.face([idx[j][i], idx[j + 1][i], idx[j + 1][i + 1], idx[j][i + 1]], m, True)
    wl = F.num("water_level")
    if wl is not None:
        node_for("WATER").geo.add(water_plane(center, max(size) / 2, wl))
    return g, height

def water_plane(center, m, wl):
    w = Geo()
    cx, cz = center
    q = [w.vert((cx - m, wl, cz - m)), w.vert((cx - m, wl, cz + m)), w.vert((cx + m, wl, cz + m)), w.vert((cx + m, wl, cz - m))]
    w.face(q, "water", False)
    return w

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

MID = {"tower": mid_tower, "roof": mid_roof, "arch_window": mid_arch_window, "plank_deck": mid_plank_deck,
       "post_row": mid_post_row, "rope": mid_rope, "tree": mid_tree, "rock": mid_rock}
# 開いた中身へ渡さず、外の group に付け直す欄（material は中くらいの部品が自分で読む）
PLACE_KEYS = ("name", "at", "rot", "scale", "yaw", "repeat", "vary", "mirror", "collider", "axis")
DEFS = {}

# ───────────────────────── 並べる・揺らす ─────────────────────────
def rep_radial(rep, path):
    R = Fields(rep["radial"], f"{path}.radial", "repeat.radial")
    n = R.int_("count") or 1
    r, a0, a1 = R.num("radius"), R.num("start"), R.num("end")
    c, face = Vector(R.vec("center", 3)), R.raw("face_out")
    A = axis_m(R.str_("axis"))
    full = abs(a1 - a0 - 360) < 1e-6
    out = []
    for k in range(n):
        a = a0 + (a1 - a0) * (k / n if full else (k / (n - 1) if n > 1 else 0.5))
        M = Matrix.Translation(c) @ A @ Matrix.Translation(dir_of(a) * r)
        out.append(M @ yaw_m(a) @ A.inverted() if face else M @ A.inverted())
    return out

def rep_along(rep, path):
    F = Fields(rep, path, "repeat.along")
    pts = path_pts(F.raw("along"), f"{path}.along")
    sp, cnt, follow = F.num("spacing"), F.int_("count"), F.raw("follow")
    if pts is None:
        return []
    if sp is None and cnt is None:
        err(path, "along には spacing か count を書く")
        sp = 1.0
    return [Matrix.Translation(p) @ frame_along(t) if follow else Matrix.Translation(p) for p, t in resample(pts, sp, cnt)]

def rep_points(rep, path):
    pts = as_points(rep["points"], 3, f"{path}.points", 1) or []
    return [Matrix.Translation(Vector(p)) for p in pts]

def rep_placements(rep, path):
    out = []
    for i, p in enumerate(rep["placements"]):
        P = Fields(p, f"{path}.placements[{i}]", "repeat.placement")
        out.append(Matrix.Translation(Vector(P.vec("at", 3))) @ yaw_m(P.num("yaw")))
    return out

def rep_grid(rep, path):
    G = Fields(rep["grid"], f"{path}.grid", "repeat.grid")
    cnt, sp = G.vec("count", 2), G.vec("spacing", 2)
    A = axis_m(G.str_("axis")).to_3x3()
    out = []
    for j in range(int(cnt[1])):
        for i in range(int(cnt[0])):
            out.append(Matrix.Translation(A @ Vector(((i - (cnt[0] - 1) / 2) * sp[0], 0, (j - (cnt[1] - 1) / 2) * sp[1]))))
    return out

def scatter_xz(area, rng):
    if "circle" in area:
        cx, cz, r = area["circle"]
        a, rr = rng.uniform(0, 2 * math.pi), r * math.sqrt(rng.random())
        return cx + rr * math.cos(a), cz + rr * math.sin(a)
    x0, z0, x1, z1 = area["rect"]
    return rng.uniform(x0, x1), rng.uniform(z0, z1)

def rep_scatter(rep, path):
    S = Fields(rep["scatter"], f"{path}.scatter", "repeat.scatter")
    n, md = S.int_("count") or 0, S.num("min_distance")
    area, avoid, on, hr = S.raw("area"), S.raw("avoid"), S.str_("on"), S.vec("height_range", 2)
    if "circle" not in area and "rect" not in area:
        err(f"{path}.scatter.area", "{circle:[x,z,r]} か {rect:[x0,z0,x1,z1]}")
        return []
    rng = random.Random(S.int_("seed"))
    hf = HEIGHTFIELDS.get(on) if on else None
    if on and hf is None:
        err(f"{path}.scatter.on", f"地形 '{on}' が先に無い（heightfield を前に書き、name を合わせる）")
    got, tries = [], 0
    while len(got) < n and tries < n * 200:
        tries += 1
        x, z = scatter_xz(area, rng)
        if any(shape_dist(av, x, z) < 0 for av in avoid):
            continue
        if any(math.hypot(x - p[0], z - p[1]) < md for p in got):
            continue
        y = hf(x, z) if hf else 0.0
        if hr and not (hr[0] <= y <= hr[1]):
            continue
        got.append((x, z, y))
    if len(got) < n:
        warn(path, f"scatter は {n} 個のうち {len(got)} 個しか置けなかった（広さ・間隔・高さの範囲を見直す）")
    return [Matrix.Translation(Vector((x, y, z))) for x, z, y in got]

def rep_count(rep, path):
    F = Fields(rep, path, "repeat.count")
    st = Vector(F.vec("step", 3))
    return [Matrix.Translation(st * k) for k in range(F.int_("count") or 1)]

# 選ぶ順は schema の repeat の oneOf と同じ（along と count を両方持つ物は along）
REPEATS = (("radial", rep_radial), ("along", rep_along), ("points", rep_points), ("placements", rep_placements),
           ("grid", rep_grid), ("scatter", rep_scatter), ("count", rep_count))

def placements(rep, path):
    """repeat → 置き方の行列の列。"""
    if rep is None:
        return [Matrix.Identity(4)]
    for key, fn in REPEATS:
        if isinstance(rep, dict) and key in rep:
            return fn(rep, path)
    err(path, "repeat の形が分からない（radial / along / points / placements / grid / scatter / count）")
    return [Matrix.Identity(4)]

def apply_vary(Ms, vary, path):
    if vary is None:
        return Ms
    F = Fields(vary, path, "vary")
    sc, yw, off, tilt = F.vec("scale", 2), F.vec("yaw", 2), F.vec("offset", 3), F.num("tilt")
    rng = random.Random(F.int_("seed"))
    out = []
    for M in Ms:
        s = rng.uniform(sc[0], sc[1])
        V = Matrix.Translation(Vector([rng.uniform(-o, o) for o in off])) @ yaw_m(rng.uniform(yw[0], yw[1])) \
            @ Matrix.Rotation(math.radians(rng.uniform(-tilt, tilt)), 4, 'X') @ Matrix.Rotation(math.radians(rng.uniform(-tilt, tilt)), 4, 'Z') @ Matrix.Diagonal((s, s, s, 1))
        out.append(M @ V)
    return out

# ───────────────────────── 組み立て ─────────────────────────
class Node:
    def __init__(self, name):
        self.name, self.geo = name, Geo()

NODES = {}
NODE_ORDER = []
COLLIDERS = []
STATS = {"parts": 0, "levels": {"fine": 0, "mid": 0}}

def node_for(name):
    if name not in NODES:
        NODES[name] = Node(name)
        NODE_ORDER.append(name)
    return NODES[name]

class Ctx:
    """部品を組む時に親から受け継ぐ物。"""

    def __init__(self, M, node_name, expanded, mat):
        self.M, self.node_name, self.expanded, self.mat = M, node_name, expanded, mat

def local_m(F, t):
    rot, yw = F.vec("rot", 3), F.num("yaw")
    if yw is not None:
        r = rot or [0, 0, 0]
        rot = [r[0], r[1] + yw, r[2]]
    L = xform(F.vec("at", 3), rot, F.vec("scale", 3))
    # extrude の axis は押し出す向きで、部品を倒す axis ではない
    return L if t == "extrude" else L @ axis_m(F.str_("axis", "y"))

def instances(F, path):
    insts = apply_vary(placements(F.raw("repeat"), f"{path}.repeat"), F.raw("vary"), f"{path}.vary")
    mirror = F.str_("mirror")
    if mirror:
        mm = Matrix.Diagonal((-1 if mirror == "x" else 1, 1, -1 if mirror == "z" else 1, 1))
        insts = insts + [mm @ M for M in insts]
    return insts

def wrap_group(d, child):
    w = {"type": "group", "children": [child]}
    for k in PLACE_KEYS:
        if k in d:
            w[k] = d[k]
    return w

def build_use(d, path, ctx):
    F = Fields(d, path, "use")
    ref = F.str_("def")
    if ref not in DEFS:
        near = difflib.get_close_matches(str(ref), list(DEFS), 1)
        err(path, f"defs に '{ref}' が無い" + (f"（'{near[0]}' のこと？）" if near else ""))
        return
    body = dict(DEFS[ref])
    body.update(F.raw("with") or {})
    w = wrap_group(d, body)
    if "material" in d:
        w["material"] = d["material"]
    build_item(w, f"{path}<use {ref}>", ctx)

def build_mid(d, path, ctx):
    t = d["type"]
    STATS["levels"]["mid"] += 1
    sub = MID[t](Fields({k: v for k, v in d.items() if k not in PLACE_KEYS}, path, t))
    build_item(wrap_group(d, sub), f"{path}<{t}>", ctx)

def collect_new_verts(before):
    return [p for k, n in NODES.items() if not k.startswith("COL_") for p in n.geo.v[before.get(k, 0):]]

def build_group(d, F, path, ctx, target, insts, L):
    kids = F.raw("children")
    mat = d["material"] if "material" in d else ctx.mat
    collider = F.str_("collider")
    out_kids = []
    for M in insts:
        before = {k: len(n.geo.v) for k, n in NODES.items()}
        for i, c in enumerate(kids):
            tmp = []
            build_item(c, f"{path}.children[{i}]", Ctx(ctx.M @ M @ L, ctx.node_name, tmp, mat))
            if M is insts[0]:
                out_kids += tmp
        new = collect_new_verts(before) if collider in ("box", "mesh") else []
        if new:
            lo, hi = bbox_of(new)
            COLLIDERS.append((f"COL_{target.name}_{len(COLLIDERS):03d}", Matrix.Translation((lo + hi) / 2), (hi - lo) / 2))
    e = dict(d)
    e["children"] = out_kids
    ctx.expanded.append(e)

def build_prim(d, F, path, ctx, target, insts, L):
    t = d["type"]
    g = PRIM[t](F, F.str_("material", ctx.mat or "default"))
    if g.uv01:
        target.geo.uv01 = True
    for M in insts:
        target.geo.add(g, ctx.M @ M @ L)
    collider = F.str_("collider")
    if collider == "box":
        lo, hi = g.bbox()
        c, half = (lo + hi) / 2, (hi - lo) / 2
        for M in insts:
            COLLIDERS.append((f"COL_{target.name}_{len(COLLIDERS):03d}", ctx.M @ M @ L @ Matrix.Translation(c), half))
    elif collider == "mesh":
        cn = node_for(f"COL_{target.name}")
        for M in insts:
            cn.geo.add(g, ctx.M @ M @ L)
    ctx.expanded.append(d)

def unknown_type(t, path):
    names = list(PRIM) + list(MID) + ["group", "use", "heightfield"]
    near = difflib.get_close_matches(str(t), names, 1)
    err(path, f"type '{t}' は無い" + (f"（'{near[0]}' のこと？）" if near else "") + f"。使えるのは {', '.join(names)}")

def build_item(d, path, ctx):
    if not isinstance(d, dict):
        err(path, "部品は {type: …} の形にする")
        return
    t = d.get("type")
    if t == "use":
        build_use(d, path, ctx)
        return
    if t in MID:
        build_mid(d, path, ctx)
        return
    if t not in PRIM and t not in ("group", "heightfield"):
        unknown_type(t, path)
        return
    F = Fields(d, path, t)
    L = local_m(F, t)
    node_name = d.get("name") or ctx.node_name
    ctx = Ctx(ctx.M, node_name, ctx.expanded, ctx.mat)
    target = node_for(node_name or "Shape")
    STATS["parts"] += 1
    STATS["levels"]["fine"] += 1
    if t == "heightfield":
        g, hfun = build_heightfield(F)
        HEIGHTFIELDS[d.get("name") or "Terrain"] = hfun
        target.geo.add(g, ctx.M @ L)
        ctx.expanded.append(d)
        return
    insts = instances(F, path)
    if t == "group":
        build_group(d, F, path, ctx, target, insts, L)
    else:
        build_prim(d, F, path, ctx, target, insts, L)

# ───────────────────────── Blender へ ─────────────────────────
def to_blender(p):
    return (p.x, -p.z, p.y)

def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))

def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

DEFAULT_COLORS = {"default": "#c8c8c8", "plaster": "#f3e7d9", "trim": "#fbf7f0", "roof": "#d98c7a", "stone": "#b9ab98", "gold": "#e7c46a",
                  "planks": "#b98a5e", "wood_dark": "#6a4f45", "bark": "#6f5440", "leaf": "#6fa65a", "rope": "#c9a877", "rock": "#8f8a84",
                  "grass": "#88b860", "sand": "#e6d2a8", "riverbed": "#7d7466", "metal": "#2a2c30", "lamp_glow": "#ffe2b0", "window_glow": "#ffc98a",
                  "glass": "#b4d4e6", "door": "#8fd0bc", "water": "#2e6e7a", "collision": "#ff00ff", "screen": "#101418"}
MATS = {}

def get_mat(name, catalog):
    if name in MATS:
        return MATS[name]
    if name not in catalog and name not in DEFAULT_COLORS:
        warn("materials", f"材質 '{name}' が無いのでマゼンタで塗った")
    S = Fields(catalog.get(name, {}), f"materials.{name}", "material")
    rgb = [srgb_to_lin(c) for c in hex_rgb(S.str_("color", DEFAULT_COLORS.get(name, "#ff00ff")))]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = S.num("roughness")
    b.inputs["Metallic"].default_value = S.num("metallic")
    emission = S.num("emission")
    if emission or name.endswith("_glow"):
        b.inputs["Emission Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = emission or 2.0
    alpha = S.num("alpha")
    m.diffuse_color = (*rgb, alpha)
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        m.surface_render_method = "BLENDED"
    MATS[name] = m
    return m

def mesh_object(nm, g, catalog):
    me = bpy.data.meshes.new(nm)
    names = list(dict.fromkeys(g.m))
    me.from_pydata([to_blender(p) for p in g.v], [], [list(f) for f in g.f])
    me.update()
    for n_ in names:
        me.materials.append(get_mat(n_, catalog))
    me.polygons.foreach_set("material_index", [names.index(m) for m in g.m])
    me.polygons.foreach_set("use_smooth", g.sm)
    box_uv(me, g.uv01)
    if any(g.sm):
        me.set_sharp_from_angle(angle=math.radians(40))
    return bpy.data.objects.new(nm, me)

def collider_objects(coll_col):
    if not COLLIDERS:
        return
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    unit = bpy.data.meshes.new("COL_unit")
    bm.to_mesh(unit)
    bm.free()
    conv = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    for nm, M, half in COLLIDERS:
        ob = bpy.data.objects.new(nm, unit)
        ob.matrix_world = conv @ M @ Matrix.Diagonal((half.x, half.y, half.z, 1))
        coll_col.objects.link(ob)

def make_objects(catalog, coll_vis, coll_col):
    obs = []
    for nm in NODE_ORDER:
        g = NODES[nm].geo
        if not g.f:
            continue
        ob = mesh_object(nm, g, catalog)
        (coll_col if nm.startswith("COL_") else coll_vis).objects.link(ob)
        obs.append(ob)
    collider_objects(coll_col)
    return obs

def box_uv(me, uv01):
    uvl = me.uv_layers.new(name="UVMap")
    if uv01:
        for p in me.polygons:
            for k, li in enumerate(p.loop_indices):
                uvl.data[li].uv = ((0, 0), (1, 0), (1, 1), (0, 1))[k % 4]
        return
    for p in me.polygons:
        n = p.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            u, w = ((v.y, v.z) if ax == 0 else (v.x, v.z) if ax == 1 else (v.x, v.y))
            uvl.data[li].uv = (u / 2.0, w / 2.0)

# ───────────────────────── 4 方向の確かめの絵 ─────────────────────────
TILE_W, TILE_H = 800, 600

def setup_render(scene, R):
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_shadows, sh.show_cavity, sh.show_object_outline = True, False, True
    scene.display.shadow_focus = 0.2
    scene.render.resolution_x, scene.render.resolution_y = TILE_W, TILE_H
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("W")
    scene.world = world
    world.color = (0.62, 0.68, 0.74)
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens, cam_data.clip_end = 40, R * 20
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam

def render4(path_png, obs):
    scene = bpy.context.scene
    pts = [ob.matrix_world @ Vector(c) for ob in obs for c in ob.bound_box]
    if not pts:
        return
    lo, hi = bbox_of(pts)
    c, R = (lo + hi) / 2, max((hi - lo).length / 2, 0.5)
    cam = setup_render(scene, R)
    tiles = []
    for k, az in enumerate((30, 120, 210, 300)):
        a, el = math.radians(az), math.radians(28)
        eye = c + Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el))) * R * 2.35
        cam.location = eye
        cam.rotation_euler = (c - eye).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = f"{path_png}.{k}.png"
        bpy.ops.render.render(write_still=True)
        tiles.append(scene.render.filepath)
    compose_tiles(path_png, tiles)

def compose_tiles(path_png, tiles):
    import numpy as np
    W, H = TILE_W, TILE_H
    big = np.zeros((H * 2, W * 2, 4), dtype=np.float32)
    for k, f in enumerate(tiles):
        img = bpy.data.images.load(f)
        a = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)
        row, col = 1 - k // 2, k % 2
        big[row * H:(row + 1) * H, col * W:(col + 1) * W] = a
        bpy.data.images.remove(img)
        os.remove(f)
    out = bpy.data.images.new("grid", W * 2, H * 2, alpha=True)
    out.pixels.foreach_set(big.ravel())
    out.filepath_raw, out.file_format = path_png, "PNG"
    out.save()

# ───────────────────────── 書き出し ─────────────────────────
def export_glb(path, objs, materials=True):
    for o in bpy.data.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    opts = {} if materials else {"export_materials": "NONE"}
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, **opts)

def visible_bbox():
    lo, hi = bbox_of([p for k, n in NODES.items() if not k.startswith("COL_") for p in n.geo.v])
    return [[round(lo.x, 4), round(lo.y, 4), round(lo.z, 4)], [round(hi.x, 4), round(hi.y, 4), round(hi.z, 4)]]

def write_report(path, obs):
    rep = {"errors": ERRORS, "warnings": WARNINGS, "nodes": [o.name for o in obs], "colliders": len(COLLIDERS),
           "vertices": sum(len(o.data.vertices) for o in obs), "bbox": visible_bbox(),
           "parts": STATS["parts"], "levels": STATS["levels"]}
    with open(path, "w") as fh:
        json.dump(rep, fh, ensure_ascii=False, indent=1)
    return rep

def build_scene(doc):
    DEFS.update(doc.get("defs", {}))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    cv = bpy.data.collections.new("VIS")
    scene.collection.children.link(cv)
    cc = bpy.data.collections.new("COL")
    scene.collection.children.link(cc)
    expanded = []
    for i, p in enumerate(doc.get("parts", [])):
        build_item(p, f"parts[{i}]", Ctx(Matrix.Identity(4), None, expanded, None))
    obs = make_objects(doc.get("materials", {}), cv, cc)
    cc.hide_render = True
    return obs, cc, expanded

def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(argv) < 5:
        print("使い方: blender -b --python build.py -- <doc.json> <glb_dir> <report_dir> <base> <schema.json> [--expand] [--no-render]")
        sys.exit(2)
    src, glb_dir, rep_dir, base, schema = argv[:5]
    load_spec(schema)
    with open(src) as fh:
        doc = json.load(fh)
    obs, cc, expanded = build_scene(doc)
    if "--expand" in argv:
        with open(f"{rep_dir}/{base}.expanded.json", "w") as fh:
            json.dump({"version": 1, "title": doc.get("title", ""), "materials": doc.get("materials", {}), "parts": expanded}, fh, ensure_ascii=False, indent=1)
    vis = [o for o in obs if not o.name.startswith("COL_")]
    export_glb(f"{glb_dir}/{base}.glb", vis)
    if cc.objects:
        export_glb(f"{glb_dir}/{base}.col.glb", list(cc.objects), materials=False)
    if "--no-render" not in argv:
        render4(f"{rep_dir}/{base}.png", vis)
    write_report(f"{rep_dir}/{base}.report.json", obs)
    sys.exit(1 if ERRORS else 0)

main()
