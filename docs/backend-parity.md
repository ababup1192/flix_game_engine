# 描画部の対応表（実機と生成した絵を食い違わせない）

## 決まり（2 本の描き手を保つ範囲）

1. **式の所は 1 つの元から出す**（`LightModel3d`・`ShaderDoc` の形）。新しい式を GLSL と Flix に手で 2 回書かない。
2. **絵の退行の元にならない物は「GL だけ」と書いて CPU に足さない**（MSAA と同じ扱い。例: インスタンス描きは CPU では普通の輪で描くので、足す物は無い）。
3. CPU に足すかの物差しは「その属性を使った場面を、比べる描き出し（`make render-all` の `build/shots/`）と reference で退行を止めたいか」。止めたくない物は 2 にする。

絵を描く経路は 2 つある。**どちらも同じ指定（`GameEngine.Drawable` / `PolygonRenderCmd`）を
受け取り、同じ絵になっているべき**。

| 経路 | 誰が使うか |
|---|---|
| **GPU**（`render_gl`。既定は WebGPU の backend・`FLIX_GE_BACKEND=gl` か WebGPU を使えない機械は GL の backend） | 実機。`make run` で見える絵・窓なしの 1 枚撮り（`GpuShot`）・動画（`VideoOut`。今は GL） |
| **SoftRaster**（`engine_tools`） | 生成・スナップショット・F8 注釈・エディタのプレビュー |

下の対応表の「GL」の列は GPU の backend を指す。WebGPU と GL の backend は同じ `RenderList` を流し、
同じ機械で画素を比べる門がある（`make webgpu-v1-check`（2D・許す差は `bench/webgpu_v1/tolerance.tsv`）・`make -C bench/webgpu_v2 run`（3D・許す差は場面ごとに `bench/webgpu_v2/src`））。
WebGPU を使えない機械（Dawn のネイティブを配っていない OS など）では、起動の時に `[backend] WebGPU を使えない: … — GL で起動する` を 1 行言って GL で描く。
ブラウザも既定は WebGPU（`navigator.gpu`）で、頁の `?fge=webgl2`（`?fge=gl` も同じ）で WebGL2。WebGPU を使えないブラウザ
（`navigator.gpu` が無い・adapter や device が取れない・pipeline（WGSL）や絵を上げる所で落ちた）は console に
`[backend] WebGPU を使えない: … — WebGL2 で起動する` を 1 行出して WebGL2 で描く。下の節の WebGL2 の数は WebGL2 の頁の物。

## ブラウザ（WebGL2）とデスクトップの絵

ブラウザは GL の 3 本目の実装で、同じ `render_gl` の本体を `GlContext` の `WebGl2` で動かす。比べ方は `docs/web-capture.md` の頁の旗 `capture:<n>`。
合格の線は、同じ場面・同じカメラ・同じ大きさで、RGB の差が 2/255 以下の画素が 99.9% 以上（cutout の縁は除く）。

| 場面 | 大きさ | 差 2/255 以下 | 差 0 | 一番大きい差 |
|---|---|---|---|---|
| `bench/scene3d` 1・2・3・6 コマ目 | 320×180 | 100.000% | 99.997〜100.000% | 1/255 |
| fps3d_lab の部屋 45・55・63 コマ目（msaa 4・Rgba16Float の Pass） | 480×270 | 99.938〜99.943% | 99.699〜99.735% | 45/255 |

2026-11-05・Chrome 156・ANGLE Metal（Apple M4 Pro）。同じ機械のデスクトップの GL の絵と比べた。ほかの機械と Safari・Windows・Android は未測定。

| 確かめた事 | 結果 |
|---|---|
| 骨つきの物（RGBA32F の joint texture・`texelFetch`・`vertexAttribIPointer`） | fps3d_lab の部屋の鎧の人物で動いた。`?glcheck=1` の 63 コマ目まで `texSubImage2D` 100 回（字の分を含む）、getError 0 件。上の表の 3 コマに映っている（2026-11-06 に撮り直して同じ数） |
| 1 体ごとの値（RGBA32F の unit 11・`texelFetch`・`gl_InstanceID`・`drawElementsInstanced`・`flat` の varying） | fps3d_lab の部屋で getError 0 件。`gl_InstanceID` は instance の数えを draw ごとに 0 から数える（baseInstance は WebGL2 に無いので `uInstanceBase` を足す） |
| glb の絵（`LoadProgress.imageDecoder`） | fps3d_lab で 46 枚を解いた（合計約 210 ms・1 枚 4〜7 ms） |
| wasm の 1 コマの CPU の中央値 | `bench/scene3d` 1.3 ms・fps3d_lab の部屋 16.6 ms（隠れた内蔵ブラウザの 7 コマ。`requestAnimationFrame` の回数は測れない） |
| デスクトップの 1 コマの時間（`bench/scene3d`・GlContext へ移す前と後の p50 の中央値） | 前 0.955 ms・後 0.925 ms（同じ測り方で ±10% 揺れる） |
| `classes.wasm` の大きさ | 2D のテンプレは 3D の前と比べて +0.09〜0.12%。`bench/scene3d` は 2D の入口 3.8 MB・`withProject3d` 5.3 MB |

