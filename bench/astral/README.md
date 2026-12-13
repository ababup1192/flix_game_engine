# 星潮 / ASTRAL

Flix Game Engine の WebGPU / WebGL2 デモ。銀河の中心のリングを含む結晶 3 万個を `MultiMesh3d.animated` で動かす。色と初期値を起動時に作り、各フレームの位置・回転・拡縮を頂点シェーダーで求める。遠景の星 5,200 個は固定の MultiMesh、星雲は球面メッシュ。結晶の面の明暗には頂点カラーを使う。

[Crystal.create](src/Crystal.flix) で各結晶の初期値を 3 モードで共有する。`motion` は `item` で結晶ごとの値、`frame` で全体の値を選ぶ。[Flight.view](src/Flight.flix) から毎フレーム渡すのは `time`・`wave`・`warpTime`・`boost` の 4 つ。GPU に渡す順序とシェーダーの生成はエンジンが担当する。

## 実行

リポジトリ直下から以下を実行する。Web 用のエンジンをビルド済みで変更がなければ、最初の行は省略できる。

```sh
make sync-engine-full-web
python3 bench/astral/build.py
python3 -m http.server 8784 --bind 127.0.0.1 --directory build/bench-web/astral
```

[Chrome で星潮を開く](http://127.0.0.1:8784/play.html?fge=nosw,autostart)

`index.html` はエンジンの出力そのまま。`play.html` には操作パネルと fps 表示がある。操作パネルだけ変更した場合は `python3 bench/astral/build.py --controls-only` で反映できる。

## 操作

| 操作 | 動作 |
|---|---|
| 1 / 2 / 3 | 銀河 / 螺旋 / ワープ |
| ドラッグ / ホイール | 視点回転 / ズーム |
| 画面のタップ・クリック / Space / 操作ボタン | 銀河・螺旋では衝撃波。ワープでは加速。Space または加速ボタンを長押しすると巡航の 3.5 倍を維持し、離すと約 1 秒で巡航へ戻る |
| P | 一時停止、再開。停止中も視点を動かせる |
| R | 視点を初期位置へ戻す |
| H | 操作パネルと fps 表示を隠す、戻す |
| F | 全画面の切り替え |

右上の fps は約 1 秒間のエンジンの更新回数から計算する。解像度はブラウザの表示サイズとデバイスのピクセル比に応じて変わる。
