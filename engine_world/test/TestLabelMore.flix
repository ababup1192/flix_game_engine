// Label の確かめ: 文の中身・置き方ごとの知らせ・画面の端・字間と大文字。

mod TestLabelMore {

    use Ui.{Role, Surface, Overflow}
    use UiCheck.UiIssue
    use TestLabelKit.{kit, fonts, theme, rect, onFrame, inkOf, isInside, drawnText, ctx, metrics}

    def lowButton(): Label.Place = { rect = rect(10.0, 10.0, 120.0, 20.0), on = onFrame(0.0), z = 0 }

    @Test
    def testTextThatIsOnlyTooTallIsNotCut(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "はい。", drawnText(Label.inRect(kit(fonts()), lowButton(), Label.of(Role.Button, "はい。"))))

    @Test
    def testTooTallNameIsNotCut(): Unit \ {Assert, IO} =
        let label = Label.of(Role.Body, "はい。") |> Label.maxLines(1);
        Assert.assertEq(expected = "はい。", drawnText(Label.inRect(kit(fonts()), lowButton(), label)))

    @Test
    def testSurfaceWithoutDeclaredFrameIsReported(): Unit \ {Assert, IO} =
        let place = { rect = rect(0.0, 0.0, 200.0, 60.0), on = Label.On.Surface(Surface.Item), z = 0 };
        Assert.assertEq(expected = UiIssue.UndeclaredFrame("Item") :: Nil,
            Label.issuesOf(Label.kit(TestLabelKit.ctx(), UiTheme.withFace(_ -> Color.rgb8(0, 0, 0), _ -> Nil, TestLabelKit.theme(20.0)), fonts()),
                           place, Label.of(Role.Body, "字")))

    def fitsItsOwnSize(on: Label.On, label: Label.Label): Bool \ IO =
        let border = { left = 6.0, top = 6.0, right = 6.0, bottom = 6.0 };
        let k = Label.kit(ctx(), UiTheme.withFrame(Surface.Card, border, _ -> Nil, theme(20.0)), fonts());
        let size = Label.sizeOf(k, on, label);
        List.isEmpty(Label.issuesOf(k, { rect = rect(0.0, 0.0, size#x, size#y), on = on, z = 0 }, label))

    @Test
    def testRectOfSizeOfFitsOnSurface(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true, fitsItsOwnSize(Label.On.Surface(Surface.Card), Label.of(Role.Button, "ハンドを出す")))

    @Test
    def testRectOfSizeOfFitsWithShadow(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true, fitsItsOwnSize(Label.On.Background, Label.of(Role.Body, "一行目\n二行目")))

    @Test
    def testSettingsThatDoNothingAtAPointAreReported(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let k = Label.kit({warnOnce = WarnSink.collecting(buffer) | ctx()}, theme(20.0), fonts());
        let label = Label.of(Role.Body, "字") |> Label.maxLines(1) |> Label.minScale(0.5) |> Label.overflow(Overflow.WhileMoving);
        discardItems(Label.atPoint(k, { x = 100.0, y = 100.0 }, 0, label));
        Assert.assertEq(expected = 3, List.length(WarnSink.collected(buffer)))
    }

    def discardItems(items: List[Render.PlacedItem]): Unit \ IO =
        if (List.isEmpty(items)) println("絵が無い") else ()

    @Test
    def testTextAtACornerStaysOnScreen(): Unit \ {Assert, IO} =
        let items = Label.atPoint(kit(fonts()), { x = 1280.0, y = 0.0 }, 0, Label.of(Role.Body, "かいしん"));
        Assert.assertEq(expected = true,
            Option.exists(ink -> isInside(ink, rect(0.0, 0.0, 1280.0, 720.0)), inkOf(items, metrics())))

    @Test
    def testChangingTextAtOnePlaceWarnsOnce(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let sink = WarnSink.deduplicating(WarnSink.collecting(buffer));
        let k = Label.kit({warnOnce = sink | ctx()}, theme(20.0), fonts());
        let place = { rect = rect(0.0, 0.0, 60.0, 40.0), on = onFrame(0.0), z = 0 };
        List.forEach(n -> discardItems(Label.inRect(k, place, Label.of(Role.Body, "残り ${n} 秒の長い知らせ"))), List.range(0, 5));
        Assert.assertEq(expected = 1, List.length(WarnSink.collected(buffer)))
    }

    /// 数字の幅が違う書体でも、縁つきの数は 1 つの物になる（切れ端ごとに層が重ならない）。
    @Test
    def testOutlinedUnevenDigitsAreOneItem(): Unit \ {Assert, IO} =
        let path = "../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf";
        let loaded = match (run { UiFonts.load(("t", path) :: Nil) } with Fs.FileRead.runWithIO) {
            case Ok(f) => f
            case Err(e) => bug!(e)
        };
        let label = Label.of(Role.Custom("damage"), "1181") |> Label.rich(Label.Rich.On);
        let place = { rect = rect(0.0, 0.0, 300.0, 80.0), on = onFrame(0.0), z = 0 };
        Assert.assertEq(expected = 1, List.length(Label.inRect(kit(loaded), place, label)))

    def spaced(spacing: Float64, isUppercase: Bool): Label.Kit \ IO =
        let style = { font = "t", size = 20.0, lineHeight = 1.0, spacing = spacing, isUppercase = isUppercase, ink = UiTheme.Slot.Ink };
        Label.kit(ctx(), UiTheme.withText(Role.Body, style, theme(20.0)), fonts())

    @Test
    def testSpacingWidensByTheGapsBetweenCharacters(): Unit \ {Assert, IO} =
        let width = k -> Label.sizeOf(k, onFrame(0.0), Label.of(Role.Body, "ABCD"))#x;
        Assert.assertEq(expected = 6.0, width(spaced(0.1, false)) - width(spaced(0.0, false)))

    @Test
    def testUppercaseRoleDrawsCapitals(): Unit \ {Assert, IO} =
        let items = Label.inRect(spaced(0.0, true), lowButton(), Label.of(Role.Body, "menu"));
        Assert.assertEq(expected = "MENU", drawnText(items))

    /// 字の色を「選ばれている・Primary」で変えるテーマで描いた、字の赤と緑の成分。
    def inkWith(label: Label.Label): List[(Float64, Float64)] \ IO =
        let ink = i -> Color.rgb8(if (i#flags#selected) 255 else 0, if (i#variant == Ui.Variant.Primary) 255 else 0, 0);
        let k = Label.kit(ctx(), UiTheme.withInk(ink, theme(20.0)), fonts());
        Label.inRect(k, lowButton(), label) |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some((t#tint#r, t#tint#g))
            case Render.Item.Styled(x) => match x#shape {
                case Render.StyledShape.TextShape(t) => Some((t#tint#r, t#tint#g))
            }
            case _ => None
        })

    @Test
    def testSelectedReachesTheThemeInk(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (1.0, 0.0) :: Nil, inkWith(Label.of(Role.Body, "字") |> Label.selected(true)))

    @Test
    def testVariantReachesTheThemeInk(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0.0, 1.0) :: Nil, inkWith(Label.of(Role.Body, "字") |> Label.variant(Ui.Variant.Primary)))
}
