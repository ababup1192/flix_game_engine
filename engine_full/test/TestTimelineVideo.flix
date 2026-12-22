mod TestTimelineVideo {
    use Assert.assertEq

    def describe(line: String): String = match TimelineVideo.jobOf(line) {
        case TimelineVideo.Job.Segment(s) => "segment ${s#id} ${s#start} ${s#stop} ${s#fps} ${s#samples} ${String.intercalate("|", s#encoder)}"
        case TimelineVideo.Job.Still(s)   => "still ${s#id} ${s#time} ${s#path}"
        case TimelineVideo.Job.Quit       => "quit"
        case TimelineVideo.Job.Unknown(_) => "unknown"
    }

    @Test
    def testSegmentLineCarriesTheEncoder(): Unit \ Assert =
        assertEq(expected = "segment 3 144 288 24 4 ffmpeg|-i|-|a b.mp4", describe("segment\t3\t144\t288\t24\t4\tffmpeg\t-i\t-\ta b.mp4"))

    @Test
    def testEmptyRangeIsNotAJob(): Unit \ Assert =
        assertEq(expected = "unknown", describe("segment\t3\t10\t10\t24\t1\tffmpeg"))

    @Test
    def testStillLine(): Unit \ Assert =
        assertEq(expected = "still 0 4.5 debug/at/pv_04500.png", describe("still\t0\t4.5\tdebug/at/pv_04500.png"))

    @Test
    def testSingleSampleSitsOnTheFrame(): Unit \ Assert =
        assertEq(expected = (2.0, 0.0, 0.0) :: Nil, TimelineVideo.samplesAt(48, { fps = 24, samples = 1 }, (960, 540)) |> List.map(s -> (s#time, s#offset#x, s#offset#y)))

    /// シャッターはコマの半分だけ開くので、最後の 1 枚もコマの前半に収まる。
    @Test
    def testShutterClosesAtHalfFrame(): Unit \ Assert =
        assertEq(expected = List.repeat(8, true), TimelineVideo.samplesAt(0, { fps = 24, samples = 8 }, (960, 540)) |> List.map(s -> s#time < 0.5 / 24.0))

    /// 重ねた絵が片側へ寄らない。
    @Test
    def testFourOffsetsAreCentered(): Unit \ Assert =
        assertEq(expected = (0.0, 0.0), TimelineVideo.samplesAt(0, { fps = 24, samples = 4 }, (1, 1)) |> List.foldLeft((acc, s) -> (fst(acc) + s#offset#x, snd(acc) + s#offset#y), (0.0, 0.0)))
}
