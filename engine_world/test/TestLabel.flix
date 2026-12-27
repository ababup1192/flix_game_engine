// Label の確かめ。絵のある四角は、返った描く物の字と置き場所を FontMetrics で測り直して求める。

mod TestLabel {

    use Ui.{Role, Surface, TextAlign, Overflow}
    use UiCheck.UiIssue
    use TestLabelKit.{kit, fonts, theme, rect, onFrame, inkOf, isInside, shrunk, grown}

    pub def long(): String = "とても長い説明の文はここで折り返して入らない分は省略します"

    def place(w: Float64, h: Float64, border: Float64): Label.Place =
        { rect = rect(100.0, 100.0, w, h), on = onFrame(border), z = 3 }

    def heading(text: String): Label.Label =
        Label.of(Role.Heading, text) |> Label.align(TextAlign.Center)

    def crossings(k: Label.Kit, p: Label.Place, limit: Rect2.Rect2, label: Label.Label): Int32 \ IO =
        match inkOf(Label.inRect(k, p, label), TestLabelKit.metrics()) {
            case None => 1
            case Some(ink) => if (isInside(ink, limit)) 0 else 1
        }

    def isTruncated(i: UiIssue): Bool = match i {
        case UiIssue.Truncated(_) => true
        case _ => false
    }

