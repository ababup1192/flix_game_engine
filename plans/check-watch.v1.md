# check-watch: 書いた直後に裏で型検査を流し、変わった時だけ 1 行届ける

元の案は `plans/engine-bench-cost.md` の「E の候補: IDE の問題一覧の形」。中身（D）は `bin/fge check` の要約（ファイルごとの根・use 漏れの畳み・予約語・近い名前・処方箋・2,500 字・`--json`・`--at`）をそのまま使う。
機能は道具の出力で届ける（`agents-pack/AGENTS.core.md` には書き足さない）。engine の .flix と engine/ は触らない（go の道具・lint-rules・agents-pack の設定だけ）。

## 0. 決めた形（先に要約）

| 論点 | 決め |
|---|---|
| 拾う | **hook で指紋を見る**（artnudge の作り）。常駐の監視はしない。PostToolUse の `Write\|Edit\|MultiEdit\|Bash\|Read\|Grep` のたびに .flix と flix.toml の指紋（mtime・size、mtime が変わった物だけ内容の sha1）を見る |
| 流す | 変わっていたら**使い捨ての裏の担当（worker）**を 1 本起こす（ゲームの根ごとに 1 本・pid ファイル）。worker が「静かになって 5 秒」を待ち、check を 1 回流し、流している間に変わっていたら結果を捨てて静かになるのを待ち直す。idle 3 分で自分で終わる。hook はすぐ返す |
| 書きかけ | 根は全部出す（触ったファイルを先に・触っていないファイルは印を付ける）。**未定義の名前・型・use 漏れは、最初に出てから 45 秒たつまで出さない**（モジュールを順に書く途中の雑音） |
| 届け方 | 問題の一覧が前に届けた物と変わった時だけ、次の道具の結果に 1 行（根が 3 つ以下なら根を 1 行ずつ足す）。緑になった時も 1 行。同じ内容は繰り返さない。担当・サブエージェントごとに別に数える |
| 重さ | 裏の check は**マシン全体で 1 本**（`/tmp/fge-check-watch.lock`）。さらに `bin/fge heavy` の短い物の枠を取る（空きが無ければ待たずに 10 秒後に出直す。`heavy --nowait` を足す）。手で打つ check が来たら裏の check を止める |
| 手で打つ check | 裏の結果の指紋が今と同じなら java を起こさずその結果を返す（check.log も同じ全文で更新する）。裏が同じ指紋で流している最中なら終わるのを待つ |
| 切り替え | `FGE_CHECK_WATCH=0` と `hooks.json` の `checkWatch.enabled` で止まる（効かなければすぐ戻せる） |

## 1. 比べたこと（拾い方）

| 案 | 良い | 悪い | 判定 |
|---|---|---|---|
| A. hook で指紋（artnudge と同じ） | 担当ごと・ゲームごとの状態が build/ に閉じる。Bash の python・perl 置換も指紋で拾える（書き込みの約 8 割）。サブエージェントの書き込みも同じ根の指紋で拾える。常駐が無く孤児が出ない | 次の道具の呼びまで検知しない（呼びが無い間は裏の走りも始まらない） | **採る** |
| B. 常駐の監視（fswatch 等） | 呼びの間も検知できる | セッション終わりの片付けが要る（SessionEnd は `-p` が時間切れで殺された時に来ない）。worktree とゲームの数だけ残る。`flixwork.go` が常駐を避けた理由（残って RAM を食う）と同じ | 採らない |

A の弱点「呼びが無い間」は、worker が hook から起きた後は自分で指紋を 1 秒おきに見るので埋まる（worker は使い捨てで、idle 3 分で終わる。これは常駐ではなく「最後の変化から 3 分だけ生きる」）。呼びが来ない担当は考え中（応答を待っている間）なので、結果は次の呼びで届く。

## 2. 作る物

### 2.1 指紋（`go/internal/checkwatch/fingerprint.go`・新）

