# 実機の頁と開発の機械をつなぐ（telemetry と命令）

同じ Wi-Fi のスマホで遊んでいる書き出しの頁から、fps・1 コマの CPU・描き手（backend）・F3 の数・World の 1 行・誤り・機種を開発の機械へ流し、
逆に開発の機械（AI の担当を含む）から頁へ「この場面へ飛ぶ」「この操作を流して 8 秒測る」と命令する。人がスクショと説明をしなくて済む。
ゲームは何も足さない（`App.withStatusLine`・`App.withStarts`・`App.withFlow`・`App.withFingerprint` をそのまま使う）。

## 使い方（3 手）

```bash
# 1. 測る版を書き出す（出す版ではない。出力の既定は <ゲーム>/build/web-telemetry）
bin/fge export-web . --telemetry

# 2. 受け手を立てる。--lan は同じ Wi-Fi のスマホから開くため・--tls は WebGPU を測るため（下の「WebGPU の実機」）
bin/fge web-serve build/web-telemetry --lan [--tls]
#   → 鍵入りの URL と、スマホのカメラで読める QR が出る。頁を開いて「タッチして開始」を押す

# 3. 流れを見る・命令を置く（別の端末タブで）
bin/fge web-serve tail --k sample
bin/fge web-serve push --wait 30 '{"op":"rd","raw":"GET /state"}'
bin/fge web-serve push --wait 20 '{"op":"keys","steps":[{"s":3,"code":"ArrowUp"}],"measure":8}'
```

記録は書き出したフォルダの隣の `<フォルダ>.telemetry.jsonl`（1 行 1 件・64 MB を超えたら `….1.jsonl`）。`jq` で読める。
`bin/fge web-serve` が書く `<記録>.server.json` を `push`・`tail` が探すので、同じフォルダで打てば口の番号は要らない（見つからなければ `--port`）。

## 頁 → 機械（記録の行）

行は全部 `k`（種類）・`sid`（頁を開くごとの名前）・`n`（頁の通し番号）・`at`（頁を開いてからの ms）・`recv`（受けた時刻）・`ip` を持つ。

| `k` | 中身 |
|---|---|
| `hello` | 頁を開いた時に 1 回。`ua`・`platform`・`screen`・`dpr`・`inner`・`cores`・`memoryGb`・`net`・`gl`（WebGL2 の GPU 名）・`glExt`（`KHR_parallel_shader_compile` ほか数本の拡張の有無）・`glExtCount`・`backendWanted`（頁が頼む描き手）・`path`・`query`（始まりの名前と引数。鍵は含めない） |
| `gpu` | WebGPU の adapter の名前（無ければ `no adapter`）・`features`（adapter の機能の名前の並び） |
| `startup` | 起動の内訳。起動から 300 コマで 1 行・命令 `startup` で今の分・頁を閉じる時に足りなければ `why:"leave"`（下の「起動の止まりの内訳」） |
| `sample` | 2 秒ごと。`fps`・`worstGapMs`（最悪のコマ間隔）・`backend`・`cpu`（`median`・`p95`・`max` ms）・`lag`・`hidden`・`errors`（その間の誤り）・`resumed`・`wasm`（下） |
| `result` | 命令の結果。`id`・`op`・`ok`・`text`（`rd` の応答）・`error`・`truncated`（32 KB に切った印） |
| `ack` | 頁が命令を受け取った（受け手が書く） |
| `hidden` / `bye` | 頁が裏へ回った・閉じた |
| `dropped` | 32 KB を超えた行を受け手が捨てた印 |

`sample#wasm`（1 秒ごとに wasm が渡す）: `frame`（telemetry の組が数えたコマ番号）・`updateMs`・`renderMs`・`status`（`App.withStatusLine` の 1 行。無いゲームは空）・
`submitMs`・`swapMs`・`draw2d`・`drawItems`・`liveShaders`・`inst3d`・`drawn3d`・`calls3d`・`droppedLights`・`f3`（F3 と同じ行の並び）・
`buildMs`・`diag`（そのコマの診断の全部。`GET /diag` の `diag` と同じ形）。

