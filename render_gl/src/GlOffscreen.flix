// GlOffscreen — 窓を見せずに GL で塗る（人が見る絵だけ GPU で塗る: 会話のプレビュー・動画）。
// 塗るのは窓ありで遊ぶ時と同じ塗りのコア（RenderPaint）で、行き先が画面ではなく design × scale の FBO になるだけ。
// 比べ（reference-check・compare）には使わない — GL と SoftRaster は文字と多角形の縁が近似の関係（docs/backend-parity.md）。
//
// 使い方（GL は 1 本の糸で。open から close まで同じ糸で呼ぶ）:
//   match GlOffscreen.open({ config = 読んだ project.json の config, scale = 2 }) {
//       case Err(why)   => SoftRaster の道へ（画面の無い所・GL が作れない）
//       case Ok(session) =>
//           GlOffscreen.handle(session, () -> App のコマを描く（Platform の描く effect と Target を使う物）);
//           let image = GlOffscreen.readImage(session);   // 最後に塗った画面のコマ
//           GlOffscreen.close(session)
//   }
//
// 文脈の作り方: macOS は CGL で窓も Dock のアイコンも無い文脈を作る（どの糸からでも作れるので、
// -XstartOnFirstThread も最初の糸の取り合いも要らない）。ほかの OS は GLFW の隠し窓（FLIX_GE_HIDDEN と同じ作り）。
// どちらも作れなければ Err（呼ぶ側は SoftRaster で塗る）。
pub mod GlOffscreen {
    import java.util.Objects
    import org.lwjgl.glfw.GLFW
    import org.lwjgl.opengl.CGL
    import org.lwjgl.opengl.GL
    import org.lwjgl.opengl.GLCapabilities
    import org.lwjgl.opengl.GL11
    import org.lwjgl.opengl.GL12
    import org.lwjgl.opengl.GL13
    import org.lwjgl.opengl.GL15
    import org.lwjgl.opengl.GL20
    import org.lwjgl.opengl.GL21
    import org.lwjgl.opengl.GL30
    import org.lwjgl.opengl.GL33
    import org.lwjgl.PointerBuffer
    import org.lwjgl.system.MemoryUtil
    import java.awt.image.BufferedImage
    import java.io.File
    import java.lang.IllegalStateException
    import java.lang.System
    import java.lang.Throwable
    import java.util.concurrent.Callable
    import java.util.concurrent.FutureTask
    import java.lang.Thread
    import java.util.concurrent.CountDownLatch
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import fge.gl.GlContext

    /// 文脈の持ち主（閉じる時の片付けが違う）。
    enum Context {
        /// macOS の CGL の文脈（窓なし）。
        case Cgl(Int64)
        /// GLFW の隠し窓。
        case Glfw(Int64)
    }

    /// 開いた 1 本。外から作らせない（open だけが作る）。
    /// width・height = FBO の画素（design × scale）。stamps = テクスチャのファイルの (大きさ, 更新時刻)（refreshTextures が見る）。
    enum SessionData {
        case SessionData({
            context = Context,
            fbo = Int32,
            colorTex = Int32,
            depthStencil = Int32,
            width = Int32,
            height = Int32,
            glLog = GlCallLog.Opened,
            paint = RenderPaint.GlPaint.Paint,
            fonts = RenderPaint.Fonts,
            design = Vec2.Vec2,
            stamps = Ref[Map[String, (String, Int64, Int64)], Global]
        })
    }

    pub type alias Session = SessionData

    /// 画面のコマの画素の大きさ。
    pub def sizeOf(session: Session): (Int32, Int32) =
        let SessionData.SessionData({height = height, width = width | _}) = session;
        (width, height)

