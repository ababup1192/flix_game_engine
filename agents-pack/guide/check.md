### 確かめの道具
summary: 確かめの道具（描き出しの検査・比べる・動画・RenderCache・速い run・task・agent-eval）
keywords: render-lint, compare, videos, RenderCache, VideoOut, HeadlessRender, task, agent-eval, lint-doc-refs
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 画面なしで描く物を作る・Item を描く命令にする所を自分で呼びたい（`SoftRaster` や `Render` の中の関数） | 親のモジュールの関数（`SoftRaster.renderToImage`・`Render.toDrawables`・`Render.softSceneOf` など。`make api Q=Render.`）。`<モジュール>.Internal.*`（`Render.Internal`・`SoftRaster.Internal`）は中身で、ゲームの src と test に書くと lint-forbid の app-internal が止める。足りなければ engine に足すよう相談する |
| 描き出しの字の被り・z の外れを止める | `make render-lint`（許す物は `text-audit.local.json`） |
| 依存の向き（規則 → View → 入力の逆を呼ばない・ファイルの輪）・View に World を渡さない・テストの分岐を止める | `bin/fge lint-flixlint`（決まりは <ゲーム>/lint/rules.flix の冒頭。View の入口が World から In を組み、部品は In を受ける） |
| 直す前と後の絵・音・動画を比べる | `make compare BASE=<ref>` |
| 動画が最後まで撮れたか（途中で止まった動画を見つける） | `bin/fge videos status` |
| 動画のコマ・自前のギャラリーで同じ絵を塗り直さない | `RenderCache.writeFramePng`（`SoftRaster.render*` は自動。docs/render-cache.md） |
| 人が見る動画・会話のプレビュー・見る 1 枚を GPU で塗る | 動画 `VideoOut.writeFrames`（Pass を使う画面は `writeFramesWithPasses`）・会話のプレビュー `GpuShot.shotOf`・`make render SHOT=` の 1 枚は SceneRender の oneJob で `GpuShot.connect(mode)` + `GpuShot.renderShots(mode, scale, app, shots)`（None なら CPU で描き直す）と `jobs()` の `App.Headless.gpuJob`（`FGE_GPU`: 無し = GPU を試す・`off` = CPU・`on` = GPU だけ） |
| 描き出しに ShaderDoc の面と追加フォントを一緒に渡す（字の縁は本ごとに） | `HeadlessRender.renderPngFull(cfg, scene, name)`（`Scene` の `fonts`・本ごとの字の縁は `fontAntialias`） |
| 遊ぶ起動を速くする（src を変えていない 2 回目からコンパイルしない） | `bin/fge run` / `bin/fge debug`（engine の headless-run `--window main` が描き出しと同じ jar から流す）・裏で作るだけは `--build-only` |
| ゲーム固有の作業（bot・素材づくりなど project.json の tasks）を流す | `bin/fge task <名前> [K=V…]`（名前なしで一覧） |
| 文書が消えた名前・無いファイルを指していないか | `make lint-doc-refs`（古い記録は `doc-refs.local.json` の skip） |
| AI が素材（絵・音）を作る・直す | `atelier/` に書く（`assets/` はスロット。`assets/` へ写して採用するのは人の判断） |
| 道具の選び方が文書で伝わるか測る | `make agent-eval`（お題は `agent-eval/*.json`） |
