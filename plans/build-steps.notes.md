# build-steps 引き継ぎメモ

## 段 1 分ける（完了）
- 2 回目の jsonl から jq で 51 手の tool_use と結果の長さを抜き、`build-steps.appendix.md` に 1 手 1 行で置いた。分けの数: 起動 1・文書 3・テンプレ読み 6・片付け 8・API 6・書く 5・コンパイル 4・描き 8・測り 3・仕上げ 7。
- 見つけた事: hook の空振りが 2 手（#13 cat 全文・#20 python の中の heroBox）・guide 3 本を 1 手に打って 33KB を逃がした（#3）・★（8,000 字超）6 手・engine の bench の実例を探す 4 手（#7-9・#12）。
- 費用は 1 手約 $0.055。30 手でも約 $1.4〜1.7 で $1 は手数だけでは届かない（逆算: cache read $0.30/M・書き込み $6/M・出力 $15/M）。

## 段 2 比べ・段 3 計画（完了）
- 案 7 本（R・T・D・F・H・N・G）。重なりを引いて 51 → 約 26（ばらつき ±5）。効く順は R(-9)・T(-6)・D(-6)・F(-3)・H(-2)・N(-1)・G(-1)。
- 人に聞く 5 つ: 順・D/F を道具にするか・$1 の線・R の見本の置き場・試しの 1 本。
- 未確認: guide の `Mod.名前` 実在の検査が既にあるか（check-refs）・ゲームの Makefile に task を 1 口にする所があるか。段 1 の最初に引く。
- 手数の分けは主な目的で決めたので、1 回目の表と分けの境（片付けと書く・仕上げと片付け）で数が 2〜3 ずれることがある。

## レビュー 1 回目（opus・72 点）
- 必須: ① R の -9 は甘い（#3-5 は G の穴・#9 の見本読みは残る）→ R -4 前後・合計 -19〜-24 で 27〜32 手。docs だけの版では 30 に届かない見込みを §4 の 1・2 に書く。② ★ #3 は 33KB が file に逃げ頭 2KB だけ文脈に乗った（★でない）→ G・R の費用の減りを直す。③ 抜け: ゲームの `refactor search` が engine の pub を引かない（atan2 0 件・engine では Num.atan2 が出る）→ #7・#8・#12・#29 の grep の元。N の手書きの表より「0 件なら engine の pub を出す」を既存の口の直しで。④ 抜け: #32-33 は palette の写しが古いまま test が落ちた＝生成物の依存の穴。F の 1 口より test/check の前に古い生成物を作り直す（中で分ける）。#48 `fge lint` が task 一覧を出すだけの UX の穴も。⑤ 費用の見方: 主因は手数より文脈の膨らみ（平均 102k vs Unity 33k・終わり 142k vs 52k）と出力 40k（Unity 15k）。先頭 32k の差は約 $0.13。合格に「終わりの文脈・出力のトークン」を足す。⑥ H は #20（python の中の語を grep と誤判定・壊れた途中で resolved の索引を作ろうとした）がバグ直し、#13（初回だけ止める→答えを付けて通す）は決まりの変更＝人の決めに分ける。⑦ R の置き場は engine-skeleton-recipes の「部品・テクニック集」と重なる。bench（測る役）に見本の役を足さず、そちらの置き場に合わせるか先に決める。⑧ 本番 1 本（±5）で 30 の合否を決めない: 付録の番号ごとに「直した穴の手が消えたか」で判定。
- check-refs は `make lint-doc-refs`（bin/lint-rules/check-refs.json）がある。時間 10 分は API 7.0 分＋道具 3.3 分で、30 手なら約 7 分の見込み（計画に書く）。

## 第 2 版（レビュー 1 回目の必須 8 を反映）
- R を -9 → -4（#3-5 は G の穴・#9 の実例読みは残る）。#3 は ★ でない（file に逃げ頭 2KB）→ ★ は 5 手。合計 -19〜-24・着地 27〜32。docs だけの版（R・T・H・G・N）は -15 で最初の本番では 30 に届かない、と §0・§4 に書いた。
- 抜けを足した: S（`refactor search` が 0 件なら engine の pub から近い名前・-3）・P（古い生成物を test・check の前に作り直す＋`fge lint` の UX・-3）・L（lint を PostToolUse で前に）。F は P・L へ置き換え。H は H1（#20 バグ・相談なし）と H2（#13 決まりの変更・人の決め）に分けた。
- 費用の式を §1 に（手数×平均の文脈×$0.3/M＋終わり×$6/M＋出力×$15/M）。$1 には終わり約 60k・出力約 20k。計画の中の手（★ を読まない・python の書き換え 16k 字を小さく）を先に。判定は付録の番号ごと・総数は参考。
- R の置き場は engine-skeleton-recipes と重なるので §4 の 4 を保留（Crowd を指すだけの版と先に比べる）。check-refs は `make lint-doc-refs`。段 1 は約 2〜3 時間。

