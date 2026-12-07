# check-fix-hints 引き継ぎメモ（読むだけ・md を書くだけ。2026-12-07）

## 段 1 事実
- 道具の所在: `go/internal/explainerror/`（explainerror.go 253 行・rules.go・test）。`bin/fge check` は launcher.Check（go/internal/launcher/launcher.go:271）が flix check の出力を `.test-logs/check.log` に落とし、`bin/fge explain-error --status N --log …` へ流し、落ちた時は decltip（誤りの行を含む宣言を refactor outline --cached で引く 1 行）を足す。QUIET=0 で全文。
- いまの要約: 先頭 1 件を全文（leadIndex: 予約語が当たる本文 → 他の処方箋が当たる本文 → 1 件目）＋ 残りを `file:行 — 種類` の列（連鎖 737 件でも全部並べる）＋件数＋全文のパス＋処方箋は先頭の本文に当たった 1 本だけ。他のエラーの本文は出ない。
- 予約語: reservedPatterns（`before '語'`・`'語' is a keyword`）を先頭の本文にだけ当て、flix-reserved.json の words（言い換え）を引く。本文に語が無い構文エラー（`Expected <declaration> before '}'`・`Expected <parameter> before <Name>`）は当たらない。
- 標準ライブラリ・engine・ゲームの名前表は既にある: `go/internal/doclookup/names.go` の NameTable（api-digest の md・ゲームの src・flix.jar 内 src/library/*.flix を flixdecl で読む。loadStdlibNames は Go の zip 読みで JVM 不要）。`sameIdent`（大小を問わない同名）・`Mod`・`HasMod` あり。近い名前（編集距離）は未実装。
- 記録（5 本: RPG 1 回目・platformer・B・C1・C2）の tool_result から check の落ち 約 11 回。落ちの後 5 手以内に `.test-logs/check.log` を grep・sed・tail で読みに行った回 約 7（RPG は 4 連続の落ちの度に grep -A3 "^-- " を 10〜30 秒後に打った。B・C2 も 1 回ずつ。担当は uniq -c で件数順の表を自作＝まとめを欲しがっている）。直しは perl・sed の置換で、落ちの 3〜30 秒後。
- 記録の本文（file ごとに重複除外）の処方箋の当たり: 具体的な表が当たる ≒ 73（Undefined name 42・Unable to unify 16 が大半＝一般の文）、予約語が名指せる ≒ 12、当たらない ≒ 70。当たらない上位: `Expected 'X' before 'Y'` 12・`Undefined type` 10・`Unexpected argument` 9・`Expected <declaration> before` 8・`Expected <parameter> before` 8・`Expected '+', '-' or <name> before` 5・`Expected <expression>/<match-rule>` 8・`Unused definition` 3・`Definition … is not accessible` 2。
- 数字の注意: 検出は正規表現で粗い（OK/FAIL の判定は出力の字から）。時刻は tool_use の時刻。

## 段 2 設計 → plans/check-fix-hints.md
## 段 3 測り → 同上

## 第 2 版（review1 72 点を受けて。2026-12-07）
- 第 1 版は scratchpad の check-fix-hints.v1.md に退避。
- 直した所: 根をファイルごと（ログはファイル名順・行順）・根より前の行の Resolution/Type は残す・ファイルをまたぐ連鎖は Mod 名の突き合わせで畳む・use 漏れ（E2916・E2136）は api にある Mod ごとに 1 行・予約語は名前の位置（後ろが :・record の =・前が # let def）だけ＋前 2 行・正しい .flix 全行で誤報 0 件を合否に・近い名前は完全一致（api→use 漏れ・src→根を直す・非 pub）を先・閾値は長さで（≤3 は距離 0・≤4 は 1・5〜8 は 2・9 以上は 3）・Mod なしはゲームの src だけ・`--at file:行` を足す・decltip は Report の根・hook は今回見送りと明記・合否は決定的 3 つ（誤報 0・上限・直しとの一致 80%）で実走は参考。
- 全文ログの確認: ベンチ 6 本の .test-logs/check.log は全て 6,476 バイト（緑の最後の 1 回）。落ちた全文が残るのは engine の worktree agent-a6592460dc3820a64/bench/webgpu_v2/.test-logs/check.log（1,285 件・use 漏れの連鎖）の 1 本だけ。RPG 737・B 98・C2 の全文は無い → 予約語の連鎖は実装の担当が小さな .flix で再現して testdata にする。

## 第 3 版（review2 80 点を受けて。2026-12-07）
- 第 2 版は scratchpad の check-fix-hints.v2.md。
- 直し: S3 から渡された 4 件（Report は `--json` の出口だけ checkres の並び＝S3 第 4 版の線・checkres に code を足すのは別リポ flixlint の変更で §9・pub-no-caller を remove-dead / make-private に分ける・Unused definition の tip を remove-dead に）／webgpu_v2 は「依存が読めない」見本として 2 段目の畳み（未定義 Mod 5 個以上・E1803・E3138 で 1 行）・use 漏れの見本は別に再現・engine の中では use fge:: と言わない／NameTable は pub しか持たない（names.go:99）ので Name.Pub を足し使い手は pub に絞る・縮小版も書いた／予約語の位置判定は ::・==・=>・リテラルの語を規則の段階で外す。

## 実装（worktree agent-acfc1cd813398d2a9・2026-12-07）
### S1・S2 終わり
- Go: go/internal/explainerror に report.go（Analyze→Report）・render.go（Render・JSON）・reserved.go（名前の位置判定）・at.go（--at）を足した。Summarize は Analyze→Render の薄い口。Run は names（Names 口）を受ける。
- testdata: webgpu_v2.check.log.gz（依存が読めない見本・1,285 件）・testdata/cases/<名前>/{src,check.log}（実機の flix check の出力。reserved-def・reserved-run・reserved-from・reserved-let・usemiss・closebrace）。Flix は構文エラーがあると名前解決へ進まないので、ファイルをまたぐ連鎖は inline の log で試す。
- 誤報 0 件: TestNoReservedFalsePositive が engine*/src・engine*/test・templates/*/src・templates/*/test・src の全行に当てて 2,160 ファイル・403,264 行・0 件。
- 計画と違えた所: (1) 同じ本文の畳みは「引用符を潰した全体」ではなくファイルごと・完全一致（ファイルの見出しの件数と :行 の案内がずれないため）。(2) 本文の `before 'pub'` など宣言の頭の語は、根の行の先頭の語が同じなら予約語と言わず「閉じ忘れの疑い」（次の宣言で止まっただけの誤報を避ける）。(3) --json の code は check.error 1 本（flixlint へ code を足さない指示）。
### S3・S4 終わり
- flixdecl: ScanOptions.Private（既定は偽＝api-digest の出力は不変）・Decl.Private を足した。pub の付かない def・enum・type alias・eff・struct・trait を拾い、Text へ pub を補う。eff・trait の本文の中の def（op・メンバー）は補わない（補うと eff の op が読めなくなった）。
- doclookup: Name.Pub を足し、NameTable.Add は非 pub を別の入れ物（priv）へ入れる。Exact・Mod・Mods・Len・sameIdent・HasMod は今までどおり pub だけ。足したのは ExactAny・IsAPIMod・FixHint（near.go）・LoadFixNames。names_test・realnames_test は不変で通る（recall_test の TestRecallDev・TestRecallTune272 とこの worktree では bin/flix.jar が無いと落ちる 2 本は、この変更の前から落ちている＝worktree の事情。bin/flix.jar は gitignore の symlink を張って確かめた）。
- 近い名前: 閾値は名前の長さで（3 以下は大小の違いだけ・4 は 1・5〜8 は 2・9 以上は 3）。部分一致は短い方が 4 字以上。**計画への足し**: 距離 2 以上は頭の 1 字が同じ時だけ（beatOf と quatOf のような語尾だけ同じ別の名前を除く。engine 自身の src で実際に出た）。
- 表の読み込みは落ちた時の最初の問いで 1 回（lazyNames）。engine 自身の src を含めても 0.25 秒（目標 300ms 以下）・キャッシュは作らない。
- explain-error: --at <file[:行]>・--json・--root（launcher が decltip の位置を根にするため。名前の表を読まない）。処方箋は 7 本を足し、120 字超の 4 本を直した（TestTipsFitInOneLine が止める）。Unused definition の tip は remove-dead に直した。
- launcher: 落ちた check.log を .test-logs/check.<連番>.log へ写し、最新 20 本まで残す（字数の上限は持たない。決めきれない点のまま）。decltip は --root の位置を使う（出せなければ今までの最初の位置）。
- flixlint（外のリポ）へ要る変更（この worktree では行わない）: (1) checkres に code を足す（check.parse-root・check.use-missing・check.deps-unreadable・check.undefined-name・check.undefined-type・check.unused-def）。足すまでは --json は check.error 1 本で、種類は msg に入れた。(2) pub-no-caller の fix.hint を 2 つに分ける（呼び手が中にも無い → bin/fge refactor remove-dead・同じ mod の中にある → make-private）。(3) 版を上げたら engine の go.mod の flixlint を上げ bin/fge check codes --md で docs/check-codes.md を作り直す。
- hook（flixwork・flixedit）は FirstErrorBlock と Prescribe のまま。処方箋の表は同じ JSON なので 7 本は hook にも効く。根・予約語の行読み・近い名前は hook に出していない（次の版）。
- 記録の本文 155 行の再生は、その本文がこのリポに残っていない（tool_result の要約だけ）ので行っていない。直しとの一致 80% の測りも同じ理由で offline では出せず、S5 の試しで見る。
### S5・S6 終わり
- 試しのゲーム: /private/tmp/claude-501/s/836985953111/scratchpad/trial（make new-game で産み、check OK を確かめてから壊した）。1 回目 def を引数名に→「根 1（src/Boom.flix:2）… 'def' は予約語 … 後続 13 件は連鎖の疑い」4 行。2 回目 Float64.clamp・String.lastIndexOf・Num/Texture3d の use 漏れ・beatOf→ use 漏れは Mod ごと 1 行、Float64.clamp は「pub でない。同名の pub: Num.clamp（engine）」、String.lastIndexOf は「近い: String.indexOf（標準）」。直しの当たり: 4 つの正しい直し（def→別名・use fge::{Num}・use fge::{Texture3d}・Float64.clamp→Num.clamp）が全部道具の案内と一致、String.lastIndexOf は近いだけ（同じ働きの名前は標準に無い）、beatOf は案内なし。n=1 の試しで、80% の測りは担当が動く実走が要る（未了）。
- 試しで直した 2 点: 直しの案が付いた件を先に出す（3 件の枠が案内の無い件で埋まっていた）・部分一致は前方だけでなく含む（lastIndexOf⊃indexOf）。
- commit は worktree の branch（worktree-agent-acfc1cd813398d2a9）。main へは merge していない。
