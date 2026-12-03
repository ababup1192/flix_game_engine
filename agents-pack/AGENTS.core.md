# エージェント共通指針（エンジン公式・全ゲーム共有）

エンジンの agents-pack から配られる共通部。ゲーム固有の方針は同じフォルダの `AGENTS.local.md` に書く。
配られた skills・rules・AGENTS.md の共通部は版上げで上書きされる。ゲーム用に変えたい時は AGENTS.local.md に書くか、別の名前のスキルを足す。
lint・フック・make の口で止まる決まりはここに書かない（止まった所で hint が代わりの道具を示す）。

## .flix の名前を探す（grep の前に・最初の 1 手から）

| したいこと | 道具 |
|---|---|
| 名前の一部から宣言を探す | `bin/fge refactor search <語>` |
| 関数・型の本文だけを読む | `bin/fge refactor show <Mod.名前>` |
| 使う所・呼び手を全部（直す所の洗い出し） | `bin/fge refactor usages <Mod.名前> [--callers]` |
| record の欄を読む・書く所 | `bin/fge refactor usages --label <欄> [--receiver <型>] [--read\|--write]` |
| 型を record のパターンで分解している所を欄を問わず全部 | `bin/fge refactor usages --receiver <型> --what pattern` |
| 使われていない pub | `bin/fge refactor usages --unused` |
| 本文の中の直す行の番号 | `bin/fge refactor show <Mod.名前> --numbered` |
| 別の担当が書き換え中で索引を作れない・待てない時に宣言を引く | `search`・`show`・`outline` に `--cached` |

grep は別の mod の同じ名前を拾い、`use` で入れた素の名前を落とす。文字列・文書・JSON の値は grep のままで良い。詳しい表は `/flix-docs`。

## 判断の向き（機械では止められない物）

- **エンジンにある物（メニュー・スクロール・文字折り・当たり判定・地形・音のバス・長押し…）を自前で書かない**。ゲームに
  自前の物があってもエンジンの物を選ぶ。早見表で道具が決まればそのまま使い、表に無い時だけ `bin/fge module` / `bin/fge api` で引く。
  使い方はモジュール冒頭の doc と `templates/` が正。「一番高い API で書けたか」を疑う。
- **言葉は業界の語**（カタカナか英語）で、説明は平易に。造語・比喩・このリポだけの意味を作らない。
  名前は業界の語 → 他のエンジン（迷ったら Bevy）の順に探す。動詞は `load`/`fetch` 外から取る（失敗しうる）・
  `build`/`compute` 計算して作る・`with` 新しい値を返す・`to` 作り直す / `as` 見方だけ変える（`is`/`get` は lint が見る）。
- **取り違えは型で止める**。外から作らせない値は pub mod の中の非 pub の enum + `pub type alias`、音の名前は
  `Sfx[Shot]` / `Loop[Hum]`（`/flix-docs`）。新しく作る型と、直すついでの所から使う（一度に全部は替えない）。
- **データは Doc・振る舞いはコード**。調整する数値・rows・色・**プレイヤーの目に入る文言**は Doc（コードには既定値だけ）。
  描き方・演出の形・ルールはコード。ロジックを JSON に書き始めたら設計の匂い。
- **テストはルール・進行・収支と、JSON とコードの橋渡しだけ**。期待値は Doc の既定値から導く（`/quality-assurance`）。
- 生成したコードは初学者が読める形に（読む順の README・毎フレームの流れの doc は `templates/` にある形を保つ）。
- 区切りごとに `NOTES.md` の先頭へ「今どこまで・次やること」を 3 行。広い探索はサブエージェントに任せ、結論だけ返させる。
- 絵を描く前に `.claude/rules/drawing.md` を読む。入口はドット絵 `/pixel-art`・格子に乗らない 2D の絵 `/smooth-render`・3D の場面 `/scene3d-look`。
  絵を委ねる親は prompt に「N 周まで」と文で書かず、drawing.md の「絵の周回」を指す（周を任せる時は snap の `--max N`）。
- 作業に入る前に当たるスキル（一覧は下の「配られているスキル」）を読む。サブエージェントには rules とスキルの自動読みが効かないので、
  委ねる親は読ませる rules とスキルを prompt で名指しする。
- フックの無いエージェントは手で: 最初に `bin/fge status`・`.flix` を直すたび `bin/fge check`・clone ごとに `make hooks`（Windows は `git config core.hooksPath bin/githooks`）。
- flix は make か `bin/fge` から流す（`java -jar flix.jar` を直に叩くと Maven の取り物の共有の置き場を通らず、
  Maven Central が 429 を返す）。`bin/fge status` に mvn の行が出たら `make mvn-cache-share`。
  スキルの実体は `.claude/skills/<名前>/SKILL.md`（Codex は `.agents/skills/`・`.codex/hooks.json` は project trust の後に効く）。
- 「engine の `docs/…`」はゲームの `Makefile` の `ENGINE` が指す所にある。

## やりたいこと → 道具（早見表。まずここを引く）

1 行 1 件・80 字まで。行には名前だけ置き、詳しい所は `--help`・engine の docs・モジュール冒頭の doc へ。
表に無ければ `bin/fge module <やりたいことの語>`、型と引数は `bin/fge api <名前>`。ゲーム固有は `AGENTS.local.md`。
表の `make <x>` は `bin/fge <x>` でも打てる物が多い（status・check・test・run・debug・render・flow・task・api・module・src・lint-flixlint・engine-upgrade・reference check|update。一覧は `bin/fge`）。Windows は `bin/fge` で打ち、bin/fge に無い make の行は macOS か Linux で。

新しい仕組みを入れる人は、この表（ゲーム固有なら `AGENTS.local.md`）に 1 行と `agent-eval/` のお題を 1 本足し、
`make agent-eval ONLY=<お題>` で当たるのを確かめる。**足すのと対で、まとめられる行はまとめ、使われなくなった行は消す**。

節は 共通・3D・3D の重さ・ブラウザ版・ノベル・2D ドット絵・ブラウザ版の公開・道具。行はどれか 1 つの節に置く。
ゲームの AGENTS.md には共通とそのゲームの分野の節だけが載る（外した節は `bin/fge guide <分野>`・語で全部の節から `bin/fge guide <語>`）。

### 共通

