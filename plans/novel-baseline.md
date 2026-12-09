# novel-baseline — ライブエディタのためにゲームへ書いた物とノベルの基本の直しを、engine のコアとプラグインへ移す（計画・③ 直し後）

前の段の調べ: `~/Desktop/flix-novel-editor/plans/editor-features-upstream.notes.md`（以下「調べ」）。レビュー: `plans/novel-baseline.review1.md`（72 点）。
人の決め（12-09）: `templates/sound-novel-starter` は使わない。ノベルは engine のコア ＋ プラグイン ＋ 最低限の見本（人が別で作り中・この計画は触らない・頼らない。見本が使う口を用意するだけ）。

## 人への問い（先に読む・詳しくは §11）

| 問い | 今の案 | レビュー役の意見 |
|---|---|---|
| Q1: 立ち絵と頁を 2 本に分けるか、1 本の `novel` にするか | `portraits`・`message-page` の 2 本・どちらも親なし | 2 本に賛成（2 本とも conversation から独立させる条件 → 満たした） |
| Q2: 名前 `portraits`／`message-page`（`Plugin.Portraits`／`Plugin.MessagePage`）で良いか・小物も portraits か | この名前・小物は `Kind.Prop` で portraits | 名前はこれで良い・小物も portraits で良い（出し入れの規則が同じ） |
| Q3: `/vars` を `App.withYarnVars` でなく `YarnStorage.varsHandler` ＋ `App.onRequest` にして良いか | `App.onRequest("/vars", YarnStorage.varsHandler(access))` | 賛成（App に Yarn を知らせない） |
| Q4: `<<text lock=>>` と動き（`from= to= x= y= scale= alpha=`・`<<move>>` の本体）をゲームに残して良いか | ゲームに残す・`hideCues(…, delay)` は口に残す | 賛成（delay を残す条件 → 満たした） |
| Q7: `/duck` を全部のバス・`bus=` で絞る・無いバスは `missing=` に、で良いか | 要求の時に具体的なバス名の `Set[String]` へ解決（空 = 下げていない）・書いた名前が全部無ければ何も下げない | 賛成。条件「全部を空の集合で表さない」→ ③' の直しで満たした |

## 0. 全体の形（先に読む）

| 層 | 置く物 | 判断の軸 |
|---|---|---|
| engine_world（コア） | Yarn のノードの行の一覧（`YarnLines`）・台詞の直し（`YarnPatch`）・status の語・`/vars` の handler・`/duck` の既定のルート・`Yarn.mapLines` | Yarn を使うゲームならジャンルを問わず要る（RPG の会話・3D の会話・Tape の頁）。ノベルの見た目を知らない |
| プラグイン `conversation`（既存・直す） | 行＋storage で始める口 | 会話の流れ一般 |
| プラグイン `portraits`（新規・親なし） | 立ち絵（と小物）の層: 出し入れ・位置・同じ名前を 2 つ・`hide at=`・遅れて消す・話し手を前へ・聞き手を暗く／色へ寄せる・Json 化・`<<show>>` `<<hide>>` の引数の表 | 会話の横に絵を出すゲーム一般（ノベル・RPG の会話の立ち絵・3D の会話の上の 2D の顔） |
| プラグイン `message-page`（新規・親なし） | メッセージウィンドウの頁: ADV／NVL・頁に積む・めくる・行ごとの字の倍率・`<<text size= speed= align= at=>>`・NVL の頁に入るか・Json 化 | 文を窓に積んで出すゲーム一般（ノベル・RPG のメッセージウィンドウ・UI のログ） |
| ゲーム | 描く物（Render・シェーダー・色の調子・息の揺れ・背景に付く絵・tween の動き）・Doc の画風とレイアウトの値・自前の読み進め（NovelBeat）・字送り | 画風はゲームごとに決め直す |

名前は業界の語から: portrait（会話の立ち絵。RPG・ノベルの両方で通じる）・message window／page（Ren'Py の NVL の page・RPG のメッセージウィンドウ）・patch・mute。「novel」という 1 本のプラグインにはしない（§6.0・Q1）。

前提として押さえる事実:
- ゲーム（flix-novel-editor/game）は **conversation プラグインを使っていない**。自前の読み進め（`World.Read#talk = YarnRunner.Runner`・`NovelBeat`・`WorldRead` 825 行）で動く。だから新しい 2 本のプラグインは **conversation から独立**させ（`requires=[]`）、純粋な関数だけを口にする。conversation で組む見本は、hooks の中から 1 行で呼ぶ（例は各 plugin.json の usage）。
- web の命令口（`web-serve push {"op":"rd"}`）も `App.Internal.DevTools.pollPage` から `App.RemoteDebug.handleRemote` を通る（デスクトップは `answerRemote` から同じ handleRemote）。既定のルートを handleRemote に足せば両方に効く。
- engine の `ContentHash.fnv1aStep` は 64bit の 1 段で、Tape の頁・エディタの `fnv1a`（UTF-8 の 32bit・16 進 8 桁）とは別物。
- `plugins/` は単体ではコンパイルされない。テストは `bench/*/` の写しで回る（conversation は `bench/dialogue_sample` の写し。`CheckCopies` が写しと元の一致を見張る）。

---

## 1. 行の一覧と台詞の差し替え → engine_world `YarnLines`・`YarnPatch`（新規 2 つ）

ノードの行の見方（直しに限らず、conversation の始まりやエディタの「ここから遊ぶ」も使う）と、直しそのものを分ける。

### 1a. `YarnLines`（`engine_world/src/YarnLines.flix`・テスト `engine_world/test/TestYarnLines.flix`）

