<!-- rules:core -->
# 絵の下限

依頼と `AGENTS.local.md` の画風を優先する。新作の画風は /style-interview で決め、テンプレの配色を引き継がない。ドット絵は /pixel-art、滑らかな2Dは /smooth-render、3Dは /scene3d-look の該当箇所を使う。

1. **面**　光の方向が明暗に表れ、材質の違いが読める。
2. **主役**　実寸で背景から分離し、操作対象や危険がすぐ分かる。
3. **構図**　縮小しても見る順序が明確。前景とUIが重要な輪郭を隠さない。
4. **動き**　動画で原因と反応を追える。火なら周囲の明暗、風なら物ごとの遅れ、操作なら対象の反応を見る。
5. **形**　姿勢、部品のつながり、足元の接地が自然。記号なら意味が伝わる。

変更した場面を `bin/fge render <場面名>` で描き出し、/critique-render で確認する。意図が分かれる場合は違いが見える比較を提示する。

## 絵の周回

比較を残す時は出力で選ぶ。
- pxsrc が1本なら `bin/fge px snap <pxsrc か px.write_spec を使う .px.star>`。出力の `next` と `stop` で修正候補と止め時を確認する。
- PNG や sprite.json を直接作る場合は `bin/fge rounds snap <名前> <PNG か sprite.json> <台本>`。保存される台本は指定した1ファイル。読み込む部品も一緒にバージョン管理する。

周回を任された場合は `--max N` を使える。

<!-- /rules:core -->

以下は詳しい本文（`.claude/rules/drawing.md` には上の芯だけが出る）。

## 5 性質の手の例

`RawDraw.box` を並べただけの画面は未完成として扱う。次の 5 性質をすべて満たすこと。
**どの画風で満たすかは自由**。下は手の一例で、選択肢の全部ではない。

名前空間（`RawDraw` = 図形プリミティブ）は「気軽に使うと足かせになる」摩擦を作る仕切り。
満たすべき造形の下限は本書が定め、実際に絵が良いかどうかは `/critique-render` の目視が決める。

| 満たす性質 | 手の例 |
|---|---|
| 面に階調か質感がある | `ShaderDoc` + `Render.shaderFill` / `Render.vgrad`・`gradPolygon` / `Render.lightAt`・`darkAt`（放射の明かり・翳り）/ `Material`（粒・きらめき・染み）/ `Render.striped`・`checker` / `PxShade` のディザ |
| 主役が背景から分離して読める | `PxShade`（ふち光・接地影）/ `Render.lightAt`・`darkAt` / `Render.glowAt` / `Render.outline` / 明度差・色相差 |
| 層が分かれている（奥・主役・手前） | `ZStack` の木（奥→手前に積む・`topLayer`）+ `SortingLayer` の表 / 見下ろしは `ZStack.zIndex(Depth.orderAt(y), …)` / `Transition` の覆い / `Pass`（光マップを別の紙に集めて Multiply で本編に掛ける） |
| 時間が流れている | `Fx`・`FxDoc`（粒）/ `Sway`（揺れ）/ `Anim`（コマ替え）/ `Curve`（sine・tri・arch01・pieces・dampedSpring）/ `Scatter` / `Daylight` |
| 形が物として読める（シルエットだけで何か分かる / 部品同士の接続が破綻していない — 入り口・持ち手・関節 / 接地している / 比率が対象らしい） | シルエットの描き出し（`HeadlessRender.silhouettePng` — 対象を黒・背景を白で描き出して、形だけを取り出して目視する） |

記号・幾何が画風なら 5 つ目は「記号として一意に読める」で判定する（接地・関節は具象物の場合の言い換え）。
場面の中に人を置いて光と影をそろえるなら `docs/art-ref/figure-drawing.md` の順序で決める。

光と影で色そのものを分けたいときは `Color.warm` / `Color.cool`。
「暗背景 + 加算グロー + パーティクル + ビネット」は手の**一例**で、毎回それを出すと同じ顔のゲームが並ぶ。

## 部品を選ぶ前に辞書を引く

描き方が決まったら必要な部品を次の表で引く。

