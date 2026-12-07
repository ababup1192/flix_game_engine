# s1-small-three 引き継ぎメモ（計画だけの担当・java・go・make は回していない）

## 段 1: 読む（済み）

### 今の hook の作り
- 配り先: ゲームは `agents-pack/settings.json`（`copyIfAbsent`＝既存ゲームは上書きされない）。engine 自身は `.claude/settings.json`。規約（しきい値・文）は `bin/lint-rules/hooks.json`（`copyDirs` で配る）。Go の本体は `bin/fge`（sync-fge-go）。**新しい hook 口を足さず、既存の `hook-search-first`（PreToolUse・Read|Grep|Bash）の中に足せば、既存ゲームの settings を直さずに届く**。Codex（`agents-pack/codex-hooks.json`）には search-first が無いので届かない。
- `searchfirst.go` の `RunSearchFirst`: engineOwner（api-first）→ `lineReadReason`（sed の行読み）→ `nameSearchOf`＋記録の印 `[fge 索引の答え]` → `runRefactor usages`。「1 回だけ止める」は記録（transcript）に印の字があるかで見分ける（`markInTranscript`・サブエージェントは `agentTranscript`）。
- `searchnudge.go` の `nameSearchOf`: Bash は `shellSegments(runnableShell(cmd))` で分け、grep/rg の段ごとに `pat` と `rest` を取り、`nameLike`（Qual・Camel・Upper…）か欄の形で名前と見る。探す先は `flixTarget(rest + " " + seg)`。
- `guards.go` の read guard は**ファイルごとに 300 行超**だけ止める。スターターは全部 300 行未満（World 162・View 219）なので、`cat a b c d e`（合計 300 行超）は通る。これが A の穴。
- 差し込める部品: `runRefactor`（outline を `--json` で）・`declsInRange`・`projectRootOf`・`denyWith`。

### 誤爆の原因（実例で確認）
- e1・e2・d2 の記録から search の知らせが付いた 11 手を取り出した（scratchpad の s13/nudged.py）。誤爆 7: e1 の `bin/fge check 2>&1 | grep -A6 'Maps.flix'` と heredoc の末尾 `bin/fge check 2>&1 | grep -A8 'Battle|SaveData|PanelView|TitleView.flix'`（4 手）、e2 の `… | grep -v View.flix | head` と `… | grep -v View.flix | grep -A3 -E 'Maps|Rng|Party'`。
- 原因は 2 つ: ①`pat` が `X.flix`（ファイル名）で、`nudgeQual` が Mod.名前と取り違える ②パイプの先の grep（探す先の引数なし＝標準入力を読む）でも、`flixTarget` へ渡す `seg` に**探す字自身の `.flix`** が入っていて「探す先が .flix」になる。
- 本物 4: e1 `grep -n 'rule\|name' lint/rules.flix`・e1 `grep -n "emote\|isEmoting" src/MapView.flix src/View.flix`・d2 の `grep -rln "YarnRunner" --include=*.flix …`・d2 の `grep -n "pub def of" …/ZStack.flix`。
- 拒否の誤爆は同じ原因＋「複合コマンドの deny が書き込み（python heredoc・sed -i）まで捨てる」（e2 17:18:24・e1 17:23:47）。

### 最初の読み（A）の実例
- e1: `cat src/Game.flix src/Main.flix src/World.flix src/Controls.flix src/Res.flix`（13.9k 字・326 行）と `cat src/View.flix src/ZOrder.flix src/doc/GameDoc.flix`（14.1k 字・284 行）を開始 17 秒の同じ応答で並べて流した。
- e2: `cat src/Game.flix … src/ZOrder.flix`（14.9k 字）と `cat src/View.flix src/doc/*.flix src/dev/*.flix src/dev/render/*.flix`（glob）。**glob を hook が展開する要る**。
- 読んだ後は `refactor show` で必要な本体だけ引いており（e2 の 3 手目）、先に outline を返せばその形に寄る見込み。
- スターターは全部 git で追跡・clean（`new-game` が最初の commit を作る・Makefile 1865 行）→ 「未変更のスターター」の見分けは `git status --porcelain`。

### コメント（3）
- 数えた比（空行を除く行）: game-starter 28.9%（// 107・/// 115／769 行）・game-starter-3d 22.9%（// 113・/// 129／1059 行）。
- 「WhyNot」を含む行は 2D の src 全体で 9 行だけ。`///` は `refactor show` が本文の頭として使う（消えても動くが、show の出力が短くなる）。lint に `///` を必須とする規約は無い（doc-refs.json は文書側）。
- 担当 A（starter-sound）の触る所: `project.json`・`src/Sound.flix`（新規）・`src/Game.flix`（音の 1 行のコメントを直す）・`test/`・README・`art/`・`atelier/`。**ぶつかるのは Game.flix（と A が足す Sound.flix のコメント）だけ**。

### 引いた回数
- `bin/fge refactor`: 0 回（読んだ .flix は計画に要らず、Go と JSON だけ）。.flix への grep: 2 回（テンプレの World.flix の `//` 行の目視・コメント比の python 集計。名前探しではなくコメントの字を数えるため）。

