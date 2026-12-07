# test の失敗出力: 調べのメモ（段 1）

2026-12-07。調べだけ。java・go・make は回していない。記録は `~/.claude/projects/-Users-abab-Desktop-engine-bench-spike-<名前>/` の一番新しい jsonl。

## 1. f1 で `make test` を流した手（失敗の読み取りの区間）

jsonl は `4da85e07-….jsonl`。番号は jsonl の行。時刻は UTC。

| 行 | 時刻 | 打った形 | 返った物 | 探していた物 |
|---|---|---|---|---|
| 768 | 12:32:19 | `make test 2>&1 \| tail -15` | 958 字。Java のスタックの下半分と `Passed: 47, Failed: 1`・`Tester Error` だけ。**どの test が落ちたか出ていない** | 失敗した test 名 |
| 778 | 12:32:28 | `… \| sed 色を消す \| grep -B3 -A12 "FAIL\|✘" \| head -40` | 1,248 字。名前・`file:行`・期待/実際・スタック 9 行 | 名前・期待と実際（`endingLines` の Doc 違反） |
| 802 | 12:33:15 | `… \| grep -E "FAIL\|Assertion failed: \|Passed:\|^-- \|>>"` | 250 字。FAIL 1 件 + `Passed: 57, Failed: 5` | 新しい test の失敗。**Failed: 5 なのに FAIL は 1 件しか出ない**ので、残りを探しに行った |
| 808 | 12:33:31 | `… \| grep -E "FAIL\|Assertion failed: " \| grep -v java` | 114 字。同じ 1 件 | 同上（絞り直し） |
| 815 | 12:33:41 | `… \| grep -E "^\s+(FAIL\|PASS)\|Exception\|Error:" \| grep -v PASS` | 140 字。同じ 1 件 | 例外の形の失敗がないか |
| 821 | 12:33:50 | `make test > t.log; sed … t.log \| grep -n "FAIL\|✗\|failed\|bug!"` | 206 字。同じ 1 件 | ログを残して行番号つきで |
| 847 | 12:34:17 | `make test > t.log; sed … \| grep -v "^\s*at " \| head -40` | 531 字。**別の test**（`testBuyingAWeaponRaisesAttack` 期待 9・実際 6）と `file:68` | 1 件直した後に残った失敗の中身 |

`make test` は 12:32:19〜12:34:17 の 2 分に 7 回。1 回は約 7〜9 秒（flix の Elapsed は 165 ms。残りは起動と依存の解決）。

- 失敗の中身は 768 の時点で 1 回で読めれば、778・808・815・821 の 4 回（約 40 秒＋4 応答）は要らなかった。802〜821 の 3 回は同じ失敗を grep の形だけ変えて読み直している。
- そのあと 952 でも `Passed:` だけ grep → `.test-logs/test.log` を別の grep（`  FAIL ` の行）→ と 2 手に分けている。959・967 も `grep Passed` だけで、`Failed: 1` が出てから FAIL を探す 2 手目が要る。
- 担当が探していたのは毎回、(1) 失敗した test の名前 (2) `expected X, but got Y` (3) `file:行` (4) 件数の 4 つだけ。

## 2. 出力の長さと、邪魔だった物

今の f1 の `.test-logs/test.log` は 22,432 字・147 行（色を消すと 62 行の PASS を含む）。そのうち失敗 1 件の情報は 4 行。

邪魔だった物:

1. **今の画面は `tail -40` だけ**。失敗が 1 件でもスタック 17 行が 40 行を占める。失敗が複数なら最後の 1 件のスタックの下半分しか出ず、名前に届かない（768 がこれ）。
2. **スタックと同じ文の繰り返し**: `Assertion failed: …` の行と `java.lang.AssertionError: Assertion failed: …` の行が同じ内容で 2 回出る。スタックはほぼ全部 flix の実行器の中（`Tester.scala`・`JvmLoader`）で読む価値がない。
3. **色の制御文字**（`\x1b[38;2;…m`）。`Passed: [38;2;57;181;74m47[0m` のように数字の前後に入り、grep の `Passed: 47` が当たらない。担当は毎回 `sed 's/\x1b\[[0-9;]*m//g'` を前に付ける（f1 のほぼ全部・e2・d2 も）。
4. **進行の行**（`TEST  X  PASS  X 360.4us` が test の数だけ。`\r` で 1 行に潰れて見える）。
5. **Doc の違反の長い 1 行**（e2 988: 1 行 600 字超。`DocSpec.writeSchemas で書き直す` の処方がその末尾にある）。clip しすぎると処方が消える。
6. **`Failed: 5` に対して FAIL のブロックが 1 件しか読めない時がある**（802・808・815・821）。ログの形は未確認（flix の Tester の出力は jar の中で、ここでは読めない）。パーサは「件数（`Failed: N`）とブロックの数が合わない」を前提にして、足りない分を言う作りにする。

## 3. 比べ: c1・e2・d2

