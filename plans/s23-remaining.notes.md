# s23-remaining 引き継ぎメモ

## 段 1 打ち手の一覧（済）
- plans/engine-bench-s2.md・s3.md・cost.md から S2・S3 の打ち手を拾った（S2: 音の文言・雛形の音・render シート・flow の vocab と guide、S3: D・E・P1a・P2・P4・P5）。

## 段 2 入ったかの確かめ（済）
- git log -300 と go・agents-pack の中身で確認。入った: swap 文言（451641f23）・雛形の音（e0cd9f900）・D（606e843d7）・check-nudge（b47fd54b8）・絵の知らせ（4e2439fef）。入っていない: render シート・flow vocab 自動・guide の docs/flow.md 指し（test-flow.md:13・3d-walk.md:15 が今も残る）・P1a・P2・P4・P5。
- spike e1・e2 の jsonl は S2 の途中（25.9 分）で止まり、S3 に届いていない。c1 は commit まで 7.0 分（S1 後）。

## 段 3 見積もり（済）
- S1 21 + S2・S3 10 ≒ 31 分（幅 26〜35）、28 分まで約 3 分。S2・S3 で効く未着手は P1a・flow（4a/4b）・render シート・P4 の順。
- 未確認: P2 の費用（check の型検査の結果を flixlint へ使い回せるか）・e1/e2 以後の実際の S2 の長さ。
