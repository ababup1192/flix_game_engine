# コードレビュー: live エディタ連携・novel-stage（2026-12-10）

対象
- flix_game_engine: `473629649` `7dea267ab` `392c832f2` `37dca3434` `dbb8b84cb` `20cc26b40`（＋現行の `plugins/novel-stage/src/Plugin/NovelStage.flix`）
- flix-game-live-editor: `94517de`〜`aac93e9`（v0.1.0）
- flix-novel-editor: `f887029` `e584625`（v0.1.0）

観点: ① Flix の思想に沿っているか ② コンパイラ性能 ③ 実行時性能 ④ これからのプラグイン拡張に耐えるか

重要度: **高** = 直す前に次の機能を積まない方がよい / **中** = 次の拡張の前に直す / **低** = ついでに直す

---

## 0. まとめ（先に読む所）

| # | 重要度 | どこ | 一言 |
|---|---|---|---|
| 1 | 高 | `NovelStage.toJson` / `fromJson` | **Closed のセーブで Yarn 変数が全部消える**（会話の合間にセーブするとフラグが飛ぶ） |
| 2 | 高 | `Replay.inputAt` / `step` | 再生 1 フレームごとに入力列を `List.reverse` → **再生全体で二乗**（3600 フレームで約 1300 万の cons） |
| 3 | 高 | `go/cmd_live.go` の POST 系 | **Origin / Host の検査が無い**。他サイトのページから `assets/game.json`・flows・ai-memos を書き換えられる（text/plain の単純リクエストなので preflight が走らない） |
| 4 | 高（拡張） | `Stage.Active` の 6 個の位置引数 | 7 個目のプラグイン（Live2D の立ち絵・ボイスなど）を足すと、Stage を match している全部の所が壊れる。record を enum で包む形にして、外からは case を見せない |
| 5 | 高（拡張） | `OnCommand[ext]` が 1 本だけ | 拡張プラグインを 2 つ以上つなげない。標準コマンドを差し替えられない。line・chose のフックが無い（ボイス・口パクが作れない）。rollback と fromJson では ext が流し直されない |
| 6 | 中 | `Config`・`FrameView`・`LiveAccess` の型エイリアス | 中に入れ子の Config（Map・Set を含む）を持つ大きな record。`cfg: Config` を取る全部の def で型の木が展開される（`docs/flix-conventions.md`「大きな record は enum で包む」に当たる） |
| 7 | 中 | Go サーバの novel 専用の分岐 | `kind == "novel"` の if・yarn 専用の数え方が汎用ファイルに混ざっている。`liveModule` の登録表にする |
| 7b | 高 | live-editor の 140ms ポーリング | 前の応答を待たずに要求を積み、返るたびにタイムラインの DOM を全部作り直す |
| 7c | 高（拡張） | live-editor の schema 自動フォーム | list・record・catalog・color・bool を正しく扱えない。Breakout 専用の決め打ちが残っている |
| 7d | 高 | novel-editor `/vars` | 変数名をエンコードせずにゲームへの要求に入れている |
| 8 | 中 | エラーを黙って捨てる所 | `applyCommand` の `Err(_) =>`・`fromJson: Option`・`parseFlowRuns`・Go の `os.WriteFile` の失敗を無視して `{"ok":true}` を返す所 |

良い所（残す）
- NovelStage は純粋な関数だけでできていて、effect を持たない。`Option[FrameView]` で「Closed の時は描く物が無い」を型で表している。旧版の `pendingSfx` のような副作用キューと演出値（flash・trauma）を外へ出したのは正しい方向。
- `LiveDebug.withMemoryFile` は `Fs.FileRead` のハンドラで「1 ファイルだけメモリから読む」を実現している。Flix の effect の使い方の見本になる。
- `Replay.Spec` の `step` が純粋な関数型なので、決定論が型で保証されている。
- `App.addStart`・`App.appendStatusLine` で、既存の設定を壊さずに後から足せる。プラグイン向けの口として形が良い。

---

## 1. Flix の思想に沿っているか

### 1-1. 【高】Closed のセーブで Yarn 変数が消える（NovelStage.flix:416-422, 454-455）
`toJson` の `Closed` は `read`（既読）しか書かず、`fromJson` は `Stage.Closed(YarnStorage.empty(), …)` で戻す。Active は `mark` の中の `Bookmark.storage` で変数が残るが、Closed には変数の入れ物が無い。
- 直し方: Closed にも `"storage"` を書き、読む。テスト `testToJsonAndFromJsonRoundtrip` は Active しか見ていないので、Closed で変数が残るテストを足す。
- ついでに `kind` が無い時は `"active"` 扱い（:450-453）になっている。壊れた入力を黙って Active として読むので、`Err` にする。

### 1-2. 【中】String で持っている「値が決まっている物」（`.claude/rules/flix.md`）
- `Replay.setMode(…, modeName: String, …)`（Replay.flix:159）: `"pause"` `"play"` `"punchin"` などを String で分岐している。`enum ModeCommand` にして、HTTP の引数を読む所で 1 回だけ変える。今は打ち間違いが `case _ => st` で黙って捨てられる。
- `LiveDebug.objectsJson` の `h#kind == "shader"` / `"box"`（LiveDebug.flix:9）: `Annotate.Hit.kind` が String。enum にする。
- `NovelStage.applyCommand` の `match cmd#name { case "bg" … }`: Yarn のコマンド名は外から来る自由な集合なので String で受けるのは良い。ただし標準コマンドは `enum StdCommand` に 1 回だけ変えて、spec の組み立て（`Plugin.Backdrop.bgSpec("", Nil)` などを毎回作り直している）も 1 回にする。5-2 の登録表と一緒に直すとよい。
- Stage の JSON の `kind`（:450）も String の比較。

### 1-3. 【中】位置引数 6 個の case（NovelStage.flix:47-57）
`Stage.Active(conv, bl, auto, port, bg, page)` を、toggleAuto・toggleSkip・moveCursor など 10 か所で 6 個並べて分解・組み立て直している。並び順を取り違えても、型が同じ所（今は無いが、増えた時）では型検査で止まらない。
- `docs/flix-conventions.md` の形（中身は `Rec`、公開の型は 1 case の enum）に合わせて `case Active(ActiveRec)` にする。`RunBox` とほぼ同じ形なので、`toBox` / `fromBox` の大半も消せる。
- 4-1 の「外から case を見せない」と合わせて直す。