| 指定 | デスクトップ | ブラウザ | 備考 |
|---|---|---|---|
| 標本を持つ描き先の cutout | alpha to coverage | discard | **近似**。WebGL2 に `SAMPLE_ALPHA_TO_ONE` が無い（`GlContext.hasAlphaToOne`）。縁のなめらかさが違う |
| 3D の場面の絵の段（mipmap） | CPU の `Mip.build`（材質の色の絵は sRGB の曲線で平均） | GPU の `generateMipmap`（8 ビットの値のまま平均。`GlContext.prefersGpuMipmap`） | **近似**。段 0 は同じ。遠くで縮んで読む所の色が少し違う（明暗の細かい模様ほど、ブラウザの方が暗めに出る）。GPU の段は平均の仕方を選べないので、色と法線に貼った同じ絵は 1 枚にまとめる。登録の 2D の絵の段つきの写しも GPU の中で写す（読み戻さない）。wasm の `Mip.build` は 1098×1920 の絵 1 枚で約 130 ms かかるため |
| 道で読んだ 3D の場面の絵（`Texture3d.decodeAtUsing`） | バイトを解いた ARGB | JS が持つ ImageBitmap をそのまま上げる（`ImageData.PlatformImage`） | 画素は同じ（どちらも premultiply と色空間の変換を切って解く）。ブラウザの絵は CPU の描き手（SoftRaster）では読めず、0（透明な黒）で読んで 1 回言う |
| `project.json` の textures の絵 | png のまま | 書き出しの時に WebP | 既定は無劣化。`web.compress` で荒らした絵はその分だけ違う |
| `web.embed` の素材（シナリオの `dialogue.json` など） | assets/ のファイルを読む | wasm に埋め込んだ符号を初めて読む時に戻す | 中身は同じ。`web.omit` の物はブラウザ版に無い（読むと NotFound） |
| 字 | 起動の時に作ったアトラス | `font-bake` のアトラス | フォントに無い字は出ない |
| 3D の同じ深さの面の順 | batch の順（下の節） | 同じ | CPU の描き手は置いた順で、同じ絵を約束しない |

差 0 の割合は 1 体ごとの値を texture で読む形にした時に 99.85% から 99.70% へ下がった。どの画素も差は小さく、一番大きい差は変わらない。
ANGLE の Metal の式の組み方（積と和の融合）が uniform と texel で違う、というのは見立てで、原因は確かめていない。

### 同じ深さの面の順は約束しない

同じ平面に重ねた物のどちらが勝つかは約束しない。GL は `GL_LESS` で先に描いた物が勝ち、描く順は「頂点の色の物 → 骨つきの物 → 材質の物（プログラムの番号の順）」の中で、batch の頭の物が来た順に batch をまとめて描く（形 X・Y・X は X・X・Y）。
CPU の描き手は道を分けず、置いた順で先の物が勝つ。重ねて見せるなら少しずらす。

## なぜ表が要るか

この開発の流儀は 3 つとも「SoftRaster が実機と同じ絵を写している」前提に乗っている:

- 絵の開発ループの前後の比べ（`make compare SHOTS=` は SoftRaster の絵どうしを並べる。`make render SHOT=` と `make render-all` は GPU が既定で、
  下の表の「近似」の所（字・多角形の縁）が SoftRaster と少し違う。前後を並べる時は同じ描き手の絵どうしで見る）
- リグレッション防護（比べる描き出しの `build/shots/` と reference のバイト比較。docs/headless-render-recipe.md の 9 節）
- 「挙動を変えていない」の機械証明（生成前後のバイト一致）

SoftRaster が指定を黙って落とすと、**スナップショットは「実機と違う絵」を正しいものとして固定する**。
しかも穴は開きっぱなしになりやすい — 新しい属性を GL にだけ足しても実機では見えるので、
誰も困らないまま SoftRaster が置き去りになる（実際、傾き `rotation` はずっとそうなっていた）。

## 対応表