- `Scan(root, rules) Fingerprint`: 見る物は `checkWatch.dirs`（既定 `src`・`test`・`lib`）の `*.flix` と根の `flix.toml`。`build/`・`.git`・`.test-logs` は見ない。
- 要素は path → {mtimeNs, size, hash}。前回の指紋を渡すと mtime・size が同じ物は hash を使い回し、変わった物だけ sha1 を取る（mtime だけ変わって中身が同じ置換を「変化なし」にする）。
- `Sig()`: 並べた path・hash の sha1。`Changed(prev) []string`: 変わった path。
- 200 ファイルで stat だけなら数 ms。hook 1 回の予算は 50ms（テストで見張る）。

### 2.2 状態（`<根>/build/check-watch/`。build/ は既にゲームの .gitignore にある。art-nudge の `build/art-nudge/` と同じ置き方）

| ファイル | 中身 |
|---|---|
| `fp.json` | 最新の指紋（hook が書く） |
| `worker.pid` | `{pid, startedAt, startTicks}`（`heavy` の `processAlive` と同じ「pid + 起動時刻」の見分け。pid の使い回しで他人を殺さない） |
| `result.json` | 最後の check の結果: `{sig, startedAt, endedAt, code, diags[]（D の `--json`）, firstSeen{key→時刻}}` |
| `check.log` | 最後の裏の check の全文（`.test-logs/check.log` は触らない） |
| `delivered-<session の hash>-<agent_id>.json` | その担当に最後に届けた中身の hash と時刻 |
| `beat-<session の hash>` | hook のたびに触る（生きているセッションの印） |
| `manual.mark` | 手で打つ check が走っている間の印（裏の check を止めるため） |
| `../problems.md` | 最新の fresh な結果の要約（D の描画そのまま・頭に「時刻・指紋」を 1 行） |

WhyNot（コメントに残す）: `.test-logs/check.log` に裏から書かない。手で打つ check と同時に上書きして、担当が読んでいる最中の全文が変わるため。

### 2.3 hook（`go/internal/hooks/checkwatch.go`・新。`bin/fge hook-check-watch`）

PostToolUse で 1 回の呼びの流れ（どこも待たない）:

1. payload を読む（`ReadPayload`）。ゲームの根を決める（`GameRoot`）。`tool_name` が対象外・規約の `enabled` が false・`FGE_CHECK_WATCH=0` なら 0 で返す。`beat-<session>` を触る。
2. `Scan`。前の `fp.json` と比べる。**基準の指紋は SessionStart で取る**（`hook-check-watch --start`・settings の SessionStart に足す。`fp-base-<session>.json`。テンプレが持つ最初から赤の所を知らせず、「触ったファイル」の印にも使う）。
   WhyNot: artnudge のように「最初の呼びは指紋を取るだけ」にしない。最初の呼びが .flix の書き込みそのものだと、その書き込みが基準に入って裏が一度も起きない。SessionStart が無い・基準が無い時だけ、最初の呼びで取る（その呼びが .flix への Write|Edit なら変化として扱う）。
3. 変わっていれば `fp.json` を書き、worker が生きていなければ起こす（2.4）。生きていれば何もしない（worker が自分で指紋を見る）。
4. `result.json` を読む。**fresh（`result.sig` が今の指紋と同じ）で、問題の一覧を作り直した物の hash が `delivered-…` と違う**時だけ `additionalContext` に 1 行（2.6）。違わなければ何も出さない。fresh でなければ（今流している・書き直し中）何も出さない（古い結果は届けない）。
5. 0 を返す（止めない）。

サブエージェント: payload に `agent_id` があればそれを `delivered-` の鍵に足す（無ければ空）。書き込みの検知は根の指紋なので、サブエージェントが絵・音の書き込みで .flix を触っても拾える。サブエージェントの結果は自分の `delivered-` だけを更新する（主担当へ二重に出るのは、artnudge と同じく「根ごとに 1 つ」の WhyNot には従わず、担当ごとに数える。担当ごとに数えないと、主担当が見ていない間にサブエージェントが「届けた」ことにして主担当に届かないため）。

