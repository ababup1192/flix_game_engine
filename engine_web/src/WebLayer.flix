// WebLayer — ブラウザ版の handler 一式（LwjglLayer と同じ役）。canvas の WebGL2 へ同じ塗りのコア（RenderPaint）で描き、
// キー・マウス・音・時計を fge.web（JS を閉じ込めた Java）から受ける。ゲームのループは止まる形のまま回り、
// presentFrame でブラウザの描き替え（requestAnimationFrame）まで待つ間だけブラウザへ手を返す。
// 利用例（web/WebMain.flix）: `run { ... App.launchWithDevTools(WebLayer.devTools(), app) } with WebLayer.withProject(".") with WebFs.runFileRead with WebFs.runFileWrite`
// Scene3d を描くゲームは withProject の代わりに withProject3d を使う。
// WhyNot: 開発の道具（注釈・RemoteDebug・Doc の監視）の handler を持たない — ブラウザ版は配る出力先の 1 つで、開発はデスクトップでする。
pub mod WebLayer {
    import java.util.Objects
    import fge.gl.GlConst
    import fge.gl.GlContext
    import fge.web.AnimationFrame
    import fge.web.AssetTable
    import fge.web.Browser
    import fge.web.Deferred
    import fge.web.Gamepads
    import fge.web.Keys
    import fge.web.Pointer
    import fge.web.WebAudio
    import fge.web.WebImages
    import fge.web.WebGl2
    import fge.web.webgpu.BrowserWebGpu
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.WebGpu
    import java.lang.System
    import java.lang.Throwable

    /// ブラウザ版の開発の道具の組。頁の URL のクエリを始まりの名前と引数として読む（読み方は App.DevTools.browser）。
    /// web/WebMain.flix で `App.launchWithDevTools(WebLayer.devTools(), app)` と渡す。
    pub def devTools(): App.DevTools[w, {}] \ IO =
        App.DevTools.browserWithTouch(pairUp(unsafe Read[Global] as IO { Array.toList(Browser.queryPairs()) }), name -> Browser.setTouchPreset(name))

    /// devTools に、頁へ 1 秒ごとの要約を渡し、頁が受けた RemoteDebug の要求を実行する口（telemetry）を足した組。
    /// 配る版には入れない: bin/fge export-web --telemetry が、作業フォルダに写した WebMain の `WebLayer.devTools()` か `App.DevTools.none()` をこれに書き換える（docs/live-device.md）。
    // WhyNot: devTools の中で頁の旗から選ばない — 閉包の class は new に届かなければ TeaVM が入れないので、選ぶ分岐があると配る版の wasm にも入る。
    pub def devToolsTelemetry(): App.DevTools[w, {}] \ IO =
        App.DevTools.browserWithTelemetryAndTouch(pairUp(unsafe Read[Global] as IO { Array.toList(Browser.queryPairs()) }),
            { due = _ -> Browser.telemetryDue(), send = json -> Browser.telemetryFrame(json),
              take = _ -> takeRemote(), reply = text -> Browser.telemetryReply(text) },
            name -> Browser.setTouchPreset(name))

    /// 公開用 Live Editor デモ向け（bin/fge export-web --with-live-editor）。telemetry の定期送信は行わず、許可された RemoteDebug 命令だけを受ける。
    pub def devToolsLiveDemo(): App.DevTools[w, {}] \ IO =
        let noDue: Unit -> Bool \ IO = _ -> checked_ecast(false);
        let noSend: String -> Unit \ IO = _ -> checked_ecast(());
        App.DevTools.browserWithTelemetryAndTouch(pairUp(unsafe Read[Global] as IO { Array.toList(Browser.queryPairs()) }),
            { due = noDue, send = noSend,
              take = _ -> takeLiveDemoRemote(), reply = text -> Browser.telemetryReply(text) },
            name -> Browser.setTouchPreset(name))

    def takeRemote(): Option[String] \ IO =
        let raw = Browser.telemetryTake();
        if (Objects.isNull(raw)) None else Some(raw)

    def takeLiveDemoRemote(): Option[String] \ IO =
        takeRemote() |> Option.filter(isAllowedLiveDemoRd)

    def isAllowedLiveDemoRd(raw: String): Bool =
        String.startsWith(prefix = "GET /state", raw)
        or String.startsWith(prefix = "GET /starts", raw)
        or String.startsWith(prefix = "GET /diag", raw)
        or String.startsWith(prefix = "POST /doc", raw)
        or String.startsWith(prefix = "POST /scrub", raw)
        or String.startsWith(prefix = "POST /halt", raw)
        or String.startsWith(prefix = "POST /resume", raw)
        or String.startsWith(prefix = "POST /step", raw)
        or String.startsWith(prefix = "POST /start", raw)
        or String.startsWith(prefix = "POST /flow", raw)

    /// WebGpuDevice をブラウザの navigator.gpu で受ける（PC の WebGpuDevice.runDawn と対）。
    /// 待つ所（adapter・device・読み戻し）は Java の中で待ち、f は止まる形のまま書く。
    pub def runBrowserWebGpu(f: Unit -> a \ ef): a \ (ef - WebGpuDevice) + IO =
        run f() with handler WebGpuDevice {
            def requestDevice(k) = k(openWebGpu())
        }

    def openWebGpu(): Result[String, WebGpu] \ IO =
        try {
            let gpu: WebGpu = checked_cast(BrowserWebGpu.open());
            Ok(gpu)
        } catch {
            case e: Throwable => Err("WebGPU の device を開けない: ${e.toString()}")
        }

    /// [鍵1, 値1, 鍵2, 値2, …] を (鍵, 値) の並びに。端の 1 つ余りは捨てる。
    def pairUp(flat: List[String]): List[(String, String)] = match flat {
        case key :: value :: rest => (key, value) :: pairUp(rest)
        case _                    => Nil
    }

    /// 1 秒に進めるコマの上限。速い画面（120Hz・165Hz）では描き替えを間引いてこの数に近づける（遊びの速さは dt で同じ・電池のため）。
    pub def tickRate(): Float64 = 60.0

    // WhyNot: 実行時の設定だけでは WebGPU のコードが wasm に残るため、export-web がゲーム別の fpkg で切り替える。
    def buildWebGpu(): Bool = true

