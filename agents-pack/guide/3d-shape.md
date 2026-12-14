### 3D の形を JSON で作る
summary: 3D の形を JSON で書いて Blender で glb へ組む（bin/fge shape）
keywords: profile-mesh, 回転体, 曲線, ロフト, shape, カプセル, 人形, shape, shape.json, --stats, 組み合わせ, bin/fge shape, Blender, bpy, 形, 小物, 建物, 部品, 当たり, COL_, MK_, マーカー, 灯り, lights.json, bake, AO, ベイク, 歯車, 凹み, glb を作る
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

欄・型・既定値・範囲の正は engine の `docs/shape.schema.json`（description に意味がある）。見本は engine の `docs/shapes/` と、3D のテンプレートの `assets/shapes/`。

| やりたいこと | 使う道具 |
|---|---|
| コードで丸い輪郭や曲がった枝、管を作る | `bin/fge plugin add profile-mesh --example`。高さごとの半径から `Plugin.ProfileMesh.revolve`、下から順に並べた (中心, 半径) から `ProfileMeshExample.strand`。回転した断面は `Plugin.ProfileMesh.loft`。初期化時に面を合わせて `Mesh3d.fromPolygons` へ |
| 3D の小物・建物・地形の形を作る（Blender の Python を書きかけた） | `assets/shapes/<名前>.shape.json` に部品を並べ `bin/fge shape assets/shapes/<名前>.shape.json` → `assets/models/<名前>.glb`（`import bpy` の .py を足さない・`game-blender-python` が止める） |
| 組んだ結果を見る | 当たり `<名前>.col.glb`・4 方向の絵 `build/shapes/<名前>.png`・数と誤り `build/shapes/<名前>.report.json` |
| JSON の誤りだけを見る（Blender なし） | `bin/fge shape --check <file か dir>` |
| JSON を直した後に組み直す | `bin/fge shape` か `bin/fge run`（`bin/fge check` は組まない） |
| 組んだ glb をコミットする | glb も git に入れる（組み直し忘れは `shape-stale` が止める） |
| 部品を選ぶ | 先に中くらいの部品 `tower` `roof` `arch_window` `plank_deck` `post_row` `rope` `rungs` `tree` `rock` `gear`（`belt`）・細かい部品 `box` `cylinder` `sphere` `torus` `lathe` `extrude` `sweep` `loft` `quad` `group`・地形 `heightfield`（`hill` `river` `flatten`）・水面 `water` |
| 3D の人形・カプセル（Mesh3d に capsule の生成は無い） | `cylinder`（胴）と `sphere`（頭）を `group` で組む `.shape.json` → `bin/fge shape` → 読み込みで 1 回 `Model3d.load(Model3d.loader(), path)`（頂点を手書きなら `Mesh3d.fromArrays`） |
| 同じ物を並べる・揺らす・左右に写す | `repeat`（等間隔・円・道・格子・ばらまく）・`vary`（seed・`values`）・`mirror`（Y が上・+z が正面・m） |
| 穴・スロット・ボタンの凹み | box と extrude の `recess`（ブーリアンは無い）・突き抜ける穴は extrude の `holes`（見本 `docs/shapes/recess-panel.shape.json`） |
| 曲がった柄・しっぽ | `sweep` の `outline` と `taper`（見本 `docs/shapes/sweep-taper.shape.json`） |
| 別のファイルの部品を使う | `{"type": "use", "def": "phone.shape.json#phone"}` |
| 当たり判定を付ける・ゲームで引く | 部品に `collider: "box"` → `Model3d.nodesWithPrefix("COL_", m) \|> CollisionShape3d.boxesOfNodes`（中へ入る建物の壁は `collider: "mesh"` でなく box を並べる） |
| 歩き試しの行き先を glb に置く | 部品 `marker`（`name` 必須）→ `MK_<name>` を `Model3d.nodesWithPrefix("MK_", m)` と `Model3d.nodeOrigin` で（見本 `docs/shapes/marker-places.shape.json`） |
| 灯り（玄関の灯・街灯）を形と一緒に置く | `marker` に `light`（`color`・`range`・`intensity`）と `name: "lamp_<名前>"` → `MK_lamp_<名前>` と `<名前>.lights.json` → `Scene3d.pointLight(Model3d.nodeOrigin(n), range)`（見本 `docs/shapes/lamp-bake.shape.json`） |
| 付け根の暗さ（AO）や動かない灯りをベイクする | 一番上に `bake`・灯りに `"baked": true` → COLOR_0・ゲームは `"gltf": {"vertexColors": true}` と `Model3d.scaleVertexColors(2.0)`（`baked` の灯りは pointLights に入れない） |
| ガラス・光る物 | `materials` の `alpha`・`emission`（1 超は `KHR_materials_emissive_strength`）・`emission_color`（知らない材質の名前はマゼンタ） |
| 1 つの部品だけ寄って見る | `bin/fge shape --focus <ノード名> <file>` |
| 中くらいの部品を少し変える | `bin/fge shape --expand <file>` で開いた JSON から写す |
| 部品で書けない形（毛並み・布・文字） | 文字は絵・外の glb は `assets/models/ext/` と `CREDITS.md` |
| この形を作る部品が無い | engine へ報告（部品の名前の案・細かい部品の JSON・`bin/fge shape --stats` の表・`report.json` の `combos`）・どうしてもなら `forbid.local.json` の `exempt` に `"パス::game-blender-python": 理由` |
| Blender を入れる | 組む時だけ要る（5.2.x に固定・`FGE_BLENDER_ANY=1` で通す）・探す順 `FGE_BLENDER` → PATH → `.devbox`・`devbox add blender@5.2.3` |
