# ヘッドレス描き出しの最小レシピ

**ここで言う「ヘッドレス描き出し」**は、実ウィンドウ（GLFW/OpenGL）を開かずに、場面を PNG 連番と
GIF へ描き出すこと。テスト・CI・見た目の確認、どれもこれで足りる。新しい場所（リポジトリの
外の `/tmp` でも、このリポジトリの `scratch/` の下でも）に最小構成を組むときの写経元がこの
1 ページ。Makefile や templates を読み歩かなくても、ここだけ読めば組める。

このレシピは 2 つの実例を検証済みの正として写した:

- `github:ababup1192/flix_game_engine` を丸ごと 1 依存として借りる形
  （`/tmp/probe_bonfire` で実際に描き出せることを確認済み）
- `flix_engine_core` / `flix_engine_world` / `flix_engine_tools` を個別に借り、
  `flix test` の中から `HeadlessRender.renderGif` を直接呼ぶ形（`scratch/field_walk_demo`）

どちらも中身は同じ 4 手（依存を借りる・フォントを 1 本置く・場面を作る・描き出して確認する）。

## 1. ディレクトリ構成（最小）

```
my_render/
  flix.toml
  bin/flix        # リポジトリの外に組むときだけ要る（後述）
  Makefile         # 任意。無くても flix run で描き出せる
  assets/
    Xolonium-Regular.ttf   # フォント本体（後述）
  src/
    Scene.flix     # 場面（絵の中身）
    render/
      SceneRender.flix # entrypoint（SceneRender.all）
      SceneGif.flix    # 描き出しの設定 + renderGif 呼び出し
```

## 2. flix.toml — 依存の借り方

一番簡単なのは、このエンジンを丸ごと 1 依存として借りる形:

```toml
[package]
name        = "my_render"
description = "何を描き出す場面か、一言"
version     = "0.1.0"
flix        = "0.75.1"
authors     = ["you <you@example.com>"]

[dependencies]
"github:ababup1192/flix_game_engine" = { version = "0.19.0", security = "unrestricted" }
```

`version` は書いている時点の最新に読み替える（`flix.toml` の直下、このリポジトリ自身の
`[dependencies]` を見れば分かる）。個別のパッケージ（`flix_engine_core` /
`flix_engine_world` / `flix_engine_tools`）を要るぶんだけ借りる形でもよい
（`scratch/field_walk_demo/flix.toml` が実例）。どちらでも `HeadlessRender` / `HeadlessFont` /
`Render` などの語彙は同じように使える。

依存の実体（jar）は `flix build` や `flix run` を初めて走らせたときに `lib/` の下へ
自動で降ってくる。**`lib/` は自分で作らない・中身を手で置かない** — 空でよいので
`.gitignore` に入れておく。

## 3. フォント 3 点セット

`Text` を 1 文字でも描くなら（描かない場面はまず無い）、フォントが要る。要るのは 3 つだけ:

1. **TTF 本体**を 1 本、`assets/` に置く（Xolonium 等。このリポジトリの
   `engine_tools/test/assets/Xolonium-Regular.ttf`（OFL-Xolonium.txt も一緒に） を丸ごとコピーしてよい）
2. `HeadlessFont.buildAtlas("ui", ttfPath)` を呼んで `FontAtlas` を作る
   （GL が無くても Java2D の `FontMetrics` だけでメトリクスを測る。グリフ画像そのものは
   bake しない — 実描画は `SoftRaster` が出力解像度で直接 `drawString` するので不要）
3. その `FontAtlas` を `RenderConfig#fontAtlas` に、TTF パスを `RenderConfig#fontTtf` に渡す

```flix
let atlas = HeadlessFont.buildAtlas("ui", "assets/Xolonium-Regular.ttf");
```

## 4. 場面を作る（Scene）

`Render.PlacedItem` のリストを返す関数を 1 つ用意すれば場面になる。最小形:

