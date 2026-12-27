// App.Internal.RecFields — App.Rec の欄に置く関数と大きな record を包む enum と、中を取り出す def。ゲームからは呼ばない。
// WhyNot: 欄を Rec に平らに並べない — Rec は App を受ける def のどれもが開くので、約 60 欄の型の木を特殊化ごとに作り直し、Monomorph が重くなる。役目ごとの束を enum で包むと Rec は 11 欄になる。
// WhyNot: 関数の型のまま Rec に並べない — ViewCtx・Frame の欄が Rec の型の木に何度も展開され、Rec を通す def の型検査と Monomorph が重くなる。
pub mod App.Internal.RecFields {
    /// 選ばれている部品。index = 鍵が同じ部品を見分ける箱の番号・row = 一覧の行に乗っている時の (一覧の名前, 行の番号)。
    /// App.Rec の sim の欄: World を進める宣言（初期 World・系・読み直し・終了判定・固定刻み・物理・時計）。
    pub type alias SimFields[w: Type, ef: Eff] = {
        init = Vec2.Vec2 -> w \ ef,                                // design 解像度 → 出発点の World（launch が画面サイズを渡して呼ぶ）
        startupSystems = List[w -> w \ ef],                        // 起動時に 1 回だけ・追加順
        updateSystems = SystemsOf[w, ef],                // 毎フレーム・追加順
        reload = Option[(GameEngine.Key, w -> w \ {Fs.FileRead})], // ホットリロード（キーと、ファイル読みの副作用）
        watch = List[(String, w -> w \ {Fs.FileRead})],            // 保存検知のホットリロード（パスと関数）の列・追加順
        reloadPaths = Option[List[String]],                        // freshWorld の読み直しが読む Doc のパス（自前の reloadOn で分からない時は None）
        quit = QuitFn[w, ef],                            // 終了判定（既定 = Escape のエッジ）
        // 窓の閉じるボタン（OS の閉じる要求）を World へ知らせる関数。None = 押したらすぐ終わる（既定）。
        // Some の間は窓を閉じず、閉じるかはゲームが quit（quitWhen）で決める（withCloseRequest）。
        closeRequest = Option[w -> w \ ef],
        // 物理・当たり判定を実時間でなく固定量子で進めたいゲームの刻み幅（秒）。None = 可変 dt
        // のまま（既定・全既存ゲームはこちら）。withFixedStep で有効化する（詳細は同関数を参照）。
        fixedStep = Option[Float64], physics = Option[App.Internal.Physics.Hook[w]], // physics = addPhysics2d の物理の step（物理だけの貯めで回す）
        // 遊びの時計（addClock で宣言）を 1 フレームぶん進める関数の列・追加順。引数は実時間の dt。
        clocks = List[(Float64, w) -> w],
        // World 全体の要約（expect world=）を取る前に、記録の外から来る値を決まった値へ置き換える（withWorldSummaryMask）。
        summaryMask = w -> w
    }

    pub enum SimOf[w: Type, ef: Eff](SimFields[w, ef])

    pub def simOf(r: App.Rec[w, ef]): SimFields[w, ef] = match r#sim { case SimOf.SimOf(x) => x }

    /// r の sim の欄を f で置き換えた Rec。
    pub def mapSim(f: SimFields[w, ef] -> SimFields[w, ef], r: App.Rec[w, ef]): App.Rec[w, ef] = { sim = SimOf.SimOf(f(simOf(r))) | r }

