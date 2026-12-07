# check-watch 第 3 版: 閾値で 1 回だけ同期の check を流して答えを載せる + 結果の使い回し。裏の worker は効かなかった時だけ

第 3 版の確定（レビュー 3・86 点）: ①鍵は `launcher.Check` だけが取り hook は持たない・手の check が取れなければ待って記録を使い回す ②時間切れは heavy へ SIGTERM（2 秒後も残れば SIGKILL）・枠に空きが無ければ待たずに 1 行 ③根が未定義の名前・型だけなら「まだ書いていない名前なら続けてよい」 ④lib/cache は辿らない・state を担当ごと／dir ごとに分けた・§4.3 は「2 本とも」。

第 3 版の変更（レビュー 2・79 点）: ①段 A の出し方を「指示の 1 行」から「閾値に届いた時に hook の中で check を 1 回同期で流し、要約の頭を載せる」へ（art-nudge が 6〜10 回届いて 0 回従われた事実から、答えを渡す形に統一。文を変えるだけの案・答えなしで止める案は外した）②段 B の記録の sig に lib/・layers の symlink・その dir の flix.jar を足し、Stop で使い回した時も stop-hash を更新 ③差の数え方を「根（dir）ごとの最後の check との差」1 つに ④判定は同じ build で段 A を切った D2 の 2 本だけと比べ、時間はセッションの始めから ⑤PreToolUse で止める段は api-lookup が main に入った後。第 2 版は check-watch.v2.md。

第 1 版（裏で流す worker 案）は `plans/check-watch.v1.md` に残す。レビュー 1（62 点）の勧めどおり、java を 1 本も増やさない段 A・B から入る。
機能は道具の出力で届ける（`agents-pack/AGENTS.core.md` には書き足さない）。engine の .flix・engine/ は触らない。要相談の物は無い。

## 0. 決めた形

| 段 | 中身 | java |
|---|---|---|
| A | PostToolUse で fingerprint を見て、最後の check から .flix が 2 ファイル以上変わった・または変わって 3 分たったら、**その呼びの中で check を 1 回だけ同期で流し**（3〜10 秒・最大 20 秒）、要約の頭（根の数と最初の根 1〜2 行）を次の道具の結果に載せる | 1 本（手の check と同じ重さ・同じ fingerprint で 1 回） |
| B | 手の `bin/fge check` と Stop・SubagentStop の `hook-flix-work` が、fingerprint が同じなら前の結果を使い回す | 0（流す回が減る） |
| A'（A の後も大崩れが残る時） | PreToolUse で、記録の答えを載せて 1 回だけ止める（§4。api-lookup が main に入った後）。Stop の型検査は二重にしない | 0 |
| C（A・B で足りない時だけ） | 裏の worker。まず Claude Code の hook の `async: true` が使えるかを確かめる（§5） | 1 |

## 1. 事実と目標の置き直し

- 手で打つ check は 1 回 3〜10 秒・出力 100〜1,150 字で安い（D1）。効き目の差は「打つか打たないか」。
- D1（1 モジュールごとに check）は 25 分で全体の緑に届かなかった。D2（書き切ってから check）は 145 → 117 → 5 → OK の 4 回・約 1.5 分で緑。
  **つまり「頻繁に打たせる」ことは良いと決まっていない**（D の要約が付いた今、D2 は連鎖が大きくても 4 回で潰せた）。
- 目標: 段 A を入れた D2 型の担当が、**同じ build で段 A を切った D2 型の対照**より、最初の緑までの分（セッションの始めから）と連鎖の最大で良いか（§4.3）。D1 とは build が違い遅かったので、比べ相手にしない。D1 型へ寄って遅くなるなら失敗。
  閾値（N=2 ファイル・M=3 分）は規約の値にして、悪化したら上げる（§6 の戻し方）。
- 段 A が目指すのは「打たせる回数を増やす」ではなく、「大崩れ（連鎖 900 件級）と、1 度も打たない回を防ぐ」。

## 2. 段 A: 閾値で同期の check を 1 回流し、答えの頭を載せる（`go/internal/hooks/checknudge.go`・新。`bin/fge hook-check-nudge`）

作りは `artnudge.go`・`searchnudge.go` と同じ（PostToolUse・additionalContext・止めない・いつも 0・state は `<根>/build/check-nudge/`）。