### 1-4. 【中】エラーを黙って捨てる（`.claude/rules/error-handling.md`）
- `applyCommand` の各 `case Err(_) => (box, Wants.Nothing)`: `<<bg 存在しない名前>>` のような台本の打ち間違いが無言で消える。`Log.warnThen` で 1 行言う（Silent で流し直す時は言わない）。live エディタでは、ここで出た警告が一番役に立つ所。
- `fromJson: Option[Stage[c]]` → `Result[JsonError, Stage[c]]` にする。ゲームが呼ぶ口として `fromJsonOr` を上に足す。
- `Replay.parseFlowRuns`（Replay.flix:257-274）: 数字が読めない所は 0、600 フレームを超える区間は 600 に、どちらも黙って変えている。flow を作り直した時に入力がずれても気づけない。
- `Replay.maxRecordFrames() = 3600`（:55）: 60 秒を超えると記録が黙って止まる。上限に当たったことを statusLine に出す。

### 1-5. 【中】演出値の決め打ちが残っている（NovelStage.flix:546, 551, 554）
コミット `20cc26b40` は「演出値のハードコードを排除」と書いているが、次の値が残っている。
- `window` のフェード 0.2 秒と `Mode.Adv`
- `beat` の既定 0.5 秒、`hold` の既定 2.0 秒

`Config` に `windowFade`・`beatDefault`・`holdDefault` として出す。

### 1-6. 【低】コメント
ファイルの頭（:2-4）の「Row Polymorphism の拡散と副作用キューを排除している」は、旧実装との違い（由来）の説明になっている。決まりでは由来はコミットログに書く。「何を持ち、何を持たないか」だけを残す。

---

## 2. コンパイラ性能

### 2-1. 【中】大きな型エイリアスを全部の def の引数に流している
- `NovelStage.Config` の中には `Portraits.Config`（Map[String, Entry]・Map[String, Slot]・Highlight など）、`Backdrop.Config`（Set など）、`MessagePage.Config` が入っている。展開すると大きな record になり、`cfg: Config` を取る 15 個ほどの pub def と、`LiveAccess`（`configOf = w -> Config`）を通してゲームの World 側まで展開される。
- 下の 6 プラグインの `State` もすべて record のエイリアス。`Stage` enum の中で展開は止まるが、`RunBox`（7 個の大きな record）を通る内部の def と、`FrameView` / `PageView` は展開されたまま。
- 直し方: `Config` を 1 case の enum で包む（`Config.Config(ConfigRec)`、読むのは `rec`）。`FrameView` も同じ形にする。まず `bin/fge record-wrap` を plugins/ に流して大きさを測る（今は plugins が `bin/fge refactor` の索引に入っていないので、測れていない可能性が高い）。

### 2-2. 【中】引数 6〜9 個の組が全部の API で繰り返されている
`(program, now, cfg, fits, onCmd, st, ext)` が `openWith` `openAtWith` `tickWith` `advanceWith` `pickOptionWith` に並び、さらに `With` 無しの版が 5 つある（同じ口が 2 倍）。
- `Driver[c, ext]`（program・cfg・fits・onCmd をまとめた enum）を 1 回作って渡す形にすると、次のことが良くなる。
  - 型推論の仕事が減る。
  - 引数を 1 つ足しても、ゲームの呼ぶ所が壊れない。
  - `With` の有無で口を倍にしなくて済む（`Driver` 側に `ignoreCommand` を入れた既定を用意する）。

### 2-3. 【低】inliner の 64KB 回避の `depth` 再帰（LiveDebug.flix:71, RemoteDebug の remoteDoc / remoteScrub）
WhyNot のコメントは付いていて、今の回避として妥当。ただし原因は `RemoteDebug` の route の分岐 1 つが大きすぎること。route が増えるたびに同じ回避が増えていく。`(path, handler)` の表を引く形にすれば、1 つの関数の大きさが route の数に比例しなくなる。

---

## 3. 実行時性能

### 3-1. 【高】Replay の再生が二乗（Replay.flix:75-79, 209-227）
`inputAt(frame, revInputs)` は呼ぶたびに `List.reverse(revInputs)` してから `List.drop(frame)` する。Replay の再生とループ再生では、これが毎フレーム呼ばれる。3600 フレームを再生すると約 1300 万の cons を作り、GC が走る。
- 直し方: 記録が終わった時点で `Vector[Int32]`（正順）を 1 回作って添字で引く。または再生中は「残りの入力の正順 List」を State に持ち、1 つずつ剥がす。
- `lengthOf` も `List.length`（O(N)）で、`statusLine` から毎フレーム呼ばれる。長さを欄に持つ。

### 3-2. 【中】scrub のたびに 0 フレーム目から全部流し直す（Replay.flix:108-131）
`seekTo` は毎回 `spec#init` から `targetFrame` まで `step` を流す。UI のスライダーを引きずると、要求 1 回ごとに最大 3600 step が走る。
- 直し方: K フレーム（例 120）ごとに World の snapshot を持ち、一番近い所から流す。記録の時に溜めればよい。

### 3-3. 【中】`eventsSummary` が古い方の 80 件を返している（Replay.flix:288-293）
`events` は新しい順に積まれている。そこで `List.reverse |> List.take(80)` をすると、**一番古い 80 件**になる。live エディタのイベント帯で見たいのは直近の物のはず（性能というより不具合）。

### 3-4. 【中】`view=objects` は要求のたびに View 全体を組み直す（RemoteDebug.objectsText）
`App.Internal.Paint.sceneItems` を毎回呼ぶので、UI のポーリングの頻度がそのまま View の 2 回目の実行になる（UI 担当の節を参照）。
- 直し方: 直前のフレームで描いた items をキャッシュし、同じフレームの要求には同じ結果を返す。

### 3-5. 【低〜中】診断が有効な時は、debug でなくても履歴を積む（Runner.flix の nextOf）
`flags#canDebug or Option.nonEmpty(done#diag)` に変わったので、telemetry を集めている本番寄りのビルドでも、World を `historyLimit` 個まで抱える。World が大きいゲームでは常駐のメモリが増える。意図した変更なら、コメントに WhyNot を書く。

### 3-6. 【低】NovelStage の毎フレームの割り当て
`tickWith` は毎フレーム `hooksOf`（クロージャ 5 個の record）・`autoCfg`・`RunBox` を作る。今の規模では問題にならない。2-2 の `Driver` に hooks を入れておけば、作るのは 1 回で済む。

### 3-7. 【低】`objectsJson` の手書き JSON
エスケープしているのは `\\` `"` `\n` だけ。名前に Tab や `\r` などの制御文字が入ると、不正な JSON を返す。`JsonCodec` で組む。

