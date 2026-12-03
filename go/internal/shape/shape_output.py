# Blender へ渡す: 材質・オブジェクト・当たり・4 方向の確かめの絵・glb の書き出し・report.json。
import bpy, bmesh, json, math, os
from mathutils import Vector, Matrix
from shape_core import *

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
        glow = [srgb_to_lin(c) for c in hex_rgb(S.str_("emission_color"))] if S.has("emission_color") else rgb
        b.inputs["Emission Color"].default_value = (*glow, 1)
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

Y_UP_TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

def marker_objects(coll_vis):
    """マーカーは形の無い空のノード（glb にノードだけが残り、描かれない）。"""
    out = []
    for nm, M, _ in MARKERS:
        ob = bpy.data.objects.new(nm, None)
        ob.empty_display_size = 0.3
        ob.matrix_world = Y_UP_TO_BLENDER @ M
        coll_vis.objects.link(ob)
        out.append(ob)
    return out

def collider_objects(coll_col):
    if not COLLIDERS:
        return
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    unit = bpy.data.meshes.new("COL_unit")
    bm.to_mesh(unit)
    bm.free()
    for nm, M, half in COLLIDERS:
        ob = bpy.data.objects.new(nm, unit)
        ob.matrix_world = Y_UP_TO_BLENDER @ M @ Matrix.Diagonal((half.x, half.y, half.z, 1))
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

FIT_MARGIN = 0.88

def fit_distance(corners, c, rot, cam_data):
    """箱の 8 隅が縦横どちらの画角にも収まる、真ん中からの距離（背の高い物の頂・横長の物の端を切らない）。"""
    half_w = cam_data.sensor_width / 2 / cam_data.lens
    half_h = half_w * TILE_H / TILE_W
    right, up, fwd = rot @ Vector((1, 0, 0)), rot @ Vector((0, 1, 0)), rot @ Vector((0, 0, -1))
    d = 0.0
    for p in corners:
        o = p - c
        z = o.dot(fwd)
        d = max(d, abs(o.dot(right)) / (half_w * FIT_MARGIN) - z, abs(o.dot(up)) / (half_h * FIT_MARGIN) - z)
    return d

def box_corners(lo, hi):
    return [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]

def render4(path_png, obs):
    scene = bpy.context.scene
    for ob in bpy.data.objects:
        ob.hide_render = ob.type == "MESH" and ob not in obs
    pts = [ob.matrix_world @ Vector(c) for ob in obs for c in ob.bound_box]
    if not pts:
        return
    lo, hi = bbox_of(pts)
    c, R = (lo + hi) / 2, max((hi - lo).length / 2, 0.01)
    cam = scene.camera or setup_render(scene, R)
    scene.display.shading.color_type = "VERTEX" if any(o.data.color_attributes for o in obs) else "MATERIAL"
    corners = box_corners(lo, hi)
    tiles = []
    for k, az in enumerate((30, 120, 210, 300)):
        a, el = math.radians(az), math.radians(28)
        view = Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
        q = (-view).to_track_quat('-Z', 'Y')
        d = fit_distance(corners, c, q.to_matrix(), cam.data)
        cam.data.clip_start, cam.data.clip_end = d * 0.01, d + R * 4
        cam.location = c + view * d
        cam.rotation_euler = q.to_euler()
        scene.render.filepath = f"{path_png}.{k}.png"
        bpy.ops.render.render(write_still=True)
        tiles.append(scene.render.filepath)
    compose_tiles(path_png, tiles)

def render_focus(rep_dir, base, obs, names):
    """--focus の名前のノードだけを寄って撮る（<base>.<名前>.png）。"""
    for nm in names:
        hit = [o for o in obs if o.name == nm or o.name.startswith(nm + ".")]
        if not hit:
            warn(f"--focus {nm}", f"ノード '{nm}' が無い（あるのは {', '.join(o.name for o in obs)}）")
            continue
        render4(f"{rep_dir}/{base}.{safe_file_name(nm)}.png", hit)

def safe_file_name(s):
    return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in s)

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
def export_glb(path, objs, materials=True, vertex_colors=False):
    for o in bpy.data.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    opts = {} if materials else {"export_materials": "NONE"}
    if vertex_colors:
        # WhyNot: 既定の MATERIAL は材質の節が色の層を使う時だけ書く。ベイクした層は節に繋がないので ACTIVE で書かせる
        opts.update(export_vertex_color="ACTIVE", export_all_vertex_colors=False)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, **opts)

def lights_of_markers():
    return {nm: light for nm, _, light in MARKERS if light is not None}

def write_lights(path):
    """灯りの印の色・種類・届く距離を <名前>.lights.json へ（無ければ書かない）。"""
    lights = lights_of_markers()
    if not lights:
        return
    with open(path, "w") as fh:
        json.dump(lights, fh, ensure_ascii=False, indent=1, sort_keys=True)
        fh.write("\n")

def visible_bbox():
    lo, hi = bbox_of([p for k, n in NODES.items() if not k.startswith("COL_") for p in n.geo.v])
    return [[round(lo.x, 4), round(lo.y, 4), round(lo.z, 4)], [round(hi.x, 4), round(hi.y, 4), round(hi.z, 4)]]

def write_report(path, obs):
    rep = {"errors": ERRORS, "warnings": WARNINGS, "nodes": [o.name for o in obs], "colliders": len(COLLIDERS),
           "markers": [nm for nm, _, _ in MARKERS], "lights": len(lights_of_markers()),
           "vertices": sum(len(o.data.vertices) for o in obs), "bbox": visible_bbox(),
           "parts": STATS["parts"], "levels": STATS["levels"]}
    if "bake" in STATS:
        rep["bake"] = STATS["bake"]
    with open(path, "w") as fh:
        json.dump(rep, fh, ensure_ascii=False, indent=1)
    return rep
