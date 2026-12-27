// App — ゲームを「宣言」で組み立てて走らせるランナー。ゲーム側は初期 World にシステムと
// 絵と音を繋いで launch を呼ぶだけで、ウィンドウ・時計・入力・描画・ループはすべてここが引き受ける。
// 外の世界に触れる処理（effect）をこのモジュールが独占するので、ゲームのシステムは
// (Frame, w) -> w の純粋関数として書ける（毎フレームの入力と dt は Frame に埋め込んで渡す）。
//
// 更新系（addSystem）が World を進め、描画（withView）は進んだ後の World を読むだけで
// 変えない — 1 フレームは必ずこの順（1 周の全手順は App.Internal.Runner.loop の doc を見る）。

pub mod App {

    /// ゲーム 1 本の宣言。make で作り、addSystem / withView などのビルダーで部品を繋いで launch へ渡す。
    /// 中身は Rec。record のままにしないのは、record の型が App を受ける全部の def とゲームのビルダーの列で
    /// 展開され、型検査が重くなるため（docs/flix-conventions.md）。Rec の欄も役目ごとの束（App.Internal.RecFields）に包んである。
    pub enum App[w: Type, ef: Eff](Rec[w, ef])

    /// App の中身。ゲームからは読まない（ビルダーで組む）。エンジンの中の口（Flow・RemoteDebug など）が読む。
    pub def rec(app: App[w, ef]): Rec[w, ef] = match app { case App.App(r) => r }
    /// app の音の混ぜ方（withMixer で決めた物。無ければ None）。
    pub def mixerOf(app: App[w, ef]): Option[w -> AudioMixer.Mixer \ ef] = App.Internal.RecFields.mixerOf(rec(app))
    /// app が withFonts で宣言したフォントの名前（宣言の順）。
    pub def fontsOf(app: App[w, ef]): List[String] = rec(app)#fonts

    // ── システムが受け取る 1 フレームぶんの外界 ──

    /// このフレームの入力と時計のスナップショット。キーの生読みはランナーが済ませてあるので、
    /// システムは down（押されている）と justPressed（この瞬間押された）を値として引くだけ。
    pub type alias Frame = {
        down = Set[GameEngine.Key],        // いま押されているキー
        justPressed = Set[GameEngine.Key], // このフレームで新しく押されたキー（エッジ）
        dt = Float64,                      // 前フレームからの経過秒（エンジンがクランプ済み。
                                           // withFixedStep 使用時はサブステップ中ずっと固定値）
        viewport = Vec2.Vec2,              // design 解像度の幅・高さ（project.json の designWidth/Height）
        cursor = Vec2.Vec2,                // マウス位置（design 座標。バックエンドがウィンドウ座標→design に変換済み）
        mouseDown = Bool,                  // 左ボタンがいま押されているか
        mouseClicked = Bool,               // 左ボタンがこのフレームで新しく押されたか（エッジ）
        mouseButtons = Set[GameEngine.MouseButton],        // いま押されているボタン（左・右・中。左は mouseDown と同じ）
        mouseClickedButtons = Set[GameEngine.MouseButton], // このフレームで新しく押されたボタン（エッジ。左は mouseClicked と同じ）
        uiUnderCursor = List[Ui.Key],      // withUi の画面で cursor の下にある鍵つきの部品（手前から奥へ）。押せる部品・
                                           // blockPointer・modal に当たった所で切る。Pointer が startKey / overKey に使う
        mouseMoved = Bool,                 // このフレームでマウスが動いたか（前フレームとの座標比較）
        wheel = Float64,                   // このフレームのホイール量（上が正・下が負。無ければ 0。
                                           // ランナーが毎フレーム consumeScrollDelta を読み切るので、
                                           // ゲーム側が直接 consume すると常に 0 が返る — 必ずここから読む）
        realNow = Clock.Time[Clock.Real],  // 実時間の今（起動からの秒。ポーズメニューの点滅・背景の雨のように
                                           // 遊びの時計が止まっても動く物が読む。App が advanceFrame で置く —
                                           // ゲームは実時間の時計を持たないので、止める・2 度進めるができない）
        padTouched = Bool,                 // ゲームパッドのどこかにいま触っているか（案内のキーの絵をパッドの物へ替える判断に。
                                           // パッドの入力そのものはキーへ読み替えて down / justPressed に入っている。
                                           // 読み替えの表は GamepadMap.table）
        padKind = GamepadMap.PadKind,      // つないだパッドの機種（Generic = Xbox 配置の一般・Steam = Steam Input を通した物・
                                           // Unknown = つないでいない）。案内に出すボタンの絵を機種で替える判断に
        leftStick = Vec2.Vec2,             // 左スティックの倒した向きと強さ（長さ 0..1・右が +x・上が +y。画面の座標と違い上が正）。遊び（デッドゾーン）は
                                           // 外した値で、つないでいない時は (0, 0)。上下左右のキーへの読み替えも今までどおり残る。1 台目のパッドだけ。
                                           // 小数 4 桁に丸めてある（実機と再生で同じ値になる）
        rightStick = Vec2.Vec2,            // 右スティック。leftStick と同じ決まり
        mouseDelta = Vec2.Vec2,            // 前のフレームからマウスが動いた量（design px・小数・右と下が正）。withMouseCapture で
                                           // キャプチャしている間も窓の端で止まらずに出る（一人称の視点はこれで回す。cursor の差で回さない）。
                                           // キャプチャを切り替えた拍・フォーカスが戻った拍は 0
        windowFocused = Bool,              // 窓にフォーカスがあるか（外れている間にキャプチャの宣言を出し続けても OS はキャプチャしない）
        sizeClass = Display.SizeClass,     // 端末の区分（Small = スマホ・Medium = タブレット・Large = PC とデスクトップ版）。起動の時に決まり、
                                           // 遊んでいる間は変わらない。View で並べ方を替えたら、当たりを取る所もこれで同じ並べ方を引く。
                                           // WhyNot: 画面の大きさ・倍率・最後の pointer をここに置かない — 窓の大きさや入力で
                                           // 同じ遊びの中でも変わり、World に入ると録って再生した結果が食い違う（View は ViewCtx#display で読む）。
                                           // ブラウザ版で遊んだ記録は Flow に載らない（録る・流すはデスクトップだけ・いつも Large）
        wallTimeMillis = Int64,            // 現在の時刻（UTC エポックミリ秒。セーブの日時表示用。テスト・ヘッドレス・再生では 0）
        diagnostics = Option[FrameDiagnostics.Diagnostics] // 前のフレームを描いた診断（CPU・GPU の時間・3D の数）。withDiagnostics の
                                           // 間だけ Some（F8 で止めていた拍の後は止める前の値）。画面に出すなら View・HUD で ViewCtx#diagnostics から。
                                           // 系で読んで World を変えない（遊んだ記録に残らず、再生では None。lint-forbid の frame-diagnostics-in-system）
    }

