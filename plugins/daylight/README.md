# daylight

時刻に合わせて太陽光と環境光を設定します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add daylight --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

夜明けには `Daylight.lighting(Daylight.preset(Daylight.Time.Dawn))` を初期化時に保存し、描画時にシーンに適用します。

## 注意点

影、霧、カメラは元の設定が残ります。発光体の設定には `Scene3d.emissiveMaterial` を使います。
