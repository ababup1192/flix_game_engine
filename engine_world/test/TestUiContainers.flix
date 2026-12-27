// 並べ方の段（折り返し・子 1 つの寄せ・縦横比・重なる並び・transform・面の中の余り）。期待値は設計の文から手で計算した値。
// lint-view: 対象外 — 並びと重なりを数字で固定するための目印。画面に出す絵ではない。

mod TestUiContainers {

    use Ui.{Node, Key, Size, Align, Gap, Justify, Role, Track, Surface}
    use TestUiKit.{box, flat}
    use UiCheck.UiIssue
    use Ui.Internal.Arrange
    use Ui.Internal.Press
    use Ui.Internal.Reuse

    def config(w: Float64, h: Float64): Ui.Config = TestUiKit.configOf(flat(), w, h)

    def rects(w: Float64, h: Float64, root: Node[String], keys: List[String]): List[String] =
        let state = TestUiKit.stepped(config(w, h), root);
        keys |> List.map(k -> match Ui.rectOf(Key.Name(k), state) {
            case Some(r) => "${k} ${TestUiKit.text(r)}"
            case None => "${k} 無し"
        })

    def issues(w: Float64, h: Float64, root: Node[String]): List[UiIssue] = UiCheck.issuesOf(config(w, h), root)

    def at(k: String, x: Float64, y: Float64, w: Float64, h: Float64): String =
        "${k} ${TestUiKit.text(TestUiKit.rect(x, y, w, h))}"

    def start(n: Node[msg]): Node[msg] = Ui.align(Align.Start, n)

    def named(k: String, n: Node[msg]): Node[msg] = Ui.key(Key.Name(k), n)

    // ---- 折り返し ----

    def three(): List[Node[String]] = box("a", 150.0, 20.0) :: box("b", 150.0, 30.0) :: box("c", 150.0, 10.0) :: Nil

    @Test
    def testWrapRowSendsWhatDoesNotFitToTheNextLine(): Unit \ Assert =
        Assert.assertEq(expected = at("a", 0.0, 0.0, 150.0, 20.0) :: at("b", 150.0, 0.0, 150.0, 30.0) :: at("c", 0.0, 30.0, 150.0, 10.0) :: Nil,
            rects(400.0, 300.0, Ui.wrapRow(three()) |> start, "a" :: "b" :: "c" :: Nil))

    @Test
    def testWrapRowLineGapDefaultsToTheGap(): Unit \ Assert =
        Assert.assertEq(expected = at("b", 160.0, 0.0, 150.0, 30.0) :: at("c", 0.0, 40.0, 150.0, 10.0) :: Nil,
            rects(400.0, 300.0, Ui.wrapRow(three()) |> start |> Ui.gap(Gap.Px(10.0)), "b" :: "c" :: Nil))

    @Test
    def testLineGapSetsTheSpaceBetweenLines(): Unit \ Assert =
        Assert.assertEq(expected = at("c", 0.0, 34.0, 150.0, 10.0) :: Nil,
            rects(400.0, 300.0, Ui.wrapRow(three()) |> start |> Ui.gap(Gap.Px(10.0)) |> Ui.lineGap(Gap.Px(4.0)), "c" :: Nil))

    @Test
    def testWrapRowCentersEveryLine(): Unit \ Assert =
        Assert.assertEq(expected = at("a", 50.0, 0.0, 150.0, 20.0) :: at("c", 125.0, 30.0, 150.0, 10.0) :: Nil,
            rects(400.0, 300.0, Ui.wrapRow(three()) |> start |> Ui.justify(Justify.Center), "a" :: "c" :: Nil))

    @Test
    def testWrapRowKeepsTheLastSpaceBetweenLineAtTheStart(): Unit \ Assert =
        let root = Ui.wrapRow(List.map(k -> box(k, 150.0, 10.0), "a" :: "b" :: "c" :: "d" :: Nil)) |> start
            |> Ui.justify(Justify.SpaceBetween);
        Assert.assertEq(expected = at("b", 250.0, 0.0, 150.0, 10.0) :: at("c", 0.0, 10.0, 150.0, 10.0) :: at("d", 150.0, 10.0, 150.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "b" :: "c" :: "d" :: Nil))

