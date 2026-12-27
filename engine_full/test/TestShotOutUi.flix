// withUi の画面だけの App を描き出す時、テーマが名前で使う書体を読み込む。

mod TestShotOutUi {

    def fontPath(): String = "../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf"

    def manifest(): List[GameEngine.FontEntry] =
        { name = "mincho", path = fontPath(), fontSize = 32.0, effectRange = None, antialias = true } :: Nil

    def themed(): App.App[Int32, {}] =
        let palette = UiTheme.palette({ ground = Color.rgb8(0, 0, 0), surface = Color.rgb8(40, 40, 40),
                                        ink = Color.rgb8(255, 255, 255), accent = Color.rgb8(255, 200, 0) });
        App.make(0)
            |> App.withUi({ view = _ -> Ui.text(Ui.Role.Heading, "題名"), update = (_: Int32, n) -> n })
            |> App.withUiTheme(_ -> UiTheme.custom("default", 20.0, palette) |> UiTheme.withFont(Ui.Role.Heading, "mincho"))

    @Test
    def testThemeFontIsLoadedForTheShot(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "font_mincho :: Nil", "${Map.keysOf(ShotOut.uiFontsOf(themed(), manifest(), 0)) |> Set.toList}")

    @Test
    def testAppWithoutUiLoadsNoExtraFont(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true, Map.isEmpty(ShotOut.uiFontsOf(App.make(0), manifest(), 0)))

    /// ならさない書体は font_<名前> で、既定の字になる本は font_ui でも指定が効く。
    @Test
    def testFontAntialiasOfCoversTheDefaultAtlas(): Unit \ Assert =
        let plain = { name = "title", path = fontPath(), fontSize = 32.0, effectRange = None, antialias = true };
        let hard = { antialias = false | plain };
        let keysOf = fonts -> Map.keysOf(ShotOut.fontAntialiasOf(fonts)) |> Set.toList;
        Assert.assertEq(expected = ("font_default :: font_ui :: Nil", "font_body :: Nil"),
            ("${keysOf(plain :: { name = "default" | hard } :: Nil)}", "${keysOf({ name = "default" | plain } :: { name = "body" | hard } :: Nil)}"))
}
