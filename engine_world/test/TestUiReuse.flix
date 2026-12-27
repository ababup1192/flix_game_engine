// 並べた結果の使い回し。並びに効く値が 1 つでも変われば並べ直し、色や選択だけなら並べ直さない。

mod TestUiReuse {

    use Ui.{Node, Key, Gap, Role, Surface, Size, Variant}
    use Ui.Internal.Reuse
    use Ui.Internal.Reuse.Cached
    use TestUiKit.{box, flat}

    def rows(count: Int32, label: Int32 -> String, chosen: Int32): Node[String] =
        Ui.column(Ui.text(Role.Heading, "一覧") ::
            Ui.rowHeight(50.0, Ui.list("l", count, i ->
                Ui.panel(Surface.Item, Ui.text(Role.Body, label(i))) |> Ui.selected(i == chosen))) :: Nil)

    def plain(): Node[String] = rows(10, i -> "品${i}", 0)

    def config(): Ui.Config = TestUiKit.configOf(flat(), 400.0, 240.0)

    def first(): Cached = fst(Reuse.cachedFor(config(), plain(), None))

    def reused(cfg: Ui.Config, root: Node[String]): Bool =
        snd(Reuse.cachedFor(cfg, root, Some(first()))) == Reuse.Outcome.Reused

    def reusedWith(inputs: Ui.Internal.Arrange.Inputs): Bool =
        snd(Reuse.laidFor(inputs, TestUiKit.fonts(), plain(), Some(first()))) == Reuse.Outcome.Reused

    def inputs(): Ui.Internal.Arrange.Inputs = first()#inputs

    @Test
    def testSameInputsAreReused(): Unit \ Assert =
        Assert.assertEq(expected = true, reused(config(), plain()))

    @Test
    def testColorsOnlyAreReused(): Unit \ Assert =
        let pale = UiTheme.palette({ ground = Color.rgb8(250, 250, 250), surface = Color.rgb8(240, 240, 240),
                                     ink = Color.rgb8(10, 10, 10), accent = Color.rgb8(0, 80, 200) });
        let theme = UiTheme.custom("t", 20.0, pale) |> withMetricsOf(flat()) |> TestUiKit.plainText;
        Assert.assertEq(expected = true, reused(TestUiKit.configOf(theme, 400.0, 240.0), plain()))