    @Test
    def testWrapRowTakesTheHeightOfItsLines(): Unit \ Assert =
        let root = Ui.column(named("r", Ui.wrapRow(three()) |> start) :: box("z", 10.0, 10.0) :: Nil) |> start;
        Assert.assertEq(expected = at("r", 0.0, 0.0, 400.0, 40.0) :: at("z", 0.0, 40.0, 10.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "r" :: "z" :: Nil))

    @Test
    def testWrapRowWantsOneLineWhenThereIsRoom(): Unit \ Assert =
        let root = Ui.column(named("r", Ui.wrapRow(three()) |> start) :: Nil) |> start;
        Assert.assertEq(expected = at("r", 0.0, 0.0, 450.0, 30.0) :: Nil, rects(600.0, 300.0, root, "r" :: Nil))

    @Test
    def testWrapRowShrinksAChildWiderThanTheLine(): Unit \ Assert =
        let root = Ui.wrapRow(box("w", 500.0, 10.0) :: Nil) |> start;
        Assert.assertEq(expected = (at("w", 0.0, 0.0, 400.0, 10.0) :: Nil, Nil),
            (rects(400.0, 300.0, root, "w" :: Nil), issues(400.0, 300.0, root)))

    @Test
    def testWrapRowSharesGrowWithinItsLine(): Unit \ Assert =
        let root = Ui.wrapRow(box("a", 150.0, 10.0) :: Ui.width(Size.Grow(1.0), box("g", 0.0, 10.0)) :: box("c", 300.0, 10.0) :: Nil) |> start;
        Assert.assertEq(expected = at("g", 150.0, 0.0, 250.0, 10.0) :: at("c", 0.0, 10.0, 300.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "g" :: "c" :: Nil))

    // ---- 子 1 つの寄せ ----

    @Test
    def testAlignSelfMovesOneChildOfAColumn(): Unit \ Assert =
        let root = Ui.column((box("a", 30.0, 10.0) |> Ui.alignSelf(Align.End)) :: box("b", 30.0, 10.0) :: Nil);
        Assert.assertEq(expected = at("a", 370.0, 0.0, 30.0, 10.0) :: at("b", 0.0, 10.0, 400.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "a" :: "b" :: Nil))