| 指定 | GL | SoftRaster | 備考 |
|---|:--:|:--:|---|
| position / scale / centered | ○ | ○ | |
| rotation（傾き） | ○ | ○ | 軸は四角の中心。式は両者で同一（`pos + size/2` まわり） |
| color（tint）/ alpha | ○ | ○ | |
| uvOffset / uvScale（部分矩形） | ○ | ○ | |
| 反転（scale の符号） | ○ | ○ | |
| zIndex の並び | ○ | ○ | (z, 追加順) の安定ソートで両者一致 |
| clip（切り抜き矩形） | ○ | ○ | 量子化は `DrawCmd.clipPixels` を共有 |
| blend（Add / Multiply） | ○ | ○ | 式は `SoftRaster.blendPixel` にテストで固定 |
| style（角丸・枠・縞・市松）on 単色 box | ○ | ○ | 枠の濃さ（borderAlpha）も両者対応 |
| 単色 box の枠の太さ | ○ | 近似 | GPU は箱の内側へ指定の px 全部を指定の濃さで塗る（小数の太さは端の 1 画素がその割合）。SoftRaster は Java2D の線で、縁の上を中心に引く |
| 傾いた単色 box の縁 | ○ | ○ | 傾いた箱（0・90・180・270 度以外）だけ、面を 2px 広げて距離で縁をなめらかにする。軸に平行な箱は硬い縁のまま。傾いた面を辺で接して並べると薄い筋が出るので、傾いた面を並べる時は 1px 重ねる。SoftRaster は Java2D の AA |
| 単色多角形の塗り | ○ | ○ | **縁だけ近似**: SoftRaster は Java2D の AA、GL は AA なし |
| 頂点色つき多角形（grad のグラデ） | ○ | ○ | 補間は同じ線形の式（扇割りは `DrawCmd.gradTriangles` を共有、式は `SoftRaster.gradSample` にテストで固定）。縁は両者とも画素中心判定で AA なし — 単色多角形とは縁の写りが違う |
| 絵つきの多角形（`Render.texturedPolygon`・`PolygonRenderCmd#texture`） | ○ | ○ | GL は 1 個 1 行（`ListRowKind.TexPoly`）で描き、絵は sampler object で双線形・端の外は端の色（スプライトの NEAREST + REPEAT では読まない）。WebGPU も同じ行を専用の pipeline（`WebGpuShader.texPolyWgsl`・頂点は多角形の buffer を stride 48 で読む）で描き、絵は双線形・clamp-to-edge の group（`WebGpuPaint.linearGroupOf`）で読む。WebGPU の描き先は上下逆に格納しないので Pass の絵を貼る時も v を返さない。bench/webgpu_v1 の `texturedPolygon`・`texturedPolygonPass` は GL と 0 px。gl_parity の `texturedPolygon` は 310 px・max ±1（色の境目の双線形の坂の丸め・縁の取り方の差は 0）。SoftRaster は画素中心判定（AA なし）・重なった三角形は並びの順に全部混ぜる・標本は `ShaderEval.Internal.sampleTexAs` の双線形で端の外は端の色。静的層（`withStaticLayers`）は uv を持てないので絵つきを入れずに外し、1 行知らせる（動的な Item で置く）。Pass の読みの検出（`Render.Internal.PassReads`・`HeadlessRender.passReads`）は sprite と同じに絵つきの名前も数える。GPU の対応は plans/textured-mesh-2d.md の S2・S3。ブラウザは WebGL2・WebGPU とも描ける（engine の外の立ち絵の頁で確かめた・2 つの差は 520 px / 303,750 px で継ぎ目と縁だけ。門の場面は無い） |
| 絵つき多角形のアルファマスク（`Render.alphaOnlyMask`・`Render.alphaMasked`） | ○ | ○ | `PolyTexture#alphaOnly` はテクスチャの RGB を無視して α だけを `color`（R/G/B チャンネル）で出力し、`Clear(black)` + `BlendMode.Add` の Pass へ複数マスクを RGB 3 チャンネルに詰めて描ける。`PolyTexture#alphaMask` は画面空間のマスクテクスチャを双線形・半テクセルクランプ（`uvRect`）で標本し、指定チャンネル（Red / Green / Blue）と `Normal` / `Inverted` で出力 α を乗算する（Multiply ブレンドより前に適用）。GL（unit 1 `uMaskTex`）・WebGPU（`texPolyMaskedWgsl`・`@group(2)`）・SoftRaster（8bit / HDR）の 3 経路で同一式。Pass の読み検出（`PassReads`・`HeadlessRender`）と `DrawHash` の鍵にも含む |
| 多角形マスク付きスプライト（mask の型抜き） | ○ | ○ | **縁だけ近似**（単色多角形と同じ注記）: GL はステンシル・SoftRaster は Java2D の clip で、どちらも AA なしの硬い縁。mask はクアッドのローカル座標なので rotation・反転が両経路とも同じ式で追随する。グリフ（font_）は対象外。GL では mask 付き 1 体ごとに run の一括 draw から単発 draw に落ちる。レンダーターゲット（Pass）の中でも抜ける（ターゲットの FBO にもテクセル寸法のステンシルがある。gl_parity の passMask） |
| **style（`BoxStyle`）on テクスチャ / 文字** | ○ | **×** | 落とす。生成するときに件数を報告する |
| 文字の描き方 | SDF シェーダ | 出力解像度の TTF を直接 drawString | **近似**。小サイズでは生成した方がくっきり出る |
| 細い線と小さい字（GPU の描き手） | WebGPU・GL・ブラウザは字の距離場を 1 画素 4 点で読む（アトラスの左上の 1 画素 = 余白の値） | 変えていない（drawString） | WebGPU と GL は確かめた（差 max 2/255）。ブラウザは未確認 |
| 文字に重ねた層（`Render.styled`・影・光・縁・色の段） | 字までの距離（SDF）から濃さを出す。書体の `effectRange` より外は切れる（1 回知らせる） | 字の輪郭を太らせた面を重ねる（ぼかしは 6 段）。`effectRange` は見ない | **近似**。縁の画素とぼかしの濃さが違う |
| ならさない書体（`fonts[]` の `"antialias": false`） | 距離場を二値にする。しきい値は字の縁から外へ 0.28 bake px（1.5 倍で線が欠けないため）なので、輪郭より少し太い。光とぼかしはならす | 字の輪郭をそのまま縁を切って塗る | **近似**。太さが 0.28 bake px（生成する大きさ基準）違い、縁の画素が変わる。固い層の条件は両方 `hi - lo <= 0.001` |
| 宣言シェーダーの面 | 本物の GLSL | `ShaderEval` の画素評価 | **近似**。式は揃えてあるが完全一致は保証しない |
| シェーダー面の tex 場（`Field.Tex`） | sampler uniform + sampler object | `texEnv`（画素表）を `ShaderEval` が標本 | 標本の量子化は**同一を保証する**: NEAREST（`floor` の釘打ち式）・CLAMP（端に張り付き）・8bit/255 の正規化・pass の上下逆の吸収位置（GL の uTexFlip だけが持つ）。テクスチャ値**以降**の float 合成は宣言シェーダー面と同じく近似。pass の alpha チャンネル（`chan:"a"`）は GL のブレンド副産物なので一致保証なし |
| レンダーターゲット（Pass） | ○ | ○ | sprite で貼るときの標本は最近傍（NEAREST）を**保証する** — 縮小→再拡大のピクセライズ/モザイクはこれに依存してよい。中の Shader 面も両経路で描く（gl_parity の passChain）。読みの決まり（まだ描いていない pass は黒・自分の名前は history）は `Render.resolvePassReads` 1 か所で書き換え、両経路が同じ結果を使う（passLaterRead）。**history（前のコマ）は突き合わせない** — 描き出しと 1 枚撮り（GL・WebGPU）・動画は透明、窓だけが前のコマを写す |
| 縮んだ pass（`RenderTarget.Descriptor` の scale） | viewport でテクセル寸法へ縮める（投影は design のまま） | design 解像度で描き、GL がテクセルを塗る点で 1 画素拾う（面はその点で評価） | テクセルの格子にそろった座標（scale 0.5 なら偶数）の絵は**同一を保証する**（passHalf）。奇数座標の箱の縁も合わせてある（縦は「境目なら上」— GL のターゲットが上下逆格納のため）。面の中の式（市松の升目など）が標本点にちょうど乗る所は近似。割り切れない倍率（0.33 など）は B 段階（この Mac では 0 px） |
| tex 場の Linear（`sampler` 節） | sampler object の GL_LINEAR | `ShaderEval.Internal.sampleTexLinear`（同じ点・同じ重み） | **近似**: GPU は補間の重みを固定小数に丸めるので ±1/255 程度ずれうる（B 段階 linearRead。この Mac の実測は 0 px） |
| 面に渡す数（`param`） | uniform `uParamN`（float32） | `ShaderDoc.bindParams` で `const` に置き換えて評価（float64） | `const` と同じ扱い（gl_parity の paramRead は 8bit で半分に乗らない値で A 段階 0 px） |
| HDR の Pass（`RenderTarget.withHdr` → Rgba16Float） | `GL_RGBA16F` の FBO | `SoftRaster.PassImage.Rgba16Float`（書くたびに half に丸める） | 書き込みの決まり（面の rgb は [0, 65504]・α は [0, 1]）は両経路で同じ（hdrPass は A 段階 0 px）。読む側の補間とぼかしは half と float32 / float64 の丸めで ±1 が出る（B 段階 hdrWindowHalf）。**近似 2 つ**: (1) sprite・字・箱・多角形は 8bit の下書きに描いてから float で混ぜるので、1 を超える色の sprite は下書きで 1 に切られ、1 つの Drawable の中の重なりは 8bit に丸めてから混ぜる。(2) sprite・ビルボードが Rgba16Float の Pass を読む時、描き出しは 0..1 に切ってから tint を掛ける（GL は tint を掛けた後に書き込みで切る）ので、tint が 1 より小さい所で 1 を超えた値の写りが違う。3D の材質の tex 場が Rgba16Float の Pass を読む時は、GPU（`ShaderGen.compile3d`）は切らずに読んで光を掛け、書き込みで切る。描き出しは 0..1 に切ってから読むので、1 を超えた値を読む材質は、光で暗くなる所ほど明るさが違う |
| 奥行きの Pass（`RenderTarget.Format.R32Float`） | `GL_R32F` の FBO（blend を切って置き換えで描く・Linear で読む面は Nearest に直す）。WebGPU は r32float（unfilterable-float の layout） | `SoftRaster.PassImage.R32Float`（float32 に丸め・half に丸めない） | **同一を保証する**の範囲は値の丸めまで。2D の描き物は CPU では描かない（3D の場面だけ）。作れない WebGL2 は Rgba8Unorm に落とし、3D の描き手へ渡さない |
| 画面の上の SSAO（`PostStack.withAmbientOcclusion`） | render_gl の AST（`Render3d.ScreenPasses`・f32） | 同じ式の Flix（`SoftRaster3d.ScreenEffects`・Float64） | **近似**: tap の角の cos・sin と模様の fract の丸めの境目の画素で 1 tap だけ別の画素を読む。gl-parity の SSAO の 5 場面の許す画素の数で止める |
| テクセルの数（`Field.TexSize`） | `float(textureSize(uTexN, 0))` | texEnv の絵の width / height | **同一を保証する**（整数の数。texSizeScaled は縮んだ Pass を 1 テクセルずつずらして読む B 段階で 0 px）。無い名前は描き出しが 0・実機は何も貼らない unit の寸法（ドライバ次第で、gl_parity では確かめていない） |
| 面の大きさ（`Field.RectSize`）・Bayer（`ShaderDoc.bayer4`） | fragment の `uRectSize`（頂点と同じ uniform・design の px）。WebGPU は values の RectSize の欄 | `Render.shaderSurfaces` が面の大きさの Const に置き換えて評価（`bindRectSize`） | **同一を保証する**（rectBayer は大きさの違う 2 つの面を B 段階の許容 0 px で比べる・wgsl-rows の rectSize 行で GL と WebGPU が一致）。3D の材質では読めない |
| トーンマップ・FXAA（`PostProcess`） | ShaderGen の GLSL（float32） | ShaderEval（float64） | 宣言シェーダーの面と同じ**近似**。曲線の式の丸めが 8bit の境目に落ちた平らな面が ±1（B 段階 tonemap）・FXAA は明るさの比べの境目と Linear の重みの丸めで斜めの縁の画素だけが割れる（B 段階 fxaa） |
| MSAA（`RenderTarget.withMsaa`） | 標本を持つ renderbuffer の FBO に描き、Pass を読む前に resolve。cutout の材質は alpha to coverage | **しない**（CPU の絵は MSAA の無い絵のまま） | **GL だけ**。差は物の縁の画素だけに出る（B 段階 msaaEdges は差の数に上限と下限を置き、下限で MSAA が効いていることを見る）。描き出しの鍵は samples を入れない（CPU の絵は samples によらず同じ） |
| 3D の空・半透明・両面（`Scene3dCmd#sky`・`withAlphaBlend`・`withDoubleSided`） | 空は画面いっぱいの四角・半透明は深度を書かない glBlendFuncSeparate・両面は GL_CULL_FACE を切る | 空は画素ごとの skyFill・半透明は 2 段目で遠い順に重ねる・両面は裏の三角形を捨てない | 3D の場面と同じ**近似**（B 段階 skyGradient3d・glassPane3d・doubleSided3d）。半透明の物の 2 枚が分け合う縁の画素は、CPU は左と上の縁を持つ方だけが塗る（GL のラスタライズの決まりと同じ考え） |
| 3D の空の太陽・頂点の変形（`Scene3d.withSkySun`・`withWind`・`withWaves`・ShaderDoc の `PositionOffset`） | 空の frag と +sr の材質の映り込みが LightModel3d の木の式で円盤とにじみを足す・頂点シェーダーが値の 8 つ目で風か波を選び、波は法線とタンジェントも替え、動かした量を varying の vOffset で frag へ渡す | 同じ木の式（生成した SoftRaster3dLight）・instanceTris が同じ式で頂点と法線を動かし、動かした量を頂点の欄で補間する | 3D の場面と同じ**近似**（B 段階 skySun3d・waves3d・waveCrestFoam3d・windSway3d。WebGPU は make -C bench/gl_parity webgpu の V1 の場面）。影の地図はどの描き手も揺らさない |
| 不透明の写し（葉 `SceneColor`・`SceneDepthDifference`） | 不透明の物を描き終えた色と深度を `glBlitFramebuffer` で 1 標本の絵へ写し、全画面の pass が RGBA16F の 1 枚（rgb = 色・a = 目からの直線の距離）に詰めて unit 16 から読む。WebGPU は場面の絵をそのまま読む pass | 1 段目（写しを読まない不透明・映り込みだけを読む物の環境マップ版・ビルボード）の色と奥行きの配列から同じ 1 枚を作り、写しを読む材質だけ写しつきで組み直して 2 段目で塗る（距離の式は `Scene3d.Internal.OpaqueCopy` の 1 か所） | GL と WebGPU は同一（gl-parity の `opaqueCopy3d` の WebGPU の 1 枚撮りで 0 px）。CPU は 3D の場面と同じ**近似**（B 段階 `opaqueCopy3d` の許容 300 px・測った差は 205 px。ずらした先が物の縁にかかる画素と、距離が smoothstep の幅の内にある画素で、GL の 24bit の奥行きと CPU の Float64 の奥行きが縁で入れ替わる）。標本つきの描き先は、GL が標本つきの深度を直に・色を描き先と同じ形式の絵へ resolve してから読み、WebGPU が色を resolve の先へ書いて標本つきの奥行きの標本 0 を読む（`opaqueCopyMsaa3d`: CPU とは縁の画素の差 1713 px・WebGPU と GL は標本の並びが違い ±95 まで）。`staticGroup` の持ち越した行は写しの前後に分けて描き（`opaqueCopyStatic3d`・`opaqueCopyDecal3d` は GL と WebGPU が 0 px）、デカールの板は写しの前に描く。映り込み（`Scene3d.withReflections(ScreenSpace)`）は映り込みだけを読む行を写し 1 の後・奥が透ける行を写し 2 の後に描く 2 段で、3 つの描き手とも同じ式（`ShaderGen.ssrSource`・`SoftRaster3d.Internal.ScreenReflections`）。粗い面のにじみは写しの色のmip（`Render3d.OpaqueCopyPass.downsampleFragment`・`SoftRaster3d.OpaqueCopy.mipsOf`）を 3 つとも同じ式で作って読む（`screenReflectionRough3d`: GL と WebGPU は 96 px・±1、GL と CPU は 1,229 px・±2）。`opaqueCopyTwoStage3d` は GL と WebGPU が 0 px・GL と CPU は 169 px（最大 ±92）、`screenReflection3d` は GL と CPU が 586 px（最大 ±6）・GL と WebGPU が 46 px（最大 ±159・床の奥の縁の 1 行で当たりの境の判定が 1 歩違う）。写しの距離は射影のレンズシフト（[2][0]・[2][1]）を入れて戻し、レンズシフトのカメラの `opaqueCopyLensShift3d` は GL と CPU が 322 px（最大 ±18）・GL と WebGPU が 1 px（±1・ガラスの縁） |
| デカール（`Decal3d.buildInstances`） | 板はふつうの置いた物（半透明か cutout の材質）。SSAO の場面では材質の版の鍵 `+ab` で半透明でも mask を読む | 同じ板を同じ道で描く。半透明の塗り（`SoftRaster3d.Blended`）が材質ごとに SSAO の有無を選ぶ | 3D の場面と同じ**近似**（B 段階 decal3d・decalAmbientOcclusion3d）。差は lightmap の板と浅い角の床の板の texel の境・SSAO の mask の ±1 だけ。板の形は engine の純粋な関数が作るので両経路で同じ |
| ベイクした点光源の影（Shadowmask・`Scene3d.withBakedShadows`） | 材質の版 `+smask` が 2 本目の uv でベイクした絵（mip のレベル 0・Linear）を光のループの前に 1 回読み、灯りの枠の表（`Scene3d.Internal.Baked.slotsOf`）の channel と動く物の旗で地図と比べる（GL と WebGPU は手書きの 2 本の字 `Render3dShaders.pointShadowsBakedText`。食い違いは `TestPointShadowVariants` が手順の行ごとに止める） | `SoftRaster3d.PointShadows.litAt` が同じ表と同じ式で読む | **近似**。`V2_ONLY=baked make -C bench/webgpu_v2 run`（柱と梁の箱・灯り 3 本・960×540・CPU の絵は debug/cpu）: GL と WebGPU は差 2/255 以下 100.000%（max 1）、CPU と GL は 100.000%（bakedLamps・max 46 の 1 px）と 99.990%（bakedMoving・53 px）。影の地図だけの同じ場面の CPU と GL（99.98%）と同じ桁（12-03・Apple M4 Pro） |
| 透明から始める Pass（`LoadOp.ClearTransparent`）の中の 3D の場面 | 場面の画素の α をそのまま Pass に書く | **出ない**（層を `SoftRaster.blendPixel` で重ねると Pass の α が 0 のまま残り、貼っても見えない） | **既知の穴**（3D の場面全部。半透明に限らない）。Pass の中に 3D を描くなら `Clear(色)` で始めるか、場面の background を Some にする。GL の側も、何も無い所に重ねた半透明は α を掛けた色が Pass に入り、貼る時にもう一度 α を掛ける |
| 倒した影（`Shadow.projectedRuns`） | gradPolygon（Multiply） | 同じ | 斜めの縁と頂点ごとの濃さは多角形の近似のまま（B 段階 castShadow） |
| `pow` の負の指数・`div` | float32 | float64 | 近似: 答えの上切り 1e6 の手前の大きな値・`div` の割る数が 0 に近い所（0 になるかが float32 と float64 で割れうる）は差が出うる |
| 組み込み放射テクスチャのスプライト（`Render.lightAt` / `darkAt`） | ○ | ○ | **一致**（radial scene が機械証明）。土台は `RadialBuiltin` の画素定義 — 減衰カーブは rgb だけに書き込み **alpha は常に 255**。alpha=255 なら Add は `d+s` の整数の足し算で GL（float 合成）と CPU（整数合成）の丸めが消える。Multiply（`darkAt`）は `d×s/255` が割り切れる下地（白・黒）でのみバイト一致 — 中間色の下地では ±1 の丸め差が出うる（GL は最近接丸め・CPU は切り捨て）。tint・strength の中間値も float 乗算が入るため一致保証は白 tint・strength=1.0 の範囲。もう 1 つの条件は四角の左上が画面内にあること — SoftRaster の出力矩形の丸め（`SoftRaster.ri` = 0 方向切り捨て）が**負座標で 1px 内側にずれ**、等倍の貼りが 1px 縮む（放射に限らず全スプライト共通の既知の穴。画面の左上からはみ出す置き方だけで踏む） |

