<!-- rules:core -->
# Flix を書くときの決まり

- **コメント**: コードには How・テストコードには What・コミットログには Why・コードコメントには WhyNot。
  実装の由来・旧実装・移行史は書かない。独自の比喩を使わない（「局面」ではなくフェーズ）。
- **取りうる値が決まっている物（状態・モード・種別）は String で持たず enum にする。**
  Doc(JSON) から来る String は、読み込む所で 1 回だけ enum へ変えて、内側は enum で回す。
- **その case だけが使う値は、レコードに平らに並べず enum の payload へ入れる。**
  どの case でも使う値はレコード側に残す。World も同じで、画面ごとの値は画面の enum の payload、
  Doc と描く元は World の外（`Resources`）に置く。
- **二乗を書かない**（N はゲームが決める。今は軽い、は理由にならない）:
  ループの中で `List.exists` / `List.memberOf` を呼ばず `Set` / `Map` で引く・
  `List.range` を回して `List.nth` で引かず 1 巡で済ませる・
  `List.sortBy` に重いキー関数を渡すなら先に `(キー, 要素)` を作って `sortBy(fst)`。
<!-- /rules:core -->

以下は詳しい本文（`.claude/rules/flix.md` には上の芯だけが出る）。保存時とコミット時の検査が止める物も、
理由と直し方をここに残す。

## 予約語を識別子に使わない

**全量は `bin/lint-rules/flix-reserved.json` が source of truth**（0.80.0 で Lexer の予約語と突き合わせて実測した 72 語）。
よく踏むのは `from` / `into` / `run` / `spawn` / `region` / `project` / `solve` / `inject` /
`handler` / `query` / `select` / `choose` / `where` / `force` / `discard` / `type` / `mod` / `instance`。

変数・関数名だけでなく**レコードのフィールド名**でも落ちる（`{ spawn = ... }` は不可）。
エラーは `Expected ',' before '='` のような間接的なパースエラーで出るので、原因に見えない。

**型検査が終わらないときも、まずこれを疑う。** Flix はパースで止まらず、壊れた構文木の
まま型検査へ進んで発散することがある — 赤も警告も出ず、ただ何分でも回り続ける。
`bin/fge flix-reserved <ファイル…>`（全量は `--all`）が保存時とコミット時に自動で走る。
ゲームで踏みやすいのは `spawn`（湧き位置 → `start`）、`run`（走り → `walkR` 等)、
`project`（→ `apply`）、グラデーションの両端の `from` / `to`（→ `top` / `bottom`。
engine の `Render.vgrad` も同じ理由で `{ top, bottom }`）。

## 値を `let _ =` で捨てない

Flix は純粋な式の値を `let _ =` で捨てると、**コード生成で式ごと消す**（コンパイラの説明文にもそう書いてある）。
中で `unsafe IO` を使う知らせ（`Log.warn`。`ViewCtx#warnOnce` は型 `WarnSink` にして消えない形にした）も、`let _ = if (c) bug!(..) else ();` の止めも、
型検査は通ったまま実行時に黙って消える。純粋な関数を渡した `List.forEach` の中の呼び出しも同じく消える。

- 効果のある式（`\ IO`・`Ref`・`Array` など）を捨てる → `discard 式;`（純粋な式に使うと Flix が止めるので、消える心配が無い）
- 純粋な関数の中で知らせる → `Log.warnThen(行, 返す値)`・`WarnSink.warnThen(ctx#warnOnce, 行, 続き)` など（docs/error-handling.md の決まり 3）
- 条件で止める → `if (c) bug!(..) else 続き`
- 使わない引数を黙らせる → 名前を `_x` にする

`bin/fge value-discard <ファイル…>`（全量は `--all`）が保存時とコミット時に自動で走る。

## コメントの流儀

- コードには **How**
- テストコードには **What**
- コミットログには **Why**
- コードコメントには **WhyNot**

How と What をコメントに書かない。実装の由来・旧実装・移行史も書かない。
独自の比喩を使わない（「局面」「店」ではなく、フェーズ・Map のような直接表現）。