- `buildMs` = 描く所の時間（`renderMs`）− `submitMs` − `swapMs`（View を組む・シェーダーを作る・字を足す。PC の `hitch.md` の「組み立て」と同じ）。
  `App.withPipelinedRendering` の App では `updateMs` は「描いた後に World を進め終わるのを待った時間」なので、`updateMs` と `buildMs` を足して 1 コマの重さにしない。
- `diag#scene3d#instances` は置いた物の内訳: `total`（今までの `inst3d`）= `grouped` + `groupedPerFrame` + `loose` + `multiMesh`。
  - `grouped`: staticGroup の外していない物のうち、持ち越して描く物（不透明で骨の無い物）。
  - `groupedPerFrame`: staticGroup の中の半透明と骨つき。持ち越さず毎コマ場面の計画へ通る物なので、**staticGroup に入れても減らない**。
  - `loose`: `instances` に置いた物（`withoutItems` で外して `instances` に置き直した物も入る）。`looseBatchable`: その `loose` のうち不透明で骨の無い物で、**staticGroup に入れて減る物**。
    診断を集めている間だけ数える（切っている間は 0）。`looseBatchable` が多ければ staticGroup へ。
  - `multiMesh`: MultiMesh の体の数。
- `diag` の列（`shaderBuilds`・`materialBuilds`・`textureUploads`・`gpuPasses`）は 16 件で切り、名前は 64 字で切る。切った時だけ最上位に `"truncated":true`。測れない `gpuMs` は `null`。
- `diag` は `--telemetry` の頁では毎コマ取り、`sample#wasm` へは 1 秒に 1 コマぶんだけ入る（1 秒の間の出来事は見えない）。

送らない物: 入力の中身・保存の中身・cookie。送り先は頁を配った origin の `/telemetry` だけ。**画面を消した端末の頁は JS が丸ごと止まる**（実機で測った）ので、
`hidden` の印は出ないことが多い。sample の途切れで判断する（点け直すと同じ `sid` のまま再開し、最初の 2 秒だけ遅い）。

## 起動の止まりの内訳（`k:"startup"`）

頁の JS だけで、ブラウザの API の呼び出しを包んで ms を数える（wasm も出す版の頁も変えない。`make web-load-check` の「出す版に telemetry の組が 0」は今まで通り）。
包む物: WebGL2 の `compileShader`・`linkProgram`・`getShaderParameter`・`getProgramParameter`（同期の問い合わせ。ドライバの待ちが出る所）・
上げの `texImage2D` 類・`bufferData`・`generateMipmap`、program ごとの**最初の** `draw*`（ドライバが本当の compile を延ばすとここに出る）。
WebGPU の `createShaderModule`・`createRenderPipeline`・`createRenderPipelineAsync`・`getCompilationInfo` の待ち・`requestDevice` の待ち・`writeTexture`・`copyExternalImageToTexture`・`queue.submit`。
ほかに Chrome の longtask（長いタスク）の上位 15 本。

行の欄（`bin/fge web-serve tail --k startup` は下の数行に要約して出す。生の JSON は `--json`）:

