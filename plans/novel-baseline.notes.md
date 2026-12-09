# novel-baseline — 引き継ぎメモ

## ① 計画の下書き（終わり・opus）

計画: `plans/novel-baseline.md`。

### 調べて分かった事
- ゲーム（flix-novel-editor/game）は conversation プラグインを使っていない。自前の読み進め（World.Read#talk・NovelBeat・WorldRead 825 行）。→ 新しいプラグインの本体は conversation に頼らない純粋な関数にし、hooks への adapter を別に持たせる形にした。
- web の命令口（web-serve push の rd）は `App.Internal.DevTools.pollPage` → `App.RemoteDebug.handleRemote`。デスクトップと同じ道なので、/duck を既定のルートに足せば両方に効く。印は RemoteNext と Runner の状態に通す（World・Res に持たない）。音に掛けるのは `App.Internal.Output.applyAudio`（`mixerOf(after)` の後）。
- `App.onRequest` のルートは既定のルートの後に照合される（App.flix の doc）。ゲームの自前の /duck は移したら死ぬので消す。
- engine の `ContentHash.fnv1aStep` は 64bit の 1 段。Tape の頁（template.html の fnv1a）とエディタ（live.ts の fnv1a）は UTF-8 の 32bit・16 進 8 桁。YarnPatch が自前で持つ。
- Tape の頁は `talk=&line=&at=&edit.N=&was.N=` だけ作る（spk・@file・banner は作らない）。`at=` はコマンドの行なら `l.cmd` の hash → rowsOf のコマンドの字と一致するかを実装の段で最初に見る。
- エディタは status の `vars=`（%XX）・`line=file:行` を読む。値の真偽は Yarn.toText の字（True 等）。書式を変えなければエディタは 0 行。
- conversation の写しは bench/dialogue_sample にもあり（RichText のルビの差が 1 つ）。refactor の索引は plugins/ を引けず、bench の写しで show した。
- project.json の sounds は docs/audio.md に表がある。textures の表は docs に無い。Go の webSound/webTexture は未知の欄を無視する形（DisallowUnknownFields の一覧に exportweb_config.go が出たので、どの読みで使うかは実装の段で確かめる）。`go/internal/snd/sounds.go` が label を落とさないかも要確認。

### 迷った所
- 「novel プラグイン 1 本」でなく portraits と message-page の 2 本に分けた（汎用の形の記憶に合わせて）。人に Q1 で聞く。
- 字送り（UiTypewriter）を message-page に持たせなかった（conversation が持つ。2 か所で回さない）。ゲームは reveal を World.Read の欄へ出す手間が増える。
- `/vars` は App.withYarnVars ではなく YarnStorage.requestHandler ＋ App.onRequest にした（App に Yarn を知らせない）。Q3。
- 直しは conversation に hook を足さず、`YarnPatch.applyTo` で Program を書き換えて渡す形にした（`Yarn.mapLines` を足す）。
- 動き（from/x/y/scale/alpha）と `<<text lock=>>` はゲームに残した。Q4。
- 未確認: `YarnCommands.Field` の名前（spec の引数の型）。

### 担当の手数
- refactor: 約 30 回（engine 約 18・game 約 12）。outline は plugins/ と bench の写しで空（前の段と同じ）。
- .flix への grep: 約 6 回（App の既定のルートの字 `"/duck"` 等の文字列・remoteHandlers の欄・WebLayer の中の語を探した）。途中で hook に言われ、以後は refactor の search/show/usages に替えた。

## ② レビュー（終わり・opus）

レビュー: `plans/novel-baseline.review1.md`。総合 72 点（仕様漏れ 65・層と汎用性 75・線引き 75・命名 70・順番とテスト 70・事実 85）。

### ③ で直す事の上位
1. 直しは毎回元の Program から当てる（エディタは頁が読んだ字からの差と元の hash を毎回送る。上書きすると 2 回目が全部 skipped）。2 回続けて当てるテストを足す。
2. `/duck` の既定を全部のバスに（rpg は music・tidepool は ambience/sfx/ui。withBusVolume は無いバスを足す）。印は remoteHold と同じ道（RemoteNext → DevTools.StateRec → Runner.playAudio）。
3. message-page の adapter から Conversation.Replay を外し requires=[] に（今のゲームへ使わない conversation が写るのを避ける）。
4. portraits・message-page のテストを回す場所（bench/dialogue_sample へ plugin add）を書く。
5. hideCue の delay を残す（game の `<<move>>` の to= が使う）。
6. rowsOf・startLineOf・sayLineBefore を YarnPatch から Yarn の隣へ。
7. 名前: `YarnCommands.Field` → `YarnCommands.Param.Erased`・addsTwin・fitsRows・estimateRows・showCue/showCueOf・requestHandler・openShowing。
8. configFromJson を Result の口＋1 行言う既定の口に（error-handling.md）。
9. §7 は project.schema.json（game-starter 2D・3D）に label を足す形に。Studio が知らない欄を保存で残すかを確かめる。
10. 「700 行減る」を「ゲームが自分で持つ行」に言い直す（copy でプラグインの行が写る）。conversation の未コミットの変更を待つ事を §8 に。