| やりたいこと | 使う道具 |
|---|---|
| 早見表に載っていない分野の行を引く・語で全部の節から探す | `bin/fge guide <分野>`（3d・3d-perf・web・novel・2d-pixel・web-publish・tools）/ `bin/fge guide <語>` |
| 作るゲームの分野（3D・ドット絵・ノベル・ブラウザ版）を決める・変える | project.json の `agentDocs.topics` を直して `make sync-agents`・産む時は `fge new <名前> --topics 3d,web` |
| 列を並べ替える（同じ鍵は来た順・並んだ入力でも速い） | `Sort.sortStableBy(鍵の関数, 列)`（標準の `List.sortBy` は二乗） |
| 字を区切る・行に分ける（ブラウザ版に正規表現を入れない） | `TextSplit.split(区切り, s)`・`TextSplit.lines(s)`（標準の `String.split`・`lines` は lint が止める） |
| 物を重ねる・手前と奥を決める | `ZStack.of` / `leaf` の木を根で `SortingLayer.compose` |
| 必ず手前に出す（確認の窓・ポーズ） | `ZStack.topLayer(層, 木)`・層は `SortingLayer` の enum |
| 足元の y で重なり順を決める（y ソート・見下ろしで人が木の裏に回る） | `ZStack.zIndex(Depth.orderAt(足元のy), leaf(人))` |
| 画面ごと動かす・縮める・薄める | `ZStack.mapItems(Render.scaledAllAround(..))` |
| 絵（アトラス・1 枚絵）の一部を切り出して描く | `Render.spriteRegion(絵, 矩形, z)`（大きさ = 切り出し × scale。scale を絵の寸法で割らない） |
| コードで作った画素（地形のむら・ミニマップ・マスク）を名前付きテクスチャにする・描き出しでも同じ絵を出す | `App.withGeneratedTextures`（一覧に無い名前は捨てる・画素は World か Resources に作り置き）・描き出しは `HeadlessRender` の `RenderConfig#generated` に `App.generatedOfAtlases`（PNG を経由する配管を書かない） |
| 閉じるボタンで「終了しますか？」・ゲームから終了 | `App.withCloseRequest` + `App.quitWhen` |
| 設定の画面でウィンドウ ⇄ 全画面をその場で切り替える | `App.withFullscreen`（World から宣言・系で `setFullscreen` を呼ばない） |
| パッドの Start でメニュー・ポーズを開く・パッドの機種（Steam か）で案内の絵を替える | Start は `Key.Menu`（`Enter` ではない）・Select は `Key.Backspace`・機種は `frame#padKind`（engine の `docs/gamepad.md`） |
| 隠れてはいけない表示（スコア・案内） | `App.withHudView` |
| 押す物を見た目の手前から選ぶ（窓の奥を押させない） | 描く木に `ZStack.hit` / `modal` → `SortingLayer.pickFrom` |
| UI のクリックを描いた所で当てる（字の下に並ぶボタン・字だけの項目） | `UiFocus.hitTestUiWith(atlasOf, ..)`・`UiFocusNav.targetsOfUiWith`（atlasOf は描く時と同じ） |
| 説明の窓をはみ出さず置く | `UiTooltip` + `ZStack.topLayer` |
| 会話の窓・通知の帯の高さを、折り返す文章の行数に合わせる（固定の px で書くと 2 行目が下枠に被る） | `Flex.box`（pad つき）の子に `Flex.wrappedText(look, 文)`・文字送りの途中でも窓を変えないなら `Flex.wrappedTextShowing(look, 全文, 見せる分)`。寸法だけなら `TextDraw.wrappedSize(文, atlas, fontSize, wrapWidth)` |
| 演出の時刻表を書く・描く・鳴らす | `Timeline.build`+`withSound` → `soundsBetween`（時計は `soundsOnClock`）→ `App.withAudio` |
| 画面ごとの後処理（ブルーム・ぼかし）を半分の解像度で組む | `App.withPassPlan`（`targets` に `RenderTarget.Descriptor` の scale）+ pass の中の `Render.shaderFill`・なめらかに読むのは ShaderDoc の `sampler`（描き出しは `Render.passSpecsOf`） |
| 灯りの物だけをにじませる（暗い所の灯り・窓・ネオン。灯りでない明るい物はにじませない） | 光る物の Pass を `App.withPassPlan` で足し、光らない物は `Render.silhouetteAll` で黒にして同じ列から 2 回描く。`PostStack.withBloom(Some({ strength = .., source = PostStack.BloomSource.Pass({ name = "光る Pass の名前" }) \| PostStack.bloom() }))`（threshold は効かない・明るさは strength・post.json は `"source": { "kind": "Pass", "name": ".." }`・手本は engine の `docs/modules/render.md` の「光る物だけをにじませる」） |
| 後がけを掛けたくない会話の窓・メニュー・字幕 | `App.withHudView` に置く（`App.withPostStack` は View の絵の全部に掛かり、HUD には掛からない） |
| 画面を時間で揺らがせる（陽炎・水の中・魔法） | `PostStack.withDistortion(Some({ strength = .., mask = PostStack.DistortionMask.BottomBand({ top, soft }) \| PostStack.distortion() }))` + `PostStack.withTime(遊びの時計)`（Shift と Fbm で Spec を手で組まない） |
| 画面の揺らぎを熱い所（溶岩の上・炎のまわり）だけに掛ける | `mask = PostStack.DistortionMask.Texture(型紙の Pass の名前)`（熱い所を r に書く型紙の Pass は `PostStack.withCustom` で足す・engine の `docs/scene3d.md`） |
| PS1 の頃のテレビのにじみ（画素とディザの網目が横に溶ける・走査線・色のにじみ） | `App.withPostStack(_ -> PostStack.preset(PostStack.Preset.Neutral) \|> PostStack.withCrt(Some({ compositeBlur = 1.5, scanlines = 0.3 \| PostStack.crt() })))`（仕上がりの一番後・HUD には掛からない・Spec で横のぼかしを手で組まない・engine の `docs/scene3d.md` の「テレビのにじみ」） |
| 明るい所へ入った直後に白飛びして、だんだん目が慣れる | `ExposureAdaptation.step`（World の明るさを狙いへ寄せる・dt は実時間）→ `computeExposure` → `PostStack.withExposure`（絵は測らない） |
| 後がけ（画面全体のぼかし・ブルーム・色調補正）を付ける | `App.withPostStackParams(w -> Stack, w -> PostStack.PostParams)`。Stack は読み込みで 1 回作って Res に置く（`*.post.json` は `PostStack.loadOr`）。毎コマ動かす数（露出・ブルームとビネットの強さ・ピント・F 値・時刻）は `PostStack.noParams() \|> PostStack.withParams*` だけで渡す（毎コマ新しい Stack を返す `withPostStack` は手順を毎コマ組み直す） |
| bloom・tonemap・被写界深度の出方がおかしい時に、途中の Pass の絵を 1 枚描き出して確かめる | `PostStack.withDebugView(PostStack.DebugView.Bloom)`（`Scene`・`Depth`）を `make render` で 1 枚・手で並べた Pass は `HeadlessRender.renderPassImage(cfg, p, None)`（前の Pass を読む Pass は `renderPassImageWith(cfg, 前の Pass の絵, p, None)`）→ `SoftRaster.toArgbImage` → `Filmstrip.renderFrame`・奥行きの絵は場面の `output = Scene3d.Output.Depth({ near, range })` |
| 面に毎フレーム変わる数（ピント・体力の割合）を渡す | ShaderDoc の `param` + `Render.withShaderParams`（Spec の Const に入れない） |
| 系・View の中で平方根・sin・cos・角（atan2）・π を使う | `Num.sqrt` / `Num.sin` / `Num.cos` / `Num.atan2` / `Num.pi` / `Num.tau`（`java.lang.Math` を呼ばない） |
| 宣言シェーダーの面で px を数える（面の大きさが違っても同じ粒のディザ・市松・縞）・段々の光（ドット絵調の輪） | `ShaderDoc.Field.RectSize({ axis })`（面の大きさ・design の px。`Bin(Mul, Uv, RectSize)` が面の左上から数えた px・PostStack の全画面の段では design の大きさ・3D の材質には置けない）と `ShaderDoc.bayer4(px, py)` / `bayer8`（`Dither` と同じ表のしきい値の場。原点は面の左上で隣の面と目がずれる・そろえるなら面の位置を `Param` で足す）を `Bin(Step, しきい値, 値)` / `Quantize` と組む（手本 docs/modules/light.md）。下がる落ち方は `Num.smoothFalloff(t)`（中心 1 → 縁 0・自前で `x*x*(3-2x)` を書かない） |
| コードで絵を作る（地形のむら・霧の型紙・ミニマップ・塗り替えるマスク）・むらのある値・少ない色段へ丸める | 2D の画素の道具（engine core）: `ImageData.generate(w, h, (x, y) -> argb)`（全画素を式で決める）・`ImageData.fill`・描き足す形は `region rc { PixelBuffer.empty(rc, w, h) → PixelBuffer.fillRect / disk / line / set → PixelBuffer.toImage }`・むらは `Noise.value` / `fbm` / `worley`・横に流す霧や空で継ぎ目を出さないなら `Noise.fbmTile(x, y, octaves, {x = 周期, y = 周期}, seed)`（x と x + 周期が同じ値・`valueTile` は 1 枚版。継ぎ目を消す式を自前で書かない）・**全画素のむらは画素ごとに `Noise.fbm` / `value` を呼ばず、`region rc { let xs = Array.init(rc, i -> Int32.toFloat64(x0 + i) / 26.0, w); let ys = …; Noise.buildField(rc, Noise.FieldKind.Fbm(3), xs, ys, seed) }` で場を 1 回作って `Array.get` で引く**（xs・ys は呼ぶ側の式で 1 回作る・pure な closure から引く時は `Array.toVector` を 1 回払う・1 点版と同じビット）（整数の hash なので PC とブラウザで同じ値・`Math.sin` の hash を自前で書かない）・段への丸めは `Dither.toLevels(v, levels, x, y)`・palette へは `Dither.nearest`・しきい値は `Dither.bayer4` / `bayer8`（負の座標も正しい）。`Scene3d.Psx.ditherAt`・`Scene3d.NormalMap` は 3D の描き手の物で別 |
| 面の中で光の向きや距離を計算する（平方根・長さ 1 にそろえる） | ShaderDoc の `math1` の `sqrt`（`UnOp.Sqrt`）・`ShaderDoc.lengthOf` / `normalized`（近い値で代わりにしない） |
| パッドのスティックで 360 度に動かす・右スティックでカメラを回す（キーの 8 方向でなく倒した向きと強さ） | `frame#leftStick` / `frame#rightStick`（長さ 0..1・右が +x・上が +y・遊びは外した値・つないでいなければ (0, 0)）を速さと向きに掛ける。上下左右のキーへの読み替えも残る・遊んだ記録は `lstick=` / `rstick=`（engine の `docs/modules/input.md`） |
| テストで入力・窓・描く op を偽物にする・機種の handler を自分で書く | 触る役の effect だけを張る: `Platform.Input`・`Platform.Window`・`Platform.FrameClock`・`Platform.Draw2d`・`Platform.Draw3d`・`Platform.GpuResources`・`Platform.Diagnostics`・`Platform.Annotation`（handler は effect ごとに 1 つずつ書く・`Input` は必ず `Platform.Input` と書く） |
| 自分で `renderCommands` を呼んで窓へ出す（bench・自前のループ） | `Platform.Draw2d.renderCommands` の後に `Platform.Window.presentFrame()`（1 フレームの終わりに 1 回・`renderCommands` は swap しない）。イベントの取り込みは 1 フレームに 1 回 `Platform.Window.pollEvents()`（`shouldClose` は問うだけ） |
| 系の中で sin・cos・pow を使う・系で IO を測る | `Num.sin`・`Num.cos`・`Num.asin`・`Num.log`・`Num.sqrt`・標準の `Float64.pow`・`Float64.exp`（ゲームの src の `unchecked_cast(… as _ \ {})` と `unsafe` は lint-forbid が止める・`App.launch` は純粋な `App[w, {}]` だけを受ける。系で IO を測る bench だけ `App.launchForBench`） |
| 右クリック・中ボタンを読む | `frame#mouseClickedButtons`（押した瞬間）・`frame#mouseButtons`（押している間）を `Set.memberOf(GameEngine.MouseButton.Right, ..)` で引く（`mouseDown`・`mouseClicked` は左だけ・`isMouseButtonPressed` を系から呼ばない）。flow では `mouse=right` |
| GPU と CPU の 1 コマの時間を debug 表示する | `app \|> App.withDiagnostics` → View か HUD で `ctx#diagnostics` → `FrameDiagnostics.summaryLines`（自前で nanoTime を測らない。GPU は 16 コマに 1 回測った値が続けて入る。毎コマ測るのは `FLIX_GE_GPU_TIMER_EVERY=1`） |
| 敵が多くて 1 コマが重い（規則の計算と描くのを重ねて縮める） | `app \|> App.withPipelinedRendering`（効果の無い `App[w, {}]` だけ。画面は 1 コマ前の World を描き、入力が画面に出るまでが 1 コマ遅れる。自前でスレッドを立てない）・60 fps より上を測るのは `FLIX_GE_NO_VSYNC=1`（垂直同期を待たない） |
| たくさんの物から近くの物だけを引く（群れの押し合い・範囲の当たり） | `SpatialGrid.buildBy` + `foldNearIndex`（`f` はその場のラムダ） |
| 群れが同じ相手を追う・共有の歩数の地図（塗り直しは秒で間引く） | `FlowField.build` + `downhill` / `stepsAt`・間引きは `Clock.tick` |
| 2D の動かない絵（影・壁・地形の多角形）の一部だけが変わる（置き物を壊す・掘る）たびにコマが止まる | `App.withStaticLayers(w -> 区画ごとの { id, key, items = () -> .. })`（key が変わった区画だけ GPU へ上げ直す・区画は 16〜32 マス角・key は World に持つ区画ごとの世代番号・items はサンク。全体の key を変えて `withStaticLayer` 1 枚を作り直さない・engine の `docs/performance.md` の「静的層を区画に分ける」） |
| 1 枚の絵を三角形の列で曲げて貼る（髪・布・旗・2D の骨アニメの mesh・立ち絵の呼吸） | `Render.texturedPolygon(絵の名前, [{ pos, uv }], Vector#{0,1,2,..}, z)`（pos は置き場所からの相対・uv は絵の左上 (0,0)・右下 (1,1)・頂点を毎コマ動かして曲げる・色は `tinted` で掛ける・Pass の絵も貼れる・静的層（`withStaticLayers`）には入らない — 動的な Item で置く。engine の `docs/backend-parity.md`） |
| F3 の診断の行を出す・出さないを切り替える | World には切り替えの `Bool` だけを置き、行は View か HUD で `ctx#diagnostics \|> Option.map(FrameDiagnostics.summaryLines)` から描く（系で `frame#diagnostics` を World へ写すと lint-forbid の `frame-diagnostics-in-system` が止める。再生と食い違うため） |
| 演出の待ちが先の拍で変わる（全部が済んでから始める・置き直さない） | `Timeline.afterAll`（基準ごとに間）→ `Timeline.build` |
| 演出をスキップで飛ばす・読み終えを待つ・続きを後から足す（音は飛ばし、命令は飛ばした所の物も当てる） | `Timeline.PlaybackLog`（`resumeOn` / `skipToNextWait`）→ `playheadOn`・`soundsOnWall`・`startedOnWall`。表は毎フレーム組み直し、変えるのは後ろへ足すのと今より後ろを縮めるだけ |
| ポーズ・ヒットストップで止める・遅くする（遊びと実時間を分ける） | `App.addClock` + `Clock.Pace`・`frame#realNow` |
| 2D の剛体を積む・転がす・押し合う・触れたら合わせる（円・箱・凸多角形・眠り・sensor・光線） | World の欄に `PhysicsWorld2d`（`empty`・`insert(EntityId, RigidBody2d.dynamic(位置, Collider2d.circle(r)))`）→ `App.withFixedStep` の後に `App.addPhysics2d({ physicsOf, withPhysics, clockOf, onEvents })`（出来事は onEvents で `Emit.Events` に積み、系は `Emit.since` で `CollisionEvent2d.startedPair` を読む・step を自分で呼ばない・描くのは `positionOf` か `interpolatedPoseOf(id, ctx#physicsAlpha, w#physics)`・向きは `Rot2`・engine の `docs/physics.md`） |
| 規則の奥の出来事で鳴らす（固定刻みでも 1 回） | `Emit.emit` → `Emit.collectInto` で World に溜め `Emit.since` |
| 粒（花びら・火の粉）に触れたかを規則で取る | `Fx.particlesOfAll(now, bursts)`（絵と同じ式の番号と中心）+ `Fx.touches` |
| テストで系に渡す 1 コマ（押したキー・dt・カーソル）を組む | `{ down = Set#{Key.Space}, justPressed = Set#{Key.Space}, dt = 0.016 \| App.emptyFrame() }`（字で `App.Frame` の全部の欄を書かない。前のコマとの差から作るなら `App.frameOf`） |
| どう遊んでも崩れない決まりを確かめる（性質テスト） | `PropertyTest.forAll`（画面なしで `App.trace` と同じ道） |
| テストで実機と同じ 1 コマ（時計・固定刻み・押した瞬間の持ち越し・系・音）を進める | `App.traceFrame`（`App.freshStepState()` から持ち回す）か列ごと `App.trace`（`App.Internal.*` は App の中身で、ゲームの src と test に書くと lint-forbid の app-internal が止める） |
| 画面なしで描く物を作る・Item を描く命令にする所を自分で呼びたい（`SoftRaster` や `Render` の中の関数） | 親のモジュールの関数（`SoftRaster.renderToImage`・`Render.toDrawables`・`Render.softSceneOf` など。`make api Q=Render.`）。`<モジュール>.Internal.*`（`Render.Internal`・`SoftRaster.Internal`）は中身で、ゲームの src と test に書くと lint-forbid の app-internal が止める。足りなければ engine に足すよう相談する |
| e2e・動画の手順を書いて画面なしで流す（失敗は行番号つき） | `e2e/<名前>.flow` + `App.withFlow`・`bin/fge flow check`・`bin/fge flow` |
| `run` で入れる部品の flow を単独でも流す（親の `fps`・`ready` が抜けて別の速さ・待ち方になる） | 部品にも親と同じ設定の行を書く。食い違いは `bin/fge flow check` が「run で入れる親と設定が違う」で止める。離した時に受ける押し方（点のタップ）も `ready off` は要らない（返事は離したフレームの後に確かめる） |
| 途中でセーブして読み直しても後の遊びが変わらないか確かめる（書く時に値を落とす・自分で書いたキーを読めない、を欄の一覧なしで止める） | flow の表（`App.withFlow`）に `saveRoundTrip = Some({ save, load, unsaved })`（実機と同じ書く関数・「つづきから」と同じ読み方・load の 2 つ目は起動したての World）+ flow の落ち着いた所に `saveload` の 1 行 → `bin/fge flow` が読み直さない流れと問いの値・最後のセーブを比べる（ウィンドウを開いたまま読み直さない・engine の `docs/flow.md` の「セーブの読み直しの門」） |
| 一人称の 3D で「ここからあそこへ歩けるか」を確かめる（家に入れる・段差で詰まらない） | flow の表に `walker = Some({ pose, places, forward, turn = Flow.Turn.Keys(左, 右) })` + 場所は `*.places.json` の Doc → `walk <場所>`・`face <場所>`・`expect near=<場所>`（詰まった・落ちたらその行で止まる。秒を逆算した `hold forward 4.2` の並びを書かない・手本 retro3d-horror-starter の `e2e/stairs.flow`・engine の `docs/flow.md` の「歩き試し」） |
| 好きな場面から起動・テスト・遊んだ通りに再生 | `App.withStarts`（`START=`・`startOrBug`）・記録は `bin/fge flow` で再生 |
| 描き出しの場面（`Shots.names`）の World から実機で開く・実機の記録が再生と同じか | `App.withShots`（`<ゲーム>/src/Shots.flix`）+ `bin/fge run SHOT=<場面>`・engine で `make determinism`（入力のシナリオ `FLIX_GE_INPUT_SCRIPT`） |
| 記録の再生が起動した時刻などの外の値で `expect world=` に止まる | `App.withWorldSummaryMask`（その欄だけ決まった値へ） |
| 実機の窓の絵が同じ起動で毎回同じかを、頭の数コマを撮って確かめる（2 コマ目以降も） | `FLIX_GE_FIXED_DT=1/60`（dt を固定）+ `FLIX_GE_HIDDEN=1` + `FLIX_GE_FRAME_SHOT=<フォルダ>` + `START=<場面>` で `make run RUN_SECONDS=30` を 2 回（撮る口は 64 枚で止まるだけで窓は閉じない）し、`frame-N.png` を比べる |
| PC の描き手を選ぶ（既定は WebGPU。GL の絵と比べたい・WebGPU で絵が崩れたので GL で確かめたい） | 何も付けなければ WebGPU・`bin/fge run FLIX_GE_BACKEND=gl` で GL（WebGPU を使えない機械は `[backend] WebGPU を使えない` を 1 行言って GL で起動する）。ブラウザも既定は WebGPU で、頁の URL に `?fge=webgl2` で WebGL2（WebGPU を使えないブラウザは `[backend] WebGPU を使えない` を console に 1 行出して WebGL2 で起動する） |
| PC（デスクトップ）で起動の数秒内に、初めて出る字を足すヒッチ（hitch.md に「足した字」）が出る・`glyphs: used` にすると起動が遅い | `make font-bake`（`build/font-atlas/` へ生成し、起動がフォントと大きさの合う時だけ読む。生成した後に足した字は実行中に足す・新しければ何もしない。`glyphs` は auto のまま・dist は自動で詰める） |
| 起動の読み込みが数秒かかる・起動画面でカーソルが応答なしのくるくるになる | `LoadProgress.mapWithProgress` / `parMapWithProgress` で区切る・並列の仕事で絵を解くなら頭で `LoadProgress.imageDecoder()` を受けて渡す（`Texture3d.decodeUsing`・glb は頭で作った `Model3d.loader()` を渡す）・テストの入口は `HeadlessLoad.handle` か `LoadProgress.runNoop`・main は `App.loadAndLaunch`（engine の `docs/startup.md` の「読み込みを区切る」） |
| 窓の比が design と違う時の余り（レターボックス・ピラーボックス。PC の横長の窓に縦の design を出した時の左右など）を、黒でなく背景で塗る | `App.withLetterboxView((ctx, w) -> 絵)`（ぼかした背景を返す・engine の `docs/web-export.md` の「窓の余り」） |
| macOS で窓を開くゲームの main の頭（`-XstartOnFirstThread` で起動し直す） | `if (LwjglLayer.ensureMainThread()) () else …` |
| 曲の拍・小節に乗せる | `Duration.Bars` / `ToNextBar` / `ToPickup` + `Timeline.tempo` |
| 演出の長さ・待ち・溜めの目安 | engine の `docs/pacing.md` |
| 音の名前を型で止める（一発と鳴り続ける音を取り違えない） | `Sfx[s]` / `Loop[s]` + `Sfx.collect` / `Loop.collect` |
| 曲の頭を 1 回だけ鳴らし本編をループ | `SfxSynth.renderLooped` + `App.withSustained` |
| 音の長さ（秒）をゲームで使う（効果音が鳴り終わるまで次へ進まない） | `GameEngine.Audio.audioSeconds(name)`（描く元を組む所からも呼べる・ブラウザ版では音が Fs の表に無いので WAV を `Fs.FileRead.readBytes` で読む形は必ず失敗する・engine の `docs/audio.md` の「音の長さをゲームのコードで使う」） |
| 効果音・曲を作る・直す（音割れも検査） | 台本 `*.snd.star` か `*.sndsrc.json` を `bin/fge snd build` |
| セーブの形を変える・古い版のセーブを今の形で読む・上書き前に控えを残す | `SaveFormat.make` + `withMigration`（版 n → n+1）→ `SaveFormat.load` / `save`（未来の版は上書きしない・欄を足すだけなら既定値で読む） |
| どの版のゲームが書いたセーブかを残す（不具合の報告・未来の版を断る文面に「1.6.0 で書いた」） | `SaveFormat.withGameVersion("1.4.0")` → 包みに `gameVersion`・読むのは `SaveFormat.gameVersionOf(json)`・上げ忘れはゲームのテスト `testSaveGameVersionMatchesFlixToml`（flix.toml の version と `getGameVersion` を照らす。project.json の `"version"` はファイルの形の番号なので使わない）・形の番号 `make` の版とは別で読み方を分ける材料にしない（engine の `docs/save-compat.md`） |
| 出した版のセーブが新しい版でも読めるかをテストで確かめる | `test/save-samples/*.json` + `SaveFormat.checkSamples(フォルダ, 読み関数, 形式)` が `Nil`（決まりの全文は engine の `docs/save-compat.md`） |
| 会話を人が書く・台詞と選択肢を順に出す・会話の中で数えて分ける | `*.yarn`（`<<declare>>` `<<set>>` `<<if>>` `{$x}` `visited`）を `bin/fge yarn build` → `Yarn.loadOr` + `YarnRunner.start` / `step`・値は `YarnRunner.valueOf` / `startWith` / `YarnStorage`・選べない選択肢は `DialogueOption` の `available` |
| 会話の話し手・変数の表示名・最初のノード・描き出しの場面のノードを Doc に置き、台本の名前と build で照らす（名前を足すのに Flix を走らせない） | vocab.json の版 2 の `from`・`bin/fge yarn check <Doc>`（engine の `docs/novel.md` の「名前を Doc に置いて build で照らす」） |
| 台本のコマンドの引数の誤り（型・範囲・知らない鍵・Doc に無い名前）を実行の前に止める・コマンドの引数を型付きで読む | `YarnCommands.spec` / `Param` → `YarnCommands.toJson` を vocab.json へ・実行時は `YarnCommands.parse`（`c#args` を手で読まない・engine の `docs/novel.md` の「引数を型付きで読む」） |
| 会話の分岐の全体をつかむ（シナリオを全部読まずに・たどり着けないノードと行き止まりを見る） | `bin/fge yarn graph <シナリオのフォルダ>`（1 ファイルの HTML: ノード = 箱・jump = 矢印・押すと全部の行）・`--json -` で中身（ノード・矢印・演出の並び・検査）。演出の色は vocab.json の `"graph": {"categories": …}` |
| ゲームの BGM・効果音を外のフリー素材から選ぶ（ジャンル別の候補・規約・クレジットの書き所） | engine の `docs/audio.md` の「外から持ってくる BGM・効果音」（クレジット必須の素材と相談の要る素材がある・クレジットは `CREDITS.md` とゲームの中） |
| 会話の行を本物の画面で見る・起動中のゲームをその行へ（変数の値を決めて） | `bin/fge talk shot` / `goto`（始まり `talk node= line=`・`'$名前=値'` は `YarnStorage.withArgs` → `YarnRunner.startAtWith`） |
| 画面（表紙・遊ぶ・クリア）を足す・その画面だけの値を持つ | World の `screen` の enum に case と payload（手本 game-starter・tidepool-starter） |
| Doc・アトラス・シェーダーを World に平らに持たず外に出す | App の w を `Resources.With[res, w]`・`Resources.system` / `view` / `read`・読み直しは `Resources.reloadRow` |
| Doc が壊れたら既定値で続けて知らせる | `DocJson.loadOr` + `Log.fellBackThen` / `warnThen` |
| 知らせ（`Log.warnThen` など）を出す経路をテストで通す・知らせの文面を確かめる | `let (value, lines) = LogCapture.capture(() -> 式)`（stderr に出るとテストの実行器が FAIL にする。テストで System.setErr を自分で差し替えない） |
| 直した後に絵を確かめる（見る 1 枚） | `bin/fge render <場面>`（`make render SHOT="a b"`・GPU が既定で `debug/<場面>.png`・CPU に固定は `FGE_GPU=off`）。動きはその場面の動画かテープ → 仕上げ `bin/fge reference check` |
| 退行を止める比べる全場面（人は見ない） | `make render-all`（CPU・決定的・`build/shots/`）→ `reference-check` / `reference-update`（engine の `docs/headless-render-recipe.md`） |
| 描き出した絵がリファレンスと違った（画素の差が出た）時のコミット | 狙っていない差なら入れずに止めて報告。意図した差は `bin/fge reference update` で直した `reference/SHA256SUMS.txt` を同じコミットに入れる（入れずに出すと pre-commit が止める） |
| 描き出しの字の被り・z の外れを止める | `make render-lint`（許す物は `text-audit.local.json`） |
| 依存の向き（規則 → View → 入力の逆を呼ばない・ファイルの輪）・View に World を渡さない・テストの分岐を止める | `bin/fge lint-flixlint`（決まりは <ゲーム>/lint/rules.flix の冒頭。View の入口が World から In を組み、部品は In を受ける） |
| 直す前と後の絵・音・動画を比べる | `make compare BASE=<ref>` |
| 遊んでいて重くなる（動いた瞬間のカクつき）の原因を探す・直したか確かめる | `bin/fge debug`（音なしは `FLIX_GE_MUTE=1`）で遊ぶと重いコマだけ `debug/perf/hitches/<起動時刻>/f<コマ>/hitch.md` に出る（`bin/fge status` に件数）→ 読んで直す → 同じ手を `POST /perf?path=<flow>`（隠しウィンドウは `FLIX_GE_HIDDEN=1`）で流し、作ったシェーダーの数で比べる（engine の `docs/performance.md` の 11 節） |
| 1 コマに 1 万個を超える物を回すループが、数に比べて重い（物が多くて重い時の書き方） | 1 個ぶんを `@DontInline` の def に出す・ループから直に呼ぶ関数を別の関数の呼び出しで終えない（末尾呼び出しは Thunk を返す）・多い列は `MutList.push`。見つけ方は `make lint-huge-methods` と `bin/fge osr-skipped`（engine の `docs/performance.md` の 13 節） |
| 動画が最後まで撮れたか（途中で止まった動画を見つける） | `bin/fge videos status` |
| 動画のコマ・自前のギャラリーで同じ絵を塗り直さない | `RenderCache.writeFramePng`（`SoftRaster.render*` は自動。docs/render-cache.md） |
| e2e の flow の `mark in_<名前>` / `out_<名前>` の区間を動画にする（区間の切り出し・間引き・印の組の確かめを自前で書かない） | `VideoOut.writeFlow(settings, video, app, flowPath)`（音を混ぜる・Pass を使う画面は `VideoOut.flowTake` で区間のフレームと間引いた World を受けて `writeFramesWithPasses`。手本 retro3d-horror-starter・rpg-starter の `<ゲーム>/src/render/VideoRender.flix`）。flow を `walk` で書けば、動画は歩けた証拠になる |
| 人が見る動画・会話のプレビュー・見る 1 枚を GPU で塗る | 動画 `VideoOut.writeFrames`（Pass を使う画面は `writeFramesWithPasses`）・会話のプレビュー `GpuShot.shotOf`・`make render SHOT=` の 1 枚は SceneRender の oneJob で `GpuShot.connect(mode)` + `GpuShot.renderShots(mode, scale, app, shots)`（None なら CPU で描き直す）と `jobs()` の `App.Headless.gpuJob`（`FGE_GPU`: 無し = GPU を試す・`off` = CPU・`on` = GPU だけ） |
| 描き出しに ShaderDoc の面と追加フォントを一緒に渡す（字の縁は本ごとに） | `HeadlessRender.renderPngFull(cfg, scene, name)`（`Scene` の `fonts`・本ごとの字の縁は `fontAntialias`） |
| 遊ぶ起動を速くする（src を変えていない 2 回目からコンパイルしない） | `bin/fge run` / `bin/fge debug`（engine の headless-run `--window main` が描き出しと同じ jar から流す）・裏で作るだけは `--build-only` |
| 起動して確かめるだけ（数十秒で自分で止め、ウィンドウを残さない） | `make run RUN_SECONDS=40`（macOS か Linux で。プロセスの組ごと止め、時間で止めた時は成功で返る） |
| ゲームの定義を引く | `bin/fge src <名前>` |
| ゲーム固有の作業（bot・素材づくりなど project.json の tasks）を流す | `bin/fge task <名前> [K=V…]`（名前なしで一覧） |
| 文書が消えた名前・無いファイルを指していないか | `make lint-doc-refs`（古い記録は `doc-refs.local.json` の skip） |
| 関数・型の本文を読む・名前の一部で宣言を探す・ファイルの宣言の一覧（丸ごと読まない。理由は `/flix-docs`） | `bin/fge refactor show` / `search` / `outline` |
| show の本文に元のファイルの行番号を付ける・java を起こさず前の索引で search / show / outline を引く（直したファイルの答えに目印・usages などは断る） | `bin/fge refactor show <名前> --numbered`・`--cached` |
| 型 T を record のパターン（`let { a = … \| _ } = s`）で分解している所を欄を問わず全部 | `bin/fge refactor usages --receiver T --what pattern` |
| 直す前に周り（本文・呼び手・呼ぶ先・型）を 1 回で見る | `bin/fge refactor context <名前>`・呼ぶ先の木は `trace` |
| 名前の使われ所・呼び手を探す（grep より先に・読むのは道具が出した行だけ） | `bin/fge refactor usages <名前>`・欄を書く所だけは `--write` |
| 使われない pub・use を探して消す・pub を外す | `bin/fge refactor usages --unused` → `remove-dead`・`make-private`・`remove-use` |
| AI が素材（絵・音）を作る・直す | `atelier/` に書く（`assets/` はスロット。採用は swap） |
| 道具の選び方が文書で伝わるか測る | `make agent-eval`（お題は `agent-eval/*.json`） |

