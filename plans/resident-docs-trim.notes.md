# resident-docs-trim 引き継ぎメモ

根拠は元リポの plans/resident-docs-usage.md（A04・A19・A21・A22・A23・A24・A26・A38）。

## 削った・置き換えた物
- go/internal/syncagents/syncagents.go
  - guideNote: 外した節ごとの 1 行・節の目次（tocLine）を出さない。index の形は「節の一覧は `bin/fge guide`・語で引くのは `bin/fge guide <語>`」の 1 行 + 分野の行。topic の形も同じ案内を 1 文足した。外した節の「全部外す」は、一覧が `bin/fge guide` で引けるため。
  - スキル一覧: 1 本ずつの行をやめ、見出し + 「スキルは `.claude/skills/<名前>/SKILL.md`（一覧は `ls .claude/skills`）」の 1 行。見出しは order のテストが使うので残した。
- agents-pack/AGENTS.core.md: `.flix` 表の 7 行（search・context・usages・pattern・--unused・--numbered・--cached）と注、早見表の保守向け 3 行（1 行 1 件 80 字・make と fge・agent-eval を足す）。
- templates/game-starter・game-starter-3d の AGENTS.local.md: ファイルの地図・View の決まり・よく使う口を削除。画風を「仮置き。絵を描く前に自分の画風へ書き換える（/style-interview）」+ 雛形の縛り 1 文へ縮小。git rm の行・絵の道・落とし穴・Doc の欄は残した。
- テスト: syncagents_test.go（スキル一覧・引き方の期待）・index_test.go（目次の期待を 1 行の案内へ）。

## 前後（雛形を sync した AGENTS.md）
- 2D: 25,790 B・約 8.1k tok → 13,962 B・約 4.4k tok
- 3D: 26,478 B・約 8.3k tok → 14,459 B・約 4.6k tok（tok は和文 1 字 1・ASCII 3.5 字 1 の概算）

## テスト
`cd go && go test ./internal/syncagents/ ./internal/scaffold/ ./internal/status/ ./internal/agentdocs/` 緑。

## 残り・注意
- syncagents.go の skillDescription・triggerSentence・shortTrigger は AGENTS.md では使われなくなった（テストだけが呼ぶ）。消すかは別で判断。
- Studio の server/src/NewGame.flix が AGENTS.md の組み立てを持ち直している（Makefile の check-agents-parity）。出力の形が変わったので Studio 側も同じ変更が要る。
- scaffold の WithStyleNote が新しいゲームの画風の見出しの下へ「最初に決めて、ここに」の 1 行を足す。仮置きの文面はそれと重なるが、status の促しはこの文字列を見るので残してある。