### 確かめた事実
- 正: pollPage → handleRemote・onRequest は既定のルートの後・ゲームは conversation 無し・fnv1aStep は 64bit・applyAudio の mixerOf の後で掛けられる・/vars の答えは remoteCustom の `ok`（エディタは ok ちょうどを見る）・/duck はエディタが startsWith("ok")。
- 誤り: `YarnCommands.Field`（公開は Param.Erased）。textures の欄は docs に無いが project.schema.json に在る。

### 担当の手数
- refactor: 約 35 回（search 約 13・show 約 12・usages 約 5・outline 約 3。engine と game の両方）。
- .flix を grep 以外で丸読み・範囲読みした所: game の Starts・YarnVars・Duck・ScriptEdits を cat（中身の全文を照らすため。show 4 回で代えられた）・engine の AudioMixer.flix と YarnRunner.flix を sed -n で範囲読み（型の並びを見るため。show で代えられた）。.flix への grep は 0（editor の .elm/.ts への grep が hook に 1 回止められ、字の検索なので流し直した）。

## ③ 直し（終わり・opus）

直したのは `plans/novel-baseline.md` だけ（コードは触らない）。

### 親の 10 点と、レビューのその他の指摘への当て方
1. §1 に「直しは毎回元の Program から当てる（元を上書きしない）」を決まりとして書き、見本がどこに当てた Program を持つかの例（World の talkProgram を始まりのたびに res#dialogue から作る）を足した。テストに「2 回続けて当てる」を足した。
2. `/duck` の既定をミキサーの全部のバスにした。`bus=` で絞り、無いバスは withBusVolume で足さず答えの `missing=` に出す（Err にしない）。印は remoteHold と同じ道（RemoteNext → DevTools.StateRec#ducked → Runner.playAudio → applyAudio）。AudioMixer の ducks とは別だと /help と docs に書く事も足した。
3. message-page の recordLine から Conversation.Replay を外して `requires=[]` にした。portraits も親なし。2 本とも conversation から独立（§6.0・§6.4）。§8 の F は D を待たない。
4. テストを回す場所: `bench/dialogue_sample` へ `plugin add portraits`／`message-page` して回す（CheckCopies も効く）、と §6.2・§6.3・§8 に書いた。
5. hideCue の delay を残した（`hideCues(…, delay)`・`hideCuesOfArgs(…, delay)`）。§6.1 の表と §9 に `<<move>>` を数えた。
6. rowsOf・fileRowsOf・startLineOf・sayLineBefore と hash を新しい mod `YarnLines` へ分け、YarnPatch は直しだけにした。
7. 名前: `YarnCommands.Field` → `YarnCommands.Param.Erased`（search で公開の alias を確かめた）、`showFields` 等 → `showParams`・`hideParams`・`textParams`、`addsTwin` → `isTwinShow`、`fitsRows` → `makeFits`、`estimateRows` → `estimatedRowsOf`、`requestHandler` → `varsHandler`（`VarsLens` → `VarsAccess`）、コードから作る口 `showCue`／`hideCues` と引数から作る口 `showCueOfArgs`／`hideCuesOfArgs` に分け、違いを名前に出した。`fnv1a`／`hashOf` → `YarnLines.textHashOf`。
8. `configFromJson` を `configOf(json): Result[String, Config]` と `configOr(fallback, json)`（Log.fellBack で 1 行言う）に分けた。`defaultConfig()` も足した。
9. §7 を game-starter 2D・3D の `project.schema.json` の sounds・textures に `label` を足す形にした。docs の新しい表は作らず、docs/audio.md に 1 行だけ。Studio が知らない欄を保存で残すかを確かめる事を足した。ほかのテンプレは一覧に書くだけ。
10. §9 を「ゲームが自分で持つ行」と言い直し、写るプラグインの行と字送りの +20 行を数えた（約 750 減）。§5・§8 に、plugins の未コミットの変更（別の担当）が入るのを待つ事を書いた。

その他のレビューの指摘で直した物:
- 1-3: 頁を開き直す URL の余計な鍵（r・ed・name）を無視するテストと docs の書き方を足した。
- 1-6: `MessagePage.Line#source` を `Option[Yarn.Source]` にした。
- 1-7: telemetry の hello の query の任意の鍵（ed=）で頁を探せる事の 1 行を docs の節に戻した。
- 1-8: /vars の答えは `ok` ちょうど、/duck は字を足してよい、を §3・§4・§9 に書いた。
- 線引き: 今の話し手を Stage の cast.speaker から portraits の State へ移す事を §6.1 の表に足した。
- テスト: status の語の期待の字を editor/test/live.test.ts の字と同じにする事。ゲームの TestCast・TestScriptEdits・TestYarnVars・TestDuck を場合の元にする事。
- 順番: 「並べてよい」は同じパッケージを触らない意味に限り、java・make を回す担当は同時に 1 人と §8 の頭に書いた。

