# 城壁戦の負荷テスト

macOS arm64 の Dawn / WebGPU 用。エンジンのルートで make sync-engine-full を済ませてから JDK と Python 3 のある環境で実行する。

```sh
bash bench/scene3d/tools/siege/run.sh
# 動画も作る場合は ffmpeg（drawtext 対応）、ヒラギノ角ゴシック W5 と約 25 GB の空きが必要
bash bench/scene3d/tools/siege/run.sh film
# Output に表示されたディレクトリを out に設定して CPU の回帰テスト
java -cp "$out/jvm" siege.CheckCrowd
```

- 84 秒、28 カット、フル HD。守備側の歩兵 4,096 体とゴブリン、骸骨兵各 2,048 体。画面外の兵士も進行する。攻防に応じて胴体、剣、盾を動かし、MultiMesh3d.buildParts で個体の姿勢計算を共有する。距離別のモデルと視野判定はデモ側で選ぶ。
- Crowd.java はベンチ専用の CPU 実装。固定シードで 30 Hz 更新し、近傍グリッドを使って個別に目標を選び、水平面の接触を解く。上下の吹き飛びは重力と回転で表現する。密集時の重なりは残り得る。死亡による除去、全域の経路探索、ラグドールは含まない。
- 接写する隊長 2 人は接触位置と時刻を共有する演出。城壁の弓兵 72 体の斉射と盾の反応も時刻指定で、個別の矢の命中判定は含まない。魔法使い 96 体、オーク 9 体、城壁の崩壊はタイムラインに沿って動き、周囲の兵に衝撃を与える。炎、雷、氷、隕石の計 20 波で各 24 地点の着弾位置を描画と判定で共有する。
- オフスクリーンで VFX を有効にして 2,520 枚計測する。毎フレーム 1/30 秒ぶん進め、シミュレーション開始から present が返るまでの合計時間で枚数を割る。初回のコストも含む。表示同期、ファイル書き込み、音声は含まない。各カットの 23 枚目を計測区間外で siege1.rgba に保存する。GPU サンプルは取得時点の最新値で、直前のフレームに対応するとは限らない。
- results.txt は集計、siege.csv は生データ。動画は別走行の 30 fps。Siege-Vanguard-Bench.mp4 には 30 枚ごとの計測結果を重ねる。音声は動画用に score.py で合成する。
- 比較時は部品ごとに pose を再計算する版を art、Vector に各個体の姿勢を保存する版を game、buildParts に移した版を engine として記録した。同じ名前のログを保存して report.py に渡すと、全フレームのイベント数と 2 回分の集計を確認できる。

```sh
python3 bench/scene3d/tools/siege/report.py "$out" art game engine engine2 game2 art2
```
