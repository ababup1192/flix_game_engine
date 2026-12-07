# check-watch 第 2 版: 小さい形（check を促す 1 行 + 結果の使い回し）。裏の worker は効かなかった時だけ

第 1 版（裏で流す worker 案）は `plans/check-watch.v1.md` に残す。レビュー 1（62 点）の勧めどおり、java を 1 本も増やさない段 A・B から入る。
機能は道具の出力で届ける（`agents-pack/AGENTS.core.md` には書き足さない）。engine の .flix・engine/ は触らない。要相談の物は無い。

## 0. 決めた形

| 段 | 中身 | java |
|---|---|---|
| A | PostToolUse で fingerprint を見て、最後の check から .flix が 2 ファイル以上変わった・または変わって 3 分たったら、次の道具の結果に 1 行 | 0 |
| B | 手の `bin/fge check` と Stop・SubagentStop の `hook-flix-work` が、fingerprint が同じなら前の結果を使い回す | 0（流す回が減る） |
| A'（A が従われない時） | 段の上げ方（§4）: 文を強める → 同じ変更量で 1 回だけ PreToolUse で止める → Stop の型検査を実測で見直す | 0 |
| C（A・B で足りない時だけ） | 裏の worker。まず Claude Code の hook の `async: true` が使えるかを確かめる（§5） | 1 |

## 1. 事実と目標の置き直し

- 手で打つ check は 1 回 3〜10 秒・出力 100〜1,150 字で安い（D1）。効き目の差は「打つか打たないか」。
- D1（1 モジュールごとに check）は 25 分で全体の緑に届かなかった。D2（書き切ってから check）は 145 → 117 → 5 → OK の 4 回・約 1.5 分で緑。
  **つまり「頻繁に打たせる」ことは良いと決まっていない**（D の要約が付いた今、D2 は連鎖が大きくても 4 回で潰せた）。
- 目標（人の置き直し）: 「D2 型（書き切るまで打たない）の担当で、最初の緑までの分と連鎖の大きさが D1 並みになるか」。
  **ただし D1 は遅かったので、D1 に寄せて遅くなるなら失敗**。判定は §6 で「D1 より速く、D2 以下の連鎖」の両方を見る。
  この食い違い（D1 並みに寄せたいのに D1 が遅い）が残るので、段 A の閾値（N=2 ファイル・M=3 分）は規約の値にして、悪化したら上げる（§6 の戻し方）。
- 段 A が目指すのは「打たせる回数を増やす」ではなく、「大崩れ（連鎖 900 件級）と、1 度も打たない回を防ぐ」。

## 2. 段 A: check を促す 1 行（`go/internal/hooks/checknudge.go`・新。`bin/fge hook-check-nudge`）

作りは `artnudge.go`・`searchnudge.go` と同じ（PostToolUse・additionalContext・止めない・いつも 0・state は `<根>/build/check-nudge/`）。

### 2.1 fingerprint（`go/internal/checkfp/`・新・標準ライブラリだけ）

- 見る物: 規約 `checkNudge.dirs`（既定 `src`・`test`・`lib`）の `*.flix` と根の `flix.toml`。`build/`・`.git`・`.test-logs` は見ない。
- 要素は path → {mtimeNs, size, hash}。前回の fingerprint を渡すと mtime・size が同じ物は hash を使い回し、変わった物だけ sha1 を取る（中身が同じ置換を「変化なし」にする）。
- `Sig()`・`Diff(prev) []string`。パッケージ（根の下の別の flix.toml）の扱いは §3。200 ファイルの stat で数 ms。

### 2.2 いつ出すか

state（担当ごと = `nudgeMark` と同じ鍵: session_id・agent_id・transcript_path。`searchnudge.go` が既に `agent_id` を使っているのでその関数を再利用する）:
`lastCheck`（最後に check を流した時の fingerprint）、`divergedSince`（lastCheck から変わり始めた時刻）、`nudgedAt`・`nudgedCount`（最後に出した時の変わった数）。

