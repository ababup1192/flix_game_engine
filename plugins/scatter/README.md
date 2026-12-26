# scatter

大小の物を、重ねずにばらけて置きます。草、石、敵、アイテムの配置と、石畳や石積みの不揃いな輪郭に使います。2D でも 3D でも使えます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add scatter --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

- `Scatter.place(density, area)` は、大きい物から順に置きます。`density` が 0.0 の場所には置かないので、道や開始地点を空けられます。
- `Scatter.spotsOf(layout)` は、置いた物の番号・場所・半径を返します。
- `Scatter.near(center, distance, layout)` は、近くにある物を返します。
- `Scatter.outlineOf(edge, spot, layout)` は、隣と重ならない輪郭を返します。大きい物ほど広い場所を取ります。
- `Scatter.assignKinds(kinds, apart, layout)` は、近くに同じ種類が並ばないように種類を割り当てます。

## 注意点

- 初期化の時に 1 回だけ呼び、結果を保存します。毎フレーム呼びません。
- 同じ `seed` と設定なら、デスクトップでもブラウザでも同じ結果になります。遊びの途中をセーブするゲームでは、`seed` だけでなく置いた結果も保存します。プラグインを更新すると、同じ `seed` でも結果が変わることがあります。
- 横長の石にするには、幅を縮めた面に置き、使う時に横へ伸ばします。
- 置く物の形、色、向きはゲームで決めます。`spot` の `id` を `Noise.hash2Unit` に渡すと、物ごとに決まったばらつきを作れます。
