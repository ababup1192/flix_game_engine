# commit の門の検査を、書いた時の `[check]` と同じ画面で先に出す

## 1. 目的と根拠
ベンチ（td）は commit を 9 回試し、26 応答・約 3.3 分を、check では出ない 7 種の検査に使った（plans/bench-td-time.notes.md）。
`[check]` の hook（hooks/checknudge.go）は型検査だけを出す。commit で初めて出る検査を同じ呼びの中で 1 画面にまとめ、往復を 1 回に減らす。
人の承認済み（engine の道具の拡張）。目標の数は 1a の内訳から立てた（下）。

### 1a. 9 回の内訳（ベンチの記録 e4c95968….jsonl を数えた。16:13〜16:17 UTC の 約 3 分）
commit を試して止まった回を時刻順に並べた。「新規」は前の回に出ていなかった件。
| 回 | 止めた検査 | 前の回にも出ていたか |
|---|---|---|
| 1 | lint-flixlint（lint/rules.flix 自身が compile 不能: allowIn の Fn 名が未定義 4 件。担当が rules.flix を書き換えた直後） | 新規（check は src/ しか見ない） |
| 2 | doc-refs（`src/Battle.flix:1` の doc に呼び手） | 新規 |
| 3 | value-discard・forbid（list-sort-quadratic 3）・quadratic（止める 2）・view-perf（2）・state-shape の 5 本 | 全部新規（1 回目に 5 本まとめて出た） |
| 4 | 同じ 5 本（出力を grep で絞って読み直しただけの再走） | 全部が前と同じ |
| 5 | forbid・quadratic・view-perf・state-shape の 4 本（value-discard は直った） | 同じ 4 本（未修正） |
| 6 | view-perf（残り）・lint-flixlint（`Sort.sortStableBy` が未定義 = sort の直しで `use` が漏れた。check なら赤で出る形） | view-perf は同じ・flixlint は直した結果の新規 |
| 7 | test の期待ずれ（雷の跳ぶ先。`bin/fge test` でしか出ない） | 新規 |
- 他に、担当が commit の前に自分で `make lint-flixlint` を流し、pub-no-caller・test-calc を見ている（commit では止められていない。記録の 16:14:02）。
  つまり記録の「7 種」のうち pub-no-caller・test-calc は commit でなく手の lint で出た。notes の「9 回」には amend・--no-verify の拒否・同じ commit の読み直しが入っている。
- **数え**: 止まった commit は 7 回。うち early で消せる物: 2（doc-refs）・3（5 本が初めて出た回）・4（再走）・5（未修正の同じ 4 本）・6 の view-perf 分 = **4〜5 回**。
  消せない物: 1（rules.flix の自傷。early の flixlint の JVM が rules.flix の compile も見るので M2 で消える）・6 の flixlint（直しの副作用。early が直後に出せば消える）・7（test の失敗。early は test を流さない＝残る）。
- 見込みの出し直し: 回数 7 → 1〜2（test の 1 回＋M2 まで漏れた分）、秒は 約 3 分 → 約 1.5〜2 分（**−60〜90 秒**。前の「−2.0 分」は 9 回を全部消す前提で過大）。
  early で「直す所を 1 画面で全部見て、1 回の書き直しで済む」と、回 3 の 5 本は 1 回で直せる。往復が残るのは「直した所から新しい件が出る」分（回 6 の副作用）で、early を 2 回目も出す（手の `precommit --early`）ことで commit を使わず見える。
- 比べる案（engine の拡張なし）: ベンチの担当向け AGENTS に「commit はしなくてよい／するなら最後に 1 回」と書くだけ。お題は commit を求めていない。early と並べて効き目を比べる（案として残す）。

