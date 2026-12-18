# grid-pick

マスの選択、移動範囲の表示、経路の取得に使います。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add grid-pick --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

キー入力には `Plugin.GridPick.move(dir, cols, rows, c)`、マウス入力には `Plugin.GridPick.cellUnder(tileSize, origin, cols, rows, mouse)` を使います。

## 注意点

盤面の原点とマウス座標を同じ座標系にそろえます。カメラ移動後は原点も更新します。