言葉づかいと名前の探し方は AGENTS.md の「判断の向き」が正で、コメントと識別子にもそのまま当てはまる。
動詞のうち `is*`/`has*`/`can*`（Bool）と `get*`（外から読まない）は lint verb-names が止める。

## 型の設計（データの持ち方）

- **取りうる値が決まっている物（状態・モード・種別）は String で持たない。enum にする。**
  文字列の等値で分岐すると網羅性チェックが効かない。Doc(JSON) から来る String は、
  読み込む所で 1 回だけ enum へ変換して内側は enum で回す
- **その case だけが使う値は、レコードに平らに並べず enum の payload へ入れる。**
  並べると、どのフィールドがどの case の物か型から読めなくなる。
  どの case でも使う値はレコード側に残す
  - payload にレコードは置けない（下の `Eq` の落とし穴）。値が 2 つ以上要るときは
    case へ並べるか、`Eq` を derive した別の enum で包む

詳しくと例は `.claude/skills/flix-docs/reference.md` の「型の設計の例」。

### World は遊びの状態だけを持つ（Doc は Resources・画面は enum）

World に Doc・アトラス・シェーダーの Spec・音の Mixer を平らに並べると、読むだけの物と遊びで変わる物が
1 つの record に混ざり、画面ごとの値（遊んでいる間だけの位置・取り消しの履歴）も全部の画面に居残る。

- **Doc と、Doc から作る物（仕上げたドット絵・アトラス・面の列）は `Res` に置く。** App の w は
  `Resources.With[Res, World]` にし、系・絵・読む口は `Resources.system` / `view` / `read` を通す。
  Doc を読み直すのは `Resources.reloadRow` の行だけ（game-starter は `Res.docRows` から `DocRow.toDocTable` で作る。古い形は `Controls.docTable`）（settle で World を新しい Res に収める）。
  Res は World を使わない（使う向きは World → Res だけ）
- **画面は enum にし、その画面だけの値は payload に持つ。** 1 画面のゲームでも `Screen { Play(Session) }` から
  始める。表紙やゲームオーバーを足す時は case を足すだけで、直す所は match の網羅が全部知らせる
- **enum の match に `case _` を書かない**（種類を足した時に型が知らせなくなる）。`Render.Item` は `bin/fge enum-catch-all` が止める（理由が型で言える腕だけ `// catch-all-ok: 理由`・手順は [docs/engine-verify.md](engine-verify.md) の「enum の match の「その他」の腕」）
- **payload の record は、非 pub の 1 case の enum と `pub type alias` で包む**（外から作らせない）。
  同じ名前にすると E5848 になるので `enum SessionOf(SessionRec)` + `pub type alias Session = SessionOf`。
  中は record のまま回し、読む口（`sessionRecOf`）と書く口（`mapSession`）を 1 つずつ置く
- **比べる・字にする物は名前だけの enum を別に置く**（`ScreenKind with Eq, ToString`）。payload を持つ enum は
  `Eq` を derive できない
- **どの画面でも使う値（時刻・終了の確認・出来事・セーブ）は World の欄に残す。** 時計も World の欄
  （`Resources.addClock`）
- 手本: エンジンの `templates/game-starter`（1 画面）・`tidepool-starter`（題名・遊び・終わり）・
  `sound-novel-starter`（場面の enum と、Doc の束を Res に）
- `bin/fge record-wrap` がコミット時と `make lint` で止める: **world-resource**（World の欄に Doc・描く元がある。
  型エイリアスと 1 case の enum の中までたどる）・**world-fields**（World の一番上の欄が多すぎる）。
  前からある平らなゲームは `<ゲーム>/bin/lint-rules/record-wrap.local.json` の `exemptRules` に理由つきで外せる

### World が直接持つ大きな record は enum で包む（型検査の速さ）

