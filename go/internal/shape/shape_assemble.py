# 並べる・揺らす・部品を組んでノードへ入れる。
import math, random, difflib, copy
from mathutils import Vector, Matrix
from shape_core import *
from shape_paths import *
from shape_prims import PRIM
from shape_terrain import build_heightfield, shape_dist, seg_dist
from shape_mid import MID, PLACE_KEYS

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
    ring_axis = belt_axis(F.raw("along"))
    normal = F.vec("normal", 3)
    normal = Vector(normal) if normal is not None else ring_axis
    if ring_axis is not None:
        return [place_along(p, t, follow, normal) for p, t in ring_samples(pts, sp, cnt)]
    return [place_along(p, t, follow, normal) for p, t in resample(pts, sp, cnt)]

def ring_samples(pts, sp, cnt):
    """輪の道（belt）に等間隔に置く。間隔は輪の長さを割り切れるように縮め、最初と重なる最後の 1 つは置かない。"""
    total = sum((pts[i] - pts[i - 1]).length for i in range(1, len(pts)))
    n = cnt if cnt is not None else max(1, round(total / sp))
    return resample(pts, count=n + 1)[:-1]

def place_along(p, t, follow, normal):
    if not follow:
        return Matrix.Translation(p)
    if normal is None or abs(t.normalized().dot(normal.normalized())) > 0.999:
        return Matrix.Translation(p) @ frame_along(t)
    x = t.normalized()
    z = (normal - x * x.dot(normal)).normalized()
    y = z.cross(x)
    M = Matrix.Identity(4)
    for i in range(3):
        M[i][0], M[i][1], M[i][2] = x[i], y[i], z[i]
    return Matrix.Translation(p) @ M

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
    cnt, sp = G.raw("count") + [1], G.raw("spacing") + [0]
    A = axis_m(G.str_("axis")).to_3x3()
    out = []
    for k in range(int(cnt[2])):
        for j in range(int(cnt[1])):
            for i in range(int(cnt[0])):
                q = Vector(((i - (cnt[0] - 1) / 2) * sp[0], k * sp[2], (j - (cnt[1] - 1) / 2) * sp[1]))
                out.append(Matrix.Translation(A @ q))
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
    ar = S.num("avoid_rivers")
    if "circle" not in area and "rect" not in area:
        err(f"{path}.scatter.area", "{circle:[x,z,r]} か {rect:[x0,z0,x1,z1]}")
        return []
    rng = random.Random(S.int_("seed"))
    hf = HEIGHTFIELDS.get(on) if on else None
    if on and hf is None:
        err(f"{path}.scatter.on", f"地形 '{on}' が先に無い（heightfield を前に書き、name を合わせる）")
    if ar is not None and hf is None:
        err(f"{path}.scatter.avoid_rivers", "on に川のある地形の name を書く")
    got, tries = [], 0
    while len(got) < n and tries < n * 200:
        tries += 1
        x, z = scatter_xz(area, rng)
        if any(shape_dist(av, x, z) < 0 for av in avoid) or near_river(hf, x, z, ar):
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

def near_river(hf, x, z, margin):
    """地形の川の岸（川幅の半分＋bank）から margin m の内か。"""
    if margin is None or hf is None:
        return False
    return any(len(p) >= 2 and seg_dist(x, z, p) < reach + margin for p, reach in hf.rivers)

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

def build_marker(d, F, path, ctx):
    name = d.get("name") or ""
    base = name if name.startswith("MK_") else f"MK_{name}"
    light = marker_light(d, base, path)
    Ms = [ctx.M @ M @ local_m(F, "marker") for M in instances(F, path)]
    for i, M in enumerate(Ms):
        MARKERS.append((base if len(Ms) == 1 else f"{base}_{i}", M, light))
    ctx.expanded.append(d)

def marker_light(d, base, path):
    if "light" not in d:
        return None
    L = Fields(d["light"], f"{path}.light", "light")
    if not base.startswith("MK_lamp_"):
        warn(f"{path}.name", f"灯りの印は name を lamp_<名前> にする（ノードが {base} になり、ゲームの nodesWithPrefix(\"MK_lamp_\") に掛からない）")
    return {"kind": L.str_("kind"), "color": L.str_("color"), "range": L.num("range"),
            "intensity": L.num("intensity"), "baked": bool(L.raw("baked"))}

def unknown_type(t, path):
    names = list(PRIM) + list(MID) + ["group", "use", "heightfield", "marker"]
    near = difflib.get_close_matches(str(t), names, 1)
    err(path, f"type '{t}' は無い" + (f"（'{near[0]}' のこと？）" if near else "") + f"。使えるのは {', '.join(names)}")

def varies_fields(d):
    v = d.get("vary")
    return isinstance(v, dict) and (v.get("seed_step") or v.get("fields") or v.get("values"))

def vary_target(di):
    """seed_step と fields を当てる dict（use なら with、ほかは部品そのもの）。"""
    if di.get("type") != "use":
        return di
    di["with"] = dict(di.get("with") or {})
    return di["with"]

def varied_value(rng, kind, k, lo, hi):
    if SPEC.get(kind, {}).get("props", {}).get(k, {}).get("type") == "integer":
        return rng.randint(int(round(lo)), int(round(hi)))
    return rng.uniform(lo, hi)

def build_varied(d, path, ctx):
    """vary の seed_step・fields: 並べた 1 つずつを、seed と欄を変えた別の部品として組む。"""
    F = Fields(d, path, "common")
    V = Fields(d["vary"], f"{path}.vary", "vary")
    step, fields, values = V.int_("seed_step"), V.raw("fields"), V.raw("values")
    rng = random.Random(V.int_("seed") * 7919 + 1)
    kind = d.get("type")
    base_seed = None
    for i, M in enumerate(instances(F, path)):
        di = {k: copy.deepcopy(v) for k, v in d.items() if k not in ("repeat", "vary", "mirror")}
        tgt = vary_target(di)
        if step:
            if base_seed is None:
                base_seed = int(tgt.get("seed", DEFS.get(di.get("def"), {}).get("seed", 0) if kind == "use" else 0))
                if kind != "use" and "seed" not in SPEC.get(kind, {}).get("props", {}):
                    warn(f"{path}.vary.seed_step", f"{kind} に seed の欄が無いので形は変わらない")
            tgt["seed"] = base_seed + i * step
        for k in sorted(fields):
            lo, hi = fields[k]
            tgt[k] = varied_value(rng, kind, k, lo, hi)
        for k in sorted(values):
            tgt[k] = copy.deepcopy(values[k][i % len(values[k])])
        build_item(di, f"{path}#{i}", Ctx(ctx.M @ M, ctx.node_name, ctx.expanded, ctx.mat))

def build_item(d, path, ctx):
    if not isinstance(d, dict):
        err(path, "部品は {type: …} の形にする")
        return
    if varies_fields(d):
        build_varied(d, path, ctx)
        return
    t = d.get("type")
    if t == "use":
        build_use(d, path, ctx)
        return
    if t in MID:
        build_mid(d, path, ctx)
        return
    if t not in PRIM and t not in ("group", "heightfield", "marker"):
        unknown_type(t, path)
        return
    F = Fields(d, path, t)
    if t == "marker":
        build_marker(d, F, path, ctx)
        return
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