## 2. 7 種の扱い（測りは td・手元）
| 検査 | 正体・今走る所 | 1 回 | 前に出す | 絞り込み |
|---|---|---|---|---|
| value-discard | Go・precommit（matched） | 0.01s | 出す | 変えた .flix を引数に渡せる |
| list-sort-quadratic | forbid.json の 1 規則（Go の正規表現・matched） | ms（forbid 全 61 規則で数十 ms） | 出す | 引数で絞れる |
| view-perf | Go・pass none。**引数が無いと `git diff --cached -U0`（ステージした足した行）だけを見る** | 0.02s（ステージした 1 ファイルで測った。0 件で当然の値。M1 で HEAD との差・差が大きい状態で測り直す） | 出す | `--diff-base HEAD`（3 節）。名指しはファイル全体を見て門と判定がずれるので使わない |
| quadratic | Go・pass none。同じく `--cached` の足した行だけ | 0.03s（同上）。engine 全体の最悪は 0.54s | 出す（止める当たりだけ。知らせは出さない） | 同上 |
| doc-refs | Go・.md と .flix（matched）。flixlint の索引か字の索引を読む | 0.05s | 出す（.md も。記録の「doc に呼び手」は .flix のコメント） | 引数で絞れる。比べる相手は HEAD の件数（ratchet） |
| test-calc | ゲームの lint/rules.flix・flixlint の JVM | 約 3.1s（lint-flixlint 全体。compile 1.8 が大半） | 出す（check が緑の時だけ） | 呼ぶ所ごとの規則なので出力を変えた test/ の行へ絞れる |
| pub-no-caller | 同上（根全体の事実が要る） | 同じ JVM に相乗り | **M1〜M3 は 1 行の件数だけ**（`pub-no-caller N 件（commit の時に止まる・bin/fge lint-flixlint で全部）`）。中身は commit の門で見せる | 絞れない |

注: 今ある `precommit --files` も同じ理由で quadratic・view-perf をスキップしている（別件。`--diff-base` を足せば直る）。
足す時間: Go の 5 種は合計 0.15s 未満（check の後に足してよい速さ）。JVM は +約 3 秒で、check が緑の時だけ流す。
`[check]` が赤い時は JVM を流さない（compile が通らず意味がない）。Go の 5 種は赤でも出せるが、根のノイズになるので M1 では緑の時だけ。

## 3. 設計
- **1 本の入口**: `bin/fge precommit --early [--json] [--files …]`。判定だけを持つ（整形しない）。
  - 流す物: precommit.json の checks のうち `"early": true` の物。`when` は変えた全ファイルに当てる（.md の doc-refs も、ゲームが足した検査も自動で当たる）。
    **`early` 欄が無い古い precommit.json（配った写し）**: engine がコードに持つ既定の id 一覧（value-discard・forbid・quadratic・view-perf・doc-refs・flix-reserved）へ落とす。engine-upgrade で写しが更新されたら欄が優先。
  - project.json の `precommit` の steps のうち hooks.json の `early.projectSteps`（既定 `["lint-flixlint"]`）にある物だけ。
    **project.json に precommit が無い時は何も流さない**（commit の門の runLocal は Makefile の `precommit-local` を make で起こすが、early は make を起こさない。JVM・make は同時 1 人の決まり）。テストにする。
  - quadratic・view-perf に `--diff-base <rev>` を足す: `git diff <rev> -U0` を読み、追跡外の .flix は全行を足した行として扱う。early はこれを `HEAD` で渡す。commit の門（`--cached`）は変えない。
- **範囲は「この担当が触った .flix」**（commit の門の範囲ではない。門はステージした物・early の元は作業ツリー全部で、並行の担当・人が汚した物まで自分の件になる）。
  先に出す: hook-flix-touch の印（~/.cache/fge-flix-work/<pkg>/touched-<session>）と nudge の担当ごとの Base との差に入る .flix。残りは `ほか <n> ファイルに他の変更（commit の時に見える）` の 1 行に畳む。`--files` に渡すのは前者だけ。
  **B**: 担当ごとの state に `Touched`（触った .flix の一覧）を持つ。Write・Edit・MultiEdit は EditedPaths から足す。**Bash の後は「前の hook からの作業ツリーの差（checkfp）」を自分の物として足す**（heredoc・python で書いた分は EditedPaths に出ないため）。`--files` には Touched を渡す。並行の担当の変更も Bash 後の差に混ざりうるので、混ざりは「ほか n ファイル」の畳みに頼らず、Touched に入れるのは自分の Bash の直前直後の差だけにする。
