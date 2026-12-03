# 形のデータ（*.shape.json）を Blender で組み、glb・当たりの .col.glb・4 方向の絵・report.json を出す。
#   blender -b --factory-startup --python build.py -- <doc.json> <glb_dir> <report_dir> <base> <schema.json> [--expand] [--no-render] [--focus <ノード名>]…
# 灯りの印（marker の light）があれば <base>.lights.json も glb の隣へ出す。
# 渡す JSON は bin/fge shape が schema の既定値で埋め、誤りのある部品を除いた後の物。
# 隣の shape_*.py を読む（bin/fge が同じフォルダへ書き出す）。
import bpy, json, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mathutils import Matrix
from shape_core import *
from shape_assemble import Ctx, build_item
from shape_output import make_objects, marker_objects, export_glb, render4, render_focus, write_report, write_lights
from shape_bake import bake_vertex_colors, add_preview_layer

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
    marks = marker_objects(cv)
    cc.hide_render = True
    return obs, marks, cc, expanded

def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(argv) < 5:
        print("使い方: blender -b --python build.py -- <doc.json> <glb_dir> <report_dir> <base> <schema.json> [--expand] [--no-render]")
        sys.exit(2)
    src, glb_dir, rep_dir, base, schema = argv[:5]
    load_spec(schema)
    with open(src) as fh:
        doc = json.load(fh)
    obs, marks, cc, expanded = build_scene(doc)
    if "--expand" in argv:
        with open(f"{rep_dir}/{base}.expanded.json", "w") as fh:
            json.dump({"version": 1, "title": doc.get("title", ""), "materials": doc.get("materials", {}), "parts": expanded}, fh, ensure_ascii=False, indent=1)
    vis = [o for o in obs if not o.name.startswith("COL_")]
    baked = bake_vertex_colors(doc, vis)
    export_glb(f"{glb_dir}/{base}.glb", vis + marks, vertex_colors=baked)
    write_lights(f"{glb_dir}/{base}.lights.json")
    if baked:
        add_preview_layer(vis)
    if cc.objects:
        export_glb(f"{glb_dir}/{base}.col.glb", list(cc.objects), materials=False)
    if "--no-render" not in argv:
        render4(f"{rep_dir}/{base}.png", vis)
        render_focus(rep_dir, base, vis, [argv[i + 1] for i, a in enumerate(argv[:-1]) if a == "--focus"])
    write_report(f"{rep_dir}/{base}.report.json", obs)
    sys.exit(1 if ERRORS else 0)

main()
