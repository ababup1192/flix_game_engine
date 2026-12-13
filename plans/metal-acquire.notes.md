# 垂直同期オフで 120 fps 付近に揃う原因

2026-12-13、8ed02e74c の [TOMORI](../bench/metal_pacing/README.md)、Apple M5 Pro、macOS 27.2、1920×1080、12,329 体を全更新。修正版 Dawn 7458 で、ソフトウェアの上限と垂直同期を外し、停止監視付きで 60 フレームを 1 回だけ測った。

**120 fps 付近で最も時間がかかったのは、次の描画先を取得する Dawn の呼び出しだった。** 連続 29 区間の平均 8.325 ms のうち、5.803 ms（約 70%）を占める。GPU への送信と表示依頼は合わせて 0.089 ms。これらは CPU 側の呼び出し時間で、GPU の実行時間は含まれる待ちから分離できない。

![フレームごとの処理時間](metal-acquire.svg)

## 今回の計測

[全 60 フレームの記録](metal-acquire.csv)。[前回](multimesh-blocks.notes.md#metal-のフレーム間隔2026-12-13)と同じく、フレーム 10〜59 の開始時刻から 49 区間を集計した。表は各区間の平均（ms）。全体の平均速度は 153.82 fps、開始間隔の中央値は 8.076 ms。アプリのループ速度であり、実際にディスプレイに提示された枚数は未計測。

| フレーム番号 | 開始間隔 | 描画先取得 | 送信 | 表示依頼 | 取得を除く処理全体 |
|---|---:|---:|---:|---:|---:|
| 10〜38（連続して 8.33 ± 0.65 ms） | 8.325 | 5.803 | 0.080 | 0.009 | 2.483 |
| 10〜41（途中の 12.54 ms を含む） | 8.454 | 5.971 | 0.079 | 0.009 | 2.446 |
| 42〜58 | 2.824 | 1.071 | 0.060 | 0.006 | 1.730 |
| 10〜58 全体 | 6.501 | 4.271 | 0.072 | 0.008 | 2.198 |

- 10〜41 と 42〜58 に分けると、平均間隔の差 5.630 ms のうち 4.900 ms（87%）が取得時間の差に当たる。境目は前回と今回のログを見て選んだ。ほかの処理も短くなっており、取得だけが変わったわけではない。
- 最後のフレーム 59 は取得だけで 16.473 ms かかった。次の開始時刻がないため表の集計外だが、グラフと CSV に含めた。フレーム 10 の開始から 59 の処理終了までを使うと 50 フレームで 148.59 fps。終盤の高いループ速度が持続するとは言えない。
- 最初の surface 設定後に IMMEDIATE、CAMetalLayer の displaySyncEnabled が false、maximumDrawableCount が 3、画面の最大リフレッシュレートが 120 Hz と確認した。設定時点のウィンドウの occlusionState は非表示。通常のウィンドウを使い、計測中に各フレームが画面上に見えていたかは記録していない。

## 何を待っているか

[displaySyncEnabled](https://developer.apple.com/documentation/quartzcore/cametallayer/displaysyncenabled) は画面の更新周期に表示を合わせるかを指定する。[nextDrawable](https://developer.apple.com/documentation/quartzcore/cametallayer/nextdrawable%28%29) は描画先をすべて使用中なら空きを待つ。垂直同期をオフにしても [描画先の枚数](https://developer.apple.com/documentation/quartzcore/cametallayer/maximumdrawablecount) には限りがある。

[旧版での詳細計測](metal-drawable.notes.md)では描画先取得の約 99.9% が nextDrawable 内だった。[旧版の表示時刻を再集計](metal-history.notes.md)すると、120 fps 付近では照合できた 287 件すべてで、取得開始時は直前の 3 件の表示が残っており、取得中に最も早い表示時刻を迎えた。

今回も、表示に使った描画先が約 8.33 ms ごとに再利用可能になる説明と整合する。修正版で直接測った範囲は getCurrentTexture の前後まで。GPU の完了、macOS の画面合成、ディスプレイへの提示がそれぞれどれだけ遅れに寄与したかは不明。再び負荷をかける前に、提示結果を追える方法と GPU 時刻の取得方法を検討する。

## 記録方法

- ベンチの jar と修正版の JNI（SHA-256 が a762adf360b997571480e7652da2c47688c7ad8588d571d42ff16a65c3b74421）を使用。計測用の Java クラスだけを先にロードした。実行時に JNI の一致を確認し、ベンチの停止監視とフレーム数を維持した。
- [DawnObjects.java](../render_gl/java/fge/webgpu/dawn/DawnObjects.java) の surface.getCurrentTexture と surface.present、[DawnWebGpu.java](../render_gl/java/fge/webgpu/dawn/DawnWebGpu.java) の queue.submit の前後で System.nanoTime を取得。値を配列に保存し、終了時に出力した。追加の GPU 同期や Metal メソッドの差し替えは行っていない。各フレームの処理時間内に 3 呼び出しがこの順に 1 回ずつ収まることを照合した。
- CSV は ns 単位。start はフレーム 0 からの時刻、interval は次の開始まで、work は処理時間、gap は処理終了から次の開始まで。encode は取得終了から送信開始までの全処理で、入力やシーン更新も含みうる。送信終了から表示依頼までを after_submit、表示依頼から戻った後の残りを finish とした。