`pub type alias Doc = { ... }` のような record の型エイリアスは、使われるたびに中身の
まま展開される。`World` がそれを何個も持つと、`w: World` を取る全 def で型の木が巨大に
なり、`flix check` の Typer が行数と釣り合わずに伸びる（17k 行のゲームで Typer 22 秒
→ 包んで 9 秒。合成では 33 秒 → 3 秒）。名前付きの型（enum）で包むと展開が止まる。

- **対象**: `World` が直接フィールドに持つ大きな record — Doc（`*Doc.Doc`）、盤や
  戦いの場のような「状態のかたまり」。数値・文字列・小さな record（`Vec2` 程度）は対象外
- **大きさは欄の数でなく、展開した欄の総数で測る**。入れ子の record と、`List[...]`・
  `Option[...]` の中の record も展開される。欄 3 つ（中は 24 欄ずつ）の record は、
  欄 72 の平らな record と同じだけ重い（合成で、包まないと増える CPU 時間は 19 秒と 18 秒。欄 8 の
  record は 3 秒）。`Option[ReplayTrack.Track]` のように一覧や Option の中にある物も
  重さは同じで、欄の数だけ見ていると見落とす。`bin/fge record-wrap` が展開した大きさ 16 以上の
  欄をコミット時に止める（閾値は `bin/lint-rules/record-wrap.json`）
- **形**: 中身は `Rec`、公開の型は 1 case の enum、読むのは `rec`（エンジンの `App.App` も同じ形 — 37 欄の宣言を
  `App.Rec` に入れて包み、ゲームの main の flix check の user 時間が約 1 割縮んだ。欄はビルダーで組み、ゲームからは読まない）

  ```flix
  mod PuzzleDoc {
      pub type alias Rec = { swapSeconds = Float64, ... }
      pub enum Doc(Rec)
      pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }
      pub def defaults(): Doc = Doc.Doc({ swapSeconds = 0.12, ... })
      pub def swapSecondsOf(d: Doc): Float64 = rec(d)#swapSeconds
  }
  ```

- **ロジックの内部は record のまま**。`{ x = v | s }` を連ねる規則の本体は `Rec` を
  受け渡し、World に戻す公開の入口（`start` / `step` など）だけで包み直す。1 行ごとに
  `rec()` を挟むと読めなくなる
- モジュール名と同じ enum（`mod Battle { pub enum Battle(...) }`）は companion 扱いで、
  **モジュールの先頭の宣言に置く**
- 包んだ enum に `Eq` は derive できない（payload が record）。比較したい値は
  `rec(a) == rec(b)` の形か、比較する部分だけを取り出して比べる
- モジュールの外から値を作るときは `PuzzleDoc.Doc.Doc({ ... })` と 2 段（enum 名 + case 名）。
  `PuzzleDoc.Doc({ ... })` は E2136 で止まる。テストの fixture でまず踏む
- 同じ関数で欄を何度も読むなら先頭で `let r = rec(doc)` を 1 回。`doc: Doc` を引数に取る
  private ヘルパが多いモジュール（View）は、ヘルパの引数を `Rec` にして呼び側で 1 回だけ
  剥がす方が差分が小さい
- 置き換え漏れは `fixture()#start` のような「Doc を返す関数の戻り値に直接 `#`」と、
  `{ x = v | defaults() }` のような「既定値の上書き」（`<種類>Doc.Doc({ x = v | rec(defaults()) })`）に
  集まる。E6794（`Doc` と record の unify）が出たらこの 2 つを疑う

### ゲームが組む型は開いたレコード・エンジンが中身を守る型は閉じた型

エンジンの pub の型に欄を足すと、ゲームが字で全部の欄を書いた所はその版でコンパイルが止まる。
型の形と作り方を、次の 2 つに分けておく。

- **ゲームが値を組む型は、作る関数 + レコードの更新で書かせる。**
  `{ intensity = 3.0 | Scene3d.spotLight(p, t, fov) }` の形（`Scene3d.SpotLight` の doc にこの形がある）。
  作る関数が新しい欄に既定値を入れるので、欄を後から足してもこの書き方は壊れない
