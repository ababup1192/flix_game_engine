# vitals

HP、被弾時のノックバック、無敵時間を管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add vitals --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

被弾時に `Plugin.Vitals.hurt(1, from, 1.0, v)` を呼び、毎フレーム `Plugin.Vitals.tick(dt, v)` で更新します。

## 注意点

衝突判定はゲーム側で行います。攻撃が当たっていないフレームでも無敵時間の更新を続けます。
