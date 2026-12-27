// 書かなくても決まる並びと見た目: そろえの既定・list の行・使えない部品・知らせのまとめ方。
// lint-view: 対象外 — 並びと重なりを数字で固定するための目印。画面に出す絵ではない。

mod TestUiRules {

    use Ui.{Node, Key, Size, Align, Gap, Role, Surface, Track, Variant}
    use TestUiKit.{box, flat}
    use UiCheck.UiIssue
    use UiCheck.Axis

    def config(theme: UiTheme.Theme): Ui.Config = TestUiKit.configOf(theme, 400.0, 300.0)

    def rects(theme: UiTheme.Theme, root: Node[String], keys: List[String]): List[Option[String]] =
        let state = TestUiKit.stepped(config(theme), root);
        keys |> List.map(k -> Option.map(TestUiKit.text, Ui.rectOf(Key.Name(k), state)))

    def rectsOfRows(theme: UiTheme.Theme, root: Node[String], ids: List[Int32]): List[Option[String]] =
        let state = TestUiKit.stepped(config(theme), root);
        ids |> List.map(i -> Option.map(TestUiKit.text, Ui.rectOf(Key.Item("l", i), state)))

    def issues(root: Node[String]): List[UiIssue] = UiCheck.issuesOf(config(flat()), root)

    def word(k: String, role: Role, s: String): Node[String] = Ui.text(role, s) |> Ui.key(Key.Name(k))

    def rows(count: Int32, height: Float64): Node[String] =
        Ui.rowHeight(height, Ui.list("l", count, _ -> Ui.row(Nil)))

    def atlas(): FontAtlas =
        { textureName = "a", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0,
          glyphs = Map.empty() }