| 欄 | 中身 |
|---|---|
| `why` | `frames`（300 コマに届いた）・`cmd`（命令）・`leave`（頁を閉じた） |
| `backend`・`frames` | 実際の描き手・最後のコマ番号（`fgeFrameNo`。押した後に wasm が回したコマ） |
| `origin` | 頁を開いてからの ms（`performance.now`）: `openAt`=0・`readyAt`（「タッチして開始」が出た）・`mainAt`（main を呼んだ）・`gateAt`（wasm が最初のコマを描き終えて、最初の present の前で押されるのを待つ所に着いた。押す前に着けば押す前の時刻）・`tapAt`（押した）・`firstFrameAt`（押した後にループが動き出した）・`firstPresentAt`（最初の present = 絵が出た）・`gateWaitMs`（最初の present の前で押すまで待った ms。最初のコマの update には混ざらない）・`nowAt` |
| `atTap` | 押した時点の起動の仕事の残り（押す前に main を回す頁だけ）: `gateReached`（ループの入口で待っていたか）・`bootGlb {total, parsed, parsing, queued, fellBack}`（起動の glb の Worker での解き。`fellBack` は上限を越えてメインで解いた数）・`deferredGlb {total, arrived}`・`preTapBusyMs`（押す前の longtask の計）。`glbFellBack` は今までの上限越えの数 |
| `totals` | 列ごとの合計 ms（`cpu`・`compile`・`query`・`draw1`・`upload`・`await`・`submit`） |
| `over100`・`cpuMax`・`cpuMaxFrame` | 最初のコマ以後で cpu が 100 ms を超えたコマの数・一番重いコマの cpu とその番号 |
| `cats` | 呼び出しの名前ごと `n`（回数）・`ms`（合計）・`max`・`preTapN`・`preTapMs`（押す前の分）。`getCompilationInfo#wait` のように `#wait` は投げてから答えまでの待ち |
| `top` | 0.5 ms 以上の遅い呼び出し上位 20 本 `name`・`ms`・`f`（コマ）・`at`・`len`（シェーダーの字数） |
| `cols`・`rows` | コマごとの表。列は `f`（0 = 最初のコマの前）・`at`・`cpu`・`compile`・`query`・`draw1`・`upload`・`await`・`submit`・`n`（包んだ呼び出しの数）・`pre`（1 = 押す前の行。押した時に `f=0` の行を閉じ、押した後の `f=0` は別の行になる）。32 KB を超える時は何も無いコマを落とし `rowsThinned:true` |
| `longTasksPreTap`・`longTasks` | `[開始 ms, 長さ ms]`。押した時刻より前に始まった物と、後の物を別に上位 15 本ずつ |

読み方:
- **cpu は await の待ちを含む**（AnimationFrame の CPU は wasm を再開してから次に待つまで。`JSPromise.await` の間も進む）。wasm の実行 ≒ `cpu − await` は見積もり（tail の要約が出す）。
- 起動の頭の止まりは `f=0`（最初のコマの前）の行か、押した後の最初の数コマに出る。`origin.tapAt` 以前の呼び出しは `cats` の `preTap*` に分かれる。
- WebGL2 は `compile`・`query`・`draw1` を見る。`query` が大きければ同期の問い合わせの待ち（`KHR_parallel_shader_compile` を使う案 B の的）、`draw1` が大きければドライバが draw まで compile を延ばしている。
  `glExt.KHR_parallel_shader_compile` が false の機種では案 B の「済んだか問う」が使えない。
- WebGPU は `createShaderModule`・`createRenderPipeline` の同期の時間と、`getCompilationInfo#wait`・`createRenderPipelineAsync#wait` の待ち（案 D の的）。最初の submit の重さは `submit`。
- 測る手: `bin/fge web-serve push '{"op":"reload","query":""}'`（頁を開き直す）→ 押す → `bin/fge web-serve tail --k startup`。`{"op":"startup"}` で 300 コマを待たずに今の分を出せる。
  WebGPU は `--tls`、WebGL2 は `reload` の `query` に `?fge=webgl2`。

## 機械 → 頁（命令）

命令は JSON 1 件。`op` は次の 5 つだけ（`eval` の類は置かない。受け手も知らない `op` を 400 で断る）。`sid` を省くと最後に `hello` した頁へ。