---

## 4. プラグイン拡張への耐性

### 4-1. 【高】Stage の形を外へ見せている
`pub enum Stage` の case が公開されているので、ゲームが `match` できる。立ち絵を Live2D に替える（作業ツリーで進んでいる `plugins/live2d`）、ボイス、カメラなどのスロットを足すと、enum の形が変わり、外の match が全部壊れる。
- `docs/engine-dev.md` 4 の形にする: 非 pub の enum と `pub type alias`。外からは `isActive` / `storageOf` / `viewModel` などの関数だけを通す。

### 4-2. 【高】拡張コマンドの口が 1 本・合成できない
- `OnCommand[ext]` は 1 つしか渡せない。「音のプラグイン」と「画面揺れのプラグイン」を両方つなぐには、ゲームが自分で振り分けを書くしかない。
- 標準コマンド（bg / show …）は `case _ =>` より前で決まるので、ゲームやプラグインが差し替えたり、止めたりできない（例: Live2D プラグインが `show` を受けたい場合）。
- 直し方の案: `CommandTable[ext] = Map[String, Handler[ext]]` にして、標準コマンドも表の 1 行として登録する。`NovelStage.withCommand(name, handler)` で足したり上書きしたりし、`ext` を 2 つ合成するコンビネータ（`both(h1, h2)`。ext を組にする）を用意する。

### 4-3. 【高】line・chose のフックが ext に無い
ext が受け取れるのはコマンドだけ。ボイスの再生、口パク、テキストの効果音、実績のように「台詞が出た時」に動くプラグインが書けない。`OnLine[ext]`・`OnChose[ext]` を足す（4-2 の表と同じ `Driver` に入れる）。

### 4-4. 【中】rollback・fromJson で ext が流し直されない（NovelStage.flix:314, 463）
どちらも `ignoreCommand` で流し直しているので、ゲームの ext（BGM・環境音・画面効果）は巻き戻した先の状態にならない。`rollbackWith` / `fromJsonWith` を足す。こうすると Replay.Silent で「状態だけ合わせる」という Conversation の設計が ext まで届く。

### 4-5. 【中】会話を開くたびに背景・立ち絵が消える（toBox の Closed の枝）
Closed → Active で Portraits・Backdrop・Page を `empty()` から作る。会話を分けて書く台本では、前の会話の背景が次の会話の頭で消える。Closed に「残すスロット」を持たせるか、Config で選べるようにする。

### 4-6. 【中】attachLive の名前が固定（NovelStage.flix:395-411）
- `"/dialogue"`・`"/vars"`・start の `"talk"` が決め打ちになっている。ほかのプラグイン（例えば RPG の会話）が同じ `/vars` を登録すると、先に登録した方が選ばれて、後の方は黙って無視される（`App.onRequest` の説明のとおり）。
- `addStart` も同じ名前なら黙って差し替える。
- 直し方: 名前を引数で受けるか `plugin名/…` にそろえる。`onRequest` で同じパスを 2 回登録したら `Log.warn` する。

### 4-7. 【中】statusLine が空白区切りの文字列
`appendStatusLine` で足していく `line=… vars=…` は、キーが重なっても気づけない（2 つのプラグインが `vars=` を書くなど）。`App.addStatusField(key, f)` のように、キーで登録する口にすると重なりを検出できる。Go 側も、文字列を切り分ける作業が要らなくなる。

### 4-8. 【中】live のイベント帯が効果音だけ
`Annotate.State.events` に積めるのは `traced#sounds` だけ。プラグインが自分のイベント（台詞の行・選択・戦闘の当たり）を流す口が無い。`App.emitLiveEvent(name)` のような汎用の口を 1 本作り、効果音もその上に載せる。

### 4-9. 【中】POST /doc の二重の意味（RemoteDebug.remoteDoc）
「ゲームが `/doc` を登録していて、かつ body が空なら、ゲームの方へ渡す」という規則は外から読めない。engine の予約パスとして `/doc` を固定し、ゲームの登録は弾いて警告する方が、プラグインが増えても読み違えない。

---

## 5. Go サーバ（`go/cmd_live.go`・`go/cmd_live_novel.go`・`go/internal/docshape`）

サブエージェントで読み、最も重い 1 件（5-1）は自分でも確かめた。`go vet` は通っている。

### 5-1. 【高】書き込み系の API に Origin / Host の検査が無い（cmd_live.go:715-741, 743-766, 555-596）
`/api/doc` の POST は `io.ReadAll` して JSON として読めれば `os.WriteFile` する。Origin・Host・Content-Type のどれも見ていない（確認済み）。ブラウザで開いた別サイトのページから `fetch("http://127.0.0.1:<port>/api/doc", {method:"POST", mode:"no-cors", body:"{…}"})` を送ると、`assets/game.json` が書き換わる。DNS rebinding も防げない。
- 直し方: ミドルウェアで `Host` が `127.0.0.1:<port>` か `localhost:<port>` であることを確かめる。書き込み系は Origin が同じオリジンの時だけ通し、`Content-Type: application/json` を必須にする。`http.MaxBytesReader` で大きさの上限を付ける。novel の `PUT /api/yarn` にも同じ物を付ける。

### 5-2. 【中】汎用サーバの中に novel 専用の分岐（cmd_live.go:241-245, 317-319, 618-669）
- `kind == "novel"` で handler を分けている。`countYarnInboxMemos`、`normalizeAiMemos` が `file` の有無で yarn と決めつける所、`detectLiveProject` が `assets/talk/*.yarn` を探す所がある。
- `--kind` を検査していないので、`--kind foo` が通る。
- 直し方: `liveModule` interface（`Kind()`・`Mount(mux, ctx)`）と登録表を作り、novel は自分の `init()` で登録する。`project.json` の `editor.live.kind`、plugin.json の `live` 宣言（kind・routes・memo の kind）から引く。静的配信と ai-memos を共通の土台に寄せる。

### 5-3. 【中】`fge yarn build` をタイムアウト無しで同期起動（cmd_live_novel.go:401-424）
`PUT /api/yarn` のたびにプロセスを起動し、待ち時間に上限が無い。PUT が並ぶと `dialogue.json` に同時に書く。`/api/graph` も毎回プロセスを起動する。
- 直し方: `exec.CommandContext` にタイムアウトを付ける。build 用の Mutex と debounce を足す。graph は mtime をキーにキャッシュする。

