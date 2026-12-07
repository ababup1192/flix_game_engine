# S1 の後 → commit の時間の測り（引き継ぎメモ）

読むだけの調べ。java・go・make は回していない。.flix に grep は使っていない（jsonl・go・git のみ）。
測りの道具: /private/tmp/claude-501/s/836985953111/scratchpad/{tl,dump,chunk}.py（記録を時刻順に並べ、ツールごとに分けて足す）。

## 記録（時刻は jsonl の timestamp）
- f1: ~/.claude/projects/-Users-abab-Desktop-engine-bench-spike-f1/4da85e07-….jsonl（開始 12:12:17Z・25.6 分で止まり commit なし）。S1 = 最初の `[check] OK` 18.9 分。
- f2: 同 spike-f2/9bc95136-….jsonl（25.6 分で止まり）。S1 = 23.1 分。S1 の後は 2.5 分しかない。
- c1: spike-c1/6d8dd847-….jsonl（commit まで 27.3 分）。`[check] OK` の表示が無い版なので、最初に compile が通った 17.6 分を S1 と置く（plans では 20.3 分 = 音の登録まで。差は音の 1.7 分）。
- e2（25.1 分・S1 21.2）・d2（25.1 分・S1 19.1）は未完。rpg（flix-rpg）は 39.3 分・S1 24.0 で commit 済み。

## 打ち手が f1・f2 の engine に入っていたか
- 21a5968fd（S2-3 sheet）19:37・16a0f6a2f（S2-4a/4b flow）19:36・8f450f51c（S3-P1a）19:38 は、spike-f の f6ef8390d の先祖（git merge-base で確認）。f1・f2 の bin/fge-go は 21:11:50・21:11:53 に作り直し済み。つまり 3 つとも入った engine で走っている。
- go に sheet 出力（cmd_launch.go の render 説明）・flow の vocab 自動（cmd_flow.go）あり。cmd_precommit.go に precommit.log の文字列は無い（P1a は別の形で入っている。未確認）。
- 入っていない: S2-2・S3-P2・P4・P5。

## S1 の後の分け（分 / 応答。ツールごとの時間差の合計）
f1（18.9 → 25.6 = 6.7 分）: test 2.94 (14) ・門(lint を先取り) 2.89 (9) ・コード直し 0.61 (2) ・render 0.5 (1 + 画像 Read 1) ・読む 0.17 (3)。
f2（23.1 → 25.6 = 2.5 分）: 音 0.84 (3) ・render 0.68 (2) ・画像 Read 0.06 (3) ・門 0.57 (1) ・flow 0.41 (3)。
c1（17.6 → 27.2 = 9.6 分）: test 2.32 (12) ・門 2.05 (11) ・音 1.67 (10) ・commit 1.01 (6) ・todo 0.71 (4) ・flow 0.48 (3) ・読む 0.37 ・render 0.27 + 画像 Read 0.25 (7 件) ・DONE/NOTES 0.25。
rpg（24.0 → 39.3 = 15.3 分）: flow 3.47 (13) ・音 2.94 (15) ・読む 1.92 (30) ・commit 1.44 (8) ・門 1.24 (7) ・コード直し 1.14 (11) ・test 0.82 ・DONE/NOTES 0.68 ・render 0.57 + 画像 0.20。
e2（4.0 分で止まり）: flow 1.03・render 0.84・門 0.53・reference 0.50・run 0.50・画像 Read 8 件 0.39。
d2（4.0 分で止まり）: flow 1.48・todo 1.43・test 1.07・render 0.73・画像 Read 12 件 0.21。
- 注意: Write や python の待ちに hook の check（約 30 秒）かモデルの出力時間が混ざる。ツール時間とモデル時間の分けは、use の時刻 = 出力の終わり、res の時刻 = 結果、で出した概算。

## 効きの測り（入った打ち手）
- S2-3: S1 の後の画像 Read は f1 1 件・f2 3 件（c1 7・e2 8・d2 12・rpg 5）。f2 の render は 1 回目で sheet.png に「並べた 1 枚」が出て、2 回目の render が 2 場面だけの sheet を上書きした（番号が変わる点は小さい穴）。効いた。
- S2-4a/4b: make flow-vocab を手で打った手は f1・f2 とも 0。f2 は guide flow → flow --help（2 応答 0.2 分）で動詞の表と「語彙が古ければ先に書き直し」を読んだ。f1 は make flow を直に流して通った。効いた。
- S3-P1a: どちらも precommit まで届いていない。測れない。
- 古い test の git rm（f1 8.1 分・f2 5.2 分）と check の「全部直す」で、赤の往復は小さい（f1 の check 2 回・f2 3 回）。

## 入っていない打ち手に当たる手
- P2・P4（lint の先取り）: f1 が 22.5 → 25.3 分に 2.8 分・約 10 応答。`bin/fge task lint-flixlint` は project.json に task が無く失敗（1 応答）、`make lint-flixlint` で pub-no-caller 約 15 件・test-branch 6・module-cycle 2・test-calc 2・test-shipped-doc 2。module-cycle の解消で View を ViewKit へ割り、テストを書き直し、lint/rules.flix の allowIn を直した。f2 は未到達。
- S2-2（音の登録）: f2 の project.json への登録 1 応答（24.0・26 秒待ち）＋音 3 応答 0.84 分。f1 は S1 の前に済み（6.1〜7.2 分の 3〜4 応答）。
- P5（reference の消えた png）: f1・f2 とも未到達。

## 新しい穴
- make test の失敗の出し方: f1 は同じ make test を grep の形を変えて 6 回流した（21.0 → 22.0 分・各 7 秒・約 1.5〜2 分）。check の D にあたる「失敗した test の名前と期待・実際の値を 1 画面で出す」が test に無い。
- 出し方: lint-flixlint の task 名の食い違い（bin/fge task が使えず make が正しい）。
- 書く量: f1 の S1 の後の play-through テスト（14 本）の書き直しに約 3 分。

## 見積もりの出し直し（推定。f1・f2 は commit まで届いていない）
- S1 の後 → commit: c1 9.6 分（音 1.7 を除くと 7.9）・rpg 15.3 分。f1 は観測 6.7 分＋残り（flow 0.7・reference 0.2・precommit と commit 1.0・DONE 0.3 = 約 2.2〜3.0）で約 9〜10 分、commit は 27.8〜28.6 分の推定。f2 は S1 の後の観測 2.5 分＋ c1 並みの残り（test 2.3・lint 2〜3・flow 0.5・commit 1・reference 0.2）で約 8〜9 分、commit は約 31〜33 分の推定。
- 中心: S1 21 分（f1 18.9・f2 23.1）＋ S1 の後 8.5 分 = 約 29.5 分。28 分まで約 1.5 分。S1 が 19 分に揃えば約 27.5 分で届く。
