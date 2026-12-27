# e2e の手順 flow・始まりの登録簿・遊んだ記録（0.47.0）

試し（ゲームのブランチ `ababup1192/id-x-e2e` の `src/flow/`）を、エンジンの物にした。
手順は 1 行 1 手のテキスト `e2e/<名前>.flow`（Maestro の flow と `runFlow` に合わせた形）。
使い方の全文は `engine_world/src/Flow.flix` の冒頭。ゲームが書く物の手順は `docs/migrations/0.47.0.md`。

| | 足した物・変えた物 | 何を解くか |
|---|---|---|
| 0 | フレームを流す中心を `App.traceFrame` 1 本に（`Replay`・`ReplayScript` を消した） | 実機・trace・性質テスト・/step・手順で 1 フレームの中身が食い違う |
| 1 | `Frame#padTouched`・`App.withCursor`・`App.addOutput`・`App.withDocTable` | 毎フレームの系が IO を持つと、/step や手順を流すだけでセーブが書かれる |
| 2 | `App.withStarts`（`START`・`GET /starts`・`POST /start`・`App.startOrBug`） | 好きな場面から起動・テスト・手順を始める場所が、動画ごとの手組みに散る |
| 3 | `Flow`（読み手・実行器・`bin/fge flow check`）・`App.withFlow`・/step の文法 | 動画とテストの手順を Flix で書くと、直して確かめる 1 回が 30〜100 秒かかる |
| 4 | 記録（`debug/flow-record/latest.flow`）・`App.withFingerprint` | 遊んで出た不具合を、その通りに再生して最初に食い違ったフレームを指す |

## 0 実行器を 1 つに

1 フレームの中身（実時間の時計 → `addClock` の時計 → 系（固定刻みならその回数）→ 一発の音と鳴り続ける音を導く）は `App.traceFrame` だけが持つ。
実機の `launch`（Running のフレーム）・`trace`・`PropertyTest`・手順の実行器・リモートの `/step` は、どれも `traceFrame` を呼ぶ。
Doc の読み直しは `traceFrame` の手前で同じ関数（watchFile・reloadOn の関数）を当てる —— 実機は保存とキーで、記録の再生は `reload` の行で。

**決めたこと:**
- `/step` は固定刻み（`withFixedStep`）を見るようになった。前は「手順 1 行 = 系 1 回」にするために見ていなかったが、
  それだと固定刻みのゲームだけ /step と実機で進み方が違う。手順の 1 フレームは実機の 1 フレームと同じ物にする。
- `/step` の中で系が直に鳴らす音（`GameEngine.Audio`）・直に読むキーは差し替えない。入力は Frame から、音は withAudio から読む決まりなので、
  差し替えの代わりに 1 の外出しで系から IO を抜く。
- `Replay`（engine_world）と `ReplayScript`（engine_tools）は使う所がエンジンのテストだけだったので消した（移すより消す）。

## 1 IO を毎フレームの処理の外へ

系（`addSystem` / `App.game` の update）は純粋に書ける形にそろえ、外へ出す物は App の口で宣言する。

| 口 | いつ App が触るか | 例 |
|---|---|---|
| `Frame#padTouched` | 毎フレーム読む（`Platform.Input.isGamepadTouched`） | 案内のキーの絵をパッドのボタンへ替える |
| `Frame#padKind` | 毎フレーム読む（`Platform.Input.gamepadKind`。つないだ時に 1 回だけ GLFW から決める） | 案内のボタンの絵をパッドの機種で替える（[gamepad.md](gamepad.md)） |
| `App.withCursor(w -> CursorSpec)` | 毎フレームの宣言。変わったフレームだけ当てる。F8 で止めている間は十字に上書き | マウスの矢印を隠す・形を変える |
| `App.withCloseRequest(f)` | 閉じるボタンを押したフレームで `f(world)` を 1 回。F8 で止めている間は `f` を呼ばずにその場で閉じる（持ち越さない） | 「終了しますか？」を出す |
| `App.addOutput({ keyOf, write, onJump })` | 実機のフレームの後の鍵が最後に書いた鍵と違えば 1 回 `write` | セーブを書く（`onJump = Skip`） |
| `App.withDocTable(表)` | 表から監視・F1 の一括読み直し・表示中の名乗り（`onJump = Write` の出力）を配線する | Studio の「表示中」の印（`debug/active-docs.json`） |

**決めたこと:**
- 書くのは実機の Running のフレームの後だけ（鍵は読み直しと系の後の World から取る）。`/step`・`trace`・手順・F8 で止めている間は書かない。
- 跳んだ拍（起動・`START`・`/start`・`/step`・`/flow?apply`・F8 の巻き戻しからの再開）の扱いは `onJump` で選ぶ:
  `Skip` = 跳んだ先の鍵を「書いた」ことにする（セーブを作り物の場面で上書きしない）・`Write` = 次の実機のフレームで書く（跳んだ先の Doc も名乗る）。
