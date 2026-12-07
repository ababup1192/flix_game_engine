# テンプレートの開発用の配線をエンジンへ寄せる（計画 第 3 版）

状態: 計画。第 3 版（レビュー 1 = 66 点・レビュー 2 = 79 点の指摘を反映）。次は人と相談 → 実装の順。実装はまだしない。
エンジンの拡張（公開 API の追加など）は実施前に人へ相談する決まり。「相談する事項」は 6 節の冒頭。
対象: templates/game-starter と templates/game-starter-3d だけを直す（他のテンプレートは読んで数えただけ。人の決まり）。
関連: plans/code-audit.md の 13 番・plans/code-audit.dup.md の 2 番（E2e.flix 6 本が同じ 15 行）。
Doc を JSON から src/gen/ へ生成する案は別の計画。ここでは触れない（Doc 5 ファイル・Res は src 直下に残す前提で書く）。

**第 3 版の変わった所**: (1) `Flow.Cli` へは足さない（既存の `main`・`writeVocabOf` で足りる）。(2) 置き場は動かさない
（SceneRender・FlowVideo は `src/render/` のまま。E2e・Shots・Starts は src 直下のまま）。Go・forbid の直しは 0 件。
(3) B 案は「ゲームが渡すのは倍率だけ」ではなく、「view は App から（Internal を呼ぶ）・字と cfg の上書きは Spec の欄」で spike する。
(4) 指紋の読み手は pub を足さず Internal を読む。(5) 見積もりは 13〜17 h。

## 0. 先に分かったこと（計画を左右する事実）

1. **入口の名前は Go・Makefile・sh が決め打ち**している（3 節に全部）。`SceneRender.one/all`・`E2e.play/vocab`・`FlowVideo.play`・`E2e.serveHeadless`。
   mod の名前もファイルの置き場も変えない。よって Go・Makefile・sh・forbid.json は**直し 0 件**。
   （第 2 版の `src/dev/` 案は、フォルダの名前 `render` で「開発の道具」と見なす Go 3 か所・forbid の skipDirs 5 規則に `dev` を足す直しが要り、
   しかも Game.app に繋がり**出荷される** E2e・Shots・Starts が lint から外れるので取り下げた。3 節）。
2. **bin/headless-run は入口を src の `pub def 名前(): Unit \ IO =`（引数なし・IO だけ・宣言が 1 行・1 ファイル 1 mod）から拾う**。
   なので「入口の本体はエンジンへ、ゲームには入口の宣言 1 つだけ残す」形になる。入口ごと消す案は headless-run の作り直し（決まり: 残す）。
3. **game-starter 系の `jobs()`（E2e・SceneRender・FlowVideo の 3 本・計 約 8 行）は今どこからも呼ばれていない**。
   `E2e.serveHeadless`（常駐の既定の入口）を持つのは sound-novel だけ。確認済み: 無いと `bin/fge resident run` が 125 を返し、
   headless-run は素の `java -jar` へ進む（670〜680 行）。動作は同じ。→ 消せる死んだ配線（問い 3 で人に確認）。
4. **E2e の共通部はエンジンの既存の口で足りる（レビュー 2）**。`Flow.Cli.main(app)` = `ProcessEnv.exitWith(mainOf(app, ProcessEnv.snapshot()))`。
   今の `E2e.play`（`App.Headless.exitWith(playJob(requestFromProcess()))`）と同じ動き（env は `ProcessEnv.snapshot()`・exit は `ProcessEnv.exitWith`）。
   `Flow.Cli.writeVocabOf(app)` も「ゲームの E2e.vocab が呼ぶ」と書いてある既存の口。→ **Flow.Cli への追加は 0**。
   E2e の入口は `run { Flow.Cli.main(Game.app(…loadDocs…)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO` の 1 行で済む。
   thunk の `loadApp` が要るのは常駐の束（jobs）を残す時だけ（要求ごとに App を組み直すため）。
   → 残り 5 つのテンプレートの E2e も、**今すぐ engine の追加なしで**既存の口へ置き換えられる（今回は直さない・後の計画の見込み）。
5. **エンジンに既に口がある**: `App.buildFrame(app, design, ctx, world, toItems)` は「画面なしの描き出しが App から同じ絵を組む口」だが、
   **view（`toItems`）は呼ぶ側が渡す**。App が `withView` で持っている view を読む pub の口は無い。App の view で塗るのは
   `App.Internal.Paint.paintOnce`（GPU・GpuShot が使う）・`Paint.sceneItems`・`Paint.staticPausedItems(app, design, world)`（いずれも Internal）。
   前例: engine_full の `GpuShot` が既に `App.Internal.Paint.paintOnce`・`freshTileCache` を呼んでいる。場面の World は
   `App.buildStart(app, design, App.shotStartName(name), Map.empty())` が pub で既にある（新しい読み手は要らない）。