### 2.1 fingerprint（`go/internal/checkfp/`・新・標準ライブラリだけ）

- 見る物: 規約 `checkNudge.dirs`（既定 `src`・`test`・`lib`）の `*.flix` と根の `flix.toml`。`build/`・`.git`・`.test-logs` は見ない。
- 要素は path → {mtimeNs, size, hash}。前回の fingerprint を渡すと mtime・size が同じ物は hash を使い回し、変わった物だけ sha1 を取る（中身が同じ置換を「変化なし」にする）。
- `Sig()`・`Diff(prev) []string`。パッケージ（根の下の別の flix.toml）の扱いは §3。200 ファイルの stat で数 ms。

### 2.2 いつ流すか

数え方は 1 つ: **N = その dir（`CheckDir`。ゲームは根・別 flix.toml のパッケージはそのフォルダ）の今の fingerprint と、その dir の記録（§3）の fingerprint との差**（変わった・増えた・消えた .flix の数）。誰が打った check でも記録が進むので差が減る。担当ごとの `lastSeen` は持たない。
state は 2 つのファイルに分けて、どちらの物かを固定する:
- `build/check-nudge/state-<担当の hash>.json`（**担当ごと** = `nudgeMark` の鍵 session_id・agent_id・transcript_path。`searchnudge.go` の関数を共有へ出して再利用する）: 基準の fingerprint（SessionStart）。
- `build/check-nudge/dir-<dir の hash>.json`（**dir ごとで担当をまたぐ**）: `divergedSince`（記録から変わり始めた時刻）・`ranAt`・`ranCount`・`ranSig`（最後に流した時の時刻・N・fingerprint）。

1. 呼びごとに今の fingerprint を作り N を数える（記録が無い dir は SessionStart の基準を記録の代わりにする）。
2. **基準**: SessionStart で `hook-check-nudge --start`。`compact`・`resume`・`clear` でも同じ session_id で来るので、**その担当の基準が既にあれば取り直さない**。SessionStart が来ない時だけ最初の呼びで取り、その呼びが .flix への Write|Edit なら（`EditedPaths`）その 1 ファイルを変化に数える。
   WhyNot: artnudge のように「最初の呼びは指紋を取るだけ」にしない。最初の呼びが書き込みそのものだと基準に入って一度も流れない。
3. 流す条件: `N >= minFiles(2)`、または `N >= 1` かつ `now - divergedSince >= minAgeSec(180)`。
4. 同じ fingerprint では 2 度流さない（`ranSig`）。前に流してから `minGapSec(120)` 以内、または前に流した時より N が 2 以上増えていない時は流さない（書き続ける最中に毎回流れない）。
5. **流す担当は呼びの持ち主 1 人**: `ranSig` は担当をまたぐので、サブエージェントの書き込みの途中で主担当の呼びが同じ fingerprint を流す、あるいは逆、は起きない（先に呼んだ担当が流して答えを受け取る。他の担当は同じ fingerprint では出ない）。書いた担当に先に届く（その呼びが先に来るため）。主担当が他人の書きかけを直しに行く害は、記録の使い回しで次の手の check が速いことと、§6 の「別の担当の書き込みを数えた回」で見る。

### 2.2.1 同期の check（hook の中で流す）