### 5-4. 【中】再読込のフラグが 1 つのタブで消費される（cmd_live_novel.go:88-94, 125-128）
`dirtyEditors` は実質 `"*"` のキー 1 つで、最初に `/api/play` を呼んだタブが消してしまう。エディタを 2 つ開くと、2 つ目は再読込されない。
- 直し方: build の世代番号と、タブごとの「最後に見た世代」を持つ。

### 5-5. 【中】毎リクエストでファイルを全部読み直す（cmd_live_novel.go:42-56, 148-223, 363-399）
- `/api/vocab` は yarn の一覧作りを 4 回、全文の読み込みを 2 回する。
- `/api/ai-memo-counts` は全 yarn の全文を読み、inbox もパースする。
- 直し方: `path → (mtime, size) → パース結果` のキャッシュを 1 つ置き、ETag に対応する。

### 5-6. 【中】inbox / Doc の書き込みが原子的でない・上書きで消える（cmd_live.go:555-614）
- POST で inbox 全体を差し替えるので、タブ 2 つでは後から書いた方が勝つ。`os.WriteFile` に直接書いている。
- `schemaVersion: 2` を書くだけで、読む側は検査していない。`target.kind` は object と yarn 以外も通る。
- 直し方: `CreateTemp` と `Rename` で書く。id 単位で追加・削除する API にする。kind ごとの検証関数を 5-2 の登録表に持たせる。

### 5-7. 【中】パスの検査（cmd_live_novel.go:298-335）
- `HasPrefix` だけで検査していて、`EvalSymlinks` を通していないので、シンボリックリンクで外へ出られる。
- yarn の書き込みが gameDir の下のどの `.yarn` にも届く。
- `?path=` を `url.QueryEscape` せずに組み立てている。
- 直し方: 書き込めるのを一覧に載っている相対パスだけにする。

### 5-8. 【中】エディタの dist の取得・サーバの登録簿（cmd_live.go:349-476）
- 展開が途中で失敗した物が、次回から正しい物として使われ続ける。checksum もサイズの上限も無い。
- `live-servers.json` にロックが無い。`--stop` は PID が再利用されていても確かめずに SIGTERM を送る。
- 直し方: 一時ディレクトリへ展開してから Rename する。lock ファイルを使う。登録の中身に `startedAt` と `exe` を持たせて照合する。

### 5-9. 【低】そのほか
- `/api/vars` と `/api/duck` は中身が無いのに `ok` を返している。未実装なら 501 を返す。
- `os.WriteFile` の失敗を捨てて `{"ok":true}` を返す（:587, :591, :730, :763）。
- メソッドの検査が無い。
- `http.Server` にタイムアウトが無い。止める時は `Close` ではなく `Shutdown` を使う。
- flows の id を検査していない（`^[A-Za-z0-9_-]+$` にする）。
- 開発者の環境のパス（`~/Desktop/...`）が決め打ちになっている。`FGE_LIVE_EDITOR_DIR` と設定に寄せる。
- `docshape.checkProjectLive` は `editor.live.kind` の打ち間違いを鳴らさない。5-2 の登録表と同じ一覧で検査する。
- `cmd_live.go`（857 行）は、registry・editor bundle・memos・handler の 4 つに分ける。

### 5-10. テストが薄い所
- パストラバーサル（`/game/../`、`?path=assets/../project.json`、シンボリックリンク）の否定テストが無い。
- `PUT /api/yarn` の失敗、タブ 2 つの再読込、ai-memos の POST、登録簿、zip-slip のテストが無い。
- `httptest.NewServer` を使った表駆動テストを足す。

---

## 6. エディタ UI（flix-game-live-editor・flix-novel-editor）

サブエージェントで読んだ。6-1 と 6-4 は自分でも確かめた。L = `flix-game-live-editor/editor`、N = `flix-novel-editor/editor`。

### 6-1. 【高】140ms ごとのポーリングが前の応答を待たずに積み重なる（L/src/main.ts:1922-1936）
- `setInterval(async …, 140)` が `getStatus`（タイムアウト 800ms）の応答を待たないので、iframe が重いと要求が溜まる。
- 応答が返るたびに `renderTimeline()` がルーラー・入力・イベント・メモを innerHTML で全部作り直し、クリックハンドラも付け直す（main.ts:1048-1081）。
- 直し方: 送信中なら次を送らない（in-flight のガード）。前回と同じ raw なら描かない。playhead は style だけを更新する。

### 6-2. 【中】ほかのポーリングと送りっぱなしの要求
- `getLiveObjects` が `view=objects` と `view=full` を毎回両方取る（L/src/bridge.ts:104-105）。3-4 と重なって、View が要求の数だけ組み直される。オブジェクトを選び始めた時だけ取る。
- 2.5 秒ごとに `/api/ai-memos` と `/api/flows` の全量を取り、`JSON.stringify` で比べる。タブが裏にある時も止まらない（main.ts:1873-1903）。`document.hidden` の間は止め、ETag で比べる（5-5 と組で直す）。
- ループ再生は 33ms ごとに `POST /scrub` を応答を待たずに送る（main.ts:1195-1204）。3-2 と重なると、エンジン側で流し直しが積み重なる。
- N は起動時に `/api/config` を top-level await で、タイムアウト無しに待つ。Elm 側でも同じ物をもう一度取っている（N/src/main.ts:15, Main.elm:198）。

### 6-3. 【高】schema の自動フォームが対応する型が足りない（L/src/schema-form.ts:35-49, main.ts:787-806）
- templates の `*.schema.json` には kind=list・record・catalog、type=color・bool・grid が多く出てくる。UI が描くのは float・int・bool・text・enum だけ。
- bool と color はテキストの入力欄になり、Doc に文字列の `"true"` を書く。list・record・catalog・grid はフォームに出ない。
- float の step が `Math.max(0.5, …)` なので、0.1〜3 の幅でも 0.5 刻みになる（main.ts:790）。
- `isBreakoutSchema`（`brickLayout` の有無で判定）、`GROUP_LABELS`（ball・paddle）など Breakout 専用の決め打ちがある（main.ts:1822, schema-form.ts:15-25）。
- プラグインの Doc が増えると、真っ先に困るのはここ。
- 直し方: type ごとに部品を分ける。list・record は入れ子かタブで描く。対応していない物には「JSON で編集」の入口を出す。schema に `ui.preset`・`groupLabel`・`step` を持たせ、UI 側に決め打ちを置かない。

### 6-4. 【高】N の `/vars` で変数名をエンコードしていない（N/src/local-fast-bridge.ts:147）
`POST /vars?${name}=…` の name をそのまま入れているので、`&` や改行を含む名前で別のパラメータや行が混ざる（value 側はエンコード済み。確認済み）。`encodeURIComponent(name)` にする。

