// 入らない字の扱い: 数はどの役割でも途中で切らない。役割の縮め方は UiTheme.withFit。

mod TestUiFit {

    use Ui.{Key, Node, Role, Size}
    use TestLabelKit.{ctx, drawnText, fonts, inkOf, metrics, rect}

    def theme(): UiTheme.Theme = TestLabelKit.theme(20.0)

    def kit(t: UiTheme.Theme): Label.Kit \ IO = Label.kit(ctx(), t, fonts())

    def body(s: String): Label.Label = Label.of(Role.Body, s) |> Label.maxLines(1)

    def widthOf(k: Label.Kit, label: Label.Label): Float64 = (Label.sizeOf(k, Label.On.Background, label))#x

    def placed(k: Label.Kit, width: Float64, label: Label.Label): List[Render.PlacedItem] =
        Label.inRect(k, { rect = rect(400.0, 100.0, width, 200.0), on = Label.On.Background, z = 0 }, label)

    def shownIn(t: UiTheme.Theme, width: Float64, label: Label.Label): String \ IO =
        drawnText(placed(kit(t), width, label))

    /// 全部の幅の ratio 倍の枠に出る字。
    def squeezed(t: UiTheme.Theme, ratio: Float64, label: Label.Label): String \ IO =
        let k = kit(t);
        drawnText(placed(k, widthOf(k, label) * ratio, label))

    /// expected がちょうど入る枠に source を置いた時の字。
    def cutTo(expected: String, source: String): String \ IO =
        let k = kit(theme());
        drawnText(placed(k, widthOf(k, body(expected)) + 1.0, body(source)))

    def numbers(): List[String] =
        "1,234円" :: "1.2万" :: "1.2e10" :: "1,234G" :: "€12" :: "(1,234)" :: "▲12" :: "Lv.12" :: "12:34 PM" ::
        "１２３４" :: "1,234" :: "3 / 10" :: "1億2000万" :: Nil

    /// 中身が数の字は、役割が数でなくても数字の幅がそろう。
    def hasEvenDigits(): Bool =
        let k = asciiKit();
        widthOf(k, body("1111")) == widthOf(k, body("0000"))

    @Test
    def testNumbersAreShownWholeInANarrowFrame(): Unit \ {Assert, IO} =
        let mixed = "1,234,567円の山";
        Assert.assertEq(expected = (numbers(), mixed, true),
                        (List.map(s -> squeezed(theme(), 0.5, body(s)), numbers()), squeezed(theme(), 0.3, body(mixed)), hasEvenDigits()))

    @Test
    def testTheCutComesAfterAUnit(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "1.2億円…", cutTo("1.2億円…", "1.2億円の山"))

    @Test
    def testTheCutNeverLeavesAPartOfADayCount(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "3日…", cutTo("3日…", "3日目の朝にみんなで"))

    @Test
    def testTheCutComesBeforeANumberInsideASentence(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "残り…", cutTo("残り…", "残り 1,234 個"))

    @Test
    def testASentenceWhoseNumberDoesNotFitShrinksWhole(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "1.2億円の山", squeezed(theme(), 0.2, body("1.2億円の山")))

    @Test
    def testAUiTextNumberInANarrowColumnIsShownWhole(): Unit \ {Assert, IO} =
        let cfg = Ui.config(theme(), fonts(), { size = { x = 640.0, y = 720.0 }, sizeClass = Display.SizeClass.Large });
        let root = Ui.column(Ui.text(Role.Body, "1,234") |> Ui.width(Size.Px(20.0)) :: Nil);
        let items = Ui.render(ctx(), cfg, root, TestUiKit.stepped(cfg, root), (_, _) -> Nil);
        Assert.assertEq(expected = "1,234", drawnText(items))

    @Test
    def testAWrappedSentenceKeepsANumberOnOneLine(): Unit \ {Assert, IO} =
        let k = kit(theme());
        let wide = widthOf(k, body("合計1,2"));
        let drawn = List.map(i -> drawnText(i :: Nil), placed(k, wide, Label.of(Role.Body, "合計1,234円です")));
        Assert.assertEq(expected = true, List.exists(line -> String.contains({substr = "1,234円"}, line), drawn))

