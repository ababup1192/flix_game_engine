mod TestFrameStream {
    use Assert.assertEq
    import java.io.ByteArrayOutputStream
    import java.io.IOException
    import java.io.OutputStream
    import java.lang.Throwable
    import java.nio.ByteBuffer
    import java.util.concurrent.ConcurrentHashMap

    /// GPU の代わり。描いたコマ（1 バイト）を "screen" に置き、start で自分の名前へ写し、finish でそこから渡す。
    def fakeGpu(): (Int8 -> Unit \ IO, List[GlOffscreen.Readback]) \ IO =
        let memory: ConcurrentHashMap[String, String] = new ConcurrentHashMap();
        let paint = (color: Int8) -> discard memory.put("screen", Int8.toString(color));
        let readbackOf = (slot: String) -> {
            start = () -> discard memory.put(slot, memory.get("screen")),
            finish = (buf: ByteBuffer) -> {
                discard buf.clear();
                discard buf.put(Int8.fromString(memory.get(slot)) |> Option.getWithDefault(0i8))
            },
            destroy = () -> discard memory.remove(slot)
        };
        (paint, List.map(readbackOf, "a" :: "b" :: "c" :: Nil))

    /// frames = (色, 同じコマを書く回数) を順に描いて送った時に、流し先へ届いた色。
    def sentColors(frames: List[(Int8, Int32)]): List[Int8] \ IO =
        let (paint, slots) = fakeGpu();
        let out = new ByteArrayOutputStream();
        let stream = FrameStream.open(slots, 1, checked_cast(out) :: Nil);
        FrameStream.close(List.foldLeft((s, frame) -> { paint(fst(frame)); FrameStream.push(snd(frame), s) }, stream, frames));
        let bytes = ByteBuffer.wrap(out.toByteArray());
        List.range(0, bytes.capacity()) |> List.map(i -> bytes.get(i))

    /// 置き場より多いコマも、描いた順に 1 枚も落とさず届く。
    @Test
    def testFramesArriveInOrder(): Unit \ {Assert, IO} =
        assertEq(expected = 1i8 :: 2i8 :: 3i8 :: 4i8 :: 5i8 :: 6i8 :: 7i8 :: 8i8 :: Nil,
            sentColors(List.range(1, 9) |> List.map(i -> (Int32.clampToInt8(min = 0i8, max = 100i8, i), 1))))

    /// 止め絵は 1 回だけ描いて、重ねる枚数ぶん届く。
    @Test
    def testStillFrameIsRepeated(): Unit \ {Assert, IO} =
        assertEq(expected = 1i8 :: 2i8 :: 2i8 :: 2i8 :: 3i8 :: Nil, sentColors((1i8, 1) :: (2i8, 3) :: (3i8, 1) :: Nil))

    @Test
    def testNoFramesWritesNothing(): Unit \ {Assert, IO} =
        assertEq(expected = Nil, sentColors(Nil))

    /// 流し先が 2 つある時は、片方だけ落ちても同じように止まる。
    @Test
    def testOneBrokenSinkOfTwoStopsTheStream(): Unit \ {Assert, IO} =
        assertEq(expected = "Broken pipe", endingOf(checked_cast(new ByteArrayOutputStream()) :: brokenSink() :: Nil))

    /// ffmpeg が途中で落ちた時は、描く側が待ち続けずに書き込みの例外で終わる。
    @Test
    def testBrokenSinkStopsTheStream(): Unit \ {Assert, IO} =
        assertEq(expected = "Broken pipe", endingOf(brokenSink() :: Nil))

    def brokenSink(): OutputStream \ IO = new OutputStream {
        def write(_this: OutputStream, _b: Int32): Unit \ IO = throw new IOException("Broken pipe")
    }

    /// 50 コマ送った終わり方（無事なら ok・例外ならその文）。
    def endingOf(outs: List[OutputStream]): String \ IO =
        let (paint, slots) = fakeGpu();
        let stream = FrameStream.open(slots, 1, outs);
        try {
            FrameStream.close(List.foldLeft((s, _) -> { paint(1i8); FrameStream.push(1, s) }, stream, List.range(0, 50)));
            "ok"
        } catch {
            case e: Throwable => e.getMessage()
        }
}