    /// App.Rec の look の欄: 絵の宣言（View・Pass・後がけ・カメラ・視差・HUD・静的な層・タイルの層・アトラス）。
    pub type alias LookFields[w: Type, ef: Eff] = {
        // World を (置き場所, 見せたい物) の列へ投影する。None のゲームは App に描画させず自分の
        // システム内で描く（タイルマップ等の複数チャンネルを直接組むゲーム向け）。
        view = Option[ViewFn[w, ef]],
        // 本編より先にレンダーターゲットへ描く計画（列は追加順に描く・名前ごとの倍率）。各ターゲットは名前の
        // テクスチャになり、view から Render.sprite(名前, z) で貼れる。カメラ・zoom は
        // 掛からない（ターゲットの中は常に design 座標そのまま — カメラを効かせたい絵は
        // view と同じ composeScene をゲーム側で通してから渡す）。
        passes = w -> Render.PassPlan \ ef,
        // 画面全体の後がけ（withPostStack）。View が返す絵に掛け、HUD とデバッグの重ねには掛けない。
        postStack = Option[PostStackFn[w, ef]],
        screenClear = Color,                                       // 画面の地の色（実機の起動で project.json の clearColor・後がけの場面の Pass を消す色の既定）
        // World から「画面中央に映したい world 座標」を導く。None = カメラなし（view の座標が
        // そのまま画面座標）。view = None のゲームでは効かない。追従・クランプ・シェイクは
        // ゲーム側システムの責務（導いた値をここで返すだけ）。
        camera = Option[w -> Vec2.Vec2 \ ef],
        // World から寄り引き倍率を導く（大きいほど寄る）。None = 等倍。camera と別フィールドの
        // 合成: camera だけ・zoom だけ・両方、どの組み合わせでも効く（zoom だけなら画面中央に寄る）。
        zoom = Option[w -> Float64 \ ef],
        // camera が映してよい world の矩形（レベルの端で止める）。None = 制限なし。
        // 見えている範囲（design/zoom）がこの矩形を出ないよう center が収められる。
        cameraBounds = Option[w -> Rect2.Rect2 \ ef],
        // 視差レイヤ（factor, view）の列・追加順。camera の動きに factor を掛けた速さで流れる
        // world 空間の絵（factor 0.3 の遠景など）。主 view より先に並ぶが、重なりは zIndex が決める。
        parallaxLayers = List[(Float64, ViewFn[w, ef])],
        // カメラを掛けずに描く絵（スコア等の HUD）。合流時に z が HUD の範囲（ZBand.liftHud）へ
        // 持ち上がるので、world の z に関わらず必ず手前。zIndex が決めるのは HUD の中の前後だけ。
        hudView = Option[ViewFn[w, ef]],
        // App.withUi の画面と、そのテーマ（無ければ開発用の見た目）。hudView の上に描く。
        ui = Option[UiHost.Screen[w, ef]], uiTheme = Option[w -> UiTheme.Theme \ ef],
        // design の外（レターボックス・ピラーボックス）を塗る絵。design の大きさに描いた絵を、描き手が窓いっぱいに広げて余りへ塗る。
        letterboxView = Option[ViewFn[w, ef]],
        // 「1 度だけ GPU に生成して使い回す静的な絵」の層の宣言（無ければ None・層ごとの欄は StaticLayerSpec）。純粋関数に限るのは renderCommands の op を効果多相にしないため（静的な絵は World の
        // 純粋な投影から作れる）。
        staticLayers = Option[w -> List[App.StaticLayerSpec]],
        preload3d = Option[Preload3dOf[w]], autoPreload3d = App.AutoPreload3d, // withPreload3d の宣言と、withAutoPreload3d の見せ方
        // 「1 度だけ GPU に生成して 1 draw call で敷くタイルの層」の宣言（無ければ None）。
        // Spec の key が変わるとエンジンが作り直す。純粋関数に限る理由は staticLayer と同じ。
        // タイル層は動的な絵より必ず奥に描かれる — キャラを隠す絵（屋根・庇）は置けない。
        tileLayers = Option[w -> List[TileLayerSpec]],
        // ドット絵を生成したアトラス（1 体 = 1 枚のクアッドで描くための下ごしらえ）。
        // 毎フレーム「同じ key なら何もしない」で呼ばれるので、生成する仕事は World 側で 1 度だけ
        // 済ませ、ここは生成結果を渡すだけにする。
        spriteAtlases = w -> List[App.AtlasUpload],
        // コードで作った画素（withGeneratedTextures）。spriteAtlases と同じ一覧へ流れて、同じ寿命で GPU に置かれる。
        generatedTextures = w -> List[App.GeneratedTexture],
        // カメラを何 px の升目に吸着させるか（0 = 吸着しない）。ドット絵のゲームは 1 にする。
        // World から読むので、Doc を保存して値が変わればその場で効く。
        pixelSnap = w -> Float64
    }

    pub enum LookOf[w: Type, ef: Eff](LookFields[w, ef])

    pub def lookOf(r: App.Rec[w, ef]): LookFields[w, ef] = match r#look { case LookOf.LookOf(x) => x }

    /// r の look の欄を f で置き換えた Rec。
    pub def mapLook(f: LookFields[w, ef] -> LookFields[w, ef], r: App.Rec[w, ef]): App.Rec[w, ef] = { look = LookOf.LookOf(f(lookOf(r))) | r }