### 6-5. 【中】そのほかの正しさ・安全
- postMessage の受け手が `ev.source` も `ev.origin` も見ておらず、送り先が `"*"`（L/src/bridge.ts:23, N/src/local-fast-bridge.ts:13）。
- L/server/doc-api.ts:93 の `startsWith(webDir)` は区切り文字が無いので、名前の頭が同じ隣のディレクトリが通る。`/api/doc`・`/api/open-ai-app`（pbcopy・open -a）には Origin の検査が無い（5-1 と同じ問題）。
- 編集のたびに Doc 全体を POST するので、AI や人がファイルを直接直した内容を UI の古い Doc で上書きする（main.ts:413-419）。更新時刻を見て衝突を検出する。
- `escapeHtml` は `"` と `'` を変換しない（main.ts:872）。今は schema の key を信頼しているので動いているだけ。
- N は `XMLHttpRequest.prototype` と `fetch` を丸ごと差し替えて、Elm の Http を横から取っている（local-fast-bridge.ts:91-196）。壊れやすいので Elm の port に寄せる。

### 6-6. 【中】2 本の UI の重複
RemoteDebug の postMessage クライアント（pending の Map・id の採番・タイムアウト）、スプリッター、release workflow、Makefile がほぼ同じ形で 2 か所にある。kind（エディタの種類）が増えるほど直す所も増えるので、まず remote-debug のクライアントだけを共通のパッケージにする。

### 6-7. 【中】リリース
- Makefile の `release` は main ブランチかどうかを確かめずに push する。タグを先に作るので、push が失敗するとローカルにタグだけ残る。`git push --atomic` にする。
- `workflow_dispatch` は tar を作るだけで、Release にも artifact にも上げない。
- dist にバージョンの印が無い。`version.json` を入れ、エンジン側（5-8）でバージョンを照合する。
- N の vite に `base: "./"` が無い。N は TS 7・vite 8 の新しいメジャーを `^` で指定している。`engines` と `packageManager` を書く。

---

## 7. 直す順番の提案

1. **すぐ直す（不具合・安全）**: 1-1 Closed のセーブ / 5-1・6-5 Origin・Host の検査（エンジンと L/server の両方）/ 6-4 `/vars` のエンコード / 3-3 eventsSummary の向き / 3-1 Replay の二乗 / 6-1 ポーリングの in-flight のガード
2. **次のプラグイン（Live2D の立ち絵・ボイス）を novel-stage に載せる前に**: 4-1 Stage を外から見せない（1-3 と同時）/ 4-2・4-3 コマンドの表と line のフック / 2-2 `Driver` / 4-4 ext の流し直し
3. **live エディタに 2 種類目の kind を足す前に**: 5-2 `liveModule` の登録表 / 4-6・4-7・4-8 名前の衝突・statusLine・イベントの口 / 5-6 inbox の kind の検証
4. **ついで**: 1-2 enum 化 / 1-4 エラーを言う / 2-1 Config を enum で包む / 3-2 snapshot / 5-9

テストを足す所: Closed のセーブと復元 / rollback で ext が戻る / `window`・`text` コマンド / attachLive の `/vars` / Replay のループ再生の長さ / Go のパストラバーサル。

---

# 再レビュー（2026-12-11）: 修正コミットの確認

対象
- flix_game_engine: `382f29191`（Replay・Go のガード・NovelStage の不透明化と Driver）
- flix-novel-editor: `3bd9bb3`（`/vars` の名前のエンコード）
- flix-game-live-editor: `e6fcea8`（140ms ポーリングのガード）

確かめたこと
- `go test -run 'Live|Novel' .` は緑。
- `make test-engine_world` は 2383 件すべて緑（Replay を含む）。
- novel-stage を検証用のゲーム（scratchpad に置いた `_fresh2` の写し。手元の engine 0.130.0 の fpkg へ向けた）へ `bin/fge plugin add` で写した。`bin/fge check` は OK、`bin/fge test` は 272 件すべて緑（NovelStage の 8 件を含む）。
- UI の 2 本はビルド・実行をしていない（差分を読んだだけ）。

## R0. 前回の指摘がどうなったか

| 前回 | 状態 | メモ |
|---|---|---|
| 1-1 Closed のセーブで変数が消える | ✅ 直った | `storage` を書いて読む。テスト `testClosedRoundtripPreservesYarnStorage` |
| 1-2 String の分岐 | ❌ 残り | `Replay.setMode` は String のまま。`objectsJson` の kind も同じ |
| 1-3 位置引数 6 個 | ✅ 直った | `Active(ActiveRec[c])` |
| 1-4 エラーを黙って捨てる | △ 一部 | `fromJson` は Result になった。`applyCommand` の `Err(_)`・`fromJsonOr`・`parseFlowRuns` は黙ったまま（R1-3） |
| 1-5 演出値の決め打ち | ✅ 直った | `windowFade`・`beatDefault`・`holdDefault` |
| 1-6 由来のコメント | ✅ 直った | |
| 2-1 Config を enum で包む | ✅ 直った | Config・FrameView・Driver・Stage が 1 case の enum |
| 2-2 引数の組・With の倍の口 | ✅ 直った | `Driver[ext]` で統一。API の数が半分になった |
| 3-1 Replay の二乗 | ✅ 直った | `playQueue` を 1 つずつ剥がす形。`lengthOf` は欄で持つ |
| 3-2 scrub のたびに 0 フレーム目から流し直す | ❌ 残り | |
| 3-3 eventsSummary の向き | ✅ 直った | take → reverse の順になった |
| 4-1 Stage を外へ見せない | ✅ 直った | 非 pub の enum と pub type alias |
| 4-2 コマンドの表 | ✅ 直った | `withCommand`（標準コマンドより先に引く）・`withFallback` |
| 4-3 line・chose のフック | ✅ 直った | `withOnLine`・`withOnChose`（前のフックの後につなぐ） |
| 4-4 rollback・fromJson で ext が流れない | △ 流れるようになったが、**状態が戻らない**（R1-1） |
| 4-5〜4-9（背景が消える・名前の衝突・statusLine・イベントの口・/doc の二重の意味） | ❌ 残り | 次の拡張の前でよい |
| 5-1 Go の Origin / Host | ✅ 直った | Host・Origin・Sec-Fetch-Site・8MB の上限。game と novel の両方の handler に付いた |
| 5-6 書き込みの失敗を無視 | ✅ 直った（doc・memos・flows）。原子的な書き込みは残り |
| 15 flows の id | ✅ 直った | `^[A-Za-z0-9_-]+$` |
| 6-1 140ms ポーリング | △ 一部 | in-flight のガードと hidden は効く。走っている間は毎回 DOM を作り直す（R3-1） |
| 6-4 `/vars` のエンコード | ✅ 直った | |

