# Mac の表示ありベンチで更新速度に差が出た理由

2026-12-13。Apple M5 Pro、macOS 27.2、Metal、TOMORI、1920×1080、灯籠 12,329 体を毎回移動。過去の WindowServer 停止を踏まえ、垂直同期オフの実行は追加せずにログとソースを照合した。

**FGE では表示用の描画先を取得するときの待ちが、アプリの更新間隔に強く現れていた。** Unity と Godot のログにはこれほど長い周期的な待ちが現れていない。両者が実際に提示した枚数と、待ちをどこで吸収したかは未計測。

## フレームごとの記録から分かった差

[試行別の集計 CSV](metal-onscreen.csv)。平均 fps は合計区間数を合計秒数で割った。p95 は短い順に並べて 95% に達する区間。8.33 ms 付近は 1/120 秒の前後 0.5 ms に入る区間で、実際の表示を検出した件数とは異なる。

| 実行 | 計測点 | 平均 fps | 平均間隔 | p95 | 8.33 ms 付近 |
| --- | --- | ---: | ---: | ---: | ---: |
| Unity 6000.6.12f1 | Update 開始 | 606.32 | 1.649 ms | 1.804 ms | 0 / 600 |
| Godot 4.7.2 | _process 開始 | 329.72 | 3.033 ms | 3.355 ms | 2 / 600 |
| FGE 初期版 | presentFrame 復帰 | 143.52 | 6.967 ms | 11.153 ms | 251 / 600 |
| FGE 行列更新 API 変更後 | presentFrame 復帰 | 162.39 | 6.158 ms | 13.461 ms | 207 / 620 |
| FGE 修正版 Dawn 7458 | pollEvents 直前 | 153.82 | 6.501 ms | 8.833 ms | 29 / 49 |

先頭 3 行は 90 枚のウォームアップ後に各 300 区間を 2 回。後の 2 行は別の試行で、診断付き 1 回と [修正版 Dawn の短い計測](metal-acquire.notes.md) 1 回。修正版では開始時点で画面の最大リフレッシュレート 120 Hz、同期オフ、描画先 3 枚、可視フラグ 0 を確認した。計測中の可視状態、合成モード、画面ロックの有無は 3 社で揃えて記録していない。別の旧版試行では [18 回とも可視](metal-drawable.notes.md) でも待ちが発生した。

メッシュと初期配置は SHA-256 が一致。シェーダ、カリング、時間の計測点、描画スレッド構成は異なる。Unity の三角形数は入力からの計算値。各社の GPU 処理量や画素の完全一致までは確認していない。

### Unity