- 流し方: hook は、流す前に **`heavy --status --json` で短い物の枠の空きを見る**。空きが無ければ（長い物が枠を埋めている等）待たずに、すぐ時間切れと同じ 1 行だけ出して `ranSig` を書く（20 秒を空費しない。`--nowait` は足さないので heavy の委ね先の版の問題も出ない。見た後に競り負けて待つことはあるが上限 20 秒に収まる）。空いていれば hook が自分（`bin/fge`）を `heavy --short <self> check` で起こし、標準出力を取る。
- **鍵は `launcher.Check` だけが取る**（`build/check-nudge/sync.lock`・`O_EXCL`・中身は pid + 起動時刻・死んだ持ち主は奪う）。**hook は鍵を取らず、持ったまま子を起こさない**（子の `<self> check` が `launcher.Check` そのもので、親が持つ鍵を子が取りに行くと待つか流れないかになるため）。hook は流す前に「鍵が取られていれば流さず何も出さない」を見るだけ。java は鍵のおかげで 1 本。
- **手の `bin/fge check` が鍵を取れなかった時**: 取っている相手（hook の check か別の手の check）の終わりを待ち（上限 `waitMaxSec(120)`）、記録が同じ sig なら §3.1 の使い回しで返す。java を 2 本にしない。上限を超えたら鍵の持ち主が死んでいないかを見て、死んでいれば奪って流す。
- **時間切れ**: `syncMaxSec(20)`（hook の timeout は 10 → 30）。超えたら **heavy へ SIGTERM を送り、heavy に子（java のグループ）を `killGroup` で止めさせる**（heavy は子を `setGroup` で別グループに入れるので、hook が heavy のグループだけを SIGKILL すると java が孤児になりうる）。2 秒待って heavy がまだ残っていれば、そこで初めて SIGKILL。その後 **1 行だけ**出す（`[check] 前の check から .flix が N ファイル変わった → bin/fge check（3〜10 秒）`）。その fingerprint の `ranSig` は書く（同じ fingerprint で何度も 20 秒待たない）。
- 結果は `launcher.Check` が §3 の記録へ書く（手の check と同じ）。**hook は結果を別に作らない**ので、後で手で打つ check と Stop は使い回せる。`.test-logs/check.log` も手の check と同じに更新される（担当がその後に読んでも同じ全文）。
- 出す中身（`checkNudge.messages`・コードに文を書かない）:

```
[check] 前の check から .flix が 3 ファイル変わったので check を流した（7 秒）: NG 12 件（根 2）
  src/View.flix:84 Name 'foo' が未定義 → bin/fge explain-error --at src/View.flix:84
  src/Talk.flix:12 use 漏れ UiDialog
  （全文は bin/fge check）
```

  要約（D の描画）の頭の 1 行と根の最初の 2 行（各 100 字まで）。緑は `[check] OK（流した・7 秒）` を 1 行。
  **根が未定義の名前・型（D の `--json` の code が undefined-name・undefined-type だけ）の時は、1 行目に「まだ書いていない名前なら続けてよい」を足す**（D2 型の担当が書き切る途中で、閾値で流すと未書きの名前が根に並び、直しに書く順を変えて D1 型へ寄るのを避ける。文は `messages` に置く。use 漏れ・予約語・構文は足さない）。緑のままの 2 回目以降は流さない（差が閾値に届くまで）。
- 書きかけの赤は、閾値に届いた時の 1 回だけ（担当は答えを受け取る）。未定義の保留（第 1 版の 45 秒）はやらない。use 漏れ・予約語は D の要約が名指しして 1〜2 手で直った事実があり、保留しない。

hook 1 回の予算は流さない時 50ms（200 ファイルの偽の根で測る）。matcher は `Write|Edit|MultiEdit|Bash`（artnudge と同じ。Bash の python・perl 置換も指紋で拾う）。流す時の java は上の鍵で 1 本・heavy の短い枠を通す（担当の java 2 本の中に収まる）。

### 2.3 規約・配り

- `bin/lint-rules/hooks.json` に `checkNudge`（`note` に何を・なぜ）: `enabled`・`dirs`・`minFiles`・`minAgeSec`・`minGapSec`・`syncMaxSec`・`stateDir`・`messages`。`rules.go` に `CheckNudge *CheckNudge`（古い hooks.json は動かさない）。`FGE_CHECK_NUDGE=0` でも止まる。
- `go/cmd_hooks.go` に register 1 行。`agents-pack/settings.json` と `agents-pack/workspace/settings.json`: PostToolUse に 1 項目（timeout 30）・SessionStart に `hook-check-nudge --start` を 1 つ。`agents-pack/codex-hooks.json` は形が違うので触らない。manifest.json は hook を 1 行ずつ持たない（ファイル単位で配る）ので触らない。
- Windows でも動く（子の起こし方は `shellrun`・グループの停止は heavy の `proc_windows.go` と同じ口を使う。使えない時は流さず 1 行だけ出す）。

## 3. 段 B: 結果の使い回し（`go/internal/launcher/launcher.go` の `Check`・`hooks/flixwork.go`）

**食い違いの解き方（レビュー 2-5）**: 結果の記録は「check を流した場所」ごと。

