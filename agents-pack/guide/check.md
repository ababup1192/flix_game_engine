### 確かめの道具
summary: 確かめの道具（描き出しの検査・比べる・動画・RenderCache・速い run・task・agent-eval）
keywords: render-lint, compare, videos, RenderCache, VideoOut, HeadlessRender, task, agent-eval, lint-doc-refs
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 画面なしで描く・Item を描く命令にする関数を呼ぶ | `SoftRaster.renderToImage`・`Render.toDrawables`・`Render.softSceneOf`（`make api Q=Render.`） |
| `Render.Internal` などを使いたい | `<モジュール>.Internal.*` は書かない（app-internal が止める）・engine に相談 |
| 描き出しの字の被り・z の外れを止める | `make render-lint`（許す物は `text-audit.local.json`） |
| 依存の向き・View に World を渡さない | `bin/fge lint-flixlint`（View は World から In を組み部品は In を受ける・決まりは <ゲーム>/lint/rules.flix） |
| 直す前と後の絵・音・動画を比べる | `make compare BASE=<ref>` |
| 動画が最後まで撮れたか | `bin/fge videos status` |
| 動画のコマで同じ絵を塗り直さない | `RenderCache.writeFramePng`（docs/render-cache.md） |
| 人が見る動画を GPU で塗る | `VideoOut.writeFrames`（Pass は `writeFramesWithPasses`） |
| 会話のプレビューを GPU で塗る | `GpuShot.shotOf` |
| `make render SHOT=` の 1 枚を GPU で塗る | oneJob で `GpuShot.connect(mode)` + `GpuShot.renderShots(mode, scale, app, shots)`（None なら CPU）・`jobs()` に `App.Headless.gpuJob` |
| 描き出しを GPU か CPU か選ぶ | `FGE_GPU`（無し = GPU を試す・`off` = CPU・`on` = GPU だけ） |
| 描き出しに ShaderDoc と追加フォント | `HeadlessRender.renderPngFull(cfg, scene, name)`（字の縁は `fontAntialias`） |
| 遊ぶ起動を速くする（コンパイルを省く） | `bin/fge run` / `bin/fge debug`・作るだけは `--build-only` |
| ゲーム固有の作業（project.json の tasks）を流す | `bin/fge task <名前> [K=V…]`（名前なしで一覧） |
| Doc（*.kind.json）を足した・欄を変えたら `TestDocs.testShippedDocsMatchTheirSpec` が落ちる（doc-schema・schema を作り直す） | `bin/fge task doc-schema`（`make doc-schema` は無い・`assets/*.schema.json` を欄の宣言から書き直す・`bin/fge task` で一覧） |
| 文書が無い名前・ファイルを指していないか | `make lint-doc-refs`（skip は `doc-refs.local.json`） |
| AI が素材（絵・音）を作る・直す | `atelier/` に書く（`assets/` へ写して採用するのは人の判断） |
| 道具の選び方が文書で伝わるか測る | `make agent-eval`（お題は `agent-eval/*.json`） |