```jsonc
// RemoteDebug の要求をそのまま頁の wasm で捌く（PC の DEBUG の命令口と同じ実行器。結果は result の text）
{"op":"rd","raw":"GET /state"}
{"op":"rd","raw":"GET /starts"}
{"op":"rd","raw":"POST /start?name=Lair&line=46"}
{"op":"rd","raw":"POST /step\nstart title\ntap confirm\nexpect phase=Play"}
{"op":"rd","raw":"POST /flow\nstart title\ntap confirm","hold":120}   // hold: 秒。止めたままにする上限（既定は無し）
// キーの台本を流し、measure 秒のあいだ測る
{"op":"keys","steps":[{"s":3,"code":"ArrowUp"},{"s":1}],"loop":false,"measure":8}
// 測るだけ。diagnostics:false なら測る間だけ描き手の診断を切る
{"op":"measure","seconds":8,"diagnostics":false}
// 起動の内訳（k:"startup"）を今の分で 1 度送る
{"op":"startup"}
// 場面と backend を替えて開き直す（telemetry の鍵は持ち回る）
{"op":"reload","query":"?talk=Lair&line=46&fge=webgl2"}
```

- `GET /diag` は最後に描いたコマの診断を JSON 1 行で返す（`frame`・`diag`・`timing` の `updateMs`・`buildMs`・`submitMs`・`swapMs`・`renderMs`）。
  PC（`DEBUG_HTTP_PORT` の命令口）と頁（`{"op":"rd","raw":"GET /diag"}`）で同じ形。RemoteDebug の `handleRemote` ではなく DevTools の組が答える。
  **止めている間（`POST /halt`）と `POST /step` で進めたコマは入らない**: 答えは止める前のコマの値で、`frame` がそのコマの番号。診断を集めていなければ `{"error":"no frame diagnosed yet"}`。
  `GET /state` の書式（`ok frame=… mode=…`）は変わらない。
- `POST /duck?on=1|0[&bus=a,b]`: 外の道具（エディタ・Studio）が音を出す間、ゲームのバスを 0 へ下げる（`App.withMixer` を繋いだゲームだけ。繋いでいなければ `error:`）。
  **AudioMixer の `ducks`（他のバスが鳴る間だけ下げる）とは別物**。既定はミキサーの全部のバスで、`bus=` で絞る。バスの名前は要求の時にミキサーを見て決める
  （ゲームごとに違うので決め打ちしない）。ミキサーに無い名前は下げず、答えの `missing=` に出る（全部無ければ何も下げない）。
  答えは `ok duck=on buses=bgm,ambience missing=music`（下げたバスが無ければ `duck=off`）。エディタは先頭が `ok` かで成否を見る。
  下がり方はミキサーの `transitionSeconds`。印は World・Res に持たない（セーブと決定性の要約に入れないため）。
- `POST /perf` は頁では「no route」（HTTP のスレッドで描く道具なので）。`/render` も無い。
- `measure` と `keys` の結果の欄は `bin/fge web-perf` の `raf` と同じ名前: `frames`・`intervalMedian`・`intervalP95`・`intervalP99`・`intervalMax`・`over10ms`・`over16ms`・
  `cpuFrames`・`cpuMedian`・`cpuP95`・`cpuP99`・`cpuMean`。**CPU の取り方は違う**: `web-perf` は rAF の callback の中の時間、頁の telemetry は `fge-web.js` が 1 コマごとに控える CPU（wasm を再開してから戻るまで）。
  比べるなら同じ側の数どうしで。ほかに `seconds`・`fps`・`hidden`・`hiddenSeen`（測る間に裏へ回ったか）・`backend`・`diagnostics`・`wasm`。
- **命令は頁が受け取ったと返す（ack）まで受け手の行列に残る**。画面を消している間に置いた命令は、頁の JS が止まっていて消えていた（実機の T0）ので、ack の無いまま次の待ちが来たら戻して渡し直す。
  頁は同じ `id` を 1 度しか実行しない。期限（既定 10 分・`push --ttl <秒>`）まで頁が受け取らなければ `ok:false`・`error:"expired"` の結果になる。
