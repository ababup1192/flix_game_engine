// GpuShot — 窓なしの 1 枚撮り（make render SHOT= の renderShots・Studio の会話のプレビューと bin/fge talk shot の shotOf）を GPU で塗る。
// 塗る道は実機と同じ（App の view → Render.drawWith → render_gl の塗りのコア）で、行き先が窓ではなく
// GpuOffscreen の描き先になるだけ（描き手は窓と同じ FLIX_GE_BACKEND で選び、既定は WebGPU）。device・フォント・テクスチャは
// 最初の 1 枚で用意し、待ち受けの間持ち続ける。WebGPU が使えなければ GL で、GL も使えない所（画面の無い機械）では、
// 渡された SoftRaster の撮り方に戻る。
// 比べ（reference-check・compare）には使わない —— 人が見る絵だけ GPU で塗る（docs/design/render-speed.md 柱 3）。
//
// ゲームに置く形（src/E2e.flix の窓なしの入口）:
//   let app = Game.app(…);
//   let shot = GpuShot.shotOf(GpuShot.modeOf(ProcessEnv.snapshot()), app, SceneRender.shotWorld, SceneRender.shotOf);
//   App.Headless.serve(App.onShotRequest(shot, app))
pub mod GpuShot {
    import java.awt.image.BufferedImage
    import java.awt.image.RenderedImage
    import java.util.{List => JList}
    import javax.imageio.metadata.IIOMetadata
    import java.io.File
    import java.lang.ProcessHandle
    import java.lang.Throwable
    import javax.imageio.IIOImage
    import javax.imageio.ImageIO
    import javax.imageio.ImageWriteParam
    import javax.imageio.stream.FileImageOutputStream

    /// 塗る物の選び方（環境変数 FGE_GPU）。Auto = GPU を試し、駄目なら SoftRaster（1 行知らせる）・
    /// On = GPU だけ（駄目ならその旨を返す）・Off = いつも SoftRaster。
    pub enum Mode with Eq, ToString {
        case Auto
        case On
        case Off
    }

    /// 環境変数の表から（入口の頭で読んだ表を渡す）。知らない値は Auto。
    pub def modeOf(env: Map[String, String]): Mode = match Map.get("FGE_GPU", env) {
        case Some("off") => Mode.Off
        case Some("on")  => Mode.On
        case _           => Mode.Auto
    }

    /// GPU の用意の今。
    enum State {
        case NotYet
        case Ready(GpuOffscreen.Session, PaintCache)
        case Unavailable(String)
    }

    /// 続けて塗る間に持ち回す物（作り置きのタイルなど）。同じ session の間だけ使える。
    pub enum PaintCache(App.Internal.Paint.TileCache)

    /// まだ何も塗っていない時の PaintCache。
    pub def freshPaintCache(): PaintCache = PaintCache.PaintCache(App.Internal.Paint.freshTileCache())

    /// world の 1 枚を session へ塗る（実機の 1 コマと同じ道）。画素は GpuOffscreen.readImage か readRgba で読む。
    pub def paintWorld(session: GpuOffscreen.Session, app: App.App[w, ef], world: w, cache: PaintCache):
            PaintCache \ (ef - GpuOffscreen.HandledEffects) + IO =
        let PaintCache.PaintCache(tiles) = cache;
        PaintCache.PaintCache(GpuOffscreen.handle(session, () -> App.Internal.Paint.paintOnce(app, world, tiles)))

