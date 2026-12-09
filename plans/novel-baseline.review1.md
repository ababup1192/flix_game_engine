# novel-baseline — ② レビュー 1 回目（opus・読むだけ）

対象: `plans/novel-baseline.md`（① 下書き）。突き合わせた物: editor/server の `live.ts`（`liveEdits`・`startRequest`・`varsOfStatus`・`lineOfStatus`）・`yarn-api.ts`（`pushRaw`・`/api/duck`・`/api/vars`・`play`）・editor/src/Main.elm（`gameSrcOf`）、game の Starts・ScriptEdits・YarnVars・Duck・Cast・Commands（show/hide/move）・Page・Game.flix、engine の RemoteDebug・DevTools・Output・AudioMixer・YarnStorage・YarnRunner・YarnCommands/Param・Conversation・plugins/README・go/internal/plugins・templates の project.schema.json・mixer.json。

## 総合点: 72 / 100

形（engine_world は Yarn 一般・ノベルの絵の規則はプラグイン・App は Yarn を知らない）は良い。点を落とすのは、エディタとゲームが今頼っている細部のいくつかが口から落ちている事、`/duck` の既定がノベルのバス名に寄っている事、`message-page` が conversation を必須にしてゲームへ使わない conversation を写させる事、新しいプラグインのテストを engine のどこで回すかが書かれていない事。

---

## 1. 仕様漏れ — 65 点

| # | 落ちている物 | 根拠 | 直し方 |
|---|---|---|---|
| 1-1 | **直しは毎回「元の Program」に当てる事** | エディタは `editsOfAll(loadedSources, now)` で、頁が読んだ時の字（live で当てた後も更新しない）からの差を毎回送る。`was.` も元の字の hash。ゲームは `Res#dialogue` を元のまま持ち `Applied` を別に持って出す時に当てる（`Res.withScriptEdits`）。計画の `applyTo` で作った Program を元へ上書きすると、2 回目の live で `was.` が合わず全部 skipped になる | §1 に「元の Program は替えない。Patch（か当てた Program）を元と別に持ち、始まりのたびに元から作り直す」を決まりとして書き、`fromArgs` を 2 回続けて当てるテスト（2 回目も元の hash で当たる）を足す。conversation で組む見本がどこに当てた Program を持つか（Res か World の欄）も 1 行例を書く |
| 1-2 | `<<move>>` が使う `hideCue` の `delay` | game の `Commands.move` が `Cast.showCue`・`Cast.hideCue(…, delay)` を呼ぶ（`to=` で端まで動かしてから消す）。計画の `Portraits.hideCue(config, name, slot, seconds)` は delay を持たない。§9 の Commands の行も show・hide・text だけで move を数えていない | `hideCue` に `delay` を残す（か `withDelay(sec, cue)`）。§6.1 の表と §9 に move を足す |
| 1-3 | 頁の URL（読み直し）で来る余計な鍵 | Main.elm `gameSrcOf` は `?talk=…&line=…&$a=…&r=…&ed=…` で頁を開き直す（最初の鍵が始まりの名前）。`r`・`ed`・`name`・`banner` が args に入る | `fromArgs` のテストに「知らない鍵（r・ed・name）は無視」を足す。docs/live-device.md の節に URL の形も書く |
| 1-4 | project.schema.json の `label` | `sounds`・`textures` の欄の表は docs には無いが、**各テンプレートの `project.schema.json`（Studio のフォーム）に在る**（`label` は無い）。Studio のフォームが知らない欄を保存で落とすなら、エディタの `label` が消える | §7 に「game-starter 2D・3D の project.schema.json の sounds・textures の fields に `label` を足す（他のテンプレは一覧に書くだけ）」と「Studio の保存が知らない欄を残すかを確かめる」を足す。docs の新しい表は作らずスキーマを正にする方が 1 か所で済む |
| 1-5 | 新しいプラグインのテストを回す場所 | `plugins/` は単体ではコンパイルされず、`CheckCopies` は `bench/*/` の写しだけを見る（conversation は `bench/dialogue_sample` の写しで回っている）。portraits・message-page には写し先が無い | `bench/dialogue_sample` に `plugin add portraits` / `message-page` して `make test-…` で回す、と §6.2・§6.3・§8 に書く（写し先が無いと CheckCopies の見張りも効かない） |
| 1-6 | `MessagePage.Line#source` の型 | §2 の `statusWordsOf(…, shown: Option[Yarn.Source])` に渡すのは頁の今の行の source だが、計画の `Line#source = String`（ゲームの `Page.Line` のまま "file:行"） | `Line#source` を `Yarn.Source`（選択肢のログ行は `Option`）にする |
| 1-7 | `ed=` の取り決め | 調べの表にあった「docs/live-device.md に query の任意の鍵で頁を探せると 1 行」が計画から落ちた | §1 の docs の節に 1 行戻す |
| 1-8 | `/vars` の答えの字 | エディタは `answer === "ok"`（1 行目が ok ちょうど）で成否を見る。`App.onRequest` の `remoteCustom` は `ok\n` を返すので今は合う | §3 のテストか docs に「答えは ok ちょうど（字を足さない）」を書く。`/duck` は `startsWith("ok")` なので `ok duck=on …` に増やしてよい（§9 の確かめる事は済み） |

