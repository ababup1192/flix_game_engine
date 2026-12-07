# make test の失敗出力を 1 回で読める形にする

状態: 計画（実装前）。2026-12-07。調べは `plans/test-fail-output.notes.md`。

## 1. 問題

RPG ベンチ f1 で、test の失敗を読むために同じ `make test` を grep の形だけ変えて 4 回余分に流した（768 → 778、802 → 808 → 815 → 821）。
1 回約 7〜9 秒 + 応答 4 回で、約 40 秒と、応答ごとの文脈の読み直し。c1・e2 も 2 回前後で同じ形。
原因は出力が `tail -40`（失敗 1 件でスタック 17 行が 40 行を占める）で、失敗した test の名前に届かないこと。
色の制御文字で `grep Passed: 47` も当たらない。

check には失敗出力を 2,500 字に絞り「次の check の前に全部直す」を最後の行に置く仕組みがあり、test には同じ物が無い。

## 2. 変えること（失敗した時だけ。判定は変えない）

`make test` が失敗した時の標準出力を、今の `tail -40` から次の形へ替える。終了コード（1）・`.test-logs/test.log`（全文）・`.test-logs/test.fail` は今のまま。

```
[test] NG 2 件（Passed 59・Failed 2）
 1. TestShippedGame.testBuyingAWeaponRaisesAttack  test/TestShippedGame.flix:68
    期待 `9` / 実際 `6`
 2. TestDocs.testShippedDocsMatchTheirSpec  test/TestDocs.flix:8
    期待 `Nil` / 実際 `assets/game.schema.json: schema が spec と違う（欄 firePower）— DocSpec.writeSchemas で書き直す :: Nil`
全文 .test-logs/test.log
→ 次の test の前に 2 件を全部直す（全文 .test-logs/test.log を読み、1 件直すたびに test を打ち直さない）
```

- **名前と文は進行の行から全件取る**（レビュー 重い 1）。flix の Tester は 1 本ごとに `   TEST  X` の後へ `\r` で `   FAIL  X (Assertion failed: …)` を書くので、失敗の名前と文は件数ぶん全部ここに出ている。末尾の詳しいブロック（`FAIL X` + `file:行` + スタック）は失敗の数だけ出るとは限らない（f1 の 802 は `Failed: 5` でブロック 1 件）。
  - 行は `\r` でも割る（`splitLines` は `\r\n` しか割らない）。進行の行は `FAIL\s+(\S+) \((.*)\)$` で読む。
  - 詳しいブロックがある件にだけ `file:行` と、崩れていない方の文を重ねる。ブロックが無い件は場所を出さず「場所は全文」と添える。
  - 進行の行の文は並行の出力と混ざって崩れることがある（記録 855 の `(********…)`・`…GoldAssertion failed:`）。詳しいブロックがあればそちらの文を使い、無ければ崩れたまま 1 行に切って出す。
  - 記録 855 は `grep … | head` の 10 行の抜粋で全文のログではない。その形の fixture は抜粋から組み立てた作り物と明記し、本物の複数件のログは 6 節 1 の 2 件落とす実ログで置き換える。
  - 数えない行: `Running N tests...` の前に出る標準エラーの `Assertion failed: …`（名前が付かない）・`Tester Error`・`make: *** [test] Error 1`。
