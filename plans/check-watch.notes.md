# check-watch 引き継ぎメモ

## 段 1 調べる（完了）
- 読んだ: engine-bench-cost.md の E の節・hooks の flixtouch/flixwork/artnudge/seen/payload・launcher.Check・checklog・heavy の頭・api-lookup.md・check-fix-hints.md の --json/--at。
- 事実: launcher.Check は l.Root で素の bin/flix check を .test-logs/check.log へ流し、explain-error で要約。hook-flix-work の checkPkg は別に java を起こす（結果の共有なし）。WarmIndex が detach 起動の先例。heavy は mkdir 枠 3 本（短い物 1 本専用）・--nowait は無い。
- 決め: 指紋の hook（常駐はしない）＋使い捨ての worker（idle 3 分）・マシン全体で裏の check 1 本・未定義は 45 秒保留・手の check は裏の結果を再利用。
## 段 2 計画（完了）plans/check-watch.md
## 段 3 穴探し（完了）
- 直した: 基準の指紋を最初の呼びで取ると最初の書き込みが基準に入り裏が起きない → SessionStart で取る。agent_id の有無は未確認を §8 に追記。
- 残: 1 回の check の秒数・lint の同居・Codex。
## レビュー 1（完了）plans/check-watch.review1.md・62 点
- D1（check 3〜10 秒・自分で打てば 1〜2 手で直る）に対し worker・鍵・保留の作りが重い。目標は「手の check の半減」ではなく D2 型（打たない担当）を D1 並みにすること。
- 勧め: 段 A＝java 0 本で「前の check から N ファイル変わった → bin/fge check」の 1 行、段 B＝手の check を fingerprint で使い回す。D2 型 2 本で効かなければ worker（hook の async: true が使えるか要確認）。
- 食い違い: §2.4 の 3（heavy + check --bg）と 4（CheckInto）・heavy は最新リリースへ委ねるので --nowait は当面 2 で返る・手の check は heavy を通らない・SessionStart の配りが §3/§6 に無く compact/resume で基準を取り直す・flixwork の再利用は根とパッケージがずれる。agent_id は既に searchfirst/searchnudge で使用済み。

## 第 2 版（2026-12-07・レビュー 1 を受けて小さい形へ）
- 組み替え: 裏の worker をやめ、段 A（fingerprint で 2 ファイル以上/3 分で check を促す 1 行・java 0）・段 B（手の check と Stop が fingerprint で結果を使い回す・dir ごとの記録で根/パッケージの食い違いを解く）。段 C（worker）は async:true の確認 1 節だけ。第 1 版は check-watch.v1.md。
- 直した食い違い: --bg/--nowait/CheckInto は段 C に回して内部の口 1 つにそろえる方針・SessionStart は compact/resume/clear で取り直さない・agent_id は searchnudge の nudgeMark を再利用・書きかけの赤は段 A では届けない・beat→heartbeat（段 C のみ）。
- 段 A が無視された時: 文を変える→PreToolUse で 1 回止める→Stop は既に型検査があり二重にしない（段 B で java を省く）。判定は従った率 50% と D1/D2 比較。
- 残る緊張: D1 が遅く D2 が 1.5 分で緑なので「D1 並み」を目指すと悪化しうる。閾値は規約の値で、悪化したら上げる。
- api-lookup 第 3 版に合わせて重なりの節を更新（apidigest・register 増やさず・settings は後）。
## レビュー 2（完了）plans/check-watch.review2.md・79 点（第 2 版）
- レビュー 1 の指摘は直った（段 C へ下げた分も書き残してある）。
- 残: §4.1 と §4.3 の上げる条件が食い違う。art-nudge が 0 回しか従われなかった事実から「文を変える」「答えの無い PreToolUse の止め」は弱い → 閾値で 1 回だけ同期で check を流して要約の頭を載せる（記録は段 B へ）を先に。
- 段 B の sig に lib/ の fpkg・jar（同じ版の差し替え）、layers の symlink の先とリンクの集合、その dir の bin/flix の jar が要る。Stop で使い回した時も stop-hash を更新する。§2.2 の差 N の数え方が 2 つある。
- 判定「D1 より速く・連鎖 D2 以下」は何もしない場合でも満たす → 比べ相手は同じ build で流し直した D2 の対照 2 本だけにし、最初の緑の時間の数え方をそろえる。