- `write` が書けなかった時の扱いは `write` が持つ（`ActiveDocs.write` は黙って続ける。セーブは決まり 3 の 1 行を言う）。
- 表示中の Doc は `DocTable.activeDocs(表, w)` から導く（ゲームは World に `activeDocsWritten` の欄を持たなくてよい）。
  ~~`ActiveDocs.step`~~ は消した（`ActiveDocs.write` が残る）。
- `padTouched` は押しっぱなしと同じ「今の様子」なので、固定刻みの持ち越し（押した瞬間だけを次のフレームへ渡す）には入れない。
- `launch` の効果に `Fs.FileWrite` が入った（`main` は既定のハンドラで足りる）。

## 2 始まりの登録簿（App.withStarts）

`App.Start[w] = { name, doc, build = (新しく作った初期の World, 引数の Map) -> Result[String, w] }`（純粋）。

- 新しく作った初期の World = `init` + 起動時の系 + Doc を全部読み直した物（`App.freshWorld`。読み直しは `reloadOn` の関数 =
  `DocTable.reloadAll`、無ければ監視の関数を登録順に）。走っている World は渡さない
  （渡すと「さっきまで遊んでいた World」に場面が依存し、手順・テスト・記録の再生で同じ場面にならない）。
- 引数の値が `@パス` ならエンジンがそのファイルを読んで中身を渡す（無ければその引数は無い）。セーブを読む始まり
  （タイトルの「つづきから」）は `start title save=@saves/slot1.json` と書き、build は文字の中身から組む（build は純粋なまま・読んだ中身は記録に残る）。
- `withStarts` を繋いだゲームは、起動も登録簿を通る: `START` が無ければ先頭の始まり（引数は `Start#args` の既定）。
  起動の始まりの下地は `init` + 起動時の系で、Doc は読み直さない（main が読んだ物を使う）。記録する起動は、main が
  `App.loadAndLaunch` なら main が読んだ中身（+ 始まりの @パス と DocTable の全部の行のパス）を start の行に載せ、`App.launch` なら
  `App.freshWorld` で読み直して拾う。どちらも start の直後に `expect fp=` を書き、再生の始まりの World が違えばそこで止まる。
- `/start` は固定刻みの持ち越しと手の様子も初めに戻す（flow の `start` と記録の再生も同じ）。止めている間の onRequest は履歴の先頭にも置く（`/resume` で消さない）。
- 起動: 環境変数 `START="feedHome t=10"`（手順の `start` の行と同じ形）。無ければ先頭の始まり。知らない名前は近い名前の案を出して起動しない。
- リモート: `GET /starts`（名前・説明の一覧）・`POST /start?name=feedHome&t=10`（新しく作った World から組み直して差し替える）。
- テスト: `App.startOrBug(app, 名前, 引数)`（組めなければ `bug!`。テストの前提が破れた所）。

## 3 手順 flow（e2e/<名前>.flow）

```
# 1 行 1 手。# から後ろはコメント
fps 60                         先頭の設定: fps・ready on|off・ゲームが宣言した設定（look night など）
start title                    幕の頭（始まりの登録簿の名前と key=value）。start のたびに新しい幕
tap confirm                    1 フレーム押して離す（役の名前・キー Z,Enter・点 120,80 = クリック）
hold right 0.5                 押しっぱなし（長さは秒か 30f。書かなければ release まで）
release right
drag ui:card1 to ui:trash      押す → まっすぐ動かす → 離す（既定 0.3 秒。over <長さ> か speed <px/秒>）
move 200,100 over 1            マウスだけを動かす（押しっぱなしの物はそのまま。既定 0.3 秒。mouse=right は動かす間だけ押す）
wait 0.8                       何も触らない（押しっぱなしの物はそのまま）
until choice max 10            問いが立つまで待つ。max は必須・当たったら失敗
expect lines>=4                ここで立っていなければ失敗（フレームは使わない）
drive reader until scene=end max 120   名前付きの操作に任せて問いが立つまで
mark cleared                   ここのフレームに名前を付ける（動画の切り出しの印）
run open_menu.flow             別の flow の手をここへ入れる（同じフォルダ・8 段まで）
saveload                       ここでセーブ → 読み直した World で続ける（表の saveRoundTrip。Doc を読み直す reload とは別）
walk house_door max 20         一人称の体を場所へ歩かせる（表の walker。max は書かなければ 30 秒）
face tv                        向きだけ場所へ合わせる（歩かない）
```

手の語は閉じた一覧（`start tap hold release drag move wait until expect drive mark run saveload walk face` と設定の `fps ready`、記録が書く `reload request close rewind`）。`saveload` は「セーブの読み直しの門」の節、`walk`・`face` は下の「歩き試し」。
問いは `名前`（真偽）・`!問い`・`問い&問い`・`名前=文字`・`名前<数`（`< <= = >= > !=`）・`fp=指紋`・`near=場所`（walker を宣言したゲームだけ）。

**ゲームが出す表（`App.withFlow`）:**

