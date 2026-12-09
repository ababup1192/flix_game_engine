
## 調査 C: flow を書く手間
（調べた人: 調査 C。読むだけ・実行なし）

### 時系列（記録 rec-timeline.txt）
- 21:06:16〜21:06:35 約 20 秒で 9 回調べた: `bin/fge guide 動画`・`guide tape`・`guide flow`・`flow --help`・`api VideoOut`・`cat e2e/title.flow`・`vocab.json`・`E2e.flix`・`Controls.flix`・Makefile・`mk/tape.mk`・`refactor search`（clickSpot・hoverAt・Tape・tapeMain は 0 件）。ここで「make tape が使えるか」を探して mk/tape.mk を 2 回読んだ（21:07:52・21:07:54）。
- 21:06:38 `refactor show World.width,height,clickSpot,hoverAt` と `grep design project.json` で座標系を確認（design 640×360 か 1280×720 か）。`make render SHOT=stage1` を 12 秒かけて回し、画を見て升の座標を決めた。
- 21:07:04 record.flow 初版（11 秒分）→ 21:07:26 → 21:07:32 の 3 版で 69 秒→ 打ち切り。波の終わりを待つ語が無く、`until screen!=Play max 120`（Won を screen に出す前の形）が max（7200 フレーム）に当たり FAIL ×2（21:07:32・21:07:37）。
- 21:07:41〜21:07:44 `refactor search won/proceed/usages Phase.Won` で「勝ち」をどこで見るか調べた → probe が無いと分かった。
- 21:08:02・21:08:09 `expect screen=Pick` が立たず FAIL ×2（`wait` の決め打ちが足りず、強化・波呼びの数が合わない。5 波かかる所を手で数えた）。
- 21:08:14 `src/dev/E2e.flix` と `e2e/vocab.json` に probe `phase` を足した（flow の語でなくゲームの probe）。21:08:31 に初めて通る（5515 フレーム・183 秒）。
- 21:08:39 mark を足す（in_a〜out_d の 8 個）。flow が通ってから動画にするまでが別の詰まり: `make tape` は「web 書き出し・commit 必須」で使えず（notes 参照）、tape.mk の FlowVideo.play を自前 mk で直呼び（21:10〜21:14）。FlowVideo は mark を無視して全コマを書く（tape.json に区間が無い）ので、mark の位置（`flow run` の出力）を手で拾って ffmpeg の trim/concat で 66 秒にした。
- 合計: 開始 21:06:16 → mp4 完成 21:15:11 で約 9 分の記録。notes には試行錯誤込みで約 40 分とある。flow を「書き終えて通す」までが 21:06〜21:08:31 の約 2 分。残り 6 分は撮る道具（FlowVideo 直呼び・ffmpeg 切り出し・GPU 環境変数）。

### 調べたこと（何を何回）
- guide・api・flow --help: 4 回。refactor search/show/usages: 約 10 回。cat/sed で e2e・E2e.flix・Controls.flix・tape.mk: 6 回。render を 1 回回した。
- 迷った所: ① 座標が design の 640×360 か window の 1280×720 か（notes に「tap 座標は design 座標」と書くまで確かめている）② 塔を置く「役」が無い（`tap one`＝塔の種を選ぶ役、`tap 310,141`＝升のクリック）③ 待ち方（`wait <秒>` と `until`）④ 波の終わりを待つ probe が無い ⑤ expect が外れた時に status が「今の値」しか出さず原因が分かりにくい。

### record.flow（77 行）の仕分け
- 動画のためだけの行: `fps 30`・`mark`×8（in_a/out_a…）・見せ場の間の `wait 2〜8`（演出を見せる間・倍速 `tap fast`）・最後の `wait 3`/`wait 4`（余韻）。計およそ 35〜40 行。
- e2e と同じ形の行: `start title`・`tap confirm`・`expect screen=Pick/Play`・`tap one..four`・`tap nextWave`・`tap upgrade`・`tap x,y`・`expect towers=3`・`until money>=N max M`・`until phase=Won max 90`。残りほぼ全部。つまり e2e をそのまま書けば撮れる。動画専用の語は不要で、増えたのは `mark` と `wait` だけ。
- `wait <秒>` の決め打ち: 約 22 か所（`wait 1` が塔の間に入る・`tap nextWave` の後の `wait 5/8` が 9 回）。波が終わるのを待たず、固定の 5 秒で次の波を呼ぶ（敵が残ったまま呼ぶ）。`until` を使えたのは money と、足した phase=Won だけ。
- 座標 `tap 310,141` 等の直書き 9 か所。塔の升の位置は render を見て決めた（e2e に「升 (col,row) をクリック」の語が無い）。

