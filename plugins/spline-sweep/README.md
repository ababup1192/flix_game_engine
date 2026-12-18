# spline-sweep

曲線に沿ってチューブやケーブルを作ります。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add spline-sweep --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.Sweep` は初期化時に形状を生成します。結果を `Mesh3d.fromPolygons` に渡し、フレームごとの移動にはインスタンスの行列を使います。

- `tube(path, steps, sides, color)` は中心と半径の組を Catmull–Rom 曲線でつなぎます。各区間を steps 分割し、半径は線形補間します。両端を閉じるときは半径 0 の端点を隣の点と異なる位置に置きます。
- `patch(grid, depth, color)` は長方形の制御格子を縦横に Chaikin 法で細分化します。深さは 0 から 6。縦横とも各段で 2 倍になるため、まず 1 か 2 で形を確認します。列方向と行方向の外積が表側です。
- `deform(f, faces)` は位置だけを変えます。反転する変形には面の向きの調整が必要です。
- `onTriangle(a, b, c, u, v)` は重心座標で表面の位置を求めます。三角形内では u と v を非負、和を 1 以下にします。
- `axialSkin(points, a, b, joints)` は直線上に等間隔に並ぶ 2〜64 個の関節に対して、最寄りの区間の両端にウェイトを割り当てます。結果を `Mesh3d.fromArrays` の skin に渡します。関節の行列とアニメーションは利用側で設定します。
