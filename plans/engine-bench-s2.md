# S2 中盤（S1 の終わり → flow の e2e が初めて通る）の記録と打ち手

出所: Claude Code の jsonl を python3 -I で抜いた（scratchpad の `s2win.py`・`big.py`・`res.py`・`tl.py`）。読むだけ（java・make は回していない）。
.flix に grep は使っていない。engine の grep は md・json・go のみ。

## S2 の終わりの判定

tool_result に `ok e2e/<名前>.flow: <N> フレーム`（`bin/fge flow run` / `make flow` の成功行）が初めて出た所。
`flow check`（JVM なしの文法検査）の ok は数えない。RPG では最初の run に FAIL が 3 件混じっていたので、全 flow が緑になった所も併記する。

## 事実の表（flix）

| | RPG | プラットフォーマー |
|---|---|---|
| S1 終わり | 24.0 分・応答 97 | 9.6 分・応答 57 |
| S2 終わり（最初の flow run の ok） | 32.5 分 | 18.6 分 |
| **S2** | **8.5 分・応答 57・出力 28k トークン・cache 読 9.1M** | **9.0 分・応答 41・出力 48k・cache 読 12.2M** |
| 全 flow 緑まで | 33.5 分は「最初の run で落ちた shop・inn の 3 FAIL が緑になった所」で、S3 計画の 36.5 分（10 本の最後の ok = wipe）とは定義が違う。**この計画は S3 と同じ定義（ゴールの一覧の最後の ok）に統一し、実測の時刻は A' で取り直す**（記録では 36.5 分） | 同じ（最初の run で 4 本とも ok） |

PF は S2 の 1 応答あたりの出力が重い（1.17k vs RPG 0.49k）。art/gen_stages.py・gen_sprites.py を python で書く時間（10.2〜12.8 分）が 2.6 分あるため。

### 道具の分類（S2 内の呼び出し回数）

| 分類 | RPG | PF |
|---|---|---|
| engine を見る（~/Desktop/flix_game_engine 側へ grep・ls・cat） | 13 | 5 |
| 読む（ゲーム内） | 15 | 6 |
| 置換で直す（perl・python） | 10 | 13 |
| 描き出し（render） | 2 | 4 |
| api/guide/refactor | 6 | 0 |
| flow 実行 | 2 | 2 |
| test | 0 | 2 |
| 書く（snd.star・flow・flix・py） | 3 | 5 |
| その他（swap の `--help`、cp、task doc-schema、update_plan など） | 11 | 5 |

### 往復の原因（時刻つき・記録の分）

1. **音の「採用」の口探し（行き止まり）**: RPG 26.5〜27.0 の 9 呼び（0.5 分）・PF 14.4〜14.7 の 6 呼び（0.3 分）。**この原因は snd-wiring.md が持つ（下の「担当範囲」）**。
   手順は同じ。`cp atelier/sfx/*.wav assets/sfx/` が asset-guard（`bin/lint-rules/hooks.json` の hook-asset-guard）で止まり、
   文言の「採用は swap で」に従って `bin/fge swap --help`（無い・全サブコマンドの使い方が出る）→ `bin/fge --list | grep swap`（無い・adopt しか出ない）
   → engine の docs・go・mk へ grep ×5〜6（`atelier/archive`・`promote` を探す）→ 諦めて project.json の `sounds[].path` を `atelier/...` へ書き換え（RPG 27.0 の独白「採用は人が dashboard でする手順」）。
   書き換えた後は `doc-schema` の「3 つの置き場でそろっている」で通る。ゲームの側は結局 atelier/ を指す形で足りた。
2. **engine の templates/rpg-starter を見に行く（snd.star・bgm の書き方）**: RPG 24.1〜24.2 の 3 呼び、PF 13.7・14.0 の 2 呼び（`sed -n 70,200p .../rpg-starter/art/bgm.snd.star`・`tail -5 art/sfx.snd.star` で `main()` の置き方を確かめた）。
   PF は `main()` を足さずに `snd build` して 1 回失敗（14.0 → 14.0）、sfx の出力先 `//assets/sfx/` を `//atelier/sfx/` へ直して再実行。
   game-starter には `art/` が無いので、音の書き方の写経元がゲームの側に無い。
