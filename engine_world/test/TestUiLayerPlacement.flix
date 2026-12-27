// 層（影・縁・光）は枠の外へ描くだけで、字の位置・欲しい大きさ・収まり方を変えない。

mod TestUiLayerPlacement {

    use Ui.{Key, Node, Role, Surface, Size, Align}
    use TestLabelKit.{ctx, rect}

    /// 塗るだけの層。層あり・無しで描き方（Styled）はそろえる。
    def filled(): LayerStyle.LayerStyle = LayerStyle.of(LayerStyle.Layer.Fill(LayerStyle.Paint.Inherit) :: Nil)

    def themed(style: LayerStyle.LayerStyle): UiTheme.Theme =
        UiTheme.custom("t", 20.0, TestUiKit.palette()) |> UiTheme.withTextLayers(Role.Heading, style)

    def heavy(): LayerStyle.LayerStyle = LayerStyle.outlined(Color.rgb8(0, 0, 0), 5.0)

    def rowOf(align: Align): Node[String] =
        Ui.column(
            Ui.panel(Surface.Card, Ui.row(Ui.text(Role.Body, "目標") :: Ui.spacer() :: Ui.text(Role.Heading, "10,000") :: Nil)
                |> Ui.align(align)) |> Ui.key(Key.Name("card")) ::
            Ui.text(Role.Body, "次の行") :: Nil) |> Ui.width(Size.Px(400.0))

