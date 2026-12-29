// VideoOut — 動画のコマを書き出す 1 つの口。塗る物（GPU か SoftRaster）を選び、どちらでも 1 コマごとの鍵（drawhash.txt）と
// コマの表（frames.json）を同じ形で書く。人が見る動画は GPU で塗って、生の画素を ffmpeg へ流す（PNG を通さない）。
// 比べ（compare・reference-check）には SoftRaster の絵と鍵だけを使う（GL の絵は鍵の約束の外。docs/design/render-speed.md 3.5 節）。
//
// 書く物（outDir の中）:
//   GPU      : frames.mkv（ffv1 の可逆・上下はここで直す）・last.png（最後のコマ）・drawhash.txt・frames.json
//   SoftRaster: f0000.png …（今まで通りの連番）・drawhash.txt・frames.json
//   WebGPU の PNG: SoftRaster と同じ連番の PNG を画面なしの WebGPU（Dawn）で塗る（FGE_PNG_PAINTER=webgpu。移行の比べ）
//   鍵だけ    : drawhash.txt・frames.json（painter=none。FGE_VIDEO_PAINT=none の compare の 1 回目）
//
// 鍵はどの塗り方でも SoftRaster の描く命令（HeadlessFont の字）から作るので、GPU・SoftRaster・画面の無い所で同じになる。
// GL・WebGPU の道は場面を組み直す（GPU のフォントのアトラスで scene を呼ぶ）—— 字の並びがアトラスで決まるため。
// 鍵に描き手は入らないので、frames.json の paintedWith（描き手の素性）で、違う描き手の PNG を比べないようにする（bin/fge migrate）。
//
// 環境変数（入口の頭で読んだ表を settingsOf に渡す）:
//   FGE_GPU=auto|on|off          auto（既定）は GPU を試し、駄目なら SoftRaster にして 1 行知らせる
//   FGE_VIDEO_PAINT=all|none|frames:A-B[,C-D]  塗るコア（既定 all）。all 以外は PNG で塗る（FGE_PNG_PAINTER の描き手）
//   FGE_PNG_PAINTER=soft|webgpu  PNG を塗る描き手（既定 soft）。webgpu が開けない・誤りが出た時は SoftRaster で塗り直して 1 行知らせる
//   FFMPEG                       GPU の道で使う ffmpeg（既定は PATH の ffmpeg）
//   FLOW_CLIP=<mp4>              tapeMain が flow の区間（mark in_ / out_）を音付きの mp4 だけに撮る（FLOW_FPS = コマの速さ・既定 30）
pub mod VideoOut {


    import java.io.BufferedOutputStream
    import java.io.DataOutputStream
    import java.io.File
    import java.io.FileOutputStream
    import java.io.FileWriter
    import java.lang.Process
    import java.lang.ProcessBuilder
    import java.lang.ProcessBuilder$Redirect
    import java.lang.Throwable
    import java.nio.file.Files
    import java.nio.file.Paths
    import java.nio.file.StandardCopyOption
    import java.util.concurrent.ConcurrentHashMap
    import javax.imageio.ImageIO

    /// 何で塗ったか（frames.json の painter）。
    pub enum Painter with Eq, ToString {
        case Gl
        case Soft
        /// 連番の PNG を画面なしの WebGPU で塗った（FGE_PNG_PAINTER=webgpu）
        case WebGpu
        /// 鍵だけを流して塗らなかった（FGE_VIDEO_PAINT=none）
        case KeysOnly
    }

    /// 連番の PNG を塗る描き手（FGE_PNG_PAINTER）。
    pub enum PngPainter with Eq, ToString {
        case Soft
        case WebGpu
    }

    /// `webgpu` は WebGpu、ほかは Soft。
    pub def pngPainterOf(text: String): PngPainter =
        if (text == "webgpu") PngPainter.WebGpu else PngPainter.Soft

    /// 塗るコマ（FGE_VIDEO_PAINT）。
    pub enum PaintRange with Eq {
        case All
        case Nothing
        /// 両端を含むコマ番号の範囲の列
        case Frames(List[(Int32, Int32)])
    }

    /// 入口の頭で環境変数から作る設定。gl = GPU で塗る回に、入口の頭から別の糸で始めた GL の用意（文脈・テクスチャ・字。
    /// シミュレーションと重ねる。最初の動画 1 本が受け取り、2 本目からは作り直す）。png = 連番の PNG を塗る描き手。
    pub type alias Settings = { gpu = GpuShot.Mode, paint = PaintRange, ffmpeg = String, gl = Option[GlOffscreen.Pending], png = PngPainter }