```flix
mod YarnLines {
    /// ノードの 1 行（台詞とコマンドの行。Yarn Spinner の line = 台詞の行より広い）。
    /// text = 台詞の文か "<<名前 引数…>>"。say = 台詞なら Some。
    pub type alias Row = { line = Int32, text = String, say = Option[Yarn.Line] }

    pub def rowsOf(node: Yarn.Node): List[Row]                    // 選択肢・<<if>> の中も書いた順。<<set>>・<<stop>> は載せない
    pub def fileRowsOf(file: String, program: Yarn.Program): List[Row]
    pub def textHashOf(text: String): String                     // UTF-8 FNV-1a 32bit・16 進 8 桁（Tape の頁・エディタと同じ）
    pub def startLineOf(rows: List[Row], line: Option[Int32], at: Option[String]): Int32
    pub def sayLineBefore(rows: List[Row], line: Int32): Option[Int32]  // line がコマンドの行で前に台詞があれば、直前の台詞の行
}
```

- 分け方: **木を替える物は Yarn（`Yarn.mapLines`）・見方は YarnLines**。
- `textHashOf` は `at=`（始める行の確かめ）と `was=`（直しの確かめ）の両方が使うので YarnLines に置き、YarnPatch はこれを呼ぶ。
- Yarn.flix 本体に入れない理由: Yarn は木の型と読み込みの mod で、行の一覧とハッシュは見方の層。`Yarn.nodeAtLine` は前例だが、ハッシュまで入れると Yarn が太る（Yarn に直に入れる案は ② で見直してよい）。

### 1b. `YarnPatch`（`engine_world/src/YarnPatch.flix`・テスト `engine_world/test/TestYarnPatch.flix`）。足す口 1 つ: `Yarn.mapLines`

```flix
mod YarnPatch {
    /// 当てる直し。外から作らせない（非 pub enum + pub type alias）。
    pub type alias Patch = PatchOf   // 中身: lines = Map[Yarn.Source, String]・speakers = Map[Yarn.Source, String]・edited・quiet・skipped

    pub def none(): Patch
    pub def fromArgs(startFile: String, program: Yarn.Program, args: Map[String, String]): Patch  // edit./was./spk./@file/banner。他の鍵は見ない
    pub def applyLine(patch: Patch, line: Yarn.Line): Yarn.Line   // 直しの無い行はそのまま。parts も Literal へ替える
    pub def applyTo(patch: Patch, program: Yarn.Program): Yarn.Program  // = Yarn.mapLines(applyLine(patch))。元の program は替えない
    pub def isEdited(patch: Patch): Bool       // edit.* を受けた
    pub def isQuiet(patch: Patch): Bool        // banner=off（直した印を出さない）
    pub def skippedOf(patch: Patch): Int32     // 前の文が合わず当てなかった数
}
// Yarn に 1 つ:
pub def mapLines(f: Yarn.Line -> Yarn.Line, program: Yarn.Program): Yarn.Program  // Say と Choice の行全部
```

- 中身はゲームの `ScriptEdits`（129 行）を移す。名前は動詞の表へ（`fnv1a`→`YarnLines.textHashOf`・`applyFileArgs`→`fromArgs`・`editLine`→`applyLine`）。鍵は `(String, Int32)` から `Yarn.Source` へ。
- `banner` は解析だけ（`isEdited`・`isQuiet`）。バナーを描くのはゲーム。

**決まり: 直しは毎回、元の Program から当てる。** エディタは頁が読んだ時の字からの差と、元の字の hash（`was.`）を毎回まとめて送る。当てた Program で元を上書きすると、2 回目の始まりで `was.` が合わず全部 skipped になる。だから:
- 元の Program（ゲームなら `Res#dialogue`）は替えない。`fromArgs` は始まりのたびに元の Program から作り、Patch（か `applyTo` で作った Program）は元と別の欄に持つ。
- ゲームの今の形（`Res.withScriptEdits` で Applied を別に持ち、出す時に `applyLine`）はこの決まりどおり。
- conversation で組む見本の例（usage に 1 行）: World に `talkProgram = YarnPatch.applyTo(patch, res#dialogue)` を持ち、`Conversation.openAtWith(storage, w#talkProgram, …)` へ渡す。始まりの度に `res#dialogue` から作り直す。

### 取り決めを 1 つにする（Go の Tape の頁）

- 書式の本文を `docs/live-device.md` の新しい節「talk の始まりの引数（直しを当てて遊ぶ）」に 1 つだけ書く: `talk=<node>`・`line=<行>`・`at=<前の文の hash>`・`edit.<行>[@<file>]=<後の文>`・`was.<行>[@<file>]=<前の文の hash>`・`spk.<行>[@<file>]=<話し手の id>`・`banner=off`・`$名前=値`。コマンドの行の文は `"<<" + 名前と引数を空白で連ねた物 + ">>"`。
  - エディタは `@<file>` を必ず付け `at=` は送らない。`at=` は Tape の頁だけが送る、と書く。
  - 頁を開き直す URL の形（`?talk=…&line=…&$a=…&r=…&ed=…`。最初の鍵が始まりの名前）と、知らない鍵（`r`・`ed`・`name`）は直しの解析が見ない事を書く。
  - telemetry の hello の `query` の任意の鍵（エディタは `ed=`）で頁を探せる事を 1 行書く（調べの表から落ちていた分）。
- `go/internal/tape/template.html` の `fnv1a` の横のコメントを「書式は docs/live-device.md・Flix 側は `YarnLines.textHashOf`」に替える（JS のコードは直さない）。
- 同じ値を確かめる組（文 → hash）を `testdata/yarn-lines/hash.json` に置き（空文字・ASCII・日本語・絵文字・改行入り）、Flix のテスト（`TestYarnLines`）と Go のテスト（`hash/fnv.New32a` で同じ表を読む。`go/internal/tape` の test）の両方で読む。JS は Go の New32a と同じ計算なので、Go のテストが頁側の見張りになる。
- Tape の頁が `l.cmd` に書く字と `rowsOf` のコマンドの字が一致するかを、Tape の既存の testdata の 1 本で確かめる（実装の段で最初に見る。違えば合わせる側は Flix）。