3. **描き出し → 画像を読む → 直す**: RPG 27.4〜28.6 の 9 呼び（`render` → 4 枚を Read → 自作 montage.py（`which magick`・`bin/fge images --help` を経て 28.1〜28.3）→ 表紙の終了文言と town の位置を直す）。
   PF 13.1〜13.6 と 16.8〜17.9 の 10 呼び（render 4 回・画像 Read 6 回・自作 sheet.png）。確かめとしては要る往復だが、画像を 1 枚ずつ読む・合成を毎回自作するのが重い。
4. **flow の書き方を探す・まとめて書く（RPG のみ）**: 28.7〜29.4 の 8 呼び（`bin/fge guide flow | head -30`・engine の `docs/flow.md` へ grep ×2・`refactor search continueGame/snapshot/fromText`・E2e.flix に `saveRoundTrip` を足す）。
   30.0 に 10 本の flow を 1 つの Bash で `cat > … <<EOF` したら 120 秒で打ち切られ（TaskStop 32.1）、**2.0 分が空いた**。files は 13:20 に書けていたのに待った（原因は未確認。heredoc の `EOF` の引用の違い（`<<'EOF'` と `<<EOF` が混在）が疑わしい）。
   PF は S1 の template にあった e2e/ を足すだけで、2 呼び（18.5・18.6）で ok。
5. （S3 側へ食い込む分）最初の flow run の FAIL: shop（`expect weapon=club&now=Shop` が `now=Say` で立たない＝選択の前に会話が 1 つ続く）・inn（saveload: `App.withFlow` の `saveRoundTrip` 宣言が無い → 宣言後、読み直しで y が 8.0 → 7.0 とずれた）。32.5 → 33.5 の 1 分・約 7 応答。
   flow check は FAIL に「`saveload はゲームの flow の表（App.withFlow）に saveRoundTrip が無い（宣言済みなら make flow-vocab）`」と出していた。vocab.json が古い注意が出ても、直さずに run へ進んだ。

### 回数の上位 3 つ（原因別・呼び出し数）

| 順 | 原因 | RPG | PF |
|---|---|---|---|
| 1 | 描き出し→画像→直す・合成の自作 | 9 | 10 |
| 2 | 音の採用の口探し（行き止まり）＋ rpg-starter の snd.star 参照 | 9 + 3 = 12 | 6 + 2 = 8 |
| 3 | flow の書き方探し＋ run の FAIL 直し（＋ 2 分の空き） | 8 + 7 = 15 | 0 |

（上位は 1 位が RPG なら flow、PF なら描き出し。2 本に共通するのは 音の採用の口探し 1 つだけ。）

## 比べる相手（同じ段の定義: 自前のテストを書いて、初回の実行から全部緑まで）

| | 道具 | 初回の実行 → 緑 | 応答 | 分 |
|---|---|---|---|---|
| Godot RPG | `Godot --headless --script tests/run_tests.gd`（SceneTree のスクリプトでゲームを動かす・自作）。画像は自作 sheet.gd で 1 枚へ | 15.4 → 20.5（fails=0）。途中 fails=5（NPC 登場・イベント中は操作不可）を 3 往復で直す | 18 → 33 = 16 | 5.1 |
| Unity RPG | 自作 AutoTest.cs をアプリへ入れ、ビルドして実行（RESULT: 72 passed 2 failed → 76/0 → 82/0） | 21.8 → 26.5（遊び通し分）、足した検査を含めて 30.8 | 24 → 30 = 7（82/0 まで 12） | 4.7〜9 |
| Godot PF | `Godot --headless` の自作 tests.gd（物理・ボット）。1 回ハング（13.2 → 18.2 の 5 分・TaskStop） | 13.2 → 23.2（53/0）→ ボットでステージ完走 28.4（55/0） | 13 → 31 = 19 | 15（ハング 5 分込み） |
| Unity PF | 自作 AutoTest.cs＋ build_and_test.sh | 13.4 → 16.3（64/0） | 18 → 25 = 8 | 2.9 |