| 欄 | 型 | 何に使う |
|---|---|---|
| `roles` | `w -> InputMap.Table[String]` | 役の名前 → キー（表の先頭のキーを押す）。Doc で割り当てを変えるゲームは World から |
| `probes` | `List[{ name, doc, read = Flow.Probe[w] }]`（`Num`・`Text`・`Flag`） | until・expect の問い |
| `drives` | `List[{ name, doc, act = (待った秒, w) -> Flow.DriveAct }]`（`Tap(役)`・`Idle`・`Restart`） | 人の代わりに押す操作（会話を読み終えて送る など）。待った秒は drive の始まりか最後の `Restart`・`Tap` から |
| `ready` | `w -> Flow.Ready`（`Ready`・`Busy(理由)`。既定はいつも `Ready`） | tap・hold の前に、入力を受けられるまで自動で待つ（10 秒まで）。今の World で問う（1 フレーム遅れてよい） |
| `replies` | `Option[w -> Int64]`（返事の通し番号。既定は見ない） | 押して**離したフレームの後**（固定刻みで持ち越した押した瞬間が残っていればそれが消化されるまで）に番号が進まなければ、押した行の番号つきで失敗 |
| `options` | `List[(名前, 値の候補)]` | ヘッダの設定（動画の見た目など。値は実行器の外のゲームが読む） |
| `saveRoundTrip` | `Option[{ save, load, unsaved }]`（既定は None） | `saveload` の行でセーブ → 読み直す（下の「セーブの読み直しの門」） |
| `walker` | `Option[Flow.Walker[w]]`（既定は None） | `walk`・`face` の行と問い `near`（下の「歩き試し」） |
| `points` | `List[(名前, w -> Option[Vec2.Vec2])]`（既定は Nil） | `tap`・`hold`・`release`・`drag`・`move` が名前で指す画面の点（design 座標。3D の場所は投影して返す。None = 今は無い） |

**指せる点（tap・hold・release・drag・move）:**

- `120,80`（design 座標）・`ui:名前`（`Ui.key` の `Key.Name` の部品の中心）・`ui:名前/番号`（`Ui.list` の行）・表の `points` の名前。
  部品と点は流すコマで引き、画面に無ければその行で止まる。`drag` の行き先は押した後に引く（持ち上げた時にだけ出る部品へも運べる）。
  表の点の名前を役と同じにすると `flow check` が止める。
- 押すボタンは、`ui:名前`・表の点・`drag` の行は `mouse=` に書いた物だけ（書かなければ左）。`tap 120,80 mouse=right` は左右の両方。
- `drag` の既定の 0.3 秒は**払い**になることがある（高さ 720 で 280px なら約 930px/秒で、`Pointer` の払いの速さ 576px/秒を超える）。
  払いにしたくないときは `over` を長くする。
- 部品と表の点の `release` が直前の `hold` の対象と違うと、離した上で知らせ（`note …`）を出す。
- `drag` の `over` と `speed` はどちらか一方。
- `drag` は返事の番号を確かめない（置けない所へ落とすのを試せる）。曲がった道と 2 本指は書けない。遊んだ記録は `drag`・`move` を書かない。

**決めたこと:**
- 自動の待ち（`ready` を宣言したゲーム）があるので、手順に「押せるまで待つ行」を書かない。スパイクで home_to_board の 11 行が 5 行になった。
  `ready off` だけが待ちと返事の確かめを止める（記録はこれ。書いたフレームでそのまま押す）。`ready` を宣言していないゲームの `ready on` は check が止める。
- 返事を確かめるのは、押した物（キー・左ボタン）を**離したフレームの後**。点のタップを離した時にタップか払いかを決めるゲーム
  （サウンドノベルの読む画面）でも、`ready off` を書かずに待ちと確かめを両方使える。離したフレームはふつう次の手（`wait`・`until`・`release`）の 1 フレーム目で、
  押したフレームで返事が進んだ押し方のフレームの数と押す時刻は変わらない。押したフレームで返事が無かった押し方の後に、次の押し方（`tap`・`hold`・`drive`）か
  World を差し替える行（`start`・`rewind`・`reload`・`request`・`close`）が来たら、その前に離すフレームを 1 つ挟んで先に確かめる（次の押し方の返事と取り違えない）。
  `hold <対象>`（`release` まで）は `release` の行で離すまで確かめず、押したまま別の押し方や差し替えが来たら hold の行で失敗にする。
  最後の行が離す前の押し方で終わったら失敗にせず、`Outcome#notes` に知らせを 1 つ残す（`make flow` は `note …` の行で出す。動画・移行の比べ・リモートの `/flow` は出さない）。
  離した時に受けるゲームで押した直後に `expect` を書くと、離す前の World を見る（`wait 1f` を挟む）。
  離したフレームの次でも番号が進まないゲーム（入力を 1 フレーム遅れて処理する物）だけは、今も `ready off` で書く。
- `ready`・`fps` の設定は `run` で入れた先と元で 1 つを分け合う（後に書いた方が勝つ）。部品の flow（`run` で入れる側）を単独でも流すなら、
  親と同じ設定を自分にも書く。食い違いは `bin/fge flow check` が止める。