全体として、前回「高」と書いた物のうち、NovelStage と Replay と Go のガードは良い形で直っている。Flix の思想（不透明な ADT・純粋・型の展開を止める）にもかなり近づいた。

## R1. NovelStage の新しい形について

### R1-1. 【高】rollback・fromJson で ext は流し直されるが、ノードの頭の状態へ戻らない
`Plugin.Backlog.rollback` → `Conversation.restoreTo` は、`hooks.reset` でノードの頭の舞台（立ち絵・背景・ページ）に戻してから、`Replay.Silent` で手順を流し直す。ところが ext は `hooks.snapshot` / `reset` に入っていないので、**今の ext のまま**、その上にノードの頭からのコマンドと `onLine` がもう一度かかる。
- 「最後に設定した値で上書きする」ext（BGM の名前など）なら正しく見える。
- 足していく ext（台詞の数・実績・効果のスタック・トグル）は、戻すたびに二重にかかる。
- `fromJson` も同じで、呼び手が渡した ext の上に重ねる。
- 直し方の案: Driver に `withExtSnapshot(toJson: ext -> Json, reset: (Json, ext) -> ext)` を持たせ、`stageSnapshot` / `applyStageSnapshot` に ext の欄を入れる。`toJson` にも ext を入れる。最低限でも、`OnLine`・`CommandHandler` の `///` に「Silent の時は状態だけ合わせ、音を鳴らさない・足し算をしない」と書く。
- テストが無い: ext に数を数える物を入れて rollback し、数が戻ることを見るテストを足す。

### R1-2. 【中】ライブエディタの「talk」へ飛ぶ時に、ゲームの拡張コマンドが流れない（NovelStage.flix:595）
`applyTalkArgs` は `driver(prog, cfg, fits)`（`Driver[Unit]`）で `openAt` するので、`withCommand` で足した BGM・fx などは Silent で流されず、ゲームの ext も変わらない。エディタで途中の行から再生すると、そこで鳴っているはずの BGM が鳴らない。
- 直し方: `LiveAccess` に `driverOf: w -> Driver[ext]`・`extOf`・`setExt` を足す（`LiveAccess[w, c, ext]`）。

### R1-3. 【中】エラーを言う所がまだ無い（`.claude/rules/error-handling.md`）
- `applyCommand` の 7 か所の `case Err(_) =>` は黙ったまま。台本の打ち間違いが見えない（live エディタで一番欲しい情報）。`Log.warnThen` で言う。Silent の時は黙る。
- `fromJsonOr` は失敗しても何も言わない。決まりでは「既定値で続けたら `Log.fellBackThen` で 1 行言う」。
- `fromJson` の Err が String。決まりでは JSON 由来なら `Util.Json.JsonError`。

### R1-4. 【中】Driver を World に入れると、program が古くなる
Driver は `program` と `cfg` を中に抱える。ゲームが Driver を World に持つと、`attachLive` の `/dialogue` が `setProgram` で台本を差し替えても、Driver の中の program は古いまま。毎フレーム `driver(programOf(w), …)` で作り直すのが正しい使い方なので、plugin.json の usage と `driver` の `///` に「World に持たず毎回作る」と書く（作るのは安い）。逆に、program を Driver の外の引数に戻す手もある。

### R1-5. 【低】標準コマンドを上書きすると舞台に触れない
`withCommand("show", …)` で上書きすると、ハンドラが受け取るのは ext だけになる。Portraits（舞台の立ち絵）は動かなくなり、「標準の動きに足す」形にはできない。Live2D の立ち絵を Portraits と並べて動かしたい時に困る。`withCommandAfter`（標準の処理の後に ext 側でも受ける）を足すとよい。

### R1-6. 【低】`viewModel` だけ Driver ではなく `cfg` を取る
ほかの API と揃えるなら `viewModel(drv, …)`。今のままでも害は無い。

### R1-7. 【低】toJson が `mark = null` を書いた物を fromJson が読めない
Active なのに `markOf` が None の時、`toJson` は `"mark": null` を書く。一方 `fromJson` は mark が無いと Err にする。Active の時は runner が開いているはずなので、今は起きないはず。起きた時の挙動を揃えるなら、toJson 側で Closed として書く。

## R2. Replay と Go

### R2-1. 【中】`inputs` と `inputCount` が同じ物を 2 つの欄で持っている（Replay.flix）
`Replay.State` は公開の record（type alias）なので、ゲームやプラグインが `{ inputs = xs | st }` と書くと数がずれる。中でも 6 か所で両方を揃えて書いている。入力列を `InputLog`（1 case の enum の中に正順の Vector と長さ）にまとめると、ずれようがなくなり、`inputsFrom` の `List.reverse`（ループの頭ごと・seek ごと）も消える。

### R2-2. 【低】ループの頭に戻るたびに `inputsFrom` が O(N)
`loopFrames` フレームに 1 回なので重くはない。R2-1 で一緒に消える。

### R2-3. 【高・前からある】ゲーム本体の RemoteDebug HTTP にも Origin / Host の検査が無い（App.RemoteDebug.open）
Go サーバは直ったが、ゲームのプロセスが `127.0.0.1` で開く `com.sun.net.httpserver` は、Host も Origin も見ず、`readAllBytes` に上限も無い。今回 `POST /doc`・`/scrub`・`/vars` が足されて、外から World を書き換えられる口が増えた。ブラウザで開いた別サイトのページから、`fetch("http://127.0.0.1:<ゲームのポート>/doc", {method: "POST", mode: "no-cors", body: …})` が届く。
- 直し方: Go と同じ規則を Flix 側（`open` の HttpHandler の頭）にも入れる。Host がループバックであること、Origin が空かループバックであること（エディタは別のポートから叩くので、ポートは問わない）、body の上限。
- ついでに: `bridgeLock.lock()` と `unlock()` の間で例外が出るとロックが外れない（`awaitAnswer` など）。try / finally にする。

### R2-4. 【低】Go の残り
原子的な書き込み（CreateTemp と Rename）、exec のタイムアウト、novel の分岐の登録表（5-2）、エディタの dist の検証（5-8）は残っている。どれも次の kind を足す前でよい。

## R3. UI

