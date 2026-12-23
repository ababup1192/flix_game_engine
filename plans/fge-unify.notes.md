# fge 統一の引き継ぎメモ
- 段: 測る（済）→ 設計とレビュー → 1 段目 → 比べ → 2 段目 → 3 段目 → 仕上げ
- 測った数字は plans/fge-unify.md の 0 節。測りの道具: obake-chosa のコピー（scratchpad/obake・元は触らない）、PvRender に時計を足した。
- 描画は決定的: 同じ範囲 2 回・続けて描く、どちらも 24 コマの差 0。
- 区間 H.264 + `-c copy`: 360 コマ、SSIM 0.976220（一括 0.976223）、時刻のずれ 0。
- 1 段目の結果（obake-chosa のコピー・M5 Pro）: PV 仕上げ 18 秒分 今 77.0 秒 → 新 48.9 秒。全編の下書き 今 約 88 秒 → 54 秒。全編の仕上げは 349 秒（別のセッションが同時に GPU を使っていた回なので、前との比べには使わない）。
- 画素: ffv1 で新旧 24 コマの差 0。H.264 は元の絵に対する SSIM が今 0.9727・新 0.9732、大きさはどちらも 57 MB。音の長さも同じ。
- flow の動画は前後で同じハッシュ（game-starter の title.flow・tape.flow）。
- 止め方: Ctrl-C・fge を kill -9・ffmpeg を kill -9 の後、どれも残る java と ffmpeg は 0（HEADLESS_RESIDENT=1 の環境で）。
- 2 段目: master.sh と同じ手順を tasks の steps に書き、WAV のハッシュが一致。bake_all.sh の順と並列も steps で流れる。
- 段 3 の設計は plans/fge-unify-make.md。第 1 版 72 点 → 第 2 版で反映。

## 3 段目（make にしかなかったコマンド）の確かめ（M5 Pro・2026-12-23）
- テープ: game-starter の写しで `make tape FLOW=e2e/tape.flow TAPE_PLAY=0` の video.mp4・strip.jpg が前後で同じ MD5。tape.json の差は `game`（フォルダ名）の 1 行だけ。同じ入力の 2 回目は 0.3 秒で頁だけ作る。
- 書き出し込みのテープ: 書き出しと頁まで完走。Chrome の確かめ中に INT → 終了コード 130・1 秒以内・Chrome / java / ffmpeg は残らない。
- `web-pages-stage`: 音で止まる（1）・`AUDIO=ok` でコミットまで・置いた頁を Chrome で開けた（0）。bin/web-pages-stage.sh からも同じ。
- `fge lint`: templates/game-starter で 0。
- 束を作り直した後の PV 24 コマ（ffv1）: 旧手順・1 段目・今の 3 つとも同じ MD5。`make test-engine_full` 10 / 0。
- `run --seconds`: 0 で閉じた回と、124 になった回がある（下）。

### 前からある問題（直していない）
- `stop` は閉じるボタンと同じ扱いなので、終了の確認画面を出すゲーム（game-starter）は答えを待ち続けて閉じず、`--seconds` が 124 になる。main の engine・main の fge でも同じ。ウィンドウが隠れていることは原因ではなかった（自動の終了要求では確認画面を出さない形で直した）。
- `bin/fge export-web` は `FLIX_JAR` が無いと engine の `bin/flix.jar` を使う。この Mac の main の checkout ではそのリンクが 0.80.0 を指していて、書き出しが「0.82.2 が要る」で止まる。`FLIX_JAR=$(FLIX_PRINT_JAR=1 bin/flix)` を付ければ通る。

### 実装後のレビュー（80 点 → 指摘 1〜10 を直した）
割り込みの後に、撮り始めていない flow の動画を消さない・jar 作りと頁作りの間も割り込みで止まる・Windows の Job を 2 回閉じない・`TAPE_PLAY=1` などの明示が project.json に勝つ・`FLIXLINT_STAGE` をいつも渡す・手順から呼んだ作業の `window` と `${名前}` と env の強さを直に流した時とそろえる・リンクや入れ子の git があっても使い回す・無い音は撮る前に止める・終了コードの組み立てを `proctree.ExitCode` に 1 つ。
直した後: Go 128 パッケージ緑・PV 18 秒分 45 秒（旧 77 秒）・テープの video.mp4 は旧と同じ MD5。

### シェルの無い Windows で動かない所
`bin/headless-run`・`bin/flix` がシェルなので、描く・撮る・型検査・テストは Git Bash が要る（fge が自分で探して使う）。`TAPE_AFTER_EXPORT` に書いた 1 文も同じ（`afterExport` に tasks の名前を書けば、`steps` の作業は Git Bash なしで流れる）。
実機で未確認: Windows の Ctrl-C・Job での停止・`stop` での終わり方、Linux の WebGPU での撮影。Go のテストは `.github/workflows/fge-tools.yml` で 3 つの OS とも緑（2026-12-23）。
PV 全編の仕上げ（空いている時・`--fresh`）: 182 秒。旧手順は見積もりで約 340 秒（描画 約 4 分＋圧縮 約 100 秒。全編を通しては測っていない）。
