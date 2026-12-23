/// 時刻だけで決まる映像（予告編・見せるだけのカットシーン）を描く入口。Go（bin/fge video <名前>・bin/fge render --at）が標準入力から 1 行ずつ仕事を渡し、
/// 生の画素を ffmpeg へ直に流す。区間の分け方・ffmpeg の引数・並列・再開は Go（go/internal/timelinevideo）が持つ。
///
/// ゲームの書き方（1 ファイル 1 mod・宣言は 1 行）:
///   pub def play(): Unit \ IO = TimelineVideo.main(load)
///   def load(): TimelineVideo.Clip[…] \ Fs.FileRead + IO = { app = …, seconds = 90.0, worldAt = s -> …, isStill = _ -> false }
///
/// やり取りの行（タブ区切り）:
///   ← [timeline] ready <秒> <幅> <高さ> <描き手>
///   → segment <番号> <from> <to> <fps> <samples> <ffmpeg の引数…>    from・to はコマ番号（to は含まない）
///   → still <番号> <時刻> <png のパス>
///   → quit
///   ← [timeline] frame <番号> <済んだコマ数>
///   ← [timeline] done <番号> <コマ数>  か  [timeline] failed <番号> <理由>
// WhyNot: GL にも CPU にも替えない — 描き手が途中で替わると、区間のつなぎ目で画面の感じが変わる。
// WhyNot: GPU の群れ（Simulation3d）は前の刻みから進めるので、区間に分けた時の一致を約束しない。
pub mod TimelineVideo {
    import java.io.BufferedReader
    import java.io.InputStreamReader
    import java.io.OutputStream
    import java.lang.{Process => JProcess}
    import java.lang.ProcessBuilder
    import java.lang.ProcessBuilder$Redirect
    import java.lang.Runtime
    import java.lang.{System => JSystem}
    import java.lang.{Thread => JThread}
    import java.lang.Throwable
    import java.nio.charset.StandardCharsets
    import java.util.Objects
    import java.util.concurrent.Callable
    import java.util.concurrent.ConcurrentHashMap
    import java.util.concurrent.FutureTask
    import java.util.concurrent.LinkedBlockingQueue

    /// 描く時刻 1 つ。offset は画面の幅・高さを 1 とした、画素の中のずらし（1 コマを何枚か重ねる時だけ 0 でない。カメラの投影をずらすと輪郭がなめらかになる）。
    pub type alias Sample = { time = Float64, offset = Vec2.Vec2 }

    /// 1 本の映像。seconds = 長さ・worldAt = その時刻の World・isStill = その時刻の絵が動かないか（真のコマは 1 枚だけ描いて使い回す）。
    pub type alias Clip[w: Type] = { app = App.App[w, {}], seconds = Float64, worldAt = Sample -> w, isStill = Float64 -> Bool }

    /// 標準入力の 1 行を読んだ物。
    pub enum Job {
        case Segment({ id = String, start = Int32, stop = Int32, fps = Int32, samples = Int32, encoder = List[String] })
        case Still({ id = String, time = Float64, path = String })
        case Quit
        case Unknown(String)
    }

