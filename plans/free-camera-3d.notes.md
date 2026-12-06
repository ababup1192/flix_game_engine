# free-camera-3d 引き継ぎメモ

## 段 0（調べ）

調べた担当: 段 0。コードは変えていない。`bin/fge refactor` で引き、.flix に grep を使ったのは「engine の外（templates・bench・tools）に Annotate.State・Look を組む所が無いか」の 1 回だけ（索引が engine の src と engine_world/test しか引けず、templates は索引が作れないため）。

### 0. 計画と食い違う・計画を軽くできる事実（先に読む）

1. **`cameraEntry` の印は LoopState に要らない。** `Runner.localStep`（Runner.flix:303）は `decideBranch` の結果を受けた同じコマで `Branch.Paused => pausedStep(...)` を呼ぶ（:312）。Shift+F8 を押したコマがそのまま止めた 1 コマ目なので、`decided#cameraEntry` を `Runner.pausedStep`（:329）→ `Halt.pausedStep`（Halt.flix:19）へ **引数で渡せば足りる**（LoopState に欄を足さない・「1 回使ったら消す」も要らない）。LoopState を record で組むのは `initialState`（Runner.flix:88）1 か所だけだが、足さずに済む。
   - ただし `Halt.pausedStep` の呼び手は `Runner.pausedStep`（Runner.flix:330）1 か所だけ。引数を 1 つ足しても直す所は 2 か所（Halt の定義と Runner の呼び）。
   - 注意: リモートの `/halt` や起動時の `haltedNow` で止まった時は `decideBranch` を通らない（cameraEntry は偽のまま）。それで良い。
2. **`Paint.Look` を record で直に組む所は 2 か所だけ**: `Paint.plainLook`（Paint.flix:426-427）と `Halt.pausedLook`（Halt.flix:165-170）。ほかの Look への書き込みは `{ fixedAlpha = …, physicsAlpha = … | look }` の更新構文（Runner.buildFor :587・Runner.paintAndPresent :677）で、欄を足しても直さずに済む。テスト・templates・bench に Look を組む所は無い（`Paint.Look` の usages は src 5 か所・test 0）。
3. **`Annotate.State` を engine の外で組んでいる所は無い**（templates・bench・tools・src/engine・render_gl・engine_tools に `freeCamera`・`Annotate.State`・`Annotate.initial`・`Paint.Look`・`plainLook` を含む .flix は無し。含むのは `engine_world/test/TestAnnotate.flix`（`Annotate.initial()` を 13 か所で呼ぶだけ）と `engine_world/test/RenderStub.flix`（`plainLook` を引く）。record を直に組むのは `Annotate.initial`（Annotate.flix:50-54）と `Annotate.resetView`（:61-64、更新構文）だけ。
4. **`postSkeleton` は Scene3d のカメラを抱えない**（下の 3 参照）。ただし depth 系の Pass が「ゲームのカメラの far から決めた range」を持つので、far を替えると不整合になりうる（下の 3 の注意）。
5. `Render.onLeaf`（Render.flix:383）は Clipped の中の葉へ関数を届ける既存の部品だが **pub でない**（`def`）。`PostStack.Internal.Passes.sceneIn`（Passes.flix:412）・`App.Internal.AutoPreload.scenesOfItem`（AutoPreload.flix:77）・`sceneInputsIn`（Passes.flix:438）が Clipped 越しに Scene3d を辿る同じ形の先例。FreeCamera3d はこの形（`case Scene3d / case Clipped(c) => … c#inner / case _`）で書く。`Passes.largestSceneIndex`（:420）が「面積最大・同点は列の前（`>=` で前を残す）」で、`area`（:447）は `cmd#size#x * cmd#size#y`。どちらも非 pub なので mainScene は自前で書く（同じ規則）。

### 1. Paint.Look の組み立て所（欄 `camera3d` を足す時に直す所）

- 型: `App.Internal.Paint.Look`（Paint.flix:417-423、pub alias）= `{ view, inspected, fixed, fixedAlpha, physicsAlpha }`。
- 直接組む 2 か所: `Paint.plainLook(fixed: List[Render.PlacedItem]): Look`（Paint.flix:426）・`Halt.pausedLook(design, cursor, historyLen, anno): Paint.Look`（Halt.flix:154、非 pub。呼び手は Halt.pausedStep :93 の 1 か所）。
- 更新構文で書く 2 か所（直さなくてよい）: Runner.flix:587（buildFor）・:677（paintAndPresent）。
- 読む所: `ctxWithLook`（Paint.flix:49。fixedAlpha・physicsAlpha を読む）・`buildPainted`（:570・:575 で view を読む）。

### 2. Annotate.State#freeCamera の読み書き（全 7 か所）

型は今 `Option[{ center = Vec2.Vec2, zoom = Float64 }]`（Annotate.flix:36）。

