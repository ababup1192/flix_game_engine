# 台本の土台: 誤りの集め方・schema の欄の決まり・形の入れ物・行列・組んだノードの置き場。
# 座標は engine と同じ Y が上（x 右・y 上・z 手前）・m。方位角は 0 = +z（手前）・90 = +x。
import json, math, copy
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

# ───────────────────────── 組んだノードと地形・defs の置き場 ─────────────────────────
class Node:
    def __init__(self, name):
        self.name, self.geo = name, Geo()

NODES = {}
NODE_ORDER = []
COLLIDERS = []
MARKERS = []
STATS = {"parts": 0, "levels": {"fine": 0, "mid": 0}}
HEIGHTFIELDS = {}
DEFS = {}

def node_for(name):
    if name not in NODES:
        NODES[name] = Node(name)
        NODE_ORDER.append(name)
    return NODES[name]
