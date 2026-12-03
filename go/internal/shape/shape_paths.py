# 輪郭（2D の点の列）と道（3D の点の列）。
import math
from mathutils import Vector
from shape_core import *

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