### 3D

| やりたいこと | 使う道具 |
|---|---|
| 3D が重い・draw call が多い・初めて出る物のコマが跳ねる・`@…-hint` が出た | `bin/fge guide 3d-perf`（重さとヒントの行をまとめた節。AGENTS.md には載せていない） |
| 3D の場面に写真のような仕上げ（白飛びを収める・灯りのにじみ・縁を暗く・縁をならす）を付ける | `App.withPostStack(w -> PostStack.preset(PostStack.Preset.DuskOutdoor) \|> PostStack.withExposure(..))`（順・Pass・描き先はエンジン。値は `assets/post.json` を `PostStack.loadOr`・schema は engine の `docs/post.schema.json`。Pass を手で並べて `PostProcess.tonemappedWith` を組まない） |
| Blender の画面（Color Management）と同じ色にする | `PostStack.withViewTransform(PostStack.ViewTransform.AgX)`（Blender と preset の既定・Look は Base）か `KhronosNeutral`・`Standard` + `PostStack.withExposure(Blender の Exposure)`（線形の値に掛ける・Filmic は無い） |
| 3D の場面の奥行きでぼかす（ピントを主人公に） | `PostStack.withDepthOfField(Some(PostStack.DepthOfField.Physical({ focusDistance, fStop })))`（m・F 値。奥行きの絵はエンジンが場面から作る。場面の長さが m でなければ `Scene3d.withUnitsPerMeter`。奥行きの絵のために場面をもう 1 回描く（高さの霧と同じ絵を使う）・engine の `docs/scene3d.md` の「地面を這う霧」） |
| 3D の部屋で家具の足元・部屋の隅・物の接する所を暗くする（画面の上の AO） | `PostStack.withAmbientOcclusion(Some({ radius = .. \| PostStack.ambientOcclusion() }))`（半径は m・post.json の `ambientOcclusion`・自分の Spec で書かない・Native の解像度の場面だけ・`DebugView.AmbientOcclusion` で mask を見る・engine の `docs/scene3d.md` の「画面の上の技（SSAO）」） |
| 3D の夜の町に地面を這う霧・街灯が霧ににじむ | `PostStack.withHeightFog(Some({ color = .., density = .. \| PostStack.heightFog() }))` + `PostStack.withTime(遊びの時計)`（効果の値は `PostStack.bloom()`・`heightFog()` などの既定値から書き替える・DistanceFog は別物・engine の `docs/scene3d.md` の「地面を這う霧」） |
| Blender で部屋の明るさを頂点の色にベイクした glb を、ベイクした明るさで描く（PS1 の頂点の色の 2 倍も） | project.json に `"gltf": { "vertexColors": true }` を書き、`Model3d.load(Model3d.loader(), path)` で COLOR_0 を読んで絵に掛ける（既定は読まない・線形 → 画面の値）+ 読み込みの後に `Model3d.scaleVertexColors(2.0)`・場面は環境光を白で光なし（engine の `docs/scene3d.md` の「glb の頂点の色」。頂点の色を Spec や光で手で掛け直さない） |
| 3D の場面を PS1 風に（15 ビットの色とディザ・頂点の揺れ・テクスチャの歪み） | `Scene3d.withPsx({ colorDepth = 5, vertexSnap = 1.0, affineTextureMapping = 0.3 \| Scene3d.psxOff() })` + `resolution = Scene3d.Resolution.Design`（既定は切・格子は描き先の画素・奥へ黒く溶かすのは `Environment3d.fog` の黒の DistanceFog。PostStack や Spec で色を丸めない・engine の `docs/scene3d.md` の「PS1 風の描き方」） |
| 3D の View を書く前（動かない飾りを並べる・透かす・色を替える・粒・後から届く素材・材質。遅い形が一番素直に書ける） | `/scene3d-look` → engine の `docs/art-ref/visual-dict.md` の共通の手順と `visual-dict/3d.md` の 3D の手順（カメラ・粗さ・形・光・露出・材質・HUD）。手順 3 で engine の `docs/performance.md` の「3D の View を書く前の表（速い手法）」を引く。引かずに書いた View は未着手として扱う |
| 3D の場面の光・空・かすみ・露出・bloom の値を決める（夕方の屋外・夜の部屋・洞窟など） | engine の `docs/art-ref/visual-dict/reference-3d.md`（見た目の名前 → 値の組・Pass の並びの手本・見た目が悪い時の切り分け。前のゲームの値を写す前に引く） |
| 3D の部屋・家具（メッシュを深度で前後させる）を 2D の画面に入れる | `Render.scene3d(at, Scene3d.scene(camera, size))`（`Mesh3d.fromObj` / `fromPolygons` → `Scene3d.meshInstance`）・描き出しは `Render.softSceneOf` → `HeadlessRender.renderPngSoft`（三角形を多角形で並べない。手本 `bench/scene3d`） |
| Blender で骨を入れたキャラ（.glb）を 3D の場面で動かす（歩く・敬礼など） | `Model3d.load(Model3d.loader(), path)` → `AnimationClip3d.sample`（混ぜるなら `Pose3d.blend`）→ `Pose3d.compute` → `Scene3d.withPose`（骨は GPU と SoftRaster の両方で曲がる。曲げを手で頂点に掛けない） |
| Blender でベイクした光（lightmap と 2 本目の UV）を 3D の部屋に貼る | `Model3d.load`（TEXCOORD_1 → `uvs2`）+ `Texture3d.decodeUsing` → `Scene3d.withLightmap`（ベイクに入れた光は pointLights に入れない・engine の `docs/lightmap.md`）。Godot の LightmapGI は EXR → .hdr を `Texture3d.decodeHdr`・物ごとの atlas の矩形は `{ uvRect = .. \| Scene3d.lightmap(name) }` |
| 動かない点光源の影を前もってベイクして、灯りの多い場面を軽くする（Shadowmask） | ベイクするのは PC で `ShadowmaskBake.bake({ texelSize, path, maxChannels }, 場面)`（JSON と PNG を書く・置いた物に `Scene3d.withName` で一意の名前と材質）、遊ぶ側は読み込みで `Scene3d.BakedShadows.load(path)`（`Option`）・毎コマ `withPointShadows` の後に `Scene3d.withBakedShadows(b, scene)`。ベイクする場面から遊ぶ時に動く物は外す・2 本目の UV はエンジンが作る（`Mesh3d.withUvs2` で作らない）・灯りや遮蔽物を動かす・消したらベイクし直す（engine の `docs/lightmap.md`） |
| 懐中電灯（縁のぼけたスポット）を目から照らす | `Scene3d.spotLight(p, t, fov)` に `innerFovY = Some(..)`（縁を広くぼかす）を `spotLights` へ（点光源で代わりにしない・円錐を広げて range で縁を消さない・engine の `docs/scene3d.md`） |
| 屋外の 3D に太陽の光と影を足す（町・都市・野原） | `{ directionalLight = Some({ shadow = Some(Scene3d.directionalShadow()) \| Scene3d.directionalLight(Vec3.v3(-0.4, -1.0, -0.3)) }) \| scene }`（点光源を遠くに置いて代わりにしない・太陽を足したら `ambient` を下げる（`Scene3d.scene()` の白のままだと飛ぶ）・影の `bias` は world の m・engine の `docs/scene3d.md`） |
| 3D のドット絵のキャラ（ビルボード）に太陽の影を落とさせる・建物の影に入ったら暗くする（HD-2D） | `Scene3d.withCastShadows(true)` / `withReceiveShadows(true)`（足元に楕円の板を置いて代わりにしない）・アトラスは `Scene3d.withMaxMipLevels`・揺れは位置とカメラを 1 テクセルに丸める（engine の `docs/scene3d.md` の「ビルボードの影」） |
| 3D の見下ろしで建物の縦の線を平行のまま、地面だけ奥へすぼめる（HD-2D の町のカメラ・建築のあおり補正） | カメラを水平（`pitch = 0.0`）にして `{ lensShift = Vec2.v2(0.0, 負の値) \| camera }`（単位は画面の高さに対する比・Unity の Lens Shift と同じ。pitch を傾けて縦を直さない・ビルボードの高さを 1/cos(pitch) 倍に伸ばさない・式は engine の `docs/scene3d.md`） |
| 3D のカメラを画面ごと傾ける（鳥・飛行機の旋回・バンク・酔いの演出） | `{ roll = 角（ラジアン・正で左へ傾く） \| Camera3d.camera(eye, yaw, pitch, fovY) }`（描いた絵を 2D で回して代わりにしない・yaw / pitch で近づけない。レイ・視錐台・ビルボードもそろって傾く。Camera3d を全部の欄を字で書かない・engine の `docs/scene3d.md`） |
| 3D の点光源（街灯・たいまつ・ランプ）に影を落とさせる（放射状の影） | `Scene3d.withPointShadows({ maxShadowedLights = 2 \| Scene3d.pointShadowMap() }, scene)`（端末で重さを替えるなら `Scene3d.pointShadowMapFor(ctx#display#sizeClass)`・光の向きの逆に暗い板を置いて代わりにしない・engine の `docs/scene3d.md` の「点光源の影」） |
| 3D の光の落ち方を物理の形（逆二乗・拡散の 1/π。Blender の光に近い）にする | `Scene3d.withLightUnits(Scene3d.LightUnits.Physical, scene)`（intensity は 1 m の所の照度・場面の長さが m でなければ `Scene3d.withUnitsPerMeter`・今の値のままだと拡散が 1/π に暗くなるので intensity と ambient を決め直す・既定は `Legacy`） |
| 3D の部屋を作った・小物を置き直した（見えない壁・見えるのに通れる柵・外へ抜ける戸を止めたい） | ゲームのテストに `Assert.assertEq(expected = Nil, Scene3dCheck.check(visible, collisionWorld, bodySettings, start))` を 1 本（python で当たりを調べる道具を書かない・engine の `docs/scene3d.md` の「置いた物と当たりの食い違いを調べる」） |
| 3D のドット絵のキャラ（ビルボード）の影が大きすぎる・長すぎる | `Scene3d.withShadowCasterScale(Vec2.v2(0.6, 0.7), b)`（影の地図の板だけ幅と高さを絞る・見えている板は変えない・太陽と点光源の影の両方に効く・影の板を別のビルボードで描き直さない） |
| 3D の点光源が 8 本を超える | 光は全部 `pointLights` に入れる（ゲームで選び直さない）。落とした本数は `scene3dCounts#droppedPointLights`・テストは `Scene3d.droppedLightsOfScenes`（選び方は engine の `docs/scene3d.md` の「点光源（8 本を超えた時の選び方）」） |
| 3D の球（光の届く範囲など）が画面にどれだけ入っているかで値をなめらかに変える | `Frustum.sphereInsideRatio(Scene3d.frustumOf(scene), center, radius)`（0 = 掛からない・1 = まるごと中。`Frustum.intersectsSphere` の真偽で切り替えると画面の端でぱっと変わる） |
| 一人称でマウスで視点を回す（カーソルを窓にキャプチャする） | `App.withMouseCapture(w -> ..)` + `frame#mouseDelta`（design px）で yaw・pitch を回す。クリックでキャプチャ・Esc で放す（ドラッグの差で代わりにしない・engine の `docs/modules/input.md` の「一人称の視点」） |
| glb を読む（読み込みの頭・並列の仕事・ブラウザで後から届いた束を BackgroundLoad の decode で解く） | 頭で `Model3d.loader()` を 1 回作り、`Model3d.load(loader, 道)` か `Model3d.decode(loader, 道, バイト)`（鍵の有無は decode が道から決め、ブラウザは形の SHA-256 を取らず絵も wasm へ運ばない）・PBR・頂点の色・絵の上限は project.json の `"gltf"` |
| 拾ってきた glTF が `.gltf` と `.bin`・画像に分かれていて読めない（Khronos のサンプル・ストアの素材） | `bin/fge gltf-pack <in.gltf> -o <out.glb>` で 1 つの glb にまとめてから `Model3d.load`（engine は外の uri を読まない・Blender で開き直して書き出さない・engine の `docs/scene3d.md` の「.gltf を glb にまとめる」） |
| 3D で数が多い物の置き方を選ぶ（群れ・弾・草・町・敵） | 質問の木: **動かない** → `Scene3d.staticGroup`／**動く・同じ形と材質が 2,000 体以上** → `MultiMesh3d.build(形, n, i -> 行列)` を場面の `multiMeshes` へ（材質は `withMaterial`・色は `withColors`）／**動く・それ未満か 1 体ずつ選ぶ・光らせる・骨で動く** → `instances`（engine の `docs/scene3d.md` の「物の置き方を選ぶ」） |
| 3D の壁・床に血・汚れ・落書き・ひびを貼る | 読み込みで 1 回 `Decal3d.buildInstances(デカールの列, staticGroup に入れる前の的の列)` → 半透明の板は `instances` へ（cutout の板は staticGroup に入れてよい・重ねる物は同じ材質の atlas に・骨つきの物に貼らない・板の形を手で組まない・SSAO の場面のブラウザ版は `+ab` を `web/shader-variants.json` に記録・engine の `docs/scene3d.md` の「デカール」） |
| 3D で撃った所の壁に弾痕を残す | `Ray3d.pickNearest` の `RayHit` の点と面の向きを `Decal3d.decal(材質, 点, 向き)` へ → 当たった時に 1 回 `Decal3d.buildInstances` して控えに足す（毎コマ呼ばない） |
| 3D の道路に白線・横断歩道を引く | `Decal3d.decal` の `uvRect` で 1 枚の atlas から読み `Decal3d.buildInstances`（道の形を線の分だけ切り分けない・残りは上の血の行と同じ） |
| 3D の家具・壁に木目や石の絵と凹凸（法線マップ）を貼る | glb は `Model3d.load(Model3d.loader(), path)` → `model#parts`・絵は場面の `textures` に渡す（渡さないと黒い）・コードの形は `Mesh3d.withBoxUvs` + `Scene3d.texturedMaterial` + `withNormalMap`・glb の emissive も光る（engine の `docs/scene3d.md` の「glb の emissive」） |
| Blender で名前を付けた物（扉・調べる物・当たり判定の箱・印の点）を glb から名前で引く | `Model3d.findNode(name, model)` / `nodesWithPrefix("COL_", model)`（たくさん引くなら `nodesByName`）→ `node#world`・`node#localBounds`・`Model3d.nodeOrigin`（位置や大きさで探さない・座標を手で写さない。engine の `docs/scene3d.md`） |
| 3D の部屋を一人称で歩く（壁で止まる・段差を上る・坂・落ちる・扉に押される） | 箱は `Model3d.nodesWithPrefix("COL_", m) \|> CollisionShape3d.boxesOfNodes`（glb の `COL_*` のノード）→ `CollisionWorld3d.build(2.0, boxes)` → 毎コマ `CharacterBody3d.moveAndSlide(world, 扉の板, settings, 速さ, dt, body)`（自前で押し出し・床探しを書かない・地面と歩ける範囲も箱で入れる。engine の `docs/scene3d.md`） |
| 一人称で歩く体の範囲を見る・描く（体の箱・床の箱が坂か） | `CharacterBody3d.aabbOf(settings, body)`（`Mesh3d.Bounds`。箱にするなら `CollisionShape3d.boxOfBounds(Mat4.identity(), ..)` → `debugMesh`）・床の箱が坂かは `CharacterBody3d.isTilted(box)`（半径と高さから手で箱を組まない） |
| 一人称で見ている物を調べる（照準の先の物の名前・E で調べる・E で扉） | `Camera3d.forwardRay(cam)` → `Ray3d.pickNearest(ray, 距離, 的)`（的は `Ray3d.boxTargetsOf(n -> 鍵, nodes)`。壁も「壁」の鍵で入れて遮る。距離と向きの内積で代わりにしない） |
| 3D の場面の背景を空のグラデーション（天頂・地平・地面）にする | `{ sky = Some(Scene3d.gradientSky(天頂, 地平, 地面)) \| Scene3d.scene(..) }`（寄り方は `Scene3d.withSkyCurve`。2D の面を下に敷いて地平の高さを手で計算しない・地平の色をかすみの色にそろえると継ぎ目が消える） |
| 3D の窓ガラス・網・水面（向こうが透ける物） | 材質に `Scene3d.withAlphaBlend(true, m)`（裏から見えるなら `withDoubleSided(true, ..)`）・glb の `alphaMode: BLEND` / `MASK` は glb の読み込みがそのまま当てる（cutout で代わりにしない・doubleSided も glb の値のまま当たる。片面に戻すなら `Scene3d.withDoubleSided(false, ..)`） |
| 3D の葉・草・金網の抜きの境（α がいくつ未満を捨てるか）を材質ごとに変える | 材質に `Scene3d.withAlphaCutoff(しきい値, m)`（0..1・cutout も真になる・既定の `withCutout(true, ..)` は 0.5・glb の `alphaMode: MASK` は `alphaCutoff` のまま当たる）。Spec の α の式を足し引きしてしきい値をずらさない |
| 3D の光る箱・炎・ランタンが（中の点光源を遮らないよう）影を落とさないようにする | 置いた物に `Scene3d.withInstanceCastShadows(false, i)`（色の描きには出る・staticGroup の中でも効く・ビルボードは `withCastShadows`・engine の `docs/scene3d.md` の「置いた物ごとに影を落とさない」）。影を避けるために材質を半透明にしない |
| 3D の法線マップを流す・同じ絵を細かく重ねる（水・溶岩・川・凹凸） | 材質に `Scene3d.withNormalLayers(絵の名前, { strength, tiling, scroll }, Some({ … }))`（絵は 1 枚・2 通り目は `Option`・読み込みで 1 回作る・場面の `time` を進める。engine の `docs/scene3d.md` の「流れる法線マップ」）。毎コマ `Texture3d.from*` で絵を作り直して流さない（`view-perf` が止める） |
| 3D のガラス・氷・陽炎の板の向こうを歪めて見せる | 材質の `ShaderDoc.Field.SceneColor({ chan, refraction, dx, dy })` を `Scene3d.withEmission` の Shade に置く（不透明の物を描き終えた写しを読む。歪みは法線マップの傾き × `refraction`）。画面全体の歪みは `PostStack.withDistortion`。光を当てる `Out` の色には置かない。engine の `docs/scene3d.md` の「奥を読む」 |
| 3D の濡れた床・磨いた床・氷・水面に周り（柱・灯り）を映す | 材質に `Scene3d.withReflections(Scene3d.Reflections.ScreenSpace, m)` を `Scene3d.withMetallicRoughness` と一緒に付ける（不透明の写しの上で反射の線を辿る。当たらない所は環境マップ。roughness 0.3 超は辿らない・ScreenSpace の物どうしは映らない・画質 Low の PostStack の場面は環境マップへ戻す）。読み込みで 1 回作って持つ。鏡の場面を自分で描いて貼らない。engine の `docs/scene3d.md` の「濡れた床と水面の映り込み」 |
| 3D の池・運河の板を水にする（底が透け、岸に泡が立ち、灯りと岸が映る） | 読み込みで 1 回 `Water3d.material(Water3d.loadOr("….water.json"))` を Resources に持ち、置いた物に `Scene3d.withMaterial` で付ける（値は Doc `*.water.json`・engine の `docs/water.schema.json`・場面の `time` を進める・staticGroup に入れてよい・影は落とさない）。水の Spec を手で組まない・毎コマ法線マップの絵を作らない・`Water3d.material` を毎コマ呼ばない |
| 水の値（色・濁り・屈折・粗さ・泡）をコードで少し替える | `Water3d.material({ roughness = 0.1 \| Water3d.defaults() })`（全部の欄を書かない。吸収 `absorption` は線形の量で 1 m あたり） |
| 3D の煙・霧の板が床に刺さる線を柔らかくする | 材質の α に `ShaderDoc.Field.SceneDepthDifference({ vertical })`（奥の不透明な面までの距離）を `Smoothstep` に通して掛ける（Unity の Soft Particles と同じ）。奥が無い所は 1000 |
| 3D の草・葉・吊るした植物・旗を風で揺らす（MultiMesh3d の草の板もそのまま） | 材質に `Scene3d.withWind({ strength = 幅, weight = Scene3d.WindWeight.Height(板の高さ) \| Scene3d.defaultWind() }, m)` と、場面の `time` を毎コマ進める（板は原点を根元に置く・塗り分けた glb は `WindWeight.VertexColorRed`・影は揺れない）。CPU で毎コマ頂点や world の行列を揺らして形・MultiMesh3d を作り直さない |
| 3D のカメラと主役の間に入った木・柱・壁を透かす（スクリーンドア・近づいた物を消していく） | 置いた物に `Scene3d.withDitherOpacity(残す割合, i)`（0..1・画素の模様で捨てる・不透明のまま・影は残る・0 で色の pass に描かない・staticGroup の中の物は `withoutItems` で外して instances に置く）。そのコマだけ `withAlphaBlend(true, ..)` の材質に替えて透かさない（並びが崩れて batch も分かれる） |
| 古い版から上げたら 3D の部屋の色・明るさが変わった（前の見え方に戻したい） | 戻す旗は無い（project.json に `scene3dLinearColor` を残すと lint-forbid が止める）。ambient・光の intensity と range を線形の目盛りで合わせ直す（engine の `docs/migrations/0.79.0.md`・`docs/scene3d.md` の「3D の色」。2D の絵は変わらないので 2D を直さない・色を自前で変換し直さない） |
| 3D の金属・磨いた石・濡れた床・樹脂の光沢（鏡面ハイライトと空の映り込み） | 材質に `Scene3d.withMetallicRoughness(metallic, roughness, 材質)`（0..1・付けない材質は今までどおりマット・glb の `pbrMetallicRoughness` を読むのは project.json の `"gltf": { "pbr": true }` の時だけ・外すのは `withoutMetallicRoughness`・絵で決めるのは `withMetallicRoughnessTexture`）。Spec の色や光の intensity でハイライトを偽装しない |
| glb の材質の隙間・くぼみの暗さ（AO の絵・ORM / ARM の R）を環境の光にだけ効かせる | project.json に `"gltf": { "occlusion": true, "pbr": true }`（既定は読まない・metallic・roughness の付く材質だけ・ARM の 1 枚は共有）。手で組む材質は `Scene3d.withOcclusionTexture(絵, strength, 材質)`。AO 入りでベイクした lightmap と重ねない（2 回効く）。albedo の絵に AO を焼き込んで直接光まで暗くしない |
| 3D の金属（クロム・鏡）に周りの景色（部屋のパノラマの絵）を映す・室内の壁に近い物でも景色の位置がずれないようにする | `Scene3d.environmentMap(Texture3d)` を場面の `environmentMap = Some(..)`（絵は `textures` にも載せる・正距円筒 2:1・強さは `withEnvironmentIntensity`・室内は `withEnvironmentBox({ min, max, center })` で壁の補正・center は絵を撮った点）。空のグラデーションを自前の絵で偽装しない |
| 3D の陰の中が空の青と地面の照り返しの色を拾う（環境マップから拡散の光） | `Scene3d.withSkyContribution(1.0, env)`（hemisphere は 0・環境マップは `Texture3d.decodeHdr` か `decodeUsing` で読み、読み込みで `SphericalHarmonics.fromEquirectangular(t)` を 1 回呼ぶ）。hemisphere を上げて足さない |
| .hdr のパノラマ（Poly Haven など）で空と太陽の明るさのまま映す・空の拡散の元にする | `Texture3d.decodeHdr(bytes)` → `Scene3d.environmentMap`（強さで戻す 8 bit の PNG にしない・EXR は oiiotool で .hdr に替える・左右の鏡は `oiiotool in.hdr --flop -o out.hdr`） |
| 3D の地面を頂点の色で土・草・石の絵に塗り分ける（濡れた所だけ roughness を下げる） | 材質の Spec で `Blend({ a = Tex(土), b = Tex(草), by = VertexColor({ chan = G }) })`・roughness も混ぜるなら `Scene3d.withMetallicRoughnessShade(shade, m)`（`"gltf": { "vertexColors": true }`・高さは albedo の α・形を色ごとに分けない・法線マップは混ぜられない） |
| 3D の看板・溶岩・glb の emissive を強く光らせる（1 を超える明るさ） | `Scene3d.withEmissionIntensity(k, 材質)`（線形の倍率。Spec の emission に 1 を超える色を書かない・glb の emissive_strength は glb の読み込みがここへ入れる） |
| 3D の手すり・金網・電線のような細い物が欠ける・ちらつく | 場面の Pass を `RenderTarget.withMsaa(4, RenderTarget.windowDescriptor() \|> RenderTarget.withHdr)`（cutout の縁も alpha to coverage でなめらかになる・画面なしの描き出しには掛からない）・それでも残る縁は `PostProcess.fxaaSpec` |
| Scene3d のゲームをブラウザで動かす（3D が映らない・マウスの視点・glb の絵） | `web/WebMain.flix` の入口を `with WebLayer.withProject3d(".")` にする（`withProject` は 3D を描かず、`export-web` と起動の時に 1 回言う。wasm は 3D のぶん太る）。`LoadProgress.imageDecoder`・`App.withMouseCapture` はそのまま効く。頁の `?fge=glcheck` は GL の誤りを console へ・`?fge=loadtime` は絵の解読の時間を `console.time` へ出す（Mip の時間はデスクトップの F3 と hitch の 3D の区間 `mip`） |