- **止めたまま離れない**: AI の 1 手は 60 秒を超えやすいので、時間では戻さない。戻すのは受け手とのつながりが切れた時（命令の待ちが 3 回続けて外れた）だけで、頁が自分で `POST /resume` に相当する要求を流し、
  次の sample に `resumed:"disconnected"` を出す。`hold` を付けた `rd` は、その秒の後に戻す。
- `rd` は 30 秒で `ok:false`（頁が裏か止まっている）。結果は 32 KB に切って `truncated:true`。
- `reload` の結果は読み直した後の頁が返す（`sid` は新しくなる。命令を `--sid` で名指しした場合は新しい `sid` で置き直す）。

## talk の始まりの引数（直しを当てて遊ぶ）

Tape の頁の「ここから遊ぶ」・ライブエディタが、`talk` の始まりを URL のクエリ（か `POST /start?name=talk&…`）で渡す書式。
書式の本文はここに 1 つだけ置く。読み手は Flix の `YarnLines`（始める行）・`YarnPatch.fromArgs`（直し）・`YarnStorage.withArgs`（変数）。

| 鍵 | 意味 |
|---|---|
| `talk=<node>` | 始めるノード（`node=` でも可。URL では最初の鍵が始まりの名前） |
| `line=<行>` | 始める .yarn の行（1 始まり） |
| `at=<前の文の hash>` | `line` の今の文と合うかの確かめ。合わなければ同じ文の行・無ければノードの頭。**Tape の頁だけが送る**（エディタは送らない） |
| `edit.<行>[@<file>]=<後の文>` | その行の台詞（選択肢の文も）を後の文で出す。`@<file>` が無ければ始めたノードのファイル。**エディタは `@<file>` を必ず付ける** |
| `was.<行>[@<file>]=<前の文の hash>` | `edit` の確かめ。今の文の hash と合う行にだけ当てる（合わない行は当てず、数えて 1 行言う） |
| `spk.<行>[@<file>]=<話し手の id>` | 同じ行の話し手を替える（話し手の付いた台詞の行だけ。`was` が合う時） |
| `banner=off` | 直した印を出さない（台本を直す道具から流す時） |
| `$名前=値` | 台本の変数をその値で始める（`<<declare>>` の型で読む。無い名前は案つきで断る） |

- hash は UTF-8 の FNV-1a 32bit・16 進 8 桁（頁の `fnv1a`・エディタの `fnv1a`・Flix の `YarnLines.textHashOf` が同じ計算）。
  確かめの表は `testdata/yarn-lines/hash.json`（Flix の `TestYarnLines` と Go の `go/internal/tape` の test が同じ表を読む）。
- コマンドの行の文は `"<<" + 名前と引数を空白で連ねた物 + ">>"`（`<<bg slope grade=morning time=2.5>>`・`<<jump Field>>`）。`at=` はこの字の hash でも合う。
  コマンドの行から始める時は、直前の台詞から始めて 1 回送る（`YarnLines.sayLineBefore`）。
- **直しは毎回、元のシナリオから当てる**。当てた版で元を上書きすると、次の始まりで `was` が合わず全部が数えられるだけで当たらなくなる。
- 頁を開き直す URL は `?talk=<node>&line=<行>&$a=…&r=…&ed=…`。`r`・`ed`・`name` などの知らない鍵は直しの読み手が見ない。
  telemetry の `hello` の `query` にある任意の鍵（エディタは `ed=`）で、頁を探せる。
- status 行の語: `talk=<node> line=<file>:<行>`（`YarnRunner.statusWordsOf`・`line=` は画面に出している行）と
  `vars=$a:1,$b:x`（`YarnStorage.statusWordOf`・値の `%`・空白・`,`・`:` は `%25`・`%20`・`%2C`・`%3A`）。読んでいない時は `talk= line=`・`vars=`。
  エディタの `lineOfStatus`・`varsOfStatus` が読む字と同じ。
