### 3D の材質・水・glb の絵
summary: 3D の材質・水・デカール・glb の絵
keywords: Material3d, glb, 法線マップ, 水, 海, 波, Gerstner, 泡, Decal3d, 透け, 草, 反射, texture-import, texture-fetch, Poly Haven, ambientCG, triplanar, 崖, 地形
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| glb を読む（読み込みの頭・並列・後から届いた束を解く） | 頭で `Model3d.loader()` を 1 回作り `Model3d.load(loader, 道)` か `Model3d.decode(loader, 道, バイト)`・PBR・頂点の色・絵の上限は project.json の `"gltf"` |
| `.gltf` と `.bin`・画像に分かれた glTF を読む | `bin/fge gltf-pack <in.gltf> -o <out.glb>` → `Model3d.load`（Blender で開き直して書き出さない） |
| 材質の絵（色・法線・粗さ・AO の別 PNG・zip）を使う | `bin/fge texture-import <フォルダか zip> --out assets/textures/<名前>`（名前の揺れと ORM の詰め直しのスクリプトを書かない・engine の `docs/scene3d.md`「金属っぽさと粗さ」） |
| Poly Haven・ambientCG から材質の絵を取ってくる | `bin/fge texture-fetch polyhaven:<id> [--res 1k]`（`ambientcg:` も）・出典の書き忘れは `bin/fge texture-import --check` |
| 3D の壁・床に血・汚れ・落書き・ひびを貼る | 読み込みで 1 回 `Decal3d.buildInstances(デカールの列, staticGroup に入れる前の的の列)`（骨つきの物に貼らない・板の形を手で組まない・engine の `docs/scene3d.md`「デカール」） |
| デカールの置き場・ブラウザ版 | 半透明の板は `instances`・cutout は staticGroup 可・重ねる物は同じ atlas・SSAO の場面は `+ab` を `web/shader-variants.json` に |
| 3D で撃った所の壁に弾痕を残す | `RayHit` の点と向きを `Decal3d.decal(材質, 点, 向き)` へ → 当たった時に 1 回 `Decal3d.buildInstances`（毎コマ呼ばない） |
| 3D の道路に白線・横断歩道 | `Decal3d.decal` の `uvRect`（道の形を線の分だけ切り分けない） |
| 3D の家具・壁に木目の絵と凹凸（法線マップ）を貼る | glb は `Model3d.load(Model3d.loader(), path)` → `model#parts`・絵は場面の `textures` に（渡さないと黒い）・コードの形は `Mesh3d.withBoxUvs` + `Scene3d.texturedMaterial` + `withNormalMap` |
| 3D の窓ガラス・網・水面（向こうが透ける） | `Scene3d.withAlphaBlend(true, m)`・裏からも見るなら `withDoubleSided(true, ..)`（cutout で代わりにしない・glb の `alphaMode` はそのまま当たる） |
| 葉・金網の抜きの境を変える | `Scene3d.withAlphaCutoff(しきい値, m)`（Spec の α の式でずらさない） |
| 光る箱・ランタンに影を落とさせない | `Scene3d.withInstanceCastShadows(false, i)`（材質を半透明にしない） |
| 3D の法線マップを流す・重ねる（水・溶岩・川） | `Scene3d.withNormalLayers(絵の名前, { strength, tiling, scroll }, Some({ … }))`・場面の `time` を進める（毎コマ `Texture3d.from*` で作り直さない・`view-perf` が止める） |
| 3D のガラス・氷・陽炎の向こうを歪める | `ShaderDoc.Field.SceneColor({ chan, refraction, dx, dy })` を `Scene3d.withEmission` の Shade に（`Out` の色には置かない・画面全体は `PostStack.withDistortion`・engine の `docs/scene3d.md`「奥を読む」） |
| 3D の濡れた床・水面に周りを映す | `Scene3d.withReflections(Scene3d.Reflections.ScreenSpace, m)` + `Scene3d.withMetallicRoughness`（roughness 0.3 超は辿らない・鏡の場面を自分で描いて貼らない・engine の `docs/scene3d.md`「濡れた床と水面の映り込み」） |
| 3D の池・運河の板を水にする（底が透け・泡・映り） | 読み込みで 1 回 `Water3d.material(Water3d.loadOr("….water.json"))` → `Scene3d.withMaterial`（値は `*.water.json`・`time` を進める・水の Spec を手で組まない・`Water3d.material` を毎コマ呼ばない） |
| 水の値（色・濁り・屈折・粗さ・泡）をコードで替える | `Water3d.material({ roughness = 0.1 \| Water3d.defaults() })`（全部の欄を書かない・`absorption` は 1 m あたり） |
| 海の板を波で揺らす（山に泡・太陽が映る） | Doc の `waves` と `crestFoam` + 細かい格子の板に `Water3d.material`・`Scene3d.withSkySun(Scene3d.skySun(太陽の光の向き))`（頂点を手で動かさない・波の形を毎コマ作らない・浮かぶ高さは `Scene3d.waveOffsetAt`・コードは `Scene3d.withWaves`） |
| 3D の煙・霧の板が床に刺さる線を柔らかく | α に `ShaderDoc.Field.SceneDepthDifference({ vertical })` を `Smoothstep` に通して掛ける（Soft Particles） |
| 3D の草・葉・旗を風で揺らす（MultiMesh3d も） | `Scene3d.withWind({ strength = 幅, weight = Scene3d.WindWeight.Height(板の高さ) \| Scene3d.defaultWind() }, m)` + `time` を進める（塗り分けは `WindWeight.VertexColorRed`・CPU で頂点を揺らさない） |
| カメラと主役の間の木・柱を透かす（スクリーンドア） | `Scene3d.withDitherOpacity(残す割合, i)`（staticGroup の物は `withoutItems` で instances へ・`withAlphaBlend(true, ..)` に替えて透かさない） |
| 3D の金属・樹脂の光沢（鏡面ハイライト） | `Scene3d.withMetallicRoughness(metallic, roughness, 材質)`・glb は `"gltf": { "pbr": true }`・外す `withoutMetallicRoughness`・絵で `withMetallicRoughnessTexture`（intensity でハイライトを偽装しない） |
| glb の AO の絵（ORM / ARM の R）を環境の光にだけ効かせる | `"gltf": { "occlusion": true, "pbr": true }`・手で組む材質は `Scene3d.withOcclusionTexture(絵, strength, 材質)`（AO 入りの lightmap と重ねない・albedo に AO を焼き込まない） |
| 3D の金属に周りの景色を映す・室内で位置をずらさない | `environmentMap = Some(Scene3d.environmentMap(Texture3d))`（`textures` にも載せる・強さ `withEnvironmentIntensity`・室内は `withEnvironmentBox({ min, max, center })`・自前の絵で偽装しない） |
| 3D の地面を頂点の色で土・草・石に塗り分ける | Spec で `Blend({ a = Tex(土), b = Tex(草), by = VertexColor({ chan = G }) })`・roughness は `Scene3d.withMetallicRoughnessShade(shade, m)`（形を色ごとに分けない・法線マップは混ぜられない） |
| 手すり・金網・電線のような細い物が欠ける・ちらつく | `RenderTarget.withMsaa(4, RenderTarget.windowDescriptor() \|> RenderTarget.withHdr)`・残る縁は `PostProcess.fxaaSpec` |
| UV の無い崖・岩に絵を貼る・地面の繰り返しを隠す | `Field.Triplanar({ scale, sharpness, of = Tex(岩) })`・地面は `Field.At({ u = World.x × 大きさ, v = World.z × 大きさ, of = Tex(草) })` を 2 つの大きさで `Mix`（uv を CPU で付け直さない・engine の `docs/shader-doc.md`「world の座標で絵を読む」） |