    def fit(v: UiTheme.Fit): UiTheme.Theme = UiTheme.withFit(Role.Body, v, theme())

    def sentence(): String = "とても長い名前の人"

    @Test
    def testCutShrinksDownToItsFloorOnOneLine(): Unit \ {Assert, IO} =
        let k = kit(fit(UiTheme.Fit.Cut(0.5)));
        let label = Label.of(Role.Body, sentence());
        let drawn = List.map(i -> drawnText(i :: Nil), placed(k, widthOf(k, label) * 0.7, label));
        Assert.assertEq(expected = sentence() :: Nil, drawn)

    @Test
    def testCutEndsWithAnEllipsisBelowItsFloor(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = true,
                        String.endsWith({suffix = "…"}, squeezed(fit(UiTheme.Fit.Cut(0.5)), 0.2, Label.of(Role.Body, sentence()))))

    @Test
    def testWrapFoldsInsteadOfCutting(): Unit \ {Assert, IO} =
        let t = fit(UiTheme.Fit.Wrap(0.8, 2));
        let k = kit(t);
        let label = Label.of(Role.Body, sentence());
        let drawn = List.map(i -> drawnText(i :: Nil), placed(k, widthOf(k, label) * 0.45, label));
        Assert.assertEq(expected = (2, sentence()), (List.length(drawn), List.join("", drawn)))

    @Test
    def testWholeShrinksUntilAllOfItFits(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = sentence(), squeezed(fit(UiTheme.Fit.Whole), 0.1, body(sentence())))

    @Test
    def testAWrittenMinScaleBeatsTheRoleFit(): Unit \ {Assert, IO} =
        let label = body(sentence()) |> Label.minScale(1.0);
        Assert.assertEq(expected = true,
                        String.endsWith({suffix = "…"}, squeezed(fit(UiTheme.Fit.Cut(0.5)), 0.7, label)))

