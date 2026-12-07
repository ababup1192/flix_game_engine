# test-fail-output のレビュー 3（実装の後）

2026-12-07。読むだけ（java・go・make は回していない）。対象は worktree `agent-af7698bcbc8a17bbf` の `git diff` と未追跡のファイル
（`testreport.go`・`testreport_test.go`・`testdata/test-*.log`）、同じ worktree の `plans/test-fail-output.notes.md` の 8 節。

## 点数: 86 / 100

計画の形どおりに動く作りになっている。進行の行から全件を取り、詳しいブロックで場所と文を補う。`\r` で割り、名前の無い `Assertion failed:` は `Running` より前なので数えない。
Verb の 3 か所（頭の行・最後の行・`--at` の `--log`）、Cwd の symlink 解き、`explainTestCmd` の差し替え、緑の色消しと読めない時の逃げ道も入っている。
fixture は 3 本とも実ログで、`\r` と色が残っている（test-fail-1 は `\r` 62 行・test-fail-2 は 30 行）。
計画から外れた 3 つ（explain-error.json を触らない・`summarizeTestRun` を非公開にする・`--at`/`--json` では `--test` の分岐を通らない）は、どれも妥当。

一方で、2,500 字の切り方に計画と違う所が 1 つある。

## 1. 計画レビューで残した 2 つの確かめ

### 2,500 字の切り方 — 上限と最後の行は守れているが、件を減らす順が計画と違う（必ず直す）

`renderTest` の 2 重の loop は、`shown`（出す件数）を 1 つ減らすたびに `bodies`（本文を付ける件数）を `shown` まで戻す。
そのため全件の名前が入り切らない時は、「本文 0 で名前を多く出す」より「本文つきで名前を少なく出す」形が先に選ばれる。
例: `TestSummarizeTestFortyFailuresFitBudget` の入力では、名前の行が約 140 字・本文の行が約 215 字。

| 切り方 | 出る名前の数 |
|---|---|
| 今の loop | 約 6 件（本文つき） |
| 計画の順（(1) 本文を減らす → (2) 本文 0 のまま件を落とす） | 約 16 件 |

計画は名前と場所を優先していた（名前さえあれば `show` で 1 手で引ける）。
今の test は「2,500 字以下・『ほか N 件』・最後の行」しか見ていないので、この違いを拾えない。

直し方は 2 つの loop に分ければよい。

1. `shown = len` のまま `bodies` を減らす。
2. それでも超えたら `bodies = 0` で `shown` を減らす。

なお、本文を前の数件にだけ残す形のほうが良ければ、それでもよい。どちらにしても test に「出る名前の数が、本文 0 で入る最大の数」を 1 つ足す。

### 見分けの順 — 計画どおり（直す所なし）

`summarizeTestRun` は次の順で見る。

1. `SummarizeTest`（`^Running \d+ tests?` か `Passed: N, Failed: M` がある時だけ test の形）
2. test の形なのに失敗が読めなければ空（末尾 40 行へ戻る）
3. どちらでもなければ `Analyze`（Verb は test）。見出しが無ければ空

`TestSummarizeTestShapeOrder` が 3 通りを押さえている。

- `-- Type Error` と `Running` の両方がある時は test の形になる。
- `Running Maven dependency resolver.` は `Running \d+ tests` に当たらず、check の形になる。
- 依存の解決の行と警告の見出しだけの時は空になる。

実ログの `test-compile-error.log` にも `Running N tests` が無い（Redundancy Error の見出しだけ）ので、順は正しく効く。

## 2. 仕様漏れ・危うい所

### 中

1. 上の 2,500 字の切り方（必ず直す）。

### 軽い

1. **見出しの `Failed` の数。** `renderTestWith` は `（Passed %d・Failed %d）` の Failed に `count` を入れている。`count` は「読めた件数」と `Failed: M` の大きい方。
   進行の行を余分に拾った時（test が自分で `FAIL X (…)` の形の行を出す、など）は M と違う数が出る。Failed には M そのものを出し、件数の食い違いは今の 1 行に任せるほうが読み違えが無い。
2. **崩れた色の制御文字。** 記録 855 には、色の制御文字の途中へ標準エラーが入り込んだ形がある（`[4Assertion failed: …8;2;255;199;6m`）。これは `Rules.Ansi` で消えずに残る。
   FAIL の行にかかると `progressFailRe` に当たらないが、その時は「読めたのは k 件」の行が出るので、出力が今より悪くなることはない。test は無くてよい。必要になったら fixture を 1 本足す。
3. **test の頭のコメントと notes の食い違い。** `testreport_test.go` の 12 行は test-fail-1.log を「雛形 2D の写しで 1 件落とした実ログ」と書く。一方、notes の 8 節は「f1 の実ログ」と書く。中身（`\r` が 62 行・`firePower` の schema 違反）は f1 の物なので、test のコメントを直す。

## 3. リファクタリングの余地（入れる前でも後でもよい）

1. `atLogFlag` は定数 `testLogPath` を使う。`rep.LogPath` は launcher が同じ `.test-logs/test.log` を渡しているので、`" --log " + rep.LogPath`（空なら付けない）にすれば定数が 1 つ減り、置き場が変わった時の食い違いも無くなる。
2. `SummarizeTest`・`VerbCheck`・`VerbTest` は package の外から使われていない（launcher は文字の `--test` を渡すだけ）。`summarizeTestRun` と同じく非公開にできる。決まりの上では残してもよい。
3. `renderTest` の最後の `clipRunes` の逃げ道は、`shown = 0, bodies = 0` でも 2,500 字を超える時（数十 KB の `logPath` 等）にしか通らない。ほぼ通らないので、今のままでよい。
4. 色を消して `\r` で割る 2 行は `SummarizeTest` と `summarizeTestRun` の 2 か所にある。`cleanTestText(r, text)` の 1 つにまとめられる。

## 4. 入れてよいか

**2,500 字の切り方の loop を計画の順へ直し、名前の数を見る test を 1 つ足せば入れてよい。** 軽い 3 つは同じ手で直せる大きさで、残しても入れる妨げにはならない。
もう 1 回のレビューは要らない。親が `go test`（explainerror・launcher）を回して緑を確かめた上で入れる。
