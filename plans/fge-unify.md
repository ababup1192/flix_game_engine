# 道具を fge（Go）に統一する

状態: 第 2 版（2026-12-23。レビュー 70 → 88 点・残りの 11 件も反映。1・2 段目の実装に入ってよい）。ユーザーの承認済みの 3 段（動画と静止画 → 外部ツールの手順 → make にしかないコマンド）の中身を決める。
守る物: 既存の `fge video <flow>`・`make video`・`make tape` の使い方と出力。絵の画素。例外は 1 つ: `fge render <場面>` は GPU が使えない時に CPU へ替えず止める（1.6。依頼そのもの）。対象外: engine の開発者だけが使う Makefile と bench/。

## 0. 測った事（obake-chosa のコピー・M5 Pro・engine 0.148.0。PvRender に時計を足した）

| 1 枚あたり ms | 描く命令（CPU） | GPU の仕事 + 写し | 画像オブジェクトへの組み直し | 並べ替え・パイプ |
|---|---|---|---|---|
| 960×540・1 枚/コマ | 23〜30 | 8 | 6 | 0.5 |
| 1920×1080・4 枚/コマ | 25 | 8〜19 | **35** | 4〜8 |

- 1 プロセスの用意（JVM・字・シェーダー・1 枚目）は約 4.5 秒。今は区間ごとに 1 プロセスなので 12 区間で 12 回払う。
- 最後の全編圧縮（slow・crf 15・1080p）は 360 コマで 16.6 秒 = 全編で約 100 秒。描き終わるまで始まらない。
- 区間ごとに H.264 にして `-c copy` でつなぐ: 360 コマ・時刻のずれ 0・大きさ 41.4 MB（一括 41.6 MB）・SSIM 0.976220（一括 0.976223）・つなぎ目の前後も同じ値。
→ 打ち手は順に ① 画素を BufferedImage にせず直に流す ② 1 プロセスで続けて区間を描く ③ 区間ごとに最後の形まで圧縮する。

## 1 段目: 動画と静止画

### 1.1 project.json の宣言
```jsonc
"videos": {
  "pv": { "entry": "PvVideo.play", "about": "90 秒の PV", "fps": 24, "size": "1920x1080",
          "samples": 4, "quality": "high", "audio": "atelier/pv/obake_pv.wav",
          "inputs": ["atelier/pv/*.json"] } }
```
entry だけ必須。長さは書かない（Flix の宣言が source of truth。2 か所に書くとずれる）。inputs = assets/ と project.json の textures・fonts のほかに絵が読むファイル。
コマンドの `fge videos` は撮った動画の一覧で別の物。使い方の文で「宣言」と「撮った物」を書き分ける。欄は project.schema.json にも足す。

### 1.2 Flix の入口（engine_full の新しい mod TimelineVideo）
```
Sample  = { time = Float64, offset = Vec2 }      // offset は画面の幅・高さを 1 とした、画素の中のずらし（重ねる時だけ 0 でない）
Clip[w] = { app = App.App[w, {}], seconds = Float64, worldAt = Sample -> w, isStill = Float64 -> Bool }   // isStill のコマは 1 枚だけ描いて使い回す
TimelineVideo.main(load: Unit -> Clip[w] \ Fs.FileRead + IO): Unit \ IO
```
flow は「入力を流して World を進める」、こちらは「時刻から World を作る」。flow の道（VideoOut）には手を入れない。
WebGPU だけで開く（`GpuOffscreen.openWebGpuOnly`）。開けなければエラーで止める。CPU にも GL にも替えず、GL を選ぶ口も作らない（FLIX_GE_BACKEND は見ない）。WebGPU の誤りが 1 件でも出た区間は失敗。
シャッターの開きは半コマ（180 度）の定数。重ねる 4 枚の画素の中のずらしは PvRender と同じ 4 点、ほかの枚数は Halton の列。
描き先の幅と高さは偶数にそろえる（`VideoOut.evenSizedConfig` を公開して使う。VideoOut に手を入れるのはここだけ。540×1169 の画面でも H.264 で止まらない）。
render_gl に足す口は 1 つ: `GpuOffscreen.readRgba(session, buf)`（生の画素・下の行から。GlOffscreen.readRgba と同じ約束）と `freshBuffer` の公開。