### 3D の重さ（引いて使う）

| やりたいこと | 使う道具 |
|---|---|
| 毎コマ通る View の中で `Scene3d.staticGroup`・`Mesh3d.from*`・`Texture3d.from*`・材質を作ってしまっていないか調べる（コミットで新しく書いた行は止まる） | `bin/fge view-perf`（コミット時は足した行だけ・`--all` で全部の一覧。入口は `Resources.view` に渡した式から届く def。直し方は当たりに出る: 読み込みで 1 回作って Resources に置く。軽いと決まった所は ゲームの view-perf.local.json の exempt に理由つき） |
| 3D の絵が多く「場面の絵が 256 MB を超えて使われている」と出る | project.json の `"gltf": { "maxNormalSide": 1024 }`（絵は `maxTextureSide`）・`Texture3d.limitSize(1024)` で縮める → それでも足りなければ project.json の `scene3dTextureBudgetMB`・枚数は `scene3dTextureBudgetCount` |
| 3D のビルボードが多くて draw が多い（木・人の板が数百枚） | 同じ絵の板を `scene#billboards` に**続けて**並べる（描き手が来た順で続く同じ絵の板を 1 回の instanced draw で描く・影の地図は描き手が絵ごとにまとめる・板を四角の形にまとめて staticGroup にしない・重なりの前後を来た順で決めている所は崩さない。engine の `docs/scene3d.md`「ビルボードの draw の数」） |
| 3D の動かない物（壁・家具・glb の部品・小物）が多くて draw call が多い | まず `Scene3d.staticGroup(name, items)` に入れて毎コマ `groups` に載せる（1 回しか使わない形は engine が 1 つの形につなぐ・Blender で手でつながない・絵つきの小物は tint を数種にそろえる・engine の `docs/scene3d.md` の「動かない物をまとめる（staticGroup）」） |
| 3D の GPU の重さが影の地図か場面の色の pass か（pass ごとの GPU の時間）・送る分か塗る分かを分ける | `FLIX_GE_FRAME_STATS=1 FLIX_GE_GPU_TIMER=1 make run`（行の末尾の `GPU …（shadow:point 12.1, scene3d 12.3, …）`。GL は `FLIX_GE_GPU_TIMER` 無しでも出る）・draw を積まない `FLIX_GE_SKIP_3D_DRAWS=shadow\|color`・画素を減らす `FLIX_GE_WINDOW_SIZE=960x540` で比べる（engine の `docs/performance.md` の §11。自前で timestamp を打たない） |
| draw call の数が多い・重い時に、まとまらなかった（切れた）理由を見る | `App.withDiagnostics` → `ctx#diagnostics` の `draw2dCounts#batchBreaks`・3D は `scene3dCounts#batchBreaks`・コードなしは `FLIX_GE_FRAME_STATS=1 make run`（読み方と直し方は engine の `docs/performance.md` の「draw call がまとまらない時の読み方」。自前で GL のログを数えない） |
| 3D で初めて出る物のコマが跳ねる（形・絵・材質のプログラムを先に GPU へ上げる） | `App.withPreload3d({ textures = .., variants = .. \| App.preload3d(key, instances) })`（点光源の影・Physical の場面は `variants` に `Scene3d.preloadVariantOf(場面)`・engine の `docs/scene3d.md` の「初めて出る物を先に上げる」） |
| 3D の動かない物の集まり（staticGroup・校舎の階）を初めて見せるコマが止まる・作り終えるまで暗転を明けたくない | 何も書かない（engine が View に初めて出た集まりを先に作り、済むまで外して黒で覆う）。遊ぶ最中に初めて見せる階の暗転を起動の 1 回にまとめる時だけ `App.withPreload3d({ groups = .., scenes = .. \| App.preload3d(key, _ -> Nil) })` で宣言する（View で `Scene3d.isPreloaded` を読んで集まりを外す暗転を手で書かない・engine の `docs/scene3d.md` の「動かない物の集まりを先に作る」） |
| 3D で区画を順に載せる場面で、新しい区画が見えるたびに画面全体が黒くなる | `App.withAutoPreload3d(App.AutoPreload3d.PopIn)`（作っている間はその集まりを外すだけで黒を出さない・`Off` は先に作らず描いたコマで作る・黒は初めて出た名前だけで、作り終えた名前の値替わりは前の値を描き続け、30 秒の内に戻った名前は外れない・engine の `docs/scene3d.md` の「動かない物の集まりを先に作る」） |
| 3D で動かない物（町の建物・木・家具）が数千〜1 万個あって毎コマ重い | 読み込みで 1 回 `Scene3d.staticGroup` を作って Resources に持ち、毎コマ `groups` に載せる（毎コマ staticGroup を呼ばない・動かす物は `Scene3d.withoutItems` で外す・engine の `docs/scene3d.md` の「動かない物をまとめる（staticGroup）」） |
| 3D で `@static-group-rebuild-hint`・`@material-rebuild-hint` が出る（同じ中身の集まり・材質を作り直し続けている・数は F3 の `remade groups`・`remade materials`） | 集まり: `withoutItems` は外す組が替わった時だけ新しい値を作り、同じ組の間は前の値を渡す・毎コマ出入りする物は集まりに入れず instances に置く（`withGroupTint` の色は毎コマ変えてよい）。材質: 読み込みで 1 回作って Resources に持ち、毎コマ変える数は `Scene3d.withParams`・1 体ごとの色と透けは `withTint`・`withDitherOpacity`（View で `Scene3d.material` と ShaderDoc の木を組まない・engine の `docs/scene3d.md` の「物の置き方を選ぶ」） |
| 3D の太陽の影でカメラを動かすたびに `@shadow-cache-miss-hint` が出る・動かない物の影の draw を毎コマ減らしたい | 太陽の影を `{ snapCells = 4 \| Scene3d.directionalShadow() }`（箱を半径の 1/4 の格子でだけ動かす・影は少し粗くなる・既定 0 は 1 画素ごと）。動かない物は `staticGroup` に入れる。影の distance を毎コマ自前で丸めない |
| 3D のゲームのブラウザ版で物が描かれず console に `web/shader-variants.json に無い` が出る・書き出しが「web/shader-variants.json が無い」で止まる | ゲームのフォルダで `make run` を流してその 3D の場面を一度通し（描き手が `web/shader-variants.json` に使ったシェーダーの鍵を書き足す）、git に入れて書き出し直す。遊ばずに出る場面はテンプレートの `test/TestShaderVariants.flix`（`ShaderVariants.missingFrom`）を写して止める（engine の `docs/web-export.md` の「3D のシェーダーの記録」） |
| 3D のゲームで、押してから最初のコマが重い・最初の数秒が黒で覆われる（人物・持ち物・階の材質と形を最初のコマで払っている） | `App.withPreload3d` に groups・scenes・instances・variants・textures を宣言する。engine が最初のコマの前（起動画面のゲージの間）に済むまで作るので、ゲームは待ちを書かない。撮る道でも前の先作りだけを通して同期の道と比べるなら、頁に `?fge=preloadahead`（PC は `FLIX_GE_PRELOAD_AHEAD=1`）（engine の `docs/startup.md` の「最初のコマの前に先に作る」） |
| ブラウザ版で後から届く glb を解いたコマが止まる・Web Worker で解く道と前の道（メインで解く）を比べる | 何もしなくてよい（`web.deferred` の glb は頁が Web Worker で解き、`Model3d.decode` は組むだけになる。ゲームのコードは変えない）。比べるのは頁の URL に `?fge=noworker`（Worker を使わずメインで解く）と `?fge=fps`。起動の束（後回しにしない glb）とゲームが自分で作るバイトはメインで解く（engine の `docs/web-export.md` の「後回しの glb を Web Worker で解く」） |
| ブラウザ版で後回しにした 3D の部屋などを、タイトルの後に暗転やタップ待ちの間に区切って読む | `BackgroundLoad.start` + `App.withBackgroundLoad` + 予算 `App.withDecodeBudget`（部屋は暗転の `Covered` で解く・engine の `docs/startup.md` の「ループの中で区切って読む」） |
| 実機・PC の「置いた物」が重い所を読む（何を staticGroup に入れるか・止まったコマの診断） | sample の `wasm.diag.scene3d.instances` を読む: `looseBatchable` が多ければ `Scene3d.staticGroup` へ（`groupedPerFrame` = 集まりの中の半透明と骨つきは staticGroup では減らない）。最後のコマの診断は `GET /diag`（PC は `curl localhost:<DEBUG_HTTP_PORT>/diag`・頁は `{"op":"rd","raw":"GET /diag"}`。止めている間は止める前のコマ）。`buildMs` = 描く所 − submit − swap |