- c1（06:05〜）: 691 は `timeout 900 bin/fge test > /dev/null; sed … .test-logs/test.log \| grep -E "^>> \|^-- .*flix\|^ *[0-9]+ \||FAIL\|✘\|passed\|failed"`。**test のコンパイルエラー**（未使用の変数 `-- Redundancy Error [E8736] … test/TestRpg.flix`）。FAIL の形ではなく check と同じ `-- … Error` の形で出る。713 は `grep -E "FAIL|Passed"`。949 は `bin/fge test 2>&1 | tail -4`。
- e2（08:37〜）: 988 `bin/fge test 2>&1 \| tail -25`（2,902 字・色つき）→ 1000・1120・1126 は `grep -E 'FAIL|Passed'`。DocSpec の schema が古い失敗（`bin/fge task doc-schema` で直る）を 3 回。
- d2（07:36〜）: 947 `grep -E "Passed|FAIL" \| tail -5` 1 回。
- 4 つとも「色を消す → grep で名前と件数だけ拾う」の形。**f1 が一番多いのは、test を足した直後に失敗が続いたため**（play-through の test を 14 本足した）。c1 は 2〜3 回、e2 は 2 回、d2 は 0 回の無駄な読み直し。
- 共通の失敗: `TestDocs.testShippedDocsMatchTheirSpec`（schema が spec と違う）が f1・e2・d2 の 3 本で出ている。メッセージに処方（`DocSpec.writeSchemas で書き直す`）が入っているので、メッセージを切らずに出せば `bin/fge task doc-schema` に 1 手で行ける。

## 4. 今の `make test` の流れ（go から）

- `mk/game.mk:144` の `test:` → `$(FGE_RUN) test` → `go/cmd_launch.go:46` が `launcher.Launcher.Test`。
- `go/internal/launcher/launcher.go` の `Test`（333 行〜）:
  1. `.test-logs/test.fail` を消す。
  2. `bin/with-sample-tests`（あれば）か `flix test` を流し、標準出力と標準エラーを全部 `.test-logs/test.log` へ。
  3. 緑なら `tailLines(b, 5)` を出して終了コード 0。
  4. 赤なら `test.fail`（空ファイル。`make status` が読む）を書き、`tailLines(b, 40)` を出して 1。
- check 側は別の作り: `launcher.Check` → `explainTo` → 自分自身の `explain-error --status N --log .test-logs/check.log` を子で起こし、`go/internal/explainerror`（`Analyze` → `Report.Render`。上限 `MaxRunes = 2500`、最後の行 `fixAllLine`「→ 次の check の前に N 件を全部直す」）。落ちた時は `withTipBeforeLastLine` が宣言の案内を最後の行の前へ入れる。
- hook は `go/internal/hooks/checknudge.go`（PostToolUse・.flix が閾値ぶん変わったら check を 1 回流して要約の頭を結果へ載せる。設定は `bin/lint-rules/hooks.json` の `checkNudge`）。test 用は無い。

## 5. 再利用できる物・できない物

- 使い回せる: 色を消す正規表現（`Rules.Ansi`）・`clipRunes`・`MaxRunes`・「最後の行に全部直す」の置き方・`explain-error` を子で起こす launcher の流れ・`--log` で記録の場所を出す所。
- 使い回せない: `Analyze`（`-- … Error [E…] --- file` の見出しと `n |` の行を読む check 専用）。test の失敗は見出しが `FAIL  Mod.test名`。別の小さい整形（`testreport.go`）にする。
- test のコンパイルエラー（c1 691 の形）は FAIL の形でなく check と同じ形なので、`Analyze` をそのまま使える。

## 6. 未確認（実装の担当が最初に確かめる）

- 失敗が 2 件以上の時の実ログの形（f1 の 802 で Failed: 5 のログが残っていない）。実装の最初に、わざと 2 件落とした test を 1 本流して fixture にする。
- `Tester Error` の行が出る条件（失敗時は出る）。

## 7. レビュー 1 の反映（2026-12-07）

- 5 のとおり、`Failed: 5` でブロック 1 件の理由は、名前と文が進行の行（`\r` の後の `FAIL X (…)`）に全件出ていて、詳しいブロックは件数ぶん出るとは限らないこと。1 節・6 節の「未確認」はこれで解けた。パーサは進行の行から取る。
- `explainTo` は test.log を標準入力へつなぐ。`--log` は案内の文字だけ。
- 見込みは回数から数え直し: 平均 約 2.5 回 × 10〜13 秒 ≒ 25〜35 秒、f1 型は約 60〜75 秒。

## 8. 実装（段 1〜3、2026-12-07）

- fixture（`go/internal/explainerror/testdata/test-*.log`）: test-fail-1.log は f1 の実ログ・test-fail-2.log は 2D 雛形の写し（scratch）で 2 件落とした実ログ・test-compile-error.log は同じ写しの test に未使用の変数を足した実ログ（Redundancy Error）。依存の解決の `Cached lwjgl-…` 行は落とし、パスは `/Users/me/game` へ。
- 写しの流し方: 相対 symlink の lib/ は scratch へ写すと切れて、公開版の 0.127.0 を取りに行き `DocField.keyList` 未定義の 14 件のコンパイルエラーになる。lib の fpkg の symlink を worktree の `build/fpkg-store` への絶対へ張り直し、packages.lock を消すと流れる。
- 2 件の実ログで分かったこと: 進行の行は `TEST X\r FAIL X (文)`、詳しいブロックは件数ぶん出た（2 件）。実行前の標準エラーに `Assertion failed: …` が件数ぶん出る。ブロックの順は進行の行の逆（TwoFails が先）なので、順は進行の行に従う。
- 実装: `testreport.go`（SummarizeTest・summarizeTestRun）・`Options.Verb`/`Cwd`・`--test`・render の Verb・launcher の `Test`（`explainTestCmd` を差し替え可）。`bin/lint-rules/explain-error.json` は触っていない（test の形は Go の正規表現で足りた）。
- 手で流した出力は赤 2 件・コンパイルエラー・緑のいずれも計画の形。