- 前のフレームで押していたキーをもう一度 tap するなら、間に離すフレームを 1 つ挟む（実機でも離さずに 2 回は押せない）。
- 1 フレームの経過秒はナノ秒に丸める（実機の経過秒もナノ秒から来る。丸めないと flow で流したフレームの記録が再生で合わない）。
- until と drive は `max` 必須。打ち切りは失敗で、行番号・フレーム・使った問いの今の値・`statusLine` を言う
  （スパイクで、今の動画 2 本が黙って途中までを返していたのが見つかった）。
- 語彙（役・問い・始まり・操作・設定・キー・ready と replies の宣言の有無）は、描き出しの jar を作った時（`bin/headless-run`）と
  `make flow` のたびに `e2e/vocab.json` へ書き出す（`bin/headless-run` は名前が `.vocab` で終わる入口を全部流す。flow はゲームの
  `E2e.vocab` = `Flow.Cli.writeVocabOf`。会話の手順など、ほかの語彙も同じ契機に乗れる）。近い名前の案は Flix の `Suggest`・Go の `go/internal/suggest`。
  `bin/fge flow check`（Go・JVM なし）がそれを読み、知らない名前に行番号と近い名前の案を付けて止める。語彙が src より古ければそう言う。
- 再生と手順の決定性は、系が純粋（`ef = {}`・乱数は World の種）なことに頼る。記録の再生は最初の指紋で食い違いを言う。
- リモートの `POST /step` の本文は flow の文法（`idle N` → `wait Nf`・`press K` → `tap K`・`hold K N` → `hold K Nf`）。
  `POST /flow`（本文か `?path=`）は新しく作った World から流して結果の表を返す（`?apply=1` で最後の World へ差し替える・`&halt=1` を足すと差し替えた上で止め、流した World の後ろ 1800 コマを止めた画面の履歴へ入れる）。ビルドせずに手順を回す口。
  ゲームのループの中で流すので 1 回 36,000 フレーム（60fps で 10 分）まで。
- リモートの `POST /perf?path=<flow>` は flow を決まった刻みで流した World の列を、実機の GL で 1 コマずつ塗って測り、ヒッチの記録と同じ判定で `hitch.md` を書く（`halt=1` で流した World の列と重いコマを止めた画面へ渡す・`make replay FLOW=<flow> [PERF=1]`。`/step` は塗らない。更新は前もって流し終えているので、測るのは塗る側だけ）。engine の `docs/performance.md` の 11 節。

### 歩き試し（walk・face・near）

一人称の 3D のゲームで「ここからあそこへ歩けるか」を、秒を逆算した `hold forward 4.2` の並び（推測航法）でなく場所の名前で書く。

```
start place at=stairs1_foot yaw=180   始まりはゲームの登録簿（場所から立たせる始まりはゲームが足す）
walk landing1_a                       向きを合わせて前へ歩く。着けば次の行
walk floor2_top max 20
expect near=floor2_top
face tv                               向きだけ（撮る前の画角）
```

- **表の `walker`**: `{ pose = w -> Flow.Pose, places = w -> Map[String, Flow.Place], forward = 前の役, turn = Flow.Turn.Keys(左の役, 右の役) }`。
  `Pose = { feet, facing, onFloor }`（facing は水平の前の向き。yaw の数の約束はゲームごとに違うので向きで渡す）・`Place = { at, radius }`。
  右 = +Z を向いて +X の方へ回る向き。歩かせるのは**ゲームの役のキー**なので、プレイヤーと同じ移動（当たり・段差・坂・重力）を通り、`walk` が通れば実機でも歩ける。
- **場所の出どころは `*.places.json` の Doc**。保存即反映の表に載せる。
- **着いた**: 水平の距離が radius 以内かつ高さの差が 1 m 以内。毎フレーム今の姿勢を読み直し、向きの差が 20° を超える間は前を離してその場で回る。
- **止まる**（その行で失敗）: 詰まった（前を押して 1 秒で 0.1 m も近づかない）・落ちた（床を離れて 1.5 秒か、始まりと行き先の低い方より 2 m 下）・
  真上か真下に来たが高さが違う・max（書かなければ 30 秒。`until` と違い必須にしない — 詰まりと落ちで先に止まる）。
  失敗の 1 行: `walk landing1_a: 詰まった（5.33 秒・残り 6.04 m・足元 (-14.48, 0.0, -2.76)・向きの差 0.74°）`。
  道は探さない。曲がる所は場所を 1 つ足して `walk` を 2 行にする（詰まった知らせが足す所を言う）。