## エンジンを拡張するときの手順

描画の指定を増やしたら（`Drawable` に属性を足す・新しい `Render.Item` を作る等）:

1. **GL と SoftRaster の両方に実装する**。片方だけなら次へ。
2. SoftRaster に実装しないなら、**`SoftRaster.dropped` に 1 行足して報告させる**。
   黙って落とすのは禁止 — 生成した絵が嘘をつく。
3. **この表を更新する**。
4. 軸や式が両者で揃っているかを、数値のテストか生成した絵の見比べで確かめる。
5. **塗った PNG のキャッシュの鍵（`DrawHash`）に入れる**。`Drawable` の引数や `RasterReq`・`SurfaceCmd` の欄を
   足すと `DrawHash.flix` がコンパイルで止まるので、そこで畳む。SoftRaster の入口に引数を足すなら
   `DrawHash.Frame` に入れて `RenderCache.writePng` から渡す（鍵と塗りを 1 か所の同じ値から作る）。
   入れ忘れると「絵が変わったのに同じ」と言う偽の緑になる（[render-cache.md](render-cache.md)）。

`SoftRaster.dropped` の報告は `HeadlessRender` が描き出すたびに出す:

```
[render] 描き出せない指定: style on textured sprite ×3 — 角丸・枠・縞・市松は単色の box にだけ描ける（title）
```