### テストの方針（元はゲームの TestScriptEdits の場合を写す）
- `textHashOf`: 上の表の全部が一致する。
- `startLineOf`: at なし → line・at が合う → line・合わない → 同じ文の行・どこにも無い → 0。
- `sayLineBefore`: コマンドの行 → 直前の台詞／台詞の行 → None／前に台詞が無い → None。
- `rowsOf`: 選択肢の行・`<<if>>` の中・`<<jump>>` が書いた順に載り、`<<set>>`・`<<stop>>` は載らない。
- `fromArgs`: was が合う行だけ当たる／合わない行は skipped に数える／台詞でない行（コマンド）には当てない／`@file` で別ファイルの行に当たる／`spk.` は話し手の付いた行だけ／`banner=off` で isQuiet／知らない鍵（`r`・`ed`・`name`・`talk`・`line`）は無視。
- **2 回続けて当てる**: 元の Program から `fromArgs` → 別の直しの args でもう一度元の Program から `fromArgs` → 2 回目も元の hash で当たり skipped は 0（上書きしない決まりの見張り）。
- `applyLine`: 直した行は text と parts が後の文・話し手が替わる／直しの無い行は同じ値。
- `applyTo`: 選択肢の行・`<<if>>` の中の行にも当たり、元の Program は同じ値のまま。

手間: 中（移すのは小。`Yarn.mapLines` と testdata と Go の test で中）。

---

## 2. status の語 → engine_world

| 語 | 口 | 置き場 |
|---|---|---|
| `vars=$a:1,$b:x` | `YarnStorage.statusWordOf(storage: Option[YarnStorage.Storage]): String` | `engine_world/src/YarnStorage.flix` |
| `talk=<node> line=<file>:<行>` | `YarnRunner.statusWordsOf(runner: Option[YarnRunner.Runner[c]], shown: Option[Yarn.Source]): String` | `engine_world/src/YarnRunner.flix` |

- 値の逃がし方（`%`→`%25`・空白→`%20`・`,`→`%2C`・`:`→`%3A`）はゲームの `YarnVars.escaped` と同じ。読んでいない時は `vars=`・`talk=`・`line=` と空のまま出す。
- `line=` は「実行器の位置」ではなく「画面に出している行」なので、`shown` は呼ぶ側が渡す（ゲームなら頁の今の行の `source`、conversation なら `view` の行の source）。`MessagePage.Line#source` を `Option[Yarn.Source]` にしたのはこのため（§6.3）。
- status の 1 行そのものはゲームが組む（`App.withStatusLine` の中で連ねる）。

テスト（元はゲームの TestYarnVars）: 値に空白・`,`・`:`・`%` が入る時の字／空の時の字／`line=` の形が `assets/talk/x.yarn:8`。**期待の字はエディタの `editor/test/live.test.ts` の `varsOfStatus`・`lineOfStatus` のテストが使う字と同じにする**（片方だけ変わったら気づけるように、docs/live-device.md の例にも同じ字を置く）。
手間: 小。

---

## 3. `POST /vars` を 1 行でつなぐ口 → engine_world

```flix
// YarnStorage に
pub type alias VarsAccess[w] = {
    programOf = w -> Yarn.Program,
    storageOf = w -> Option[YarnStorage.Storage],   // 読んでいない時は None（"error: 読んでいないので変数を書けない"）
    withStorage = (YarnStorage.Storage, w) -> w
}
pub def varsHandler(access: VarsAccess[w]): (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead}
```

ゲームは `|> App.onRequest("/vars", YarnStorage.varsHandler(access))` の 1 行。中は `withArgs`（宣言の型で読む・知らない名前は案つきで Err）を通すだけ。`$` で始まらない鍵は見ない。

- 調べの案は `App.withYarnVars` だったが、**App に Yarn を知らせない**ため handler を YarnStorage に置き、つなぐのは既存の `App.onRequest` にする。`vars=` を status へ自動で足す案も取らない（`withStatusLine` は 1 本の関数で、足す順に意味が出る）。→ Q3。
- lens は engine に前例の無い語なので `VarsAccess` にした。
- **答えの字は `ok` ちょうど**（`App.onRequest` の `ok\n`。エディタは 1 行目が `ok` ちょうどかで成否を見る）。字を足さない、と docs/live-device.md に書く。
- テスト: 宣言の型で書き換わる／宣言の無い名前は Err（案つき）／storageOf が None の時は Err／数でない値を数の変数へは Err。

手間: 小。

---

## 4. `POST /duck?on=` → App の既定のルート（ゲーム側 0 行）

- 要求: `POST /duck?on=1|0[&bus=a,b]`。**既定は「ミキサーの全部のバス」**。`bus=` で絞る。**要求を受けた時に**、`App.Internal.RecFields.mixerOf(r)`（`Option[w -> AudioMixer.Mixer \ ef]`・handleRemote の効果の中で呼べる）で今のミキサーを見て、具体的なバス名の集合へ解決する。ミキサーに無い名前は掛けず（`AudioMixer.withBusVolume` は無いバスを足すため）、答えの `missing=` に出す: `ok duck=on buses=bgm,ambience missing=music`。Err にはしない。**`bus=` に書いた名前が全部無い時は何も下げず** `ok duck=off missing=music` と答える（空の集合を「全部」と読まない）。
- 目的は「外の道具（エディタ・Studio）が音を出す間、ゲームの音を 0 にする」。試聴中に全部を黙らせて困らない。バスの名前はゲームごとに違う（rpg-starter は music・sfx・ui、tidepool は ambience・sfx・ui）ので決め打ちしない。
- 置き場:
  - 照合: `App.RemoteDebug.handleRemote` の既定のルートの表に `("POST", "/duck")`（デスクトップの answerRemote と web の pollPage が同じ道を通る）。
  - 印: **`remoteHold` と同じ道で持つ**。`RemoteNext` に `ducked = Set[String]`（要求の時に解決した具体的なバス名・**空 = 下げていない**。「全部」を空で表さない）を足し、`answerRemote`・`pollPage`・`perfOutcome`（remoteHold を書く 3 か所と同じ）が `App.Internal.DevTools.StateRec#ducked` へ書き、`App.Internal.Runner.playAudio` が読んで `applyAudio` へ渡す。**World にも Res にも持たない**（World はセーブと決定性の要約に入る。ゲームの `Duck` の WhyNot と同じ理由）。
  - 掛ける所: `App.Internal.Output.applyAudio` で `mixerOf(after)` を取った後、下げるバスに `AudioMixer.withBusVolume(bus, 0.0)` を掛ける。下がり方は AudioMixer の今の `transitionSeconds` でなめらかに（ゲームの今の動きと同じ）。
  - `withMixer` を繋いでいないゲーム: `error: withMixer を繋いでいないので下げられない`。画面なし（App.Headless）: `ok`（音が無いので何もしない）。
