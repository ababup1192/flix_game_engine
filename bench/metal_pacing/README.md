# TOMORI のフレーム間隔を測る

Apple Silicon Mac 用。1920×1080 で灯籠 12,329 体の行列を毎フレーム更新する。TOMORI の生成データから灯籠のメッシュと配置を固定した。カメラは開始位置で固定。動画や画面キャプチャは作らない。

## 実行

JDK 25 と Python 3 を使う。先に[修正版の Dawn 7458](../../render_gl/native/dawn/README.md) をローカルでビルドしておく。リポジトリ直下から次を実行する。

```sh
make sync-engine-full
cd bench/metal_pacing
../../bin/flix build-fatjar
python3 -m unittest
python3 run.py
```

- 既定は 60 fps 上限で垂直同期あり。 `--mode fifo` はソフトウェアの上限を外し、垂直同期を維持する。
- **垂直同期オフの `immediate` は Mac 全体がフリーズするリスクがある。** 過去に同じ Mac で WindowServer の停止と GPU 障害が発生した。自動テストや連続実行には使わない。
- 通常のウィンドウ計測は 60 フレームで終了。処理が 250 ms を超えたときや、最初の進捗ログ以降 1.35 秒間進捗ログがないときに打ち切る。プロセスの監視では OS 全体の停止を防げない。
- fat jar にローカルの修正版が入らない場合がある。起動スクリプトは修正版をクラスパスの先頭に置き、MetalLoadCheck で JNI を確認してから同じ jar で起動する。配布版の安全対策は変更しない。

## Metal Performance HUD で比較する

`python3 run.py --mode hud` は垂直同期オンのまま、起動するプロセスだけで [Metal Performance HUD](https://developer.apple.com/documentation/xcode/monitoring-your-metal-apps-graphics-performance) を有効にする。最初の 90 枚は時刻 0 の絵でウォームアップする。HUD の初期化が重いため最初の 1 枚だけ 500 ms、以降は 250 ms で打ち切る。続く 300 枚の開始時刻から 299 区間を集計する。

端末の `fps` はアプリの更新速度。HUD の表示間隔と GPU 時間は macOS のログの `metal-HUD:` に出るが、環境によって数値が伏せられる。[Unity・Godot との比較と Metal の提示時刻の実測](../../plans/metal-sync.notes.md) に集計範囲と制約を記載した。`present-probe.patch` はこの実験の記録用で、通常のビルドや HUD 計測では適用しない。

### 灯籠の数を増やす

`python3 run.py --mode hud --instances 50000` のように、12,329〜100,000 体の整数を指定する。HUD モードのみ対応。元の 12,329 体を先頭に残し、追加分は元の順にサイズ・速度・色を引き継ぐ。固定シードで位置を各軸にサイズの ±2 倍以内でずらし、初期位相を変える。個数を増やしても既に配置した灯籠は動かさない。各フレームの行列は全件更新する。

一時ディレクトリに設定と素材を用意するため、元の `assets` は変わらない。起動時の `lights` 行に個数と配置データの SHA-256 が出る。比較用に配置データだけ取り出す場合はこのディレクトリで次を実行する。

```sh
python3 -c 'from pathlib import Path; import run; Path("debug").mkdir(exist_ok=True); Path("debug/lights-50000.bin").write_bytes(run.lights(50000))'
```

[3 エンジンの負荷比較と GPU カリングの境界](../../plans/metal-load.notes.md)

## WASM 版の 60 fps 計測

リポジトリ直下から次を実行する。Chrome は通常ヘッドレスで起動する。macOS でウィンドウを表示して測る場合は、下の例のように `FGE_CHROME` を指定する。垂直同期は変更しない。

```sh
make sync-engine-full-web
cd bench/metal_pacing
python3 web_bench.py --build
FGE_CHROME="$PWD/window-chrome" python3 web_bench.py --frames 300 35000 40000 50000 55000 57500 60000
```

ローカル計測用のドラフトに固定シードの 10 万体を同梱し、指定した先頭の 1〜100,000 体を使う。90 フレームのウォームアップ後、各条件で 1〜600 フレームを測る。カメラ・動き・毎フレームの全件更新はネイティブ版と共通。個数には画面外も含む。

Chrome の WebGPU、1920×1080、DPR 1 で計測し、結果を `debug/web-*.json` に保存する。平均 59.5 fps 以上かつ 25 ms を超えるフレームが全体の 1% 以下なら `stable` とする。fps はブラウザの待ち時間を含む更新速度。実際にディスプレイに提示された枚数は測らない。CPU 時間はフレーム再開から次の待機まで。

2026-12-13 の [Chrome 表示ありの実測値](../../plans/metal-wasm.csv) は Apple M5 Pro、macOS 27.2、Chrome 159。列 `version` の `inline` は 09e44b9ea、`optimized` は MultiMesh の境界計算・転送準備とデモの初期値の参照をまとめて改善した版。後者は 55,000 体で 300・600 フレームとも基準を満たし、57,500 体は 600 フレームで平均 59.31 fps だった。変更別の寄与は分離していない。

## オフスクリーンのスループット

ビルド後、`bench/metal_pacing` から `python3 run.py --mode offscreen --count 300` を実行する。ウィンドウを作らず、同じ行列更新と描画処理を使う。`--count` は 1〜300 で既定は 60。初回は 10、60、300 の順に増やし、エラーが出たら中止する。

30 フレームのウォームアップ後に全画面を読み戻し、次のフレームから最終フレームの読み戻し完了までを測る。`fps` は計測枚数を経過秒数で割った値。`readback_ms` は最後の 1 回の GPU 完了待ちと画像の転送・変換にかかった時間で、`total_ms` に含む。進捗は 10 フレームごとに記録する。

録画用に CPU へ毎回 RGB 画像を取り出す処理は `python3 run.py --mode offscreen --count 60 --read-every-frame` で測る。ウォームアップは同じで、計測中の 60 枚をすべて同期読み戻しする。圧縮とファイル出力は含まない。`interval_ms` が読み戻しを含む 1 枚あたりの平均時間。`readback_ms` はこのモードでも最後の 1 回のみ。ログの `readbacks` が計測枚数と一致しなければ失敗する。

[読み戻しの改善前後](../../plans/metal-readback.notes.md) ・ [Unity・Godot との比較結果と計測条件](../../plans/metal-offscreen.notes.md)

## ウィンドウ表示時の数値の読み方

`debug/frames-*.log` の各行にフレーム番号、処理時間、開始時刻を ns で記録する。先頭 10 フレームを除き、開始時刻 10〜59 の間の 49 区間で集計する。fps はアプリのループの平均速度。モニターで表示された枚数は計測していない。

- `best_10_fps` は連続する 10 区間の合計時間が最短のときの換算値。短いバーストの指標。
- `active_ms` は入力開始から present の呼び出しが戻るまでの平均。描画先の取得待ちも含む。GPU の完了時刻は測らない。
- `gap_ms` は処理終了から次の開始まで。ログ出力も含む。60 fps 制限時の `excess_ms` は目標時刻と処理終了時刻の遅い方から、次の開始までの平均。
- `p95_ms` はフレーム開始間隔の 95 パーセンタイル。`over_60hz_budget` は処理時間だけで 16.67 ms を超えた区間数。

[実測と生データ](../../plans/multimesh-blocks.notes.md#metal-のフレーム間隔2026-12-13)

垂直同期をオフにしても 120 fps に揃う区間については[描画先の取得時間と表示時刻の調査](../../plans/metal-acquire.notes.md)を参照。