- **エンジンが中身を守る型は、閉じた型 + 作る関数 + `with*`。** 閉じた型は pub mod の中の非 pub の enum と
  `pub type alias`（`Scene3d.Material3d` = 非 pub の `MaterialData`・`Scene3d.Instance3d`）。
  中身から導く値（`Mesh3d.withUvs` が作る時に 1 回求めるタンジェント・材質の鍵）を作る時に計算して
  持っておけるのは閉じた型だけ。開いたレコードはゲームが 1 つの欄だけ書き替えられるので、導いた値と食い違う
- **どちらにするかは 2 つの問いで決める。**
  1. ゲームが字で全部の欄を書く理由があるか。無ければ作る関数を必ず通す（開いたレコードのままでよい）
  2. 中身の食い違いを防ぎたいか（導く値を持つ・欄どうしに守る条件がある）。あれば閉じた型にする
- **例**: 0.77.0 で `App.emptyFrame()` を足した。`App.Frame` を字で全部の欄を書くテストは
  `{ down = .. | App.emptyFrame() }` に替える（次の版で `Frame` に欄が増えるため）
- 非 pub の enum + `pub type alias` の書き方と「取り違えは型で止める」は docs/engine-dev.md の「名前の付け方」の 4。
  新しく作る型と、直すついでの所から替える

今の主な型の仕分け（engine / engine_world / engine_tools / render_gl）:

| 型 | 今の形 | 作る関数 | 決まりから見て |
|---|---|---|---|
| `Scene3d.SpotLight` | 開いたレコード | `Scene3d.spotLight` | そのまま |
| `Scene3d.Lightmap` | 開いたレコード | `Scene3d.lightmap` | そのまま |
| `Scene3d.PointLight` | 開いたレコード | 無し | 作る関数を足したい |
| `Scene3d.ShadowMap` | 開いたレコード | 無し | 作る関数を足したい |
| `Scene3d.Environment3d` | 開いたレコード | 無し（既定値は `Scene3d.scene` の中） | 作る関数を足したい。今は `{ ambient = .. \| s#environment }` |
| `Scene3d.Scene3dCmd` | 開いたレコード | `Scene3d.scene` | そのまま |
| `Camera3d.Camera3d` | 開いたレコード | `Camera3d.camera` | 閉じた型へ移す（欄を全部字で書いた所は forbid の `camera3d-literal` が知らせる） |
| `Transform3d.Transform3d` | 開いたレコード | `Transform3d.of` | そのまま |
| `CharacterBody3d.Settings` | 開いたレコード | `CharacterBody3d.settings` | そのまま |
| `Scene3d.Material3d` | 閉じた型 | `Scene3d.material`・`texturedMaterial` + `with*` | そのまま |
| `Scene3d.Instance3d` | 閉じた型 | `Scene3d.meshInstance` + `with*` | そのまま |
| `Scene3d.Billboard3d` | 閉じた型 | `Scene3d.billboard` + `with*`・`unlit` | そのまま |
| `Scene3d.Sky3d` | 閉じた型 | `Scene3d.gradientSky` + `withSkyCurve` | そのまま |
| `Mesh3d.Mesh3d` | 閉じた型 | `Mesh3d.fromPolygons`・`fromArrays` | そのまま |
| `Clock.Time` | 閉じた型 | `Clock.zero`・`never`・`after` | そのまま |
| `App.App` | 1 case の enum（中は `App.Rec`） | `App.make` + ビルダー | そのまま |
| `App.Frame` | 開いたレコード | `App.frameOf`・`App.emptyFrame` | テストは `App.emptyFrame` を通す |
| `App.ViewCtx` | 開いたレコード | エンジンが組む | そのまま（ゲームは読むだけ） |
| `FrameDiagnostics.Diagnostics` | 開いたレコード | エンジンが組む（`empty`） | そのまま（ゲームは読むだけ） |
| `Model3d.Model3d` | 開いたレコード | 読み込みが組む | そのまま（ゲームは読むだけ） |
| `Resources.With` | 開いたレコード | `Resources.of` | そのまま |
| `Light.Light` | 開いたレコード | 無し | 欄が増えるなら作る関数を足す |
| `Lifetime.Lifetime` | 開いたレコード | `Lifetime.fire` | そのまま |
| `Vec2`・`Vec3`・`Rect2` | 開いたレコード | 無し | そのまま（欄が増えない値） |
| render_gl の pub の型（`Render3d.GlState.State`・`RenderPaint.Frame` など） | 開いたレコード | render_gl の中 | そのまま（ゲームは触らない） |