## 機械での突き合わせ（bench/gl_parity）

上の表の「同一を保証」の行は、`make gl-parity` が機械で確かめる。隠しウィンドウ
（`FLIX_GE_HIDDEN=1`）で GL を 1 コマずつ生成し、同じ scene 宣言を SoftRaster でも生成して
画素比較する（スナップショットは作らない — 基準は「もう片方の経路」）。回し方と scene の規約は
[bench/gl_parity/README.md](../bench/gl_parity/README.md)。

- 比較は 2 段階。**A 段階（同一保証の行だけを使った scene）は RGB バイト一致**が合格線で、
  1 画素でも違えば exit 1。近似の行（縁 AA・文字・float 合成）は数字の報告だけで落とさない。
- **alpha チャンネルは比較しない**（pass の alpha は GL のブレンド副産物 — 表の tex 場の行）。
- 実測記録（2026-08-11・第 1 陣 4 scene）: 単色 box + zIndex + Add/Multiply + 軸平行縞 +
  市松（boxes）、UV 部分矩形 + 反転 + 整数倍率の NEAREST（spriteNearest）、Pass の NEAREST
  整数倍拡大（passPaste）、tex 場の素通し読み（texField）— **全て差 0 px のバイト一致**。
  ±1 の引き直しが要る行は出ていない。
