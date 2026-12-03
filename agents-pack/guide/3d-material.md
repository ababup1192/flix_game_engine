### 3D の材質・水・glb の絵
summary: 3D の材質・水・デカール・glb の絵
keywords: Material3d, glb, 法線マップ, 水, Decal3d, 透け, 草, 反射, texture-import

| やりたいこと | 使う道具 |
|---|---|
| glb を読む（読み込みの頭・並列の仕事・ブラウザで後から届いた束を BackgroundLoad の decode で解く） | 頭で `Model3d.loader()` を 1 回作り、`Model3d.load(loader, 道)` か `Model3d.decode(loader, 道, バイト)`（鍵の有無は decode が道から決め、ブラウザは形の SHA-256 を取らず絵も wasm へ運ばない）・PBR・頂点の色・絵の上限は project.json の `"gltf"` |
| 拾ってきた glTF が `.gltf` と `.bin`・画像に分かれていて読めない（Khronos のサンプル・ストアの素材） | `bin/fge gltf-pack <in.gltf> -o <out.glb>` で 1 つの glb にまとめてから `Model3d.load`（engine は外の uri を読まない・Blender で開き直して書き出さない・engine の `docs/scene3d.md` の「.gltf を glb にまとめる」） |
| 3D の壁・床に血・汚れ・落書き・ひびを貼る | 読み込みで 1 回 `Decal3d.buildInstances(デカールの列, staticGroup に入れる前の的の列)` → 半透明の板は `instances` へ（cutout の板は staticGroup に入れてよい・重ねる物は同じ材質の atlas に・骨つきの物に貼らない・板の形を手で組まない・SSAO の場面のブラウザ版は `+ab` を `web/shader-variants.json` に記録・engine の `docs/scene3d.md` の「デカール」） |
| 3D で撃った所の壁に弾痕を残す | `Ray3d.pickNearest` の `RayHit` の点と面の向きを `Decal3d.decal(材質, 点, 向き)` へ → 当たった時に 1 回 `Decal3d.buildInstances` して控えに足す（毎コマ呼ばない） |
| 3D の道路に白線・横断歩道を引く | `Decal3d.decal` の `uvRect` で 1 枚の atlas から読み `Decal3d.buildInstances`（道の形を線の分だけ切り分けない・残りは上の血の行と同じ） |
| 3D の家具・壁に木目や石の絵と凹凸（法線マップ）を貼る | glb は `Model3d.load(Model3d.loader(), path)` → `model#parts`・絵は場面の `textures` に渡す（渡さないと黒い）・コードの形は `Mesh3d.withBoxUvs` + `Scene3d.texturedMaterial` + `withNormalMap`・glb の emissive も光る（engine の `docs/scene3d.md` の「glb の emissive」） |
| 3D の窓ガラス・網・水面（向こうが透ける物） | 材質に `Scene3d.withAlphaBlend(true, m)`（裏から見えるなら `withDoubleSided(true, ..)`）・glb の `alphaMode: BLEND` / `MASK` は glb の読み込みがそのまま当てる（cutout で代わりにしない・doubleSided も glb の値のまま当たる。片面に戻すなら `Scene3d.withDoubleSided(false, ..)`） |
| 3D の葉・草・金網の抜きの境（α がいくつ未満を捨てるか）を材質ごとに変える | 材質に `Scene3d.withAlphaCutoff(しきい値, m)`（0..1・cutout も真になる・既定の `withCutout(true, ..)` は 0.5・glb の `alphaMode: MASK` は `alphaCutoff` のまま当たる）。Spec の α の式を足し引きしてしきい値をずらさない |
| 3D の光る箱・炎・ランタンが（中の点光源を遮らないよう）影を落とさないようにする | 置いた物に `Scene3d.withInstanceCastShadows(false, i)`（色の描きには出る・staticGroup の中でも効く・ビルボードは `withCastShadows`・engine の `docs/scene3d.md` の「置いた物ごとに影を落とさない」）。影を避けるために材質を半透明にしない |
| 3D の法線マップを流す・同じ絵を細かく重ねる（水・溶岩・川・凹凸） | 材質に `Scene3d.withNormalLayers(絵の名前, { strength, tiling, scroll }, Some({ … }))`（絵は 1 枚・2 通り目は `Option`・読み込みで 1 回作る・場面の `time` を進める。engine の `docs/scene3d.md` の「流れる法線マップ」）。毎コマ `Texture3d.from*` で絵を作り直して流さない（`view-perf` が止める） |
| 3D のガラス・氷・陽炎の板の向こうを歪めて見せる | 材質の `ShaderDoc.Field.SceneColor({ chan, refraction, dx, dy })` を `Scene3d.withEmission` の Shade に置く（不透明の物を描き終えた写しを読む。歪みは法線マップの傾き × `refraction`）。画面全体の歪みは `PostStack.withDistortion`。光を当てる `Out` の色には置かない。engine の `docs/scene3d.md` の「奥を読む」 |
| 3D の濡れた床・磨いた床・氷・水面に周り（柱・灯り）を映す | 材質に `Scene3d.withReflections(Scene3d.Reflections.ScreenSpace, m)` を `Scene3d.withMetallicRoughness` と一緒に付ける（不透明の写しの上で反射の線を辿る。当たらない所は環境マップ。roughness 0.3 超は辿らない・ScreenSpace の物どうしは映らない・画質 Low の PostStack の場面は環境マップへ戻す）。読み込みで 1 回作って持つ。鏡の場面を自分で描いて貼らない。engine の `docs/scene3d.md` の「濡れた床と水面の映り込み」 |
| 3D の池・運河の板を水にする（底が透け、岸に泡が立ち、灯りと岸が映る） | 読み込みで 1 回 `Water3d.material(Water3d.loadOr("….water.json"))` を Resources に持ち、置いた物に `Scene3d.withMaterial` で付ける（値は Doc `*.water.json`・engine の `docs/water.schema.json`・場面の `time` を進める・staticGroup に入れてよい・影は落とさない）。水の Spec を手で組まない・毎コマ法線マップの絵を作らない・`Water3d.material` を毎コマ呼ばない |
| 水の値（色・濁り・屈折・粗さ・泡）をコードで少し替える | `Water3d.material({ roughness = 0.1 \| Water3d.defaults() })`（全部の欄を書かない。吸収 `absorption` は線形の量で 1 m あたり） |
| 3D の煙・霧の板が床に刺さる線を柔らかくする | 材質の α に `ShaderDoc.Field.SceneDepthDifference({ vertical })`（奥の不透明な面までの距離）を `Smoothstep` に通して掛ける（Unity の Soft Particles と同じ）。奥が無い所は 1000 |
| 3D の草・葉・吊るした植物・旗を風で揺らす（MultiMesh3d の草の板もそのまま） | 材質に `Scene3d.withWind({ strength = 幅, weight = Scene3d.WindWeight.Height(板の高さ) \| Scene3d.defaultWind() }, m)` と、場面の `time` を毎コマ進める（板は原点を根元に置く・塗り分けた glb は `WindWeight.VertexColorRed`・影は揺れない）。CPU で毎コマ頂点や world の行列を揺らして形・MultiMesh3d を作り直さない |
| 3D のカメラと主役の間に入った木・柱・壁を透かす（スクリーンドア・近づいた物を消していく） | 置いた物に `Scene3d.withDitherOpacity(残す割合, i)`（0..1・画素の模様で捨てる・不透明のまま・影は残る・0 で色の pass に描かない・staticGroup の中の物は `withoutItems` で外して instances に置く）。そのコマだけ `withAlphaBlend(true, ..)` の材質に替えて透かさない（並びが崩れて batch も分かれる） |
| 3D の金属・磨いた石・濡れた床・樹脂の光沢（鏡面ハイライトと空の映り込み） | 材質に `Scene3d.withMetallicRoughness(metallic, roughness, 材質)`（0..1・付けない材質は今までどおりマット・glb の `pbrMetallicRoughness` を読むのは project.json の `"gltf": { "pbr": true }` の時だけ・外すのは `withoutMetallicRoughness`・絵で決めるのは `withMetallicRoughnessTexture`）。Spec の色や光の intensity でハイライトを偽装しない |
| glb の材質の隙間・くぼみの暗さ（AO の絵・ORM / ARM の R）を環境の光にだけ効かせる | project.json に `"gltf": { "occlusion": true, "pbr": true }`（既定は読まない・metallic・roughness の付く材質だけ・ARM の 1 枚は共有）。手で組む材質は `Scene3d.withOcclusionTexture(絵, strength, 材質)`。AO 入りでベイクした lightmap と重ねない（2 回効く）。albedo の絵に AO を焼き込んで直接光まで暗くしない |
| 3D の金属（クロム・鏡）に周りの景色（部屋のパノラマの絵）を映す・室内の壁に近い物でも景色の位置がずれないようにする | `Scene3d.environmentMap(Texture3d)` を場面の `environmentMap = Some(..)`（絵は `textures` にも載せる・正距円筒 2:1・強さは `withEnvironmentIntensity`・室内は `withEnvironmentBox({ min, max, center })` で壁の補正・center は絵を撮った点）。空のグラデーションを自前の絵で偽装しない |
| 3D の地面を頂点の色で土・草・石の絵に塗り分ける（濡れた所だけ roughness を下げる） | 材質の Spec で `Blend({ a = Tex(土), b = Tex(草), by = VertexColor({ chan = G }) })`・roughness も混ぜるなら `Scene3d.withMetallicRoughnessShade(shade, m)`（`"gltf": { "vertexColors": true }`・高さは albedo の α・形を色ごとに分けない・法線マップは混ぜられない） |
| 3D の手すり・金網・電線のような細い物が欠ける・ちらつく | 場面の Pass を `RenderTarget.withMsaa(4, RenderTarget.windowDescriptor() \|> RenderTarget.withHdr)`（cutout の縁も alpha to coverage でなめらかになる・画面なしの描き出しには掛からない）・それでも残る縁は `PostProcess.fxaaSpec` |
