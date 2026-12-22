# Factory Lab の描画比較

`bench/scene3d` の `SCENE=factory` は、床 1 個、箱 1,021 個、ローラー 84 個、車輪 68 個を格子状に並べる。
どちらも同じ単位メッシュを共有し、同じ行列、色、カメラ、太陽光の影を使う。物理と UI は含まない。
通常の `instances` と `MultiMesh3d` の比較専用。実際のゲームのフレーム時間は別に測る。

## 再現

エンジンのルートで `make sync-engine-full` の後、同じフレーム番号の画像を比較する。
`gl-capture.sh` は起動元の `SCENE` を解除するため、各シーンの引数で指定する。

```sh
FRAMES=3 bin/gl-capture.sh --backend webgpu build/factory-compare \
    'bench/scene3d:|factory0|SCENE=factory MULTI=0' \
    'bench/scene3d:|factory1|SCENE=factory MULTI=1'
for i in 1 2 3; do
    cmp "build/factory-compare/factory0/frame-$i.png" "build/factory-compare/factory1/frame-$i.png" || exit 1
done
```

`bench/scene3d` で測る。1 巡目は `FLIX_GE_SAME_SHAPE_HINT_COUNT=1000`、2 巡目はこの設定を外して逆順に実行した。

```sh
for m in 0 1; do
    FLIX_GE_HIDDEN=1 FLIX_GE_MUTE=1 FLIX_GE_NO_VSYNC=1 FLIX_GE_BACKEND=webgpu \
    FLIX_GE_SAME_SHAPE_HINT_COUNT=1000 SCENE=factory MULTI="$m" FRAMES=240 REPEAT=4 \
    ../../bin/headless-run --window main
done
```

## 検証結果

Apple M5 Pro、JVM、WebGPU（Dawn Metal）、320×180、ローカルの engine_full 0.143.0（25602072b202075c）。
各区間は最初の 60 フレームを除き 240 フレームを計測。1 巡に 4 区間ずつ。p99 は 8 区間のうち最大の値。

| 描画方式 | 1 巡目の平均 ms | 2 巡目の平均 ms | 区間 p99 最大 ms | ドローコール |
|---|---:|---:|---:|---:|
| 通常 | 1.70 | 2.43 | 4.66 | 8 |
| 一括 | 1.41 | 1.50 | 2.87 | 8 |

両方の順番で一括描画の平均時間が短かった。通常描画は試行間の差が大きく、短縮幅は環境や負荷によって変わる。
撮影した 3 フレームはそれぞれ PNG のバイト列が一致した。1,000 個に設定した通常描画で箱 1,021 個の通知が 1 回出た。標準設定と一括描画では 0 回だった。