- 実測記録（2026-08-11・Wave F）: 光マップの配管（`Light.lightMapPass` の環境光 box +
  pass 内 Add + `lightMapOverlay` の Multiply 貼り。lightmap）— **差 0 px のバイト一致**。
- 実測記録（2026-08-11・放射）: 組み込み放射スプライト（`Render.lightAt` の Add 重ね置き +
  `darkAt` の白/黒下地 Multiply。radial）— **差 0 px のバイト一致**。かつては最大 ±8 の
  差があったが、放射テクスチャを alpha=255 形（カーブは rgb に書き込み）へ改めて解消した。
- 実測記録（2026-10-20・半透明の幕）: 画面いっぱいの幕（`Render.fade(0.5)`）を色の箱と sprite の上に重ねる形
  （確認の窓の後ろを薄める形。veil）— **差 0 px のバイト一致**。α は 0.5・色は偶数の k/255 に限る（重ねた答えが
  8bit で割り切れる組）。Match3 の動画で GPU と SoftRaster が違って見えた件は重ね方ではなく、面を書き出して貼る道
  （`VideoOut` の bakeSurfaces）が貼り絵を真ん中で置いていたずれだった（左上で置くよう直した）。
- A 段階の scene に入れてよい絵の条件（整数座標・k/255 の色・軸平行縞のみ等）と
  「±1 が実測されたらこの表へ実測根拠つきで追記して線を引き直す」の手順は
  bench/gl_parity/src/Scenes.flix の冒頭に固定してある。
