# engine/test/data

テストの資材（生成した絵ではない・小さいので git に入れる）。

| ファイル | 作り方 | 中身 |
|---|---|---|
| `two_joints.glb` | Blender 5.2.2 LTS で `blender -b --factory-startup --python two_joints.py` | ジョイント 3 本（root・tip・Blender の −X に置いた side.R）・三角 2 枚の板（縦 1 m）・クリップ `bend`（1 秒で tip を 90 度倒す） |
| `textured_two_materials.glb` | Blender 5.2.2 LTS で `blender -b --factory-startup --python textured_two_materials.py` | 材質スロット 2 つの板 2 枚（A = 4 × 4 の絵・左上が赤・Closest と (128, 255, 128) の法線マップ scale 0.5・B = baseColorFactor だけ）・uv と TANGENT つき |
| `testdata/emissive_plates.glb` | `python3 emissive_plates.py`（Blender を使わない） | 板 2 枚と印の点 1 つ（`sign` = 絵 + emissiveTexture・strength 2・`flame` = uv なし・emissive だけの材質・`tip` = mesh なし）。gl-parity の `gltfEmissive3d` も同じ物を `bench/gl_parity/assets/` に置いて読む |
| `testdata/lightmap_srgb_chunks.png` | `python3 lightmap_srgb_chunks.py` | Blender の lightmap の PNG と同じ sRGB・gAMA・cHRM の chunk を持つ 4 × 4 の RGB（画素 (x, y) = ((x × 60 + y × 10) mod 256, 64, 200)） |
| `shape_box.col.glb` | engine のリポの根で `bin/fge shape --no-render --out engine/test/data --report-dir build/shapes engine/test/data/shape_box.shape.json`（Blender 5.2.x。一緒に出る `shape_box.glb` は消す） | `bin/fge shape` が組んだ当たりの glb。箱 1 つの当たりの箱 `COL_Crate_000` と、名前を `COL_` で始めた板 `COL_floor` |