要点:
- Godot・Unity は音と絵と遊び通しのテストを S1 相当（コードを書く）の中で済ませ、**音の採用・render・flow といった「別の口」を引く往復が無い**。
  engine を見に行く呼び出しは 0（自分のコードだけを再読）。
- flix の S2 は「音の採用・描き出しの確認・flow」の 3 つの口を初めて引く段で、RPG 57 応答 vs Godot 16・Unity 7〜12 は同じ作業量ではない。
  比べるなら、flix の S2 のうち **口の引き直し（上の 1・2・4 = RPG 約 30 呼び・PF 約 14 呼び）** が上乗せ分。
- 遊び通しの確かめ自体の往復は、flix の RPG 2 回（最初の ok と FAIL 直し）に対し Godot RPG 3 回・Unity RPG 2〜3 回・Godot PF 5 回で、むしろ少ない。flow の道具は効いている。

## 文脈に残った大きい tool_result（上位・字数 × 以後の応答数）

字数は jsonl 上の文字数（画像は base64 で、重さの指標ではない。トークンでの数え直しは表の下）。残りの応答数は S2 の終わりまで。

RPG（S2 の tool_result 合計 446k 字・62 件・応答 154 まで）:

| 字数 | 中身 | 残りの応答 | 字数 × 残り |
|---|---|---|---|
| 141k | debug/town.png を Read | 30 | 4.2M |
| 114k | debug/talk.png を Read | 29 | 3.3M |
| 80k | 自作 m1.png（合成）を Read | 25 | 2.0M |
| 48k | debug/battle.png を Read | 29 | 1.4M |
| 3.8k | rpg-starter の snd.star を head | 55 | 0.2M |
| 3.6k | `refactor outline`＋grep | 3 | 0.01M |

PF（合計 353k 字・43 件・応答 98 まで）:

| 字数 | 中身 | 残りの応答 | 字数 × 残り |
|---|---|---|---|
| 69k | debug/run.png | 30 | 2.1M |
| 53k | debug/title.png | 30 | 1.6M |
| 62k | 自作 sheet.png | 7 | 0.4M |
| 75k + 71k | debug/hurt.png を 2 回 | 4・3 | 0.5M |
| 3.7k 以下 | テキストの出力は全部これ以下 | | |

- 字数は base64 なので重さの指標にならない。**トークンで数え直し**: 画像 Read の直後の応答で文脈が増えた量は 1 枚あたり約 1.1k〜1.9k トークン（RPG 1,057・266、PF 1,856。記録の usage の input＋cache の差）。RPG の画像は 4 枚（合成を含めて 3〜4 枚が減らせる）。
- 見積もり: 4 枚 → 1 枚で減るのは約 3 枚 × 約 1.5k ＝ 約 4.5k トークン。残り約 30 応答に乗って約 0.14M＝S2 の cache 読 9.1M の **約 1.5%**。文脈の量では効かない。
- flow・render・check の**テキスト出力は 1 件 4k 字以下**（flow run は 1 本 3〜6 行、check は `tail -40` 済み）で、絞る余地はほぼ無い。
- したがって画像の打ち手を推す理由は文脈の量ではなく、**合成の自作の呼び（RPG 4〜5・PF 2）と画像 Read の件数（4〜6 → 1〜2）**。

## 担当範囲（他の計画との分け）

| 物 | 持つ所 |
|---|---|
| asset-guard の「採用は swap で」の文言（`bin/lint-rules/hooks.json`・`go/internal/snd/spec.go:106`・`go/internal/px/spec.go:280` の 3 か所）。無い口の名前を文言に残さず、「atelier/ の WAV は sounds の path にそのまま書いて鳴らせる・assets/ へ写す採用は人が Studio」とする | **plans/snd-wiring.md**（§2・§5-6 ①）。S2 には持たない |
| game-starter（と -3d）の art/ の最小例（sfx・bgm の star・登録済みの project.json） | **plans/snd-wiring.md**（§2）。別に雛形を足すと SoundNames が入った時に二度直す |
| check の出力の直し方 | cost.md の D。S2 とは重ならない（flow の FAIL の行の形だけ D と同じ「規則 id・path:行・直し方 1 行」にそろえる） |
| 複数ファイルの heredoc で 2 分止まった件（RPG 30.0〜32.0） | engine の打ち手から外す。S3 の `rm -i` の 120 秒止まりと同じく bench の端末側の疑い。bench の環境の直し（`rm` の別名を外す・heredoc の stdin）として cost.md の測りの前提に 1 行 |