- 描画経路（render_gl / SoftRaster / Frame / ShaderEval）を触ったら手で回す。
  CI には載せない（オフスクリーン GL を CI に用意しない判断はそのまま）。

## 実機の窓の絵を撮り比べる（bin/gl-capture.sh）

gl-parity は 1 コマずつの場面を GL と CPU で比べる。こちらは**実機の起動の道そのもの**（読み込み・App のループ・
画面へ出す直前の絵）を、テンプレの場面ごとに頭の 6 コマ撮って SHA-256 で控える。render_gl の書き換えの前後で、
同じ機械の同じ場面が同じ絵かを見る物差し。描き手は既定の WebGPU で、`BACKEND=gl` で GL の backend を撮る（make の口と script の名前は gl-capture のまま）。

- `make gl-capture OUT=<フォルダ> [BACKEND=gl]` — 撮る。場面は `bin/gl-capture.sh` の既定（game-starter の表紙と遊びの場面と bench/scene3d の 3D の部屋）
- `make gl-capture-check [BACKEND=gl]` — 同じ場面を 2 回撮り、全部のコマがバイト一致するかを見て、この機械の基準とも比べる（基準の無い機械は 2 回撮りの一致だけ）。
  2 回撮りの比べはバイト一致のまま（同じ機械で揺れるのは決まった絵を出せていない証拠なので緩めない）。基準との比べは下の「小さい差で通す」。
  基準は描き手ごとに別: WebGPU は `bench/baseline/0.99.0/gl-capture-webgpu-jwebgpu<版>-<機械>.sha256`（名前に jWebGPU の版＝Dawn の版を入れて pin。頭の `#` の行に撮った adapter）・
  GL は `bench/baseline/0.96.0/gl-capture-<機械>.sha256`。撮り直すのは `make gl-capture-baseline [BACKEND=gl]`（基準の絵も置き直す）
- jWebGPU の版を上げると WebGPU の基準のファイル名が変わり、撮り直すまで「基準が無い」と言う（古い Dawn の基準と比べない）
- 撮っている間はマウスに触れない（マウスの位置は実のカーソルを読むので、hover のある場面の絵が変わる）
- 組む口: `FLIX_GE_HIDDEN`（framebuffer = design）・`FLIX_GE_FRAME_SHOT`・`FLIX_GE_FIXED_DT`（2 コマ目以降も揃える。docs/flow.md）・`FLIX_GE_MUTE`・`START`
- GL の絵は機械とドライバで変わる。基準の SHA を別の機械の撮った物と比べない
- game-starter は src に `make new-game` が埋める字が残っていて、その場では組めないので撮らない

### 小さい差で通す（基準との比べ）

基準との比べは `bin/fge gl-capture-baseline-check` が 1 コマずつ裁く。

1. SHA が基準と同じ → 通す
2. SHA が違う → 手元の基準の絵と画素で比べる。成分（R・G・B・A）の差が **D=4** を超えた画素が **N=64** 以下、かつ差の最大が **M=40** 以下なら
   「小さい差で通した」と 1 行出して通す。超えたら止める（exit 1）。どちらでも「基準 | 今 | 差の所」の絵を `build/gl-capture/diff/` に書く
3. 基準の絵が無い（か、基準の SHA と合わない古い絵しか無い）→ 今まで通り止める

