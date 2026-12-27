# 描画の部品（Render・ZStack・層・図形・文字・切り替え）

> [docs/module-index.md](../module-index.md) の分野の 1 つ。1 行 = 1 件で、`make module Q=<語>` が行ごとに引く。
> 型と引数は `make api Q=<名前>`、使い方は `engine_world/src/<名前>.flix` 冒頭の doc。

## やりたいこと → モジュール

| やりたいこと | モジュール |
|---|---|
| 箱や丸を並べて物・キャラを作りたくなった | PxSprite（+PxShade）/ gradPolygon / Terrain。RawDraw は下地とデバッグ用 |
| 描画物を矩形で切り抜く（スクロールの表示範囲・PiP。スクリーン空間） | Render（clipped / clippedAll）（実例: `engine_world/test/TestClip.flix`） |
| 画面を覆う・晴らす切り替え演出（フェード・ワイプ） | Transition |
| 3D の材質に金属・磨いた石・濡れた床の光沢（鏡面ハイライトと空の映り込み）を付ける | Scene3d（withMetallicRoughness / withMetallicRoughnessTexture / withoutMetallicRoughness）・glb は project.json の "gltf" の pbr を真にした時だけ付く（[scene3d.md](../scene3d.md)） |
| 3D の金属の映り込みに周りの景色（部屋・空のパノラマの絵）を映す・室内の壁の位置を補正する | Scene3d（environmentMap / withEnvironmentIntensity / withEnvironmentBox。Scene3dCmd の environmentMap 欄）（[scene3d.md](../scene3d.md)） |
| 画面全体の後がけ（トーンマップ・露出・ブルーム・色の仕上げ・ビネット・奥行きのぼかし・FXAA）を値の束で付ける（HUD には掛けない） | PostStack（`App.withPostStackParams`（Stack は 1 回・毎コマの数は `PostStack.PostParams` だけ）・`App.withPostStack`・`PostStack.preset` / `with*` / `loadOr`（`assets/post.json`・schema は [post.schema.json](../post.schema.json)）/ `build`） |
| 画面を時間で揺らがせる（火山の陽炎・水の中・魔法。画面全体・画面の下側の帯・マスクの絵） | PostStack（`withDistortion(Some({ strength, noiseSize, speed, mask }))` + `withTime(遊びの時計)`・post.json の `distortion`・[scene3d.md](../scene3d.md) の「画面の歪み」） |
| 3D の場面に地面を這う霧（高さと距離で濃くなる・むらが流れる・街灯がにじむ） | PostStack（`withHeightFog(Some({ color, density, baseHeight, heightFalloff, startDistance, maxOpacity, noise, lightGlow, sunScatter, skyAffect }))`・post.json の `heightFog`・[scene3d.md](../scene3d.md) の「地面を這う霧」） |
| 水面の屈折、吸収、反射、泡を設定する | Water3d（`loadOr`・`defaults`・`material`） |
| 流速・水位・泡の格子をワールド座標で読み、波源を渡す | FlowAtlas（`sample`・`gradient`・`advect`・`inputs`） |
| 川の岩を回り込む流れ、魚の後流、粒子の軌道と集光模様を作る | [River3d](../river3d.md)（`build`・`velocityAt`・`advect`・`trace`・`withWakes`・`caustics`） |
| 風、太陽、湿度を共有し、空や草原、溶岩、ガラス、火の粉の画風を切り替える | [Weather3d](../../tools/fields/README.md)（`advance`・`withDaylight`・`withWeather`） |
| 明るい所へ入った直後に白飛びして、だんだん目が慣れる（露出を狙いへ近づける） | ExposureAdaptation（`step` で World の明るさを狙いへ寄せ、`computeExposure` を `PostStack.withExposure` へ。絵は測らない） |
| 3D の場面の光・空・かすみ・露出・bloom の値を決める・post process の組み方・途中の Pass の絵を 1 枚描き出す | [art-ref/visual-dict/reference-3d.md](../art-ref/visual-dict/reference-3d.md)（見た目の名前 → 値の組。API は Scene3d / PostProcess / RenderTarget / HeadlessRender.renderPassImage） |
| Scene3d のゲームをブラウザで描く | WebLayer.withProject3d（web/WebMain.flix の入口。2D の withProject は 3D を描かず 1 回知らせる・[対応表](../backend-parity.md)） |
| 絵を左右・上下に反転する（flip。多角形の頂点は Render.flipH） | Render.spriteFlipped |
| 絵を傾ける・集まりを丸ごと傾ける（カードの傾き・振り子） | Render（turned / turnedAll）/ ui.json の rotation |
| スプライトが無い・読めないとき仮色の板にする（穴を開けない） | RawDraw.orBoxAt |
| 置き場所つきの絵に修飾を掛ける・列を丸ごと薄くする | Render.overItem / Render.fadeAll |
| 1 枚の絵を三角形の列に貼って曲げる（髪・布・2D の骨アニメの mesh。Godot の Polygon2D の texture と uv。CPU の描き出し・GL・WebGPU で描く） | Render.texturedPolygon（`Render.texturedPolygon(名前, 頂点と uv の列, 三角形の番号, z)`・色と濃さは tinted / fade） |
| 1 枚の絵（アトラス）の一部の矩形だけを切り出して貼る（倍率・反転・中心原点はパイプ修飾で後がけ） | Render.spriteRegion（`Render.spriteRegion(名前, 矩形, z)`） |
| 修飾パイプの末尾で置き場所を与える（`{ at = …, item = … }` の糖衣。中心置きは At 族） | Render.at |
| 列を丸ごと動かす・pivot 不動点で一様に拡縮する（Clipped の切り抜き矩形も追随） | Render.movedAll / Render.scaledAllAround |
| 太さのある線・棒を引く（法線を手計算しない） | RawDraw.lineSeg / Quad.strip |
| 折れ線（polyline・点の列を太さのある線でつなぐ。節は丸くつながる） | Bezier.polyline（太さを途中で変えるなら Bezier.stroke） |
| 文字を中央に置く・幅を測る | TextDraw.centered / TextDraw.width |
| 箱に枠線を付ける（半透明の枠も） | Render（outline / outlineA） |
| 同じ絵を色だけ変えて使い回す | Render.tinted |
| 部品の集まりを丸ごと手前・奥へ動かす | ZStack.of に積む順・ZStack.topLayer |
| 画面ごと動かす・縮める・薄める・切り抜く（中から手前の層へ送った物にも掛ける） | ZStack.mapItems(Render.scaledAllAround / movedAll / fadeAll …) |
| 画面を素材にする・複数光源・残像を作る（レンダーターゲットに描いてテクスチャとして貼り戻す） | Pass（`App.withPassPlan` に `Render.passPlan(列)`）。ターゲットは design 解像度・宣言順に本編より先に描かれ、`Render.sprite(name, z)` で貼れる |
| Pass を描き出し（HeadlessRender の PassSpec）へ詰め替える（Shader 面の外し忘れを防ぐ） | Render.passSpecOf |
| 全面でない面（横長のストリップなど）から pass を等倍・鏡像で読む（陽炎・水面の映り込み） | Render.passStripDy（Shift の dy 場を作る） |
| ポストエフェクト（post processing・ビネット・CRT・ディザ・歪み）を画面全体に掛ける | PostStack |
| シェーダー（ShaderGraph・自作の面・GLSL）を宣言で書く | ShaderDoc / ShaderGen |
| ミニマップ・レンダーテクスチャ・別の viewport に描く（SubViewport） | RenderTarget / Viewport |
| フルスクリーン・解像度の切り替え | Display / Viewport |
| 描画順・前後関係（z-index・Y ソート・レイヤー） | ZStack / SortingLayer / ZBand |
| 図形を描く（draw_rect・draw_circle・draw_line・Graphics） | RawDraw |
| 三角形分割・多角形（Polygon・Triangulate） | Triangulate / Polygon |
| ピクセルバッファ・画素を直に書く（Texture2D.SetPixel・Image） | PixelBuffer |
| スプライン・曲線（Bezier・Catmull-Rom・Path2D）を引く | Bezier / Curve |
| 場面転換・画面遷移・画面の切り替え・シーン切り替え・暗転（scene transition・フェード・ワイプ） | Transition |
| 画面を一瞬光らせる（フラッシュ・閃光・白飛び） | Transition（`Kind.FadeIn` に白い color と短い秒を渡す） |
| 画面を白黒・沈んだ色・セピアに寄せる（grayscale・desaturate・彩度を落とす） | PostStack.withColorGrade（`saturation = 0.0` で白黒・`temperature` で暖色と寒色） |

