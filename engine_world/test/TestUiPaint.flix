// 描く物の列。前後は面 → 中身 → 字 → 選択の印の順で、z は 0 から詰める。
// lint-view: 対象外 — 並びと重なりを数字で固定するための目印。画面に出す絵ではない。

mod TestUiPaint {

    use Ui.{Node, Key, Role, Surface}
    use TestUiKit.{box, flat}

    def atlas(name: String): FontAtlas =
        { textureName = name, fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0,
          glyphs = Map.empty() }

    def ctx(name: String): App.ViewCtx =
        {warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas(name), { x = 400.0, y = 300.0 })}

    def art(_: Key, r: Rect2.Rect2): List[Render.PlacedItem] =
        { at = r#position, item = RawDraw.box(r#size, Color.rgb8(1, 2, 3), 5) } ::
        { at = r#position, item = RawDraw.box(r#size, Color.rgb8(1, 2, 4), 6) } :: Nil

    def drawnIn(c: App.ViewCtx, theme: UiTheme.Theme, root: Node[String]): List[Render.PlacedItem] =
        let cfg = TestUiKit.configOf(theme, 400.0, 300.0);
        Ui.render(c, cfg, root, TestUiKit.stepped(cfg, root), art)

    def drawn(root: Node[String]): List[Render.PlacedItem] = drawnIn(ctx("a"), flat(), root)

    def zsOf(isWanted: Render.Item -> Bool, items: List[Render.PlacedItem]): List[Int32] =
        items |> List.filter(i -> isWanted(i#item)) |> List.map(i -> Render.zOf(i#item))

    def isText(i: Render.Item): Bool = match i {
        case _ => Option.nonEmpty(TestUiKit.glyphsOf(i))
    }

    def isBox(i: Render.Item): Bool = not isText(i)

    def lowest(zs: List[Int32]): Int32 = List.foldLeft(Int32.min, 1000000, zs)
    def highest(zs: List[Int32]): Int32 = List.foldLeft(Int32.max, -1, zs)

    def card(label: String): Node[String] = Ui.panel(Surface.Item, Ui.text(Role.Body, label))

    /// index の部品が今の選び（Ui.render は選びを持たないので、描く所へ直に渡す）。
    def focusedIn(theme: UiTheme.Theme, root: Node[String], index: Int32): List[Render.PlacedItem] =
        let cfg = TestUiKit.configOf(theme, 400.0, 300.0);
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let (arranged, _) = Ui.Internal.Arrange.arrange(Ui.Internal.Reuse.inputsOf(cfg, Map.empty()), fonts, root);
        Ui.Internal.Paint.itemsOf(ctx("a"), { theme = theme, fonts = fonts }, arranged, root, art, Some(index), Ui.Internal.Motion.still())

    /// 面 < 字 < 選択の印。印は後の兄弟より手前。
    @Test
    def testFaceThenTextThenMark(): Unit \ Assert =
        let items = focusedIn(flat(), Ui.column(card("あ") :: card("い") :: Nil), 1);
        let textTop = highest(zsOf(isText, items));
        let boxes = zsOf(isBox, items);
        Assert.assertEq(expected = (0, true, true), (lowest(boxes), lowest(zsOf(isText, items)) > 0, highest(boxes) > textTop))

    @Test
    def testLaterStackChildIsInFront(): Unit \ Assert =
        let items = drawn(Ui.stack(card("あ") :: card("い") :: Nil));
        let textZs = zsOf(isText, items);
        let faces = zsOf(isBox, items);
        Assert.assertEq(expected = true, highest(faces) > lowest(textZs))

    @Test
    def testCanvasZStartsFromZero(): Unit \ Assert =
        Assert.assertEq(expected = 0 :: 1 :: Nil, Sort.sortStable(zsOf(isBox, drawn(Ui.column(box("a", 10.0, 10.0) :: Nil)))))

    @Test
    def testManyRowsDoNotAddLevels(): Unit \ Assert =
        let many = n -> drawn(Ui.column(List.map(i -> card("${i}"), List.range(0, n))));
        let top = items -> highest(List.append(zsOf(isText, items), zsOf(isBox, items)));
        Assert.assertEq(expected = top(many(2)), top(many(200)))

    def atlasNames(items: List[Render.PlacedItem]): List[String] =
        items |> List.filterMap(i -> TestUiKit.glyphsOf(i#item) |> Option.map(snd))

    /// 字の表が替わった次のコマは、新しい表で描く（描く物は覚えない）。
    @Test
    def testNewAtlasIsUsedAtOnce(): Unit \ Assert =
        let root = card("あ");
        let cfg = TestUiKit.configOf(flat(), 400.0, 300.0);
        let state = TestUiKit.stepped(cfg, root);
        let before = atlasNames(Ui.render(ctx("a"), cfg, root, state, art));
        let after = atlasNames(Ui.render(ctx("b"), cfg, root, state, art));
        Assert.assertEq(expected = ("a" :: Nil, "b" :: Nil), (before, after))

    /// テーマが何も描かなくても、選択には枠が出る。
    @Test
    def testMarkWithoutThemeStillDraws(): Unit \ Assert =
        let theme = flat() |> UiTheme.withMark(_ -> Nil);
        let count = index -> List.length(focusedIn(theme, card("あ"), index));
        Assert.assertEq(expected = 1, count(0) - count(-1))

    /// 面の絵を差し替えたテーマでは、選択の枠は四角いまま（四辺の 4 本）。
    @Test
    def testMarkStaysSquareOnAReplacedFace(): Unit \ Assert =
        let theme = flat() |> UiTheme.withFrame(Surface.Item, { left = 0.0, top = 0.0, right = 0.0, bottom = 0.0 }, _ -> Nil);
        let count = index -> List.length(focusedIn(theme, card("あ"), index));
        Assert.assertEq(expected = 4, count(0) - count(-1))

    /// selected は枠でなく面の色 1 枚（今の選びの枠と見分けられる）。
    @Test
    def testSelectedIsATintNotAFrame(): Unit \ Assert =
        let count = sel -> List.length(drawnIn(ctx("a"), flat(), card("あ") |> Ui.selected(sel)));
        Assert.assertEq(expected = 1, count(true) - count(false))

    /// Numeric は数字の幅がそろった書体なら 1 つの字の部品のまま。
    @Test
    def testEvenDigitsStayOneItem(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(drawn(Ui.column(Ui.text(Role.Numeric, "1234") :: Nil))))

    /// State に無い木は、render がその場で並べる。
    @Test
    def testRenderArrangesAChangedTree(): Unit \ Assert =
        let cfg = TestUiKit.configOf(flat(), 400.0, 300.0);
        let state = TestUiKit.stepped(cfg, card("あ"));
        let items = Ui.render(ctx("a"), cfg, Ui.column(card("あ") :: card("い") :: Nil), state, art);
        Assert.assertEq(expected = 2, List.length(zsOf(isText, items)))

    @Test
    def testIssuesAreWarned(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let c = {warnOnce = WarnSink.collecting(buffer) | ctx("a")};
        let items = drawnIn(c, flat(), Ui.row(box("a", 300.0, 10.0) :: box("b", 300.0, 10.0) :: Nil));
        let drew = not List.isEmpty(items);
        Assert.assertEq(expected = (true, 1), (drew, List.length(WarnSink.collected(buffer))))
    }

    def pixelFonts(): UiFonts.Fonts \ Fs.FileRead =
        UiFonts.load(("t", "../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf") :: Nil) |> Result.getWithDefault(TestUiKit.fonts())

    def textTops(items: List[Render.PlacedItem]): List[Float64] =
        items |> List.filterMap(i -> if (isText(i#item)) Some(i#at#y) else None)

    /// PixelMplus10 の ascent は 0.9 em・descent は 0.2 em。20px の 1 行は高さ 22 で、基準の線は上端から 18。
    /// atlas の ascent は 12/16（20px で 15）なので、字を描く口へ渡す上端は 3。
    @Test
    def testTextIsDrawnFromTheBaseline(): Unit \ {Assert, IO} =
        let fonts = run { pixelFonts() } with Fs.FileRead.runWithIO;
        let cfg = Ui.config(flat(), fonts, { size = { x = 400.0, y = 300.0 }, sizeClass = Display.SizeClass.Large });
        let root = Ui.text(Role.Body, "A");
        let items = Ui.render(ctx("a"), cfg, root, TestUiKit.stepped(cfg, root), art);
        Assert.assertEq(expected = 3.0 :: Nil, textTops(items))

    /// 箱は (角の丸み, 濃さ)、多角形は (-1, 濃さ)。
    def shapes(items: List[Render.PlacedItem]): List[(Float64, Float64)] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Box(b) =>
                Some((Option.map(s -> DrawCmd.styleToSpec(s)#cornerRadius, b#style) |> Option.getWithDefault(0.0), b#alpha))
            case Render.Item.Poly(p) => Some((-1.0, p#alpha))
            case _ => None
        })

    @Test
    def testSelectedTintHasTheCornersOfTheFace(): Unit \ Assert =
        let items = drawn(Ui.panel(Surface.Item, Ui.none()) |> Ui.selected(true));
        Assert.assertEq(expected = (12.0, 1.0) :: (12.0, 0.3) :: Nil, shapes(items))

    /// テーマが面を多角形へ替えたら、選択の色も同じ多角形。
    @Test
    def testSelectedTintFollowsAReplacedFace(): Unit \ Assert =
        let face = f -> { at = f#rect#position,
                          item = Render.gradPolygon(
                              { pos = { x = 8.0, y = 0.0 }, color = Color.rgb8(9, 9, 9), alpha = 1.0 } ::
                              { pos = { x = 80.0, y = 0.0 }, color = Color.rgb8(9, 9, 9), alpha = 1.0 } ::
                              { pos = { x = 0.0, y = 40.0 }, color = Color.rgb8(9, 9, 9), alpha = 1.0 } :: Nil, 0) } :: Nil;
        let theme = UiTheme.withFace(_ -> Color.rgb8(9, 9, 9), face, flat());
        let items = drawnIn(ctx("a"), theme, Ui.panel(Surface.Item, Ui.none()) |> Ui.selected(true));
        let vertices = items |> List.filterMap(i -> match i#item {
            case Render.Item.Poly(p) => Some(List.length(p#vertices))
            case _ => None
        });
        Assert.assertEq(expected = ((-1.0, 1.0) :: (-1.0, 0.3) :: Nil, 3 :: 3 :: Nil), (shapes(items), vertices))

    /// 使えない部品の絵の濃さは、元の濃さに掛ける（置き換えない）。
    @Test
    def testDisabledCanvasMultipliesTheAlphaOfItsArt(): Unit \ Assert =
        let art = (_, r) ->
            { at = r#position, item = Render.fade(0.5, RawDraw.box(r#size, Color.rgb8(1, 2, 3), 0)) } ::
            { at = r#position, item = Render.fade(0.5, Render.text("x", atlas("a"), 16.0, 0)) } :: Nil;
        let root = Ui.canvas(Key.Name("c"), { x = 10.0, y = 10.0 }) |> Ui.enabled(false);
        let cfg = TestUiKit.configOf(flat(), 400.0, 300.0);
        let items = Ui.render(ctx("a"), cfg, root, TestUiKit.stepped(cfg, root), art);
        let alphas = items |> List.filterMap(i -> match i#item {
            case Render.Item.Box(b) => Some(b#alpha)
            case Render.Item.Text(t) => Some(t#alpha)
            case _ => None
        });
        Assert.assertEq(expected = 0.2 :: 0.2 :: Nil, alphas)
}
