# レビュー 1: template-dev-to-engine（計画 第 1 版）

レビュー役: opus（設計レビュー）。engine のコードは読んだだけ（直していない・java は起こしていない）。
.flix は `bin/fge refactor search/show/outline --cached` で引いた（16 回ほど）。grep は .md・JSON・go・sh・Makefile と、
テンプレートの lint/rules.flix の字の並び（prefix の判定の行）を見る所だけに使った（.flix の名前探しには使っていない。hook に 1 回止められ、usages の答えを見て引き直した）。

## 点数: 66 / 100

目的（本体が埋もれない・手数と読む量が減る・他エンジンとゲーム本体で比べられる）と、事実の集め方（入口の決め打ちの表・7 本の共通部の数え）は良い。
ただ **「Go・Makefile・sh は動作の修正 0 件」が成り立たない**（src/render を「開発の道具の所」と見なす Go と lint の決まりが 4 種類ある）のと、
**A 案の `Spec.scene` の型が 3D を表せない**。この 2 つで段の見積もりと「外を壊さない」の前提が変わる。直せば 85 点台に届く。

---

## 直すべき点（重さ順）

### 1.【必須】「src/render/ = 開発の道具」という決まりが Go と forbid に 4 種類ある。src/dev/ へ移すと黙って変わる

計画 0 節の 1・3 節の結論「Go・Makefile・sh は動作の修正が 0 件」は**入口の名前については正しい**（下の 4 で確かめた）が、
**フォルダの名前 `render` で開発の道具かを決める所**を数えていない。読んで見つけた物:

| 場所 | 中身 | src/dev/ へ移すと |
|---|---|---|
| `go/internal/fontbake/collect.go:135` `DefaultDevDirs = {"src/render","src/sim"}` | 字を生成する時、開発の道具の所にしか無い字は「漏れても止めない」 | dev/ の字（E2e の probe の説明・入口の println）が本体の字に数わる。生成する字が増える／漏れで止まる恐れ。**フォントのアトラスが変わると絵が変わる** |
| `go/internal/view/view.go:133` `filepath.Base(filepath.Dir(p)) != "render"` | world に字を直書きしていて withHudView が無い時の警告から描き出しを外す | dev/ の物が警告に数わる |
| `go/audio.go:91` `isRenderFile`（`/render/` を含むか） | 音の検査で描き出し側のファイルを分ける | dev/ の音の参照がゲーム側に数わる |
| `bin/lint-rules/forbid.json` の `skipDirs: [... "render"]` の 5 規則（`game-unsafe`・`frame-diagnostics-in-system`・`game-unchecked-pure`・`clock-made-time`・`dev-request-outside-main`） | 描き出しのフォルダを見ない | dev/ の SceneRender・FlowVideo・Shots・E2e が見られる |

計画の表は forbid.json の `skip`（135・136・476 行のパス）だけで、`skipDirs` の 5 規則と Go の 3 か所が漏れている。
手当ての選択肢:
- (a) Go の 3 か所と skipDirs に `dev` を足す（engine の小さな拡張。`make test-go` の絞りと `go/core_test.go`・`view_test.go`・`fontbake/collect_test.go` の期待を足す。**エンジン拡張なので相談に入れる**）。
- (b) 置き場を `src/render/` のまま（`src/render/` に E2e・Shots・Starts も入れる）。Go は 0 件で済むが、名前が中身と合わない。
推しは (a)。理由: `dev` は他のエンジンでも通じる（Godot の addons/ や Unity の Editor/ と同じく「出荷物でない物の置き場」）、`render` に E2e を入れると名前が嘘になる。
**段 5 の見積もり 2 h はこれで足りない**（Go の 3 か所 + テスト + forbid の 5 規則で +1〜2 h）。

### 2.【必須】A 案の `Spec.scene: (ViewCtx, w) -> List[PlacedItem]` は 3D を表せない・2D にも足りない

