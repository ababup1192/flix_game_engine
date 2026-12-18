# water-surface

海や湖の波と水面の法線を生成します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add water-surface --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

初期化時に `WaterSurface.build(center, size, settings)` を呼び、`Ok(layer)` の場合に保存して描画時に `layer(scene)` を適用します。

## 注意点

水面のサイズはX方向とZ方向の長さで指定します。静水には `Water3d.defaults()` を使います。