    /// 2D のゲームの入口。3D の描き手を持たないので、Scene3d の場面は描かず初回に 1 回知らせる。
    // WhyNot: 2D の入口を withProject3d に寄せて 1 本にしない — ここから Render3d へ届くと、3D を使わないゲームの wasm まで太る。
    /// 既定は WebGPU で描く（使えなければ理由を console に出して WebGL2 で描く）。頁が ?fge=webgl2 で開かれていれば WebGL2 で描く。
    // WhyNot: 2D の入口で glb の Worker の輪へ入らない — glb の読み手まで 3D を使わないゲームの wasm に入る。頁は Worker の失敗を受けてメインで読む。
    pub def withProject(rootDir: String, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO + Fs.FileRead =
        if (WebLayer.Internal.GlbWorker.isWorker()) bug!("[glb-worker] WebLayer.withProject（2D の入口）は glb を Worker で解かない")
        else withProject2d(rootDir, f)

    def withProject2d(rootDir: String, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO + Fs.FileRead =
        let config = loadBootConfigOrBug(rootDir);
        let g = () -> recordDrawnTextures(f);
        if (buildWebGpu() and Browser.backendRequest() == "webgpu") withWebGpuOrGl((_, _) -> makeWarningRenderer(), (_, _, _) -> makeWarningScenes(), config, g)
        else withWeb((_, _) -> makeWarningRenderer(), config, g)

    /// Scene3d を描くゲームの入口。既定は 3D も WebGPU で描く（使えなければ理由を console に出して WebGL2 で描く）。頁が ?fge=webgl2 で開かれていれば WebGL2 で描く。
    /// 後から届く glb を解く Web Worker の中では、f を流さずに頼みを待つ輪へ入る（WebLayer.Internal.GlbWorker.serve）。
    pub def withProject3d(rootDir: String, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO + Fs.FileRead =
        if (WebLayer.Internal.GlbWorker.isWorker()) WebLayer.Internal.GlbWorker.serve()
        else withProject3dPage(rootDir, f)

    def withProject3dPage(rootDir: String, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO + Fs.FileRead =
        // 3D の描き手は環境変数を持たないブラウザでも System の property で試しの旗を読む（Render3d.ShadowMaps.isShadowCacheOff）。
        if (Browser.isShadowCacheOff()) discard System.setProperty("fge.shadowCacheOff", "1") else ();
        WebLayer.Internal.GlbWorker.warmUp();
        let config = loadBootConfigOrBug(rootDir);
        let shaders = WebLayer.Internal.WebShaderLibrary.provider();
        let makeRenderer = (gl, cfg) -> Render3d.GlRenderer.makeRendererWith(gl, cfg, Render3d.DrawMode.Instanced, shaders);
        let g = () -> recordSceneTextures(() -> recordDrawnTextures(f));
        if (buildWebGpu() and Browser.backendRequest() == "webgpu") {
            let makeScenes = (gpu, pasteLayout, imageLayout) ->
                Render3d.WebGpuRenderer.makeScenesWithPlatformImages(
                    config, { has = (key, width, height) -> BrowserWebGpu.hasPlatformImage(key, width, height),
                      copy = (key, texture) -> BrowserWebGpu.copyPlatformImage(gpu, key, texture) }, shaders, gpu, pasteLayout, imageLayout);
            withWebGpuOrGl(makeRenderer, makeScenes, config, g)
        } else withWeb(makeRenderer, config, g)

    /// 頁が旗 usedAssets か net:4g で開かれていれば、2D で描いた絵の名前（スプライト・MultiMesh2d の群れ・タイルマップ・絵つきの多角形・面が読む絵）を初めて出たコマで
    /// fge-web.js に記録する（書き出しの確かめが後回しの候補を出すのに読む）。描く命令はそのまま外の handler へ渡す。
    def recordDrawnTextures(f: Unit -> a \ ef): a \ (ef - Platform.Draw2d) + Platform.Draw2d + IO =
        let recording = Browser.isRecordingUsedAssets();
        let seen = unsafe Write[Global] as IO { Ref.fresh(Global, Set.empty()) };
        run f() with handler Platform.Draw2d {
            def renderCommands(sprites, tileMaps, polygons, staticLayers, k) = {
                if (recording) {
                    noteNewTextures(seen, List.map(DrawCmd.textureOf, sprites));
                    noteNewTextures(seen, List.map(t -> t#textureName, tileMaps));
                    noteNewTextures(seen, List.filterMap(p -> Option.map(t -> t#name, p#texture), polygons))
                } else ();
                Platform.Draw2d.renderCommands(sprites, tileMaps, polygons, staticLayers);
                k(())
            }
            def drawSurface(cmd, k) = {
                if (recording) noteNewTextures(seen, RenderPaint.Internal.TextureTable.textureNamesOf({ sprites = Nil, multiMeshes = Nil, surfaces = cmd :: Nil })) else ();
                Platform.Draw2d.drawSurface(cmd);
                k(())
            }
            def drawMultiMesh2d(cmd, k) = {
                if (recording) noteNewTextures(seen, RenderPaint.Internal.TextureTable.textureNamesOf({ sprites = Nil, multiMeshes = cmd :: Nil, surfaces = Nil })) else ();
                Platform.Draw2d.drawMultiMesh2d(cmd);
                k(())
            }
            def fillLetterbox(texture, k) = { Platform.Draw2d.fillLetterbox(texture); k(()) }
        }

    /// recordDrawnTextures の 3D 版。Scene3d の場面が読む絵の名前（材質・法線マップ・lightmap・ビルボード・環境マップ）を記録する。
    // WhyNot: 2D の入口（withProject）に入れない — 材質の絵の名前を引き出す関数まで、3D を使わないゲームの wasm に入る。
    def recordSceneTextures(f: Unit -> a \ ef): a \ (ef - Platform.Draw3d) + Platform.Draw3d + IO =
        let recording = Browser.isRecordingUsedAssets();
        let seen = unsafe Write[Global] as IO { Ref.fresh(Global, Set.empty()) };
        run f() with handler Platform.Draw3d {
            def drawScene3d(cmd, k) = {
                if (recording) noteNewTextures(seen, sceneTextureNamesOf(cmd#scene)) else ();
                Platform.Draw3d.drawScene3d(cmd);
                k(())
            }
            def preload3d(cmd, k) = k(Platform.Draw3d.preload3d(cmd))
            def preload3dWithin(cmd, budgetMs, k) = k(Platform.Draw3d.preload3dWithin(cmd, budgetMs))
        }

    def sceneTextureNamesOf(scene: Scene3d.Scene3dCmd): List[String] =
        List.flatMap(Scene3d.Backend.textureNamesOf, Scene3d.instancesOf({ multiMeshes = Nil | scene }))
            ::: List.flatMap(MultiMesh3d.textureNamesOf, scene#multiMeshes)
            ::: List.map(b -> Scene3d.billboardFieldsOf(b)#texture, scene#billboards)
            ::: Scene3d.Backend.environmentTextureNamesOf(scene)

    /// まだ記録していない名前だけを fge-web.js へ渡し、seen に足す。
    def noteNewTextures(seen: Ref[Set[String], Global], names: List[String]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let known = Ref.get(seen);
        let fresh = names |> List.filter(n -> not String.isEmpty(n) and not Set.memberOf(n, known)) |> List.toSet;
        if (Set.isEmpty(fresh)) ()
        else {
            Ref.put(Set.union(known, fresh), seen);
            Browser.noteUsed("texture", String.intercalate("\n", Set.toList(fresh)))
        }
    }

    /// `rootDir` 直下の project.json を読んで起動に使う設定にする。読めなければ止める（LwjglLayer.withProject と同じ）。
    def loadBootConfigOrBug(rootDir: String): GameEngine.EngineConfig \ IO + Fs.FileRead =
        match ProjectLoader.loadProject(rootDir) {
            case Ok(proj) => bootConfigOf(proj)
            case Err(msg) => bug!("Failed to load project.json: ${msg}")
        }

    /// WebGPU で描く。webgpu の文脈を取る前に落ちたら、理由を console に出して WebGL2 で描く。
    /// makeRenderer = WebGL2 へ落ちた時の 3D の描き手の作り方・makeScenes = WebGPU の 3D の描き手の作り方。
    @DontInline
    def withWebGpuOrGl(makeRenderer: (GlContext, GameEngine.EngineConfig) -> Scene3dRenderer.Renderer \ IO,
                       makeScenes: (WebGpu, BindGroupLayout, BindGroupLayout) -> Render3d.WebGpuRenderer.Scenes \ IO,
                       config: GameEngine.EngineConfig, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO =
        match WebLayer.Internal.WebGpuLayer.withWeb(makeScenes, config, f) {
            case Ok(result) => result
            case Err(why)   => withGlFallback(why, makeRenderer, config, f)
        }

    /// WebGPU を使えなかった理由を出して WebGL2 の文脈を取り、GL で描く。canvas が既に webgpu の文脈を持っていれば、頁が開き直すのを待つ。
    @DontInline
    def withGlFallback(reason: String, makeRenderer: (GlContext, GameEngine.EngineConfig) -> Scene3dRenderer.Renderer \ IO,
                    config: GameEngine.EngineConfig, f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO =
        if (Browser.initWebGl2(reason)) withWeb(makeRenderer, config, f) else waitForReload()

    /// 頁が開き直すまで、描き替えのたびに手を返して待つ（戻らない）。
    def waitForReload(): a \ IO =
        discard AnimationFrame.waitFrame();
        waitForReload()

    /// 場面を描かない描き手（WebGL2）。場面が来たら初回に 1 回だけ、withProject3d へ替えるよう知らせる。
    def makeWarningRenderer(): Scene3dRenderer.Renderer \ IO =
        let warned = unsafe Write[Global] as IO { Ref.fresh(Global, false) };
        { prepare = (_, _, _, cmds) -> {
              warnScene3dOnce(warned, cmds);
              Scene3dRenderer.noScenes()
          } | Scene3dRenderer.none() }

    /// 場面を描かない描き手（WebGPU）。場面が来たら初回に 1 回だけ、withProject3d へ替えるよう知らせる。
    def makeWarningScenes(): Render3d.WebGpuRenderer.Scenes \ IO =
        let warned = unsafe Write[Global] as IO { Ref.fresh(Global, false) };
        let none = Render3d.WebGpuRenderer.none();
        { prepare = (host, dest, cmds) -> {
              warnScene3dOnce(warned, cmds);
              (none#prepare)(host, dest, cmds)
          } | none }

    /// cmds に場面があり、まだ知らせていなければ、withProject3d へ替えるよう 1 行知らせる。
    def warnScene3dOnce(warned: Ref[Bool, Global], cmds: List[a]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (List.isEmpty(cmds) or Ref.get(warned)) ()
        else {
            Ref.put(true, warned);
            Log.warn("scene3d: WebLayer.withProject は 3D を描かない — web/WebMain.flix を WebLayer.withProject3d へ替える")
        }
    }

    // WhyNot: 頁を開いた時（素材を取る前）に測らない — 読み込みの間に回した端末で、古い向きのまま起動する。押して始めた後の main で測る。
    /// 起動に使う設定。縦の design を選ぶ時（スマホを縦に持って開いた・頁の ?fge=portrait）で、project.json に
    /// web.portraitDesign があれば、その時の描き先の比から決めた縦の design に替える（Display#orientation が Portrait になる）。
    def bootConfigOf(proj: ProjectLoader.Project): GameEngine.EngineConfig \ IO =
        let wantedP = Browser.wantsPortrait();
        match proj#portraitDesign {
            case Some(spec) if wantedP => applyPortraitDesign(proj, spec)
            case _ =>
                let wantedL = Browser.wantsLandscape();
                match proj#landscapeDesign {
                    case Some(spec) if wantedL => applyLandscapeDesign(proj, spec)
                    case _                     => proj#config
                }
        }

    /// 描き先を切り欠きの内側へ寄せて測り、その比から縦の design を決めて、描き先の比を縦の design に替える。
    def applyPortraitDesign(proj: ProjectLoader.Project, spec: ProjectLoader.PortraitDesign): GameEngine.EngineConfig \ IO =
        Browser.preparePortraitView();
        let view = { x = Browser.portraitViewWidth(), y = Browser.portraitViewHeight() };
        let (w, h) = ProjectLoader.portraitDesignOf(spec, view);
        Browser.usePortraitDesign(Int32.toFloat64(w) / Int32.toFloat64(Int32.max(1, h)));
        { designWidth = w, designHeight = h | proj#config }

    /// スマホ横持ち時の画面比からワイド design を決め、横いっぱいに広げて起動する。
    def applyLandscapeDesign(proj: ProjectLoader.Project, spec: ProjectLoader.LandscapeDesign): GameEngine.EngineConfig \ IO =
        let view = { x = Browser.landscapeViewWidth(), y = Browser.landscapeViewHeight() };
        let (w, h) = ProjectLoader.landscapeDesignOf(spec, view);
        Browser.useLandscapeDesign(w, h);
        { designWidth = w, designHeight = h | proj#config }

    /// canvas の WebGL2 で塗りのコアを作り、素材を上げ、handler を重ねて f を流す。f を抜けたら頁に「おわり」を出す。
    /// makeRenderer = 3D の描き手の作り方。
    def withWeb(makeRenderer: (GlContext, GameEngine.EngineConfig) -> Scene3dRenderer.Renderer \ IO, config: GameEngine.EngineConfig,
                f: Unit -> a \ ef): a \ ef - Platform.Services - LoadProgress + IO =
        Browser.setTitle(config#title);
        let gl: GlContext = checked_cast(new WebGl2());
        // 塗りのコアは混ぜ方が普通（SRC_ALPHA, ONE_MINUS_SRC_ALPHA）で始まっている前提で描く（LwjglLayer と同じ始め方）。
        gl.enable(GlConst.BLEND);
        gl.blendFunc(GlConst.SRC_ALPHA, GlConst.ONE_MINUS_SRC_ALPHA);
        let paint = RenderPaint.GlPaint.create(gl, { designWidth = config#designWidth, designHeight = config#designHeight,
                                             clearColor = config#clearColor, screenFramebuffer = 0,
                                             scene3d = makeRenderer(gl, config), gpuTimer = RenderPaint.noFrameTimer() });
        // 組み込みフォント（fps の表示・名前が合わないフォントの受け皿）とロゴも登録簿へ。
        RenderPaint.GlPaint.addTextures(RenderSplash.install(gl), paint);
        let design = { x = Int32.toFloat64(config#designWidth), y = Int32.toFloat64(config#designHeight) };
        let framebufferSize = () -> (Browser.canvasWidth(), Browser.canvasHeight());
        let state = freshState(config, design);
        let fonts = RenderPaint.GlPaint.loadAssets(gl, paint, WebAssets.loader(), config, showProgress(state));
        unsafe Write[Global] as IO {
            Ref.put(config#textureManifest |> List.filter(e -> Deferred.isDeferred(e#path) and Deferred.state(e#path) != "loaded"), state#pendingTextures);
            Ref.put(WebAssets.pendingFontsOf(config#fontManifest), state#pendingFonts)
        };
        let uploadFont = entry -> WebAssets.loadAtlas(gl, entry) |> Option.map(loaded -> {
            let (atlas, info) = loaded;
            RenderPaint.GlPaint.putTexture(atlas#textureName, info, paint);
            atlas
        });
        let onPoll = () -> { registerArrivedTextures(gl, paint, state); registerArrivedFont(uploadFont, fonts, state); playArrivedSounds(state) };
        let result =
            handleLoadProgress(state, () ->
            handleAudio(state, () ->
            GlPaintHandlers.handleTarget(gl, paint, framebufferSize, () ->
            GlPaintHandlers.handleDiagnostics(paint, () ->
            GlPaintHandlers.handleDraw3dWith(not Browser.isFrameCapture(), not Browser.isFrameCapture() or Browser.isPreloadAheadBeforeLoop(), paint, () ->
            Platform.runTasksInPlace(() ->
            handleFrameClock(state, () ->
            handleScreen(gl, paint, framebufferSize, state, onPoll, fonts, f))))))));
        Browser.ended();
        result

    /// withWeb の内側の handler（ウィンドウ・2D の塗り・入力・GPU の素材）。
    // WhyNot: withWeb の 1 つの式に 11 個の handler を重ねない — Flix 0.80 の型推論の上限（1 つの式の変数 11）を超え、E7352 で組めない。
    def handleScreen(gl: GlContext, paint: RenderPaint.GlPaint.Paint, framebufferSize: Unit -> (Int32, Int32) \ IO, state: State,
                     onPoll: Unit -> Unit \ IO, fonts: RenderPaint.Fonts, f: Unit -> a \ ef):
                     a \ (ef - Platform.Window - Platform.Draw2d - Platform.Input - Platform.GpuResources) + IO =
        handleWindow(state, onPoll, () ->
        GlPaintHandlers.handleDraw2d(gl, paint, framebufferSize, (_, _) -> checked_ecast(()), () ->
        handleInput(state, () ->
        GlPaintHandlers.handleGpuResources(gl, paint, fonts, f))))

    // WhyNot: 例外を Flix の try で受けて頁に出さない — effect の続きで再開した後の例外はその try の外で投げられる（bug! で確かめた）。
    //   頁に出すのは fge-web.js の window の error（wasm の外へ抜けた例外を全部受ける）。

    /// 前に頼んだ全画面（まだ頼んでいない・窓・全画面）。
    enum FullscreenAsk with Eq {
        case NotAsked
        case Windowed
        case Fullscreen
    }

    /// handler が分け合う状態。looping = ループが回り始めたか（最初の pollEvents の後）・lastDt = 前のコマからの経過（秒）・
    /// fullscreenAsked = 前に頼んだ全画面（同じ値を毎コマ頼み直さない）・yieldedAt = 起動中に最後にブラウザへ手を返した時刻（ms）・
    /// budget = 届いた 2D の絵を登録する予算（AssetDownloads#setBudget が替える）・spentMs = このコマに絵の登録に使った ms・
    /// pendingTextures = まだ登録していない後回しの絵・pendingSounds = 届く前に鳴らせと言われた後回しの音（名前 → 最後に言われた鳴らし方）・
    /// pendingFonts = アトラスがまだ届いていない後回しのフォント（web.deferredFonts）。
    type alias State = {
        design = Vec2.Vec2, maxDeltaTime = Float64,
        looping = Ref[Bool, Global], closeRequested = Ref[Bool, Global],
        lastDt = Ref[Float64, Global], fullscreenAsked = Ref[FullscreenAsk, Global],
        cursor = Ref[GameEngine.Cursor, Global], cursorVisible = Ref[Bool, Global],
        yieldedAt = Ref[Float64, Global], warnedSounds = Ref[Set[String], Global],
        budget = Ref[LoadProgress.DecodeBudget, Global], spentMs = Ref[Float64, Global], pendingTextures = Ref[List[RenderAsset.TextureEntry], Global],
        pendingSounds = Ref[Map[String, LoadProgress.Deferred.PendingSound], Global],
        pendingFonts = Ref[List[RenderAsset.FontEntry], Global]
    }

    /// 起動の時の State（WebGL2 と WebGPU の頁で同じ物）。
    def freshState(config: GameEngine.EngineConfig, design: Vec2.Vec2): State \ IO = unsafe Write[Global] as IO {
        { design = design, maxDeltaTime = config#maxDeltaTime,
          looping = Ref.fresh(Global, false), closeRequested = Ref.fresh(Global, false),
          lastDt = Ref.fresh(Global, 1.0 / tickRate()), fullscreenAsked = Ref.fresh(Global, FullscreenAsk.NotAsked),
          cursor = Ref.fresh(Global, GameEngine.Cursor.Default), cursorVisible = Ref.fresh(Global, true),
          yieldedAt = Ref.fresh(Global, Browser.now()), warnedSounds = Ref.fresh(Global, Set.empty()),
          budget = Ref.fresh(Global, initialBudget()), spentMs = Ref.fresh(Global, 0.0), pendingTextures = Ref.fresh(Global, Nil),
          pendingSounds = Ref.fresh(Global, Map.empty()), pendingFonts = Ref.fresh(Global, Nil) }
    }

    /// 最初の setBudget より前の予算（App.withDecodeBudget の既定と同じ）。
    // WhyNot: 部屋を解く長さ（100 ms 前後）にしない — 予算を渡さないゲームでは文字送りの間も毎コマ使われ、届いた絵が重なったコマで止まりが見える。1 本の道は必ず登録するので遅れは出ない。
    def initialBudget(): LoadProgress.DecodeBudget = LoadProgress.DecodeBudget.Idle(4.0)

    /// Platform.Window を頁と canvas で受ける。presentFrame で次の描き替えまで待つ（ブラウザが絵を出すのは手を返した後）。
    /// onPoll = コマの頭（pollEvents）でする事（後から届いた素材を使えるようにする）。
    def handleWindow(st: State, onPoll: Unit -> Unit \ IO, f: Unit -> a \ ef): a \ (ef - Platform.Window) + IO =
        run f() with handler Platform.Window {
            def pollEvents(k) = {
                // WhyNot: 最初の pollEvents で押すのを待たない — web で押すまで止まるのは最初の present の前（Browser.framePresented）で、最初のコマの計算と描きは押す前に済ませる。
                unsafe { Read[Global], Write[Global] } as IO { if (not Ref.get(st#looping)) { Ref.put(true, st#looping); Browser.started() } else () };
                Browser.beginFrame();
                onPoll();
                k(())
            }
            def shouldClose(k) = k(unsafe Read[Global] as IO { Ref.get(st#closeRequested) })
            def setShouldClose(close, k) = { unsafe Write[Global] as IO { Ref.put(close, st#closeRequested) }; k(()) }
            def getViewportRect(k) = k({ position = Vec2.zero(), size = st#design })
            def getDisplay(k) = k(display(st#design))
            def presentFrame(k) = {
                Browser.frameDrawn();
                Browser.framePresented();
                let dt = AnimationFrame.waitTick(tickRate());
                unsafe Write[Global] as IO { Ref.put(if (Browser.isFrameCapture()) 1.0 / tickRate() else dt, st#lastDt) };
                k(())
            }
            def setCursor(cursor, k) = { unsafe Write[Global] as IO { Ref.put(cursor, st#cursor) }; applyCursor(st); k(()) }
            def setCursorVisible(visible, k) = { unsafe Write[Global] as IO { Ref.put(visible, st#cursorVisible) }; applyCursor(st); k(()) }
            def setMouseCaptured(captured, k) = { Pointer.setCaptured(captured); k(()) }
            def setFullscreen(on, k) = {
                // WhyNot: 同じ値を毎コマ頼み直さない — Esc でブラウザが全画面を抜けた後、次のキーでまた入ってしまう。
                let asked = if (on) FullscreenAsk.Fullscreen else FullscreenAsk.Windowed;
                unsafe { Read[Global], Write[Global] } as IO { if (Ref.get(st#fullscreenAsked) != asked) { Ref.put(asked, st#fullscreenAsked); Browser.requestFullscreen(on) } else () };
                k(())
            }
            def isFullscreen(k) = k(Browser.isFullscreen())
            def setDebugBadge(_enabled, k) = k(())
            def saveThumbnail(_path, _width, _height, k) = k(false)
        }

    def applyCursor(st: State): Unit \ IO = unsafe Read[Global] as IO {
        Browser.setCursor(if (Ref.get(st#cursorVisible)) cursorCss(Ref.get(st#cursor)) else "none")
    }

    /// GameEngine.Cursor を CSS の cursor の値へ。
    def cursorCss(cursor: GameEngine.Cursor): String = match cursor {
        case GameEngine.Cursor.Default   => "default"
        case GameEngine.Cursor.Crosshair => "crosshair"
        case GameEngine.Cursor.HResize   => "ew-resize"
        case GameEngine.Cursor.VResize   => "ns-resize"
        case GameEngine.Cursor.AllResize => "move"
        case GameEngine.Cursor.Rotate    => "pointer"
        case GameEngine.Cursor.NWResize  => "nwse-resize"
        case GameEngine.Cursor.SEResize  => "nwse-resize"
        case GameEngine.Cursor.NEResize  => "nesw-resize"
        case GameEngine.Cursor.SWResize  => "nesw-resize"
    }

    /// Platform.FrameClock を、前のコマから実際に経った時間（描き替えの時刻の差）で受ける。maxDeltaTime で切る。
    // WhyNot: 描き替えの回数で数えない — 120Hz の画面では 1 回が 8ms で、回数で進めると遊びが倍の速さになる。
    def handleFrameClock(st: State, f: Unit -> a \ ef): a \ (ef - Platform.FrameClock) + IO =
        run f() with handler Platform.FrameClock {
            def getDeltaTime(k) = k(Duration.seconds(Float64.min(unsafe Read[Global] as IO { Ref.get(st#lastDt) }, st#maxDeltaTime)))
            def wallTimeMillis(k) = k(System.currentTimeMillis())
        }

    /// Platform.Input を fge.web のキーとマウスの表で受ける。
    def handleInput(st: State, f: Unit -> a \ ef): a \ (ef - Platform.Input) + IO =
        run f() with handler Platform.Input {
            def isKeyPressed(key, k) = k(Keys.isDown(keyCode(key)))
            def getMousePosition(k) = k(canvasToDesign(st#design, Pointer.x(), Pointer.y()))
            def isMouseButtonPressed(button, k) = k(Pointer.isDown(buttonIndex(button)))
            def isGamepadTouched(k) = k(false)
            def gamepadSticks(k) = k({ left = GamepadMap.stickOf(GamepadMap.defaultDeadzone(), Gamepads.axis(0), Gamepads.axis(1)),
                                       right = GamepadMap.stickOf(GamepadMap.defaultDeadzone(), Gamepads.axis(2), Gamepads.axis(3)) })
            def gamepadKind(k) = k(GamepadMap.PadKind.Unknown)
            def consumeScrollDelta(k) = k(Pointer.consumeWheel())
            def consumeMouseDelta(k) = {
                let dx = Pointer.consumeDx();
                let dy = Pointer.consumeDy();
                k(canvasDeltaToDesign(st#design, dx, dy))
            }
            def isWindowFocused(k) = k(Browser.hasFocus())
        }

    /// 頁の画面の情報。canvas の画素は CSS px × devicePixelRatio。区分は fge-web.js が起動の時に決めた物。
    def display(design: Vec2.Vec2): Display.Display \ IO =
        let (fbW, fbH) = (Browser.canvasWidth(), Browser.canvasHeight());
        let (_, _, vpW, vpH) = RenderFrame.calcViewport(fbW, fbH, design#x, design#y);
        let dpr = Float64.max(0.01, Browser.devicePixelRatio());
        let scale = Float64.min(Int32.toFloat64(vpW) / design#x, Int32.toFloat64(vpH) / design#y) / dpr;
        { size = { x = Int32.toFloat64(fbW) / dpr, y = Int32.toFloat64(fbH) / dpr }, scaleFactor = dpr,
          designScale = if (scale > 0.0) scale else 1.0,
          pointer = if (Pointer.isTouch()) Display.PointerKind.Touch else Display.PointerKind.Mouse,
          sizeClass = sizeClass(), orientation = Display.orientationOf(design) }

    /// 端末の区分。頁の ?fge=small|medium|large があればそれ（PC で小さい画面の並べ方を確かめる時）、
    /// 無ければ主な pointer が指か（?fge=touch|mouse で上書きできる）と、起動の時に測った画面の短い辺から決める。
    def sizeClass(): Display.SizeClass \ IO = match Browser.sizeOverride() {
        case "small"  => Display.SizeClass.Small
        case "medium" => Display.SizeClass.Medium
        case "large"  => Display.SizeClass.Large
        case _        => Display.sizeClassOf(Browser.isCoarsePointer(), Browser.screenShortSide())
    }

    // WhyNot: デスクトップの LwjglInput.windowToDesign の式（ウィンドウの大きさで割るだけ）にそろえない — 黒帯が出る大きさで指した所とずれる。
    /// canvas の描き先の画素（左上原点）を design の座標へ（黒帯を引く）。
    def canvasToDesign(design: Vec2.Vec2, px: Float64, py: Float64): Vec2.Vec2 \ IO =
        let fbW = Browser.canvasWidth();
        let fbH = Browser.canvasHeight();
        let (vpX, vpY, vpW, vpH) = RenderFrame.calcViewport(fbW, fbH, design#x, design#y);
        let top = fbH - vpY - vpH;
        { x = (px - Int32.toFloat64(vpX)) * design#x / Int32.toFloat64(Int32.max(1, vpW)),
          y = (py - Int32.toFloat64(top)) * design#y / Int32.toFloat64(Int32.max(1, vpH)) }

    /// canvas の画素の動きを design の動きへ。
    def canvasDeltaToDesign(design: Vec2.Vec2, dx: Float64, dy: Float64): Vec2.Vec2 \ IO =
        if (dx == 0.0 and dy == 0.0) Vec2.zero()
        else {
            let (_, _, vpW, vpH) = RenderFrame.calcViewport(Browser.canvasWidth(), Browser.canvasHeight(), design#x, design#y);
            { x = dx * design#x / Int32.toFloat64(Int32.max(1, vpW)), y = dy * design#y / Int32.toFloat64(Int32.max(1, vpH)) }
        }

    def buttonIndex(button: GameEngine.MouseButton): Int32 = match button {
        case GameEngine.MouseButton.Left   => 0
        case GameEngine.MouseButton.Middle => 1
        case GameEngine.MouseButton.Right  => 2
    }

    /// GameEngine.Key をブラウザの KeyboardEvent.code へ（US 配列の物理位置。GLFW のキーと同じ考え）。
    def keyCode(key: GameEngine.Key): String = match key {
        case GameEngine.Key.Up             => "ArrowUp"
        case GameEngine.Key.Down           => "ArrowDown"
        case GameEngine.Key.Left           => "ArrowLeft"
        case GameEngine.Key.Right          => "ArrowRight"
        case GameEngine.Key.Enter          => "Enter"
        case GameEngine.Key.Space          => "Space"
        case GameEngine.Key.Escape         => "Escape"
        case GameEngine.Key.Tab            => "Tab"
        case GameEngine.Key.Backspace      => "Backspace"
        case GameEngine.Key.Insert         => "Insert"
        case GameEngine.Key.Delete         => "Delete"
        case GameEngine.Key.PageUp         => "PageUp"
        case GameEngine.Key.PageDown       => "PageDown"
        case GameEngine.Key.Home           => "Home"
        case GameEngine.Key.End            => "End"
        case GameEngine.Key.CapsLock       => "CapsLock"
        case GameEngine.Key.Apostrophe     => "Quote"
        case GameEngine.Key.Comma          => "Comma"
        case GameEngine.Key.Minus          => "Minus"
        case GameEngine.Key.Period         => "Period"
        case GameEngine.Key.Slash          => "Slash"
        case GameEngine.Key.Semicolon      => "Semicolon"
        case GameEngine.Key.Equal          => "Equal"
        case GameEngine.Key.LeftBracket    => "BracketLeft"
        case GameEngine.Key.Backslash      => "Backslash"
        case GameEngine.Key.RightBracket   => "BracketRight"
        case GameEngine.Key.GraveAccent    => "Backquote"
        case GameEngine.Key.LeftShift      => "ShiftLeft"
        case GameEngine.Key.LeftCtrl       => "ControlLeft"
        case GameEngine.Key.LeftAlt        => "AltLeft"
        case GameEngine.Key.LeftSuper      => "MetaLeft"
        case GameEngine.Key.RightShift     => "ShiftRight"
        case GameEngine.Key.RightCtrl      => "ControlRight"
        case GameEngine.Key.RightAlt       => "AltRight"
        case GameEngine.Key.RightSuper     => "MetaRight"
        case GameEngine.Key.Menu           => "ContextMenu"
        case GameEngine.Key.NumpadDecimal  => "NumpadDecimal"
        case GameEngine.Key.NumpadDivide   => "NumpadDivide"
        case GameEngine.Key.NumpadMultiply => "NumpadMultiply"
        case GameEngine.Key.NumpadSubtract => "NumpadSubtract"
        case GameEngine.Key.NumpadAdd      => "NumpadAdd"
        case GameEngine.Key.NumpadEnter    => "NumpadEnter"
        case GameEngine.Key.NumpadEqual    => "NumpadEqual"
        case other                         => namedKeyCode(other)
    }

    /// 英字・数字・F キー・テンキーの数字（名前の形がそのまま code になる物）。
    def namedKeyCode(key: GameEngine.Key): String =
        let name = ToString.toString(key);
        if (String.length(name) == 1) "Key${name}"
        else name

    /// GameEngine.Audio を fge.web.WebAudio で受ける。知らない名前は名前ごとに 1 度だけ言って何もしない。
    /// 後回しでまだ届いていない音は鳴らさず、鳴らし方（playAudio・setLooping・setVolume・setPitch）を覚えて stopAudio で忘れる。
    /// 届いた時にまだ覚えていて、ループする音なら最後の音量・高さで鳴らす（playArrivedSounds）。取れなかった後回しの音は名前ごとに 1 度言う。
    /// audioSeconds は届く前の音（後回し・解けなかった音）にも書き出しが bundle.json に書いた元の長さを返す（WAV でない音は 0）。
    // WhyNot: setLowpass で高い音を削らない — 今は OpenAL の EFX と同じ聞こえ方にする対応の式が決まっていない（素通しのまま）。
    def handleAudio(st: State, f: Unit -> a \ ef): a \ (ef - GameEngine.Audio) + IO =
        let warnOnce = (name: String, message: String) -> unsafe { Read[Global], Write[Global] } as IO {
            if (Set.memberOf(name, Ref.get(st#warnedSounds))) ()
            else {
                Ref.put(Set.insert(name, Ref.get(st#warnedSounds)), st#warnedSounds);
                Log.warn(message)
            }
        };
        let known = (op: String, name: String) ->
            if (WebAudio.has(name)) true
            else if (Deferred.isDeferred(name)) {
                match LoadProgress.Deferred.loadStateOfText(Deferred.state(name)) {
                    case LoadProgress.LoadState.Failed(why) => warnOnce(name, "audio: 後回しの音 '${name}' を取れなかった — ${op} は何もしない（${why}）")
                    case _                                  => ()
                };
                false
            }
            else { warnOnce(name, "audio: 知らない音 '${name}' — ${op} は何もしない（project.json の sounds に同名の宣言があるか確認）"); false };
        let note = (name: String, call: LoadProgress.Deferred.SoundCall) ->
            if (WebAudio.has(name) or not Deferred.isDeferred(name)) ()
            else unsafe { Read[Global], Write[Global] } as IO { Ref.put(LoadProgress.Deferred.notePendingSound(name, call, Ref.get(st#pendingSounds)), st#pendingSounds) };
        run f() with handler GameEngine.Audio {
            def playAudio(name, k) = { Browser.noteUsed("sound", name); note(name, LoadProgress.Deferred.SoundCall.Play); if (known("playAudio", name)) WebAudio.play(name) else (); k(()) }
            def stopAudio(name, k) = { note(name, LoadProgress.Deferred.SoundCall.Stop); if (known("stopAudio", name)) WebAudio.stop(name) else (); k(()) }
            def setVolume(name, volume, k) = { note(name, LoadProgress.Deferred.SoundCall.SetVolume(volume)); if (known("setVolume", name)) WebAudio.setVolume(name, volume) else (); k(()) }
            def setPitch(name, pitch, k) = { note(name, LoadProgress.Deferred.SoundCall.SetPitch(pitch)); if (known("setPitch", name)) WebAudio.setPitch(name, pitch) else (); k(()) }
            def setLooping(name, loop, k) = { note(name, LoadProgress.Deferred.SoundCall.SetLooping(loop)); if (known("setLooping", name)) WebAudio.setLooping(name, loop) else (); k(()) }
            def setMasterVolume(gain, k) = { WebAudio.setMaster(Float64.max(0.0, Float64.min(1.0, gain))); k(()) }
            def setLowpass(name, _gainHF, k) = { discard known("setLowpass", name); k(()) }
            def audioSeconds(name, k) = k(WebAudio.seconds(name))
            def reloadAudio(_name, _path, k) = k(())
        }

    /// 覚えていた音のうち届いた物に、最後の鳴らし方を当てる（ループする音で鳴らせと言われていれば鳴らす）。
    def playArrivedSounds(st: State): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let pending = Ref.get(st#pendingSounds);
        if (Map.isEmpty(pending)) ()
        else {
            let arrived = Map.filterWithKey((name: String, _) -> WebAudio.has(name), pending);
            Ref.put(Map.filterWithKey((name: String, _) -> not Map.memberOf(name, arrived), pending), st#pendingSounds);
            Map.forEach((name: String, p: LoadProgress.Deferred.PendingSound) -> {
                p#looping |> Option.forEach(loop -> WebAudio.setLooping(name, loop));
                p#volume |> Option.forEach(volume -> WebAudio.setVolume(name, volume));
                p#pitch |> Option.forEach(pitch -> WebAudio.setPitch(name, pitch));
                if (LoadProgress.Deferred.playsOnArrival(p, WebAudio.isLooping(name))) WebAudio.play(name) else ()
            }, arrived)
        }
    }

    /// 届いた後回しのフォントを 1 本だけ上げ、フォントの表の代わりのフォント（WebAssets.withPlaceholderFonts）を本物に替える。
    /// upload = アトラスを上げて FontAtlas を返す（上げられなければ None・仮の当てのまま）。上げた道は素材の表から手放す。
    // WhyNot: 文字送りの間（予算の Paused）も待たない — 字はどの画面でも使い、待つ間ずっと仮のフォントで出続ける。
    // WhyNot: コマに 2 本以上上げない — アトラスの検算と上げは 1 本で数 ms かかり、重ねるとコマが跳ねる。
    //   撮る頁（旗 capture）だけは届いた物を全部上げる（1 本ずつだと最初の数コマが字を待ち、撮るコマの番号がデスクトップとずれる）。
    def registerArrivedFont(upload: RenderAsset.FontEntry -> Option[FontAtlas] \ IO, fonts: RenderPaint.Fonts, st: State): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (ready, waiting) = List.partition(entry -> AssetTable.has(WebAssets.atlasPathOf(entry)), Ref.get(st#pendingFonts));
        let (now, later) = if (Browser.isFrameCapture()) (ready, Nil) else (List.take(1, ready), List.drop(1, ready));
        now |> List.forEach(entry -> {
            upload(entry) |> Option.forEach(atlas -> Ref.put(Map.insert(entry#name, atlas, Ref.get(fonts#atlases)), fonts#atlases));
            let path = WebAssets.atlasPathOf(entry);
            Deferred.markLoaded(path);
            Deferred.release(path)
        });
        if (List.isEmpty(now)) () else Ref.put(List.append(later, waiting), st#pendingFonts)
    }

    /// 届いた後回しの 2D の絵を、予算の内で道ごとに登録する（Paused なら登録しない・Idle と Covered は 1 本の道は必ず、
    /// 2 本目からは ms に収まるまで）。1 本の道の名前は全部同じコマで登録し、登録し終えた道を fge-web.js に知らせる。使った ms は spentMs へ。
    def registerArrivedTextures(gl: GlContext, paint: RenderPaint.GlPaint.Paint, st: State): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(0.0, st#spentMs);
        let pending = Ref.get(st#pendingTextures);
        // WhyNot: 撮る頁（旗 capture）で予算に従わない — 1 本ずつだと最初の数コマが絵を待ち、撮るコマの番号がデスクトップとずれる。
        let limit = if (Browser.isFrameCapture()) Some(Float64.maxValue()) else match Ref.get(st#budget) {
            case LoadProgress.DecodeBudget.Paused     => None
            case LoadProgress.DecodeBudget.Idle(ms)    => Some(ms)
            case LoadProgress.DecodeBudget.Covered(ms) => Some(ms)
        };
        match limit {
            case Some(ms) if not List.isEmpty(pending) =>
                let (ready, waiting) = List.partition(e -> WebImages.has(e#path), pending);
                let began = Browser.now();
                let left = registerWithin(gl, paint, began, ms, true, LoadProgress.Deferred.groupByPath(e -> e#path, ready));
                Ref.put(Browser.now() - began, st#spentMs);
                Ref.put(List.append(left, waiting), st#pendingTextures)
            case _ => ()
        }
    }

    def registerWithin(gl: GlContext, paint: RenderPaint.GlPaint.Paint, began: Float64, ms: Float64, first: Bool,
                       ready: List[(String, List[RenderAsset.TextureEntry])]): List[RenderAsset.TextureEntry] \ IO = match ready {
        case Nil => Nil
        case (path, entries) :: rest =>
            if (not first and Browser.now() - began >= ms) List.flatMap(snd, ready)
            else {
                entries |> List.forEach(e -> RenderPaint.GlPaint.putTexture(e#name, WebAssets.uploadImageOf(gl, e), paint));
                Deferred.markLoaded(path);
                registerWithin(gl, paint, began, ms, false, rest)
            }
    }

    /// 後回しの素材を引く関数の組（fge.web.Deferred を包む）。setBudget は登録の予算を替え、spentMs はこのコマの登録に使った ms。
    /// getCodeLoadState は頁の fgeCode（分けていない束の none は Loaded）・setLoadWait は頁の window.fgeLoadWait へ。
    def downloadsOf(st: State): LoadProgress.AssetDownloads =
        { stateOf = path -> LoadProgress.Deferred.loadStateOfText(Deferred.state(path)),
          missing = () -> linesOf(Deferred.missing()) |> List.toSet,
          request = paths -> if (List.isEmpty(paths)) () else Deferred.request(String.intercalate("\n", paths)),
          release = paths -> if (List.isEmpty(paths)) () else Deferred.release(String.intercalate("\n", paths)),
          setBudget = budget -> unsafe Write[Global] as IO { Ref.put(budget, st#budget) },
          spentMs = () -> unsafe Read[Global] as IO { Ref.get(st#spentMs) },
          missingGen = () -> Deferred.missingGen(),
          policyOf = name -> policyOfText(Deferred.policy(name)),
          getCodeLoadState = () -> codeStateOfText(Deferred.codeState()),
          isSplashShowing = () -> Deferred.isSplashShowing(),
          setLoadWait = noticeLoadWait,
          preparsedOf = WebLayer.Internal.GlbWorker.preparsedOf }

    /// 頁の扱いの字（"onMissing\ngroup"・無い欄は空）を MissingPolicy へ。知らない onMissing は種類の既定。
    def policyOfText(text: String): LoadProgress.MissingPolicy =
        let parts = TextSplit.split("\n", text);
        let nonEmpty = s -> if (String.isEmpty(s)) None else Some(s);
        let onMissing = List.head(parts) |> Option.flatMap(nonEmpty) |> Option.flatMap(onMissingOfText);
        let group = List.nth(1, parts) |> Option.flatMap(nonEmpty);
        { onMissing = onMissing, group = group }

    def onMissingOfText(text: String): Option[LoadProgress.OnMissing] = match text {
        case "wait"        => Some(LoadProgress.OnMissing.Wait)
        case "placeholder" => Some(LoadProgress.OnMissing.Placeholder)
        case "skip"        => Some(LoadProgress.OnMissing.Skip)
        case _             => None
    }

    /// 頁の fgeCode の字を LoadState へ（none は分けていない束なので Loaded）。
    def codeStateOfText(text: String): LoadProgress.LoadState =
        if (text == "none") LoadProgress.LoadState.Loaded else LoadProgress.Deferred.loadStateOfText(text)

    /// App のループの待ちを頁へ（names は改行でつなぐ）。
    def noticeLoadWait(wait: Option[LoadProgress.LoadWait]): Unit \ IO = match wait {
        case None     => Deferred.clearLoadWait()
        case Some(lw) => Deferred.setLoadWait(ToString.toString(lw#reason), String.intercalate("\n", lw#names), lw#waited, lw#progress, lw#pressed)
    }

    def linesOf(text: String): List[String] =
        if (String.isEmpty(text)) Nil else TextSplit.split("\n", text)

    /// 起動中に、手を返さずに続けてよい長さ（ms）。
    def yieldMillis(): Float64 = 50.0

    // WhyNot: 起動中に手を返さずに読み続けない — 頁の進み具合のバーが描き替わらず、タブも固まって見える。
    /// 起動の進み具合を頁のバーに出し、前に手を返してから yieldMillis が経っていれば次の描き替えまでブラウザへ手を返す。ループが回り始めた後は何もしない。
    def showProgress(st: State): (String, Int32, Int32) -> Unit \ IO = (phase, done, total) -> unsafe { Read[Global], Write[Global] } as IO {
        if (Ref.get(st#looping)) ()
        else {
            Browser.progress(phase, done, total);
            if (Browser.now() - Ref.get(st#yieldedAt) >= yieldMillis()) {
                discard AnimationFrame.waitFrame();
                Ref.put(Browser.now(), st#yieldedAt)
            } else ()
        }
    }

    /// LoadProgress を頁の進み具合のバーで受ける。仕事は順に流す（ブラウザの wasm は 1 本の糸）。
    /// project.json の textures の画像は起動の前に fge-web.js が解いておく。imageDecoder はゲームの中で読んだバイト（glb の中の絵など）を解く。
    def handleLoadProgress(st: State, f: Unit -> a \ ef): a \ (ef - LoadProgress) + IO =
        let report = showProgress(st);
        run f() with handler LoadProgress {
            def report(phase, done, total, k) = { report(phase, done, total); k(()) }
            def runTasks(phase, tasks, k) = { LoadProgress.runTasksInOrder(report, phase, tasks); k(()) }
            def imageDecoder(k) = k({ decode = decodeImage, platformImage = platformImageOf, versionedKey = versionedKeyOf, platformImageOfBytes = platformImageOfBytes })
            def downloads(k) = k(downloadsOf(st))
        }

    /// 道の絵を ImageBitmap に解いて JS の側に持ち、その key を返す（解くまでゲームのループごと止まる）。束に無い・解けない道は None。
    def platformImageOf(path: String): Option[ImageData.PlatformImage] \ IO =
        Browser.noteUsed("file", path);
        if (WebImages.holdPlatformImage(path)) Some({ key = WebImages.platformKey(path), width = WebImages.width(path), height = WebImages.height(path) })
        else None

    /// バイト bytes を ImageBitmap に解いて JS の側に id で持ち、その絵を返す（解くまでゲームのループごと止まる・画素は wasm へ運ばない）。解けないバイトは None。
    def platformImageOfBytes(id: String, bytes: Vector[Int8]): Option[ImageData.PlatformImage] \ IO =
        if (WebImages.holdPlatformBytes(id, unchecked_cast(bytes as Array[Int8, Global]))) Some({ key = WebImages.platformKey(id), width = WebImages.width(id), height = WebImages.height(id) })
        else None

    /// 道と書き出しの版の字（束の中身は版ごとに変わらない）。
    def versionedKeyOf(path: String): Option[String] \ IO = Some(WebImages.platformKey(path))

    /// PNG か JPEG か WebP のバイトを画素へ解く（WebP は書き出しが替えた絵）。解き終わるまでゲームのループごと止まる。
    def decodeImage(bytes: Vector[Int8]): Result[String, ImageData.ImageData] \ IO =
        let image = WebImages.decode(unchecked_cast(bytes as Array[Int8, Global]));
        let error = image.error();
        if (String.isEmpty(error)) Ok({ width = image.width(), height = image.height(), argb = unsafe Read[Global] as IO { Array.toVector(image.argb()) } })
        else Err(error)
}