    /// App.Rec の sound の欄: 音の宣言（一発の音・鳴り続ける音・ミキサー）。
    pub type alias SoundFields[w: Type, ef: Eff] = {
        audio = { before = w, after = w } -> List[String] \ ef,    // 1 フレームの前後から鳴らす音名を導く
        // 「このフレームで鳴り続けていてほしい音」の宣言。宣言が続く間は鳴り続け、消えたフレームで
        // 止まる（風・雨・炎・機械の唸り・足音のループ）。毎フレーム音量と高さを与えられる。
        sustained = w -> List[App.Sustain] \ ef,
        // 音の通り道（AudioMixer）。None の間は音を名前のまま鳴らす（バス・ダッキング・間引きなし）。
        mixer = Option[MixerFn[w, ef]]
    }

    pub enum SoundOf[w: Type, ef: Eff](SoundFields[w, ef])

    pub def soundOf(r: App.Rec[w, ef]): SoundFields[w, ef] = match r#sound { case SoundOf.SoundOf(x) => x }

    /// r の sound の欄を f で置き換えた Rec。
    pub def mapSound(f: SoundFields[w, ef] -> SoundFields[w, ef], r: App.Rec[w, ef]): App.Rec[w, ef] = { sound = SoundOf.SoundOf(f(soundOf(r))) | r }

    pub enum StatusFieldsOf[w: Type, ef: Eff](List[(String, w -> String \ ef)])

    pub def statusFieldsList(sf: StatusFieldsOf[w, ef]): List[(String, w -> String \ ef)] = match sf {
        case StatusFieldsOf.StatusFieldsOf(xs) => xs
    }

    pub enum LiveEventsOf[w: Type, ef: Eff](List[{ before = w, after = w } -> List[App.LiveEvent] \ ef])

    pub def liveEventsList(le: LiveEventsOf[w, ef]): List[{ before = w, after = w } -> List[App.LiveEvent] \ ef] = match le {
        case LiveEventsOf.LiveEventsOf(xs) => xs
    }

    /// App.Rec の tools の欄: 開発の道具が読む宣言（注釈・1 行サマリ・リモートの描き出しと撮影とハンドラ・指紋）。
    pub type alias ToolsFields[w: Type, ef: Eff] = {
        // 注釈の矩形（デザイン座標）と表示中の瞬間の World からテキストを組む。
        // 注釈チケットに world.json として同梱され、リモートデバッグの view=full にもなる。
        worldDump = Option[(Rect2.Rect2, w) -> String \ ef],
        // 注釈チケットの README 冒頭に載せる「その瞬間の文脈」（場面・台本の行・z の層の名前）。
        annotationContext = Option[AnnotationFn[w, ef]],
        // 対話枠の z 範囲（App.withDialogueLayers で登録。Annotate.Hit は変えずに objectsJson で role="dialogue" を導出）。
        dialogueZ = List[(Int32, Int32)],
        // World の 1 行サマリ。リモートデバッグ（HTTP）の view=status と trace の源。
        statusLine = Option[w -> String \ ef],
        // 構造化ステータス欄（App.addStatusField で登録。withStatusLine は "_legacy" のみ差し替え）。
        statusFields = StatusFieldsOf[w, ef],
        // 構造化ライブイベント生産者の列（App.addLiveEvents で追記）。
        liveEvents = LiveEventsOf[w, ef],
        // リモートデバッグ（HTTP）の POST /render が実行する「描き出しの実体」。Docs から決定的な
        // 場面を組み立てて PNG に描き出し、そのファイルパスの列を返す（各ゲームの SceneRender.all の
        // 中身を、温まった JVM で実行するだけ）。走行中のプレイ状態には一切触れないこと。
        // None のゲームへの /render は「未対応」の応答になる（Studio はそれでフォールバック）。
        remoteRender = Option[Unit -> List[String] \ IO],
        // 渡した World を 1 枚の PNG に描き、そのパスを返す（onShotRequest で足す）。リモートデバッグの
        // view=shot（/step・/start・/state）と窓なしのゲームが使う。None なら未対応の応答。
        shot = Option[w -> String \ IO],
        // リモートデバッグ（HTTP）の任意パスに応える、ゲーム登録のハンドラ（onRequest で足す）。
        // (パス, (クエリ, World) -> Ok(次の World) / Err(理由)) の列。既定ルートに無いパスだけが
        // ここへ来て、パスの完全一致・登録順の先勝ちで 1 本選ばれる。
        remoteHandlers = List[(String, (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead})],
        // World の指紋の元の文字（withFingerprint）。記録の 60 フレームごとの expect fp= と、再生の食い違いの指し示し。
        fingerprint = Option[w -> String],
        // モバイルブラウザの VirtualPad プリセット名（withTouchPreset）。ネイティブ・ヘッドレスでは no-op。
        touchPresetOf = Option[w -> String \ ef]
    }