### 1.3 Go と JVM のやり取り
起こす前に Go がする事: ① prebuild を流す ② 入口が headless-run の拾える形（1 ファイル 1 mod・`pub def 名前(): Unit \ IO =` の 1 行）かを確かめ、違えば 2 で止める（拾えない入口は黙って flix run に回り、担当の数だけ全量コンパイルする） ③ `headless-run --build-only` ④ 鍵を作る。
担当は `headless-run <entry>` を shellrun で起こす。子の環境から HEADLESS_RESIDENT・FGE_HEADLESS_FALLBACK を外す（常駐へ回ると標準入力が届かない）。
標準入力（UTF-8）に 1 行ずつ仕事を渡し、標準出力の `[timeline] ` で始まる行だけを答えとして読む。ほかの行は build/video/<名前>/<鍵>/worker-<n>.log へ。行末の \r は落とす。
```
← [timeline] ready <秒> <幅> <高さ> <描き手>
→ segment\t<番号>\t<from>\t<to>\t<fps>\t<samples>\t<ffmpeg の引数をタブ区切り>
→ still\t<番号>\t<時刻>\t<png のパス>        （PNG も .part に書いて Go が改名・コマ数は 1）
← [timeline] done <番号> <コマ数> ／ [timeline] failed <番号> <理由>
```
- ffmpeg は JVM が起こし（画素が JVM → ffmpeg の 1 本で済む）、引数は全部 Go が組む。空いた担当へ次の区間を渡す。from/to はコマ番号。
- 60 秒コマが進まない担当は 1 行知らせる（重い場面を殺さないよう、自動では止めない）。
- **失敗の決まり**: JVM は成否によらず ffmpeg の標準入力を閉じ、描く途中の例外なら ffmpeg を destroyForcibly してから failed を返す。ffmpeg が先に死んだ時（パイプが切れる）も同じ。
  Go は done の前に担当の JVM が終わったら、その区間を失敗にする。1 つ失敗したら新しい区間を渡さず、全担当を止め、ログの末尾を見せて 1 で終わる。完成した区間は残る（次はそこから）。
- **区間も .part に書く**。done・コマ数が頼んだ数と同じ・ffmpeg が 0・WebGPU の誤り 0 の時だけ Go が改名する。.part は次の回の頭で消す。
- **止める**: JVM は標準入力を別の糸で読み、閉じたら（Go が死んだ時も）その場で ffmpeg を止めて halt する。Go は INT・TERM を受けて全担当の標準入力を閉じ、5 秒で終わらなければ子のプロセスの組ごと止める（macOS と Linux は setpgid、Windows は shellrun の Job）。この「組ごと止める」は `internal/proctree` に置き、2・3 段目も使う。
- 担当が ready になるたび jar.manifest を鍵の時の物と比べ、違えば（途中で src を保存した）止めて言う。
- `--jobs` の既定は 3、上限も 3（JVM は 1 本で最大メモリの半分まで取れる）。区間が少なければその数。区間は 6 秒。

### 1.4 ffmpeg の引数
入力 `rawvideo rgb0`・`vflip`。重ねは今の PvRender と同じ `format=gbrp,tmix=frames=N,select,setpts`。色は bt709・tv の範囲で変換し印も付ける。
画質: draft = veryfast crf 20・設計サイズ・重ね 1 枚／standard = medium crf 18／high = slow crf 15。どの OS でも libx264（VideoToolbox などは OS で絵が変わる）。
宣言の `quality` が既定、`--quality` が上書き。最後は concat + `-c:v copy` + 音（aac 320k）+ faststart。`--from` 付きなら音も同じ所から切る。.part に書いて改名する。

