# population

同じメッシュを大量に配置し、個別に動かします。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add population --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

初期化時に `Population.animate` の結果を保存し、描画時に経過秒数を渡してシーンの `multiMeshes` に追加します。

## 注意点

往復運動の `Motion.Shuttle` と周回の `Motion.Loop` は周波数をHzで指定します。既存のインスタンスも残します。
