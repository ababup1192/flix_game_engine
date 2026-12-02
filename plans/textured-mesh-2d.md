# 2D の textured mesh（絵を貼った三角形の列）を engine に足す案

状態: **A 案（PolygonRenderCmd に任意の texture）で S0・S1・S2・S3 済み**（12-02・人が A 案を了承）。S4 も済み（12-03）。
S2: GL は `ListRowKind.TexPoly`（1 個 1 行・頂点は多角形の VBO に 1 頂点 2 枠）と専用のシェーダー・sampler（双線形・端は端の色）で描く。
gl_parity の `texturedPolygon` は B 段階 310 px ±1（許容 500）。
S3: WebGPU は同じ `TexPoly` の行を専用の pipeline（`WebGpuRows.shapeTexPoly`・`WebGpuShader.texPolyWgsl`・頂点は多角形の buffer を stride 48）で描き、
絵は双線形・clamp-to-edge の group（`WebGpuPaint.linearGroupOf`）で読む。頂点の送る位置は 2 枠の倍数にそろえる。描き先は上下逆に格納しないので v は返さない。
bench/webgpu_v1 の `texturedPolygon`・`texturedPolygonPass`（Pass の絵を貼る）は GL と 0 px。ブラウザ書き出しの絵の記録（`WebLayer.recordDrawnTextures`）にも名前を入れた。
S4 済み: static layer は絵つきを入れずに外して 1 行知らせる（`RenderStatic.bake`・案 b。uv つきの buffer を足さない）・Pass の読み（`PassReads`・`HeadlessRender.passReads`）に絵つきの名前を数える・agents-pack の早見表の行とお題 `textured-polygon`・docs/backend-parity.md の注記。
ブラウザ: private リポ ababup1192/spine-spike の立ち絵の頁（`make web`・絵つきの多角形が 17 枚の絵で約 20 個）を `bin/fge web-capture --dev capture:60,webgl2` と既定の WebGPU で撮り、どちらも描けて console の誤りは 0 件（Chrome・M4 Pro）。WebGL2 と WebGPU の差は 520 px / 303,750 px・max ±121（三角形の継ぎ目と背景の縁に散る）。
発端は Spine 形式の立ち絵を Live2D 風に動かす試作（engine の外の private リポ ababup1192/spine-spike へ移した）。

S1 で入れた物: `DrawCmd.PolyTexture`・`PolygonRenderCmd#texture`・`DrawCmd.texturedTriangles`・`Render.texturedPolygon`・
SoftRaster の塗り（`SoftRaster.Internal.TexturedPolygon`）・キャッシュの鍵と使った絵の一覧・GPU の道では外して 1 回知らせる。

## 何を足すか

テクスチャの一部を、頂点ごとに位置と uv を持つ三角形の列として 2D で描く命令を 1 つ。

```flix
// pub は関数 1 つと型 1 つだけ。中身は Render.Internal と各 backend に置く。
pub type alias Mesh2d = { texture = String, vertices = Vector[Vec2.Vec2], uvs = Vector[Vec2.Vec2],
                          triangles = Vector[Int32], tint = Color, alpha = Float64 }
pub def Render.mesh(mesh: Mesh2d, zIndex: Int32): Item
```

## なぜ engine か（ゲームの側では作れない理由）

- 絵を三角形に貼って描くのは描き手（GL・WebGPU・CPU の SoftRaster）の仕事で、今の 2D の命令（Sprite は四角だけ・Poly は色だけ）では表せない
- 使い道が Spine に限らない: 1 枚の絵を曲げる（髪・布・旗・しっぽ）、立ち絵の呼吸や首のかしげをなめらかに、
  水面や陽炎の帯をゆがめる、テクスチャつきの軌跡（剣の残像）、絵の四隅を動かす遠近の見せ方
- Spine・Live2D の「らしさ」（固い絵を回すのでなく、絵がしなる）はこれが無いと出ない。試作では region の回転だけで
  頭・房・腕は動いたが、首の付け根・肘・髪の根元は継ぎ目のぼかしでごまかしている

## 2 つの足し方と、推す方

| | A. PolygonRenderCmd に絵と uv を足す | B. 新しい命令の種類（Mesh2d）を足す（推す） |
|---|---|---|
| 良い所 | z・clip・blend の道をそのまま使える | 今の多角形（色だけ）の道と性能に手を入れない。型がはっきりする |
| 直す所 | 頂点 6 floats を poly・mask・static が共有している（全部の多角形の頂点が太る）/ SoftRaster の単色の道が triangles を無視して外形を塗る / GL と WebGPU の poly の run が絵で切れない | z で並べる所（Frame.mergedByZ・SoftRaster の DrawList）に種類を 1 つ足す |
| 同じ z の重なり | poly の順に乗る | 同じ z では種類の順（tiles → sprites → polygons → **mesh** → …）で決まる。Spine は region も 4 頂点の mesh で出して、1 種類の中の順で重ねる |

## 規模と順（下調べの見積もり・テストを含めて 900〜1,200 行）

- S0（準備）: `engine_world/src/Render.flix` が 1,189 行で上限 1,200 行の手前。Item の match の分で超えるので、先に一部を Render.Internal へ出す
- S1（小さくスパイク）: 型・Render.mesh・振り分け・**SoftRaster だけ**の塗り（Gradient の重心座標の塗りを uv に替え、標本は ShaderEval の sampleTexAs にそろえる）。
  これで headless の動画が撮れるので、bench の立ち絵の髪・首・肘を mesh にして見比べる。ここで止めて見せる
- S2: GL（tilemap の GLSL を雛形に、動的 VBO に x,y,u,v,rgba を積む）
- S3: WebGPU（WGSL・pipeline・行）。GL と同じ RenderList を流すので、行の種類は共有
- S4: DrawHash の鍵と使った絵の一覧（入れ忘れるとキャッシュが絵の差し替えに気づかない）・ブラウザ書き出しの絵の記録・
  docs/backend-parity.md の対応表・gl_parity の場面・テスト。Pass の絵を貼る時の uv の上下の返し（Frame.targetUvFlipped）も同じに扱う

## 落とし穴（下調べから）

- SoftRaster の今の重心座標の塗りは、最初に当たった三角形 1 枚だけを返し、画素ごとに全部の三角形を探す。mesh では三角形ごとに外接矩形の中だけを塗る形にする
- SoftRaster の Sprite の標本（部分画像を拡大）と GL の標本の取り方が違う。mesh は ShaderEval の標本にそろえ、GL との差を説明できるようにする
- WebGpuPaint 1,152 行・LwjglLayer 1,098 行も上限に近い

## ゲームの側（engine を足した後、bench の読み手で）

Spine の mesh attachment（uvs・triangles・vertices。骨の重みつきの頂点も）と deform のタイムラインを読む。
立ち絵は、髪の根元・首・肘を mesh にして、継ぎ目のぼかしをやめる。