### R3-1. 【中】走っている間は、同じ raw の省略が効かない（L/src/main.ts:1918-1948）
raw には `frame=` が入るので、ゲームが走っている間は毎回変わり、`renderTimeline()` が 140ms ごとに DOM を作り直す。省略が効くのは止めている時だけ。
- 直し方: playhead（frame）の更新と、ルーラー・入力・イベント・メモの作り直しを分ける。後者は `len`・`events`・`memos` が変わった時だけにする。

### R3-2. 【低】送信中のフラグはタイムアウトで外れる
`getStatus` は 800ms で null を返すので、詰まり続けても次が送られる（固まりはしない）。接続が切れた時に `connected` が false へ戻らないのは前からの動き。

### R3-3. 前回の残り
`view=objects` と `view=full` の 2 回取り、2.5 秒の全量ポーリング、ループ再生の 33ms の scrub、schema フォームの型（6-3）、postMessage の source の検査は残っている。

## R4. 次にやる順番

1. **R2-3** ゲーム本体の RemoteDebug HTTP の Origin / Host（Go と同じ規則を Flix 側に入れる）
2. **R1-1** ext の snapshot / reset（足し算をする拡張プラグインを書く前に）とテスト
3. **R1-2** LiveAccess に Driver と ext を通す
4. **R1-3** エラーを言う（applyCommand・fromJsonOr）
5. **R2-1** `InputLog` にまとめる / **R3-1** playhead だけ更新する

---

# 3 回目のレビュー（2026-12-11）: R4 の修正の確認

対象
- flix_game_engine: `d77ac92b3`
- flix-game-live-editor: `a846482`

確かめたこと
- `make test-engine_world` は 2384 件すべて緑。
- novel-stage を検証用のゲーム（scratchpad の写し）へ `plugin add --force` で入れ直した。`bin/fge test` は 273 件すべて緑（NovelStage の 9 件、加算型 ext の rollback のテストを含む）。
- Replay を外から呼んでいる所が templates・bench・games・plugin-samples に無いことを確かめた。`InputLog` を非公開にしても、外は壊れない（`refactor usages` は bench 全部の索引を作り直し始めて重かったので、別リポジトリも含めて文字で探した）。
- UI はビルド・実行をしていない（差分を読んだだけ）。

## T0. R4 の 5 項目

| 項目 | 状態 | メモ |
|---|---|---|
| R2-3 ゲーム本体の HTTP の防御 | ✅ | Host・Origin・Sec-Fetch-Site を全部のリクエストで検査（403）。body は `readNBytes(上限+1)` で 8MB を超えたら 413。Origin はループバックならポートを問わない（エディタは別のポートから叩くので正しい）。`Origin: null` は拒む。ロックは例外の時も外れる |
| R1-1 ext の snapshot | ✅ | `withExtSnapshot` を足した。ノードに入った時の snapshot に ext が入るので、rollback でノードの頭の ext に戻ってから流し直される。テストあり |
| R1-2 LiveAccess に ext | ✅ | `driverOf`・`extOf`・`setExt` を足した。途中の行へ飛んでも拡張コマンドが Silent で流れる |
| R1-3 エラーを言う | ✅ | `warnCmdErr`（Silent の時は黙る）と `fromJsonOr` の `Log.fellBackThen`。Err の型は String のまま（T1-3） |
| R1-4 Driver を World に持たない | ✅ | `///` と usage に書いた |
| R1-5 withCommandAfter | ✅ | 標準の処理の後に呼ぶ。Wants は標準の方が Nothing の時だけ後のハンドラの値を使う |
| R1-7 mark が無い Active | ✅ | Closed として書く |
| R2-1 InputLog | ✅ | 非 pub の enum に、逆順の List と長さを一緒に持つ |
| R3-1 playhead を分ける | △ | 止めている時と再生している時は効く。記録している間は効かない（T2-1） |

残っていた高い物はすべて直った。Flix の形としても、不透明な型・純粋・Driver に集めた拡張点と、筋の通った形になっている。ここから下は中と低だけ。

## T1. NovelStage

### T1-1. 【中】ext を持たない `toJson` で書いた物を、snapshot つきの Driver で読むと `extReset(JNull, …)` が呼ばれる
簡易版の `toJson` は既定の Driver で書くので、`"ext": null` が入る（Closed の時と、Active の stage snapshot の中）。`fromJson` は `Map.get("ext")` が `Some(JNull)` になるので、ゲームの `extReset` に null が渡る。ゲームの reset が null を想定していないと、ext を壊すか、既定値へ戻してしまう。
- 直し方: `extToJson` の結果が `JNull` の時は `"ext"` の欄を書かない。または読む側で `Some(JNull)` を `None` と同じ扱いにする。
- 簡易版の `toJson` と `fromJson`（Driver を取る）が混ぜて使えてしまう口なので、`toJson` を消して `toJsonWith` だけにする手もある。

### T1-2. 【低】backlog の行ごとに ext の JSON を持つ
ノードに入るたびの snapshot（`entry#at`）は backlog の各行の mark にも入る。ext が大きいと、backlog の上限（既定 200）× ext の JSON がメモリに残り、ノードに入るたびに `extToJson` が走る。`withExtSnapshot` の `///` に「ext の snapshot は小さく保つ（巻き戻しに要る値だけ）」と書いておく。

### T1-3. 【低】`fromJson` の Err が String
決まりでは JSON 由来なら `Util.Json.JsonError`。外への口が増える前に揃えておくと、後から変えずに済む。

### T1-4. 【低】`withCommandAfter` は標準の処理が失敗しても呼ばれる
`<<show 存在しない名前>>` で標準の側が警告を出して何もしなかった時も、後のハンドラは走る。Live2D 側が「標準が通った時だけ」動きたい場合に困る。今の動きで良ければ、`///` にそう書く。

### T1-5. 足すと良いテスト
- `withCommandAfter` で標準のコマンドと ext が両方動くこと
- `attachLive` の talk で ext が更新されること（LiveAccess の ext の経路）
- T1-1 の組み合わせ（`toJson` → snapshot つきの Driver で `fromJson`）

## T2. UI（a846482）

### T2-1. 【低〜中】記録している間は、ルーラーと入力の行がまだ毎回作り直される
- `rulerSig` は `maxFrames` を含む。記録中（Live）は `len` が毎フレーム伸びるので、ルーラーが 140ms ごとに作り直される。
- キーを押している間は、今の区間の `end` が伸びるので、入力の行も同じ。
- 直し方の案: ルーラーは `maxFrames` を区切りのいい大きさ（例えば 10 秒単位）に切り上げてから sig にする。入力は、確定した区間だけを sig に入れ、伸びている最後の 1 つは style の width だけを更新する。

