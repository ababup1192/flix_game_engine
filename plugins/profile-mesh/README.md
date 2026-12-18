# profile-mesh

断面をつないで回転体や先細りの形状を作ります。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add profile-mesh --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

高さと半径の組を下から順に並べ、`ProfileMesh.revolve` に渡します。断面ごとに向きを変える場合は `ProfileMesh.loft` を使います。

## 注意点

端を閉じるには半径0の点を追加します。固定形状は初期化時に `Mesh3d.fromPolygons` へ渡します。