| 種類 | 場所 |
|---|---|
| 組み立て | Annotate.flix:51（`Annotate.initial`、`freeCamera = None`） |
| 書き | Annotate.flix:64（`resetView`、None へ戻す。呼び手は `App.resumePoint` App.flix:1036 の 1 か所） |
| 書き・読み | Halt.flix:40（C で入り切り。`match scrubbed#freeCamera { Some(_) => None; None => Some(gameCameraOf(r, design, displayed)) }`） |
| 読み | Halt.flix:45（`freeCameraApp(gameApp, toggled#freeCamera)`） |
| 読み | Halt.flix:115（`annotateStep` の `match state#freeCamera`） |
| 書き | Halt.flix:124（`{ freeCamera = Some(moved), prevPanActive = panActive | next }`） |

- `RemoteDebug`・`DevTools`・`App.flix` は `Annotate.State` を型で受けるだけで freeCamera を読み書きしない。
- 型を `Option[Annotate.FreeCamera]`（`Flat({center,zoom})` / `Orbit(OrbitState)`）に替えると、上の Halt の 4 か所と Annotate の 1 か所が直す所。`Annotate.freeCameraStep`（Annotate.flix:257、`{drag, scroll, cursorFromCenter}` と `{center, zoom}` を取り `{center, zoom}` を返す pub）は **変えない**（テストあり。Flat の中身をそのまま渡す）。

### 3. buildPainted と frame・postSkeleton

- `buildPainted(app, warnOnce, diagnostics, design, display, world, look: Look, tileCache): Option[Built] \ (ef + GpuResources)`（Paint.flix:557-581）。
- `frame` の作り方（:564）: `buildFrameReusing(app, design, ctx, world, toItems, tileCache#postSkeleton): FramePlan`（Paint.flix:80-88）。`FramePlan = { plan: Render.PassPlan, items: List[PlacedItem], skeleton: Option[PostStack.Skeleton] }`（:98）。
  - `postStack` 無し: `{ plan = gamePlan, items = worldThenHud(layers#world, layers#hud), skeleton = skeleton }`（world は frame#items に入る。ゲーム自身の Pass は `gamePlan` = `lookOf(r)#passes(world)` の items に入る）。
  - `postStack` 有り: `postStackFnOf(post)({ base, design, clear, world, layers, plan = gamePlan, skeleton })` が `FramePlan` を返す。world の層は plan の scene パスへ入る。
- `frame` の使われ方: `frame#plan` は :566 で `PassReads.resolveWith(facts, tileCache#passTargets, frame#plan)` → `notePassIssues` を通って `plan`。`frame#items` は :571 の `scene` → `inspected`（Annotate.applyInspectItems で見え方を掛ける）→ `items`。`frame#skeleton` は :580 で `Built#postSkeleton` へ。つまり **差し替えを入れる所は :564 の直後（`frame` を組んだ直後、`facts`・`resolveWith` より前）**。`resolveWith` は plan の中の Scene3d を読むかもしれないので、先に差し替えてから通すのが安全（確かめるのは段 1b）。
- **`postSkeleton`（`PostStack.Skeleton` = `SkeletonData(Passes.Skel)`、PostStack.flix:461-465）は Scene3d のカメラを抱えない。** `Skel = { source: Stack, sizeClass, size, fields, tail = { fogOn, focus = Option[(Float64, String, Float64, Bool)] }, bare = { before, bloom, soft, main, finishing, distort } }`（Passes.flix:141・137・131）。`bare` は「Spec だけで決まる Pass の並び」で World の絵（Scene3d）を持たない。`TestPostStackReuse.testSameStackWithAnotherCameraFarRebuildsTheSkeleton`（:115）が示す通り、骨組みは **camera の far から決まる値（depth の range・focus）に依存して組み直す**だけで、camera そのものは持たない。カメラだけ替えても骨組みの使い回しで古い絵が出る事は無い。
- **注意（段 1b の確かめ事項）**: postStack 経由では depth の Pass（`ps_depth_far` など）の items が、一番大きい場面の Scene3dCmd のコピーを持つ（`Passes.depthItemOf` Passes.flix:457 は `Scene3d.scene(cmd#camera, cmd#size)` から組み、`Output.Depth({near, range})` の range は **ゲームの camera の far から作った値**）。`swapSceneCamera` が「主役と同じ camera を持つ Scene3d を plan の全 Pass から探して替える」ので、depth の Pass のコピーも同じカメラなら一緒に `free` へ替わる（同じカメラという条件を満たす）。しかし **range は替わらない**。計画の「回り込みの間 `far = max(far, 距離の 4 倍)`」を入れると、色の絵の far と depth の range が食い違い、AO・霧・DoF の奥行きがずれる。段 1a/1b で「far は替えない（base の far のまま。近づき過ぎ・遠過ぎは dist の範囲で収める）」にするか、far を替えて画素を見る（段 1c）かを決める。`cmd#screenInputs`（`Scene3d.screenInputs({depth, depthRange, …})`、Passes.flix:273）も range を持つ。
- 面積が最大の場面の選び方は PostStack と同じ規則にそろえる（`largestSceneIndex`）と、PostStack が screenInputs を入れる場面と主役が一致する。

### 4. 型の形