1. 呼びごとに今の fingerprint を作り、`lastCheck` との差 N 個（変わった・増えた・消えた .flix）を数える。
2. `lastCheck` は: 手の `bin/fge check` が終わった時に fingerprint を書く（§3 の結果の記録と同じ物。**誰が打っても根ごとに 1 つ**。サブエージェントが打った check で主担当の差も減る）。
3. **基準**: 最初の check が無い時の `lastCheck` は SessionStart の fingerprint（`hook-check-nudge --start`）。SessionStart は `compact`・`resume`・`clear` でも同じ session_id で来る。**その担当の基準が既にあれば取り直さない**（取り直すと直前の書き込みを見落とす）。SessionStart が来ない・基準が無い時だけ最初の呼びで取り、その呼びが .flix への Write|Edit なら（`EditedPaths`）その 1 ファイルを変化に数える。
   WhyNot: artnudge のように「最初の呼びは指紋を取るだけ」にしない。最初の呼びが書き込みそのものだと基準に入って一度も出ない。
4. 出す条件: `N >= minFiles(2)`、または `N >= 1` かつ `now - divergedSince >= minAgeSec(180)`。
5. 同じ fingerprint では 2 度出さない（`nudgedSig`）。さらに連打を避けるため、前に出してから `minGapSec(120)` 以内、または前に出した時より変わった数が 2 以上増えていない時は出さない（書き続ける最中に毎回出ない）。
6. 出したら `nudgedAt`・`nudgedCount`・`nudgedSig` を書く。check が流れて `lastCheck` が進んだら `divergedSince`・`nudgedCount` を消す。

文（`bin/lint-rules/hooks.json` の `checkNudge.messages`。コードに文を書かない）:

```
[check] 前の check から .flix が 3 ファイル変わった（最後の check は 6 分前）→ bin/fge check（3〜10 秒・要約が 2,500 字以内で出る）
```

- 2 回目以降（`nudgedCount >= 1` で従われていない）は文を変える: 「[check] .flix が 6 ファイル変わったまま check していない（前の知らせから 2 回目）→ …」。同じ文を繰り返さない。
- 書きかけの赤を**届けない**（段 A は件数・中身を出さない）ので、サブエージェントの書きかけの赤が主担当へ届く害・未定義の保留（第 1 版の 45 秒）の論点は消える。
- サブエージェントの扱い: 差は「その担当の前の hook の呼びから今の呼びまで」に変わった .flix で数える（担当ごとの `lastSeen` を持つ）。他の担当が書いた分が混ざる誤差はあるが、主担当が Agent の完了待ちの間は呼びが無く、実害は小さい（§6 で「別の担当の書き込みを数えた回」を見る）。

hook 1 回の予算は 50ms（200 ファイルの偽の根で測る）。matcher は `Write|Edit|MultiEdit|Bash`（artnudge と同じ。Bash の python・perl 置換も指紋で拾う）。

### 2.3 規約・配り

- `bin/lint-rules/hooks.json` に `checkNudge`（`note` に何を・なぜ）: `enabled`・`dirs`・`minFiles`・`minAgeSec`・`minGapSec`・`stateDir`・`messages`。`rules.go` に `CheckNudge *CheckNudge`（古い hooks.json は動かさない）。`FGE_CHECK_NUDGE=0` でも止まる。
- `go/cmd_hooks.go` に register 1 行。`agents-pack/settings.json` と `agents-pack/workspace/settings.json`: PostToolUse に 1 項目（timeout 10）・SessionStart に `hook-check-nudge --start` を 1 つ。`agents-pack/codex-hooks.json` は形が違うので触らない。manifest.json は hook を 1 行ずつ持たない（ファイル単位で配る）ので触らない。
- Windows でも動く（外部プロセスを起こさない・ファイルの読み書きだけ）。

