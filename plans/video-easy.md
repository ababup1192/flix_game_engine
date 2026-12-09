# 動画を手軽に撮る計画（`bin/fge video <flow>`）

調べの出どころ: `plans/video-easy.notes.md`（節 A・B・C）と、この計画の段 1（確かめ）。人の承認: engine の拡張 OK。

## 0 ねらいと、確かめて分かったこと

ねらい: ゲームの flow 1 本から、目印（mark）の区間だけを音付き mp4 にする。commit・web 書き出しは要らない。ffmpeg が無い時は黙って遅い道へ落とさず、止めて直し方を言う。

確かめて変わった前提（行番号・名前は今も合っている。VideoOut.flix: flowTake 169・segmentsOf 205・writeFlow 221・writeTape 236・writeTapeFiles 255・writeAudio 315・writeGlOrSoft 392・startOne 812・tapeMain 881）:

1. **`until <式> max <秒>` が既にある**（Flow.Step.Until・Flow.Parse.exprOf。`until money>=100 max 60`）。計画の項目 4 の「wait-until」は**新しい動詞が要らない**。足りないのは待つ相手の probe（雛形に進み具合が無い）と、書き方の案内だけ。
2. **ffmpeg の探し方は 3 箇所で別実装**: Flix `VideoOut.settingsOf`（FFMPEG → 素の `ffmpeg`）・Go `compare.findFFmpeg`（go/internal/compare/compare.go:616。FFMPEG → PATH → /nix/store の順。notes の「PATH・FFMPEG・nix store」は順が逆だった）・Go `tapecheck.findFFmpeg`（FFMPEG か PATH だけ）。mk/tape.mk の `flow-mp4` は素の `ffmpeg`。
3. `devbox.lock` があるのは game-starter（2D）だけ（3D には無い。レビュー 9）。**雛形の devbox.json に ffmpeg は足さない**（決定。新しいゲームごとに devbox install が ffmpeg を取りに行きベンチの時間に効く・lock も 2D だけ直すことになる）。代わりに探し順と、止まった時の文で足りる。
4. `refactor search --cached` は engine_full と templates を索引していない（`tapeMain` などが 0 件）。VideoOut は grep と `Read` で引いた（索引外だから）。engine_full には test フォルダが無い（VideoOut にテストが 0 本）。→ 純粋な切り出しの計算は engine_world へ置き、テストを付ける。
5. 既存の `FlowVideo.play`（雛形 2D・3D・ベンチのゲームにもある。**sound-novel-starter は独自実装で tapeMain を呼ばないので対象外**）はそのまま使える。入口を足さず、`tapeMain` が環境変数 `FLOW_CLIP` を見て分ける形にすれば、**既存のゲームは 1 行も直さずに** `bin/fge video` が効く（headless-run は入口を src の `pub def` から拾うので、新入口は全ゲームの編集が要る）。

## 1 出来上がりの形（人に見える物）

```
bin/fge video e2e/record.flow            # → debug/video/record.mp4（音付き・x264/AAC・30 fps）
bin/fge video e2e/record.flow --cpu      # GPU を使わず SoftRaster で塗る（遅い。ffmpeg は要る）
bin/fge video e2e/record.flow --fps 60 --out /tmp/a.mp4
make video FLOW=e2e/record.flow          # 同じ物の別名（mk/tape.mk）
```