- 用語: AudioMixer の `ducks`（サイドチェインで他のバスが鳴る間だけ下げる）とは別物で、実際は 0 まで下げる（mute）。エディタの URL は替えないので口は `/duck` のまま。`/help` の一覧と docs/live-device.md に「AudioMixer の ducks とは別。外の道具が音を出す間、ゲームのバスを 0 へ」と書いて取り違えを止める。
- 答えの字: エディタは `startsWith("ok")` で見るので `ok duck=on …` に増やしてよい（② で確かめ済み）。
- 既定のルートは `onRequest` より先に照合されるので、ゲームが自前の `/duck` を残すと死んだコードになる → 移す時に消す。
- テスト（元はゲームの TestDuck）: handleRemote に `POST /duck?on=1` を渡すと ducked がミキサーの全部のバス名の集合／`bus=bgm` で `{bgm}`／`on=0` で空／**`bus=music` をミキサーに music が無いゲームへ送ると ducked は空のまま（何も下げない）で答えに `missing=music`**／`on` が無い・知らない字は Err／ミキサーに無いバスは**バスを足さず**答えの `missing=` に出る／`applyAudio` の純粋な部分（ミキサーにバスの音量 0 が掛かる）を関数に切り出して確かめる（音は鳴らさない）。
- 手間: 中（RemoteNext・StateRec・playAudio へ欄を通す所が数か所）。

---

## 5. conversation プラグイン（`plugins/conversation/src/Plugin/Conversation.flix`）

```flix
/// openAt と同じだが、変数と訪れた数を storage から始める（行から始める＋$変数）。
pub def openAtWith(storage: YarnStorage.Storage, program: Yarn.Program, node: String, line: Int32,
                   now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                   w: { conversation = State[c] | r }): { conversation = State[c] | r }
```

- `openAt` は `openAtWith(YarnStorage.empty(), …)` に書き換える（中は `YarnRunner.startAtWith`）。
- **「コマンドの行なら直前の台詞から流す」は口を足さず、usage の例にする**（人の決め）。plugin.json の `usage` と mod の頭の例に 2 行:
  `YarnLines.sayLineBefore(YarnLines.rowsOf(node), line)` が Some(prev) なら `openAtWith(storage, program, name, prev, …)` の後に `advance` を 1 回（その時の Replay は Live なので、続くコマンドが takeCommands に出る）。None なら `openAtWith(…, line, …)`。
- 直しは conversation に足さない: 呼ぶ側が `YarnPatch.applyTo(patch, 元の program)` を渡す（§1 の決まり）。status・`/vars` も conversation に口を足さない（`storageOf` と §2・§3 で足りる）。
- `bench/dialogue_sample` の写しは `plugin add conversation --force` で揃える（写しは直に直さない）。
- テスト（`plugins/conversation/test/TestPluginConversation.flix`・`bench/dialogue_sample` で回る）: openAtWith で `$変数` が入り行が出る／usage の例の手順（sayLineBefore → openAtWith → advance）でコマンドの行を渡すと、そのコマンドが takeCommands に Live で 1 回出て次の台詞で止まる。
- **始める前に待つ事**: 作業ツリーの `plugins/conversation`・`backlog`・`save`・`save-slots` の src と test に未コミットの変更がある（別の担当の仕事）。それが入ってから始める（§8）。
- 手間: 小。

---

## 6. 立ち絵と頁のプラグイン（新規 2 本）— 計画の中心

### 6.0 なぜ 2 本に分け、どちらも「novel」と名乗らないか

- 立ち絵の層は RPG の会話（窓の横の立ち絵）・3D の会話（3D の上の 2D の顔）でも同じ物が要り、頁は RPG のメッセージウィンドウ・UI のログでも要る。片方だけ欲しいゲームが多いので分ける。
- 2 本とも conversation から独立（`requires=[]`）。conversation を使わない今のゲームへ `plugin add` しても 418 行の conversation が写らない。conversation と使う時は hooks の中から 1 行で呼ぶ。
- 「ノベルとしてそろう」は、見本が `conversation ＋ backlog ＋ portraits ＋ message-page ＋ save-slots` を足すことで満たす（scope guide に novel を入れない記憶の決まりとも合う）。

### 6.1 線引き（プラグインに入れる／ゲームに残す）