- `Render.PassPlan = { passes: List[Pass], targets: Map[String, RenderTarget.Descriptor] }`（Render.flix:859）。`Render.Pass = { name: String, clear: RenderTarget.LoadOp, items: List[PlacedItem] }`（:792）。`Render.PlacedItem = { at: Vec2.Vec2, item: Item }`（:78）。
- `Render.Item` の関係の枝: `Scene3d(Scene3d.Scene3dCmd)`（:69）・`Clipped({ rect: Rect2.Rect2, inner: Item })`（:50）・`MultiMesh2d(Group)`（:74）・Sprite/Text/Box/Poly/Shader。
- `Scene3d.Scene3dCmd`（Scene3d.flix:823-828）の欄: `size: Vec2.Vec2`・`camera: Camera3d.Camera3d`・`instances: List[Instance3d]`・`groups: List[StaticGroup]`・`multiMeshes: List[MultiMesh3d.MultiMesh3d]`・`billboards`・…・`unitsPerMeter: Float64`（既定 1.0・Scene3d.flix:856。`Scene3d.withUnitsPerMeter` :859）・`screenInputs: Option[ScreenInputs]` ほか。カメラは `{ camera = free | cmd }` で替える。
- `Camera3d.Camera3d`（Camera3d.flix:13）= `{ eye: Vec3.Vec3, yaw, pitch, fovY, near, far: Float64, lensShift: Vec2.Vec2, roll: Float64 }`。`Camera3d.camera(eye, yaw, pitch, fovY)`（:19）は near 0.1・far 100・lensShift 0・roll 0。
- 向きの約束: `forward(c) = (sin yaw·cos pitch, −sin pitch, cos yaw·cos pitch)`（:36。**pitch が正で下を向く**・yaw 0 は +z）。`levelRight(c) = (cos yaw, 0, −sin yaw)`（:50）。`right`・`up`（:40・:46）は roll を掛けた物。
- 関数（全部 pub）:
  - `Camera3d.forward(c): Vec3.Vec3`・`Camera3d.right(c): Vec3.Vec3`・`Camera3d.up(c): Vec3.Vec3`（長さ 1）
  - `Camera3d.centerRayDirection(c, aspect: Float64): Vec3.Vec3`（:26。lensShift を入れた画面の真ん中の向き）
  - `Camera3d.screenPointToRay(c, size: Vec2.Vec2, p: Vec2.Vec2): Ray3d.Ray3d`（:80。p は描き物の左上が 0 の px。lensShift・roll を入れる。`size` の辺が 0 以下なら forwardRay）。中心のレイは `screenPointToRay(c, size, size / 2)`（centerRayDirection と同じ向き。size を持つので aspect を別に渡さずに済む）
  - `Camera3d.forwardRay(c): Ray3d.Ray3d`・`Camera3d.hasLensShift(c): Bool`
- `Ray3d.Ray3d = RayData`（不透明）。`Ray3d.origin(r): Vec3`・`Ray3d.direction(r): Vec3`・`Ray3d.pointAt(r, distance): Vec3`（Ray3d.flix:26-32）・`Ray3d.ray3d(origin, toward): Ray3d`。
- `Ray3d.nearestInstance(r: Ray3d, maxDistance: Float64, instances: List[Scene3d.Instance3d]): Option[(Scene3d.Instance3d, Ray3d.RayHit)]`（Ray3d.flix:207）。`RayHit = { distance: Float64, point: Vec3, normal: Vec3 }`（:12）。見つけた距離より奥は調べない。**テストでは Instance3d を作る必要がある**（`engine/test/TestRay3d.flix:178 testNearestInstancePicksTheCloser` が組み方の先例）。
- `Scene3d.instancesOf(scene: Scene3dCmd): List[Instance3d]`（Scene3d.flix:903）は **instances の後ろに groups の物（`groupInstancesOf`）、その後ろに multiMeshes の物（`MultiMesh3d.toInstances`）を 1 体ずつ並べた列**を返す。計画の「groups・multiMeshes まで列にする」はそのまま `instancesOf` で足りる。`Annotate.named3d`（Annotate.flix:339-350）が既にこの形: `Camera3d.screenPointToRay(sc#camera, sc#size, p - placed#at)` → `Ray3d.nearestInstance(ray, sc#camera#far, Scene3d.instancesOf(sc))`。
- `unitsPerMeter` は `Scene3dCmd#unitsPerMeter`（Scene3d.flix:826）。`Camera3d` には無いので、pivotOf は Scene3dCmd を受ける（`pivotOf(sc: Scene3dCmd)` の形）。

### 5. decideBranch・LoopState・F8