```flix
mod Scene {
    pub def design(): Vec2.Vec2 = { x = 320.0, y = 240.0 }

    pub def itemsAt(t: Float64): List[Render.PlacedItem] =
        Render.vgrad(design(), { top = Color.rgb8(16, 18, 42), bottom = Color.rgb8(35, 44, 85) }, 0)
            |> (bg -> { at = { x = 0.0, y = 0.0 }, item = bg })
            :: Nil
}
```

絵を書く前に `docs/art-ref/visual-dict.md` を引く（このレシピの範囲外。絵の下限 5 性質は
[docs/drawing-floor.md](drawing-floor.md)）。

## 5. 描き出しの設定 + HeadlessRender 呼び出し

```flix
// src/render/SceneGif.flix
mod SceneGif {
    def scale(): Int32 = 2
    def ttfPath(): String = "assets/Xolonium-Regular.ttf"

    def config(atlas: FontAtlas): HeadlessRender.RenderConfig =
        { design = Scene.design(), scale = scale(), background = Color.rgb8(16, 18, 42),
          texturePath = Map.empty(), fontTtf = ttfPath(), fontAtlas = atlas,
          outDir = "debug", frameW = 320 * scale(), frameH = 240 * scale(),
          gifDelayMs = 110, gifFps = 9 }

    // 描き出す時刻の並び。乱数や実時間に依存させない（決定的な場面にする）。
    def timeSteps(): List[Float64] = List.range(0, 12) |> List.map(i -> Int32.toFloat64(i) * 0.15)

    pub def renderAll(): Unit \ IO =
        let atlas = HeadlessFont.buildAtlas("ui", ttfPath());
        let toCmds = t -> Render.draw(Scene.itemsAt(t));
        discard HeadlessRender.renderGif(config(atlas), timeSteps(), 1, toCmds, "my_scene");
        println("描き出しました: debug/my_scene.gif, debug/frames/my_scene/0..11.png")
}
```

```flix
// src/render/SceneRender.flix — entrypoint
mod SceneRender {
    pub def all(): Unit \ IO = SceneGif.renderAll()
}
```

`HeadlessRender.renderGif` が RasterReq 組み立て・SoftRaster 呼び出し・GIF エンコード・コマ別 PNG
書き出しを全部やる（`engine_tools/src/HeadlessRender.flix`）。呼ぶ側が用意するのは
「1 回だけ宣言する設定」と「時刻 → 描画コマンド」の投影だけでよい。

## 6. リポジトリ内 vs リポジトリ外の差分

| | リポジトリ内（`scratch/` 等） | リポジトリ外（`/tmp` 等） |
|---|---|---|
| `flix.toml` の依存 | 個別パッケージ（`flix_engine_core` 等）を相対で借りてもよい | `flix_game_engine` を GitHub 経由で丸ごと借りる |
| フォント | 既存の `templates/*/assets/*.ttf` を相対パスでそのまま使い回してよい（コピー不要） | `assets/` に TTF を 1 本コピーして持つ（借りる先が無い） |
| flix コマンドの実行 | リポジトリ直下の `bin/flix`（devbox の flix.jar を自動で見つける）をそのまま使う | `bin/flix` を自分の場所にも置く（`/tmp/probe_bonfire/bin/flix` を丸ごとコピーしてよい。devbox / PATH の flix / 手元の `bin/flix.jar` の順で jar を探す） |
| 描き出しの入口 | `@Test` の中から `HeadlessRender.renderGif` を直接呼ぶ形でもよい（`scratch/field_walk_demo/test/` のテスト）。描き出したファイルが実在するかを検査する煙テストにできる | `SceneRender.all()` を entrypoint にして `./bin/flix run --entrypoint SceneRender.all` |
| git | `scratch/` はリポジトリの `.gitignore` で丸ごと除外済み。描き出した PNG/GIF も気にせず作れる | 好きに使い捨てる場所（`/tmp` 等） |

## 7. 実行コマンド

entrypoint 形式（`SceneRender.all` を用意した場合）:

```bash
./bin/flix run --entrypoint SceneRender.all
```