### 2.4 worker（`bin/fge check-watch run --root <根>`・`go/cmd_checkwatch.go` 新・`go/internal/checkwatch/worker.go`）

起こし方は `WarmIndex`（`flixtouch.go`）と同じ作り: `exec.Command(self, "check-watch", "run", …)`・`detach(cmd)`（Setsid）・stdio を切る・`Process.Release()`。起こす前に `worker.pid` を `O_EXCL` で取る（hook が同時に 2 本走っても worker は 1 本）。

ループ（1 秒おき）:

1. `Scan`。指紋が変わったら `lastChange = now`。
2. `now - lastChange >= quietSec(5)` かつ `sig != result.sig` なら check を流す。それ以外は待つ。
3. 流す前に: `manual.mark` があれば待つ。マシン全体の鍵 `/tmp/fge-check-watch.lock`（mkdir・`heavy` の枠 1 本と同じ流儀・`FGE_WATCH_SLOTS` で変えられる・既定 1）を取る。`bin/fge heavy --short --nowait bin/fge check --bg` を起こす。枠が無ければ終了コード 75（`EX_TEMPFAIL`）で返るので 10 秒後に出直す。
4. check の流し方は `launcher.Check` を分けた `CheckInto(logPath)`（`go/internal/launcher/launcher.go`。素の `bin/flix check` を `build/check-watch/check.log` へ。**`.test-logs/check.log` ではない**）。終わったら `explain-error --json`（D の口）で diags を作り、`result.json` を **sig 付きで原子的に**書く（tmp → rename）。sig は流し始めの指紋。
5. 流している間に指紋が変わっていたら結果は捨てる（`result.json` へ書かない。ただし `firstSeen`〔2.5〕だけは引き継ぐ）。止めはしない（途中で殺すと、書き続ける担当では永久に結果が出ない。1 回の check は実測で数十秒。**要測定: 1 回の秒数**）。ただし `manual.mark` が付いたら子（check）をグループごと止める（RAM を空ける）。
6. 終わり方: 最後の変化から `idleSec(180)` たち、結果が fresh なら終わる。`beat-*` が全部 `beatTtlSec(900)` より古くても終わる。起動から `maxLifeSec(7200)` でも終わる。SIGTERM・SIGINT を受けたら子をグループごと止めて pid ファイルを消して終わる。pid ファイルが他の pid になっていたら終わる（二重起動の負け側）。
7. 根のフォルダが消えたら終わる（worktree の片付け）。

孤児の java を残さない: ① check は `heavy` 経由で `setGroup`・`killGroup`（既存）なので worker が終わる時に子ごと落ちる。② worker の idle 終了。③ SessionEnd の hook（2.7）。④ 最後の砦として、`bin/fge status`（SessionStart で流れる）が `worker.pid` の持ち主が死んでいる／beat が TTL 切れの物を掃除する（pid ファイルと `/tmp/fge-check-watch.lock` の孤児）。

### 2.5 書きかけの雑音（未定義の保留）

- diags の鍵は `file|code|name`（D の `--json` の code。`check.undefined-name`・`check.undefined-type`・`check.use-missing`・予約語は対象外）。worker が結果を書く時、前の `firstSeen` に無い鍵は `now`、残っている鍵は前の値を引き継ぎ、消えた鍵は捨てる。
- hook が届ける時、**保留の種類（未定義の名前・型・use 漏れ）は `now - firstSeen >= holdSec(45)` になるまで数にも一覧にも入れない**。構文エラー・型の食い違い・予約語・入れ子の根などはすぐ出す。
- 保留の間でも `build/problems.md` には「保留 N 件（書きかけなら待ち。45 秒後に出る）」の 1 行を入れる（担当が自分で開けば全部見える）。
- 触ったファイルの印: 一覧は「触ったファイル（このセッションの最初の指紋から変わった物）」を先、「触っていないファイル（直した物の影響の可能性）」を後に並べる。触っていないファイルの根は消さない（名前を変えると別ファイルが赤になるため。触った分だけに絞る案は、その赤を隠すので採らない）。
- 初回は出さない案は採らない（最初の check が緑なら緑の 1 行は欲しい。赤が最初から居る所は 2 の基準指紋で「触っていない」と印が付く）。