| 物（今のゲームの置き場） | 行き先 | 理由 |
|---|---|---|
| Figure・Layer・Shown・Leaving・Cue（Show/Hide）・apply・settle・prune・resolve・targetOf（Cast） | portraits | 出し入れの規則は画風と無関係 |
| 同じ名前を 2 つ並べる（addsTwin・matching）・`hide at=`（HideCue#slot・hideAtCues）・hideAllCues・hiddenNamesOf | portraits | 今回直した不具合そのもの。どのゲームにも要る |
| 遅れて消す（HideCue#delay。`<<move to=>>` が端まで動かしてから消すのに使う） | portraits | `<<move>>` の動き自体はゲームだが、消す時刻の規則は層の物 |
| 表情を替える時に前の形を敷く（recast・Under）・消える途中の濃さ（leave・leavingAlpha）・ease の曲線 | portraits | 同上 |
| 今の話し手（今は Stage の `cast.speaker` とその時刻） | portraits の State へ移す | 明るさの時間の進みが話し手の替わった時刻に依るので、層と同じ所に持つ |
| 話し手を前へ（shownOrderOf）・話していない人を暗く・聞き手を色へ寄せる（brightnessOf・listenerTint・Highlight・Narration） | portraits（**値**を返す） | 何を暗くするかは規則。どう暗くするか（シェーダー）はゲーム |
| Mark・markToJson・markFromJson（セーブとバックログ） | portraits | 保存の形を揃える |
| 位置の矩形（rectOf: slot の x・bottom・height と項目の aspect・scale → 画面の矩形） | portraits | 足元を据える置き方は業界の定番。画面の大きさは引数 |
| `<<show 名 表情 at= time= ease=>>`・`<<hide 名\|all at= time= ease=>>` の引数の表と Cue への読み | portraits | 書式を揃えると vocab とエディタの補完が全部のゲームで同じになる |
| `from= to= x= y= scale= alpha=` の動き（withMotion・PropertyTween・Stage の actor.*）と `<<move>>` の本体 | ゲーム（引数の表を足せる口を用意） | 動きはゲームの舞台の値の持ち方による（Q4） |
| Env・Transform・Tone・Light・pictureSpec・figureItem・息の揺れ・tiltOf・背景に付く絵（Attach）・hideWindow・propsOnPage・markers | ゲーム | 画風・描き方 |
| CastDoc の標準の欄（cast・props・slots・fadeSeconds・fadeEase・highlight）の読み | portraits（`configOf`・`configOr`） | Doc の書式を揃える。ファイルの名前・置き場はゲームが渡す |
| CastDoc のゲームだけの欄（attach・hideWindow・propsOnPage・markers・portraitSlots・slideDistance） | ゲーム（同じ JSON からゲームが読む） | 画風・レイアウト |
| Page.Line・Page・NextLine・show・turn・clear・isFullFor・latestFitting・toJson/fromJson | message-page | ADV/NVL の積み方は規則 |
| 行ごとの字の倍率（Line#scale）・`<<text size=>>` で戻しても出た行の大きさを保つ | message-page | 今回直した不具合 |
| NVL の頁に入るか（fitsNvl・Page.rowsOf の目安） | message-page（行の数を数える関数は引数・目安の既定を持つ） | フォントの幅はゲームの物 |
| `<<text size= speed= align= at=>>` の引数の表と、今の字の置き方（TextStyle） | message-page | 書式を揃える |
| `<<text lock=>>`（押しても送らない秒） | ゲーム | 入力の扱い（Q4） |
| 文字送り（UiTypewriter の reveal・step・revealAll・isDone・visibleCount） | **プラグインに持たない** | conversation がもう持つ。2 か所で字送りを回さない。今のゲームは reveal と 4 関数を World.Read の欄と WorldRead へ移す（約 +20 行。§9） |
| `<<window 型>>` の型の名前（theme.json の windows） | ゲーム（型 → Mode を引いて `MessagePage.withMode`） | 窓の見た目の名前はゲームの Doc |
| ViewText（縁取り・枠・帯・覆い・縦の頁の置き方） | ゲーム | 画風 |

### 6.2 `plugins/portraits`（Plugin.Portraits）

`plugin.json`: `name=portraits`・`code=copy`・`uses=["core"]`・`requires=[]`。

```flix
pub mod Plugin.Portraits {
    pub enum Kind with Eq, Order, ToString { case Character case Prop }
    pub type alias Figure = { name = String, face = String, slot = String }
    pub type alias Slot   = { x = Float64, bottom = Float64, height = Float64, exclusive = Bool }
    pub type alias Entry  = { label = String, aspect = Float64, scale = Float64, face = String, slot = String, faces = List[String], layer = Int32 }
    pub type alias Highlight = { dim = Float64, seconds = Float64, voices = Set[String], narration = Narration, listenerTint = Option[Color] }
    pub enum Narration with Eq, ToString { case Brighten case Keep }
    pub type alias Config = { characters = Map[String, Entry], props = Map[String, Entry], slots = Map[String, Slot],
                              fadeSeconds = Float64, fadeEase = Curve.Ease, highlight = Highlight }
    pub type alias State[c] = …              // shown・leaving・speaker（今の話し手）・speakerSince
    pub enum Cue { case Show(ShowCue) case Hide(HideCue) }

    pub def empty(): State[c]
    pub def defaultConfig(): Config
    pub def configOf(json: Json): Result[Util.Json.JsonError, Config]   // 標準の欄を読む。形が違えば Err（Doc 由来なので JsonError・docs/error-handling.md）
    pub def configOr(fallback: Config, json: Json): Config     // 読めなければ Log.fellBack で 1 行言って fallback（docs/error-handling.md）

    /// コードから作る口（名前と省いた語）
    pub def showCue(config: Config, name: String, face: Option[String], slot: Option[String], seconds: Option[Float64]): Result[String, Cue]
    pub def hideCues(config: Config, name: Option[String], slot: Option[String], seconds: Option[Float64], delay: Float64): Result[String, List[Cue]]
                                                               // name=None で全部・slot だけで その位置・両方で その位置の 1 人。delay 秒の後から消す
    pub def withEase(ease: Curve.Ease, cue: Cue): Cue
    pub def apply(now: Clock.Time[c], cue: Cue, st: State[c]): State[c]
    pub def withSpeaker(now: Clock.Time[c], speaker: Option[String], st: State[c]): State[c]   // 台詞の行で呼ぶ（地の文は Narration に従う）
    pub def settle(st: State[c]): State[c]
    pub def isTwinShow(cue: Cue, st: State[c]): Bool           // 同じ名前の 1 人目を残したまま 2 人目を足す show か（旧 addsTwin）
    pub def hiddenNamesOf(cues: List[Cue], st: State[c]): List[String]
    pub def isShown(name: String, st: State[c]): Bool

    /// 描く元の一覧（重ね順の小さい順）。描くのはゲーム。
    pub type alias Placed = { kind = Kind, figure = Figure, alpha = Float64, focus = Float64, tint = Option[Color], order = (Int32, Int32), leaving = Bool }
    pub def view(now: Clock.Time[c], config: Config, st: State[c]): List[Placed]   // focus = 1 話し手 … 1-dim 聞き手
    pub def rectOf(screen: { w = Float64, h = Float64 }, slot: Slot, entry: Entry): Rect2.Rect2

    pub def markToJson(st: State[c]): Json
    pub def markFromJson(json: Json): Result[Util.Json.JsonError, State[c]]  // 旧形 "prop" も読む。黙って既定へ替えない
    pub def markOr(fallback: State[c], json: Json): State[c]  // 読めなければ Log.fellBack で 1 行言って fallback（configOr と同じ形）

    /// <<show>>・<<hide>> の引数の表と、読んだ引数からの Cue。docPath = vocab.json から見た Doc の場所（DocRef の名前の元）。
    /// 表をゲームの引数（from= x= …）と連ねて YarnCommands.spec に渡す。
    pub def showParams(docPath: String): List[YarnCommands.Param.Erased]
    pub def showCueOfArgs(config: Config, args: YarnCommands.Args): Result[String, Cue]
    pub def hideParams(docPath: String): List[YarnCommands.Param.Erased]
    pub def hideCuesOfArgs(config: Config, args: YarnCommands.Args, delay: Float64): Result[String, List[Cue]]
}
```

