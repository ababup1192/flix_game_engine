// TestMultiMesh2d — 群れの作り方: 中心の境界と大きさの最大を作る時に出し、足りない列は読む側が既定で埋める。
mod TestMultiMesh2d {

    def rectTuple(r: Rect2.Rect2): (Float64, Float64, Float64, Float64) =
        (r#position#x, r#position#y, r#size#x, r#size#y)

    /// 中心の境界は x・y の最小と最大を囲む。
    @Test
    def testBuildBoundsEnclosesEveryCenter(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, -4.0, 6.0}, Vector#{2.0, 8.0, -6.0});
        Assert.assertEq(expected = Some((-4.0, -6.0, 14.0, 14.0)),
                        Option.map(rectTuple, MultiMesh2d.fieldsOf(mm)#positionBounds))

    /// 0 匹の群れは境界を持たない。
    @Test
    def testEmptyGroupHasNoBounds(): Unit \ Assert =
        Assert.assertEq(expected = None,
                        Option.map(rectTuple, MultiMesh2d.fieldsOf(MultiMesh2d.build("fish", None, Vector.empty(), Vector.empty()))#positionBounds))

    /// 大きさの最大は絶対値で見る。
    @Test
    def testMaxScaleIsTheLargestMagnitude(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{0.0, 0.0}, Vector#{0.0, 0.0}) |> MultiMesh2d.withScales(Vector#{-3.0, 2.0});
        Assert.assertEq(expected = 3.0, MultiMesh2d.fieldsOf(mm)#maxScale)

    /// 大きさの列が短ければ、足りない匹の 1.0 も最大の候補に入る。
    @Test
    def testMaxScaleCountsTheDefaultForMissingMembers(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{0.0, 0.0}, Vector#{0.0, 0.0}) |> MultiMesh2d.withScales(Vector#{0.5});
        Assert.assertEq(expected = 1.0, MultiMesh2d.fieldsOf(mm)#maxScale)

    /// 1 匹ごとの色は 3 つずつ平らに並ぶ。
    @Test
    def testColorsAreFlatTriples(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{0.0, 0.0}, Vector#{0.0, 0.0})
            |> MultiMesh2d.withColors(i -> Color.rgb(Int32.toFloat64(i), 0.5, 0.25));
        Assert.assertEq(expected = Some(Vector#{0.0, 0.5, 0.25, 1.0, 0.5, 0.25}), MultiMesh2d.fieldsOf(mm)#colors)
}