- **出力先**: 既定 `debug/video/<flow の名前>.mp4`（sound-novel-starter の `flow-video` と同じ置き場）。作業フォルダは **`debug/video/clip/<名前>/`**（audio.f64・frames.json・drawhash.txt。成功したら消す。`--keep` で残す）。`make tape` の `debug/video/<名前>/`（tape-shoot が先に削除して書く）とは分け、消し合わない。tape.json は書かない。mp4 は `<名前>.part.mp4` に書き、終了コード 0 で rename（落ちた・GPU の途中で Soft へ移る時は part を消す）。
- **区間**: flow の `mark in_<名前>` ～ `mark out_<名前>` の区間だけを順につなぐ。**`in_`/`out_` の組が 0 の flow は全体を 1 区間**にし、`[video] in_/out_ が無いので全体（N 秒）を撮る` と 1 行言う（今は Err。手軽さのため。`mark title` などの場面名は組に数えない。`in_` だけ・`out_` だけの片割れは今まで通り Err）。
- **倍速区間**: `mark in_<名前>@4` と書くと、その区間を 4 倍速にする（`out_` 側は書かない）。コマは (間引き × 4) 個ごとに 1 枚、その区間の音は**無音**（倍速の音は聞けない。時間だけ縮める）。区間のつなぎ目と無音の切り替えには数 ms のフェードを入れる（「プツ」を消す）。音の無いゲームは無音の音声トラックが入る。既定は等倍（`@` なし）。待ち（`until` の最中）を倍速にするのが想定の使い方。`@` の値は 2 以上の整数。
- **flow が途中で止まった・until が max に当たった**: mp4 は書かず、止まった行と理由を 1 行（終了コード 1）。壊れた動画を残さない。
- **ffmpeg**: 撮る前に探し、無ければ java を起こす前に止めて直し方を言う（M1）。`--cpu` は「GPU を使わない」だけで、連番 PNG→mp4・音の AAC に ffmpeg を使うので ffmpeg は常に要る。ffmpeg 無しで出せる物（PNG 連番＋audio.f64）の口は今回作らない。

## 2 段階

依存: M1（独立）→ M2 → M3。M4 は M1 のあとなら並べてよい。**java・go・make を回す担当は同時に 1 人**。

### M1 ffmpeg の探し方を 1 本にする（効果が一番早い。`make tape` の 4 分の遅れもここで消える）