- 時計は `Clock.Time[c]` で受ける（今のゲームは `Stage.Story` に固定）。
- `focus` と `tint` で返し、明るさ・色の掛け方はゲームのシェーダー。今のゲームの `brightnessOf` は `1 - dim × (1 - focus)` で同じ値に戻せる。
- 作る口は 2 組: コードから名前で作る `showCue`／`hideCues` と、コマンドの引数から作る `showCueOfArgs`／`hideCuesOfArgs`（中で前者を呼ぶ）。違いを `OfArgs` で名前に出した。
- `Param` の手（`Param.Opt`）を外へ出さないため、表（`List[YarnCommands.Param.Erased]`）と読む関数を組にして返す（手は mod の中に閉じる）。
- conversation と使う時（usage の例）: ゲームの `hooks#command` の中で `showCueOfArgs`／`hideCuesOfArgs` → `apply`、`hooks#line` の中で `withSpeaker`。adapter を持たせない理由: コマンドの名前の表はゲームが他のコマンドと 1 つに束ねるので、portraits が hooks#command を丸ごと受け持つと他のコマンドを捌けない。

テスト（`plugins/portraits/test/TestPluginPortraits.flix`・ゲームの Mod を引かない）:
- **回す場所**: `bench/dialogue_sample` で `bin/fge plugin add portraits` して写し、`make test-…`（dialogue_sample の門）で回す。写し先があるので `CheckCopies` の見張りも効く。
- **場合の元**: ゲームの TestCast（と Commands の show／hide／move のテスト）の場合を写し、口がゲームの使い方に足りる事をこの計画の中で確かめる（ゲームを移すのは別の計画。足りない口が見つかればこの計画で足す）。
- 同じ名前を別の位置に show すると 2 人並び（isTwinShow が真）、位置を省いた show は両方の表情を替える。
- `hide 名 at=右` は右の 1 人だけ消え、`hide at=右` は右の全部、`hide all` は全部。
- `hideCues(…, delay=0.5)` は 0.5 秒の間は濃さが変わらず、その後に消え始める（`<<move to=>>` の使い方）。
- exclusive な位置に別の人を出すと前の人が leaving になる。
- 表情を替えると前の形が下に敷かれ、seconds の後に消える。settle で途中が消える。
- withSpeaker の後の view で、話し手の order が前・focus が 1、聞き手の focus が 1-dim・listenerTint があれば tint が入る。Narration.Keep の地の文では前の話し手のまま。
- markToJson → markFromJson で同じ並び（重ねの途中は終わりの形）。旧形 "prop" を読む。形の違う Json は Err（JsonError）・markOr は fallback。
- configOf: 欠けた欄は既定・形の違う欄は Err。configOr: 壊れた JSON で fallback が返る。
- showCueOfArgs／hideCuesOfArgs: 知らない名前・表情・位置は Err（直し方の 1 行）。

手間: 中〜大（移す行は約 300。型の時計を一般にする所とテストで大きい）。

### 6.3 `plugins/message-page`（Plugin.MessagePage）

`plugin.json`: `name=message-page`・`code=copy`・`uses=["core"]`・`requires=[]`。

```flix
pub mod Plugin.MessagePage {
    pub enum Mode with Eq, ToString { case Adv case Nvl }
    pub type alias Line = { speaker = String, speakerId = String, text = String, rubies = List[RichText.Ruby],
                            source = Option[Yarn.Source], scale = Float64 }   // source = 選んだ選択肢のログ行などは None
    pub type alias TextStyle = { size = String, align = Option[String], place = Option[String], speed = Float64 }
    pub type alias Page = …    // lines（積んだ行・古い順）・current・next（Append/NewPage）・mode・style
    pub type alias Config = { textSizes = Map[String, Float64], quotes = Bool }

    pub def empty(): Page
    pub def lineOf(config: Config, name: String, line: Yarn.Line, page: Page): Line   // 今の style の倍率を行に書き出す
    pub def show(fits: List[Line] -> Bool, line: Line, page: Page): Page            // ADV は置き換え・NVL は積む／入らなければめくる
    pub def isFullFor(fits: List[Line] -> Bool, line: Line, page: Page): Bool
    pub def turn(page: Page): Page                      // 場面が変わった: 次の行から新しい頁
    pub def clear(page: Page): Page                     // <<window clear>>
    pub def withMode(mode: Mode, page: Page): Page      // ADV/NVL を替えると頁をめくる
    pub def withStyle(style: TextStyle, page: Page): Page
    pub def makeFits(maxRows: Int32, rowsOf: Line -> Int32): List[Line] -> Bool     // 行の列が maxRows 行に入るかの述語を作る
    pub def computeRows(size: Float64, rubySize: Float64, maxWidth: Float64, line: Line): Int32  // 全角 = size・半角 = size/2 の目安
    pub def toJson(page: Page): Json
    pub def fromJson(json: Json): Option[Page]

    /// <<text size= speed= align= at=>> の表と読み（lock= はゲームが足す）
    pub def textParams(docPath: String): List[YarnCommands.Param.Erased]
    pub def styleOfArgs(config: Config, args: YarnCommands.Args, page: Page): Result[String, TextStyle]

    /// 行を受けて頁に積む 1 行（conversation の hooks#line から `(_, l, w) -> MessagePage.recordLine(config, fits, l, w)` と包んで呼ぶ）
    pub def recordLine(config: Config, fits: List[Line] -> Bool, line: Yarn.Line, w: { page = Page | r }): { page = Page | r }
}
```

