# engine-bench-s2 レビュー 1（読むだけ・opus）

対象: plans/engine-bench-s2.md・.notes.md。突き合わせ: engine-bench-cost.md「区切りで進める」以降・snd-wiring.md。check-fix-hints.md は未作成（D の中身は cost.md の「D の中身」節で見た）。
確かめた事実: `bin/lint-rules/hooks.json:90` の assetGuard 文言「採用は swap で」・同じ文言が `go/internal/snd/spec.go:106`・`go/internal/px/spec.go:280` にもある。game-starter・game-starter-3d に `art/` は無い。`~/Desktop/engine-bench/spike/s1end-b` の中身（下の 4）。

## 点数: 68 / 100

| 軸 | 点 | 一言 |
|---|---|---|
| 事実の取り方（時刻つき・分類・比べる相手） | 22/25 | 原因ごとに時刻と呼び数がある。Godot・Unity との段の定義をそろえたのも良い |
| 根拠の数え方 | 12/20 | 画像の重さを jsonl の字数で数えている（下の 1-2）。打ち手 3 の効き目が過大 |
| 打ち手の筋 | 15/20 | 1 は正しいが snd-wiring と二重。3 は呼び数で見ると妥当、文脈の量で見ると小さい |
| 種類の分け（データ・go・engine 拡張） | 8/10 | おおむね正しい。1 の go 側 2 か所が抜け |
| 測り | 6/20 | 写しの s1end-b では原因 1・2 が再現しない。合否の線が無い。PF の写しが無い |
| 決まりとの整合 | 5/5 | AGENTS.core に足さない・テンプレは game-starter 2 本・engine 拡張なし、を守っている |

## 1. 直すべき点（上から順に）

### 1-1 測りの起点 s1end-b では、打ち手 1・2 の効き目が測れない（最重要）
s1end-b はスパイク B の S1 終わりで、すでに
- `art/sfx.snd.star`・`art/bgm.snd.star` が書かれ、`atelier/sfx`・`atelier/bgm` に WAV があり、`project.json` の `sounds[].path` が `atelier/...` を指している。
- `AGENTS.local.md:23` に「**音**: snd build が書いた WAV は atelier/ に置いたまま、project.json の sounds から鳴らす」がある。

つまり記録の原因 1（swap の口探し）・原因 2（rpg-starter の star を見に行く）は、A の 1 回目では S2 で起きたが、B の流れでは S1 で済んでいる。s1end-b から S2 を流しても基準が 0 呼びで、打ち手 1・2 は差が出ない。
→ 打ち手 1・2 の測りは S2 から外し、snd-wiring.md §4（S1＋S2 で音の呼びを数える）へ寄せる。S2 スパイクで測るのは 3（コンタクトシート）と 4（flow）だけにする。

### 1-2 画像の重さを字数で数えている
「tool_result の 86〜94% が画像」「RPG 計 383k 字 → 約 150k」は base64 の字数。画像のトークンは字数ではなく画素数で決まり、1 枚あたり上限がある（長辺を縮められた後でおよそ 1〜1.6k トークン）。本文にも「実トークンは字数より大きく下回る」と注があるのに、打ち手 3 の効き目と推しの理由は字数のまま。
- 見積もり直し: 4 枚 → 1 枚で減るのは約 3 枚 × 約 1.5k ＝ 約 4.5k トークン。それが残り 30 応答に乗って約 0.14M。S2 の cache 読 9.1M の **約 1.5%**。
- 3 の本当の効き目は「`which magick`・`images --help`・montage.py の自作」で消える呼び（RPG 4〜5・PF 2）と、画像 Read の件数（4〜6 → 1〜2）の方。推しの理由をここへ書き換える。
- 文脈の量を言いたいなら、記録の usage の `cache_read_input_tokens` で画像 Read の直後の増え方を取る（字数は使わない）。

### 1-3 打ち手 1 の文言は snd-wiring の案に寄せる
S2 案の文言「`bin/fge swap` は無い。…」は、無い口の名前を文言に残すので、また `swap` を探す種になる。snd-wiring §2 の文言（swap を消し「atelier/ の WAV は sounds の path にそのまま書いて鳴らせる・assets/ へ写す採用は人が Studio」）の方が良い。
また S2 案は `bin/fge snd --help` の末尾だけを挙げ、同じ嘘の文言がある `go/internal/snd/spec.go:106`・`go/internal/px/spec.go:280`（絵の側も同じ）を落としている。snd-wiring は拾っている。
→ 1 と 2 は snd-wiring が持つ（下の 2 章）。S2 の表には「snd-wiring ① へ移した」とだけ書く。

## 2. 他の計画との重なりと担当範囲