- 置き場: `<根>/build/check-nudge/results/<flix.toml のある dir を根から見た相対パスのハッシュ>.json`。中身 `{dir, sig, code, at, summary（描画した要約）}`。
- 手の check（`launcher.Check` は `l.Root`）は dir = 根。`hook-flix-work` の `checkPkg` は `CheckDir(root, pkg)` の dir。**dir が一致する記録だけ使う**（根 ≠ パッケージなら別の記録）。
- sig に入れる物（どれかが変われば使い回さない）:
  1. その dir の下の .flix（別の flix.toml を持つ子 dir は除く）と flix.toml の fingerprint。
  2. **`lib/` の下の全ファイル（fpkg・jar を含む）の path・size・mtime**（`WalkDir` で歩き、symlink は辿らない。**`lib/cache`（共有の Maven の置き場への symlink）は辿らない**。他のゲームの取得で sig が変わるため。辿るのは次の 3 の layers のリンクだけで、同じ関数にしない）。ゲームは flix.toml の engine への依存の本体を `lib/github/…` の fpkg で持つので、版の番号が同じまま fpkg が入れ替わる（手元の engine を差し替えて試す・`lib/external`・swap の流れ）と、flix.toml だけでは変わらず古い緑を返す。中身の hash は取らない（大きい）。
  3. **layers の dir（`CheckDir` が返す symlink の並び）**: `filepath.WalkDir` は symlink の dir を辿らないので、リンクの先を `os.Stat` で辿って先の .flix の mtime・size・hash も見る。**リンクの集合（名前 → `Readlink` の先）**自体も sig に入れる（`refreshLayerLinks` が足し外しする）。
  4. **その dir で使う bin/flix が使う flix.jar**: `flixBin(root, dir)`（パッケージ → engine → 根の順）が返した bin/flix と同じフォルダの flix.jar の size・mtime。根の jar を固定で入れない。`launcher` と `hook-flix-work` は同じ選び方で bin/flix を決め、`checkfp.Sig(dir, binPath)` へ渡す（テストで 2 つの呼び手が同じ sig を作ることを固定）。

### 3.1 手の check

1. 今の dir の sig が記録と同じなら、java を起こさず、頭に 1 行 `[check] fingerprint が前と同じ（N 秒前の結果を返す・流し直すなら FRESH=1）` を付けて記録の `summary` を出す。`.test-logs/check.log` は触らない（前の全文がそのまま残っているため。ただし記録の `at` より check.log が新しい別の check で上書きされていたら使い回さない = check.log の mtime が記録の `at` 以前の時だけ）。QUIET=0 は全文が要るので、記録が手の check の物なら check.log を出し（同じ条件）、**記録が Stop の流した物なら `results/<hash>.log` を出す**（check.log は Stop の結果を持たない）。終了コードは記録の `code`。
2. 同じでなければ今までどおり流し、終わったら記録を書く。落ちた時の `keepFailedCheckLog` は今のまま。
3. 流したら記録を進める（§2.2 の差の基準）。**使い回した時も記録の `at` を今に進める**（check を打ったことに変わりはなく、打って同じ結果が返った）。

WhyNot: 裏の check の結果を作らない（第 1 版）。手の check が安いので、使い回しは「同じ fingerprint で 2 度流さない」だけで足りる。

### 3.2 Stop・SubagentStop（`hook-flix-work`）

今の `hook-flix-work` は diff の署名（`pkgDiffSignature`・`stop-hash`）が前回の検査と同じなら省く。この署名は git の diff 基準で、手の check の結果とは別の記録。
変えるのは `checkPkg` の前の 1 手だけ: そのパッケージの dir の記録が今の sig と同じなら、`checkPkg`（java）を呼ばずに記録の `code`・出力で判定する（赤なら今までどおり exit 2 で差し戻す）。手の check・同期の check を先に打っていれば Stop で java が走らない。
- **使い回した時も `writeStopState(r, pkg, sig)` を流した時と同じに呼ぶ**。呼ばないと次の Stop が「前回と違う」として java を起こし、使い回しの効きが消える（`touched-` の印は `hook-flix-touch` だけが置く物で、ここでは触らない）。
- **記録は Stop の `checkPkg` も書く**（dir ごと・同じ形）。出力は生なので、`summary` は流した出力を `build/check-nudge/results/<hash>.log` に置き、`explain-error --status <code> --log <そのファイル>` を通して作る（手の check と同じ要約になる）。explain-error が失敗したら `summary` なしで `code` だけ記録し、差し戻しの文は今の `FirstErrorBlock`＋`Prescribe` のまま。
- 差し戻しの文は、記録に `summary`（D の要約）があればそれを使う（担当に同じ形で見える）。