6. FlowVideo の `sceneOf` は SceneRender.shoot の中身（View.frame + frameBorder）と**同じ式が 2 回**書いてある（2D）。
   3D は SceneRender が後がけ（PostStack）を掛け、FlowVideo は掛けない（WhyNot が書いてある）。
7. 7 つのテンプレートとも SceneRender の oneJob・allShots・shotsWith・GpuShot 利用（4 か所）と E2e の playJob・vocabJob・jobs の形が同じ（grep -c で全部 1 / 4 / 1 / 1）。
   違うのは「1 場面をどの命令の列にするか」と「背景色」だけ。→ 今回 2 本で形を作れば、残り 5 本は後で同じ口へ移せる。
8. spike (b)(c)(d) は読んで答えが出た（レビュー 1）。残る spike は (a) だけ。
   - (b) App から指紋を読む pub の口は無い。`App.withFingerprint` の読み手は `Flow.Cli.fingerprintPart` だけで Internal（`App.Internal.RecFields.toolsOf`）を通る。
     場面の名前は `App.shotNames(app)` が pub で既にある。
   - (c) 常駐は上の 3 のとおり 125 で素の java へ落ちる。
   - (d) `go/internal/migrate/shoot.go:484 flowVideoSkipsVideo` は `filepath.Walk(src)` で `FlowVideo.flix` を探す。置き場を動かさないので今回は影響なし。
     ただし中身に `FLOW_VIDEO` の字があるかで新旧を決めている。FlowVideo の本文が `VideoOut` へ移ると字がゲームから消え「古い版」と見なされる。
     game-starter の FlowVideo は今も `FLOW_VIDEO` を読まないので今回の 2 本は動作が同じ。**sound-novel を後で寄せる時に壊れる**
     （tapeJob が `FLOW_VIDEO` を読むなら、判定を「入口の束に tapeJob があるか」へ替える）。後の計画へ申し送る。
9. bin/headless-run の `list_entries` は `find src -name '*.flix'` で、`mod` の行の後の `pub def 名前(): Unit \ IO =` を拾う。
   見るのは宣言の行だけで、本文は次の行へ続いてよい。

## 1. 行ごとの表（game-starter・game-starter-3d）

行数は wc -l。「共通」= 7 テンプレートで中身が同じ（名前だけ違う）。「固有」= ゲームごとに違う。

### game-starter（開発用 249 行 / src 939 行）

| ファイル | 行 | 共通の配線 | ゲーム固有 | 寄せ先 |
|---|---|---|---|---|
| E2e.flix | 48 | play・playJob・vocab・vocabJob・jobs（22 行） | roles（キー→役）・heroCoord・table（probes 4 本）・fingerprint（26 行） | 共通は**既存**の `Flow.Cli.main`・`writeVocabOf`（入口 2 行）。jobs は消す。固有はこのファイルに残す（src 直下のまま） |
| render/SceneRender.flix | 112 | design・ttf・scale・cfgOf・loadRes・loadDocs・all・allJob・allShots・one・oneJob（SHOT の解釈・GPU 道と CPU 道の分岐・writeShotRecord）・shotsInto・shotsWith（約 95 行） | ttf（字）・倍率・非 AA の cfg（`shapeAntialias = false`）・背景色（ThemeDoc の bg）・（A 案なら）1 場面の絵（約 15 行） | 共通はエンジン `ShotOut`。固有は spec の欄 |
| render/FlowVideo.flix | 36 | play・jobs・playJob（settingsOf → writeTape の組み）・table 組み | sceneOf（View.frame + frameBorder。SceneRender と同じ式）・fps 30・FLOW_VIEW を見ない旨 | 共通はエンジン `VideoOut.tapeMain`。固有は spec（title・probes・scene） |
| Shots.flix | 31 | `names`・`worldOf` の形 | 場面の名前・World の組み・renderTime | 全部ゲーム固有。**動かさない** |
| Starts.flix | 22 | 形 | 3 行の始まり・at・coordOf | 全部固有。**動かさない** |

### game-starter-3d（開発用 272 行 / src 1000 行ほど）

| ファイル | 行 | 共通 | 固有 | 備考 |
|---|---|---|---|---|
| E2e.flix | 57 | 2D と同じ 22 行（`HeadlessLoad.handle(Controls.loadDocs)` を噛ませる所だけ違う） | roles・feetCoord・table（probes 5 本・walker）・poseOf・fingerprint | 入口は `Flow.Cli.main(Game.app(…HeadlessLoad.handle…))`。Flow.Cli は HeadlessLoad（engine_tools）を呼ばず、ゲームが噛ませる |
| render/SceneRender.flix | 106 | 2D と同じ約 90 行（cfg の組みは少し違う: 背景は黒固定・generated 無し） | sceneOf（PostStack.buildReusing → passSpecs → composeScene → softSceneOf。14 行）・黒の背景 | 固有の 14 行は B 案で App から導けるか spike で確かめる |
| render/FlowVideo.flix | 36 | 2D と同じ | sceneOf（後がけを通さない・View.frame + View.hud）・cfg 組み | TapeSpec の `scene` 欄で受ける |
| Shots.flix・Starts.flix | 39・34 | 形 | 全部固有 | 動かさない |