- 3D の SceneRender は `HeadlessRender.renderPngFull(cfg, HeadlessRender.Scene, name)` を呼び、`Scene` は **passes（後がけの Pass の列）を持つ**。
  PlacedItem の列では後がけが落ちる（reference が変わる）。2D は `renderPngSoft(cfg, Render.softSceneOf(texInfo, items), name)`。
- 2D は `texInfo`（`HeadlessRender.generatedTextureInfo(generated)`）と `cfg.generated`（`App.generatedOfAtlases(Res.atlases(res))`）も要る。spec に無い。
- 2D の `shapeAntialias = false`（cfg の上書き）・`frameW = World.designWidth() * scale`（design は Float、frame は Int）も spec に無い。
→ A 案のままなら `scene` は `HeadlessRender.Scene` を返す形にし、cfg の上書きは `cfg: HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig` の 1 欄にする（`shapeAntialias` だけの欄を足すと次のゲームで欄が増え続ける）。
design は `App.loadProjectDesign(".")`（project.json の designWidth）から導けるので spec に入れない、と明記する。
**B 案はこの点で筋が良い**: `App.buildFrame` は `{plan, items, generated}` を返すので、plan → `Render.passSpecsOf` → Scene#passes、generated → cfg#generated/texInfo が全部 App から出る。
ただ buildFrame は `withStaticLayer`（2D の frameBorder）を含まない（`App.Internal.Paint.buildFrameReusing` を読んだ: sceneLayers + postStack だけ）ので、静的な層を足す順は ShotOut が持つ。spike (a) の確かめる項目にこれを書く。
もう 1 つ: buildFrame は camera を掛ける（`sceneLayers` が `composeScene(center, z, …)`）。今の CPU の道は View.frame を素で描く。camera を持つゲームでは絵が変わる（game-starter 2 本は camera 無しなら一致するはず。spike で見る）。

### 3.【重】spike (b) は答えが出ている: App から指紋を読む pub の口は無い

`App.withFingerprint` の読み手は `Flow.Cli.fingerprintPart` だけで、`App.Internal.RecFields.toolsOf` を通っている（Internal）。
engine_full の ShotOut から Internal を呼ぶか、`App.fingerprintOf(app, w): Option[String]`（`get*` でなく、無い時がある・安いので `fingerprintOf` か `getFingerprint`）を足すかを、**口の一覧に入れる**（これも公開 API の追加）。
場面の名前は `App.shotNames(app)` が既にある（pub）ので ShotOut は `Shots.names()` を受けなくてよい。これは計画の「World を spec に渡さない」を支える。
`Resources.shotsOf` の `build` は `(h, _) -> mapWorldResult((res, _) -> worldOf(name, res)…, h)` で、`h` の res を使う。h は `App.freshWorld(app, design)`（= Game.app の init の `Res.build(docs)`）なので同じ docs なら同じ res。World は `Shots.initialWorld()` から組むので t=renderTime も効く。→ 計画 7 節の 3 つ目のリスクは低い（spike では 1 本の reference 一致を見るだけで足りる）。

### 4.【確かめた】入口の拾い方・Go の名前の決め打ち（計画の主張は正しい。ただし 1 点ずれ）

- `bin/headless-run` の `list_entries` は `find src -name '*.flix'`（**下のフォルダも見る**）で、`mod` の行の後の `pub def 名前(): Unit \ IO =` を拾う。src/dev/ でも拾える。
- ずれ: 正規表現は**宣言の行だけ**（`=.*`）を見るので、本文は次の行へ続いてよい。計画 3 節・7 節の「1 行でないと拾えない」は言い過ぎ（守って害は無いが、リスクの節から外してよい）。本当の条件は「引数なし・効果は IO だけ・宣言が 1 行・1 ファイル 1 mod」。
- `go/internal/launcher/launcher.go` は `SceneRender.one/all`・`E2e.play` を名前で渡すだけ（パスを見ない）。
- `go/internal/migrate/shoot.go:484 flowVideoSkipsVideo` は `filepath.Walk(src)` でファイル名 `FlowVideo.flix` を探すので **src/dev/ でも見つかる**（spike (d) は不要）。
  ただし**中身に `FLOW_VIDEO` の字があるか**で新旧を決めている。FlowVideo の本文が `VideoOut.tapeJob` へ移ると字がゲームから消え、「古い版」と見なされる。
  game-starter の FlowVideo は今も `FLOW_VIDEO` を読まないので今回の 2 本は動作が同じだが、sound-novel を後で寄せる時に壊れる。tapeJob が `FLOW_VIDEO` を読むなら、shoot.go の判定を「入口の束に tapeJob があるか」へ替える必要がある、と後の計画へ申し送る。