- `POST /vars?$名前=値…`: 読んでいる間の変数を宣言の型で書き換える（`YarnStorage.varsHandler` を `App.onRequest("/vars", …)` で繋ぐ）。
  **答えは `ok` ちょうど**（エディタは 1 行目が `ok` ちょうどかで成否を見る。字を足さない）。

## 測る物は出す版と違う

- `--telemetry` の頁は描き手の診断（F3 の数・draw の数・submit の ms）をいつも取る。診断の取得は 1 コマの重さに乗る。`measure` の `diagnostics:false` で測る間だけ切れる（切った道は `rd` の要求の列に診断を切る合図を並べ、wasm が取った後に測り始める）。
  診断を切ると描き手へも旗が渡り、`looseBatchable` の集計は止まる。**実行時間を比べる時は `diagnostics:false` で外す**（診断あり・なしの差は下の表）。
- wasm が大きい（RemoteDebug の実行器と Flow の読み手が入る）。数は下の表。**出す版には入らない**（`make web-load-check` が wasm の関数名の 0 本で確かめる）。
- 出す版の確かめ（`make web-load-check`）に出ない `console.error` が sample の `errors` に出ることがある（retro3d-horror-starter では scene3d の絵の予算の超過の 1 行。診断のせいかは未確認）。
  telemetry の頁だけの現象かを見分けたい時は、同じゲームの出す版を `?fge=errors` で開いて並べる。
- 起動の予算は赤になり得るので `--telemetry` は `--draft` を含み、書き出しに draft の印を付ける（理由「telemetry の書き出し」）。`bin/fge web-check` は拒む（出す版は `--telemetry` を付けずに書き出す）。

差（headless の Chrome・WebGL2・rpg-starter（2D）と retro3d-horror-starter（3D））:

| ゲーム | wasm（`classes.wasm.br`）出す版 → telemetry | 1 コマの CPU の中央値 診断あり / なし |
|---|---|---|
| rpg-starter（2D） | 1,075,256 → 1,233,766 バイト（+14.7%） | 1.70 ms / 1.60 ms |
| retro3d-horror-starter（3D） | 1,503,226 → 1,663,705 バイト（+10.7%） | 9.90 ms / 9.80 ms |

CPU は `make web-telemetry-check` が交互に 3 回ずつ測った中央値（Apple M2・WebGL2・3 秒ずつ）。差は 0.1 ms ほどで測りのゆらぎの内。
**実機（スマホ）の WebGPU での差は未測定**（診断を切る・戻すコマで GPU の時間の測りが詰まらないかは、実機で `measure` の `diagnostics:false` を使って見る）。

## 安全

同じ Wi-Fi の誰かが命令を置けると、端末の頁を動かせてしまう。次の 5 枚で止める（`bin/fge web-serve` の `handler`・`go/cmd_webserve_test.go` が全部確かめる）。

1. **使い捨ての鍵**: 起動ごとに `[a-z0-9]` の 24 字を作り、頁の URL に `?fge=telemetry:<鍵>` で入れる（素のクエリにすると始まりの名前と読まれる）。`/telemetry`・`/command`・`/command/ack` は鍵が合う時だけ受ける。
   `sendBeacon` はヘッダを付けられないので、鍵は URL のクエリで渡す。旗は小文字にして読むので鍵も小文字と数字だけ。
2. **Host ヘッダ** が IP の字か `localhost` の時だけ（DNS rebinding で別の名前から呼ばれない）。静的な頁も同じ。
3. **`/command/push`・`/command/result`・`/tail`** は宛元が 127.0.0.1・`Origin` ヘッダ無し・push は `Content-Type: application/json` の時だけ（開発の機械のブラウザで開いた別のサイトから simple request で命令を置けない。CLI は `Origin` を付けない）。
4. **宛元** は私設 IP・リンクローカル・ループバックだけ（外の回線から書けない）。
5. **上限**: JSONL 64 MB（超えたら次のファイル）・POST の本文 256 KB・1 行 32 KB・命令 64 KB。命令の `op` は 5 つだけ。