## 3. 段 B: 結果の使い回し（`go/internal/launcher/launcher.go` の `Check`・`hooks/flixwork.go`）

**食い違いの解き方（レビュー 2-5）**: 結果の記録は「check を流した場所」ごと。

- 置き場: `<根>/build/check-nudge/results/<flix.toml のある dir を根から見た相対パスのハッシュ>.json`。中身 `{dir, sig, code, at, summary（描画した要約）}`。
- 手の check（`launcher.Check` は `l.Root`）は dir = 根。`hook-flix-work` の `checkPkg` は `CheckDir(root, pkg)` の dir。**dir が一致する記録だけ使う**（根 ≠ パッケージなら別の記録）。
- sig はその dir の下の .flix（その dir の flix.toml より下で、別の flix.toml を持つ子 dir は除く）と flix.toml の fingerprint。`bin/flix` 自体の版（`flix.jar` の size・mtime）も sig に入れる（依存・コンパイラが変わったら使い回さない）。

### 3.1 手の check

1. 今の dir の sig が記録と同じなら、java を起こさず、頭に 1 行 `[check] fingerprint が前と同じ（N 秒前の結果を返す・流し直すなら FRESH=1）` を付けて記録の `summary` を出す。`.test-logs/check.log` は触らない（前の全文がそのまま残っているため。ただし記録の `at` より check.log が新しい別の check で上書きされていたら使い回さない = check.log の mtime が記録の `at` 以前の時だけ）。QUIET=0 は全文が要るので check.log を出す（同じ条件）。終了コードは記録の `code`。
2. 同じでなければ今までどおり流し、終わったら記録を書く。落ちた時の `keepFailedCheckLog` は今のまま。
3. 流したら `lastCheck`（§2.2）を進める。**使い回した時も `lastCheck` を今の sig に進める**（check を打ったことに変わりはなく、打って同じ結果が返った）。

WhyNot: 裏の check の結果を作らない（第 1 版）。手の check が安いので、使い回しは「同じ fingerprint で 2 度流さない」だけで足りる。

### 3.2 Stop・SubagentStop（`hook-flix-work`）

今の `hook-flix-work` は diff の署名（`pkgDiffSignature`・`stop-hash`）が前回の検査と同じなら省く。この署名は git の diff 基準で、手の check の結果とは別の記録。
変えるのは `checkPkg` の前の 1 手だけ: そのパッケージの dir の記録が今の sig と同じなら、`checkPkg`（java）を呼ばずに記録の `code`・出力で判定する（赤なら今までどおり exit 2 で差し戻す）。手の check を先に打っていれば Stop で java が走らない。
差し戻しの文は今は `FirstErrorBlock`＋`Prescribe`（D 以前の物）。**記録の `summary`（D の要約）があればそれを使う**（担当に同じ形で見える）。無ければ今のまま。

テスト: 根 = パッケージで使い回す・根 ≠ パッケージで使い回さない（レビュー 5）。

## 4. 段 A が従われなかった時の次の手（測りの判定と合わせる）

事実: 同じ「1 行で案内する」作りの `hook-art-nudge` は、絵を受け持ったサブエージェントに 6〜10 回届いたが `rounds snap` は 0 回で従われなかった。段 A も同じ運命がありうる。

### 4.1 従われたかの測り（記録の道具の呼びを時系列で数える。`s1break.py` の流儀）

- 届いた 1 行の数（`build/check-nudge/log` へ 1 行ずつ残す。artnudge の log と同じ）と、**届いてから 3 応答以内に `bin/fge check` が打たれた率**（従った率）。
- 従った率が 50% 未満の回が 2 本中 2 本、かつ D2 型（最初の check まで 10 応答以上）が残るなら「無視された」と判定し、4.2 へ。

### 4.2 上げ方（1 つずつ・各段で 2 本測る）