### 2.6 届ける中身

1 回の出力（`additionalContext`。PostToolUse の `hookSpecificOutput`。artnudge と同じ形）:

```
[check] 型エラー 3（触ったファイル 2・ほか 1）・保留 2 → build/problems.md（最新 8 秒前）
  src/View.flix:84 Name 'foo' が未定義 → bin/fge explain-error --at src/View.flix:84
```

- 1 行目は件数と置き場。根が 3 つ以下なら根を 1 行ずつ（各 100 字まで・D の処方箋の頭だけ）足す。それ以上は 1 行目だけ。
- 緑: `[check] OK（裏で流した・N 秒前の指紋）` を、前に届けたのが赤か、まだ 1 度も届けていない時に 1 回だけ。緑のまま変わらなければ出さない。
- 同じ内容の判定は「出す 1 行目と根の行を結んだ文字列の hash」が前と同じか。時刻・「N 秒前」は hash に入れない。
- 文面は `bin/lint-rules/hooks.json` の `checkWatch.messages`（`red`・`green`・`hold`・`rootLine`）に置く。コードに文を書かない（artnudge と同じ。必須鍵が欠けたら名指しで止まる）。
- `build/problems.md`: D の描画（上限 2,500 字）の頭に `# 型検査（裏）<時刻> 指紋 <先頭 8 字>` を足した物。毎回上書き。

### 2.7 SessionEnd（`hook-check-watch --end`）

settings に `SessionStart`（`--start`）と `SessionEnd` を足し、`beat-<session>` を消す。他の beat が TTL 内に無ければ worker へ SIGTERM（子ごと止まる）。SessionEnd が来ない終わり方（`-p` の時間切れ）は 2.4 の idle・beat TTL・status の掃除が受ける。

### 2.8 手で打つ `bin/fge check` との関係（`go/internal/launcher/launcher.go` の `Check`）

流れ（QUIET=0 でも同じ。`FRESH=1` で従来どおり必ず流す）:

1. `result.json` が **fresh かつ流し終わっている**: java を起こさず、`build/check-watch/check.log` を `.test-logs/check.log` へ写し、その全文で `explain-error` の要約を出す（今と同じ画面）。頭に `[check] 裏の結果（N 秒前・指紋が同じ）` を 1 行。落ちた物は `keepFailedCheckLog` も同じに。
2. 裏が同じ指紋（`worker` が流し始めた sig が今と同じ）で流している最中: 終わりを待つ（上限 `waitMaxSec(120)`。超えたら 3 へ）。待っている間に java を足さない。
3. それ以外: `manual.mark` を置き（裏の check を止める）、今までどおり流す。終わったら印を消す。結果を `result.json` にも書く（次の裏が同じ指紋で二重に流れない）。
4. 終了コードは今と同じ（緑 0・赤 1）。

`hook-flix-work`（Stop）: `checkPkg` を呼ぶ前に、そのパッケージの `result.json` が fresh ならその code と出力を使う（java を起こさない）。自走の担当では Stop は最後にしか来ないので、最後の 1 回が速くなる。

### 2.9 重さの上限

