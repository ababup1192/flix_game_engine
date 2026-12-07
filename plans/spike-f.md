
## 6 回目に向けて（12-07 21:0x）
- 5 回目（f1g・f2g）は AGENTS.local.md に「書き切ってから check・まとめて直す」を入れた。書き切りは守られたが、f1 は check の出力を tail -5 で切り 1 件ずつ直して打ち直した（14.6 分で 7 回）。
- main 41ec2a643: check の赤の出力の最後の行に「次の check の前に N 件を全部直す」、自動 check の知らせは根を全部並べる。spike-f f6ef8390d に取り込み、bin/fge-go を作り直し済み。
- 次の走りの前に: f1・f2 の開始 commit へ bin/fge-go と bin/lint-rules/hooks.json を入れ直して amend。

## 6 回目の結果（12-07 21:3x・S2 の途中 25 分で止めた）
- 入れた物: 雛形の古い test を最初の check の前に git rm（main 58b868159）・check の赤の最後の行「次の check の前に N 件を全部直す」・自動 check の知らせに根を全部（main 41ec2a643）。
- f1: 古い test を 8.1 分で git rm・最初の check 18.6 分（26 件）→ 18.8 分 OK。S1 18.8 分・check 2 回。cache read 18.5M（サブ 3 本）@20.5 分。
- f2: 5.2 分で git rm・絵の生成台本に 9.8〜14.0 分・最初の check 22.7 分（26 件）→ 23.1 分 OK。S1 23.1 分・check 3 回。cache read 9.7M @20.5 分。
- 分かったこと: 赤の往復（5 回目 8〜9 分）はほぼ消えた（0.2〜0.4 分）。代わりに最初の check までの書く時間が 9.6 → 18.6〜22.7 分に伸び、S1 の分は縮まない。残りは書く量そのもの（plans/s1-write-less.md）と、絵を先に作るかの順。
- 見落とし: 赤の出力で「全部直す」の後ろに「誤りの行を含む宣言を読む」の行が付き、最後の行になっていない（tail -1 で切れる）。
- 次: RPG の定型を汎用のプラグインにする道の測り（plans/rpg-plugin-share.notes.md）。