- 字送りは持たない（6.1）。見えている字の数は呼ぶ側が渡す（conversation なら `Conversation.view(w)#visible`、今のゲームなら自前の reveal）。
- `scale` は行を作った時の倍率を焼き付ける（`<<text size=>>` を戻しても出した行の大きさは変わらない ＝ 直した不具合）。
- `Line#source` は `Option[Yarn.Source]`（§2 の `statusWordsOf` へそのまま渡せる。Json 化は "file:行" の字で今のセーブと同じ形を保つ。戻す時は**最後の `:` で割る**（パスに `:` が入る時のため））。
- conversation の `Replay` を型に書かないので親が要らない。Silent の当て直しでも頁に積むのが今のゲームの動き（積まないゲームは包む所で Replay を見て飛ばす）。

テスト（`plugins/message-page/test/TestPluginMessagePage.flix`）:
- **回す場所**: `bench/dialogue_sample` へ `plugin add message-page` して回す（portraits と同じ）。
- **場合の元**: ゲームの TestPage（と WorldRead の NVL の頁送り・`<<text size=>>` の行の倍率のテスト）の場合を写し、口が足りる事を確かめる。
- ADV は 1 行だけ・NVL は積む／入らない時にめくる（めくった後は新しい行だけ）／turn の後の行は新しい頁・今の行は残る／size を替えた後に作った行だけ倍率が変わる／withMode でめくる／toJson → fromJson で同じ（今の行は出し終えた形・source が戻る。`:` を含むパスの source も最後の `:` で割って戻る）／知らない size は Err／makeFits が maxRows ちょうどで真・1 行超えで偽。

手間: 中（移す行は約 150 ＋ style）。

### 6.4 conversation との関係

- 2 本とも conversation を知らず、conversation も 2 本を知らない。依存は無い（backlog は親を持つが、それは Conversation.Mark を行に持つため。2 本は持たない）。
- 繋ぐのはゲーム（か見本）の hooks の中の 1 行。例は各 plugin.json の `usage` と mod の頭の例に書く。
- 3D の会話・RPG の会話: conversation ＋ portraits だけ、または conversation ＋ message-page（ADV）だけで組める。conversation を使わないゲーム（今の flix-novel-editor/game）も同じ口で使える。

---

## 7. project.json の `sounds[].label`・`textures[].label`

- 欄の正は **各テンプレートの `project.schema.json`**（Studio のフォーム）。docs に新しい表は作らない。
- `templates/game-starter/project.schema.json` と `templates/game-starter-3d/project.schema.json` の `sounds`・`textures` の fields に `label`（任意・字・「人に見せる名前。エディタ・Studio の一覧に出す。ゲームのコードは読まない」）を足す。ほかのテンプレ（hd2d・retro3d・rpg・tidepool・sound-novel）は直さず、notes の一覧に書くだけ（記憶の決まり）。`bench/dialogue_sample/project.schema.json` は写し方を実装の段で見る。
- `docs/audio.md` の「project.json の sounds」の表に `label` の 1 行だけ足す（スキーマへの案内つき）。
- 読み手を壊さない事を確かめる: Studio の保存が知らない欄を残すか（残さなければスキーマに足した事で残るようになるかを見る）・`ProjectLoader`（Flix）・Go の `webSound`/`webTexture`（`DisallowUnknownFields` の読みに project.json が入っていないか）・`go/internal/snd/sounds.go`（`snd build` が sounds を書き直す時に `label` を落とさないか）。落とすなら Go を直し、テストを 1 本足す。
- 書き出し（bundle.json）に label を載せない（ゲームが読まない）。
- 手間: 小（Go が欄を落とすなら小〜中）。

---

## 8. 順番と依存

**決まり**: java・make（flix の check・test）を回す担当は**同時に 1 人**（RAM の上限）。下の「並べてよい」は「**同じパッケージを触らないので、書く仕事が重ならない**」という意味だけで、java を同時に回してよいという意味ではない。java を回す時は担当どうしで時間をずらす。読むだけ・Go だけ・.md だけの仕事は並べてよい。

```
A: engine_world 本体（§1 YarnLines・YarnPatch・Yarn.mapLines・§2・§3）  ← 最初
B: engine_world App（§4 /duck: RemoteDebug・DevTools・Runner・Output）    ← A の後（同じパッケージ engine_world）
C: Go と文書（§1 の testdata と Go の test・§7・docs/live-device.md）      ← A と書く物が重ならない（Go の test は java ではないが、make を回すなら時間をずらす）
D: plugins/conversation（§5）                                              ← A の後 ＋ 作業ツリーの plugins の未コミットの変更（別の担当）が入った後
E: plugins/portraits（§6.2）                                               ← 書く物は A と重ならない。テストは bench/dialogue_sample で java を回すので A・B と時間をずらす
F: plugins/message-page（§6.3）                                            ← E と書く物は重ならない（D を待たない）。テストは bench/dialogue_sample なので E と時間をずらす
```