### Godot・Unity 版との比べ
- Godot（autoplay.gd）: ゲームの中の ボット。`main.stage` の状態を直に読み、`_best_cell` で一番道を覆う升を選んで `s.try_place`、`s.state == "wave"` の間 `s.sim` を回して倍速、`state == done` で次へ。待ちは状態を見る（フレーム数は phase 開始からの `pf` の節目だけ）。
- Unity（Recorder.cs）: 反射で GameMain の欄を読み書き。`PlaceBest`（Coverage で一番良い升）・`PlayWaves`（`sim.phase` が Cleared/GameOver になるまでループ、お金が溜まれば塔を足す）。待ちは `Wait(秒)` ＋状態のループ。
- どちらも「状態を見て待つ・置く升をコードで選ぶ」で、決め打ちの秒数と座標の直書きが少ない。代わりにゲームの内部へ入る（反射・フィールド直読み）ので書き手の知識が要る。Flix の flow は「公開した probe と役だけ」で操作できるので内部に触らずに済むが、その probe と役がゲーム側に無いと書けない（今回の phase）。

### 足りない語（案。計画の担当へ）
1. `until` はあるので「`wait until`」自体は不要。足りないのは **ゲームが出す probe の既定**: 戦い・波・場面の「段」を出す probe（今回 phase）。雛形の `screen` はあるが、画面内の進行（波中・勝ち・負け）の probe が無い。
2. **塔・升を名前で指す語**: `tap cell 12,5`（design 座標でなく盤の升）か、drive 名（`drive placeBest until towers>=3 max 20`。Godot/Unity の PlaceBest 相当）。`drives` の枠は既にあるので、ゲームの drive として書ける。ゲーム側の仕事。engine 側で足すなら flow の `tap` が盤の座標を取れる語。
3. **mark が動画の区間になる口**: 今の FlowVideo/tapeMain は mark を無視して全コマを書き、手で切る。`FLOW_CUT=in_a:out_a,in_b:out_b`（mark 名の組で区間だけ書く／tape.json に区間を載せる）があれば ffmpeg の手作業が消える。（調査 A/B の担当領域かもしれない。）
4. `expect` 失敗時に出す「最後に立った問いの履歴」（probe の変化の表）。今回は FAIL の度に status 1 行だけで手で数えた。
5. 波の「終わり」: `until wave>=N`（ある・probe wave あり）はあるが、「波が終わった（敵 0 で Prep に戻った）」は phase が必要。

### 雛形（game-starter・game-starter-3d）に最初からあるとよい物（ジャンルに寄せない）
- 現状: 雛形に `e2e/tape.flow`（歩く）・`title.flow`・`quit.flow`・`walk.flow` と `vocab.json`（probe は x・y・screen・quit）。3D 側の tape.flow は `mark title/plaza/ramp/look` と `walk`・`hold turnRight`。
- 足したい物:
  a. 雛形の probe に **`phase`（大きな進行の段）** を 1 つ。雛形では screen を持っていて、その中の「準備・進行中・結果」の 3 値程度の text probe にして、ゲーム側が拡張する。ジャンル固有の語（wave 等）は入れない。
  b. **座標の注意を tape.flow の冒頭コメントへ**: 「`tap x,y` の座標は design（project.json の design）の px。window の大きさでない」。今回 40 分の一部がここで、notes に書き残すほど。
  c. **「撮る道」の 1 行**: tape.flow に `make tape` ではなく何で mp4 にするか（`make tape FLOW=…` は web 書き出し・commit が要って軽くない、と今回の担当が判断）。軽い道（flow → mp4 だけ。FlowVideo.play を直に呼ぶ小さい目標 `make video FLOW=… MARKS=a,b`）が雛形の Makefile にあれば、担当が mk を自作しなくてよい。→ 調査 A/B の結論に依存。
  d. **tape.flow を「e2e と同じ flow でそのまま撮れる」見本に**: 今の見本は撮る専用で `mark`＋`hold` 少数。「ゲームを作る担当は e2e を書く → それに mark と wait を足せば動画」という筋を README か AGENTS.local.md に 3 行で書く（今回の実績で、動画専用の語は mark と wait だけだった）。
  e. 雛形に `drives` を 1 つ見本で置く（`autoplay`: 次へ進む操作を Tap 役で返す）と、ゲームを作る担当が「ボットの代わり」を書く型が分かる（Godot/Unity の autoplay に相当）。ただしゲームの形に寄せない。