- ゲーム（根）ごと worker 1 本・同時の裏の check はマシン全体で 1 本（`/tmp/fge-check-watch.lock`）。ベンチで 2 本並べても、裏が足す java は多くて +1（4 本ではなく、担当の今までの本数 + 1）。
- 担当の java の内訳（今）: 手の check・test・render・refactor の索引（`WarmIndex`）・heavy の枠は短い物 3 本まで。裏の check は heavy の**短い物の枠を取る**ので、`heavy` の上限 3 を超えない。空きが無い時は待たずに出直す（`--nowait`）ので、release・test・render の列を伸ばさない。
- 枠を取れない回数が続いたら（連続 6 回 = 1 分）、hook が `problems.md` に「裏の check は枠待ち」と書くだけで、届けは変えない。
- `heavy --nowait` は `go/internal/heavy` の変更（engine/ の拡張ではなく go の道具）。`Run` の枠の取り合いを 1 周して取れなければ 75 を返す。他の口は変えない。

## 3. 設定・規約

- `bin/lint-rules/hooks.json` に `checkWatch`（`note` に何を・なぜ）: `enabled`・`dirs`・`quietSec`・`holdSec`・`idleSec`・`beatTtlSec`・`maxLifeSec`・`waitMaxSec`・`hookBudgetMs`・`maxRootLines`・`messages`。鍵が欠けたら名指しで止まる（`rules.go` の `LoadGuardRules` の必須の検査に足す。古い hooks.json は動かさない。`SearchNudge` と同じ）。
- `go/internal/hooks/rules.go`: `CheckWatch *CheckWatch`。
- `go/cmd_hooks.go`: `register("hook-check-watch", …)`。`go/cmd_checkwatch.go`: `check-watch run|status|stop`（`status` は worker の pid・最後の sig・結果の時刻を 1 画面で。手で調べる口）。
- `agents-pack/settings.json` と `agents-pack/workspace/settings.json`: PostToolUse に `{"matcher": "Write|Edit|MultiEdit|Bash|Read|Grep", hooks: [hook-check-watch, timeout 10]}` を 1 つ・`SessionEnd` に `hook-check-watch --end`。`agents-pack/codex-hooks.json`（Codex）は PostToolUse の形が違うので今回は触らない（要確認の点に置く）。
- `agents-pack/manifest.json` に hook の一覧があれば同じ名前の行を足す（実装の担当が確認）。

## 4. api-lookup との重なりと実装の順番

`plans/api-lookup.md` の案 3 が `agents-pack/settings.json`・`agents-pack/workspace/settings.json`・`bin/lint-rules/hooks.json`・`go/internal/hooks/rules.go`・`go/cmd_hooks.go` を触る（PreToolUse の `hook-search-first` の matcher を `Read|Grep|Bash` へ・`apiFirst` の規約・`RunSearchFirst` の先頭）。この計画は同じファイルの**別の場所**を触る（PostToolUse に 1 項目・SessionEnd・`checkWatch` の規約・`CheckWatch` の欄・register の 1 行）。

| 共有のファイル | api-lookup | check-watch | 衝突 |
|---|---|---|---|
| `agents-pack/settings.json`（と workspace） | PreToolUse の matcher 1 行 | PostToolUse に 1 項目・`SessionEnd` を足す | 近いが別の行。JSON の配列の追加でマージの競合になりうる |
| `bin/lint-rules/hooks.json` | `apiFirst` を足す | `checkWatch` を足す | 末尾の追加どうし |
| `go/internal/hooks/rules.go` | `ApiFirst` の欄と検査 | `CheckWatch` の欄と検査 | 構造体の末尾・`LoadGuardRules` の検査 |
| `go/cmd_hooks.go` | `cmdHookSearchFirst`・`cmdHookReadGuard` が `CLAUDE_PROJECT_DIR` を渡す 2 か所（register は足さない） | register 1 行 | 隣り合わない（別の関数） |
| `go/internal/hooks/` の新ファイル | `apifirst.go` | `checkwatch.go` | 無し |
| `go/internal/launcher`・`heavy`・`checkwatch/` | 触らない | 触る | 無し |
| `hooks_test.go` の配りの検査 | matcher に Read が入ること | PostToolUse の項目があること | 同じテストの別の assert |

