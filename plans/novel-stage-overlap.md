# novel-stage-overlap — `novel-stage` と `portraits`・`message-page` の重なりの整理（案）

読むだけで作った案。コードは直していない。元: `plugins/novel-stage`（3c325fee0・別のセッション）・`plugins/portraits`・`plugins/message-page`（`plans/novel-baseline.md` §6・人が承認済み）。

## 前提として押さえる事実

- `novel-stage` を使う所は **どこにも無い**（engine・bench・templates・`~/Desktop` の他のゲームに写しも呼びも無い）。今なら消しても直しても壊れる物は無い。
- `novel-stage` のテストは **どこでも回っていない**。`plugins/` は単体でコンパイルされず、テストは `bench/dialogue_sample` の写しで回る（`plans/novel-baseline.md` §0）。dialogue_sample の `src/Plugin/` には Backlog・Conversation・MessagePage・Portraits・Save・SaveSlots はあるが NovelStage は無い。型が通るかも確かめられていない（auto-skip も同じ）。
- `bin/fge plugin check` は OK（12 本）。
- 人の決め（novel-baseline §6.0・記憶 novel-via-plugin / plugin-generic-shape）: 立ち絵と頁は 2 本に分ける・どちらも conversation から独立・「novel」と名乗らない・ノベルとしてそろうのは見本が `conversation ＋ backlog ＋ portraits ＋ message-page ＋ save-slots` を足すことで満たす・描く所はゲーム。
- 実例のゲーム `flix-novel-editor/game` は conversation を使わず、背景（`Stage.withBackdrop`・`Backdrop`・`BackdropDoc.Transition`）・環境音・fx・揺れ・覆い（overlay）・カメラを `Stage` と `PropertyTween` の名前つきの値で持つ。背景の切り替えは種類（Fade ほか）・ease・ゲームが持つ切り替えまである。

## 1. 重なりの表

| 機能 | novel-stage | portraits / message-page | 違い |
|---|---|---|---|
| 立ち絵・小物を出す・替える・消す | `<<show id [expr] [at=pos]>>`・`<<hide id>>`。`Actor = {id, expr, pos}` を List で持つ（id ごとに 1 つ） | portraits: `showCue`/`hideCues`・`showCueOfArgs`（YarnCommands の spec で `<<show 名 表情 at= time= ease=>>`・`<<hide 名\|all at= time=>>`） | novel-stage は Doc を見ず、知らない名前・表情・位置も黙って通す。portraits は Doc（`Config`）で照らして `Err`。**同じコマンド名 `show`/`hide` を違う書式で読む**ので、2 本を同じゲームに入れると衝突する |
| 人と小物の区別 | 無い（全部 Actor） | `Kind.Character`/`Kind.Prop`（小物は 1 つで入れ替わる） | |
| 出入りのフェード・表情の重ね・遅れて消す | 無い（即時に切り替わる） | `Shown`/`Leaving`・`settle`・`delay`・ease | |
| 同じ名前を 2 つ・`hide at=`・`hide all`・exclusive な位置 | 無い（同じ id は 1 つ・位置で消せない） | ある（今回直した不具合そのもの） | |
| 話し手を前へ・聞き手を暗く・色へ寄せる | 無い | `withSpeaker`・`view` の `focus`/`tint`/`order` | |
| 位置の矩形 | 無い（`pos` は字のまま） | `rectOf(画面, Slot, Entry)` | |
| 立ち絵の保存 | `snapshot` の `actors`（id・expr・pos） | `markToJson`/`markFromJson`/`markOr`（旧形も読む・壊れた形は `JsonError`） | |
| 窓のモード | `WindowMode = Nvl \| Bottom \| Off`（`<<window nvl\|bottom\|clear\|off>>`） | message-page: `Mode = Adv \| Nvl`・`withMode`・`clear` | novel-stage の **Off（窓を隠す）** は message-page に無い。§6.1 で「窓の型の名前（theme.json）と hideWindow はゲーム」と決めた |
| NVL の頁に積む | `onLine` が NVL の時だけ `NvlLine` を積む。**めくらない**（`window clear` まで無限に積む）。同じ serial は 1 回だけ | `show`/`recordLine`・`fits` で入らなければめくる・ADV は古い行から落とす・`turn` | novel-stage の `onLine` は World に `conversation` を要り、`Conversation.view(w)#serial` を読む（conversation に縛られる） |
| 行の欄 | `{speaker, text, rubies, wasRead, serial}` | `Line = {speaker, speakerId, text, rubies, source, scale}` | **既読（wasRead）** は message-page に無い。字の倍率・`source` は novel-stage に無い |
| `<<text size= speed= align= at=>>` | 無い | message-page `textParams`・`styleOfArgs` | |
| 頁の保存 | `snapshot` に頁は入れない（`reset` で空にする） | `toJson`/`fromJson`/`pageOr` | |
| テスト | 4 本（流れを conversation で通す結合の形・どこでも回っていない） | portraits 66 本・message-page 45 本（1 テスト 1 アサート・dialogue_sample で回る） | |

