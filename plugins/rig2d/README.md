# rig2d

2D立ち絵の髪や服を揺らし、まばたきや口の動きを加えます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add rig2d --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.Rig2d.fromJson(raw)` でリグを読み込み、更新時に `Plugin.Rig2d.stepSpring`、描画時に `Plugin.Rig2d.renderColorParts3D` を呼びます。

## 注意点

リグと各パーツの素材はゲーム側で用意します。軽量な描画には `renderColorParts` を使えます。