- `App.Internal.Runner.decideBranch(input: { f8Pressed: Bool, canDebug: Bool, remoteHold: Bool, wasPaused: Bool }): { branch: Branch, toggled: Bool }`（Runner.flix:218-226、pub）。`Branch = Paused | Resuming | Running`（pub enum :184。`Eq, ToString`）。
- 呼び手は **`Runner.localStep`（Runner.flix:305）1 か所**。ほかはテスト 7 本（`engine_world/test/TestApp.flix:678` から `testDecideBranchF8Pauses`・`F8Resumes`・`AfterResumeRuns`・`StaysPaused`・`RemoteHoldBlocksF8`・`NoDebugBlocksF8`・`RemoteHoldKeepsPaused`）。テストは `running()`（TestApp.flix:672-674）= `{ f8Pressed = false, canDebug = true, remoteHold = false, wasPaused = false }` を `{ f8Pressed = true | running() }` の更新構文で使う。**入力に `cameraPressed` を足す時は `running()` に 1 欄足せば 7 本は直らずに済む**。戻り値の欄を足しても既存テストは `b#branch`・`b#toggled` だけを読むので壊れない。
- `localStep` の入力: `App.justPressed(GameEngine.Key.F8, frame)`（`frame#justPressed` の集合に F8 があるか = **押した瞬間のエッジ**）・`st#flags#canDebug`・`hookHoldsControl(hooks, st#tools)`・`st#anno#paused`。Shift は `App.isDown(GameEngine.Key.LeftShift, frame) or App.isDown(GameEngine.Key.RightShift, frame)` で読める（`Frame#down`: App.flix:28。LeftShift・RightShift は GameEngine.Key にある、GameEngine.flix:205・209）。
- `LoopState[w]`（Runner.flix:128-159）に今ある欄: world・design・flags・prevKeys・prevMouseButtons・prevCursor・anno・history・stepState・audio・tileCache・glyphSeen・budgetWarned・warnOnce・cursorShown・captureShown・lastDiagnostics・outputKeys・tools・assets・loadWait・waitSettings・publishedWait。組むのは `initialState`（:86-99）だけ。
- **Shift が flow（記録）に残る仕組みへの影響は無い**: `loop`（:253）は毎コマ `readFrame`（:345）で Frame を作り、`Frame#down` に Shift は常に入る（ふつうのキーと同じ）。F8 を押したコマは `localStep` で Paused へ入り、止めている間のコマは World に触れず Flow にも書かれない（計画 §2 の「記録」行と同じ）。Shift は走っている間もゲームの入力として今まで通り記録される。flow の変更は不要。
- Shift+F8 を止めている間に押した時: `decideBranch` が F8 と同じに Resuming へ（cameraEntry は偽）。

### 6. Halt.pausedStep の中

- `Halt.pausedStep`（Halt.flix:19-110）の流れ: `scrubStep`（← →）→ `jumpStep`（Home・End・`]`・`[`・P）→ `displayed = App.worldAt(history, scrubbed#scrub, world)` → **C の入り切り**（:39-44。`App.justPressed(Key.C, frame)` で `freeCamera` を `None` か `Some(gameCameraOf(r, design, displayed))` に）→ `freeCameraApp`（:45）→ マウス入力の組み立て（:47-53、`Annotate.MouseInput` = `{ cursor = getMousePosition(), leftDown = isMouseButtonPressed(Left), middleDown = …(Middle), spaceDown = App.isDown(Space, frame), scroll = frame#wheel, design }`）→ `annotateStep` → 注釈の書き出し → 描き（`paint`）。
- **C の扱い**: 止めた 1 コマの中で見る。Running では見ない。右ボタンと Alt・Shift は MouseInput に入っていない（`MouseInput`（Annotate.flix:40）= cursor・leftDown・middleDown・spaceDown・scroll・design。組む所は Halt.flix:47 と `TestAnnotate.idleInput`（:27）の 2 か所）。右ボタン・Alt・Shift を足すなら `MouseInput` に欄を足し、組む 2 か所を直す（`idleInput` は更新構文なら直さなくて良いか要確認）。
- **再開（F8）・スクラブ**: 再開は `Runner.resumingStep`（:375）→ `App.resumePoint`（App.flix:1033）→ `Annotate.resetView`（freeCamera = None・paused = false・scrub 0 等）。**スクラブの間は `scrubbed` に `freeCamera` が保たれる**（`scrubStep`・`jumpStep` は `freeCamera` を更新しない）。スクラブでゲームのカメラが動いても Orbit の `base` は変わらない（計画どおり。差し替えは毎コマ mainScene で決め直す）。
- **`freeCameraApp(app, camera: Option[{center, zoom}]): App`**（Halt.flix:134、非 pub）= `App.withCamera(_ -> c#center, App.withZoom(_ -> c#zoom, app))` の後、`RecFields.mapLook(g -> { cameraBounds = None | g }, rec)` で境界を外す。`Option[FreeCamera]` に替えたら `Flat` だけをここへ渡す（Orbit の時は 2D の app をそのまま使うか、Flat 相当を持つか決める。3D 主役のゲームは 2D の camera を持たない事が多い）。
- 止めた間の World の絵の手に入れ方: **`App.Internal.Paint.sceneItems(app, design, display, atlas, warnOnce, diagnostics, displayed, toItems): List[PlacedItem] \ (ef + GpuResources)`**（Paint.flix:18）。Halt.flix:86 が矩形確定の時にこれを呼んでいる（`atlas = Platform.GpuResources.getFontAtlas("default")`、`toItems = viewFnOf(lookOf(r)#view)`）。中身は `App.buildSceneItems`（App.flix:1017）= `sceneLayers` の world 層 + hud 層。**postStack の plan の scene パスや、ゲーム自身の Pass の items は含まない**（world 層の Scene3d は含む）。入る時の `mainScene` はこの items で足りる（postStack 有りでも world の層は layers#world として入る。ただしゲーム自身の Pass の中にしか主役が無いゲームは入る時に Flat になる。毎コマの swap は plan も辿るので差し替え自体は効く）。`gameCameraOf(r, design, displayed)` は 2D のカメラ中心と倍率。
- `Annotate.named3d`（Annotate.flix:339-350、非 pub）= 注釈の Hit に、矩形と場面の重なりの真ん中の点のレイ（`screenPointToRay(sc#camera, sc#size, center − placed#at)`）が最初に当たる置いた物の名前を入れる。**Scene3d の camera はゲームの物のまま**（`sceneItems` がゲームの World から組む）なので、自由カメラ中の矩形は 3D の注釈に追従しない（計画 §13 の「やらない事」）。
- 注釈の「矩形が確定した瞬間の撮影」は `paint(plainLook(Nil), painted)`（Halt.flix:83）で `camera3d = None`＝ゲームのカメラで撮る。ただし 2D は `app = freeCameraApp(...)` を渡すので **2D は自由カメラのまま撮れ、3D はゲームのカメラのまま撮れる**（今も 2D では同じ。3D 側はこのまま良いか段 1b で判断）。