- E・F・D はどれも `bench/dialogue_sample` へ写して回すので、写しの更新とテストは 1 人ずつ。
- 最初の 1 歩は A（エディタが頼る書式の取り決めが固まる・他の全部の土台）。
- **ゲーム（flix-novel-editor/game）を新しい口へ移すのは別の計画**（人の決め）。この計画で確かめるのは、ゲームのテストの場合を engine とプラグインのテストへ写して口が足りる所まで（§1・§2・§4・§6 の「場合の元」）。

## 9. ゲームを移した時の行の見込み（別の計画の目安）

数えるのは「**ゲームが自分で持つ行**」（ゲームの src/ の、プラグインの写しを除いた行）。`code=copy` なので portraits（約 300＋α）・message-page（約 150＋α）はゲームの `src/Plugin/` に写る。ゲームのフォルダの総量では数百行しか減らない。

| ファイル | 今 | 移した後 | 中身 |
|---|---|---|---|
| ScriptEdits.flix | 129 | 0（消す） | YarnLines・YarnPatch へ |
| Starts.flix | 56 | 約 35 | talk は YarnPatch.fromArgs・YarnLines.startLineOf・sayLineBefore を呼ぶだけ。自前の読み進めなので openThrough は残す |
| YarnVars.flix | 24 | 0（消す） | status は `YarnStorage.statusWordOf`、/vars は `App.onRequest("/vars", YarnStorage.varsHandler(access))`（access 3 行は Game.flix へ） |
| Duck.flix ＋ Res.bgmDucked ＋ Controls.mixerOf の held ＋ Game の /duck 行 | 約 20 | 0 | App の既定のルート |
| Cast.flix | 492 | 約 220 | 描く所（Env〜groupsWhere）だけ残し、層の規則は Plugin.Portraits |
| CastDoc.flix | 248 | 約 100 | 標準の欄は Portraits.configOr。attach・hideWindow・propsOnPage・markers・portraitSlots・slideDistance は残す |
| Commands.flix（show・hide・move・text） | 約 120 | 約 80 | 引数の表の半分と Cue への読みが Portraits/MessagePage。動き（from・to・x…）・`<<move>>` の本体・lock は残す |
| Page.flix | 135 | 約 15 | MessagePage への別名と ThemeDoc.WindowKind → Mode の変換 |
| WorldRead.flix（showLine・fitsNvl・shownLineOf） | 約 30 | 約 15 | MessagePage.show・makeFits。shownLineOf は YarnPatch.applyLine |
| 字送り（Page から抜いた reveal と 4 関数） | — | 約 +20 | World.Read の欄と WorldRead へ |
| ViewText.flix | 331 | 約 325 | 行の倍率を Line#scale から読む所だけ |

合わせて、ゲームが自分で持つ行が約 750 減る見込み。

**エディタ（editor/server）**: 書式を 1 字も変えないので **変更なし**。`/vars` の答えは `ok` ちょうどのまま、`/duck` の答えは `startsWith("ok")` で読まれるので字を足してよい（② で確かめ済み）。

## 10. 層の決まりへの当て方

- engine_world に入れる物（YarnLines・YarnPatch・status の語・/vars の handler・/duck）は Yarn か音のミキサー一般の物で、ノベルの型（立ち絵・頁・窓）を 1 つも持たない。/duck の既定もバスの名前を決め打ちしない。
- engine（core）は触らない（fnv1a 32bit は YarnLines の中。ContentHash は 64bit の別物で混ぜない）。
- App は Yarn を知らないまま（§3）。/duck は AudioMixer だけを見る。
- ノベルに寄る物は全部プラグイン。プラグインは描く物を持たず、論理の一覧（view・Placed）を返す（conversation・backlog と同じ流儀）。2 本とも親を持たない。
- 早見表（`bin/fge guide`）にはプラグインの名前と 1 行だけ（`plugin list` の summary）。中身・口の表は入れない。

## 11. 人に聞く事（レビュー役の意見つき）

決めた事（問いから外した）: conversation に `openShowing` は足さず `openAtWith` と usage の例にする（§5）。ゲームを移す段は別の計画にし、この計画ではゲームのテストの場合を写して口が足りる事だけ確かめる（§8）。

- **Q1**: 立ち絵と頁を 2 本（`portraits`・`message-page`）に分ける案で良いか、1 本の `novel` にするか。
  レビュー役: 2 本に賛成。ただし 2 本とも conversation から独立させる条件で（→ 計画はその形にした）。
- **Q2**: 名前 `portraits`／`message-page`（Mod `Plugin.Portraits`／`Plugin.MessagePage`）で良いか。小物（Prop）も portraits に入れて良いか。
  レビュー役: 名前はこれで良い。小物は `Kind.Prop` として portraits に入れて良い（出し入れの規則が同じ）。
- **Q3**: `/vars` は App に `withYarnVars` を足さず、`YarnStorage.varsHandler` を `App.onRequest` で繋ぐ形に変えて良いか。
  レビュー役: 賛成（App に Yarn を知らせない）。名前は `varsHandler`（→ 直した）。
- **Q4**: `<<text lock=>>` と `from= to= x= y= scale= alpha=` の動き（`<<move>>` の本体）をゲームに残す線引きで良いか。
  レビュー役: 賛成。ただし `<<move to=>>` が使う hideCue の delay は口に残す（→ `hideCues(…, delay)` に残した）。
- **Q7**: `/duck` の既定を「ミキサーの全部のバス」にし、`bus=` で絞り、無いバスは足さず答えの `missing=` に出す形で良いか。
  レビュー役: 決め打ちせず、この形に。条件「全部を空の集合で表さない」（②'）→ ③' で、要求の時に具体的なバス名の `Set[String]` へ解決し（空 = 下げていない）、書いた名前が全部無ければ何も下げない形にして満たした。
