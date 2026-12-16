# Crest の Web CPU はどこまで削れるか

2026-12-16、M5 Pro、Chrome 159.0.8154.59、WebGL2、1780×1001。crest17/final の同一 WASM。通常ビルドへの変更なし。

## 工程を止めて測る

5秒待機後 W6秒 S6秒。rAF コールバックの経過時間を同じ時刻ごとに合算し、各走行の平均を比較。control は同じフックを通して描画。drop-draw は draw 系、drop-issue はさらに主要な状態設定、uniform、bufferSubData、texSubImage2D、clear 等を WebGL2 メソッドの入口で破棄。表示は成立しない。WASM 側の引数生成、境界越え、計測用ラッパーは残る。GPU 時間や削減可能量の厳密な上限ではない。

初期フックを使った試行1を除外。順番は2が draw → issue → control、3が issue → control → draw、4が control → draw → issue。

| 条件 | 第2回 | 第3回 | 第4回 | 3回の中央値 ms |
|---|---:|---:|---:|---:|
| control |3.855|3.746|4.029|3.855|
| drop-draw |3.807|3.685|4.056|3.807|
| drop-issue |3.819|3.738|3.754|3.754|

各組の差の中央値は draw が 0.048 ms（−0.027〜0.061）、issue が 0.036 ms（0.008〜0.275）。独立性を仮定した両側符号検定の参考値は p=1 と p=0.25。3組では有意差を判定できない。中央値同士の差とは別。全試行で主要命令を止めても 3.7 ms を超えた。3ms 到達に必要な約0.86msを GL 呼び出しの間引きだけで得る見込みは低い。

## 件数と割り当て

別走行 count-2、721 CPUフレーム。WebGL2 約1040回/フレーム、draw 約139回。直前の同じ状態と一致する候補は約124回（VAO 約41、sampler 約40、blendFunc 約36等）。引数一致の候補で、省略可能との証明ではない。bufferData / bufferSubData は0、texSubImage2D は約4回。渡された配列の残り長の合計は約128KiB/フレームで実転送量とは異なる。

別走行 heap、Chrome HeapProfiler の32KiB間隔の標本（GC済みを含む設定）で推定約3.70MiB/フレーム。大半は js-to-wasm 境界に帰属した。常駐量・リーク・GPU メモリではなく、Flix 関数別の割り当て量は分離できていない。

crest21/ap1〜3 の別走行（W13秒 S12秒）の保存済み CPU profile を再集計。GC は0.069〜0.076ms。RecordExtend を含む末端は0.358〜0.427ms。このうち0.327〜0.391msをスタック上で最寄りの Flix 宣言1個だけに帰属。最大の関数でも約0.013ms。インライン展開の影響がある。工程別の重複なし集計では Group、Plan、Instances、List、Prepare の合計が1.02〜1.14ms。これは実行が必要な処理も含む。仮に半減しても約0.51〜0.57ms。3ms に向けては、変化しない部分の準備と発行をまたいで再利用できるかを検証する。キャッシュが既にあるため、先に毎フレーム変わる行、変わらない行、照合だけのコストを分ける。現状では再利用による利益は未確定。

## 再現手順

各条件を別走行で保存する。条件の順を交替し同一ブラウザ・同一入力・同一ビルドを使う。JSON の glWork は走行合計。raf.cpuFrames で割る。

```sh
d=build/crest22
bin/fge web-perf build/crest17/final --query 'fge=webgl2,autostart,nosw' --size 1780x1001 --settle 5 --sample 12 --inputs 'W:6 S:6' --gl-work count --out "$d/count.json"
# count を control、drop-draw、drop-issue に変更する。割り当て計測は --gl-work count を --heap build/crest22/heap.heapprofile に置き換える。
python3 tools/complexity/impact.py --target 3 --pair "$d/control-2.json" "$d/drop-issue-2.json" --pair "$d/control-3.json" "$d/drop-issue-3.json" --pair "$d/control-4.json" "$d/drop-issue-4.json"
bin/fge refactor complexity --all --profile build/crest21/ap1.cpuprofile --names build/crest17/final/classes.names --report build/crest21/ap1.json --leaf RecordExtend
```

--leaf は復元前の関数名に対する部分一致。--json は attributedMs を返し、selfMs との混同を避ける。ソースとビルドの対応は名前による。impact.py --counts small.json medium.json large.json は LoopCounts の複数走行から呼び出し当たりの入力長と反復数の対数傾きの中央値を求める。指数は観測区間の目安。Crest の WASM に汎用の全関数カウンタを自動挿入してはいない。