    /// 描いた字と箱の置き場所。
    def placed(style: LayerStyle.LayerStyle, align: Align): List[String] =
        let cfg = TestUiKit.configOf(themed(style), 640.0, 360.0);
        Ui.render(ctx(), cfg, rowOf(align), Ui.initial(), (_, _) -> Nil) |> List.filterMap(i -> match TestUiKit.glyphsOf(i#item) {
            case Some((text, _)) => Some("${text} ${i#at#x},${i#at#y}")
            case None => match i#item {
                case Render.Item.Box(b) => Some("box ${i#at#x},${i#at#y} ${b#size#x}x${b#size#y}")
                case _ => None
            }
        })

    @Test
    def testLayersMoveNothingInARowOnTheBaseline(): Unit \ Assert =
        Assert.assertEq(expected = placed(filled(), Align.Baseline), placed(heavy(), Align.Baseline))

    @Test
    def testLayersMoveNothingInACenteredRow(): Unit \ Assert =
        Assert.assertEq(expected = placed(filled(), Align.Center), placed(heavy(), Align.Center))

    def kit(style: LayerStyle.LayerStyle): Label.Kit = Label.kit(ctx(), themed(style), TestUiKit.fonts())

    /// 層の無い時の欲しい大きさぴったりの枠。
    def exactPlace(): Label.Place =
        let size = Label.sizeOf(kit(filled()), Label.On.Surface(Surface.Card), number());
        { rect = rect(100.0, 100.0, size#x, size#y), on = Label.On.Surface(Surface.Card), z = 0 }

    def number(): Label.Label = Label.of(Role.Heading, "1,234,567")

    def sizesOf(items: List[Render.PlacedItem]): List[Float64] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(t#fontSize)
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) => Some(t#fontSize)
            }
            case _ => None
        })

    @Test
    def testLayersDoNotShrinkOrCutATextInAnExactPlace(): Unit \ Assert =
        let found = style -> {
            let p = exactPlace();
            (Label.issuesOf(kit(style), p, number()), sizesOf(Label.inRect(kit(style), p, number())),
             Label.sizeOf(kit(style), Label.On.Surface(Surface.Card), number())#x)
        };
        Assert.assertEq(expected = found(filled()), found(heavy()))

    /// 点に置く字だけは、縁を含めて画面の内側へ寄せる。
    @Test
    def testATextAtAPointKeepsItsOutlineOnTheScreen(): Unit \ Assert =
        let leftOf = style ->
            Label.atPoint(kit(style), { x = 0.0, y = 100.0 }, 0, number() |> Label.align(Ui.TextAlign.Start))
                |> List.filterMap(i -> TestUiKit.glyphsOf(i#item) |> Option.map(_ -> i#at#x));
        Assert.assertEq(expected = List.map(x -> x + 5.0, leftOf(filled())), leftOf(heavy()))

    def solid(c: Color): LayerStyle.Rgba = { color = c, alpha = 1.0 }

    def white(): Color = Color.rgb8(255, 255, 255)

    def contrastLines(fill: LayerStyle.Paint): Int32 =
        let style = LayerStyle.of(LayerStyle.Layer.Fill(fill) :: Nil);
        let black = Color.rgb8(0, 0, 0);
        let palette = UiTheme.palette({ ground = white(), surface = white(), ink = black, accent = black });
        let t = UiTheme.custom("t", 20.0, palette) |> UiTheme.withTextLayers(Role.Body, style);
        List.count(line -> String.contains({substr = "の上の Body の明るさの比"}, line), UiTheme.check(t))

    /// 読みやすさは、層が塗る色で比べる。面と同じ色で塗れば知らせる。
    @Test
    def testContrastUsesTheFillColorOfTheLayers(): Unit \ Assert =
        Assert.assertEq(expected = (false, true),
                        (contrastLines(LayerStyle.Paint.Inherit) > 0, contrastLines(LayerStyle.Paint.Solid(solid(white()))) > 0))

    // ── 枠の線のある面 ──

    def framed(style: LayerStyle.LayerStyle): UiTheme.Theme =
        let border = { left = 2.0, top = 2.0, right = 2.0, bottom = 2.0 };
        themed(style) |> UiTheme.withFrame(Surface.Card, border, _ -> Nil)

    def frameOn(style: LayerStyle.LayerStyle, pad: Ui.Gap, child: Node[String]): (List[Render.PlacedItem], Rect2.Rect2) \ IO =
        let cfg = Ui.config(framed(style), TestLabelKit.fonts(), { size = { x = 640.0, y = 360.0 }, sizeClass = Display.SizeClass.Large });
        let root = Ui.column(Ui.panel(Surface.Card, child) |> Ui.padding(pad) |> Ui.key(Key.Name("card")) :: Nil)
            |> Ui.width(Size.Px(400.0));
        let state = TestUiKit.stepped(cfg, root);
        (Ui.render(ctx(), cfg, root, state, (_, _) -> Nil),
         Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0), Ui.rectOf(Key.Name("card"), state)))

    def isClearOfTheLine(child: Node[String]): Bool \ IO =
        let (items, panel) = frameOn(heavy(), Ui.Gap.None, child);
        Option.exists(ink -> TestLabelKit.isInside(ink, Rect2.grow(-3.0, panel)),
                      TestLabelKit.layeredInkOf(items, TestLabelKit.metrics()))

    @Test
    def testAnOutlineStaysOffTheFrameLineOfAPanel(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true, isClearOfTheLine(Ui.text(Role.Heading, "10,000")))

    @Test
    def testAnOutlineStaysOffTheFrameLineThroughANestedRow(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true,
                        isClearOfTheLine(Ui.column(Ui.row(Ui.text(Role.Heading, "10,000") :: Nil) :: Nil)))

    @Test
    def testLayersMoveNothingWhenTheFramedPaddingIsWideEnough(): Unit \ {Assert, IO} =
        let at = style -> {
            let (items, panel) = frameOn(style, Ui.Gap.Large, Ui.text(Role.Heading, "10,000"));
            (panel#size#y, items |> List.filterMap(i -> TestUiKit.glyphsOf(i#item) |> Option.map(_ -> (i#at#x, i#at#y))))
        };
        Assert.assertEq(expected = at(filled()), at(heavy()))

    // ── list の切り抜き ──

    def listOf(): Node[String] =
        Ui.column(
            (Ui.list("rows", 10, i -> Ui.text(Role.Heading, "${i}")) |> Ui.rowHeight(40.0) |> Ui.height(Size.Px(120.0))
                |> Ui.width(Size.Px(200.0))) :: Nil)

    /// 切り抜きが list の見える範囲から左・上・右・下へ広がった幅。
    def spreadAt(offset: Float64): List[List[Float64]] =
        let cfg = TestUiKit.configOf(themed(heavy()), 640.0, 360.0);
        let inputs = Ui.Internal.Reuse.inputsOf(cfg, Map#{ Key.Name("rows") => offset });
        let (cached, _) = Ui.Internal.Reuse.laidFor(inputs, TestUiKit.fonts(), listOf(), None);
        cached#arranged#boxes |> Vector.toList |> List.filterMap(box -> box#view |> Option.map(v ->
            v#clip#position#x - v#drawClip#position#x :: v#clip#position#y - v#drawClip#position#y ::
            v#drawClip#position#x + v#drawClip#size#x - v#clip#position#x - v#clip#size#x ::
            v#drawClip#position#y + v#drawClip#size#y - v#clip#position#y - v#clip#size#y :: Nil))

    /// 行の単位で送る list は範囲の外の行を作らないので、四方へ広げる。
    @Test
    def testTheClipOfAListWidensOnAllSides(): Unit \ Assert =
        let even = (5.0 :: 5.0 :: 5.0 :: 5.0 :: Nil) :: Nil;
        Assert.assertEq(expected = (even, even, even), (spreadAt(0.0), spreadAt(120.0), spreadAt(10000.0)))

    // ── 片側の影・押せる面・枠線の中の list ──

    def shadow(x: Float64, y: Float64, blur: Float64): LayerStyle.LayerStyle =
        LayerStyle.of(LayerStyle.Layer.Shadow({ offset = { x = x, y = y }, blur = blur, spread = 0.0,
                                                paint = solid(Color.rgb8(0, 0, 0)) }) ::
                      LayerStyle.Layer.Fill(LayerStyle.Paint.Inherit) :: Nil)

    def placedIn(style: LayerStyle.LayerStyle): (Float64, List[(Float64, Float64)]) \ IO =
        let (items, panel) = frameOn(style, Ui.Gap.None, Ui.text(Role.Heading, "10,000"));
        (panel#size#y, items |> List.filterMap(i -> TestUiKit.glyphsOf(i#item) |> Option.map(_ -> (i#at#x, i#at#y))))

    /// 右下へ落ちる影は、右と下だけを空ける。
    @Test
    def testAShadowToOneSideMakesRoomOnThatSideOnly(): Unit \ {Assert, IO} =
        let (plainHeight, plain) = placedIn(filled());
        let (height, shaded) = placedIn(shadow(6.0, 6.0, 0.0));
        Assert.assertEq(expected = (plain, true), (shaded, height > plainHeight and height - plainHeight <= 8.0))

    def pressed(chosen: Bool): Node[String] =
        Ui.column((Ui.button("10,000", "go") |> Ui.padding(Ui.Gap.None) |> Ui.key(Key.Name("b")) |> Ui.selected(chosen)) :: Nil)

    def buttonTheme(style: LayerStyle.LayerStyle): UiTheme.Theme =
        UiTheme.custom("t", 20.0, TestUiKit.palette()) |> UiTheme.withTextLayers(Role.Button, style)

    /// 押せる面は枠の線が無くても、選択の印の線の内側に縁を置く。
    @Test
    def testAnOutlineStaysOffTheSelectionMarkOfAPressableSurface(): Unit \ {Assert, IO} =
        let cfg = Ui.config(buttonTheme(heavy()), TestLabelKit.fonts(), { size = { x = 640.0, y = 360.0 }, sizeClass = Display.SizeClass.Large });
        let state = TestUiKit.stepped(cfg, pressed(true));
        let button = Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0), Ui.rectOf(Key.Name("b"), state));
        let items = Ui.render(ctx(), cfg, pressed(true), state, (_, _) -> Nil);
        Assert.assertEq(expected = true,
                        Option.exists(ink -> TestLabelKit.isInside(ink, Rect2.grow(-4.0, button)),
                                      TestLabelKit.layeredInkOf(items, TestLabelKit.metrics())))

    @Test
    def testSelectingAPressableSurfaceMovesNothing(): Unit \ Assert =
        let cfg = TestUiKit.configOf(buttonTheme(heavy()), 640.0, 360.0);
        let at = chosen -> Ui.rectOf(Key.Name("b"), TestUiKit.stepped(cfg, pressed(chosen))) |> Option.map(TestUiKit.text);
        Assert.assertEq(expected = at(false), at(true))

    @Test
    def testAnOutlineInAListStaysOffTheFrameLineAroundIt(): Unit \ {Assert, IO} =
        let list = Ui.list("rows", 3, i -> Ui.text(Role.Heading, "${i}")) |> Ui.rowHeight(40.0) |> Ui.height(Size.Px(120.0));
        let (items, panel) = frameOn(heavy(), Ui.Gap.None, list);
        let lefts = items |> List.filterMap(i -> match i#item {
            case Render.Item.Clipped(c) => Some(c#rect#position#x)
            case _ => None
        });
        Assert.assertEq(expected = (true, true),
                        (not List.isEmpty(lefts), List.forAll(x -> x >= panel#position#x + 2.0, lefts)))

    /// list の切り抜きは、先頭の行でなくテーマの一番広い層と、影のぼかしの裾まで広げる。
    def clipSpreadOf(style: LayerStyle.LayerStyle): List[Bool] =
        let cfg = TestUiKit.configOf(themed(style), 640.0, 360.0);
        let root = Ui.column((Ui.list("rows", 3, i -> Ui.text(if (i == 0) Role.Body else Role.Heading, "${i}"))
            |> Ui.rowHeight(40.0) |> Ui.height(Size.Px(200.0)) |> Ui.width(Size.Px(200.0))) :: Nil);
        let (cached, _) = Ui.Internal.Reuse.laidFor(Ui.Internal.Reuse.inputsOf(cfg, Map.empty()), TestUiKit.fonts(), root, None);
        cached#arranged#boxes |> Vector.toList |> List.filterMap(box -> box#view |> Option.map(v ->
            v#clip#position#x - v#drawClip#position#x >= 9.0))

    @Test
    def testTheClipOfAListCoversTheWidestLayersOfTheTheme(): Unit \ Assert =
        Assert.assertEq(expected = (true :: Nil, true :: Nil),
                        (clipSpreadOf(LayerStyle.outlined(Color.rgb8(0, 0, 0), 9.0)), clipSpreadOf(shadow(0.0, 0.0, 9.0))))

    /// 1 行も入らない list は行の途中まで送るので、上下へ広げない。
    @Test
    def testAListTooShortForOneRowDoesNotWidenUpOrDown(): Unit \ Assert =
        let cfg = TestUiKit.configOf(themed(heavy()), 640.0, 360.0);
        let root = Ui.column((Ui.list("rows", 3, i -> Ui.text(Role.Heading, "${i}"))
            |> Ui.rowHeight(40.0) |> Ui.height(Size.Px(20.0)) |> Ui.width(Size.Px(200.0))) :: Nil);
        let inputs = Ui.Internal.Reuse.inputsOf(cfg, Map#{ Key.Name("rows") => 30.0 });
        let (cached, _) = Ui.Internal.Reuse.laidFor(inputs, TestUiKit.fonts(), root, None);
        let spread = cached#arranged#boxes |> Vector.toList |> List.filterMap(box -> box#view |> Option.map(v ->
            (v#clip#position#y - v#drawClip#position#y, v#drawClip#size#y - v#clip#size#y)));
        Assert.assertEq(expected = (0.0, 0.0) :: Nil, spread)

    // ── 塗りの無い分は注釈に載せない ──

    @Test
    def testAnAnnotationListsASplitTextOnce(): Unit \ Assert =
        let cfg = TestUiKit.configOf(themed(heavy()), 640.0, 360.0);
        let items = Ui.render(ctx(), cfg, Ui.column(Ui.text(Role.Heading, "上\n下") :: Nil), Ui.initial(), (_, _) -> Nil);
        let names = Annotate.hits(_ -> None, rect(0.0, 0.0, 640.0, 360.0), items)
            |> List.filterMap(h -> if (h#kind == "text") Some(h#name) else None);
        Assert.assertEq(expected = "上" :: "下" :: Nil, names)
}
