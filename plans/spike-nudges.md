# spike-nudges: hook の案内・サブエージェント・考える時間の調べ（e1・e2・d2）

測りの材料と手順は plans/spike-nudges.notes.md。担当は読むだけ・測るだけ（java・go・make は回していない）。
赤の中身は plans/fix-loop.md・書く量は plans/write-volume.md が扱う。ここでは扱わない。

## 1. 分かったことの表

| 調べ | 数字 | 読み |
|---|---|---|
| S1 の時間の中身 | 本体 22.5・21.2・19.0 分のうち、出力を書く手が約 8 割。30 秒以上の手 9・13・12 手で 9.4・10.8・9.5 分（47〜59%）、**e1 の 1 手を除き全部が 2.5k トークン以上の長い出力** | 「考える時間」は考えているのではなく長い出力を書いている時間。thinking は記録に無い（redacted）。隠れた考えは 1 手あたり約 200 トークン（出力の 15〜35%・3〜6 分と見積もり） |
| 会話の圧縮 | e1 は S1 の直前に文脈 339k で圧縮（17:36:31→17:38:12 の 100 秒・S1 の 7%）。e2・d2 も S1 の時点で 327〜366k | 圧縮は文脈が 350k 近くで起きる。S1 に 3 割の余裕しかない |
| cache read の山 | S1 窓の cache read 23.0M・19.0M・16.7M。文脈の出発点 85k + 最初の 3 分の読み（結果 117〜170k 字・文脈が 85k→約 205k）が、以後の約 90 応答ごとに読み直される ≈ 15M ≈ 65% | 費用の的は「案内の字」ではなく**最初の 3 分で読む量**（e1: `cat src/View.flix src/ZOrder.flix …` 14k 字・`cat src/Game.flix …` 14k 字 など、どうせ書き直すテンプレの雛形を丸ごと読む） |
| check の知らせ | e1 3・e2 5 回。根のある赤 4 件は全部従った（3 件は次の 1 手・1 件は 3 手後）。従わなかった 2 件は両方 View.flix の Type 14 件（palette の余波で後で書き直す赤）。OK の 2 件は動く物なし | spikestat の「従った 0」は数え方の問題（`fge check` を打つかを数えている。知らせは答えを運ぶので打たずに直す）。知らせの文・時機は悪くない |
| search の知らせ | 11 件のうち 7 件が誤爆（e1 5・e2 2）。`bin/fge check 2>&1 \| grep -A6 'Battle.flix'` や heredoc で書く手の末尾の check \| grep を「名前の検索」と数える。e1 の「31 回目」は本物の検索 3 回ほど | 読み流されて当然（従った 1/11）。直すのは hook（Go） |
| 拒否（PreToolUse） | e1 4・e2 4・d2 2。engine .flix の直読みは d2 17 → e1 7・e2 6。拒否のうち本物の読みの止めは e1 3・e2 3（2 回目で通る作りなので 1〜2 手の回り道）。誤爆 2（e1 17:23:47 は直す手そのものを止めた・e2 17:18:24 は palette を書く python 1,985 トークンを捨てた） | api-first は効いている（直読み 6 割減）。穴と巻き込みは小さいが確実 |
| 案内の字の費用 | check 0.5〜0.8k 字・search 0.6〜2.3k 字・拒否の本文 1.3〜7.7k 字。cache read 換算で案内は各 0.1% 前後・拒否の本文でも約 1% | 字数を削る価値は無い |
| サブエージェント | 絵 13〜15 分・音 4〜4.5 分・批評 1 分を背景で 2〜3 本。出力 103〜115k トークン・cache read 5.4〜7.7M。本体の待ち 0・結果の読み直し 6.6〜8.2k 字。直列なら 18〜20 分足し | S1 の道の上にない。「ゲームがそろうまで」を約 18 分縮める。1 応答あたりの文脈が小さく（100k 対 235k）費用も得 |
| 進み具合の道具 | update_plan 2〜3 回・返り 21〜100 字。silent_turn_reminder 7〜12 回・15 字/手 | 無視できる |

## 2. 拒否の回り道を 1 件ずつ（e1・e2。d2 は前のビルド）