理由: 測りの起点 s1end-b は音が S1 で済んでいる（`art/*.snd.star` が書かれ、`atelier/` に WAV があり、`project.json` の `sounds[].path` が `atelier/...`、`AGENTS.local.md` に音の決まりあり）。
S2 を流しても swap 探し・rpg-starter の参照は 0 呼びで差が出ない。音は snd-wiring §4（S1＋S2 で音の呼びを数える）で測る。

## S2 の打ち手（2 つだけ測る）

| # | 打ち手 | 種類 | 承認 | 消える見込み（根拠） |
|---|---|---|---|---|
| 3 | 描き出しの合成を道具にする。複数の場面を描いた時、`bin/fge render` が並べた 1 枚（`debug/sheet.png`）も既定で書き、最後の 1 行で案内する（新しいフラグ `--sheet` より引かれやすい。`bin/fge images` は追跡中の画像の大きさの表で、合成の口ではない）。`bin/fge render --help` と guide の 1 行も | **go（新しい出力）** | 人の承認 | 合成の自作 RPG 4〜5 呼び（`which magick`・`images --help`・montage.py 自作 2 回）・PF 2 呼び。画像 Read の件数 4〜6 → 1〜2。文脈の量は約 1.5% なので推す理由にしない。確かめは弱まらない（見る絵は同じ） |
| 4 | flow の最初の run の FAIL と、engine の docs/flow.md へ引きに行く往復を消す。(a) **`flow run` の中で vocab を自動で書き直す**: 古ければ run が `E2e.vocab` を先に流して vocab.json を書き直し（run は既に JVM を立てる）、その後の check の FAIL（`saveload` を書いたのに `App.withFlow` に `saveRoundTrip` が無い、など）**だけ**で止める。「古い」そのもので止めない（`suggest.Stale` は src に新しい .flix が 1 つでもあれば立つので、S2 のようにゲームの .flix を直し続ける段では毎回誤って止まる）。出力の行は D と同じ形（規則 id・path:行・直し方 1 行）(b) `agents-pack/guide/test-flow.md:13` と `3d-walk.md:15` の「engine の `docs/flow.md`」への案内（ゲームに配られないファイル）を外し、要る行（.flow の動詞の表: `start tap hold release wait until expect drive mark run saveload walk face` と設定の `fps ready`、各 1 行の意味と書き方）を**その場に一般の形で**書く。ゲーム固有の例（`now=Say`・`wait 2.5` など）は書かない。置き場は `bin/fge flow --help` か test-flow.md | (a) **go 小** (b) データ（配る AGENTS.core ではない） | (a) 人の承認 (b) 不要 | engine の docs/flow.md を引く呼び 2（RPG）は (b) で確実に消える。FAIL 直しは下の「FAIL の数え方」の類ごとに数える |

engine（engine/・engine_world）の拡張は要らない。

## スパイクの測り方（第 3 版）

