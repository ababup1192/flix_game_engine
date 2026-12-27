// 短い口: card・withBox・box・textAlign。

mod TestUiShortWays {

    import java.lang.Throwable
    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.System

    use Ui.{Gap, Key, Node, Role, Size, Surface, TextAlign, Variant}
    use Ui.Internal.Reuse
    use TestUiKit.{box, flat}

    def themed(padding: Float64, gap: Float64): UiTheme.Theme =
        flat() |> UiTheme.withBox("stat", {padding = Gap.Px(padding), gap = Gap.Px(gap) | UiTheme.box()})

    def config(theme: UiTheme.Theme): Ui.Config = TestUiKit.configOf(theme, 640.0, 360.0)

    def pair(): Node[String] = Ui.column(box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: Nil)

    def placed(theme: UiTheme.Theme, root: Node[String]): List[String] =
        let state = TestUiKit.stepped(config(theme), root);
        List.map(k -> "${Option.map(TestUiKit.text, Ui.rectOf(Key.Name(k), state))}", "a" :: "b" :: Nil)

    def screen(child: Node[String]): Node[String] = Ui.column(child :: Nil)

    def byHand(padding: Float64, gap: Float64): Node[String] =
        screen(Ui.panel(Surface.Card, Ui.gap(Gap.Px(gap), pair())) |> Ui.padding(Gap.Px(padding)))

    def issues(theme: UiTheme.Theme, root: Node[String]): List[UiCheck.UiIssue] =
        fst(Reuse.cachedFor(config(theme), root, None))#arranged#issues

    @Test
    def testACardTakesItsPaddingAndGapFromTheTheme(): Unit \ Assert =
        Assert.assertEq(expected = placed(flat(), byHand(8.0, 6.0)),
                        placed(themed(8.0, 6.0), screen(Ui.card("stat", pair()))))

    @Test
    def testPaddingAndGapOnTheNodeWinOverTheBox(): Unit \ Assert =
        let root = screen(Ui.card("stat", Ui.gap(Gap.Px(2.0), pair())) |> Ui.padding(Gap.Px(3.0)));
        Assert.assertEq(expected = placed(flat(), byHand(3.0, 2.0)), placed(themed(8.0, 6.0), root))

    /// 面の直下の並びにだけ効き、その中の並びはテーマの空きのまま。
    @Test
    def testTheGapOfABoxDoesNotReachDeeper(): Unit \ Assert =
        let deep = Ui.column(pair() :: Nil);
        Assert.assertEq(expected = placed(flat(), byHand(8.0, 0.0)),
                        placed(themed(8.0, 6.0), screen(Ui.card("stat", deep))))

    @Test
    def testABoxAppliesToAnyPanelOfThatName(): Unit \ Assert =
        let item = Ui.panel(Surface.Item, pair()) |> Ui.variant(Variant.Custom("stat"));
        Assert.assertEq(expected = placed(flat(), byHand(8.0, 6.0)), placed(themed(8.0, 6.0), screen(item)))

    @Test
    def testACardWithoutABoxIsReported(): Unit \ Assert =
        let root = screen(Ui.card("stta", pair()));
        Assert.assertEq(expected = (true, false),
            (List.exists(i -> i == UiCheck.UiIssue.UnknownBox("stta"), issues(themed(8.0, 6.0), root)),
             List.exists(i -> i == UiCheck.UiIssue.UnknownBox("stat"), issues(themed(8.0, 6.0), screen(Ui.card("stat", pair()))))))

    /// 名前を付けただけの面は知らせない。
    @Test
    def testAPanelWithACustomVariantIsNotReported(): Unit \ Assert =
        let root = screen(Ui.panel(Surface.Card, pair()) |> Ui.variant(Variant.Custom("face")));
        Assert.assertEq(expected = Nil, issues(flat(), root))

    def reusedAfter(before: UiTheme.Theme, after: UiTheme.Theme): Bool =
        let root = screen(Ui.card("stat", pair()));
        let (first, _) = Reuse.cachedFor(config(before), root, None);
        snd(Reuse.cachedFor(config(after), root, Some(first))) == Reuse.Outcome.Reused

    @Test
    def testEveryBoxFieldRearranges(): Unit \ Assert =
        Assert.assertEq(expected = (true, false, false),
            (reusedAfter(themed(8.0, 6.0), themed(8.0, 6.0)), reusedAfter(themed(8.0, 6.0), themed(9.0, 6.0)),
             reusedAfter(themed(8.0, 6.0), themed(8.0, 7.0))))