- 1 件ごとに 3 つだけ: 名前・場所（root からの相対 `file:行`）・期待と実際。スタックと重複する `java.lang.AssertionError` の行は出さない。
- 期待と実際の形でない失敗（例外・`panic`）は、メッセージの最初の 1 行を出す。
- 1 つの値は 240 字で切る。切り方は 1 つに決める: **前 120 字 + `…` + 後ろ 110 字**（名前に近い前と、schema の処方がある後ろの両方を残す）。
- 全体は `MaxRunes`（2,500）まで。超えたら (1) 1 件ごとの本文を後ろから減らす → (2) それでも超えたら後ろの件を丸ごと落として「ほか N 件（名前は全文）」の 1 行にする。最後の行は check の `Render` の末尾と同じく `clipRunes` の外で付け直し、必ず残す（`tail` で見られても切れない）。
- 進行の行の件数と `Failed: N` が合わない時だけ（ブロックの数ではなく）: 「進行の行から読めたのは k 件。残りは全文を読む」を最後の行の前に 1 行足す。f1 の 802 の場面（Failed: 5・ブロック 1 件）はこれに当たらず、5 件とも名前と文が出る。
- 緑の出力は末尾 5 行のまま（判定・行数は変えない）。ただし `Passed:` の行に色が残って `grep Passed` が当たらないので、**緑の 5 行にも `Rules.Ansi` で色だけ消す**（f1 の 952・959・967 はどれも緑・赤の判定のために `grep Passed` をしていた）。
- 見分けの順を固定する: (1) `Running N tests` か `Passed:` がある → test の形 (2) 無くて `-- … Error` の見出しがある → check の形（c1 691 の `-- Redundancy Error [E8736] … test/TestRpg.flix`）(3) どちらも無い → 空（今の `tailLines(40)`）。test.log には依存の解決の行が約 50 行入るので、(1) は `Running` より後ろだけ見る。2D と 3D の雛形はどちらも `bin/with-sample-tests` を持たず出力の形が同じなので、この順で両方に効く。
- check の形へ回す時は、`Options.Verb`（`check` / `test`）の 1 つの欄で 3 つを切り替える: 頭の行（`[check] NG N 件` → `[test] NG N 件`）・最後の行（「次の check の前に」→「次の test の前に」）・`--at` の例に付ける `--log`（既定の `.test-logs/check.log` でなく `.test-logs/test.log`）。
- 子が落ちた時（規約ファイルが読めない等）は標準エラーに 1 行出たうえで末尾 40 行へ戻る。今より悪くならない。
- 範囲の外: engine の中の `make test-<pkg>` はこの `Test` を通らない（engine の担当には効かない）。

## 3. 実装

使い回す: `Rules.Ansi`（色を消す）・`clipRunes`・`MaxRunes`・`withTipBeforeLastLine`（`launcher/checkreuse.go` にある）の考え方・check と同じく「自分自身の `explain-error` を子で起こす」流れ。
入力の渡し方は `explainTo` と同じ: **`.test-logs/test.log` を子の標準入力へつなぐ**（`--log` は案内に出す文字だけで、ファイルを読むのは `--at` の時だけ）。
**`file:行` を相対にする根**: Tester は絶対パス（`/Users/…/f1/test/TestDocs.flix:8`）を出す。`Run` の `root` は engine の根（`repoRoot()`）でゲームの根ではないので使わない。根は子の今の場所（`explainCmd` が `Dir = l.Root` にする）を `os.Getwd()` で取り、パスと根の両方を `filepath.EvalSymlinks` してから相対にする（`/private/tmp` と `/tmp` のずれ）。新しい引数は足さない（`--root` は「根の位置だけ出す」の意味で既に使われているので流用しない）。
**根の渡し方**: `Run` が `os.Getwd()`（`EvalSymlinks` 済み）を取って `Options.Cwd` へ入れ、`SummarizeTest` はその欄だけを読む（単体の test が `/private/tmp` と `/tmp` の両方を欄へ入れて 1d を書ける）。`explainTestCmd` も `Dir = l.Root` にする。
**緑の色消しの正規表現の出どころ**: launcher が `LoadRules(l.Engine)`（`bin/lint-rules/explain-error.json`）から `Rules.Ansi` を取る。読めない時（`fakeEngine` には `bin/lint-rules/` が無い）は今の末尾 5 行のまま出す（止めない）。子へ緑も渡す案は、子 1 回ぶん遅くなるので採らない。
使い回さない: `Analyze`（check の見出し専用。test の `FAIL  Mod.test名` は別の形なので、小さい整形を別に足す）。

触る go のファイル（実装の担当へ。この計画の担当は書かない）:

