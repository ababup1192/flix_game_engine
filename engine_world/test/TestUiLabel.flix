// Ui の部品の字（Ui.text・Ui.label）が、Label の組版で置かれること。

mod TestUiLabel {

    use Ui.{Align, Key, Node, Role, Surface}
    use TestLabelKit.{ctx, fonts, inkOf, metrics, rect}

    def theme(): UiTheme.Theme = UiTheme.custom("t", 20.0, TestUiKit.palette())

    def configOf(t: UiTheme.Theme, f: UiFonts.Fonts, w: Float64): Ui.Config =
        Ui.config(t, f, { size = { x = w, y = 720.0 }, sizeClass = Display.SizeClass.Large })

    def art(_: Key, _: Rect2.Rect2): List[Render.PlacedItem] = Nil

    def drawn(cfg: Ui.Config, root: Node[String]): List[Render.PlacedItem] =
        Ui.render(ctx(), cfg, root, TestUiKit.stepped(cfg, root), art)

    def texts(items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        List.filter(i -> Option.nonEmpty(TestUiKit.glyphsOf(i#item)), items)

    def textOf(i: Render.PlacedItem): String =
        TestUiKit.glyphsOf(i#item) |> Option.map(fst) |> Option.getWithDefault("")

    def long(): String = "とても長い説明の文で、どんな幅の画面でも枠の中へ収まらなければならない。これは二つ目の文。"

    def card(k: String, child: Node[msg]): Node[msg] = Ui.panel(Surface.Card, child) |> Ui.key(Key.Name(k))

    /// 長い文・一番大きい数・場所取りを超える数。
    def crowded(): Node[String] =
        let reserved = Label.of(Role.Numeric, "123456789012") |> Label.reserve({ text = "999", scale = 1.0 });
        Ui.row(card("a", Ui.text(Role.Body, long())) :: card("b", Ui.text(Role.Numeric, "999999999999999")) ::
               card("c", Ui.label(reserved)) :: card("d", Ui.oneLine(Role.Heading, long())) :: Nil)

    def overlaps(a: Rect2.Rect2, b: Rect2.Rect2): Bool =
        a#position#x < b#position#x + b#size#x - 0.5 and b#position#x < a#position#x + a#size#x - 0.5 and
        a#position#y < b#position#y + b#size#y - 0.5 and b#position#y < a#position#y + a#size#y - 0.5

    /// 字の絵ごとに、入っている面がちょうど 1 つ（面の線から 2px 内側）で、他の字の絵と重ならない事。
    def violations(w: Float64): List[String] \ IO =
        let cfg = configOf(theme(), fonts(), w);
        let root = crowded();
        let state = TestUiKit.stepped(cfg, root);
        let face = metrics();
        let items = texts(Ui.render(ctx(), cfg, root, state, art));
        let inks = List.filterMap(i -> inkOf(i :: Nil, face) |> Option.map(r -> (textOf(i), r)), items);
        let panels = List.filterMap(k -> Ui.rectOf(Key.Name(k), state) |> Option.map(r -> (k, Rect2.grow(-2.0, r))),
                                    "a" :: "b" :: "c" :: "d" :: Nil);
        let holding = ink -> List.filter(p -> TestLabelKit.isInside(ink, snd(p)), panels) |> List.map(fst);
        let owners = List.map(p -> holding(snd(p)), inks);
        let missing = List.filter(k -> not List.memberOf(k :: Nil, owners), "a" :: "b" :: "c" :: "d" :: Nil)
            |> List.map(k -> "w=${w}: ${k} の字が無い");
        let outside = inks |> List.filter(p -> List.length(holding(snd(p))) != 1)
            |> List.map(p -> "w=${w}: ${fst(p)} が枠の外 ${TestUiKit.text(snd(p))} panels=${List.map(q -> TestUiKit.text(snd(q)), panels)} ${UiCheck.issuesOf(cfg, root)}");
        let boxes = List.toVector(inks);
        let crossed = List.range(0, Vector.length(boxes)) |> List.flatMap(i ->
            List.range(i + 1, Vector.length(boxes)) |> List.filterMap(j -> {
                let (a, ra) = Vector.get(i, boxes);
                let (b, rb) = Vector.get(j, boxes);
                if (overlaps(ra, rb)) Some("w=${w}: ${a} と ${b} が重なる") else None
            }));
        List.flatten(missing :: outside :: crossed :: Nil)

    @Test
    def testLongTextsAndBigNumbersStayInTheirFrames(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Nil, List.flatMap(violations, 1280.0 :: 640.0 :: 360.0 :: Nil))

    def placed(items: List[Render.PlacedItem]): List[(String, Float64, Float64)] =
        List.map(i -> (textOf(i), i#at#x, i#at#y), texts(items))

    /// Ui の部品の字は、同じ矩形へ手で置いた Label と同じ所に出る。
    @Test
    def testAUiPartDrawsWhereAHandPlacedLabelDoes(): Unit \ {Assert, IO} =
        let f = fonts();
        let cfg = configOf(theme(), f, 640.0);
        let label = Label.of(Role.Body, "設定を変える");
        let root = Ui.column(Ui.label(label) |> Ui.key(Key.Name("l")) :: Nil) |> Ui.align(Align.Start);
        let state = TestUiKit.stepped(cfg, root);
        let ui = placed(Ui.render(ctx(), cfg, root, state, art));
        let spot = Ui.rectOf(Key.Name("l"), state) |> Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0));
        let hand = placed(Label.inRect(Label.kit(ctx(), theme(), f), { rect = spot, on = Label.On.Background, z = 0 }, label));
        Assert.assertEq(expected = (false, ui), (List.isEmpty(ui), hand))

    def widthOf(label: Label.Label): Float64 \ IO =
        let cfg = configOf(theme(), fonts(), 640.0);
        let root = Ui.column(Ui.label(label) |> Ui.key(Key.Name("l")) :: Nil) |> Ui.align(Align.Start);
        Ui.rectOf(Key.Name("l"), TestUiKit.stepped(cfg, root)) |> Option.map(r -> r#size#x) |> Option.getWithDefault(0.0)

    @Test
    def testReserveKeepsTheSizeWhileTheNumberChanges(): Unit \ {Assert, IO} =
        let reserved = n -> Label.of(Role.Numeric, n) |> Label.reserve({ text = "999999", scale = 1.0 });
        let widest = widthOf(Label.of(Role.Numeric, "999999"));
        Assert.assertEq(expected = (widest, widest), (widthOf(reserved("5")), widthOf(reserved("123456"))))

    /// 文字送りは、全部の文で置いた場所のまま先頭から出る。
    @Test
    def testVisibleShowsTheHeadWithoutMovingIt(): Unit \ {Assert, IO} =
        let cfg = configOf(theme(), fonts(), 640.0);
        let of = l -> placed(drawn(cfg, Ui.label(l)));
        let full = of(Label.of(Role.Body, "はじめまして"));
        let head = of(Label.of(Role.Body, "はじめまして") |> Label.visible(2));
        Assert.assertEq(expected = List.map(p -> { let (_, x, y) = p; ("はじ", x, y) }, full), head)

    def tintsOf(items: List[Render.PlacedItem]): List[(String, Int32, Int32, Int32)] =
        let rgb = (t, c) -> (t, Float64.floor(c#r * 255.0 + 0.5) |> whole, Float64.floor(c#g * 255.0 + 0.5) |> whole,
                             Float64.floor(c#b * 255.0 + 0.5) |> whole);
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(rgb(t#text, t#tint))
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) => Some(rgb(t#text, t#tint))
            }
            case _ => None
        })

    def whole(v: Float64): Int32 = Float64.tryToInt32(v) |> Option.getWithDefault(-1)

    @Test
    def testTheInkOfARoleIsUsed(): Unit \ {Assert, IO} =
        let t = theme();
        let body = { font = "t", size = 20.0, lineHeight = 1.4, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Accent };
        let cfg = configOf(UiTheme.withText(Role.Body, body, t), fonts(), 640.0);
        Assert.assertEq(expected = ("色", 255, 196, 64) :: Nil, tintsOf(drawn(cfg, Ui.text(Role.Body, "色"))))

    /// 1 行の中で色が変わる字は、続きの位置から次の色で出る。
    @Test
    def testSpansChangeTheColorInsideOneLine(): Unit \ {Assert, IO} =
        let spans = RichText.plain("残り") :: RichText.colored("12", Color.rgb8(255, 0, 0)) :: Nil;
        let cfg = configOf(theme(), fonts(), 640.0);
        // 背景にじかの字は影が付くので、先に敷く影の分は外して見る。
        let isFill = i -> match i#item {
            case Render.Item.Styled(st) => not TestLabelKit.isUnderlay(st#style)
            case _ => true
        };
        let items = List.filter(isFill, drawn(cfg, Ui.label(Label.spans(Role.Body, spans, Nil))));
        let xs = List.map(i -> i#at#x, texts(items));
        let step = match xs {
            case a :: b :: Nil => b - a
            case _ => 0.0
        };
        Assert.assertEq(expected = (("残り", 238, 238, 240) :: ("12", 255, 0, 0) :: Nil, true),
                        (tintsOf(items), step >= 39.0 and step <= 41.0))

    def heightWith(t: UiTheme.Theme): Float64 \ IO =
        let cfg = configOf(t, fonts(), 640.0);
        let root = Ui.column(Ui.text(Role.Body, "漢字") |> Ui.key(Key.Name("l")) :: Nil) |> Ui.align(Align.Start);
        Ui.rectOf(Key.Name("l"), TestUiKit.stepped(cfg, root)) |> Option.map(r -> r#size#y) |> Option.getWithDefault(0.0)

    /// 何も書かない部品の高さは字の種類の高さで切り（影の分を含む）、Line は行の高さ。
    @Test
    def testTheTextBoxChoosesTheHeightOfAPart(): Unit \ {Assert, IO} =
        let body = { font = "t", size = 20.0, lineHeight = 2.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        let loose = UiTheme.withText(Role.Body, body, theme());
        let lined = UiTheme.withTextBox(Role.Body, Ui.TextBox.Line, loose);
        Assert.assertEq(expected = (true, 40.0), (heightWith(loose) < 40.0, heightWith(lined)))

    /// 下へ出る字（Quit の Q や p）があっても、並んだボタンの高さはそろう。
    @Test
    def testButtonsInARowShareTheirHeight(): Unit \ {Assert, IO} =
        let root = Ui.row((Ui.button("Quit", "q") |> Ui.key(Key.Name("q"))) :: (Ui.button("Back", "b") |> Ui.key(Key.Name("b"))) :: Nil);
        let state = TestUiKit.stepped(configOf(UiTheme.custom("t", 20.0, TestUiKit.palette()), fonts(), 640.0), root);
        let height = name -> Ui.rectOf(Key.Name(name), state) |> Option.map(r -> r#size#y);
        Assert.assertEq(expected = height("b"), height("q"))

    /// ドット絵のテーマは、どの幅でも字の座標が整数。
    @Test
    def testPixelThemeTextSitsOnWholePixels(): Unit \ {Assert, IO} =
        let t = UiTheme.customPixel("t", 10.0, TestUiKit.palette());
        let f = fonts();
        let found = List.map(w -> texts(drawn(configOf(t, f, w), crowded())), 1280.0 :: 640.0 :: 360.0 :: Nil);
        let fractional = List.flatten(found)
            |> List.filter(i -> i#at#x != Float64.floor(i#at#x) or i#at#y != Float64.floor(i#at#y))
            |> List.map(textOf);
        Assert.assertEq(expected = (true, Nil), (List.forAll(items -> not List.isEmpty(items), found), fractional))
}