- `mk/tape.mk` は FlowVideo の有無をファイルで見ない（ゲームの Makefile の include で決まる）。コメント 6 行目だけ。
- 常駐（spike (c)）: 既定の入口 `E2e.serveHeadless` が jar に無いと `bin/fge resident run` が 125 を返し、headless-run は素の `java -jar` へ進む（670〜680 行）。計画の読みどおり。spike は要らない。

### 5.【重】口の名前: `Flow.Cli.vocabOf` は既存の `Flow.vocabOf` と同じ名前で意味が違う

`Flow.vocabOf(app, fresh)` は**語彙の値を返す純粋な関数**（`Flow.Cli.mainOf` の中で使っている）。`Flow.Cli.vocabOf(loadApp): Unit \ IO` は**入口の中身（書いて終了コード）**。
engine-dev.md の「1 つの動詞に 2 つの意味を持たせない」に当たる。`playOf` も `*Of` は「(引数) から作る値」に読まれる。
既存の兄弟は `Flow.Cli.main(app)`・`mainOf(app, env)`・`vocabMainOf(app, env)`・`writeVocabOf(app)` なので、そろえるなら:
- `Flow.Cli.playMain(loadApp)`・`Flow.Cli.vocabMain(loadApp)`（「入口の中身」は `*Main` で既にそろっている）
- 束は `Flow.Cli.jobs(module, loadApp)`（`App.Headless.job` の束。`jobsOf` の `Of` は要らない）
ShotOut の `one/all` も動詞が無い。VideoOut の兄弟（`writeTape`・`writeFrames`・`writeFlow`）にそろえて
`ShotOut.writeAll(spec): List[String] \ IO`（今の allShots。Main の onRenderRequest へ渡す）・入口の中身は `ShotOut.oneMain(spec)`・`allMain(spec)`・束は `ShotOut.jobs(module, spec)`。
`VideoOut.tapeJob` の `Job` は `App.Headless.Job`（Request を受ける値）と紛れる（返すのは Int32）。`VideoOut.tapeMain(spec, …)` か、`Request -> Int32` を返すなら `tapeJob` のままで型を Job に合わせる。どちらかに決めて書く。

### 6.【重】`VideoOut.tapeJob` の引数が決まっていない（`probes…`）

FlowVideo が使っている物: 表の題（`GameDoc.rec(docs#game)#title`）・probes（`E2e.table()#probes`）・fps 30・FLOW/FLOW_OUT・`sceneOf`（3D は後がけ無し・HUD を足す）。
- probes は `App.withFlow` で App が持つが、pub の読み手が無い（指紋と同じく Internal）。読み手を足すか、spec に `table` を入れるか決める。
- 題は GameDoc 由来で、project.json の `title` と別物（今は両方 "My Game" だが一致は約束されていない）。spec に `title: String` を置くのが素直。
- `VideoOut` が `ShotOut.Spec` を受けると VideoOut → ShotOut の向きができる（同じ engine_full の中なので層の違反ではないが、`Spec` は ShotOut でなく両方が使う型として置く場所を決める。例: `ShotOut.Spec` を `HeadlessGame.Spec` 的な別名にせず、VideoOut 側は `ShotOut.Spec` の欄の部分集合を record で受ける）。

### 7.【中】lint/rules.flix の直し漏れ（`pub-no-caller` の allowIn の表）

