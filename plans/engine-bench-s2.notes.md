# engine-bench-s2 引き継ぎメモ

## 段 1 調べる（済）
- 道具: scratchpad の s2win.py（S1 end〜S2 end の分類・応答・出力・cache 読）・big.py（tool_result の字数と残り応答）・res.py（結果の grep）・tl.py（呼び出しの時系列）。
- S2 end の判定: `ok e2e/\S+\.flow: \d+ フレーム`（最初の flow run の成功）。RPG 32.5 分・PF 18.6 分。
- 結果: RPG 8.5 分・57 応答・cache 9.1M／PF 9.0 分・41 応答・cache 12.2M。
- 原因 1 位（両方に共通）: asset-guard の文言「採用は swap で」→ `bin/fge swap` は無い → engine へ grep（RPG 9 呼び・PF 6）。
- 大きい文脈は画像 Read（RPG 86%・PF 94%）。テキスト出力は 4k 字以下。
- Godot・Unity の対応する段は自作テストの実行（headless / AutoTest.cs）で 7〜19 応答。engine を引く呼びは 0。
- 未確認: RPG 30.0 の heredoc 10 本で 120 秒ハングした原因。

## 段 2 候補（済）→ plans/engine-bench-s2.md に書いた
- おすすめ: 1 asset-guard の文言（hooks.json）・3 render の合成シート（go）。
- game-starter には art/ が無い（rpg-starter から音の例を引いていた）。

## 段 3 書く（済）

## 第 2 版（review1 の 68 点を受けて）
- 旧版は scratchpad の engine-bench-s2.v1.md。
- swap の文言・art/ の例は snd-wiring.md へ移した。S2 は 3（コンタクトシート）と 4（flow）だけ。
- 基準 A' は s1end-b から打ち手なしで 2 本。ゴールは 9 本の flow の緑。画像はトークンで数え直し（1 枚約 1.1〜1.9k・4 枚 → 1 枚で S2 の cache 読の約 1.5%）。
- 合否: 2 本ずつ・画像 Read ≤ 2・合成の自作 0・絵の直しの数 A' 同じ・門の止めた規則の集合が同じ。

## 第 3 版（review2 の 80 点を受けて）
- 旧版は scratchpad の engine-bench-s2.v2.md。
- 4a は「古さで止めず run の中で vocab を書き直し、FAIL だけで止める」へ。4b は docs/flow.md への案内 2 行（test-flow.md:13・3d-walk.md:15）を外し、動詞の表を一般の形でその場に書く。
- 測り: 門の規則の集合は外す。A' は S2・snd-wiring・S3 で 1 組を共用・engine の commit 固定・写し 2 か所を頼み文に。全 flow 緑の時刻は S3 と同じ定義（一覧の最後の ok）へ統一。FAIL は類（書き方・宣言・本物の不具合）で数える。