## レビュー 2 回目（opus・84 点）
- 1 回目の必須 8 つは全部直った。費用の式（28 手・平均 70k・終わり 105k・出力 30k → $1.67）は検算で合う。
- 残る必須: ① H2 を docs の版の -15 に数えているのに段 3（道具）に置いている → どちらかにそろえる。② docs の版の R は -4 で数えているが、段 1 で入れるのは「Crowd を指す」版（-2）だけ → docs の版は約 -13・着地約 36 と書く。③ §3 の頭「本番は最後に 1 回」と §4 の 2a「本番 2 本」が食い違う。④ P: palette・doc-schema はゲームの task なので、engine が「古いか」を汎用に知るには task の入力と出力の宣言が要る（project.json の tasks に inputs/outputs を足す＝宣言の形の変更）。決め打ちにしない形を書き、人の決め 7 に含める。⑤ L: 実録の #22・#26・#50 は python の heredoc（Bash）で直していて、PostToolUse の Write|Edit では発火しない → matcher に Bash を入れるか、lint を check/test の頭に寄せるかを書く。

## 第 3 版（レビュー 2 回目の必須 5 を反映）
- H2 は段 3（段 4 の道具）に置き docs の版から外した。docs の版は R の Crowd を指す版 -2・T 6・H1 1・G 2・N 1 = -12（D の docs 版を足し重なりを引いて約 -13〜-15・着地 36〜38）。道具の版は S 3・P 3・D 3・L 2・H2 1 = -12、全部で -19〜-24（27〜32）。
- 本番は 2 本（1 本目: docs の版の後・2 本目: 道具の後）にそろえた。P は project.json の tasks に inputs / outputs の宣言を足す形（決め打ちしない）を §2・人の決め 7 に。L は PostToolUse が Write|Edit だと python heredoc の Bash（#22・#26・#50）で発火しない→おすすめは check の頭に lint の速い規則（人の決め 9）。
- 合格線は $1.5 を正式にし、終わり 60k・出力 20k（約 $1.1）は目標として置いた（人の決め 3）。H2 の決めに「hook の動きが変わる」を明記。

## 段 1 実装: 調べ
- 触る所: go/internal/hooks/guards.go（H1）・agents-pack/guide/{input-platform,perf2d}.md（G・R）・bin/lint-rules/explain-error.json（N）・templates/game-starter/AGENTS.local.md（T の文）・D は docs/テンプレの形。
- H1 済み（build-steps-s1 f2d9d17c9: searchfirst/searchnudge で heredoc 本文を除く・試験 2 本）。次は G。
- G 済み（266d4026e）: input-platform の起動の引数の行を 1 行目へ。出力上限（8 件・20 行）は docsearch.json に既にあり前倒し不要。worktree は engine_full/artifact の fpkg が無く check-refs が落ちる（seed の穴・main から cp した）。
- H1 の穴（cat <<EOF | bash）176b3c01f・N 済み（120aa972c）。Vector.sum・List.sum は標準に在る（0.80）ので足さず。
- R 済み（9b308ba0a）: perf2d の MultiMesh2d の行に bench/crowd2d/src/Crowd.flix と bench/sprite_stress/src/Bench.flix を指す。
- D の docs 済み（fcbffd9a3: guide tools に 3 行）。調べ: 配る物に組んで確かめる実例を置く既存の仕組み（BENCH_TEST_DIRS・templates 丸ごと配る・docs のコードを組む門は無し）。

## 段 1 実装: 済み
- 枝 build-steps-s1（未 merge・未 push）。H1（4 コミット）・G・N・R（swarm2d_example に変更）・D の docs（guide tools に 3 行）・T の文（game-starter の AGENTS.local.md の「見本の部分」＋ make new-game の案内 1 行・試験 2 本）。
- 門: go test hooks・scaffold 緑・check-docs-sync 緑・new-game-check 緑（産まれたゲームで lint-doc-refs も緑）。`make lint ONLY=jargon` の全量は元から 20 件赤（今回の変更の前後で同数・新しい行はコミット時の検査が緑）。ルートに `make lint-doc-refs` は無くゲーム側の口。
- 残り: T の本体（テストを 1 ファイルへ・実在の検査）は段 2。bench は配らず、短い実例 bench/swarm2d_example を配る（人の決め 12-04）。worktree-seed が engine_full/artifact を作らない穴。