    /// App.onShotRequest に渡す撮り方を作る。prepare = 撮る前に World を整える（時計を描き出しの時刻へ置くなど。
    /// SoftRaster の撮り方と同じ物を渡す）、soft = GPU が使えない時の撮り方。返す関数は PNG のパスを返す。
    /// GL は 1 本の糸で: 返す関数は、窓なしのゲームの答える糸（いつも同じ糸）からだけ呼ぶ。入口の頭（AWT を使う前）で作る。
    pub def shotOf(mode: Mode, app: App.App[w, ef], prepare: w -> w, soft: w -> String \ IO):
            (w -> String \ (ef - GpuOffscreen.HandledEffects) + IO) \ IO =
        // AWT（SoftRaster の撮り方・常駐の /run）より先に窓サーバへ繋いでおく（GlOffscreen.connect の doc）。
        // WhyNot: WebGPU で塗る時も繋ぐのを省かない — WebGPU を開けない機械では GL で塗り、GL は AWT の後では文脈を作れない。
        if (mode == Mode.Off) () else GlOffscreen.connect();
        let state = unsafe { Read[Global], Write[Global] } as IO { Ref.fresh(Global, (State.NotYet: State)) };
        let scale = 2;
        world -> {
            if (mode == Mode.Off) soft(world)
            else {
                let ready = match unsafe { Read[Global], Write[Global] } as IO { Ref.get(state) } {
                    case State.NotYet =>
                        let opened = openSession(scale);
                        let next = match opened {
                            case Ok(session) => State.Ready(session, freshPaintCache())
                            case Err(why)    =>
                                println("[shot] GPU が使えない: ${why} — SoftRaster で塗る");
                                State.Unavailable(why)
                        };
                        unsafe { Read[Global], Write[Global] } as IO { Ref.put(next, state) };
                        next
                    case other => other
                };
                match ready {
                    case State.Ready(session, cache) =>
                        // 描き直した PNG が次の 1 枚にすぐ出るように、撮る前に絵のファイルを見直す。
                        Option.forEach(manifest -> discard GpuOffscreen.refreshTextures(session, manifest), textureManifest());
                        let next = paintWorld(session, app, prepare(world), cache);
                        unsafe { Read[Global], Write[Global] } as IO { Ref.put(State.Ready(session, next), state) };
                        writeFastPng(GpuOffscreen.readImage(session), shotPath())
                    case _ if mode == Mode.On => bug!("FGE_GPU=on だが GPU が使えない")
                    case _ => soft(world)
                }
            }
        }

    /// 窓サーバへ先に繋ぐ（renderShots を使う入口の頭で、AWT を使う前に 1 回呼ぶ。Off では何もしない）。
    pub def connect(mode: Mode): Unit \ IO =
        if (mode == Mode.Off) () else GlOffscreen.connect()

    /// 場面の World と書く先の PNG のパスの組を、App の view で GPU に塗って書く（make render SHOT= の 1 枚・人と AI が見る絵）。
    /// scale = design の何倍の画素で塗るか。session は全部を撮る間だけ開き、最後に閉じる。
    /// 戻り値は書いたパスの列。Off・GPU が使えない・塗る途中の例外・WebGPU の誤りが 1 件以上の時は None
    /// （Auto は理由を 1 行知らせる。呼ぶ側がその回を SoftRaster で描き直す）。On でそうなったら止める。
    /// 入口の頭で connect(mode) を呼んでおく。
    // WhyNot: shotOf のように device を持ち続けない — 1 回の描き出しは撮り終えたら JVM ごと終わり、持つ先が無い。
    // WhyNot: WebGPU の誤りが出た絵を返さない — 誤りの出た命令は描かれず、欠けた絵を見て判断させてしまう。
    pub def renderShots(mode: Mode, scale: Int32, app: App.App[w, ef], shots: List[(w, String)]):
            Option[List[String]] \ (ef - GpuOffscreen.HandledEffects) + IO =
        renderAll(() -> openSession(scale), mode, session -> paintAll(session, app, shots))

