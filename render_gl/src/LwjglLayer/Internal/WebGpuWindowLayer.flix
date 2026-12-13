// LwjglLayer.Internal.WebGpuWindowLayer — 実機のウィンドウの WebGPU 版（既定の描き手。LwjglLayer.withLwjgl の枝）。
// device（Dawn）を先に開き、GLFW のウィンドウ（GLFW_NO_API）と surface を作ってから、塗りを RenderPaint.Internal.WebGpuPaint の handler で受ける。
// 音・仕事・時計・読み込みの知らせ・カーソル・入力は GL の枝と同じ物（LwjglLayer の pub でない物と LwjglInput）を使う。
// 開く前に落ちたら（Dawn のネイティブ・device・ウィンドウ）作った物を捨てて Err(理由) を返し、呼ぶ側が GL で起動する。
// FLIX_GE_WEBGPU_FAIL=native|device|window はその 3 つの道をわざと起こす（GL へ落ちる道の確かめ用。無ければ何もしない）。
// 隠して起動（FLIX_GE_HIDDEN）した時は GLFW の隠したウィンドウだけを作り、surface を作らず画面にも出さない（中間の texture は design の大きさ）。
// 描かない物: WebGpuPaint が知らせる物（足せなかった字など）。
pub mod LwjglLayer.Internal.WebGpuWindowLayer {
    import fge.webgpu.PresentMode
    import fge.webgpu.Texture
    import java.util.concurrent.Callable
    import java.util.concurrent.ExecutionException
    import java.util.concurrent.Future
    import java.util.concurrent.ExecutorService
    import java.util.concurrent.Executors
    import java.lang.InterruptedException
    import java.lang.Thread
    import java.lang.Runtime
    import java.lang.{Object => JObject}
    use LwjglLayer.taskThreads
    import java.util.concurrent.locks.LockSupport
    import fge.webgpu.Surface
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureUsage
    import fge.webgpu.WebGpu
    import fge.webgpu.dawn.DawnWebGpu
    import org.lwjgl.glfw.Callbacks
    import org.lwjgl.glfw.GLFW
    import org.lwjgl.glfw.GLFWFramebufferSizeCallbackI
    import org.lwjgl.glfw.GLFWNativeCocoa
    import org.lwjgl.stb.STBImageWrite
    import org.lwjgl.system.MemoryUtil
    import java.awt.image.BufferedImage
    import java.io.File
    import java.lang.System
    import java.lang.Throwable
    import java.nio.ByteBuffer
    import javax.imageio.ImageIO
    use LwjglLayer.{announceFixedDt, closeAudio, frameShotLimit, handleGlfwWindow,
                    handleAudio, handleFrameClock, handleLoadProgress, handleTasks, isNativeImage, openAudio, openCursors, saveAnnotationWith}
    use RenderPaint.Internal.WebGpuPaint

    /// 開いたウィンドウ。surface = 画面へ出す描き先（隠して起動した時は None）・format = その形式。
    type alias OpenedWindow = { window = Int64, surface = Option[Surface], format = TextureFormat }