| 直す物 | 中身 |
|---|---|
| 新規 `go/internal/ffmpegcmd`（`Resolve(gameRoot, engineDir, env) (path, tried []string, err)`（gameRoot = cwd。ゲームの根の devbox を探すのに要る））| 順は **FFMPEG（動かなければ「FFMPEG=… は動かない」と 1 行言ってから次へ）→ PATH → ゲームの根（cwd）の `.devbox/nix/profile/default/bin` → engine の devbox の bin → main の checkout の devbox（worktree のとき）→ /opt/homebrew/bin・/usr/local/bin → /nix/store/*-ffmpeg-*-bin（版の新しい物）**。各候補は `-version` が通る物だけ。配った engine（go/ 無し）には .devbox が無いので、ゲームの根の devbox が要（Studio・素のターミナルは devbox shell の外）。見つからない時の文は「ffmpeg が要る。探した所: …／入れ方: ゲームのフォルダで `devbox add ffmpeg`・macOS は `brew install ffmpeg`・場所を教えるなら `FFMPEG=<パス>`」。devbox の bin 一覧は `javacmd`（go/internal/javacmd/javacmd.go）の物を共有の関数へ出して両方が使う（bin/java-resolve.sh の `fge_devbox_bins` と同じ決まり）。|
| 新規 `go/cmd_ffmpeg.go`（`bin/fge ffmpeg [--path|--require]`）| `--path` はパスだけを出す。`--require` は無ければ終了コード 2 と上の文。mk と video が呼ぶ口。|
| `compare.findFFmpeg`（compare.go:616）・`tapecheck.findFFmpeg`（fixtures.go:223）| 自前の探しをやめ ffmpegcmd を呼ぶ。「Go 側とそろえる」はこれで 1 本になる。|
| `mk/tape.mk` の `tape-shoot`・`flow-mp4`・`tape-args` | 撮る前（`tape-args` の次）に `fge ffmpeg --require` で検査して FFMPEG を export。**探しは `flow-mp4` の中にも入れる**（`ff=$${FFMPEG:-}; [ -n "$$ff" ] || ff=$$("$(ENGINE)/bin/fge" ffmpeg --require) || exit 2; "$$ff" …`）。templates/sound-novel-starter/Makefile:64 が FFMPEG を export せずに `$(call flow-mp4,…)` を呼ぶので、`$$FFMPEG` 直書きにすると壊れる。撮り終えてから mp4 で落ちる今の順を、撮る前に止める順へ。|
| `VideoOut.writeGlOrSoft`（:392）・`VideoOut.startOne`（:812） | 落ちた原因が ffmpeg を立てられない時の 1 行を「ffmpeg が無いので SoftRaster（約 10 倍遅い）で撮る。直し方: bin/fge ffmpeg --require」に。**Flix 側は黙って落とす道を残す**（compare・CI が FGE_GPU=auto の落ちに頼る可能性があるので止めない）。止めるのは入口の Go 側（bin/fge video・make tape）の撮る前の検査。CPU で撮りたい人は `FGE_GPU=off`（既存）か `--cpu`。|
| （任意・M1 の最後）`bin/headless-run` | FFMPEG が未設定の時だけ `fge ffmpeg --path` で埋める（費用は -version 1 回）。sound-novel・rpg の make video・直呼びの黙った Soft 落ちも同時に消える。やるかは実装担当が費用を測って決める。|
| 雛形の devbox.json | **触らない**（決定）。止まった時の文が `devbox add ffmpeg`・`brew install ffmpeg`・`FFMPEG=` を案内する。|

- テスト: `go/internal/ffmpegcmd/ffmpegcmd_test.go`（javacmd_test.go の形。**探す場所を注入**する。FFMPEG が効く・壊れた FFMPEG を 1 行言って飛ばす・PATH 優先・ゲームの根の devbox・engine の devbox に落ちる・brew の bin・worktree が main の devbox を借りる・全部無い時の文に入れ方が出る）。`go test ./internal/ffmpegcmd ./internal/compare ./internal/tapecheck` を 1 本ずつ。
- **M1 の受け入れ**（M1 単独の効果）: ffmpeg が PATH に無い所（PATH から外し、devbox か brew の物だけが見つかる状態）で `make tape` を流し、`frames.json` の `painter` が `gl` になる（今は soft に黙って落ちる）。ffmpeg がどこにも無い時は java の前に 2 で止まるのは単体テストで確かめる。
- 速さ: ffmpeg を渡した時の GPU の道（66 秒で 25 秒）に常に乗る。無い時は java を起こす前（1 秒未満）に止まる。
- 汎用性: 探す口は動画の種類に依らない（compare・tape・video・ほかの道具が使う）。

### M2 engine 側: 区間を音付き mp4 に撮る口

| 直す物 | 中身 |
|---|---|
| 新規 `engine_world/src/Flow/Cut.flix`（`Flow.Cut`・純粋。`Clip` が既にあるので Cut のまま。文書の語は「区間（segment）」）| `VideoOut` の `segmentsOf`（:205）・`cutTake`・`strideOf`（:199 付近）をここへ移し、(1) `mark in_<名前>@<N>` の読み（N は 2 以上の整数。書き間違いは Err）(2) `in_`/`out_` の組が 0 の時は全体 1 区間（`mark title` のような場面名だけの flow も同じ） (3) 区間ごとの間引き（等倍は stride、倍速は stride × N）(4) 音用の列 `heard: List[(Flow.Played[w], Bool, Int32)]`（Bool = 聞こえる。倍速の区間は N 個ごとに 1 つ・聞こえない。**Int32 = 区間の番号**）を返す。**フェードの位置の決め方**: 区間の番号が前の標本と変わる所、聞こえる/聞こえないが切り替わる所に、数 ms のフェード（下り→上り）を掛ける。掛ける場所は VideoOut の `writeAudio` が混ぜ終えた標本の列（`AudioMixdown` は直さない）。ClipSpec は「mp4 のパス・fps」だけに絞り、Encoder の旗は VideoOut に残す。(5) FLOW_CLIP で分ける所を純粋な `clipOf(env): Option[ClipSpec]` に 1 箇所へ切り出す。層は engine_world に収まる（Flow.Played・Flow.Outcome が engine_world にある）。|
| `VideoOut.flowTake`（:169）・`FlowTake`（:166）| `FlowTake` に `playFps = Float64` と `heard`（上の音用の列）を足す。**`played` は今まで通り区間の全フレーム（倍速でも間引かない）**。rpg-starter・retro3d-horror の VideoRender が `VideoOut.flowTake` と `#played` で音を混ぜていて、間引くと音の長さが狂う。`takeOfScript` は `Flow.Cut` を呼ぶ形に。`writeFlow`（:221・使い手 0）は clip の絵の部分に置き換えて**消す**（死んだ口を残さない）。消す時に docs/flow.md・agents-pack/guide/test-flow.md の keywords（writeFlow）・docs/api-digest も直す（ベンチのゲームの AGENTS.md の語にも出ている＝配った guide の語）。|
| `VideoOut.writeAudio`（:315）| 引数を `Flow.Outcome` から `List[(Flow.Played[w], Bool)]` へ。聞こえない物は `plays`・`sustained` を空にして混ぜる（`mixerAt` はそのまま）。`writeTapeFiles`（:255）は全部 `true` で呼ぶ。private のまま。|
| `VideoOut.tapeCode`（:~890）| 環境変数 `FLOW_CLIP`（出力 mp4 のパス。無ければ今まで通り tape）を読み、あれば新しい private `clipCode`: ① `flowTake`（落ちたら `FAIL <flow>:<行>: …` を出して 1）② `writeAudio` で `<FLOW_OUT>/audio.f64` ③ `video#encoders` に Encoder 1 本（`rate = fps`・`inputs = -f f64be -ar 44100 -ac 2 -i audio.f64`・`outputs = -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p -c:a aac -b:a 160k -shortest -movflags +faststart <名前>.part.mp4`（**outputs に `-vf` を入れない**。startOne が `-vf vflip` を outputs の前に置き、後ろの -vf が勝つと上下が逆。偶数そろえは GPU の道では engine がしている＝tape.mk:15 の注。0 で終われば rename））を渡して `writeFrames` → **GPU の画素を ffmpeg へ直に流して mp4 まで 1 本**（frames.mkv を経ない・既に `startEncoders` にある道。今まで誰も使っていなかった）。④ `writeFrames` が Soft（`FGE_GPU=off`）を返した時だけ、連番 PNG から mp4 に束ねる（ffmpeg を `settings#ffmpeg` で 1 回呼ぶ・crop で偶数にそろえる。mk の flow-mp4 と同じ旗）。fps は `FLOW_FPS`（既定 30）。**始めに `[video] clip → <mp4>` を 1 行出す**（Go が道を確かめる印）。|
| 設計の WhyNot（コメントに残す）| 区間を切る道を `writeTape` に混ぜない — テープの頁は全フレームを秒で引く（:235）。`FLOW_CLIP` を env にした理由 — 入口 `FlowVideo.play` を全ゲームが既に持つので、足さずに済む。倍速の音を無音にする理由 — 倍速の音は聞き取れず、ピッチを変えずに縮める処理は要らない。|

- **`.part.mp4` の rename は ffmpeg の終了コードを待ってから**（`startEncoders` の Process を誰が wait するかを実装担当が確かめ、待たずに rename しない）。
- **古い engine で黙って外れる道**: 古い engine_full（td の local.mk が指す spike-f・配った 0.127.0 など）の tapeMain は FLOW_CLIP を知らず、全コマの tape を書いて 0 で終わる。**java を起こす前に** M3 の Go が engine の VideoOut に `FLOW_CLIP` があるか（`$ENGINE/engine_full/src/full/VideoOut.flix` の文字列。配った engine は engine_full の束の中を見る）で止める（版の線は M2 を入れた版）。行の確かめは二重の守りとして残し、`[video] clip →` の行が無ければ（終わりで外れた時は作業フォルダを消して）M3 の Go が「この FlowVideo / engine は video に対応していない（engine を上げる・雛形の FlowVideo を写す）」で終了コード 2 にする。
- 新しい .flix は src と engine_full/src の symlink が要る（`make check` の sync-root-src-missing・`make sync-engine-full`）。
- 3D 雛形の FlowVideo は後がけ（PostStack）を通さない既知の制約がそのまま残る（FlowVideo.flix 冒頭の WhyNot）。Pass を通す口（`writeFramesWithPasses`）は M5。
- テスト: `engine_world/test/TestFlowCut.flix`（`make test-engine_world`。1 テスト 1 アサート）— `clipOf`（FLOW_CLIP の有無）・ 組の読み・`@4` の読み・`in_a@4` と `out_a` が組になる（`out_a@4` は Err）・場面名だけ（`mark title`）の flow が全体 1 区間・区間の番号と切り替わりの位置・`@1`/`@x`/`@` だけは Err・片割れの mark は Err・等倍の間引きのコマ数・倍速のコマ数（区間 N 秒 × fps ÷ 倍率）・聞こえる/聞こえないの並び・out が in より前は Err。VideoOut 本体は engine_full にテストの置き場が無い（新設しない）ので、通しの確かめは M3 の受け入れで 1 回測る。
- 速さ: 66 秒の動画で絵は GPU 25 秒（実測済み）。flow を流す部分は今の tape と同じ（5500 フレームで数秒）。**web 書き出し（TeaVM）と commit が無くなる分、`make tape` より常に短い**（tape は jar 作成 + 書き出し + 全 5554 コマ。video は 区間のコマだけ）。倍速の区間は塗るコマが 1/N。
- 汎用性: 区間・倍速・音の計算は World の型に依らず、ジャンルに依らない。

### M3 入口: `bin/fge video` と `make video`

| 直す物 | 中身 |
|---|---|
| 新規 `go/cmd_video.go` + `go/internal/videoclip`（名前は `video` の mod 名が既に `videos` と `videoentries` にあるので `videoclip`）| 引数（flow・`--out`・`--fps`・`--cpu`・`--keep`。`--view` は雛形の FlowVideo が FLOW_VIEW を見ないので外す＝M5）を解き、(a) ゲームの根か（project.json・flow がある）(a2) **engine が FLOW_CLIP に対応しているか**を java の前に見て、古ければ 2(b) `src/` に `pub def play()` を持つ `FlowVideo` がある（無ければ「雛形 2D・3D の src/dev/render/FlowVideo.flix を写す」と案内して 2）(c) `ffmpegcmd.Resolve` を撮る前に確かめ（`--cpu` でも要る）、(d) `bin/headless-run FlowVideo.play` を環境変数 `FLOW`・`FLOW_OUT=debug/video/clip/<名前>`・`FLOW_CLIP=<mp4>`・`FLOW_FPS`・`FFMPEG`（`--cpu` なら `FGE_GPU=off`）つきで流し、(e) 出力に `[video] clip →` の行が出たかと mp4 の有無を確かめる（**「pub def play がある」だけでは足りない**。sound-novel の独自 FlowVideo や古い engine は FLOW_CLIP を無視するので、行が無ければ「対応していない」で 2）。区間数・コマ数・秒数は Flix が出す 1 行を転記（ffprobe は使わない）。engine の場所は `engineDirOf`（cmd_tape.go が使う物）、ゲームの根は cwd（cmd_flow.go と同じ決まり。fge-go の置き場を使わない）。|
| `mk/tape.mk` | `video: ## FLOW=… [FPS=30] [OUT=…] [CPU=1]` を足し `"$(ENGINE)/bin/fge" video` を呼ぶだけ（`make tape` を使う雛形が持つ別名）。`tape` の説明に「動画だけなら make video」を 1 行。|
| `bin/fge guide` の源（`agents-pack/guide/`）| `[guide:test-flow] flow の mark in_/out_ の区間を動画にする` の行を `bin/fge video <flow>` に書き換え、`tape` の行に「頁が要らない動画だけなら video」を足す。`guide 動画`・`guide video` の 2 語で当たるように。|
| `docs/flow.md` | `mark in_<名前>@N` と mark 無しは全体 1 区間と `until … max` を待ちに使う旨を 4〜5 行。|

- `go/internal/flow/check.go:252`（`flow check`・JVM なし）が mark を見る所に `@N` を足し、`@x`・`@1`・`@` だけ・片割れの in_/out_ を **JVM の前**に落とす（`go/internal/flow` のテストに足す）。
- **範囲外の雛形のコンパイル確認**: FlowTake の欄が増えるので、`VideoOut.flowTake` を使う rpg-starter・retro3d-horror の VideoRender が `played` で今まで通りコンパイルできることを `flix check` で確かめる段を入れる（確かめだけ・直さない）。
- テスト: `go/internal/videoclip/videoclip_test.go`（実行を注入して、組んだ環境変数・出力先・`--cpu` で FGE_GPU=off・ffmpeg 無しは 2 で java を呼ばない・FlowVideo 無しの案内・flow が無い時を確かめる）。`go test ./internal/videoclip` 1 本。
- **受け入れ（M3 の最後に 1 回・1 人・実測）**: templates/game-starter で `mark` を 2 区間（片方 `@4`）に直した flow を `bin/fge video` で撮る。確かめる物 = mp4 が出る・`ffprobe` の長さが「等倍区間 + 倍速区間 ÷ 4」に ±0.1 秒で合う・tape.json が無い・commit 無しで通る・秒数を測って報告・`--cpu` で撮れる（1 区間 3 秒で）。ffmpeg 無しで 2 で止まる確かめは、この Mac では engine の devbox の ffmpeg が見つかり止まらないので受け入れから外し、ffmpegcmd の単体テスト（探す場所を注入）で確かめる。画は見た目の批評でなく、先に「GPU 道と CPU 道の 1 コマの差の画素数」を出してから、目では最後の少しだけ（絵の道の既存の決まり）。
- 速さ: 入口の追加の費用は jar（2 回目から使い回し）+ GPU の画素流しのみ。
- 汎用性: ゲームの型・ジャンルに触らない。`FlowVideo.play` を持つ全ゲーム（雛形 2D・3D・ベンチ。sound-novel は独自の FlowVideo なので対象外）で効く。

### M4 flow を書く手間を減らす（案内。probe の見本は置かない）。M1 のあとなら M2・M3 と並べてよい（java を回す作業だけ順番）

| 直す物 | 中身 |
|---|---|
| `templates/game-starter/e2e/tape.flow`・`game-starter-3d/e2e/tape.flow` | 既存の probe（2D は `x`）で `until x>=<値> max 20` を **1 つ**書き、冒頭コメントに 1 行「進みを待つ probe は E2e.flix に足す」。**`mark <場面名>`（3D は title/plaza/ramp/look）は残し**、区間用の `in_<名前>`/`out_<名前>` を足す（場面名を in_walk に替えない。tape の頁の場面名が `in_walk` になる＝調査 A 所見 5）。冒頭コメントに ①撮り方 `bin/fge video e2e/tape.flow`（頁が要る時は `make tape`）②`tap x,y` の座標は design の px ③`@4` で倍速。**コメントの `bin/fge video` は M3 が入ってから**書く。|
| 2D・3D の `AGENTS.local.md` | 節「動画を撮る」に数行: 「e2e を書く → in_/out_ を足す → `bin/fge video`」「待ちは固定の `wait` でなく `until <probe>… max <秒>`。probe が無ければ E2e.flix に 1 行足す」「通してから動画に（`bin/fge flow run`）」。**agents-pack/AGENTS.core.md には足さない**。|
| E2e.flix・vocab.json | **触らない**（`progress` の見本 probe は置かない — 決定）。|
| 升で指す・drive の見本 | やらない（ジャンル固有）。|

- テスト: `bin/fge flow check e2e/tape.flow`（JVM なし）が通る・雛形の既存テストは java を回すので 1 人ずつ。

### M5 後回し（人が欲しいと言ったら）

- `--view phone|pc`（FlowVideo が FLOW_VIEW を見るようになってから）・倍速の音を保つ `atempo`。
- 3D の後がけ（PostStack）を動画にも通す: `flowTake → writeFramesWithPasses`（:159）。`TapeSpec` の拡張が要る。
- `--from <mark>`・`--to <mark>` で 1 本の flow から別々の区間を切る。
- `expect` が外れた時の「最後に立った問いの履歴」（調査 C の 4）。

## 3 速さ・目標

| 道 | 今 | 計画後 |
|---|---|---|
| 66 秒の動画（ffmpeg が PATH に無い） | 4 分 20 秒（SoftRaster の PNG 連番・黙って落ちる） | ffmpeg を探して見つけて 25 秒の GPU の道。見つからなければ java 前に 1 秒未満で止まる |
| 流れ | commit → web 書き出し → 全 5554 コマ → mp4 の束ね | flow → 区間のコマだけ（倍速は 1/N）→ GPU の画素を直に mp4 |
| flow の待ち | `wait` を約 22 個決め打ち | `until <probe> max` |

## 4 決まったこと（レビューの推奨。最終は親が人へ確かめる）

1. 探し順: FFMPEG（動かなければ 1 行言う）→ PATH → ゲームの根の devbox → engine の devbox → main の checkout の devbox → brew の bin → nix store。
2. 倍速の区間は無音。つなぎ目に短いフェード。atempo は M5。
3. in_/out_ の組が 0 の時は全体を 1 区間にし、1 行で知らせる。
4. progress の見本 probe は置かない（既存の probe で until を 1 つ書き、コメント 1 行）。
5. 雛形の devbox.json に ffmpeg を足さない。

## 5 段取り（実装担当へ）

- 段: ① M1（Go のみ）→ ② M2（Flix。engine_world の Cut とテスト → VideoOut）→ ③ M3（Go + mk + guide）→ ④ 受け入れ 1 回。M4 は M1 のあと別担当（.flix は触らない・tape.flow・AGENTS.local.md だけ）。
- 引き継ぎメモ: `plans/video-easy.notes.md` に各段の終わりに書く。
- 親が先に引いた名前: `VideoOut.flowTake`・`VideoOut.writeFlow`（usages 0）・`VideoOut.tapeMain`・`VideoOut.writeTape`・`VideoOut.writeGlOrSoft`・`VideoOut.startOne`・`VideoOut.settingsOf`（以上 engine_full/src/full/VideoOut.flix。索引外なので Read か grep で）・`Flow.Step.Until`・`Flow.Parse.exprOf`・`Flow.Parse.lineInto`（src/engine_world/Flow/Parse.flix）・`Flow.Played`・`Flow.Outcome`（src/engine_world/Flow.flix:351・355）。
- 依頼文に貼る物: `docs/engine-dev.md` の「.flix の名前を探す」の表。報告に「refactor で引いた回数と、.flix に grep を使った所とその理由」。engine_full・templates は索引外なので grep が要る旨を先に書く。
- 絵に触る担当（受け入れの GPU/CPU の比べ）には「画素の差が出たら入れる前に止めて報告」。
- 検証: 変更が波及するのは engine_world（`make test-engine_world`）・go の 3 パッケージ・雛形 2 本の test。全量は走らせない。
