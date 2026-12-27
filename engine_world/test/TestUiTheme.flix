// テーマの check と、大きさを変える関数。

mod TestUiTheme {

    use Ui.{Role, Surface}
    use TestUiKit.{palette}

    def base(): UiTheme.Theme = UiTheme.custom("t", 20.0, palette())

    def codes(theme: UiTheme.Theme): List[String] =
        UiTheme.check(theme) |> List.map(line -> String.takeLeft(2, line)) |> List.distinct

    def metrics(theme: UiTheme.Theme): UiTheme.Metrics = Ui.Internal.Look.partsOf(theme)#metrics

    @Test
    def testDefaultLookPasses(): Unit \ Assert =
        Assert.assertEq(expected = Nil, UiTheme.check(base()))

    @Test
    def testDevelopmentThemePasses(): Unit \ Assert =
        Assert.assertEq(expected = Nil, UiTheme.check(UiTheme.development()))

    @Test
    def testLightPalettePasses(): Unit \ Assert =
        let light = UiTheme.palette({ ground = Color.rgb8(232, 220, 190), surface = Color.rgb8(250, 240, 214),
                                      ink = Color.rgb8(51, 38, 28), accent = Color.rgb8(180, 67, 44) });
        Assert.assertEq(expected = Nil, UiTheme.check(UiTheme.custom("t", 20.0, light)))

    @Test
    def testSmallTextIsReported(): Unit \ Assert =
        Assert.assertEq(expected = "V4" :: Nil, codes(UiTheme.custom("t", 9.0, palette())))

    @Test
    def testLowContrastInkIsReported(): Unit \ Assert =
        let theme = base() |> UiTheme.withInk(i -> UiTheme.colorOf(UiTheme.Slot.Window, i#palette));
        Assert.assertEq(expected = "V3" :: Nil, codes(theme))

    @Test
    def testColorOnlyMarkIsReported(): Unit \ Assert =
        let flatBox = i -> { at = i#rect#position, item = RawDraw.box(i#rect#size, Color.rgb8(9, 9, 9), 0) } :: Nil;
        let theme = base() |> UiTheme.withFace(_ -> Color.rgb8(34, 36, 42), flatBox) |> UiTheme.withMark(flatBox);
        Assert.assertEq(expected = "V2" :: Nil, codes(theme))

    @Test
    def testThirdLoudColorIsReported(): Unit \ Assert =
        let loud = palette() |> UiTheme.withColor(UiTheme.Slot.Track, Color.rgb8(20, 230, 60));
        Assert.assertEq(expected = "V1" :: Nil, codes(UiTheme.custom("t", 20.0, loud)))

    @Test
    def testScaledToFollowsTheHeight(): Unit \ Assert =
        let m = metrics(UiTheme.scaledTo(1440.0, base()));
        Assert.assertEq(expected = (40.0, 16.0), (m#body#size, m#small))

    @Test
    def testSmallScreensGetBiggerText(): Unit \ Assert =
        Assert.assertEq(expected = 24.0, metrics(UiTheme.forSizeClass(Display.SizeClass.Small, base()))#body#size)

    @Test
    def testRoleSizesAndGaps(): Unit \ Assert =
        let m = metrics(base());
        Assert.assertEq(expected = (40.0, 28.0, 20.0, 16.0),
            (m#display#size, m#heading#size, m#body#size, m#caption#size))

    @Test
    def testNamesListsEachFontOnce(): Unit \ Assert =
        Assert.assertEq(expected = "t" :: "brush" :: Nil,
            UiFonts.names(base() :: UiTheme.withFont(Role.Heading, "brush", base()) :: Nil) |> Sort.sortStableWith((a, b) -> Order.compare(b, a)))
}