    /// renderShots と同じだが、project.json の design でなく size の大きさで塗る（素材の見本のような小さい絵）。
    pub def renderShotsWith(size: { width = Int32, height = Int32 }, mode: Mode, scale: Int32, app: App.App[w, ef], shots: List[(w, String)]):
            Option[List[String]] \ (ef - GpuOffscreen.HandledEffects) + IO =
        renderAll(() -> openSessionWith(config -> { designWidth = size#width, designHeight = size#height | config }, scale), mode, session -> paintAll(session, app, shots))

    /// 描き出す 1 場面。path = 書く先の PNG・record = 塗り終えた後に呼ぶ側へ返す物（World は返さない）。
    pub type alias Shot[w, r] = { world = w, path = String, record = r }

    /// renderShots と同じ塗り方で、場面を組ごとに作って塗る。groups は 1 組の場面を作る関数の列で、前の組を塗り終えてから次を呼ぶ。
    /// 戻り値は書いたパスと record の列。組を作れなければ、そこで止めて理由を Some(Err(..)) で返す。None は renderShots と同じ。
    // WhyNot: 作れない理由を例外で投げさせない — renderAll が「GPU で塗れない」と取り違え、呼ぶ側が CPU で全部をやり直す。
    pub def renderShotGroups(mode: Mode, scale: Int32, app: App.App[w, ef], groups: List[Unit -> Result[e, List[Shot[w, r]]] \ IO]):
            Option[Result[e, List[(String, r)]]] \ (ef - GpuOffscreen.HandledEffects) + IO =
        renderAllOrStop(() -> openSession(scale), mode, session ->
            groups |> List.foldLeft((acc, build) -> match acc {
                case Err(_)     => acc
                case Ok(before) => paintGroup(session, app, before, build)
            }, Ok((freshPaintCache(), Nil))) |> Result.map(painted -> List.reverse(snd(painted))))

    def paintGroup(session: GpuOffscreen.Session, app: App.App[w, ef], before: (PaintCache, List[(String, r)]),
                   build: Unit -> Result[e, List[Shot[w, r]]] \ IO): Result[e, (PaintCache, List[(String, r)])] \ (ef - GpuOffscreen.HandledEffects) + IO =
        match build() {
            case Err(why)  => Err(why)
            case Ok(shots) => Ok(shots |> List.foldLeft((acc, shot) -> {
                let (cache, done) = acc;
                let (next, path) = paintShot(session, app, cache, (shot#world, shot#path));
                (next, (path, shot#record) :: done)
            }, before))
        }

    /// 続けて塗る World の列と、塗った絵の受け取り手（何枚目か, 絵）。
    pub type alias Job[w] = { app = App.App[w, {}], worlds = List[w], write = (Int32, BufferedImage) -> Unit \ IO }

    /// renderShots と同じ塗り方で、view の違う App や動きのコマの列を、1 つの session で続けて塗る。戻り値は塗った枚数。
    pub def renderJobs(mode: Mode, scale: Int32, jobs: List[Job[w]]): Option[Int32] \ IO =
        if (List.isEmpty(jobs)) Some(0)
        else renderAll(() -> openSession(scale), mode, session -> jobs |> List.foldLeft((n, job) -> {
            discard job#worlds |> List.zipWithIndex |> List.foldLeft((cache, row) -> {
                let (i, world) = row;
                let next = paintWorld(session, job#app, world, cache);
                job#write(i, GpuOffscreen.readImage(session));
                next
            }, freshPaintCache());
            n + List.length(job#worlds)
        }, 0))

    def renderAll(open: Unit -> Result[String, GpuOffscreen.Session] \ IO, mode: Mode, paint: GpuOffscreen.Session -> a \ ef): Option[a] \ ef + IO =
        let painted: Option[Result[Unit, a]] = renderAllOrStop(open, mode, session -> Ok(paint(session)));
        painted |> Option.flatMap(Result.toOption)

    /// renderAll と同じだが、paint が Err を返したら WebGPU の誤りがあっても Some(Err(..)) で返す（SoftRaster で描き直しても同じ理由で止まる）。
    def renderAllOrStop(open: Unit -> Result[String, GpuOffscreen.Session] \ IO, mode: Mode, paint: GpuOffscreen.Session -> Result[e, a] \ ef): Option[Result[e, a]] \ ef + IO =
        if (mode == Mode.Off) None
        else match open() {
            case Err(why) => unavailable(mode, why)
            case Ok(session) =>
                println("[render] GPU で塗る（${GpuOffscreen.painterOf(session)}）");
                let painted = try {
                    Ok(paint(session))
                } catch {
                    case e: Throwable => Err("塗る途中で例外: ${e.toString()}")
                };
                let (errors, last) = GpuOffscreen.errorsOf(session);
                GpuOffscreen.close(session);
                match painted {
                    case Err(why)                => unavailable(mode, why)
                    case Ok(Err(stopped))        => Some(Err(stopped))
                    case Ok(_) if errors > 0     => unavailable(mode, "WebGPU の誤りが ${Int32.toString(errors)} 件（最後: ${last}）")
                    case Ok(written)             => Some(written)
                }
        }

    def paintAll(session: GpuOffscreen.Session, app: App.App[w, ef], shots: List[(w, String)]):
            List[String] \ (ef - GpuOffscreen.HandledEffects) + IO =
        let (_, written) = shots |> List.foldLeft((acc, shot) -> {
            let (cache, paths) = acc;
            let (next, path) = paintShot(session, app, cache, shot);
            (next, path :: paths)
        }, (freshPaintCache(), Nil));
        List.reverse(written)

    /// 1 場面を塗って PNG に書き、書いたパスを返す。
    def paintShot(session: GpuOffscreen.Session, app: App.App[w, ef], cache: PaintCache, shot: (w, String)):
            (PaintCache, String) \ (ef - GpuOffscreen.HandledEffects) + IO =
        let (world, path) = shot;
        let next = paintWorld(session, app, world, cache);
        (next, writeFastPng(GpuOffscreen.readImage(session), path))

    def unavailable(mode: Mode, why: String): Option[a] \ IO =
        if (mode == Mode.On) bug!("FGE_GPU=on だが GPU で塗れない: ${why}")
        else {
            println("[render] GPU で塗れない: ${why} — SoftRaster で塗る（FGE_GPU=off で初めから SoftRaster）");
            None
        }

    def openSession(scale: Int32): Result[String, GpuOffscreen.Session] \ IO = openSessionWith(config -> config, scale)

    def openSessionWith(f: GameEngine.EngineConfig -> GameEngine.EngineConfig, scale: Int32): Result[String, GpuOffscreen.Session] \ IO =
        match (run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO) {
            case Err(why)   => Err("project.json を読めない: ${why}")
            case Ok(loaded) => GpuOffscreen.open(LwjglEnv.fromMap(ProcessEnv.snapshot())#backend, { config = f(loaded#config), scale = scale })
        }

    /// 今の project.json の textures（読めなければ None = 見直さない）。
    def textureManifest(): Option[List[GameEngine.TextureEntry]] \ IO =
        (run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO)
            |> Result.toOption |> Option.map(loaded -> loaded#config#textureManifest)

    /// SoftRaster の撮り方と同じ置き場（debug/shot/shot-<pid>.png）。
    def shotPath(): String \ IO =
        discard (new File("debug/shot")).mkdirs();
        "debug/shot/shot-${Int64.toString(ProcessHandle.current().pid())}.png"

    /// 圧縮を軽くして PNG に書く（既定の強さだと 960×600 で数十ミリ秒かかり、1 枚の予算に入らない）。
    pub def writeFastPng(image: BufferedImage, path: String): String \ IO =
        let writer = ImageIO.getImageWritersByFormatName("png").next();
        let param = writer.getDefaultWriteParam();
        try {
            param.setCompressionMode(ImageWriteParam.MODE_EXPLICIT);
            param.setCompressionQuality(1.0f32)
        } catch {
            case _: Throwable => ()
        };
        let file = new File(path);
        discard file.delete();
        let out = new FileImageOutputStream(file);
        writer.setOutput(out);
        let rendered: RenderedImage = checked_cast(image);
        let noThumbnails: JList[BufferedImage] = checked_cast(null);
        let noMetadata: IIOMetadata = checked_cast(null);
        writer.write(noMetadata, new IIOImage(rendered, noThumbnails, noMetadata), param);
        out.close();
        writer.dispose();
        path
}