エディタ側が送る物の照合結果（落ちていない物）: `POST /start?name=talk&talk=&banner=off&line=&$名前=&edit.<行>@<file>=&was.<行>@<file>=&spk.<行>@<file>=`（エディタは file を必ず付ける・`at=` は送らない。`at=` は Tape の頁だけ）・`GET /state?view=status` の `vars=`・`line=`・`POST /vars?$名前=`・`POST /duck?on=1|0`。どれも計画の §1〜§4 で受けている。

## 2. 層と汎用性 — 75 点

- engine_world に入る 4 つ（YarnPatch・status の語・/vars の handler・/duck）はノベルの型を持たない。App に Yarn を知らせない判断（§3）は正しい。
- **`/duck` の既定のバス `bgm,ambience` はノベルの名前**。rpg-starter のミキサーは `music`・`sfx`・`ui`、tidepool は `ambience`・`sfx`・`ui`。AudioMixer の例も `"bgm" → music`。決め打ちすると RPG では何も下がらない。さらに `AudioMixer.withBusVolume` は「Doc に無いバスなら足す」ので、無いバスへ掛けると黙ってバスが増える。→ 既定は「ミキサーの全部のバス」、`bus=` で絞る、無い名前は掛けず答えに出す。試聴中にゲームを黙らせる目的なら全部で困らない。
- **印の持ち方**: RemoteNext に欄を足すのは良いが、その先は既にある `hold → DevTools.StateRec#remoteHold` の道（`answerRemote`・`pollPage` の両方が書く）に `ducked` を並べ、`Runner.playAudio` へ渡すのが最小。「Runner の回す状態」と書くと AudioState に足す案と混ざるので、remoteHold と同じ道と書く。
- 用語: `/duck` は AudioMixer の `Duck`（サイドチェインで他のバスが鳴る間だけ下げる）と別物で、実際は 0 まで下げる＝mute。エディタの URL は替えないので口は `/duck` のままで良いが、docs と `/help` に「AudioMixer の ducks とは別。外の道具が音を出す間、ゲームのバスを 0 へ」と書いて取り違えを止める。
- **`message-page` の `requires=["conversation"]`**: adapter の型に `Conversation.Replay` を書くためだけに親を必須にすると、conversation を使わない今のゲームにも `plugin add` で 418 行の conversation が写る。adapter を `(Yarn.Line, { page = Page | r }) -> { page = Page | r }` にして呼ぶ側が `(_, line, w) -> …` と包めば `requires=[]` にでき、portraits と同じ形になる（§8 の F も D を待たずに済む）。

## 3. プラグインの線引き — 75 点