| 担当・時刻 | 止めた手 | 止めた理由 | 次の手 | 損 |
|---|---|---|---|---|
| e1 17:23:47 | `sed -i … && python3 $S && bin/fge check \| grep -v 'View.flix\|World.flix'` | check の絞り込みを grep の名前検索と取り違え（search-first）。索引は赤で作れず「作れません」だけ返った | 同じ手をそのまま再送（通った） | 1 手 + 直す手が 7 秒遅れ。誤爆 |
| e1 17:25:23 | `find … -name '*.flix' -path '*Json*'; grep -rn 'Json.JObject…' …/SaveFormat.flix` | api-first（SaveFormat の節 2,975 字） | YarnRunner の同じ形の grep + `fge api JsonCodec`（複合） | 続く 1 件へ |
| e1 17:25:25 | `grep -rhn 'Json\.J…' …/YarnRunner.flix; bin/fge api JsonCodec` | api-first（YarnRunner の節）。**複合の拒否が `fge api JsonCodec` まで止めた** | `fge api` を落として grep だけ再送（通った）→ docs/api-digest を awk → `grep 'pub def' $(find … -name JsonCodec.flix)`（`$(find)` の中の .flix は hook が見えず通った＝穴） | 5 手・約 15 秒。JsonCodec を `fge api` で引く代わりに回り道で読んだ |
| e1 17:38:20 | `sed -n 20,35p src/Hero.flix; sed -n … World.flix; grep -n …` | search-first（ゲームの .flix の行範囲読み）→ 宣言の一覧を返した | `refactor show Hero.Hero …` を 3 手 | 従った（意図どおり） |
| e2 17:16:06 | `sed -n 40,219p src/View.flix` | 同上 | `refactor show View.frame …` | 従った |
| e2 17:18:24 | python heredoc で palette を書く + 末尾 `grep -rn '#accent…' src test --include=*.flix` | search-first。**複合の拒否が書き込みごと止め、1,985 トークン（約 17 秒）の出力を捨てた** | `head …` を挟んで同じ書き込みを再送（17:18:46） | 約 25 秒 + 2 手 |
| e2 17:27:01 | `refactor search evalLine \| head; grep -n 'text =' …/YarnRunner.flix` | api-first（YarnRunner） | grep だけ再送（通った） | 1 手 |
| e2 17:38:45 | `sed -n 1,80p …/Flow.flix \| grep '^//'` | api-first（Flow・3,091 字） | `grep -n '^//' …/Flow.flix`（通った） | 1 手。節を返しても同じ読みを繰り返した |

まとめ: 止めの回り道は 1〜5 手・合計 1 本あたり約 30 秒。直した方がよい形は 2 つ: ①複合コマンドの拒否が、止める対象でない書き込み・`fge api` まで巻き込む ②check の出力を絞る `| grep 'X.flix'` を名前検索と取り違える（拒否と知らせの両方）。`$(find …)` の穴は 1 件で、塞ぐ価値は小さい（api の節を先に返すので、通っても節は渡っている）。

## 3. 効く順の打ち手

### A. 最初の 3 分の読みを減らす（文脈の出発点を小さくする）
- 見込み: 最初の 3 分の読み（結果 117〜170k 字）のうち、どうせ書き直す雛形（`cat src/Game.flix src/Main.flix src/World.flix src/Controls.flix src/Res.flix`・`cat src/View.flix src/ZOrder.flix …`・`cat src/dev/Starts.flix …`）が 28〜37k 字ほど。3 割（約 36k トークン）減らせると **cache read −3M 超（−15%）**・応答 −3〜5（読み直しの手）・S1 約 −0.5 分。文脈が 340k に届くまでに余裕ができ、圧縮（e1 100 秒）が S1 の外へ出る見込み。
- 触る所: ①`go/internal/hooks` の line-read 系（複数の雛形ファイルの `cat` を、1 度だけ「新しいゲームの雛形は書き直す前提。`refactor outline` か `bin/fge guide` の骨組みの 1 画面で足りる」と宣言の一覧で返す。search-first と同じ「1 回だけ止めて、2 回目は通す」）・`bin/lint-rules/hooks.json`。②`templates/game-starter`・`game-starter-3d` の README / 雛形の注記（どれが書き直す雛形か）。engine の .flix は触らない。
- 規模: 小〜中（Go 100〜200 行 + テスト + 規約の文 + テンプレの注記）。
- 測り: 次のスパイク（e3 以降）で「最初の 3 分の tool_result の字数」「S1 窓の cache read」「S1 の前の圧縮の有無」（spikestat に追加）。判定: 字数 −3 割・cache read −10% 以上・S1 が d2 並み（19 分）以下。
- 注意: 担当が必要な情報を読まなくなって後で戻る（手が増える）のが失敗の形。S1 の応答が増えたら外す。

