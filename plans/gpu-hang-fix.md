# WebGPU のウィンドウを開いた直後に GPU が止まり、WindowServer が落ちる件

調べた日: 2026-12-23。Apple M5 Pro（Mac17,13）・macOS 27.2（26B8119）・engine 0.149.0・jWebGPU 0.3.4（Dawn 7458）。

## 結論

- いちばん疑わしいのは、**配っている Dawn が、描く命令のスケジュールを待たずに画面へ出していること**。Dawn の上流は、この追い越しが絵の乱れや GPU hang を起こすとして 2026-04-15 に直した。jWebGPU 0.3.4 の Dawn にはその修正が無い。
- 試作は 2 つ。どちらも `render_gl/java` だけの変更で、API もゲームも変わらない。
  1. **F: `present` の直前に、送った命令がスケジュールされるまで待つ**（描き終わりは待たない）。
  2. **A: 書き込みが 64 MB たまるごとに GPU の完了を待つ**。未完了のコマンドバッファが積み上がらない。
- **これで直るとは言えない**。止まった原因を直接示す記録は無い。ウィンドウでは 1 回開いて普通に動いたが、防げるかは普段の起動で様子を見るしかない。

## 確かめた事

| 事実 | 確かめ方 |
|---|---|
| 17:17 に読まれていたのは配布版の jWebGPU 0.3.4 そのもの | spin の UUID `84E61DE0…` が手元の配布版の dylib と一致 |
| 配布版の `SwapChain::PresentImpl` は `[drawable present]` を直に呼び、待ちも `presentDrawable:` も無い | dylib の逆アセンブルと Dawn 7458 のソース |
| 上流の修正 [6c89318c](https://dawn.googlesource.com/dawn/+/6c89318c3ca666e54bda3c012e9e2c4967ec4fff) は、`present` が最後のコマンドバッファのスケジュールより先に走りうるのを直した物。説明に GPU hang の語がある | コミットの本文 |
| 17:17 の本体のスレッドは `WGPUQueue::Submit` → `PrepareNextCommandBuffer` → `-[_MTLCommandBuffer initWithQueue:…]` の中の semaphore で停止 = **未完了のコマンドバッファが上限に達していた** | スタックのシンボル化（同じ OS の Metal・IOGPU・AGXMetalG17X と配布版の dylib） |
| 同じ時、`com.Metal.CommandQueueDispatch` は `-[IOGPUMetalCommandQueue _submitCommandBuffers:count:]` からカーネルに入って戻っていない | 同上。カーネルの中の関数の名前は取れなかった |
| 12-22 に同じカーネルの場所で止まっていた java は、終了済み（zombie）でも消えていない。止まった後は強制終了でも片付かない | spin |
| Dawn 7458 は `newCommandQueue` を上限の指定なしで呼ぶ。未完了の数を抑える仕組みは無い | QueueMTL.mm |
| Dawn 7458 の書き込みは 16 MB たまるごとに自動で submit し、GPU は待たない。4 MB を超える書き込みは 1 回ごとに転送用のバッファを作る | DynamicUploader.cpp |
| engine の submit は 1 コマに 1 回と、描く途中で絵や buffer を作る時。絵の書き込みは全部 `writeTexture` で、完了を待つ所は無かった | `submitEncoder`・`flushPending`・`uploadTexture3d` |
| jWebGPU 0.3.4 に `onSubmittedWorkDone`・device lost・Dawn の toggle の口は無い（Dawn 本体の中にはある） | javap |
| jWebGPU の最新は 0.3.4。master も Dawn 7458 のまま | Maven の metadata・master の libs.versions.toml |
| 配布版の dylib は `Queue::WaitForCommandsToBeScheduled()` を公開している。中身は、たまった命令の submit と `waitUntilScheduled` | nm と逆アセンブル |

最初のコマまでの量: `obake-chosa` の約 0.9 GB は、16 MB ごとの submit なら多くて 56 回前後、約 1.7 GB なら 100 回前後（計算値。ウィンドウの起動では測っていない）。1 回の submit に載るのは 16 MB と、しきい値をまたいだ絵 1 枚分まで。Metal の既定の上限は 64 個（Apple の文書による値で、この機械では測っていない）。

## 推測（確かめていない）

- 止まる筋道: 起動時は大量の転送が先に並び、描く命令のスケジュールが遅れる。そこで `present` が追い越し、WindowServer がまだ描かれていない描き先を待ち、GPU の受け付けが止まる。
- 合う点: 起動の数秒だけ・たまにしか起きない・量を減らしても起きた・別のゲームでも同じスタック・画面が止まった（:12.7）後に本体が止まった（:13.9）。
- 合わないか、言えない点: カーネルの中で何を待っているかは不明。macOS / M5 のドライバ側の不具合でも同じ見え方になる。16:05 の回は、落とした java が記録に無く、同じ原因かは言えない（記録の java は watchdog の後に起動した物）。

## 公開されている報告

- WoW Forever（[US 2352734](https://us.forums.blizzard.com/en/wow/t/macos-27-and-forever-windowserver-crash/2352734)）: M5 Pro などで、読み込み中に WindowServer が落ちる。画質を下げて直った人と直らない人がいる。
- [nxnative#1326](https://github.com/seedds/nxnative/issues/1326): 絵の転送中に GPU hang。エラーの後に送るのをやめる対処を入れた（保守者は効くと言うが、報告者の確認は見つからない）。
- [mokume#2052](https://github.com/mokume-metal/mokume/issues/2052): 時間切れの後も queue を作り続けて WindowServer が止まった。時間切れの後に新しい queue を作らない形にした。
- どれも原因が同じとは言えない。Apple の説明や、直った OS の版は見つからなかった。

## 案の比べ

| 案 | 説明できる事実 | 効く見込み | 起動時間・メモリ | 絵 | 確かめ方 |
|---|---|---|---|---|---|
| **F: present の前にスケジュールを待つ**（試作） | たまに起きる・量だけで決まらない・別のゲームでも起きる・画面が先に止まる | 高め。上流が GPU hang の対処とした順序と同じ | 1 コマに短い待ち（ウィンドウで測った差は 1 ms 未満） | 変わらない | Dawn のテスト・ウィンドウで 1 回 |
| **A: 64 MB ごとに完了を待つ**（試作） | 上限待ちのスタック・起動直後だけ | 中。引き金を引く確率と、止まった時に積み上がる量を減らす | 下の「試作の確かめ」。転送用の写しは約 64 MB まで | 変わらない | 画素の比べ |
| B: 未完了のコマの数に上限 | 上限待ちのスタック | 低め。drawable の枚数が既に抑えている | ほぼ変わらない | 変わらない | — |
| C: 読み込み中も FIFO | 起動直後だけ | 低〜中。追い越しは FIFO でも起きる | 起動画面を出すたびに最大 1 回の垂直同期を待つ | 変わらない | ウィンドウ |
| D: 直した Dawn に替える | F と同じ + 描き先が取れない時の扱い | F と同じか上 | 変わらない | 要確認 | ネイティブを組んで署名・配布する |
| E: 応答が無ければ送るのをやめる | 止まった後の積み上がり | 予防にはならない。止まった命令は取り消せない | 変わらない | 変わらない | 実際に止めないと試せない |
| wgpu-native へ替える | — | 不明 | 不明 | 変わりうる | 大きな作り直し |

D は手元に試みがある: ブランチ `codex/static-row-visibility` のコミット `8e325116f`（2026-12-13・main に未取り込み）が、上流の 2 つの修正を Dawn 7458 に移して組む手順を持つ。配布版の時は `present` の前に**描き終わりまで**待つ形で、F より待ちが長い。
D だけが直せる物: `nextDrawable` が 1 秒待って空を返した時の扱い（[5f9fb000](https://github.com/google/dawn/commit/5f9fb000bd25dcef16ced3312c8c8d06218a06dc)）。

A は、GPU の返事が 10 秒来なければ例外で止まる（既にある `pump` の時間切れ）ので、E の一部を兼ねる。その後の片付けが終わるかは未確認。

## おすすめ

F と A を一緒に入れる。上流の修正の入った jWebGPU が出たら F を外す。

## 試作

- `DawnNatives.findSymbol`・`DawnWebGpu.waitUntilScheduled`・`DawnSurface.present`（F）。関数が見つからないネイティブでは `waitIdle` で待つ。
- `DawnWebGpu.noteUpload`（A）。画面へ出すたびに数え直す（毎コマの小さな書き込みで、遊んでいる途中に待ちが入らないように）。
- テスト: `render_gl/test/TestSubmitOrderDawn.flix`。

### 試作の確かめ

| 見た物 | 結果 |
|---|---|
| `make test-render_gl` | 1414 件通過・失敗 0・SKIP 0（新しい 4 件を含む。ウィンドウは開かない） |
| 画素 | `obake-chosa` の写しを `bin/fge render` で GPU 描画。main・title・house_day・loft_room の PNG が、配布中の 0.149.0 の jar と試作の jar でバイト単位まで同じ |
| 転送の量（同じ 4 場面を続けて描いた 1 回） | 合計 2.37 GB 以上・書き込み 1,099 回・そのうち 16 MB 以上が 50 回 |
| A の待ち | 31 回・合計 115 ミリ秒 |
| 4 場面の全体の時間（jar の作り直しを除く・各 2 回） | 前 8.3・8.7 秒、後 8.4・10.1 秒。揺れが大きく、差があるとは言えない |
| メモリの最大（maxrss） | 前 11.3・11.6 GB、後 9.6・11.6 GB。減ったとは言えない |

画面なしの描画は `present` を通らないので、**F が確かめられたのは「呼べて、戻ってきて、エラーが出ない」ことだけ**。ウィンドウでの速さは下の「ウィンドウでの確認」。止まらなくなるかは未確認。
jar は試作の後に `make gl-jar` で組んだ `fge-gl-2e66f0f23103`。3 つの flix.toml はこの名前を指すが、Release はまだ無い。

## ウィンドウでの確認

2026-12-23 18:17 に、下の手順でタイトルの画面を 45 秒、1 回開いた。終了コード 0・WebGPU のエラー 0・画面が止まった記録 0。

| 600 コマごとの値 | 対策前（同じ日の 3 回） | 対策後（1 回） |
|---|---|---|
| 最初の 600 コマの間隔 avg / p99 | 8.40〜8.42 / 11.0〜11.4 ms | 8.46 / 11.9 ms |
| その後の間隔 avg / p99 | 8.33〜8.35 / 9.2〜9.4 ms | 8.33〜8.35 / 9.2〜9.7 ms |

### 手順（開くにはユーザーの許可が要る）

止まると全アプリが閉じるので、先に保存する。1 本だけ開き、強制終了はしない。

1. `obake-chosa` の**写し**の `lib/external/` で、`fge-gl-f99232a68d37.jar` の中身を `build/gl-jar/fge-gl-2e66f0f23103.jar` に差し替える（名前は元のまま。エンジンは 0.149.0 のまま）。
2. 写しの `src/` を 1 行変えて jar を作り直させ、`build/headless/headless.jar` の `DawnWebGpu.class` に `waitUntilScheduled` があるかを見る。`lib/external` の差し替えだけでは、前に作った jar が使い回される。
3. 写しの根で `FLIX_GE_FRAME_STATS=1 bin/fge run --seconds 45` を 1 回流す。
4. 見る物: 起動画面からタイトルまで進む・最初のコマの秒数・画面を待つ時間（普段と比べる）・終了コード 0。

1 回通っても、直った証拠にはならない（今の版も十数回は通っている）。分かるのは「待ちを足しても普通に動き、遅くならない」ことまで。効いたかどうかは、普段の起動で数週間起きないかで見る。

## ユーザーに決めてもらう事

1. F と A を engine に入れるか。入れるなら `render_gl/java` のハッシュが変わるので、Release `fge-gl-2e66f0f23103` を作る（main への push で gl-jar.yml も流れる）。
2. D（直した Dawn を組んで配る）まで進むか。
