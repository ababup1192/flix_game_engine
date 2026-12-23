### 確かめの道具
summary: 確かめの道具（描き出しの検査・比べる・動画・RenderCache・速い run・task・agent-eval）
keywords: gate, 止まる規則, pub-no-caller, test-calc, test-branch, module-cycle, test-shipped-doc, render-lint, compare, videos, RenderCache, VideoOut, TimelineVideo, PV, blender, steps, HeadlessRender, task, agent-eval, lint-doc-refs
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 画面なしで描く・Item を描く命令にする関数を呼ぶ | `SoftRaster.renderToImage`・`Render.toDrawables`・`Render.softSceneOf`（`make api Q=Render.`） |
| `Render.Internal` などを使いたい | `<モジュール>.Internal.*` は書かない（app-internal が止める）・engine に相談 |
| 描き出しの字の被り・z の外れを止める | `make render-lint`（許す物は `text-audit.local.json`） |
| lint の pub-no-caller（呼び手が無い pub） | 呼び手がどこにも無い → `bin/fge refactor remove-dead --def <Mod.名前> --apply`・同じ mod の中にだけある → `make-private --def <Mod.名前> --apply`・Makefile や task が名前で呼ぶ入口だけ <ゲーム>/lint/rules.flix の allowIn へ理由つきで |
| lint の test-calc・test-branch | 期待値は Doc の既定値か直の値で書き本体の返す値をそのまま比べる: `assertEq(Rules.total(w), 30)`・`assertEq(Rules.find(w, id), Some(sword))`・`assertEq(Rules.parse(s), Ok(3))`。test/ に List.map・sum・fold・if・match を書かず、場合ごとに別のテストへ |
| lint の test-shipped-doc | test/ から出荷 JSON を読む口を呼ばず Doc をテストで組む: `X.Doc.Doc({ weapons = {…} :: Nil \| X.rec(X.defaults()) })`（出荷物の検査は test/TestShipped*.flix） |
| lint の module-cycle | 輪の 2 つの src/ ファイルが両方使う型・値を、下の層（World・Doc 側）のファイルへ移す |
| 依存の向き・View に World を渡さない | `bin/fge lint-flixlint`（View は World から In を組み部品は In を受ける・決まりは <ゲーム>/lint/rules.flix） |
| 直す前と後の絵・音・動画を比べる | `make compare BASE=<ref>` |
| 動画が最後まで撮れたか | `bin/fge videos status` |
| 動画のコマで同じ絵を塗り直さない | `RenderCache.writeFramePng`（docs/render-cache.md） |
| 人が見る動画を GPU で塗る | `VideoOut.writeFrames`（Pass は `writeFramesWithPasses`） |
| 会話のプレビューを GPU で塗る | `GpuShot.shotOf` |
| `make render SHOT=` の 1 枚を GPU で塗る | oneJob で `GpuShot.connect(mode)` + `GpuShot.renderShots(mode, scale, app, shots)`（None なら CPU）・`jobs()` に `App.Headless.gpuJob` |
| 描き出しを GPU か CPU か選ぶ | `FGE_GPU`（`bin/fge render` は無ければ GPU だけで、使えなければ止まる・`off` = CPU） |
| 時刻だけで決まる動画（PV・ループ動画）を撮る・その時刻の 1 枚を見る | `project.json` の `videos` と `TimelineVideo.main` → `bin/fge video <名前>`・`bin/fge render --at 4.5,9.2`（engine の `docs/timeline-video.md`） |
| 描き出しに ShaderDoc と追加フォント | `HeadlessRender.renderPngFull(cfg, scene, name)`（字の縁は `fontAntialias`） |
| 遊ぶ起動を速くする（コンパイルを省く） | `bin/fge run` / `bin/fge debug`・作るだけは `--build-only` |
| ゲーム固有の作業（project.json の tasks）を流す | `bin/fge task <名前> [K=V…]`（名前なしで一覧） |
| Blender・Python・ffmpeg を順に・同時に呼ぶ手順を書く（.sh を書かない） | `project.json` の `tasks` の `steps`（engine の `docs/timeline-video.md` の 3 節）・ツールの場所は `bin/fge tool` |
| Doc（*.kind.json）を足したら TestDocs.testShippedDocsMatchTheirSpec が落ちる（doc-schema・schema の作り直し） | `bin/fge task doc-schema`（`make doc-schema` は無い・`assets/*.schema.json` を欄の宣言から書き直す）|
| 文書が無い名前・ファイルを指していないか | `make lint-doc-refs`（skip は `doc-refs.local.json`） |
| AI が素材（絵・音）を作る・直す | `atelier/` に書く（`assets/` へ写して採用するのは人の判断） |
| 道具の選び方が文書で伝わるか測る | `make agent-eval`（お題は `agent-eval/*.json`） |