    /// 窓と同じく、Pass の history に前のコマの絵を写す session（open の既定は毎回透明）。何コマか続けて描き、history の写しを窓の描き手と比べる時に使う。
    pub def withHistoryKept(session: Session): Session =
        let SessionData.SessionData(s) = session;
        SessionData.SessionData({ paint = { keepHistory = true | s#paint } | s })

    /// 最後に画面へ塗り終えたコマの 2D の draw call の数（WebGPU の描き手の数と比べる時に使う）。
    pub def lastDraw2dCounts(session: Session): FrameDiagnostics.Draw2dCounts \ IO =
        let SessionData.SessionData(s) = session;
        RenderPaint.GlPaint.lastDraw2dCounts(s#paint)

    /// 診断（takeScene3dCounts の元）を集めるかを切り替える。切っている間は空の診断が返る。
    pub def setDiagnosticsEnabled(session: Session, on: Bool): Unit \ IO =
        let SessionData.SessionData(s) = session;
        RenderPaint.GlPaint.setDiagnosticsEnabled(s#paint, on)

    /// 前に取り出してから溜まった 3D の数を返して 0 に戻す（影の pass を省いた数などを比べる時に使う）。
    pub def takeScene3dCounts(session: Session): FrameDiagnostics.Scene3dCounts \ IO =
        let SessionData.SessionData(s) = session;
        RenderPaint.GlPaint.consumeDiagnostics(s#paint)#scene3dCounts

    /// 文脈・塗りのコア・テクスチャ・字まで用意した物（FBO と地の色はまだ）。作れるのは prepare だけ。
    /// caps = その文脈の GL の関数表（LWJGL は糸ごとに持つので、塗る糸で付け直す）。
    enum PreparedData {
        case PreparedData({
            context = Context,
            caps = GLCapabilities,
            glLog = GlCallLog.Opened,
            paint = RenderPaint.GlPaint.Paint,
            fonts = RenderPaint.Fonts,
            config = GameEngine.EngineConfig,
            stamps = Map[String, (String, Int64, Int64)]
        })
    }

    pub type alias Prepared = PreparedData

    /// GL の文脈と design × scale の FBO を作り、テクスチャとフォントを読む。作れなければ Err(理由)。
    /// 呼んだ糸が close まで GL を持つ。
    pub def open(cfg: { config = GameEngine.EngineConfig, scale = Int32 }): Result[String, Session] \ IO =
        prepare(cfg#config) |> Result.flatMap(prepared -> finish(prepared, { scale = cfg#scale, background = cfg#config#clearColor }))

    /// 文脈を作り、テクスチャと字を読む（重い所。FBO は作らない）。どの糸からでも呼べ、文脈はその糸に付いたまま返る。
    pub def prepare(config: GameEngine.EngineConfig): Result[String, Prepared] \ IO =
        discard System.setProperty("java.awt.headless", "true");
        match openContext() {
            case Err(why) => Err(why)
            case Ok(context) =>
                try {
                    let caps = GL.createCapabilities();
                    // WhyNot: 用意の糸と塗る糸で GL の値を作り直さない — LwjglGl は状態を持たず、文脈は GL.setCapabilities が糸ごとに付け直す。
                    let opened = GlCallLog.open();
                    let gl = opened#gl;
                    GL11.glEnable(GL11.GL_BLEND);
                    GL11.glBlendFunc(GL11.GL_SRC_ALPHA, GL11.GL_ONE_MINUS_SRC_ALPHA);
                    let paint = RenderPaint.GlPaint.create(gl, { designWidth = config#designWidth, designHeight = config#designHeight,
                                                     clearColor = config#clearColor, screenFramebuffer = 0,
                                                     // WhyNot: 窓の無い描き手で先に上げない — 描くコマの数が決まっていて遊びの途中が無く、上げる時間だけが増える。
                                                     scene3d = Scene3dRenderer.withoutPreload(Render3d.GlRenderer.makeRenderer(gl, config, LwjglEnv.drawMode())), gpuTimer = GpuTimer.frameTimer() });
                    // 組み込みのフォント（受け皿）とロゴを先に載せる（窓の起動画面と同じ並び）。
                    RenderPaint.GlPaint.addTextures(RenderSplash.install(gl), paint);
                    let fonts = RenderPaint.GlPaint.loadAssets(gl, paint, LwjglAssets.loader(), config, (_, _, _) -> checked_ecast(()));
                    let stamps = config#textureManifest
                        |> List.foldLeft((acc, entry) -> Map.insert(entry#name, stampOf(entry#path), acc), Map.empty());
                    Ok(PreparedData.PreparedData({ context = context, caps = caps, glLog = opened, paint = paint, fonts = fonts,
                                                   config = config, stamps = stamps }))
                } catch {
                    case e: Throwable =>
                        closeContext(context);
                        Err("GL の用意に失敗: ${e.toString()}")
                }
        }

    /// 用意した文脈を今の糸に付け、design × scale の FBO を作って塗れる形にする。background = design の中の地の色。
    pub def finish(prepared: Prepared, cfg: { scale = Int32, background = Color }): Result[String, Session] \ IO =
        let PreparedData.PreparedData(p) = prepared;
        let config = p#config;
        let width = config#designWidth * cfg#scale;
        let height = config#designHeight * cfg#scale;
        try {
            makeCurrent(p#context);
            GL.setCapabilities(p#caps);
            let (fbo, colorTex, depthStencil) = makeFramebuffer(width, height);
            let status = GL30.glCheckFramebufferStatus(GL30.GL_FRAMEBUFFER);
            if (status != GL30.GL_FRAMEBUFFER_COMPLETE) {
                closeContext(p#context);
                Err("FBO が完成しない status=${status}")
            } else Ok(sessionOf(prepared, { fbo = fbo, colorTex = colorTex, depthStencil = depthStencil, width = width, height = height }, cfg#background))
        } catch {
            case e: Throwable =>
                closeContext(p#context);
                Err("GL の用意に失敗: ${e.toString()}")
        }

    /// 用意した物と作った FBO から session を組む。background = design の中の地の色。
    def sessionOf(prepared: Prepared, fb: { fbo = Int32, colorTex = Int32, depthStencil = Int32, width = Int32, height = Int32 }, background: Color): Session \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PreparedData.PreparedData({config = config, context = context, fonts = fonts, glLog = glLog, paint = paint0, stamps = stamps | _}) = prepared;
        let {colorTex = colorTex, depthStencil = depthStencil, fbo = fbo, height = height, width = width} = fb;
        SessionData.SessionData({
            context = context, glLog = glLog, fbo = fbo, colorTex = colorTex, depthStencil = depthStencil,
            width = width, height = height, paint = offscreenPaintOf(paint0, fbo, background), fonts = fonts,
            design = { x = Int32.toFloat64(config#designWidth), y = Int32.toFloat64(config#designHeight) },
            stamps = Ref.fresh(Global, stamps)
        })
    }

    /// paint0 の描き先を fbo に、地の色を background にした塗りのコア。
    /// history は毎回透明（App.Internal.Paint.paintOnce は字が欠けると描き直すので、写すと 2 回目以降が 1 回目の結果を読んで描き出しと割れる）。
    def offscreenPaintOf(paint0: RenderPaint.GlPaint.Paint, fbo: Int32, background: Color): RenderPaint.GlPaint.Paint =
        { screenFramebuffer = fbo, keepHistory = false, frameArgsBase = withClearColor(background, paint0#frameArgsBase) | paint0 }

    def withClearColor(background: Color, args: RenderFrame.Internal.GlRows.FrameArgs): RenderFrame.Internal.GlRows.FrameArgs = { clearColor = background | args }

    /// 別の糸で用意している途中の物（prepareInBackground が作る）。
    enum PendingData {
        case PendingData(Ref[Option[Result[String, Prepared]], Global], CountDownLatch, Ref[Bool, Global])
    }

    pub type alias Pending = PendingData

    /// prepare を別の糸で始める（シミュレーションなど GL と無関係な仕事と重ねる）。用意し終えたら文脈をその糸から離す。
    /// 受け取るのは await（受け取った糸で finish する）。
    pub def prepareInBackground(config: GameEngine.EngineConfig): Pending \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cell: Ref[Option[Result[String, Prepared]], Global] = Ref.fresh(Global, None);
        let done = new CountDownLatch(1);
        // WhyNot: Runnable を匿名クラスで書かない — 手続き名の run が Flix の予約語。FutureTask は Callable から
        // Runnable を作る（App.Headless の糸と同じ回り道）。
        let job = new FutureTask(new Callable[String] {
            def call(_this: Callable[String]): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
                let result = try { prepare(config) } catch { case e: Throwable => Err("GL の用意に失敗: ${e.toString()}") };
                Result.forEach(prepared -> { let PreparedData.PreparedData(p) = prepared; releaseCurrent(p#context) }, result);
                Ref.put(Some(result), cell);
                done.countDown();
                ""
            }
        });
        let thread = new Thread(job, "gl-prepare");
        thread.setDaemon(true);
        thread.start();
        PendingData.PendingData(cell, done, Ref.fresh(Global, false))
    }

    /// 別の糸の用意を待ち、今の糸で FBO を作って塗れる形にする。受け取れるのは 1 回だけ（2 回目からは None —— 文脈は
    /// 1 本の動画の終わりに閉じるので、次の動画は open で作り直す）。
    pub def await(pending: Pending, cfg: { scale = Int32, background = Color }): Option[Result[String, Session]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PendingData.PendingData(cell, done, taken) = pending;
        if (Ref.get(taken)) None
        else {
            Ref.put(true, taken);
            Some(awaitOnce(cell, done, cfg))
        }
    }

    def awaitOnce(cell: Ref[Option[Result[String, Prepared]], Global], done: CountDownLatch,
                  cfg: { scale = Int32, background = Color }): Result[String, Session] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        done.await();
        match Ref.get(cell) {
            case Some(Ok(prepared)) => finish(prepared, cfg)
            case Some(Err(why))     => Err(why)
            case None               => Err("GL の用意の糸が何も返さなかった")
        }
    }

    /// 文脈を今の糸に付ける。
    def makeCurrent(context: Context): Unit \ IO = match context {
        case Context.Cgl(ctx)     => discard CGL.CGLSetCurrentContext(ctx)
        case Context.Glfw(window) => GLFW.glfwMakeContextCurrent(window)
    }

    /// 文脈を今の糸から離す（別の糸で付け直せるように）。
    def releaseCurrent(context: Context): Unit \ IO = match context {
        case Context.Cgl(_)  => discard CGL.CGLSetCurrentContext(0i64)
        case Context.Glfw(_) => GLFW.glfwMakeContextCurrent(MemoryUtil.NULL)
    }

    /// 窓サーバへの繋がりを先に取る（macOS だけ。ほかの OS では何もしない）。**AWT を使う前に 1 回呼ぶ。**
    /// AWT（HeadlessFont・BufferedImage の字）を先に使うと、その後の CGL は 10017（kCGLBadConnection）で
    /// 必ず失敗する（2026-10-20 にこの Mac で確かめた）。繋がりはプロセスの間残るので、選んだ画素形式はすぐ捨てる。
    /// 入口の頭で設定を読む所（VideoOut.settingsOf・GpuShot.shotOf）が呼ぶ。失敗しても何もしない（open が理由を返す）。
    pub def connect(): Unit \ IO =
        let os = System.getProperty("os.name");
        if (Objects.isNull(os) or not String.startsWith(prefix = "Mac", os)) ()
        else try {
            region rc {
                let attribs: Array[Int32, rc] = Array#{
                    CGL.kCGLPFAOpenGLProfile, CGL.kCGLOGLPVersion_3_2_Core, CGL.kCGLPFAAccelerated, 0 } @ rc;
                let count: Array[Int32, rc] = Array#{0} @ rc;
                let pix = MemoryUtil.memAllocPointer(1);
                let chosen = CGL.CGLChoosePixelFormat(attribs, pix, count);
                let format = pix.get(0);
                MemoryUtil.memFree(pix);
                if (chosen == 0 and format != 0i64) discard CGL.CGLDestroyPixelFormat(format) else ()
            }
        } catch {
            case _: Throwable => ()
        }

    /// macOS なら CGL、ほかは GLFW の隠し窓。
    def openContext(): Result[String, Context] \ IO =
        let os = System.getProperty("os.name");
        let mac = not Objects.isNull(os) and String.startsWith(prefix = "Mac", os);
        try {
            if (mac) openCgl() else openGlfw()
        } catch {
            case e: Throwable => Err("GL の文脈を作れない: ${e.toString()}")
        }

    /// CGL: 3.2 Core（macOS では 4.1 Core が返る）・ハードウェアの描き手・RGBA。
    def openCgl(): Result[String, Context] \ IO = region rc {
        let attribs: Array[Int32, rc] = Array#{
            CGL.kCGLPFAOpenGLProfile, CGL.kCGLOGLPVersion_3_2_Core,
            CGL.kCGLPFAColorSize, 24, CGL.kCGLPFAAlphaSize, 8,
            CGL.kCGLPFAAccelerated, 0 } @ rc;
        let count: Array[Int32, rc] = Array#{0} @ rc;
        let pix = MemoryUtil.memAllocPointer(1);
        let chosen = CGL.CGLChoosePixelFormat(attribs, pix, count);
        let format = pix.get(0);
        MemoryUtil.memFree(pix);
        if (chosen == 10017) Err("CGLChoosePixelFormat が 10017（窓サーバに繋げない。AWT を先に使った・ログインの外で流している — GlOffscreen.connect を入口の頭で呼ぶ）")
        else if (chosen != 0 or format == 0i64) Err("CGLChoosePixelFormat が ${chosen}（画面・GPU の無い所）")
        else {
            let ctxBuf = MemoryUtil.memAllocPointer(1);
            let made = CGL.CGLCreateContext(format, 0i64, ctxBuf);
            let ctx = ctxBuf.get(0);
            MemoryUtil.memFree(ctxBuf);
            discard CGL.CGLDestroyPixelFormat(format);
            if (made != 0 or ctx == 0i64) Err("CGLCreateContext が ${made}")
            else if (CGL.CGLSetCurrentContext(ctx) != 0) { discard CGL.CGLDestroyContext(ctx); Err("CGLSetCurrentContext に失敗") }
            else Ok(Context.Cgl(ctx))
        }
    }

    /// GLFW の隠し窓（design 寸は FBO が持つので窓は 1×1 でよい）。
    def openGlfw(): Result[String, Context] \ IO =
        if (not GLFW.glfwInit()) Err("glfwInit に失敗（画面の無い所）")
        else {
            GLFW.glfwDefaultWindowHints();
            GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MAJOR, 3);
            GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MINOR, 3);
            GLFW.glfwWindowHint(GLFW.GLFW_OPENGL_PROFILE, GLFW.GLFW_OPENGL_CORE_PROFILE);
            GLFW.glfwWindowHint(GLFW.GLFW_OPENGL_FORWARD_COMPAT, GL11.GL_TRUE);
            GLFW.glfwWindowHint(GLFW.GLFW_VISIBLE, GL11.GL_FALSE);
            let window = GLFW.glfwCreateWindow(1, 1, "flix-ge-offscreen", MemoryUtil.NULL, MemoryUtil.NULL);
            if (window == MemoryUtil.NULL) { GLFW.glfwTerminate(); Err("glfwCreateWindow に失敗") }
            else { GLFW.glfwMakeContextCurrent(window); Ok(Context.Glfw(window)) }
        }

    def closeContext(context: Context): Unit \ IO = match context {
        case Context.Cgl(ctx) =>
            discard CGL.CGLSetCurrentContext(0i64);
            discard CGL.CGLDestroyContext(ctx)
        case Context.Glfw(window) =>
            GLFW.glfwDestroyWindow(window);
            GLFW.glfwTerminate()
    }

    /// 色（RGBA8 のテクスチャ）と深さ・ステンシル（シェーダー面を多角形で抜くのに使う）の FBO。bind したまま返す。
    def makeFramebuffer(width: Int32, height: Int32): (Int32, Int32, Int32) \ IO =
        let tex = GL11.glGenTextures();
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex);
        GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, GL11.GL_RGBA8, width, height, 0,
                          GL12.GL_BGRA, GL12.GL_UNSIGNED_INT_8_8_8_8_REV, (MemoryUtil.NULL: Int64));
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_NEAREST);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_NEAREST);
        let depthStencil = GL30.glGenRenderbuffers();
        GL30.glBindRenderbuffer(GL30.GL_RENDERBUFFER, depthStencil);
        GL30.glRenderbufferStorage(GL30.GL_RENDERBUFFER, GL30.GL_DEPTH24_STENCIL8, width, height);
        let fbo = GL30.glGenFramebuffers();
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, fbo);
        GL30.glFramebufferTexture2D(GL30.GL_FRAMEBUFFER, GL30.GL_COLOR_ATTACHMENT0, GL11.GL_TEXTURE_2D, tex, 0);
        GL30.glFramebufferRenderbuffer(GL30.GL_FRAMEBUFFER, GL30.GL_DEPTH_STENCIL_ATTACHMENT, GL30.GL_RENDERBUFFER, depthStencil);
        (fbo, tex, depthStencil)

    /// 片付ける（GL の物と文脈）。
    pub def close(session: Session): Unit \ IO =
        let SessionData.SessionData({colorTex = colorTex, context = context, depthStencil = depthStencil, fbo = fbo | _}) = session;
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, 0);
        GL30.glDeleteFramebuffers(fbo);
        GL30.glDeleteRenderbuffers(depthStencil);
        GL11.glDeleteTextures(colorTex);
        closeContext(context)

    // ── テクスチャの新しさ ──

    /// ファイルの (パス, 大きさ, 更新時刻)。無ければ (パス, -1, -1)。
    pub def stampOf(path: String): (String, Int64, Int64) \ IO =
        let file = new File(path);
        if (file.isFile()) (path, file.length(), file.lastModified()) else (path, -1i64, -1i64)

    /// manifest（今の project.json の textures）のうち、開いた時から描き直された・足された絵を読み直す。
    /// 戻り値は読み直した枚数。描き直した PNG が次の 1 枚にすぐ出るように、撮る前に毎回呼ぶ。
    /// WhyNot: 中身の SHA を毎回取らない — プレビュー 1 枚の予算（0.1 秒）に、全部の絵を読む時間が入らない。
    ///   大きさと更新時刻が両方同じまま中身だけ変わる書き方（同じ秒・同じ大きさの上書き）は見逃す。
    pub def refreshTextures(session: Session, manifest: List[RenderAsset.TextureEntry]): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let SessionData.SessionData({glLog = glLog, paint = paint, stamps = stamps | _}) = session;
        manifest |> List.foldLeft((count, entry) -> {
            let now = stampOf(entry#path);
            if (Map.get(entry#name, Ref.get(stamps)) == Some(now)) count
            else {
                Ref.put(Map.insert(entry#name, now, Ref.get(stamps)), stamps);
                let (_, size, _) = now;
                if (size < 0i64) count
                else {
                    Option.forEach(info -> RenderTexture.deleteTexture(glLog#gl, info), RenderPaint.GlPaint.textureInfo(paint, entry#name));
                    RenderPaint.GlPaint.putTexture(entry#name, LwjglAssets.loadTexture(RenderPaint.GlPaint.glUploads(glLog#gl), entry#path, entry#hasAlpha), paint);
                    count + 1
                }
            }
        }, 0)
    }

    // ── 字と絵（動画の口が、App を通さずに場面を組む時に使う）──

    /// 今のフォントのアトラス（名前 → アトラス。字が育つと中身が変わるので、コマごとに引き直す）。
    pub def fontTable(session: Session): Map[String, FontAtlas] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let SessionData.SessionData(s) = session;
        Ref.get(s#fonts#atlases)
    }

    /// textureName のフォントに字を足す（Platform.GpuResources.ensureGlyphs と同じ）。
    pub def ensureGlyphs(session: Session, textureName: String, codepoints: Set[Int32]): Unit \ IO =
        let SessionData.SessionData(s) = session;
        RenderPaint.ensureGlyphs(s#fonts, textureName, codepoints)

    /// ファイルの無い絵（ドット絵のアトラスなど）を名前で載せる。同じ名前・同じ key なら何もしない。
    /// argb = width × height の行優先の ARGB。
    pub def uploadImage(session: Session, name: String, key: String, width: Int32, height: Int32, argb: Vector[Int32]): Unit \ IO =
        let SessionData.SessionData({glLog = glLog, paint = paint | _}) = session;
        RenderPaint.GlPaint.ensureTexture(glLog#gl, paint, name, key, width, height, argb)

    // ── 塗る ──

    /// handle が受け持つ effect の束（GpuShot の型の差に使う）。音は持たない。
    pub type alias HandledEffects = Platform.Input + Platform.Window + Platform.FrameClock + Platform.Rendering
                             + Platform.Diagnostics + Platform.Annotation + RenderTarget.Target + Platform.Tasks

    /// f の中の Platform の effect と Target を、このセッションの FBO へ塗る形で受ける（App の 1 コマを描く口をそのまま呼べる）。
    /// 入力・カーソル・窓の問いには「何も起きていない」で答える。画面のコマは最後の 1 枚が FBO に残る（readImage・readRgba で読む）ので、
    /// presentFrame は何もしない。
    pub def handle(session: Session, f: Unit -> a \ ef): a \ (ef - HandledEffects) + IO =
        let SessionData.SessionData({design = design, fbo = fbo, fonts = fonts, glLog = glLog, height = height, paint = paint, width = width | _}) = session;
        let {gl = gl, onScreenFrame = onScreenFrame} = glLog;
        let size: Unit -> (Int32, Int32) \ IO = () -> checked_ecast((width, height));
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, fbo);
        // WhyNot 並びを変えない: op は内側の handler から順にたどるので、sprite ごとに呼ぶ GpuResources を一番内側に置く。
        // WhyNot: 7 つの handler を 1 つの def で入れ子にしない — 引くエフェクトの式が段ごとに重なり、型検査が 1 つの def で 250MB を超える。
        GlPaintHandlers.handleTarget(gl, paint, size, () ->
        handleWindowless(design, () ->
        GlPaintHandlers.handleDiagnostics(paint, () ->
        Platform.runTasksInPlace(() ->
        handleRendering(gl, paint, fonts, size, (_, _) -> onScreenFrame(), f)))))

    /// f の中の Platform.Rendering（Draw3d・Draw2d・GpuResources）を paint で受ける（handle の内側の 3 段）。
    def handleRendering(gl: GlContext, paint: RenderPaint.GlPaint.Paint, fonts: RenderPaint.Fonts, size: Unit -> (Int32, Int32) \ IO,
                        onScreen: (Int64, Int64) -> Unit \ IO, f: Unit -> a \ ef): a \ (ef - Platform.Rendering) + IO =
        GlPaintHandlers.handleDraw3d(false, paint, () ->
        GlPaintHandlers.handleDraw2d(gl, paint, size, onScreen, () ->
        GlPaintHandlers.handleGpuResources(gl, paint, fonts, f)))

    /// 窓の無い所の入力・窓・時計・注釈: 何も押されていない・閉じない・1/60 秒ずつ進む・注釈は書かない（WebGPU の 1 枚撮りの session も使う）。
    pub def handleWindowless(design: Vec2.Vec2, f: Unit -> a \ ef): a \ ef - Platform.Input - Platform.Window - Platform.FrameClock - Platform.Annotation =
        run f() with handler Platform.Input {
            def isKeyPressed(_key, k) = k(false)
            def getMousePosition(k) = k(Vec2.zero())
            def isMouseButtonPressed(_button, k) = k(false)
            def isGamepadTouched(k) = k(false)
            def gamepadSticks(k) = k({ left = Vec2.zero(), right = Vec2.zero() })
            def gamepadKind(k) = k(GamepadMap.PadKind.Unknown)
            def consumeScrollDelta(k) = k(0.0)
            def consumeMouseDelta(k) = k(Vec2.zero())
            def isWindowFocused(k) = k(true)
        } with handler Platform.Window {
            def pollEvents(k) = k(())
            def shouldClose(k) = k(false)
            def setShouldClose(_close, k) = k()
            def getViewportRect(k) = k({ position = Vec2.zero(), size = design })
            def getDisplay(k) = k(Display.desktop(design))
            def presentFrame(k) = k(())
            def setCursor(_cursor, k) = k(())
            def setCursorVisible(_visible, k) = k(())
            def setMouseCaptured(_captured, k) = k(())
            def setFullscreen(_on, k) = k(())
            def isFullscreen(k) = k(false)
            def setDebugBadge(_enabled, k) = k(())
            def saveThumbnail(_path, _width, _height, k) = k(false)
        } with handler Platform.FrameClock {
            def getDeltaTime(k) = k(Duration.seconds(1.0 / 60.0))
            def wallTimeMillis(k) = k(0i64)
        } with handler Platform.Annotation {
            def saveAnnotation(_req, k) = k(None)
        }

    // ── 読み戻す ──

    /// 最後に塗った画面のコマを RGBA の生の画素で buf へ読む（width × height × 4 バイト・下の行から）。
    /// 上下は直さない（ffmpeg の vflip に任せる）。buf は呼ぶ側が持ち回す（毎コマ 2.3 MB を作り直さない）。
    pub def readRgba(session: Session, buf: ByteBuffer): Unit \ IO =
        let SessionData.SessionData({fbo = fbo, height = height, width = width | _}) = session;
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, fbo);
        GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, 1);
        discard buf.clear();
        GL11.glReadPixels(0, 0, width, height, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, buf)

    /// 読み戻しを次のコマと重ねるための置き場。start = 最後に塗った画面のコマを写し始める（終わるのを待たない。続けて次のコマを塗ってよい）・
    /// finish = 写したコマを受け取る（写し終わるまで待つ。画素の並びは readRgba と同じ）・destroy = 使い終わったら 1 度呼ぶ。
    pub type alias Readback = { start = Unit -> Unit \ IO, finish = ByteBuffer -> Unit \ IO, destroy = Unit -> Unit \ IO }

    /// 1 コマの大きさの置き場（pixel buffer）を 1 つ作る。
    pub def freshReadback(session: Session): Readback \ IO =
        let (w, h) = sizeOf(session);
        let id = GL15.glGenBuffers();
        GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, id);
        GL15.glBufferData(GL21.GL_PIXEL_PACK_BUFFER, Int32.toInt64(w * h * 4), GL15.GL_STREAM_READ);
        GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, 0);
        { start = () -> startReadback(session, id), finish = buf -> finishReadback(id, buf), destroy = () -> GL15.glDeleteBuffers(id) }

    def startReadback(session: Session, readback: Int32): Unit \ IO =
        let SessionData.SessionData({fbo = fbo, height = height, width = width | _}) = session;
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, fbo);
        GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, 1);
        GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, readback);
        GL11.glReadPixels(0, 0, width, height, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, 0i64);
        // WhyNot: 結び付けたまま返さない — 次の readRgba・readImage が CPU のメモリでなくこの置き場へ書く。
        GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, 0);
        GL11.glFlush()

    def finishReadback(readback: Int32, buf: ByteBuffer): Unit \ IO =
        GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, readback);
        let mapped = GL15.glMapBuffer(GL21.GL_PIXEL_PACK_BUFFER, GL15.GL_READ_ONLY);
        if (Objects.isNull(mapped)) {
            GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, 0);
            throw new IllegalStateException("GlOffscreen: 読み戻しの置き場を開けない（GL の誤り ${GL11.glGetError()}）")
        } else {
            discard buf.clear();
            discard buf.put(mapped);
            let kept = GL15.glUnmapBuffer(GL21.GL_PIXEL_PACK_BUFFER);
            GL15.glBindBuffer(GL21.GL_PIXEL_PACK_BUFFER, 0);
            if (kept) () else throw new IllegalStateException("GlOffscreen: 読み戻したコマの中身が失われた")
        }

    /// readRgba の大きさの入れ物（直のメモリ）。
    pub def freshBuffer(session: Session): ByteBuffer \ IO =
        let (w, h) = sizeOf(session);
        ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())

    /// 最後に塗った画面のコマを、左上原点の RGB の画像にする（PNG に書く 1 枚撮り用）。
    pub def readImage(session: Session): BufferedImage \ IO = region rc {
        let SessionData.SessionData(s) = session;
        let (w, h) = (s#width, s#height);
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, s#fbo);
        GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, 4);
        let ints = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder()).asIntBuffer();
        // BGRA + 8_8_8_8_REV = int 1 つが 0xAARRGGBB（Java の ARGB と同じ並び）。
        GL11.glReadPixels(0, 0, w, h, GL12.GL_BGRA, GL12.GL_UNSIGNED_INT_8_8_8_8_REV, ints);
        let pixels: Array[Int32, rc] = Array.empty(rc, w * h);
        // GL は下の行から。行ごとに上下を返して詰める。
        List.range(0, h) |> List.forEach(y -> {
            discard ints.position((h - 1 - y) * w);
            discard ints.get(pixels, y * w, w)
        });
        // 1i32 = TYPE_INT_RGB。
        let image = new BufferedImage(w, h, 1i32);
        image.setRGB(0, 0, w, h, pixels, 0, w);
        image
    }

    // ── 1 行を float で塗って読む（gl-parity の式の行）──

    /// drawFloatRows の uniform の値（配列は成分を並べた物。vec3 の配列なら 3 個ずつ）。
    pub enum RowUniform {
        case IntValue(Int32)
        case FloatValue(Float64)
        case Vec2Value(Float64, Float64)
        case Vec3Value(Float64, Float64, Float64)
        case FloatArray(Vector[Float64])
        case Vec2Array(Vector[Float64])
        case Vec3Array(Vector[Float64])
        case Matrix(Mat4.Mat4)
    }

    /// 入力の絵の 1 段の画素。Float32Rgba = 行 0 から rgba を 4 個ずつ（RGBA32F で上げる）・Argb8 = 行 0 から ARGB（RGBA8 で上げる。
    /// 3D の描き手が場面の絵を上げる形と同じ）。
    pub enum RowTexels {
        case Float32Rgba(Vector[Float32])
        case Argb8(Vector[Int32])
    }

    /// 入力の絵の 1 段。
    pub type alias RowLevel = { width = Int32, height = Int32, texels = RowTexels }

    /// 入力の絵 1 枚。sampler = 読む sampler2D の名前・levels = 段 0 から・linear = 画素の間と段の間をなめらかにつなぐか
    /// （偽なら一番近い画素と段 0。読み方は 3D の描き手の材質の sampler と同じ。端は端の画素を読む）。
    pub type alias RowTexture = { sampler = String, levels = List[RowLevel], linear = Bool }

    /// 今の糸の GL の文脈で、frag（#version 330 core・`out vec4 fragColor`）を width × 1 の RGBA32F の描き先へ uniform の組ごとに 1 回ずつ塗り、
    /// 組ごとに画素の rgba を左から width × 4 個の Float32 で読み返す（GPU の式を 8 bit に丸めずに CPU の式と比べる口）。
    /// textures は unit 0 から順に貼る。frag の画素の位置は gl_FragCoord.x（画素の真ん中・0.5 から）。組めなければ Err(理由)。
    /// 塗った後は描き先を 0（既定の FBO）・選ぶ unit を 0・program と VAO を 0 にし、使った unit の sampler オブジェクトを外したままにする。
    /// viewport（width × 1）と、切った blend・深度の判定・scissor・面の裏の間引きは塗る前の物へ戻さない（呼ぶ側が置き直す）。
    pub def drawFloatRows(fragment: String, width: Int32, textures: List[RowTexture],
                          uniformSets: List[List[(String, RowUniform)]]): Result[String, List[Vector[Float32]]] \ IO =
        match RenderShader.tryCreateProgram(GlCallLog.plain(), rowVertexSource(), fragment, "gl-parity:row") {
            case None          => Err("1 行の塗りのプログラムが組めない（GLSL のエラーは上の行）")
            case Some(program) =>
                let target = createRowTarget(width);
                if (GL30.glCheckFramebufferStatus(GL30.GL_FRAMEBUFFER) == GL30.GL_FRAMEBUFFER_COMPLETE)
                    drawRowsInto(program, target, width, textures, uniformSets)
                else {
                    deleteRowTarget(target);
                    GL20.glDeleteProgram(program);
                    Err("RGBA32F の描き先を作れない GL")
                }
        }

    def drawRowsInto(program: Int32, target: (Int32, Int32), width: Int32, textures: List[RowTexture],
                     uniformSets: List[List[(String, RowUniform)]]): Result[String, List[Vector[Float32]]] \ IO =
        let vao = GL30.glGenVertexArrays();
        let texIds = textures |> List.mapWithIndex((unit, t) -> uploadRowTexture(unit, t));
        GL11.glDisable(GL11.GL_BLEND);
        GL11.glDisable(GL11.GL_DEPTH_TEST);
        GL11.glDisable(GL11.GL_SCISSOR_TEST);
        GL11.glDisable(GL11.GL_CULL_FACE);
        GL11.glViewport(0, 0, width, 1);
        GL20.glUseProgram(program);
        GL30.glBindVertexArray(vao);
        textures |> List.forEachWithIndex((unit, t) -> GL20.glUniform1i(GL20.glGetUniformLocation(program, t#sampler), unit));
        let rows = uniformSets |> List.map(set -> {
            set |> List.forEach(nu -> { let (name, u) = nu; putRowUniform(GL20.glGetUniformLocation(program, name), u) });
            GL11.glDrawArrays(GL11.GL_TRIANGLES, 0, 3);
            readRowFloats(width)
        });
        GL30.glBindVertexArray(0);
        GL20.glUseProgram(0);
        GL30.glDeleteVertexArrays(vao);
        texIds |> List.forEach(id -> GL11.glDeleteTextures(id));
        GL13.glActiveTexture(GL13.GL_TEXTURE0);
        deleteRowTarget(target);
        GL20.glDeleteProgram(program);
        Ok(rows)

    /// 描き先を 0（既定の FBO）へ戻し、1 行の描き先を消す。
    def deleteRowTarget(target: (Int32, Int32)): Unit \ IO =
        let (fbo, tex) = target;
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, 0);
        GL30.glDeleteFramebuffers(fbo);
        GL11.glDeleteTextures(tex)

    /// 画面いっぱいの三角形 1 枚（頂点の属性は読まない）。
    def rowVertexSource(): String =
        "#version 330 core\n" +
        "void main() {\n" +
        "    vec2 corner = vec2(float((gl_VertexID & 1) * 4 - 1), float((gl_VertexID & 2) * 2 - 1));\n" +
        "    gl_Position = vec4(corner, 0.0, 1.0);\n" +
        "}\n"

    /// width × 1 の RGBA32F の FBO（bind したまま返す）。
    def createRowTarget(width: Int32): (Int32, Int32) \ IO = createFloatTarget(width, 1)

    /// width × height の RGBA32F の FBO（bind したまま返す）。
    def createFloatTarget(width: Int32, height: Int32): (Int32, Int32) \ IO =
        let tex = GL11.glGenTextures();
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex);
        GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, GL30.GL_RGBA32F, width, height, 0, GL11.GL_RGBA, GL11.GL_FLOAT, 0i64);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_NEAREST);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_NEAREST);
        let fbo = GL30.glGenFramebuffers();
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, fbo);
        GL30.glFramebufferTexture2D(GL30.GL_FRAMEBUFFER, GL30.GL_COLOR_ATTACHMENT0, GL11.GL_TEXTURE_2D, tex, 0);
        (fbo, tex)

    /// 入力の絵を unit に上げて貼る。
    // WhyNot: sampler オブジェクトを unit に残したまま貼らない — 3D の描き手が unit に貼った sampler が、テクスチャの読み方の設定より勝つ。
    def uploadRowTexture(unit: Int32, t: RowTexture): Int32 \ IO =
        let id = GL11.glGenTextures();
        GL13.glActiveTexture(GL13.GL_TEXTURE0 + unit);
        GL33.glBindSampler(unit, 0);
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, id);
        t#levels |> List.forEachWithIndex((level, l) -> uploadRowLevel(level, l));
        let mipped = List.length(t#levels) > 1;
        let minFilter = match (t#linear, mipped) {
            case (true, true)   => GL11.GL_LINEAR_MIPMAP_LINEAR
            case (true, false)  => GL11.GL_LINEAR
            case (false, _)     => GL11.GL_NEAREST
        };
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, minFilter);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, if (t#linear) GL11.GL_LINEAR else GL11.GL_NEAREST);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_S, GL12.GL_CLAMP_TO_EDGE);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_T, GL12.GL_CLAMP_TO_EDGE);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL12.GL_TEXTURE_BASE_LEVEL, 0);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL12.GL_TEXTURE_MAX_LEVEL, Int32.max(0, List.length(t#levels) - 1));
        id

    def uploadRowLevel(level: Int32, l: RowLevel): Unit \ IO = match l#texels {
        case RowTexels.Float32Rgba(values) =>
            let buf = MemoryUtil.memAllocFloat(Int32.max(1, Vector.length(values)));
            Vector.forEach(v -> discard buf.put(v), values);
            discard buf.flip();
            GL11.glTexImage2D(GL11.GL_TEXTURE_2D, level, GL30.GL_RGBA32F, l#width, l#height, 0, GL11.GL_RGBA, GL11.GL_FLOAT, buf);
            MemoryUtil.memFree(buf)
        case RowTexels.Argb8(pixels) =>
            let buf = MemoryUtil.memAllocInt(Int32.max(1, Vector.length(pixels)));
            Vector.forEach(v -> discard buf.put(v), pixels);
            discard buf.flip();
            GL11.glTexImage2D(GL11.GL_TEXTURE_2D, level, GL11.GL_RGBA, l#width, l#height, 0, GL12.GL_BGRA, GL12.GL_UNSIGNED_INT_8_8_8_8_REV, buf);
            MemoryUtil.memFree(buf)
    }

    def putRowUniform(loc: Int32, u: RowUniform): Unit \ IO = match u {
        case RowUniform.IntValue(i)         => GL20.glUniform1i(loc, i)
        case RowUniform.FloatValue(x)       => GL20.glUniform1f(loc, RenderUtil.f32(x))
        case RowUniform.Vec2Value(x, y)     => GL20.glUniform2f(loc, RenderUtil.f32(x), RenderUtil.f32(y))
        case RowUniform.Vec3Value(x, y, z)  => GL20.glUniform3f(loc, RenderUtil.f32(x), RenderUtil.f32(y), RenderUtil.f32(z))
        case RowUniform.FloatArray(values)  => GL20.glUniform1fv(loc, floatArrayOf(values))
        case RowUniform.Vec2Array(values)   => GL20.glUniform2fv(loc, floatArrayOf(values))
        case RowUniform.Vec3Array(values)   => GL20.glUniform3fv(loc, floatArrayOf(values))
        case RowUniform.Matrix(m)           => GL20.glUniformMatrix4fv(loc, false, floatArrayOf(Mat4.toColumns(m)))
    }

    def floatArrayOf(values: Vector[Float64]): Array[Float32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = Array.repeat(Global, Int32.max(1, Vector.length(values)), 0.0f32);
        Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, out), values);
        out
    }