テスト形式（`@Test` の中で描き出す場合、リポジトリ内なら）:

```bash
../../bin/flix test    # scratch/<name>/ から見て repo 直下の bin/flix
```

`make` を使うならこれだけの Makefile で足りる:

```makefile
.PHONY: render check
render:
	./bin/flix run --entrypoint SceneRender.all
check:
	./bin/flix check
```

## 8. 描き出した後の確認

描き出して終わりにしない。人に見せる前に自分で確かめる（このリポジトリの `bin/` にある
検査は、描き出した PNG のパスさえ渡せばリポジトリ外からでも使える）:

```bash
bin/fge view path/to/my_render/src/render/SceneGif.flix  # 矩形と円だけになっていないか
bin/fge digest debug/my_scene.png                         # 目視の前に数値で当たりを付ける
```

最後に `debug/my_scene.gif` か `debug/frames/my_scene/*.png` を実際に開いて目で見る。
絵の下限 5 性質（面に階調か質感 / 主役が背景から分離 / 層が分かれている / 時間が流れている /
形が物として読める）を満たしているかは、機械では最後まで判定できない。造形が怪しいときは
`HeadlessRender.silhouettePng`（シルエットの描き出し — 対象を黒・背景を白）で形だけを取り出して見る
（写経例は [docs/drawing-floor.md](drawing-floor.md)）。

## 9. ゲームの描き出し: 見る 1 枚と比べる全場面（どちらも GPU が既定）

テンプレートから作ったゲームの描き出し（`<ゲーム>/src/dev/render/SceneRender.flix`）は、用途の違う 2 つの口を持つ。
ほかの文書で「比べる描き出し」「見る 1 枚」と書いた時は、この節を指す。

| 口 | 描き手 | 置き場 | 誰が使う |
|---|---|---|---|
| `make render SHOT=<場面>`（`SHOT="a b c"` で 1 回の JVM に並べる）・`bin/fge render <場面>…` | **GPU が既定**（実機と同じ App の view を WebGPU → GL で塗る。GPU が使えなければ止まる） | `debug/<場面>.png`・`.json` | 人と AI が見る |
| `make render-all`・`bin/fge render --all` | **GPU が既定**（`ShotOut.writeAll`。GPU が使えなければ 1 行知らせて CPU・`FGE_GPU=off` で CPU）。自前の SceneRender で SoftRaster を呼ぶゲームは CPU | `build/shots/<場面>.png`・`.json`（CPU で描いた時は `.items.tsv`・`.static.tsv` も） | `reference-check`・`reference-update`・`render-budget`・pre-commit の基準とのずれ・`make compare`・`make diff`。人は見ない |

- 場面は 2 つずつ組んで塗り、World を手放してから次へ進む。場面を組む途中で例外が出たら、CPU で描き直さず場面の名前を出して止まる
  （それまでに塗った PNG は残り、`rendered:` の行と `.json` は出ない）。
- `FGE_GPU`: `bin/fge render` と `make render` は無ければ `on`（GPU だけ・使えなければ止める）・`off` = いつも CPU。入口を `headless-run` で直に起こした時だけ、無し = GPU を試し、駄目なら CPU。
  retro3d の corridor で GPU 2.95 秒・CPU 19.9 秒だった。
- リファレンス（`reference/SHA256SUMS.txt`）は SHA で比べるので、**登録した時と同じ描き手・同じ機械で描いた時だけ一致する**。
  GPU の絵は機械とドライバで縁の画素が変わり、CPU の絵とは字と縁が違う（[docs/backend-parity.md](backend-parity.md) の「近似の関係」）。
  ほかの機械や GPU の無い所で全場面が違うと出たら、絵の退行と決めずに、直す前のコミットをその機械で描いた絵と比べる。
- `make compare SHOTS=` と `bin/fge resident verify` は CPU に固定する（`FGE_GPU=off`）。場面を絞らない `make compare` と `make diff` は
  `make render-all` の描き手のまま。前と後は同じ描き手の絵どうしで並べる。