## モジュール 1 行紹介

- **PostStack** — 画面全体の後がけを値の束 1 つで言う（Unity の Post-processing Stack・Godot の Environment と同じ役目）。順・Pass・描き先はエンジンが決め、View の絵に掛けて HUD には掛けない。中身は Render.Pass と ShaderDoc の面への展開で、描き手は触らない。
- **光る物だけをにじませる（PostStack の `BloomSource.Pass` の手本）** — 灯りでない明るい物（白い張り紙・明るい窓）までにじむ時は、場面の明るさで切る `Luminance`（既定）をやめ、光る物だけを描いた Pass を元に指す。
  - 組み方: 部屋の物を 1 つの列で持ち、**同じ列から world 用と光る Pass 用の 2 回描く**。光る物はそのままの色で、光らない物は `Render.silhouetteAll`（列ごと）か `Render.silhouette`（1 つ・`Option`）で黒の影絵にして奥の灯りを隠す。Pass は `App.withPassPlan` で足し、`PostStack.withBloom(Some({ size = .., strength = .. , source = PostStack.BloomSource.Pass({ name = "glow" }) | PostStack.bloom() }))` で指す（post.json は `"source": { "kind": "Pass", "name": "glow" }`）。写経元は bench/gl_parity の `PostScenes.postStackGlowPass`。
  - fade・turned・Clipped は、列に掛けてから 2 回描けば world と光る Pass の両方に掛かる。
  - 明るさは bloom の `strength` で決める（Pass の色は 0..1・threshold と smoothness は効かない）。Pass は場面の 1 を超えた明るさを持たないので、`Luminance` の時と同じ strength では弱く出る。数倍から合わせる（比べの場面 `bloomCmpPass` は Luminance の 1.0 に対して 5.0）。「この灯りだけ 3 倍」は、ほかの灯りを 1/3 に下げて `strength` を 3 倍にして書く。
  - 灯りの揺らぎのように strength を毎コマ動かす時は、`withPostStack` で毎コマ新しい Stack を返さない（Pass の並びと Spec を毎コマ組み直す）。Stack は Resources に 1 回作り置き、動かす数だけ `App.withPostStackParams(stackOf, w -> PostStack.noParams() |> PostStack.withParamsBloomStrength(s))` で渡す。
  - `Render.silhouette` は Shader の面と Scene3d を影絵にしない（None・半透明の水面や 3D の場面が黒い箱になるため）ので、不透明な壁でも灯りを隠さない。隠したい時は、同じ大きさの黒い Box を光る Pass に置く。Add と Multiply の物も None（暗くするオーバーレイやハロが灯りを全部消すため）。
  - 光る Pass の描き先は PostStack の `tune#basis` と `bloomScale` に揃える（手本は Window の 0.5）。fog と distortion は通らない（霧の奥の灯りも光る・歪めても光の位置は歪まない）。
  - 光る Pass の items も字の照合・予算の数え（`warnOverBudget` の上限 2000）・`assetNames` に入る。2 回描くと予算を 2 倍使うが、GPU の手間も実際に 2 倍。
  - 光る Pass では角丸を避ける（角丸の縁は GL だけが AA を掛け、ブルームで GL と CPU の差が広がる）。避けられない場面は比べを `exact = false` にする。
  - 指した名前の Pass が無い時、ブルームは黒を読んで効かない。前のコマまでに宣言した名前なら `Render.PassPlanIssue.ReadsUndeclaredTarget` が知らせるが、一度も宣言していない名前（綴りの間違い）は絵の名前として読まれ、何も知らせない。効かない時は名前を `App.withPassPlan` の Pass と照らす。