### 1.5 再開と使い回し
`build/video/<名前>/<鍵>/<from>-<to>.mp4` と plan.json（秒・大きさ・描き手）。鍵 = SHA-256 の頭 32 字。中身:
作り方の版（Go の定数）・build/headless/jar.manifest（無ければ使い回さない）・ffmpeg の引数の列（置き場を除いた全部）と版・fps と samples と大きさ（Go が設計サイズ × 倍率から求め、ready と違えば止める）・
assets/（音の拡張子を除く）と textures・fonts と inputs の中身・project.json の絵に効く欄（音・videos・tasks・editor・about などを除いた残り。知らない欄は入れる側に倒す）・
FLIX_GE_ と FGE_ で始まる環境変数（絵に関係ない FGE_HOME などは除く表を持つ）・OS。ゲームが読むほかの環境変数は見えないので、K=V で渡した物だけ入れる（使い方に書く）。
音を直しただけなら最後のつなぎだけで済み、JVM も起こさない（この回は描き手の違いを見つけられない。同じ機械の同じ鍵なので許す）。
描き手（GPU の名前）が plan.json と違えば、混ぜずに全部撮り直す。鍵のフォルダは新しい 3 つだけ残す（消すのは build/video/<名前>/ の下の 16 進 32 字の名前だけ）。--fresh で撮り直す。
区間の境目は頭からの 6 秒ごとに固定。--from/--to は端の区間だけ別の名前になり、真ん中は全編と使い回せる。

### 1.6 コマンド
`fge video <名前> [--quality …] [--from 秒] [--to 秒] [--duration 秒] [--jobs N] [--samples N] [--fps N] [--resolution WxH] [--audio F|--no-audio] [--out F] [--fresh]`。
`.flow` で終わる引数は今の道のまま。--to と --duration の両方はエラー。名前なしは使い方と videos の一覧。--cpu は「時刻の映像は GPU だけ」と断る。出力は debug/video/<名前>.mp4（draft は <名前>-draft.mp4）。
`fge render --at 4.5,9.2 [--video 名前]`: 同じ入口に still を渡し debug/at/<名前>_<ミリ秒>.png と並べた 1 枚 debug/sheet.png。videos が 1 つなら --video は省ける。
`fge render <場面>`: 既定を FGE_GPU=on にし、GPU が使えなければ止める。人が FGE_GPU=off と書いた時だけ CPU。`--all`（リファレンスとの比べ）は今のまま。
同時に直す文書: docs/headless-render-recipe.md・agents-pack/guide/check.md・launchUsage・mk/game.mk の説明・移行メモ。

### 1.7 続けて描いて絵が変わらないか
1 枚撮りの塗り方は反射などの履歴を毎回消すので、前のコマは絵に効かない。残る状態はタイルの控えと字のアトラスなので、タイルの控えは区間ごとに捨てる。
**例外**: GPU の群れ（Simulation3d）は前の刻みから進めるので、区間に分けると絵の一致を保証しない。使い方と guide に書く。
確かめた（obake・今の PvRender）: 同じ範囲を 2 回描く／120 コマ前から続けて描く、のどちらも 24 コマの画素の差 0。新しい道では、区間の順を入れ替えて描いた時も比べる。

### 1.8 Windows
cmd_video の headless-run を shellrun に通す。migrate/shoot*.go は人が書いたシェルの文を受けるので、shellrun の FindBash で見つけた bash に `-c` で渡す。ffmpegcmd に Windows の置き場（winget の Links・scoop の shims・chocolatey・Program Files・C:\ffmpeg）を足し、/nix は見ない。

## 2 段目: 外部ツールの手順

- `internal/toolfind`: blender・ffmpeg・ffprobe・python3 の場所を OS ごとに探す 1 か所。ffmpeg は ffmpegcmd、blender は shape.FindBlender を移して OS の置き場（/Applications・Program Files\Blender Foundation\*・/snap/bin）を足す。Windows の python3 は Store の偽物を避け `py -3` → python。
  `fge tool [<名前>] [--path]` で場所と版を出す。環境変数 FGE_BLENDER・FFMPEG・FGE_PYTHON が先。