    pub enum ToolsOf[w: Type, ef: Eff](ToolsFields[w, ef])

    pub def toolsOf(r: App.Rec[w, ef]): ToolsFields[w, ef] = match r#tools { case ToolsOf.ToolsOf(x) => x }

    /// r の tools の欄を f で置き換えた Rec。
    pub def mapTools(f: ToolsFields[w, ef] -> ToolsFields[w, ef], r: App.Rec[w, ef]): App.Rec[w, ef] = { tools = ToolsOf.ToolsOf(f(toolsOf(r))) | r }

    /// App.Rec の loading の欄: 後回しの素材とブラウザ版の待ちの宣言。
    pub type alias LoadingFields[w: Type] = {
        // 後回しの素材を区切って読む step（withBackgroundLoad・withMissingAssets）の列・追加順。実機のふつうのコマに 1 回、
        // 進める前の World へ当てる。引数はこのコマの予算（decodeBudget）。
        backgroundSteps = List[(LoadProgress.DecodeBudget, Float64, w) -> App.Internal.BackgroundLoad.StepResult[w] \ {IO, Fs.FileRead}],
        // このコマに後回しの素材を解いてよい量を World から導く（withDecodeBudget）。全部の backgroundSteps が同じ値を受ける。
        decodeBudget = w -> LoadProgress.DecodeBudget,
        // ブラウザ版で届いていない物を App が待つ間の替え口（withLoadWait・withLoadingIndicator・withLoadGate・withLoadWaitCancelKeys）。
        loadWaitView = Option[(Option[LoadProgress.LoadWait], w) -> w],
        loadingIndicator = App.LoadingIndicator, loadGate = Option[w -> List[String]], loadWaitCancelKeys = Option[Set[GameEngine.Key]]
    }

    pub enum LoadingOf[w: Type](LoadingFields[w])

    pub def loadingOf(r: App.Rec[w, ef]): LoadingFields[w] = match r#loading { case LoadingOf.LoadingOf(x) => x }

    /// r の loading の欄を f で置き換えた Rec。
    pub def mapLoading(f: LoadingFields[w] -> LoadingFields[w], r: App.Rec[w, ef]): App.Rec[w, ef] = { loading = LoadingOf.LoadingOf(f(loadingOf(r))) | r }

    /// App.Rec の window の欄: 窓とマウスの矢印の宣言。
    pub type alias WindowDeclFields[w: Type] = {
        // 毎フレームの「マウスの矢印をどう見せたいか」の宣言（withCursor）。None = App は触らない（F8 の十字だけ）。
        cursor = Option[w -> App.CursorSpec],
        // 毎フレームの「窓をフルスクリーンにしたいか」の宣言（withFullscreen）。None = App は触らない。
        fullscreen = Option[w -> Bool],
        // 毎フレームの「マウスを窓にキャプチャしたいか」の宣言（withMouseCapture）。None = App は触らない（F8 で放すだけ）。
        mouseCapture = Option[w -> Bool],
        // 「指を引く操作をゲームが受けるか」の宣言（withTouchDrag）。
        touchDrag = Option[w -> Bool],
        // 毎フレームの「画面の縮小サムネイルを PNG 保存したいか」の宣言（withThumbnailCapture）。
        thumbnailCapture = Option[w -> Option[App.ThumbnailRequest]]
    }

    pub enum WindowDeclOf[w: Type](WindowDeclFields[w])

    pub def windowOf(r: App.Rec[w, ef]): WindowDeclFields[w] = match r#window { case WindowDeclOf.WindowDeclOf(x) => x }

    /// r の window の欄を f で置き換えた Rec。
    pub def mapWindowDecl(f: WindowDeclFields[w] -> WindowDeclFields[w], r: App.Rec[w, ef]): App.Rec[w, ef] = { window = WindowDeclOf.WindowDeclOf(f(windowOf(r))) | r }