- 絵の値段（`render-budget`）は CPU で描いた時の `.items.tsv` を読む。GPU で描いた場面は「未計測」と出るだけで、上限を超えても止まらない。
  測る時は `FGE_GPU=off make render-all` の後に `make render-budget`。GPU で `make reference-update` すると `reference/ITEMS.tsv` が空になるので、前の数を残す。
- 見る物は欲しい分だけ撮る: 1 枚は `make render SHOT=`、動きはその場面の動画かテープ。
- `build/shots/` は `make render-all` が描く前に空にする（`build/` の生成物）。古いゲームが `gallery/` に書いていても読み手は両方を読み、
  PNG の新しい方を使って 1 行知らせる。
- 常駐（`HEADLESS_RESIDENT=1`）は CPU の入口だけを流す。GPU で塗る入口（`App.Headless.gpuJob`。動画と見る 1 枚）は常駐を通らず、
  `FGE_GPU=off` の時だけ常駐で CPU の 1 枚を描く（[docs/design/render-speed.md](design/render-speed.md)）。
- sound-novel の `small-*`・`portrait-*`・`cast-sample` のように、画面の大きさや描く元を替えた場面は App の view で塗れないので、見る 1 枚も CPU。

形（写経元は `templates/game-starter/src/dev/render/SceneRender.flix`。入口の宣言は 1 行・引数なし・IO だけ。bin/headless-run がその形で拾う）:

```flix
mod SceneRender {
    use fge::{Resources, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())
    pub def all(): Unit \ IO = ShotOut.allMain(spec())
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())   // Main の App.onRenderRequest が呼ぶ

    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        { loadApp = () -> Game.app(Controls.loadDocs()), scale = 2, cfg = c -> { shapeAntialias = false | c } }
}
```

`ShotOut`（engine_full）が場面の名前（`App.withShots`）・World（`App.buildStart`）・指紋（`App.withFingerprint`）・絵（App の view・HUD・後がけ・静的な層。
`App.buildFrame`）・字（project.json の fonts）・地の色（project.json の clearColor）を App から読む。ゲームが渡すのは App の組み方・倍率・
`RenderConfig` の上書き（ドット絵の `shapeAntialias = false` など）だけ。GPU の道と CPU の道が同じ App を通る。
動画（`make tape`）は `VideoOut.tapeMain`（`FlowVideo.play`）。後がけを通さない絵にしたい時だけ `TapeSpec#scene` に `Some(…)` を渡す。
描き出しの表（`debug/ui-overflow.tsv`・`z-audit.tsv`）を書くゲームは、表を CPU の組み立てから書く形を残す。
古い版からの直し方は [docs/migrations/0.124.0.md](migrations/0.124.0.md)。古い自前の SceneRender・FlowVideo もそのまま動く（直さなくてよい）。

## pass（レンダーターゲット）を使う場面

`App.withPostStack` を使うゲームは、`App.buildFrame(app |> App.withScreenClear(project#config#clearColor), design, ctx, world, view)` が実機と同じ計画（`plan`）と絵（`items`）を返す
（`project` は `ProjectLoader.loadProject(".")` の中身。渡さないと地の色が黒になる）。計画は下と同じく `Render.passSpecsOf` に渡す。

実機で `App.withPassPlan` に渡している計画を、描き出しでもそのまま
`Render.passSpecsOf` に渡す。倍率（`targets`）と読みの決まり（まだ描いていない pass は黒・自分の名前は history）が
実機と同じになる。pass の列を 1 枚ずつ `Render.passSpecOf` で下ろすと、この 2 つが抜ける（`bin/fge forbid` が止める）。

```flix
let prepared = Render.passSpecsOf(texInfo, View.passPlanOf(input));
prepared#issues |> List.forEach(issue -> println("[render] ${issue}"));
HeadlessRender.renderPngWithPasses(cfg, prepared#specs, drawables, polygons, Render.shaderSurfaces(items), name)
```
