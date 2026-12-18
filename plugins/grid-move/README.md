# grid-move

マス単位の移動と箱を押す処理を管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add grid-move --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

入力時に `Plugin.GridMove.tryStep(World.canEnter(level), dir, m)`、毎フレーム `Plugin.GridMove.advance(dt, 0.12, m)` を呼びます。

## 注意点

通行判定はゲーム側で用意します。地形が変化した場合は最新のマップを使います。