- 着いた `walk` は `Outcome#notes` に `walk landing1_a 3.78 秒・道のり 5.42 m・上った高さ +1.68 m` を残す（`make flow` の `note` の行）。
- 歩き終えたら何も押していない（次の行へ押しっぱなしを持ち越さない）。`walk`・`face` の前は `tap` と同じく `ready` の自動の待ちを通り、返事の確かめはしない。
- 問い `near` = 足元が入っている場所のうち一番近い物の名前（無ければ `-`）。`fp`・`world` と同じく予約の名前。
- `bin/fge flow check` は場所の名前と `near=` の値を語彙（`e2e/vocab.json` の `walker`・`places`）で確かめ、walker を宣言していないゲームの `walk` を止める。
  walker を宣言したゲームで長さつきの `hold` が 3 行続くと `walk` を勧める `note` を出す（止めない）。
- 決定性: 歩かせ方は World だけから決まる純粋な計算。記録（`latest.flow`）は今まで通り生のフレームを書く（`walk` の行は記録に出ない）。
  `walk` を書かない flow は 1 フレームも変わらない。
- 動画: `bin/fge video e2e/<名前>.flow`（`make video FLOW=…`）が、`mark in_<名前>` ～ `mark out_<名前>` の区間だけを音付きの mp4（`debug/video/<名前>.mp4`）にする。ffmpeg が要る（無ければ撮る前に止まる）。
  - `mark in_<名前>@N`（N は 2 以上の整数）はその区間を N 倍速にし、音は無音。`out_` 側には書かない。`flow check` が `@x`・`@1`・片割れの `in_`/`out_` を撮る前に落とす。
  - `in_`/`out_` の組が 1 つも無い flow は全体を 1 区間にする（`mark title` のような場面名は組に数えない）。
  - 待ちは固定の `wait` でなく `until <式> max <秒>`。進みを見る問い（probe）が無ければ E2e に足す。倍速の区間に `until` の待ちを入れると見る時間が縮む。
  - 自前の絵の道（Pass を使う画面）は `VideoOut.flowTake` で受けて `writeFrames`（`writeFramesWithPasses`）へ。`walk` で書いた flow なら、撮ったコマはプレイヤーの移動で歩いた World そのもの。
  - 3D の後がけ（PostStack）は、GPU で撮る時だけ動画にも乗る（`TapeSpec#scene = None`）。`--cpu`・GPU が使えない時・`FGE_VIDEO_PAINT=frames:` では 1 行知らせて外す。古い FlowVideo は `scene = None` にすると乗る。
  `walk` が詰まれば動画を書かずにその行の 1 行で止まる。
- 向きを look（マウスの動き）で変えるゲーム（`Turn.Look`（予定））と、詰まった理由（段差の高さ・坂の角）を言う口はまだ無い。

## 4 記録

DEBUG の起動は、起動から全部のフレームを `debug/flow-record/latest.flow`（前の回は `previous.flow`）に flow の文法で書く
（`FLOW_RECORD=0` で止める・`FLOW_RECORD=<パス>` で置き場所）。F8 のチケットには、その時点までの写し `record.flow` が入る。

```
# recorded 2026-10-19T12:00:00Z（App の記録・起動から全部のフレーム）
ready off
start title save=@saves/slot1.json +assets/rules.json=b64:eyJ… +saves/slot1.json=b64:eyJ…   始まり（読んだファイルの中身つき）
wait 37f ns=16612345,16701234,…              同じ入力が続くフレームは 1 行（実際の dt はナノ秒で全部残す）
tap Z at=120.0,80.0 ns=16666667              最初のフレームはマウスの位置も
wait 1f look=3.5,-1.0 ns=…                   マウスの動いた量（App.withMouseCapture のキャプチャ中は位置が止まるので、位置の差から出ない時だけ）
wait 3f mouse=right ns=…                     右と中のボタンを押している（左だけなら mouse。Frame#mouseButtons に入る・左右同時は mouse=left,right）
hold Down ns=… / release Down ns=…
wait 1f keys=Left,Z new=Z ns=…               押している物の丸ごと・押した瞬間が差分から出ない時だけ new=
wait 30f focus=0 ns=…                        窓のフォーカス（Frame#windowFocused）は変わったフレームにだけ focus=0|1
wait 2f pad lstick=0.5,-0.25 rstick=0.0,1.0   スティックの倒し方（Frame#leftStick・rightStick。長さ 0..1・上が +y・小数 4 桁）は (0, 0) でないコマにだけ書く（書かなければ (0, 0)）
wait 5f pad padkind=steam ns=…               パッドの機種（Frame#padKind）は pad から出せない時だけ padkind=generic|steam|unknown（書いた後は続く）
expect fp=1a2b3c4d                           60 フレームごとの指紋（App.withFingerprint）。再生で最初の食い違いの行を指す。閉じる時にも 1 つ
# fp phase=Playing|lines=3|…                 指紋の元の文字
expect world=0123456789abcdef                閉じる時の World 全体の要約（WorldHash。どのゲームにもある）
# world .world.clockBase 553370aaaeefa8d6    要約の部分ごとの字（食い違った時に再生の FAIL の下の行と並べる）
reload assets/rules.json +assets/rules.json=b64:…   保存で読み直した（F1 は reload key）
request /cheat q=b64:…                       onRequest のルートが World を変えた
close                                        窓の閉じるボタン（withCloseRequest）
rewind 30                                    F8 の巻き戻しから再開した
# ext 1200                                   それでも説明の付かない外からの変化（指紋が前のフレームの後と違う）
```