### T2-2. 【低】メモの sig に target の label が入っていない
`memosSig` は `id:frame:text` だけ。target（ピンに出す label）だけが変わった時は描き直されない。

### T2-3. 【低】sig を作るのに毎回 O(N) かかる
inputs・events・memos を毎回 join している。DOM を作り直すよりずっと安いので、今は問題ない。件数が増えたら、配列の長さと最後の要素で早めに比べる。

## T3. ゲーム本体の HTTP の防御について補足

- 経路に関係なく全部のリクエストを検査している。GET でも、Sec-Fetch-Site が `cross-site` なら拒む。
- **【低】** ただし RemoteDebug は経路をパスだけで分け、method を見ない。Sec-Fetch-Site を送らない古いブラウザ（Safari 16.3 以前など）では、`<img src="http://127.0.0.1:<port>/halt">` のような GET で状態を変える経路が通る。状態を変える経路（`/halt` `/resume` `/scrub` `/doc` `/vars` `/start` `/step` など）は POST だけを受けるようにすると、守りが二重になる。
- `isAllowedOrigin` の境目（`http://localhost.evil.com`・`null`・`https://[::1]:5192`・大文字）は今の実装で正しく分かれるはず。ただしテストは `isAllowedHttpHeaders` の数件だけなので、表にしたテストを足しておく。

## T4. 次にやる順番

1. T1-1 `ext: null` の扱い（読む側で `Some(JNull)` を無視するのが一番小さい直し）
2. T1-5 のテスト 3 本と、T3 の Origin の表のテスト
3. T3 状態を変える経路を POST だけにする
4. T2-1 記録中の DOM（ゲームが重い時に効く）
5. 前回からの残り: 3-2 Replay の snapshot での seek、4-5〜4-9（背景を残す・名前の衝突・statusLine・イベントの口・/doc の二重の意味）、Go の 5-2（登録表）・5-8（dist の検証）、UI の 6-3（schema フォーム）

---

# 4 回目のレビュー（2026-12-11）: 仕上げの確認

対象: flix_game_engine `4d9dfb01f`、flix-game-live-editor `74f519e`

確かめたこと
- `make test-engine_world` は 2385 件すべて緑。
- novel-stage を検証用のゲームに入れ直し、276 件すべて緑（NovelStage の 12 件を含む）。
- UI はビルドしていない（差分を読んだだけ）。

## U0. 前回の項目

| 項目 | 状態 | メモ |
|---|---|---|
| T1-1 `ext: null` | ✅ | `fromJson` と `applyStageSnapshot` で `Some(JNull)` を無視する。テスト `testToJsonWithNullExtPreservesCallerExtOnSnapshotDriver` |
| T1-2 snapshot を小さく | ✅ | `///` に書いた |
| T1-3 Err の型 | ❌ | String のまま（低・急がない） |
| T1-4 withCommandAfter は失敗時も呼ばれる | ✅ | `///` に書いた |
| T1-5 テスト 3 本 | △ | 2 本は狙いどおり。attachLive の 1 本は名前と中身が合っていない（U1-1） |
| T2-1 ルーラー | ✅ | 10 秒単位に丸めた。入力の行の伸びる区間は残り（U2-1） |
| T2-2 メモの sig | ✅ | |
| T3 Origin の表のテスト | ✅ | 大文字のスキームも通る。境目 7 件 |
| T3 状態を変える経路を POST だけに | ❌ | 低・急がない |

前回までの高と中は、すべて閉じた。ここで挙げる物は全部「低」で、次にこの辺りを触る時のついでで足りる。

## U1. 低

### U1-1. `testAttachLiveUpdatesExtOnTalkStart` は ext の更新を確かめていない
中身は「`startsText` に `talk` が出る」ことだけで、名前の「ext が更新される」は見ていない（決まり: テストコードには What）。どちらかに揃える。
- 名前を `testAttachLiveRegistersTalkStart` にする。
- または talk の start を実際に呼び（`App` の start を名前で引いて `build(w, args)`）、`seen` に `"audio"` が入ることを確かめる。こちらの方が R1-2 の守りになる。

### U1-2. `extToJson` が JNull を返すと、rollback で ext が戻らない
JNull を「ext 無し」の意味にしたので、ゲームの `extToJson` がある状態で正当に `null` を返す（例えば `Option` の None をそのまま null にする）と、その snapshot は無視される。`withExtSnapshot` の `///` に「null を返さない（`{}` などで包む）」と 1 行足す。

### U1-3. ルーラーの目盛りが記録の長さより最大 10 秒先まで描かれる
`totalSec` を丸めた後の長さで描くので、トラックの幅（`maxFrames` から出す）より先に目盛りが出る。親が `overflow` で切っていれば見えない。切っていないなら、目盛りを作る範囲だけ `maxFrames` にし、sig だけを丸める。

### U1-4. 入力の行は、キーを押している間は作り直される（T2-1 の残り）
伸びている最後の区間の `end` が sig に入るため。目に見えて重くなるまでは放っておいてよい。

## U2. 全体のまとめ（4 回のレビューを通して）

- **Flix の思想**: NovelStage は「非公開の ADT＋1 case の enum で包んだ Config・Driver・FrameView＋純粋な関数」という形にまとまった。effect を持たず、拡張点（コマンドの表・after・fallback・onLine・onChose・ext の snapshot）は Driver の 1 か所に集まっている。Replay も `InputLog` で、中の形を外へ見せない形になった。
- **コンパイラ性能**: 大きな record はどれも enum で展開が止まる。API は Driver に集めて半分になった。残る心配は、RemoteDebug の route の分岐が大きくなっていく所（inliner の回避の depth 再帰）だけ。
- **実行時性能**: Replay の二乗とポーリングの積み重なりは消えた。残っているのは scrub のたびの全部の流し直し（3-2）。長い記録を scrub する時にだけ効く。
- **プラグイン拡張**: Live2D の立ち絵（`withCommandAfter`）、ボイス（`withOnLine`）、BGM（`withCommand`＋ext の snapshot）は、今の口だけで書ける。live エディタも ext まで通る。
- **まだ手を付けていない「中」**（次の大きな拡張の前に）:
  - 4-5〜4-9: 会話の間で背景を残す、`/vars`・`talk` の名前の衝突、statusLine をキーで持つ、プラグインからのイベントの口、/doc の二重の意味
  - Go の 5-2（kind の登録表）・5-8（エディタの dist の検証）
  - UI の 6-3（schema フォームの型）