1. **文を変える**（コードはほぼ無し）: 件数に加え、**最後の check の赤の根の数**（記録の `summary` の頭）を 1 行に足し、行動を「いま打つと連鎖 N を確かめられる」にする。artnudge が従われなかった理由（次の 1 手が重い・見本を作る手間）と違い、check は 1 コマンド 3〜10 秒なので、まず文だけで足りるかを見る。
2. **PreToolUse で 1 回だけ止める**（`searchfirst.go` の作り: 止め、理由に答えを載せ、「同じ呼びをもう一度流せば通る」・印は transcript）: .flix への Write|Edit で、変更量が大きい（`N >= forceFiles(6)` または `divergedSince` から `forceAgeSec(600)` 以上）時だけ、**答えを理由に載せて止める** — 理由は「bin/fge check を打ってから続ける」ではなく、**止めた場でその check の結果（記録の使い回し。無ければ hook が流さず「打ってください」だけ）**。java を hook で起こさないので、止めの理由は結果を持たず指示だけになる点が弱い（hook が java を起こして待つ案は、PreToolUse が書き込みを待たせるので採らない）。止めるのは同じ fingerprint で最大 1 回。
3. **Stop・SubagentStop の見直し**:
   - 今の Stop（`hook-flix-work`）は、触った .flix のあるパッケージで diff が前回の検査と違えば**自分で java を起こして型検査し、赤なら差し戻す**。つまり「.flix が変わってから check していなければ止める」の**赤の側は既に Stop にある**（自走の担当では Stop が最後にしか来ないので遅い、が欠点）。
   - 重なり: 新しく「check していなければ止める」を Stop に足すと、今の型検査と二重になる。足さない。代わりに段 B（§3.2）で、手の check を先に打っていれば Stop の java を省く。打っていなければ Stop が今までどおり検査する（= 打たない担当は最後に 1 回まとめて赤を受ける。D2 型の動き）。
   - **サブエージェント向けの変更**: SubagentStop は同じ `hook-flix-work` が流れる。サブエージェントが .flix を触って終わる時、赤なら差し戻しで直させる（今もそう）。段 A の知らせは主担当・サブエージェントごとに数えるので、サブエージェントが従わなくても SubagentStop が最後に受ける。
   - 変えるなら 1 点だけ: Stop の差し戻しの文に「書き切る前に check を打てば連鎖が小さい」を足す（効きは測りで見る）。足すかは 4.2-1 の結果の後。
4. それでも D2 型が残り、最初の緑までの分が悪化していれば 段 C（§5）。**D2 が 1.5 分で緑に届く事実があるので、「D2 型が残る」だけでは段を上げない**（4.3 の判定）。

### 4.3 判定（人へ上げる点）

| 結果 | 次 |
|---|---|
| 段 A で D2 型の最初の緑までが D2 以下、連鎖の最大が D1〜D2 の間 | 採用・閾値を維持 |
| 従われず（従った率 < 50%）・分も連鎖も D2 と同じ | A は害が無いので残す（hook は 50ms・出力 1 行）。4.2 は上げない（D2 が既に速いため）。**無理に打たせない** |
| 従われ、D1 のように遅くなった（最初の緑が D2 の 2 倍以上） | 閾値を上げる（`minFiles` 6・`minAgeSec` 600）か A を外す |
| 連鎖が 300 件を超える大崩れが残る | 4.2-2 → 段 C |

## 5. 段 C: 裏の check（A・B が効かず、大崩れが残った時だけ）

この版では実装しない。確かめる 1 点だけを書く: **Claude Code の hook の `async: true`**（hook を裏で流し、結果を次の回に渡す口。第 1 版の detach・pid・idle 終了・SessionEnd の片付けを自前で持たずに済む。**使えるか未確認**）。

