# check-watch レビュー 1（2026-12-07）

点: **62 / 100**（事実の調べは丁寧。ただし D1・D2 の事実に対して作りが重すぎ、計画の中に食い違いが 4 つある）

確かめたソース: `go/internal/hooks/{payload,searchfirst,searchnudge,artnudge,flixtouch,flixwork,rules}.go`・`go/internal/launcher/launcher.go`（`Check`）・`go/internal/heavy/{heavy,delegate,proc_unix}.go`・`agents-pack/settings.json`・`agents-pack/workspace/settings.json`・`agents-pack/codex-hooks.json`・`agents-pack/manifest.json`・`bin/lint-rules/hooks.json`。

## 1. 結論: まず小さい形で効き目を測り、worker はその後

D1 の事実（check は 1 回 3〜10 秒・出力 100〜1,150 字・要約だけで 1〜2 手で直る・check.log は読まない）から言えること:

- 手で打つ check はもう安い。効き目の差は「打つか打たないか」（D1 は 12 回・D2 は 0 回）で決まっている。
  消すべきは「D2 のように最後まで打たない」ことで、「打つ回数」ではない。
- §7 の目標「手で打った check を半減」は向きが逆。D1 の 12 回は良い振る舞いで、減らすと応答は減っても崩れが増えうる。
  目標は **D2 型の担当で最初の緑までの分・連鎖の大きさが D1 並みになるか** に置き直す。
- 10 秒未満なら、5 秒の静けさ待ち・流している間の結果捨て・45 秒の保留・heavy の枠・マシン全体の鍵・pid・beat・SessionEnd・status の掃除という
  作りの大半は、60 秒級の check を前提にした重さで、効き目に見合わない（§8 の 1 で自分で書いた「10 秒未満なら」の枝に当たる）。

勧める順番:

1. **段 A（java 0 本）: check を促す 1 行**。PostToolUse で .flix の fingerprint を見て、「最後に手で打った check の時の fingerprint」から
   変わったファイルが N 個（例 2）以上、または変わって M 分（例 3）たったら、1 行「前の check から .flix が 3 ファイル変わった → bin/fge check（3〜10 秒）」。
   同じ fingerprint では 2 度出さない。artnudge・searchNudge と同じ作りで、孤児・RAM・鍵の論点が全部消える。
2. **段 B（java 0 本）: 手の check の結果を fingerprint で使い回す**（§2.8 の 1 だけ）。同じ fingerprint なら java を起こさず前の要約を返す。Stop の `hook-flix-work` も同じ。
3. 段 A を D2 型の条件で 2 本流し（ベンチは C1・C2 で割れたので 1 本では決めない）、最初の緑・連鎖が D1 並みに届かなかった時だけ worker（今の §2.4）へ進む。
   その時も、Claude Code の hook の `async: true`（裏で流し、結果を次の回に渡す口。**この版で使えるか要確認**）が使えれば、detach・pid・idle 終了・SessionEnd の片付けを自前で持たずに済む。

計画を今の形のまま進めるなら、少なくとも §2〜§3 の食い違い（下の 2）を直し、§7 の目標を置き直せば 80 点に届く。小さい形へ組み替えるなら 85 点以上。

## 2. 事実の誤り・計画の中の食い違い

1. **§2.4 の 3 と 4 が別の物を流している**。3 は `bin/fge heavy --short --nowait bin/fge check --bg`、4 は `launcher.CheckInto(logPath)`。
   `--bg` は `Check` に無い。`bin/fge check` を流せば `.test-logs/check.log` へ書くので §2.2 の WhyNot と食い違う。
   どちらか（`fge-go check-watch exec-check` のような内部の口を heavy の下で流す、など）に決めて書く。
2. **heavy は「マシンでいちばん新しいリリースの heavy」へ委ねる**（`delegate.go`・`Revision`）。`--nowait` を足しても、それを含む版がリリースされるまで
   委ね先は知らない旗として **終了コード 2** を返す（`Run` の「知らない旗」）。worker は 2 と 75 を分け、2 なら枠を取らずに流すか止めるかを決める必要がある。
   `Revision` を上げる件・`FGE_HEAVY_NO_DELEGATE` でのテストも §6 に無い。
3. **手の check は heavy を通らない**（`launcher.Check` は素の `bin/flix check`）。§2.9 の「heavy の上限 3 を超えない」は裏の check だけの話で、
   担当の java 全体（手の check・test・`WarmIndex` の refactor index）は heavy で縛られていない。「裏が足すのはマシン全体で +1」は鍵 1 本で正しいが、
   その +1 は担当が数える「java 2 本まで」の外で増える、と明記する。鍵と heavy の枠の 2 重の仕組みも、どちらか 1 つで足りないかを書く。
4. **SessionStart の配りが §3・§6 から落ちている**。§2.3 の 2 は `hook-check-watch --start` を SessionStart に足すと言うが、§3 の settings は PostToolUse と SessionEnd だけ。
   さらに SessionStart は `compact`・`resume`・`clear` でも同じ session_id で来る。来るたびに基準を取り直すと「触ったファイル」の印が消え、直後の書き込みを見落とす。
   「その session の基準が既にあれば取り直さない」を書き、テストに足す。