### B. 本体の書く作業を、型の骨組みの後で別の担当へ分ける（並列のコード担当）
- 見込み: S1 の本体は出力 130k トークン（約 22 分）を 1 本の列で書く。絵・音は並べて S1 の前に終わっているので、残る山は**コード**。型・Doc の骨組み（Doc・World の型・ZOrder）を本体が先に書き、ファイルの重ならない 2 つ（例: 戦闘 Battle + BattleView、地図・会話・店 Maps + Talk + Shop + MapView）を背景の担当へ渡すと、理屈では S1 −5〜8 分（−25〜35%）・本体の応答 −25〜35・本体の cache read −20% 前後（サブは文脈が小さい）。
- 触る所: 骨組みの章（`agents-pack` のゲーム用 AGENTS。`AGENTS.core.md` には足さない）と依頼文の型・`bin/fge` の案内（機能は道具の出力で届ける）。engine の .flix は触らない。
- 規模: 中〜大（依頼文の型・分け方の指針・実験 2 本）。
- 測り: e3a = 分けない対照・e3b = 分ける。S1・最初の赤の件数・最大の連鎖・応答数・cache read。判定: S1 −15% 以上かつ最初の check の赤が 2 倍を超えない。
- 注意（失敗の形）: 骨組みが曖昧だと check の赤が 2 つの担当の間で割れて直しが増える。型検査は Stop / SubagentStop で走り、他人が編集中の赤で止まる（同じパッケージを 2 人に触らせない決まりと衝突する。ファイルを分けても型検査はパッケージ全体）。**効く見込みは最大だが当たり外れも最大**。A の後に小さな実験で確かめる。

### C. 誤爆の修正（search-first の拒否・search の知らせ）
- 見込み: 1 本あたり応答 −1〜2・約 20〜30 秒（e2 の書き込み捨て 17 秒・e1 の直す手の拒否）。search の知らせ 7/11 の誤爆が消えて、本物の知らせだけが残り、読まれる。cache read は小さい（−0.2%）。
- 触る所: `go/internal/hooks/searchnudge.go`・`searchfirst.go`（`nameSearchOf` の grep の入力が pipe（`bin/fge check … | grep`・`make … | grep`）の時は数えない。複合コマンドで、止める対象でない書き込み・`fge api` が混ざる時は、止めずに（deny でなく）additionalContext で返す）。engine の .flix は触らない。
- 規模: 小（Go 数十行 + テスト 4〜6 本）。
- 測り: 上の 2 件の command を hooks_test の入力にして、拒否・知らせが出ないこと。次のスパイクで「search の知らせの誤爆率」を spikestat に足す。

### D. spikestat の「従った」の数え方を直す（測りの修正・費用ゼロ）
- 見込み: 減らない。以後の比べで check の知らせを「効いていない」と誤判断しない。
- 触る所: `~/Desktop/engine-bench/spike-stat/spikestat.py`。従った = 次の 3 手以内に、知らせのファイルへ Edit/Write/sed -i したか（check は `fge check` でなく）。hook の誤爆（search の知らせが check \| grep の手に付いた）も別に数える。
- 規模: 小。

### E. api-first の拒否を「節の後は自由に」へ寄せる（優先度低・engine の .flix は触らない）
- 見込み: api-first の止め 4 件は全部、2 回目に同じ読みを再送して通した（search-first の本物 2 件は索引へ従った）。節を返した後も本文を読むので、止めは 1〜2 手の遅れだけで、減るのは本文の拒否の文脈（約 1%）。
- 案: 節を返す形を拒否（deny）から additionalContext へ変え、読み自体は通す（節が先に文脈に入る）。ただし WhyNot に「許可の確認を飛ばさない」とあり、読みが大きい（300 行超の cat）時の止めが無くなる。止めた後 2 手で済んでいるので**今は変えない**。
- 規模: 小（効果が小さいので保留）。

## 4. 変えないこと・決め事
- check の知らせ（plans/check-watch.md の段 A）は**そのまま**。根のある赤には 100% 従った。d2（知らせなし）と S1 を比べても、知らせで縮んだかは 1 本ずつでは言えない（e1 22.6・e2 21.1・d2 19.0 分）。縮みの根拠にはせず、「担当が答えをそのまま使う」ことだけを確かめた。
- サブエージェントの絵・音は今のまま。S1 を縮める道具ではなく「ゲームがそろうまで」を約 18 分縮める道具。
- `AGENTS.core.md` には足さない。テンプレは game-starter・game-starter-3d だけ。engine 拡張（engine の .flix）の相談が要る物は無い。
