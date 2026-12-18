# platformer-body

横スクロールゲームの重力、接地、ジャンプを処理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add platformer-body --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

更新時に `Plugin.PlatformerBody.step(settings, solid, oneWay, tileSize, input, dt, body)` を呼びます。

頂点付近の重力や角補正を使う場合は `stepWith(assist, settings, solid, oneWay, tileSize, input, dt, body)` を使います。

## 注意点

通常の床と下から通り抜けられる床を別々に判定します。マップのマスの大きさを `tileSize` に合わせます。