### ブラウザ版

| やりたいこと | 使う道具 |
|---|---|
| 開発の道具（リモートデバッグ・flow の記録・ゲームの名簿・ヒッチの見張り・Doc の保存検知・F8 の注釈）を持たずに走らせる（ブラウザ版の入口など） | `App.launchWithDevTools(App.DevTools.none(), app)`（`App.debugFromEnv()` は呼ばず `withDebug` は値で・`App.launch` / `loadAndLaunch` はデスクトップの道具 `App.DevTools.desktop(env)` のまま）・`App.onRenderRequest` / `onShotRequest` は `Game.app` でなく `Main` で繋ぐ（lint `dev-request-outside-main`） |
| ゲームをブラウザ（PC の Chrome など）で遊べる形に書き出す | ゲームに `web/WebMain.flix`（rpg-starter の物が写経元）を置き `bin/fge export-web <ゲーム>`（出力 `build/web`・型検査だけは `--check`・engine の作業場では先に `make sync-engine-full-web`・engine の `docs/web-export.md` の「書き出す」） |
| ブラウザ版を URL から決まった場面・台本の行で開く（`?talk=Lair&line=46` のようなリンク・テープの「ここから遊ぶ」） | `web/WebMain.flix` で `App.launchWithDevTools(WebLayer.devTools(), app)`（クエリの最初の鍵が Start の名前。頁の旗は `?fge=fps` のように `fge` の 1 つの鍵に並べるので Start と順を気にせず一緒に付けられる（`?talk=Lair&fge=fps`）・engine の `docs/web-export.md` の「URL から決まった場面・台本の行で開く」） |
| スマホ（指の小さい画面）の時だけ字とボタンを大きくする・並べ方を替える | View は `ctx#display#sizeClass == Display.SizeClass.Small`・当たりは `frame#sizeClass`・大きさは Doc に出す（PC では頁を `?fge=small,touch`・engine の `docs/web-export.md` の「スマホの時だけ字とボタンを大きくする」） |
| ブラウザ版をスマホで遊べるようにする（十字キーとボタン・タップ・長押し・払う・向き） | project.json の `web`（`keysDoc`・`virtualPad`・`touchGestures`・`orientation`）。ゲームの側はキーとクリックのまま（指の読み替えは engine の `docs/web-export.md` の「スマホで遊べるようにする」） |
| ブラウザ版のスマホで、画面にスティックを出してキャラを 360 度歩かせる（倒した向きと強さ） | project.json の `web.virtualPad: { stick: true }`（値はパッドと同じ `frame#leftStick`・canvas の指から自前で作らない・engine の `docs/startup.md` の「ブラウザ版の画面のスティック」） |
| ブラウザ版のスマホの画面のスティックとボタンを、ゲームの HUD が描いた絵の大きさと位置にそろえる（絵はゲーム・当たりだけ） | `web.virtualPad.stick` を `{ size, anchor, offset: {x, y}, visible: false }` にし、`buttons[]` の 1 個ずつにも同じ欄（design px・offset は角から丸の中心まで・全部に書くか全部から消す・engine の `docs/startup.md` の「スティックとボタンの大きさと置き場所」）。頁の JS や CSS を書き足さない |
| ブラウザ版の指の長押しを、キーボードの Esc（戻るのキー）と取り違えずに読む（押した所のボタンの名前を出す・ほかの所は隠す） | キーの Doc に長押しだけの操作を足し `web.touchGestures.longPress` に（戻るのキーにしない・engine の `docs/web-export.md` の「長押しを Esc（戻るのキー）と取り違えない」） |
| スマホを縦に持った時に縦長の画面で起動する（縦の並べ方を足す） | project.json の `web.portraitDesign`・View は `ViewCtx#display#orientation`・当たりは `Display.orientationOf(frame#viewport)`（確かめ方は engine の `docs/web-export.md` の「縦の画面で起動する」） |
| ブラウザ版の重さを測る（fps・CPU の ms・WebGPU か WebGL2 か・スマホで） | 頁の URL に `?fge=fps`（左上に fps・CPU の ms・描き手。どのゲームの書き出しでも同じ）・`?fge=fps,webgl2` で比べる。GPU の時間はブラウザでは出ない・前と後は同じ場所で比べる・スマホは人に URL を開いてもらう（engine の `docs/web-export.md` の「ブラウザで重さを測る」） |