- 版の指定は作らない（違う版を使うゲームは 1 本だけで、FGE_BLENDER で足りる）。shape の 5.2 固定は変えない。返す物は引数の列（Windows の `py -3` は 2 語）。proctree を使う所はどこも INT・TERM を受けて組ごと止める。python3 は macOS と Linux では今の bin/py3 を通す。
- tasks に `steps` を足す。1 つの step は `cmd`・`entry`・`task`（別の作業）・`steps`（順に）・`parallel`（同時に）のどれか 1 つ。cmd の先頭がツールの名前なら toolfind が置き換える。
```jsonc
"bake": { "about": "部屋の光を書き出す", "env": {"SIZE": "4096"}, "steps": [
  {"cmd": ["blender","-b","--factory-startup","--python-exit-code","1","-P","tools/bake.py","--","mesh","${SIZE}"], "log": "debug/bake_mesh.log"},
  {"parallel": [ {"cmd": [… "day"]}, {"steps": [ {"cmd": [… "moon"]}, {"cmd": [… "ir"]} ]} ]} ] }
```
- `${名前}` は env と K=V から入れる（シェルは使わない・無い名前はエラー）。効くのは steps の中だけ（今の `cmd` に `${X}` を書いてシェルへ渡すゲームを壊さない）。1 つ失敗したら残りを proctree で止め、log の末尾を見せる。輪になった task は読む時に止める。
- 同時に走る数に上限は付けない（書いた人が決める）。step の標準入力は閉じる。

## 3 段目: make にしかない物

1・2 段目の後に `plans/fge-unify-make.md` として中身を書き、別にレビューする。ここは範囲と、落としてはいけない物だけ。

| make | fge | 中身 |
|---|---|---|
| tape / tape-publish | `fge tape <flow>…` / `fge tape-publish <flow>…`（FLOW=・FLOWS= も） | internal/taperun。撮る・束ねる・書き出しを並べる・指紋・頁を Go で。設定は TAPE_* の環境変数（make が渡す）か project.json の `tape` |
| replay | `fge replay <flow> [PERF=1] [PORT=]` | HTTP は net/http・窓は internal/windowrun |
| run RUN_SECONDS | `fge run --seconds N` | window-run.pl の Go 版（停止は同じ FGE_WINDOW_CONTROL の stop ファイル） |
| gallery-sounds | `fge gallery-sounds` | waveform を呼ぶ |
| web-pages-stage | `fge web-pages-stage DEST=…` | rsync・py3・awk を Go に。push しないのも同じ |
| lint・render-lint・lint-doc-refs・lint-forbid・lint-record-wrap・lint-huge-methods・check-docs-sync | 同名 | 今の fge の検査を順に |
| flow-vocab・talk-vocab・dist-* の前段・build | 同名（dist は jar とフォントも作る） | headless-run |

make は fge を呼ぶ 1 行にする。`fge tape` の既存の形（--dir・--group・publish・check）はそのまま。TAPE_AFTER_EXPORT はシェルの 1 文なので、書いてある時だけ Git Bash か sh で流し、新しい書き方は `tape.afterExport` に task の名前。
tape で落とさない物: ゲームの Makefile が `?=` で上書きした TAPE_*（make は環境変数で渡し、直に打つ時は project.json の `tape`）・終了コード 0/1/2・途中で止まった flow は頁を作ってから 1（.shot は書かずコマも残す）・
書き出しが失敗しても録画は続けて最後に止める・Ctrl-C で孫まで止める・録画の前の検査（commit・FLOW と FLOWS・同名・TAPE_VIEWS）・並べる前に jar を作る・指紋に作り方の版・`flow-mp4` の define は残す（古いゲームの Makefile と TestShrinkArgsMatchTapeMk が使う）。
agent-eval・compare・engine-upgrade・reference は fge が既にある。

## 確かめ方
- Go: 引数・区間分け・鍵・ffmpeg の引数・task の木・ツール探し（GOOS を差し替え）・tape の指紋をテスト。GOOS=windows / linux で build と vet。
- Flix: readRgba と readImage の画素が同じ・Sample の並び・コマ数。
- 絵: obake のコピーで PvRender（ffv1）と新しい道（ffv1 に替えて）の画素の差 0。flow の動画は前後で同じハッシュ。
- 失敗: 描く途中の例外・ffmpeg が途中で死ぬ・Ctrl-C・Go だけを kill ・起動中に src を保存する の 5 つで、止まり、残るプロセスが 0、壊れた区間を使わない。HEADLESS_RESIDENT=1 の環境でも通る。
- CI: 今の windows.yml に Windows の Go テストを足し、macOS の job も足す（手で起こす。流すには push が要るので止まって聞く）。

## レビューへの答え
第 1 版（70 点）の 22 件: 1〜22 を全部取り入れた。GL の道・warmup・shutter の宣言・ツールの版の指定は削り、3 段目は別の計画に分けた。`shutter` は定数にした。