    /// 環境変数の表から。**入口の頭（AWT を使う前）で呼ぶ** —— GPU で塗る回は、ここで窓サーバへの繋がりを先に取る
    /// （GlOffscreen.connect。AWT の後では GL の文脈が作れない）。
    pub def settingsOf(env: Map[String, String]): Settings \ IO =
        let gpu = GpuShot.modeOf(env);
        let paint = paintRangeOf(Map.getWithDefault("FGE_VIDEO_PAINT", "all", env));
        let gl = if (gpu != GpuShot.Mode.Off and paint == PaintRange.All) {
            GlOffscreen.connect();
            // GL の用意（約 1 秒）を、この後の字・Doc の用意とシミュレーションに重ねる。
            match run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO {
                case Ok(loaded) => Some(GlOffscreen.prepareInBackground(loaded#config))
                case Err(_)     => None
            }
        } else None;
        { gpu = gpu, paint = paint, ffmpeg = Map.getWithDefault("FFMPEG", "ffmpeg", env), gl = gl,
          png = pngPainterOf(Map.getWithDefault("FGE_PNG_PAINTER", "soft", env)) }

    /// `all`・`none`・`frames:227-640,700-710`。読めない字は all。
    pub def paintRangeOf(text: String): PaintRange =
        if (text == "none") PaintRange.Nothing
        else match String.stripPrefix({substr = "frames:"}, text) {
            case None       => PaintRange.All
            case Some(rest) =>
                let ranges = String.splitOn({substr = ","}, rest) |> List.filterMap(part ->
                    match String.splitOn({substr = "-"}, part) {
                        case a :: b :: Nil => forM (lo <- Int32.fromString(String.trim(a)); hi <- Int32.fromString(String.trim(b))) yield (lo, hi)
                        case a :: Nil      => Int32.fromString(String.trim(a)) |> Option.map(n -> (n, n))
                        case _             => None
                    });
                PaintRange.Frames(ranges)
        }

    def paints(range: PaintRange, index: Int32): Bool = match range {
        case PaintRange.All          => true
        case PaintRange.Nothing      => false
        case PaintRange.Frames(list) => List.exists(r -> { let (lo, hi) = r; index >= lo and index <= hi }, list)
    }

    /// ファイルの無い絵（ドット絵のアトラス）。SoftRaster へは PNG に落として texturePath で、GPU へは画素で載せる。
    pub type alias Image = { name = String, width = Int32, height = Int32, pixelAt = (Int32, Int32) -> Int32 }

    /// ファイルの無い絵（images）と作った絵（soft#generated）の「名前 → 寸法」を引く関数（Render.drawWith に渡す）。
    def sizeInfoOf(video: Video[w]): String -> Option[{ id = GpuHandle.TextureId, width = Float64, height = Float64 }] =
        HeadlessRender.imageTextureInfo(List.append(
            video#images |> List.map(img -> { name = img#name, width = img#width, height = img#height }),
            video#soft#generated |> List.map(g -> { name = g#name, width = g#image#width, height = g#image#height })))

    /// 1 本の動画。soft = SoftRaster の設定（design・scale・地の色・字・絵のパス）、softFonts = SoftRaster の字のアトラス
    /// （名前 → HeadlessFont のアトラス）、scene = 字のアトラスの引き口 → World → 絵（GPU では GL のアトラスで呼ぶ）、
    /// wanted = 書くコマ（一部だけ描き直す口。全部でない時は SoftRaster で塗る）。
    /// bakeSurfaces = SoftRaster ではシェーダー面を最初に出たコマで 1 回だけ塗って PNG に書き出し、以降は貼るだけにする
    /// （面の画素の評価が 1 コマ数秒かかる動画用。時刻で変わらない面だけに使う —— 絵は 1 枚目のまま止まる）。
    /// GPU では面をいつも通りコマごとに塗る（速いので書き出さない）。鍵はどちらも書き出した面を貼る SoftRaster の命令から作る。
    pub type alias Video[w] = {
        outDir = String,
        fps = Int32,
        soft = HeadlessRender.RenderConfig,
        softFonts = String -> FontAtlas,
        extraFonts = Map[String, SoftRaster.FontEntry],
        images = List[Image],
        scene = (String -> FontAtlas) -> w -> List[Render.PlacedItem],
        wanted = Int32 -> Bool,
        bakeSurfaces = Bool,
        encoders = List[Encoder]
    }

    /// GPU で塗る時に、コマの生の画素を直に流して最後の mp4 を書く ffmpeg 1 本。rate = コマの速さ（ffmpeg の -r に渡す字。
    /// 0.5 倍速の mp4 は半分の速さ）、inputs = コマの後ろに足す入力（音の wav の `-i …`）、outputs = 出力の旗（x264・音・出力のパス）。
    /// 空の列なら frames.mkv（ffv1 の可逆）を書き、mp4 は後で mix が束ねる（今までの道）。SoftRaster では使わない。
    pub type alias Encoder = { rate = String, inputs = List[String], outputs = List[String] }

    /// 書き出した面: 名前（surface_<幅>_<高さ>_<z>）→ (PNG のパス, 書き出した範囲に合わせた面)。
    type alias Baked = Map[String, (String, Render.ShaderSurface)]

    /// 動画 1 本の頭で 1 回だけ作り、鍵と SoftRaster の塗りへ同じ値を渡す組。
    type alias Prepared = { baked = Baked, fontAntialias = SoftRaster.FontAntialias }

    /// 本編より先に描く Pass の計画の引き口（字のアトラスの引き口 → World → 計画）。None は Pass を描かない writeFrames。
    type alias PassesOf[w] = Option[(String -> FontAtlas) -> w -> Render.PassPlan]

    /// SoftRaster で塗る時に、Pass を外して使う絵の組み（後がけを掛けない View と HUD）。None は外さない。
    type alias BareOf[w] = Option[(String -> FontAtlas) -> w -> List[Render.PlacedItem]]

    /// コマを書き、frames.json と drawhash.txt を添える。何で塗ったかを返す。
    pub def writeFrames(settings: Settings, video: Video[w], worlds: List[w]): Painter \ IO =
        writeFramesWith(settings, video, None, None, worlds)

    /// writeFrames の、本編より先に Pass を描く形。passes = 字のアトラスの引き口 → World → Pass の計画（実機の App.withPassPlan と同じ物を渡す）。
    /// GPU の道は App.Internal.Paint.drawPassPlan で（known はコマをまたいで持ち回す）、SoftRaster の道は HeadlessRender.buildPassImages で Pass を塗ってから本編を描く。
    /// history は動画でも毎コマ透明（どのコマから見ても同じ絵）。bakeSurfaces は本編の面にだけ効き、Pass の中の面は毎コマ評価する。
    /// 鍵（drawhash.txt）: Pass の無いコマは writeFrames と同じ鍵。Pass のあるコマは、SoftRaster で塗る時だけ塗った Pass の画素込みの鍵で、
    /// GPU の道と鍵だけの回は `-`。
    // WhyNot: GPU の道で Pass の鍵を作らない — 今の鍵は Pass を塗った画素の指紋を要るので、鍵のために CPU で Pass を塗ると
    //   GPU で撮る意味が消える（後処理の Pass は 1 コマ数秒）。Pass の描く命令から鍵を畳む口（DrawHash.withPasses）が来るまで `-`。
    pub def writeFramesWithPasses(settings: Settings, video: Video[w],
                                  passes: (String -> FontAtlas) -> w -> Render.PassPlan, worlds: List[w]): Painter \ IO =
        writeFramesWith(settings, video, Some(passes), None, worlds)

    /// flow を流して撮る区間。played = mark in_<名前> から out_<名前> までのフレーム（区間を始まりの順につないだ物・flow の fps のまま・
    /// 倍速の区間も間引かない。音を混ぜる元）・painted = played を fps に間引いた World（描くコマ。倍速の区間はさらに間引く）・
    /// shown = painted の各コマの記録（UI の選びまで描く時に使う。並びは painted と同じ）・
    /// heard = 音に混ぜるフレームと（聞こえるか・区間の番号。Flow.Cut.cutOf）・segments = 区間の数・whole = in_ / out_ が無く全体を 1 区間にした・
    /// playFps = flow の fps。
    pub type alias FlowTake[w] = { played = List[Flow.Played[w]], painted = List[w], shown = List[Flow.Played[w]], heard = List[(Flow.Played[w], Bool, Int32)],
                                   segments = Int32, whole = Bool, playFps = Float64, frames = List[Flow.Played[w]] }

    /// フレームに流した順の番号を付ける（UI の動きを、描くコマの順によらず引くため）。
    def numbered(frames: List[Flow.Played[w]]): List[Flow.Played[w]] =
        frames |> List.zipWithIndex |> List.map(pair -> {
            let (number, played) = pair;
            let state = played#state;
            let session = state#ui;
            { state = { ui = { frame = Some(number) | session } | state } | played }
        })

    /// frames を順に流して、shown のコマの UI の動きを控える。frames の番号は numbered の 0 からの続き。
    def recordUiMotion(app: App.App[w, ef], design: Vec2.Vec2, frames: List[Flow.Played[w]], shown: List[Flow.Played[w]]): Unit \ ef + IO =
        let isShown = marksOf(List.length(frames), shown);
        App.Internal.Paint.recordUiMotion(app, design, frames |> List.zipWithIndex |> List.map(pair -> {
            let (number, played) = pair;
            (played#step#after, played#state#ui, Vector.get(number, isShown))
        }))

    def marksOf(count: Int32, shown: List[Flow.Played[w]]): Vector[Bool] = region rc {
        let marks = Array.repeat(rc, count, false);
        List.forEach(played -> match played#state#ui#frame {
            case Some(number) => Array.put(true, number, marks)
            case None => ()
        }, shown);
        Array.toVector(marks)
    }

    def forgetUiMotion(app: App.App[w, ef], design: Vec2.Vec2): Unit \ ef + IO =
        recordUiMotion(app, design, Nil, Nil)

    /// flow（e2e と同じ実行器・同じ始まり）を新しく作った World から流し、mark in_<名前> / out_<名前> の区間を切り出して fps に間引く。
    /// 読めない・途中で止まった（walk の詰まりも）・印の組が壊れている時は、その訳の 1 行。fps は flow の fps を割り切る数。
    pub def flowTake(app: App.App[w, ef], design: Vec2.Vec2, flowPath: String, fps: Int32): Result[String, FlowTake[w]] \ ef + IO =
        run {
            let fresh = App.freshWorld(app, design);
            match Flow.Parse.parseFile(Flow.vocabOf(app, fresh), flowPath, Flow.Cli.readText) {
                case Err(problems) => Err("${flowPath} を読めない\n" + Flow.Parse.problemsText(problems))
                case Ok(script)    => takeOfScript(app, design, flowPath, fps, fresh, script)
            }
        } with Fs.FileRead.runWithIO

    def takeOfScript(app: App.App[w, ef], design: Vec2.Vec2, flowPath: String, fps: Int32, fresh: w, script: Flow.Script): Result[String, FlowTake[w]] \ ef + Fs.FileRead =
        if (Float64.abs(script#fps / Int32.toFloat64(fps) - Float64.round(script#fps / Int32.toFloat64(fps))) > 0.001)
            Err("${flowPath} の fps ${script#fps} は、撮る ${fps} fps で割り切れない（再生の速さが変わる。flow の fps を ${fps} の倍数にする）")
        else match playScript(app, design, 100000000, fresh, script) {
            case Err(failure) => Err(failureText(flowPath, failure))
            case Ok(outcome)  =>
                Flow.Cut.segmentsOf(outcome#marks, List.length(outcome#frames)) |> Result.mapErr(why -> "${flowPath} の mark: ${why}")
                    |> Result.map(plan -> {
                        let frames = numbered(outcome#frames);
                        let cut = Flow.Cut.cutOf(frames, plan#segments, Flow.Cut.strideOf(script#fps, fps));
                        { frames = frames, played = cut#played, painted = cut#painted |> List.map(p -> p#step#after), shown = cut#painted, heard = cut#heard,
                          segments = List.length(plan#segments), whole = plan#whole, playFps = script#fps }
                    })
        }

    /// 読み込んだ flow を新しい World から最後まで流す（flowTake と writeTape が共有する）。limit = 流すフレームの上限。
    def playScript(app: App.App[w, ef], design: Vec2.Vec2, limit: Int32, fresh: w, script: Flow.Script): Result[Flow.Failure[w], Flow.Outcome[w]] \ ef + Fs.FileRead =
        let start = { world = Flow.Cli.startWorld(app, design, fresh, script), state = App.freshStepState() };
        Flow.play(app, { design = design, limit = limit }, script, start)

    def failureText(flowPath: String, failure: Flow.Failure[w]): String =
        "${flowPath}:${Int32.toString(failure#at#number)}: ${failure#why}（${failure#at#text}）" + (if (failure#seen == "") "" else " / ${failure#seen}")

    // ── テープ（tape.json・コマ・音） ──

    /// flow を流して、全コマ（間引かない）・音（audio.f64・fps.txt）・tape.json を video#outDir へ書く。video#fps は flow の fps に置き換える。
    /// 音は app の withMixer の物（無ければ AudioMixer.defaults）で混ぜ、音の素材は project.json の sounds から読む。mark は flow に書いた順に Tape へ渡す。
    /// Ok(None) = 最後まで流せた・Ok(Some(理由)) = flow が途中で止まった（そこまでは書いた）・Err = flow を読めない・tape.json を作れない（理由の 1 行）。
    /// tape.json を作れない時（同じ名前の mark など）もコマと音は書く。
    // WhyNot: 区間（in_ / out_）で切らず fps へ間引かない — テープの頁は flow の全フレームを秒で引き、音の長さがコマの数と合わなくなる。
    pub def writeTape(settings: Settings, video: Video[w], app: App.App[w, ef], table: Tape.Table[w], flowPath: String): Result[String, Option[String]] \ ef + IO =
        writeTapeWith(settings, video, app, table, flowPath, None, None, played -> played#step#after)

    /// writeTape の、Pass の計画（passes）と SoftRaster で使う後がけなしの絵（bare）を受ける形。
    def writeTapeWith(settings: Settings, video: Video[v], app: App.App[w, ef], table: Tape.Table[w], flowPath: String,
                      passes: PassesOf[v], bare: BareOf[v], shownOf: Flow.Played[w] -> v): Result[String, Option[String]] \ ef + IO =
        let design = video#soft#design;
        let played = run {
            let fresh = App.freshWorld(app, design);
            match Flow.Parse.parseFile(Flow.vocabOf(app, fresh), flowPath, Flow.Cli.readText) {
                case Err(problems) => Err("${flowPath} を読めない\n" + Flow.Parse.problemsText(problems))
                case Ok(script)    => Ok((script, playScript(app, design, frameBudgetOf(script), fresh, script)))
            }
        } with Fs.FileRead.runWithIO;
        match played {
            case Err(why) => Err(why)
            case Ok((script, result)) =>
                let (outcome, stopped) = match result {
                    case Ok(done)     => (done, None)
                    case Err(failure) => (failure#upTo, Some(failureText(flowPath, failure)))
                };
                writeTapeFiles(settings, video, app, table, flowPath, passes, bare, shownOf, script, outcome) |> Result.map(_ -> stopped)
        }

    def writeTapeFiles(settings: Settings, video: Video[v], app: App.App[w, ef], table: Tape.Table[w], flowPath: String,
                       passes: PassesOf[v], bare: BareOf[v], shownOf: Flow.Played[w] -> v, script: Flow.Script,
                       outcome: Flow.Outcome[w]): Result[String, Unit] \ ef + IO =
        let out = video#outDir;
        discard (new File(out)).mkdirs();
        let rate = Float64.tryToInt32(Float64.round(script#fps)) |> Option.getWithDefault(30);
        writeText("${out}/fps.txt", Int32.toString(rate));
        writeAudio("${out}/audio.f64", script#fps, app, outcome#frames |> List.map(played -> (played, true, 0)));
        let frames = numbered(outcome#frames);
        recordUiMotion(app, video#soft#design, frames, frames);
        discard writeFramesWith(settings, { fps = rate | video }, passes, bare, List.map(shownOf, frames));
        forgetUiMotion(app, video#soft#design);
        let marks = script#lines |> List.filterMap(line -> match line#step {
            case Flow.Step.Mark(name) => Some(name)
            case _                    => None
        });
        let flowRun = { game = (new File(".")).getCanonicalFile().getName(), flow = flowPath, fps = script#fps, design = video#soft#design,
                        marks = marks, outcome = outcome };
        match Tape.toJson(table, flowRun) {
            case Ok(text) => Ok(writeText("${out}/tape.json", text))
            case Err(why) => Err("tape: ${why}（${out}/tape.json は書かない）")
        }

    /// flow を最後まで流すのに要るフレームの数の上限（無限に続く flow の保険）: 手ごとに、取りうる秒 × fps と、記録が書いたフレームの数の大きい方に 1 を足して合わせる。
    // WhyNot: 決めた数にしない — flow の長さは flow ごとに違い、長い flow では上限が先に当たって途中で止まる。
    def frameBudgetOf(script: Flow.Script): Int32 =
        script#lines |> List.foldLeft((sum, line) -> sum + stepFrames(script#fps, line#step) + 1, 1)

    def stepFrames(fps: Float64, step: Flow.Step): Int32 =
        let bySeconds = Float64.ceil(stepSeconds(fps, step) * fps) |> Float64.tryToInt32 |> Option.getWithDefault(Int32.maxValue() / 4);
        Int32.max(bySeconds, recordedFrames(step))

    /// 手に記録が書いたフレームの数（ns の数。書いていなければ 0）。
    def recordedFrames(step: Flow.Step): Int32 = match step {
        case Flow.Step.Tap(_, opt)     => List.length(opt#ns)
        case Flow.Step.Hold(_, _, opt) => List.length(opt#ns)
        case Flow.Step.Release(_, opt) => List.length(opt#ns)
        case Flow.Step.Drag(_, _, _, opt) => List.length(opt#ns)
        case Flow.Step.Move(_, _, opt) => List.length(opt#ns)
        case Flow.Step.Wait(_, opt)    => List.length(opt#ns)
        case _                         => 0
    }

    /// 手 1 つが取りうる一番長い秒（フレームを使わない手は 0）。
    def stepSeconds(fps: Float64, step: Flow.Step): Float64 = match step {
        case Flow.Step.Wait(span, _)          => spanSeconds(fps, span)
        case Flow.Step.Move(_, span, _)       => spanSeconds(fps, span)
        case Flow.Step.Drag(_, _, Flow.Pace.Over(span), _)  => readyWaitSeconds() + spanSeconds(fps, span) + spanSeconds(fps, Flow.Span.Frames(3))
        // WhyNot: 端の距離から出さない — 名前の端は流すまで分からないので、画面より長い 10000px で上から押さえる。
        case Flow.Step.Drag(_, _, Flow.Pace.Speed(speed), _) => readyWaitSeconds() + 10000.0 / speed + spanSeconds(fps, Flow.Span.Frames(3))
        case Flow.Step.Tap(_, _)              => readyWaitSeconds()
        case Flow.Step.Hold(_, Some(span), _) => readyWaitSeconds() + spanSeconds(fps, span)
        case Flow.Step.Hold(_, None, _)       => readyWaitSeconds()
        case Flow.Step.Until(_, max)          => max
        case Flow.Step.Drive(_, _, max)       => max
        case _                                => 0.0
    }

    def spanSeconds(fps: Float64, span: Flow.Span): Float64 = match span {
        case Flow.Span.Secs(s)   => s
        case Flow.Span.Frames(n) => if (fps > 0.0) Int32.toFloat64(n) / fps else 0.0
    }

    /// tap と hold の前に、入力を受けられるまで Flow.play が待つ秒の上限。
    // WhyNot: Flow の外で好きな秒にしない — Flow.play の ready の待ちの上限（10 秒）に合わせる。短いと上限が先に当たり、長いと上限が効かない。
    def readyWaitSeconds(): Float64 = 10.0

    def sampleRate(): Int32 = 44100

    /// 各フレームに鳴った音と鳴り続ける音を、そのフレームの World のミキサーで混ぜて書く（左右交互の 64bit 浮動小数・ビッグエンディアン）。
    /// heard = フレームと（聞こえるか・区間の番号）。聞こえない物は音を空にして混ぜる。区間の番号か聞こえるかが変わる所に短いフェードを掛ける。
    // WhyNot: 倍速の区間の音を速めない — 聞き取れず、音程を保って縮める処理（atempo）は要らない。時間だけ縮めて無音にする。
    def writeAudio(path: String, fps: Float64, app: App.App[w, ef], heard: List[(Flow.Played[w], Bool, Int32)]): Unit \ ef + IO =
        let entries = soundEntries();
        let loops = entries |> List.filter(e -> e#looping) |> List.foldLeft((acc, e) ->
            match AudioMixdown.loadLoopStart(sampleRate(), e#path) {
                case Some(at) => Map.insert(e#name, at, acc)
                case None     => acc
            }, Map.empty());
        let mixerAt = App.mixerOf(app) |> Option.getWithDefault(_ -> AudioMixer.defaults());
        let frames = heard |> List.map(h -> {
            let (played, audible, _) = h;
            if (audible) { plays = played#step#sounds, sustained = played#step#sustained, mixer = mixerAt(played#step#after) }
            else { plays = Nil, sustained = Nil, mixer = mixerAt(played#step#after) }
        });
        // WhyNot: 登録した音を全部読まない — 長い曲の WAV は 1 本の読み直しが重く、鳴らない音の分だけ書き出しが遅くなる。
        let heardNames = soundNamesOf(frames);
        let sounds = entries |> List.filter(e -> List.memberOf(e#name, heardNames))
            |> List.foldLeft((acc, e) -> Map.insert(e#name, AudioMixdown.loadWavStereo(sampleRate(), e#path), acc), Map.empty());
        let mixed = AudioMixdown.mixdownStereo(sampleRate(), fps, sounds, loops, frames);
        let seams = Flow.Cut.boundariesOf(heard) |> List.map(i -> roundInt(Int32.toFloat64(i) * Int32.toFloat64(sampleRate()) / fps));
        writeSamples(path, fadedAt(seams, mixed))

    /// コマの並びのどこかで鳴る音の名前（一発の音と鳴り続ける音）。
    def soundNamesOf(frames: List[AudioMixdown.MixFrame]): List[String] =
        frames |> List.flatMap(f -> List.append(f#plays, f#sustained |> List.map(h -> h#name))) |> List.distinct

    /// つなぎ目（標本の位置）の前後を短く 0 へ絞る。つなぎ目が無ければそのまま。
    def fadedAt(seams: List[Int32], mixed: AudioMixdown.Stereo): AudioMixdown.Stereo =
        if (List.isEmpty(seams)) mixed
        else {
            let gains = Flow.Cut.fadeGainsOf(seams, sampleRate() / 200);
            let apply = (i: Int32, v: Float64) -> v * Map.getWithDefault(i, 1.0, gains);
            { left = Vector.mapWithIndex(apply, mixed#left), right = Vector.mapWithIndex(apply, mixed#right) }
        }

    def writeSamples(path: String, mixed: AudioMixdown.Stereo): Unit \ IO =
        let out = new DataOutputStream(new BufferedOutputStream(new FileOutputStream(path)));
        let n = Int32.min(Vector.length(mixed#left), Vector.length(mixed#right));
        def go(i: Int32): Unit \ IO =
            if (i >= n) ()
            else {
                out.writeDouble(Vector.get(i, mixed#left));
                out.writeDouble(Vector.get(i, mixed#right));
                go(i + 1)
            };
        go(0);
        out.close()

    /// project.json の書体ごとのならし方（SoftRaster の表の形）。
    def fontAntialiasOfProject(): SoftRaster.FontAntialias \ IO =
        match run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO {
            case Ok(found) => ShotOut.fontAntialiasOf(found#config#fontManifest)
            case Err(why)  =>
                println("[video] project.json を読めない: ${why} — 字は全部ならして塗る");
                Map.empty()
        }

    /// project.json の sounds（読めなければ空）。
    def soundEntries(): List[GameEngine.AudioEntry] \ IO =
        let loaded = run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO;
        loaded |> Result.toOption |> Option.map(found -> found#config#soundManifest) |> Option.getWithDefault(Nil)

    def writeText(path: String, text: String): Unit \ IO =
        let out = new FileWriter(path);
        out.write(text);
        out.close()

    def writeFramesWith(settings: Settings, video: Video[w], passesOf: PassesOf[w], bare: BareOf[w], worlds: List[w]): Painter \ IO =
        discard (new File(video#outDir)).mkdirs();
        let jobs = worlds |> List.zipWithIndex |> List.filter(p -> video#wanted(fst(p)));
        let all = List.length(jobs) == List.length(worlds);
        // 面を書き出す回は、塗る前に順に書き出しておく（どの糸からも読むだけにする）。
        let baked = if (video#bakeSurfaces and settings#paint != PaintRange.Nothing) bakeAll(video, jobs) else Map.empty();
        let prep = { baked = baked, fontAntialias = fontAntialiasOfProject() };
        let chosen =
            if (settings#paint == PaintRange.Nothing) Painter.KeysOnly
            else if (settings#gpu == GpuShot.Mode.Off or settings#paint != PaintRange.All or not all) pngPainterCase(settings#png)
            else Painter.Gl;
        let (painter, keys, paintedWith) = match chosen {
            case Painter.WebGpu => writeWebGpuOrSoft(settings#paint, video, passesOf, bare, prep, jobs)
            case other          => withPaintedWith(paintWith(settings, video, passesOf, bare, prep, jobs, other))
        };
        writeKeys(video#outDir, keys);
        writeFramesJson(video, settings#paint, painter, paintedWith, jobs, keys);
        painter

    def pngPainterCase(png: PngPainter): Painter = match png {
        case PngPainter.Soft   => Painter.Soft
        case PngPainter.WebGpu => Painter.WebGpu
    }

    /// 描き手の素性（frames.json の paintedWith）を添える。WebGPU はアダプターの名前を添えるので、ここでは扱わない。
    def withPaintedWith(painted: (Painter, Map[Int32, String])): (Painter, Map[Int32, String], String) =
        let (painter, keys) = painted;
        let name = match painter {
            case Painter.Gl       => "gl"
            case Painter.Soft     => "soft"
            case Painter.WebGpu   => "webgpu"
            case Painter.KeysOnly => ""
        };
        (painter, keys, name)

    def paintWith(settings: Settings, video: Video[w], passesOf: PassesOf[w], bare: BareOf[w], prep: Prepared, jobs: List[(Int32, w)], chosen: Painter): (Painter, Map[Int32, String]) \ IO =
        match chosen {
            case Painter.Gl       => writeGlOrSoft(settings, video, passesOf, bare, prep, jobs)
            case Painter.KeysOnly => (Painter.KeysOnly, writeSoftBare(PaintRange.Nothing, video, passesOf, bare, prep, jobs))
            case _                => (Painter.Soft, writeSoftBare(settings#paint, video, passesOf, bare, prep, jobs))
        }

    def writeGlOrSoft(settings: Settings, video: Video[w], passesOf: PassesOf[w], bare: BareOf[w], prep: Prepared, jobs: List[(Int32, w)]): (Painter, Map[Int32, String]) \ IO =
        match writeGl(settings, video, passesOf, prep, jobs) {
            case Ok(keys) => (Painter.Gl, keys)
            case Err(why) =>
                if (settings#gpu == GpuShot.Mode.On) bug!("[video] FGE_GPU=on だが GPU で塗れない: ${why}")
                else {
                    let remedy = if (String.contains(substr = "ffmpeg を立てられない", why)) " 原因: ffmpeg が見つからない。直し方: bin/fge ffmpeg --require で探した所と入れ方を見る" else "";
                    println("[video] GPU が使えない: ${why} — SoftRaster（約 10 倍遅い）で塗る。${remedy}");
                    (Painter.Soft, writeSoftBare(settings#paint, video, passesOf, bare, prep, jobs))
                }
        }

    // ── 鍵（どの塗り方でも SoftRaster の命令から）──

    /// SoftRaster の 1 コマ（鍵と SoftRaster の塗りに同じ値を渡す）。
    /// 面を書き出す回（video#bakeSurfaces）は、面を書き出した PNG の貼り絵に替え、その PNG を texturePath に足す。
    def softFrame(video: Video[w], prep: Prepared, index: Int32, world: w): DrawHash.Frame =
        let cfg = video#soft;
        let scene = video#scene;
        let items0 = scene(video#softFonts)(world);
        let (items, surfaces, info, paths) =
            if (video#bakeSurfaces) {
                let found = Render.shaderSurfaces(items0);
                // 書き出した PNG は出力の画素（design の scale 倍）なので、貼るときは 1 / scale に縮める。
                let shrink = 1.0 / Int32.toFloat64(cfg#scale);
                let pasted = found |> List.map(sc -> {
                    let item = match Render.sprite(surfaceName(sc), sc#zIndex) {
                        // 面の rect は左上で置くので、貼り絵も左上で置く（Render.sprite の既定は真ん中で置く —— そのままだと
                        // 面の半分の大きさだけ左上へずれて、机や紙の面が欠ける）。
                        case Render.Item.Sprite(sp) => Render.Item.Sprite({ scale = { x = shrink, y = shrink }, centered = false | sp })
                        // catch-all-ok: Render.sprite の戻りは Sprite。縮尺の変更対象は Sprite だけ。
                        case other                  => other
                    };
                    { at = sc#rect#position, item = item } });
                let infoOf = (name: String) -> match Map.get(name, prep#baked) {
                    case Some((_, sc)) => Some({ id = GpuHandle.wrapTextureId(0),
                                                 width = sc#rect#size#x * Int32.toFloat64(cfg#scale),
                                                 height = sc#rect#size#y * Int32.toFloat64(cfg#scale) })
                    case None          => sizeInfoOf(video)(name)
                };
                let withBaked = Map.foldLeftWithKey((acc, name, entry) -> Map.insert(name, fst(entry), acc), cfg#texturePath, prep#baked);
                (List.append(pasted, Render.withoutScenes3d(Render.withoutShaders(items0))), Nil, infoOf, withBaked)
            } else (Render.withoutScenes3d(Render.withoutShaders(items0)), Render.shaderSurfaces(items0), sizeInfoOf(video), cfg#texturePath);
        let (drawables, polygons) = Render.drawWith(info, items);
        let req = { drawables = drawables, polygons = polygons,
                    design = cfg#design, scale = cfg#scale, background = cfg#background,
                    texturePath = paths, fontTtf = cfg#fontTtf,
                    fontAtlas = cfg#fontAtlas, outPath = framePath(video#outDir, index),
                    shapeAntialias = cfg#shapeAntialias, textAntialias = cfg#textAntialias, scenes = Render.drawScenes3d(items0), generated = cfg#generated };
        // 鍵と SoftRaster の塗りを同じ値から出す。
        { req = req, surfaces = surfaces, extraFonts = video#extraFonts, fontAntialias = prep#fontAntialias }

    /// 面の名前（同じ大きさ・z の面は同じ PNG。揺れて位置だけ変わった面は貼り直すだけでよい —— 面の絵は rect の中の uv で決まる）。
    def surfaceName(sc: Render.ShaderSurface): String =
        let r = sc#rect;
        "surface_${Int32.toString(roundInt(r#size#x))}_${Int32.toString(roundInt(r#size#y))}_${Int32.toString(sc#zIndex)}"

    def roundInt(v: Float64): Int32 = Float64.tryToInt32(Float64.round(v)) |> Option.getWithDefault(0)

    /// コマの順に面を見て、初めて出た名前の面だけを書き出す（SoftRaster で面 1 枚だけを塗り、面の範囲を切り抜いて outDir に PNG で）。
    def bakeAll(video: Video[w], jobs: List[(Int32, w)]): Baked \ IO =
        let scene = video#scene;
        let warnLog = SoftRaster.freshTexWarnLog();
        let textures = SoftRaster.freshTextureCache();
        jobs |> List.foldLeft((acc, p) -> {
            let (_, w) = p;
            Render.shaderSurfaces(scene(video#softFonts)(w)) |> List.foldLeft((done, sc) -> {
                let name = surfaceName(sc);
                if (Map.memberOf(name, done)) done
                else Map.insert(name, bakeOne(video, warnLog, textures, name, sc), done)
            }, acc)
        }, Map.empty())

    def bakeOne(video: Video[w], warnLog: SoftRaster.TexWarnLog, textures: SoftRaster.TextureCache,
                name: String, sc: Render.ShaderSurface): (String, Render.ShaderSurface) \ IO =
        let cfg = video#soft;
        let r = sc#rect;
        let req = { drawables = Nil, polygons = Nil,
                    design = cfg#design, scale = cfg#scale, background = cfg#background,
                    texturePath = cfg#texturePath, fontTtf = cfg#fontTtf,
                    fontAtlas = cfg#fontAtlas, outPath = "",
                    shapeAntialias = cfg#shapeAntialias, textAntialias = cfg#textAntialias, scenes = Nil, generated = cfg#generated };
        let full = SoftRaster.renderToImage(req, { surfaces = sc :: Nil, fonts = video#extraFonts, warnLog = Some(warnLog), cache = Some(textures) | SoftRaster.noExtras() });
        // 面の位置と大きさは design px。書き出した絵は出力の画素なので scale 倍で切り抜く。
        let px = v -> roundInt(v * Int32.toFloat64(cfg#scale));
        let x = Int32.max(0, px(r#position#x));
        let y = Int32.max(0, px(r#position#y));
        let width = Int32.max(1, Int32.min(full.getWidth() - x, px(r#size#x)));
        let height = Int32.max(1, Int32.min(full.getHeight() - y, px(r#size#y)));
        // 面の PNG は動画のフォルダごとに置く（同じパスを動画ごとに書き直すと、テクスチャのキャッシュが前の面を貼る）。
        let path = "${video#outDir}/${name}.png";
        discard ImageIO.write(full.getSubimage(x, y, width, height), "png", new File(path));
        let design = v -> Int32.toFloat64(v) / Int32.toFloat64(cfg#scale);
        (path, { rect = { position = { x = design(x), y = design(y) }, size = { x = design(width), y = design(height) } } | sc })

    /// 進みの行を何コマごとに出すか。
    // WhyNot: 書き終わるまで黙らない —— 常駐（bin/fge resident）は出力の行が HEADLESS_SILENT_SECS（既定 120 秒）来ないと
    // 止まったと見なして落とす。910 コマの動画は SoftRaster で書くだけで数分かかる。
    def progressEvery(): Int32 = 60

    def noteProgress(dir: String, index: Int32): Unit \ IO =
        if (Int32.modulo(index, progressEvery()) == 0) println("[video] ${dir}: ${Int32.toString(index)} コマ目を書く") else ()

    def framePath(dir: String, index: Int32): String =
        "${dir}/f${String.padLeft(4, '0', Int32.toString(index))}.png"

    /// 「コマ番号 鍵」（鍵が作れないコマは -）の行。
    def writeKeys(dir: String, keys: Map[Int32, String]): Unit \ IO =
        let out = new FileWriter("${dir}/drawhash.txt");
        Map.forEach((i, key) -> out.write("${Int32.toString(i)} ${key}\n"), keys);
        out.close()

    /// このコマの Pass の計画（Pass を描かない動画は空）。
    def planOf(passesOf: PassesOf[w], fonts: String -> FontAtlas, world: w): Render.PassPlan =
        match passesOf {
            case Some(f) => f(fonts)(world)
            case None    => Render.passPlan(Nil)
        }

    /// 塗らずに作る 1 コマの鍵（Pass のあるコマは `-` — writeFramesWithPasses の doc）。
    def keyWithoutPainting(session: RenderCache.Session, textures: SoftRaster.TextureCache, video: Video[w],
                           passesOf: PassesOf[w], prep: Prepared, index: Int32, world: w): String \ IO =
        if (not List.isEmpty(planOf(passesOf, video#softFonts, world)#passes)) "-"
        else RenderCache.computeKey(session, DrawHash.PngEncoding.Filmstrip, softFrame(video, prep, index, world), Map.empty(), textures)
            |> Option.map(DrawHash.toHex) |> Option.getWithDefault("-")

    // ── SoftRaster ──

    /// 何本の糸で並べて描くか（コマは互いに独立なので、糸を分けても絵は変わらない）。
    def lanes(): Int32 = 4

    /// writeSoft の、bare があれば Pass を外して bare の絵で塗る形（外す時は 1 行知らせる）。
    // WhyNot: SoftRaster で Pass を塗らない — 後がけは Pass の数だけ全画面を糸で塗るので動画が数十倍遅くなり、GPU の絵とも画素が合わない。
    //   items に後がけの面（ps_）が入ったまま Pass だけ捨てると絵が壊れるので、絵の組みごと替える。
    def writeSoftBare(paint: PaintRange, video: Video[w], passesOf: PassesOf[w], bare: BareOf[w], prep: Prepared, jobs: List[(Int32, w)]): Map[Int32, String] \ IO =
        match (passesOf, bare) {
            case (Some(_), Some(scene)) =>
                if (paint != PaintRange.Nothing) println("[video] GPU で塗らないので後がけ（PostStack）を載せずに撮る") else ();
                writeSoft(paint, { scene = scene | video }, None, prep, jobs)
            case _ => writeSoft(paint, video, passesOf, prep, jobs)
        }

    /// SoftRaster で塗る（paint が真のコマだけ）。全部のコマの鍵を返す。
    def writeSoft(paint: PaintRange, video: Video[w], passesOf: PassesOf[w], prep: Prepared, jobs: List[(Int32, w)]): Map[Int32, String] \ IO =
        let session = RenderCache.freshSession();
        let warnLog = SoftRaster.freshTexWarnLog();
        let textures = SoftRaster.freshTextureCache();
        let keys: ConcurrentHashMap[Int32, String] = new ConcurrentHashMap();
        // WhyNot: 知らせの出る順は保証しない — 4 本の糸のどれが先に同じ文を通しても結果は同じなので、書き出しのログは順で比べない。
        let warn = WarnSink.deduplicating(WarnSink.printing());
        region rc {
            List.range(0, lanes()) |> List.forEach(lane ->
                spawn (jobs |> List.filter(p -> Int32.modulo(fst(p), lanes()) == lane) |> List.forEach(p -> {
                    let (i, w) = p;
                    noteProgress(video#outDir, i);
                    if (not paints(paint, i)) discard keys.put(i, keyWithoutPainting(session, textures, video, passesOf, prep, i, w))
                    else {
                        let frame = softFrame(video, prep, i, w);
                        let images = passImages(video, warn, frame, planOf(passesOf, video#softFonts, w));
                        let key = RenderCache.computeKey(session, DrawHash.PngEncoding.Filmstrip, frame, images, textures)
                            |> Option.map(DrawHash.toHex) |> Option.getWithDefault("-");
                        discard keys.put(i, key);
                        RenderCache.writeFramePngAntialias(session, frame#req, frame#surfaces, frame#extraFonts, frame#fontAntialias, images, warnLog, textures)
                    }
                })) @ rc)
        };
        if (paint == PaintRange.Nothing) () else println(RenderCache.statsLine(session));
        jobs |> List.foldLeft((acc, p) -> {
            let i = fst(p);
            Map.insert(i, Option.getWithDefault("-", RenderNullable.optionalString(keys.get(i))), acc)
        }, Map.empty())

    /// Pass を宣言順に SoftRaster で塗った画像（名前 → 画像。Pass の無いコマは空）。本編と同じ絵の表と字を使う。
    def passImages(video: Video[w], warn: WarnSink.WarnSink, frame: DrawHash.Frame, plan: Render.PassPlan): Map[String, SoftRaster.PassImage] \ IO =
        if (List.isEmpty(plan#passes)) Map.empty()
        else {
            let prepared = Render.passSpecsOf(sizeInfoOf(video), plan);
            let images = HeadlessRender.buildPassImages({ texturePath = frame#req#texturePath | video#soft }, video#extraFonts, frame#fontAntialias, prepared#specs);
            WarnSink.warnAllThen(warn, prepared#issues |> List.map(issue -> "[video] pass: ${issue}"), images)
        }

    // ── WebGPU の PNG ──

    /// 連番の PNG を画面なしの WebGPU で塗る（paint が真のコマだけ）。全部のコマの鍵と、描き手の素性（`webgpu <アダプター>`）を返す。
    /// 開けない・WebGPU の誤りが出た時は SoftRaster で塗り直して 1 行知らせる。
    // WhyNot: 誤りが出た回の絵を残さない — 誤りの出た命令は描かれず、欠けた絵が「描き手の違い」に紛れて比べを通る。
    def writeWebGpuOrSoft(paint: PaintRange, video: Video[w], passesOf: PassesOf[w], bare: BareOf[w], prep: Prepared, jobs: List[(Int32, w)]): (Painter, Map[Int32, String], String) \ IO =
        let keys = keysInLanes(video, passesOf, prep, jobs);
        match openWebGpu(video) {
            case Err(why) =>
                println("[video] WebGPU で塗れない: ${why} — SoftRaster で塗る");
                (Painter.Soft, writeSoftBare(paint, video, passesOf, bare, prep, jobs), "soft")
            case Ok(session) =>
                let painter = GpuOffscreen.painterOf(session);
                let cache = RenderCache.freshSession();
                paintWebGpuFrames(paint, video, passesOf, session, painter, cache, keys, jobs);
                let (errors, last) = GpuOffscreen.errorsOf(session);
                GpuOffscreen.close(session);
                if (errors > 0) {
                    println("[video] WebGPU の誤り ${Int32.toString(errors)} 件（最後: ${last}）— SoftRaster で塗り直す");
                    (Painter.Soft, writeSoftBare(paint, video, passesOf, bare, prep, jobs), "soft")
                } else {
                    println(RenderCache.statsLine(cache));
                    (Painter.WebGpu, keys, painter)
                }
        }

    // WhyNot: ファイルの無い絵（video#images）を WebGPU へ上げない — 上げる口が GpuOffscreen に無く、使うのはドット絵の動画（全部のコマを GL で塗る道）だけ。
    def openWebGpu(video: Video[w]): Result[String, GpuOffscreen.Session] \ IO =
        let cfg = video#soft;
        let files = List.length(video#images) + List.length(video#soft#generated);
        if (files > 0) Err("ファイルの無い絵（${Int32.toString(files)} 枚）を WebGPU へ上げる口が無い")
        else match run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO {
            case Err(why)   => Err("project.json を読めない: ${why}")
            case Ok(loaded) => GpuOffscreen.openWebGpuOnly({ config = { clearColor = cfg#background | sizedConfig(cfg#design, loaded#config) }, scale = cfg#scale })
        }

    /// 描き先の design を、いま撮っている画面の design（video#soft#design）にした config。project.json の design（横）は縦の画面と違う。
    def sizedConfig(design: Vec2.Vec2, config: GameEngine.EngineConfig): GameEngine.EngineConfig =
        { designWidth = roundInt(design#x), designHeight = roundInt(design#y) | config }

    /// sizedConfig の、画素の幅と高さを偶数にそろえた形（ffmpeg へ流す描き先）。奇数の辺は design を 1 足し、右か下に 1 列を足す（design の外へはみ出して描いた背景か、無ければ地の色が入る）。
    // WhyNot: 縮めて偶数にしない — 1169 → 1168 の縮みは全部の字と線を混ぜてにじませる。
    // WhyNot: 端の 1 列を切らない — 縦の画面の一番下に置く UI（送りのボタン・ページの印）が欠ける。足した列は左上を原点のまま
    //   増やすので、tape.json の design の座標と動画の画素は 1:1 のまま（頁の重ね絵もずれない）。
    // WhyNot: scale 倍の後に 1 画素だけ足さない — 塗りのコアは design × scale の描き先しか作らない。辺が奇数になるのは design も scale も
    //   奇数の時だけなので、design に 1 足せば辺は偶数になる。
    pub def evenSizedConfig(design: Vec2.Vec2, scale: Int32, config: GameEngine.EngineConfig): GameEngine.EngineConfig =
        let sized = sizedConfig(design, config);
        let even = side -> if (Int32.modulo(side * scale, 2) == 0) side else side + 1;
        { designWidth = even(sized#designWidth), designHeight = even(sized#designHeight) | sized }

    /// 塗るコマを、render-cache（描き手の素性つきの鍵）→ 同じ鍵のコマ → WebGPU で塗る、の順に用意する。
    /// 塗るのは呼んだ糸で 1 枚ずつ、PNG に書くのは別の糸で並べて（8 枚ごとに待つ）。
    def paintWebGpuFrames(paint: PaintRange, video: Video[w], passesOf: PassesOf[w], session: GpuOffscreen.Session, painter: String,
                          cache: RenderCache.Session, keys: Map[Int32, String], jobs: List[(Int32, w)]): Unit \ IO =
        let warn = WarnSink.deduplicating(WarnSink.printing());
        let wanted = jobs |> List.filter(p -> paints(paint, fst(p)))
            |> List.filter(p -> not RenderCache.copyPaintedPng(cache, painter, keyAt(keys, fst(p)), framePath(video#outDir, fst(p))));
        let (_, dups) = wanted |> List.foldLeft((acc, p) -> {
            let (byKey, ds) = acc;
            let key = keyAt(keys, fst(p));
            match Map.get(key, byKey) {
                case Some(first) if key != "-" => (byKey, Map.insert(fst(p), first, ds))
                case _                         => (Map.insert(key, fst(p), byKey), ds)
            }
        }, (Map.empty(), Map.empty()));
        let unique = wanted |> List.filter(p -> not Map.memberOf(fst(p), dups));
        chunksOf(8, unique) |> List.forEach(group -> region rc {
            group |> List.forEach(p -> {
                let (i, w) = p;
                noteProgress(video#outDir, i);
                paintWebGpuFrame(video, passesOf, warn, session, w);
                let image = GpuOffscreen.readImage(session);
                spawn RenderCache.storePaintedPng(cache, painter, keyAt(keys, i), image, framePath(video#outDir, i)) @ rc
            })
        });
        Map.forEach((i, first) ->
            discard Files.copy(Paths.get(framePath(video#outDir, first)), Paths.get(framePath(video#outDir, i)), StandardCopyOption.REPLACE_EXISTING), dups)

    def keyAt(keys: Map[Int32, String], i: Int32): String = Map.getWithDefault(i, "-", keys)

    def chunksOf(n: Int32, xs: List[a]): List[List[a]] =
        if (List.isEmpty(xs)) Nil else List.take(n, xs) :: chunksOf(n, List.drop(n, xs))

    /// 全部のコマの鍵を、SoftRaster と同じ数の糸で作る。
    def keysInLanes(video: Video[w], passesOf: PassesOf[w], prep: Prepared, jobs: List[(Int32, w)]): Map[Int32, String] \ IO =
        let session = RenderCache.freshSession();
        let textures = SoftRaster.freshTextureCache();
        let keys: ConcurrentHashMap[Int32, String] = new ConcurrentHashMap();
        region rc {
            List.range(0, lanes()) |> List.forEach(lane ->
                spawn (jobs |> List.filter(p -> Int32.modulo(fst(p), lanes()) == lane) |> List.forEach(p -> {
                    let (i, w) = p;
                    discard keys.put(i, keyWithoutPainting(session, textures, video, passesOf, prep, i, w))
                })) @ rc)
        };
        jobs |> List.foldLeft((acc, p) -> {
            let i = fst(p);
            Map.insert(i, Option.getWithDefault("-", RenderNullable.optionalString(keys.get(i))), acc)
        }, Map.empty())

    /// 1 コマを WebGPU へ塗る（Pass を宣言順に描いてから本編）。字は開いた時に用意した物だけ（WebGPU は後から字を足さない）。
    def paintWebGpuFrame(video: Video[w], passesOf: PassesOf[w], warn: WarnSink.WarnSink, session: GpuOffscreen.Session, world: w): Unit \ IO =
        let scene = video#scene;
        let table = GpuOffscreen.fontTable(session);
        let fallback = Map.get("default", table) |> Option.getWithDefault(video#soft#fontAtlas);
        let fonts = name -> Map.get(name, table) |> Option.getWithDefault(fallback);
        let items = scene(fonts)(world);
        let plan = planOf(passesOf, fonts, world);
        GpuOffscreen.handle(session, () -> {
            if (List.isEmpty(plan#passes)) () else discard App.Internal.Paint.drawPassPlan(warn, video#soft#design, Set.empty(), plan);
            App.Internal.Paint.submitGpuItems(WarnSink.quiet(), items, Nil, Nil)
        })

    // ── GPU ──

    /// GPU で塗って ffmpeg へ生の画素を流す。鍵は SoftRaster の命令から（GL とは別の糸で並べて作る）。
    /// GL の文脈は呼んだ糸が持つ。GL が作れない・ffmpeg が立たない時は何も書かずに Err。
    def writeGl(settings: Settings, video: Video[w], passesOf: PassesOf[w], prep: Prepared, jobs: List[(Int32, w)]): Result[String, Map[Int32, String]] \ IO =
        let config = run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO;
        match config {
            case Err(why) => Err("project.json を読めない: ${why}")
            case Ok(loaded) =>
                let cfg = video#soft;
                let sized = { clearColor = cfg#background | evenSizedConfig(cfg#design, cfg#scale, loaded#config) };
                let sameSize = sized#designWidth == loaded#config#designWidth and sized#designHeight == loaded#config#designHeight;
                let started = settings#gl |> Option.flatMap(pending ->
                    GlOffscreen.await(pending, { scale = cfg#scale, background = cfg#background }));
                // WhyNot: 大きさの違う用意を捨て置かない — 用意は project.json の design で始めてあり、文脈を持ったまま残すと
                //   常駐（App.Headless.serveJobs）で縦を撮るたびに GL の文脈が 1 つずつ溜まる。
                let opened = match started {
                    case Some(result) if sameSize => result
                    case Some(result)             =>
                        Result.forEach(GlOffscreen.close, result);
                        GlOffscreen.open({ config = sized, scale = cfg#scale })
                    case None                     => GlOffscreen.open({ config = sized, scale = cfg#scale })
                };
                match opened {
                    case Err(why) => Err(why)
                    case Ok(session) =>
                        let result = try {
                            paintGl(settings, video, passesOf, prep, session, jobs)
                        } catch {
                            case e: Throwable => Err("GPU で塗る途中で止まった: ${e.toString()}")
                        };
                        GlOffscreen.close(session);
                        result
                }
        }

    def paintGl(settings: Settings, video: Video[w], passesOf: PassesOf[w], prep: Prepared, session: GlOffscreen.Session, jobs: List[(Int32, w)]): Result[String, Map[Int32, String]] \ IO =
        let (width, height) = GlOffscreen.sizeOf(session);
        uploadVideoImages(session, video#images, video#soft#generated);
        match startEncoders(settings#ffmpeg, video, width, height) {
            case Err(why) => Err(why)
            case Ok(procs) =>
                let keys: ConcurrentHashMap[Int32, String] = new ConcurrentHashMap();
                try { streamGlFrames(video, passesOf, prep, session, procs, keys, width, height, jobs) } catch {
                    case e: Throwable =>
                        // WhyNot: ffmpeg を残して投げない — 入力を待ち続け、SoftRaster で塗り直す回と同じファイルへ後から書く。
                        procs |> List.forEach(proc -> { discard proc.destroyForcibly(); discard proc.waitFor() });
                        throw e
                };
                let code = procs |> List.foldLeft((worst, proc) -> Int32.max(worst, proc.waitFor()), 0);
                // 最後のコマ（GL に残っている）を last.png に。
                discard ImageIO.write(GlOffscreen.readImage(session), "png", new File("${video#outDir}/last.png"));
                let table = jobs |> List.foldLeft((acc, p) -> {
                    let i = fst(p);
                    Map.insert(i, Option.getWithDefault("-", RenderNullable.optionalString(keys.get(i))), acc)
                }, Map.empty());
                if (code != 0) Err("ffmpeg が ${Int32.toString(code)} で終わった") else Ok(table)
        }

    /// ファイルの無い絵を画素で載せる。
    def uploadVideoImages(session: GlOffscreen.Session, images: List[Image],
                          generated: List[{ name = String, key = String, image = ImageData.ImageData }]): Unit \ IO =
        images |> List.forEach(img -> {
            let w = img#width;
            let pixelAt = img#pixelAt;
            let argb = Vector.range(0, w * img#height) |> Vector.map(k -> pixelAt(Int32.modulo(k, w), k / w));
            GlOffscreen.uploadImage(session, img#name, "video:${img#name}", w, img#height, argb)
        });
        generated |> List.forEach(g ->
            GlOffscreen.uploadImage(session, g#name, "video:${g#name}:${g#key}", g#image#width, g#image#height, g#image#argb))

    def streamGlFrames(video: Video[w], passesOf: PassesOf[w], prep: Prepared, session: GlOffscreen.Session, procs: List[Process],
                       keys: ConcurrentHashMap[Int32, String], width: Int32, height: Int32, jobs: List[(Int32, w)]): Unit \ IO =
        let outs = procs |> List.map(proc -> proc.getOutputStream());
        let keySession = RenderCache.freshSession();
        let keyTextures = SoftRaster.freshTextureCache();
        region rc {
            // 鍵は別の糸で（SoftRaster の命令を組むのは GL と無関係なので、塗りと重ねる）。region の終わりで待つ。
            spawn (jobs |> List.forEach(p -> {
                let (i, w) = p;
                discard keys.put(i, keyWithoutPainting(keySession, keyTextures, video, passesOf, prep, i, w))
            })) @ rc;
            let slots = List.range(0, FrameStream.slotCount()) |> List.map(_ -> GlOffscreen.freshReadback(session));
            let stream = FrameStream.open(slots, width * height * 4, outs);
            try {
                FrameStream.close(paintGlFrames(video, passesOf, session, stream, jobs))
            } catch {
                case e: Throwable =>
                    FrameStream.abort(stream);
                    slots |> List.forEach(slot -> (slot#destroy)());
                    throw e
            };
            slots |> List.forEach(slot -> (slot#destroy)())
        }

    def paintGlFrames(video: Video[w], passesOf: PassesOf[w], session: GlOffscreen.Session, stream: FrameStream.Stream, jobs: List[(Int32, w)]): FrameStream.Stream \ IO =
        let warn = WarnSink.deduplicating(WarnSink.printing());
        let (_, last) = jobs |> List.foldLeft((acc, p) -> {
            let (carried, sent) = acc;
            let (i, w) = p;
            noteProgress(video#outDir, i);
            let next = paintOne(video, passesOf, warn, session, carried, w);
            (next, FrameStream.push(1, sent))
        }, ({ known = Set.empty(), facts = Nil }, stream));
        last

    /// 1 コマを GL へ塗る（Pass を宣言順に描いてから本編）。初めて出る字（Pass の中の字も）があればアトラスを育てて組み直す（最大 3 回）。
    /// carried = 前のコマから持ち越す物。返すのは次のコマへ渡す物。
    def paintOne(video: Video[w], passesOf: PassesOf[w], warn: WarnSink.WarnSink, session: GlOffscreen.Session,
                 carried: App.Internal.Paint.CarriedFrame, world: w): App.Internal.Paint.CarriedFrame \ IO =
        let scene = video#scene;
        def build(left) = {
            let table = GlOffscreen.fontTable(session);
            let fallback = Map.get("default", table) |> Option.getWithDefault(video#soft#fontAtlas);
            let fonts = name -> Map.get(name, table) |> Option.getWithDefault(fallback);
            let items = scene(fonts)(world);
            let plan = planOf(passesOf, fonts, world);
            let missing = Render.missingGlyphs(List.append(List.flatMap(p -> p#items, plan#passes), items));
            if (Map.isEmpty(missing) or left <= 1) (plan, items)
            else {
                Map.forEach((textureName, cps) -> GlOffscreen.ensureGlyphs(session, textureName, cps), missing);
                build(left - 1)
            }
        };
        let (plan, items) = build(3);
        GlOffscreen.handle(session, () -> App.Internal.Paint.drawVideoFrame(warn, video#soft#design, carried, plan, items))

    /// ffmpeg を立てる（標準入力に RGBA の生の画素・下の行から）。video#encoders が空なら ffv1 の可逆で frames.mkv へ 1 本、
    /// あればその数だけ（最後の mp4 を直に書く。frames.mkv は書かない）。
    /// 4 バイト目は rgb0 で捨てる —— FBO の α は重ねた半透明の分だけ 1 より下がっていて、α として運ぶと
    /// 見る側が白の上に重ねて絵が薄く見える（窓では α を見ないので、実機と同じ絵にするには捨てる）。
    def startEncoders(ffmpeg: String, video: Video[w], width: Int32, height: Int32): Result[String, List[Process]] \ IO =
        let target = "${video#outDir}/frames.mkv";
        discard (new File(target)).delete();
        let lossless = { rate = Int32.toString(video#fps), inputs = Nil,
                         outputs = "-c:v" :: "ffv1" :: "-level" :: "3" :: "-threads" :: "4" :: "-slices" :: "4" :: target :: Nil };
        let encoders = if (List.isEmpty(video#encoders)) lossless :: Nil else video#encoders;
        encoders |> List.foldLeft((acc, encoder) -> Result.flatMap(started ->
            startOne(ffmpeg, width, height, encoder) |> Result.map(proc -> List.append(started, proc :: Nil)), acc), Ok(Nil))

    def startOne(ffmpeg: String, width: Int32, height: Int32, encoder: Encoder): Result[String, Process] \ IO =
        let args = ffmpeg :: "-y" :: "-loglevel" :: "error"
            :: "-f" :: "rawvideo" :: "-pix_fmt" :: "rgb0" :: "-s" :: "${Int32.toString(width)}x${Int32.toString(height)}"
            :: "-r" :: encoder#rate :: "-i" :: "-" :: List.append(encoder#inputs, "-vf" :: "vflip" :: encoder#outputs);
        try {
            region rc {
                let builder = new ProcessBuilder(List.toArray(rc, args));
                discard builder.redirectError(ProcessBuilder$Redirect.INHERIT);
                discard builder.redirectOutput(ProcessBuilder$Redirect.DISCARD);
                Ok(builder.start())
            }
        } catch {
            case e: Throwable => Err("ffmpeg を立てられない（${ffmpeg}）: ${e.toString()}")
        }

    // ── frames.json ──

    /// コマの表。painter・frames（書いたコマ数）・painted（塗った範囲）・fps・keys（鍵のあるコマ数）・last（最後の画面）・
    /// encoded（GPU の道で最後の mp4 まで書いた。mix はもう束ねない）。
    /// 音（sfx.txt・bgm.txt）はこの後に入口が書くので、ここでは持たない（mix が読む）。
    def writeFramesJson(video: Video[w], paint: PaintRange, painter: Painter, paintedWith: String, jobs: List[(Int32, w)],
                        keys: Map[Int32, String]): Unit \ IO =
        let frames = List.length(jobs);
        let lastIndex = jobs |> List.last |> Option.map(fst) |> Option.getWithDefault(-1);
        let lastPng = if (lastIndex >= 0 and paints(paint, lastIndex)) "\"f${String.padLeft(4, '0', Int32.toString(lastIndex))}.png\"" else "null";
        let last = match painter {
            case Painter.Gl       => "\"last.png\""
            case Painter.Soft     => lastPng
            case Painter.WebGpu   => lastPng
            case Painter.KeysOnly => "null"
        };
        let painterName = match painter {
            case Painter.Gl       => "gl"
            case Painter.Soft     => "soft"
            case Painter.WebGpu   => "webgpu"
            case Painter.KeysOnly => "none"
        };
        let painted = match (painter, paint) {
            case (Painter.KeysOnly, _)               => "[]"
            case (_, PaintRange.Frames(ranges))      =>
                "[" + (ranges |> List.map(r -> { let (lo, hi) = r; "[${Int32.toString(lo)},${Int32.toString(hi)}]" }) |> String.intercalate(",")) + "]"
            case _                                   => "[[0,${Int32.toString(lastIndex)}]]"
        };
        let keyCount = keys |> Map.filter(k -> k != "-") |> Map.size;
        let quotedWith = paintedWith |> String.replace(src = "\\", dst = "\\\\") |> String.replace(src = "\"", dst = "\\\"");
        let text = "{\n  \"painter\": \"${painterName}\",\n  \"paintedWith\": \"${quotedWith}\",\n  \"frames\": ${Int32.toString(frames)},\n"
            + "  \"painted\": ${painted},\n  \"fps\": ${Int32.toString(video#fps)},\n  \"keys\": ${Int32.toString(keyCount)},\n"
            + "  \"last\": ${last},\n  \"encoded\": ${if (painter == Painter.Gl and not List.isEmpty(video#encoders)) "true" else "false"}\n}\n";
        let out = new FileWriter("${video#outDir}/frames.json");
        out.write(text);
        out.close()

    // ── テープの入口（make tape FLOW=…） ──

    /// tapeMain に渡す物。loadApp = App の組み立て・scale = 描き出しの倍率・title = 表の題（GameDoc の題。project.json の title とは別物）・
    /// cfg = RenderConfig への上書き（ドット絵の画面の `shapeAntialias = false` など）・
    /// scene = 1 コマの絵の組み方（字の引き口 → World → 絵）。None なら静止画（make render）と同じ絵で、後がけ（PostStack）も載る。
    /// GPU で塗らない時（`--cpu`・GPU が使えない時・FGE_VIDEO_PAINT で一部だけ塗る時）は 1 行知らせて後がけを外す。
    /// Some は後がけを通さない（3D の View.frame + View.hud を自分で組む時など）。
    pub type alias TapeSpec[w: Type] = {
        loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO,
        scale = Int32,
        title = String,
        cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig,
        scene = Option[(String -> FontAtlas) -> w -> List[Render.PlacedItem]]
    }

    /// flow（env の FLOW）を流して、全コマ・音・tape.json を FLOW_OUT（既定 debug/video/tape）へ書き、終了コードで終わる入口。
    /// 0 = 撮れた・1 = flow が途中で止まった（そこまでは書く）・2 = flow を読めない・tape.json を作れない・project.json を読めない。
    /// 問いの表は App の withFlow から読む。
    pub def tapeMain(spec: TapeSpec[w]): Unit \ IO =
        App.Headless.exitWith(tapeCode(spec, App.Headless.envOf(App.Headless.requestFromProcess())))

    // WhyNot: 設定を字の用意より後に作らない — GPU で塗る回は AWT より先に GL へ繋ぐ必要がある（settingsOf）。
    def tapeCode(spec: TapeSpec[w], env: Map[String, String]): Int32 \ IO =
        let settings = settingsOf(env);
        let loaded = run {
            match ProjectLoader.loadProject(".") {
                case Err(why)   => Err("project.json を読めない: ${why}")
                case Ok(proj)   =>
                    let fonts = proj#config#fontManifest;
                    match ShotOut.fontPathOf(fonts) {
                        case None    => Err("project.json の fonts が空")
                        case Some(ttf) => Ok((spec#loadApp(), proj#config#designWidth, proj#config#designHeight, ttf, proj#config#clearColor,
                                             ShotOut.texturePathsOf(proj#config#textureManifest), fonts))
                    }
            }
        } with Fs.FileRead.runWithIO;
        match loaded {
            case Err(why) => println("FAIL ${why}"); 2
            case Ok((app, designW, designH, ttf, clear, textures, manifest)) =>
                let design = { x = Int32.toFloat64(designW), y = Int32.toFloat64(designH) };
                let atlas = HeadlessFont.buildUiAtlas(ttf, ttf);
                let out = Map.getWithDefault("FLOW_OUT", "debug/video/tape", env);
                let toItems = ShotOut.viewOf(app);
                let fresh = run { App.freshWorld(app, design) } with Fs.FileRead.runWithIO;
                let generated = App.buildFrame(app, design, App.viewCtxOf(atlas, design), fresh, toItems)#generated;
                let scale = CaptureSize.scale(Flow.Cli.getEnvOr(env, "FGE_CAPTURE_SCALE", ""), designW, designH, spec#scale);
                let base = { design = design, scale = scale, background = clear, texturePath = textures,
                             fontTtf = ttf, fontAtlas = atlas,
                             outDir = out, frameW = designW * scale, frameH = designH * scale | HeadlessRender.defaults() };
                let cfg = { generated = generated | spec#cfg(base) };
                // 描くコマは World と、そのコマの UI の選びの組。
                let (sceneOf, passes, bare) = match spec#scene {
                    case Some(f) => (fonts -> shown -> f(fonts)(fst(shown)), None, None)
                    case None    =>
                        // WhyNot: 後がけの骨組み（skeleton）を持ち回さない — SoftRaster は糸を並べて塗るので順に依存させられず、答えは毎コマ組み直しと同じ。
                        let framed = (fonts: String -> FontAtlas) -> shown -> App.Internal.Paint.buildFrame(app, design, App.viewCtxOfFonts(fonts(""), fonts, design), snd(shown), fst(shown), toItems);
                        let items = fonts -> shown -> List.append(framed(fonts)(shown)#items, App.Internal.Paint.staticPausedItems(app, design, fst(shown)));
                        let plan = fonts -> shown -> framed(fonts)(shown)#plan;
                        let bareItems = fonts -> shown -> {
                            let layers = App.Internal.Paint.sceneLayers(app, design, App.viewCtxOfFonts(fonts(""), fonts, design), snd(shown), fst(shown), toItems);
                            List.append(List.append(layers#world, layers#hud), App.Internal.Paint.staticPausedItems(app, design, fst(shown)))
                        };
                        (items, Some(plan), Some(bareItems))
                };
                let extra = ShotOut.uiFontsOf(app, manifest, fresh);
                let softFonts = (name: String) -> Map.get("font_${name}", extra) |> Option.map(e -> e#atlas) |> Option.getWithDefault(atlas);
                let video = { outDir = out, fps = 30, soft = cfg, softFonts = softFonts, extraFonts = extra, images = Nil,
                              scene = sceneOf, wanted = _ -> true, bakeSurfaces = false, encoders = Nil };
                let shownOf = (played: Flow.Played[w]) -> (played#step#after, played#state#ui);
                let probes = App.Internal.RecFields.flowOf(App.rec(app))#probes;
                let table = { title = spec#title, probes = probes |> List.map(row -> row#name), probeRows = probes | Tape.emptyTable() };
                let flowPath = Map.getWithDefault("FLOW", "", env);
                match Flow.Cut.clipOf(env) {
                    case Some(clip) => clipCode(settings, video, passes, bare, shownOf, app, flowPath, clip,
                        Flow.Cli.getEnvOr(env, "FLOW_QUALITY", ""), Int32.fromString(Flow.Cli.getEnvOr(env, "FLOW_MAX_FRAMES", "")))
                    case None       =>
                        match writeTapeWith(settings, video, app, table, flowPath, passes, bare, shownOf) {
                            case Ok(None)      => println("rendered: ${out}"); 0
                            case Ok(Some(why)) => println("FAIL ${why}"); 1
                            case Err(why)      => println("FAIL ${why}"); 2
                        }
                }
        }

    // ── 区間の動画（FLOW_CLIP=<mp4>） ──

    /// flow の区間を音付きの mp4 だけにする。0 = 撮れた・1 = flow が止まった・読めない・2 = mp4 を作れない。
    /// 先頭の `[video] clip →` の行は、入口の Go が「この engine は FLOW_CLIP を知っている」と確かめる印。
    // WhyNot: 区間を切る道を writeTape に混ぜない — テープの頁は全フレームを秒で引く。
    // WhyNot: mp4 を最後の名前で直に書かない — 途中で落ちた・GPU から SoftRaster へ移った時に壊れた動画を残さないため .part.mp4 に書き、ffmpeg が 0 で終わってから改名する。
    def clipCode(settings: Settings, video: Video[v], passes: PassesOf[v], bare: BareOf[v], shownOf: Flow.Played[w] -> v, app: App.App[w, ef], flowPath: String, clip: Flow.Cut.ClipSpec, quality: String, maxFrames: Option[Int32]): Int32 \ ef + IO =
        println("[video] clip → ${clip#path}");
        match flowTake(app, video#soft#design, flowPath, clip#fps) {
            case Err(why) => println("FAIL ${why}"); 1
            case Ok(raw) if Option.nonEmpty(maxFrames) and
                    raw#playFps != Int32.toFloat64(clip#fps) * Int32.toFloat64(Flow.Cut.strideOf(raw#playFps, clip#fps)) =>
                println("FAIL --duration 使用時は flow の fps が --fps の整数倍になるよう指定してください"); 2
            case Ok(raw) =>
                let crf = match quality {
                    case "high" => "16"
                    case "draft" => "28"
                    case _ => "20"
                };
                // WhyNot: 倍速区間とフレーム間引きを適用した後で秒数を数える。flow の検査は最後まで行う。
                let take = match maxFrames {
                    case Some(n) if n > 0 =>
                        // 区間ごとにフレーム数を切り上げると短い区間の連続で音とずれる。
                        let stride = Flow.Cut.strideOf(raw#playFps, clip#fps);
                        let heard = if (n > List.length(raw#heard) / stride) raw#heard else List.take(n * stride, raw#heard);
                        let shown = List.zipWithIndex(heard) |> List.filterMap(pair -> {
                            let (i, (played, _, _)) = pair;
                            if (Int32.modulo(i, stride) == 0) Some(played) else None
                        });
                        let segments = List.foldLeft((m, t) -> { let (_, _, k) = t; Int32.max(m, k + 1) }, 0, heard);
                        { painted = List.map(p -> p#step#after, shown), shown = shown, heard = heard, segments = segments | raw }
                    case _ => raw
                };
                let out = video#outDir;
                let part = partPathOf(clip#path);
                discard (new File(out)).mkdirs();
                discard (new File(clip#path)).getAbsoluteFile().getParentFile().mkdirs();
                discard (new File(part)).delete();
                let seconds = Int32.toFloat64(List.length(take#painted)) / Int32.toFloat64(clip#fps);
                if (take#whole) println("[video] in_/out_ が無いので先頭から（${Float64.toString(seconds)} 秒）を撮る") else ();
                writeAudio("${out}/audio.f64", take#playFps, app, take#heard);
                let withClip = { fps = clip#fps, encoders = clipEncoder(out, clip, part, crf) :: Nil | video };
                // 区間の外のコマも順に進める（途中から撮る初めのコマが、出直さないように）。
                recordUiMotion(app, video#soft#design, take#frames, take#shown);
                let painter = writeFramesWith(settings, withClip, passes, bare, List.map(shownOf, take#shown));
                forgetUiMotion(app, video#soft#design);
                let code = match painter {
                    case Painter.Gl => 0
                    case Painter.KeysOnly => 2
                    case _ => bundleClip(settings#ffmpeg, out, clip, part, crf, List.length(take#painted))
                };
                if (code == 0 and (new File(part)).isFile()) {
                    discard Files.move(Paths.get(part), Paths.get(clip#path), StandardCopyOption.REPLACE_EXISTING);
                    println("[video] ${Int32.toString(take#segments)} 区間・${Int32.toString(List.length(take#painted))} コマ（${Int32.toString(clip#fps)} fps・${Float64.toString(Int32.toFloat64(List.length(take#painted)) / Int32.toFloat64(clip#fps))} 秒）→ ${clip#path}");
                    0
                } else {
                    discard (new File(part)).delete();
                    println("FAIL ${clip#path} を作れなかった（塗り方 ${ToString.toString(painter)}）");
                    2
                }
        }

    def partPathOf(mp4: String): String =
        if (String.endsWith(suffix = ".mp4", mp4)) "${String.dropRight(4, mp4)}.part.mp4" else "${mp4}.part.mp4"

    /// GPU の画素を ffmpeg へ直に流して mp4 まで書く 1 本。映像は出力の旗に -vf を入れない（startOne が -vf vflip を出力の前に置く。後ろの -vf が勝つと上下が逆になる）。
    def clipEncoder(out: String, clip: Flow.Cut.ClipSpec, part: String, crf: String): Encoder =
        { rate = Int32.toString(clip#fps),
          inputs = "-f" :: "f64be" :: "-ar" :: "44100" :: "-ac" :: "2" :: "-i" :: "${out}/audio.f64" :: Nil,
          outputs = "-c:v" :: "libx264" :: "-preset" :: "medium" :: "-crf" :: crf :: "-pix_fmt" :: "yuv420p"
                    :: "-c:a" :: "aac" :: "-b:a" :: "160k" :: "-shortest" :: "-movflags" :: "+faststart" :: part :: Nil }

    /// SoftRaster の連番 PNG（f0000.png …）と音を mp4 に束ねる。縦の design は奇数のままなので crop で偶数にそろえる（yuv420p の H.264 の決まり）。
    def bundleClip(ffmpeg: String, out: String, clip: Flow.Cut.ClipSpec, part: String, crf: String, frames: Int32): Int32 \ IO =
        if (frames <= 0) 2
        else {
            let args = ffmpeg :: "-y" :: "-loglevel" :: "error" :: "-framerate" :: Int32.toString(clip#fps) :: "-i" :: "${out}/f%04d.png"
                :: "-f" :: "f64be" :: "-ar" :: "44100" :: "-ac" :: "2" :: "-i" :: "${out}/audio.f64"
                :: "-vf" :: "crop=trunc(iw/2)*2:trunc(ih/2)*2" :: "-c:v" :: "libx264" :: "-preset" :: "medium" :: "-crf" :: crf :: "-pix_fmt" :: "yuv420p"
                :: "-c:a" :: "aac" :: "-b:a" :: "160k" :: "-shortest" :: "-movflags" :: "+faststart" :: part :: Nil;
            try {
                region rc {
                    let builder = new ProcessBuilder(List.toArray(rc, args));
                    discard builder.redirectError(ProcessBuilder$Redirect.INHERIT);
                    discard builder.redirectOutput(ProcessBuilder$Redirect.DISCARD);
                    builder.start().waitFor()
                }
            } catch {
                case e: Throwable => println("FAIL ffmpeg を立てられない（${ffmpeg}）: ${e.toString()}"); 2
            }
        }
}