スタンドアロンのログで Metal、1920×1080、VSync 0、`kGfxThreadingModeThreaded` を確認。1.649 ms のうち全行列の更新までが平均 1.344 ms。その後に最大 500 体ずつ 25 バッチを要求する。[描画スレッド](https://docs.unity3d.com/6000.6/Documentation/ScriptReference/Rendering.RenderingThreadingMode.MultiThreaded.html)と処理が重なるため、残り 0.305 ms は GPU 時間に換算できない。

初回は 300 区間が 494.592 ms。この間に 120 Hz で更新できるのは約 59 周期。全更新が順番に 1 周期ずつ表示されたという解釈は成立しない。どの更新が描画・提示されたかは不明。スレッドの分離だけで持続的な差を説明することもできない。次に [Unity Profiler](https://docs.unity3d.com/6000.6/Documentation/Manual/profiler-markers.html) を使う場合はメインの Gfx.WaitForPresentOnGfxThread と描画側の Gfx.PresentFrame を併せて確認する。

### Godot

Metal Forward+、VSync 0。3.033 ms のうち GDScript の行列更新が平均 2.743 ms。残りの合計は 0.290 ms だった。4.7.2 の通常経路では [画面に転送する準備](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/renderer_rd/renderer_compositor_rd.cpp#L38-L48) で [描画先を取得](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/rendering_device.cpp#L4845-L4865) する。Godot も [最大 3 枚の drawable と nextDrawable](https://github.com/godotengine/godot/blob/4.7.2-stable/drivers/metal/rendering_context_driver_metal.cpp#L122-L201) を使う。[最後の描画コマンドバッファで表示を予約してから commit](https://github.com/godotengine/godot/blob/4.7.2-stable/drivers/metal/rendering_device_driver_metal3.cpp#L273-L307) する実装が確認できる。実行時の個々の取得待ち時間は不明。

### FGE

[修正版 Dawn の CSV](metal-acquire.csv) で、フレーム 10〜58 の 49 件すべてがループ開始から 0.010 ms 以内に描画先の取得を始めている。[ウィンドウ処理](../render_gl/src/LwjglLayer/Internal/WebGpuWindowLayer.flix) は、待ちが続くと入力直前に先に取得しておき、完了後に新しい入力を読む。早く取得しても表示依頼まで描画先を保持する。待ちが短いときは最終パス直前に取得する。

| 区間 | フレーム間隔 | 取得待ち | 取得完了から submit 開始まで | submit 呼び出し | present 呼び出し |
| --- | ---: | ---: | ---: | ---: | ---: |
| 10〜38 | 8.325 ms | 5.803 ms | 2.313 ms | 0.080 ms | 0.009 ms |
| 42〜58 | 2.824 ms | 1.071 ms | 1.608 ms | 0.060 ms | 0.006 ms |

**どちらの区間も取得開始は同じく早い。** フレーム間隔の差の約 86% は取得時間の差で、取得位置だけでは切り替わりを説明できない。最後の 59 枚目は取得に 16.473 ms かかっており、終盤の速度も持続していない。[Apple の説明](https://developer.apple.com/documentation/quartzcore/cametallayer/nextdrawable%28%29) どおり、同期を外しても使用中の描画先が空くまで待つ。GPU 実行と画面合成のどちらが長引いたかは判別できない。取得を遅らせるのは [Apple の推奨](https://developer.apple.com/library/archive/documentation/3DDrawing/Conceptual/MTLBestPracticesGuide/Drawables.html) だが、FGE では入力のタイミングとの両立を調べる必要がある。

[修正版](../render_gl/native/dawn/metal-7458.patch) は [Dawn の競合修正](https://dawn.googlesource.com/dawn/+/6c89318c3ca666e54bda3c012e9e2c4967ec4fff) を取り込んでいる。[描画コマンドの submit](https://dawn.googlesource.com/dawn/+/d952ec49e3d4b719c7196cfcb7d2a25b6c8b070d/src/dawn/native/metal/QueueMTL.mm#227) の後、表示を次のコマンドバッファに予約して送る。Godot との違いは検証候補。修正版がない場合の [Java 側の待機](../render_gl/java/fge/webgpu/dawn/DawnObjects.java) はこの修正版の試行には入っていない。

## 既に試した方法と次の比較

- [取得位置の切り替え](present-overlap.notes.md)では全移動で表示直前 148.4 fps、入力直前 152.5 fps。入力処理付近から present 復帰までは 6.73 → 2.81 ms、フレーム間隔 p95 は 10.46 → 13.03 ms。実際の入力から発光までの遅延は未計測。
- [描画スレッドを使う実験](render-thread.notes.md)では全移動が 162.17 → 173.93 fps、固定が 199.85 → 173.47 fps。全移動で入力処理付近から present 復帰までが 2.50 → 9.92 ms。単純に既定を変える根拠は弱い。
- [別コマンドバッファを追加する旧版の実験](metal-present-ab.notes.md)も一貫した短縮は得られなかった。Godot と同じバッファにまとめる方法は未検証。

次は各アプリを 1 本ずつ同じ前面・同じ画面・実画素サイズで動かし、垂直同期オンから始める。[Metal Performance HUD](https://developer.apple.com/documentation/xcode/understanding-metal-performance-hud-metrics) の実リフレッシュレート、直接表示か合成か、Frame Interval、GPU Time、Present Delay を記録する。同時にアプリの更新数、Metal の表示要求数と提示時刻を照合する。[提示時刻 0](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime) は未提示または破棄として別集計する。同期オンの測定では同期オフ時の速度差は確定できない。

この比較で 120 Hz に揃う場合は、同じ画質で灯籠の数を増やし、8.33 ms の表示間隔を安定して維持できる負荷と遅延を比べる。FGE が先に遅れる場合に Metal System Trace で drawable の取得・GPU 完了・提示を分離する。競合修正を外す実験や、毎回 GPU の完了を待つ変更は行わない。

## 集計元

ローカルの `scratch/tomori/` 以下。Unity は `comparison/initial/unity21.log` と `unity31.log`、Godot は `results/3-godot1.log` と `6-godot1.log`、FGE 初期版は `results/4-fge1.log` と `5-fge1.log`、行列更新版は `comparison/records/new1-2.log`。各 `sample` 行の第 1 数値が間隔（ns）。FGE の第 2 数値は行列計算が後続処理に回る場合があるため更新時間の比較から除外した。修正版は `metal-acquire.csv` のフレーム 10〜58。異なる試行間で時間を引き算して GPU 性能に換算しない。