## 段 2・3
→ plans/s1-small-three.md（書いた後に追記）

## 段 2・3（済み）
- 計画 plans/s1-small-three.md を書いた。決めた形: 1 = search-first の中に starterread.go（索引を使わず行走査・未変更かは git rev-list==1 と status）・2 = nameLike/nameSearchOf のファイル名除外とパイプ先 grep の seg 補正＋書き込み混在は deny せず additionalContext（届くか先に確かめ・届かなければ黙って通す）・3 = A のマージ後にテンプレのコメントだけ削る（コードの字は前後一致で証明）。
- 自己点検の穴 3: additionalContext が届かない・new-game が commit を作らない機械では 1 が効かない・3 が A とぶつかる。直しは計画の末尾。
- 見込みは spike-nudges の「−3M（−15%）」より控えめ（雛形の丸読みは 28〜37k 字≈15〜19k トークン→全部従って 6〜8%・半分で 3〜5%）。

## レビュー1: 72 点（plans/s1-small-three.review1.md）
- 打ち手 1 の条件「rev-list == 1」はベンチの台（d2・e1・e2 とも 2 commit）で成り立たず効かない → 根の commit から未変更かで見る・テストに 2 commit の形を足す。
- 1 の従う率 50% は根拠が弱い（api-first は 4/4 再送・並べた cat は両方止まり再送で損）→ 見込みを幅で書き直し、再送なら外す判定を先に決める。
- 3 で `///` を消すと refactor の説明と 1 の一覧が痩せる → 入口だけ 1 行残す・DocRow.flix の 2D/3D バイト一致を確かめに足す・順は 3 → 測り → 1 も検討。

## 直し1（レビュー1・72 点）
- 1 の条件を commit 数から「根の commit（max-parents=0）から未変更」へ。ベンチの台（rev-list 2）と同じ 2 commit をテストの土台と 1-b の手の確かめに入れた。見込みを −0〜4%（再送なら +0.3% 程度の損）へ・外す判定（再送・赤の件数）を先に決め・並べた cat の 2 つ目以降は 1 行にした。
- 3 は入口の `///` を 1 行残す例外を足し、1 の一覧にもその行を添える。確かめに docrow-copy lint と Studio の label の出どころ。
- 2 は直し①②を分け、11 手ごとに fix を書く期待に。BashWriteTargets は空の AssetGuard で tee・cp を拾わないので使わず、heredoc は splitHeredocs で別に見る。Codex 対象外を本体に 1 行。
- レビュー役の案は部分採用: 順は 2 → 1-a → 3 → 1-b の 1 本の列・1 の hooks.json は 3 の後の実測まで置かない。

## レビュー2: 84 点（plans/s1-small-three.review2.md）
- 並べた cat の「2 つ目以降は 1 行」の見分け方が未定（並べた手は印の前に同時に来る・印ファイルは置かない決まり）→ tool_use の並びで見るか、見分けを諦めて両方に返す（小さく安全）。
- 3 の前提と自己点検 2・3 が古い（A は dbfbb3df3 でマージ済み・Sound.flix と TestSound が入った・比は測り直し・「commit 数 2 以上」は新しい条件と合わない）。
- 1-b と「hooks.json は測りまで置かない」が食い違う → 1-b は手元だけで確かめてコミットしない・1 を入れる線（例: 3 の後も最初の丸読みが 20k 字超）と打ち手ごとの判定を書く。

## 直し2（レビュー2・84 点）
- 並べた cat は見分けを諦め両方に一覧（損 +0.3%）。3 の前提を「A は dbfbb3df3 でマージ済み・今の main に当て Sound.flix も削る・量は 3-a で測り直す」へ。自己点検 2・3 を新しい条件（根の commit）に書き直し。
- 1-b は手元の hooks.json に一時的に足して確かめるだけでコミットしない。入れる線は「3 の後も最初の丸読みが 20k 字超」。判定を打ち手ごと（3: コメント比 3% 以下・最初の読み −2 割／2: 誤爆率 0／1: 外す判定と入れる線）へ分け、見出しの番号ずれを直した。

## 実装 段 2（誤爆の直し・worktree agent-a44720c02f6fe3c33）
- 2-a: `claude -p` はこの機械で未ログインのため流せず、代わりに Claude Code 2.1.332 の本体で PreToolUse の出力の形に `additionalContext` があり、`hook_additional_context`（hookEvent PreToolUse）として記録へ入ることを確かめた → 「添えて通す」で実装。
- searchnudge.go に直し①（`nameLike` でファイル名の候補を飛ばす）・②（`flixTarget` へ渡す seg から探す字を除く）。searchfirst.go に `mixesWrites`（script の heredoc・ファイルへのリダイレクト・sed -i・hooks.json `searchNudge.writeCommands`）と `contextWith`。混ざる時は deny でなく additionalContext。
- testdata/spike_search_commands.json（記録の 11 手 + 拒否 2 手 + 作った 3 手）と spikesearch_test.go。直す前は 20 件赤・後は hooks のテスト全部緑。計画の「Battle|SaveData… は②だけ」は実物では 4 本別々の `grep 'X.flix'` で①②どちらでも消える（②だけ要る形は作った手で持った）。既存の TestSearchFirstStillStopsAGrepBeforeTheHeredoc は python heredoc が混ざる形なので「答えを添えて通す」へ期待を替えた。