    /// WebGPU で描くウィンドウを開いて f を回す。開く前に落ちたら作った物を捨てて Err(理由)（f はまだ呼んでいない）。
    /// GLFW は初期化済みであること（LwjglLayer.withLwjgl の頭）。env = withLwjgl の頭で読んだ環境変数。
    @DontInline
    pub def withWindow(config: GameEngine.EngineConfig, env: LwjglEnv.Settings, f: Unit -> a \ ef):
            Result[String, a] \ ef - Platform.Services - Platform.Annotation - LoadProgress + IO =
        let failMode = Map.get("FLIX_GE_WEBGPU_FAIL", ProcessEnv.snapshot()) |> Option.getWithDefault("");
        openDevice(failMode)
            |> Result.flatMap(dawn -> openWindowOrDestroy(dawn, config, env#hidden, failMode))
            |> Result.map(opened -> runWindow(config, env, fst(opened), snd(opened), f))

    /// ウィンドウを開く。開けなければ device を捨てて Err。
    def openWindowOrDestroy(dawn: DawnWebGpu, config: GameEngine.EngineConfig, hidden: Bool, failMode: String): Result[String, (DawnWebGpu, OpenedWindow)] \ IO =
        match openWindow(dawn, config, hidden, failMode) {
            case Ok(opened) => Ok((dawn, opened))
            case Err(why)   =>
                dawn.destroy();
                Err(why)
        }

    // ── 開く ──

    /// Dawn の device を開く。ネイティブを読めない・device を開けない・core-features-and-limits が無い時は Err。
    def openDevice(failMode: String): Result[String, DawnWebGpu] \ IO =
        if (failMode == "native") Err("Dawn のネイティブを読めない（FLIX_GE_WEBGPU_FAIL=native で起こした）")
        else {
            let opened = try { Ok(DawnWebGpu.open("")) } catch { case e: Throwable => Err(describeOpenFailure(e)) };
            opened |> Result.flatMap(dawn -> checkDevice(dawn, failMode))
        }

    /// 開いた device が使えるか（core-features-and-limits）。使えなければ捨てて Err。
    def checkDevice(dawn: DawnWebGpu, failMode: String): Result[String, DawnWebGpu] \ IO =
        let gpu: WebGpu = checked_cast(dawn);
        if (failMode == "device") {
            dawn.destroy();
            Err("device を開けない（FLIX_GE_WEBGPU_FAIL=device で起こした）")
        } else if (not gpu.hasCoreFeaturesAndLimits()) {
            dawn.destroy();
            Err("device に core-features-and-limits が無い")
        } else Ok(dawn)

    /// DawnWebGpu.open が投げた物を、ネイティブを読めない時と device を開けない時に分けて 1 行にする。
    // WhyNot: 例外の型だけで分けない — ネイティブの書き出しと初期化の失敗も IllegalStateException で来る。文の頭と、読めない時の型（LinkageError の類）で見る。
    // この見分けは DawnWebGpu と DawnNatives が投げる文（「ネイティブ」「jWebGPU」「この機種」）に頼っている。そちらの文を替えたら、ここも合わせる。
    def describeOpenFailure(e: Throwable): String \ IO =
        let className = e.getClass().getName();
        let message = if (Object.isNull(e.getMessage())) "" else e.getMessage();
        let native = String.contains({substr = "LinkageError"}, className) or String.contains({substr = "NoClassDefFound"}, className)
            or String.contains({substr = "ネイティブ"}, message) or String.contains({substr = "jWebGPU"}, message)
            or String.contains({substr = "この機種"}, message);
        if (native) "Dawn のネイティブを読めない（${e.toString()}）" else "device を開けない: ${e.toString()}"

    /// GLFW のウィンドウ（GLFW_NO_API）を作り、見せる時は surface も作る。作れなければウィンドウを壊して Err。
    // WhyNot: WebGpuWindow.open を使わない — 隠したウィンドウでも surface まで作り、壊す時に glfwTerminate まで呼ぶ（落ちた後に GL の枝で GLFW を使えない）。
    //   入力とカーソルに要る GLFW のウィンドウの番号も外へ出さない。
    def openWindow(dawn: DawnWebGpu, config: GameEngine.EngineConfig, hidden: Bool, failMode: String): Result[String, OpenedWindow] \ IO =
        GLFW.glfwDefaultWindowHints();
        GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, GLFW.GLFW_NO_API);
        GLFW.glfwWindowHint(GLFW.GLFW_RESIZABLE, GLFW.GLFW_TRUE);
        if (hidden) {
            GLFW.glfwWindowHint(GLFW.GLFW_VISIBLE, GLFW.GLFW_FALSE);
            GLFW.glfwWindowHint(GLFW.GLFW_COCOA_RETINA_FRAMEBUFFER, GLFW.GLFW_FALSE)
        } else ();
        let (createW, createH) = if (hidden) (config#designWidth, config#designHeight) else (config#windowWidth, config#windowHeight);
        let window = GLFW.glfwCreateWindow(createW, createH, config#title, MemoryUtil.NULL, MemoryUtil.NULL);
        if (window == 0i64) Err("GLFW のウィンドウを作れない")
        else if (failMode == "window") {
            GLFW.glfwDestroyWindow(window);
            Err("ウィンドウを作れない（FLIX_GE_WEBGPU_FAIL=window で起こした）")
        } else if (hidden) Ok({ window = window, surface = None, format = TextureFormat.BGRA8_UNORM })
        else attachSurface(dawn, window)

    /// 見せるウィンドウに surface を付ける。形式が sRGB しか無い時は使わない（2D の道は 8 bit の値をそのまま書く）。
    def attachSurface(dawn: DawnWebGpu, window: Int64): Result[String, OpenedWindow] \ IO =
        let made = try {
            let surface = dawn.createMacSurface(GLFWNativeCocoa.glfwGetCocoaWindow(window));
            Ok(surface)
        } catch {
            case e: Throwable => Err("ウィンドウの描き先を作れない: ${e.toString()}")
        };
        match made {
            case Err(why) =>
                GLFW.glfwDestroyWindow(window);
                Err(why)
            case Ok(surface) =>
                let format = surface.preferredFormat();
                if (isSrgb(format)) {
                    surface.release();
                    GLFW.glfwDestroyWindow(window);
                    Err("画面の形式が sRGB（${format.toString()}）")
                } else Ok({ window = window, surface = Some(surface), format = format })
        }

    def isSrgb(format: TextureFormat): Bool \ IO =
        String.endsWith({suffix = "_SRGB"}, format.toString())

    def framebufferSizeOf(window: Int64): (Int32, Int32) \ IO =
        let w = Array.empty(Static, 1);
        let h = Array.empty(Static, 1);
        GLFW.glfwGetFramebufferSize(window, w, h);
        (Array.get(0, w), Array.get(0, h))

    def surfaceUsage(): Int32 = TextureUsage.RENDER_ATTACHMENT

    /// surface を mode で configure する。IMMEDIATE が誤りになる時は FIFO で configure し直して 1 回知らせる。返すのは使った mode。
    // WhyNot: surface の capabilities から present mode を選ばない — WebGpu の interface（Surface）に capabilities を引く口が無く、足すと GL の層の jar のハッシュが動く。
    //   configure の後の誤りの数で見るのは、Dawn が使えない present mode を検証の誤りとして数える前提に乗っている。
    def configureSurface(gpu: WebGpu, surface: Surface, format: TextureFormat, size: (Int32, Int32), mode: PresentMode,
                         warned: Ref[Bool, Static]): PresentMode \ IO =
        let (w, h) = size;
        let before = gpu.errorCount();
        surface.configure(w, h, format, mode, surfaceUsage());
        if (gpu.errorCount() == before or isFifo(mode)) mode
        else {
            surface.configure(w, h, format, PresentMode.FIFO, surfaceUsage());
            if (Ref.get(warned)) () else {
                Ref.put(true, warned);
                println("[backend] webgpu: IMMEDIATE の present を使えない — FIFO のまま（垂直同期を待つ）")
            };
            PresentMode.FIFO
        }

    def isFifo(mode: PresentMode): Bool \ IO =
        let fifo = PresentMode.FIFO;
        mode.ordinal() == fifo.ordinal()

    // ── 読み込み（3.1 の PC の道）──

    /// project.json の絵を GL と同じ読み込み（LwjglAssets.loadTexture）で解いて WebGPU へ上げ、名前で引けるようにする。
    /// onProgress = 読み終えた枚数・全部の枚数（起動画面が進み具合を出す）。
    pub def loadTextures(paint: WebGpuPaint.Paint, manifest: List[RenderAsset.TextureEntry], onProgress: (Int32, Int32) -> Unit \ IO): Unit \ IO =
        let total = List.length(manifest);
        onProgress(0, total);
        let uploads = WebGpuPaint.webGpuUploads(paint);
        List.forEachWithIndex((i, entry) -> {
            let info = LwjglAssets.loadTexture(uploads, entry#path, entry#hasAlpha);
            WebGpuPaint.putTexture(entry#name, info, paint);
            println("  ${entry#path} loaded (${info#width}x${info#height})");
            onProgress(i + 1, total)
        }, manifest)

    /// project.json のフォントを、GL と同じ RenderFontCache.startupLoader で作り、距離場を R8 で上げる。
    /// 起動の後に出た字は GL と同じ RenderGlyphGrow で作り、R8 の絵の空いた所へ書き足す。
    pub def loadFonts(paint: WebGpuPaint.Paint, config: GameEngine.EngineConfig, progress: (String, Int32, Int32) -> Unit \ IO): RenderPaint.Fonts \ IO =
        let load = RenderFontCache.startupLoader(config#rootDir, config#glyphs);
        println("Baking font atlases...");
        let growTable = RenderGlyphGrow.newTable();
        let atlases = config#fontManifest |> List.foldLeft((acc, entry) -> {
            let phase = "loading font ${entry#name}...";
            let baked = load(entry, (done, total) -> progress(phase, done, total));
            let info = WebGpuPaint.uploadR8(paint, baked#side, baked#side, baked#pixels);
            WebGpuPaint.putTexture(baked#atlas#textureName, info, paint);
            RenderGlyphGrow.register(growTable, baked#atlas, { path = entry#path, texId = GpuHandle.textureIdInt(info#id) });
            println("  Font '${entry#name}' baked (${baked#atlas#textureName})");
            Map.insert(entry#name, baked#atlas, acc)
        }, Map#{BootFont.name() => BootFont.atlas()});
        let writer = glyphWriter(paint);
        { atlases = Ref.fresh(Static, atlases), grow = (atlas, cps) -> RenderGlyphGrow.ensureWith(writer, growTable, atlas, cps),
          missing = Ref.fresh(Static, Set.empty()) }

    /// 足す字を、register で控えた絵の番号（begin で受ける）の R8 の絵へ書く口。
    def glyphWriter(paint: WebGpuPaint.Paint): RenderGlyphGrow.Writer \ IO =
        let slot = Ref.fresh(Static, 0);
        { begin = id -> checked_ecast(Ref.put(id, slot)),
          put = (x, y, w, h, pixels) -> WebGpuPaint.writeR8Region(paint, Ref.get(slot), x, y, w, h, pixels),
          finish = () -> checked_ecast(()) }

    // ── 回す ──

    // WhyNot: 描画を複数コマ溜めると、同じ encoder と GPU のバッファを次のコマが上書きする。
    type alias RenderThread = { pool = Option[ExecutorService], pending = Ref[Option[Unit -> Unit \ IO], Static] }

    def openRenderThread(enabled: Bool): RenderThread \ IO =
        let pool = if (enabled) Some(Executors.newSingleThreadExecutor(taskThreads("fge-render"))) else None;
        { pool = pool, pending = Ref.fresh(Static, None) }

    def awaitRender(thread: RenderThread): Unit \ IO =
        match Ref.get(thread#pending) {
            case None => ()
            case Some(finish) => Ref.put(None, thread#pending); finish()
        }

    def closeRenderThread(thread: RenderThread): Unit \ IO =
        Option.forEach(pool -> pool.shutdown(), thread#pool);
        awaitRender(thread)

    // WhyNot: 最終コマの例外で GPU の解放を飛ばしたり、先に起きたゲームの例外を隠したりしない。
    def finishWindow(thread: RenderThread, result: Result[Throwable, a], release: Unit -> Unit \ IO): a \ IO =
        let preserve = (r, error: Throwable) -> match r {
            case Ok(_) => Err(error)
            case Err(first) => if (not first.equals(error)) first.addSuppressed(error) else (); Err(first)
        };
        let joined = try { closeRenderThread(thread); result } catch { case e: Throwable => preserve(result, e) };
        let finished = try { release(); joined } catch { case e: Throwable => preserve(joined, e) };
        match finished {
            case Ok(value) => value
            case Err(error) => throw error
        }

    // WhyNot: 割り込みだけで合流を終えると実行中の GPU リソースを解放してしまう。
    def waitForSubmit(future: Future[JObject], interrupted: Bool): Unit \ IO =
        let result = try { discard future.get(); Some(Ok(())) } catch {
            case _: InterruptedException => None
            case e: ExecutionException => Some(Err(e))
        };
        match result {
            case None => waitForSubmit(future, true)
            case Some(r) =>
                if (interrupted) Thread.currentThread().interrupt() else ();
                match r {
                    case Ok(_) => ()
                    case Err(e) => throw e
                }
        }

    def submitRender(thread: RenderThread, draw: Unit -> a \ IO, done: (a, Int64) -> Unit \ IO): Unit \ IO =
        awaitRender(thread);
        match thread#pool {
            case None => done(draw(), 0i64)
            case Some(pool) =>
                let finish = Ref.fresh(Static, (_: Int64) -> checked_ecast(()));
                let future = pool.submit(new Callable[JObject] {
                    def call(_this: Callable[JObject]): JObject \ IO = {
                        let result = draw();
                        Ref.put(start -> done(result, start), finish);
                        checked_cast("done")
                    }
                });
                Ref.put(Some(() -> {
                    let start = System.nanoTime();
                    waitForSubmit(future, false);
                    Ref.get(finish)(start)
                }), thread#pending)
        }

    // WhyNot: 毎回 poll より前に取ると、待ちのない場面でも描き先を長く占有する。
    // 取得失敗も 1 回分として保持し、同じコマでは再試行しない。texture の所有者は Surface。
    type alias Acquisition[t] = { ready = Ref[Option[(Option[t], Int64)], Static],
                                 waitAvg = Ref[Int64, Static], lastShown = Ref[Option[Int64], Static] }

    def freshAcquisition(): Acquisition[t] \ IO =
        { ready = Ref.fresh(Static, None), waitAvg = Ref.fresh(Static, 0i64), lastShown = Ref.fresh(Static, None) }

    def resetAcquisition(a: Acquisition[t]): Unit \ IO =
        Ref.put(None, a#ready);
        Ref.put(None, a#lastShown);
        Ref.put(0i64, a#waitAvg)

    def noteShown(a: Acquisition[t], wait: Int64, now: Int64): Unit \ IO =
        // 1 回の長い停止だけで切り替えない。直近の待ち時間を平滑化し、1 回の寄与は 0.75 ms 以下。
        Ref.put((7i64 * Ref.get(a#waitAvg) + Int64.min(wait, 6000000i64)) / 8i64, a#waitAvg);
        Ref.put(Some(now), a#lastShown)

    def beforeInput(a: Acquisition[t], now: Int64, acquire: Unit -> (Option[t], Int64) \ IO): Unit \ IO =
        match Ref.get(a#lastShown) {
            case None => ()
            case Some(last) =>
                Ref.put(None, a#lastShown);
                if (now - last > 2000000i64) Ref.put(0i64, a#waitAvg)
                else if (Ref.get(a#waitAvg) >= 1000000i64) Ref.put(Some(acquire()), a#ready)
                else ()
        }

    def acquireScreen(surface: Surface): (Option[Texture], Int64) \ IO =
        let start = System.nanoTime();
        let texture = surface.getCurrentTexture();
        (if (Object.isNull(texture)) None else Some(texture), System.nanoTime() - start)

    def takeScreen(a: Acquisition[t], acquire: Unit -> (Option[t], Int64) \ IO): (Option[t], Int64) \ IO =
        match Ref.get(a#ready) {
            case Some(result) => Ref.put(None, a#ready); result
            case None => acquire()
        }

    /// 画面へ出す所の状態。screenPainted = 前の presentFrame の後に画面へ描いたコマの描き始めと描き終わりと 2D の数（無ければ None）。
    /// errorsSeen = 知らせ終えた WebGPU の誤りの数。
    type alias PresentState = {
        gpu = WebGpu, paint = WebGpuPaint.Paint, opened = OpenedWindow, size = Array[(Int32, Int32), Static],
        frameStats = Option[RenderFrameStats.Stats], frameShotDir = Option[String],
        frameShotTaken = Array[Int32, Static], screenPainted = Ref[Option[(Int64, Int64, Unit -> FrameDiagnostics.Draw2dCounts \ IO)], Static],
        errorsSeen = Ref[Int32, Static], surfaceFailure = Ref[String, Static],
        minimized = Ref[Bool, Static], configure = ((Int32, Int32)) -> Unit \ IO, acquisition = Acquisition[Texture],
        thread = RenderThread
    }

    // WhyNot: 同じサイズの通知で再構成しない。最小化の間は最後の有効な寸法を保ち、復帰時だけ同じ寸法でも描き直す。
    def needsResize(minimized: Ref[Bool, Static], current: (Int32, Int32), width: Int32, height: Int32): Bool \ IO =
        let wasMinimized = Ref.get(minimized);
        let unavailable = width <= 0 or height <= 0;
        Ref.put(unavailable, minimized);
        not unavailable and (wasMinimized or current != (width, height))

    /// Platform.Window の handler の状態（GL の枝の WindowState と同じ欄に、画面へ出す所）。
    type alias WindowState = {
        window = Int64, config = GameEngine.EngineConfig, looping = Array[Bool, Static], devices = LwjglInput.Devices, design = Vec2.Vec2,
        cursors = GameEngine.Cursor -> Int64, lastCursor = Array[GameEngine.Cursor, Static],
        mouseCaptured = Array[Bool, Static], cursorVisible = Array[Bool, Static],
        fullscreen = Array[Bool, Static], originalWindowRect = Array[(Int32, Int32, Int32, Int32), Static],
        present = PresentState
    }

    @DontInline
    def runWindow(config: GameEngine.EngineConfig, env: LwjglEnv.Settings, dawn: DawnWebGpu, opened: OpenedWindow,
                  f: Unit -> a \ ef): a \ ef - Platform.Services - Platform.Annotation - LoadProgress + IO =
        let gpu: WebGpu = checked_cast(dawn);
        let window = opened#window;
        println("[backend] webgpu: ${gpu.adapterInfo()}");
        announceFixedDt(env#fixedDt, config#maxDeltaTime);
        let hidden = env#hidden;
        // WhyNot: 隠した窓の描き先は FLIX_GE_WINDOW_SIZE が無ければ design のまま — 画素の比べ（gl-parity・撮る口）が design の大きさで揃えてある。
        let designSize = (config#designWidth, config#designHeight);
        let initial = if (hidden) Option.getWithDefault(designSize, env#hiddenSize) else framebufferSizeOf(window);
        let minimized = fst(initial) <= 0 or snd(initial) <= 0;
        let fbSize = if (minimized) designSize else initial;
        println("Framebuffer size: ${fst(fbSize)}x${snd(fbSize)}");
        let sizeHolder = Array#{fbSize} @ Static;
        let warnedImmediate = Ref.fresh(Static, false);
        // WhyNot: 読み込みだけ非同期にすると、最初の pollEvents で表示中の surface を再構成することになる。
        let mode = if (env#noVsync) PresentMode.IMMEDIATE else PresentMode.FIFO;
        let presentMode = Ref.fresh(Static, mode);
        let configure = (size: (Int32, Int32)) -> Option.forEach(s ->
            Ref.put(configureSurface(gpu, s, opened#format, size, Ref.get(presentMode), warnedImmediate), presentMode), opened#surface);
        if (minimized) () else configure(fbSize);
        let threaded = not hidden and Runtime.getRuntime().availableProcessors() > 1 and
                       Map.get("FLIX_GE_RENDER_THREAD", ProcessEnv.snapshot()) == Some("1");
        let thread = openRenderThread(threaded);
        let paint = WebGpuPaint.forWindow(() -> awaitRender(thread), WebGpuPaint.create(gpu, { designWidth = config#designWidth, designHeight = config#designHeight,
                                              clearColor = config#clearColor, width = fst(fbSize), height = snd(fbSize),
                                              scene3d = (g, p, i) -> Render3d.WebGpuRenderer.makeScenesFor(config, g, p, i) }));
        let frameStats = if (env#frameStats or env#fpsEverySecond) Some(RenderFrameStats.fresh(env#frameStats, env#fpsEverySecond)) else None;
        let present = { gpu = gpu, paint = paint, opened = opened, size = sizeHolder, frameStats = frameStats,
                        frameShotDir = env#frameShotDir, frameShotTaken = Array#{0} @ Static, screenPainted = Ref.fresh(Static, None),
                        errorsSeen = Ref.fresh(Static, 0), surfaceFailure = Ref.fresh(Static, ""),
                        minimized = Ref.fresh(Static, minimized), configure = configure, acquisition = freshAcquisition(), thread = thread };
        // macOS は端を掴んでいる間 pollEvents が戻らないので、その間の絵は大きさが変わった callback で描き直す。読み込みを始める前に付ける。
        // WhyNot: 隠したウィンドウで受けない — 中間の texture は design の大きさに固定している。
        if (hidden) () else {
            discard GLFW.glfwSetFramebufferSizeCallback(window, new GLFWFramebufferSizeCallbackI {
                def invoke(_this: GLFWFramebufferSizeCallbackI, _cbWindow: Int64, width: Int32, height: Int32): Unit \ IO =
                    awaitRender(thread);
                    if (not needsResize(present#minimized, Array.get(0, sizeHolder), width, height)) {
                        if (Ref.get(present#minimized)) resetAcquisition(present#acquisition) else ()
                    }
                    else {
                        resetAcquisition(present#acquisition);
                        Array.put((width, height), 0, sizeHolder);
                        configure((width, height));
                        WebGpuPaint.resize(paint, width, height);
                        WebGpuPaint.repaintLast(paint);
                        showOnScreen(present, false, _ -> ())
                    }
            })
        };
        let design = { x = Int32.toFloat64(config#designWidth), y = Int32.toFloat64(config#designHeight) };
        let polledAt = Array#{0i64} @ Static;
        // 起動画面: 描いたコマは控えに残るので、読み込み中にウィンドウの大きさを変えても描き直せる。
        let drawSplash = (ds: List[GameEngine.Drawable]) -> {
            WebGpuPaint.handleDraw2d(paint, (_, _, _) -> (), () -> Platform.Draw2d.renderCommands(ds, Nil, Nil, Nil));
            showOnScreen(present, false, _ -> ());
            GLFW.glfwPollEvents();
            Array.put(System.nanoTime(), 0, polledAt)
        };
        let splashState = RenderSplash.newState();
        let splash = (phase: String, done: Int32, total: Int32) -> RenderSplash.tick(splashState, drawSplash, design, phase, done, total);
        RenderSplash.show(splashState, drawSplash, design, "starting up...", 0, 0);
        println("Loading textures...");
        loadTextures(paint, config#textureManifest, (done, total) -> splash("loading images...", done, total));
        let fonts = loadFonts(paint, config, splash);
        RenderSplash.show(splashState, drawSplash, design, "starting audio...", 0, 0);
        let audio = openAudio(config, env#muted, splash);
        RenderSplash.show(splashState, drawSplash, design, "preparing game...", 0, 0);
        let looping = Array#{false} @ Static;
        let cursors = openCursors();
        let devices = LwjglInput.open(window, design);
        let windowState = {
            window = window, config = config, looping = looping, devices = devices, design = design,
            cursors = cursors#lookup, lastCursor = Array#{(GameEngine.Cursor.Default: GameEngine.Cursor)} @ Static,
            mouseCaptured = Array#{false} @ Static, cursorVisible = Array#{true} @ Static,
            fullscreen = Array#{false} @ Static, originalWindowRect = Array#{originalRectOf(window, config)} @ Static,
            present = present
        };
        let timeHolder = Array#{System.nanoTime()} @ Static;
        let result = try {
            Ok(handleLoadProgress({ looping = looping, splash = splash, polledAt = polledAt, devices = devices }, () ->
            handleAudio(audio#state, () ->
            WebGpuPaint.handleTarget(paint, () ->
            handleAnnotation(config, design, audio#shutterSource, present, () ->
            WebGpuPaint.handleDiagnostics(paint, () ->
            handleTasks(() ->
            WebGpuPaint.handleDraw3dWith(LwjglEnv.isPreloadAhead(env), LwjglEnv.isPreloadAheadBeforeLoop(env), paint, () ->
            handleFrameClock({ fixedDt = env#fixedDt, maxDeltaTime = config#maxDeltaTime, last = timeHolder }, () ->
            handleWindow(windowState, () ->
            WebGpuPaint.handleDraw2d(paint, (paintFrom, paintTo, counts) -> Ref.put(Some((paintFrom, paintTo, counts)), present#screenPainted), () ->
            LwjglInput.handleInput(devices, () ->
            WebGpuPaint.handleGpuResources(paint, fonts, f)))))))))))))
        } catch { case e: Throwable => Err(e) };
        finishWindow(thread, result, () -> {
            List.forEach(c -> GLFW.glfwDestroyCursor(c), cursors#handles);
            closeAudio(audio);
            LwjglInput.close(devices);
            Callbacks.glfwFreeCallbacks(window);
            Option.forEach(s -> s.release(), opened#surface);
            GLFW.glfwDestroyWindow(window);
            WebGpuPaint.release(paint);
            gpu.destroy();
            GLFW.glfwTerminate()
        })

    /// フルスクリーンから戻す時の、起動時のウィンドウの位置と大きさ。
    def originalRectOf(window: Int64, config: GameEngine.EngineConfig): (Int32, Int32, Int32, Int32) \ IO =
        let x = Array.empty(Static, 1);
        let y = Array.empty(Static, 1);
        GLFW.glfwGetWindowPos(window, x, y);
        (Array.get(0, x), Array.get(0, y), config#windowWidth, config#windowHeight)

    // WhyNot: 取得中にゲームが進んだ分を画面待ちに含めると、frame-stats がゲームの処理時間まで引いてしまう。
    def blockedNs(duration: Int64, end: Int64, joined: Int64): Int64 =
        if (joined == 0i64) duration else Int64.min(duration, Int64.max(0i64, end - joined))

    def showOnScreen(ps: PresentState, inLoop: Bool, done: Int64 -> Unit \ IO): Unit \ IO =
        awaitRender(ps#thread);
        let minimized = Ref.get(ps#minimized);
        let active = if (minimized) None else ps#opened#surface;
        match active {
            case None =>
                WebGpuPaint.present(ps#paint, None);
                // WhyNot: 最小化中は垂直同期待ちがなく、描画を回し続けてしまう。非表示の計測は待たせない。
                if (minimized) LockSupport.parkNanos(16000000i64) else ();
                done(0i64)
            case Some(surface) =>
                let draw = () -> {
                    let (texture, wait) = takeScreen(ps#acquisition, () -> acquireScreen(surface));
                    let acquired = System.nanoTime();
                    WebGpuPaint.present(ps#paint, texture);
                    if (Option.nonEmpty(texture)) surface.present() else ();
                    { wait = wait, acquired = acquired, end = System.nanoTime(), failed = Option.isEmpty(texture) }
                };
                let finish = (r, joined) -> {
                    Option.forEach(stats -> RenderFrameStats.noteScreenWait(stats, blockedNs(r#wait, r#acquired, joined)), ps#frameStats);
                    if (r#failed) {
                        resetAcquisition(ps#acquisition);
                        let status = surface.lastStatus().name();
                        if (Ref.get(ps#surfaceFailure) == status) () else {
                            Ref.put(status, ps#surfaceFailure);
                            println("[backend] webgpu: getCurrentTexture ${status}");
                            // WhyNot: TIMEOUT で再構成したり、同じフレーム内で再取得したりしない。
                            if (status == "OUTDATED") ps#configure(Array.get(0, ps#size)) else ()
                        }
                    } else {
                        if (Ref.get(ps#surfaceFailure) != "") Ref.put("", ps#surfaceFailure) else ();
                        if (inLoop and joined == 0i64) noteShown(ps#acquisition, r#wait, r#end) else ()
                    };
                    done(blockedNs(r#wait + (r#end - r#acquired), r#end, joined))
                };
                if (inLoop) submitRender(ps#thread, draw, finish) else finish(draw(), 0i64)
        }

    /// FrameStats の行の終わりに足す submit の回数（前に出した行の後のコマで、2 回以上だったコマの数と一番多い回数）。
    def submitsText(counts: { frames = Int32, twoOrMore = Int32, most = Int32 }): String =
        "・submits 2 回以上 ${Int32.toString(counts#twoOrMore)}/${Int32.toString(counts#frames)} コマ（最大 ${Int32.toString(counts#most)}）"

    /// 前の presentFrame の後に画面へ描いたコマがあれば、画面へ出し、撮る口と FrameStats に渡す（無ければ何もしない）。
    def presentIfPainted(ps: PresentState): Unit \ IO =
        match Ref.get(ps#screenPainted) {
            case None => ()
            case Some((paintFrom, paintTo, counts)) =>
                Ref.put(None, ps#screenPainted);
                showOnScreen(ps, true, swap -> {
                    WebGpuPaint.noteSwap(ps#paint, swap);
                    Option.forEach(stats -> RenderFrameStats.record(stats, paintFrom, paintTo, counts,
                                                                    () -> submitsText(WebGpuPaint.takeSubmitCounts(ps#paint)) + GpuTimer.samplesText(WebGpuPaint.takeGpuSamples(ps#paint))), ps#frameStats);
                    noteNewErrors(ps);
                    frameShot(ps)
                })
        }

    /// 前に知らせた時より WebGPU の誤りが増えていたら、増えた数と最後の誤りの文を 1 行出す。
    // WhyNot: 誤りを数えるだけで黙らない — 検証の誤りは絵を欠けさせるだけで止まらず、外から気づけない。
    // WhyNot: device lost を受けない — Dawn の device lost の callback を jWebGPU から取れるかを確かめていない（plans/webgpu-v1.md）。submit の誤りの数で気づく。
    def noteNewErrors(ps: PresentState): Unit \ IO =
        let now = ps#gpu.errorCount();
        let seen = Ref.get(ps#errorsSeen);
        if (now <= seen) ()
        else {
            Ref.put(now, ps#errorsSeen);
            Log.warn("[webgpu] WebGPU の誤りが ${Int32.toString(now - seen)} 個増えた（合わせて ${Int32.toString(now)} 個）: ${ps#gpu.lastError()}")
        }

    /// FLIX_GE_FRAME_SHOT の撮る口（GL の LwjglLayer.frameShot と同じ数え方・同じ PNG の形）。中間の texture から読む。
    def frameShot(ps: PresentState): Unit \ IO =
        let count = Array.get(0, ps#frameShotTaken);
        match ps#frameShotDir {
            case Some(dir) if count < frameShotLimit() =>
                Array.put(count + 1, 0, ps#frameShotTaken);
                writeFrameShot(ps, "${dir}/frame-${count + 1}.png")
            case _ => ()
        }

    /// 最後に描いたコマ（中間の texture）を左上原点の ARGB の画像にする。
    def frameImage(ps: PresentState): BufferedImage \ IO =
        awaitRender(ps#thread);
        let (w, h) = Array.get(0, ps#size);
        let pixels = ByteBuffer.allocateDirect(w * h * 4);
        WebGpuPaint.readFrame(ps#paint, pixels);
        imageOf(pixels, w, h)

    /// RGBA（下の行から）を左上原点の ARGB の画像にする。
    // WhyNot: GlReadback.readBoundPng を呼ばない — bind 中の GL のフレームバッファを読む関数で、WebGPU の画素を渡す口が無い。画素の並べ方と PNG の形は同じにする。
    pub def imageOf(pixels: ByteBuffer, w: Int32, h: Int32): BufferedImage \ IO = region rc {
        let image = new BufferedImage(w, h, 2i32);
        let argb: Array[Int32, rc] = Array.empty(rc, w * h);
        List.forEach(y -> {
            let srcRowStart = (h - 1 - y) * w;
            putRow(pixels, srcRowStart * 4, argb, y * w, w, 0)
        }, List.range(0, h));
        image.setRGB(0, 0, w, h, argb, 0, w);
        image
    }

    /// 最後に描いたコマ（中間の texture）を左上原点の RGBA の PNG に書く（フォルダが無ければ作る）。
    /// JVM では ImageIO・native image では stb_image_write で書く（画素は同じ）。
    // WhyNot: JVM でも stb_image_write で書かない — 画素が同じでも PNG のバイトが変わり、gl-capture の基準（SHA の一覧）と
    // 1 枚も合わなくなる。基準の絵の無い機械では画素で比べる相手も置かれず、門が通らない。
    def writeFrameShot(ps: PresentState, path: String): Unit \ IO =
        if (isNativeImage()) writeShotStb(ps, path)
        else writeShot(frameImage(ps), path)

    /// 画像を PNG に書く（フォルダが無ければ作る）。
    def writeShot(image: BufferedImage, path: String): Unit \ IO =
        let file = new File(path);
        discard makeParentDirs(file);
        discard ImageIO.write(image, "png", file)

    /// path の親のフォルダを作る（有れば何もしない）。
    def makeParentDirs(file: File): Bool \ IO =
        let parent = file.getParentFile();
        not Object.isNull(parent) and parent.mkdirs()

    // WhyNot: native image で ImageIO を使わない — macOS の native image には AWT（libawt）が無く、撮る口が落ちる。
    def writeShotStb(ps: PresentState, path: String): Unit \ IO =
        discard makeParentDirs(new File(path));
        let (w, h) = Array.get(0, ps#size);
        let stride = w * 4;
        let pixels = ByteBuffer.allocateDirect(stride * h);
        WebGpuPaint.readFrame(ps#paint, pixels);
        let topDown = MemoryUtil.memAlloc(stride * h);
        let bottomUpAt = MemoryUtil.memAddress(pixels);
        let topDownAt = MemoryUtil.memAddress(topDown);
        List.forEach(y -> MemoryUtil.memCopy(bottomUpAt + Int32.toInt64((h - 1 - y) * stride), topDownAt + Int32.toInt64(y * stride), Int32.toInt64(stride)),
                     List.range(0, h));
        discard STBImageWrite.stbi_write_png(path, w, h, 4, topDown, stride);
        MemoryUtil.memFree(topDown)

    /// RGBA の 1 行（fromByte バイトから）を ARGB の int の列（toIndex から）へ並べる。
    def putRow(pixels: ByteBuffer, fromByte: Int32, argb: Array[Int32, r], toIndex: Int32, w: Int32, x: Int32): Unit \ r + IO =
        if (x >= w) ()
        else {
            let at = fromByte + x * 4;
            let red = Int32.bitwiseAnd(Int8.toInt32(pixels.get(at)), 255);
            let green = Int32.bitwiseAnd(Int8.toInt32(pixels.get(at + 1)), 255);
            let blue = Int32.bitwiseAnd(Int8.toInt32(pixels.get(at + 2)), 255);
            let alpha = Int32.bitwiseAnd(Int8.toInt32(pixels.get(at + 3)), 255);
            Array.put(alpha * 16777216 + red * 65536 + green * 256 + blue, toIndex + x, argb);
            putRow(pixels, fromByte, argb, toIndex, w, x + 1)
        }

    /// F8 の注釈を GL の枝と同じ形で書く。画面の絵は最後に描いたコマ（中間の texture）を読む。
    // WhyNot: GL の枝のように最後のコマを塗り直さない — 中間の texture は画面へ出した後もそのコマを持っている。
    def handleAnnotation(config: GameEngine.EngineConfig, design: Vec2.Vec2, shutterSource: Int32, ps: PresentState,
                         f: Unit -> a \ ef): a \ (ef - Platform.Annotation) + IO =
        run f() with handler Platform.Annotation {
            def saveAnnotation(req, k) = k(saveAnnotationWith(config, design, shutterSource, () -> frameImage(ps), req))
        }

    /// Platform.Window を GLFW のウィンドウで受ける（GL の枝と同じ handler・画面へ出すのは塗ったコマがある時だけ）。
    def handleWindow(ws: WindowState, f: Unit -> a \ ef): a \ (ef - Platform.Window) + IO =
        let ps = ws#present;
        let beforePoll = _ -> if (Option.nonEmpty(ps#thread#pool)) () else Option.forEach(s ->
            beforeInput(ps#acquisition, System.nanoTime(), () -> acquireScreen(s)), ps#opened#surface);
        let offscreen = if (Option.isEmpty(ps#opened#surface)) Some(Array.get(0, ps#size)) else None;
        handleGlfwWindow(ws, offscreen, beforePoll, () -> presentIfPainted(ps), () -> frameImage(ps), f)
}