OS の注意: macOS は `0.0.0.0` で待つと受けの許可の窓が出る。Windows は Defender のファイアウォールが「パブリック」の網で止める（「プライベート」の網に切り替えるか許可を足す）。

## WebGPU の実機

LAN の `http://192.168.x.x` は secure context でないので WebGPU が無く、WebGL2 で動く。WebGPU の実機の数を測るには次のどちらか。

- `bin/fge web-serve … --lan --tls`: 使い捨ての自己署名の証明書（LAN の IP 入り）で https にする。スマホは警告を 1 回許す（Android の Chrome で WebGPU が立つことを実機で確かめた）。
- Android: `adb reverse tcp:<port> tcp:<port>` で端末の `localhost` を開発の機械へつなぐ（`localhost` は secure context）。

`--telemetry` の書き出しは Service Worker を切るので、secure context になっても古い版が端末に残らない。

## 実機で分かったこと

- 実機（Android・Chrome 158・Adreno 750・retro3d-horror-starter）: WebGPU（`--tls`）60.1 fps・CPU 中央値 12.7 ms / WebGL2（LAN の http）59.9 fps・12.3 ms。
  起動の最初のコマだけ CPU 194 ms・submit 392.8 ms（シェーダーを作る止まり）。
- 画面を消すと頁の JS が丸ごと止まる（約 40 秒 sample が途切れた）。上の ack の理由。

## 関連

- `bin/fge web-perf`: ヘッドレスの Chrome で毎コマの固定費を測る（CPU の絞り・プロファイル）。実機の数は telemetry、手元の再現は web-perf。
- [web-export.md](web-export.md): 書き出しと頁の旗。[web-capture.md](web-capture.md): 頁の画素を撮る。
- 実装: `engine_web/js/fge-telemetry.js`（頁）・`App.DevTools.browserWithTelemetry`（wasm）・`go/cmd_webserve.go`（受け手）・`go/exportweb_telemetry.go`（`--telemetry` の書き換え）。
  確かめ: `make web-telemetry-check`（engine のリポだけ・約 2 分）。

### 実機でのフレーム時間の読み方

- `fps` は requestAnimationFrame の間隔から求める。ディスプレイの実表示回数は取れない。`gameFps` はゲームの CPU 処理が完了した回数から求める。measure と keys は全区間の CPU 値を使う。開始・終了をまたいだ待機や間引きで件数が異なるので frames も見る。
- `waitMs` は CPU 記録から次のゲーム再開までの経過時間。間引きやブラウザの都合も含む。`tickMs` は CPU と待機の合計。50 ms 以上を spikeCount に数え、長い順に 5 件まで前後 2 フレームを spikes に残す。列は spikeCols を参照。
- WebGL2 の gl は直近のフレーム。passes は連続する描画先ごとの [FBO番号, draw数, 三角形数, インスタンス数]。番号 0 は画面、-1 は 13 区間目以降の合計。同じ描画先を再利用するパスは区別できない。三角形数はインスタンス数込みの送信量。GPU タイマーは最初の draw から CPU 記録までを非同期に回収し、gpuFrame が対象の番号。未取得は null。
- canvas は [幅, 高さ, DPR]。gl.viewport は最後の viewport。bufferBytes と textureBytes はバッファと非圧縮 2D テクスチャの推定確保量。memory.linearBytes は WASM 線形メモリの容量で GC ヒープを含まない。resizeNotifications は TeaVM の拡張通知の累計。
- 回帰テストは engine 直下で `node engine_web/test/telemetry.cjs`。