基準の絵（全部で 14 MB ほど）は git に入れず、手元の `build/gl-capture/baseline/<基準のファイル名>/` に置く。基準と同じバイトの絵が撮れた回に
check が自分で置き（基準と同じバイトなのでそのまま基準の絵になる）、`make gl-capture-baseline` は撮り直した絵で置き直す。worktree へは
`make worktree-seed` が main の物を写す。基準の絵が置かれる前に差が出た機械では、1 回目は今まで通りバイト一致で止まる。

D・N・M の根拠（0.103.0 の前に tidepool の title と level の 12 枚が字のふちでずれた時の実測）:

| | 違う画素 | D=4 を超えた画素 | 差の最大 |
|---|---|---|---|
| 字のふちのずれ（通したい） | 16〜18 | 3〜12 | ±11〜±16 |
| tidepool の 1 コマ分の動き（止めたい） | 1 万〜2.7 万 | 1,393〜2,132 | ±47〜±156 |
| rpg の battle・talk の 1 コマ分（カーソルの点滅） | 63〜85 | 63〜79 | ±242 |
| 16×16 を塗りつぶした絵の欠け | 256 前後 | 256 前後 | 大 |

M は今日の最大 ±16 の 2.5 倍、N は今日の最大 12 の 5 倍で、止めたい物はどれも N か M のどちらかで 1 桁以上外れる。
sound-novel の talk の 1 コマ分（92 画素・±3〜4 のゆっくりした変化）は D 以下なので通る（目では見分けられない差）。
確かめは `go test ./internal/compare/ -run Capture`（実機の撮り物での確かめは `GL_CAPTURE_OLD`・`GL_CAPTURE_NEW` に 2 つの撮り物のフォルダを渡す）。
値を替える時は `--threshold` `--max-pixels` `--max-delta` で試してから `DefaultCaptureTolerance` を直す。

### GL の呼び出しの並びを控えて比べる（`FLIX_GE_GL_LOG`）

描き手（render_gl）を直した前後で、実機の GL の呼び出しの並び（関数・引数・戻り値・送ったバッファの CRC）が同じかを比べる。

- `FLIX_GE_GL_LOG=<ファイル>` を上の撮り方と一緒に置いて 2 回起動し、ファイルを diff する。起動の分と頭の `FLIX_GE_GL_LOG_FRAMES` コマ（既定 6）を 1 行ずつ書き、コマは `--- frame n` で区切る
- GL の backend だけの口（`FLIX_GE_BACKEND` を置かなければ GL で起動する）
- 控える間は起動画面を描かない
- engine の作業場では gl-capture の場面で流す

## 基準（bench/baseline/<版>/）

後の段の「変わっていない」を数で比べるための控え。0.76.0 の分は `bench/baseline/0.76.0/` にある。

| ファイル | 中身 | 取り方 |
|---|---|---|
| `gl-parity.txt` | gl-parity の行（場面ごとの差の数） | `make gl-parity` |
| `gl-parity.sha256` | gl-parity の CPU の絵（GPU に依らない。同じ JDK・同じ CPU の種類で比べる）と GL の絵の SHA-256 | `bench/gl_parity/debug/` を shasum |
| `gl-capture-<機械>.sha256`・`gl-capture-webgpu-jwebgpu<版>-<機械>.sha256` | 上の撮り比べの SHA-256（GL・WebGPU。同じ機械でだけ比べる。画素で比べる基準の絵は git の外の `build/gl-capture/baseline/`） | `make gl-capture-baseline [BACKEND=gl]` |
| `scene3d.txt` | 3D の部屋の CPU の絵の SHA-256 と、CPU で描く時間の中央値 | `FGE_RENDER_CACHE=off make bench B=scene3d-still`・`make bench B=scene3d-cpu` |
| `gl-parity-cpu.tsv` | gl-parity の場面ごとの CPU の描く時間の中央値（同じ機械で前後を並べて見る。門にしない） | `make bench B=gl-parity-cpu` |
| `reference.txt` | テンプレの reference-check の結果（前から落ちる場面も） | 各テンプレで `make reference-check` |
| `reference-gallery.sha256` | テンプレの比べる描き出し（`build/shots/`）の絵の SHA-256（ファイル名は前のまま・前から落ちる場面も絵が前と同じかを見る） | 各テンプレで `make render-all` |
| `external.tsv`・`external.tsv.revs` | 外のゲームの写しの型検査で通った物と、ファイル・番号ごとのエラーの数／その時の写しの src・test の指紋 | `bin/check-external.sh`（比べるのは `make check-external`） |
| `upgrade/<ゲーム>.patch` | 0.76 の移行を済ませていないゲームの写しを、移行メモどおりに上げる差分（ゲームの本体には当てない） | 写しを手で直して `diff -ru` |

比べる口: `make baseline-check`（gl-parity の行・CPU の絵・3D の部屋。`SHOTS_CHECK=1` でテンプレの `build/shots/` も・基準の置き場は `SHOTS_BASE`）・`make check-external`・
`make gl-capture-check`（基準の SHA とも比べ、違うコマは小さい差なら通す。同じ機械だけ）・`make bench B=gl-parity-cpu` と `make bench B=scene3d-cpu` の中央値を `gl-parity-cpu.tsv`・`scene3d.txt` と見比べる（時間は門にしない）。
CPU の 3D の絵の一部は毎回のテストでも守る（engine_tools の `TestSoftRaster3dPinned`: 光・影・半球の光・霧・トゥーンの段の 32×32 の 2 枚の画素の SHA-256）。