## 層を置く物差し（抽象の境目は実装が 2 つある所にだけ）

抽象の層は、同じ API に**実装が 2 つ以上ある時だけ**置く。1 つしか無い所に「いつか替えるかもしれない」で層を置かない
（読む所が増え、呼び出しの代金が乗り、2 つ目が来た時には形が合わないことが多い）。

| 境目 | 何と何を分けるか | 今ある実装 |
|---|---|---|
| 機種の handler 一式: `Platform.Services`（`Input`・`Window`・`FrameClock`・`Draw2d`・`Draw3d`・`GpuResources`・`Diagnostics`・`RenderTarget.Target`・`GameEngine.Audio`・`Tasks`）と `Fs.FileRead`・`Fs.FileWrite`・`LoadProgress` | ゲームとエンジンの論理 ／ 機種 | 実機（`LwjglLayer`。描き手は既定の WebGPU（`LwjglLayer.Internal.WebGpuWindowLayer`）と、`FLIX_GE_BACKEND=gl` か WebGPU を使えない機械の GL）・ブラウザ（`WebLayer`。描き手は既定の WebGPU（`WebLayer.Internal.WebGpuLayer`）と、頁の `?fge=webgl2` か WebGPU を使えないブラウザの WebGL2）・画面なしとテスト（`GpuOffscreen`（WebGPU か `GlOffscreen`）・`HeadlessLoad`・偽物の handler）。後でコンシューマ |
| `RenderList`（値・`RenderFrame.Internal.RenderList`）と 3D の `Render3d.SceneList` | 描き手の前半（何を描くか: 2D の z の並べ・run の切り方・3D の計画） ／ backend（どう描くか） | WebGPU の backend（`RenderPaint.Internal.WebGpuPaint`・`Render3d.WebGpuRenderer`。`WebGpu` の上）・GL の backend（`RenderFrame.Internal.GlRows`・`Render3d.GlRows`。`GlContext` の上・WebGPU の無いブラウザと PC の fallback） |
| `Scene3dRenderer.Renderer`（値） | 2D の描き手 ／ 3D の描き手 | `Render3d.GlRenderer.makeRenderer`・`Scene3dRenderer.none()`（ブラウザは `WebLayer.withProject3d` が `Render3d.GlRenderer.makeRendererWith`・`withProject` が場面を描かず知らせる物を渡す） |
| `GlContext`（値・`render_gl/java/fge/gl`） | GL の backend（2D と 3D） ／ GL の API | `LwjglGl`（デスクトップの GL 3.3）・`WebGl2`（ブラウザ）・`RecordingGl`（呼び出しを控える包み）。この 2 つの機種のためだけの層 |
| `WebGpuDevice`（effect・`render_gl/src`）と `fge.webgpu.WebGpu`（interface・`render_gl/java/fge/webgpu`） | WebGPU を使う側（`WebGpuOffscreen`・`WebGpuPaint`・`GpuOffscreen`） ／ WebGPU の実装 | Dawn（`WebGpuDevice.runDawn`・PC）・navigator.gpu（`WebLayer.runBrowserWebGpu`・ブラウザの TeaVM の JSO）。入口で handler を差すだけで、使う側のコードは同じ。GlContext と同じく 2 つの機種のためだけの層 |