### 先に結論（計画の担当へ）
- flow を書く手間の本体は 3 つ: ①座標系・probe の有無を知るための調べ（約 2 分・ここは guide で短くできる）②待ちを決め打ちにして試行錯誤（FAIL 4 回・約 1 分）③ mark で区間を切る手作業（ffmpeg）と make tape が重い事（6 分）。flow そのものは e2e と同じ書き方で足りた。
- 一番効く順: (1) mark 区間の書き出し口 (3)、(2) 雛形の phase probe と座標コメントと撮る道 1 行、(3) 升を指す語か drive の見本。

## 調査 B: 他のエンジンの撮り方

| エンジン | 1 回で撮る形 | fps・形式 | 音 | 決まった結果 | 区間 | 前提 |
|---|---|---|---|---|---|---|
| Godot 4 Movie Maker | `godot --path P --write-movie out.avi --fixed-fps 30 --resolution 1280x720 --quit-after N` | 既定は設定の FPS・`--fixed-fps` で上書き。avi（MJPEG）・ogv（エディタ版のみ）・png 連番 | avi/ogv は中に入る・png は同名 .wav を別に書く（録音中は聞こえない） | 時間は固定刻み＝機材の速さに依らず同じ絵（入力の再生は無い・実時間の操作録画には向かない） | `--quit-after` はフレーム数。時刻で切るのは ffmpeg の `-ss/-t` | avi/ogv は ffmpeg 不要・mp4 にするときだけ ffmpeg。エディタは右上のフィルムのボタン（再起動で消える）。止め方が悪いと avi が壊れる |
| Unity Recorder | 公式は `-executeMethod` で自作の static 関数を呼び Play Mode へ入って録る（開始/終了フレームとプリセット path を引数に）。ボタン/Timeline の Recorder Track もある | プリセットで設定（公式例は 60 固定をスクリプトに直書き）。mp4/gif/連番 | Movie Recorder が取る | Timeline 連動なら決まる。Time.captureFramerate は別（公式 Recorder 文書は触れず） | 開始・終了フレームを引数で渡せる | `-batchmode` は描画が初期化されず録れない（既知の制限）。プリセットを事前に GUI で作る |
| Bevy | 標準には無い。`bevy_capture`（ffmpeg を呼ぶ mp4/gif）・`bevy_image_export`（連番 PNG） | 固定刻みの時間戦略と併用 | 無い | 入力の再生は自作 | 自作 | ffmpeg が PATH に要る（bevy_capture） |
| Unreal MRQ | `-game -LevelSequence=… -MoviePipelineConfig=…`（キューなら Python executor） | 設定で。連番/動画 | 設定で | Sequencer の時間で決まる | シーケンスの範囲 | エディタ版・設定資産を GUI で作る。`-game` の設定落ちの報告あり |
| LÖVE | 標準には無い。PEEKER など自作ライブラリ・OBS | 設定で | 無し | 無し | 自作 | - |
| Playwright（e2e） | config の `recordVideo`（size 指定）・テスト終了時に自動で webm | VP8 固定・fps/画質は変えられない | 無し | テストのスクリプトが決める | テスト単位 | ブラウザのみ |

