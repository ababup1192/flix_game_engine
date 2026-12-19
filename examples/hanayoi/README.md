# 花宵の渡し

352×198px・40コマ・10fps のループアニメーション。目、花飾り、提灯の紋は [festival.parts.json](festival.parts.json) で共有する。水面、髪、着物、風に揺れる桜と提灯は [festival.px.star](festival.px.star) から組み立てる。

## 描いてみる

エンジンのルートから実行する。生成物と編集の試行は build のコピーに保存する。

```sh
mkdir -p build/hanayoi
cp examples/hanayoi/*.star examples/hanayoi/*.parts.json build/hanayoi/
cd build/hanayoi
../../bin/fge px gen festival.px.star
../../bin/fge px preview festival.sprite.json festival --clip idle --frames f0,f9,f10,f20
../../bin/fge px atlas festival.sprite.json
```

プレビューの PNG は指定コマの原寸と拡大。GIF はクリップ全体を再生する。アトラスはスプライトごとに PNG と矩形・アンカー・クリップの JSON を出力する。ファイル名は各コマンドの出力か `--json` で取得できる。アトラスを出力してもゲームの読み込み設定は変わらない。

## 瞳の反射だけ直す

同じディレクトリで続ける。座標は左上が (0,0)。ゲーム画面上の座標はスプライト内の原寸座標に換算して使う。

```sh
../../bin/fge px tree festival.parts.json
../../bin/fge px locate festival.px.star festival f0 228 89
../../bin/fge px inspect festival.parts.json face.near.open
cp festival.sprite.json before.sprite.json
../../bin/fge px edit festival.parts.json face.near.open 6 '.1107811KK9900M7991...' '.1107811KKI900M7991...'
../../bin/fge px gen festival.px.star
../../bin/fge px sprite-diff before.sprite.json festival.sprite.json
../../bin/fge px undo festival.parts.json face.near.open
../../bin/fge px gen festival.px.star
cmp before.sprite.json festival.sprite.json
```

開眼36コマで各1画素だけ変わる。半目と閉じ目の f9〜f12 は変わらない。比較画像は左から旧・新・変更箇所。座標、画素数、クリップやアンカーの変更は `sprite-diff --json` で全件返す。外部パレットは比較時点のファイルを読むので、配色変更も比べる場合は旧パレットを別名で保存し、旧スプライトから参照する。

## 自分の絵に使う

- `*.parts.json` の `legend` に半角記号と色を、`parts` に名前と同じ幅の行を登録する。透明は `.`。名前は英数字、ハイフン、アンダースコアと区切りのピリオドで書く。
- `book = px.parts("名前.parts.json")` で読み、`book.frame(w,h,[("部品名",x,y),("部品名",x2,y2,True)],base=rows)` で奥から順に重ねる。最後の True は左右反転。base を省くと透明。戻り値をそのままフレームに指定すると `locate` で最前面の部品まで追える。下絵の描画工程ごとに `px.stage(c,"hair")` などを置き、同じ二次元リストを `base=c` と渡すと、下絵も工程単位で追える。コピーすると記録は引き継がれない。
- `edit` は現在の行と幅を確認し、該当する1行だけを書き換える。`undo` は部品ごとの直近1回。生成物は `gen` で更新する。複数ファイルにまたがる履歴は Git で管理する。