    /// 今の糸の GL の文脈で、三角形（positions = 頂点の xyz・indices = 3 つで 1 枚）を行列 matrix（world → clip）で size × size の描き先へ
    /// 深度つきで塗り、画素の深度（gl_FragCoord.z = NDC の z × 0.5 + 0.5。何も無い画素は 1）を size × size 個の Float32 で返す。
    /// 行 0 が NDC の y = −1 側（3D の描き手の影の地図と同じ）。面は表も裏も塗る。組めなければ Err(理由)。
    /// 塗った後は描き先を 0（既定の FBO）・program と VAO を 0 にし、深度の判定は切る。viewport と面の裏の間引きは戻さない（呼ぶ側が置き直す）。
    /// 正射影の三角形の道（CPU の深度マップ）と GL の clip を gl-parity が突き合わせる口。
    pub def drawDepthTriangles(positions: Vector[Float64], indices: Vector[Int32], matrix: Mat4.Mat4,
                               size: Int32): Result[String, Vector[Float32]] \ IO =
        let vertex = "#version 330 core\nlayout(location = 0) in vec3 aPos;\nuniform mat4 uMatrix;\nvoid main() {\n    gl_Position = uMatrix * vec4(aPos, 1.0);\n}\n";
        let fragment = "#version 330 core\nout vec4 fragColor;\nvoid main() {\n    fragColor = vec4(gl_FragCoord.z, 0.0, 0.0, 1.0);\n}\n";
        match RenderShader.tryCreateProgram(GlCallLog.plain(), vertex, fragment, "gl-parity:depth") {
            case None          => Err("深度の塗りのプログラムが組めない（GLSL のエラーは上の行）")
            case Some(program) =>
                let target = createFloatTarget(size, size);
                let depthBuffer = GL30.glGenRenderbuffers();
                GL30.glBindRenderbuffer(GL30.GL_RENDERBUFFER, depthBuffer);
                GL30.glRenderbufferStorage(GL30.GL_RENDERBUFFER, GL30.GL_DEPTH_COMPONENT24, size, size);
                GL30.glFramebufferRenderbuffer(GL30.GL_FRAMEBUFFER, GL30.GL_DEPTH_ATTACHMENT, GL30.GL_RENDERBUFFER, depthBuffer);
                if (GL30.glCheckFramebufferStatus(GL30.GL_FRAMEBUFFER) == GL30.GL_FRAMEBUFFER_COMPLETE) {
                    let values = drawDepthInto(program, size, positions, indices, matrix);
                    GL30.glDeleteRenderbuffers(depthBuffer);
                    deleteRowTarget(target);
                    GL20.glDeleteProgram(program);
                    Ok(values)
                } else {
                    GL30.glDeleteRenderbuffers(depthBuffer);
                    deleteRowTarget(target);
                    GL20.glDeleteProgram(program);
                    Err("深度つきの RGBA32F の描き先を作れない GL")
                }
        }