確かめ方（段 C へ進むと決めた時の最初の段。読むだけではなく、人が承認した 1 回の実験）:
1. 試験用の settings の PostToolUse に `{"type":"command","command":"sleep 5; echo '{...additionalContext...}'","async":true}` を置く。
2. 見る物: ① 呼びが 5 秒待たされないか ② 結果が次の呼びの文脈に入るか（入る・入らない・次のターンまで来ない）③ `async` で起こした子がセッション終了で孤児になるか ④ サブエージェントの中でも走るか。
3. 使えれば: async の hook が `bin/fge heavy --short bin/fge check`（段 B の記録に書く）を流す。使えなければ第 1 版の worker（`check-watch.v1.md`）。
4. 第 1 版の食い違いは、段 C に進む時に直す: `--bg`・`CheckInto`・`heavy --nowait` の 3 つが別の物を指していた（内部の口 `check-watch exec-check` 1 つにそろえる）・heavy の委ね先（`delegate.go`・`Revision`）が `--nowait` を知らない版では終了コード 2 を返す（2 と 75 を分ける・`FGE_HEAVY_NO_DELEGATE` でテスト）・heavy の鍵と独自の鍵の二重（heavy の枠だけにする）・孤児の鍵は owner（pid + 起動時刻）を書いて奪う・Windows は何もしない・`beat` は `heartbeat` に改名・サブエージェントの書きかけの赤は「書いた担当に先に・主担当には SubagentStop の後にまとめて」・1 行目は件数でなく「根の集合が変わった時」・use 漏れは保留せず出す（保留は未定義の名前・型だけ）。
5. 段 A・B だけで足りれば、`heartbeat`・worker・SessionEnd の論点は出ない。

## 6. テスト（go のテスト）と測り

### テスト

`go/internal/checkfp/`: mtime だけ変わって中身が同じなら変化なし・1 文字で変化・`build/` 以下は見ない・新規と削除が変化・別の flix.toml を持つ子 dir を親の sig に入れない・flix.jar の版が sig に入る。
`go/internal/hooks/checknudge_test.go`（`artnudge_test.go` の作りに合わせる）:
- SessionStart の基準を取る。`compact`・`resume`・`clear` の SessionStart では取り直さない（基準が残る）。
- 最初の呼びが .flix の Write|Edit でも基準へ入れず変化に数える（SessionStart が無い時）。
- 変更 1 つ・3 分未満は出ない。2 つで出る。1 つで 3 分で出る（時計を差し替える）。同じ fingerprint では 2 度出ない。`minGapSec` 以内・変わった数が増えていなければ出ない。従われない 2 回目は別の文。
- check が打たれて `lastCheck` が進んだら出ない・また変わると出る。
- `agent_id` が違えば別に数える。他の担当が書いた分が混ざる時の挙動（誤差の範囲）を固定する。
- 対象外の tool・規約が無い・`enabled` false・`FGE_CHECK_NUDGE=0` は何も出さず 0。hook 1 回が予算内（200 ファイル）。
- 配りの検査: 2 つの settings に PostToolUse と SessionStart の項目。
`go/internal/launcher`: sig が同じなら偽の `bin/flix` を呼ばずに同じ要約・終了コード。`FRESH=1` は流す。check.log が記録より新しい時は使い回さない。使い回しでも `lastCheck` が進む。流した時に記録が書かれる。
`hooks/flixwork_test.go`: 記録が同じなら `checkPkg` を呼ばず判定する。**根 ≠ パッケージ（dir が違う）では使い回さない**。赤の差し戻しは記録の summary を使う。無ければ今の文。

### 測り（比べ相手: D1 = 自分で打つ型、D2 = 打たない型。各 2 本。C1・C2 が割れたので 1 本で決めない）