順番（java・go・make を回す担当は同時に 1 人。同じパッケージを 2 人に触らせない）:
1. **api-lookup を先に入れる**（案 1 → 2 → 3。小さく、settings の変更が 1 行）。
2. check-watch は、api-lookup が main に入ってから worktree を切る（`make worktree-seed`）。設定の足しは最後にまとめて 1 コミット（前の段は `go/internal/checkwatch`・`launcher`・`heavy` だけで、重ならない）。
3. api-lookup がまだ main に無い間に check-watch の前半（`checkwatch/` パッケージと `heavy --nowait`、`launcher` の分け）を作るのは構わない（重ならない）。settings・`rules.go`・`cmd_hooks.go` の段（§6 の段 5 以降）は api-lookup の後。

## 5. 実装の段（担当を段ごとに替える・各段の終わりに `plans/check-watch.notes.md` へ数行）

1. 前提を確かめる（読むだけ）: D（check-fix-hints）が main にあり `explain-error --json` の形が決まっていること。`launcher.Check` を `CheckInto` へ分けられること。**素の check の 1 回の秒数**（ゲームの根 3 つで測る）。
2. `go/internal/checkwatch/fingerprint.go` と `state.go`（指紋・result・delivered の読み書き・原子的な書き込み）＋テスト。
3. `launcher` の分け（`CheckInto`・手の check の「裏の結果を使う」§2.8）＋`heavy --nowait`＋テスト。
4. worker（`worker.go`・`cmd_checkwatch.go`）＋テスト。
5. hook（`hooks/checkwatch.go`）・規約・設定の配り・SessionEnd・`flixwork.go` の結果の再利用＋テスト（api-lookup の後）。
6. 絵に関わらない（画素の差は出ない）。ゲームで 1 本、手で書き込んで動きを見る（スモーク）。

## 6. テスト（go のテスト）

`go/internal/checkwatch/`（偽の根を `t.TempDir()` に作る・偽の check のスクリプトを差し込む口を `Options.CheckCmd` に持たせる）:
- 指紋: mtime だけ変わって中身が同じなら変化なし。1 文字変えると変化。`build/` 以下は見ない。新規ファイルと消えたファイルが変化。
- 状態: result の原子的な書き込み（途中で読んでも壊れない）。古い sig の結果は fresh でない。
- 保留: 未定義の鍵が `firstSeen` から 45 秒未満は出ず、以上で出る。構文エラーはすぐ出る。消えた鍵は捨て、残った鍵は時刻を引き継ぐ。
- 一覧: 触ったファイルが先・触っていないファイルに印。根が 3 つ以下で根の行が付く・それ以上は 1 行だけ。
- worker: 静かになって 5 秒（時計を差し替える）まで流さない。流している間に指紋が変わると結果を捨てて流し直す。`worker.pid` を `O_EXCL` で取り、2 本目は負けて終わる。死んだ pid の pid ファイルは奪える。idle・beat TTL・maxLife・根が消えた時に終わる。SIGTERM で子が止まる。`manual.mark` で子が止まる。
- マシン全体の鍵: 2 本目の worker は枠が無く出直す。`heavy --nowait` が枠なしで 75 を返す（`go/internal/heavy` のテスト）。

`go/internal/hooks/checkwatch_test.go`（`artnudge_test.go` の作りに合わせる）:
- 基準の指紋は SessionStart で取り、最初の呼びが .flix の書き込みでも変化として worker を起こす（基準なしの時の代替も）。基準と同じ間は何も出さない。
- .flix が変わると worker を起こす（起こす口を差し替えて数える。2 回呼んでも 1 回）。変わらなければ起こさない。
- fresh でない結果は出さない。fresh で赤は 1 行（と根の行）を出し、同じ結果の 2 回目は出さない。件数が変わった時だけ出す。緑は赤の後・最初だけ 1 回出し、緑のまま変わらなければ出さない。
- `agent_id` が違えば別に数える（主担当へ出た後でサブエージェントにも出る）。
- 対象外の tool では何も出さない。規約が無い・`enabled` false・`FGE_CHECK_WATCH=0` では何も出さず 0 を返す。
- hook 1 回が予算（`hookBudgetMs`）内（200 ファイルの偽の根）。
- 設定の配り: `agents-pack/settings.json` に PostToolUse の `hook-check-watch` と SessionEnd がある（既存の配りの検査へ足す）。

