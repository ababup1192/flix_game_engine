# novel_plugin baseline

旧 templates/sound-novel-starter（engine 0.128.0・コミット a07cb8951 の時点）の「比べる元」の控え。絵の PNG は比べない決めなので持たない。

- `reference-35.sha256`・`ITEMS.tsv`: 旧の 35 場面の SHA と動く画素の数。
- `scene-elements.tsv`: 場面ごとの見える物（話し手・行・ルビの数・選択肢と選べるか・立ち絵・背景・画面の物の矩形）。撮った道具は `tools/SceneElements.flix.txt`（旧の src/render へ置いて `bin/fge headless SceneElements.dump`。`cast-sample` と縦だけの場面 menu・saveload・tooltip は含まない）。
- `flows/`: 旧の flow 7 本・`vocab.json` と、`make migrate-baseline` で撮った各 flow の `tape.json`・`saves.json`。
- `test-names.txt`: 旧の test 関数名（ファイル・宣言）619 本。
- 旧の絵を取り直す: 旧の engine リポのコミットを clone し `templates/sound-novel-starter` で `make render SHOT=<場面>`。