- portraits / message-page の 2 本は妥当（RPG の会話は portraits だけ・3D の会話の窓は message-page の ADV だけ、が実際に起きる）。backlog とも役割が重ならない。
- ゲームに残す物（描く所・tween の動き・`lock=`・`<<window 型>>` の名前・ViewText）も妥当。
- 引っかかる所:
  - **字送りを Page から外す**のは「2 か所で回さない」理由は分かるが、今のゲーム（conversation なし）と conversation を使わない将来のゲームは、Page から抜いた `reveal`・`step`・`revealAll`・`isDone`・`visibleCount` を自前で持ち直す事になる（§9 に増える行が無い）。UiTypewriter が engine に在るので重くはないが、§9 に「World.Read に reveal と 4 関数で約 +20 行」と数える。
  - **行の一覧（`rowsOf`・`fileRowsOf`・`startLineOf`・`sayLineBefore`）は直しではなく Yarn のノードの見方**。conversation の `openShowing` が `YarnPatch` を引くのは名前と中身が合わない。`Yarn` か `YarnRunner` の隣（例 `Yarn.rowsOf`・`Yarn.sayLineBefore`）に置き、`YarnPatch` は直しだけにすると読み手が迷わない。
  - **`configFromJson` が黙って既定へ替える（fail-open）のは docs/error-handling.md の決まりに反する**（読み込みは `Result` の `load*`/`*Of` を先に書き、既定で続けるなら `Log.fellBack` で 1 行言う）。`configOf(json): Result[JsonError, Config]` と `configOr` の 2 つにする。
  - speaker（話し手）を Stage から `Portraits.State` へ移す事を §6.1 の表に明記する（今は Stage の `cast.speaker` で、明るさの時間の進みもそこ）。

## 4. 命名 — 70 点

| 名前 | 意見 |
|---|---|
| `YarnCommands.Field` | 外から見える型は **`YarnCommands.Param.Erased`**（`Field` は spec の中の非公開の名前）。`showFields`・`hideFields`・`textFields` の返りを `List[YarnCommands.Param.Erased]` に直す |
| `addsTwin` | Bool なので `is*`/`has*`（例 `isTwinShow`・`hasTwinAfter`）。ゲームの名前をそのまま持ってこない |
| `fitsRows(maxRows, rowsOf)` | Bool に読めるが述語を作って返す → `makeFits`・`rowLimitOf` など |
| `estimateRows` | 表に無い動詞 → `estimatedRowsOf` か `computeRows` |
| `showCue` と `showCueOf` / `hideCue` と `hideCuesOf` | 同じ物を作る口が 2 本並び、違いが名前から読めない。args から読む方を `showCueOfArgs` にするか、片方を非公開に |
| `requestHandler(lens)` | 何のルートか読めない → `varsHandler`（`/vars` を受ける handler）。`VarsLens` の lens は FP の語で engine に前例が無い（search で 0）→ `VarsAccess` か `VarsPort` も候補 |
| `openShowing` | 表に無い動詞で意味も読めない（Q5 参照） |
| `YarnPatch`・`hashOf`・`fromArgs`・`applyLine`・`applyTo` | 可。`from*` は `markFromJson` の前例あり |
| `portraits`・`message-page`・`Plugin.Portraits`・`Plugin.MessagePage` | 可（Q2） |
| `statusWordOf`・`statusWordsOf` | 可 |

## 5. 順番・依存・テスト — 70 点

- A → B を順に（同じ engine_world）は正しい。
- 「E は A と並べてよい」は java 1 本の決まりと食い違う（E もテストで java を回す）。「読むのと書くのは並べ、java は時間をずらす」と書き直す。
- F は message-page の requires を外せば D を待たない（§2）。
- **D（conversation）は作業ツリーに未コミットの変更がある**（git status で `plugins/conversation`・`backlog`・`save`・`save-slots` の src と test が M）。別の担当の仕事が入ってから始める、と §8 に書く。
- テストは具体的で良い。足す物: 1-1 の「2 回続けて当てる」・1-3 の「知らない鍵を無視」・hideCue の delay・`/duck` で無いバスを足さない・status の語の期待の字をエディタの `varsOfStatus`/`lineOfStatus` のテスト（editor/test/live.test.ts）の字と同じにする事。
- ゲームの既存テスト（TestCast・TestScriptEdits・TestYarnVars・TestDuck）を、プラグイン・engine のテストへ写す時の元として使う、と書くと漏れが減る。

## 6. 書かれた事実の確かめ — 85 点

