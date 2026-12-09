# check-gate-early 引き継ぎメモ

## 段 1（調べ）の結果
- hook: go/internal/hooks/checknudge.go（RunCheckNudge→checkNudge）。PostToolUse の Write|Edit|MultiEdit|Bash で、.flix が minFiles 2 以上変わる（か 180 秒）・前から 120 秒以上・同じ fingerprint でない時、`self heavy --short self check` を同期で流し summarizeCheck の頭と根の全部を additionalContext に載せる。設定は bin/lint-rules/hooks.json の checkNudge（syncMaxSec 20）。ベンチ td の check は 2〜4 秒（log 8 回の平均 2.4 秒・最大 4）。
- commit の門: go/internal/precommit/precommit.go の gate()。staged を precommit.json の checks の when で絞り、runLint（Go の in-process 検査。cmd_precommit.go の lints 表）→ runLocal で project.json の `precommit`（td は ["lint-flixlint"]）を子プロセスで流す。出力は settle で止めた物だけ末尾へ。
- 7 種の正体: value-discard・quadratic・view-perf・doc-refs・list-sort-quadratic（= forbid.json の id。正規表現）は Go（ms〜50ms）。test-calc・pub-no-caller はゲームの lint/rules.flix（customRule）で flixlint の JVM（lint-flixlint）。
- 測り（td・手元）: value-discard 0.013s・quadratic 0.021s・view-perf 0.021s・doc-refs 0.050s・check 2.8s（user 22s・CPU 9 コア）・lint-flixlint 3.1s（compile 1.8 + walk 0.3 + generic 0.2。resolved 段）。
- 流用できる物: report.go の flixlintLine（`path:行: 規則 id: 文` の頭の行を読む）・finding・settle。heavy は枠 3（短い枠・長い枠 2）。

## 段 2（計画）の結果
- plans/check-gate-early.md を書いた（M1〜M4）。入口は `bin/fge precommit --early`、hook の green 分岐で起こす。
- 迷い: 赤い時に Go の検査を出すか・JVM を check と並べるか・pub-no-caller の畳み。

## レビュー 1（66 点）への直し
- 1: quadratic・view-perf は `--cached` しか見ない → `--diff-base HEAD` を計画へ。ステージ 1 ファイルで測り直し（0.028s・0.020s。大きい差での測りは M1）。`precommit --files` も同じ穴（別件）。
- 2: 手の check が緑でも early が出る道（check の記録に earlyShown 印・次の hook が流す）を M1 へ。
- 3: 範囲は担当が触った .flix（touch の印と Base の差）。残りは 1 行。
- 4: ベンチ記録（e4c95968….jsonl）を数えた: 止まった commit 7 回。early で消せるのは 4〜5 回（doc-refs・5 本の初出・再走・未修正の同じ 4 本・view-perf 残り）。消せない: test の失敗（7）・rules.flix の自傷（1。M2 で JVM が見る）・直しの副作用（6）。pub-no-caller・test-calc は commit でなく担当の手の lint で出ていた。見込みは −2.0 分でなく −60〜90 秒。
- 5: project.json に precommit が無ければ何も流さない・make を起こさない。engine の根では early を既定で切る。
- 他: doc-refs は .md も・hook 側で `--json` を畳む・古い precommit.json の既定 id・pub-no-caller は M1〜M3 は 1 行の件数・比べる案 C（AGENTS に commit 不要）を並べた。

## レビュー 2（80 点）への直し
- A: 印は state-<担当>.json の earlyShownSig（check 記録の Sig と比べる）。記録には書かない。
- B: 担当ごとの Touched。Bash の後は前の hook からの差を足す（heredoc・python 対策）。
- C: engine の根は根の作り（engine/src/・go/ の有無）で見分ける。設定で切らない（雛形 hooks.json は symlink）。
- 段階: M1 に絞り（--diff-base・Go の 5 種・A・B・C・テスト）、M2 以降は M1 の測り（直した割合）を見て決める。案 C は比べに残す。

## M1 実装
- worktree .claude/worktrees/check-early（commit なし）。直した所: go/internal/diffadded/（新）・quadratic・viewperf（`--diff-base REV [path…]`。path は絞り込み）・precommit/early.go（新）・rules.go（Check.Early *bool・EarlyChecks・古い写しは既定 id）・precommit.go・go/cmd_precommit.go（`--early`）・hooks/checkearly.go（新）・checknudge.go（Touched・Last・EarlyShownSig・EarlySetSig）・bin/lint-rules/precommit.json（early: true を 6 本）・hooks.json（checkNudge.early）。
- 計画から外れた所: ①既定 id・early 印に flix-reserved を足した（計画 3 節の既定 id の一覧どおり。5 種に加えて 6 本）。②M1 は project.json の steps を流さない（JVM は M2）。make・precommit.log も触らない。③Touched は .flix だけ（.md の doc-refs は範囲外）。④view-perf は足した行に規則の関数名がある時だけ索引を作り直す既存の道のまま（early でも JVM を起こしうる。手の check の後なら索引は新しいことが多い）。
- 実機: 仕込んだ .flix 3 本（value-discard・list-sort・quadratic）を `precommit --early --json` が 0.04 秒で全部拾った。
- 出力: 3 規則の文は 277 字。上限超え入力（40 規則・800 件）は 11 行・最長 160 字・1415 字。同じ集合は 15 字。

## M1 実装レビューの直し
- 直した: HEAD 無し（diffadded.ResolveBase が空の木へ落とす）・view-perf `--no-refresh`（early は JVM を起こさず、古い索引は飛ばして notes に 1 行）・Last が nil の最初の Bash は足さず Last だけ入れる（--start で Last=Base）・doc-refs の実物の出力を読むテスト・緑の [check] 込みで 14 行・JSON の形の golden（hooks/testdata/early-report.json を hooks と precommit が突き合わせる）・relOf を diffadded.Rel へ・Touched 上限 200・composeEarly/countOthers へ改名・rename と消したファイルのテスト。
- 残る穴: Bash の実行中に他人が書いた分は Touched に混ざる（原理的）。.md を触っても early の doc-refs は見ない。view-perf は索引が古いとほぼ飛ばされる（早い check の後は新しいことが多い）。