- **ExposureAdaptation** — 露出を、ゲームが決めた場所の狙いの明るさへ時間をかけて近づける純粋な関数（明るい所へ入った直後の白飛び）。絵を測る自動露出ではない（AutoExposure の名前は空けてある）。
- **Render** — 「何をどう見せたいか」だけ書いた Item を、描画部が食べられる形に変換する。
- **RawDraw** — 単色ベタの図形プリミティブ（box / circle / star / ellipse / sector / ngon など）。材料であって、View に直接並べる完成品ではない。正当な用途は HUD 下地・デバッグ描画・fail-open の仮板。
- **ZStack** — 描く順を「積んだ順」で決める木（leaf / of / zIndex / topLayer / mapItems）。z の数は葉の中の小さな前後（0..31）だけ。
- **SortingLayer** — 画面全体の層を名前で宣言する表（trait。ゲームが enum の instance で範囲を書く）と、層ごとの ZStack の木を 1 本の絵の列にする compose。区画を越えたら天井で止め、ViewCtx#warnOnce で 1 回だけ知らせる。
- **TextDraw** — 文字列を「中心をここに置きたい」で配置する。
- **RichText** — 一部だけ色や太さの違う文章をスパンの列として持ち、描画アイテムへ組む。
- **Quad** — 回転した矩形や太さのある線の、四隅の座標を計算する。
- **Bezier** — ベジエ曲線の平坦化と、曲線から作る描画部品。
- **Transition** — 進行度 t から画面を覆う/晴らす描画物を作る（フェード・ワイプ）。

## 矩形だけの画面から脱する（絵の下限）


`RawDraw.box` を並べただけの画面は未完成。求めるのは次の 4 つの**性質**で、**どの画風で
満たすかは自由**（画風はゲームごとに決める。詳しくは `docs/art-ref/visual-dict.md`、
シェーダーの語彙は [shader-doc.md](../shader-doc.md)）。下は手の一例。

| 満たす性質 | 手の例 |
|---|---|
| 面に階調か質感がある | ShaderDoc + Render.shaderFill / Render.vgrad・gradPolygon / Material（粒・きらめき・染み）/ Render.striped・checker / PxShade のディザ |
| 主役が背景から分離して読める | PxShade（ふち光・接地影）/ Render.glowAt / Render.outline / 明度差・色相差 |
| 層が分かれている（奥・主役・手前） | ZStack（積んだ順で描く木）+ SortingLayer（画面全体の層の表と compose）/ Transition の覆い（docs/z-bands.md「表は根・中は木」） |
| 時間が流れている | Fx・FxDoc（粒）/ Sway（揺れ）/ Anim（コマ替え）/ Scatter / Daylight |

光と影で色そのものを分けたいときは **Color.warm / Color.cool**。
