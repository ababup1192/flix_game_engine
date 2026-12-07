// TestUiScroll — 末尾基準スクロール（px）の勘定を具体値で固定する: 上限 clamp・両端で止まる・
// 表示範囲の先頭・「まだある」印の出し分け。単位は呼び側が決めるのでテストは行数のつもり。
mod TestUiScroll {

    /// 内容 30 行（行高 11px = 330px）を 18 行（198px）のビューポートで見る（バックログの典型）。
    def sizePx(): { contentPx = Float64, viewportPx = Float64 } =
        { contentPx = 330.0, viewportPx = 198.0 }

    @Test
    def testMaxOffsetIsOverflow(): Unit \ Assert =
        // 遡れる上限 = はみ出したぶん（12 行 = 132px）。収まっているなら 0。
        Assert.assertEq(expected = (132.0, 0.0),
            (UiScroll.maxOffsetPx(sizePx()),
             UiScroll.maxOffsetPx({ contentPx = 55.0, viewportPx = 198.0 })))

    @Test
    def testTopFollowsOffset(): Unit \ Assert =
        // offset 0 = 末尾張り付き（先頭は content - viewport）。遡るほど先頭が上がる。
        Assert.assertEq(expected = (132.0, 99.0, 0.0),
            (UiScroll.topPx(sizePx(), 0.0), UiScroll.topPx(sizePx(), 33.0), UiScroll.topPx(sizePx(), 132.0)))

    @Test
    def testMoreMarkersAtEnds(): Unit \ Assert =
        // 末尾では上にだけ、途中では両方、一番上では下にだけ「まだある」。
        Assert.assertEq(
            expected = ((true, false), (true, true), (false, true)),
            ((UiScroll.moreAbovePx(sizePx(), 0.0), UiScroll.moreBelowPx(sizePx(), 0.0)),
             (UiScroll.moreAbovePx(sizePx(), 33.0), UiScroll.moreBelowPx(sizePx(), 33.0)),
             (UiScroll.moreAbovePx(sizePx(), 132.0), UiScroll.moreBelowPx(sizePx(), 132.0))))

    @Test
    def testFittingContentNeverScrolls(): Unit \ Assert =
        // ビューポートに収まる内容はどう操作しても 0 のままで、印も出ない。
        let fits = { contentPx = 55.0, viewportPx = 198.0 };
        Assert.assertEq(
            expected = (0.0, false, false),
            (UiScroll.scrollByPx(77.0, fits, 0.0), UiScroll.moreAbovePx(fits, 0.0), UiScroll.moreBelowPx(fits, 0.0)))

    @Test
    def testStaleOffsetShowsNoPhantomMarker(): Unit \ Assert =
        // 内容が縮んで古い offset が上限を超えていても、全部見えているなら ▼ を出さない
        // (top も 0 に張り付く)。offset を World に持つ呼び側で起きる形。
        let shrunk = { contentPx = 33.0, viewportPx = 198.0 };
        Assert.assertEq(
            expected = (0.0, false),
            (UiScroll.topPx(shrunk, 55.0), UiScroll.moreBelowPx(shrunk, 55.0)))

    // ========================================================================
    // スクロール位置・描画計画・行の格子（上と同じ 330px を 198px で見る）
    // ========================================================================

    @Test
    def testPxScrollClampsAndStops(): Unit \ Assert =
        // 上限 132px(= 12 行ぶん)で止まり、大きく戻しても 0 で止まる。NaN は位置を汚さない。
        let atTop = UiScroll.scrollByPx(9999.0, sizePx(), 0.0);
        Assert.assertEq(
            expected = (132.0, 0.0, 5.0),
            (atTop,
             UiScroll.scrollByPx(-9999.0, sizePx(), atTop),
             UiScroll.scrollByPx(Float64.nan(), sizePx(), 5.0)))

    @Test
    def testVisibleRowsOnGrid(): Unit \ Assert =
        // 格子上(offset 0 = 末尾)ではずれ無し・ちょうど 18 行。first は 12 行目から。
        let w = UiScroll.visibleRows(11.0, sizePx(), 0.0);
        Assert.assertEq(expected = (12, 0.0, 18), (w#first, w#shift, w#count))

    @Test
    def testVisibleRowsMidRow(): Unit \ Assert =
        // 行の途中(5px 遡り)では: top = 127px → 行 11 から、6px 上へずらして 19 行描く
        // (部分行が上下に 1 行ずつ増えるぶん)。
        let w = UiScroll.visibleRows(11.0, sizePx(), 5.0);
        Assert.assertEq(expected = (11, 6.0, 19), (w#first, w#shift, w#count))

    @Test
    def testStepRowSnapsToGrid(): Unit \ Assert =
        // 途中位置(5px)から: 遡る 1 行はまず次の境界(11px)へ、戻る 1 行は手前の境界(0px)へ。
        // 格子上からは丸ごと 1 行(11px)動く。
        Assert.assertEq(
            expected = (11.0, 0.0, 22.0),
            (UiScroll.stepRow(11.0, 1, sizePx(), 5.0),
             UiScroll.stepRow(11.0, -1, sizePx(), 5.0),
             UiScroll.stepRow(11.0, 1, sizePx(), 11.0)))
}