テンプレートの `GameLint.rules()` の `pub-no-caller` は `Fn.SceneRender_jobs`・`Fn.E2e_jobs`・`Fn.FlowVideo_jobs`・`SceneRender_all/one`・`E2e_play/vocab`・`FlowVideo_play` を名前で許している。
- 問い 4 で (a)（jobs を消す）を取ると、`Fn.*_jobs` の名前が無くなり**規則のファイルがコンパイルで止まる**。allowIn の 3 行を消す作業を段 3・4 に書く。
- 新しい `SceneRender.spec`（FlowVideo から引くなら pub）は外の mod から呼ばれるので規則に掛からない。FlowVideo から引かないなら pub にしない。
- `appFiles()` は `"src/E2e.flix"`・`"src/Starts.flix"` を**パスの完全一致**で持っている（「このゲームの表」の節なので 2 本だけ直してよい所）。`isViewFile`・`isAppBoundary` の `src/render/` は規則の本文の側。
- 事実の訂正: 6 本の rules.flix は md5 が全部違う（表の節が違う）。本文が同じ、はコメントの約束で、写しは手で揃えている。

### 8.【中】段と見積もり

- 段 0 の spike のうち (b)(c)(d) は上で答えが出た。spike は (a) B 案のバイト一致（+ static layer と camera の扱い）だけにして 2〜3 h。
- 段 5 は 1 の Go 3 か所・skipDirs 5 規則・40 本ほどの .md（`grep -l 'src/render\|src/E2e\|src/Shots\|SceneRender'` で docs・skills・agents-pack を数えると 40 ファイル。計画の表は 12 ほど）で **3〜4 h**。
  特に `docs/headless-render-recipe.md` は SceneRender を手で書く手順そのものなので、「ShotOut に spec を渡す」手順への書き直しになる（文言の差し替えでは済まない）。
- agents-pack/agent-eval/engine.json は 309・313 の文言だけでなく、**314（resident-render）・315（render-gpu-shot）の expect の正規表現**が `GpuShot.renderShots|gpuJob|FGE_GPU`・`serveJobs|App.Headless.job` を正解にしている。新しい口が正解になるなら expect に `ShotOut\.` を足す（足さないと新しい答えが不正解になる）。
- 合計は 18〜23 h が妥当（B 案が通っても Go の分で相殺）。

### 9.【中】確かめ方の穴

- 1 の fontbake に触るので、**生成した字のアトラス（assets の生成物）が前後で同じか**を確かめる手順を足す（`bin/fge fontbake` の出力の diff）。アトラスが変わると reference も変わる。
- reference-check は CPU の道だけ。GPU の道（`make render SHOT=main`）は「見るだけ」とあるが、ShotOut が GpuShot.renderShots へ渡す (World, path) の作り方が App の shots 経由に変わるので、
  GPU の道の PNG も前後の SHA を比べる（同じ機械・同じ GL なら決定的なはず。違ったら画素の差を数えて止める）。
- `make tape` の drawhash 比べは良い。`e2e/vocab.json` の比べも良い（`App.shotNames` 由来の `shot:*` の並びが変わらないことも見える）。
- `make check-api-released` は追加だけなので緑のはず。`docs/api-digest/engine_full.md` に ShotOut が載ることを見る（engine_full は `bin/fge refactor` の engine 根の索引に入っていない: `search writeTape` が 0 件。AI が ShotOut を引くのは api-digest か `bin/fge api` になる。目的「読む量が減る」に効くので、ゲームの README から api-digest の行へ案内する）。

### 10.【軽】その他

- 「engine_web へ ShotOut を引き込まない」: engine_full_web は engine_full の木を丸ごと含む（Makefile 1179〜）ので ShotOut は束に**入る**。守るべきは「Game.app（WebMain が走らせる物）から ShotOut へ届かない」こと。言い方を直す。
- `App.withScreenClear` が既にある。B 案で背景も App から導けるか（3D の描き出しは黒・project.json の clearColor は空色で、実機の clear と描き出しの背景がずれている）を spike の観察に足す。ずれているなら、それ自体を直すかは別の話として記録だけする。
- `DocSchemas.flix`（`DocSchemas.write` は project.json の tasks の入口 = 開発の道具）を src 直下に残すか dev/ か gen/ かを書いていない。後の Doc 生成の計画とぶつかる所なので「今回は動かさない・後の計画で決める」と 1 行書く。
- 減る行数の表の「src 939 → 約 795」は、src/dev/ も src の下なので数え方を決める（「src 直下」と「src/dev」を分けて書く）。