## 実装 段 1-a（starterread の Go とテスト）
- 新規 go/internal/hooks/starterread.go（`starterReadReason`・行走査の一覧・根の commit から未変更かを `rev-list --max-parents=0`・`ls-tree`・`diff --name-only <根>` で見る）。rules.go に `StarterRead`、RunSearchFirst の engineOwner の後・lineRead の前で 1 行呼ぶ。hooks.json には置いていない（欄が無ければ何もしない）。
- starterread_test.go: game-starter の src・test を写し 2 commit（根 + SPEC.md・AGENTS.md）の土台で、e1 の 2 つの cat・e2 の glob・cd 付きを止める／印の後・1 本・sed・パイプ・.flix でない・作業ツリーの変更・根の後の commit・git 無し・規約無しは通す。hooks の go test 全部緑。
- 計画との差: 一覧の `///` は 40 字で切る（3 の前は説明が長く 1 ファイルの行が 1k 字を超えたため）。top-level の `def main` は Mod 無しの名前で出す。

## 実装 段 3（スターターのコメントを WhyNot だけに）
- 2D・3D の src/**/*.flix と test/TestSound.flix のコメントを削り、残す物は `// WhyNot:` へそろえた。入口の `///` は 1 行だけ（World.World・World.step・Controls.update・Res.Res・Res.docRows・Sound.cuesOf・E2e.table・Starts.all・SceneRender.allShots、3D は加えて View.frame・View.hud・OrbitCamera.follow・SceneView.sceneOf・Hero.instances・LookDoc.postOf）。DocRow.flix は 2D を直して 3D へ写した。コメント字の比: 2D 31.9%→14.0%・3D 21.6%→8.4%（残りは WhyNot と入口）。e1 が最初に読んだ 8 本の字は 2D・3D とも −17%。
- 確かめ: コメントを除いたコードが HEAD と全ファイル一致（python・2D 27 本・3D 33 本）・make test-game-starter 28 緑・test-game-starter-3d 29 緑・bin/fge check OK 2 つ・reference-check 2D 4 枚・3D 5 枚一致（画素の差 0）・lint docrow-copy OK・check-docs-sync OK・doc-refs の赤は engine と docs の既存 12 件で templates は 0 件。Studio の label は DocField.label の字（schema の label）で `///` から取っていない。
- refactor show は索引が古いまま（行が減った後）に引くと flixlint の withLeadingDoc が index out of range で落ちた。`refactor index --decls` で作り直せば通る（hook-flix-touch が裏で作り直す前提の穴。flixlint 側）。

## 実装 段 1-b（手元だけ・hooks.json はコミットしない）
- 一時的に hooks.json へ starterRead（minFiles 2・minLines 150・maxNames 14・maxChars 3000・計画の文）を足して new-game 2D・3D を産み、すぐ戻した（worktree の hooks.json に starterRead は無い）。産んだゲームに SPEC.md・AGENTS.md の commit を積んで 2 commit の形にし、bin/fge hook-search-first へ payload を流した。
- 結果: 2D は e1 の 5 本（977 字）・3 本（701 字）・e2 の glob（1,881 字）を止め、2 回目は通す。3D は 5 本（861 字）・glob（2,293 字）を止め、3 本は 150 行未満で通す。1 本の cat は両方通す。一覧の World.step・Res.docRows・Controls.update は show でそのまま引けた。
- 入れる時の欄（3 の後の実測で丸読みが 20k 字を超えたら）: `"starterRead": {"minFiles": 2, "minLines": 150, "maxNames": 14, "maxChars": 3000, "message": "新しいゲームの雛形（まだ git で未変更の src/・test/ の {n} 本・{lines} 行）を丸ごと読もうとしています。書き直す前提なら全文は要りません。宣言の一覧:\n{list}\n次の 1 手: 直す所の本文だけ bin/fge refactor show <Mod.名前>・使う所は usages <Mod.名前>・全体の流れは README.md の「1 フレームの流れ」「読む順」。全文が本当に要るなら、同じ cat をもう一度流せば通ります（止めるのはこの担当の最初の 1 回だけ）。"}`（note も添える）。

## 2-a 実機の確かめ（2026-12-07・親）
- `claude auth login` の後、scratch の git に PreToolUse（Bash）で `additionalContext` だけを返す hook を置き、`claude -p` で `echo hi` を 1 回打たせた。
- モデルは添えた字をそのまま答え、記録（jsonl）にも `hook_additional_context` が 1 件入った → 「添えて通す」の前提は実機でも成り立つ。