    /// 枠の太さ・下地・飾り・はみ出し・役割・文・大きさ・倍率の全部の組で、守れなかった事の名前の列。
    def brokenIn(k: Label.Kit, border: Float64, on: Label.On, safe: Rect2.Rect2 -> Rect2.Rect2,
                 label: Label.Label, text: String, size: (Float64, Float64), inkIn: List[Render.PlacedItem] -> Option[Rect2.Rect2]): List[String] =
        let (w, h) = size;
        let p = { rect = rect(100.0, 100.0, w, h), on = on, z = 3 };
        let items = Label.inRect(k, p, label);
        let issues = Label.issuesOf(k, p, label);
        let whole = String.replace(src = "\n", dst = "", text);
        let drawn = TestLabelKit.drawnText(items);
        let crossed = Option.exists(ink -> not isInside(ink, safe(p#rect)), inkIn(items));
        let silent = drawn != whole and List.isEmpty(issues);
        let falseCut = List.exists(isTruncated, issues) and String.startsWith({prefix = whole}, drawn);
        let name = "${border} ${w}x${h} ${text}";
        List.flatten((if (crossed) "越え ${name}" :: Nil else Nil) :: (if (silent) "黙って違う ${name}" :: Nil else Nil) ::
            (if (falseCut) "欠けていないのに省略 ${name}" :: Nil else Nil) :: Nil)

    @Test
    def testNoCombinationBreaksTheGuarantee(): Unit \ {Assert, IO} =
        let face = TestLabelKit.metrics();
        let frames = List.map(b -> {
            let insets = { left = b, top = b, right = b, bottom = b };
            let k = Label.kit(TestLabelKit.ctx(), UiTheme.withFrame(Surface.Card, insets, _ -> Nil, theme(20.0)), fonts());
            (b, k)
        }, 0.0 :: 4.0 :: 12.0 :: Nil);
        let px = { left = 5.0, top = 5.0, right = 5.0, bottom = 5.0 };
        let bad = List.flatMap(entry -> {
            let (border, k) = entry;
            let grounds = (onFrame(border), shrunk(border + 2.0)) :: (Label.On.Surface(Surface.Card), shrunk(border + 2.0)) ::
                (Label.On.Background, r -> r) :: Nil;
            List.flatMap(ground -> {
                let (on, safe) = ground;
                List.flatMap(role ->
                    List.flatMap(rich ->
                        List.flatMap(text ->
                            List.flatMap(size ->
                                List.flatMap(motion -> {
                                    let label = rich(Label.of(role, text) |> Label.motionScale(motion));
                                    // 枠の線のある面では影と縁も線の内側。はみ出しを指定した字は字の形だけ。
                                    let layered = items -> match on {
                                        case Label.On.Frame(f) if f#border#left > 0.0 => TestLabelKit.layeredInkOf(items, face)
                                        case _ => inkOf(items, face)
                                    };
                                    let plain = brokenIn(k, border, on, safe, label, text, size, layered);
                                    let visible = brokenIn(k, border, on, r -> grown(5.0, safe(r)),
                                                           Label.overflow(Overflow.Visible(px), label), text, size, items -> inkOf(items, face));
                                    List.append(plain, visible)
                                }, 1.0 :: 1.2 :: Nil),
                            (60.0, 36.0) :: (160.0, 44.0) :: (400.0, 120.0) :: Nil),
                        "はい。" :: long() :: "1234567890123" :: "Ag,y\njQ" :: Nil),
                    (l -> l) :: Label.rich(Label.Rich.On) :: Nil),
                Role.Display :: Role.Heading :: Role.Body :: Role.Caption :: Role.Button :: Role.Numeric :: Role.Custom("damage") :: Nil)
            }, grounds)
        }, frames);
        Assert.assertEq(expected = (0, (Nil: List[String])), (List.length(bad), List.take(8, bad)))

    /// 十分に広い所では、どの役割でも文の全部を描いて何も知らせない。
    @Test
    def testRoomyPlaceDrawsTheWholeTextWithoutIssues(): Unit \ {Assert, IO} =
        let insets = { left = 4.0, top = 4.0, right = 4.0, bottom = 4.0 };
        let k = Label.kit(TestLabelKit.ctx(), UiTheme.withFrame(Surface.Card, insets, _ -> Nil, theme(20.0)), fonts());
        let grounds = onFrame(4.0) :: Label.On.Surface(Surface.Card) :: Label.On.Background :: Nil;
        let roles = Role.Display :: Role.Heading :: Role.Body :: Role.Caption :: Role.Button :: Role.Numeric :: Role.Custom("damage") :: Nil;
        let bad = List.flatMap(on -> List.filterMap(role -> {
            let p = { rect = rect(100.0, 100.0, 400.0, 120.0), on = on, z = 3 };
            let label = Label.of(role, "はい。");
            let found = (TestLabelKit.drawnText(Label.inRect(k, p, label)), Label.issuesOf(k, p, label));
            if (found == ("はい。", Nil)) None else Some("${role} ${found}")
        }, roles), grounds);
        Assert.assertEq(expected = (Nil: List[String]), bad)

    /// 数字の幅が違う書体でも、数は枠を越えない。
    @Test
    def testUnevenDigitsStayInside(): Unit \ {Assert, IO} =
        let face = TestLabelKit.unevenMetrics();
        let f = TestLabelKit.unevenFonts();
        let bad = List.flatMap(b -> {
            let insets = { left = b, top = b, right = b, bottom = b };
            let k = Label.kit(TestLabelKit.ctx(), UiTheme.withFrame(Surface.Card, insets, _ -> Nil, theme(20.0)), f);
            List.flatMap(rich ->
                List.flatMap(text ->
                    List.flatMap(size ->
                        List.flatMap(motion ->
                            brokenIn(k, b, onFrame(b), shrunk(b + 2.0), rich(Label.of(Role.Numeric, text) |> Label.motionScale(motion)), text, size, items -> if (b > 0.0) TestLabelKit.layeredInkOf(items, face) else inkOf(items, face)),
                        1.0 :: 1.2 :: Nil),
                    (60.0, 36.0) :: (160.0, 44.0) :: (400.0, 120.0) :: Nil),
                "1111111" :: "1234567890123" :: "-1,080.7" :: Nil),
            (l -> l) :: Label.rich(Label.Rich.On) :: Nil)
        }, 0.0 :: 4.0 :: 12.0 :: Nil);
        Assert.assertEq(expected = (0, (Nil: List[String])), (List.length(bad), List.take(8, bad)))

    @Test
    def testCenteredTextHasEqualSideRoom(): Unit \ {Assert, IO} =
        let p = place(200.0, 60.0, 4.0);
        let ink = inkOf(Label.inRect(kit(fonts()), p, heading("ハンドを出す") |> Label.rich(Label.Rich.Off)), TestLabelKit.metrics());
        let isEven = Option.exists(r -> Float64.abs((r#position#x - 100.0) - (300.0 - r#position#x - r#size#x)) <= 1.0, ink);
        Assert.assertEq(expected = true, isEven)

    /// 縁 3px の字は、縁を含めて枠の内側に入る。
    @Test
    def testOutlinedTextStaysInside(): Unit \ {Assert, IO} =
        let p = place(120.0, 40.0, 6.0);
        let label = Label.of(Role.Custom("damage"), "123456") |> Label.rich(Label.Rich.On);
        let ink = TestLabelKit.layeredInkOf(Label.inRect(kit(fonts()), p, label), TestLabelKit.metrics());
        Assert.assertEq(expected = Some(true), Option.map(r -> isInside(r, shrunk(8.0, p#rect)), ink))

    @Test
    def testLongTextIsReportedAsTruncated(): Unit \ {Assert, IO} =
        let issues = Label.issuesOf(kit(fonts()), place(120.0, 50.0, 4.0), Label.of(Role.Body, long()));
        Assert.assertEq(expected = UiIssue.Truncated(long()) :: Nil, issues)

    @Test
    def testNumberFarTooLongIsReportedAsShrunk(): Unit \ {Assert, IO} =
        let issues = Label.issuesOf(kit(fonts()), place(100.0, 40.0, 4.0), Label.of(Role.Numeric, "123456789012345678"));
        let isShrunk = i -> match i { case UiIssue.Shrunk(_, _) => true case _ => false };
        Assert.assertEq(expected = (1, 1), (List.count(isShrunk, issues), List.length(issues)))

    def bouncing(overflow: Overflow): Label.Label =
        heading("12345") |> Label.motionScale(1.2) |> Label.overflow(overflow)

    @Test
    def testBounceStopsAtTheFrame(): Unit \ {Assert, IO} =
        let p = place(112.0, 36.0, 4.0);
        Assert.assertEq(expected = 0, crossings(kit(fonts()), p, shrunk(6.0, p#rect), bouncing(Overflow.Contained)))

    @Test
    def testBounceCrossesTheFrameWhileMoving(): Unit \ {Assert, IO} =
        let p = place(112.0, 36.0, 4.0);
        Assert.assertEq(expected = 1, crossings(kit(fonts()), p, shrunk(6.0, p#rect), bouncing(Overflow.WhileMoving)))

    @Test
    def testVisibleStopsAtTheGivenPixels(): Unit \ {Assert, IO} =
        let p = place(112.0, 36.0, 4.0);
        let px = { left = 5.0, top = 5.0, right = 5.0, bottom = 5.0 };
        Assert.assertEq(expected = 0, crossings(kit(fonts()), p, grown(5.0, shrunk(6.0, p#rect)), bouncing(Overflow.Visible(px))))

    @Test
    def testUnneededVisibleIsReported(): Unit \ {Assert, IO} =
        let px = { left = 5.0, top = 5.0, right = 5.0, bottom = 5.0 };
        let label = heading("出す") |> Label.overflow(Overflow.Visible(px));
        Assert.assertEq(expected = UiIssue.UnusedOverflow("出す") :: Nil,
            Label.issuesOf(kit(fonts()), place(200.0, 60.0, 4.0), label))

    def xsOf(items: List[Render.PlacedItem]): List[Float64] = List.map(i -> i#at#x, items)

    /// 中央そろえの数は、同じ桁数なら値が変わっても置き場所が同じ。
    @Test
    def testNumberDoesNotMoveWhenDigitsChange(): Unit \ {Assert, IO} =
        let k = kit(fonts());
        let at = text -> xsOf(Label.inRect(k, place(200.0, 60.0, 4.0), Label.of(Role.Numeric, text) |> Label.align(TextAlign.Center)));
        Assert.assertEq(expected = at("1111"), at("8808"))

    @Test
    def testNothingIsDrawnWhenTheFrameFillsTheRect(): Unit \ {Assert, IO} =
        let p = place(20.0, 20.0, 10.0);
        let label = Label.of(Role.Body, "字");
        let k = kit(fonts());
        Assert.assertEq(expected = (0, UiIssue.TouchesFrame("字") :: Nil),
            (List.length(Label.inRect(k, p, label)), Label.issuesOf(k, p, label)))

    def isStyled(i: Render.PlacedItem): Bool = match i#item {
        case Render.Item.Styled(_) => true
        case _ => false
    }

    /// 背景にじかに置く字は影つき、面の上の字は飾りなし。
    @Test
    def testShadowOnlyOnBackground(): Unit \ {Assert, IO} =
        let k = Label.kit(TestLabelKit.ctx(), UiTheme.custom("t", 20.0, TestUiKit.palette()), fonts());
        let styled = on -> List.map(isStyled,
            Label.inRect(k, { rect = rect(0.0, 0.0, 200.0, 60.0), on = on, z = 0 }, Label.of(Role.Body, "字")));
        Assert.assertEq(expected = (true :: Nil, false :: Nil),
            (styled(Label.On.Background), styled(Label.On.Surface(Surface.Window))))

    @Test
    def testAtPointCentersTheVisibleGlyphs(): Unit \ {Assert, IO} =
        let items = Label.atPoint(kit(fonts()), { x = 300.0, y = 200.0 }, 0, Label.of(Role.Body, "はい。") |> Label.rich(Label.Rich.Off));
        let centre = Option.map(r -> r#position#x + r#size#x / 2.0, inkOf(items, TestLabelKit.metrics()));
        Assert.assertEq(expected = true, Option.exists(x -> Float64.abs(x - 300.0) <= 0.5, centre))

    /// 面の枠は theme の withFrame の値を引く。
    @Test
    def testSurfaceFrameOfTheThemeIsKeptClear(): Unit \ {Assert, IO} =
        let border = { left = 10.0, top = 10.0, right = 10.0, bottom = 10.0 };
        let k = Label.kit(TestLabelKit.ctx(), UiTheme.withFrame(Surface.Card, border, _ -> Nil, theme(20.0)), fonts());
        let card = rect(0.0, 0.0, 120.0, 50.0);
        let ink = inkOf(Label.inRect(k, { rect = card, on = Label.On.Surface(Surface.Card), z = 0 }, Label.of(Role.Body, long())), TestLabelKit.metrics());
        Assert.assertEq(expected = true, Option.exists(r -> isInside(r, shrunk(12.0, card)), ink))

    @Test
    def testNameOverOneLineIsReportedAsTruncated(): Unit \ {Assert, IO} =
        let label = Label.of(Role.Body, long()) |> Label.maxLines(1);
        Assert.assertEq(expected = UiIssue.Truncated(long()) :: Nil,
            Label.issuesOf(kit(fonts()), place(120.0, 200.0, 4.0), label))

    @Test
    def testUndeclaredCustomRoleIsReported(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = UiIssue.UnknownRole("price") :: Nil,
            Label.issuesOf(kit(fonts()), place(200.0, 60.0, 4.0), Label.of(Role.Custom("price"), "字")))

    @Test
    def testGuidesDrawThreeFrames(): Unit \ {Assert, IO} =
        let guides = Label.guidesOf(kit(fonts()), place(200.0, 60.0, 4.0), Label.of(Role.Body, "字"));
        Assert.assertEq(expected = 12, List.length(guides))
}