### 他のテンプレート（読んで数えただけ。直さない）

| テンプレート | E2e | SceneRender | FlowVideo 等 | 寄せられる見込み |
|---|---|---|---|---|
| hd2d-starter | 51（15 行が共通） | 210 | なし | 共通部は同形 |
| retro3d-horror-starter | 71（同上） | 129 | VideoRender・SfxRender | 同上。VideoRender は別形 |
| rpg-starter | 120（同上） | 102 | VideoRender・VideoAuditEntries | 同上 |
| tidepool-starter | 46（同上） | 105 | VideoRender・VideoAuditEntries | 同上 |
| sound-novel-starter | 111（同上 + serveHeadless） | 300 | FlowVideo・MigrateOut・Tape* | 同上。Tape 系は novel 固有で寄せない |

→ E2e の共通 15 行 × 7 本は**既存の口 2 行**で置き換わる。SceneRender の共通約 90 行 × 7 本が `ShotOut` の 1 か所になる。今回直すのは 2 本。

## 2. エンジンに足す口（案）

### 名前の根拠（docs/engine-dev.md の名前の付け方）
- 既存の兄弟: `VideoOut`（動画を書く）・`GpuShot`（GPU で 1 枚撮る）。静止画を全場面書く口は **`ShotOut`**（VideoOut の対）。造語は使わない。
  engine は shot の語で揃っている（`GpuShot`・`App.withShots`・`shotsDir`・`writeShotRecord`）。`HeadlessShot` は layers.json で `Headless*` が devtools（engine_tools）の名前なので置き場と食い違う。
- 動詞は表のとおり: `write*`（書く・VideoOut と同じ）・`*Main`（入口の中身。既存の `Flow.Cli.main`・`mainOf`・`vocabMainOf` の兄弟）。
- **`*Of` は `Flow.vocabOf` などの「引数から作る値」と紛れるので入口には使わない**。`DevTools` は `App.DevTools` があるので避ける。