### novel-stage にしか無い物

| 物 | 中身 | 汎用か |
|---|---|---|
| 背景のクロスフェード | `bg`/`prevBg`・`bgFade`（0→1）・`bgFadeDur`。`<<bg 名 [grade=] [time=]>>`。Silent の流し直し・最初の 1 枚・`time<=0` は即時 | **汎用**（RPG の場面転換・3D の会話の背景・UI の背景も同じ）。engine には画面を黒で覆う `Transition`（FadeIn/Out・Wipe・`Progress`）はあるが、2 枚を重ねる物は無い |
| 時間帯グレード | `grade` の名前を背景と組で持つだけ（色の掛け方は無い） | 背景の欄の 1 つ |
| 環境音 | `ambience` の名前 1 つ（`<<audio ambience 名\|off>>`）。鳴らすのはゲーム | 規則が無い（字 1 つ）。ゲームの方は `PropertyTween` で音量の時間変化まで持つ |
| 画面エフェクト | `fx` の名前 1 つ（`<<fx 名\|off>>`） | 規則が無い（字 1 つ） |
| 揺れとフラッシュ | `<<shake [量]>>` → `CameraRig.addTrauma`・`flash = min(1, 量)` を毎フレーム 2.4/秒で減らす。Silent では鳴らさない | 揺れは engine の `CameraRig`（ShakeSpec・addTrauma・tick・shakeOffset）の薄い包み。フラッシュは減る値 1 つ |
| ノード頭のスナップショット | `snapshot`/`reset` を `Conversation.Hooks` にそのまま渡せる（bg・grade・actors・windowMode・ambience・fx） | 束ね役。`Hooks` の `snapshot`/`reset` は欄が 1 つなので、novel-stage が丸ごと受け持つと、ゲームの他の舞台・portraits の mark を足すには包み直しが要る |
| コマンドの振り分け | `onCommand` が bg/show/hide/window/audio/fx/shake を 1 つで捌き、他は無視 | portraits が hooks#command を受け持たない理由（§6.2: コマンドの表はゲームが束ねる）と逆の作り |

決まりとの食い違い（どの案でも直す）:
- 値をプラグインに直に書いている: `shakeSpec`（14・22・1.6）・`bg` の既定秒 1.5・`shake` の既定量 0.9・フラッシュの減り 2.4（README「値はゲームの Doc から引数で」）。
- `pos`・`windowMode` の字を Doc で照らさない・知らない語を黙って通す（error-handling）。
- `src/Plugin.flix`（親 mod）が無い（portraits・message-page にはある。`plugin add` は「無ければ」写す形なので、他を入れていないゲームでは親 mod が足りない恐れ）。

### portraits・message-page にしか無い物

上の表の「無い」の行全部（フェード・同じ名前 2 つ・`hide at=`/`all`・話し手の focus・矩形・Doc の照らし・頁のめくり・字の倍率・`<<text>>`・`source`・壊れた Json の `Err`）と、conversation に頼らない事（自前の読み進めのゲームでも同じ口）。