## 第 3 版（レビュー 2・79 点を受けて）
- 段 A を「指示の 1 行」から「閾値で hook 内に check を同期で 1 回流し、要約の頭を載せる」へ（java 1 本・dir の鍵・syncMaxSec 20・時間切れは 1 行のみ・結果は段 B の記録へ）。文だけ変える案・答えなしで止める案は外し、PreToolUse の止め（答え付き）は A'2 で api-lookup が main に入った後。§4.1 と §4.3 の判定を 1 つにそろえた。
- 段 B の sig に lib/ の fpkg・jar・layers の symlink 先とリンク集合・その dir の flix.jar を追加。Stop で使い回した時も stop-hash を更新・Stop も記録を書く（explain-error を通す）。差の数え方は dir の記録との差 1 つ。
- 判定の比べ相手は同じ build で段 A を切った D2 型 2 本のみ・時間はセッションの始めから。第 2 版は check-watch.v2.md。
## レビュー 3（完了）plans/check-watch.review3.md・86 点（第 3 版）
- レビュー 2 の 1〜4 と重なりの 1 行は直った。実装に入ってよい。
- 実装前に直す: hook が sync.lock を取ったまま `<self> check`（launcher.Check も同じ鍵を取る）を起こすと子が鍵を取れない → 鍵は launcher だけが取る か 環境変数で子へ渡す。手の check が鍵を取れない時は待って記録を使い回す。時間切れは heavy へ SIGTERM（heavy が子のグループを止める）→ 残れば SIGKILL。heavy に空きが無ければ待たずに 1 行。
- 20 秒の待ちは PostToolUse で 2 分に 1 回までなので害は小さい。根が未定義だけの時は「書きかけなら続けてよい」を足す。§1・§7・§9 に第 2 版の文が残る。lib/cache の symlink は辿らない。

## 第 3 版の確定（レビュー 3・86 点）
- 鍵は launcher.Check だけ・hook は持たない・手の check は鍵が取れなければ待って記録を使い回す。時間切れは heavy へ SIGTERM→2 秒後 SIGKILL・空き無しは待たず 1 行（heavy --status --json）。根が未定義だけなら「まだ書いていない名前なら続けてよい」。lib/cache は辿らない・state は担当ごと／dir ごとに分割・§4.3 は 2 本とも。§1 の D1 並みの文を直した。

## 実装 段 0 payload の確認（2026-12-07・Claude Code の hooks 文書）
- SessionStart: 共通欄（session_id・transcript_path・cwd・hook_event_name）＋ `source`（startup・resume・clear・compact・fork）。サブエージェント用の `agent_id`・`agent_type` は共通で付く（SessionStart で付くかは文書から確認できず・使っていない）。
- PostToolUse: tool_name・tool_input・tool_use_id。additionalContext は hookSpecificOutput に入れる（既存 hook と同じ形）。`async: true` は command hook で使える（段 C の確認事項。未実施）。
- 基準は `source` を見ず「担当の基準が既にあれば取り直さない」で足りた（fork も同じ扱い）。

## 実装 段 B・段 A（worktree check-watch）
- 済み: `go/internal/checkfp`（fingerprint・Sig・記録・鍵）／`launcher.Check` の記録と使い回し（FRESH=1・check.log が新しい時は使わない・使い回しでも at を進める・鍵を待って記録を使い回す）／`hooks.checkPkgRecorded`（Stop の使い回しと記録書き。ExplainSummary は main が入れる）／`hooks/checknudge.go`（hook-check-nudge・--start）／hooks.json `checkNudge`・rules.go・cmd_hooks.go・agents-pack の 2 つの settings。手の確かめ（偽のゲーム）済み。
- 計画からの違い（小）: ①規約の `dirs` は持たず、根の下の .flix 全部（build・lib・. で始まる dir・別の flix.toml の子を除く）を見る ②同期の check は根（ゲーム）だけ。別の flix.toml のパッケージの差は数えない ③「根が未定義の名前・型だけ」は --json の code でなく `explainerror.Analyze` の結果（根・use 漏れ・deps が無く本文が全部 Undefined name/type）で判定（--json の code は常に check.error のため）④Stop の記録は dir=root の時に launcher と同じ記録を共有。
- 残り: 段 C は未実装。A'2（PreToolUse の止め）は測りの後。測り（段 6）は未実施。