### 置き場と層（bin/lint-rules/layers.json）
- `ShotOut` は GpuShot（render_gl 経由）・HeadlessRender（engine_tools）・App（engine_world）を全部呼ぶので、**engine_full/src/full/**（`assembly`・deps `*`）に置く。GpuShot・VideoOut と同じ棚。**layers.json の例外は足さない**。
- engine_full_web は engine_full の木を丸ごと含む（Makefile 1179〜）ので ShotOut は束に入る。守るのは「Game.app（WebMain が走らせる物）から ShotOut へ届かない」こと。

### 口の一覧（第 3 版）

```
// 1. Flow.Cli・App への追加は 0。
//    E2e の入口は既存の Flow.Cli.main(app)・Flow.Cli.writeVocabOf(app) を呼ぶ 1 行ずつ（jobs は消す: 問い 3）。
//    指紋の元の字は、ShotOut も Flow.Cli.fingerprintPart と同じに App.Internal.RecFields.toolsOf を読む（pub を足さない。理由は下）。

// 2. ShotOut（engine_full/src/full・新しい mod）。SceneRender の共通約 90 行が消える。
pub type alias Spec[w] = {
    loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO,   // Game.app(loadDocs) の thunk
    scale = Int32,                                           // 描き出しの倍率（今は 2）
    ttf = String,                                            // 字。project.json の fonts から導けるなら消す（spike の項目 6）
    cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig,  // 2D の shapeAntialias = false・背景など。上書きの 1 欄だけ
    ...                                                      // view の持ち方で決まる残り（下の B 案）
}
pub def writeAll(spec): List[String] \ IO     // 今の allShots。Main の App.onRenderRequest へ渡す
pub def oneMain(spec): Unit \ IO              // SceneRender.one の中身（SHOT の解釈・GPU 道・CPU へ落ちる所・writeShotRecord）
pub def allMain(spec): Unit \ IO              // SceneRender.all の中身
//   jobs は足さない（問い 3 で消す）。要るなら後から 1 行で足せる。

// 3. VideoOut（既存）へ 1 口。FlowVideo の共通約 25 行が消える。
pub def tapeMain(spec: VideoOut.TapeSpec[w]): Unit \ IO     // FlowVideo.playJob の中身（FLOW・FLOW_OUT・fps 30）。exit まで行う
//   既存の main（Unit・exit する）の形に合わせる。入口の 1 行が `= VideoOut.tapeMain(spec())` で済む。
//   Int32 を返す形にするなら兄弟は `tapeMainOf(spec, env): Int32`（採らない）。
pub type alias TapeSpec[w] = {
    loadApp = ...,
    title = String,                                          // 表の題。GameDoc 由来で project.json の title とは別物なので spec に置く
    probes = List[Flow.Probe[w]],                            // E2e.table()#probes。App の pub の読み手が無いので spec で受ける
    scene = Option[...],                                     // 3D は「後がけ無し + View.hud」。None なら App の view（B 案の時）
}
//   VideoOut → ShotOut の向きを作らないよう、TapeSpec は ShotOut.Spec と別の record にし、共通の欄（loadApp・scale）だけ同名にする。
```

要点:
- **場面の World は spec に渡さない**。`App.shotNames(app)` と `App.buildStart(app, design, App.shotStartName(name), Map.empty())`（どちらも pub で既にある）から引く。
  `buildStart` が Err の場面は、黙って落とさず 1 行言って飛ばす（error-handling の決まり。`VideoOut.writeTape` が Result を返すのとは別に、`writeAll` は今の `allShots` の型 `List[String]` をそのまま持ち上げる）。
- **指紋は pub を足さず Internal を読む**（推し）。名前の問題（`get*` は取り出すだけの動詞。ゲームの関数を world に当てて字を作る物に使えない・8 字の指紋と元の字が紛れる）が消え、
  ShotOut が Internal を呼ぶ形（GpuShot の前例）と揃う。どうしても pub にするなら名前は `App.fingerprintTextOf(app, world): Option[String]`（既存の `App.Internal.DevTools.fingerprintText` と同じ語）。
- design は `App.loadProjectDesign(".")`（project.json の designWidth）から導けるので spec に入れない。

### A 案と B 案（spike (a) を先にやり、判定の決まりで 1 つに決める）

第 1 版の A 案（`scene: (ViewCtx, w) -> List[PlacedItem]`）は**表せない物がある**:
- 3D: `HeadlessRender.renderPngFull(cfg, HeadlessRender.Scene, name)` の `Scene` は後がけ（passes）を持つ。PlacedItem の列では落ちる。
- 2D: `renderPngSoft(cfg, Render.softSceneOf(texInfo, items), name)` の `texInfo`・`cfg.generated`（`App.generatedOfAtlases(Res.atlases(res))`）・`shapeAntialias = false`・`frameW = World.designWidth() * scale` も要る。

- **B 案（先にこれ）**: App から view・plan・generated を取って CPU の道も GPU の道と同じ App を通す。
  - **view の持ち方は (ii) を推す**: ShotOut が `App.Internal.Paint`（`sceneItems`・`staticPausedItems`・`buildFrameReusing` など）を呼ぶ。前例は GpuShot。GPU と CPU が同じ App の view を通る（計画の目的どおり）。
    (i) Spec に `view` 欄を持つ形は、Game.app に渡した式（2D は `Resources.view(View.frame)`）を 2 回書くので取らない（(ii) が通らない時だけ）。
    「engine_full が Internal を呼んでよい」を layers の決まりとして良いかは**人に確認**（問い 1）。
  - **Spec に残る欄**: `loadApp`・`scale`・`ttf`（project.json の fonts から導ければ消す）・`cfg` の上書き 1 欄（2D の非 AA と背景）。**「ゲームが渡すのは倍率だけ」は成り立たない**。
  - 静的な層（2D の frameBorder）は `Paint.staticPausedItems(app, design, world)` で足す順を ShotOut が持つ。
  - `App.buildFrame` は camera を掛ける（`sceneLayers` が `composeScene(center, z, …)`）。今の CPU の道は `View.frame` を素で描く。camera を持つゲームでは絵が変わる（game-starter 2 本は camera 無しなら一致するはず）。
- **A 案（B が下の決まりで通らない時だけ）**: `scene` を `-> HeadlessRender.Scene` で返す形にし、cfg の上書きは同じ 1 欄。FlowVideo の「後がけ無し」は TapeSpec の `scene` 欄。
- 理由: A を入れてから B へ替えると Spec の形が 2 回変わり、migrations も 2 回書く。

**判定の決まり（spike (a) の終わりに親が見る）**:
1. 2D・3D の**全場面**の PNG（CPU の道）が reference とバイト一致 → B。
2. どちらかが一致しない → 差の画素数を出す。原因が cfg の上書き 1 欄・ttf の欄で消えるなら B + その欄。消えなければ A。
3. **2D だけ B・3D だけ A のように Spec を 2 つ持たない**。1 つの形で両方を通す。通らなければ A に倒す。
4. 差が残ったまま入れない（人の決まり: 画素の差が出たら入れる前に止めて報告）。

**spike (a) の確かめる項目**（3〜4 h・worktree。`make worktree-seed` から。java を回す担当なので同時に回す数（2 本まで）に数える）:
1. game-starter 2D と 3D の reference とバイト一致するか（CPU の道）。
2. 静的な層（frameBorder）を `Paint.staticPausedItems` で足す順で一致するか。
3. camera の扱い（掛かるか・掛けない選択ができるか）。
4. 背景: `App.withScreenClear` が既にある。**2D**（game-starter の Game.app は `withScreenClear` を呼んでいない。Main 側かも未確認。`ThemeDoc.rec(res#theme)#bg`）も **3D**（描き出しは黒・project.json の clearColor は空色で実機の clear とずれている）も、App から導けるか見る。出ないなら cfg の上書きで渡す。ずれの修正は別の話として記録だけ。
5. `buildStart` 経由の World が `Shots.worldOf` 直と同じか（1 本の reference 一致で足りる。t=renderTime も効く）。
6. 字（ttf / FontAtlas）: 今は `SceneRender.ttf()` = `"assets/PixelMplus10-Regular.ttf"` をゲームが持つ。project.json の `fonts`（default の path）から導く読み手（ProjectLoader 側）が pub であるか。無ければ Spec の欄。
7. tape の `scene`: B 案が通っても TapeSpec の `scene` 欄は 3D（後がけ無し + View.hud）のために残るか。残るなら `Option` で持つ。

## 3. ゲーム側に残る物と置き場

**人の決め（12-07）**: 置き場の物差しは「ゲームのコードとして頻繁に変わるか」。頻繁に変わらない開発用の物は `src/dev/` に置く。
E2e・Shots・Starts（場面やテストの欄を足す時だけ変わる）も、描き出しの道具（SceneRender・FlowVideo）も `src/dev/` の下へ移す。src 直下にはゲーム本体だけが残る。

```
src/
  Game.flix  World.flix  View.flix …   ← ゲーム本体
  dev/
    E2e.flix       ← mod E2e のまま。roles・probes・fingerprint（固有）＋ 入口 2 行（play・vocab。既存の Flow.Cli.main・writeVocabOf を呼ぶ）
    Shots.flix     ← mod Shots のまま
    Starts.flix    ← mod Starts のまま
    render/
      SceneRender.flix ← mod SceneRender のまま。spec 1 つ＋入口の宣言（one・all）＋ allShots（Main が呼ぶ）
      FlowVideo.flix   ← mod FlowVideo のまま。入口の宣言（play）＋ spec
```

**`dev` は lint から外さない**（skipDirs に `dev` を足さない）:
- E2e.table・fingerprint・Shots.worldOf・Starts.all は Game.app に繋がり、実機・ブラウザ版の束に入る。lint（`game-unsafe`・`game-unchecked-pure`・`clock-made-time` など）は今の src 直下と同じに効かせる。
- 外れるのは今と同じ `render/` の下（出荷されない描き出しの道具）だけ。
- 「出荷されるか」と「lint から外すか」は別の物差しで、`dev` は前者を言わない（README と各ファイルの先頭に「dev はゲームの遊びを直す時に読まない物。出荷はされる」の 1 行）。

**`src/dev/render/` で Go・forbid が今のまま効くか**（親が go を読んで確かめた）:

| 場所 | 見分け方 | `src/dev/render/` で |
|---|---|---|
| go/audio.go `isRenderFile` | パスのどこかに `/render/` | 効く（直し 0） |
| go/internal/view/view.go 133 | 親フォルダの名前が `render` | 効く（直し 0） |
| bin/lint-rules/forbid.json の `skipDirs: ["test","render"]`（137 行） | パスのどの段でもフォルダ名 `render` | 効く（直し 0） |
| go/internal/fontbake/collect.go 135 `DefaultDevDirs = {"src/render","src/sim"}` | 根からの前方一致 | **効かない**。`"src/dev/render"` を 1 つ足す（`src/render` は古いゲームのため残す）。足さないと SceneRender にしか無い字が必須扱いになり、生成する字とアトラスが変わる |
| templates/game-starter・game-starter-3d の lint/rules.flix（`appFiles()`・`isViewFile`・`isAppBoundary` の `src/render/` 判定） | 前方一致 | `src/dev/render/` へ直す（2 本だけ。他の 5 本は触らない） |
| headless-run・migrate/shoot.go | src を再帰で探す | 効く（直し 0） |

- 入口の宣言は headless-run の拾い方に合わせる（`pub def one(): Unit \ IO = ShotOut.oneMain(spec())`。引数なし・IO だけ・宣言が 1 行・1 ファイル 1 mod）。
- Game.flix には開発用の配線（withStarts・withShots・withFlow・withFingerprint・withStatusLine）が 12 行ほどコメント付きで残る。
  `Dev.app` を別に作って本体と分ける案は実機・ブラウザ版・テストの道が変わるので今回は入れない。5 行を `App.withDevHooks({starts, shots, flow, fingerprint})` の 1 口にまとめる案は後の計画として記録だけする。
- Main.flix の開発用（withAnnotationContext・withDebug・onRenderRequest）も残す。onRenderRequest の引数だけ `SceneRender.allShots` のまま（名前を変えない）。
- `DocSchemas.flix` は src 直下に残す（今回は動かさない。後の Doc 生成の計画と一緒に決める）。

### 名前・置き場を決め打ちしている所

**置き場を `src/dev/` へ動かすので、上の表の 2 つ（fontbake・rules.flix）に加えて lint の規則と docs の文言を直す**:

| 場所 | 中身 | 直し |
|---|---|---|
| templates/game-starter/lint/rules.flix・game-starter-3d/lint/rules.flix | `pub-no-caller` の allowIn が `Fn.SceneRender_jobs`・`Fn.E2e_jobs`・`Fn.FlowVideo_jobs` を名前で許している | jobs を消すので **この 3 行を消す**（残すと `Fn.*` の名前が無く規則のファイルがコンパイルで止まる）。`appFiles()`・`isViewFile`・`isAppBoundary` の `src/render/` 判定を `src/dev/render/` へ。他の 5 本は触らない |
| docs/headless-render-recipe.md | SceneRender を手で書く手順そのもの | 「ShotOut に spec を渡す」手順へ**書き直し** |
| docs/flow.md・docs/audio.md・docs/art-ref/visual-dict/3d.md・docs/modules/debug.md・input.md・docs/design/render-speed.md・.claude/skills/render-loop/SKILL.md | E2e・SceneRender を直す手順の案内 | 新しい口の使い方へ（置き場の案内は今のまま。`make lint-doc-refs` が数える） |
| templates/game-starter/README.md・game-starter-3d/README.md | ファイルの案内 | `src/render/` は描き出しの道具で、遊びを直す時は読まない旨の 1 行 + 場面を足す手順から `Shots.flix` へ案内 |
| agents-pack/agent-eval/engine.json（309・313・314・315・386 行） | プロンプトの文言と expect の正規表現 | 314・315 の expect に `ShotOut\.` を足す（足さないと新しい答えが不正解になる）。回し直しは人に相談 |

**mod 名・入口の名前（変えない）**:

| 場所 | 決め打ちの名前 |
|---|---|
| go/internal/launcher/launcher.go 162・177・187 | `SceneRender.one`・`SceneRender.all`・`E2e.play` |
| go/internal/flow/run.go 44 | `E2e.vocab` |
| mk/game.mk 371〜379 | `E2e.vocab`（flow-vocab）・コメントに `E2e.play` |
| mk/tape.mk 94 | `FlowVideo.play` |
| bin/headless-run 29・58・190・670 | 常駐の既定 `E2e.serveHeadless`・絞った jar の既定 `SceneRender`（`FGE_HEADLESS_NARROW`） |
| bin/determinism.sh 10・118 | `E2e.play` |
| bin/flix 28〜34 | `--entrypoint SceneRender*` に `-Djava.awt.headless=true` |
| bin/lint-rules/hooks.json 127 | `entryDefault: E2e.serveHeadless` |
| go/internal/migrate/shoot.go・shootworker.go | `FlowVideo.play`・`FlowVideo.restore`・`E2e.serveHeadless`・ファイル名 `FlowVideo.flix`（再帰で探す。置き場を動かさないので影響なし） |
| go/internal/talk/talk.go 4・16・287 | `E2e.serveHeadless` |

結論: **入口の mod 名は変えない**。置き場は動かすが、Go は fontbake の `DefaultDevDirs` に 1 つ足すだけ（engine の道具の直し＝相談事項）。Makefile・sh・forbid.json は直し 0 件。直すのは rules.flix 2 本（allowIn と `src/dev/render/` 判定）・README・docs（置き場の案内も）・agent-eval。

## 4. 外のゲームを壊さない移し方

- **古い口は消さず足すだけ**。`Flow.Cli.mainOf`・`vocabMainOf`・`App.Headless.job`・`GpuShot.renderShots`・`VideoOut.writeTape`・`HeadlessRender.*` は 1 文字も変えない。外のゲームの SceneRender・E2e・FlowVideo は今のまま動く。
- ShotOut・`VideoOut.tapeMain` は**新しい名前の追加**（セマンティックバージョンの minor）。`make check-api-released` が緑のまま。
- `bin/fge api-digest`（docs/api-digest.md の再生成）と `docs/module-index.md`（`make module Q=ShotOut`）を作り直す。go の TestRepoDigestIsUpToDate が古さで鳴る（最近のコミット f8881a302 と同じ事故）。
- **docs/migrations/<次の版>.md**: 「テンプレートは dev の配線をエンジンへ寄せた。外のゲームは**直さなくてよい**。直したい時は次の対応表で置き換える」と書く。書式は 0.128.0.md の手書きの節に合わせる。
  対応表（古い自前の関数 → 新しい口）: E2e.playJob・vocabJob → `Flow.Cli.main`・`Flow.Cli.writeVocabOf`（**既存の口**。新版を待たず今すぐ置き換えられる）/ oneJob → `ShotOut.oneMain` / allShots → `ShotOut.writeAll` / FlowVideo.playJob → `VideoOut.tapeMain`。
- ShotOut は engine_full で `bin/fge refactor` の engine 根の索引に入っていない（`search writeTape` が 0 件）。AI が引くのは api-digest か `bin/fge api` になる。ゲームの README から `docs/api-digest/engine_full.md` の行へ案内する。
- **agents-pack の文書**: `src/render/`・`E2e`・`Shots.flix` を直接書く所は agents-pack 内には novel.md の 1 か所だけ。配られる文書でファイル配置を説明するのは templates/*/README.md と docs/headless-render-recipe.md・docs/flow.md。この 3 つを直す。
- 新規ゲームは `make new-game` が templates/game-starter を写すので、写される側が新しい形になるだけ。既存ゲームの `bin/fge engine-upgrade` は src を触らない（置き場を動かさないので確かめるだけ）。