- 技法 → 部品の翻訳表: `docs/art-ref/visual-dict/reference.md`
- 採用ゼロ〜1 の部品一覧: `docs/art-ref/visual-dict/unused-parts.md`
- 画風の決め方と手順: `docs/art-ref/visual-dict.md`
- シェーダーの語彙（Field / Shade の全 kind）: `docs/shader-doc.md`
- 逆引き全体: `make module Q=<語>`（目次は `docs/module-index.md`）

## この画面の画風

同じゲームの `AGENTS.local.md` の画風の節が正。
場面ごとに画風を変えるゲームでは、そこが指す `docs/style-<slug>.md` が正。
どちらも無ければ**先に書いてから**描き始める。

画風はゲームごとに決め直す物で、既定は無い。**テンプレどうしで画風をそろえない** —
揃えると「この画風が正解」という手本になってしまう。

## ドット絵（`*.sprite.json`）

作画は /pixel-art の該当行から。機種風の色と素材の実寸は [サイズと色](art-ref/pixel-scale.md)、タイルは `retro-pixel.md`、大きな顔は `px-character/faces.md` を必要に応じて参照する。

`legend` に書いた意味色キーは、`*.theme.json` のトップレベル・`paletteFile` の指す色票・
sprite Doc 直下の `palette` のどれかに**実体が無いと Studio が仮色で塗る**
（編集画面と実機で配色が食い違う）。

## 画素の格子に乗せない 2D の絵（シェーダーの面・なめらかな輪郭・高解像度）

**面を `ShaderDoc` で塗る前・なめらかな輪郭で絵を組む前に
`.claude/skills/smooth-render/SKILL.md` を読む**（エッジの硬さの使い分け・面積と彩度・
質感の重ね方・なめらかな面に出る縞（banding）の消し方）。
ドット絵の作法（色数の切り詰め・ディザ・タイル）をここへ持ち込むと品質が落ちる。
`Field` / `Shade` の語彙そのものは `docs/shader-doc.md` が正。

## 3D の場面（`Scene3d`・glb・ボクセル）

/scene3d-look の該当項目でカメラ・光・露出・材質を調整する。HUD や持ち物の窓は 2D の手順を使う。

## 機械で確かめる（人に見せる前の下ごしらえ）

下限を満たしているかだけは、どの OS・どのエージェントでも機械が見られる。
**これが通っても「絵が良い」ことにはならない。**
下の 4 つは、ファイルを書いた直後にフック（`bin/fge hook-art-edit`）が書いたファイルだけに走らせ、
失敗したときだけ Claude へ返す（`.flix` は view・`*.sprite.json` は palette と sprite・`*.anim.json` は anim）。
絵を描く View を書いたときは、セッションに 1 回だけ `.claude/rules/drawing.md` を指す 1 行も返す。

```
bin/fge view [ファイル...]   # 矩形と円だけになっていないか
bin/fge palette              # 意味色キーが色票から解けるか
bin/fge sprite [ファイル...] # ドット絵の画素の並び(浮き・階段・細長さ・色数)
bin/fge anim [ファイル...]   # コマ間の飛び・体積・接地と 4 方向のそろい
```

engine のリポジトリでは `make lint ONLY=view,palette,sprite,anim` でも同じ。
lint-sprite の意図的な例外は、スプライトに理由付きで
`"lint-sprite": "対象外(orphan) — 火の粉は浮かせたい"` と書く(黙って除外はしない)。

### シルエット生成（造形が怪しいときの材料づくり）

「形が物として読める」が怪しいときは、対象を黒・背景を白だけにして生成すると、
色や質感に紛れていた形の破綻（浮き・つながらない接続・崩れた比率）が浮き上がる。
既存の描き出しの配管（`docs/headless-render-recipe.md` の cfg と描画コマンド列）にそのまま流せる:

```flix
// 既定は「主役の z-index の範囲だけ」= world の範囲(ゲームの絵)。UI・HUD は形の検査の対象外。
HeadlessRender.silhouettePng(cfg, HeadlessRender.SilhouetteScope.WorldBand, drawables, polygons, "scene_sil")
```

`SilhouetteScope.All`（全アイテム黒）も選べるが、画面全体が 1 つの塊に融けて個々の形は
見えなくなるので、**用途は画面全体の重心確認に限る**。
形の良し悪しを決めるのは目視のまま — 機械がやるのは「見やすい材料を出す」まで。
