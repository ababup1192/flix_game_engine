// TestFlowCut — flow の区間（in_ / out_・倍速 @N）の切り出しを、整数のフレームの列で固定する（画面なし・音なし）。
mod TestFlowCut {

    /// 区間を (始まり, 終わり, 倍速, 番号) で書く（record は Eq・ToString を持たない）。
    def seg(startAt: Int32, endAt: Int32, speed: Int32, number: Int32): Flow.Cut.Segment = { startAt = startAt, endAt = endAt, speed = speed, number = number }

    def tupled(segments: List[Flow.Cut.Segment]): List[(Int32, Int32, Int32, Int32)] =
        segments |> List.map(s -> (s#startAt, s#endAt, s#speed, s#number))

    def segmentsOf(marks: Map[String, Int32]): Result[String, List[(Int32, Int32, Int32, Int32)]] =
        Flow.Cut.segmentsOf(marks, 1000) |> Result.map(plan -> tupled(plan#segments))

    def clipOf(env: Map[String, String]): Option[(String, Int32)] =
        Flow.Cut.clipOf(env) |> Option.map(c -> (c#path, c#fps))

    def whyOf(marks: Map[String, Int32]): String = match Flow.Cut.segmentsOf(marks, 1000) {
        case Err(why) => why
        case Ok(_)    => "（読めた）"
    }

    // ════════════════════════════════════════════════════════════════════
    // FLOW_CLIP
    // ════════════════════════════════════════════════════════════════════

    /// FLOW_CLIP が無ければ今まで通りのテープ。
    @Test
    def testClipOfWithoutEnvIsNone(): Unit \ Assert =
        Assert.assertEq(expected = None, clipOf(Map#{"FLOW" => "e2e/a.flow"}))

    /// 空の FLOW_CLIP も無いのと同じ。
    @Test
    def testClipOfEmptyPathIsNone(): Unit \ Assert =
        Assert.assertEq(expected = None, clipOf(Map#{"FLOW_CLIP" => ""}))

    /// FLOW_FPS が無ければ 30。
    @Test
    def testClipOfDefaultsTo30Fps(): Unit \ Assert =
        Assert.assertEq(expected = Some(("a.mp4", 30)), clipOf(Map#{"FLOW_CLIP" => "a.mp4"}))

    /// FLOW_FPS が 1 以上の整数ならそれ。
    @Test
    def testClipOfReadsFps(): Unit \ Assert =
        Assert.assertEq(expected = Some(("a.mp4", 60)), clipOf(Map#{"FLOW_CLIP" => "a.mp4", "FLOW_FPS" => "60"}))

    /// FLOW_FPS が 0 や文字なら 30 に戻す。
    @Test
    def testClipOfIgnoresBadFps(): Unit \ Assert =
        Assert.assertEq(expected = (Some(("a.mp4", 30)), Some(("a.mp4", 30))),
            (clipOf(Map#{"FLOW_CLIP" => "a.mp4", "FLOW_FPS" => "0"}), clipOf(Map#{"FLOW_CLIP" => "a.mp4", "FLOW_FPS" => "x"})))

    // ════════════════════════════════════════════════════════════════════
    // 区間の読み
    // ════════════════════════════════════════════════════════════════════

    /// in_ と out_ の組が 1 つの区間になる。
    @Test
    def testPairMakesOneSegment(): Unit \ Assert =
        Assert.assertEq(expected = Ok((10, 70, 1, 0) :: Nil), segmentsOf(Map#{"in_a" => 10, "out_a" => 70}))

    /// 区間は始まりのフレームの順に並び、番号を振る。
    @Test
    def testSegmentsAreOrderedByStart(): Unit \ Assert =
        Assert.assertEq(expected = Ok((10, 20, 1, 0) :: (30, 40, 1, 1) :: Nil),
            segmentsOf(Map#{"in_b" => 30, "out_b" => 40, "in_a" => 10, "out_a" => 20}))

    /// in_a@4 は 4 倍速の区間で、out_a と組になる。
    @Test
    def testSpeedMarkPairsWithPlainOut(): Unit \ Assert =
        Assert.assertEq(expected = Ok((10, 70, 4, 0) :: Nil), segmentsOf(Map#{"in_a@4" => 10, "out_a" => 70}))

    /// out_ 側に @ は書けない。
    @Test
    def testSpeedOnOutIsErr(): Unit \ Assert =
        Assert.assertTrue(String.contains(substr = "@", whyOf(Map#{"in_a" => 10, "out_a@4" => 70})))

    /// @1・@x・@ だけの倍速は読めない。
    @Test
    def testBadSpeedIsErr(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, true),
            (String.contains(substr = "2 以上", whyOf(Map#{"in_a@1" => 10, "out_a" => 70})),
             String.contains(substr = "2 以上", whyOf(Map#{"in_a@x" => 10, "out_a" => 70})),
             String.contains(substr = "2 以上", whyOf(Map#{"in_a@" => 10, "out_a" => 70}))))

    /// 片割れの in_ だけの flow は読めない。
    @Test
    def testLonelyInIsErr(): Unit \ Assert =
        Assert.assertEq(expected = "対の無い印 in_a", whyOf(Map#{"in_a" => 10}))

    /// 片割れの out_ だけの flow は読めない。
    @Test
    def testLonelyOutIsErr(): Unit \ Assert =
        Assert.assertEq(expected = "対の無い印 out_a", whyOf(Map#{"out_a" => 10}))

    /// out が in より前の組は読めない。
    @Test
    def testOutBeforeInIsErr(): Unit \ Assert =
        Assert.assertEq(expected = "終わりが始まりより前の組がある", whyOf(Map#{"in_a" => 70, "out_a" => 10}))

    /// 組が 0 なら全体を 1 区間にし、whole を立てる。
    @Test
    def testNoPairsIsWhole(): Unit \ Assert =
        Assert.assertEq(expected = Ok(((0, 1000, 1, 0) :: Nil, true)),
            Flow.Cut.segmentsOf(Map.empty(), 1000) |> Result.map(plan -> (tupled(plan#segments), plan#whole)))

    /// mark title のような場面名だけの flow も全体 1 区間。
    @Test
    def testSceneNamesDoNotCountAsPairs(): Unit \ Assert =
        Assert.assertEq(expected = Ok((0, 1000, 1, 0) :: Nil), segmentsOf(Map#{"title" => 0, "plaza" => 300}))

    // ════════════════════════════════════════════════════════════════════
    // 切り出し
    // ════════════════════════════════════════════════════════════════════

    def frames(): List[Int32] = List.range(0, 240)

    /// 等倍の区間のコマ数: 120 フレームを stride 2 で 60 コマ。
    @Test
    def testNormalSegmentPaintsEveryStride(): Unit \ Assert =
        Assert.assertEq(expected = 60, List.length(Flow.Cut.cutOf(frames(), seg(0, 120, 1, 0) :: Nil, 2)#painted))

    /// 倍速の区間のコマ数: 120 フレームを stride 2 × 4 で 15 コマ。
    @Test
    def testFastSegmentPaintsOneInStrideTimesSpeed(): Unit \ Assert =
        Assert.assertEq(expected = 15, List.length(Flow.Cut.cutOf(frames(), seg(0, 120, 4, 0) :: Nil, 2)#painted))

    /// played は倍速でも間引かない（音を混ぜる元の長さを保つ）。
    @Test
    def testPlayedKeepsEveryFrame(): Unit \ Assert =
        Assert.assertEq(expected = 120, List.length(Flow.Cut.cutOf(frames(), seg(0, 120, 4, 0) :: Nil, 2)#played))

    /// 区間は始まりの順につなぎ、区間の外のフレームは入らない。
    @Test
    def testPlayedJoinsSegmentsOnly(): Unit \ Assert =
        Assert.assertEq(expected = 10 :: 11 :: 50 :: 51 :: Nil, Flow.Cut.cutOf(frames(), seg(10, 12, 1, 0) :: seg(50, 52, 1, 1) :: Nil, 1)#played)

    /// 倍速の区間は 4 個ごとに 1 つだけ聞く並びに入り、聞こえない。等倍は全部聞こえる。区間の番号が付く。
    @Test
    def testHeardMarksFastSegmentsInaudible(): Unit \ Assert =
        Assert.assertEq(expected = (0, true, 0) :: (1, true, 0) :: (10, false, 1) :: (14, false, 1) :: Nil,
            Flow.Cut.cutOf(frames(), seg(0, 2, 1, 0) :: seg(10, 18, 4, 1) :: Nil, 1)#heard)

    /// 区間の番号が変わる所・聞こえる／聞こえないが変わる所がつなぎ目。
    @Test
    def testBoundariesAreWhereSegmentOrAudibilityChanges(): Unit \ Assert =
        Assert.assertEq(expected = 2 :: 4 :: Nil,
            Flow.Cut.boundariesOf((0, true, 0) :: (1, true, 0) :: (10, false, 1) :: (14, false, 1) :: (20, true, 2) :: Nil))

    /// 同じ区間の中ならつなぎ目は無い。
    @Test
    def testBoundariesEmptyInsideOneSegment(): Unit \ Assert =
        Assert.assertEq(expected = Nil, Flow.Cut.boundariesOf((0, true, 0) :: (1, true, 0) :: Nil))

    /// フェードはつなぎ目の標本で 0、width 離れた所で 1（表に無い）。
    @Test
    def testFadeIsZeroAtBoundaryAndOneAtWidth(): Unit \ Assert =
        let gains = Flow.Cut.fadeGainsOf(100 :: Nil, 10);
        Assert.assertEq(expected = (0.0, None), (Map.getWithDefault(100, -1.0, gains), Map.get(110, gains)))

    /// 0 より前の標本は表に入れない。
    @Test
    def testFadeSkipsNegativePositions(): Unit \ Assert =
        Assert.assertEq(expected = None, Map.get(-3, Flow.Cut.fadeGainsOf(2 :: Nil, 10)))

    /// 描くコマの間隔: 60 fps を 30 fps に間引くなら 2。
    @Test
    def testStrideOfSixtyToThirty(): Unit \ Assert =
        Assert.assertEq(expected = 2, Flow.Cut.strideOf(60.0, 30))
}