---

## 後の Doc 生成の計画（src/gen/）とぶつからないか

- 置き場の決まり（`src/dev/`・`src/gen/`）は**同じ所を 2 回直す**: lint/rules.flix の `isRuleSide`（src/ の下で View・入力・App でない物は全部「規則の側」）、forbid の skipDirs、Go の DefaultDevDirs 類。
  `src/gen/` の生成物が規則の側に数わると `pub-no-caller` などで鳴る。**今回の計画で、src の下のフォルダの役（dev = 開発の道具・gen = 生成物）を 1 か所の表として決め**、
  rules.flix の本文・forbid・Go が同じ表を見る形にしておくと、後の計画は表に 1 行足すだけになる。
- `Controls.loadDocs`・`Res.build`: ShotOut は `loadApp` の thunk しか受けないので、Doc の読み方が生成に変わっても ShotOut は影響を受けない（良い分け方）。
- `DocSchemas` は上の 10 のとおり、後の計画へ明示的に渡す。

---

## 問い 8 つへの推し

1. 名前: **`ShotOut` で良い**（engine は shot の語で揃っている: `GpuShot`・`App.withShots`・`shotsDir`・`writeShotRecord`。`VideoOut` の対。Bevy は Screenshot、Unity は ScreenCapture だが engine 内の揃いを優先）。`HeadlessShot` は layers.json の heads で `Headless*` が devtools（engine_tools）の名前なので置き場と食い違う → 避ける。関数は `writeAll`・`oneMain`・`allMain`・`jobs`。Flow.Cli は `playMain`・`vocabMain`・`jobs`（`vocabOf` は `Flow.vocabOf` とぶつかる）。
2. A か B か: **spike (a) を先にやり、一致なら B だけを入れる**（A を入れてから B へ替えると Spec の形が 2 回変わり、migrations も 2 回書く）。一致しなければ A を `scene: … -> HeadlessRender.Scene` と cfg の上書き 1 欄で入れる。
3. 入口の行: **残す**。headless-run の拾い方を変えると jar の鍵・常駐・narrow jar まで波及する。入口の宣言 1 行は「このゲームに描き出しがある」目印として読める。
4. 常駐: **(a) 消す**（allowIn の 3 行も消す）。常駐を生かすのは速さの話で、この計画の目的（本体を埋もれさせない）と別。要るなら `Flow.Cli.jobs`・`ShotOut.jobs` が残っているので後から 1 行で足せる。
5. Dev.app に分けるか: **今回は分けない**に賛成。ただ Game.flix の開発用の 5 行（withStarts・withShots・withFlow・withFingerprint・withStatusLine）は、`App.withDevHooks({starts, shots, flow, fingerprint})` のような 1 口にまとめる案を後の計画として記録する（ブラウザ版も同じ App を走らせるので道は変わらない）。
6. lint/rules.flix: **6 本とも本文の prefix の行を直す**（挙動は変えない追加なので「直さない」の決まりの趣旨＝絵や遊びを変えない、に反しない。写しの食い違いの方が後で高くつく）。人の決まり（2 本だけ）に当たるので、人に「本文の 3 行だけ例外で 6 本」と確認を取る。取れなければ 2 本だけ足し、残りは一覧に書く。上の「フォルダの役の表」と一緒にやる。
7. README: **まとめてよい**。「src/dev/ は開発の道具（描き出し・flow の語彙・場面）。遊びを直す時は読まない」の 1 行 + 中のファイルの 1 行ずつ。
8. 初学者の足場: **その前提で良い**。dev/E2e.flix の先頭 3 行に「roles・probes・fingerprint はゲームを作る人が書く」と書くのも良い。加えて、Shots.flix は場面を足す時にゲームを作る人が触るので、README の「場面を足す」の手順から dev/Shots.flix へ案内する。
