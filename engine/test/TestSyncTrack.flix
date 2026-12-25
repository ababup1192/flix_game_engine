// SyncTrack（足並みをそろえる位相）の約束
mod TestSyncTrack {

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 1.0e-9

    /// 2 サイクル・歩ごとに長さが違い、右足の印から始まる歩き
    def walkSpec(): { duration = Float64, cycles = Int32, first = String, markers = List[(String, Float64)] } =
        { duration = 3.1, cycles = 2, first = "left", markers = ("right", 0.2) :: ("left", 0.9) :: ("right", 1.8) :: ("left", 2.3) :: Nil }

    /// 1 サイクルで、左足の印から始まる走り
    def sprintSpec(): { duration = Float64, cycles = Int32, first = String, markers = List[(String, Float64)] } =
        { duration = 0.7, cycles = 1, first = "left", markers = ("left", 0.1) :: ("right", 0.42) :: Nil }

    def orStop(r: Result[String, a]): a = match r {
        case Ok(v)  => v
        case Err(e) => bug!(e)
    }

    def walk(): SyncTrack.SyncTrack = orStop(SyncTrack.make(walkSpec()))

    def sprint(): SyncTrack.SyncTrack = orStop(SyncTrack.make(sprintSpec()))

    def both(): SyncTrack.SyncGroup = orStop(SyncTrack.group(walk() :: sprint() :: Nil))

    /// dt を count 回続けた位相
    def repeated(g: SyncTrack.SyncGroup, weights: List[Float64], dt: Float64, count: Int32, phase: Float64): Float64 =
        List.range(0, count) |> List.foldLeft((p, _) -> SyncTrack.advance(g, weights, dt, p), phase)

    def startAt(t: SyncTrack.SyncTrack, phase: Float64): Float64 = fst(SyncTrack.timeSpanAt(t, phase, phase))

    /// 位相の整数は first の印の所。右足から始まるクリップでも左足にそろう
    @Test
    def testWholePhaseSitsOnTheFirstMarker(): Unit \ Assert =
        Assert.assertTrue(near(startAt(walk(), 0.0), 0.9) and near(startAt(walk(), 1.0), 2.3) and near(startAt(walk(), 2.0), 0.9)
            and near(startAt(sprint(), 0.0), 0.1) and near(startAt(sprint(), 1.0), 0.1) and near(startAt(sprint(), 5.0), 0.1))

    /// サイクルの途中の印もそろう（ループの終わりをまたぐ右足も）
    @Test
    def testHalfPhaseSitsOnTheOtherFoot(): Unit \ Assert =
        Assert.assertTrue(near(startAt(walk(), 0.5), 1.8) and near(startAt(walk(), 1.5), 0.2) and near(startAt(sprint(), 0.5), 0.42))

    /// 1 本だけの重みなら、印の間がまちまちでも元の速さで進む
    @Test
    def testAloneAdvancesByDt(): Unit \ Assert =
        let g = orStop(SyncTrack.group(walk() :: Nil));
        let spanOf = (phase, dt) -> { let (t0, t1) = SyncTrack.timeSpanAt(walk(), phase, SyncTrack.advance(g, 1.0 :: Nil, dt, phase)); t1 - t0 };
        let cases = (0.0, 0.016) :: (0.49, 0.016) :: (0.999, 0.05) :: (1.3, 0.75) :: (-0.7, 0.9) :: (12.2, 1.0) :: Nil;
        Assert.assertEq(expected = 0, cases |> List.count(match (phase, dt) -> not near(spanOf(phase, dt), dt)))

    /// 重みが 0 のクリップは速さに響かない
    @Test
    def testZeroWeightDoesNotCount(): Unit \ Assert =
        let alone = orStop(SyncTrack.group(walk() :: Nil));
        Assert.assertTrue(near(SyncTrack.advance(both(), 1.0 :: 0.0 :: Nil, 0.4, 0.3), SyncTrack.advance(alone, 1.0 :: Nil, 0.4, 0.3)))

    /// dt を分けても同じ位相になる
    @Test
    def testSplittingDtGivesTheSamePhase(): Unit \ Assert =
        Assert.assertTrue(near(repeated(both(), 0.4 :: 0.6 :: Nil, 1.0, 6, 0.3), repeated(both(), 0.4 :: 0.6 :: Nil, 1.0 / 60.0, 360, 0.3)))

    /// 混ぜた 1 サイクルの長さは、クリップの 1 サイクルの長さの平均（左 → 右 → 左 で 1.4 秒と 0.7 秒）
    @Test
    def testMixedCycleTakesTheAverageTime(): Unit \ Assert =
        Assert.assertTrue(near(repeated(both(), 0.5 :: 0.5 :: Nil, 0.525, 2, 0.0), 1.0))

    /// t0 はいつもクリップの中・t1 は折り返さない
    @Test
    def testSpanIsNotFolded(): Unit \ Assert =
        let (t0, t1) = SyncTrack.timeSpanAt(sprint(), 0.9, 4.0);
        Assert.assertTrue(near(t0, 0.024) and near(t1, 0.1 + 3.0 * 0.7))