## 2. 整理の案

### 案 A: novel-stage を薄い「ノベルの舞台」の束ね役にする

立ち絵は portraits、頁は message-page に委ね、novel-stage は `requires = ["conversation", "portraits", "message-page"]` で、背景・grade・環境音・fx・揺れと、3 本の `snapshot`/`reset`・`onCommand`/`onLine` の振り分けだけを持つ。

- 利点: 「1 本足せばノベルの舞台がそろう」入口が残る。手間が小さい（novel-stage の 150 行ほどを差し替え）。
- 欠点: 「novel」を名乗る束ね役は §6.0 と記憶（novel はプラグイン機構で・役割を重ねない）に逆らう。背景のクロスフェードが novel-stage に閉じ、RPG・3D の会話が使えない（conversation も portraits も message-page も一緒に写る）。hooks#command を丸ごと受けるので、ゲームが足すコマンド（`<<move>>`・`<<text lock=>>`）を捌くには包み直しが要る（portraits が adapter を持たなかった理由と同じ）。束ね役は portraits の `Config`・message-page の `fits` を引数で受ける事になり、口が太る。
- 壊れる物: 無し（使う所が無い）。

### 案 B: novel-stage を全部汎用のプラグインに分けて消す

背景 → `backdrop`、揺れ・フラッシュ・fx → `screen-fx`（仮）、環境音 → `ambience`（仮）、束ね → 見本の hooks。

- 利点: 「novel」の名前が消え、全部が RPG・3D でも使える。
- 欠点: 環境音と fx は字 1 つで規則が無く、プラグインにすると中身が 10 行ほどの包みになる（写す・テストする手間の方が大きい）。揺れは `CameraRig` がもう持つ。プラグインの数が増えて選ぶ手間が増える。
- 壊れる物: 無し。

### 案 C（おすすめ）: novel-stage を消し、背景だけ汎用の `backdrop` プラグインへ移す・残りは見本の hooks へ

- `plugins/backdrop`（`Plugin.Backdrop`・`requires=[]`・conversation に頼らない）: 2 枚の背景の重ね（今と前・進み 0→1）・grade・`<<bg 名 grade= time=>>` の引数の表・settle・Json。portraits と同じ作り（`Clock.Time[c]` で受ける・`showParams` 型の表・`configOr`/`markOr`）。
- 立ち絵 → portraits、頁 → message-page（どちらも今のまま）。
- 環境音・fx の名前・揺れ（`CameraRig`）・フラッシュ・窓を隠す・`snapshot`/`reset` を合わせる所は、見本（人が作り中）の World と hooks に数行ずつ書く。例は `backdrop` の usage と README の「ノベルとしてそろえる」1 段落に置く。
- 利点: §6.0 の決め（2 本に分ける・novel と名乗らない・conversation から独立・描く所はゲーム）と同じ線で 3 本目を足すだけ。同じコマンド名を 2 通りに読む衝突が消える。背景の重ねは RPG・3D の会話でも使える。値は Doc から渡す形にそろう。
- 欠点: 「1 本でそろう」入口は無くなる（README と見本で補う）。見本の hooks が 20〜30 行ほど増える。
- 手間: 中（backdrop 本体 120〜180 行・テスト 15〜20 本・dialogue_sample への写し）。
- 壊れる物: 無し。

### 比べ

| | A 束ね役 | B 全部分ける | C backdrop だけ分ける |
|---|---|---|---|
| §6.0・記憶の決めと合うか | 合わない（novel を名乗る・重ねる） | 合う | 合う |
| 背景の重ねを RPG・3D で使えるか | 使えない | 使える | 使える |
| プラグインの数 | 13 | 15〜16 | 13（novel-stage を消して backdrop を足す） |
| 中身の無いプラグイン | 無し | ある（ambience・fx） | 無し |
| 手間 | 小 | 大 | 中 |