    /// 使い回した結果が、初めから並べた時と同じ置き場所と字の位置になる。
    def isLikeFresh(theme: UiTheme.Theme, first: Node[String], second: Node[String]): Bool =
        let shown = cached -> Vector.toList(cached#arranged#boxes) |> List.map(b ->
            "${b#rect#position#x},${b#rect#position#y},${b#rect#size#x},${b#rect#size#y}," +
            "${Option.map(t -> List.map(p -> (p#x, p#baseline), t#puts), b#text)}");
        let (before, _) = Reuse.cachedFor(config(theme), first, None);
        let (again, _) = Reuse.cachedFor(config(theme), second, Some(before));
        let (fresh, _) = Reuse.cachedFor(config(theme), second, None);
        shown(again) == shown(fresh)

    def fixed(n: Node[String]): Node[String] = n |> Ui.width(Size.Px(200.0)) |> Ui.height(Size.Px(80.0))

    @Test
    def testANewNameOfAPanelRearranges(): Unit \ Assert =
        let card = name -> screen(fixed(Ui.panel(Surface.Card, pair()) |> Ui.variant(Variant.Custom(name))));
        Assert.assertEq(expected = true, isLikeFresh(themed(8.0, 6.0), card("off"), card("stat")))

    /// カードの中の固定の箱だけを並べ直しても、面の空きと外のそろえが残る。
    @Test
    def testPartialRearrangeKeepsTheGapOfTheBox(): Unit \ Assert =
        let card = w -> screen(Ui.card("stat", fixed(Ui.column(box("a", w, 10.0) :: box("b", 10.0, 10.0) :: Nil))));
        Assert.assertEq(expected = true, isLikeFresh(themed(8.0, 6.0), card(10.0), card(20.0)))

    def word(s: String): Node[String] = Ui.text(Role.Body, s) |> Ui.width(Size.Px(100.0))