    @Test
    def testAlignSelfStretchFillsTheCrossAxis(): Unit \ Assert =
        let root = Ui.column((box("a", 30.0, 10.0) |> Ui.alignSelf(Align.Stretch)) :: Nil) |> start;
        Assert.assertEq(expected = at("a", 0.0, 0.0, 400.0, 10.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    @Test
    def testAlignSelfMovesOneChildOfARow(): Unit \ Assert =
        let row = Ui.row((box("a", 30.0, 10.0) |> Ui.alignSelf(Align.End)) :: box("b", 30.0, 40.0) :: Nil) |> start;
        Assert.assertEq(expected = at("a", 0.0, 30.0, 30.0, 10.0) :: at("b", 30.0, 0.0, 30.0, 40.0) :: Nil,
            rects(400.0, 300.0, Ui.column(row :: Nil) |> start, "a" :: "b" :: Nil))

    @Test
    def testAlignSelfLeavesTheBaselineGroup(): Unit \ Assert =
        let row = Ui.row(named("s", Ui.text(Role.Body, "あ"))
            :: named("l", Ui.text(Role.Heading, "い") |> Ui.alignSelf(Align.Start)) :: Nil);
        Assert.assertEq(expected = at("s", 0.0, 10.0, 20.0, 20.0) :: at("l", 20.0, 0.0, 40.0, 40.0) :: Nil,
            rects(400.0, 300.0, Ui.column(row :: Nil) |> start, "s" :: "l" :: Nil))

    @Test
    def testAnchorInARowIsReported(): Unit \ Assert =
        let root = Ui.row((box("a", 30.0, 10.0) |> Ui.anchor(Align.End, Align.End)) :: Nil);
        Assert.assertEq(expected = UiIssue.IgnoredPlacement(Key.Name("a")) :: Nil, issues(400.0, 300.0, root))

    @Test
    def testAlignSelfInAStackIsReported(): Unit \ Assert =
        let root = Ui.stack((box("a", 30.0, 10.0) |> Ui.alignSelf(Align.End)) :: Nil);
        Assert.assertEq(expected = UiIssue.IgnoredPlacement(Key.Name("a")) :: Nil, issues(400.0, 300.0, root))

    @Test
    def testAnchorStretchFillsAStack(): Unit \ Assert =
        let root = Ui.stack((box("a", 30.0, 10.0) |> Ui.anchor(Align.Stretch, Align.End)) :: Nil);
        Assert.assertEq(expected = at("a", 0.0, 290.0, 400.0, 10.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    @Test
    def testAnchorPlacesAChildInItsGridCell(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(2), (box("a", 30.0, 10.0) |> Ui.anchor(Align.End, Align.Center)) :: box("b", 30.0, 40.0) :: Nil);
        Assert.assertEq(expected = at("a", 170.0, 15.0, 30.0, 10.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    // ---- 縦横比 ----

    def ratio(k: String, r: Float64): Node[String] = box(k, 10.0, 10.0) |> Ui.aspectRatio(r)

    @Test
    def testAspectRatioTakesTheHeightFromAFixedWidth(): Unit \ Assert =
        let root = Ui.column(Ui.width(Size.Px(100.0), ratio("a", 2.0)) :: box("z", 10.0, 10.0) :: Nil) |> start;
        Assert.assertEq(expected = at("a", 0.0, 0.0, 100.0, 50.0) :: at("z", 0.0, 50.0, 10.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "a" :: "z" :: Nil))

    @Test
    def testAspectRatioTakesTheHeightFromAStretchedWidth(): Unit \ Assert =
        let root = Ui.column(ratio("a", 4.0) :: box("z", 10.0, 10.0) :: Nil);
        Assert.assertEq(expected = at("a", 0.0, 0.0, 400.0, 100.0) :: at("z", 0.0, 100.0, 400.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "a" :: "z" :: Nil))

    @Test
    def testAspectRatioTakesTheHeightFromAGrownWidth(): Unit \ Assert =
        let root = Ui.row(Ui.width(Size.Grow(1.0), ratio("a", 2.0)) :: box("b", 100.0, 10.0) :: Nil) |> start;
        Assert.assertEq(expected = at("a", 0.0, 0.0, 300.0, 150.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    @Test
    def testAspectRatioTakesTheWidthFromAFixedHeight(): Unit \ Assert =
        let row = Ui.row(Ui.height(Size.Px(60.0), ratio("a", 2.0)) :: box("b", 10.0, 10.0) :: Nil) |> start;
        let column = Ui.column(Ui.height(Size.Px(60.0), ratio("c", 2.0)) :: Nil);
        Assert.assertEq(expected = (at("a", 0.0, 0.0, 120.0, 60.0) :: at("b", 120.0, 0.0, 10.0, 10.0) :: Nil, at("c", 0.0, 0.0, 120.0, 60.0) :: Nil),
            (rects(400.0, 300.0, row, "a" :: "b" :: Nil), rects(400.0, 300.0, column, "c" :: Nil)))

    @Test
    def testAspectRatioFitsInsideAGridCell(): Unit \ Assert =
        let cell = x -> Ui.grid(Ui.equal(1), x :: Nil) |> Ui.rows(Track.Px(100.0) :: Nil);
        Assert.assertEq(expected = (at("a", 150.0, 0.0, 100.0, 100.0) :: Nil, at("a", 0.0, 0.0, 100.0, 100.0) :: Nil),
            (rects(400.0, 300.0, cell(ratio("a", 1.0)), "a" :: Nil),
             rects(400.0, 300.0, cell(ratio("a", 1.0) |> Ui.anchor(Align.Start, Align.Start)), "a" :: Nil)))

    @Test
    def testAspectRatioLaysOutItsChildrenInTheFittedRect(): Unit \ Assert =
        let card = Ui.panel(Surface.Window, box("in", 10.0, 10.0)) |> named("p") |> Ui.aspectRatio(1.0);
        let root = Ui.grid(Ui.equal(1), card :: Nil) |> Ui.rows(Track.Px(100.0) :: Nil);
        Assert.assertEq(expected = at("p", 150.0, 0.0, 100.0, 100.0) :: at("in", 150.0, 0.0, 100.0, 10.0) :: Nil,
            rects(400.0, 300.0, root, "p" :: "in" :: Nil))

    @Test
    def testAspectRatioWithBothSidesFixedReportsTheConflict(): Unit \ Assert =
        let root = Ui.column((ratio("a", 2.0) |> Ui.width(Size.Px(100.0)) |> Ui.height(Size.Px(100.0))) :: Nil) |> start;
        Assert.assertEq(expected = (at("a", 0.0, 25.0, 100.0, 50.0) :: Nil, UiIssue.AspectConflict(Key.Name("a")) :: Nil),
            (rects(400.0, 300.0, root, "a" :: Nil), issues(400.0, 300.0, root)))

    @Test
    def testAspectRatioThatMatchesBothSidesIsSilent(): Unit \ Assert =
        let root = Ui.column((ratio("a", 2.0) |> Ui.width(Size.Px(100.0)) |> Ui.height(Size.Px(50.0))) :: Nil) |> start;
        Assert.assertEq(expected = (at("a", 0.0, 0.0, 100.0, 50.0) :: Nil, Nil),
            (rects(400.0, 300.0, root, "a" :: Nil), issues(400.0, 300.0, root)))

    @Test
    def testAspectRatioRecomputesTheOtherSideAtALimit(): Unit \ Assert =
        let root = Ui.column(Ui.maxHeight(50.0, ratio("a", 1.0)) :: Nil);
        Assert.assertEq(expected = at("a", 175.0, 0.0, 50.0, 50.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    @Test
    def testNonPositiveAspectRatioIsReported(): Unit \ Assert =
        let root = Ui.column(ratio("a", 0.0) :: Nil) |> start;
        Assert.assertEq(expected = (at("a", 0.0, 0.0, 10.0, 10.0) :: Nil, 1),
            (rects(400.0, 300.0, root, "a" :: Nil), List.length(issues(400.0, 300.0, root))))

    // ---- 重なる並び ----

    def hand(count: Int32): List[Node[String]] = List.map(i -> box("c${i}", 100.0, 20.0), List.range(0, count))

    @Test
    def testOverlapRowKeepsTheGapWhileItFits(): Unit \ Assert =
        Assert.assertEq(expected = at("c1", 110.0, 0.0, 100.0, 20.0) :: at("c2", 220.0, 0.0, 100.0, 20.0) :: Nil,
            rects(400.0, 300.0, Ui.overlapRow(hand(3)) |> start |> Ui.gap(Gap.Px(10.0)), "c1" :: "c2" :: Nil))

    @Test
    def testOverlapRowEndsAtTheInnerEdge(): Unit \ Assert =
        Assert.assertEq(expected = at("c0", 0.0, 0.0, 100.0, 20.0) :: at("c1", 75.0, 0.0, 100.0, 20.0) :: at("c4", 300.0, 0.0, 100.0, 20.0) :: Nil,
            rects(400.0, 300.0, Ui.overlapRow(hand(5)) |> start, "c0" :: "c1" :: "c4" :: Nil))

    @Test
    def testOverlapRowJustifiesWhenItFits(): Unit \ Assert =
        let root = Ui.overlapRow(hand(3)) |> start |> Ui.gap(Gap.Px(10.0)) |> Ui.justify(Justify.Center);
        Assert.assertEq(expected = at("c0", 40.0, 0.0, 100.0, 20.0) :: Nil, rects(400.0, 300.0, root, "c0" :: Nil))

    @Test
    def testOverlapRowReportsAStripTooNarrowToPress(): Unit \ Assert =
        let root = named("r", Ui.overlapRow(hand(40)) |> start);
        Assert.assertEq(expected = UiIssue.SmallTarget(Key.Name("r")) :: Nil, issues(400.0, 300.0, root))

    @Test
    def testOverlapRowReportsACardWiderThanTheRow(): Unit \ Assert =
        let root = Ui.overlapRow(box("w", 500.0, 20.0) :: Nil) |> start;
        Assert.assertEq(expected = true,
            List.exists(i -> match i { case UiIssue.Overflow(_, _, _) => true case _ => false }, issues(400.0, 300.0, root)))

    def labeled(s: String): Node[String] = Ui.panel(Surface.Item, Ui.text(Role.Body, s))

    def ctx(): App.ViewCtx =
        let atlas = { textureName = "a", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0,
                      effectRange = 0.0, glyphs = Map.empty() };
        {warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas, { x = 400.0, y = 300.0 })}

    def drawn(root: Node[String]): List[Render.PlacedItem] =
        let cfg = config(400.0, 300.0);
        Ui.render(ctx(), cfg, root, TestUiKit.stepped(cfg, root), (_, r) ->
            { at = r#position, item = RawDraw.box(r#size, Color.rgb8(1, 2, 3), 0) } :: Nil)

    def textZ(s: String, items: List[Render.PlacedItem]): Int32 =
        items |> List.foldLeft((z, p) -> match TestUiKit.glyphsOf(p#item) {
            case Some((text, _)) if text == s => Render.zOf(p#item)
            case _ => z
        }, -1)

    @Test
    def testZIndexDrawsTheLargerValueInFront(): Unit \ Assert =
        let items = drawn(Ui.overlapRow(Ui.zIndex(1, labeled("あ")) :: labeled("い") :: Nil));
        let plain = drawn(Ui.overlapRow(labeled("あ") :: labeled("い") :: Nil));
        Assert.assertEq(expected = (true, true), (textZ("あ", items) > textZ("い", items), textZ("あ", plain) < textZ("い", plain)))

    def outcomeOf(before: Node[String], after: Node[String]): Reuse.Outcome =
        let cfg = config(400.0, 300.0);
        let (cached, _) = Reuse.cachedFor(cfg, before, None);
        snd(Reuse.cachedFor(cfg, after, Some(cached)))

    @Test
    def testZIndexDoesNotRearrange(): Unit \ Assert =
        let root = z -> Ui.overlapRow(Ui.zIndex(z, box("a", 10.0, 10.0)) :: box("b", 10.0, 10.0) :: Nil);
        Assert.assertEq(expected = Reuse.Outcome.Reused, outcomeOf(root(0), root(5)))

    // ---- transform と扇 ----

    def moved(dx: Float64, dy: Float64, rotate: Float64, scale: Float64, opacity: Float64, n: Node[msg]): Node[msg] =
        Ui.transform({ offset = { x = dx, y = dy }, rotate = rotate, scale = scale, opacity = opacity }, n)

    def round(v: Float64): Float64 = Float64.floor(v * 1000.0 + 0.5) / 1000.0

    /// canvas の絵（箱）を「x,y 幅x高さ 傾き 濃さ」にする。
    def boxes(root: Node[String]): List[String] =
        drawn(root) |> List.filterMap(p -> match p#item {
            case Render.Item.Box(b) =>
                Some("${round(p#at#x)},${round(p#at#y)} ${round(b#size#x)}x${round(b#size#y)} ${round(b#rotation)} ${round(b#alpha)}")
            case _ => None
        })

    def line(x: Float64, y: Float64, w: Float64, h: Float64, rot: Float64, alpha: Float64): String =
        "${round(x)},${round(y)} ${round(w)}x${round(h)} ${round(rot)} ${round(alpha)}"

    @Test
    def testTransformMovesTheDrawingButNotTheRect(): Unit \ Assert =
        let root = Ui.column(moved(10.0, 20.0, 0.0, 1.0, 1.0, box("a", 100.0, 100.0)) :: Nil) |> start;
        Assert.assertEq(expected = (line(10.0, 20.0, 100.0, 100.0, 0.0, 1.0) :: Nil, at("a", 0.0, 0.0, 100.0, 100.0) :: Nil),
            (boxes(root), rects(400.0, 300.0, root, "a" :: Nil)))

    @Test
    def testTransformScalesAndTurnsAroundTheCenterOfThePart(): Unit \ Assert =
        let group = Ui.row(box("a", 100.0, 100.0) :: box("b", 100.0, 100.0) :: Nil) |> start;
        let scaled = Ui.column(moved(0.0, 0.0, 0.0, 2.0, 1.0, group) :: Nil) |> start;
        let turned = Ui.column(moved(0.0, 0.0, 0.5, 1.0, 1.0, group) :: Nil) |> start;
        Assert.assertEq(expected = (
                line(-100.0, -50.0, 200.0, 200.0, 0.0, 1.0) :: line(100.0, -50.0, 200.0, 200.0, 0.0, 1.0) :: Nil,
                line(100.0, 0.0, 100.0, 100.0, 0.5, 1.0) :: line(0.0, 0.0, 100.0, 100.0, 0.5, 1.0) :: Nil),
            (boxes(scaled), boxes(turned)))

    @Test
    def testTransformOpacityMultiplies(): Unit \ Assert =
        let inner = moved(0.0, 0.0, 0.0, 1.0, 0.5, box("a", 10.0, 10.0));
        let root = moved(0.0, 0.0, 0.0, 1.0, 0.5, Ui.column(inner :: Nil) |> start);
        Assert.assertEq(expected = line(0.0, 0.0, 10.0, 10.0, 0.0, 0.25) :: Nil, boxes(root))

    @Test
    def testTransformDoesNotRearrange(): Unit \ Assert =
        let root = dx -> Ui.column(moved(dx, 0.0, 0.0, 1.0, 1.0, box("a", 10.0, 10.0)) :: Nil);
        Assert.assertEq(expected = Reuse.Outcome.Reused, outcomeOf(root(0.0), root(30.0)))

    def fanned(i: Int32, count: Int32, lift: Float64, n: Node[msg]): Node[msg] =
        Ui.fan({ index = i, count = count, arc = 16.0, tilt = 8.0, lift = lift }, n)

    @Test
    def testFanLowersTheEndsAndTiltsThem(): Unit \ Assert =
        let root = Ui.overlapRow(List.map(i -> fanned(i, 5, if (i == 2) 10.0 else 0.0, box("c${i}", 50.0, 50.0)), List.range(0, 5))) |> start;
        Assert.assertEq(expected = line(0.0, 16.0, 50.0, 50.0, -8.0 / 360.0, 1.0) :: line(50.0, 4.0, 50.0, 50.0, -4.0 / 360.0, 1.0)
                :: line(100.0, -10.0, 50.0, 50.0, 0.0, 1.0) :: line(150.0, 4.0, 50.0, 50.0, 4.0 / 360.0, 1.0)
                :: line(200.0, 16.0, 50.0, 50.0, 8.0 / 360.0, 1.0) :: Nil,
            boxes(root))

    @Test
    def testFanOutsideAnOverlapRowIsReported(): Unit \ Assert =
        let root = Ui.row(fanned(0, 1, 0.0, box("a", 10.0, 10.0)) :: Nil);
        Assert.assertEq(expected = 1, List.length(issues(400.0, 300.0, root)))

    // ---- 押せる範囲 ----

    def hit(w: Float64, h: Float64, root: Node[String], points: List[(Float64, Float64)]): List[Option[String]] =
        let cfg = config(w, h);
        let inputs = Reuse.inputsOf(cfg, Map.empty());
        let (arranged, _) = Arrange.arrange(inputs, UiFonts.fixedEm("t" :: Nil), root);
        let found = Press.collect(root, arranged, inputs#metrics);
        points |> List.map(p -> { let (x, y) = p; Option.map(t -> t#press, Press.hitOf({ x = x, y = y }, found#targets)) })

    def pressable(k: String, w: Float64, h: Float64): Node[String] = box(k, w, h) |> Ui.onPress(k)

    @Test
    def testTheLaterOfTwoOverlappingCardsIsHit(): Unit \ Assert =
        let root = Ui.overlapRow(pressable("a", 100.0, 100.0) :: pressable("b", 100.0, 100.0) :: Nil) |> start;
        Assert.assertEq(expected = Some("b") :: Some("a") :: Nil, hit(150.0, 300.0, root, (75.0, 50.0) :: (10.0, 50.0) :: Nil))

    @Test
    def testZIndexBringsAHitAreaToTheFront(): Unit \ Assert =
        let root = Ui.overlapRow(Ui.zIndex(1, pressable("a", 100.0, 100.0)) :: pressable("b", 100.0, 100.0) :: Nil) |> start;
        Assert.assertEq(expected = Some("a") :: Nil, hit(150.0, 300.0, root, (75.0, 50.0) :: Nil))

    @Test
    def testTheGapUnderALiftedCardStillHits(): Unit \ Assert =
        let root = Ui.overlapRow(fanned(0, 1, 35.0, pressable("a", 100.0, 100.0)) :: Nil) |> start;
        Assert.assertEq(expected = Some("a") :: Some("a") :: None :: Nil,
            hit(400.0, 300.0, root, (50.0, 90.0) :: (50.0, -20.0) :: (50.0, 110.0) :: Nil))

    @Test
    def testATurnedPartIsHitByItsTurnedShape(): Unit \ Assert =
        let root = Ui.column(moved(0.0, 0.0, 0.125, 1.0, 1.0, pressable("a", 100.0, 100.0)) :: Nil) |> start;
        Assert.assertEq(expected = Some("a") :: None :: Nil, hit(400.0, 300.0, root, (50.0, -15.0) :: (-15.0, -15.0) :: Nil))

    @Test
    def testAButtonInsideAMovedPartIsHitWhereItIsDrawn(): Unit \ Assert =
        let group = Ui.column(pressable("a", 100.0, 10.0) :: Nil) |> start;
        let root = Ui.column(moved(100.0, 0.0, 0.0, 1.0, 1.0, group) :: Nil) |> start;
        Assert.assertEq(expected = Some("a") :: None :: Nil, hit(400.0, 300.0, root, (150.0, 5.0) :: (250.0, 5.0) :: Nil))

    // ---- 面の中の余り ----

    def card(inner: List[Node[String]]): Node[String] =
        Ui.column((Ui.panel(Surface.Window, Ui.column(inner) |> named("col"))
            |> Ui.width(Size.Px(100.0)) |> Ui.height(Size.Px(200.0))) :: Nil) |> start

    @Test
    def testASpacerInAPanelPushesTheNextPartToTheBottom(): Unit \ Assert =
        let root = card(box("a", 10.0, 10.0) :: Ui.spacer() :: box("b", 10.0, 10.0) :: Nil);
        Assert.assertEq(expected = at("b", 0.0, 190.0, 100.0, 10.0) :: Nil, rects(400.0, 300.0, root, "b" :: Nil))

    @Test
    def testJustifyInAPanelUsesThePanelHeight(): Unit \ Assert =
        let inner = Ui.column(box("a", 10.0, 10.0) :: Nil) |> Ui.justify(Justify.End);
        let root = Ui.column((Ui.panel(Surface.Window, inner) |> Ui.width(Size.Px(100.0)) |> Ui.height(Size.Px(200.0))) :: Nil) |> start;
        Assert.assertEq(expected = at("a", 0.0, 190.0, 100.0, 10.0) :: Nil, rects(400.0, 300.0, root, "a" :: Nil))

    @Test
    def testAColumnWithoutASpacerKeepsItsOwnHeight(): Unit \ Assert =
        let root = card(box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: Nil);
        Assert.assertEq(expected = at("col", 0.0, 0.0, 100.0, 20.0) :: Nil, rects(400.0, 300.0, root, "col" :: Nil))

    // ---- 設計の画面 ----

    def handScreen(): Node[String] =
        let cards = List.map(i ->
            box("c${i}", 10.0, 10.0) |> Ui.width(Size.Px(106.0)) |> Ui.aspectRatio(106.0 / 143.0)
                |> Ui.fan({ index = i, count = 8, arc = 13.0, tilt = 4.0, lift = if (i == 2) 35.0 else 0.0 }),
            List.range(0, 8));
        Ui.stack((Ui.overlapRow(cards) |> Ui.justify(Justify.Center) |> Ui.width(Size.Px(700.0))
            |> Ui.anchor(Align.Center, Align.End)) :: Nil)

    @Test
    def testTheHandScreenHasNoIssues(): Unit \ Assert =
        Assert.assertEq(expected = (at("c0", 150.0, 457.0, 106.0, 143.0) :: at("c1", 235.0, 457.0, 106.0, 143.0) :: at("c7", 744.0, 457.0, 106.0, 143.0) :: Nil, Nil),
            (rects(1000.0, 600.0, handScreen(), "c0" :: "c1" :: "c7" :: Nil), issues(1000.0, 600.0, handScreen())))

    @Test
    def testTheInventoryScreenHasNoIssues(): Unit \ Assert =
        let items = List.map(i ->
            if (i == 0) box("s0", 10.0, 10.0) |> Ui.span(2, 2) else box("s${i}", 10.0, 10.0) |> Ui.aspectRatio(1.0),
            List.range(0, 9));
        let root = Ui.stack((Ui.grid(Ui.equal(6), items) |> Ui.width(Size.Px(420.0)) |> Ui.anchor(Align.Center, Align.Center)) :: Nil);
        Assert.assertEq(expected = (at("s0", 90.0, 130.0, 140.0, 140.0) :: at("s1", 230.0, 130.0, 70.0, 70.0) :: Nil, Nil),
            (rects(600.0, 400.0, root, "s0" :: "s1" :: Nil), issues(600.0, 400.0, root)))

    // ---- fadeBy ----

    def alphas(items: List[Render.PlacedItem]): List[Float64] =
        items |> List.filterMap(p -> match p#item {
            case Render.Item.Box(b) => Some(b#alpha)
            case Render.Item.Clipped(c) => match c#inner {
                case Render.Item.Box(b) => Some(b#alpha)
                case _ => None
            }
            case _ => None
        })

    @Test
    def testFadeByMultiplies(): Unit \ Assert =
        let one = { at = { x = 0.0, y = 0.0 }, item = RawDraw.box({ x = 4.0, y = 4.0 }, Color.rgb8(1, 2, 3), 0) };
        let clipped = { item = Render.clipped(TestUiKit.rect(0.0, 0.0, 2.0, 2.0), one#item) | one };
        let items = one :: clipped :: Nil;
        Assert.assertEq(expected = (0.25 :: 0.25 :: Nil, 1.0 :: 1.0 :: Nil, Nil),
            (alphas(Render.fadeBy(0.5, Render.fadeBy(0.5, items))), alphas(Render.fadeBy(1.0, items)), alphas(Render.fadeBy(0.0, items))))
}