## 3. おすすめ: 案 C と実装の段

### 段 1: `plugins/backdrop` を作る（担当 1・sonnet）

- `plugins/backdrop/plugin.json`: `name=backdrop`・`code=copy`・`uses=["core"]`・`requires=[]`・summary「背景の層（今と前の 2 枚を重ねて切り替える・時間帯の grade・`<<bg>>` の引数の表・Json）。描く物は持たず view で今・前・進みを返す。conversation には頼らない。Plugin.Backdrop（写して使う）」。
- `plugins/backdrop/src/Plugin.flix`（親 mod・portraits と同じ 2 行）・`src/Plugin/Backdrop.flix`。口の形（案）:
  ```flix
  pub type alias Shot = { name = String, grade = String }
  pub type alias Config = { seconds = Float64, ease = Curve.Ease, names = Set[String], grades = Set[String] }  // 既定秒・曲線・知っている名前（空 = 照らさない）
  pub type alias State[c]                       // 非 pub の enum で包む（今・前・重ね始めた時刻・秒）
  pub def empty(): State[c]
  pub def defaultConfig(): Config
  pub def configOf(json): Result[JsonError, Config] / configOr(fallback, json)
  pub def show(now: Clock.Time[c], shot: Shot, seconds: Float64, st): State[c]   // 最初の 1 枚と seconds<=0 は重ねない
  pub def settle(st): State[c]                  // Silent の流し直し・ロードの後
  pub def view(now, config, st): { current = Option[Shot], previous = Option[Shot], t = Float64 }  // t は ease を通した 0→1
  pub def isFading(now, st): Bool               // 「重ねている間は次の台詞を出さない」をゲームが選べるように
  pub def showParams(docPath) / showSpec(docPath, extra) / showOfArgs(config, args): Result[String, (Shot, Float64)]
  pub def markToJson(st) / markFromJson(json): Result[JsonError, State[c]] / markOr(fallback, json)   // 保存は重ね終えた形
  ```
  時計は novel-stage の `tick(dt)` ではなく portraits と同じ `Clock.Time[c]`（ポーズで止まる・流し直しで settle）。種類（Fade 以外の Wipe など）は `Config` に足せる形にして、最初は Fade だけ。
- `plugins/backdrop/test/TestPluginBackdrop.flix`（1 テスト 1 アサート・ゲームの Mod を引かない）。**novel-stage の場合を失わない**ための対応:

  | novel-stage のテスト | 移す先 |
  |---|---|
  | `testBgWindowAndAmbienceAreApplied` の bg・grade | backdrop: `testShowSetsTheCurrentShotAndGrade`・`testFirstShowDoesNotFade` |
  | 同 の windowMode = Nvl | message-page の既存 `testChangingTheModeTurnsThePage` 等で足りる（Off は見本） |
  | 同 の ambience | 見本（規則が無い）。README の例に書くだけ |
  | 同 の nvlLines = 1（NVL で地の文が積まれる） | message-page の既存 `testRecordLineShowsTheLineAsTheCurrentOne`・`testNvlKeepsEarlierLinesWhileTheyFit` |
  | `testShowFxShakeAndNvlAccumulate` の show 表情・位置 | portraits の既存 `testShowReadsFaceSecondAndPlaceAsAt` |
  | 同 の fx・shake/flash | 見本（`CameraRig` は engine 側でテスト済み）。flash の減りを見本に書くならそこでテスト |
  | 同 の NVL が 2 行積まれる | message-page 既存 |
  | `testWindowClearAndHideUpdateState` | message-page `testClearDropsTheCurrentLine`・portraits `testHideNameHidesEveryOneOfTheName` |
  | `testSnapshotAndResetRoundTripStage` | backdrop `testMarkSurvivesJson`・portraits 既存 `testMarkSurvivesJson` |
  | （novel-stage の動き）Silent では重ねない | backdrop `testSettleEndsTheFade`（見本は Silent の時に show の後 settle を呼ぶ） |
  | （同）`time<=0` は即時 | backdrop `testZeroSecondsDoesNotFade` |
  | （同）同じ serial の行は 1 回だけ積む | 先に conversation が同じ行で hooks#line を 2 回呼ぶ事があるかを確かめる（`Conversation.release` と hooks#line を呼ぶ 3 か所）。呼ぶなら message-page に「同じ source の行を続けて出したら積まない」テストと直しを足す。呼ばないなら場合ごと要らない |

  backdrop 独自: 重ねている途中で次の show をした時は見えている方を前にする・`t` が半分の時刻で ease の半ば・知らない名前は `Err`・grade を省いたら前の grade を保つ（novel-stage の動き）・壊れた Json は `JsonError`・`markOr` は fallback。
