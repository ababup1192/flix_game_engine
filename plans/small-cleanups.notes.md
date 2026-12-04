# small-cleanups 引き継ぎメモ

## 段 1: testdata/lint/run.sh の NG 36 件 → 0 件（187 ok）
原因は 4 種類で、どれも見本の側が古かった（コードの不具合は無し）。
- check-refs 25: 偽リポ（_base/build.sh）が bundleRequired の増えた分を持たず BUNDLE_REQUIRED で全落ち。
  bin/lint-rules/check-refs.json を jq で読んで足りない物を空ファイルで作るようにした（一覧が伸びても落ちない）。
  残り 5 件は check-refs の出力が増えた分（配る一式の検査・必須の点数 36→60）を expected へ。
- clock-types 1: Timeline.flix が Sort.sortStableWith を使うようになったので cmd.txt に Sort.flix の symlink を足した。
- precommit 8: 各 lint の要約行（除外の件数・新しい lint の行）を丸ごと expected に持つ作り。件数が動いたので record し直し。
  偽リポに f32.json の EXEMPT が名指す ShaderEval.hdrTextureOfHalves を足した。
  docs-sync-failure は make の版（3.81 は [Makefile:4: 名前] を出さない）で変わるので、行番号の部分を sed で落とす形にした。
- fallback / quadratic 各 1: 除外の件数の更新だけ。
残した物: 要約行の件数を expected に持つ作りそのもの（除外が増えるたびにまた落ちる）。直すなら件数を落とす正規化を cmd.txt へ。

## 段 2: web-startup-check の python を Go へ
- 判定は `bin/fge web-startup <dir> --check <名前> [--backend ..]`（go/cmd_webstartup.go に足した。新しいサブコマンドは作らず web-startup の旗）。
  3 頁（waiting / ready / tapfirst・CPU 1・1 回）を流す部分は webStartupRuns に切り出して通常の測りと共有。
- bin/web-startup-check.sh は `exec bin/fge web-startup ... --check` の 3 行に（Makefile の呼び口は変えない）。
- 前後の比較: python 版の判定へ 3 通りの入力（通る / 10 件止まる（pageError の 200 字切りと console.error 2 件を含む）/ gateMinusTapMs が null）を通した出力全文を、
  Go の TestWebStartupCheckReport の期待にそのまま置いて一致を確認（go test -run WebStartup ok）。
- 残した: ブラウザを起こす全体の門は流していない（頼まれていない）。--check が走るのは Chrome まで確認（存在しないフォルダで「タッチして開始」が出ずに止まる所まで）。

## 段 3: compile-fix の予約語の一覧
- 食い違い: skill は `do` と `resume` を予約語と書き、docs/flix-conventions.md と bin/lint-rules/flix-reserved.json（72 語）には無い。
- 実物（bin/flix 0.80.0 の check）: レコードの欄名 `{ handler = 1 }` `{ run = 1 }` `{ spawn = 1 }` は Parse Error E6629、
  `{ do = 1, resume = 2 }`・`let do`・`let resume`・`def do`・`def resume` は通る。正しいのは conventions と JSON。
- 直した: skill の 2 ファイル（.claude/skills と agents-pack/skills）を同じ字で、`do` / `resume` を外して「0.80 では予約語でない」と足した。conventions は直さず。
- 確かめた: cmp 一致・bin/fge jargon・make check-docs-sync OK。