### 7. Platform.Input（effect）

`pub eff Input`（engine/src/platform/Platform.flix。api-digest: docs/api-digest/engine.md:1244-1257）:
- `isKeyPressed(key: GameEngine.Key): Bool`
- `isMouseButtonPressed(button: GameEngine.MouseButton): Bool`
- `getMousePosition(): Vec2.Vec2`
- `consumeScrollDelta(): Float64`（y だけ。loop が `readFrame` で読み切る。止めた間は `frame#wheel` から読む）
- キー名: `GameEngine.Key.LeftShift`・`RightShift`・`LeftAlt`・`RightAlt`・`Space`・`F8`・`C`・`Home`・`End`・`P`・`Left`・`Right`・`LeftBracket`・`RightBracket`（GameEngine.flix:122-）。`GameEngine.MouseButton` = `Left | Right | Middle`（:270-274）。
- 修飾キーは `Frame#down` に入っているので、**止めた間は `App.isDown(Key.LeftShift, frame)` など frame から引ける**（Halt は既に `App.isDown(Space, frame)` を使っている）。右ボタンだけは Frame の `mouseButtons`（:36）にあるが、Halt の入力の流儀（直読み。`WhyNot: マウスを frame から取らない` Halt.flix:46）に合わせて `Platform.Input.isMouseButtonPressed(MouseButton.Right)`。
- 注: `Platform.Input` の関数は refactor の索引に出ない（effect の op は索引外）ので、探すなら `docs/api-digest/engine.md` を grep する。

### 8. テストの置き場・門・補助

- テストは `engine_world/test/Test*.flix`（フラットなファイル。1 ファイル 1 mod `TestXxx`・`@Test def testXxx(): Unit \ Assert`）。新規 `engine_world/test/TestFreeCamera3d.flix` で良い。`engine_world/test/` には `TestAnnotate.flix`・`TestApp.flix`・`TestPostStackReuse.flix` などがある。
- 門: **`make test-engine_world`**（Makefile:239-240、`LAYER_PKGS` に engine_world。`sync-layers` を先に流し、ログは `.test-logs/`）。絞って流すだけで全量は流さない。型検査は `flix check` / `make check`。
- **許容差で比べる共通の補助は無い。各 Test ファイルが自分で `near` を持つ**: `TestPersp.near(a, b): Bool = Float64.abs(a - b) < 0.0001`（engine_world/test/TestPersp.flix:8）・`TestCurve.near`（:6、1e-9）・`TestExposureAdaptation.near`・`TestWater3d.closeWithin(expected, tolerance, got)`（TestWater3d.flix:209、相対）。TestFreeCamera3d にも自前の `near` を 1 つ書く（`Assert.assertEq(expected = true, near(...))` の形）。厳密な 1 テスト 1 アサート（`expected` を式から）は TestAnnotate.testFreeCameraStepDragsInWorldUnitsAndClampsZoom（TestAnnotate.flix:247-257）の通り。
- `bin/fge layers check` はある（`bin/fge layers <check|cover|edges|testroles|commits|docs|add|freeze>`）。L1〜L7（役の向き・登録・名札・使われない pub・行数・Internal・manifest 自身）。**新しい `src/engine_world/App/Internal/FreeCamera3d.flix` は `bin/lint-rules/layers.json` の規則 `{where: "engine_world/src/", heads: [Annotate, App, …], role: "app"}`（layers.json:322 付近）が `App` で覆うので `layers add` は要らない見込み**。新しい pub（`Annotate.FreeCamera`・`Annotate.OrbitState`）は L の「使われない pub」に引っかかる（呼び手が要る）。テスト・Halt から使われれば良い。`engine_world/test/TestFreeCamera3d.flix` の振りは `where: "engine_world/test/"` の規則が覆うか `layers cover` で確かめる。

### 9. docs

