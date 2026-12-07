# engine-bench-cost 引き継ぎメモ（読むだけ・測るだけの調べ）

スクリプト（python3 -I で流す）: /private/tmp/claude-501/s/836985953111/scratchpad/
- parse.py（jsonl 読み・message.id で重複除外）・analyze.py（時間の分け）・classify.py / purposes.py（目的別）
- ctxcost.py（文脈の増え方と居続ける費用）・final.py（表）・volume.py（書いた量）

## 数字（RPG）
- 時間 ≈ 出力トークン ÷ 約 110/s + 道具の待ち。3 エンジンの残差 ±0.5 分。応答 1 回の固定遅延はほぼ 0。
  flix 39.3 分 = 出力 32.3（thinking 9.7・コード/コマンド 22.7）+ 待ち 6.2 + compact 1.2。godot 22.6 = 18.4 + 4.3。unity 32.7 = 23.0 + 10.3。
- 文脈: thinking も次の応答の文脈に残る（係数 1.0）。結果は flix で約 0.55 token/字。
- キャッシュ読 = 基底（system+AGENTS+起動）× 応答数 + 読み・書いた物が居続ける費用。flix 41.6M = 基底 19.0 + 積み 22.6。godot 7.75 = 3.35+4.4。unity 8.04 = 3.15+4.9。
- 差 33.7M の内訳（平均 godot/unity 比）: 応答数が多い分の基底 +15.8 / 読み物が居続ける +9.5 / 書いたコードが居続ける +4.1 / 直しループの結果 +3.3 / thinking +0.9。
- 余分な応答 162: 調べる +75・パッチ +29・コンパイル +17・門 +15・書く +17・確かめる +6。
- 調べる 83 回の中身: 自分のコード 23・fge api/module/guide/refactor 21・音の取り込み探し 14・engine の templates/rpg-starter 12・engine 文書 5・最初の見回り 4・標準ライブラリ 4。
- 道具の待ち: check 平均 3.3 秒（17 回）・precommit 2.1 秒・render 7 秒。hook は無音（nudge 6 回・約 1.4k 字・Stop hook 44ms）。godot 実行 平均 16 秒・unity ビルド/実行 平均 55 秒。
- 書いた新規ファイル（字）: flix 170k（.flix 119k・python 30k）・godot 69k・unity 111k。パッチ 40k 字（godot 1.8k・unity 14k）。

## platformer（flix・途中）測った時刻 2026-12-07 13:56 JST・記録上 19.2 分・応答 99
- キャッシュ読 22.97M・出力 115k（thinking 30k）・道具の待ち 2.2 分。基底 8.6M + 積み 15.3M。中央の文脈 243k。
- 調べる 48 回（49%）・書く 17・パッチ 21・コンパイル 7。読み物が居続ける費用 8.3M（全体の 35%）。
- 止血: plugin list（2 回目）・plugin add platformer-body と vitals（3 回目）は打った。World.flix に Plugin を使った形跡あり。批評のサブエージェントは 0 回（まだ commit も無い・未判定）。
- 残る原因: engine リポジトリの grep/sed（CameraRig・parallaxLayers・innerMax など約 20 回）・rpg-starter を読む 3 回・atelier→assets の取り込み探し 6 回・gen_sprites.py に thinking+コード 15k トークン。
