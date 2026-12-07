# layer-inventory 引き継ぎメモ

## 段 1（索引）済み
- heavy.lock を取り、`bin/fge refactor index --rebuild` と `index --decls` で resolved 索引（spans-resolved.tsv / decl.tsv / refs.tsv）を 12-06 05:19 に作り直した（8 秒）。
- `usages --unused --all` の出力は scratchpad の unused.txt。lock は返した。

## 段 2・3 済み
- 台本: scratchpad の inv.py（集計本体）・inv2/3/4.py（区画・純粋度・Render3d）・gen.py（表）。成果は plans/layer-inventory.md（表 1〜4・ずれ・5 役の候補・6 スコープの印・7 所見 5 つ）。
- 注意: engine_web・engine_full/src/full は索引外（正規表現の見積もり）。ゲーム・テンプレの参照は数えていない。`$` 付きの疑似モジュール（toDrawables$…）は除いた。
- 次にやるなら: 候補 1〜3 の分け方は人と相談。ゲーム側の使い手を `usages` の別索引で確かめてから「使い手の無い 17 モジュール」を判断。