- `docs/api-digest/engine_world.md` は **生成物**（先頭に「`bin/fge api-digest` が作る。手で編集しない（`make api-digest` で作り直す）」）。作り直しは `make api-digest`（= `bin/fge api-digest`）、差分ゼロの検査は `bin/fge api-digest --check`（Makefile:1725-1726 の DOCS_SYNC）。`Annotate.freeCameraStep` の行が docs/api-digest/engine_world.md:81 にあり、`Annotate.FreeCamera`・`OrbitState` の 2 行が増える。
- `docs/performance.md:513`: 「止めた画面のキーは ← → で 1 コマ・Home/End で先頭と末尾・`P` で再生・`C` で自由カメラ（ホイールで寄り引き・中ボタンか Space＋左のドラッグでパン。`App.withCamera` を使う 2D のゲームで効く。3D は動かない）。自由カメラの間は `cameraBounds` の制限を外し…」。段 2 で直す節はこの 1 段落（511 行が「止めた画面で見返す」の入口）。「3D は動かない」を消す所。
- 「自由カメラ」を含む md はこの 2 つだけ（docs・agents-pack・templates を grep）。`make lint` が docs の検査（jargon など）を持つ。

### 10. 段 1 に効く重要な事実のまとめ

- `cameraEntry` は LoopState に持たず、`localStep` から `Runner.pausedStep` → `Halt.pausedStep` へ引数で渡せば足りる（計画 §6.5 の「印」は不要）。
- Look に欄を足す直しは 2 か所（plainLook・pausedLook）だけ。
- 差し替えの場所は `buildPainted` の :564 の直後。postSkeleton はカメラを抱えないので使い回しの古い絵は出ない。ただし depth 系 Pass の range は game の far 由来なので、far を替えるなら別の扱いが要る（far を替えない案を先に検討）。
- 主役を選ぶ規則は PostStack の `largestSceneIndex`（面積最大・同点は前）と同じ形にそろえる（非 pub なので自前で書く）。
- `Render.onLeaf` は非 pub。Clipped を辿る先例は `Passes.sceneIn`・`AutoPreload.scenesOfItem`。
- 回り込みの pivot 計算は `Camera3d.screenPointToRay(camera, size, size/2)` + `Ray3d.nearestInstance(ray, far, Scene3d.instancesOf(sc))`（groups・multiMeshes まで入る）+ `Scene3dCmd#unitsPerMeter`。`Annotate.named3d` が先例。
- 向き: pitch 正で下向き・yaw 0 で +z・`forward = (sin yaw cos p, −sin p, cos yaw cos p)`・`levelRight = (cos yaw, 0, −sin yaw)`。orbit の `cameraOf` は `eye = pivot − forward·dist`、yaw・pitch から forward を作り、`fovY`・`near`・`lensShift`・`roll` は base から写す。base の pitch が ±89° の外なら入った直後に値が変わる（テストで ±89° の内のカメラを使う）。
- Halt の C は止めた 1 コマの中の `App.justPressed(Key.C, frame)`。Shift・Alt・Space は `App.isDown(key, frame)`。右ボタンは `Platform.Input.isMouseButtonPressed(MouseButton.Right)`。MouseInput に欄を足すなら Halt.flix:47 と TestAnnotate.idleInput の 2 か所を直す。
- `Halt.pausedStep` にはテストが無い（呼び手は Runner 1 か所）。結線の確かめは段 1c の手に頼る部分が大きいので、`freeCameraApp`/差し替えの判断はなるべく純粋な関数（`FreeCamera3d`）へ出す。

## 段 1a（純粋な関数とテスト）

担当: 段 1a。ブランチ worktree-agent-a26c4c3720dbe068e・コミット 3de471b01。`make test-engine_world` 緑（TestFreeCamera3d 64 本）。

### 作った物
- `Annotate.OrbitState = { pivot: Vec3, yaw, pitch, dist, base: Camera3d }`・`Annotate.FreeCamera = Flat({center, zoom}) | Orbit(OrbitState)`（`Annotate.State#freeCamera` の型は未変更。1b で `Option[FreeCamera]` へ）。
- `App.Internal.FreeCamera3d`（engine_world/src/App/Internal/FreeCamera3d.flix、symlink 付き）。型: `Scene = (Vec2, Scene3dCmd)`・`Gesture = { orbit: Vec2, pan: Vec2, scroll: Float64 }`・`Pivot = { pivot: Vec3, dist: Float64 }`。
  - `cameraOf(OrbitState): Camera3d`・`orbitOf(base, Pivot): OrbitState`（yaw/pitch は base から写す・pitch は収めない）
  - `pivotOf(Scene3dCmd): Pivot`（dist を [near×2, far/2] へ先に収めてから pivot を置く。当たり→y=0 の地面（eye.y>0 かつ下向き）→10×unitsPerMeter）
  - `orbitStep(OrbitState, Gesture, height): OrbitState`（orbit→pan→dolly。yaw += 2π·dx/h・pitch += 2π·dy/h・動かした時だけ ±89° へ。pan = −right·dx + up·dy 掛ける 2·dist·tan(fovY/2)/h。dolly = dist×1.25^(−scroll)）
  - `gesture({ left, middle, right, alt, shift, space, drag, scroll }): Gesture`（左・Alt+左 = orbit・Shift/Space+左・中・右 = pan）
  - `step(FreeCamera, Gesture, { cursorFromCenter, height }): FreeCamera`（Flat は orbit+pan を 2D の drag として `Annotate.freeCameraStep`）
  - `scenesOf(plan, items): List[Scene]`（plan#passes → items の順・Clipped の中まで）・`mainScene(design, scenes): Option[Scene3dCmd]`
  - `swapSceneCamera(free: Camera3d, design, plan, items): { plan, items }`（主役と eye・yaw・pitch・roll が等しい Scene3d の eye・yaw・pitch だけを free の物へ。far 等は各場面のまま）
  - `enter(design, scenes, flat): FreeCamera`・`toggle(current, cPressed, cameraEntry, enter: Unit -> FreeCamera): Option[FreeCamera]`・`flatOf(Option[FreeCamera]): Option[{center,zoom}]`・`poseOf(Option[FreeCamera]): Option[Camera3d]`

