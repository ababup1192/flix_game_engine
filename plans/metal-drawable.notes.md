# Metal の描画先取得

2026-12-13、FGE 9cedcacca、Apple M5 Pro、macOS 27.2、jWebGPU 0.3.4、Dawn / Metal、1920×1080。通常の同期版で垂直同期オフを要求。固定カメラで灯籠 12,329 個を描き、動かす個数を変えた。1 回の起動で各条件 720 フレーム、先頭 120 フレームを除き各 600 フレームで集計した。

## 結論

Java から呼ぶ Dawn の取得時間の約 99.9% を CAMetalLayer.nextDrawable が占めた。フレーム全体に対する割合は全移動時で約 59%。
描画先が再利用可能になるまでの待ちが主因と考えられる。GPU の実行、macOS の合成、表示スケジューリングの各寄与率までは分からない。

| 移動数 | 平均 fps | Dawn 取得平均 ms | nextDrawable 平均 ms | 同 p95 ms | 取得のうち Metal 内の割合 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 12,329 | 160.42 | 3.660 | 3.656 | 9.921 | 99.875% |
| 123 | 195.80 | 4.253 | 4.248 | 12.504 | 99.889% |
| 0 | 204.44 | 4.117 | 4.112 | 11.884 | 99.887% |

全移動時の queue.submit は平均 0.049 ms、surface.present は 0.010 ms。いずれも CPU からの呼び出し時間。GPU 完了時間やパネルの更新回数はこの表から求められない。

## 計測と検証

- ベンチプロセス内の当該レイヤーのみを対象に、JNI の surface.getCurrentTexture と、その中で呼ばれる nextDrawable の開始・終了時刻を記録した。2,160 回すべてで計測区間の包含と 1 対 1 の対応を確認。Java の status 取得、DawnTexture の生成は表の区間外。エンジンの配布物にプローブは入れていない。
- 全回で displaySyncEnabled は false。レイヤーの maximumDrawableCount は 3、framebufferOnly は true、presentsWithTransaction は false。基になる Metal texture のオブジェクトは 3 つ。計測中 120 フレームごとの可視状態の確認は 18 回すべて visible。
- [Apple の nextDrawable の仕様](https://developer.apple.com/documentation/quartzcore/cametallayer/nextdrawable%28%29)では、プールがすべて使用中なら空きが出るまで待つ。[VSync の設定](https://developer.apple.com/documentation/quartzcore/cametallayer/displaysyncenabled)をオフにしてもこの制約は残る。
- 60 フレームごとに addPresentedHandler の有無を交互に切り替えた。各条件で通知あり 300 件、なし 300 件。通知なしでも取得時間の 99.88% 以上が nextDrawable 内だった。通知ありの計 900 件のうち、[presentedTime](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime) が 0 の 50 件は表示時刻の比較から除外した。
- 各条件の集計区間内で texture ごとに前回使用時の表示時刻と今回の取得区間を照合。1 ms 以上かかった取得のうち、再取得した texture の前回の表示時刻が分かる 524 件では、446 件が取得中に前回の表示を迎えた。表示から取得完了までの差の中央値は 0.796 ms。
- さらに 3 枚すべての前回の表示時刻が分かる 487 件のうち、414 件（85.0%）では取得開始時点で 3 枚ともその表示時刻に達していなかった。この比率は通知と表示時刻を確認できた長い取得に限る。
- 以前の描画スレッド比較は [別の計測](render-thread.notes.md)。今回の fps はプローブ付きの参考値で、他エンジンとの速度差を説明する実験ではない。

## 次の比較候補

下記の同梱版は drawable.present を直接呼ぶ。[Apple が推奨する方法](https://developer.apple.com/documentation/metal/mtldrawable/present%28%29)と[調査時の Dawn main](https://github.com/google/dawn/blob/main/src/dawn/native/metal/SwapChainMTL.mm#L85-L102)では command buffer に表示を予約する。
この差が待ちを長くするかは未検証。Dawn の表示方法だけを変え、同じ表示サイズ・シーン・電源状態で nextDrawable と実際の表示時刻、画素差、フレーム間隔の p95 を比較する。API 呼び出しが先に戻るだけでも fps は変わるので、表示時刻が 0 の割合も記録する。

## バイナリ確認

`scratch/tomori/Present/Tomori.jar` の `native/dawn/libjWebGPUarm64.dylib` と MetalProbe の抽出物は SHA-256 が一致した（`89c5b3f30b5b07fa1dd56c7eedc3a93dcaf19bbc0add3f7952af486fa8aa0913`）。アドレスはこの arm64 バイナリ内の値。

- `DawnFormats.java` で IMMEDIATE は WGPUPresentMode.Immediate に変換され、`DawnObjects.java` の configure が setPresentMode に渡す。jar の WGPUPresentMode_Immediate_NATIVE は JNI の n3847900688.n147601365 を呼び、0x7584 で整数 3 を返す。JGPU の SetPresentMode は 0xce3c でその値を保存する。
- Dawn Metal の SwapChain::Initialize は 0x1aa2a8〜0x1aa2b8 で `setDisplaySyncEnabled(GetPresentMode() != 3)` を実行する。従って Immediate が採用されればディスプレイ同期を無効にする。初期化中に最大 drawable 数の変更は見当たらない。
- Surface::GetCurrentTexture は 0x16b5bc で device guard を作り、0x16b5c8 で SwapChainBase 側を呼ぶ。mutex があれば戻った後に解除する。Metal の GetCurrentTextureImpl は autorelease pool を開き、0x1aa53c で nextDrawable を呼び、取得物を保持する。0x1aa588 で texture を取得し、0x1aa5ac の CreateWrapping で Dawn の texture に包む。
- PresentImpl は 0x1aa4d4 で drawable の present を直接呼び、texture の破棄と参照解放、drawable の参照解放を行う。Java 側はその後 dropCurrent を行う。両方の Metal 関数内には明示的な GPU 完了待ちや sleep は見当たらない。
