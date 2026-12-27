mod TestPluginPresentationKit {
    use Plugin.PresentationKit
    @Test
    def holdForReply(): Unit \ Assert =
        let t = {progress=1.0, arrived=true, elapsed=2.0, hold=1.0, finish=3.0, locked=true};
        Assert.assertEq(expected = (Some((1.0, 0.0)), Some((0.5, 0.5))),
            (PresentationKit.zoom(x -> x, t), PresentationKit.zoom(x -> x, {locked=false | t})))

    def rows(): List[PresentationKit.CountUp] =
        {start = 30i64, goal = 90i64} :: {start = 0i64, goal = 50i64} :: Nil

    @Test
    def valuesRiseRowByRow(): Unit \ Assert =
        let at = t -> PresentationKit.countUpValues(rows(), 30.0, t);
        Assert.assertEq(expected = (50i64 :: 0i64 :: Nil, 90i64 :: 25i64 :: Nil, 90i64 :: 50i64 :: Nil),
            (at(10.0), at(45.0), at(99.0)))

    @Test
    def aBoundaryBelongsToTheFinishedRow(): Unit \ Assert =
        let at = t -> (PresentationKit.countUpRowAt(rows(), 0.1, t), PresentationKit.countUpValues(rows(), 0.1, t));
        Assert.assertEq(expected = ((0, 90i64 :: 0i64 :: Nil), (1, 90i64 :: 50i64 :: Nil)), (at(0.1), at(0.2)))

    @Test
    def noDurationIsAlreadyFinished(): Unit \ Assert =
        Assert.assertEq(expected = (90i64 :: 50i64 :: Nil, 0.0, 5.0),
            (PresentationKit.countUpValues(rows(), 0.0, 5.0), PresentationKit.countUpEnd(rows(), 0.0),
             PresentationKit.countUpSkip(0.0, 5.0)))

    @Test
    def skipGoesToTheNextBoundary(): Unit \ Assert =
        Assert.assertEq(expected = (30.0, 60.0, 60.0),
            (PresentationKit.countUpSkip(30.0, 0.0), PresentationKit.countUpSkip(30.0, 30.0), PresentationKit.countUpEnd(rows(), 30.0)))

    @Test
    def waitForFreshPress(): Unit \ Assert =
        Assert.assertEq(expected = (3, 3, 0), (PresentationKit.waitForConfirm(4, 3, true),
            PresentationKit.waitForConfirm(3, 3, false), PresentationKit.waitForConfirm(3, 3, true)))

    @Test
    def skippingReturnsEvenForExtremeValues(): Unit \ Assert =
        let inf = 1.0 / 0.0;
        Assert.assertEq(expected = (inf, true, 1.0, 2.0),
            (PresentationKit.countUpSkip(1.0, inf), PresentationKit.countUpSkip(1.0e-300, 1.0) >= 1.0,
             PresentationKit.countUpSkip(1.0, -3.0), PresentationKit.countUpSkip(1.0, 1.0)))
}