    /// 位相を戻した時・有限でない位相は動かない
    @Test
    def testBackwardOrBrokenPhaseDoesNotMove(): Unit \ Assert =
        let still = (a, b) -> { let (t0, t1) = SyncTrack.timeSpanAt(walk(), a, b); t0 == t1 and Float64.isFinite(t0) };
        Assert.assertTrue(still(1.2, 0.4) and still(0.3, 0.3) and still(0.3, Float64.nan()) and still(Float64.nan(), -1.0))

    /// 壊れた dt・重み・位相でも、位相は有限のまま
    @Test
    def testBrokenInputsStayFinite(): Unit \ Assert =
        let g = both();
        let first = SyncTrack.advance(g, 1.0 :: 0.0 :: Nil, 0.1, 0.2);
        let infinite = 1.0 / 0.0;
        Assert.assertEq(expected = (true, true, true, true, true, true, true), (
            SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, Float64.nan(), 0.2) == 0.2,
            SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, -1.0, 0.2) == 0.2,
            near(SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, infinite, 0.2), SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, 1.0, 0.2)),
            near(SyncTrack.advance(g, 0.0 :: 0.0 :: Nil, 0.1, 0.2), first),
            near(SyncTrack.advance(g, 1.0 :: Float64.nan() :: Nil, 0.1, 0.2), first),
            near(SyncTrack.advance(g, 1.0 :: Nil, 0.1, 0.2), first),
            Float64.isFinite(SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, 0.1, Float64.nan()))))

    /// 大きすぎる位相は 0 と読み、和が無限大になる重みは最初のクリップで進める（終わらない再帰にならない）
    @Test
    def testHugeInputsReturn(): Unit \ Assert =
        let g = both();
        let from0 = SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, 0.1, 0.0);
        Assert.assertEq(expected = (true, true, true, true), (
            near(SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, 0.1, 1.0e16), from0),
            near(SyncTrack.advance(g, 0.5 :: 0.5 :: Nil, 0.1, -1.0e300), from0),
            near(SyncTrack.advance(g, 1.0e308 :: 1.0e308 :: Nil, 0.1, 0.2), SyncTrack.advance(g, 1.0 :: 0.0 :: Nil, 0.1, 0.2)),
            near(startAt(walk(), 1.0e300), 0.9)))

    /// 組より多い重みは捨てる
    @Test
    def testExtraWeightsAreIgnored(): Unit \ Assert =
        Assert.assertTrue(SyncTrack.advance(both(), 0.4 :: 0.6 :: 9.0 :: Nil, 0.1, 0.2) == SyncTrack.advance(both(), 0.4 :: 0.6 :: Nil, 0.1, 0.2))

    @Test
    def testPhaseOfAMarker(): Unit \ Assert =
        Assert.assertEq(expected = (Some(0.0), Some(0.5), None), (SyncTrack.phaseOf(walk(), "left"), SyncTrack.phaseOf(walk(), "right"), SyncTrack.phaseOf(walk(), "tail")))

    /// 印の並びが違う動きは組にしない
    @Test
    def testGroupRefusesDifferentOrders(): Unit \ Assert =
        let hop = orStop(SyncTrack.make({ markers = ("left", 0.1) :: Nil | sprintSpec() }));
        Assert.assertEq(expected = (false, false, true), (Result.isOk(SyncTrack.group(walk() :: hop :: Nil)), Result.isOk(SyncTrack.group(Nil)), Result.isOk(SyncTrack.group(sprint() :: walk() :: Nil))))

    /// make が断る物
    @Test
    def testMakeRefusesBrokenSpecs(): Unit \ Assert =
        let ok = sprintSpec();
        let cases =
            { duration = 0.0 | ok } :: { duration = Float64.nan() | ok } :: { cycles = 0 | ok } :: { first = "tail" | ok } :: { markers = Nil | ok } ::
            { markers = ("left", 0.1) :: ("right", 0.1) :: Nil | ok } :: { markers = ("left", 0.4) :: ("right", 0.1) :: Nil | ok } ::
            { markers = ("left", 0.1) :: ("right", 0.7) :: Nil | ok } :: { markers = ("left", -0.1) :: ("right", 0.4) :: Nil | ok } ::
            { markers = ("left", 0.0) :: ("right", 0.6999) :: Nil | ok } :: { markers = ("left", 0.1) :: ("right", 0.1005) :: Nil | ok } ::
            { markers = ("left", 0.1) :: ("left", 0.4) :: Nil | ok } :: { cycles = 2, markers = ("left", 0.1) :: ("right", 0.2) :: ("left", 0.3) :: Nil | ok } ::
            { cycles = 2, markers = ("left", 0.1) :: ("right", 0.2) :: ("right", 0.3) :: ("left", 0.4) :: Nil | ok } :: Nil;
        Assert.assertEq(expected = 0, cases |> List.count(c -> Result.isOk(SyncTrack.make(c))))
}
