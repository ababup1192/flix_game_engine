# visual-dict — 2D なめらかな絵の手順

[visual-dict.md](../visual-dict.md) の共通の手順 1〜6 を埋めた後、手順 7 で「格子に乗らない 2D の絵」（高解像度・なめらかな輪郭・
シェーダーで塗る面）を選んだ時に読む。3D の場面（`Scene3d`）はここではなく [3d.md](3d.md)。

## 手順

```
2D なめらか:
- [ ] 1. /smooth-render を読み、予算（解像度・エッジの硬さの種類・質感の大きさの種類）を書いた: ____
- [ ] 2. 広い面（空・地面・霧）を何で塗るか決めた（ShaderDoc の Field か Render.vgrad・gradPolygon）: ____
- [ ] 3. 光だまりと翳りを決めた（Render.lightAt / darkAt を光マップの Pass に集めて Multiply）: ____
- [ ] 4. 5 性質の欄を reference.md のグロー・グラデ・霧・粒の行で埋めた: ____
```

- **`/smooth-render`** — 画素の格子に乗せない絵の手つき（エッジの硬さ・面積と彩度・質感の重ね方・なめらかな面に出る縞の消し方）。
  pixel-art と同じく、画風を決めるのは visual-dict の共通の手順が先。
- 面の語彙（Field / Shade の全 kind とレシピ）は engine の `docs/shader-doc.md`。知らない kind が 1 つあると Doc 全体が既定へ落ちる。
- 部品の表は [reference.md](reference.md) の「グロー / bloom」「放射グラデ」「線形グラデ」「動く暗背景」「コースティクス」「パーティクル」の行。
- 2D の画面にも後がけ（ブルーム・ビネット・色の仕上げ）を掛けられる。値の組は [reference-3d.md](reference-3d.md) の post process の表の
  「ドット絵の夜の村」「ドット絵の昼の港」の行（HDR と tonemap を使わない並び・0..1 の目盛り）。