    def drawDepthInto(program: Int32, size: Int32, positions: Vector[Float64], indices: Vector[Int32], matrix: Mat4.Mat4): Vector[Float32] \ IO =
        let vao = GL30.glGenVertexArrays();
        GL30.glBindVertexArray(vao);
        let vbo = GL15.glGenBuffers();
        GL15.glBindBuffer(GL15.GL_ARRAY_BUFFER, vbo);
        let vertexBuf = MemoryUtil.memAllocFloat(Int32.max(1, Vector.length(positions)));
        Vector.forEach(v -> discard vertexBuf.put(RenderUtil.f32(v)), positions);
        discard vertexBuf.flip();
        GL15.glBufferData(GL15.GL_ARRAY_BUFFER, vertexBuf, GL15.GL_STATIC_DRAW);
        MemoryUtil.memFree(vertexBuf);
        GL20.glEnableVertexAttribArray(0);
        GL20.glVertexAttribPointer(0, 3, GL11.GL_FLOAT, false, 12, 0i64);
        let ibo = GL15.glGenBuffers();
        GL15.glBindBuffer(GL15.GL_ELEMENT_ARRAY_BUFFER, ibo);
        let indexBuf = MemoryUtil.memAllocInt(Int32.max(1, Vector.length(indices)));
        Vector.forEach(i -> discard indexBuf.put(i), indices);
        discard indexBuf.flip();
        GL15.glBufferData(GL15.GL_ELEMENT_ARRAY_BUFFER, indexBuf, GL15.GL_STATIC_DRAW);
        MemoryUtil.memFree(indexBuf);
        GL11.glDisable(GL11.GL_BLEND);
        GL11.glDisable(GL11.GL_SCISSOR_TEST);
        GL11.glDisable(GL11.GL_CULL_FACE);
        GL11.glViewport(0, 0, size, size);
        GL11.glClearColor(1.0f32, 1.0f32, 1.0f32, 1.0f32);
        GL11.glClearDepth(1.0);
        GL11.glDepthMask(true);
        GL11.glClear(GL11.GL_COLOR_BUFFER_BIT + GL11.GL_DEPTH_BUFFER_BIT);
        GL11.glEnable(GL11.GL_DEPTH_TEST);
        GL11.glDepthFunc(GL11.GL_LESS);
        GL20.glUseProgram(program);
        GL20.glUniformMatrix4fv(GL20.glGetUniformLocation(program, "uMatrix"), false, floatArrayOf(Mat4.toColumns(matrix)));
        GL11.glDrawElements(GL11.GL_TRIANGLES, Vector.length(indices), GL11.GL_UNSIGNED_INT, 0i64);
        GL11.glDisable(GL11.GL_DEPTH_TEST);
        let depths = readRowFloatsOf(size, size);
        GL30.glBindVertexArray(0);
        GL20.glUseProgram(0);
        GL30.glDeleteVertexArrays(vao);
        GL15.glDeleteBuffers(vbo);
        GL15.glDeleteBuffers(ibo);
        Vector.range(0, size * size) |> Vector.map(k -> Vector.get(k * 4, depths))

    def readRowFloatsOf(width: Int32, height: Int32): Vector[Float32] \ IO =
        let buf = MemoryUtil.memAllocFloat(width * height * 4);
        GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, 4);
        GL11.glReadPixels(0, 0, width, height, GL11.GL_RGBA, GL11.GL_FLOAT, buf);
        let values = Vector.range(0, width * height * 4) |> Vector.map(i -> buf.get(i));
        MemoryUtil.memFree(buf);
        values

    def readRowFloats(width: Int32): Vector[Float32] \ IO = readRowFloatsOf(width, 1)
}