**決めたこと:**
- World は書き出さない。再生は「始まり + 読んだファイルの中身 + 全部のフレーム」から作り直す（World の直列化を各ゲームに書かせない）。
- 読んだファイルは `Fs.FileRead`（read・readLines。readBytes は拾わない）をハンドラで包んで拾う（`Flow.Record.captureReads`）（新しく作った World の読み直し・監視の読み直し・F1・
  `onRequest`）。再生は同じ中身を返すハンドラで流す。始まりの `@パス` の引数はそのまま書き、読んだ中身は `+パス=b64:…` で同じ行に載せる。
- 押した瞬間・クリック・マウスの動きは、記録した前のフレームとの差分から出ない時（F8 で止めていた間に押した・離した）だけ `new=`・`click`・`moved` で残す（右と中のボタンが絡むクリックは `click=right` のようにクリックしたボタンの丸ごと・無ければ `click=-`）。
- 指紋の欄はゲームが選ぶ（`withFingerprint(w -> 文字)`）。Doc の中身や絵のアトラスは入れない（4 万フレームで遅くなる）。
- F8 のチケットの写しの末尾は `rewind <表示中までの戻り>` と `mark ticket`（再生するとチケットの瞬間に着く）。
- `frame#diagnostics`（前のコマを描いた時間）は記録しない。再生では None なので、系で読んで World を変えない（lint-forbid の frame-diagnostics-in-system）。
- World 全体の要約（`expect world=`）は World の中身を丸ごと辿る SHA-256（record は欄の名前の順・Lazy の中身と JDK の物は見ない）。
  ゲームは何も足さなくてよい。App を組む時に Main だけが読む外の値（起動した時刻など）は記録に残らないので、
  その欄だけ `App.withWorldSummaryMask` で決まった値へ置き換える（手本は templates/sound-novel-starter の Game.app）。

ゲームを新しいテンプレートへ移す前と後で同じ flow を流し、記録（tape.json と書き出したコマ）を突き合わせる道具は `bin/fge migrate`（[migrate-diff.md](migrate-diff.md)）。

### 決定性の門（make determinism）

記録の再生が「実機と同じ World になる」ことを確かめる（`make determinism TARGETS="<フォルダ>:<台本>"`・`bin/determinism.sh`・engine の作業場で。先に `make sync-engine-full`）。

1. ゲームを隠しウィンドウ（`FLIX_GE_HIDDEN=1`）の DEBUG で起こし、台本（`FLIX_GE_INPUT_SCRIPT=<flow>`）を流す。
   台本は `Platform.Input`（キー・マウス・パッド・フォーカス）の handler を 1 枚重ねて実機の入力の代わりに答え、`Platform.FrameClock` を数えてコマを区切る
   （ループは 1 周に 1 回、入力の前に `getDeltaTime` を呼ぶ）。dt は実時間のまま。流し終えた周で App は自分で閉じ、記録の最後に `expect world=` を書く。
2. 書いた記録を画面なしで再生し（`E2e.play`）、全部の `expect`（60 コマごとの指紋と World 全体の要約）が立てば一致。
3. 再生の仕方は `bin/determinism.sh` の `replays` の行ごとに別の JVM で流す（並列の度合いを変えた行は `Par` が入った後に 1 行足す）。

台本に書けるのは World を読まない手だけ（tap・hold・release・wait とキー・点の的、付け足し）。役の名前・start・until・expect は書けない。
**拾う物**: 実機のループが記録に無い形で World を変えた所（記録し忘れた読み直し・request・F8・固定刻みの持ち越し・窓の閉じる要求・記録に無い Frame の欄・App を組む時の外の値）。
**拾わない物**: App を組む時の外の値から作った値（例: sound-novel のセーブの枠の日時は起動した時刻から作るので、セーブした回の記録は `expect world=` で食い違う）。
記録は frameOf を通した後の Frame なので、frameOf と押した瞬間の検出の誤り（App の純粋な関数のテスト）・GLFW のキーの読み替え（LwjglInput のテスト）。
画面なしで同じ flow を 2 回流して同じになる軽い方は engine_world のテスト（TestDeterminism）が見る。GL の絵の側は `make gl-capture-check`（`FLIX_GE_FIXED_DT` で 2 回撮ってバイトで比べる）。
起動の時に読むセーブ（`saves/`）は App を組む外の値なので、門は記録と再生の間だけ外して戻す。

今はやらない事: 既定の対象は持たない（リポジトリの外のゲームは、その版の engine に追随した後に `TARGETS` で渡して流す）。
リリースの門にも入れない。再生の最後の World を CPU で描いた絵の hash は控えない
（View は World から純粋に作るので、World 全体の要約が同じなら絵も同じ）。並列の度合いを変えた再生の行は `Par` が入った後に足す。

### セーブの読み直しの門（saveload・Flow.Table の saveRoundTrip）