テスト: 根 = パッケージで使い回す・根 ≠ パッケージで使い回さない・使い回した時に `stop-hash` が更新され次の Stop が java を呼ばない・Stop が流した時に記録が書かれる（summary あり／explain-error 失敗でなし）。

## 4. 段 A の後も大崩れが残る時の次の手（測りの判定と合わせる）

事実: 指示の 1 行の `hook-art-nudge` は 6〜10 回届いて 0 回従われた。そのため段 A は「指示」ではなく**答え（流した check の要約の頭）を渡す**形にした。答えを渡す物（searchfirst・api-lookup 第 3 版）はこのリポジトリで効いている。文を言い換えるだけの段・答えを持たずに止める段は採らない。

### 4.1 段 A が「効いていない」と言う条件（4.3 の判定と同じ 1 つ）

次のどちらかが、段 A を入れた 2 本とも（または 2 本中 1 本で大幅に）残る時だけ上げる:
- 連鎖の最大が 300 件を超える大崩れ。
- 最初の緑までが、同じ build で段 A を切った D2 より遅い。

「従われたか」は測らない（流して答えを渡すので従う物が無い）。代わりに「答えを受け取った後、次の check までに何応答かかったか」と「同期の check が時間切れだった回」を見る。

### 4.2 上げ方

1. **A'2: PreToolUse で 1 回だけ止める（答えを載せる）**: 赤の答えを届けた後も、その dir で .flix の書き込みが続き `forceFiles(6)` 以上変わって check が流れていない時、.flix への Write|Edit を 1 回止める。理由に**記録の要約の頭**（段 B の記録。新しい java は起こさない）を載せ、同じ fingerprint で 1 回だけ（印は transcript。`searchfirst.go` の作り）。記録の sig が今と違う時は止めずに通す（古い答えで止めない）。
   **この段は api-lookup が main に入った後**に作る（`RunSearchFirst` の先頭・`searchfirst.go` の止める作りを api-lookup が触る）。
2. **Stop・SubagentStop は二重にしない**: 今の Stop（`hook-flix-work`）は、触った .flix のあるパッケージで diff が前回の検査と違えば自分で java を起こして型検査し、赤なら差し戻す。「.flix が変わってから check していなければ止める」の赤の側は既にある。足すと二重なので足さず、段 B（§3.2）と同期の check の記録で Stop の java を省くだけにする。打たない担当は最後に Stop が 1 回まとめて受ける（D2 型の動き）。SubagentStop も同じ `hook-flix-work` が流れる。
3. それでも大崩れが残るなら段 C（§5）。

### 4.3 判定（人へ上げる点）

比べ相手は **同じ build で段 A を切った（`FGE_CHECK_NUDGE=0`）D2 型の担当 2 本だけ**。D1 は build も版も違い、25 分で緑に届かなかったので「D1 より速い」は何もしない場合でも満たす。時間は**セッションの始めから**数える（前の D2 の 1.5 分は最初の check から緑までなので、同じ数え方で出し直す）。

| 結果（段 A を入れた 2 本 vs 段 A を切った 2 本） | 次 |
|---|---|
| **2 本とも**、最初の緑までが対照 + 2 分以内、かつ連鎖の最大が対照の半分以下（2 本対 2 本は揺れが大きいので 1 本だけ良いでは採らない） | 採用・閾値を維持 |
| 最初の緑が対照の 1.5 倍を超える（D1 型へ寄って遅い） | 閾値を上げる（`minFiles` 6・`minAgeSec` 600）か `enabled: false` |
| どちらでもない（差が見えない） | hook は 50ms・同期の check は閾値ごとに最大 20 秒で害が小さいので残す。上げない |
| 連鎖が 300 件を超える大崩れが段 A を入れても残る | 4.2-1 → 段 C |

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

