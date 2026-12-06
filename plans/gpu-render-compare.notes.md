# gpu-render-compare 引き継ぎメモ

## 段 1（測る）終わり 2026-12-07
- 機械: Apple M5 Pro・Dawn Metal・macOS 27.2（Build 26B8119）。worktree で `make worktree-seed` → `make sync-engine-full` 済み。
- 測り方: game-starter・game-starter-3d を `FGE_GPU=off bin/fge render --all`（CPU・build/shots）と
  `FGE_GPU=on bin/fge render SHOT="…"`（GPU・debug/）で描き、JVM を替えて GPU を 2 回描いた。差の数は scratchpad の D.java（javax.imageio で成分ごとの差）。
- CPU の SHA は両テンプレとも git の reference/SHA256SUMS.txt と一致（基準が今の engine と合っている）。
- GPU は 2 回（JVM 2 つ）とも全 9 場面で SHA が同じ。
- GPU の絵は debug/ へ出る（`SceneRender.one` が `App.Headless.gpuJob` で包まれる）。`render --all` が書く build/shots/ の
  `.json`・`.items.tsv`・`.static.tsv`（render-budget の元）は GPU の道では出ない。
- 常駐（resident）は GPU の入口を断る（go/internal/resident/protocol.go:200）。GPU は毎回 JVM を起こす。
- render-cache は SoftRaster 専用（docs/render-cache.md）。GPU の道は使わない。

## 段 2 終わり
- CPU cold（render-cache off）game-starter-3d 5 場面: 9 分 36 秒。cold で描いた SHA も git の基準と一致。
- GPU 追試: 3 つ目の JVM（場面の並びを替え）・1 場面だけの JVM（main・quit）とも SHA 同じ。
- 計画は plans/gpu-render-compare.md。人への問いは 7 節。
- 残り: レビュー役の壁打ち（未）。左端 20 px の正体（未調査）・負荷/窓なし/2 台目の機械での揺れ（未測定）。

## レビュー 1 を受けて直した（2026-12-07）
- レビュー: plans/gpu-render-compare.review1.md（68 点・指摘 1〜12）。1〜9 を全部計画へ入れた（計画の 0 節に対応表）。
- 人の決め（変えない）: 鍵が同じで SHA が違う時は自動で取り直さず止めて人が決める・自動で作り直すのは鍵が替わった時だけ。
  レビューの推し 2（CPU が git と全一致なら古い時もその場で作り直す）はこれと合わないので採らず、問い 2 に両方書いた。
- 追加: SHA の取り方（画素の SHA を推す）を問い 6 に足した。ratchet の倍率（2 倍＋0.05%）は案で、段 3 で測って決める。
- 見積もり 4.5 日 → 約 7.5 日。残り: 左端 20 px の正体（段 0 の作業・未）・負荷/窓なし/4 本同時/2 台目の揺れ（未測定）・レビュー 2。