「途中でセーブして読み直しても、その後が変わらない」ことを flow で確かめる。止めたいのは 2 種類の不具合:
書く時に値を何も知らせずに落とす（耕しただけの空の畑がセーブに出ない）と、自分で書いたキーを読む時に知らない物と見なす
（チュートリアルを済ませたフラグが読めず、読み直すとまた出る）。ゲームに欄の一覧は書かせない。

ゲームが足すのは flow の表（`App.withFlow`）の欄 1 つだけ。書く関数は実機の `addOutput` と同じ物、読む関数は「起動して続きから始める」のと同じ物を渡す:

```flix
{ roles = …, probes = …,
  saveRoundTrip = Some({ save = w -> saveOf(w) |> Option.map(Saves.toText),
                         load = (text, fresh) -> Saves.fromText(text) |> Result.map(s -> continueFrom(s, fresh)),
                         unsaved = "saved" :: Nil })
  | Flow.emptyTable() }
```

- `save` は今の World のセーブの字（書かない場面は `None`）。
- `load` の 2 つ目は起動したての World（`App.freshWorld`）。そこから取るのは Doc と描く元だけで、遊びの値は字から読む
  （走っている World を渡すと、字を読み落とした値が World からすり抜けて緑になる）。返すのは「つづきから」を選んで動けるようになった所。
  暗転などの待ちを挟むゲームは、待ちを済ませた World を返す（読み直さない流れには待ちのフレームが無い）。
- `unsaved` はわざとセーブに書かない値の問いの名前（セーブの回数・遊んだ時間など）。読み直すと変わるので比べない。
  セーブに書いている値は挙げない（挙げると読み落としが見えなくなる）。probes に無い名前を挙げると止める（問いの名前を変えた後の古い名前）。
  ok の行には、比べなかった問いと 2 本で分かれたか（`saved（分かれた: 1.0 → 0.0）`）を毎回出す。

flow には読み直す所に `saveload` の 1 行を書く。`make flow` はその flow を 2 本流す（`saveload` の無い flow は今までどおり 1 本）:

1. 読み直さない流れ（`saveload` の行はフレームを使わず World も替えない）
2. 読み直した流れ（`saveload` の行で `save` → `load` した World に差し替え、残りを同じ入力で流す）

赤になるのは次のどれか（上から順に言う）:

| 何を見るか | 拾う物 | FAIL の行 |
|---|---|---|
| 読み直してすぐ書いたセーブが元と同じか（`saveload` の行で） | 読む時に落とし、書く時にも World から作り直すキー | `file:行: saveload で読み直した流れが止まった` |
| 読み直した流れの `expect`・`until` | 読み直した後に遊びが変わり、手順の確かめが外れた（そこまでに問いが分かれていれば、その行も出す） | `file:行: saveload で読み直した流れが止まった` |
| 問いの値（`App.withFlow` の probes。`unsaved` と指紋は除く）を毎フレーム並べる | 読み直した直後から遊びに影響する値が分かれた（最初に分かれたフレームと問い） | `問いの値が分かれた` |
| フレームの数 | `until` などの待ちの長さが変わった | `フレームの数が違う` |
| 最後のセーブの字 | その後の遊びで違いがセーブまで届いた（違うキーの道） | `最後のセーブが違う` |

**決めたこと:**
- World 全体（`expect world=`）も指紋（`fp`）も比べない。読み直すと 0 に戻るアニメの時計・カメラ・向き・入力の層・読んだセーブの写しなど、
  セーブに出ない欄が必ず違う。比べるのはゲームが flow のために選んだ問いと、セーブの字だけ。
- 問いを比べるのは、読んだ値を遊びがまだ使っていなくても拾うため。最後のセーブだけだと、知らないキーを残して書き戻すゲームでは
  落としたフラグもセーブに残り、読み直した後にそれを使う手順が無いと緑になる。
- `saveload` の行は返事の確かめ（`settleBefore`）の上では World を差し替える行と同じに扱い、読み直すかによらず返事待ちと履歴を切る（`start` と同じ）。
  2 本のフレームはずれない。押しっぱなしの物（`hold` の `release` 前）がある所の `saveload` は止める。
- 持ち越し（固定刻み）は読み直しで替えない。替えると読み直さない流れと刻みがずれる。
- `saveload` は 1 本に何行書いてもよい（行ごとに読み直す）。`run` で入れた flow の行も同じ。`rewind` は `saveload` より前へは戻れない（2 本とも止まる）。
- 読み直すのは `make flow`（`Flow.SaveLoad`）だけ。動画・リモートの `/flow`・`/step`・`/perf` は `saveload` の行で World を替えずに流す。
- `reload`（記録が書く Doc の読み直し）とは別の語。`reload` は Doc を、`saveload` はセーブを読み直す。

**弱み**:
- 一時的な状態（開いているウィンドウ・会話の途中・向き・アニメの途中）はセーブに出ないので、その最中に `saveload` を書くと、
  読み直した流れはウィンドウが閉じた所から始まり、手順の確かめか問いが外れる。`saveload` はウィンドウを閉じ、会話も無い、
  動き出す前の所に書く（実機でもセーブはそういう所で書く）。向き（セーブに無い）は直後に歩いて決め直す。