- 回す場所: `bench/dialogue_sample` で `bin/fge plugin add backdrop` して `make test-…`（`CheckCopies` の見張りも効く）。

### 段 2: novel-stage を消し、README と案内を直す（担当 2・段 1 の後）

- `plugins/novel-stage/` を消す（`git rm`。使う所が無いので写しの片付けは要らない）。
- `plugins/README.md` の一覧: `novel-stage` の行を消し、`backdrop` の行を足す。「選ぶ」の文（舞台一式なら novel-stage…）を消し、代わりに「ノベルとしてそろえる」の 1 段落: `conversation ＋ backlog ＋ auto-skip ＋ portraits ＋ message-page ＋ backdrop ＋ save-slots`、hooks#command で各プラグインの `…OfArgs` へ振り分ける形・`snapshot`/`reset` で 3 本の Json を 1 つの object に合わせる形・環境音と fx は名前を World に持ち・揺れは `CameraRig`。
- 各 plugin.json の `usage`: backdrop に conversation と使う 1 行（`hooks#command` の `bg` で `Backdrop.showOfArgs` → `show`・Silent なら `settle`・`snapshot` に `markToJson`）。portraits・message-page の usage は今のまま。
- `bin/fge plugin check`・`make lint`（jargon）・api-digest の再生成（plugins が入っていれば）。
- `bench/novel_plugin/baseline` や plans の notes に novel-stage の名前が残っていないか確かめる（今は `plans/novel-tape-plugins.notes.md` の昔の案の表だけ。履歴なので直さない）。

### 段 3（任意・人の決め次第）: 見本へ写す例

人が作り中の見本が使う時、hooks の振り分けと snapshot の合わせ方を見本の側に書く（この計画では触らない・頼らない。§0 と同じ）。

## 4. 人に聞く事

- **Q1**: novel-stage（別のセッションが足した・使う所なし・テストはどこでも回っていない）を消して、背景だけ `backdrop` へ移す案 C で良いか。「1 本足せばノベルがそろう」入口を残したいなら案 A（ただし novel を名乗る束ね役になる）。
- **Q2**: 名前 `backdrop`（`Plugin.Backdrop`）で良いか。候補: `background`。ゲームの方は `Backdrop`・`BackdropDoc` を使っているのでそろえた。
- **Q3**: 窓を隠す（novel-stage の `WindowMode.Off`）を message-page に入れるか。今の案は §6.1 の決め通りゲーム（見本）に残す。RPG のメッセージウィンドウでも「窓を閉じる」は要るので、`Page` に `visible = Bool` を足す手もある。
- **Q4**: NVL の行の既読（novel-stage の `wasRead`）を message-page の `Line` に足すか。今の案は足さず、描く時に `Backlog` から `source` で引く（message-page を backlog に頼らせない）。既読の色を変えるゲームが多いなら `read = Bool` の欄を足す。
- **Q5**: 揺れ・フラッシュ・fx・環境音を、プラグインにせず見本へ書く線引きで良いか（揺れは `CameraRig` がもう持つ・他は字 1 つで規則が無い）。
- **Q6**（確かめ）: novel-stage を足したセッションが、これを前提に見本や別の作業を進めていないか。進めていれば、消す前にそちらへ知らせる。