### 1b でつなぐ時
- Halt: C の所を `toggle(freeCamera, justPressed C, cameraEntry, _ -> enter(design, scenesOf(Render.passPlan(Nil), sceneItems), flat))`（flat は `gameCameraOf`）。`freeCameraApp` へは `flatOf`。Look#camera3d には `poseOf`。
- annotateStep: `gesture` へ左・中・右・Alt・Shift・Space と drag（cursor − prevMouse）・`frame#wheel` を渡し、`step` へ。height は design#y。2D の cursorFromCenter は今の式のまま。
- Paint: `buildPainted` の frame 直後に `swapSceneCamera(free, design, frame#plan, frame#items)`。
- 2D: 左ドラッグ（修飾なし）も pan にする（Flat では gesture の orbit を pan として読む = step が済ませる）。矩形注釈はモードを出てから。
- 再開 None・decideBranch の cameraPressed/cameraEntry・テスト（Runner）は未着手。

### 残した事・計画との差
- Eq/ToString が record に無いので、テストは (Float64, …) の tuple で比べる（FreeCamera に Eq を足していない）。
- `Float64.pow` は `Float64.pow({ base = 1.25 }, exp)` の形。
- `bin/fge layers add` で test の振りを足した（layers.json の rules[28] の頭の語に Free）。`bin/fge layers check` の `framework → app 凍結 0・今 2（DocField:Internal → InputMap）` は段 1a と無関係に出る（layers.json を戻しても出る）。
- gesture の Alt+左は Shift/Space と同時でも orbit（Alt が勝つ）。

## 段 1b（つなぐ）

担当: 段 1b。`make test-engine_world` 緑（2239 本・失敗 0）。`bin/fge layers check` は既知の framework → app 2 件のみ。
画素の差は未計測（1c）。freeCamera が None の時は Look#camera3d が None で swap を通らないので絵は変わらない作り。

### 結線の場所
- `Annotate.State#freeCamera` は `Option[FreeCamera]`（Annotate.flix State）。`FreeCamera3d.toggle` を `enter: Unit -> FreeCamera \ ef`（効果多相）へ変えた（enter が GPU・ef を触るため）。
- decideBranch: Runner.flix（入力 `cameraPressed`・戻り `cameraEntry = toggled and cameraPressed and not wasPaused`）。localStep が Shift を `App.isDown` で読み `Runner.pausedStep(.., cameraEntry, st)` → `Halt.pausedStep(.., cameraEntry, anno, painted)`。LoopState は変えていない。
- Halt.pausedStep: C・cameraEntry は `FreeCamera3d.toggle`。入る時だけ `Paint.sceneItems` で止めた World の絵を組み `enter`（view 無しのゲームは Flat）。`freeCameraApp` へは `flatOf`（Orbit では 2D の差し替えをしない）。
- Halt.annotateStep: 第 2 引数に `{ right, alt, shift }` を足した（MouseInput は変えず TestAnnotate の idleInput も無傷）。カメラモード中は左・中・右ドラッグ全部がカメラ（`gesture`→`step`）・矩形注釈には leftDown=false を渡す（矩形は出ない）。prevPanActive は「いずれかのボタンのドラッグ中」。
- Look#camera3d: Paint.plainLook（None）・Halt.pausedLook（`poseOf(anno#freeCamera)`）。Paint.buildPainted の `buildFrameReusing` 直後で Some の時だけ `swapSceneCamera`（resolveWith より前）。
- テスト: TestApp の testDecideBranchShiftF8*（3 本）。Halt・Paint の結線のテストは無し（1c の手に頼る）。

### 1c で手で確かめる点
- hd2d・fps3d_lab・2D のゲームで Shift+F8（入る）・C（出る）・F8（再開で元のカメラ）。入った直後に絵が 1 画素も動かないか（pivot が主役の中心レイに乗る）。
- 3D で左ドラッグ orbit・中/右/Shift+左/Space+左 pan・ホイール dolly。2D で左ドラッグ・右ドラッグ・Alt+左 が pan。
- postStack のゲーム（hd2d）で depth/AO/霧が回り込み中にずれないか（far は替えていない）。dist を [near×2, far/2] に収める所の体感。
- スクラブ（← →）の間も Orbit が保たれるか。カメラモード中に矩形が出ない事。
- 重さ: 入る瞬間の `pivotOf`（instancesOf を全部レイで当てる）。