### flix へ持ち込めそうな形
- Godot が一番近い手本: 「1 コマンドで fps・解像度・止める位置（フレーム数）を旗で渡す」。flix も `bin/fge video <flow> --fps 30 --frames N` のような 1 行にし、flow ファイルを書かなくて済む口を作る。
- 出力は ffmpeg が無くても動画が出る形（Godot の avi 直書きのように）を持つ。無い時は黙って PNG にせず、止めて「ffmpeg が要る」と言う（今回の flix の詰まりの 1 つ）。
- 区間は旗（`--from 12.1 --to 17.3` か frames）で切る。Unity も開始/終了フレームを引数にしている。自前で切らせない。
- 決まった入力は Godot も Unity Recorder も持たない（入力の再生は各自）。flix の flow ファイルは強みなので、「入力列を渡すと撮る」を既定の形にし、ゲーム側の予約口を最小にする。
- 重い全量の道具（make tape）を通さない軽い道。Unity が `-batchmode` で録れないのと同様、flix はヘッドレスで撮れる点を売りにする。

出典: https://docs.godotengine.org/en/stable/tutorials/animation/creating_movies.html ・ https://docs.unity3d.com/Packages/com.unity.recorder@5.0/manual/CommandLineRecorder.html ・ https://docs.unity3d.com/Packages/com.unity.recorder@5.1/manual/KnownIssues.html ・ https://docs.rs/crate/bevy_capture/0.4.0 ・ https://github.com/paulkre/bevy_image_export ・ https://dev.epicgames.com/documentation/unreal-engine/using-command-line-rendering-with-move-render-queue-in-unreal-engine ・ https://playwright.dev/docs/videos ・ https://www.love2d.org/forums/viewtopic.php?p=57313

## 調査 A: 今の動画の道

