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