### 残した事・限界（docs 段 2 へ）
- 操作: Shift+F8 で止めてカメラモードへ・止めてから C・出るのは C・F8 で再開。左=orbit（2D は pan）・Alt+左=orbit・中/右/Shift+左/Space+左=pan・ホイール=寄り引き。矩形の注釈はカメラモードを出てから。
- 限界: View がカメラから決める物（LOD・カリング・DoF の焦点）は止めた World のまま。far は替えない。3D の注釈（矩形の当たり名）は自由カメラに追従しない。主役が design の半分未満なら Flat。矩形の保存の撮影（plainLook）は 3D ではゲームのカメラ。
- Shift は sprint にも使われるので気になる時は F8 の後 C。
- performance.md:513 の「3D は動かない」を直す。`make api-digest`（Annotate.FreeCamera・OrbitState の 2 行）。
- debugView のゲーム（view 無し）はカメラモードの絵を出さない（今まで通り）。

## 直しと段 2

担当: 直しと段 2。`make test-engine_world` 緑（2244 本）・`bin/fge api-digest --check` OK。`make lint` の落ちは doc-refs だけで、この変更と無関係（worktree に bin/flix.jar が無く Clock.runWithIO が「無い」・docs/modules/sprite.md の Palette.flix の既存 3 件）。
- テスト 5 本（TestFreeCamera3d）: resetView で None・scrubStep と jumpStep で Orbit の eye が変わらない・入るコマで dragStart を捨てる／入らなければ保つ。
- `FreeCamera3d.afterToggle(before, after, state)` を足した（入ったコマだけ dragStart = None。出る時は触らない）。Halt は toggle の結果をこれ経由で入れる。
- Halt の How コメントを WhyNot へ・prevPanActive の WhyNot を 1 行・scenesOfItem の MultiMesh2d の枝を削除。
- docs/performance.md の止めた画面のキーの節を書き換え（操作・限界）。api-digest を作り直し。
- やっていない: 名前の変更・dragOf の切り出し・Halt の重複まとめ・scenesOf の順の穴（docs の限界へは書いた 1 行は入れていない）。

## 動画の描き出し

- 成果: debug/free-camera-3d.gif（480×300・120 コマ・30fps・約 4 秒・5.9MB）。コマの PNG は scratchpad/freecam-frames/f000〜f119.png（960×600）。
- 道: GPU（WebGPU）。使い捨ての mod（写し: scratchpad/FreeCamVideo.flix。テンプレートからは消した）が GpuOffscreen.openWebGpuOnly で session を開き、`Paint.sceneItems`→`FreeCamera3d.scenesOf`→`enter`→コマごとに `gesture`→`step` で姿勢を進め、`Paint.renderFrame` に `plainLook` の camera3d=Some(`poseOf`) を渡して塗る（swapSceneCamera は buildPainted の中で通る）。流し方: `JAVA_TOOL_OPTIONS=-Djava.awt.headless=true ../../bin/headless-run FreeCamVideo.start`（1 回 15 秒）。
- 台本: 15 コマ保つ→左ドラッグ dx=2.5×30（約 90°）→ホイール +0.2×15・−0.2×15→中ドラッグ(-2, 1.5)×20→左ドラッグ dy=0.6×25（縦）。height は design の y。
- `bin/fge carve-gifs` は sprite の gallery 専用（bin/gallery の固定の並び・色数無制限の番号振り）で 3D の絵に使えなかった。GIF は Go の標準ライブラリの使い捨て（median cut 256 色・ディザ）で作った（scratchpad/gifmk）。
- 違い: マウス・Halt の結線は通っていない（入力の値を直に gesture へ）。postStack・HUD は実機と同じ道。

## 2D の動画の描き出し

- 成果: debug/free-camera-2d.gif（480×300・120 コマ・30fps・644KB）。コマは scratchpad/freecam2d-frames/f000〜f119.png（960×600）。mod の写しは scratchpad/FreeCamVideo2d.flix（テンプレートからは消した）。
- 道: GPU。3D 版と同じ形で、Flat の自由カメラを `FreeCamera3d.gesture`→`step`（入力は px の差・ホイールの刻み・cursorFromCenter）で進め、コマごとに Halt.freeCameraApp と同じ差し替え（withCamera・withZoom・cameraBounds を外す。pub でないので mod へ写した）をした App を `Paint.renderFrame` で塗る。
- 台本: 15 コマ保つ→左ドラッグ dx=+4×30（左の端の外が出る）→主役の上のカーソルでホイール +0.25×15・−0.45×15→中ドラッグ dy=−3×22・戻し×23。
- 違い: マウス・Halt の結線は通っていない。入った時の中心は gameCameraOf を使わず画面中央・等倍（この場面にゲームのカメラは無い）。
