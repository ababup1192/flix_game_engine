// FrameStream — 動画のコマを ffmpeg へ送る列。GPU からの読み戻しと ffmpeg への書き込みを、次のコマを描く仕事と重ねる。
// VideoOut（flow の動画・GL）と TimelineVideo（時刻の動画・WebGPU）が共有する。描くのと読み戻すのは呼んだスレッド、書き込みは別のスレッド 1 本。
//
// WhyNot: 1 コマごとに読み戻しを待たない — GPU が描き終わるまで CPU が止まり、1920×1080 では描く命令を作る時間と同じくらい待つ。
mod FrameStream {
    import java.io.OutputStream
    import java.lang.Runnable
    import java.lang.Thread
    import java.lang.Throwable
    import java.nio.ByteBuffer
    import java.util.concurrent.ArrayBlockingQueue
    import java.util.concurrent.atomic.AtomicReference
    import java.util.concurrent.Callable
    import java.util.concurrent.ExecutorService
    import java.util.concurrent.Executors
    import java.util.concurrent.ThreadFactory
    import java.util.concurrent.TimeUnit
    import java.util.Objects

    /// idle = 空いている置き場・pending = 写している途中の (置き場, 同じコマを書く回数)（古い順）・free = 書き終わって空いた入れ物・
    /// failure = 書き込みの最初の例外（無ければ null）。
    pub type alias Stream = {
        idle = List[GlOffscreen.Readback], pending = List[(GlOffscreen.Readback, Int32)], outs = List[OutputStream],
        free = ArrayBlockingQueue[ByteBuffer], writer = ExecutorService, failure = AtomicReference[Throwable]
    }

    /// 同時に写す数（置き場の数）。
    // WhyNot: もっと増やさない — 3840×2400 の 1 コマは 37 MB あり、3 つで GPU の待ちは無くなる。
    pub def slotCount(): Int32 = 3

    /// slots = 読み戻しの置き場（1 つ以上）・bytes = 1 コマのバイト数・outs = 同じ画素を流す先（close で閉じる）。
    /// 終わりに必ず close か abort を呼ぶ。
    pub def open(slots: List[GlOffscreen.Readback], bytes: Int32, outs: List[OutputStream]): Stream \ IO =
        let free: ArrayBlockingQueue[ByteBuffer] = new ArrayBlockingQueue(slotCount());
        List.range(0, slotCount()) |> List.forEach(_ -> free.put(ByteBuffer.allocate(bytes)));
        { idle = slots, pending = Nil, outs = outs,
          free = free, writer = Executors.newSingleThreadExecutor(daemonThreads()), failure = new AtomicReference() }

    /// 最後に描いたコマを times 回ぶん送る。書き込みが失敗していれば、その例外を投げる。
    pub def push(times: Int32, stream: Stream): Stream \ IO =
        throwFailure(stream);
        let ready = if (List.isEmpty(stream#idle)) receiveOldest(stream) else stream;
        match ready#idle {
            case Nil          => bug!("FrameStream: 読み戻しの置き場が無い")
            case slot :: rest =>
                (slot#start)();
                { idle = rest, pending = List.append(ready#pending, (slot, times) :: Nil) | ready }
        }

    /// 残りを全部書いて流し先を閉じる。書き込みが失敗していれば、その例外を投げる。
    pub def close(stream: Stream): Unit \ IO =
        discard List.foldLeft((s, _) -> receiveOldest(s), stream, stream#pending);
        stream#writer.shutdown();
        discard stream#writer.awaitTermination(Int64.maxValue(), TimeUnit.NANOSECONDS);
        throwFailure(stream);
        stream#outs |> List.forEach(out -> out.close())

    /// 途中で止める（描く仕事が例外で抜けた時）。流し先は閉じない。
    // WhyNot: 書き込みの終わりを待たない — ffmpeg が読むのをやめていると、呼ぶ側が ffmpeg を止めるまで write が戻らない。
    pub def abort(stream: Stream): Unit \ IO =
        discard stream#writer.shutdownNow()

    def receiveOldest(stream: Stream): Stream \ IO = match stream#pending {
        case Nil                    => stream
        case (slot, times) :: later =>
            let buf = stream#free.take();
            (slot#finish)(buf);
            discard stream#writer.submit(new Callable[String] {
                def call(_this: Callable[String]): String \ IO = { writeFrame(stream#failure, stream#free, stream#outs, times, buf); "" }
            });
            { idle = slot :: stream#idle, pending = later | stream }
    }

    // WhyNot: 例外の後に入れ物を返さず抜けない — 描く側が free.take で待ち続け、ffmpeg が落ちた動画が終わらなくなる。
    def writeFrame(failure: AtomicReference[Throwable], free: ArrayBlockingQueue[ByteBuffer], outs: List[OutputStream], times: Int32, buf: ByteBuffer): Unit \ IO =
        try {
            if (Objects.isNull(failure.get()))
                List.range(0, times) |> List.forEach(_ -> writeOnce(outs, buf))
            else ()
        } catch {
            case e: Throwable => failure.set(e)
        };
        // WhyNot: put で返さない — abort の割り込みが立っていると、空きがあっても例外で抜ける。入れ物の数は列の容量と同じなので必ず入る。
        discard free.offer(buf)

    def writeOnce(outs: List[OutputStream], buf: ByteBuffer): Unit \ IO =
        outs |> List.forEach(out -> out.write(buf.array()))

    def throwFailure(stream: Stream): Unit \ IO =
        let e = stream#failure.get();
        if (Objects.isNull(e)) () else throw e

    // WhyNot: daemon でないスレッドにしない — 書き込みが戻らない時に、プロセスの終わりを止める。
    def daemonThreads(): ThreadFactory \ IO =
        new ThreadFactory {
            def newThread(_this: ThreadFactory, task: Runnable): Thread \ IO =
                let thread = new Thread(task, "video-frame-writer");
                thread.setDaemon(true);
                thread
        }
}