    /// key がいま押されているか（押しっぱなしも true）。移動などの連続入力に。
    pub def isDown(key: GameEngine.Key, frame: Frame): Bool =
        Set.memberOf(key, frame#down)

    /// key がこのフレームで新しく押されたか（押しっぱなしは false）。決定・発射などの単発入力に。
    pub def justPressed(key: GameEngine.Key, frame: Frame): Bool =
        Set.memberOf(key, frame#justPressed)

    /// 負方向・正方向のキーの押し下げを -1 / 0 / +1 にまとめる（両押しは打ち消して 0）。
    /// 左右移動などの軸入力に。同型のキー 2 つは順序を取り違えやすいので名前で渡す。
    pub def axis(negative: {negative = GameEngine.Key},
                 positive: {positive = GameEngine.Key}, frame: Frame): Float64 =
        (if (isDown(positive#positive, frame)) 1.0 else 0.0) -
        (if (isDown(negative#negative, frame)) 1.0 else 0.0)

    // ── App: 宣言の入れ物 ──

    /// view / hudView が受け取る「この 1 フレームの見え方」。atlas は文字描画用の既定フォント、
    /// visible は camera を通して画面に見えている world の矩形（camera なしなら design 全体。
    /// 背景タイルの敷き詰めなど「見える分だけ組む」計算はここから出す — ゲームが画面サイズを
    /// World に持ち込む必要はない。この範囲を敷き詰めに使うなら Scatter（field / strip）が
    /// セル走査と決定的乱数を持っている）。HUD（画面固定）には常に design 全体が渡る。
    /// fontOf は名前でフォントを引く関数（project.json の fonts[].name）。withFonts で宣言した
    /// 名前だけ引ける — 知らない名前は既定フォントへ落とす（fail-open）。話し手ごとに字を変える
    /// ようなゲームは、名前を直に書かず「自分の enum → 名前」の関数を 1 つ置いて fontOf に
    /// 渡すと、字の増減が 1 か所で済む。
    /// warnOnce は、毎フレーム通る組み立て（SortingLayer.compose など）が既定値で続けたことを知らせる口。
    /// 同じ文面は 1 回だけ出る（実機は App がゲームの間ずっと 1 つの集合で覚える。描き出しはゲームが
    /// 差し替えて、集まった文面で止める）。文面は docs/error-handling.md の決まり 3 の定型にそろえる。
    /// diagnostics は前のフレームを描いた診断（CPU・GPU の時間・3D の数）。実機で withDiagnostics を宣言した間だけ Some で、
    /// 画面なしの描き出し（viewCtxOf / viewCtxOfFonts）と pickCtx では None。F3 の行は FrameDiagnostics.summaryLines(d) を
    /// ゲームの字の部品で描く。View の中で読むだけなので、遊んだ記録と再生は食い違わない。
    /// display は今の画面の情報（大きさ・倍率・最後の pointer・端末の区分）。小さい画面（sizeClass が Small）だけ字とボタンを
    /// 大きくする・指の時だけ案内を「タップ」にする、のように使う。当たりの並べ方を替えるなら、入力の側は Frame#sizeClass で
    /// 同じ並べ方を引く。画面なしの描き出しと pickCtx では Display.desktop(design)（Large・Mouse）で、小さい画面を描き出すなら
    /// `{ display = { sizeClass = Display.SizeClass.Small | ctx#display } | ctx }` で差し替える。preload3d は先に作る集まりの進み具合（前のコマの値。暗転は engine が出すので View は読まなくてよい）。最初のコマと key が替わったコマは 0 / 1・描き出しと pickCtx は Scene3d.noPreload()。fixedAlpha は系の固定刻み（withFixedStep・実時間）の端数 ÷ 刻み、physicsAlpha は物理の刻み（addPhysics2d・遊びの時計）の端数 ÷ 刻み（どちらも 0〜1・無ければ 0・描き出しと pickCtx は 0）で、前の刻みと今の刻みの間をなめらかにつなぐ（主役とカメラは fixedAlpha・物理の体は physicsAlpha で PhysicsWorld2d.interpolatedPoseOf）。
    // WhyNot: 進み具合を Frame に置かない — 描き手の実時間で決まる値で、系が読むと遊んだ記録と再生（済んでいる）で World が食い違う。
    pub type alias ViewCtx = { atlas = FontAtlas, fontOf = String -> FontAtlas, visible = Rect2.Rect2,
                               warnOnce = WarnSink.WarnSink, diagnostics = Option[FrameDiagnostics.Diagnostics],
                               display = Display.Display, preload3d = Scene3d.PreloadProgress, fixedAlpha = Float64, physicsAlpha = Float64 }

    /// ヘッドレス描き出しから view を呼ぶときの ViewCtx。画面全体が見えている扱いにする。
    /// フォント 1 本だけの版 — どの名前で引いても同じ本が返る。
    pub def viewCtxOf(atlas: FontAtlas, design: Vec2.Vec2): ViewCtx = viewCtxOfFonts(atlas, _ -> atlas, design)

    /// viewCtxOf の複数フォント版。fontOf には実機と同じ名前で引ける関数を渡す
    /// （HeadlessFont.buildAtlas に実機と同じ name を渡して組んだ本を返す関数）。
    /// 名前が実機と食い違うと、描き出した絵だけ別の字になる。
    /// warnOnce は覚えずに毎回 1 行出す（描き出しで止めたいゲームは `{ warnOnce = WarnSink.collecting(buffer) | ctx }` で差し替える）。
    pub def viewCtxOfFonts(atlas: FontAtlas, fontOf: String -> FontAtlas, design: Vec2.Vec2): ViewCtx =
        { atlas = atlas, fontOf = fontOf,
          visible = { position = { x = 0.0, y = 0.0 }, size = design },
          warnOnce = WarnSink.printing(), diagnostics = None, display = Display.desktop(design), preload3d = Scene3d.noPreload(), fixedAlpha = 0.0, physicsAlpha = 0.0 }

    /// 入力の側（update・テスト）で、押せる物の当たりを出すために View の木を組むときの ViewCtx
    /// （`SortingLayer.pickFrom(点, <ゲーム>の View の layers(App.pickCtx(design), w))`）。字の形を持たないフォントで、
    /// 知らせは黙る（同じ木を描く compose の側で出る）。当たりの矩形は字の幅から作らない —— この ctx では幅が 0 になる。
    pub def pickCtx(design: Vec2.Vec2): ViewCtx =
        let blank = { textureName = "", fontSize = 1.0, textureSize = 1.0, ascent = 0.0, descent = 0.0,
                      lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() };
        { atlas = blank, fontOf = _ -> blank,
          visible = { position = { x = 0.0, y = 0.0 }, size = design },
          warnOnce = WarnSink.quiet(), diagnostics = None, display = Display.desktop(design), preload3d = Scene3d.noPreload(), fixedAlpha = 0.0, physicsAlpha = 0.0 }

    /// 生成したドット絵アトラス 1 枚ぶんの受け渡し。
    /// texture = 絵を引くときの名前、key = その画素の中身を決める全入力を 1 文字列にまとめた物
    /// （同じ key の間は GPU へ上げ直さない）、baked = PxSpriteAtlas.bake の生成結果。
    pub type alias AtlasUpload = { texture = String, key = String, baked = PxSpriteAtlas.Baked }

    /// コードで作った絵 1 枚の受け渡し。
    /// name = 絵を引くときの名前（project.json の textures の名前と重ねない）、key = その画素の中身を決める全入力を
    /// 1 文字列にまとめた物（同じ key の間は GPU へ上げ直さない・headless の描き出しの cache の鍵にも入る）、image = 画素。
    pub type alias GeneratedTexture = { name = String, key = String, image = ImageData.ImageData }

    /// App の中身（欄の意味は右の // コメント・束の中の欄は App.Internal.RecFields の *Fields）。ゲームからは読まず、ビルダー（addSystem / withView など）で組む。
    /// w はゲームが持ち込む World の型、ef はシステム・絵・音・終了判定が帯びる効果（外の世界に触れる処理）の行
    /// （純粋なゲームは ef = {}）。
    pub type alias Rec[w: Type, ef: Eff] = {
        // 既定フォント以外に使うフォントの名前（project.json の fonts[].name）。ここに宣言した
        // 名前だけが ViewCtx#fontOf で引ける。withFonts で足す。
        fonts = List[String],
        debug = Bool,                                              // デバッグ機能（F8 の時間停止・注釈・巻き戻し）を有効にするか
        // 次のコマの World を別のスレッドで進めながら、1 つ前の World を描くか（withPipelinedRendering）。
        pipelinedRendering = Bool,
        // 描く側の診断を集めて Frame#diagnostics へ渡すか（withDiagnostics）。
        diagnostics = Bool,
        sim = App.Internal.RecFields.SimOf[w, ef],
        look = App.Internal.RecFields.LookOf[w, ef],
        sound = App.Internal.RecFields.SoundOf[w, ef],
        tools = App.Internal.RecFields.ToolsOf[w, ef],
        loading = App.Internal.RecFields.LoadingOf[w],
        window = App.Internal.RecFields.WindowDeclOf[w],
        scenes = App.Internal.RecFields.ScenesOf[w]
    }

    /// 初期 World だけを持つ空の App。絵はまだ無い（withView で繋ぐまで何も描かない）。
    /// 初期値を画面サイズから組みたいゲームは makeFromDesign を使う。
    pub def make(init: w): App[w, ef] =
        makeFromDesign(_ -> checked_ecast(init))

    /// 初期 World を design 解像度（project.json の designWidth/Height）から組む入口。
    /// ライブエディタのタイムラインへ流すイベント種別（プラグインは Custom で任意拡張可）。
    pub enum LiveEventCategory with Eq, ToString {
        case Audio
        case Dialogue
        case Gameplay
        case Custom(String)
    }

    /// ライブイベント 1 件。id は英数・_・- のみ（GET /state ヘッダ互換）、label は任意の日本語表示文字列。
    pub type alias LiveEvent = {
        category = LiveEventCategory,
        id = String,
        label = String
    }

    /// launch が画面サイズを読んで f へ渡すので、ゲーム側はエンジン API に触れない。
    pub def makeFromDesign(f: Vec2.Vec2 -> w \ ef): App[w, ef] =
        // 既定の hook は純粋だが、フィールド型は効果多相 ef。Pure は任意の ef に安全に広げられるので
        // 本体を checked_ecast で ef へ widen して型を合わせる（呼び出し側が ef を絞る）。
        App.App({ fonts = Nil, debug = false, pipelinedRendering = false, diagnostics = false,
          sim = App.Internal.RecFields.SimOf.SimOf({ init = f, startupSystems = Nil,
              updateSystems = App.Internal.RecFields.SystemsOf.SystemsOf(Nil), reload = None, watch = Nil, reloadPaths = Some(Nil),
              quit = App.Internal.RecFields.QuitFn.QuitFn((frame, _world) -> checked_ecast(justPressed(GameEngine.Key.Escape, frame))),
              closeRequest = None, fixedStep = None, physics = None, clocks = Nil, summaryMask = w -> w }),
          look = App.Internal.RecFields.LookOf.LookOf({ view = None, passes = _ -> checked_ecast(Render.passPlan(Nil)),
              postStack = None, screenClear = Color.rgb(0.0, 0.0, 0.0), camera = None, zoom = None, cameraBounds = None,
              parallaxLayers = Nil, hudView = None, ui = None, uiTheme = None, letterboxView = None, staticLayers = None,
              preload3d = None, autoPreload3d = AutoPreload3d.Cover, tileLayers = None, spriteAtlases = _ -> Nil, generatedTextures = _ -> Nil, pixelSnap = _ -> 0.0 }),
          sound = App.Internal.RecFields.SoundOf.SoundOf({ audio = _worlds -> checked_ecast(Nil), sustained = _world -> checked_ecast(Nil), mixer = None }),
          tools = App.Internal.RecFields.ToolsOf.ToolsOf({ worldDump = None, annotationContext = None, dialogueZ = Nil, statusLine = None,
              statusFields = App.Internal.RecFields.StatusFieldsOf.StatusFieldsOf(Nil),
              liveEvents = App.Internal.RecFields.LiveEventsOf.LiveEventsOf(Nil),
              remoteRender = None, shot = None, remoteHandlers = Nil, fingerprint = None, touchPresetOf = None }),
          loading = App.Internal.RecFields.LoadingOf.LoadingOf({ backgroundSteps = Nil, decodeBudget = _ -> LoadProgress.DecodeBudget.Idle(4.0),
              loadWaitView = None, loadingIndicator = LoadingIndicator.Default,
              loadGate = None, loadWaitCancelKeys = None }),
          window = App.Internal.RecFields.WindowDeclOf.WindowDeclOf({ cursor = None, fullscreen = None, mouseCapture = None, touchDrag = None, thumbnailCapture = None }),
          scenes = App.Internal.RecFields.ScenesOf.ScenesOf({ outputs = Nil, starts = Nil, shots = Nil,
              flow = App.Internal.RecFields.FlowOf.FlowOf(Flow.emptyTable()) }) })

    /// 起動時に 1 回だけ走るシステムを末尾へ繋ぐ（追加順に適用される）。
    pub def addStartup(sys: w -> w \ ef, app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App(App.Internal.RecFields.mapSim(g -> { startupSystems = List.append(App.Internal.RecFields.simOf(r)#startupSystems, sys :: Nil) | g }, r))

    /// 毎フレーム走るシステムを末尾へ繋ぐ（追加順に適用される）。
    pub def addSystem(sys: (Frame, w) -> w \ ef, app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App(App.Internal.RecFields.mapSim(g -> { updateSystems = App.Internal.RecFields.SystemsOf.SystemsOf(List.append(App.Internal.RecFields.updateSystemsOf(r), sys :: Nil)) | g }, r))

    /// key が押された瞬間に World を作り直すホットリロードを繋ぐ（ファイル読みの副作用つき）。
    /// 遊びながら設定ファイルを編集し、キー一発で効きを変える用途に。
    pub def reloadOn(key: GameEngine.Key, f: w -> w \ {Fs.FileRead}, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSim(g -> { reload = Some((key, f)), reloadPaths = None | g }, rec(app)))

    /// path の保存（更新時刻の変化）を検知して World を作り直すホットリロードを繋ぐ。
    /// reloadOn と同型の関数を渡せるので、F1 と保存検知に同じ関数を繋げる。
    /// 監視は withDebug 有効時のみ・約 0.5 秒間隔。読めない・壊れたときの扱いは f の責務
    /// （今の World をそのまま返す fail-open を推奨）。
    /// 同じパスを複数回登録すると、保存のたびに登録順で全部発火する。
    pub def watchFile(path: String, f: w -> w \ {Fs.FileRead}, app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App(App.Internal.RecFields.mapSim(g -> { watch = List.append(App.Internal.RecFields.simOf(r)#watch, (path, f) :: Nil),
                  reloadPaths = Option.map(paths -> List.append(paths, path :: Nil), App.Internal.RecFields.simOf(r)#reloadPaths) | g }, r))

    /// World を絵（(置き場所, 見せたい物) の列）へ投影する関数を繋ぐ。
    /// 第 1 引数の ViewCtx から既定フォント（atlas）と見えている world 矩形（visible）が取れる。
    pub def withView(v: (ViewCtx, w) -> List[Render.PlacedItem] \ ef,
                     app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { view = Some(App.Internal.RecFields.ViewFn.ViewFn(v)) | g }, rec(app)))

    /// 画面の UI（世界の絵と hudView の上）: view は部品の木、押された msg は update へ。使ったキーとクリックは系と終了の判定へ渡らない（modal 中は UI のキー全部）。
    pub def withUi(v: { view = w -> Ui.Node[msg] \ ef, update = (msg, w) -> w \ ef }, app: App[w, ef]): App[w, ef] =
        let r = rec(app); let next = App.App(App.Internal.RecFields.mapLook(g -> { ui = Some(UiHost.make(v#view, v#update)) | g }, r));
        if (Option.isEmpty(App.Internal.RecFields.lookOf(r)#ui)) next
        else Log.fellBackThen("ui", "withUi の 2 回目", "後に書いた画面だけ", "画面は 1 つ。画面ごとの Msg は Ui.map でまとめる", next)
    /// withUi の画面のテーマ。無ければ開発用の見た目（UiTheme.development）。
    pub def withUiTheme(f: w -> UiTheme.Theme \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { uiTheme = Some(f) | g }, rec(app)))

    /// 本編より先にレンダーターゲット（描いた結果を読み返せる描き込み先）へ描く計画（Render.PassPlan）を World から導く関数を繋ぐ。
    /// 1 枚は Render.Pass（名前・クリア指定・絵の列）で、名前がそのままテクスチャ名になる — view からは Render.sprite(名前, z) で貼れる。
    /// 光マップ・画面を素材にする演出・残像（clear = RenderTarget.LoadOp.Keep）に使う。倍率は計画の targets（RenderTarget.Descriptor）。
    /// 描き出しは同じ PassPlan を Render.passSpecsOf に渡す。Pass の中の読みは Render.resolvePassReads の決まりに従う。
    /// 画面全体の後がけ（トーンマップ・ブルーム・奥行きのぼかし）は withPostStack（この計画の後ろに足される）。
    pub def withPassPlan(f: w -> Render.PassPlan \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { passes = f | g }, rec(app)))

    /// 画面全体の後がけ（PostStack: 奥行きのぼかし・ブルーム・色の仕上げ・ビネット・露出・トーンマップ・FXAA）を繋ぐ。
    /// 掛けるのは View（と視差レイヤ）が返す絵の全部で、HUD（withHudView）とデバッグの重ねには掛けない — 掛けたくない UI は HUD に置く。
    /// withTileLayers・withStaticLayer の層は描き手が画面へ直に描き、後がけの面（全画面・不透明・z 0）より奥の層は隠れ、手前の層は後がけ無しで出る（後がけを掛けるなら View の絵にする）。
    /// Pass は withPassPlan の計画の後ろに足される（名前は ps_ で始まる）。View が描かない所の色は PostStack.withBackground（既定は project.json の clearColor）。
    /// f が毎コマ新しい Stack を作ると、手順（Pass の並びと Spec）も毎コマ組み直す。毎コマ動かす数がある時は withPostStackParams を使う。
    pub def withPostStack(f: w -> PostStack.Stack \ ef, app: App[w, ef]): App[w, ef] =
        withPostStackParams(f, _ -> PostStack.noParams(), app)

    /// ポストエフェクトの標準設定。stackOf は読み込み時に作った Stack を返し、paramsOf は毎フレーム変わる値だけを渡す。
    pub def withPostStackParams(stackOf: w -> PostStack.Stack \ ef, paramsOf: w -> PostStack.PostParams \ ef, app: App[w, ef]): App[w, ef] =
        withPostStackParamsFor((_, w) -> stackOf(w), paramsOf, app)
    /// withPostStackParams の Display.SizeClass 受け取り版（各 SizeClass の Stack 参照はゲーム側で事前構築して持ち回す）。
    pub def withPostStackParamsFor(stackOf: (Display.SizeClass, w) -> PostStack.Stack \ ef, paramsOf: w -> PostStack.PostParams \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { postStack = Some(App.Internal.RecFields.PostStackFn.PostStackFn(input -> App.Internal.Paint.applyPostStackParamsFor(stackOf, paramsOf, input))) | g }, rec(app)))

    /// 画面の地の色（後がけの場面の Pass を消す色の既定）。実機は起動で project.json の clearColor を入れる。描き出しは ProjectLoader の clearColor を渡す。
    pub def withScreenClear(c: Color, app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLook(g -> { screenClear = c | g }, rec(app)))

    /// 既定フォント以外に使うフォントの名前を宣言する（project.json の fonts[].name と同じ字）。
    /// ここで宣言した名前だけが view の ViewCtx#fontOf で引ける（宣言していない名前は既定
    /// フォントが返る）。話し手ごとに字を変えるようなゲームで使う。
    /// project.json に無い名前を宣言すると起動時に落ちる — 綴りは fonts[] と揃えること。
    pub def withFonts(names: List[String], app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App({ fonts = List.append(r#fonts, names) | r })

    /// ゲーム 1 本の標準形を 1 つのレコードで宣言する入口（初学者向け）。
    /// update は「1 本の合成関数」で渡す決まり: 複数の手続きをゲーム側で
    /// `\f w -> w |> step(f) |> interact(f)` のように中で繋いで 1 個にしてから渡す
    /// （繋ぎが Main に見えて教育的。App.game 側は複数システムを受け取らない）。
    /// reloads の各要素は watchFile 1 本に展開される。内部では
    /// make(init) |> addSystem(update) |> watchFile(各 reload) |> withView(view) に展開されるだけ。
    /// 戻り値は App なので、reloadOn（F1 リロード）・onRenderRequest（走行中の描き出し）・withDebug
    /// などの高度な口は、この後ろに従来どおり pipe で足せる。
    /// この入口が担うのは「最も普通の 1 本道」だけ — 音（withAudio）や HUD（withHudView）や
    /// quit の差し替え・複数システムの明示的な列挙が要る高度なゲームは、make から始める
    /// 従来のビルダー（addSystem / withView / …）へ降りる。
    pub def game(spec: { init = w,
                         update = (Frame, w) -> w \ ef,
                         view = (ViewCtx, w) -> List[Render.PlacedItem] \ ef,
                         reloads = List[(String, w -> w \ {Fs.FileRead})] }): App[w, ef] =
        make(spec#init)
            |> addSystem(spec#update)
            |> (app -> List.foldLeft((acc, entry) -> {
                let (path, f) = entry;
                watchFile(path, f, acc)
            }, app, spec#reloads))
            |> withView(spec#view)

    /// カメラを何 px の升目に吸着させるかを World から読む（ドット絵のゲームは 1.0・0 で切る）。
    /// 吸着させないと、主人公が半端な位置に来るたび画面全体が半画素ずれて、
    /// せっかく升目に載せた絵の輪郭がにじむ。
    ///
    /// World から読むのは、絵の側（Render.snapped）が毎フレーム同じ値を読むため —
    /// 起動時に 1 度だけ決めると、Doc を保存したときに絵だけ吸着が変わってカメラが取り残され、
    /// かえって絵がずれる。
    pub def withPixelSnap(f: w -> Float64, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { pixelSnap = f | g }, rec(app)))

    /// ドット絵のアトラス（PxSpriteAtlas.bake の生成結果）を、名前付きテクスチャとして
    /// 使えるようにする。これを繋いだうえで PxSprite.drawQuad を使うと、1 体が画素ごとの
    /// 矩形の列ではなく 1 枚のクアッドになる — 草や作物のように画面に何百と出る絵で効く。
    /// key はその画素の中身を決める全入力（色票・世代番号など）を 1 文字列にまとめた物。
    /// 同じ key の間は何も起きないので、毎フレーム呼ばれる前提でよい。
    /// 生成する仕事（bake）は World 側で 1 度だけ済ませ、ここには生成結果を渡すこと。
    pub def withSpriteAtlases(f: w -> List[AtlasUpload], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { spriteAtlases = f | g }, rec(app)))

    /// コードで作った画素を、名前付きテクスチャとして使えるようにする（地形のむら・ミニマップ・マスクなど）。
    /// withSpriteAtlases と同じ一覧に載り、同じ寿命を持つ:
    /// - 毎コマ f を評価し、key が前のコマと同じ絵は GPU へ上げ直さない。
    /// - 前のコマの一覧にあって今のコマに無い名前は GPU から捨てる（この 2 つの口で載せた名前だけ。project.json の textures の絵と
    ///   Platform.GpuResources.ensureTexture を直に呼んだ絵には触らない）。捨てた名前を同じコマでまだ描くと、絵が無い時と同じ扱いになる。
    /// - 画面ごとに一覧から外れる絵は、外れるたびに上げ直しになる。残したい絵は一覧に載せ続けること。
    /// - ポーズ中・読み込み中も f は毎コマ評価される。
    /// 画素は World か Resources に作り置きし、f は一覧を返すだけにすること（毎コマ塗らない）。key が 30 コマ続けて変わると警告する。
    /// 画面なしの描き出し（HeadlessRender）には App.generatedOfAtlases と App.buildFrame の generated で同じ一覧を渡せる。
    pub def withGeneratedTextures(f: w -> List[GeneratedTexture], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { generatedTextures = f | g }, rec(app)))

    /// withSpriteAtlases に渡す一覧を、withGeneratedTextures と同じ作った絵の形にする（画面なしの描き出しが同じ一覧を RenderConfig へ載せる時に使う）。
    pub def generatedOfAtlases(uploads: List[AtlasUpload]): List[GeneratedTexture] =
        uploads |> List.map(a -> { name = a#texture, key = a#key, image = PxSpriteAtlas.toImage(a#baked) })

    /// world の 1 コマで GPU に置く、作った絵の一覧（withSpriteAtlases の絵 + withGeneratedTextures の絵。同じ名前は後の方）。
    /// 画面なしの描き出しが実機と同じ絵を得る口で、空の画素の絵は含めない。
    def generatedTexturesOf(app: App[w, ef], world: w): List[GeneratedTexture] =
        App.Internal.Paint.generatedTexturesIn(rec(app), world)

    /// 「1 度だけ GPU に生成して使い回す静的な絵」を 1 層で宣言する（id が "" の withStaticLayers と同じ）。key は静的な中身を決める全入力を
    /// 1 文字列にまとめたキャッシュキー（フロア id・テーマ・作り直しの世代番号など）で、変わったときだけエンジンが作り直す。
    /// build はワールド座標の静的 PlacedItem を組む純粋関数（camera はエンジンが uniform で当てる）。多角形（Poly と飾りの無い箱）だけが生成の対象。
    /// 毎フレーム変わる物（炎・パーティクル・プレイヤー）は withView 側に残す。地図の一部だけが変わるゲームは withStaticLayers で区画に分ける。
    pub def withStaticLayer(key: w -> GameEngine.StaticKey, build: w -> List[Render.PlacedItem], app: App[w, ef]): App[w, ef] =
        withStaticLayers(world -> { id = "", key = key(world), items = () -> build(world) } :: Nil, app)

    /// 静的層 1 つの宣言。id = 層の名前（区画の座標など・GPU バッファは id ごとに 1 本）・key = その層の中身を決める入力のキャッシュキー・
    /// items = ワールド座標の静的 PlacedItem を組むサンク（作り直しの時だけ呼ぶ）。
    pub type alias StaticLayerSpec = { id = String, key = GameEngine.StaticKey, items = Unit -> List[Render.PlacedItem] }

    /// 静的な絵を id の付いた層の並びで宣言する。key が前のコマと違う層だけを作り直し、前のコマにあって今のコマに無い id のバッファは捨てる。
    /// f は毎フレーム呼ばれるので key は World に持った区画ごとの世代番号などから安く作る。並びの順が同じ z の中の重なり順（前の層が奥）。
    /// 同じ id を 2 度並べると知らせ、2 つ目からは別の層として持つ。withStaticLayer と両方を呼ぶと後の方だけが残る。区画の大きさは docs/performance.md。
    pub def withStaticLayers(f: w -> List[StaticLayerSpec], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { staticLayers = Some(f) | g }, rec(app)))

    /// 遊びの途中で初めて出る物を GPU へ先に上げる宣言（初めて出るコマの mipmap 作りとプログラムの組み立てを、起動と読み直しの 1 コマへまとめる）。key は毎コマ読む、中身を決める全入力の字。
    /// instances（置く場所は何でもよい・骨つきは姿勢を付けると骨つきの版も組む）と textures（材質が "tex3d:" の名前で読む絵）は key が変わった時と Doc の読み直しの時だけ読む。上げた物は置き場の上限で捨てられにくい。
    /// variants = 足して組むシェーダーの変種（`Scene3d.preloadVariantOf(場面)`）。groups と scenes = 先に作る動かない物の集まりと場面（View に出た集まりは書かなくても engine が先に作る。遊ぶ最中に初めて見せる階を起動の暗転にまとめる時だけ書く・docs/scene3d.md）。
    /// 描き手が GPU の 3D を持たない時と view = None のゲームでは効かない。`{ textures = .., variants = .. | App.preload3d(key, instances) }` の形で書く。
    pub def withPreload3d(plan: Preload3d[w], app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLook(g -> { preload3d = Some(App.Internal.RecFields.Preload3dOf.Preload3dOf(plan)) | g }, rec(app)))

    /// withPreload3d の宣言（欄の意味は withPreload3d の doc）。preload3d は textures と variants を空にして作る。
    pub type alias Preload3d[w] = { key = w -> GameEngine.StaticKey, instances = w -> List[Scene3d.Instance3d], textures = w -> List[Texture3d.Texture3d], variants = w -> List[Scene3d.PreloadVariant], groups = w -> List[Scene3d.StaticGroup], scenes = w -> List[Scene3d.Scene3dCmd] }
    pub def preload3d(key: w -> GameEngine.StaticKey, instances: w -> List[Scene3d.Instance3d]): Preload3d[w] = { key = key, instances = instances, textures = _ -> Nil, variants = _ -> Nil, groups = _ -> Nil, scenes = _ -> Nil }

    /// View に初めて出た staticGroup（名前で見る）を engine が先に作る間の見せ方（withAutoPreload3d で替える）。Cover = 作り終えるまで場面から外して design 全体を黒で覆う（既定）・
    /// PopIn = 外すだけ（作り終えたコマで現れる。区画を順に載せる場面向け）・Off = 先に作らず描いたコマで作る。withPreload3d の groups も一度済むまで同じ扱い（docs/scene3d.md）。
    pub enum AutoPreload3d with Eq { case Cover, PopIn, Off }
    pub def withAutoPreload3d(mode: AutoPreload3d, app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLook(g -> { autoPreload3d = mode | g }, rec(app)))

    /// タイルの層（床・壁 1 行目など、格子に敷く静的な絵）を宣言する。エンジンが Spec ごとに
    /// 1 度だけ GPU に生成し、以後は毎フレーム 1 draw call で敷く（数百〜千マスでも軽い）。
    /// Spec の tiles はサンク — 毎フレーム呼ばれるのは宣言（key の比較）だけで、
    /// 中身のリスト構築は key が変わった作り直しの時にしか走らない。
    /// key が変わったとき、または watchFile / reloadOn の読み直しが起きたときに作り直す —
    /// key は素のまま（マップ id 等）でよく、Doc の世代番号を key へ混ぜ込む必要はない。
    /// key は頻繁に転がってもよい（照明・カメラのバケツを混ぜた地形など）— GPU バッファは
    /// 層のスロット（リストの並び順）に 1 本で、作り直しは同じ VAO への入れ直しになる。
    /// そのぶん層は毎フレーム同じ並び・同じ本数で宣言すること（スロットがずれると無駄に作り直しが起きる）。
    /// f は純粋関数に限る — 理由は withStaticLayer と同じ（renderCommands の op を
    /// 効果多相にしないため）。camera は動的な絵と同じ値でエンジンが掛ける。
    /// zIndex は動的な絵と同じ z 空間で解釈される — キャラより大きい zIndex を与えれば、
    /// キャラを隠す屋根・庇もタイル層で置ける（同じ zIndex ならタイル層が奥）。CPU 投影
    /// （TileScene.toItems・F8 の凍結画面・ヘッドレス描き出し）は zIndex をそのまま動的アイテムに
    /// 載せるので、GPU と CPU で重なりの解釈は一致する。タイルのコマ替えアニメは持てない —
    /// 水面・旗のように動く絵は動的側かシェーダー面で描く。view = None のゲームでは効かない。
    pub def withTileLayers(f: w -> List[TileLayerSpec], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { tileLayers = Some(f) | g }, rec(app)))

    /// World から「画面中央に映したい world 座標」を導く関数を繋ぐ。view は world 座標のまま
    /// 書けばよく、画面へのずらしは App が引き受ける（F8 の凍結画面やリモートの注釈にも同じ
    /// カメラが効く）。追従やシェイクはゲーム側システムで World に持たせ、ここでは読むだけにする。
    pub def withCamera(f: w -> Vec2.Vec2 \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { camera = Some(f) | g }, rec(app)))

    /// World から寄り引き倍率（大きいほど寄る）を導く関数を繋ぐ。絵のずらしと大きさの
    /// 伸縮は App が引き受ける。ズームの補間（なめらかな寄り引き）はゲーム側システムで
    /// World に持たせ、ここでは読むだけにする（withCamera の追従と同じ分担）。
    /// withCamera を繋がずにこれだけ繋ぐと、画面中央（design/2 の world 点）を軸に寄り引きする。
    /// 範囲外の倍率（0 以下・NaN・Infinity）は CameraRig.safeZoom が minZoom〜maxZoom へ
    /// 丸めるので画面は壊れない。
    pub def withZoom(f: w -> Float64 \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { zoom = Some(f) | g }, rec(app)))

    /// camera が映してよい world の矩形（レベルの端）を導く関数を繋ぐ。見えている範囲
    /// （design/zoom）がこの矩形の外に出ないよう center を収める — 端の外の虚空が映らない。
    /// zoom と併用しても正しく効く（引くほど収まる位置が内側になる）。矩形が視界より
    /// 狭い軸は矩形の中央に固定する。withCamera（または withZoom）と併用して効く。
    pub def withCameraBounds(f: w -> Rect2.Rect2 \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { cameraBounds = Some(f) | g }, rec(app)))

    /// 視差レイヤを末尾へ繋ぐ（addSystem と同じ「列に足す」様式）。view と同じ
    /// (ViewCtx, w) -> 絵 の関数だが、camera の動きに factor を掛けた速さで流れる:
    /// factor 1.0 = 主レイヤと同速、0.3 = 遠景、0.0 = 画面固定。ViewCtx の visible は
    /// そのレイヤの見かけの camera で計算されるので、culling もそのまま書ける。
    pub def addParallaxLayer(factor: Float64, v: (ViewCtx, w) -> List[Render.PlacedItem] \ ef,
                             app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App(App.Internal.RecFields.mapLook(g -> { parallaxLayers = List.append(App.Internal.RecFields.lookOf(r)#parallaxLayers, (factor, App.Internal.RecFields.ViewFn.ViewFn(v)) :: Nil) | g }, r))

    /// カメラを掛けない絵（スコア等の HUD）を繋ぐ。ここに繋いだ絵は常に view の絵より
    /// 手前（HUD の範囲 = ZBand.hudBase 以上へ持ち上がる）。zIndex が決めるのは HUD の中の
    /// 前後だけ（0..ZBand.innerMax。はみ出しは clamp）。
    /// ViewCtx の visible は常に画面全体（position = 原点, size = design）。
    pub def withHudView(v: (ViewCtx, w) -> List[Render.PlacedItem] \ ef,
                        app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { hudView = Some(App.Internal.RecFields.ViewFn.ViewFn(v)) | g }, rec(app)))

    /// 窓の比が design と違う時の design の外の余り（レターボックス・ピラーボックス）を、黒でなくこの絵で塗る。v は design の大きさの画面に
    /// 描くつもりで絵を返し、描き手が縦横比を保って窓いっぱいに広げて余りにだけ見せる（design の中・HUD・デバッグの重ねは今までどおり）。
    /// 余りの無いコマ・画面なしの描き出し・テストでは呼ばない。広げるので細部は消える — ぼかした背景を渡す。描き先は Pass「fge_letterbox」。
    pub def withLetterboxView(v: (ViewCtx, w) -> List[Render.PlacedItem] \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLook(g -> { letterboxView = Some(App.Internal.RecFields.ViewFn.ViewFn(v)) | g }, rec(app)))

    /// 1 フレームの前後の World（{before, after}）から鳴らす音名を導く関数を繋ぐ
    /// （再生は App が引き受ける）。同じ名前が同じフレームに 2 回入っても 1 回だけ鳴る。
    pub def withAudio(sfx: { before = w, after = w } -> List[String] \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSound(g -> { audio = sfx | g }, rec(app)))

    /// 鳴り続けてほしい音 1 本の宣言。name は project.json の sounds の論理名、
    /// volume は音量 0.0〜1.0、pitch は高さ（1.0 = 元のまま・2.0 で 1 オクターブ上）。
    pub type alias Sustain = { name = String, volume = Float64, pitch = Float64 }

    /// 「このフレームで鳴り続けていてほしい音」を World から導く関数を繋ぐ。
    /// 宣言に載っている間その音は鳴り続け（ループ再生）、載らなくなったフレームで止まる。
    /// 音量と高さは毎フレーム与え直せるので、速度で唸りが変わるエンジン音・強さで太る風・
    /// 走っている間だけ続く足音のように「止め時をゲームが知っている音」をこれ 1 本で書ける。
    /// 単発の効果音（当たった・取った）は withAudio の方を使う。
    pub def withSustained(f: w -> List[Sustain] \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSound(g -> { sustained = f | g }, rec(app)))

    /// 音の通り道（AudioMixer.Mixer）を World から導く関数を繋ぐ。繋ぐと、withAudio の音と
    /// withSustained の音が名前ごとのバスを通る —— バスの音量・ローパス・ダッキング・連打の間引きが
    /// 掛かる（中身は AudioMixer の doc）。Doc から読んだ 1 つを返すだけでよく、場面ごとに
    /// AudioMixer.withSnapshot・withLowpassGainHF などで差し替えた物を返してもよい。
    /// 繋いだゲームでは一発の音の音量もミキサーが毎回決める（AudioStreamPlayer.setVolume で
    /// 一発の音の音量を変える書き方とは混ぜない）。
    pub def withMixer(f: w -> AudioMixer.Mixer \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSound(g -> { mixer = Some(App.Internal.RecFields.MixerFn.MixerFn(f)) | g }, rec(app)))

    /// 終了判定を差し替える。既定は「Escape のエッジで終了」だが、モーダル表示中は
    /// Escape をパネル閉じに使いたい、といったゲームはここで自分の条件を宣言する。
    pub def quitWhen(f: (Frame, w) -> Bool \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSim(g -> { quit = App.Internal.RecFields.QuitFn.QuitFn(f) | g }, rec(app)))

    /// 窓の閉じるボタン（OS の閉じる要求・GLFW の window close）をすぐの終了にせず、World へ知らせる。
    /// 閉じる要求が来たフレームで f(world) を呼び、窓は開いたまま（要求は取り消す）。ゲームはそこで
    /// 「終了しますか？」の確認を出し、はいなら quitWhen の条件を立てて終わる（終了を頼む口は quitWhen）:
    ///
    ///     App.make(init)
    ///         |> App.withCloseRequest(w -> { askingQuit = true | w })
    ///         |> App.quitWhen((_frame, w) -> w#quitConfirmed)
    ///
    /// quitWhen を差し替えると既定の「Escape で終了」は外れる（Esc も確認へ回すならゲームの入力で拾う）。
    /// 確認の窓が開いている間にもう一度閉じるボタンを押すと、f がもう一度呼ばれる。
    /// F8 で止めている間（注釈・巻き戻しの作業中）の閉じるボタンは、f を呼ばずにその場で閉じる（decideClose）。
    pub def withCloseRequest(f: w -> w \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSim(g -> { closeRequest = Some(f) | g }, rec(app)))

    /// デバッグ機能（F8 の時間停止・矩形注釈・時間スクラブ）の有効 / 無効を宣言する。
    /// 既定は無効。プレイヤーに配るビルドで時間巻き戻しや内部情報の書き出しが
    /// 使えてしまわないよう、開発時だけ true を渡す（debugFromEnv と組み合わせる）。
    pub def withDebug(enabled: Bool, app: App[w, ef]): App[w, ef] =
        App.App({ debug = enabled | rec(app) })

    /// 環境変数 DEBUG が空でない値で設定されていれば true（例: `DEBUG=true flix run`）。
    /// Main から `App.withDebug(App.debugFromEnv())` の形で使う。
    pub def debugFromEnv(): Bool \ IO = isDebug(ProcessEnv.snapshot())

    /// debugFromEnv の中身。env は入口の頭で読んだ環境変数の表。
    pub def isDebug(env: Map[String, String]): Bool =
        Map.getWithDefault("DEBUG", "", env) != ""

    /// デバッグ機能が使える構成か（debug 有効 かつ 凍結画面を描く手段 = view がある）。
    def canDebug(r: Rec[w, ef]): Bool =
        r#debug and Option.nonEmpty(App.Internal.Paint.viewOf(r))

    /// 注釈（F8 の矩形）を書き出すとき「囲った瞬間の World」をテキストにしてチケットへ
    /// world.json として同梱する関数を繋ぐ。絵の情報（annotation.json）とシムの中身を
    /// 突き合わせられるので、見た目と状態の食い違いを注釈だけで特定できるようになる。
    /// f が受け取る矩形はデザイン座標。何をどこまで書くかはゲームが決める
    /// （全フィールドでなく、調査に効く要約でよい）。
    pub def withWorldDump(f: (Rect2.Rect2, w) -> String \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapTools(g -> { worldDump = Some(f) | g }, rec(app)))

    /// 注釈（F8 の矩形）を書き出すとき、README の冒頭と annotation.json の "context" に載せる
    /// 「その瞬間の文脈」を繋ぐ。f は表示中の瞬間の World から、場面・台本の id と行・話す人と表情・
    /// 開いている窓のような (見出し, 値) の並びと、層の enum の列（z の名前を引く表は zRange から作る）を返す。
    /// チケットのコメントから「どの Doc のどこを直すか」をスクショと突き合わせずに引けるようにする。
    pub def withAnnotationContext(f: w -> Annotate.Context[t, h] \ ef, app: App[w, ef]): App[w, ef]
        with SortingLayer[t], ToString[t], SortingLayer[h], ToString[h] =
        App.App(App.Internal.RecFields.mapTools(g -> { annotationContext = Some(App.Internal.RecFields.AnnotationFn.AnnotationFn(w -> Annotate.toTable(f(w)))) | g }, rec(app)))

    /// 対話枠（会話ウィンドウ）の描画層を登録する。Annotate.Hit は変えずにライブエディタが role="dialogue" を自動判別できる。
    pub def withDialogueLayers(layers: List[t], app: App[w, ef]): App[w, ef] with SortingLayer[t] =
        let ranges = layers |> List.map(SortingLayer.zRange);
        App.App(App.Internal.RecFields.mapTools(g -> { dialogueZ = List.append(g#dialogueZ, ranges) | g }, rec(app)))

    def renderStatusFields(fields: List[(String, w -> String \ ef)], w: w): String \ ef =
        let parts = fields |> List.filterMap(match (k, f) -> {
            let v = String.trim(f(w));
            if (k == "_legacy") (if (String.isEmpty(v)) None else Some(v))
            else if (k == "novel") Some(if (String.isEmpty(v)) "novel=none" else "novel=${v}")
            else if (String.isEmpty(v)) None
            else Some("${k}=${v}")
        });
        String.intercalate(" ", parts)

    def setStatusFieldList(nextFields: List[(String, w -> String \ ef)], r: Rec[w, ef]): App[w, ef] =
        let lineFn = if (List.isEmpty(nextFields)) None else Some(w -> renderStatusFields(nextFields, w));
        App.App(App.Internal.RecFields.mapTools(g -> {
            statusFields = App.Internal.RecFields.StatusFieldsOf.StatusFieldsOf(nextFields),
            statusLine = lineFn | g
        }, r))

    /// 構造化ステータス欄をキー付きで登録する（key=value 形式で空白区切り出力・重複キーは警告して後勝ち更新）。
    pub def addStatusField(key: String, f: w -> String \ ef, app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        let cur = App.Internal.RecFields.statusFieldsList(App.Internal.RecFields.toolsOf(r)#statusFields);
        let exists = List.exists(match (k, _) -> k == key, cur);
        let next =
            if (exists) cur |> List.map(match (k, g) -> if (k == key) (k, f) else (k, g))
            else List.append(cur, (key, f) :: Nil);
        let built = setStatusFieldList(next, r);
        if (exists and key != "_legacy") Log.warnThen("[app] addStatusField: 重複キー '${key}' を上書きしました", built)
        else built

    /// World の 1 行サマリ（例: "phase=Playing ball=(163.2,207.9) lives=3"）を繋ぐ。
    /// 構造化欄（addStatusField）は消さず "_legacy" 欄のみ差し替える。
    pub def withStatusLine(f: w -> String \ ef, app: App[w, ef]): App[w, ef] =
        addStatusField("_legacy", f, app)

    /// 既存の statusLine を消さずに末尾へ 1 語足す（プラグインが既存のゲーム statusLine へ追記する用途）。
    pub def appendStatusLine(f: w -> String \ ef, app: App[w, ef]): App[w, ef] =
        let cur = App.Internal.RecFields.statusFieldsList(App.Internal.RecFields.toolsOf(rec(app))#statusFields);
        let combined = match cur |> List.find(match (k, _) -> k == "_legacy") |> Option.map(snd) {
            case None => f
            case Some(prev) => w -> {
                let (a, b) = (String.trim(prev(w)), String.trim(f(w)));
                if (String.isEmpty(a)) b else if (String.isEmpty(b)) a else "${a} ${b}"
            }
        };
        addStatusField("_legacy", combined, app)

    /// ライブエディタのタイムラインへ流す構造化イベントの生産者を追記する（複数プラグイン共存可）。
    pub def addLiveEvents(f: { before = w, after = w } -> List[LiveEvent] \ ef, app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        let cur = App.Internal.RecFields.liveEventsList(App.Internal.RecFields.toolsOf(r)#liveEvents);
        let next = List.append(cur, f :: Nil);
        App.App(App.Internal.RecFields.mapTools(g -> { liveEvents = App.Internal.RecFields.LiveEventsOf.LiveEventsOf(next) | g }, r))

    /// リモートデバッグ（HTTP）の POST /render が実行する「描き出しの実体」を繋ぐ。
    /// f は Docs から決定的な場面を組み立てて PNG に描き出し、そのファイルパスの列を返す
    /// （SceneRender.all の中身をそのまま渡せる形）。走行中のプレイ状態を読んだり変えたりしない
    /// 関数に限る — /render はゲームの進行に触れず、温まった JVM で描き直すだけのエンドポイント。
    /// f はゲームループではなく描き出し専用のスレッドで呼ばれる（描いている間もゲームは動く）。
    /// だから f の中で GL・音・ゲームと共有する可変の値に触れてはいけない。
    /// 繋がないゲームへの /render は「未対応」の応答になる。
    pub def onRenderRequest(f: Unit -> List[String] \ IO, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapTools(g -> { remoteRender = Some(f) | g }, rec(app)))

    /// 渡した World を 1 枚の PNG に描き、書いたパスを返す関数を繋ぐ（中身は SceneRender の 1 場面と同じ描き方）。
    /// リモートデバッグの `view=shot`（`POST /step?view=shot` に `start talk node=… line=…` を送ると、
    /// 場面を組んで撮るまでが 1 往復）と、窓なしのゲーム（App.Headless.serve）が呼ぶ。
    /// f はゲームループの中で呼ばれる（撮っている間、窓は止まる）。World を変えない・GL に触れない関数に限る。
    /// 書き先はゲームが決める（例 debug/shot/<名前>.png。比べる描き出しの置き場（HeadlessRender.shotsDir）に書くと reference-check が「増えた絵」と言う）。
    pub def onShotRequest(f: w -> String \ IO, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapTools(g -> { shot = Some(f) | g }, rec(app)))

    /// リモートデバッグ（HTTP）の任意パス（例: "/save"）に応えるハンドラを繋ぐ。
    /// f はクエリ（?slot=1 → Map。+ と %20 は空白に戻る）と今の World を受け取り、
    /// Ok(次の World) か Err(理由) を返す。Ok なら world を差し替えて "ok"、
    /// Err なら "error: 理由" を応答する。
    /// スレッドの取り決め（RemoteDebug と同じ）: HTTP のスレッドは World に一切触れない。
    /// リクエストはキューに積まれ、ゲームループが 1 フレームに 1 件だけ、このハンドラを
    /// 自分のスレッドで適用して world を差し替える（/step と同じ流儀）。だから f の中で
    /// World を同期に読み書きしてよいが、長い仕事を書くとその間ゲームは止まる。
    /// /help など既定ルートと同じパスは登録しても選ばれない（既定ルートが先に照合される）。
    pub def onRequest(path: String, f: (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead},
                      app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        let cur = App.Internal.RecFields.toolsOf(r)#remoteHandlers;
        let dup = List.exists(match (p, _) -> p == path, cur);
        let next = App.App(App.Internal.RecFields.mapTools(g -> { remoteHandlers = List.append(cur, (path, f) :: Nil) | g }, r));
        if (dup) Log.warnThen("[app] onRequest: パス '${path}' が重複登録されています（先勝ち）", next)
        else next

    /// 物理・当たり判定を固定刻み（dtSeconds 秒）で進める accumulator 方式を有効にする。
    /// 実フレームの経過秒を貯め、刻みの倍数だけ updateSystems を 0〜5 回サブステップで回し、
    /// 端数は次フレームへ持ち越す（fixedSteps が芯）。5 回を超える貯金は処理落ち時に
    /// ゲームが延々追いつこうとしないよう切り捨てる（エンジン側の maxDeltaTime は 1 フレームの
    /// 実 dt 自体の上限で、こちらはサブステップ回数の上限 — 役割が異なるので併用してよい）。
    /// justPressed / mouseClicked / mouseMoved / wheel は最初のサブステップだけで発火し、
    /// 2 回目以降は suppressEdges で消える（held 系のキー・ボタン押下は全サブステップで生きる）。
    /// 0 サブステップのフレームで立ったエッジは捨てず PendingEdges へバッファし、次にサブステップが
    /// 回るフレームの最初の 1 回へ合流させる（刻みがフレーム間隔より長くても入力を取り逃さない）。
    /// render・音・入力リロード・履歴・quit 判定はサブステップ単位でなく実フレーム単位のまま
    /// （音は reload 後 → 全サブステップ後の World から 1 回だけ導く）。
    /// リモートデバッグの /step は現時点でこの刻みを見ない（台本 1 行 = updateSystems 1 回のまま）。
    /// 規則の出来事で音を鳴らすなら、World の欄は Emit.Events にして audio は Emit.since で読む
    /// （出来事の欄を刻みごとに置き換えると、刻みが 0 回のフレームで前の音がもう一度鳴る）。
    /// 呼ばなければ現行の可変 dt のまま挙動は変わらない。
    pub def withFixedStep(dtSeconds: Float64, app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapSim(g -> { fixedStep = Some(dtSeconds) | g }, rec(app)))

    /// World の欄の PhysicsWorld2d を、clockOf の遊びの時計で貯めた固定刻みで系の後に 0〜5 回 step し、刻みごとの出来事を onEvents へ渡す（withFixedStep の後に呼ぶ・ポーズで止まる・docs/physics.md）。
    pub def addPhysics2d(spec: App.Internal.Physics.Spec2d[w, c], app: App[w, ef]): App[w, ef] = App.Internal.Physics.add2d(spec, app)

    /// World の欄の PhysicsWorld3d を、clockOf の遊びの時計で貯めた固定刻みで系の後に 0〜5 回 step する（addPhysics2d の 3D 版・出来事の口は無い）。
    /// withFixedStep の後に 1 つの App に 1 回だけ呼ぶ（addPhysics2d と一緒には繋げない）。
    pub def addPhysics3d(spec: App.Internal.Physics.Spec3d[w, c], app: App[w, ef]): App[w, ef] = App.Internal.Physics.add3d(spec, app)
    /// 固定刻みごとに before(秒, World) を呼び、解いた後に after(解く直前の物理 World, World) を呼ぶ。
    pub def addPhysics3dWith(spec: App.Internal.Physics.Spec3d[w, c], hooks: {before = (Float64, w) -> w, after = (PhysicsWorld3d.PhysicsWorld3d, w) -> w}, app: App[w, ef]): App[w, ef] = App.Internal.Physics.add3dWith(spec, hooks, app)

    /// 実機のループで、次のコマの World を別のスレッドで進めながら、1 つ前の World を描いて画面へ出す（Bevy の pipelined rendering と同じ考え）。
    /// 進める時間が描く時間（と GPU を待つ時間）の陰に隠れる。代わりに、入力が画面に出るまでが 1 コマ遅れ、
    /// 音は進めた World から鳴るので絵より 1 コマ早い。World の並びは変わらない（trace・台本・/step・描き出しは今まで通り 1 本で進める）。
    /// 効果の無い App だけが使える（別のスレッドには handler が無いので、効果のある系を持ち込めない）。
    /// F8 で止めた画面とリモートの撮影（/shot）は、その時の World（画面より 1 コマ先）を描く。
    /// 重ねるのは機種の Platform.Tasks の handler（デスクトップは描く手と別のスレッド 1 本・ブラウザ版と窓の無い描き手はその場で順に）。
    pub def withPipelinedRendering(app: App[w, {}]): App[w, {}] =
        App.App({ pipelinedRendering = true | rec(app) })

    /// World の欄にある遊びの時計（Clock.Clock[c]）を、App が毎フレーム 1 回だけ進めるよう宣言する。
    /// clockOf / withClock は欄の読み書き、paceOf はこのフレームの進み方（止める理由 Run と
    /// ヒットストップの Slow）を World から導く —— withSustained と同じく、ゲームは宣言するだけで
    /// 適用は App が受け持つ。進めるのは系（addSystem）より先なので、系の中の Clock.dtOf は
    /// このフレームに進んだ秒、Clock.nowOf は進んだ後の今を返す。paceOf が読むのは系を回す前の
    /// World なので、ポーズを開いたフレームはまだ進み、次のフレームから止まる。
    /// withFixedStep と合わせても、時計は刻みごとではなく実フレームに 1 回、実時間の dt で進む
    /// （刻みの中で遊びを進める秒は frame#dt のまま。止めるなら刻みの中で Clock.dtOf(..) == 0.0 を見る）。
    /// 時計が何本あっても宣言の順に進める。テストで系を直に呼ぶなら、先に tickClocks で同じ進め方をする。
    pub def addClock(spec: { clockOf = w -> Clock.Clock[c], withClock = (Clock.Clock[c], w) -> w,
                             paceOf = w -> Clock.Pace[c, r] },
                     app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        let tick = (dt, world) -> spec#withClock(Clock.advance(spec#paceOf(world), dt, spec#clockOf(world)), world);
        App.App(App.Internal.RecFields.mapSim(g -> { clocks = List.append(App.Internal.RecFields.simOf(r)#clocks, tick :: Nil) | g }, r))

    // ── 後回しの素材（web.deferred）をループの中で区切って読む ──

    /// このコマに後回しの素材を解いてよい量を World から導く（既定は Idle(4 ms)・純粋な関数・デスクトップでは効かない）。
    /// withBackgroundLoad と withMissingAssets の step と、ブラウザが届いた 2D の絵を登録する量が同じ値に従う。
    /// Paused = 文字送り中など画面が動いている・Idle(ms) = タップ待ち・タイトル（重い 3D の鍵を解くなら Idle(150.0) など）・Covered(ms) = 暗転中。
    pub def withDecodeBudget(f: w -> LoadProgress.DecodeBudget, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapLoading(g -> { decodeBudget = f | g }, rec(app)))

    /// BackgroundLoad.start で起動の時に読み残した鍵を、毎コマ予算の内で読む（グループごとに何度でも呼べる）。
    /// downloads = 起動の時に受け取った LoadProgress.downloads()・pendingOf / withPending = 待ちの表の読み書き・
    /// store = 解けた鍵の結果を置く（取れない・解けない鍵は Err で 1 回）・priority = 今の優先順の鍵。全部 Loaded なら同じ World を返す。
    /// 回すのは実機のふつうのコマだけ（F8 の停止・リモートのコマ・traceFrame・描き出しは回さない）。テストは stepBackgroundLoad。
    pub def withBackgroundLoad(spec: App.Internal.BackgroundLoad.GroupSpec[w, r, a], app: App[w, ef]): App[w, ef] =
        App.Internal.BackgroundLoad.addStep(App.Internal.BackgroundLoad.groupStep(spec), app)

    /// 後回しの 2D の絵と音のうち、まだ届いていない名前（AssetDownloads#missing）を World へ写す（変わった時だけ書く）。
    /// missingOf = 今の集まり（起動の時に downloads#missing() で埋めておく。空なら引かない）・withMissing = 書き替え。
    /// 予算（withDecodeBudget）をブラウザへ届けるのもこの step なので、3D のグループが無いゲームもこれだけで予算が効く。
    pub def withMissingAssets(spec: App.Internal.BackgroundLoad.MissingSpec[w], app: App[w, ef]): App[w, ef] =
        App.Internal.BackgroundLoad.addStep(App.Internal.BackgroundLoad.missingStep(spec), app)

    /// withBackgroundLoad・withMissingAssets の step を、このコマの予算で宣言の順に 1 回ずつ当てる（1 コマの予算は 1 つ）。
    /// 実機のふつうのコマが進める前に呼ぶ物で、テストで偽の downloads を流す時に同じ当て方を組むのに使う。
    pub def stepBackgroundLoad(app: App[w, ef], world: w): w \ {IO, Fs.FileRead} =
        fst(App.Internal.BackgroundLoad.stepAll(rec(app), world))

    // ── ブラウザ版で、届いていない後回しの素材と後から取るコードを App が待つ（デスクトップ・テスト・描き出しでは待たない）──

    /// 待つ間の表示。Default = 押した点からの波紋と 0.5 秒を超えたら右下の輪・Hidden = どちらも出さない・Custom = 待ちの間は毎コマゲームが描く（z は ZBand.loadingBase から上・字はゲームのフォントで・後回しの絵とフォントを使うと待ちが明けない）。
    pub enum LoadingIndicator { case Default, Hidden, Custom((ViewCtx, LoadProgress.LoadWait) -> List[Render.PlacedItem]) }

    /// App が待っている間の様子を毎コマ World へ写す（待ちが明けたコマに 1 回 None）。選んだ行を光らせる・自前の表示を出す時だけ繋ぐ。
    pub def withLoadWait(f: (Option[LoadProgress.LoadWait], w) -> w, app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLoading(g -> { loadWaitView = Some(f) | g }, rec(app)))

    /// 読み込み中の表示を替える（既定は Default）。
    pub def withLoadingIndicator(indicator: LoadingIndicator, app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLoading(g -> { loadingIndicator = indicator | g }, rec(app)))

    /// 次の場面で使う後回しの名前を World が言う。進めた World が届いていない名前を返したら、その World を出さずに待つ
    /// （押したコマなら押す前の場面のまま待つので、暗転を見せずに済む）。使う物が無い場面は空を返す。
    pub def withLoadGate(f: w -> List[String], app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLoading(g -> { loadGate = Some(f) | g }, rec(app)))

    /// 押した時の待ちをやめるキーを替える（既定は Backspace とパッドの B）。ゲームの戻るのキーを渡す。
    pub def withLoadWaitCancelKeys(keys: List[GameEngine.Key], app: App[w, ef]): App[w, ef] = App.App(App.Internal.RecFields.mapLoading(g -> { loadWaitCancelKeys = Some(List.toSet(keys)) | g }, rec(app)))

    // ── 外への出力（系は IO を持たず、App が実機のフレームの後でだけ触る）──

    /// マウスの矢印の見せ方（withCursor の宣言）。icon = 形・visible = 見せるか。
    pub type alias CursorSpec = { icon = GameEngine.Cursor, visible = Bool }

    /// 毎フレーム「マウスの矢印をどう見せたいか」を World から宣言する。App は宣言が変わったフレームだけ当て、
    /// F8 で止めている間は十字に上書きする（再開した拍に宣言を当て直す）。系の中で setCursor を呼ばない ——
    /// 呼ぶと /step・台本・F8 の再開で矢印の形が World とずれる。
    pub def withCursor(f: w -> CursorSpec, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapWindowDecl(g -> { cursor = Some(f) | g }, rec(app)))

    /// 画面の縮小サムネイルを PNG 保存する宣言（key が前のフレームと変わった時だけ 1 回撮る）。
    pub type alias ThumbnailRequest = { key = String, path = String, width = Int32, height = Int32 }

    /// 毎フレーム「セーブ枠のサムネイル等を撮りたいか」を World から宣言する。
    /// key が空でなく直前に撮った key と変わった実機のフレームの後で 1 回だけ PNG を保存する（起動直後の値は撮らない）。
    pub def withThumbnailCapture(f: w -> Option[ThumbnailRequest], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapWindowDecl(g -> { thumbnailCapture = Some(f) | g }, rec(app)))

    /// 毎フレーム「窓をボーダーレスのフルスクリーンにしたいか」を World から宣言する（true = フルスクリーン・
    /// false = project.json の大きさのウィンドウ）。App は起動の拍と実機のフレームの後に宣言を当てる
    /// （Platform.Window.setFullscreen は同じ値なら何もしない）。F8 で止めている間・/step・台本・trace は当てない。
    /// 系の中で setFullscreen を呼ばない —— 系は純粋で、呼ぶ口が無い。設定の画面で切り替えたら、その場で窓が替わる。
    pub def withFullscreen(f: w -> Bool, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapWindowDecl(g -> { fullscreen = Some(f) | g }, rec(app)))

    /// 毎フレーム「マウスを窓にキャプチャしたいか」を World から宣言する（一人称の視点。Godot の MOUSE_MODE_CAPTURED・
    /// Bevy の CursorGrabMode::Locked）。キャプチャしている間は矢印が消え、動きは Frame#mouseDelta だけに出る
    /// （Frame#cursor はキャプチャした時の位置で止まり、mouseMoved は偽）。App は宣言が変わったフレームだけ当て、
    /// F8 で止めている間は放す（再開した拍に宣言を当て直す）。放すと矢印はキャプチャする前の位置（止めていた cursor と同じ所）に戻る。
    /// 慣習: 窓をクリックしたらキャプチャ、Esc で放す（放した状態の Esc で終わる・確かめる）。Esc で放すなら quitWhen で既定の Esc の終了を外す。
    /// フォーカスが外れると OS が放し、戻るとキャプチャし直す（Frame#windowFocused で分かる。App は触らない）。
    /// 系の中で setMouseCaptured を呼ばない —— 呼ぶと /step・台本・F8 の再開でキャプチャが World とずれる。
    pub def withMouseCapture(f: w -> Bool, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapWindowDecl(g -> { mouseCapture = Some(f) | g }, rec(app)))

    /// 「指を引く操作（地図を引く・品を引く）をゲームが受けるか」を World から宣言する。
    /// 今は宣言を持つだけで、Web の指の扱い（縦に引くとホイール・離した時にクリック）は変わらない。
    pub def withTouchDrag(f: w -> Bool, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapWindowDecl(g -> { touchDrag = Some(f) | g }, rec(app)))

    /// 描く側の診断（CPU・GPU の 1 コマの時間・3D の数）を集め、次のフレームの Frame#diagnostics と ViewCtx#diagnostics に渡す。
    /// 画面に出すなら view か hudView で ctx#diagnostics を FrameDiagnostics.summaryLines に通し、ゲームの字の部品で描く
    /// （出す所と見た目はゲームが決める。出すかどうかの切り替えだけを World に置く）。
    /// WhyNot: 系で Frame#diagnostics を World へ写さない — 遊んだ記録に残らず、再生と食い違う（lint-forbid の frame-diagnostics-in-system）。
    /// GPU の時間は 1〜2 コマ遅れの値で、測れない描き手（窓なしの描き出し）では None。自前で nanoTime を測らない。
    pub def withDiagnostics(app: App[w, ef]): App[w, ef] =
        App.App({ diagnostics = true | rec(app) })

    /// 跳んだ拍（起動・START・/start・/step・/flow?apply・F8 の巻き戻しからの再開）に、出力をどう扱うか。
    pub enum OnJump with Eq, ToString {
        /// 跳んだ先の鍵を「書いた」ことにする。遊んで変わった時だけ書く（セーブ —— 作り物の場面で上書きしない）
        case Skip
        /// 跳んだ先も次の実機のフレームで書く（表示中の Doc の名乗り —— いま映っている物を言い続ける）
        case Write
    }

    /// 外への出力 1 本: keyOf = 書く中身を決める鍵（"" = 書く物が無い）・write = 書く・onJump = 跳んだ拍の扱い。
    pub type alias Output[w] = { keyOf = w -> String, write = w -> Unit \ Fs.FileWrite, onJump = OnJump }

    /// 鍵が最後に書いた鍵と違う実機のフレームの後で、1 回だけ write を呼ぶ出力を足す（セーブ・名乗り）。
    /// 鍵は読み直しと系の後の World から取る。/step・trace・台本・F8 で止めている間は書かない ——
    /// 系の中で書くと、台本を流すだけ・/step を叩くだけでセーブが書かれる。
    /// 書けなかった時の扱いは write が持つ（docs/error-handling.md の決まり 3: 1 行言って続ける）。
    pub def addOutput(output: Output[w], app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        App.App(App.Internal.RecFields.mapScenes(g -> { outputs = List.append(App.Internal.RecFields.scenesOf(r)#outputs, output :: Nil) | g }, r))

    /// Doc の一覧表（DocTable）から監視・F1 一括読み直し・Studio 名乗り・status 予約キー "activeDocs" を配線する。
    pub def withDocTable(rows: List[DocTable.Entry[w]], app: App[w, ef]): App[w, ef] =
        DocTable.reloads(rows)
            |> List.foldLeft((acc, entry) -> { let (path, f) = entry; watchFile(path, f, acc) }, app)
            |> reloadOn(GameEngine.Key.F1, world -> DocTable.reloadAll(rows, world))
            |> withReloadPaths(rows |> List.map(row -> row#path))
            |> addStatusField("activeDocs", world -> DocTable.statusFieldValue(rows, world))
            |> addOutput({ keyOf = world -> ActiveDocs.fingerprint(DocTable.activeDocs(rows, world)), write = world -> ActiveDocs.write(DocTable.activeDocs(rows, world)), onJump = OnJump.Write })

    /// freshWorld の読み直しが読む Doc のパスを置き直す（DocTable の一括読み直しは表の全部の行を読みうる）。
    def withReloadPaths(paths: List[String], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSim(g -> { reloadPaths = Some(paths) | g }, rec(app)))

    /// モバイルブラウザの VirtualPad プリセット名を場面に応じて切り替える（ネイティブ・ヘッドレス・入力台本では no-op・決定論に影響しない）。
    pub def withTouchPreset(presetOf: w -> String \ ef, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapTools(t -> { touchPresetOf = Some(presetOf) | t }, rec(app)))

    /// 始まりの登録簿（好きな場面から起動・テスト・flow の start）──

    /// 始まり 1 つ: name = 名前（START・flow の start で書く字）・doc = 何の場面か（GET /starts と語彙に載る）・
    /// args = 既定の引数（書いた引数が上書きする）・build = 新しく作った初期の World と引数から場面を組む。
    /// build は純粋に書く: 走っている World は渡らないし、ファイルも読まない（読む物は引数を `@パス` にすると
    /// App が読んで中身を渡す。記録はその中身を残すので、再生で同じ場面になる）。
    pub type alias Start[w] = { name = String, doc = String, args = Map[String, String],
                                build = (w, Map[String, String]) -> Result[String, w] }

    /// 始まりの登録簿を繋ぐ。繋いだゲームは起動もここを通る（環境変数 START が無ければ先頭の始まり）。
    /// 場面を組む手順を動画・テスト・flow ごとに手で書くと、同じ場面のはずの物が少しずつずれる。
    pub def withStarts(starts: List[Start[w]], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapScenes(g -> { starts = starts | g }, rec(app)))

    /// 既存の始まりの登録簿を消さずに末尾へ 1 つ足す（同名があれば差し替え・先頭の既定起動先は保つ）。
    pub def addStart(start: Start[w], app: App[w, ef]): App[w, ef] =
        let r = rec(app);
        let cur = App.Internal.RecFields.scenesOf(r)#starts;
        let next =
            if (List.exists(s -> s#name == start#name, cur))
                cur |> List.map(s -> if (s#name == start#name) start else s)
            else
                List.append(cur, start :: Nil);
        App.App(App.Internal.RecFields.mapScenes(g -> { starts = next | g }, r))

    /// 描き出しの場面（make render-all が描く 1 枚）を組む関数を、始まりとして繋ぐ。name は場面の名前（build/shots/<名前>.png と同じ字）で、
    /// 引くときは `shot:<名前>`（START・flow の start・POST /start・`SHOT=<名前> make run`）。描き出しと実機が同じ関数で World を組むので、
    /// 実機で開いた場面は描き出しの絵と同じ World から始まる（実機の起動では F8 で止めた状態で窓が開く）。
    /// 実機の START で引けるのは DEBUG の起動だけ（配る版の起動で場面の作り物を開かない）。画面なしの道（flow・テスト）はいつも引ける。
    /// withStarts の一覧（GET /starts・起動の既定の先頭）には混ぜない。build は withStarts と同じく純粋に書く
    /// （新しく作った初期の World を受けるが、描き出しと同じ World にするには、描き出しと同じ初めの World から組む）。
    pub def withShots(shots: List[Start[w]], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapScenes(g -> { shots = shots | g }, rec(app)))

    /// 描き出しの場面の始まりの名前（`shot:<場面>`）。
    pub def shotStartName(scene: String): String = "${shotPrefix()}${scene}"

    /// 始まりの名前が描き出しの場面（`shot:` で始まる）か。
    pub def isShotName(name: String): Bool = String.startsWith(prefix = shotPrefix(), name)

    def shotPrefix(): String = "shot:"

    /// withShots で繋いだ場面の名前（登録順・shot: を付けない字）。
    pub def shotNames(app: App[w, ef]): List[String] =
        App.Internal.RecFields.scenesOf(rec(app))#shots |> List.map(shot -> shot#name)

    /// 名前の始まり（shot: で始まれば描き出しの場面）。無ければ、近い名前の案つきの理由。
    def findStart(app: App[w, ef], name: String): Result[String, Start[w]] =
        let r = rec(app);
        if (isShotName(name)) {
            let scene = String.dropLeft(String.length(shotPrefix()), name);
            App.Internal.RecFields.scenesOf(r)#shots |> List.find(shot -> shot#name == scene)
                |> Option.toOk("描き出しの場面 '${scene}' は App.withShots に無い${Suggest.hint(scene, shotNames(app))}")
        } else
            App.Internal.RecFields.scenesOf(r)#starts |> List.find(start -> start#name == name)
                |> Option.toOk("始まり '${name}' は登録簿に無い${Suggest.hint(name, startNames(app))}")

    /// 新しく作った初期の World: init（design 解像度から）+ 起動時の系 + Doc を全部読み直した物
    /// （F1 の reloadOn の関数 = DocTable.reloadAll、無ければ監視の関数を登録順に）。
    /// 読み直すのは、main が起動の時に読んだ Doc ではなく今のファイルで場面を組むため（/start・記録の再生）。
    pub def freshWorld(app: App[w, ef], design: Vec2.Vec2): w \ ef + Fs.FileRead =
        let r = rec(app);
        let started = initialWorld(app, design);
        match App.Internal.RecFields.simOf(r)#reload {
            case Some((_, reloadAll)) => reloadAll(started)
            case None => List.foldLeft((acc, entry) -> { let (_, f) = entry; f(acc) }, started, App.Internal.RecFields.simOf(r)#watch)
        }

    /// 登録簿の名前の列（登録順）。
    pub def startNames(app: App[w, ef]): List[String] =
        App.Internal.RecFields.scenesOf(rec(app))#starts |> List.map(start -> start#name)

    /// 名前の始まりを、新しく作った初期の World から組む。args は既定の引数を上書きし、値が `@パス` の
    /// 引数はそのファイルの中身にする（無いファイルの引数は外す）。知らない名前・組めない引数は理由つきの Err。
    pub def buildStart(app: App[w, ef], design: Vec2.Vec2, name: String, args: Map[String, String]): Result[String, w] \ ef + Fs.FileRead =
        match findStart(app, name) {
            case Err(why)    => Err(why)
            case Ok(start)   => buildStartFrom(start, freshWorld(app, design), name, args)
        }

    /// init（design 解像度から）+ 起動時の系。Doc は読み直さない。
    def initialWorld(app: App[w, ef], design: Vec2.Vec2): w \ ef =
        let r = rec(app);
        let init = App.Internal.RecFields.simOf(r)#init;
        List.foldLeft((acc, sys) -> sys(acc), init(design), App.Internal.RecFields.simOf(r)#startupSystems)

    /// buildStart の、初期の World を渡す形（窓なしのゲームが Doc の読み直しを取り置いた World から組む）。
    /// fresh は freshWorld(app, design) か、同じ Doc で組んだ init + 起動時の系であること。
    pub def buildStartOn(app: App[w, ef], fresh: w, name: String, args: Map[String, String]): Result[String, w] \ Fs.FileRead =
        findStart(app, name) |> Result.flatMap(start -> buildStartFrom(start, fresh, name, args))

    def buildStartFrom(start: Start[w], fresh: w, name: String, args: Map[String, String]): Result[String, w] \ Fs.FileRead =
        let resolved = loadArgs(Map.unionWith((given, _) -> given, args, start#args));
        let build = start#build;
        build(fresh, resolved) |> Result.mapErr(why -> "始まり '${name}': ${why}")

    /// 引数の値が `@パス` ならファイルの中身に置き換える（読めないファイルの引数は外す —— 「無いセーブ」は正常）。
    def loadArgs(args: Map[String, String]): Map[String, String] \ Fs.FileRead =
        args |> Map.foldLeftWithKey((acc, key, value) ->
            if (String.startsWith(prefix = "@", value))
                match Fs.FileRead.read(String.dropLeft(1, value)) {
                    case Ok(text) => Map.insert(key, text, acc)
                    case Err(_)   => acc
                }
            else Map.insert(key, value, acc), Map.empty())

    /// `feedHome t=10` の形（flow の start の行・START・POST /start と同じ）を名前と引数に分ける。
    pub def parseStartLine(text: String): Result[String, (String, Map[String, String])] =
        match String.words(text) {
            case Nil => Err("始まりの名前が無い（START=\"名前 key=value…\"）")
            case name :: rest =>
                rest |> List.foldLeft((acc, word) -> forM (
                    args <- acc;
                    pair <- match String.indexOfLeft({substr = "="}, word) {
                        case Some(i) if i > 0 => Ok((String.takeLeft(i, word), String.dropLeft(i + 1, word)))
                        case _ => Err("始まりの引数 '${word}' は key=value で書く")
                    }
                ) yield { let (key, value) = pair; Map.insert(key, value, args) }, Ok(Map.empty()))
                |> Result.map(args -> (name, args))
        }

    /// root の project.json の design 解像度（読めなければ 0×0 —— init が画面の大きさを読まないゲームはそれで足りる）。
    /// 画面を開かない所（テスト・flow の headless の入口）が Frame#viewport と init に渡す。
    pub def loadProjectDesign(root: String): Vec2.Vec2 \ Fs.FileRead =
        match ProjectLoader.loadProject(root) {
            case Ok(loaded) => { x = Int32.toFloat64(loaded#config#designWidth), y = Int32.toFloat64(loaded#config#designHeight) }
            case Err(_)     => Vec2.zero()
        }

    /// テストで名前の始まりを組む（組めなければテストの前提が破れているので bug! で止める）。
    /// design 解像度はゲームの根の project.json から読む（読めなければ 0×0 —— init が画面の大きさを読まないゲームはそれで足りる）。
    pub def startOrBug(app: App[w, ef], name: String, args: Map[String, String]): w \ ef + Fs.FileRead =
        match buildStart(app, loadProjectDesign("."), name, args) {
            case Ok(world) => world
            case Err(why)  => bug!("App.startOrBug: ${why}")
        }

    // ── flow（e2e の手順・動画の手順・遊んだ記録の再生）──

    /// flow の語彙の表を繋ぐ（使い方の全文は engine_world/src/Flow.flix 冒頭）。
    pub def withFlow(table: Flow.Table[w], app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapScenes(g -> { flow = App.Internal.RecFields.FlowOf.FlowOf(table) | g }, rec(app)))

    /// World の指紋の元の文字を選ぶ関数を繋ぐ。遊んだ記録が 60 フレームごとに `expect fp=…` を書き、
    /// 再生が最初に食い違ったフレームを指す。入れる欄はゲームが選ぶ —— 進行に効く欄（場面・時計・
    /// 盤・カーソル・種）だけを短く並べ、Doc の中身や絵のアトラスは入れない（長い文字を毎フレーム作ると遅い）。
    pub def withFingerprint(f: w -> String, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapTools(g -> { fingerprint = Some(f) | g }, rec(app)))

    /// World 全体の要約（遊んだ記録の最後の `expect world=`・決定性の門）を取る前に、World を f で写す。
    /// App を組む時にだけ読む外の値（起動した時のその土地の時刻など）は記録に残らず、画面なしの再生は別の値で組むので、
    /// その欄だけを決まった値へ置き換える。進行に効く欄は置き換えない（置き換えた欄の食い違いは門が拾わなくなる）。
    pub def withWorldSummaryMask(f: w -> w, app: App[w, ef]): App[w, ef] =
        App.App(App.Internal.RecFields.mapSim(g -> { summaryMask = f | g }, rec(app)))

    /// World 全体の要約を取る World（withWorldSummaryMask で写した物）。
    pub def summaryWorldOf(app: App[w, ef], world: w): w =
        let mask = App.Internal.RecFields.simOf(rec(app))#summaryMask;
        mask(world)

    /// addClock で宣言した時計を、実時間 dt で 1 回ずつ進める（advanceFrame が系の前に呼ぶ）。
    /// ゲームのコードからは呼ばない（2 回進めると 1 回目の区間の音が消える。lint-forbid の clock-advance）。
    /// テストで系を直に呼ぶときだけ、実機と同じ順（tickClocks → 系）を組むのに使う。
    pub def tickClocks(app: App[w, ef], dt: Float64, world: w): w =
        List.foldLeft((acc, tick) -> tick(dt, acc), world, App.Internal.RecFields.simOf(rec(app))#clocks)

    // ── 純粋な芯（テストはここを直接叩く）──

    /// 前フレームと今フレームのキー集合から Frame を組む。justPressed は差分（今あって前に無いキー）なので、押しっぱなしはエッジにならない。
    /// マウスも同じ考え方: mouseClicked は「今押されていて前は押されていない」エッジ、mouseMoved は前フレームとの座標比較（最初のフレームは prevCursor = None で false）。
    /// wheel はバックエンドが貯めた 1 フレームぶんの量を素通しする。mouseButtons・mouseClickedButtons は左だけで組む（右と中も読むなら withMouseButtons で置き直す）。
    /// mouseDelta は前フレームとの座標の差（最初のフレームは 0。実機のループはキャプチャしても出るバックエンドの量で置き直す）。
    /// realNow は 0 秒で組み、advanceFrame が StepState の実時間の時計で置き直す。leftStick・rightStick は (0, 0) で組む（実機のループが置き直す）。
    /// windowFocused は真・sizeClass は Large・diagnostics は None で組む（実機のループが置き直す）。
    pub def frameOf(prev: {prev = Set[GameEngine.Key]},
                    current: {current = Set[GameEngine.Key]}, dt: Float64,
                    viewport: Vec2.Vec2,
                    cursor: {prevCursor = Option[Vec2.Vec2], cursor = Vec2.Vec2},
                    mouse: {prevDown = Bool, down = Bool, wheel = Float64}): Frame =
        App.Internal.Frame.fromInput(prev, current, dt, viewport, cursor, mouse)

    /// 何も押していない・動いていない・dt 0 のフレーム（全部の欄が既定の値。viewport と cursor は (0, 0)）。
    /// テストや台本で Frame を組む時は、字で全部の欄を書かず `{ down = Set#{Key.Space}, dt = 0.016 | App.emptyFrame() }` の形で替える
    /// （Frame に欄が増えても止まらない。押した瞬間を作るなら justPressed も、前のフレームとの差から作るなら frameOf）。
    pub def emptyFrame(): Frame =
        frameOf(prev = Set.empty(), current = Set.empty(), 0.0, Vec2.zero(),
                { prevCursor = None, cursor = Vec2.zero() }, { prevDown = false, down = false, wheel = 0.0 })

    /// 押しているボタンの丸ごと（左・右・中）を置く: mouseButtons = held・mouseClickedButtons = 前のフレームに無く今あるボタン。
    /// mouseDown・mouseClicked は左の分に合わせて置き直す（どちらで読んでも食い違わない）。
    pub def withMouseButtons(prev: Set[GameEngine.MouseButton], held: Set[GameEngine.MouseButton], frame: Frame): Frame =
        let clicked = Set.difference(held, prev);
        { mouseButtons = held, mouseClickedButtons = clicked,
          mouseDown = Set.memberOf(GameEngine.MouseButton.Left, held),
          mouseClicked = Set.memberOf(GameEngine.MouseButton.Left, clicked) | frame }

    /// 0 サブステップのフレームで捨てられそうになったエッジのバッファ。エッジは prev との
    /// 差分なので、同じ押下は次の実フレームでは二度と立たない — 消費されるまでここに
    /// 残し、最初のサブステップが来た瞬間に合流させる（fixedDt がフレーム間隔より
    /// 長い構成でも入力を取り逃さないためのバッファ）。
    pub type alias PendingEdges = {
        justPressed = Set[GameEngine.Key],
        mouseClicked = Bool,
        mouseClickedButtons = Set[GameEngine.MouseButton],
        mouseMoved = Bool,
        wheel = Float64,
        mouseDelta = Vec2.Vec2
    }

    /// withFixedStep がフレームをまたいで持ち回す状態（持ち越し秒 + 未消費エッジ）。
    /// 可変 dt（fixedStep = None）のゲームでは常に初期値のまま動かない。
    /// real は実時間の時計（advanceFrame が毎フレーム進め、Frame#realNow に置く）。physicsCarry は addPhysics2d の物理の貯め（遊びの時計のナノ秒・跳んだコマで 0）。
    pub type alias StepState = { carry = Float64, pending = PendingEdges, real = Clock.Clock[Clock.Real], physicsCarry = Int64, ui = UiHost.UiSession }

    /// 起動直後の StepState（貯金ゼロ・未消費エッジなし）。
    pub def freshStepState(): StepState =
        { carry = 0.0, pending = App.Internal.Frame.noPending(), real = Clock.start(), physicsCarry = 0i64, ui = UiHost.freshSession() }

    /// 1 実フレームぶんの updateSystems 適用。fixedStep 未指定なら現行どおり frame を 1 回
    /// そのまま流すだけ（挙動不変・pending も動かない）。指定していれば fixedSteps で回数を決め、取り置いたエッジを合流した Frame（dt は固定値）で 0〜5 回サブステップする
    /// （2 回目以降は suppressEdges でエッジを消す）。0 回のフレームは World をそのまま返し、合流済みエッジを次フレームへ取り置く —
    /// そうしないと prev 差分ゆえ二度と立たないエッジがそのまま失われる。系より先に、実時間の時計（Frame#realNow に置く）と addClock の時計を実時間の dt で 1 回進める
    /// （刻みが 0 回のフレームも進む —— 止めていないのに時計が止まると、次のフレームで区間が飛ぶ）。
    pub def advanceFrame(app: App[w, ef], frame: Frame, state: StepState, world: w): (w, StepState) \ ef =
        App.Internal.Frame.advance(app, frame, state, world)

    /// trace の 1 フレーム: そのフレームの入力・進める前後の World・鳴らす一発の音（同じ名前は 1 つ）・
    /// 鳴り続けていてほしい音の宣言。
    pub type alias TraceStep[w] = { frame = Frame, before = w, after = w, sounds = List[String], sustained = List[Sustain] }

    /// 画面を開かずに、frames を 1 つずつ実機と同じ経路（advanceFrame → audio → sustained）へ流し、
    /// 各フレームの前後を先頭から返す。性質テスト（PropertyTest）と、音の決まりのテストの土台。
    /// 固定刻み（withFixedStep）も実機と同じく効く。Doc の読み直し・F8・ミキサーは通さない。
    pub def trace(app: App[w, ef], frames: List[Frame], w0: w): List[TraceStep[w]] \ ef =
        let (_, _, newestFirst) = frames |> List.foldLeft((acc, frame) -> {
            let (state, world, out) = acc;
            let (step, nextState) = traceFrame(app, frame, state, world);
            (nextState, step#after, step :: out)
        }, (freshStepState(), w0, Nil));
        List.reverse(newestFirst)

    /// trace の 1 フレーム分。次のフレームの入力を World から組む道具（PropertyTest）はこれを回す。
    pub def traceFrame(app: App[w, ef], frame: Frame, state: StepState, world: w): (TraceStep[w], StepState) \ ef =
        let r = rec(app);
        let derive = App.Internal.RecFields.soundOf(r)#audio;
        let declare = App.Internal.RecFields.soundOf(r)#sustained;
        let (after, nextState) = advanceFrame(app, frame, state, world);
        let sounds = List.distinct(List.append(derive({ before = world, after = after }), nextState#ui#sounds));
        ({ frame = { realNow = Clock.nowOf(nextState#real) | frame }, before = world, after = after, sounds = sounds, sustained = declare(after) }, nextState)

    /// view 由来の絵（world）に camera（center と zoom。等倍は 1.0）を掛け、hud の絵を後ろに繋ぐ。hud には掛けない。center = None でも zoom ≠ 1.0 なら画面中央
    /// （design/2 の world 点）を軸に寄り引きする（withZoom だけ繋いだゲームと同じ規則）。2 つの絵は同型のリストなので record で名前渡しにして取り違えを防ぐ。
    /// hud の z は HUD の範囲（ZBand.liftHud）へ持ち上げる — world がどれだけ大きい z を使っても（爆発 z=1000 等）、hud はその手前に出る。hud の中の前後は元の z の
    /// まま（0..ZBand.innerMax に clamp）。world 側の z には触らない。
    pub def composeScene(center: Option[Vec2.Vec2], zoom: Float64, design: Vec2.Vec2,
                         items: { world = List[Render.PlacedItem], hud = List[Render.PlacedItem] }): List[Render.PlacedItem] =
        let shifted = match App.Internal.Paint.zoomedCenter(center, zoom, design) {
            case None    => items#world
            case Some(c) => CameraRig.centerOn(c, zoom = zoom, design = design, items#world)
        };
        let lifted = items#hud |> List.map(placed ->
            { item = zMapped(ZBand.liftHud, placed#item) | placed });
        // hud が空のフレームで List.append に world 全件を cons し直させない。
        // world 側が空のときの分岐は要らない — append は第 1 引数が空なら O(1) で lifted を返す。
        if (List.isEmpty(lifted)) shifted
        else List.append(shifted, lifted)

    /// camera 中心と zoom から、画面に見えている world の矩形を出す（大きさ design/zoom。
    /// center = None かつ等倍なら design 全体）。view へ渡す ViewCtx の visible の源。
    /// composeScene と同じ正規化（zoomedCenter）を通るので、culling と絵は必ず一致する。
    pub def visibleOf(center: Option[Vec2.Vec2], zoom: Float64, design: Vec2.Vec2): Rect2.Rect2 =
        match App.Internal.Paint.zoomedCenter(center, zoom, design) {
            case Some(c) => CameraRig.visibleRect(c, zoom = zoom, design = design)
            case None    => { position = Vec2.zero(), size = design }
        }

    // ── 1 コマの絵の組み立てと、F8 で止めた画面の履歴 ──

    // WhyNot: sceneItems・resumePoint・worldAt を子（App.Internal.*）へ移さない — 子に置くと兄弟の子と App.RemoteDebug から使うのに
    //   pub が要り、ゲームから引ける。親に非 pub で置けば子からだけ引けて、外の mod からは E0237 で止まる。

    /// ViewCtx を 1 つ受けて、view・hudView・視差レイヤの絵に camera を掛けて 1 コマぶん並べる（窓なしで呼べる）。
    /// base の visible は層ごとに見えている矩形へ置き換わり、ほかの欄（字・知らせ・診断）はどの層にも同じ値で渡る。
    pub def buildSceneItems(app: App[w, ef], design: Vec2.Vec2, base: ViewCtx, world: w,
                            toItems: (ViewCtx, w) -> List[Render.PlacedItem] \ ef): List[Render.PlacedItem] \ ef =
        let layers = App.Internal.Paint.sceneLayers(app, design, base, UiHost.freshSession(), world, toItems);
        List.append(layers#world, layers#hud)

    /// withUi の画面の絵（buildSceneItems にも入っている）と、鍵の付いた部品の矩形。画面が無ければ空。
    pub def buildUiParts(app: App[w, ef], design: Vec2.Vec2, base: ViewCtx, world: w):
            { items = List[Render.PlacedItem], rects = List[(Ui.Key, Rect2.Rect2)] } \ ef =
        App.Internal.Paint.uiParts(app, design, base, UiHost.freshSession(), world)

    /// 1 コマの Pass の計画（withPassPlan の計画に withPostStack の Pass を足した物）と画面の絵（後がけを掛けた物）。
    /// 実機の毎コマと同じ物で、画面なしの描き出しが App から同じ絵を組む口。問題の知らせは base の warnOnce へ。
    /// generated = そのコマで GPU に置く作った絵（generatedTexturesOf）。RenderConfig#generated へそのまま載せる。
    pub def buildFrame(app: App[w, ef], design: Vec2.Vec2, base: ViewCtx, world: w,
                       toItems: (ViewCtx, w) -> List[Render.PlacedItem] \ ef):
            { plan = Render.PassPlan, items = List[Render.PlacedItem], generated = List[GeneratedTexture] } \ ef =
        let frame = App.Internal.Paint.buildFrame(app, design, base, UiHost.freshSession(), world, toItems);
        { plan = frame#plan, items = frame#items, generated = generatedTexturesOf(app, world) }

    /// 一時停止を抜ける地点: スクラブで表示していた瞬間の World を現在とし、
    /// 履歴とフレーム番号もそこを基準に数え直す（未来側の履歴は捨てる）。
    def resumePoint(anno: Annotate.State, history: List[w], world: w): { world = w, anno = Annotate.State, history = List[w] } =
        { world = worldAt(history, anno#scrub, world),
          history = List.drop(anno#scrub, history),
          anno = { frame = anno#frame - Int32.toInt64(anno#scrub) | Annotate.resetView(anno) } }

    /// 履歴の back フレーム前の World（範囲外なら fallback）。先頭が「停止した瞬間」。
    def worldAt(history: List[w], back: Int32, fallback: w): w =
        history |> List.drop(back) |> List.head |> Option.getWithDefault(fallback)

    /// 時間スクラブ用に持ち回す直近の World の数（60fps で約 30 秒）。
    /// World は不変値なので、保持しているのは共有構造への参照だけで軽い。
    /// flow の実行器も同じ数だけ持つ（rewind が F8 と同じ所まで戻れるように）。
    pub def historyLimit(): Int32 = 1800

    // ── ランナー: 起動して、閉じるまで回す ──

    // 開発の道具の組の中身: App を受けて、ループが呼ぶフックの組を作る関数。
    // WhyNot: 道具の組を record のまま pub にしない — 外で組めると、道具のフックを直に書いたゲームが App の中の型に縛られる。
    enum DevToolsFactory[w: Type, efTools: Eff](App[w, {}] -> App.Internal.DevTools.Hooks[w, {}, efTools])

    /// 開発の道具（リモートデバッグの命令口・ゲームの名簿・flow の記録・ヒッチの見張り・Doc の保存検知・F8 の注釈の書き出し・
    /// 環境変数の表）の組。App.DevTools.none()（道具なし）か App.DevTools.desktop(env)（デスクトップの道具）で作り、
    /// launchWithDevTools へ渡す。efTools は道具が加える機種の effect（デスクトップは Platform.Annotation・道具なしは {}）。
    pub type alias DevTools[w: Type, efTools: Eff] = DevToolsFactory[w, efTools]

    /// デスクトップの道具の組。captured = App を組む間に読んだファイルの中身（flow の記録の start の行に載せる。控えていなければ None）。
    def desktopTools(env: Map[String, String], captured: Option[Map[String, Flow.File]]): DevTools[w, Platform.Annotation] =
        DevToolsFactory.DevToolsFactory(app -> App.Internal.DevTools.desktopOf(env, captured, app))

    /// App を実機で走らせる。startup を 1 回だけ畳み込み、いま押されているキーを prev の
    /// 種にしてループへ入る（起動時にすでに押されているキーは、一度離すまでエッジにならない）。
    ///
    /// 受けるのは系と View が純粋な App（App[w, {}]）だけ。系が外の世界に触れないことを型で守る
    /// （ゲームの src の unsafe と、effect を消す unchecked_cast は lint-forbid が止める）。
    /// effect を持つ App は画面なしの道（App.trace・App.traceFrame・flow）とテストで流す。
    /// 機種の effect（Platform.Services と Platform.Annotation）と Fs は Main が `with` で明示的に張る。
    /// 開発の道具はデスクトップの組（App.DevTools.desktop）: デバッグ有効（withDebug）かつ環境変数 DEBUG_HTTP_PORT があれば、
    /// リモートデバッグの HTTP エンドポイントも一緒に立ち上がる（例: `DEBUG=1 DEBUG_HTTP_PORT=7777 flix run`）。
    /// 組み終えた App を渡すこの形では、flow を記録する起動は Doc を読み直して start の行に載せる（App.loadAndLaunch は読み直さない）。
    pub def launch(app: App[w, {}]): Unit \ (Platform.Services + Platform.Annotation + LoadProgress + Fs.FileRead + Fs.FileWrite + IO) =
        launchWithDevTools(App.DevTools.desktop(ProcessEnv.snapshot()), app)

    /// loadApp で App を組んで launch する。flow を記録する起動では、loadApp が Fs.FileRead で読んだ中身を start の行に載せ、
    /// Doc を読み直さない。loadApp の中の効果（LoadProgress など）は、外の handler が受ける。組んだ App は launch と同じく純粋な物だけ。
    pub def loadAndLaunch(loadApp: Unit -> App[w, {}] \ ef2): Unit \ (ef2 + Platform.Services + Platform.Annotation + LoadProgress + Fs.FileRead + Fs.FileWrite + IO) =
        let env = ProcessEnv.snapshot();
        // WhyNot: 記録しないと env で分かる起動で中身を控えない — 3D の形などの大きな字を、起動の World が決まるまで抱えることになる。
        if (not isDebug(env) or Option.isEmpty(Flow.Record.pathOf(env))) launchWithDevTools(App.DevTools.desktop(env), loadApp())
        else {
            let (app, read) = Flow.Record.captureReads(loadApp);
            launchWithDevTools(desktopTools(env, Some(read)), app)
        }

    /// 開発の道具の組を選んで App を実機で走らせる（launch はデスクトップの道具の組でこれを呼ぶ）。
    /// 道具を持たない起動（ブラウザ版の入口など）は `App.launchWithDevTools(App.DevTools.none(), app)` と書く:
    /// 命令口・記録・名簿・ヒッチの見張り・保存検知・F8 の注釈の書き出しのコードへ呼び出しが届かず、Platform.Annotation も要らない。
    /// 道具なしでは環境変数を読まないので、START も効かない（いつも先頭の始まりから）。F8 で止めて囲んでも注釈は書き出さない。
    /// 道具なしの入口では App.debugFromEnv も呼ばない（環境変数を読む JVM の API（System.getenv）が残る）。withDebug は値で渡す。
    /// ループの前に LoadProgress.downloads() を 1 回受け取り、ブラウザ版で届いていない後回しの物を使うコマを出さずに待つ（デスクトップでは待たない）。
    pub def launchWithDevTools(tools: DevTools[w, efTools], app: App[w, {}]): Unit \ (efTools + Platform.Services + LoadProgress + Fs.FileRead + Fs.FileWrite + IO) =
        let DevToolsFactory.DevToolsFactory(attach) = tools;
        let downloads = LoadProgress.downloads();
        App.Internal.Runner.runLoop(app, attach(app), Some(downloads), (done, total) -> LoadProgress.report("preload3d", done, total))

    /// 純粋な App[w, {}] にフレーム境界の WebSocket 連携を繋いで実機起動する。
    pub def launchWithNet(netStep: (Frame, WebSocket.NetInput, w) -> (w, List[WebSocket.NetCommand]), app: App[w, {}]): Unit \ (Platform.Services + Platform.Annotation + LoadProgress + Fs.FileRead + Fs.FileWrite + WebSocket.Client + IO) =
        launchWithNetAndDevTools(App.DevTools.desktop(ProcessEnv.snapshot()), netStep, app)
    /// 開発の道具の組を選んで純粋な App[w, {}] に WebSocket 連携を繋いで起動する（ブラウザ版は App.DevTools.none()）。
    pub def launchWithNetAndDevTools(tools: DevTools[w, efTools], netStep: (Frame, WebSocket.NetInput, w) -> (w, List[WebSocket.NetCommand]), app: App[w, {}]): Unit \ (efTools + Platform.Services + LoadProgress + Fs.FileRead + Fs.FileWrite + WebSocket.Client + IO) =
        let DevToolsFactory.DevToolsFactory(attach) = tools; App.Internal.Net.runWithNet(attach(app), netStep, app)

    /// 系の中で IO を測る bench のための launch（effect を持つ App も受ける）。ゲームからは呼ばない（lint-forbid が止める）。
    pub def launchForBench(app: App[w, ef]): Unit \ (ef + Platform.Services + Fs.FileRead + Fs.FileWrite + IO) =
        App.Internal.Runner.runLoop(app, App.Internal.DevTools.none(), None, (_, _) -> ())
    /// 描画物の重なり順（zIndex）を f で写す（HUD 合成用）。
    def zMapped(f: Int32 -> Int32, item: Render.Item): Render.Item = match item {
        case Render.Item.Sprite(s)  => Render.Item.Sprite({ zIndex = f(s#zIndex) | s })
        case Render.Item.Text(x)    => Render.Item.Text({ zIndex = f(x#zIndex) | x })
        case Render.Item.Styled(s)  => Render.Item.Styled({ zIndex = f(s#zIndex) | s })
        case Render.Item.Box(b)     => Render.Item.Box({ zIndex = f(b#zIndex) | b })
        case Render.Item.Poly(p)    => Render.Item.Poly({ zIndex = f(p#zIndex) | p })
        case Render.Item.Shader(s)  => Render.Item.Shader({ zIndex = f(s#zIndex) | s })
        case Render.Item.Scene3d(s) => Render.Item.Scene3d({ zIndex = f(s#zIndex) | s })
        case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ zIndex = f(g#zIndex) | g })
        case Render.Item.Clipped(c) => Render.Item.Clipped({ inner = zMapped(f, c#inner) | c })
    }
}