| ファイル | 変える所 |
|---|---|
| `go/internal/explainerror/testreport.go`（新規） | `SummarizeTest(r *Rules, text string, o Options) string`。色を消す → `\r` でも行を割る → 進行の行 `FAIL  <名前> (<文>)` から**全件**の名前と文を取る → 詳しいブロック（`FAIL  <名前>` / 直後の `<パス>:<行>` / `Assertion failed:`）を**名前でつなぎ**（同じ名前を 2 件に数えない）、ある件にだけ `file:行` と崩れていない文を補う → `Passed: N, Failed: M` を読む。見出しの件数は `Failed: M`（`Passed:` の行が無い時は読めた k で、食い違いの行は出さない）。根は `o.Cwd` だけを読む（自分で `Getwd` しない）。根の外のパス（`sample-test` への symlink など）は絶対パスのまま出す。読めなければ空を返す |
| `go/internal/explainerror/explainerror.go` | `Options` に `Verb`（`check` / `test`）、`ParseArgs` に `--test`（Verb を test にする）。`Run` が `--test` の時 `SummarizeTest` を呼ぶ。`Render`・`fixAllLine`・`atExample` が Verb を読む |
| `go/internal/launcher/launcher.go` の `Test` | 赤の時、`explainTestCmd`（差し替えられる関数の欄）が作る `explain-error --test` を子で起こし、test.log を標準入力へ渡して標準出力へ。空だった時だけ `tailLines(b, 40)`。緑は `Rules.Ansi` で色だけ消した末尾 5 行 |
| `mk/game.mk` のコメント（141 行） | 「赤なら失敗した test の名前・期待と実際・場所の要約」と書き替える |

- `bin/lint-rules/explain-error.json`（ルール表）は触らない見込み。実装の最初に、test の形の正規表現を足す必要があるかだけ確かめる。
- **`gates.json` の `goReads` は要らない**: fixture は `go/internal/explainerror/testdata/` に置き、go の行の `go/internal/explainerror/`・`go/internal/launcher/` に当たる（go の全部のファイルがどれか 1 行に当たる決まりのとおり）。fixture を go/ の外から読む形にした時だけ足す。
- .flix・engine/ は触らない。ゲームへは `agents-pack` 経由でなく engine の bin（`bin/fge`）から届く。

### 足す test（What）

`go/internal/explainerror/testreport_test.go`（実ログの抜粋を `testdata/test-fail*.log` に置く。f1・e2 の実ログから作り、パスは相対へ直す）:

0. **fixture**: f1 の今の `.test-logs/test.log`（1 件・ブロックあり）と、記録 855 の形（4 件・文が崩れた物・ブロックが 1 件）。2D・3D の雛形それぞれ 1 本の実ログ。
1. 失敗 1 件の実ログ → 名前・`file:行`・期待と実際が出て、`at ` で始まるスタックの行と 2 度目の `java.lang.AssertionError` が出ない。
1b. **記録 855 の形（Failed: 4・ブロック 1 件）→ 4 件とも名前と文が出る。ブロックのある 1 件にだけ `file:行`。「読めたのは k 件」の行は出ない。進行の行が `\r` で区切られていても読める。**
1c. `Running` の前の標準エラーの `Assertion failed:`・`Tester Error`・`make: ***` が件に数えられない。
1d. パスが絶対（`/private/tmp/…` と `/tmp/…` の両方）でも根からの相対になる。
2. 失敗 3 件 → 3 件の名前が元の順に出て、見出しの件数が 3、最後の行が `→ 次の test の前に 3 件を全部直す`。
3. 色つきの入力と色なしの入力で結果が同じ。
4. 2,500 字を超える入力（40 件落ちる形）→ 2,500 字以下で、「ほか N 件」の行と最後の行が残る。
5. 進行の行の件数が `Failed: N` より少ない入力 → 「進行の行から読めたのは k 件」の行が出る。
6. 長い 1 行（schema の違反）→ 前 120 字 + `…` + 後ろ 110 字で、`DocSpec.writeSchemas` の処方が残る。
7. 全部緑のログ → 空（launcher が末尾 5 行を使う）。
8. コンパイルエラーのログ（c1 の `Redundancy Error`）→ 頭が `[test] NG`・`test/TestRpg.flix` の行・最後の行が「次の test の前に」・`--at` の例が `.test-logs/test.log`。
8b. 見分けの順: `Running` がある → test の形。無く `-- Error` がある → check の形。依存の解決の行と警告の見出しだけ → 空。
9. 読めないログ → 空。

`go/internal/launcher/launcher_test.go`: 今の `newTestLauncher` の `Self` は `true`（何も出さない）なので、「最後の行が `→ 次の test の前に`」は確かめられない。`explainTestCmd` を関数の欄にして、決まった要約を出す `sh -c` に差し替える小さい助けを足す。
確かめる物: 赤で終了コード 1・`test.fail` ができる・標準出力の最後の行が `→ 次の test の前に`・緑は色を消した末尾 5 行・子が空を返した時は末尾 40 行。

