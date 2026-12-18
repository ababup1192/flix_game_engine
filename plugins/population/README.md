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

## 等間隔で流す

始点と終点、個数、片道の秒数を指定します。例では8台を2m間隔で並べ、12秒で16m進めます。

```flix
let line = Population.loopBetween(Vec3.v3(-8.0, 0.0, 0.0), Vec3.v3(8.0, 0.0, 0.0), 8, 12.0);
let sample = Population.animate({+mesh = mesh, +material = material, +color = colorOf | line});
```

初期化時に作った `sample` に経過秒数を渡します。各個体は終点に着くと始点へ戻るので、両端を隠せる街道や搬送路に向きます。向きは変わりません。個数が0以下なら空、秒数が0以下または有限でなければ初期位置で静止します。

複数の部品を同期する場合は同じ `line` を `PopulationExample.parts(pieces, line)` に渡します。[実装例](example.flix)の `convoy` も参照してください。

## 曲がる経路を周回する

`Population.loopAlong({mesh, material, count, color, pose, seconds})` は各個体の進捗を等間隔にずらします。初期化時に返された関数へ経過秒を渡すと、シーンに置ける MultiMesh が返ります。進捗は 0 以上 1 未満、`pose` は進捗を行列に変換する関数です。色は初期化時に指定します。負の時刻でも周回し、秒数が正の有限値以外なら停止します。

直線には GPU で動かせる `loopBetween` を推奨します。`loopAlong` は任意の関数を使える分、毎フレーム CPU で各個体の行列を作ります。物理・衝突や進路の判断はゲーム側で行います。

[spline-sweep](../spline-sweep/README.md) も導入した場合は次のように使えます。経路が開いている場合は終点から始点に戻ります。

```flix
let convoy = Option.map(r -> PopulationExample.vehicles(mesh, material, r#at),
                        Plugin.Sweep.route(path, 8));
```

描画時は `Option.map(sample -> sample(seconds), convoy)` で群れを取得します。車両の前方を +Z とし、水平面での進行方向に合わせて回転する[例](example.flix)です。
