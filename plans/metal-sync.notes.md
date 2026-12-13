# TOMORI の垂直同期オンでの更新と表示

2026-12-13、Apple M5 Pro、macOS 27.2、120 Hz、Metal。1920×1080 のウィンドウで灯籠 12,329 体の行列を毎回更新した。[前回の調査](metal-onscreen.notes.md)を受け、今回は全試行で垂直同期を有効にした。[試行ごとの CSV](metal-sync.csv) は実行順。

## 3 エンジンのアプリ側の速度

| エンジン | 更新 fps 1 回目 | 更新 fps 2 回目 | 開始間隔 p95 1 回目 / 2 回目 |
| --- | ---: | ---: | ---: |
| FGE、修正版 Dawn 7458 | 120.00 | 119.32 | 9.04 / 8.90 ms |
| Unity 6000.6.12f1 | 119.98 | 119.98 | 8.88 / 8.65 ms |
| Godot 4.7.2 Forward+ | 119.61 | 120.00 | 8.60 / 8.61 ms |

全試行で Metal Performance HUD を有効にし、1 アプリずつ起動した。90 枚のウォームアップ後、FGE は pollEvents 直前の開始時刻 300 個から 299 区間、Unity は Update、Godot は _process の開始間隔を各 300 区間集計。平均 fps は区間数を合計秒数で割った。p95 は短い方から 95% に達した値。入力データは共通で、シェーダ、カリング、描画スレッドの構成には差がある。Unity と Godot は計測中に全 300 枚でフォーカスを確認。FGE のフォーカスと各アプリの合成モードは記録できていない。

[Apple の HUD ログ形式](https://developer.apple.com/documentation/xcode/monitoring-your-metal-apps-graphics-performance)では表示間隔と GPU 時間が対で出る。Unity は両試行とも中央の 98 件で表示間隔が全て 8.33 ms。FGE と Godot は macOS のログで数値が伏せられ、3 者共通の GPU 時間と表示遅延は取得できなかった。各社の更新速度は 120 Hz 付近で揃った。負荷の余裕や同期オフ時の上限の差はこの条件では分からない。

## FGE の表示予約と描画先の枚数

HUD を外し、比較用の Dawn に [計測コード](../bench/metal_pacing/present-probe.patch) を追加した。各行 2 回ずつ。各組の実行順は通常、変更、変更、通常。組をまたいだ差には試行時の負荷の違いも含まれる。

| 表示処理 | Metal の提示 fps | 提示間隔 p95 | 描画先の取得 平均 | 描画コマンド送信直前から提示まで 平均 |
| --- | ---: | ---: | ---: | ---: |
| A 通常の別バッファ | 120.00 / 120.00 | 8.33 / 8.33 ms | 6.01 / 6.01 ms | 30.03 / 30.07 ms |
| B 同一バッファに統合 | 120.00 / 120.00 | 8.33 / 8.33 ms | 5.93 / 5.94 ms | 29.96 / 29.96 ms |
| Three 通常、描画先 3 枚を指定 | 117.53 / 117.94 | 8.33 / 8.33 ms | 6.11 / 6.10 ms | 30.25 / 30.25 ms |
| Two 通常、描画先 2 枚を指定 | 99.19 / 108.89 | 16.67 / 16.67 ms | 7.49 / 6.59 ms | 23.28 / 22.37 ms |

- A と B の提示間隔はともに安定した。取得時間の差は約 0.07 ms。描画用コマンドバッファの GPU 時間も試行間で変動し、統合による一貫した短縮は確認できなかった。
- [描画先の上限](https://developer.apple.com/documentation/metal/synchronizing-cpu-and-gpu-work)を 2 枚にすると提示までの時間が約 7〜8 ms 短縮。12.5 ms を超えた提示間隔は 3 枚で計 2 回、2 枚で計 85 回。120 Hz の安定性を優先して既定の 3 枚を維持する。
- 90 枚のウォームアップと終了処理の影響を受けやすい末尾 10 枚を除き、通番 91〜380 の 290 枚を対象とした。[presentedTime](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime) が 0 の分は CSV の zero に分け、正の提示時刻間で経過時間と間隔を集計した。ready は両経路とも最終パスの記録後、表示予約と commit より前の CACurrentMediaTime。入力から発光までの時間や HUD の Present Delay とは計測点が異なる。取得待ちと GPU 時間は並行し得る。
- 検証専用の別試行で framebufferOnly を解除し、通番 91、190、370 の全画面をメモリ内で照合した。全方式で画素ハッシュが順に `23c39255fa0956bd`、`de45295c801f2048`、`5463ab3f9bb783eb` と一致。時間計測では読み戻しを無効にした。各試行で 390 回の表示予約、390 件の GPU 完了と表示コールバックを確認した。

## 再計測の条件

[ベンチの手順](../bench/metal_pacing/README.md) の `--mode hud` が通常版の比較用。実験用パッチはローカルの修正版 Dawn 7458 に対する差分で、今回の 1 ウィンドウ、同一スレッド、最終パス 1 回、直後に必ず present する構成に限る。複数の submit や present の取り消しに対応しないため配布用には適用しない。

実験時は別の作業場所で QueueMTL.mm と SwapChainMTL.mm のみを再コンパイルし、JNI の署名、シンボル、ロードしたバイナリを確認した。A/B の試行では描画先枚数を変更する部分を含めず、`TOMORI_FUSE=0` と `1` を比較。次の組は枚数指定を追加し `TOMORI_FUSE=0` のまま `TOMORI_TWO` 未設定と `1` を比較。画素照合時のみ `TOMORI_HASH=1`。いずれも HUD の環境変数を外して `TOMORI_RATE=hud` の計測区間を使用した。生ログはローカルの `scratch/tomori/HudAudit/`、Unity と Godot の比較プロジェクトは `scratch/tomori/SyncBench/` にある。

次の比較では灯籠数を段階的に増やし、120 Hz の表示間隔を保てる負荷を探す。今回の結果から通常の表示処理やゲーム向け API は変更しない。