（担当 A・読むだけ。refactor は search/usages 計 6 回。.flix に grep を使った所: `encoders =` の使い手を engine_full 外（templates・bench）まで見る所と `FFMPEG` を使う所（refactor の索引は engine_full を別 package として 0 か所と返す・欄の使い手が型付き索引に出ない）。templates/*/Makefile と mk/*.mk は .flix でないので grep）

### 口の表

| 口 | 入れる物 | 出る物 | 前提 | 区間（mark in_/out_）で切る | 音 |
|---|---|---|---|---|---|
| `make tape FLOW=…`（mk/tape.mk:106〜） | flow | debug/tape/<名前>/{tape.json, video.mp4, strip.jpg, index.html, play/} | **git の commit 必須**（tape-args）・ブラウザ版の書き出し（TAPE_PLAY=1 既定・`bin/fge export-web`・TeaVM）・ffmpeg（PATH のみ）・tape.mk を include したゲーム | 切らない（全コマ。mark は頁の場面名） | 入る（audio.f64 → AAC） |
| `make tape-publish` | 録画済みの debug/tape | 頁だけ作り直し | tape.json が先に要る | － | － |
| `$(HEADLESS_RUN) FlowVideo.play`（直呼び。FLOW・FLOW_OUT・FLOW_VIEW を環境変数で） | flow | FLOW_OUT（既定 debug/video/tape）に frames.mkv か f%04d.png・audio.f64・fps.txt・tape.json・frames.json・drawhash.txt | jar（bin/headless-run が作る）・GPU（無ければ SoftRaster）。mp4 にはならない | 切らない | audio.f64 は書く（mp4 に束ねるのは別の 1 手） |
| `flow-mp4`（mk/tape.mk:22 の make 変数・Makefile のレシピ内で $(call)） | 上のフォルダ | mp4（x264+AAC） | ffmpeg（PATH のみ・FFMPEG は見ない） | 切らない | 入る |
| sound-novel-starter の `make flow-video FLOW=…`（Makefile:57〜）・`showcase-video` | flow | debug/video/<名前>.mp4（＋フォルダ） | ノベル雛形だけ。FlowVideo.play + flow-mp4 の 3 行 | 切らない（雛形側 FlowVideo は独自実装・VideoOut.tapeMain ではない） | 入る |
| rpg-starter / tidepool-starter の `make video`（Makefile の define video・mix） | 手書きの入口（VideoRender.*） | debug/video/<名前>.mp4（音つき） | ffmpeg（PATH）・その雛形だけ | **切る**（rpg: `VideoOut.flowTake` で in_/out_ を切り、cut#played から音を混ぜる。ゲーム側に写した実装） | 入る（audio.wav を切った区間で混ぜる） |
| game-starter / 3d の口 | tape.mk を include するだけ。`make video` 系は無い | 上の tape だけ | － | － | － |
| `VideoOut.writeFrames`（engine_full/src/full/VideoOut.flix:149）・`writeFramesWithPasses`（:159） | World の列 | frames.mkv か PNG 連番・frames.json・drawhash.txt | GPU+ffmpeg か SoftRaster | 呼ぶ側が切る | 無し |
| `VideoOut.flowTake`（:169） | app・design・flow・fps | FlowTake{played(60fps のまま)・painted(間引き済み)・segments} | － | **切る**（segmentsOf :205 が in_/out_ の対を検査。対の無い印・逆向きは Err） | 無し（played を渡せば混ぜられる） |
| `VideoOut.writeFlow`（:221） | 同上＋Video | writeFrames の絵だけ（Result[String, Painter]） | － | **切る** | **無し・mp4 も作らない**。現在どこからも呼ばれない（usages 0 か所） |
| `VideoOut.writeTape`（:236）・`tapeMain`（:881・環境変数 FLOW/FLOW_OUT/FFMPEG…） | TapeSpec | 全コマ・audio.f64・fps.txt・tape.json | 同上 | 切らない（:235 の WhyNot：頁が全フレームを秒で引く） | 全長の音 |
| `Video#encoders`（Encoder 型 :140・startEncoders :803） | rate・inputs（音の wav 等）・outputs（x264・出力パス） | GPU の生の画素から**直に mp4**（frames.mkv を経ない） | GPU の道＋ffmpeg | － | inputs に wav を足せば入る |
| `bin/fge videos status` | debug/video | 動画が最後まで撮れたかの表示 | － | － | － |
| `bin/fge guide 動画`・`guide video` | － | 「mark の区間は `VideoOut.writeFlow`・Pass は `flowTake→writeFramesWithPasses`」と案内 | － | － | － |
| `bin/headless-run <入口>`（bin/headless-run） | `Mod.fn`（引数なし・IO のみ・1 行の pub def） | jar（build/headless/）を作って `java -jar` で流す。FFMPEG は触らない | jar 作成 | － | － |

読み取り: 「区間を切る」は engine 側に flowTake があるだけ。**使い手の `encoders` は engine 内の既定（Nil）と lossless の frames.mkv だけ**（templates・bench の `encoders = Nil` を全部見た・非 Nil は 0 本）。つまり Encoder の「直に mp4」は誰も使っていない。writeFlow も 0 か所。

### 所見（ファイル:行）

**2. 区間で切らずに全コマ**: tapeMain（VideoOut.flix:881〜）は writeTape（:236）へ渡し、writeTapeFiles（:255〜）が `Flow.worldsOf(outcome)` の全 World を `writeFrames`（:261）へ渡す。fps も flow の fps（:259）で間引かない。:235 の WhyNot が理由（テープ頁は全フレームを秒で引く・音の長さを合わせる）。区間で切る道（flowTake :169・writeFlow :221）は tape と別の口で、tapeMain からは辿れない。ゲームの FlowVideo.flix（templates/game-starter/src/dev/render/FlowVideo.flix）は tapeMain を呼ぶだけ。

**3. FFMPEG が無い時**: 既定の探し方は `settingsOf`（VideoOut.flix:85）の `Map.getWithDefault("FFMPEG", "ffmpeg", env)` ＝ 環境変数 FFMPEG か素の `ffmpeg`（PATH）だけ。engine の devbox（.devbox/nix/profile/default/bin/ffmpeg）や nix store は探さない（Go 側 compare.go:615 findFFmpeg は PATH・FFMPEG・nix store の順で探すので揃っていない・java 側は bin/java-resolve.sh が devbox を探す）。落ち方は、GL を開いた後の `startOne`（:812〜825）で `ProcessBuilder.start()` が IOException を投げ、`Err("ffmpeg を立てられない（ffmpeg）: …")`（:824）→ `writeGlOrSoft`（:392〜402）が `println("[video] GPU が使えない: … — SoftRaster で塗る")` で **SoftRaster に黙って（1 行だけ stdout・原因が ffmpeg だと読み取りにくい・直し方の案内なし）落ちる**。FGE_GPU=on の時だけ bug! で止まる。SoftRaster は 1 コマずつ PNG（writeSoft :522）で 5554 コマ約 4 分。しかも最後の mp4 に束ねる flow-mp4（tape.mk:22）も ffmpeg なので、PATH に無いまま全部撮ってから最後に落ちる（撮る前に ffmpeg の有無を見る所は無い）。ゲーム側 devbox.json（~/Desktop/engine-bench/flix/td/devbox.json）は jdk・gnumake・flix だけで ffmpeg 無し（engine の devbox.json:7 にだけ `ffmpeg@latest`）。雛形 game-starter の devbox.json にも ffmpeg が無い（grep で確認）。

**4. ENGINE の出所**: td/local.mk の `ENGINE ?= /Users/abab/Desktop/flix_game_engine/.claude/worktrees/spike-f`（1 行目はコメント「make new-game が生成」）。書くのは go/internal/scaffold/scaffold.go:310〜313（LocalMk）で、ゲームを作った時に使った engine のパスをそのまま書く。bench の td は spike-f の worktree の engine から作られたので固定された。環境変数 ENGINE は未設定（env に無い）。Makefile:11〜13 の決まり（環境変数 > local.mk > ../.. > ~/.flix_ge/engines/<flix.toml の版>）の 2 番目。flix.toml は version 0.127.0 を指すので、local.mk を外せば（そのマシンに 0.127.0 の engine があれば）そちらへ向く。`bin/fge use-engine`（go/cmd_useengine.go）も local.mk を書き換える。

### 1 本の口「flow → 区間を切った音つき mp4」を作る時の部品

足りる所:
- 区間の切り出し: `flowTake`（:169）。mark 検査（対の無い印の Err）・間引き・played（60fps の音の元）まで返す。
- 絵: `writeFrames`（:149）。GPU なら frames.mkv。`Encoder`（:140）を `video#encoders` に渡せば GPU の生の画素から直に mp4（x264・音 wav の入力・出力パス）を書け、frames.mkv を経ない。
- 音の混ぜ方: engine 内の `writeAudio`（:315）は全フレームの Outcome 用の private。区間の切り出し版は rpg-starter の VideoRender.writeAudio（templates/rpg-starter/src/render/VideoRender.flix:52〜74）がゲーム側に写し持つ（`AudioMixdown.mixdownLooped`・cut#played から）。
- 束ね: flow-mp4（mk/tape.mk:22・make 変数・シェル 1 文）。区間の切り出しとは繋がっていない。
- 入口: tapeMain（:881）の TapeSpec（loadApp・scale・title・cfg・scene）。

足りない所:
1. tapeMain の兄弟（`videoMain`）が無い: flowTake → 音（played から）→ writeFrames か Encoder → mp4 までを 1 入口でやる物が無い。writeFlow は絵だけで音も mp4 もなく、誰も呼ばない（refactor usages 0）。
2. 区間の音を混ぜる口が engine に無い（private の writeAudio は Outcome 全長・rpg-starter の写しは WAV 書き出し）。`FlowTake#played` → 音の共通口が要る。
3. ffmpeg の解決が engine の Flix 側に無い（既定 PATH のみ）。PATH → FFMPEG → engine の devbox → nix store の順で探す口（bin/java-resolve.sh 相当・Go 側 compare.go:615 と揃える）と、見つからない時の**撮る前の明示のエラー**（今は SoftRaster へ黙って落ち、最後の mp4 で落ちる）が無い。ゲーム側 devbox.json（雛形含む）に ffmpeg が無いのも別の穴。
4. 入口の足場: ゲームごとに FlowVideo.flix のような薄い入口（VideoOut.TapeSpec を渡す 8 行）が要る。雛形 2D・3D には既にあり、`make` の口（`video`）が無いので、`$(HEADLESS_RUN) FlowVideo.play` を自前で書くことになった。
5. tape 用の flow と動画用の flow の印の流儀が違う: tape は `mark <名前>`（場面名）、flowTake は `mark in_<名前>`/`out_<名前>` の対。同じ flow を両方に使うと tape 側の頁に in_a/out_a が場面名として出る。
6. 3D 雛形の FlowVideo は後がけ（PostStack）の Pass を通さない（FlowVideo.flix 冒頭の WhyNot）。区間を撮る道で Pass を通すなら flowTake → `writeFramesWithPasses`（:159）。

### 参考（measured でなく読んだだけ）
- 速さの差: FFMPEG が使える時は GPU の画素を ffmpeg へ直に流す（streamGlFrames :740・copyFrameBytes :769）。使えない時は SoftRaster の 4 レーン（lanes :519）だが PNG 1 枚ずつ。報告の 25 秒 vs 約 4 分はこの差。

## 段 1（確かめ）・段 2（計画）: 計画の担当
- 行番号・名前は今も合っている（VideoOut.flix 169/205/221/236/255/315/392/812/881）。refactor は engine_full・templates を索引しない（--cached で 0 件）ので VideoOut・雛形の E2e.flix は grep と Read で引いた。
- 訂正: Go compare.findFFmpeg（compare.go:616）は FFMPEG → PATH → nix store。tapecheck/fixtures.go:223 は別実装（FFMPEG か PATH）。
- 発見: `until <式> max <秒>` は既にある → 新動詞は不要。足りないのは probe と案内。
- 発見: 雛形 2D・3D に devbox.lock あり（ffmpeg 0 件）。engine_full に test フォルダ無し → 純粋な切り出しは engine_world/src/Flow/Cut.flix へ。
- 計画は plans/video-easy.md（M1 ffmpeg → M2 区間を mp4 へ → M3 bin/fge video → M4 probe と案内 → M5 後回し）。FLOW_CLIP 環境変数で tapeMain を分け、既存ゲームの FlowVideo.play を直さない。

## レビュー 1（74 点）の反映: 計画の担当
- 必ず直す 1〜9 を plans/video-easy.md へ全部入れた（--cpu でも ffmpeg 必須・flow-mp4 の中で探す・[video] clip → の行で古い engine を検出・ゲームの根の devbox・作業は debug/video/clip/<名前>・in_/out_ の組 0 = 全体・flow check に @N・played は間引かず heard を別欄・lock は 2D だけ）。
- 人の決める点は推奨どおり確定（§4）。progress は置かず・devbox.json は触らない。直すとよい点（part.mp4・outputs に -vf を入れない・フェード・symlink・writeFlow の文書直し・--view を M5 へ）も入れた。

## レビュー 2（88 点）の反映: 計画の担当
- 必ず直す 2 つ（Go が java の前に engine の FLOW_CLIP を見る・heard に区間の番号とフェードの位置）と直すとよい点（Resolve に gameRoot・Cut とテストの列を組 0 に・sound-novel の誤記・§5・M1 の受け入れ・part の rename の待ち）を plans/video-easy.md へ入れた。
- 訂正: 段 1 の行の「2D・3D に devbox.lock」は誤り（2D だけ）。

## M1 実装
- 実装: `go/internal/ffmpegcmd`（Resolve(gameRoot, engineDir)・探し順は計画どおり・探す場所は var で差し替え）・`go/cmd_ffmpeg.go`（`bin/fge ffmpeg --path|--require`・無ければ 2）・compare/tapecheck の findFFmpeg を ffmpegcmd へ・`javacmd.DevboxBinPath` を export して共有・`mk/tape.mk`（`tape-ffmpeg` を tape/tape-publish の頭で、`flow-mp4` は中で `fge ffmpeg --require`）・`VideoOut.writeGlOrSoft` の 1 行（ffmpeg を立てられない時だけ原因と直し方を足す）。
- テスト: ffmpegcmd 9 本・compare・tapecheck・javacmd が緑。`bin/fge check` OK。worktree の bin/fge-go は `make go-build` で組み直さないと `fge ffmpeg` が無い。
- 受け入れ（make tape の painter）は下に追記。
- 受け入れ: ffmpeg が PATH に無い所（devbox は main の checkout のみ）で game-starter の `make tape FLOW=e2e/tape.flow TAPE_PLAY=0 TAPE_FRESH=1` を 1 回。録画 15 秒・合計 15 秒・終了 0・ログに「GPU が使えない」の行なし。frames.json は後始末で消えており painter は直には未確認（再実行は「make tape は 1 回だけ」の決まりで見送り）。

## M2 実装
- 段 ①: `Flow.Cut`（engine_world/src/Flow/Cut.flix・純粋）と TestFlowCut（25 本）。src/・engine_full/src/ の symlink を張った。`make test-engine_world` 緑（2292 本）。
- 計画から外れた所: 区間の欄名は `from`/`to` が Flix の予約語なので `startAt`/`endAt`。`cutOf` は frames の型を問わない（テストは Int32 の列）。`segmentsOf` は `Plan = { segments, whole }` を返す（whole = 組が 0 で全体 1 区間にした）。フェードは `boundariesOf`（heard の添字）と `fadeGainsOf`（標本→倍率の表）を純粋に Cut に置き、混ぜ終えた標本に掛けるのは VideoOut。
- 段 ②: VideoOut を直した（flowTake が Flow.Cut を呼ぶ・FlowTake に heard/whole/playFps・writeFlow を消した・writeAudio は heard 引数＋つなぎ目のフェード・tapeCode が FLOW_CLIP で clipCode へ）。`make sync-engine-full` で engine_full が通る。docs/flow.md・agents-pack/guide/test-flow.md・docs/api-digest を直した。
- 計画から外れた所: writeAudio の引数は `(Played, Bool, Int32)`（区間の番号はフェードの位置に要る。tape は番号 0・全部 true で、フェードは掛からず従来と同じ音）。flowTake が Err の時は読めない場合も 1（FlowTake からは見分けられない）。.part.mp4 の改名は paintGl が ffmpeg の終了（waitFor・0 以外は Err で Soft へ）を待ってから返るので、その後に行う。

## M3 実装
- 段 ①②: worktree agent-aebcfc07f036d0baf。go/internal/videoclip（Parse・Run・EngineSupportsClip（engine_full/src の VideoOut か配った engine の package.fpkg の zip を見る。無ければ通して行の確かめに任せる）・HasFlowVideo）と go/cmd_video.go。実行は Deps.Run で注入・テスト 20 本緑。go/internal/flow/check.go に mark の @N と in_/out_ の片割れ（ファイル全体で数える）を足し、テスト 9 本。
- 段 ③: mk/tape.mk の video・tape の説明・guide（test-flow・tools）・docs/flow.md・gates.json（videoclip と cmd_video.go の prefix）。check-docs-sync と gates --check は緑。make go-build 済み。
- 段 ④（受け入れ）: game-starter で in_a(hold 1.0 秒)・in_b@4(wait 8) の 2 区間。mp4 が出て ffprobe 3.033 秒（期待 3.0）・h264+aac・960x600・tape.json 無し・13 秒（jar 作成込み 2 回目）。--cpu 3 秒 1 区間は 3.000 秒・13.6 秒。GPU と CPU の 45 コマ目は PSNR 48 dB（画素の差の数は出していない）。worktree の lib は古い fpkg だったので make sync-engine-full が先に要った（古い束だと [video] clip → の行が出ず 2 で止まる＝二重の守りが効いた）。

## M4 実装
- worktree: .claude/worktrees/agent-ae2591afa861dd8c5（枝 worktree-agent-ae2591afa861dd8c5・commit なし）。新しい方針: start（登録簿・shot:）で状況を組み → in_/out_ → bin/fge video。
- 2D・3D とも Starts/Shots は DevHooks.attach で withStarts・withShots が繋がっている（3D の shot は title/main/walk/ramp/quit）。.flix は触らず。
- tape.flow: 2D は in_walk/out_walk 追加（mark walk・stop 残す）。3D は start title / play / shot:ramp / play の 4 幕に分け title・plaza・ramp・look の in_/out_。冒頭コメント ①撮り方 ②始まり ③@4 は縮める時だけ。@N は実際には使わない。
- AGENTS.local.md 両方に「動画を撮る」。guide test-flow の動画行・tools の行を新方針へ。`bin/fge guide 動画` 1 位は test-flow。
- 実測: 2D 1.0 秒・約 13 秒。3D 4 区間 11.9 秒（357 コマ）・約 16 秒。flow run も緑。画素の差は無し（flow と文書のみ）。
