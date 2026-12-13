# 星潮 / ASTRAL

Flix Game Engine の WebGPU デモ。3 万個の結晶の位置と向きを毎フレーム更新する。銀河の中心のリングは 3 万個に含まれる。遠景の星 5,200 個は固定の MultiMesh、星雲は球面メッシュ。結晶の面の明暗は頂点カラーで、個体ごとの色は MultiMesh3d.withColors で指定している。画面外の個体も動かし、描画時のカリングはエンジンに任せている。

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
| クリック / Space | 衝撃波 |
| P | 一時停止、再開。停止中も視点を動かせる |
| R | 視点を初期位置へ戻す |
| H | 操作パネルと fps 表示を隠す、戻す |
| F | 全画面の切り替え |

右上の fps は約 1 秒間のエンジンの更新回数から計算する。解像度はブラウザの表示サイズとデバイスのピクセル比に応じて変わる。