## 4. hook（別の問い）

要約が `make test` の標準出力に出れば、担当は追加の呼びなしで読める。check の `checkNudge` のように hook が test を自動で流す必要はない（test は担当が意図して流す物で、check のように「忘れて溜まる」物ではない。流すと 7〜9 秒かかる）。
別に考えるなら 2 つ:

- (a) `grep`・`tail` を付けて `make test` を流そうとした時に、1 行だけ「出力は失敗した test の名前・期待と実際・場所まで絞ってある。付け足しは要らない」と出す PreToolUse の案内。f1 の 4 回を直接止めるが、まず出力を替えてから効くかを測るほうが筋。
- (b) test も check と同じく `.test-logs/test.log` の要約を `make status` に出す（既に `test.fail` を読んでいる）。今回の範囲に入れない。

## 5. 見込み

- 数え直し（レビュー 中 6）。記録の 803→822 の約 35 秒は流す時間と応答の両方を含むので、「40 秒 + 応答 4 回」は重ねて数えていた。直す。
  - 無駄な `make test`（失敗の読み直し）: f1 は 778・808・815・821 の 4 回に、847 の「次の 1 件を探す」1 回を足して約 5 回（982 は test.log を sed しただけで `make test` は流していない。953 は流す必要のあった 1 回）。c1 2 回・e2 2 回・d2 0 回。平均で約 2.25 回。
  - 1 回は流す約 8 秒 + 応答の待ち約 2〜5 秒 ≒ 10〜13 秒。**平均で 1 本のベンチあたり約 22〜30 秒（28 分の約 2%）、f1 型で約 50〜65 秒**。前の 30〜40 秒より幅を狭め、根拠を回数に置き直した。
  - f1 型は test を足した直後に失敗が続く形で効く。
- 確かさ: 中。数字は 4 つの記録の読み取りで、出力の形が実際に 1 回で足りるかは実装後に f1 と同じ形で測る。「Failed: 5 なのにブロック 1 件」の理由は、進行の行に全件が出ていること（記録 855 で 4 件とも出ている）で解けた。ブロックは件数ぶん出るとは限らない。実装の最初に 2 件落とす test を 1 本流して、実ログを fixture に足す。
- 副次: 失敗・緑のどちらでも色を消す sed が不要になる（緑も `Passed:` の色を消す）。DocSpec の schema が古い失敗（f1・e2・d2）が処方つきで 1 手で直る。

## 6. 順番

1. 実装担当が 2 件落とす test を 1 本流して実ログを `testdata/` へ（go・make は 1 人ずつ）。f1 の今の test.log と記録 855 の形も fixture にする。
2. `testreport.go` と test（13 本）。`make test-go`（または該当の go test）だけ流す。
3. `Test`（launcher）をつなぎ、launcher_test を足す。
4. 手で f1 の `make test` を 1 回（わざと落として）流し、出力を見る。
5. レビュー役に仕様漏れを見させる。commit は人。

## 7. 人に決めてほしい問い

1. **出力の形**: 
   - A（推奨）: 上の形（名前・場所・期待と実際。1 件 2 行。全体 2,500 字まで）。
   - B: 名前と場所だけ（1 件 1 行）。短いが、期待と実際を読みに全文へ行く手が残る。
   - C: A に加えて、落ちた test の assert を呼んだ行の前後 3 行も出す（f1 のように「なぜ Title へ戻るか」を読む手が減るが、読むファイルの読み込みと上限の調整が増える）。
2. **test のコンパイルエラー**: 
   - A（推奨）: check の要約（`Analyze`）をそのまま使い、`Options.Verb` で 3 つ（頭の行 `[test] NG`・最後の行「次の test の前に」・`--at` の例の `--log .test-logs/test.log`）を test 向けに切り替える。
   - B: 今回は触らない（今の `tail -40`）。
3. **hook**: 
   - A（推奨）: 今回は入れない。出力を替えて f1 型のベンチで測り、grep が残るなら 4 節 (a) の案内を足す。
   - B: 同じ変更の中で 4 節 (a) の案内も入れる。