    def textXs(root: Node[String]): List[List[Float64]] =
        let cached = fst(Reuse.cachedFor(config(flat()), root, None));
        Vector.toList(cached#arranged#boxes) |> List.filterMap(b -> Option.map(t -> List.map(p -> p#x, t#puts), b#text))

    def aligned(a: TextAlign): Node[String] = word("字") |> Ui.textAlign(a)

    @Test
    def testTextAlignReachesEveryTextInside(): Unit \ Assert =
        let both = Ui.textAlign(TextAlign.End, Ui.column(word("字") :: Ui.row(word("字") :: Nil) :: Nil));
        let each = Ui.column(aligned(TextAlign.End) :: Ui.row(aligned(TextAlign.End) :: Nil) :: Nil);
        Assert.assertEq(expected = (textXs(each), false),
                        (textXs(both), textXs(both) == textXs(Ui.column(word("字") :: Ui.row(word("字") :: Nil) :: Nil))))

    @Test
    def testTheNearerTextAlignWins(): Unit \ Assert =
        let root = Ui.textAlign(TextAlign.End, Ui.column(Ui.textAlign(TextAlign.Center, Ui.column(word("字") :: Nil)) :: Nil));
        let written = Ui.textAlign(TextAlign.End, Ui.column(
            (Ui.label(Label.align(TextAlign.Center, Label.of(Role.Body, "字"))) |> Ui.width(Size.Px(100.0))) :: Nil));
        let center = textXs(aligned(TextAlign.Center));
        Assert.assertEq(expected = (center, center), (textXs(root), textXs(written)))

    @Test
    def testANewTextKeepsTheAlignOfItsParent(): Unit \ Assert =
        let root = s -> screen(Ui.textAlign(TextAlign.End, fixed(Ui.column(word(s) :: Nil))));
        Assert.assertEq(expected = true, isLikeFresh(flat(), root("1"), root("22")))

    // ── image ──

    /// "icon" だけが 40 × 20 の絵として引ける。
    def infoOf(name: String): Option[GameEngine.TextureInfo] =
        if (name == "icon") Some({ id = GpuHandle.wrapTextureId(1), width = 40.0, height = 20.0 }) else None

    def picture(): Node[String] = Ui.image("icon", { x = 30.0, y = 30.0 }) |> Ui.key(Key.Name("a"))

    def itemsOf(root: Node[String]): List[Render.PlacedItem] =
        Ui.render(TestLabelKit.ctx(), config(flat()), root, Ui.initial(), (_, _) -> Nil)

    def drawn(items: List[Render.PlacedItem]): List[String] =
        fst(Render.drawWith(infoOf, items)) |> List.map(d -> "${d}")

    def expectedAt(x: Float64, y: Float64, k: Float64): List[String] =
        drawn({ at = { x = x, y = y }, item = Render.scaled(k, Render.sprite("icon", 0)) } :: Nil)

    def plainOf(items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.filter(i -> match i#item {
            case Render.Item.Sprite(_) => true
            case Render.Item.Clipped(_) => true
            case _ => false
        })

    @Test
    def testAnImageTakesItsSizeAndKeepsTheRatioInTheMiddle(): Unit \ Assert =
        let root = Ui.column(Ui.row(picture() :: Nil) :: Nil);
        let rect = Ui.rectOf(Key.Name("a"), TestUiKit.stepped(config(flat()), root)) |> Option.map(TestUiKit.text);
        Assert.assertEq(expected = (Some("0.0,0.0 30.0x30.0"), expectedAt(15.0, 15.0, 0.75)),
                        (rect, drawn(plainOf(itemsOf(root)))))

    /// 切り抜きの中の絵も比を保つ（clip の道は 1 個ずつ作る）。
    @Test
    def testAFittedSpriteInsideAClipKeepsTheRatio(): Unit \ Assert =
        let fitted = Render.fitted({ x = 30.0, y = 30.0 }, Render.sprite("icon", 0));
        let clip = { position = { x = 0.0, y = 0.0 }, size = { x = 100.0, y = 100.0 } };
        let got = fst(Render.drawWith(infoOf, { at = { x = 15.0, y = 15.0 }, item = Render.clipped(clip, fitted) } :: Nil));
        let want = fst(Render.drawWith(infoOf,
            { at = { x = 15.0, y = 15.0 }, item = Render.clipped(clip, Render.scaled(0.75, Render.sprite("icon", 0))) } :: Nil));
        Assert.assertEq(expected = List.map(d -> "${d}", want), List.map(d -> "${d}", got))

    @Test
    def testAFittedSpriteKeepsLaterScaling(): Unit \ Assert =
        let item = Render.fitted({ x = 30.0, y = 30.0 }, Render.sprite("icon", 0)) |> Render.scaled(2.0);
        Assert.assertEq(expected = expectedAt(1.0, 2.0, 1.5), drawn({ at = { x = 1.0, y = 2.0 }, item = item } :: Nil))

    /// 寸法を引けない絵は等倍のまま渡し、描き手の知らせに任せる。
    @Test
    def testAFittedSpriteOfAnUnknownTextureIsLeftAsItIs(): Unit \ Assert =
        let item = Render.fitted({ x = 30.0, y = 30.0 }, Render.sprite("typo", 0));
        Assert.assertEq(expected = drawn({ at = { x = 1.0, y = 2.0 }, item = Render.sprite("typo", 0) } :: Nil),
                        drawn({ at = { x = 1.0, y = 2.0 }, item = item } :: Nil))

    @Test
    def testADisabledImageIsDimmed(): Unit \ Assert =
        let alphaOf = items -> items |> List.filterMap(i -> match i#item {
            case Render.Item.Sprite(s) => Some(s#alpha)
            case _ => None
        });
        Assert.assertEq(expected = (1.0 :: Nil, 0.4 :: Nil),
                        (alphaOf(itemsOf(picture())), alphaOf(itemsOf(picture() |> Ui.enabled(false)))))

    @Test
    def testAnAnnotationBoxOfAnImageIsTheFittedOne(): Unit \ Assert =
        let boxes = Annotate.hits(infoOf, { position = { x = 0.0, y = 0.0 }, size = { x = 640.0, y = 360.0 } },
                                  plainOf(itemsOf(Ui.column(Ui.row(picture() :: Nil) :: Nil))))
            |> List.map(h -> TestUiKit.text(h#aabb));
        Assert.assertEq(expected = "0.0,7.5 30.0x15.0" :: Nil, boxes)

    @Test
    def testAnotherSpriteIsDrawnWithoutRearranging(): Unit \ Assert =
        let root = name -> screen(Ui.image(name, { x = 30.0, y = 30.0 }));
        let (first, _) = Reuse.cachedFor(config(flat()), root("icon"), None);
        Assert.assertEq(expected = true, snd(Reuse.cachedFor(config(flat()), root("lock"), Some(first))) == Reuse.Outcome.Reused)

    // ── card の空き ──

    @Test
    def testTheGapWrittenOnACardWinsOverTheBox(): Unit \ Assert =
        let root = screen(Ui.card("stat", pair()) |> Ui.gap(Gap.Px(2.0)));
        Assert.assertEq(expected = placed(flat(), byHand(8.0, 2.0)), placed(themed(8.0, 6.0), root))

    @Test
    def testTheGapOfTheChildWinsOverTheCard(): Unit \ Assert =
        let root = screen(Ui.card("stat", Ui.gap(Gap.Px(4.0), pair())) |> Ui.gap(Gap.Px(2.0)));
        Assert.assertEq(expected = placed(flat(), byHand(8.0, 4.0)), placed(themed(8.0, 6.0), root))

    /// 子が並びでない部品から並びへ替わっても、面の空きが残る。
    @Test
    def testAColumnThatReplacesATextGetsTheGapOfTheBox(): Unit \ Assert =
        let card = child -> screen(Ui.card("stat", fixed(child)));
        Assert.assertEq(expected = true, isLikeFresh(themed(8.0, 6.0), card(word("字")), card(pair())))

    @Test
    def testAColumnThatReplacesAStackGetsTheWrittenGap(): Unit \ Assert =
        let card = child -> screen(Ui.card("stat", fixed(child)) |> Ui.gap(Gap.Px(2.0)));
        Assert.assertEq(expected = true, isLikeFresh(flat(), card(Ui.stack(word("字") :: Nil)), card(pair())))

    def rows(): Node[String] = Ui.rowHeight(20.0, Ui.list("l", 3, i -> box("${i}", 10.0, 10.0)))

    def rowTops(theme: UiTheme.Theme, root: Node[String]): List[Float64] =
        let cached = fst(Reuse.cachedFor(config(theme), root, None));
        Vector.toList(cached#arranged#boxes) |> List.map(b -> b#rect#position#y)

    @Test
    def testTheGapOfABoxLeavesTheRowsOfAListAlone(): Unit \ Assert =
        let byPadding = screen(Ui.panel(Surface.Card, rows()) |> Ui.padding(Gap.Px(8.0)));
        Assert.assertEq(expected = rowTops(flat(), byPadding), rowTops(themed(8.0, 30.0), screen(Ui.card("stat", rows()))))

    @Test
    def testTextAlignReachesTheTextInARowOfAList(): Unit \ Assert =
        let list = row -> screen(Ui.rowHeight(20.0, Ui.list("l", 1, _ -> row)));
        Assert.assertEq(expected = textXs(list(aligned(TextAlign.End))), textXs(Ui.textAlign(TextAlign.End, list(word("字")))))

    // ── image の余白と切り出し ──

    /// 左だけの余白 10。中身の矩形 x = 10〜40 の中央へ置く。
    @Test
    def testAnImageWithPaddingIsCenteredInsideIt(): Unit \ Assert =
        let sides = { left = Gap.Px(10.0), top = Gap.None, right = Gap.None, bottom = Gap.None };
        let root = Ui.column(Ui.row(Ui.paddingSides(sides, picture()) :: Nil) :: Nil);
        Assert.assertEq(expected = expectedAt(25.0, 15.0, 0.75), drawn(plainOf(itemsOf(root))))

    /// 切り出し 10 × 10 は箱 30 × 30 へ 3 倍。
    @Test
    def testAFittedRegionIsSizedByTheRegion(): Unit \ Assert =
        let region1 = Render.spriteRegion("icon", { position = { x = 0.0, y = 0.0 }, size = { x = 10.0, y = 10.0 } }, 0);
        let got = drawn({ at = { x = 1.0, y = 2.0 }, item = Render.fitted({ x = 30.0, y = 30.0 }, region1) } :: Nil);
        let want = drawn({ at = { x = 1.0, y = 2.0 }, item = Render.scaled(3.0, region1) } :: Nil);
        Assert.assertEq(expected = want, got)

    /// 型抜きの形は縮めず、箱の px のまま。
    @Test
    def testTheMaskOfAFittedSpriteStaysInBoxPixels(): Unit \ Assert =
        let mask = ({ x = 0.0, y = 0.0 } :: { x = 30.0, y = 0.0 } :: { x = 0.0, y = 15.0 } :: Nil) :: Nil;
        let at = item -> drawn({ at = { x = 1.0, y = 2.0 }, item = Render.masked(mask, item) } :: Nil);
        Assert.assertEq(expected = at(Render.scaled(0.75, Render.sprite("icon", 0))),
                        at(Render.fitted({ x = 30.0, y = 30.0 }, Render.sprite("icon", 0))))

    // ── 寸法を引かない道 ──

    def stops(f: Unit -> Int32): Bool =
        try { f() < 0 } catch {
            case _: Throwable => true
        }

    // bug! の見出しは stderr へ出るので、試験の間だけ受けておく。
    @Test
    def testDrawStopsOnAFittedSprite(): Unit \ {Assert, IO} =
        let item = Render.fitted({ x = 30.0, y = 30.0 }, Render.sprite("icon", 0));
        let old = System.err;
        System.setErr(new PrintStream(new ByteArrayOutputStream(), true));
        let got = (stops(() -> List.length(fst(Render.draw({ at = { x = 0.0, y = 0.0 }, item = item } :: Nil)))),
                   stops(() -> List.length(Render.toDrawables(item, { x = 0.0, y = 0.0 }))));
        System.setErr(old);
        Assert.assertEq(expected = (true, true), got)
}