### ノベル

| やりたいこと | 使う道具 |
|---|---|
| ノベルを縦（スマホ）を基本に作る・PC でも同じ縦の画面を出す・背景の写真を縦の構図で作る | 手本 sound-novel-starter（`AGENTS.local.md` の「縦が基本」）・design は縦の 540×1170・写真は縦で生成し 720×1560 に切って photos に `aspect`（engine の `docs/novel.md` の「縦が基本」・横から移すのは `docs/migrations/0.101.0.md`） |
| ノベルに立ち絵と小物を出す（表情・位置の替え・消す・クロスフェード・セーブとバックログから戻っても残る） | 手本 sound-novel-starter: `<<show>>`・`<<hide>>`・`<<move>>` + `assets/novel.cast.json`・絵は textures の `cast_<名前>_<表情>`（engine の `docs/novel.md` の「立ち絵と小物」） |
| ノベルに演出コマンドを 1 つ足す（シナリオの `<<名前 …>>`・引数は build が検査・セーブと settle と素材待ちを書かない） | 手本 sound-novel-starter: `GameCommands.all()` に `Commands.Command` を足し、残る値は `Stage` の `props`（`game.` の鍵）・描くのは `GameView.draw`・3D の背景と歩いて替わる切り替えは `GameView.backdrop`・`GameCommands.backdropSwitch`・`make talk-vocab`（Saves や WorldRead に case を足さない・engine の `docs/novel.md` の「演出コマンドを 1 つ足す」） |
| ライターにシナリオを読ませて直してもらう（Yarn を読めない人・AI に・直しを .yarn へ反映する） | `bin/fge yarn script <フォルダ>`（原稿の Markdown）・直しは `--diff <直した.md>`（engine の `docs/novel.md` の「ライターにシナリオを読ませる」） |
| ノベルの演出の既定をゲーム全体で替える（暗転の止まり・背景の切り替えの秒と曲線・立ち絵の出入りの濃さの曲線・文字の枠を消す秒・型ごとの字の揃え・地の文の明るさ・小物の重なり） | 手本 sound-novel-starter: Doc の欄で変える（暗転は `novel.backdrops.json` の `black` の `fadeOut`・`hold`・`fadeIn`。Flix は直さない・欄の表は engine の `docs/novel.md` の「演出の既定をゲーム全体で替える」） |
| ノベルの画面の演出（背景の替え方・覆い・寄り・揺れの強さ・音楽と環境音の重ね・効果音の後に送れない秒・粒の演出） | 手本 sound-novel-starter: `<<bg>>`・`<<overlay>>`・`<<camera>>`・`<<shake>>`・`<<audio>>`・`<<fx>>`（値は `Stage` の `props`・engine の `docs/novel.md` の「画面の演出」） |
| ノベルのメッセージ枠と話し手（枠の型・字の置き場と大きさ・話し手を明るく・字を出さずに話す・絵の中の点から粒） | 手本 sound-novel-starter: `<<window>>`・`<<text>>`・`<<speak>>`・`<<fx 名前 on=絵.点>>` + `novel.theme.json` の `windows`（engine の `docs/novel.md` の「メッセージ枠と話し手」） |
| ノベルの払い・タップで選ぶ選択肢（入力の案内・スマホの縦のノベル） | 手本 sound-novel-starter: 組の全部に `#act:up\|down\|left\|right\|tap` を付けた選択肢 + `novel.prompts.json`（flow は `until gate=`・engine の `docs/novel.md` の「払い・タップで選ぶ選択肢」） |
| ノベルのゲームのコマンドで続きを待たせ、押せば待たずに先へ進めるようにする（コメントを順に出す・歩いて替わる背景を押して飛ばす） | 手本 sound-novel-starter: apply が `Commands.Out.WaitOrTap(秒)` を出す（押しても明けないのは `Wait`・次の台詞だけ待たせるのは `LineWait`・engine の `docs/novel.md` の「待たせる」） |
| ノベルのゲームだけの値（場所・視聴者数・配信中か）を flow の問い（`until`・`expect`）と移行の記録に載せる | 手本 sound-novel-starter: `<ゲーム>/src/GameE2e.flix` の `GameE2e.probes()` に足す（テンプレートの `E2e.flix` は直さない・engine の `docs/novel.md` の「ゲームだけの値を flow の問いに載せる」） |
| ノベルのゲームの絵（状態バー・コメント欄など）に、本文と別の字（ゴシックなど）で字を描く | 手本 sound-novel-starter: `GameView.draw`・`backdrop`・`hud` が受ける env（View の Env）の `env#fonts#atlas`（本文の本）・`env#fonts#fontOf("gothic")`（project.json の fonts[].name で引く本）を `Render.textTinted` などに渡す。名前の本を引くには `GameBoot.app` で `App.withFonts("gothic" :: Nil)` を宣言する（宣言していない名前は、実機でも描き出しと flow でも本文の本） |
| ノベルの縦の画面で、本文を画面の下の帯に今の行だけ出す（上の HUD やコメント欄を暗くしない） | 手本 sound-novel-starter: `assets/novel.theme.json` の windows の型に `"portrait": "band"` と `"bandHeight": 236`（画面の下端から px）を書く（`ThemeDoc.PortraitText`・描くのは `ViewText.portraitPage`）。覆いは帯の上にだけ敷く。書かない型は頁に上から積む |
| ノベルの台本の決まった字（主人公の名前の ×××× など）を、台本を書き換えずに画面の字へ置き換える | 手本 sound-novel-starter: `assets/novel.story.json` の `replace`（`{ "××××": "ユウキ" }`。台本の字 → 画面の字）。台詞・選択肢・話し手の呼び名・バックログに当たる（`WorldRead.shownLineOf`・`StoryDoc.nameOf`）。移行の記録の字は台本の字のまま |
| ノベルでゲームだけの言葉（結末の名前・ゲームが足した画面の見出しなど）を、コードに直書きせず Doc で直せるようにする | 手本 sound-novel-starter: `assets/novel.story.json` の `gameLabels`（鍵はゲームが決める・`{ "endingTrue": "春の便り" }`）を `StoryDoc.gameLabelOf(鍵, 既定の言葉, res#story)` で引く。テンプレートの `StoryDoc.Label` の enum には足さない（追随のたびにぶつかる）。replace は当たらないので、要る時は `StoryDoc.replaceText` で包む |
| ノベルのルビ・セーブとロード・実写の背景をぼかす | `[ruby=よみ]字[/ruby]` → `RichText.placeRuby`・`YarnRunner.bookmarkOf` / `resume`・ShaderDoc の `blur` 場（手本 `sound-novel-starter`） |