- **新しい機種（コンシューマなど）の切れ目**: 描画は上の 2 行目の **`RenderList` の backend の高さ**（何を描くかは今の前半を使い、
  その機種の GPU の API で行を流す backend を 1 本足す）。入力・音・窓・ファイルは 1 行目の handler 一式の高さ（`Platform.Services` と Fs と
  `LoadProgress` の handler を自分で書く）。GL の無い機種のために `GlContext` を広げない。
  - 後回しの素材（`web.deferred`）を受ける handler を書く時の、機種に依らない部品（道の状態の字を `LoadState` へ・道ごとのまとめ・届く前の音への呼び出しの覚え書き）は `LoadProgress.Deferred`（`engine/src/platform/LoadProgress/Deferred.flix`・ゲームからは呼ばない。素材を後から取る決まりは [startup.md](startup.md) の「ブラウザで素材を後から取る」）
  - メインの外で素材を解く道（ブラウザの glb の Web Worker）は機種の handler（engine_web の `WebLayer.Internal.GlbWorker` と頁の JS）の中に閉じ、
    engine は `LoadProgress.AssetDownloads#preparsedOf` で結果を引くだけにする（`Model3d.decode`。無い機種はいつも `None`）。解き方そのもの（`Gltf.Internal.Parse`）は 1 本で、Worker も同じ wasm の同じ関数を走らせる
  - WebGPU の backend が読むシェーダーの字（WGSL）は `ShaderGen.Wgsl`（`engine/src/shader/ShaderGen/Wgsl.flix`）が ShaderDoc の Spec から作る。GL の GLSL と同じ式の組み立てを使い、文の形が違う所だけをここに置く
- 機種の差を、ビルドの時に同じ名前の **Flix のモジュール**を束ごとに差し替えて吸収しない（束ごとに別のファイルを組む手間が増え、片方の版は普段の型検査を通らない）。
  JVM のバイトコードを訳して動かす機種（ブラウザの TeaVM など）で足りない Java の部品は、訳す前の付け替えの道具で手当てする。
- 例外は `bin/fge export-web --telemetry` の 1 か所だけ: 作業フォルダに写した WebMain の `WebLayer.devTools()` か `App.DevTools.none()` を `WebLayer.devToolsTelemetry()` に字で替える（差し替わるのは入口の呼び先 1 つで、engine の両方の関数は型検査をいつも通る）。
  WhyNot: `devTools()` の中で実行時の旗から選ばない — TeaVM は届く所の解析で class を入れ、閉包の class は `new` に届かなければ入らないので、選ぶ分岐があると配る版の wasm にも telemetry の組（RemoteDebug の実行器込みで +11%）が入る。
- 層を足す前に、2 つ目の実装がいつ・どこで要るかを 1 行で書く（エンジン拡張の相談の時に添える）。書けなければ足さない。
- 2 つ目が無くなった層は外す（中身を呼ぶ所へ戻す）。
- 名前は 2D 専用に `2d`・3D 専用に `3d`・共通は付けない（`Draw2d`・`Draw3d`・`Scene3d`・`Input`・`Window`）。Bevy と同じ小文字の `d`。
  今ある `CollisionShape2D`・`Physics2D` は改名しない（ゲームが使う pub が多く、改名の得が小さい）。新しく作る物から従う。
- 大きくなったモジュールは、ゲームが呼ぶ pub を元のモジュールに残し、中身を `<元>.Internal.<役>` へ移す（`App.Internal.*`・`Render.Internal.*`・
  `SoftRaster.Internal.*`）。Flix には pub の名前を別の mod の名前で見せ直す口が無いため。ゲームから engine の `<元>.Internal`（App・Render・SoftRaster）を書くと lint-forbid の
  `app-internal` が止める。engine の 4 パッケージの src の 1 ファイルは 1,200 行まで（`make lint ONLY=max-lines`・例外は `bin/lint-rules/max-lines.json`）。

## 二乗を書かない

N はゲームが決める。エンジンは N を知らない（今のテンプレが 9 要素だから軽い、は
エンジンの性質ではない）。次の 5 つは、実害が見えなくても書かない。

- **`List.foldLeft` の中で蓄積を `List.append` の第 1 引数に置かない。**
  `::` で先頭へ積んで、最後に `List.reverse`（手本は `Text.groupRows`）。
  名前が `acc` でなくても、タプルを分解した別名でも同じ
