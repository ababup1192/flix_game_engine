# ドット絵のアニメーションを再生・編集する

[Examples のプレビュー一覧](../README.md)から、表現ごとのソースを開けます。

エンジンのルートから `python3 examples/pixel-review/build.py` を実行する。
`bin/fge px gen` で作画し、`px atlas` で出力した PNG とクリップを
`build/px-eval/pixel-review.html` に埋め込む。この HTML だけでオフライン再生できる。
同じフォルダに `px preview` の拡大 PNG とアニメーション GIF も出力する。

| 作例 | サイズ | 再生 | 見どころ |
| --- | --- | --- | --- |
| A [暁の配達人](runner.px.star) | 160×90 | 48 コマ、16 fps | 着地と地面の流れ、腕や荷物の動き |
| B [星をほどく宝箱](chest.px.star) | 192×108 | 48 コマ、12 fps | 蓋の開閉、結晶の発光、床の照り返し |
| C [花宵の渡し](../hanayoi/) | 352×198 | 40 コマ、10 fps | まばたき、髪と桜の動き、提灯と水面 |

## 旧版と比べる

変更前の HTML を別名で残してから、変更後に `python3 examples/pixel-review/build.py --before 旧版.html` を実行する。
V キーか「旧版を見る」で同じフレームのまま切り替わる。作品名、原寸、コマ数、fps は揃えておく。
旧版で追加した指摘には「旧版」と記録される。

## 気になる場所を伝える

Space で再生と停止、左右キーでコマ送り。絵をクリックすると停止して、コマ番号と原寸の座標を記録する。
指摘の座標ボタンを押すと、そのコマに戻れる。感想と点数は任意。
入力はブラウザに保存する。別の人に渡すときや HTML を移動するときは「まとめてコピー」か「テキスト保存」を使う。

## 指摘から絵を直す

フレームと座標は左上を原点とし、すべて 0 始まり。次の例は順に配達人の目、結晶、手前の目を特定する。

```sh
(cd build/px-eval/runner && ../../../bin/fge px locate runner.px.star runner f0 85 38)
(cd build/px-eval/chest && ../../../bin/fge px locate chest.px.star chest f24 96 18)
(cd build/px-eval/festival && ../../../bin/fge px locate festival.px.star festival f0 228 89)
```

`px locate` は `px.parts` の部品名と部品内の座標を返す。コードで描いた部分は `px.stage` で工程に名前を付けておくと、色の変化を最後に観測した工程と記録箇所が分かる。
例えば次の座標から手前の腕を描く処理を探せる。

```sh
(cd build/px-eval/runner && ../../../bin/fge px locate runner.px.star runner f13 71 50)
```

工程名を返す場合の座標は画面内の原寸座標。該当する描画コードを直す。
A と B の修正はこのフォルダ、C の修正は `examples/hanayoi/` の原本に行う。
A と B は C の `brush.star` を共用する。再生成すると `build/px-eval/` の作業用コピーは上書きされる。