- 問いに出ず、セーブの字にも差が出ない落とし物は緑のまま（読み直した後の手順がそれを使わない限り見えない）。遊びに影響する値は probes に出す。
- わざとセーブしない値（乱数の種・丸めて書く時計・セーブの回数）が問いにあると分かれて赤になる。`unsaved` に挙げる。乱数の種のように後の遊びまで変える値は、
  `saveload` の後の手順がそれに頼らない形にする。
- 「つづきから」で暗転などの待ちを挟むゲームは、`load` が待ちを済ませた World を返さないと `ready` の待ちや `until` のフレーム数がずれて赤になる。
- 読み直す流れは頭で起動したての World（`App.freshWorld`）を作るので、Doc をディスクから読み直す。flow を流している間に Doc を書き換えると、
  2 本で Doc が食い違うことがある（保存しながら `make flow` を回さない）。
- `saveload` を持つ flow は 2 回流すので、その flow の時間は 2 倍。

### 描き出しの場面から実機で開く（App.withShots・SHOT）

描き出しの場面（`make render SHOT=` と `make render-all` が描く 1 枚）を組む関数は、ゲームの `<ゲーム>/src/Shots.flix`（描き出しの物を引かない純粋なモジュール）に置き、
`App.withShots(Resources.shotsOf(Shots.names(), Shots.worldOf))` で始まりとして繋ぐ（命令口の `GET /shots` が一覧を返す）。引く名前は `shot:<場面>`（`START=shot:quit`・flow の `start shot:quit`）。描き出しと実機が同じ関数で World を組む。
`SHOT=<場面> make run` は DEBUG の起動でその World から開き、F8 で止めた状態で窓が出る（F8 で動き出す）。配る版の起動（DEBUG でない）では開かない。
描き出しは 1 枚ごとに `<置き場>/<場面>.json`（見る 1 枚は `debug/`・比べる全場面は `build/shots/`。`App.Headless.writeShotRecord`: 始まり・引数・flow・コマ数・指紋・engine の版）を書く。

### 実機の dt を固定する（FLIX_GE_FIXED_DT）

実機（LwjglLayer）の dt は実時間なので、同じ起動でも 2 コマ目から World の進み方が撮るたびに変わる。
`FLIX_GE_FIXED_DT=<秒>`（`0.016` や `1/60`）を置いて起動すると、毎コマの dt がその値になる（`maxDeltaTime` で切るのは実時間と同じ）。
置いていなければ何も変わらない。読めない値は実時間のまま続け、stderr に 1 行出す。置いた時も起動時に 1 行出す（残し忘れると、遅い機械で遊びがゆっくりになるため）。

- 撮り比べ: `FLIX_GE_HIDDEN=1 FLIX_GE_FRAME_SHOT=<フォルダ> START=<場面>` と組み、同じ場面を 2 回撮ってバイトで比べる。
  engine ではテンプレの場面と bench/scene3d を `make gl-capture-check` が撮り比べる（docs/backend-parity.md）。
- 揃わない物: マウスの位置は実のカーソルを読む（隠しウィンドウでもカーソルが窓の上に来れば変わる）。窓のフォーカス・パッドも実機の値。
  前のコマの診断（`frame#diagnostics`・実時間の計測）も実機の値（`App.withDiagnostics` を繋いだゲームだけ）。
  読み込みの長さは揃わないが、起動画面の間は App のループが回らない（最初のコマの dt も固定の値）ので絵には出ない。音は絵に入らない（`FLIX_GE_MUTE=1` で消す）。
- 読むのは実機の窓（LwjglLayer）だけ。画面なしの GL（`GlOffscreen`）は前から 1/60 固定、flow の再生は記録の dt を使う。

## やらない事

- 手順に条件分岐・繰り返し・変数を足さない（Maestro の flow と同じく、分岐は呼ぶ側の別の flow）。
- World の直列化（スナップショットからの再開）は作らない。始まりの登録簿と記録の再生で足りる。
- 画面の比べ（スクリーンショットの差分）は手順に入れない。絵は今までどおり描き出しと `make compare`。

## 確かめた数（0.47.0 の本実装）

| 測った物 | 結果 |
|---|---|
| tetris の `e2e/clear_four.flow`（12 手・377 フレーム） | `make flow` で 6.8 秒（jar を作り直さない回。Flix を組み直さない） |
| novel の `e2e/doubt_dealer.flow`（9 手・750 フレーム） | 9 秒 |
| `bin/fge flow check`（JVM なし） | 書き間違い 13 行を行番号と近い名前の案つきで全部（`testdata/lint/flow-check`。Flix の読み手も同じ文面） |
| tetris を DEBUG で起動した記録（実時間・/step・/resume・/start・保存の読み直しを混ぜた 214,800 フレーム） | 再生で指紋 3,785 個がすべて一致 |