    @Test
    def testChangingOnlyTheFitRearranges(): Unit \ {Assert, IO} =
        let f = fonts();
        let configOf = t -> Ui.config(t, f, { size = { x = 640.0, y = 720.0 }, sizeClass = Display.SizeClass.Large });
        let root = Ui.column(Ui.text(Role.Body, sentence()) |> Ui.width(Size.Px(100.0)) |> Ui.key(Key.Name("t")) :: Nil);
        let before = Ui.arrange(configOf(theme()), root, Ui.initial());
        let after = Ui.arrange(configOf(fit(UiTheme.Fit.Cut(0.5))), root, before);
        let heightOf = s -> Ui.rectOf(Key.Name("t"), s) |> Option.map(r -> r#size#y);
        Assert.assertEq(expected = true, heightOf(before) != heightOf(after))

    @Test
    def testATypewriterShowsANumberWithItsUnitAtOnce(): Unit \ {Assert, IO} =
        let label = body("残り1,234個") |> Label.visible(3);
        Assert.assertEq(expected = "残り1,234個", shownIn(theme(), 600.0, label))

    @Test
    def testATypewriterStillShowsOtherCharactersOneByOne(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "残り", shownIn(theme(), 600.0, body("残り1,234個") |> Label.visible(2)))

    @Test
    def testAHugeNumberAtAPointStaysOnScreen(): Unit \ {Assert, IO} =
        let digits = String.repeat(20, "1234567890");
        let items = Label.atPoint(kit(theme()), { x = 640.0, y = 360.0 }, 0, body(digits));
        let ink = inkOf(items, metrics()) |> Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0));
        Assert.assertEq(expected = (digits, true), (drawnText(items), ink#size#x > 0.0 and ink#size#x <= 1281.0))

    @Test
    def testAnOverflowingNumberInAListStaysInsideTheClip(): Unit \ {Assert, IO} =
        let cfg = Ui.config(theme(), fonts(), { size = { x = 640.0, y = 720.0 }, sizeClass = Display.SizeClass.Large });
        let wide = { left = 200.0, top = 0.0, right = 200.0, bottom = 0.0 };
        let row = _ -> Ui.label(body("123,456,789,012") |> Label.overflow(Ui.Overflow.Visible(wide)));
        let root = Ui.column(Ui.list("l", 1, row) |> Ui.width(Size.Px(80.0)) |> Ui.height(Size.Px(100.0)) :: Nil)
            |> Ui.align(Ui.Align.Center);
        let items = Ui.render(ctx(), cfg, root, TestUiKit.stepped(cfg, root), (_, _) -> Nil);
        let ink = List.filterMap(i -> match i#item {
            case Render.Item.Clipped(c) => inkOf({ at = i#at, item = c#inner } :: Nil, metrics())
            case _ => None
        }, items) |> List.head |> Option.getWithDefault(rect(0.0, 0.0, 9999.0, 0.0));
        Assert.assertEq(expected = true, ink#size#x <= 81.0)

    /// 「…」を持たない書体（半角の字だけの表）。
    def asciiFace(): String =
        let bytes = Vector#{ 70i8, 71i8, 69i8, 77i8, 1i8, 0i8, 3i8, -24i8, 3i8, 32i8, -1i8, 56i8, 0i8, 0i8,
                             1i8, 32i8, 95i8, -40i8, 4i8 };
        match FontMetrics.decode(bytes) {
            case Ok(face) => Ui.Internal.Typeset.ellipsisOf(face)
            case Err(e) => e
        }

    @Test
    def testAFontWithoutAnEllipsisUsesThreeDots(): Unit \ Assert =
        Assert.assertEq(expected = "...", asciiFace())

    /// 半角だけの書体（「…」の字が無い）。'1' だけ幅が狭い。TTF の無い時に読む .fontmetrics として渡す。
    def unevenAscii(): UiFonts.Fonts =
        let bytes = Vector#{ 70i8, 71i8, 69i8, 77i8, 1i8, 0i8, 3i8, -24i8, 3i8, 32i8, -1i8, 56i8, 0i8, 0i8,
                             3i8,
                             32i8, 17i8, -40i8, 4i8,
                             0i8, 1i8, -56i8, 1i8,
                             0i8, 77i8, -40i8, 4i8 };
        let missing = p -> IoError.IoError(IoError.ErrorKind.NotFound, p);
        let loaded = run { UiFonts.load(("t", "a.ttf") :: Nil) } with handler Fs.FileRead {
            def read(p, k) = k(Err(missing(p)))
            def readLines(p, k) = k(Err(missing(p)))
            def readBytes(p, k) =
                k(if (p == "font-atlas/t.fontmetrics") Ok(bytes) else Err(missing(p)))
        };
        match loaded {
            case Ok(f) => f
            case Err(e) => bug!(e)
        }

    def asciiKit(): Label.Kit = Label.kit(ctx(), theme(), unevenAscii())

    @Test
    def testAContentNumberIsMeasuredWithEvenDigits(): Unit \ Assert =
        let k = asciiKit();
        Assert.assertEq(expected = widthOf(k, body("0000")), widthOf(k, body("1111")))

    @Test
    def testAFontWithoutAnEllipsisCutsWithThreeDots(): Unit \ Assert =
        let k = asciiKit();
        let label = body("abcdefghij");
        let drawn = drawnText(placed(k, widthOf(k, label) * 0.6, label));
        Assert.assertEq(expected = true, String.endsWith({suffix = "..."}, drawn))

    @Test
    def testAFontWithoutAnEllipsisShrinksANumber(): Unit \ Assert =
        let k = asciiKit();
        let label = body("1234567890");
        let drawn = drawnText(placed(k, widthOf(k, label) * 0.6, label));
        let mixed = body("1234567890 ab cd");
        let rest = drawnText(placed(k, widthOf(k, mixed) * 0.3, mixed));
        Assert.assertEq(expected = ("1234567890", "1234567890 ab cd", true),
                        (drawn, rest, widthOf(k, body("1111")) == widthOf(k, body("0000"))))

    def sizesOf(items: List[Render.PlacedItem]): List[Float64] =
        List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(t#fontSize)
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) => Some(t#fontSize)
            }
            case _ => None
        }, items)

    @Test
    def testAPixelFontShrinksToAWholeStepUnderWhole(): Unit \ {Assert, IO} =
        let t = UiTheme.customPixel("t", 10.0, TestUiKit.palette())
            |> UiTheme.withFit(Role.Display, UiTheme.Fit.Whole);
        let k = Label.kit(ctx(), t, fonts());
        let label = Label.of(Role.Display, "ABCDEFGH") |> Label.maxLines(1);
        let items = placed(k, widthOf(k, label) * 0.7, label);
        Assert.assertEq(expected = ("ABCDEFGH", 10.0 :: Nil), (drawnText(items), List.distinct(sizesOf(items))))

    def screen(t: UiTheme.Theme, f: UiFonts.Fonts): Ui.Config =
        Ui.config(t, f, { size = { x = 640.0, y = 720.0 }, sizeClass = Display.SizeClass.Large })

    /// root を並べた時の、鍵 key の部品の矩形。
    def arrangedRect(t: UiTheme.Theme, f: UiFonts.Fonts, key: String, root: Node[Unit]): Rect2.Rect2 =
        Ui.arrange(screen(t, f), root, Ui.initial())
            |> Ui.rectOf(Key.Name(key))
            |> Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0))

    def twoSentences(): Node[Unit] =
        let plain = Role.Custom("plain");
        Ui.column(Ui.row(Ui.text(Role.Body, sentence()) |> Ui.key(Key.Name("a")) ::
                         Ui.text(plain, sentence()) |> Ui.key(Key.Name("b")) :: Nil) |> Ui.width(Size.Px(200.0)) :: Nil)

    @Test
    def testAWrappingWholeTextDoesNotPushItsNeighbor(): Unit \ {Assert, IO} =
        let style = { font = "t", size = 20.0, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        let t = fit(UiTheme.Fit.Whole) |> UiTheme.withText(Role.Custom("plain"), style);
        let got = arrangedRect(t, fonts(), "a", twoSentences());
        Assert.assertEq(expected = true, got#size#x <= 101.0)

    /// s を 2 文字ぶんの幅の 1 行へ置く。
    def cutAfter(s: String): List[Render.PlacedItem] \ IO =
        let k = kit(theme());
        placed(k, widthOf(k, body("あい…")) + 1.0, body(s))

    @Test
    def testALeadingSpaceOrBracketDoesNotLoseTheNumber(): Unit \ {Assert, IO} =
        let texts = "  1,234,567" :: "　1,234,567" :: "「1,234,567」" :: Nil;
        Assert.assertEq(expected = texts, List.map(s -> drawnText(cutAfter(s)), texts))

    def cutsOf(sources: List[String], expected: List[String]): List[String] \ IO =
        List.map(p -> cutTo(fst(p), snd(p)), List.zip(expected, sources))

    @Test
    def testNumbersApartBySpacesAreOneNumber(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "090 1234 5678", squeezed(theme(), 0.5, body("090 1234 5678")))

    @Test
    def testNoCutRightAfterANumberWithoutAUnit(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "攻撃…", cutTo("攻撃 10…", "攻撃 10  防御力アップ"))

    @Test
    def testADroppedLineDoesNotPutAnEllipsisRightAfterANumber(): Unit \ Assert =
        Assert.assertEq(expected = "攻撃…" :: "攻撃力…" :: "10" :: "3個…" :: Nil,
                        List.map(s -> Ui.Internal.TextWrap.marked(s, "…"), "攻撃 10" :: "攻撃力" :: "10" :: "3個" :: Nil))

    @Test
    def testADurationIsNotCutInsideItsUnit(): Unit \ {Assert, IO} =
        let texts = "1時間30分" :: "3か月の旅" :: "2週間の旅" :: Nil;
        Assert.assertEq(expected = texts, cutsOf(texts, "1時…" :: "3か…" :: "2週…" :: Nil))

    @Test
    def testARangeIsOneNumber(): Unit \ {Assert, IO} =
        let texts = "10〜20" :: "10～20" :: "10 - 20" :: Nil;
        Assert.assertEq(expected = texts, cutsOf(texts, "10〜…" :: "10～…" :: "10…" :: Nil))

    @Test
    def testALongNameWithDigitsIsNotANumber(): Unit \ Assert =
        let others = "DragonSlayer99" :: "taro2024@example.com" :: "残り 3 個" :: "第3章" :: "" :: "   " :: "（" :: Nil;
        Assert.assertEq(expected = Nil, List.filter(Ui.Internal.TextWrap.isNumberOnly, others))

    @Test
    def testAShortPrefixStillMakesANumber(): Unit \ Assert =
        let numbers = "A-10" :: "3D" :: "No.5" :: "Lv.12" :: "「123」" :: "　12" :: Nil;
        Assert.assertEq(expected = numbers, List.filter(Ui.Internal.TextWrap.isNumberOnly, numbers))

    @Test
    def testALongNameWithDigitsIsCutLikeAName(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "Dragon…", cutTo("Dragon…", "DragonSlayer99"))

    @Test
    def testAnEmojiBesideANumberIsNotSplit(): Unit \ Assert =
        Assert.assertEq(expected = (2, 7) :: Nil, Ui.Internal.TextWrap.numberRunsOf("😀100😀の山"))

    def shrunkCount(t: UiTheme.Theme, ratio: Float64, label: Label.Label): Int32 \ IO = shrunkIn(t, ratio, 200.0, label)

    /// 字の幅の ratio 倍・高さ height の枠へ置いた時の、縮めた知らせの数。
    def shrunkIn(t: UiTheme.Theme, ratio: Float64, height: Float64, label: Label.Label): Int32 \ IO =
        let k = kit(t);
        let area = { rect = rect(400.0, 100.0, widthOf(k, label) * ratio, height), on = Label.On.Background, z = 0 };
        Label.issuesOf(k, area, label)
            |> List.count(i -> match i { case UiCheck.UiIssue.Shrunk(_, _) => true case _ => false })

    @Test
    def testAProtectedNumberReportsOnlyBelowTheNumberFloor(): Unit \ {Assert, IO} =
        let label = body("残り 1,234,567 個");
        let both = "1,234,567" :: "残り1,234,567" :: Nil;
        let above = List.map(s -> shrunkCount(theme(), 0.85, body(s)), both);
        let below = List.map(s -> shrunkCount(theme(), 0.5, body(s)), "1,234,567" :: Nil);
        Assert.assertEq(expected = (0 :: 0 :: Nil, 1 :: Nil, 0),
                        (above, below, shrunkCount(fit(UiTheme.Fit.Whole), 0.5, label)))

    @Test
    def testWholeReportsAnUnreadableSize(): Unit \ {Assert, IO} =
        let t = fit(UiTheme.Fit.Whole);
        let line = body(sentence());
        let wrapped = Label.of(Role.Body, sentence());
        Assert.assertEq(expected = 0 :: 1 :: 0 :: 1 :: Nil,
                        shrunkCount(t, 0.5, line) :: shrunkCount(t, 0.2, line) ::
                        shrunkIn(t, 0.5, 30.0, wrapped) :: shrunkIn(t, 0.5, 6.0, wrapped) :: Nil)

    /// 幅 80 の list の 1 行に、左右へ 200 はみ出せる数を置く。
    def overflowing(s: String): Label.Label =
        let wide = { left = 200.0, top = 0.0, right = 200.0, bottom = 0.0 };
        body(s) |> Label.overflow(Ui.Overflow.Visible(wide))

    @Test
    def testAnOverflowingTextInAListKeepsTheHeightItIsDrawnAt(): Unit \ {Assert, IO} =
        let long = Label.of(Role.Body, "これは長い長い文章です");
        let spilled = long |> Label.overflow(Ui.Overflow.Visible({ left = 200.0, top = 0.0, right = 200.0, bottom = 0.0 }));
        let listOf = label -> Ui.column(Ui.list("l", 1, _ -> Ui.column(Ui.label(label) ::
                Ui.text(Role.Body, "次") |> Ui.key(Key.Name("next")) :: Nil))
            |> Ui.rowHeight(400.0) |> Ui.width(Size.Px(80.0)) |> Ui.height(Size.Px(400.0)) :: Nil);
        let nextTop = label -> (arrangedRect(theme(), fonts(), "next", listOf(label)))#position#y;
        Assert.assertEq(expected = nextTop(long), nextTop(spilled))

    @Test
    def testAnOverflowingTextOutsideAListStillWidens(): Unit \ {Assert, IO} =
        let column = Ui.column(Ui.label(overflowing("123,456,789,012")) |> Ui.width(Size.Px(80.0)) :: Nil)
            |> Ui.align(Ui.Align.Center);
        let cfg = screen(theme(), fonts());
        let items = Ui.render(ctx(), cfg, column, TestUiKit.stepped(cfg, column), (_, _) -> Nil);
        let ink = inkOf(items, metrics()) |> Option.getWithDefault(rect(0.0, 0.0, 0.0, 0.0));
        Assert.assertEq(expected = true, ink#size#x > 100.0)

    @Test
    def testALongWordKeepsItsNumberWhenCut(): Unit \ {Assert, IO} =
        let expected = "Score:…" :: "Gold:…" :: "Level…" :: Nil;
        Assert.assertEq(expected = expected, cutsOf("Score:1234" :: "Gold:12345" :: "Level123456" :: Nil,
                                                    "Score:1…" :: "Gold:12…" :: "Level1…" :: Nil))

    @Test
    def testATypewriterShowsTheNumberOfALongWordAtOnce(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "Score:1234", shownIn(theme(), 600.0, body("Score:1234") |> Label.visible(7)))

    def charCount(_: String, start: Int32, end: Int32): Float64 = Int32.toFloat64(end - start)

    @Test
    def testNumbersApartBySpacesWrapAtTheSpaces(): Unit \ Assert =
        let lines = s -> Ui.Internal.TextWrap.linesOf(s, 5.0, charCount);
        Assert.assertEq(expected = ("10 20" :: "30 40" :: Nil, "10 - 20" :: Nil, "1,234 km" :: Nil),
                        (lines("10 20 30 40"), lines("10 - 20"), lines("1,234 km")))

    @Test
    def testAListOfNumbersWrapsInsteadOfShrinking(): Unit \ {Assert, IO} =
        let label = Label.of(Role.Body, "10 20 30 40 50 60");
        let k = kit(theme());
        let lines = placed(k, widthOf(k, label) * 0.5, label);
        Assert.assertEq(expected = (0, true), (shrunkCount(theme(), 0.5, label), List.length(lines) > 1))

    /// 元の大きさ 10 のドット絵の書体で、本文を 2 倍にしたテーマ。
    def pixelTheme(v: UiTheme.Fit): UiTheme.Theme =
        let style = { font = "t", size = 20.0, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        UiTheme.customPixel("t", 10.0, TestUiKit.palette())
            |> UiTheme.withText(Role.Body, style)
            |> UiTheme.withFit(Role.Body, v)

    /// 字の幅の ratio 倍・高さ height の枠に出る字の大きさ。
    def sizesIn(t: UiTheme.Theme, ratio: Float64, height: Float64, label: Label.Label): List[Float64] \ IO =
        let k = kit(t);
        let area = { rect = rect(400.0, 100.0, widthOf(k, label) * ratio, height), on = Label.On.Background, z = 0 };
        List.distinct(sizesOf(Label.inRect(k, area, label)))

    @Test
    def testAPixelFontSentenceStopsAtItsOwnSize(): Unit \ {Assert, IO} =
        let cut = sizesIn(pixelTheme(UiTheme.Fit.Cut(0.4)), 0.2, 200.0, body("ABCDEFGHIJ"));
        let wrapped = sizesIn(pixelTheme(UiTheme.Fit.Wrap(0.2, 2)), 0.25, 200.0, Label.of(Role.Body, "ABCD EFGH IJKL"));
        Assert.assertEq(expected = (10.0 :: Nil, 10.0 :: Nil), (cut, wrapped))

    @Test
    def testAPixelFontNumberStillShrinksToBeShownWhole(): Unit \ {Assert, IO} =
        let sizes = sizesIn(pixelTheme(UiTheme.Fit.Cut(0.4)), 0.2, 200.0, body("1234567890"));
        Assert.assertEq(expected = true, List.forAll(size -> size < 10.0, sizes))

    @Test
    def testAShortMonthSpellingIsOneUnit(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "3ヵ月の旅" :: Nil, cutsOf("3ヵ月の旅" :: Nil, "3ヵ…" :: Nil))

    @Test
    def testAFloorWrittenBelowTheNumberFloorIsNotReported(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 0, shrunkCount(fit(UiTheme.Fit.Cut(0.4)), 0.5, body("1,234,567")))
}

