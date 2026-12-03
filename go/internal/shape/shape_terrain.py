# 高さの格子の地形。
import math
from shape_core import *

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
    if "path" in shape:
        return seg_dist(x, z, shape["path"]) - shape["width"] / 2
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

def seg_nearest(px, pz, pts):
    """道 [[x, z]…] の一番近い点までの距離と、そこまでの道の長さ。"""
    best, best_s, s0 = 1e9, 0.0, 0.0
    for i in range(len(pts) - 1):
        ax, az = pts[i][0], pts[i][1]
        dx, dz = pts[i + 1][0] - ax, pts[i + 1][1] - az
        L = math.hypot(dx, dz) or 1e-9
        t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / (L * L)))
        d = math.hypot(px - ax - t * dx, pz - az - t * dz)
        if d < best:
            best, best_s = d, s0 + t * L
        s0 += L
    return best, best_s

def river_bed(ft, pre):
    """川の底の高さを道の長さごとに: 上流から地面の一番低かった所を引き継ぎ、下流へ行くほど下がる（登らない）。"""
    pts, out, s0, low = ft["path"], [], 0.0, None
    for i in range(len(pts) - 1):
        (ax, az), (bx, bz) = pts[i][:2], pts[i + 1][:2]
        L = math.hypot(bx - ax, bz - az)
        n = max(1, int(L))
        for k in range(n + (1 if i == len(pts) - 2 else 0)):
            t = k / n
            h = pre(ax + (bx - ax) * t, az + (bz - az) * t)
            low = h if low is None else min(low, h)
            out.append((s0 + L * t, low - ft["depth"]))
        s0 += L
    return out

def bed_at(bed, s):
    for (s0, h0), (s1, h1) in zip(bed, bed[1:]):
        if s <= s1:
            return h0 + (h1 - h0) * (s - s0) / max(s1 - s0, 1e-9)
    return bed[-1][1]

def replace_height(ft, x, z, h, bed=None):
    if ft["kind"] == "river":
        if len(ft["path"]) < 2:
            return h
        d, s = seg_nearest(x, z, ft["path"])
        t = 1 - smoothstep(ft["width"] / 2, ft["width"] / 2 + ft["bank"], d)
        return h * (1 - t) + (bed_at(bed, s) if bed else -ft["depth"]) * t
    t = 1 - smoothstep(ft["radius"], ft["radius"] + ft["blend"], math.hypot(x - ft["at"][0], z - ft["at"][1]))
    return h * (1 - t) + ft["height"] * t

def pre_height_fn(feats, base):
    """川と平らにする所を当てる前の高さ（島・丘・揺らぎ）。"""
    def pre(x, z):
        h, mask = base, 1.0
        for ft in feats:
            if ft["kind"] == "island":
                dh, mask = island_height(ft, x, z)
                h += dh
        for ft in feats:
            if ft["kind"] in ("hill", "noise"):
                h += add_height(ft, x, z, mask)
        return h
    return pre

def height_fn(feats, base):
    pre = pre_height_fn(feats, base)
    beds = [river_bed(ft, pre) if ft["kind"] == "river" and ft["downhill"] and len(ft["path"]) >= 2 else None for ft in feats]

    def height(x, z):
        h = pre(x, z)
        for ft, bed in zip(feats, beds):
            if ft["kind"] in ("river", "flatten"):
                h = replace_height(ft, x, z, h, bed)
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
    height.rivers = [(ft["path"], ft["width"] / 2 + ft["bank"]) for ft in feats if ft["kind"] == "river"]
    return g, height

def water_plane(center, m, wl):
    w = Geo()
    cx, cz = center
    q = [w.vert((cx - m, wl, cz - m)), w.vert((cx - m, wl, cz + m)), w.vert((cx + m, wl, cz + m)), w.vert((cx + m, wl, cz - m))]
    w.face(q, "water", False)
    return w