- **起点**: `~/Desktop/engine-bench/spike/s1end-b`（RPG のみ。PF の写しは無く、PF は後回し）。
- **基準 A' は 1 組を S2・snd-wiring・S3 で共用する**: 打ち手なしで s1end-b から RPG 2 本。engine の commit を固定し（commit id を計画に書く。間に D・P1 など別の打ち手が入ったら取り直す）、3 つの計画が同じ 2 本を比べる。S2 だけ別に取らない。
- **ゴール**: 「お題の遊び通しを覆う flow の一覧が全部緑」。一覧は title・walk・talk・shop・inn（saveload）・battle・wipe・event・boss の 9 本（s1end-b に title・walk は既にあるので、**既存を作り直して一覧の意図を満たす**ことを頼み文に書く。既存が緑のまま残ると 0 手で立つ）。終わりは「一覧の最後の `ok e2e/<名前>.flow`」の時刻（S3 の「全 flow が通った所」と同じ定義）。
- **写し 2 か所（S3 が要る）を頼み文に書く**: ①最初の flow 緑（最初の `ok e2e/*.flow`）の所 ②一覧が全部緑の所、でそれぞれゲームのフォルダを写す（`s2a-first-ok`・`s2b-all-green` のように名前を決めておく）。S3 は ② から始める。
- **本番**: A' 2 本 → 3＋4 を 1 つの jar に入れて 2 本（計 4 本）。分けるのは、片方の合否が落ちた時の原因分けにだけ要るので、その時に足す。java は 2 本まで同時。
- **見る値**: 応答・分・cache 読、画像 Read の件数（`debug/*.png` と、自作の合成 png も数える。数え方を揃えるため区別して 2 つ書く）、合成の自作の呼び、engine の docs/flow.md を引く呼び、FAIL の類別の件数、絵を直した数（表紙の文言・町の位置のような直し）。
- **FAIL の数え方（「半分以下」では測らない）**: S2 の flow の FAIL を原因の類で数える。
  - 書き方（shop の `expect weapon=club&now=Shop` が、選択の前に会話が 1 つ挟まって立たなかった類）
  - 宣言（`saveload` を書いたのに `saveRoundTrip` の宣言が無い類）
  - **本物の不具合**（saveload の読み直しで y が 8.0 → 7.0 とずれた類。門が見つけた物で、減らすべき物ではない）→ 別に数え、合否の数に入れない。
  - 合否は「書き方・宣言の FAIL の呼びが 0」。A' で書き方・宣言の FAIL が 0〜2 呼びしか起きなければ差は揺れだけで決まるので、その時は FAIL の線を合否から外し、docs/flow.md を引く呼び 0 だけを 4 の合否にする。
- **合否の線（2 本ずつ・どちらの本でも満たす）**:
  - 3: 画像 Read ≤ 2 件・合成の自作 0 呼び・**絵の直しの数が A' と同じ**（確かめが弱まっていない）。
  - 4: engine の docs/flow.md を引く呼び 0・書き方・宣言の FAIL の呼び 0（上の例外を除く）。
  - 応答数・分・cache 読は揺れが大きい（S1 の A と B で 97 → 65）ので参考値で、合否には使わない。
  - 「門の止めた規則の集合」は S2 の終わり（flow 緑）では pre-commit の門が走らないので S2 の合否から外す。門の比べは S3（commit まで）が持つ。

## 人へ聞く点（推しつき）

1. **render のコンタクトシート（打ち手 3）に go の口を足すか。** 推し: 足す。ただし新しいフラグではなく、複数場面の時に `debug/sheet.png` を既定で書き、最後の 1 行で案内する形。理由は文脈の量（約 1.5%）ではなく、合成の自作 4〜5 呼びと画像 Read の件数。効きが小さいと見るなら見送り、flow（4）だけ測る。
2. **flow run の中で vocab を自動で書き直し、check の FAIL だけで止める（4a）を足すか。** 推し: 足す（go 小）。古さそのもので止めると毎回誤って止まる。出力は D と同じ形。
3. **測りの起点を s1end-b（RPG のみ）に限るか、PF の S1 を 1 本流して写しを作るか。** 推し: まず RPG だけ。PF は S2 が 41 応答と軽く、flow の往復もほぼ無い（打ち手 4 の効きがそもそも無い）。
4. （参考）`flow run` は 1 本ずつ JVM を立てる。9 本を回す手間が気になるなら複数・全部（`e2e/*.flow`）を 1 つの JVM で流す案はあるが、今回の測りには入れない。

## 人の決め（2026-12-07）
- 推しどおり: render のシートを既定で書く・flow run の中で vocab を書き直し FAIL だけで止める・guide に .flow の動詞の表。測りは RPG だけ。