人の決め（親から）: Q5 は openShowing を足さず openAtWith と usage の例に（§5）。Q6 はゲームを移す段を別の計画にし、ゲームのテストの場合を写して口が足りる事だけこの計画で確かめる（§8）。どちらも問いから外した。Q1・Q2・Q3・Q4・Q7 はレビュー役の意見を添えて残した。

### 従わなかった・形を変えた指摘
- 6 の置き場: レビューは「Yarn か YarnRunner の隣（例 Yarn.rowsOf）」。Yarn.flix に直に入れず、新しい mod `YarnLines` にした（hash まで Yarn の木の mod に入れると太るため）。Yarn へ直に入れる案は ② で見直してよいと計画に書いた。
- `/duck` の印の型: レビューは `ducked = Set` の書き方。「下げていない」と「全部」を分けるため `Option[Set[String]]`（None = 下げていない・Some(空) = 全部）にした。

### 確かめた事（この段）
- `YarnCommands.Param.Erased` は pub の alias（refactor search）。
- `remoteHold` は `App.Internal.DevTools.StateRec` の欄で、answerRemote・pollPage が書く（usages --label）。
- `Log.fellBack(domain, subject, fallback, reason)` が在る。
- project.schema.json は templates の 7 本と bench/dialogue_sample に在る。

### 担当の手数（③）
- refactor: 4 回（usages --label remoteHold・search Erased・search Log.fellBack・show Log.fellBack）。
- .flix への grep: 0（project.schema.json の欄の行を探すのに grep を 1 回使ったが、JSON なので決まりの内）。

## ②' 再レビュー（終わり・opus）

レビュー: `plans/novel-baseline.review2.md`。総合 86 点（前回 72）。前回の 10 点はすべて入った。

### 残った指摘（優先順）
1. 下げている印 `Option[Set[String]]` の `Some(空) = 全部` は、`bus=` が全部 missing の時に全部を 0 にしてしまう。要求の時に具体的なバスへ解決した `Set[String]`（空 = 下げていない）か非 pub の enum に。missing= を出すのは要求の時（`RecFields.mixerOf` は handleRemote の ef の中で呼べる）。ducked は remoteHold と同じく perfOutcome でも通す。
2. `configOf` の Err を `Util.Json.JsonError` に（error-handling.md の芯）。`markFromJson` の黙る形も揃える。
3. 軽い物: `estimatedRowsOf`（引数 4 つ）か `computeRows` に決める・`YarnLines.Row` の doc に「台詞とコマンドの行」・§1a に「木を替えるのは Yarn・見方は YarnLines」・testdata を `testdata/yarn-lines/` に・`Line#source` を戻す時は最後の `:` で割る。
- Q7 は「全部」を `Some(空)` で表さない事を条件に足した。Q1〜Q4 は変わらない。

### 確かめた事実
- 正: `YarnCommands.Param.Erased`・`YarnCommands.Args` は公開・remoteHold は DevTools.StateRec の欄（pollPage・answerRemote・perfOutcome が書く）・`Log.fellBack` が在る（`fellBackThen` も）・bench/dialogue_sample/project.schema.json が在る・`RecFields.mixerOf: Option[w -> Mixer \ ef]`。

### 担当の手数（②'）
- refactor: 5 回（show Log.fellBack・search fellBackThen・show RecFields.mixerOf・search YarnLines。remoteHold・Erased・Args は ② で引いた結果を使った）。
- .flix への grep・cat・sed -n: 0。計画と notes（.md）は sed -n で読んだ。

## ③' 直し（終わり・opus）

直したのは `plans/novel-baseline.md` だけ（コードは触らない）。

1. `/duck` の印: `Option[Set[String]]` をやめ、要求の時に `App.Internal.RecFields.mixerOf` でミキサーを見て具体的なバス名の `Set[String]` へ解決する形に（空 = 下げていない）。`missing=` は要求の時に答える。`bus=` の名前が全部無い時は何も下げず `ok duck=off missing=…`。そのテストを足した。`ducked` は remoteHold と同じく answerRemote・pollPage・perfOutcome の 3 か所を通すと書いた。
2. `configOf` の Err を `Util.Json.JsonError` に。`markFromJson` も `Result[Util.Json.JsonError, State[c]]` にし、黙る形の代わりに `markOr`（Log.fellBack で 1 行）を足した。テストに Err と fallback を足した。
3. 軽い物: `estimatedRowsOf` → `computeRows`。`YarnLines.Row` の doc に「台詞とコマンドの行」。§1a に「木を替える物は Yarn・見方は YarnLines」。testdata を `testdata/yarn-lines/hash.json` に。`Line#source` は Json から戻す時に最後の `:` で割る（テストにも 1 行）。
4. 計画の頭に「人への問い」の表（Q1〜Q4・Q7 を 問い・今の案・レビュー役の意見 の 1 行ずつ）を置いた。Q7 の条件は ③' で満たしたと表と §11 に書いた。

従わなかった指摘: なし。
手数: refactor 1 回（search JsonError）。.flix への grep 0。