- **出す道は 2 つ**（M1 に両方）:
  1. hook の green 分岐: `[check] OK` の下に early の畳んだ結果を足す（checknudge.go が `self precommit --early --json` を子で起こして受け、hooks 側で 14 行に畳む。precommit に新しい整形を足さない。止めた検査の配列は report.go の jsonStops・findingsOf・ruleCountsLine を再利用）。
  2. **手で打った `bin/fge check` が緑の時**: nudge は「最後の check の記録との差」で動くので、担当が自分で check を打つと差 0 で hook が流れず、early が一度も出ない（ベンチの担当は check を自分でも打つ）。
     → **A**: 印は記録でなく担当ごとの state-<担当>.json（nudgeAgent）の `earlyShownSig`（early を出した時の check 記録の Sig）に持つ。次の hook は「記録が緑・今の記録の Sig ≠ earlyShownSig」なら差 0 でも early だけ流して Sig を書く。記録に印を書かない（並行の担当・Stop の check が記録を書き直すと印が消えるため。Sig 比べなら書き直されても同じ入力なら二重に出ない）。launcher.Check の出力は変えない（QUIET の要約は hook が読むため）。
- **時計は分ける**: early は check と別の時計（`early.maxSec` 8）。check が 15 秒かかった時は残りが maxSec 未満なら JVM を飛ばし Go だけ。超えたら `[gate] 時間内に終わらなかった → bin/fge precommit --early` の 1 行。
- **足す時間**: Go の 5 種は合計 0.15s 未満・JVM は +約 3 秒（緑の時だけ。赤い時は流さない）。nudge は 120 秒に 1 回までなので 1 時間で最大 +約 100 秒。**+5 秒を超えたら JVM を畳む**。
- **出力（1 画面・最大 14 行）**:
  ```
  [check] OK（… 2 秒）
  [gate] commit 前の検査 NG 6 件（0.4 秒・自分が触った .flix 5 本）
    list-sort-quadratic 3 件: Battle.flix:120・View.flix:44 ほか 1  → Sort.sortStableBy(鍵の関数, 列)
    value-discard 1 件: World.flix:88 `let _ = b`  → 値を使うか、返す
    test-calc 2 件: test/TestBattle.flix:31・52  → 期待値は直の値か Doc の既定値で書く
    pub-no-caller 21 件（commit の時に止まる）
    ほか 3 ファイルに他の変更（commit の時に見える）
    全文 build/check-nudge/gate.log
  ```
  並び: 機械的な直し（forbid・value-discard）→ 規則の型（test-calc・view-perf・quadratic）→ doc-refs → pub-no-caller（1 行）。1 規則 1 行・場所は 3 つまで・直し方は 1 行（各検査の hint の頭 1 行）。
  同じ集合は `[gate] 前と同じ N 件` の 1 行（sig）。pub-no-caller は件数が毎回変わるので sig に入れない（1 行は常に出す）。「test-calc が呼ぶ側なら pub-no-caller を先に」の順は判定の材料が無いので入れない。
- **engine 自身（C）**: early は engine の根では出さない。**根の作りでコードが見分ける**（engine/src/ と go/ がある根＝engine。ゲーム・テンプレは無い）。設定の `early.enabled` では切らない（雛形の bin/lint-rules/hooks.json は engine の物への symlink で、設定で切ると雛形も切れる）。理由: engine は precommit.json の forbid・doc-refs が engine の .flix 全部の差に走り重く、engine を直す担当は make verify の道を持つ。テストにする。
- **commit の門は残す**: hook を通らない commit・他の作業者・人の commit・doc-refs の ratchet（HEAD との比べ）のため。二重の JVM（lint-flixlint 3s）を省く M4 の鍵は checkfp.Sig（flix の版まで入る）を土台に、lint/rules.flix の中身と flixlint の版を足す（検査 id と .flix のハッシュだけでは見落とす）。M1〜M3 は省かない。