| 物 | S2 案 | 他の計画 | 持つ所 |
|---|---|---|---|
| asset-guard の swap 文言 | 打ち手 1 | snd-wiring §2・§5-6 ① | **snd-wiring**（go の 2 か所・px も含めて揃える。①は道具の挙動を変えないので先に入る） |
| game-starter の art/ の最小例 | 打ち手 2 | snd-wiring §2（sfx・bgm の star、登録済み project.json、SoundNames） | **snd-wiring**。S2 側で別に雛形を足すと SoundNames が入った時に二度直す |
| check の出力の直し方 | なし | cost.md の D | D（S2 とは重ならない） |
| flow の FAIL を run の前に言う（4a） | 打ち手 4 | D・E と形は近い（「落ちた行ごとに直し方 1 行」） | S2 が持つ。ただし出力の行の形は D と同じ（規則 id・path:行・直し方 1 行）にそろえる |
| heredoc で 2 分止まった（5） | 打ち手 5 | S3 の `rm -i` で 120 秒止まった件 | どちらも bench の端末側の疑い。engine の打ち手から外し、bench の環境の直し（`rm` の別名を外す・heredoc の stdin）として cost.md の測りの前提に 1 行 |

## 3. 打ち手ごとの種類

| # | 種類 | 承認 |
|---|---|---|
| 1 | データ（hooks.json）＋ **go の文言 2 か所**（snd/spec.go・px/spec.go） | go に触るので人の承認（snd-wiring の①でまとめて） |
| 2 | データ（game-starter・-3d の雛形） | snd-wiring でまとめて |
| 3 | **go**（render か images に新しい口・`--sheet`） | 人の承認。新しい口なので `bin/fge render --help` と guide check/tools の 1 行も |
| 4a | **go 小**（flow run が vocab の古さと宣言の抜けを先に止める・または run の先頭に出す） | 人の承認 |
| 4b | データ（agents-pack/guide/test-flow.md） | 不要（配る AGENTS.core ではない） |
| 5 | engine から外す（bench の環境） | — |

engine/・engine_world の拡張は無し、で正しい。

## 4. 測り（成り立たせるための直し）

- 起点: s1end-b は RPG だけ。PF の S1 終わりの写しが無い。「2 本以上」は **RPG の s1end-b から 2 本**で取り、PF は後回しと書く（作るなら PF の S1 を 1 本流して写しを取る）。
- 基準 A' を同じ写しから取り直す: 比べる相手を 1 回目の記録（A）にしない。s1end-b は B の決まり入りなので、打ち手なしで s1end-b から S2 を 1〜2 本流して A' にする。
- ゴールの直し: 「全 flow が 1 回の run で緑」は、s1end-b の e2e/（title・quit・walk・tape）がすでに緑なら 0 手で立つ。ゴールは「**SPEC の遊び通し（町→戦闘→店→宿のセーブ）を覆う flow が全部緑**」のように、お題から決めた flow の一覧で切る。一覧は頼み文に書く。
- 合否（案）:
  - 3: 画像 Read ≤ 2 件・合成の自作 0 呼び・絵の直し（表紙の文言・町の位置のような）が A' と同じ数だけ起きている（確かめが弱まっていない）。
  - 4: engine の docs/flow.md を引く呼び 0・flow の FAIL 直しが A' の半分以下。
  - 全体: 応答数の中央値が A' を上回らない（揺れが大きいので合否には使わず参考。S1 の A/B で 97→65）。
- java: 3 と 4 は別の jar になるので、同時に回すのは 2 本まで（A' と 3、の順）。

## 5. 決まりの点検
- AGENTS.core.md に足していない: 可。打ち手 2・4b は雛形と guide。
- テンプレは game-starter・-3d だけ: 可（rpg-starter を写経元と書くのは事実の記述で、直す対象にしていない）。
- layers.json の例外・Mod 名の変更: 無し。
- 門を弱めない: 3 は見る絵を減らさない限り可。合否に「直した絵の数が減っていない」を入れて担保する（4 の合否）。

## 6. 人へ聞く点
1. 打ち手 3（render のコンタクトシート）は新しい口。呼び数の減り（RPG 4〜5・PF 2）と画像 Read の件数で go に手を入れるか。入れるなら新しいフラグ（`--sheet`）より、複数の場面を描いた時に render が並べた 1 枚（debug/sheet.png）も既定で書き、最後の 1 行で案内する形の方が引かれる（`bin/fge images` は追跡中の画像の大きさの表で、合成の口ではない）。
2. S2 の測りの起点を s1end-b（RPG のみ・音済み）に限るか、PF の写しを作るために S1 を 1 本流すか。