    def drawn(theme: UiTheme.Theme, root: Node[String]): List[Render.PlacedItem] =
        let ctx = {warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas(), { x = 400.0, y = 300.0 })};
        let art = (_, r) -> { at = r#position, item = RawDraw.box(r#size, Color.rgb8(200, 100, 50), 0) } :: Nil;
        let cfg = config(theme);
        Ui.render(ctx, cfg, root, TestUiKit.stepped(cfg, root), art)

    def textColors(items: List[Render.PlacedItem]): List[Color] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(t#tint)
            case Render.Item.Styled(st) => match st#shape {
                case Render.StyledShape.TextShape(t) => Some(t#tint)
            }
            case _ => None
        })

    /// 幅が w の箱の色。
    def boxColors(w: Float64, items: List[Render.PlacedItem]): List[Color] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Box(b) if b#size#x == w => Some(b#color)
            case _ => None
        })

    def rgb(c: Color): String = "${c#r},${c#g},${c#b}"

    def luminance(c: Color): Float64 =
        let linear = v -> if (v <= 0.03928) v / 12.92 else Float64.pow({base = (v + 0.055) / 1.055}, 2.4);
        0.2126 * linear(c#r) + 0.7152 * linear(c#g) + 0.0722 * linear(c#b)

    def contrast(a: Color, b: Color): Float64 =
        let x = luminance(a);
        let y = luminance(b);
        (Float64.max(x, y) + 0.05) / (Float64.min(x, y) + 0.05)

    /// 描いたカードの「字と面の明るさの比」。
    def chipContrast(v: Variant, isSelected: Bool, isEnabled: Bool): Float64 =
        let root = Ui.column(Ui.panel(Surface.Button, Ui.text(Role.Button, "決定"))
            |> Ui.variant(v) |> Ui.selected(isSelected) |> Ui.enabled(isEnabled) :: Nil);
        let items = drawn(flat(), root);
        match (List.head(textColors(items)), List.head(boxColors(400.0, items))) {
            case (Some(ink), Some(face)) => contrast(ink, face)
            case _ => 0.0
        }

    def variants(): List[Variant] = Variant.Normal :: Variant.Primary :: Variant.Danger :: Nil

    @Test
    def testTextIsReadableOnEveryVariant(): Unit \ Assert =
        let ratios = variants() |> List.flatMap(v -> chipContrast(v, false, true) :: chipContrast(v, true, true) :: Nil);
        Assert.assertEq(expected = Nil, List.filter(r -> r < 4.5, ratios))

    /// 使えない字は読めるが（比 3 以上）、通常の字の半分より弱い。
    @Test
    def testDisabledTextIsClearlyWeaker(): Unit \ Assert =
        let bad = variants() |> List.filter(v -> {
            let off = chipContrast(v, false, false);
            off < 3.0 or off > 3.4
        });
        Assert.assertEq(expected = Nil, bad)

    @Test
    def testSelectedDisabledKeepsTheDisabledFace(): Unit \ Assert =
        let face = s -> List.head(boxColors(400.0, drawn(flat(),
            Ui.column(Ui.panel(Surface.Item, Ui.none()) |> Ui.enabled(false) |> Ui.selected(s) :: Nil))));
        Assert.assertEq(expected = Option.map(rgb, face(false)), Option.map(rgb, face(true)))

    @Test
    def testOwnFaceSeesTheDisabledFlag(): Unit \ Assert =
        let theme = flat() |> UiTheme.withFace(_ -> Color.rgb8(34, 36, 42), i ->
            { at = i#rect#position,
              item = RawDraw.box(i#rect#size, if (i#flags#disabled) Color.rgb8(1, 1, 1) else Color.rgb8(2, 2, 2), 0) } :: Nil);
        Assert.assertEq(expected = rgb(Color.rgb8(1, 1, 1)) :: Nil,
            List.map(rgb, boxColors(400.0, drawn(theme, Ui.column(Ui.panel(Surface.Card, Ui.none()) |> Ui.enabled(false) :: Nil)))))

    @Test
    def testArtInDisabledPartIsFaded(): Unit \ Assert =
        let alphas = drawn(flat(), Ui.column(box("a", 32.0, 32.0) :: Nil) |> Ui.enabled(false))
            |> List.filterMap(i -> match i#item {
                case Render.Item.Box(b) => Some(b#alpha)
                case _ => None
            });
        Assert.assertEq(expected = 0.4 :: Nil, alphas)

    @Test
    def testItemPanelCentersAndCardDoesNot(): Unit \ Assert =
        let inside = s -> rects(flat(),
            Ui.column(Ui.panel(s, box("a", 10.0, 10.0)) |> Ui.height(Size.Px(50.0)) :: Nil), "a" :: Nil);
        Assert.assertEq(
            expected = (Some("0.0,20.0 400.0x10.0") :: Nil, Some("0.0,0.0 400.0x10.0") :: Nil),
            (inside(Surface.Item), inside(Surface.Card)))

    /// 字の組は高い行の中央に置き、絵は行の縦の中央に置く。
    @Test
    def testTextGroupAndArtAreCentered(): Unit \ Assert =
        let root = Ui.column(Ui.row(box("a", 10.0, 10.0) :: word("big", Role.Heading, "あ") :: word("small", Role.Body, "い") :: Nil)
            |> Ui.height(Size.Px(100.0)) :: Nil);
        Assert.assertEq(
            expected = Some("0.0,45.0 10.0x10.0") :: Some("10.0,30.0 40.0x40.0") :: Some("50.0,50.0 20.0x20.0") :: Nil,
            rects(flat(), root, "a" :: "big" :: "small" :: Nil))

    @Test
    def testFillKeepsTheAlignment(): Unit \ Assert =
        Assert.assertEq(expected = Some("0.0,145.0 10.0x10.0") :: Nil,
            rects(flat(), Ui.row(box("a", 10.0, 10.0) :: Nil) |> Ui.fill, "a" :: Nil))

    @Test
    def testGridCentersInTheCell(): Unit \ Assert =
        Assert.assertEq(expected = Some("84.0,0.0 32.0x32.0") :: Nil,
            rects(flat(), Ui.grid(Ui.equal(2), box("a", 32.0, 32.0) :: box("b", 32.0, 32.0) :: Nil) |> Ui.align(Align.Center), "a" :: Nil))

    @Test
    def testGrowInsideShrunkColumnWraps(): Unit \ Assert =
        let root = Ui.row(box("i", 40.0, 10.0) ::
            Ui.column(word("p", Role.Body, "あいうえおかきくけこさし") |> Ui.width(Size.Grow(1.0)) :: Nil) :: Nil)
            |> Ui.align(Align.Start);
        let state = TestUiKit.stepped(TestUiKit.configOf(flat(), 140.0, 300.0), root);
        Assert.assertEq(expected = Some("40.0,0.0 100.0x60.0"), Option.map(TestUiKit.text, Ui.rectOf(Key.Name("p"), state)))

    /// screen の 3 段の間隔はテーマの Medium。
    @Test
    def testScreenBandsUseMediumGap(): Unit \ Assert =
        let theme = flat() |> UiTheme.withGaps({ small = 4.0, medium = 16.0, large = 32.0 });
        let root = Ui.screen({ header = box("h", 10.0, 20.0), body = box("b", 10.0, 200.0), footer = Ui.none() });
        Assert.assertEq(expected = Some("20.0,51.0 360.0x234.0") :: Nil, rects(theme, root, "b" :: Nil))

    def barIn(n: Node[String]): Node[String] =
        Ui.column(Ui.row(box("a", 40.0, 10.0) :: Ui.key(Key.Name("bar"), n) :: Nil) :: Nil)

    @Test
    def testProgressBarInRowHasTheThemeWidth(): Unit \ Assert =
        Assert.assertEq(expected = Some("40.0,0.0 160.0x10.0") :: Nil, rects(flat(), barIn(Ui.progressBar(0.5)), "bar" :: Nil))

    @Test
    def testGrowingProgressBarFillsTheRow(): Unit \ Assert =
        Assert.assertEq(expected = Some("40.0,0.0 360.0x10.0") :: Nil,
            rects(flat(), barIn(Ui.progressBar(0.5) |> Ui.width(Size.Grow(1.0))), "bar" :: Nil))

    @Test
    def testColumnTracksAlignTheRows(): Unit \ Assert =
        let gauge = (k, w) -> Ui.row(box("label${k}", w, 10.0) :: (Ui.progressBar(0.5) |> Ui.key(Key.Name("bar${k}"))) :: Nil);
        let root = Ui.column(gauge("1", 20.0) :: gauge("2", 30.0) :: Nil) |> Ui.columns(Track.Px(50.0) :: Track.Grow(1.0) :: Nil);
        Assert.assertEq(expected = Some("50.0,0.0 350.0x10.0") :: Some("50.0,10.0 350.0x10.0") :: Nil,
            rects(flat(), root, "bar1" :: "bar2" :: Nil))

    /// 既定の行の間隔は本文の 0.2 倍。
    @Test
    def testListRowsHaveTheThemeGap(): Unit \ Assert =
        let theme = UiTheme.custom("t", 20.0, TestUiKit.palette());
        Assert.assertEq(expected = Some("0.0,54.0 400.0x50.0") :: Nil, rectsOfRows(theme, rows(2, 50.0), 1 :: Nil))

    @Test
    def testGapReplacesTheListGap(): Unit \ Assert =
        let theme = UiTheme.custom("t", 20.0, TestUiKit.palette());
        Assert.assertEq(expected = Some("0.0,60.0 400.0x50.0") :: Nil,
            rectsOfRows(theme, rows(2, 50.0) |> Ui.gap(Gap.Px(10.0)), 1 :: Nil))

    /// 高さ 300 に 70 の行は 4 行だけ置き（280）、5 行目は途中まで出さない。スクロールの印の分だけ行が細い。
    @Test
    def testListShowsWholeRowsOnly(): Unit \ Assert =
        Assert.assertEq(expected = Some("0.0,210.0 392.0x70.0") :: None :: Nil, rectsOfRows(flat(), rows(10, 70.0), 3 :: 4 :: Nil))

    def scrollBoxes(count: Int32): List[String] =
        drawn(flat(), rows(count, 70.0)) |> List.filterMap(i -> match i#item {
            case Render.Item.Clipped(_) => None
            case Render.Item.Box(b) => Some("${i#at#x},${i#at#y} ${b#size#x}x${b#size#y}")
            case _ => None
        })

    /// 溝は見える高さいっぱい、つまみは見える割合。全部入る時は何も出さない。
    @Test
    def testScrollMarkOnlyWhenRowsDoNotFit(): Unit \ Assert =
        Assert.assertEq(expected = (Nil, "396.0,0.0 4.0x280.0" :: "396.0,0.0 4.0x112.0" :: Nil),
            (scrollBoxes(4), scrollBoxes(10)))

    /// list に余白があっても、行はその内側（影の分だけ外まで）で切る。
    @Test
    def testListPaddingClipsInside(): Unit \ Assert =
        let root = Ui.rowHeight(50.0, Ui.list("l", 2, _ -> Ui.panel(Surface.Item, Ui.none())))
            |> Ui.padding(Gap.Px(20.0));
        let clips = drawn(flat(), root) |> List.filterMap(i -> match i#item {
            case Render.Item.Clipped(c) => Some(TestUiKit.text(c#rect))
            case _ => None
        });
        Assert.assertEq(expected = "17.0,17.0 366.0x256.0" :: Nil, List.distinct(clips))

    @Test
    def testStackedListStaysBounded(): Unit \ Assert =
        let root = Ui.stack(Ui.column(box("t", 10.0, 10.0) :: rows(100, 50.0) :: Nil) :: Nil);
        Assert.assertEq(expected = true, List.exists(i -> i == UiIssue.UnboundedList("l"), issues(root)))

    @Test
    def testStackOverflowIsReported(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.Overflow(Key.Name("画面の根"), Axis.Horizontal, 100.0) :: Nil,
            issues(Ui.stack(box("a", 500.0, 10.0) :: Nil)))

    @Test
    def testLongWordIsCutInsideItsBoxAndReported(): Unit \ Assert =
        let root = Ui.column(word("w", Role.Body, "Accessibility") |> Ui.width(Size.Px(50.0)) :: Nil);
        Assert.assertEq(expected = UiIssue.Truncated("Accessibility") :: Nil, issues(root))

    @Test
    def testTallTextIsCutInsideItsBoxAndReported(): Unit \ Assert =
        let root = Ui.column(Ui.row(word("p", Role.Body, "あいうえおかきくけこあいうえおかきくけこあいうえおかきくけこあいうえおかきくけこあいうえおかきくけこ")
            |> Ui.width(Size.Grow(1.0)) :: Nil) |> Ui.align(Align.Stretch) |> Ui.height(Size.Px(40.0)) :: Nil);
        Assert.assertEq(expected = UiIssue.Truncated(List.join("", List.repeat(5, "あいうえおかきくけこ"))) :: Nil, issues(root))

    @Test
    def testSameRowIssueIsReportedOnce(): Unit \ Assert =
        let root = Ui.rowHeight(30.0, Ui.list("l", 4, _ -> Ui.row(box("x", 500.0, 10.0) :: Nil)))
            |> Ui.itemIds(i -> i);
        let overflows = issues(root) |> List.filter(i -> match i {
            case UiIssue.Overflow(Key.Item(_, _), _, _) => true
            case _ => false
        });
        Assert.assertEq(expected = UiIssue.Overflow(Key.Item("l", 0), Axis.Horizontal, 100.0) :: Nil, overflows)

    @Test
    def testFontWithoutTableIsReportedOnce(): Unit \ Assert =
        let theme = flat() |> UiTheme.withFont(Role.Heading, "brush");
        let root = Ui.column(Ui.text(Role.Heading, "題") :: Ui.text(Role.Heading, "題") :: Nil);
        Assert.assertEq(expected = UiIssue.MissingFont("brush") :: Nil, UiCheck.issuesOf(config(theme), root))

    @Test
    def testRowHeightIsOneLinePlusMargins(): Unit \ Assert =
        Assert.assertEq(expected = 62.0, UiTheme.rowHeightOf(UiTheme.custom("t", 20.0, TestUiKit.palette())))

    def pixel(): UiTheme.Theme = UiTheme.customPixel("t", 10.0, TestUiKit.palette())

    @Test
    def testPixelThemePassesTheCheck(): Unit \ Assert =
        Assert.assertEq(expected = Nil, UiTheme.check(pixel()))

    @Test
    def testPixelThemeUsesWholeNumbers(): Unit \ Assert =
        let m = Ui.Internal.Look.partsOf(pixel())#metrics;
        Assert.assertEq(expected = (20.0, 10.0, 15.0, 4.0, 8.0, 16.0, 2.0),
            (m#display#size, m#body#size, m#body#size * m#body#lineHeight, m#small, m#medium, m#large, m#listGap))

    /// ドット絵のテーマは、行の高さの下限も書体の大きさに合わせる（10 の書体なら 20）。
    @Test
    def testPixelThemeSmallTarget(): Unit \ Assert =
        let found = h -> UiCheck.issuesOf(config(pixel()), rows(1, h));
        Assert.assertEq(expected = (Nil, UiIssue.SmallTarget(Key.Name("l")) :: Nil), (found(20.0), found(19.0)))
}