## 4. テスト（go）
- hooks/checknudge_test.go に追加: green の時だけ early を起こす・出力の形（行数 ≤14・並び・同じ集合は 1 行）・時間切れの 1 行・FGE_CHECK_NUDGE=0 で出ない。差し替えの口は既存の nudgeCheckCmd と同じ形で `nudgeEarlyCmd` を足す。
- precommit/ に `--early` のテスト: staged でなく変えた .flix を相手にする・early フラグの無い検査は流さない・project.json の steps の絞り。
- precommit.json の schema テスト（early 欄の型）。hooks.json の note を直す。
- 流す物: `go test ./internal/hooks ./internal/precommit`（絞って）。JVM は流さない（`nudgeEarlyCmd` を差し替え）。
- 足す: ①ステージが空で作業ツリーにだけある quadratic・view-perf の当たりを `--diff-base HEAD` が拾う ②追跡外の .flix ③他の担当の変更を自分の件にしない（畳んで 1 行）④project.json に precommit が無い時に make を起こさない ⑤手の check が緑・early 未表示の時に次の hook が early だけ流す ⑥engine の根では出ない ⑦古い precommit.json（early 欄なし）で既定の id に落ちる。
- 実機の確かめ: td の worktree で 7 種を 1 つずつ仕込み、`bin/fge precommit --early` が全部拾うかを 1 回（手で）。

## 5. ベンチで効いたかの測り
同じお題 C を 2 回（前後）。指標: ①pre-commit で止まった回数と応答数（目標 7→≤2・26→≤8（1a の数え））②commit までの秒 ③early の秒（build/check-nudge/log に kind=gate を足して合計を出す）④早く出した件が commit で再び出た割合（0 が理想）。
計った前の値: 止まった commit 7 回（1a）・26 応答・約 3 分。前後とも同じお題を 2 回ずつ（ゆらぎの幅を知るため）。
足す指標: ⑤early が出た回数と、出た後に担当が直した件の割合（読まれない物を見分ける）⑥pub-no-caller の 1 行が出た回数。
並べる比べ: A=early なし（今）・B=early あり・C=ベンチ AGENTS に「commit 不要」だけを書く。

## 6. 段階
- **M1（ここまでを先に作る）**: precommit.json の early フラグ・既定 id・`quadratic`/`view-perf` の `--diff-base HEAD`・`bin/fge precommit --early [--json]`（Go の 5 種・緑の時のみ）・A（earlyShownSig）・B（Touched）・C（根の作りで engine を除く）・hook 側の畳み・テスト（4 節）。
  測り: early が出た回数・出た後に担当が直した件の割合・commit で止まった回数。
- **M2 以降は、M1 の測り（出した件を担当が直した割合）を見てから決める**。候補（決めてはいない）: project.json の steps（lint-flixlint の JVM。無ければ流さない）・pub-no-caller の 1 行・時計を分ける・同じ集合の抑止（sig）・gate.log・文書・M4 の commit の JVM の省略・check が赤い時の Go の検査。
- 比べの案 C（ベンチの AGENTS に「commit 不要」）は M1 と並べて測る。

## 7. 汎用性
ジャンルに寄らない。決まるのは「検査の id」と「変えた .flix」だけ。規則はゲームの lint/rules.flix と precommit.json が持ち、ゲームが規則を足せば自動で early にも出る（project.json の steps で入れた物）。RPG・TD 専用の語は入れない。

## 8. 迷った点
- 赤い時に Go の検査も出すか（出さない。根の表示が先。緑になった次の回で出れば足りる）。
- JVM を check と並べて流す案（壁時間は縮むが、CPU 9 コアを 2 本が奪い合い check が遅くなる）。M1 は直列。
- pub-no-caller は M1〜M3 は 1 行の件数だけ（作りかけは 20 件超が普通で、5 行出すと応答が増える）。