`go/internal/checkfp/`: mtime だけ変わって中身が同じなら変化なし・1 文字で変化・`build/` 以下は見ない・新規と削除が変化・別の flix.toml を持つ子 dir を親の sig に入れない・**`lib/` の fpkg を同じ版番号のまま入れ替えると sig が変わる**・`lib/cache` の先が変わっても sig は変わらない・layers の symlink の先の中身が変わる／リンクが足されると sig が変わる・その dir で使う bin/flix の flix.jar が変わると sig が変わる（根の jar だけ変えても変わらない）・launcher と flixwork が同じ sig を作る。
`go/internal/hooks/checknudge_test.go`（`artnudge_test.go` の作りに合わせる）:
- SessionStart の基準を取る。`compact`・`resume`・`clear` の SessionStart では取り直さない（基準が残る）。
- 最初の呼びが .flix の Write|Edit でも基準へ入れず変化に数える（SessionStart が無い時）。
- 変更 1 つ・3 分未満は流さない。2 つで流す。1 つで 3 分で流す（時計を差し替える・偽の `bin/fge check` を差し込む）。同じ fingerprint では 2 度流さない。`minGapSec` 以内・N が増えていなければ流さない。差の数え方は dir の記録との 1 つだけ。
- 同期の check: java は `launcher.Check` が取る鍵で 1 本（hook は鍵を取らない・鍵が取られていれば流さず何も出さない・死んだ持ち主の鍵は奪う）。手の check が鍵を取れなければ待って同じ sig の記録を使い回し java を起こさない。時間切れは SIGTERM で heavy が子を止め java が残らない（残る偽の heavy には 2 秒後 SIGKILL）。枠に空きが無ければ待たず 1 行。根が未定義だけの時は「続けてよい」の文が付く。`syncMaxSec` 超えで子を止め 1 行だけ出し、同じ fingerprint では流し直さない。赤は頭 1 行＋根 2 行・緑は 1 行。流した結果が記録に書かれ、手の check と Stop が使い回す。
- 手の check が記録を進めると差が減る（担当をまたぐ）。サブエージェントの呼びが先に流した fingerprint で主担当の呼びは流さない。
- 対象外の tool・規約が無い・`enabled` false・`FGE_CHECK_NUDGE=0` は何も出さず 0。hook 1 回が予算内（200 ファイル）。
- 配りの検査: 2 つの settings に PostToolUse と SessionStart の項目。
`go/internal/launcher`: sig が同じなら偽の `bin/flix` を呼ばずに同じ要約・終了コード。`FRESH=1` は流す。check.log が記録より新しい時は使い回さない。使い回しでも記録の時刻が進む。流した時に記録が書かれる。
`hooks/flixwork_test.go`: 記録が同じなら `checkPkg` を呼ばず判定する。**根 ≠ パッケージ（dir が違う）では使い回さない**。赤の差し戻しは記録の summary を使う。無ければ今の文。

### 測り（比べ相手: 同じ build で段 A を切った D2 型 2 本だけ。段 A を入れた 2 本と比べる。C1・C2 が割れたので 1 本では決めない）

- **最初の緑までの分・応答（セッションの始めから）**。対照も同じ数え方で記録から出す。
- 連鎖の最大件数（NG 件数の最大）・手の check の回数・check.log を自分で読みに行った回。
- 段 A: 流した回数・時間切れの回数・hook が書き込みを待たせた秒の合計と最大・流した後の「次の check までの応答数」・**届く前に自分で打った check の回数**（元から打つ担当の分を分けて数える）・別の担当の書き込みを数えた回（誤報）。
- 段 B: 使い回しで java を省いた回数・Stop で java を省いた回数（Stop の所要秒の前後比）・使い回した結果が古かった回（sig の抜け。lib 差し替え・layers で使い回して実は違った回は 0 が要件）。
- 1 回の道具の呼びで足される時間（PostToolUse には既に 3〜4 本の hook が並ぶので、プロセス 1 本の起動を含めて測る）。
- 戻す基準: §4.3 の表・誤報が流した数の 2 割超・流さない時の hook が 100ms 超・同時の java が「今の最大 + 1」を超えたら閾値を上げるか `enabled: false`。

## 7. api-lookup（第 3 版・88 点）との重なりと順番

