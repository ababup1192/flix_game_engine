### 3D の形を JSON で作る
summary: 3D の形を JSON で書いて Blender で glb へ組む（bin/fge shape）
keywords: shape, shape.json, --stats, 組み合わせ, bin/fge shape, Blender, bpy, 形, 小物, 建物, 部品, 当たり, COL_, MK_, マーカー, 灯り, lights.json, bake, AO, ベイク, 歯車, 凹み, glb を作る
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

欄・型・既定値・範囲の正は engine の `docs/shape.schema.json`（description に意味がある）。見本は engine の `docs/shapes/` と、3D のテンプレートの `assets/shapes/`。

| やりたいこと | 使う道具 |
|---|---|
| 3D の小物・建物・地形の形を作る（Blender の Python を書きかけている） | `assets/shapes/<名前>.shape.json` に部品を並べ、`bin/fge shape assets/shapes/<名前>.shape.json` で組む → `assets/models/<名前>.glb`・当たりは `<名前>.col.glb`・確かめの 4 方向の絵 `build/shapes/<名前>.png`・数と誤りは `build/shapes/<名前>.report.json`。ゲームに `import bpy` の .py を足さない（forbid の `game-blender-python` が止める） |
| 書いた JSON の欄の誤りだけを見る（Blender なし） | `bin/fge shape --check <file か dir>`（誤りは `parts[3].radius` のように場所付き。誤りのある部品だけ飛ばし、残りは組む） |
| JSON を直した後に組み直す | `bin/fge shape`（引数なしでゲームの `assets` の下の古い物だけ組む）か `bin/fge run`（起動の前に古い物だけ組む）。古いかどうかは JSON と組み立てスクリプトのハッシュで見る（ファイルの時刻は見ない）。`bin/fge check` は組まない |
| 組んだ glb をコミットする | glb はゲームの git に入れる（遊ぶ人・CI は Blender を持たない）。JSON だけ直して glb を組み直さないコミット・飛ばした部品のある glb は precommit の `shape-stale` が止める |
| 部品を選ぶ | 先に中くらいの部品: 建物と自然 `tower` `roof` `arch_window` `plank_deck` `post_row` `rope` `rungs` `tree` `rock`・小物と機械 `gear`（道 `belt` で巻く）。足りない所に細かい部品 `box` `cylinder` `sphere` `torus` `lathe` `extrude` `sweep` `loft` `quad` `group`・地形 `heightfield`（`hill` `river` `flatten`）と水面 `water` |
| 同じ物を並べる・揺らす・左右に写す | どの部品にも `repeat`（等間隔・円・道に沿う・格子・ばらまく）・`vary`（seed で揺らす・`values` で 1 つずつ欄を変える）・`mirror`。座標は Y が上・+z が正面・m |
| 穴・スロット・ボタンの凹み | box と extrude の `recess`（ブーリアンは無い）・突き抜ける穴は extrude の `holes`（見本 `docs/shapes/recess-panel.shape.json`） |
| 曲がった柄・しっぽ（道に沿って太さを変える） | `sweep` の `outline` と `taper`（見本 `docs/shapes/sweep-taper.shape.json`） |
| 別のファイルの部品を使う（電話機を電話ボックスに置く） | `{"type": "use", "def": "phone.shape.json#phone"}`（#を省くとファイル全体。呼ばれたファイルを直すと呼んだ側も古い扱い） |
| 当たりを付ける・ゲームで引く | 部品に `collider: "box"` → `.col.glb` の `COL_*` を `Model3d.nodesWithPrefix("COL_", m) \|> CollisionShape3d.boxesOfNodes`。`collider: "mesh"` は engine では外形の箱 1 つになるので、中へ入る建物の壁は box の部品を並べる |
| 歩き試しの行き先を glb に置く | 部品 `marker`（`name` 必須）→ 空のノード `MK_<name>`。ゲームは `Model3d.nodesWithPrefix("MK_", m)` と `Model3d.nodeOrigin` で引く（見本 `docs/shapes/marker-places.shape.json`） |
| 灯り（玄関の灯・街灯）を形と一緒に置く | `marker` に `light`（`color`・`range`・`intensity`）と `name: "lamp_<名前>"` → glb の `MK_lamp_<名前>` と隣の `<名前>.lights.json`（ゲームの git に入れる）。ゲームは `nodesWithPrefix("MK_lamp_", m)` の名前で lights.json を引き、`Scene3d.pointLight(Model3d.nodeOrigin(n), range)` を置く（見本 `docs/shapes/lamp-bake.shape.json`） |
| 付け根・軒下の暗さ（AO）や動かない灯りの光をベイクする | 一番上に `bake`（AO）・灯りに `"baked": true`（光もベイクする）→ 頂点の色 COLOR_0。ゲームは project.json に `"gltf": {"vertexColors": true}` と `Model3d.scaleVertexColors(2.0)`。`baked` の灯りは pointLights に入れない（二重に照らす） |
| ガラス・光る物 | `materials` の `alpha`（1 より小さいと透ける・glb の alphaMode BLEND）・`emission`（光る強さ・1 を超えると `KHR_materials_emissive_strength`）・`emission_color`（光る色を分ける）。材質は名前で引き、書かない名前は既定色、知らない名前はマゼンタで注意が出る |
| 1 つの部品だけ寄って見る | `bin/fge shape --focus <ノード名> <file>` → `build/shapes/<名前>.<ノード名>.png` |
| 中くらいの部品の形を少しだけ変えたい | `bin/fge shape --expand <file>` で細かい部品へ開いた JSON（`build/shapes/<名前>.expanded.json`）を出し、要る所だけ写して直す |
| 部品で書けない形（毛並み・布・文字） | 文字は絵（テクスチャ）で貼る。有機的な形は外で作った glb を `assets/models/ext/` に置き、出どころを `CREDITS.md` に 1 行 |
| この形を作る部品が無い | engine への報告にする（部品の名前の案と、細かい部品で書いた JSON と `bin/fge shape --stats` の表を添える。同じ細かい部品の組み合わせが何回出たかを数え、`report.json` の `combos` にも出る）。どうしても Blender の Python が要る時だけ、ゲームの lint-rules の `forbid.local.json` の `exempt` に `"パス::game-blender-python": 理由` |
| Blender を入れる | 組む時だけ要る（版は 5.2.x に固定・違う版は止まる。`FGE_BLENDER_ANY=1` で通す）。探す順は `FGE_BLENDER` → PATH → ゲームの `.devbox`。入れるなら `devbox add blender@5.2.3`。無くても glb があれば `bin/fge run` は続く |