    /// App.Rec の scenes の欄: 外への出力・始まりの登録簿・描き出しの場面・flow の語彙。
    pub type alias ScenesFields[w: Type] = {
        // 鍵が変わったフレームに 1 回書く外への出力（addOutput・withDocTable）の列・追加順。
        outputs = List[App.Output[w]],
        // 始まりの登録簿（withStarts）。START・/start・flow の start・テストが名前で場面を組む。
        starts = List[App.Start[w]],
        // 描き出しの場面の始まり（withShots）。名前は shot:<場面> で引く（starts の一覧と先頭には混ぜない）。
        shots = List[App.Start[w]],
        // flow（e2e/<名前>.flow）の語彙の表: 役・問い・名前付きの操作・入力を受けられるか・返事の通し番号（withFlow）。
        flow = FlowOf[w]
    }

    pub enum ScenesOf[w: Type](ScenesFields[w])

    pub def scenesOf(r: App.Rec[w, ef]): ScenesFields[w] = match r#scenes { case ScenesOf.ScenesOf(x) => x }

    /// r の scenes の欄を f で置き換えた Rec。
    pub def mapScenes(f: ScenesFields[w] -> ScenesFields[w], r: App.Rec[w, ef]): App.Rec[w, ef] = { scenes = ScenesOf.ScenesOf(f(scenesOf(r))) | r }

    /// App.Rec の欄に置く View の関数（view・hudView・letterboxView・parallaxLayers）。中の関数は viewFnOf で取り出す。
    pub enum ViewFn[w: Type, ef: Eff]((App.ViewCtx, w) -> List[Render.PlacedItem] \ ef)

    pub def viewFnOf(f: ViewFn[w, ef]): (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef = match f { case ViewFn.ViewFn(g) => g }

    /// App.Rec の postStack の欄（withPostStack）。包む理由は ViewFn と同じ。
    pub enum PostStackFn[w: Type, ef: Eff](App.Internal.Paint.PostInput[w] -> App.Internal.Paint.FramePlan \ ef)

    pub def postStackFnOf(f: PostStackFn[w, ef]): App.Internal.Paint.PostInput[w] -> App.Internal.Paint.FramePlan \ ef = match f { case PostStackFn.PostStackFn(g) => g }

    /// App.Rec の preload3d の欄（withPreload3d）。包む理由は ViewFn と同じ。
    pub enum Preload3dOf[w](App.Preload3d[w])

    pub def preload3dPlanOf(p: Preload3dOf[w]): App.Preload3d[w] = match p { case Preload3dOf.Preload3dOf(plan) => plan }

    /// App.Rec の updateSystems の欄（addSystem）。包む理由は ViewFn と同じ（App.Frame の欄が展開される）。中は updateSystemsOf で取り出す。
    pub enum SystemsOf[w: Type, ef: Eff](List[(App.Frame, w) -> w \ ef])

    pub def updateSystemsOf(r: App.Rec[w, ef]): List[(App.Frame, w) -> w \ ef] = match simOf(r)#updateSystems { case SystemsOf.SystemsOf(l) => l }

    /// App.Rec の quit の欄（quitWhen）。包む理由は SystemsOf と同じ。
    pub enum QuitFn[w: Type, ef: Eff]((App.Frame, w) -> Bool \ ef)

    pub def quitOf(r: App.Rec[w, ef]): (App.Frame, w) -> Bool \ ef = match simOf(r)#quit { case QuitFn.QuitFn(f) => f }

    /// App.Rec の flow の欄（withFlow）。包む理由は ViewFn と同じ。
    pub enum FlowOf[w](Flow.Table[w])

    pub def flowOf(r: App.Rec[w, ef]): Flow.Table[w] = match scenesOf(r)#flow { case FlowOf.FlowOf(t) => t }

    /// App.Rec の mixer の欄（withMixer）。包む理由は ViewFn と同じ。
    pub enum MixerFn[w: Type, ef: Eff](w -> AudioMixer.Mixer \ ef)

    pub def mixerOf(r: App.Rec[w, ef]): Option[w -> AudioMixer.Mixer \ ef] = Option.map(match MixerFn.MixerFn(f) -> f, soundOf(r)#mixer)

    /// App.Rec の annotationContext の欄（withAnnotationContext）。包む理由は ViewFn と同じ。
    pub enum AnnotationFn[w: Type, ef: Eff](w -> Annotate.Table \ ef)

    pub def annotationContextOf(r: App.Rec[w, ef]): Option[w -> Annotate.Table \ ef] = Option.map(match AnnotationFn.AnnotationFn(f) -> f, toolsOf(r)#annotationContext)
}