`go/internal/launcher/launcher_test.go`:
- 裏の結果が fresh なら check のスクリプトを起こさずに同じ要約を出し、`.test-logs/check.log` へ全文が写る（偽の `bin/flix` が呼ばれた回数を数える）。
- 裏が同じ sig で流している最中は待ち、java を足さない。`FRESH=1` は必ず流す。流す時は `manual.mark` を置き、終わったら消す。終了コードは今と同じ。
- `flixwork_test`: fresh な結果があれば `checkPkg` を呼ばずに差し戻しの判定をする。

## 7. 測り方（次のスパイク。比べ相手: B 19.6 分・応答 65、C2 16.1 分・応答 64）

記録の道具の呼びを時系列に並べて数える（`s1break.py` の流儀）:
- 手で打った `bin/fge check` の応答数（目標: 1 回目の S1 の 12 から半減以下）。
- `check.log`・`problems.md` を自分で読みに行った回と字数（`--at` は数えない）。
- 最初の `[check] OK` までの分・応答（`firstgreen.py` が 裏の緑の行も拾うよう、`[check] OK（裏で` を字に足す）。
- 新しく見る物: 書き込みから 1 行が届くまでの秒（`result.endedAt` と届けた時刻）・裏の check の回数・捨てた回数（古い結果）・保留で隠した件数・同時の java の最大本数（`heavy --status` を 30 秒おきに記録）・worker が終わらず残った数（測り終わりの `pgrep`）。
- 悪化の見張り: 届けた 1 行の後の「同じ誤りを全ファイルへ写した数」（根の同じ位置が複数ファイルに出た回数）・手の check が裏の結果で返った割合。
- 戻す基準: 最初の `[check] OK` までが B・C2 より 2 分以上遅い、または同時の java が 4 本を超えた、または孤児 worker が残ったら `enabled: false` で戻す。

## 8. 決めきれなかった点（人・次の段で決める）

1. **1 回の check の秒数**が未測定。短ければ（10 秒未満）静かになるのを待たず保存のたびに流す手もある。長ければ（60 秒超）途中で止めて流し直す案を足す。段 1 で測る。
2. **lint**（元の案の「lint 2」）。D は check の要約だけ。lint を同じ裏に載せるかは、lint が java を要するか（`go/internal/launcher/flixlint.go`）で変わる。go だけで速ければ worker が check の後に続けて流し 1 行目に足す（今回は check だけで作り、lint は段 6 のあとに足す）。
3. **Codex の hooks**（`agents-pack/codex-hooks.json`）へ配るか。PostToolUse の形が違うので今回は外す。
4. **担当ごとに数える**（主担当とサブエージェントの両方へ届ける）か、根ごとに 1 回か。二重の知らせの小さい害と、届かない害を比べて前者にした。測りで二重が邪魔なら根ごとへ変える。
5. 保留の `holdSec` 45 秒は勘。実測の「未定義の根が消えるまでの秒」の分布で決め直す。
6. `payload` に `agent_id` が入るかは未確認（実装の段 1 で実際の payload を 1 回記録して確かめる。無ければ `transcript_path` の違いで担当を分ける。`agentTranscript` と同じ）。
7. D の `--json` の code が flixlint の表に足されること（check-fix-hints §の別リポの変更。人の承認待ち）に依存する。縮小版（code が `check.error` 1 本）なら保留の判定を `msg` の文字列（「未定義」）で行う。

## 9. engine/ の拡張

要らない（go の道具・lint-rules・agents-pack の設定だけ）。要相談の物は無い。ただし `heavy --nowait`（go/internal/heavy）と launcher の分けは、全担当が使う道具の挙動に触れるので、実装の前に人へ 1 言通す。