    /// 色は theme の物・字の寸法と間隔は source の物のテーマ。
    def withMetricsOf(source: UiTheme.Theme, theme: UiTheme.Theme): UiTheme.Theme =
        let m = Ui.Internal.Look.partsOf(source)#metrics;
        theme
            |> UiTheme.withText(Role.Display, m#display) |> UiTheme.withText(Role.Heading, m#heading)
            |> UiTheme.withText(Role.Body, m#body) |> UiTheme.withText(Role.Caption, m#caption)
            |> UiTheme.withText(Role.Button, m#button) |> UiTheme.withText(Role.Numeric, m#numeric)
            |> UiTheme.withGaps({ small = m#small, medium = m#medium, large = m#large })
            |> UiTheme.withListGap(m#listGap)

    @Test
    def testSelectionAndStateOnlyAreReused(): Unit \ Assert =
        Assert.assertEq(expected = true, reused(config(), rows(10, i -> "品${i}", 1) |> Ui.enabled(false) |> Ui.variant(Variant.Danger)))

    @Test
    def testEveryTextStyleFieldRearranges(): Unit \ Assert =
        let m = inputs()#metrics;
        let changes = (s -> {font = "u" | s}) :: (s -> {size = s#size + 1.0 | s}) :: (s -> {lineHeight = 2.0 | s}) :: (s -> {spacing = 0.1 | s}) ::
            (s -> {isUppercase = true | s}) :: Nil;
        let changed = changes |> List.flatMap(f ->
            {display = f(m#display) | m} :: {heading = f(m#heading) | m} :: {body = f(m#body) | m} ::
            {caption = f(m#caption) | m} :: {button = f(m#button) | m} :: {numeric = f(m#numeric) | m} :: Nil);
        Assert.assertEq(expected = List.repeat(30, false),
            List.map(x -> reusedWith({metrics = x | inputs()}), changed))

    @Test
    def testEveryGapStepRearranges(): Unit \ Assert =
        let m = inputs()#metrics;
        let changed = {small = 1.0 | m} :: {medium = 1.0 | m} :: {large = 1.0 | m} :: {listGap = 1.0 | m} :: {minTarget = 1.0 | m} :: Nil;
        Assert.assertEq(expected = false :: false :: false :: false :: false :: Nil,
            List.map(x -> reusedWith({metrics = x | inputs()}), changed))

    @Test
    def testScreenValuesRearrange(): Unit \ Assert =
        let i = inputs();
        let changed =
            {viewport = { x = 401.0, y = 240.0 } | i} :: {viewport = { x = 400.0, y = 241.0 } | i} ::
            {insets = { left = 1.0 | i#insets } | i} :: {insets = { top = 1.0 | i#insets } | i} ::
            {insets = { right = 1.0 | i#insets } | i} :: {insets = { bottom = 1.0 | i#insets } | i} ::
            {sizeClass = Display.SizeClass.Small | i} :: {fonts = 1i64 | i} ::
            {scroll = Map#{ Key.Name("l") => 50.0 } | i} :: Nil;
        Assert.assertEq(expected = List.repeat(9, false), List.map(reusedWith, changed))

    @Test
    def testCountChangeRearranges(): Unit \ Assert =
        Assert.assertEq(expected = false, reused(config(), rows(9, i -> "品${i}", 0)))

    @Test
    def testVisibleRowTextRearranges(): Unit \ Assert =
        Assert.assertEq(expected = false, reused(config(), rows(10, i -> if (i == 1) "別" else "品${i}", 0)))

    /// 見えない行は呼ばないので、その字が変わっても並べ直さない。
    @Test
    def testHiddenRowTextIsReused(): Unit \ Assert =
        Assert.assertEq(expected = true, reused(config(), rows(10, i -> if (i == 9) "別" else "品${i}", 0)))

    @Test
    def testVisibleRowIdRearranges(): Unit \ Assert =
        Assert.assertEq(expected = false, reused(config(), Ui.column(Ui.text(Role.Heading, "一覧") ::
            (Ui.rowHeight(50.0, Ui.list("l", 10, i -> Ui.panel(Surface.Item, Ui.text(Role.Body, "品${i}"))))
                |> Ui.itemIds(i -> i + 1)) :: Nil)))

    /// 面の種類は並び（中身の縦の位置）に効く。
    @Test
    def testSurfaceChangeRearranges(): Unit \ Assert =
        let card = s -> Ui.panel(s, Ui.text(Role.Body, "字"));
        let prev = fst(Reuse.cachedFor(config(), card(Surface.Card), None));
        Assert.assertEq(expected = Reuse.Outcome.Whole, snd(Reuse.cachedFor(config(), card(Surface.Item), Some(prev))))

    @Test
    def testColumnTracksRearrange(): Unit \ Assert =
        let root = w -> Ui.column(Ui.row(box("a", 10.0, 10.0) :: Nil) :: Nil) |> Ui.columns(Ui.Track.Px(w) :: Nil);
        let prev = fst(Reuse.cachedFor(config(), root(20.0), None));
        Assert.assertEq(expected = Reuse.Outcome.Whole, snd(Reuse.cachedFor(config(), root(30.0), Some(prev))))

    /// 件数が減ってスクロールが余ったら、最後の行が下に付く所まで戻す。
    @Test
    def testScrollBeyondShrunkListIsClamped(): Unit \ Assert =
        let scrolled = {scroll = Map#{ Key.Name("l") => 300.0 } | inputs()};
        let (cached, _) = Reuse.laidFor(scrolled, TestUiKit.fonts(), rows(3, i -> "品${i}", 0), None);
        Assert.assertEq(expected = Some(40.0),
            Option.map(r -> r#position#y, Map.get(Key.Item("l", 0), cached#arranged#rects)))

    // ---- 一部だけの並べ直し ----

    /// 並びの全部を字にした物（箱の矩形と行・鍵の矩形・知らせ）。
    def picture(c: Cached): List[String] =
        let a = c#arranged;
        List.append(
            Vector.toList(a#boxes) |> List.map(b -> "${TestUiKit.text(b#rect)} ${b#lines}"),
            List.append(
                Map.toList(a#rects) |> List.map(p -> "${fst(p)} ${TestUiKit.text(snd(p))}"),
                List.map(i -> "${i}", a#issues)))

    /// before を並べた後に after を並べた時の (どこまで並べ直したか, 根から after を並べた物と同じか)。
    def changed(before: Node[String], after: Node[String]): (Reuse.Outcome, Bool) =
        let (prev, _) = Reuse.cachedFor(config(), before, None);
        let (next, outcome) = Reuse.cachedFor(config(), after, Some(prev));
        (outcome, picture(next) == picture(fst(Reuse.cachedFor(config(), after, None))))

    def score(s: String): Node[String] =
        Ui.row(Ui.text(Role.Body, "点") :: Ui.text(Role.Numeric, s) |> Ui.key(Key.Name("n")) :: box("a", 10.0, 10.0) :: Nil)

    def boxed(children: List[Node[String]]): Node[String] =
        Ui.column(Ui.row(children) |> Ui.width(Size.Px(200.0)) |> Ui.height(Size.Px(40.0)) :: box("out", 10.0, 10.0) :: Nil)
            |> Ui.align(Ui.Align.Start)

    @Test
    def testSameDigitsOnlyRetexts(): Unit \ Assert =
        Assert.assertEq(expected = (Reuse.Outcome.Retexted, true), changed(score("1204"), score("1205")))

    /// 写しも今の字になるので、次の同じ木は使い回す。
    @Test
    def testRetextedShapeIsReusedNextFrame(): Unit \ Assert =
        let (prev, _) = Reuse.cachedFor(config(), score("1204"), None);
        let (next, _) = Reuse.cachedFor(config(), score("1205"), Some(prev));
        Assert.assertEq(expected = Reuse.Outcome.Reused, snd(Reuse.cachedFor(config(), score("1205"), Some(next))))

    @Test
    def testWiderTextInAFitRowRearrangesFromTheRoot(): Unit \ Assert =
        Assert.assertEq(expected = (Reuse.Outcome.Whole, true), changed(score("99"), score("100")))

    @Test
    def testWiderTextInAFixedBoxStaysInTheBox(): Unit \ Assert =
        let root = s -> boxed(Ui.text(Role.Body, s) :: box("a", 10.0, 10.0) :: Nil);
        Assert.assertEq(expected = (Reuse.Outcome.Partial, true), changed(root("99"), root("100")))

    @Test
    def testAddedChildInAFixedBoxStaysInTheBox(): Unit \ Assert =
        Assert.assertEq(expected = (Reuse.Outcome.Partial, true),
            changed(boxed(box("a", 10.0, 10.0) :: Nil), boxed(box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: Nil)))

    /// 箱の中の鍵が外の鍵と重なったら、根から並べて知らせる。
    @Test
    def testKeyClashFromAFixedBoxIsReported(): Unit \ Assert =
        Assert.assertEq(expected = (Reuse.Outcome.Whole, true),
            changed(boxed(box("a", 10.0, 10.0) :: Nil), boxed(box("a", 10.0, 10.0) :: box("out", 10.0, 10.0) :: Nil)))

    /// フォントに無い字へ変わったら、根から並べて知らせる。
    @Test
    def testMissingGlyphAfterRetextIsReported(): Unit \ {Assert, IO} =
        let theme = UiTheme.custom("pixel", 20.0, TestUiKit.palette());
        let fonts = run {
            UiFonts.loadOrBug(theme :: Nil, ("pixel", "../../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf") :: Nil)
        } with Fs.FileRead.runWithIO;
        let cfg = Ui.config(theme, fonts, { size = { x = 400.0, y = 300.0 }, sizeClass = Display.SizeClass.Large });
        let root = s -> Ui.column(Ui.text(Role.Body, s) :: Nil);
        let (prev, _) = Reuse.cachedFor(cfg, root("ああ"), None);
        let (next, outcome) = Reuse.cachedFor(cfg, root("あ😀"), Some(prev));
        Assert.assertEq(expected = (Reuse.Outcome.Whole, UiCheck.UiIssue.MissingGlyph("pixel", "😀") :: Nil),
            (outcome, next#arranged#issues))

    /// 箱に入らない字の知らせがあっても、字の変わったコマは根から並べ直さない。
    @Test
    def testTruncatedTextDoesNotRearrangeFromTheRoot(): Unit \ Assert =
        let root = s -> boxed(Ui.text(Role.Body, s) |> Ui.width(Size.Px(14.0)) :: Nil);
        let (prev, _) = Reuse.cachedFor(config(), root("1111111111"), None);
        let (next, outcome) = Reuse.cachedFor(config(), root("2222222222"), Some(prev));
        Assert.assertEq(expected = (true, false), (outcome != Reuse.Outcome.Whole, List.isEmpty(next#arranged#issues)))

    def edged(): UiTheme.Theme =
        let line = { left = 2.0, top = 2.0, right = 2.0, bottom = 2.0 };
        flat() |> UiTheme.withFrame(Surface.Card, line, _ -> Nil)
            |> UiTheme.withText(Role.Custom("edged"), Ui.Internal.Look.partsOf(flat())#metrics#body)
            |> UiTheme.withTextLayers(Role.Custom("edged"), LayerStyle.outlined(Color.rgb8(0, 0, 0), 5.0))

    def fixed(n: Node[String]): Node[String] = n |> Ui.width(Size.Px(200.0)) |> Ui.height(Size.Px(50.0))

    /// 役割を層なしから層ありへ替えた使い回しが、初めから並べた時と同じ置き場所になる。
    def isLikeFresh(root: Role -> Node[String]): Bool =
        let cfg = TestUiKit.configOf(edged(), 400.0, 240.0);
        let placed = cached -> Vector.toList(cached#arranged#boxes) |> List.map(box ->
            (box#rect#position#x, box#rect#position#y, box#rect#size#x, box#rect#size#y,
             Option.map(t -> List.map(p -> (p#x, p#baseline), t#puts), box#text)));
        let (before, _) = Reuse.cachedFor(cfg, root(Role.Body), None);
        let (again, _) = Reuse.cachedFor(cfg, root(Role.Custom("edged")), Some(before));
        let (fresh, _) = Reuse.cachedFor(cfg, root(Role.Custom("edged")), None);
        placed(again) == placed(fresh)

    def framed(child: Node[String]): Node[String] =
        Ui.column((Ui.panel(Surface.Card, child) |> Ui.padding(Gap.None)) :: Nil)

    @Test
    def testLayersInAFixedRowRearrangeTheFramedSurface(): Unit \ Assert =
        Assert.assertEq(expected = true, isLikeFresh(role -> framed(fixed(Ui.row(Ui.text(role, "字") :: Nil)))))

    @Test
    def testLayersOfAFixedTextRearrangeTheFramedSurface(): Unit \ Assert =
        Assert.assertEq(expected = true, isLikeFresh(role -> framed(fixed(Ui.text(role, "字")))))

    /// 線のある面の中でなければ、影と縁の出入りで根から並べ直さない。
    @Test
    def testLayersOnTheBackgroundDoNotRearrangeFromTheRoot(): Unit \ Assert =
        let cfg = TestUiKit.configOf(edged(), 400.0, 240.0);
        let root = role -> Ui.column(fixed(Ui.column(Ui.text(role, "字") :: Nil)) :: Nil);
        let (before, _) = Reuse.cachedFor(cfg, root(Role.Body), None);
        Assert.assertEq(expected = false, snd(Reuse.cachedFor(cfg, root(Role.Custom("edged")), Some(before))) == Reuse.Outcome.Whole)
}