    /// 映像を描く入口。仕事が quit で終われば 0、GPU が使えない・project.json が読めない時は 1 で終わる。
    pub def main(load: Unit -> Clip[w] \ Fs.FileRead + IO): Unit \ IO =
        // WhyNot: AWT（字の用意）より後に繋がない — macOS では窓サーバへの繋がりを AWT に取られると GPU を開けない回がある。
        GpuShot.connect(GpuShot.Mode.On);
        let env = App.Headless.envOf(App.Headless.requestFromProcess());
        let opened = run {
            match ProjectLoader.loadProject(".") {
                case Err(why)     => Err("project.json を読めない: ${why}")
                case Ok(loaded) =>
                    let scale = CaptureSize.scale(Flow.Cli.getEnvOr(env, "FGE_CAPTURE_SCALE", ""), loaded#config#designWidth, loaded#config#designHeight, 1);
                    let design = { x = Int32.toFloat64(loaded#config#designWidth), y = Int32.toFloat64(loaded#config#designHeight) };
                    let clip = load();
                    GpuOffscreen.openWebGpuOnly({ config = VideoOut.evenSizedConfig(design, scale, loaded#config), scale = scale })
                        |> Result.map(session -> (clip, session))
            }
        } with Fs.FileRead.runWithIO;
        match opened {
            case Err(why) => println("[timeline] unavailable GPU（WebGPU）で描けない: ${why}"); App.Headless.exitWith(1)
            case Ok((clip, session)) =>
                let (width, height) = GpuOffscreen.sizeOf(session);
                println("[timeline] ready\t${clip#seconds}\t${width}\t${height}\t${GpuOffscreen.painterOf(session)}");
                serve(clip, session);
                GpuOffscreen.close(session)
        }

    /// 仕事の 1 行を読む。
    pub def jobOf(line: String): Job =
        match String.splitOn({ substr = "\t" }, line) {
            case "quit" :: Nil => Job.Quit
            case "still" :: id :: time :: path :: Nil => match Float64.fromString(time) {
                case Some(t) => Job.Still({ id = id, time = t, path = path })
                case None    => Job.Unknown(line)
            }
            case "segment" :: id :: start :: stop :: fps :: samples :: encoder =>
                match (Int32.fromString(start), Int32.fromString(stop), Int32.fromString(fps), Int32.fromString(samples)) {
                    case (Some(a), Some(b), Some(f), Some(n)) if f > 0 and n > 0 and b > a and not List.isEmpty(encoder) =>
                        Job.Segment({ id = id, start = a, stop = b, fps = f, samples = n, encoder = encoder })
                    case _ => Job.Unknown(line)
                }
            case _ => Job.Unknown(line)
        }

    /// frame 番目のコマを作るのに描く時刻の列（続けて samples 枚を平均すると 1 コマ）。シャッターはコマの半分の間だけ開く。
    pub def samplesAt(frame: Int32, clock: { fps = Int32, samples = Int32 }, size: (Int32, Int32)): List[Sample] =
        let (width, height) = size;
        let fps = Int32.toFloat64(clock#fps);
        let start = Int32.toFloat64(frame) / fps;
        List.range(0, clock#samples) |> List.map(j -> {
            let open = 0.5 * Int32.toFloat64(j) / Int32.toFloat64(clock#samples) / fps;
            let p = pixelOffset(j, clock#samples);
            { time = start + open, offset = { x = p#x / Int32.toFloat64(width), y = p#y / Int32.toFloat64(height) } }
        })

    /// n 枚のうち j 枚目の、画素の中の位置（中心が 0・-0.5 から 0.5）。
    def pixelOffset(j: Int32, n: Int32): Vec2.Vec2 =
        if (n <= 1) Vec2.zero()
        else if (n == 4) match j {
            case 0 => { x = -0.375, y = -0.125 }
            case 1 => { x = 0.125, y = -0.375 }
            case 2 => { x = 0.375, y = 0.125 }
            case _ => { x = -0.125, y = 0.375 }
        }
        else { x = halton(2, j + 1) - 0.5, y = halton(3, j + 1) - 0.5 }

    /// Halton 列の i 番目（0 から 1）。
    def halton(base: Int32, i: Int32): Float64 =
        def loop(k, unit, acc) =
            if (k <= 0) acc
            else {
                let step = unit / Int32.toFloat64(base);
                loop(k / base, step, acc + step * Int32.toFloat64(Int32.modulo(k, base)))
            };
        loop(i, 1.0, 0.0)

    // 標準入力は別の糸で読む。
    // WhyNot: 描く糸で区間の合間に読まない — Go が落ちて入力が閉じても、描いている区間の終わりまで GPU と ffmpeg を使い続ける。
    def serve(clip: Clip[w], session: GpuOffscreen.Session): Unit \ IO =
        let queue: LinkedBlockingQueue[String] = new LinkedBlockingQueue();
        let encoder: ConcurrentHashMap[String, JProcess] = new ConcurrentHashMap();
        let reader = new BufferedReader(new InputStreamReader(JSystem.in, StandardCharsets.UTF_8));
        let task = new FutureTask(new Callable[String] {
            def call(_this: Callable[String]): String \ IO = { readLines(reader, queue, encoder); "" }
        });
        let thread = new JThread(task, "timeline-stdin");
        thread.setDaemon(true);
        thread.start();
        serveNext(clip, session, queue, encoder)

    def readLines(reader: BufferedReader, queue: LinkedBlockingQueue[String], encoder: ConcurrentHashMap[String, JProcess]): Unit \ IO =
        let line: String = try { reader.readLine() } catch { case _: Throwable => checked_cast(null) };
        if (Objects.isNull(line)) {
            let proc = encoder.get("now");
            if (Objects.isNull(proc)) () else discard proc.destroyForcibly();
            Runtime.getRuntime().halt(3)
        } else {
            queue.put(line);
            if (line == "quit") () else readLines(reader, queue, encoder)
        }

    def serveNext(clip: Clip[w], session: GpuOffscreen.Session, queue: LinkedBlockingQueue[String], encoder: ConcurrentHashMap[String, JProcess]): Unit \ IO =
        match jobOf(queue.take()) {
            case Job.Quit => ()
            case job      =>
                match job {
                    case Job.Segment(s) => report(session, s#id, () -> encodeSegment(clip, session, encoder, s))
                    case Job.Still(s)   => report(session, s#id, () -> { paintStill(clip, session, s); Ok(1) })
                    case Job.Unknown(line) => println("[timeline] failed\t-\t読めない仕事: ${oneLine(line)}")
                    case Job.Quit          => ()
                };
                serveNext(clip, session, queue, encoder)
        }

    /// 仕事を 1 つして結果の行を出す。WebGPU の誤りが 1 件でも増えていれば失敗にする（誤りの出た命令は描かれず、欠けた絵になる）。
    def report(session: GpuOffscreen.Session, id: String, work: Unit -> Result[String, Int32] \ IO): Unit \ IO =
        let (before, _) = GpuOffscreen.errorsOf(session);
        let result = try { work() } catch { case e: Throwable => Err("描く途中で例外: ${e.toString()}") };
        let (after, last) = GpuOffscreen.errorsOf(session);
        match result {
            case Err(why)              => println("[timeline] failed\t${id}\t${oneLine(why)}")
            case Ok(_) if after > before => println("[timeline] failed\t${id}\tWebGPU の誤りが ${after - before} 件（最後: ${oneLine(last)}）")
            case Ok(frames)            => println("[timeline] done\t${id}\t${frames}")
        }

    def oneLine(text: String): String =
        text |> String.replace(src = "\r", dst = " ") |> String.replace(src = "\n", dst = " ") |> String.replace(src = "\t", dst = " ")

    def paintStill(clip: Clip[w], session: GpuOffscreen.Session, still: { id = String, time = Float64, path = String }): Unit \ IO =
        let world = (clip#worldAt)({ time = still#time, offset = Vec2.zero() });
        discard GpuShot.paintWorld(session, clip#app, world, GpuShot.freshPaintCache());
        discard GpuShot.writeFastPng(GpuOffscreen.readImage(session), still#path)

    // WhyNot: ffmpeg の標準入力を描けた時だけ閉じる形にしない — ffmpeg は入力の終わりを、こちらは ffmpeg の終わりを待って、互いに止まる。
    def encodeSegment(clip: Clip[w], session: GpuOffscreen.Session, encoder: ConcurrentHashMap[String, JProcess],
                      s: { id = String, start = Int32, stop = Int32, fps = Int32, samples = Int32, encoder = List[String] }): Result[String, Int32] \ IO =
        match startEncoder(s#encoder) {
            case Err(why) => Err(why)
            case Ok(proc) =>
                discard encoder.put("now", proc);
                let sink = proc.getOutputStream();
                let painted = try { paintFrames(clip, session, sink, s); Ok(()) } catch {
                    case e: Throwable =>
                        discard proc.destroyForcibly();
                        Err("描く途中で例外: ${e.toString()}")
                };
                let code = proc.waitFor();
                discard encoder.remove("now");
                match painted {
                    case Err(why)           => Err("${why}（ffmpeg の終了コード ${code}）")
                    case Ok(_) if code != 0 => Err("ffmpeg の終了コード ${code}")
                    case Ok(_)              => Ok(s#stop - s#start)
                }
        }

    def startEncoder(args: List[String]): Result[String, JProcess] \ IO =
        try {
            region rc {
                let builder = new ProcessBuilder(List.toArray(rc, args));
                discard builder.redirectError(ProcessBuilder$Redirect.INHERIT);
                discard builder.redirectOutput(ProcessBuilder$Redirect.DISCARD);
                Ok(builder.start())
            }
        } catch { case e: Throwable => Err("ffmpeg を立てられない: ${e.toString()}") }

    def paintFrames(clip: Clip[w], session: GpuOffscreen.Session, sink: OutputStream,
                    s: { id = String, start = Int32, stop = Int32, fps = Int32, samples = Int32, encoder = List[String] }): Unit \ IO =
        region rc {
            let (width, height) = GpuOffscreen.sizeOf(session);
            // 0 = 描く命令・1 = 読み戻しと ffmpeg を待つ（ナノ秒）。どこが重いかをログに残す。
            let spent: Array[Int64, rc] = Array.repeat(rc, 2, 0i64);
            let slots = List.range(0, FrameStream.slotCount()) |> List.map(_ -> GpuOffscreen.freshReadback(session));
            let stream = FrameStream.open(slots, width * height * 4, sink :: Nil);
            try {
                let (_, last) = List.range(s#start, s#stop) |> List.foldLeft((acc, frame) -> {
                    let still = (clip#isStill)(Int32.toFloat64(frame) / Int32.toFloat64(s#fps));
                    let count = if (still) 1 else s#samples;
                    let next = samplesAt(frame, { fps = s#fps, samples = count }, (width, height)) |> List.foldLeft((state, sample) -> {
                        let (tiles, sent) = state;
                        let world = (clip#worldAt)(sample);
                        let begin = JSystem.nanoTime();
                        let after = GpuShot.paintWorld(session, clip#app, world, tiles);
                        let painted = JSystem.nanoTime();
                        let pushed = FrameStream.push(if (still) s#samples else 1, sent);
                        addTo(spent, 0, painted - begin);
                        addTo(spent, 1, JSystem.nanoTime() - painted);
                        (after, pushed)
                    }, acc);
                    let finished = frame - s#start + 1;
                    if (Int32.modulo(finished, 12) == 0) println("[timeline] frame\t${s#id}\t${finished}") else ();
                    next
                }, (GpuShot.freshPaintCache(), stream));
                let begin = JSystem.nanoTime();
                FrameStream.close(last);
                addTo(spent, 1, JSystem.nanoTime() - begin)
            } catch {
                case e: Throwable =>
                    FrameStream.abort(stream);
                    slots |> List.forEach(slot -> (slot#destroy)());
                    throw e
            };
            slots |> List.forEach(slot -> (slot#destroy)());
            let ms = i -> Array.get(i, spent) / 1000000i64;
            println("[timeline-time] 区間 ${s#id}: 描く命令 ${ms(0)} ms・読み戻しと ffmpeg を待つ ${ms(1)} ms")
        }

    def addTo(spent: Array[Int64, r], i: Int32, more: Int64): Unit \ {Read[r], Write[r]} =
        Array.put(Array.get(i, spent) + more, i, spent)
}