### 2D ドット絵

| やりたいこと | 使う道具 |
|---|---|
| sprite-stacking（輪切りを回して重ねる）でカメラを上下に傾ける・回した絵を平行四辺形につぶす | `Render.squashedY(k, Render.turned(t, 絵))`（回した後で中心を軸に縦を k 倍・1.0 = そのまま。`Render.scaled` の縦で代わりにしない — 回す前に掛かるので長方形のまま） |
| 灯りの反対の地面へ倒した影（ドット絵の走りから） | `Shadow.projectedRuns`（`PxSprite.runs` を渡す） |
| ドット絵を描く・直す（台本・絵の種類で検査が決まる） | `/pixel-art` → `*.px.star` か `*.pxsrc.json`（`"kind"`）を `bin/fge px build` |
| 絵の周回を残す・戻す（次の手は next・止め時は stop） | `bin/fge px snap` / `rounds snap` / `restore`（出る案内に従う） |

### ブラウザ版の公開

| やりたいこと | 使う道具 |
|---|---|
| ブラウザ版に入れるフォントアトラスを前もって生成する・台詞や Doc の字がフォントに無い（ブラウザで字が出ない）のを書き出しの前に止める | `bin/fge font-bake <ゲーム> <出力>`（無い字は出所を出して止まる。字を手で数えない・engine の `docs/web-export.md` の「フォントアトラスを前もって作る」） |
| ブラウザ版の書き出しを小さくする（絵・音・字のアトラス） | `bin/fge export-web` が WebP・Opus に替える。強さは project.json の `web.compress`（engine の `docs/web-export.md` の「書き出しを小さくする」） |
| ブラウザ版でドット絵・字・UI・法線マップが lossy にされて崩れないか心配・写真寄りの絵が既定で lossy になった | `bin/fge export-web` は写真寄りの png（48 KB 以上・1,024 色超）だけを既定で lossy にし、表に枚数と色数の少なかった絵の名前を出す。見比べは `bin/fge web-image-diff <ゲーム>`・崩したくない物だけ `web.compress.losslessImages: [{glob, why}]`（assets/** のような全部に当たる glob で既定を外さない・engine の `docs/web-export.md` の「写真寄りの絵は既定で lossy」） |
| ブラウザ版が外の回線（4G）で遊べるまで何秒かかるか見る・減らす | `bin/fge export-web` の終わりの表の「起動まで」と「遊べるまで（すぐ押した時・4G）」の行（予算は `web.startupBudget`・既定 16 秒）。減らすのは、タイトルより後の素材を `web.deferred`・`web.deferredFonts` へ回すのが先（後回しのフォントを取る位置は列の `"font:<名前>"` の行・engine の `docs/web-export.md` の「遊べるまでの量を見る」） |
| ブラウザ版を GitHub Pages（gh-pages の枝）のサブフォルダに出す | `make web-pages-stage DEST=<サブフォルダ>`（書き出し直し → 音のファイル・sounds・deferred が残れば止める（配ってよい音だけなら `AUDIO=ok`）→ `bin/fge web-check` で公開前の門 → gh-pages の worktree に置いてコミット → サブフォルダの道で開けるか。push は人が最後の 1 行を打つ。手で gh-pages の worktree を作って写さない・engine の `docs/web-export.md` の「GitHub Pages に出す」） |
| ブラウザ版の書き出しが「遊べるまで（すぐ押した時・4G）が予算を超えた」で止まった・とりあえず公開したい | 出た「次に打つ手」（`--apply-deferred` など）を試し、それでも要るなら `web.startupBudget` に `seconds` と `why`（公開される）。公開の前は `bin/fge web-check`（`--draft` の束と予算を超えた束を拒む）。`--draft`・`startupBudget` を消す・`wasmBrotli: false`・`--no-browser-check` は逃げ道にならない（engine の `docs/web-export.md` の「起動の予算」） |
| ブラウザ版の 1 コマの CPU が重くなったら公開の前に止める（跳ぶ間などの入力のある所も） | project.json の `web.frameBudget`（書いたゲームだけ測る・`ratio` = engine の基準の頁の何倍まで・4 を超えるなら `why`・`scenes`・キーの列 `inputs`）を書き、リリースの前に `bin/fge web-check <書き出したフォルダ> --browser` が基準と 3 組交互に測って比の中央値で止める（pre-commit では測らない）。ms で予算を書かない（機械の混み具合で倍に揺れる・engine の `docs/web-export.md` の「1 コマの CPU の予算」） |
| 書き出したフォルダを手で gh-pages の根・site/・別のリポ（LP など）の play/ に写して公開する | 写す前に `bin/fge web-check <書き出したフォルダ>`（束だけから遊べるまでの予算・sums.json との食い違い・パスを計算し直す。fge の hook の無いリポや gh-pages の worktree は pre-commit で守れない・engine の `docs/web-export.md` の「手で置く時」） |
| Chrome の無い機械で書き出した束（4G の確かめが ★ で飛んだ）を測り直す | Chrome のある機械で `bin/fge web-check <書き出したフォルダ> --browser`（engine の `docs/web-export.md` の「手で置く時」） |
| 書き出した後に束のファイルを替えたら web-check が `sums.json` と合わないと言う | 束を手で直さず書き出し直す。写す先のリポで改行を CRLF にしない（`.gitattributes` に `* -text`・engine の `docs/web-export.md` の「手で置く時」） |
| ブラウザ版でシナリオを開発者ツールから読まれにくくする | project.json の `web.embed: [glob]`（wasm へ埋め込む）・`web.omit: [glob]`（配らない）（wasm を解析する人には読める・engine の `docs/web-export.md` の「シナリオを開発者ツールから読まれにくくする」） |
| ブラウザ版で、ゲームが動く時に読む `*.schema.json`・制作の元ファイル（.blend・.psd・.aseprite など）が書き出しに入らない | `bin/fge export-web` は既定で配らない（表の `外した` の行）。読む物だけ project.json の `web.keep: [glob]` で戻す（engine の `docs/web-export.md` の「動く時に読まない形は配らない」） |
| ブラウザ版の書き出しが「作業フォルダかホームのパスが残った」で止まった | 「次:」の行に従う（.flix の位置なら engine の置き換えの漏れなので報告・それ以外はゲームのコードか素材に書いた絶対パスを相対の道に直す。出るのは件数と場所だけ・残った字は `--show-leaks` で手元の画面にだけ出す・ログに字を貼らない。engine の `docs/web-export.md` の「作業フォルダとホームのパスを wasm に残さない」） |
| ブラウザ版の「押して始める」までに取る量を減らす（重い背景・BGM・効果音を後から取る） | project.json の `web.deferred: [glob]`。届く前の絵を描くコマは engine が出さずに待つので、待ちを手で書かない（タイトルの背景は後回しにしない・engine の `docs/startup.md` の「ブラウザで素材を後から取る」） |
| ブラウザ版で後回しにした素材を届く前に使った時の扱いを替える（待たずに描かずに進む・効果音も待つ・押した時に一緒に待つ組） | 後回しの素材は登録するだけで engine が待つ（絵は待つ・フォントは先頭のフォントで出す・一発の音は鳴らさず進む・ループの音は待たない）。替えるのは project.json の `web.deferredPolicy: [{ "match", "onMissing": "wait|placeholder|skip", "group" }]`。押した後のロゴは `web.splash`。4G の届き方で確かめるのは頁の `?fge=4g` と書き出しの表の「押してから動くまで」（engine の `docs/startup.md` の「届く前に使ったコマを engine が出さない」） |
| ブラウザ版で、押してから最初のコマまでが長い・押す前に起動の仕事（Doc・絵・先作り）を済ませたい／前の順（押してから始める）と比べたい | 何もしなくてよい。engine の頁は「タッチして開始」が出た時点で main を呼び、ループの入口で押されるまで待つので、ループの前の仕事は押すまでの間に済む（ゲームのコードは変えない）。前の順で開く・逃げ道は頁の `?fge=tapfirst`。縦の design（`web.portraitDesign`）・撮る頁・`deferred:all` の頁はもともと前の順（engine の `docs/web-export.md` の「押す前に起動の仕事を始める」） |
| ブラウザ版で、押してすぐ地図・メニュー・次の部屋へ進むと前の場面のまま長く止まる・書き出しが「4G で押してから 10 秒より後に届く」と出た | 届く前に使うと engine が待つ後回しの物（絵・`onMissing: wait`・group を付けたフォント）が遅く届いている。直す手は 3 つ: (1) 早く使う物（メニューの絵など）を `web.deferred` の頭へ並べ替える (2) 描かずに進んでよい絵は `web.deferredPolicy` の行で `onMissing: "placeholder"`（`why` も要る） (3) 使う場面がもっと後なら当たる `deferredPolicy` の行に `why` を書いて許す（今の版は ★ の知らせ・次の版から書き出しが止まる。ゲームに待ちを手で書かない・engine の `docs/web-export.md` の「遅く届く待つ物」） |
| ブラウザ版で、どの素材を後回しにしてよいか分からない・後回しの列を手で作りたくない | `bin/fge export-web` の終わりの「後回しの候補」（最後のブラウザの確かめでタイトルの 120 コマに使わなかった起動の素材を大きい順に、貼れる `"deferred"`・`"deferredFonts"` と貼った時の 4G の秒つきで出す）。そのまま足すなら `bin/fge export-web . --apply-deferred`（project.json の列の後ろへ足すだけ・書き出し直すと効く）。押した時だけ鳴る音とタイトル直後の場面の物も候補に出るので、外すかゲームが `downloads#missing()` で待つ。ソースを grep して素材の名前を拾い集めない（engine の `docs/web-export.md` の「後回しの候補を出す」） |
| ブラウザ版の「押して始める」の画面の文言を替える（日本語の「タッチして開始」など） | project.json の `web.startPrompt`（既定 `"Tap to start"`）。押す前の画面はデスクトップの起動画面（ロゴ・題字・ゲージ・英語の一行）と同じ絵を頁が描き、満ちたら文言と指のアイコンを出す（後回しの素材の進み具合はゲージの下の細い線）。頁の HTML や fge-web.js を書き替えない（engine の `docs/startup.md`） |
| ブラウザ版の 2 回目からの起動を速くする・古い版が出ると言われた（GitHub Pages の `max-age` の 10 分を過ぎた起動） | 書き出しの頁が自分で Service Worker（`sw.js`）を登録する。止めるのは project.json の `web.serviceWorker: false`・利用者の側で抜け出すのは頁の URL に `?sw=0`。頁の js や自前の Service Worker を書かない（engine の `docs/web-export.md` の「起動の始まりと 2 回目からの起動」） |
| ブラウザ版をスマホの「ホーム画面に追加」でアドレスバーの無い全画面のアプリとして開きたい・ホーム画面のアイコンを替えたい | 書き出しが `manifest.webmanifest`・アイコン（180・192・512px）・head の meta を置く（ゲームの側で直す所は無い）。アイコンは project.json の `web.appIcon`（PNG・無ければ engine のロゴ）・名前は `title`・向きは `web.orientation`。manifest や meta を手で書き足さない（engine の `docs/web-export.md` の「ホーム画面に追加して全画面で開く」） |
| ブラウザ版で素材が届くまで黒で待つ間に出す印を替える（隅の点・真ん中の回る輪と「読み込み中」のラベル・何も出さない） | 手本 sound-novel-starter: `novel.theme.json` の `loadingMark` = `dots` / `ring` / `none`（ラベルの字は `novel.story.json` の labels の `waiting`・engine の `docs/novel.md` の「ブラウザ版で素材が届くまで待つ間の印」） |
| 同じ Wi-Fi のスマホの実機で fps・1 コマの CPU・誤りを見る・実機に場面と操作を指定して測らせる（スクショと説明を頼まない） | `bin/fge export-web . --telemetry`（測る版。出力 `build/web-telemetry`・出す版には付けない・draft の印）→ `bin/fge web-serve build/web-telemetry --lan [--tls]`（鍵入りの URL と QR・記録は `<フォルダ>.telemetry.jsonl`）→ 命令は `bin/fge web-serve push --wait 30 '{"op":"rd","raw":"GET /state"}'`・`{"op":"keys","steps":[{"s":3,"code":"ArrowUp"}],"measure":8}`・`{"op":"measure","seconds":8}`・`{"op":"reload","query":"?…"}`（頁が複数なら `--sid`）。流れは `web-serve tail --k sample`。WebGPU の実機は `--tls`（engine の `docs/live-device.md`） |
| ブラウザ（WebGPU・WebGL2）で描いた canvas の画素を PNG に撮る | `bin/fge web-capture <URL> <出力.png> [--wait 秒] [--size WxH] [--dir <書き出したフォルダ>] [--dev <語,…>]`（頁が `window.fgeCaptureReady` と `fgeCapture()` を出す・`export-web` の頁は `--dev capture:<n>`（WebGL2 は `--dev capture:<n>,webgl2`・URL に旗を付けない・自前の CDP は頁より先に `window.fgeDev`）で dt を固定した n コマ目を撮らせる・engine の `docs/web-capture.md`） |

### 道具（引いて使う）

| やりたいこと | 使う道具 |
|---|---|
| 描き手（render_gl）を直した前後で、実機の GL の呼び出しの並び（関数・引数・戻り値・送ったバッファの CRC）が同じかを比べる | `FLIX_GE_GL_LOG=<ファイル>` で 2 回起動して diff（GL の backend だけ・engine の `docs/backend-parity.md` の「GL の呼び出しの並びを控えて比べる」） |
| engine の新しい版に上げる（「engine を最新に上げて」） | `bin/fge engine-upgrade TO=<版>`（配った engine の時。engine と JDK を取ってから上げる。版は `bin/fge status` の engine の行に出る） |
| `bin/fge status` に「engine <版> が出ています」「engine <版> が手元にありません」 | 前者は新しい版がある → `bin/fge engine-upgrade TO=<版>`・後者は flix.toml の版の engine が無い → `fge engines install <版>` |
| engine を作り直した後、版の番号が同じままゲームの engine の束（lib の fpkg と packages.lock の sha）を新しくする | `bin/fge engine-upgrade`（中身のハッシュが違えば入れ替える。lib の fpkg や packages.lock を手で替えない・束の置き場は engine の `docs/web-export.md` の「engine の作業場で書き出す時」） |
| 起こしたまま残ったプロセス（ヘッドレスの Chrome・http.server・ゲームのウィンドウ・消した worktree の常駐）を探して止める | `make strays`（このリポから起こして親のいない物だけ。人の普段の Chrome やアプリは拾わない）→ `make strays KILL=1`（`AGE` 分より古い物だけ。ps や pkill で名前から止めない） |
| たまった git worktree を片付ける（ディスクが減った） | `make worktree-gc`（main に取り込み済み・未コミット 0・未追跡 0・使っているプロセス無しの物を一覧に）→ `APPLY=1` で git worktree remove（枝は残す）。`make status` に本数と大きさ |
| Makefile のレシピや shell スクリプトから python3 を呼ぶ（macOS で `tool 'python3' not found` になる） | レシピは `$(PYTHON3)`（mk/common.mk）・shell スクリプトは `$(ENGINE)/bin/py3`（DEVELOPER_DIR が nix の apple-sdk を指す時だけ直して python3 を起こす。素の python3 は lint-forbid が止める） |
| 描き出しを続けて流すたびの JVM の立ち上げを省く（CPU の render・reference-check・会話の撮り） | `HEADLESS_RESIDENT=1`（窓なしのゲームを常駐・入口は `<名前>Job(req): Int32` と `jobs()`）・`bin/fge resident status` / `verify`。GPU で塗る入口（動画・見る 1 枚の `gpuJob`）は常駐を通らない（`FGE_GPU=off` の 1 枚だけ常駐）。何枚も見るなら `make render SHOT="a b c"` で 1 回の JVM に並べる |
| F8 のチケット・閉じる | `debug/annotations/` の README → `world.json`・`bin/fge tickets close` |
| 直しが別の不具合を生んだ率 | `bin/fge tickets stats`（前の直しの候補は `suspects`） |
| fpkg で配るライブラリの pub を替える・消す（「索引の外にもいる」と断られた時。外の使い手は直らない） | 同じ操作に `--allow-external` |
| record の欄の直の読み書きを口の関数へ替える（口が無ければ作る） | `bin/fge refactor field-to-accessor` |
| 欄の読みを別の引数の同じ欄へ（`w#x` → `res#x`） | `bin/fge refactor retarget-field` |
| 関数・型 alias・enum を別の mod へ移す（呼ぶ所・case の修飾名と use も） | `bin/fge refactor move --def Mod.f --to Mod2` |
| 関数・型 alias・record の欄の名前を替える（sed で替えない） | `bin/fge refactor rename Mod.f --to g`・欄は `rename --label x --receiver T --to y` |
| 宣言の effect の列（`\ A + B`）を足す・外す | `bin/fge refactor change-signature --def Mod.f --add-effect E`・`--remove-effect E` |
| 手で直した後に、書き換えの後と同じ確かめを流す | `bin/fge refactor verify`（`--with-tests` で verifyTests） |
| record の型に欄を足し、組み立てる所すべてに値を入れる | `bin/fge refactor add-field` |
| 同じ形の式をまとめて書き替える（lint の規則の直しなど） | `bin/fge refactor rewrite --from --to`・`--rule <規則>` |
| 式を関数に出す・同じ形の写しも呼び出しへ | `bin/fge refactor extract-function <範囲> --name Mod.f --all` |
| record の型に名前を付け、同じ欄の組の所を全部その名前へ | `bin/fge refactor extract-type-alias --name Mod.T` |
| `case _` を書き出す・record や case の欄・引数を足す・消す・替える | `bin/fge refactor --help` |
| ゲームを配る（Java の無い Mac・Windows・Linux・Steam Deck で遊べる形に。jar・JRE・起動を 1 本に） | `make dist-macos` / `dist-windows` / `dist-linux` / `dist-all`（置き方は engine の `docs/dist.md`・Deck は `docs/steam-deck.md`） |
| 重い処理を順に流す | `bin/fge heavy <コマンド>`（`--help`・`--status`・`--history`） |
| 作業場を別の版のエンジンへ一時的に向ける | `bin/fge use-engine <版かパス>`・戻すは `--restore` |
| 人に絵・動画・案を見せて選んでもらう | `bin/fge dashboard post <post.json>`（形は proposal.json と同じ・素材ごと main の作業ツリーの debug/dashboard/posts へ写し URL を出す。人は `make dashboard` で選んで返す） |
| 人の返事を拾う | `bin/fge dashboard inbox`（`--json`・他の worktree の分も `--all`）。直したら inbox が出した形で `bin/fge dashboard resolve <id>@<at>`（拾った後に出し直された返事は断って見せる） |
| 案を並べた静的な頁を作って渡す（ダッシュボードの外へ・返事は会話で受ける） | `reports/<名前>/proposal.json` → `bin/fge proposal build` |
| flow で撮った動画にスマホで注釈を付けてもらい、AI 向けのプロンプトにする頁を作る | sound-novel-starter の子では `make tape FLOW=e2e/tape.flow`（既定は縦の 1 本・PC と並べるなら `TAPE_VIEWS="phone pc"`・engine の `docs/migrate-diff.md` の「テープ」） |
| 選択肢で分かれた道ごとにテープを撮り、頁の分岐のグラフから隣の道へ移れるようにする | 結末ごとに同じ始まりの flow を 1 本ずつ書き、`make tape FLOWS="e2e/a.flow e2e/b.flow"`（中で `bin/fge tape --group debug/tape/a debug/tape/b` が tape.json の choices から branches を組む）。公開は `bin/fge tape publish debug/tape/a debug/tape/b`（1 つの URL の下に並ぶ） |
| テープを撮るのが遅い・分岐が多くて待てない | `make tape` はブラウザ版を `bin/fge export-web --reuse` で書き出す（写すゲーム・engine の束と jar・bin/fge の指紋が前と同じなら組まない。組み直させるなら `TAPE_WEB_REUSE=0`）。書き出しは録画と並べて裏で走り（ログは `$(TAPE_WEB)/export.log`）、分岐の flow も並べて撮る。同時に走るのは書き出しを含めて `TAPE_JOBS` 本（既定 2・今までの 1 本ずつは `TAPE_JOBS=1`） |
| テンプレートを当て直す・書き換える前と後で同じ flow を流し、前と同じ動きか（台詞・選択肢・変数・音の順・world の層の絵・古いセーブの読み戻し）を確かめる | sound-novel-starter の子では前の版で `make migrate-baseline`・新しい版で `make migrate-new`・手触りは `make migrate-video`（engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 移行の記録を撮るのが遅い・flow が多くて待てない | `make migrate-new` は鍵を先に撮って違うコマだけ塗る（動画は要る時だけ `MIGRATE_VIDEO=1`・基準に上げる前は `bin/fge migrate fill`・engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 移行の比べで「基準と新しい撮りの描き手が違う」と止まった・比べのコマを CPU と GPU のどちらで塗るか決めたい | 基準をその機械で `make migrate-baseline MIGRATE_OVERWRITE=1 MIGRATE_PAINT=gpu` で撮り直す（CPU なら `MIGRATE_PAINT=cpu`・engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 作ったテープの頁を GitHub Pages に置き、URL をレビュワーに渡す | `bin/fge tape publish debug/tape/<名前> --repo <owner/name>`（既定は dry run。push は `--yes`・反映待ちは `--wait`・目印の無い置き場の初回は `--init`。テープは置き場の docs フォルダの下に置くので、Pages は枝の docs フォルダを出す形にする） |
| テープの動画が大きすぎて GitHub への公開（push）が `remote unpack failed` で落ちる（1 ファイル 100 MB が上限） | `bin/fge tape publish --yes` が 95 MB を超える動画を縮めて置く・古いゲームは Makefile のテープの写しを engine の `mk/tape.mk` の include に替える（`TAPE_X264`・`TAPE_AAC` はそこにある）（engine の `docs/migrate-diff.md` の「動画が大きすぎて push が落ちる」） |
| テープの置き場の一覧（README のゲームごとの見出し・`games/<game>.md` の日付と撮った版へのリンク）を、テープを置かずに作り直す | `bin/fge tape publish --reindex --repo <owner/name>`（一覧に無い過去の公開は `--seed-from debug/tape/published.jsonl` で埋める。古い置き方で根に置いたテープは docs フォルダの下へ移る） |