- **文字列も同じ。1 文字ずつ足して伸ばさない。** `foldLeft(String.concat, "")` も
  `"${acc}${ch}"` も、1 回ごとに全体を作り直すので文字数の二乗になる。
  `List[Char]` を `::` で積んで、最後に region + `StringBuilder` で 1 回だけ組む:
  ```flix
  region rc {
      let sb = StringBuilder.empty(rc);
      List.forEach(ch -> StringBuilder.append(ch, sb), chars);
      StringBuilder.toString(sb)
  }
  ```
- **ループの中で `List.exists` / `List.memberOf` を呼ばない。** 会員判定は `Set` / `Map`。
  順序も要るなら「順序つきの蓄積 + 判定用の `Set`」の二本立て
- **`List.range` を回して `List.nth` で引かない。** 1 巡で済ませる
  （`List.zip` は短い方で打ち切るので、余った側の後始末が要るなら先に長さをそろえる）
- **`List.sortBy` のキーに重い関数を渡さない。** `sortBy` は
  `sortWith(Order.compare `on` f)` なので、**1 回の比較でキー関数を 2 回呼ぶ**。
  先に `(キー, 要素)` を作って `sortBy(fst)` で並べ、最後に戻す。
  キー列が同じなら並びはビット同一になるので、この置き換えで絵は変わらない

初めの 2 つ（`List.foldLeft` の中の `List.append` と、文字列を 1 回ごとに足す形）と、
3 つ目と 4 つ目のうちループの中の `List.exists` / `List.memberOf` / `List.nth` は
`bin/fge quadratic` がコミットで足した行を見て止める（今ある行は `--all` では知らせるだけ・
小さいと決まった列は `exempt` へ理由つきで）。`sortBy` の重いキーを機械で裁く lint は無い。
基準・測り方・残っている二乗の一覧は engine リポの `docs/performance.md`。

## その他の落とし穴

- レコードは `Eq` / `Order` を持てない。比較したい値は名前付き 1 フィールドの enum で包む
- `forM` は効果の逐次実行には使えない
- 小数は Float64 で書く（`1.0` は Float64。Float32 のリテラルには `f32` サフィックスが要る）。
  engine の pub 面に Float32 は出さない決まりで、Float32 は GL / OpenAL / STB を呼ぶ
  境界の内側だけ（engine のリポジトリでは `make lint ONLY=f32` が検査する）
- ゲームのモジュールの名前が engine のモジュールと同じ（ゲームの `Camera3d` と engine の `Camera3d` など）でも、engine は `mount = "fge"` で
  `fge::` の下にあるので重ならない。同じファイルで両方を使う時だけ、engine の方を別の名前で入れる（`use fge::{Camera3d => EngineCamera}`）
- **Region と `Read[r]` / `Write[r]`（Flix 0.81+ / 0.82）**:
  - リージョン変数の kind 注釈は `[r: Region]`（`[r: Eff]` は E3497）。
  - リージョンへのアクセス効果は `\ r` ではなく `\ Read[r]`・`\ Write[r]`・`\ Read[r] + Write[r]` で書く（配列確保も `Write[r]`。`pub` 関数は読み書きを正確に分け、非 `pub` は必要な方だけを残す）。
  - `Static`（`Global`）リージョンや Java 配列の読み書きは `IO` ではなく `Read[Global]` / `Write[Global]`。公開 API は `\ IO` を維持し、内部で `unsafe { Read[Global], Write[Global] } as IO { ... }` で包む（多相エフェクト `ef` を持つ関数は全体ではなく `Static` 操作だけ局所的に包む。純粋関数内の Java 配列は `unsafe { IO, Read[Global] } { ... }`）。

## 迷ったら引く

- 構文・パイプスタイル・エフェクト・テストの書き方: `.claude/skills/flix-docs/SKILL.md`
- コンパイルエラーが出た: `.claude/skills/compile-fix/SKILL.md`
- テストを設計する: `.claude/skills/quality-assurance/SKILL.md`