| 主張 | 結果 |
|---|---|
| web の命令口も `App.Internal.DevTools.pollPage` → `App.RemoteDebug.handleRemote` | **正**（pollPage の本文。デスクトップは answerRemote から同じ handleRemote） |
| `App.onRequest` は既定のルートの後に照合 | **正**（handleRemote の最後の `findRoute(…remoteHandlers)`） |
| ゲームは conversation を使わず自前の読み進め | **正**（game に src/Plugin 無し・`r#talk` は `YarnRunner.Runner`・WorldRead 825 行） |
| `ContentHash.fnv1aStep` は 64bit の 1 段 | **正** |
| `Output.applyAudio` の `mixerOf(after)` の後でバスを 0 にできる | **ほぼ正**（applyMixed がその mixer で step する）。ただし withBusVolume は無いバスを足す（§2） |
| `YarnCommands.Field` | **誤り**（公開は `YarnCommands.Param.Erased`） |
| textures の表が docs に無い | 正だが、**project.schema.json に在る**（§1-4） |
| 移すと約 700 行減る | ゲームの自前の行の足し算は約 790 で合う。ただし `code=copy` なので portraits（約 300＋α）・message-page（約 150＋α）・（requires のままなら conversation 418 行）がゲームの `src/Plugin/` へ写る。「ゲームのフォルダの総量」では数百行しか減らない。「ゲームが自分で持つ行」と言い直す |

---

## 80〜90 点へ上げるために直す事（優先順）

1. §1 に「直しは毎回元の Program から当てる（元を上書きしない）」と、2 回続けて当てるテストを足す。見本が当てた Program をどこに持つかの例も書く。
2. `/duck` の既定を「ミキサーの全部のバス」にし、無いバスは足さない。印は remoteHold と同じ道（RemoteNext → DevTools.StateRec → Runner.playAudio）と書く。AudioMixer の ducks との違いを docs に。
3. `message-page` の adapter から `Conversation.Replay` を外し `requires=[]` に。§8 の F を D から外す。
4. 新しいプラグインのテストを回す場所（`bench/dialogue_sample` へ plugin add）を §6・§8 に書く。
5. `hideCue` に delay を残し、`<<move>>` を §6.1・§9 に数える。
6. 行の一覧（rowsOf・startLineOf・sayLineBefore）を YarnPatch から Yarn の隣へ分ける。
7. 名前を直す: `Param.Erased`・`addsTwin`・`fitsRows`・`estimateRows`・`showCue`/`showCueOf` の重なり・`requestHandler`・`openShowing`。
8. `configFromJson` を Result の口＋既定で続ける口（1 行言う）に分ける。
9. §7 を project.schema.json（game-starter 2D・3D）中心に直し、Studio が知らない欄を保存で残すかを確かめる。
10. §9 の「700 行減る」を「ゲームが自分で持つ行」と言い直し、写るプラグインの行と reveal の +20 行を数える。§8 に conversation の未コミットの変更を待つ事を書く。`MessagePage.Line#source` を `Yarn.Source` に。

## 人に聞く事への意見

- **Q1**: 2 本に賛成。ただし message-page の requires を外して、2 本とも conversation から独立させる条件で。
- **Q2**: `portraits`・`message-page` で良い。小物は `Kind.Prop` として portraits に入れて良い（出し入れの規則が同じ）。
- **Q3**: 賛成（App に Yarn を知らせない）。名前は `varsHandler` へ。
- **Q4**: 賛成。ただし `<<move>>` の `to=` が使う hideCue の delay は口に残す。
- **Q5**: `openShowing` は足さず、`openAtWith` だけにして、「コマンドの行なら `sayLineBefore` で前の台詞から開いて `advance` を 1 回」を usage の 2 行の例にする方が口が増えない。足すなら名前は動きが読める物に（例 `openAtCommandWith`）。
- **Q6**: ゲームを移す段は別の計画に。ただしこの計画の中で、ゲームの TestCast・TestScriptEdits・TestYarnVars・TestDuck の場合をプラグイン・engine のテストへ写し、口がゲームの使い方に足りる事を確かめる。
- **Q7**: 決め打ちしない。既定は全部のバス、`bus=` で絞る、無い名前はバスを足さず答えに `missing=` で返す（Err にはしない）。