- 最初の緑までの分・応答（D2 型の担当で D1 より速く、D2 以下か）。
- 連鎖の最大件数（`bin/fge check` の NG 件数の最大）・手の check の回数・check.log を自分で読みに行った回。
- 段 A: 届いた回数・**従った率（届いて 3 応答以内に check）**・届いた 1 行のうち「直前に check 済みだった」誤報・別の担当の書き込みを数えた誤報の割合。
- 段 B: 使い回しで java を省いた回数・Stop で java を省いた回数（Stop の所要秒の前後比）。
- 1 回の道具の呼びで足される時間（PostToolUse には既に 3〜4 本の hook が並ぶので、プロセス 1 本の起動を含めて測る）。
- 戻す基準: 最初の緑までが D2 の 2 倍以上（D1 型へ寄って遅くなった）・誤報が届けた数の 2 割超・hook 1 回が 100ms 超なら閾値を上げるか `enabled: false`。

## 7. api-lookup（第 3 版・88 点）との重なりと順番

api-lookup 第 3 版が触る所: `agents-pack/settings.json`・`workspace/settings.json` の PreToolUse の `hook-search-first` の matcher 1 行（`Read|Grep|Bash`）・`bin/lint-rules/hooks.json` の `apiFirst`・`rules.go` の `ApiFirst` の欄と検査・`go/cmd_hooks.go` は register を増やさず `cmdHookSearchFirst`・`cmdHookReadGuard` が `CLAUDE_PROJECT_DIR` を渡す 2 か所・新パッケージ `go/internal/apidigest`。

| 共有 | api-lookup | check-watch 第 2 版 | 衝突 |
|---|---|---|---|
| settings 2 つ | PreToolUse の matcher 1 行 | PostToolUse に 1 項目・SessionStart に 1 項目（SessionEnd は無くなった） | 別の節。JSON の配列の追加でマージが出る程度 |
| `hooks.json` | `apiFirst` | `checkNudge` | 末尾の追加どうし |
| `rules.go` | `ApiFirst` | `CheckNudge` | 構造体の末尾・検査 |
| `cmd_hooks.go` | 既存の 2 関数の中 | register 1 行を足す | 隣り合わない |
| 新パッケージ・新ファイル | `apidigest`・`apifirst.go` | `checkfp`・`checknudge.go` | 無し |
| `launcher`・`flixwork.go` | 触らない | 触る | 無し |
| 配りの検査（`hooks_test.go`） | matcher に Read | PostToolUse・SessionStart の項目 | 同じテストの別の assert |

順番（go を回す担当は同時に 1 人）: ①`checkfp`・`launcher`・`flixwork.go`（段 B）と `checknudge.go` の本体は api-lookup と重ならないので先に作ってよい。②settings・`hooks.json`・`rules.go`・`cmd_hooks.go` の段は **api-lookup が main に入ってから**（1 コミットにまとめる）。

## 8. 実装の段（担当を段ごとに替える・各段の終わりに `plans/check-watch.notes.md` へ数行）

1. 確かめる（読むだけ）: D が main にあり `explain-error` の要約が取れること・`Launcher.Check` へ記録を書く口を足せること・SessionStart の payload に `source`（startup・resume・compact・clear）が入るか実物を 1 回記録する。
2. `checkfp` ＋ `launcher` の記録と使い回し（段 B の手の check）＋テスト。
3. `hook-flix-work` の使い回し＋テスト。
4. `checknudge.go`・規約・register（settings は api-lookup の後）＋テスト。
5. ゲーム 1 本で書き込み（Write・python 置換）を手で試すスモーク。絵には関わらない（画素の差は出ない）。
6. D2 型の担当 2 本を流して §6 の測り → §4.3 の判定。

## 9. 決めきれなかった点

1. **目標の食い違い**: D1 並みを目指すのに D1 が遅い。閾値（2 ファイル・3 分）は人の指定だが、§1 のとおり悪化したら上げる前提にしている。
2. SessionStart の `source` が使えるか（実物で確認）。使えれば `startup` の時だけ基準を取り、他は取り直さない判定が単純になる。
3. 段 A の「差」を担当ごとに数える誤差（別の担当が書いた分）は測りで見る。
4. lint を載せるか（`launcher/flixlint.go`）は段 B の後。
5. 段 C の `async: true` は未確認。
