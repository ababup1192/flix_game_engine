# ベイク: AO と baked の灯りの光を、角ごとの頂点の色（glb の COLOR_0）へ。
# COLOR_0 は画面の値の 0.5 を 1 倍とし、線形の値で書く（engine は線形で読んで画面の値へ戻し、scaleVertexColors(2.0) で 1 倍に戻す）。
import bpy, bmesh, math
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from shape_core import *
from shape_output import Y_UP_TO_BLENDER, hex_rgb, srgb_to_lin, lights_of_markers

BAKE_LAYER = "Col"
PREVIEW_LAYER = "Preview"
RAY_EPS = 1e-3

def lin_to_srgb(c):
    c = min(max(c, 0.0), 1.0)
    return c * 12.92 if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055

def hemisphere_dirs(n):
    """+z を真上にした半球の向き n 本（余弦で重みを付けた黄金角の並び）。
    WhyNot: 乱数で向きを選ばないのは、組むたびに頂点の色が揺れて glb のバイトが変わるため。"""
    ga = math.pi * (3 - math.sqrt(5))
    out = []
    for i in range(n):
        r = math.sqrt((i + 0.5) / n)
        out.append((r * math.cos(i * ga), r * math.sin(i * ga), math.sqrt(max(0.0, 1 - r * r))))
    return out

def falloff(d, rng):
    """届く距離で 0 になる弱まり（距離の割合の 2 乗で落とす）。"""
    t = max(0.0, 1.0 - d / rng)
    return t * t

def baked_lamps():
    out = []
    for nm, M, light in MARKERS:
        if light and light["baked"]:
            rgb = hex_rgb(light["color"])
            out.append(((Y_UP_TO_BLENDER @ M).to_translation(), rgb, light["range"], light["intensity"]))
    return out

def wants_bake(doc):
    return "bake" in doc or any(l["baked"] for l in lights_of_markers().values())

def scene_bvh(obs):
    verts, polys = [], []
    for ob in obs:
        mw, base = ob.matrix_world, len(verts)
        verts += [mw @ v.co for v in ob.data.vertices]
        polys += [[base + i for i in p.vertices] for p in ob.data.polygons]
    return BVHTree.FromPolygons(verts, polys)

MAX_SPLIT_PASSES = 8

def split_long_edges(ob, cell):
    """cell より長い辺を半分に割り続け、大きな面の中にも頂点を置く（頂点の色は頂点の間をなめらかにつなぐだけなので）。"""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for _ in range(MAX_SPLIT_PASSES):
        long_edges = [e for e in bm.edges if e.calc_length() > cell]
        if not long_edges:
            break
        bmesh.ops.subdivide_edges(bm, edges=long_edges, cuts=1, use_grid_fill=True)
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()

class Baker:
    def __init__(self, doc, obs):
        B = Fields(doc.get("bake", {}), "bake", "bake")
        self.ao_on = "bake" in doc and bool(B.raw("ao"))
        self.ao_distance, self.ao_strength = B.num("ao_distance"), B.num("ao_strength")
        self.dirs = hemisphere_dirs(B.int_("samples"))
        self.lamps = baked_lamps()
        self.ambient = B.num("ambient") if self.lamps else 1.0
        self.tree = scene_bvh(obs)

    def ao(self, o, n):
        if not self.ao_on:
            return 1.0
        t = n.orthogonal().normalized()
        b = n.cross(t)
        hits = sum(1 for x, y, z in self.dirs if self.tree.ray_cast(o, t * x + b * y + n * z, self.ao_distance)[0] is not None)
        return 1.0 - self.ao_strength * hits / len(self.dirs)

    def light(self, o, n):
        rgb = [self.ambient] * 3
        for pos, color, rng, intensity in self.lamps:
            to = pos - o
            d = to.length
            if d <= RAY_EPS or d >= rng:
                continue
            l = to / d
            ndl = n.dot(l)
            if ndl <= 0 or self.tree.ray_cast(o, l, d - RAY_EPS)[0] is not None:
                continue
            k = intensity * ndl * falloff(d, rng)
            rgb = [rgb[i] + color[i] * k for i in range(3)]
        return rgb

    def screen_value(self, p, n, inward):
        """角 1 つの頂点の色（画面の値・0.5 が 1 倍）。
        WhyNot: 線の出どころを法線の向きだけでずらさないのは、地面に接する角が地面の面の上に乗ったままになり、
        上へ向かう線まで距離 0 で地面に当たって真っ黒になるため。面の内へも少しずらす。"""
        o = p + n * RAY_EPS + inward * RAY_EPS
        a = self.ao(o, n)
        return [min(max(0.5 * a * c, 0.0), 1.0) for c in self.light(o, n)]

def bake_object(baker, ob, seen):
    me, mw = ob.data, ob.matrix_world
    nrm = mw.to_3x3().inverted_safe().transposed()
    attr = me.color_attributes.new(BAKE_LAYER, "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = attr
    cache = {}
    for poly in me.polygons:
        center = mw @ poly.center
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            n = (nrm @ me.corner_normals[li].vector).normalized()
            key = (vi, round(n.x, 3), round(n.y, 3), round(n.z, 3))
            if key not in cache:
                p = mw @ me.vertices[vi].co
                cache[key] = baker.screen_value(p, n, (center - p).normalized())
            v = cache[key]
            seen.append(sum(v) / 3)
            attr.data[li].color = (*[srgb_to_lin(c) for c in v], 1.0)

def bake_vertex_colors(doc, obs):
    """ベイクしたら True。report.json に明るさの幅（画面の値・0.5 が 1 倍）を残す。"""
    if not wants_bake(doc) or not obs:
        return False
    cell = Fields(doc.get("bake", {}), "bake", "bake").num("cell")
    for ob in obs:
        split_long_edges(ob, cell)
    baker = Baker(doc, obs)
    seen = []
    for ob in obs:
        bake_object(baker, ob, seen)
    STATS["bake"] = {"ao": baker.ao_on, "lamps": len(baker.lamps), "min": round(min(seen), 4), "max": round(max(seen), 4)}
    return True

def add_preview_layer(obs):
    """確かめの絵のために、engine と同じ「材質の色 × 頂点の色 × 2」（画面の値どうし）を別の層へ置き、それを映す。
    書き出しの後に呼ぶ（glb にはベイクした層だけを入れる）。"""
    for ob in obs:
        me = ob.data
        src = me.color_attributes.get(BAKE_LAYER)
        if src is None:
            continue
        dst = me.color_attributes.new(PREVIEW_LAYER, "FLOAT_COLOR", "CORNER")
        bases = [[lin_to_srgb(c) for c in m.diffuse_color[:3]] if m else [1.0, 1.0, 1.0] for m in me.materials]
        for p in me.polygons:
            base = bases[p.material_index] if bases else [1.0, 1.0, 1.0]
            for li in p.loop_indices:
                k = [lin_to_srgb(c) * 2 for c in src.data[li].color[:3]]
                dst.data[li].color = (*[srgb_to_lin(min(base[i] * k[i], 1.0)) for i in range(3)], 1.0)
        me.color_attributes.active_color = dst