5. **`hook-flix-work` の再利用は根とパッケージがずれる**。`checkPkg` は `CheckDir(root, pkg)` で流し、パッケージ（根の下の別の flix.toml）ごと。
   `result.json` は根ごと。sig をパッケージごとに持つか、根 = パッケージの時だけ使い回すと書く。
6. §8 の 6「`agent_id` が入るか未確認」は半分は解けている。`searchfirst.go` の `agentTranscript`・`searchnudge.go` の `nudgeMark` が PostToolUse/PreToolUse の
   payload の `agent_id` を既に使っている。残るのは「SessionStart・SessionEnd の payload にサブエージェントの区別が無い」点だけ。
7. 合っていた点: PostToolUse の `hookSpecificOutput.additionalContext`・matcher の書き方・`WarmIndex` の detach 起動・heavy の `processAlive`（pid + 起動時刻）と
   `setGroup`/`killGroup`・`rules.go` の pointer の欄で古い hooks.json を止めない作り・codex-hooks.json の形が違う点・manifest.json は hook を 1 行ずつ持たない（ファイル単位で配る）点。

## 3. 孤児・RAM

- `/tmp/fge-check-watch.lock` を mkdir で取ると、worker が kill -9 された時に鍵が残る。status の掃除だけに頼らず、heavy と同じく鍵の中に owner（pid + 起動時刻）を書き、
  取る側が死んだ持ち主の鍵を奪う、と書く（heavy の枠を使うなら独自の鍵を持たない方が単純）。
- Windows（`detach_windows.go`・`proc_windows.go` がある）での worker の扱いが無い。対象外なら「Windows では enabled を無視して何もしない」と書く。
- worker の maxLife 2 時間・beat TTL 15 分は、3〜10 秒の check に対しては長い。段 A・B を採れば論点ごと消える。

## 4. 書きかけの雑音・届け方の頻度

- 45 秒の保留は、D1 で「use 漏れ・予約語は要約が名指しして 1〜2 手で直った」ことと逆向き。use 漏れは保留せずに出した方が早い。保留は未定義の名前・型だけに絞るか、
  そもそも「届けるのはファイルが静かになって 1 回だけ」で足りないかを先に測る。
- 担当ごとに数える件: サブエージェントが書いている途中の赤を主担当へ届けると、主担当が他人の書きかけを直しに行く害がある。
  「fingerprint を変えた hook の呼び手（agent_id）に先に届け、主担当にはサブエージェントが終わって（SubagentStop）からまとめて 1 行」の方が良い。
- 1 行目に件数を出すと、件数だけ変わる度（書きかけで 3→5→4）に出る。「根の集合が変わった時」に絞る方が静か。

## 5. テストの抜け

- heavy の委ね先が `--nowait` を知らない時（終了コード 2）の worker の振る舞い。
- SessionStart の `compact`・`resume` で基準を取り直さないこと。
- 死んだ持ち主の鍵を奪うこと。
- `hook-flix-work` の再利用が根 ≠ パッケージで使い回さないこと。
- hook の予算は 200 ファイルの偽の根で見るが、PostToolUse には既に 3〜4 本の hook が並ぶ。1 回の道具の呼びで足される時間（プロセス 1 本の起動を含む）を測りに入れる。

## 6. 測り方

- 比べ相手を B・C2 だけでなく **D1（自分で打つ型）と D2（打たない型）** に置く。効くべきは D2 型。
- 各 2 本（C1・C2 の割れを踏まえて）。見る物: 最初の緑までの分・応答・連鎖の最大件数・届いた 1 行のうち書きかけの誤報だった割合（次の check で消えた根）。
- 戻す基準の「同時の java 4 本」は、ベンチ 2 本 × 担当の java 2 本 = 4 本が今でも上限なので、裏の +1 で 5 本になる。基準を「今の最大 + 1 を超えたら」にする。

## 7. 決まり

- `agents-pack/AGENTS.core.md` に書き足さない・engine の .flix を触らない: 守れている。
- 名前: `check-watch`（tsc --watch・cargo watch と同じ）・`problems.md`（VS Code の Problems）・`fingerprint`・`worker`・`heartbeat` は業界の語で良い。
  `beat-<session>` は `heartbeat-<session>` に。文書の「指紋」は識別子では `fingerprint` のまま、文では「fingerprint（mtime・size・hash）」と書く方が grep で辿れる。
- §9 の「heavy と launcher は全担当の道具の挙動に触れるので実装前に人へ 1 言」は良い。委ね（上の 2-2）でリリースの版が絡むので、その 1 言に入れる。

## 8. api-lookup との順番

§4 の扱いで良い（api-lookup を先に入れ、settings・rules.go・cmd_hooks.go の段だけ後）。段 A・B へ組み替えた場合は launcher と hooks/ の新ファイルだけで済み、
settings は PostToolUse に 1 項目を足すだけなので、衝突はさらに小さい。