## 5. 絵・reference が変わらない確かめ方、段、見積もり

### 確かめ方（下の順に、絞って回す。全量はリリース前の 1 回だけ）
1. 移す前に `make render-all` を game-starter・game-starter-3d で 1 回回して build/shots/ を `debug/before/` へ退避（バイト比較の基準。`make reference-check` が既に reference/ と比べるのでこれが主）。
2. 各段の後: `make check`（型）→ 対象テンプレートの `make test`（TestGame・TestStarts・TestRules）→ `make reference-check`（バイト比較 + render-budget）。
3. flow: `make flow FLOW=e2e/<名前>.flow` をテンプレートの e2e/*.flow 全部で回す（語彙 e2e/vocab.json が変わらないこと = `git diff e2e/vocab.json` が空。E2e が既存の `Flow.Cli.main` に替わる点がここで確かめられる）。
4. 動画: game-starter の `make tape FLOW=e2e/tape.flow`（FlowVideo を通す）で `drawhash.txt` が変わらないこと。
5. 描き出しの GPU の道: `make render SHOT=main`（GPU）の PNG を前後で SHA 比べする（`GpuShot.renderShots` へ渡す (World, path) の作り方が App の shots 経由に変わるため。違ったら画素の差を数えて止める）。
6. `make check-api-released` は追加だけなので緑のはず。`docs/api-digest/engine_full.md` に ShotOut が載ることを見る。
7. 画素の差が出たら**入れる前に止めて報告**。先に差の画素数を出し、目で見るのは最後の少しだけ。

### 段
| 段 | 中身 | 担当 | 見積もり |
|---|---|---|---|
| 0 | **spike (a)**（2 節の 7 項目 + 判定の決まり）。結果で A 案か B 案かを決める | sonnet・読むだけ＋小さな使い捨ての実験（worktree。worktree-seed から。java 担当に数える） | 3〜4 h |
| 1 | engine: `ShotOut`（engine_full/src/full）＋ `VideoOut.tapeMain` ＋ テスト。既存の SceneRender の本文をそのまま持ち上げる（挙動を変えない）。`bin/fge layers` が緑。api-digest 再生成は最後に 1 人 | sonnet・設計のレビューだけ opus | 4〜5 h |
| 2 | game-starter を新しい口へ（E2e の入口 2 行・SceneRender の spec・FlowVideo の spec・rules.flix の allowIn 3 行を消す）。reference-check・flow・tape が前と同じ | sonnet | 1.5〜2 h |
| 3 | game-starter-3d を同じに（3D の後がけ・loadApp に HeadlessLoad.handle・rules の同じ直し） | sonnet | 1.5〜2 h |
| 4 | docs（`headless-render-recipe.md` は書き直し・他は新しい口の案内）・README・migrations・api-digest・module-index・agent-eval の文言と expect | sonnet | 2〜2.5 h |
| 5 | レビュー（仕様漏れ・リファクタの余地）・まとめて全量 1 回（リリース前なら） | 親が検証 | 1〜1.5 h |

合計 **13〜17 h**（第 2 版は 18〜23 h。Go・forbid・Flow.Cli・5a の分が消え、spike が 1 h 増えた）。
`src/dev/` を取るなら今の 18〜23 h に lint の外れを直す分（+1〜2 h）が要る（取らない）。
java・go・make を回す担当は同時に 2 本まで。描き出しとテストを同時に回さない。同じパッケージを 2 人に触らせない。
各段の終わりに担当が `plans/template-dev-to-engine.notes.md` へ引き継ぎメモを書く。

### 減る行数の見込み

| | 今（開発用） | 後 | 減る |
|---|---|---|---|
| game-starter（置き場は同じ） | 249 | 約 125（E2e 約 30・SceneRender 約 30・FlowVideo 約 14・Shots 31・Starts 22） | 約 -125 |
| game-starter-3d | 272 | 約 140（3D の scene 14 行が B 案で消えれば約 125） | 約 -130 |
| engine に足す行 | 0 | 約 165（ShotOut 約 130・VideoOut.tapeMain 約 35・テスト別） | +165 |
| 残り 5 テンプレート（今回直さない） | E2e 共通 15 × 5（既存の口 2 行で今すぐ置換可）・SceneRender 共通 約 90 × 5 | 後で同じ口へ移せる | 将来 約 -500 |

## 6. 人に決めてほしい問い

### 相談する事項（engine の拡張。実施前に人へ相談する決まり）
第 2 版の 5 つから減った（Go・forbid・Flow.Cli・App・フォルダの役の表・rules.flix 本文の直しは全部要らなくなった）:
1. **公開 API の追加**: `ShotOut`（engine_full の新しい mod。`writeAll`・`oneMain`・`allMain`）・`VideoOut.tapeMain`・TapeSpec。minor の追加で `make check-api-released` は緑のはず。
2. **engine_full の ShotOut が `App.Internal.Paint`・`App.Internal.RecFields` を呼ぶこと**（GpuShot の前例。layers の決まりとして良いか。問い 1）。
3. **go の fontbake の `DefaultDevDirs` に `"src/dev/render"` を足す**（1 行。`src/render` は残す）。
4. （申し送り・今回は直さない）migrate/shoot.go の `FLOW_VIDEO` 判定は後の sound-novel 寄せで壊れる。

各問いの「推し」は両レビューの意見。**決めは人がする**。

### 人に聞く問い（12-07 に全部決めた・推しのとおり）
1. **engine_full の ShotOut が `App.Internal` を呼んでよいか**（B 案の view と指紋の元の字を読むため）。推し: 良い。GpuShot が既に `Paint.paintOnce` を呼ぶ前例があり、GPU と CPU が同じ App の view を通り、指紋の pub を足さずに済む。
   だめなら Spec に `view` 欄を持つ（Game.app と同じ式を 2 回書く）＋ `App.fingerprintTextOf` を pub で足す。
2. **置き場**: 決めた（12-07・人）。E2e・Shots・Starts は `src/dev/`、SceneRender・FlowVideo は `src/dev/render/`。`dev` は lint から外さない。3 節。
3. **常駐（serveHeadless）**: (a) 死んだ行（3 本の `jobs()`・allowIn の 3 行）を消す (b) `E2e.serveHeadless` を足して常駐を生かす。推し: (a)。常駐は速さの話でこの計画の目的と別。消すと Flow.Cli への追加が 0 になる。要るなら後から `jobs` を 1 行で足せる。
4. **口の名前**: `ShotOut`（関数 `writeAll`・`oneMain`・`allMain`）と `VideoOut.tapeMain`（Unit を返し exit まで）でよいか。推し: 良い（engine は shot の語で揃い、`main` の形は既存の `Flow.Cli.main` と同じ）。

### 計画の中で決めた物（問いから外した）
- 入口の宣言をゲームに残す（headless-run の拾い方を変えると jar の鍵・常駐・narrow jar まで波及する）。
- `Dev.app` には分けない（後の計画に `App.withDevHooks` の案を記録）。
- probes・題は TapeSpec で受ける（App の API の追加を増やさない）。
- README は「`src/dev/` は開発用（テスト・描き出し）。遊びを直す時は読まない」の 1 行 + 場面を足す手順から `Shots.flix` へ案内。dev 側の初学者の足場: E2e.flix の先頭 3 行に「roles・probes・fingerprint はゲームを作る人が書く」。
- A 案か B 案かは spike (a) の判定の決まりで機械的に決める（2 節）。
- rules.flix は allowIn の 3 行を消すだけ（2 本。他の 5 本は触らない）。本文の `src/render/` 判定は直さないので他の写しとの食い違いも出ない。
- フォルダの役の表は今回作らない（後の src/gen/ の計画）。src/dev/ の決め（出荷される・lint は効く・遊びを直す時は読まない）はその表の最初の行にする。

## 7. リスク

- headless-run の入口の拾い方は宣言の行（引数なし・IO だけ・1 行）だけを見る。複数行の宣言だと拾えず flix run へ回って遅くなる。→ 入口の宣言は 1 行にし、spec は別の def に置く。
- `FGE_HEADLESS_NARROW=SceneRender` の絞った jar は SceneRender の入口だけを main に並べる。ShotOut が引き込む物（GpuShot・VideoOut・App.Internal）が増えて絞った jar が太る恐れ。→ 段 1 で `make render SHOT=main` の jar 作りの秒数（build/headless/last-build-seconds）を前後で比べる。
- ShotOut が App の shots から World を引く時の差は低リスク（spike の項目 5）。
- B 案は camera を掛けるので、camera を持つゲームで絵が変わる。→ spike の項目 3。今回の 2 本は camera 無しなら一致するはず。
- `VideoOut.tapeMain` が `FLOW_VIDEO` を読むようにすると migrate/shoot.go の新旧判定が壊れる。今回の 2 本は読まないので影響なし。
- api-digest・module-index の再生成を忘れると go の TestRepoDigestIsUpToDate が鳴る（直近のコミットで 2 回起きた）。
- agent-eval の expect に `ShotOut\.` を足し忘れると新しい答えが不正解になる。
- `src/dev/` へ移すと、fontbake の `DefaultDevDirs` を足し忘れた時に生成する字が変わる。→ 段の確かめで fontbake のアトラスと reference の SHA を前後で比べる（差が出たら入れる前に止める）。
- 外のゲーム（他のテンプレ 5 本・人のゲーム）は `src/render/` のまま動く（Go は両方を見る・mod 名は同じ）。
