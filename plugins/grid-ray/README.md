# grid-ray

上下左右に射線を伸ばし、通過したマスと終点を返します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add grid-ray --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.GridRay.trace(origin, dir, reach, classify)` の `cells` が通過マス、`last` が終点です。

## 注意点

対象のマスを含めて止める場合は `Step.Stop`、壁の手前で止める場合は `Step.Block`、通過には `Step.Pass` を返します。