api-lookup 第 3 版が触る所: `agents-pack/settings.json`・`workspace/settings.json` の PreToolUse の `hook-search-first` の matcher 1 行（`Read|Grep|Bash`）・`bin/lint-rules/hooks.json` の `apiFirst`・`rules.go` の `ApiFirst` の欄と検査・`go/cmd_hooks.go` は register を増やさず `cmdHookSearchFirst`・`cmdHookReadGuard` が `CLAUDE_PROJECT_DIR` を渡す 2 か所・新パッケージ `go/internal/apidigest`。

| 共有 | api-lookup | check-watch | 衝突 |
|---|---|---|---|
| settings 2 つ | PreToolUse の matcher 1 行 | PostToolUse に 1 項目・SessionStart に 1 項目（SessionEnd は無くなった） | 別の節。JSON の配列の追加でマージが出る程度 |
| `hooks.json` | `apiFirst` | `checkNudge` | 末尾の追加どうし |
| `rules.go` | `ApiFirst` | `CheckNudge` | 構造体の末尾・検査 |
| `cmd_hooks.go` | 既存の 2 関数の中 | register 1 行を足す | 隣り合わない |
| 新パッケージ・新ファイル | `apidigest`・`apifirst.go` | `checkfp`・`checknudge.go` | 無し |
| `searchnudge.go`（`nudgeMark` を共有へ出す）・`searchfirst.go`（A'2 の止める作り） | `searchfirst.go` の `RunSearchFirst` の先頭を触る | `nudgeMark` の切り出し（api-lookup の対象外）・A'2 は `searchfirst.go` の作りを使う | A'2 は近い |
| `launcher`・`flixwork.go` | 触らない | 触る | 無し |
| 配りの検査（`hooks_test.go`） | matcher に Read | PostToolUse・SessionStart の項目 | 同じテストの別の assert |

**PreToolUse で止める段（A'2）は api-lookup が main に入った後**（いま api-lookup は worktree で実装中。入るまで作らない）。`nudgeMark` の `searchnudge.go` からの切り出しは 1 コミットで行う（担当への注意）。

順番（go を回す担当は同時に 1 人）: ①`checkfp`・`launcher`・`flixwork.go`（段 B）と `checknudge.go` の本体は api-lookup と重ならないので先に作ってよい。②settings・`hooks.json`・`rules.go`・`cmd_hooks.go` の段は **api-lookup が main に入ってから**（1 コミットにまとめる。A'2 もその後）。

## 8. 実装の段（担当を段ごとに替える・各段の終わりに `plans/check-watch.notes.md` へ数行）

1. 確かめる（読むだけ）: D が main にあり `explain-error` の要約が取れること・`Launcher.Check` へ記録を書く口を足せること・SessionStart の payload に `source`（startup・resume・compact・clear）が入るか実物を 1 回記録する。
2. `checkfp` ＋ `launcher` の記録と使い回し（段 B の手の check）＋テスト。
3. `hook-flix-work` の使い回し＋テスト。
4. `checknudge.go`（同期の check・鍵・時間切れ・`nudgeMark` の切り出しは 1 コミット）・規約・register（settings は api-lookup の後）＋テスト。
5. ゲーム 1 本で書き込み（Write・python 置換）を手で試すスモーク。絵には関わらない（画素の差は出ない）。
6. **同じ build で段 A を切った D2 型 2 本（対照）と、段 A を入れた D2 型 2 本**を流して §6 の測り → §4.3 の判定（前の D2 は build が違うので比べない）。

## 9. 決めきれなかった点

1. **目標**: 「D1 並み」でなく同じ build の D2 対照との比（§4.3）に置いた。閾値（2 ファイル・3 分）は人の指定で、悪化したら上げる。
6. 同期の check が書き込みを待たせる秒（最大 20 秒）が、効き目に見合うか（測りの「待たせた秒」）。
2. SessionStart の `source` が使えるか（実物で確認）。使えれば `startup` の時だけ基準を取り、他は取り直さない判定が単純になる。
3. 差は dir の記録との 1 つの数え方。別の担当が書いた分が主担当の呼びで流れる誤差は測りで見る（§6 の誤報）。
4. lint を載せるか（`launcher/flixlint.go`）は段 B の後。
5. 段 C の `async: true` は未確認。
