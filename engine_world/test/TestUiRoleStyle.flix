// 役割の色と影: 色の勝ち負け・面の上の層・Custom の役割の大きさの段。

mod TestUiRoleStyle {

    use Ui.{Key, Node, Role, Surface, Size}
    use TestLabelKit.{ctx, rect}

    def red(): Color = Color.rgb8(255, 0, 0)

    def blue(): Color = Color.rgb8(0, 0, 255)

    def gray(): Color = Color.rgb8(128, 128, 128)

    /// 役割の層を何も持たないテーマ。
    def bare(): UiTheme.Theme = UiTheme.custom("t", 20.0, TestUiKit.palette())

    def inked(t: UiTheme.Theme): UiTheme.Theme =
        UiTheme.withInk(i -> if (i#flags#disabled) gray() else blue(), t)

    def solid(c: Color): LayerStyle.Rgba = { color = c, alpha = 1.0 }

    def gradient(): LayerStyle.LayerStyle =
        let ramp = { stops = (0.0, solid(red())) :: (1.0, solid(blue())) :: Nil,
                     direction = LayerStyle.Direction.Vertical, basis = LayerStyle.Basis.Line };
        LayerStyle.of(LayerStyle.Layer.Outline({ width = 3.0, paint = LayerStyle.Paint.Solid(solid(Color.rgb8(0, 0, 0))) }) ::
                      LayerStyle.Layer.Fill(LayerStyle.Paint.Gradient(ramp)) :: Nil)

    def outlined(): LayerStyle.LayerStyle = LayerStyle.outlined(Color.rgb8(0, 0, 0), 3.0)

    def graded(t: UiTheme.Theme): UiTheme.Theme = UiTheme.withTextLayers(Role.Body, gradient(), t)

    def config(t: UiTheme.Theme): Ui.Config = TestUiKit.configOf(t, 640.0, 360.0)

    def card(child: Node[String]): Node[String] =
        Ui.column(Ui.panel(Surface.Card, child) :: Nil)

    def drawnWith(t: UiTheme.Theme, state: Ui.State, root: Node[String]): List[Render.PlacedItem] =
        Ui.render(ctx(), config(t), root, state, (_, _) -> Nil)

    def drawn(t: UiTheme.Theme, root: Node[String]): List[Render.PlacedItem] =
        drawnWith(t, Ui.initial(), root)

    /// 字の描き方（下から順）。"plain" = 層なし・"gradient" = 層の色の段で塗る・"layered" = 層ありで字の色で塗る。
    def looksOf(items: List[Render.PlacedItem]): List[(String, String, Int32)] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(("plain", t#text, codeOf(t#tint)))
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) =>
                    let isRamp = List.exists(p -> match p#ink {
                        case LayerStyle.Ink.Ramp => true
                        case _ => false
                    }, LayerStyle.passesOf(s#style));
                    Some((if (isRamp) "gradient" else "layered", t#text, codeOf(t#tint)))
            }
            case _ => None
        })

    def codeOf(c: Color): Int32 =
        let part = v -> Float64.floor(v * 255.0 + 0.5) |> Float64.tryToInt32 |> Option.getWithDefault(0);
        part(c#r) * 65536 + part(c#g) * 256 + part(c#b)

    def spansLabel(): Label.Label =
        Label.spans(Role.Body, RichText.plain("残り") :: RichText.colored("12", red()) :: Nil, Nil)

    @Test
    def testTheInkOfTheThemeBeatsTheInkOfTheTextStyle(): Unit \ Assert =
        Assert.assertEq(expected = ("plain", "字", codeOf(blue())) :: Nil,
                        looksOf(drawn(inked(bare()), card(Ui.text(Role.Body, "字")))))

    @Test
    def testTheGradientOfTheLayersBeatsTheInkOfTheTheme(): Unit \ Assert =
        Assert.assertEq(expected = ("gradient", "字", codeOf(blue())) :: Nil,
                        looksOf(drawn(graded(inked(bare())), card(Ui.text(Role.Body, "字")))))

    @Test
    def testTheColorOfASpanBeatsTheGradient(): Unit \ Assert =
        Assert.assertEq(expected = ("layered", "残り", codeOf(blue())) :: ("layered", "12", codeOf(red())) ::
                            ("gradient", "残り", codeOf(blue())) :: ("layered", "12", codeOf(red())) :: Nil,
                        looksOf(drawn(graded(inked(bare())), card(Ui.label(spansLabel())))))

    @Test
    def testADisabledTextBeatsTheColorOfASpan(): Unit \ Assert =
        Assert.assertEq(expected = ("plain", "残り", codeOf(gray())) :: ("plain", "12", codeOf(gray())) :: Nil,
                        looksOf(drawn(inked(bare()), card(Ui.label(spansLabel()) |> Ui.enabled(false)))))

    @Test
    def testADisabledTextBeatsTheGradient(): Unit \ Assert =
        Assert.assertEq(expected = ("layered", "字", codeOf(gray())) :: Nil,
                        looksOf(drawn(graded(inked(bare())), card(Ui.text(Role.Body, "字") |> Ui.enabled(false)))))

    def labelLooks(t: UiTheme.Theme, label: Label.Label): List[String] =
        let k = Label.kit(ctx(), t, TestUiKit.fonts());
        let place = { rect = rect(0.0, 0.0, 200.0, 60.0), on = Label.On.Surface(Surface.Card), z = 0 };
        List.map(l -> { let (kind, _, _) = l; kind }, looksOf(Label.inRect(k, place, label)))

    @Test
    def testARoleWithLayersIsDecoratedOnASurface(): Unit \ Assert =
        let t = UiTheme.withTextLayers(Role.Body, outlined(), bare());
        let body = Label.of(Role.Body, "字");
        Assert.assertEq(expected = ("layered" :: Nil, "plain" :: Nil, "plain" :: Nil),
                        (labelLooks(t, body), labelLooks(bare(), body), labelLooks(t, body |> Label.rich(Label.Rich.Off))))

    def widthOn(t: UiTheme.Theme): Float64 =
        let k = Label.kit(ctx(), t, TestUiKit.fonts());
        (Label.sizeOf(k, Label.On.Surface(Surface.Card), Label.of(Role.Body, "字字")))#x

    @Test
    def testTheOutlineDoesNotWidenTheTextOnASurface(): Unit \ Assert =
        let t = UiTheme.withTextLayers(Role.Body, outlined(), bare());
        Assert.assertEq(expected = widthOn(bare()), widthOn(t))

    def solidProblems(style: LayerStyle.LayerStyle): Int32 =
        let isAboutSolid = line -> String.contains({substr = "Fill(Solid)"}, line);
        List.count(isAboutSolid, UiTheme.check(UiTheme.withTextLayers(Role.Body, style, bare())))

    @Test
    def testASolidFillInARoleLayerIsAProblemOfTheTheme(): Unit \ Assert =
        let filled = LayerStyle.of(LayerStyle.Layer.Fill(LayerStyle.Paint.Solid(solid(red()))) :: Nil);
        Assert.assertEq(expected = (1, 0, 0, 0),
                        (solidProblems(filled), solidProblems(gradient()), solidProblems(outlined()),
                         solidProblems(LayerStyle.shadowed())))

    /// sizes を大きさに持つ Custom の役割を足した時の、役割の数についての知らせ。
    def stepProblems(sizes: List[Float64]): Int32 =
        let styleOf = size -> { font = "t", size = size, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        let theme = sizes |> List.zip(List.range(0, List.length(sizes))) |> List.foldLeft((t, pair) -> {
            let (i, size) = pair;
            UiTheme.withText(Role.Custom("r${i}"), styleOf(size), t)
        }, bare());
        List.count(line -> String.contains({substr = "Custom の役割"}, line), UiTheme.check(theme))

    @Test
    def testCustomRolesAreCountedByStepsOfSize(): Unit \ Assert =
        let six = 13.5 :: 14.0 :: 15.0 :: 20.0 :: 25.0 :: 27.0 :: 30.0 :: 34.0 :: 36.0 :: Nil;
        Assert.assertEq(expected = (0, 1), (stepProblems(six), stepProblems(48.0 :: six)))

    @Test
    def testASizeTenPercentLargerStaysInTheSameStep(): Unit \ Assert =
        let five = 20.0 :: 30.0 :: 40.0 :: 50.0 :: 60.0 :: Nil;
        Assert.assertEq(expected = (0, 1), (stepProblems(10.0 :: 11.0 :: five), stepProblems(10.0 :: 11.1 :: five)))

    def tintsOf(items: List[Render.PlacedItem]): List[Int32] =
        List.map(l -> { let (_, _, tint) = l; tint }, looksOf(items))

    @Test
    def testChangingOnlyTheInkDrawsTheNewColor(): Unit \ Assert =
        let root = card(Ui.text(Role.Body, "字"));
        let before = Ui.arrange(config(inked(bare())), root, Ui.initial());
        let after = UiTheme.withInk(_ -> red(), bare());
        Assert.assertEq(expected = codeOf(red()) :: Nil, tintsOf(drawnWith(after, before, root)))

    @Test
    def testChangingOnlyTheLayersRedrawsWithoutMoving(): Unit \ Assert =
        let root = card(Ui.text(Role.Body, "字") |> Ui.key(Key.Name("t")));
        let plain = bare();
        let edged = UiTheme.withTextLayers(Role.Body, outlined(), plain);
        let before = Ui.arrange(config(plain), root, Ui.initial());
        let heightIn = s -> Ui.rectOf(Key.Name("t"), s) |> Option.map(r -> r#size#y);
        let after = Ui.arrange(config(edged), root, before);
        let kinds = List.map(l -> { let (kind, _, _) = l; kind }, looksOf(drawnWith(edged, before, root)));
        Assert.assertEq(expected = (false, "layered" :: Nil), (heightIn(before) != heightIn(after), kinds))

    @Test
    def testChangingOnlyTheColorOfTheLayersRedraws(): Unit \ Assert =
        let root = card(Ui.text(Role.Body, "字"));
        let edged = UiTheme.withTextLayers(Role.Body, outlined(), bare());
        let before = Ui.arrange(config(edged), root, Ui.initial());
        let next = UiTheme.withTextLayers(Role.Body, gradient(), bare());
        let kinds = List.map(l -> { let (kind, _, _) = l; kind }, looksOf(drawnWith(next, before, root)));
        Assert.assertEq(expected = "gradient" :: Nil, kinds)

    @Test
    def testADisabledLabelBeatsTheGradient(): Unit \ Assert =
        let label = Label.of(Role.Body, "字") |> Label.enabled(false);
        Assert.assertEq(expected = ("layered", "字", codeOf(gray())) :: Nil,
                        looksOf(drawn(graded(inked(bare())), card(Ui.label(label)))))

    @Test
    def testTheColorOfASpanBeatsASolidFill(): Unit \ Assert =
        let filled = LayerStyle.of(LayerStyle.Layer.Fill(LayerStyle.Paint.Solid(solid(gray()))) :: Nil);
        let t = UiTheme.withTextLayers(Role.Body, filled, inked(bare()));
        Assert.assertEq(expected = ("layered", "残り", codeOf(blue())) :: ("layered", "12", codeOf(red())) :: Nil,
                        looksOf(drawn(t, card(Ui.label(spansLabel())))))

    /// 塗りのある描く物の字（影と縁だけを敷く分は数えない）。
    def filledTexts(items: List[Render.PlacedItem]): List[String] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(t#text)
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) => if (TestLabelKit.isUnderlay(s#style)) None else Some(t#text)
            }
            case _ => None
        })

    /// 半透明の親の中では、重ねて描くと濃くなる。
    def faded(child: Node[String]): List[String] =
        let half = { offset = { x = 0.0, y = 0.0 }, rotate = 0.0, scale = 1.0, opacity = 0.5 };
        filledTexts(drawn(graded(inked(bare())), card(child |> Ui.transform(half))))

    @Test
    def testADisabledTextInAFadedParentIsDrawnOnce(): Unit \ Assert =
        Assert.assertEq(expected = "字" :: Nil, faded(Ui.text(Role.Body, "字") |> Ui.enabled(false)))

    @Test
    def testASpanColorInAFadedParentIsDrawnOnce(): Unit \ Assert =
        Assert.assertEq(expected = "残り" :: "12" :: Nil, faded(Ui.label(spansLabel())))

    // ── 影と縁を先に敷く ──

    /// 描く物の順の (字, 塗りがあるか) と、層を描く回数の合計。
    def orderOf(style: LayerStyle.LayerStyle, label: Label.Label): (List[(String, Bool)], Int32) =
        let items = drawn(UiTheme.withTextLayers(Role.Body, style, bare()), card(Ui.label(label)));
        let found = items |> List.filterMap(i -> match i#item {
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) =>
                    Some(((t#text, not TestLabelKit.isUnderlay(s#style)), List.length(LayerStyle.passesOf(s#style))))
            }
            case _ => None
        });
        (List.map(fst, found), List.sumWith(snd, found))

    def twoLines(): Label.Label = Label.of(Role.Body, "上\n下")

    def boldLabel(): Label.Label = Label.spans(Role.Body, RichText.strong("太") :: Nil, Nil)

    /// 描く回数は、行ごとに全部の層を描く時と同じ。
    @Test
    def testEveryOutlineGoesUnderEveryFillOfAText(): Unit \ Assert =
        Assert.assertEq(expected = (("上", false) :: ("下", false) :: ("上", true) :: ("下", true) :: Nil,
                                    2 * List.length(LayerStyle.passesOf(outlined()))),
                        orderOf(outlined(), twoLines()))

    @Test
    def testBothStrikesOfABoldRunFollowTheSameOrder(): Unit \ Assert =
        Assert.assertEq(expected = (("太", false) :: ("太", false) :: ("太", true) :: ("太", true) :: Nil,
                                    2 * List.length(LayerStyle.passesOf(outlined()))),
                        orderOf(outlined(), boldLabel()))

    @Test
    def testAOneRunTextIsOneItem(): Unit \ Assert =
        Assert.assertEq(expected = (("字", true) :: Nil, List.length(LayerStyle.passesOf(outlined()))),
                        orderOf(outlined(), Label.of(Role.Body, "字")))

    /// 塗りの無い形は分けない。
    @Test
    def testAHollowStyleIsNotSplit(): Unit \ Assert =
        let hollow = LayerStyle.of(LayerStyle.Layer.Outline({ width = 3.0, paint = LayerStyle.Paint.Inherit }) :: Nil);
        Assert.assertEq(expected = (("上", false) :: ("下", false) :: Nil, 2), orderOf(hollow, twoLines()))
}
