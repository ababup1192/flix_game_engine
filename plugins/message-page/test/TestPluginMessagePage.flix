// Plugin.MessagePage の規則のテスト（ゲームの Mod と .yarn を引かない）。
mod TestPluginMessagePage {

    use fge::{Yarn, YarnCommands}
    use Plugin.MessagePage
    use Plugin.MessagePage.{Mode, NextLine}
    use Util.Json.Json

    def at(n: Int32): Yarn.Source = { file = "t.yarn", line = n }

    def said(speaker: String, text: String): Yarn.Line =
        { speaker = speaker, text = text, parts = Yarn.Part.Literal(text) :: Nil, tags = Nil, source = at(3) }

    def config(): MessagePage.Config = { textSizes = Map#{ "big" => 2.0, "small" => 0.5 }, quotes = true }

    def line(text: String): MessagePage.Line = MessagePage.plainLine(text, None)

    def cap(n: Int32): List[MessagePage.Line] -> Bool = lines -> List.length(lines) <= n

    def nvl(): MessagePage.Page = MessagePage.withMode(Mode.Nvl, MessagePage.empty())

    def texts(page: MessagePage.Page): List[String] = page#lines |> List.map(l -> l#text)

    def currentText(page: MessagePage.Page): Option[String] = page#current |> Option.map(l -> l#text)

    def shown(mode: Mode, n: Int32, names: List[String]): MessagePage.Page =
        names |> List.foldLeft((p, t) -> MessagePage.show(cap(n), line(t), p), MessagePage.withMode(mode, MessagePage.empty()))

    def command(args: List[String]): Yarn.Command = { name = "text", args = args, tags = Nil, source = at(1) }

    def parsed(page: MessagePage.Page, args: List[String]): Result[String, MessagePage.TextStyle] =
        YarnCommands.parse(MessagePage.textSpec("kind.json", Nil), command(args)) |> Result.flatMap(a -> MessagePage.styleOfArgs(config(), a, page))

    // ── 積む・めくる ──

    @Test
    def testNvlKeepsEarlierLinesWhileTheyFit(): Unit \ Assert =
        Assert.assertEq(expected = "a" :: "b" :: Nil, texts(shown(Mode.Nvl, 3, "a" :: "b" :: "c" :: Nil)))

    @Test
    def testNvlTurnsThePageWhenTheNextLineDoesNotFit(): Unit \ Assert =
        Assert.assertEq(expected = (Nil, Some("c")), (texts(shown(Mode.Nvl, 2, "a" :: "b" :: "c" :: Nil)), currentText(shown(Mode.Nvl, 2, "a" :: "b" :: "c" :: Nil))))

    @Test
    def testNvlIsFullForALineThatDoesNotFit(): Unit \ Assert =
        Assert.assertTrue(MessagePage.isFullFor(cap(2), line("c"), shown(Mode.Nvl, 2, "a" :: "b" :: Nil)))

    @Test
    def testNvlIsNotFullOnAnEmptyPage(): Unit \ Assert =
        Assert.assertFalse(MessagePage.isFullFor(cap(0), line("a"), nvl()))

    @Test
    def testAdvIsNeverFullBecauseItDropsOldLines(): Unit \ Assert =
        Assert.assertFalse(MessagePage.isFullFor(cap(2), line("c"), shown(Mode.Adv, 2, "a" :: "b" :: Nil)))

    @Test
    def testAdvDropsTheOldestLinesWhenFull(): Unit \ Assert =
        Assert.assertEq(expected = ("b" :: Nil, Some("c")), (texts(shown(Mode.Adv, 2, "a" :: "b" :: "c" :: Nil)), currentText(shown(Mode.Adv, 2, "a" :: "b" :: "c" :: Nil))))

    @Test
    def testAdvWithASingleLineCapShowsOnlyTheCurrentLine(): Unit \ Assert =
        Assert.assertEq(expected = Nil, texts(shown(Mode.Adv, 1, "a" :: "b" :: "c" :: Nil)))

    @Test
    def testTurnKeepsTheCurrentLine(): Unit \ Assert =
        Assert.assertEq(expected = Some("b"), currentText(MessagePage.turn(shown(Mode.Adv, 9, "a" :: "b" :: Nil))))

    @Test
    def testLineAfterTurnStartsANewPage(): Unit \ Assert =
        Assert.assertEq(expected = Nil, texts(MessagePage.show(cap(9), line("c"), MessagePage.turn(shown(Mode.Adv, 9, "a" :: "b" :: Nil)))))

    @Test
    def testClearDropsTheCurrentLine(): Unit \ Assert =
        Assert.assertEq(expected = None, currentText(MessagePage.clear(shown(Mode.Nvl, 9, "a" :: "b" :: Nil))))

    @Test
    def testClearKeepsTheMode(): Unit \ Assert =
        Assert.assertTrue(MessagePage.clear(nvl())#mode == Mode.Nvl)

    @Test
    def testChangingTheModeTurnsThePage(): Unit \ Assert =
        Assert.assertEq(expected = None, currentText(MessagePage.withMode(Mode.Nvl, shown(Mode.Adv, 9, "a" :: "b" :: Nil))))

    @Test
    def testSettingTheSameModeKeepsThePage(): Unit \ Assert =
        Assert.assertEq(expected = Some("b"), currentText(MessagePage.withMode(Mode.Adv, shown(Mode.Adv, 9, "a" :: "b" :: Nil))))

    // ── 行ごとの字の倍率 ──

    def withSize(name: String, page: MessagePage.Page): MessagePage.Page =
        MessagePage.withStyle({ size = name | page#style }, page)

    @Test
    def testLineBakesTheStyleScale(): Unit \ Assert =
        Assert.assertEq(expected = 2.0, MessagePage.lineOf(config(), "A", said("a", "x"), withSize("big", MessagePage.empty()))#scale)

    @Test
    def testUnknownSizeNameScalesByOne(): Unit \ Assert =
        Assert.assertEq(expected = 1.0, MessagePage.lineOf(config(), "A", said("a", "x"), withSize("nosuch", MessagePage.empty()))#scale)

    @Test
    def testBigLineKeepsItsScaleAfterTheSizeIsReset(): Unit \ Assert =
        let big = MessagePage.recordLine(config(), cap(9), said("a", "大きい字"), { page = withSize("big", MessagePage.empty()) });
        let back = MessagePage.recordLine(config(), cap(9), said("a", "戻した字"), { page = withSize("", big#page) });
        Assert.assertEq(expected = (2.0 :: Nil, Some(1.0)), (back#page#lines |> List.map(l -> l#scale), back#page#current |> Option.map(l -> l#scale)))

    @Test
    def testQuotesWrapASpokenLine(): Unit \ Assert =
        Assert.assertEq(expected = "「やあ」", MessagePage.lineOf(config(), "A", said("a", "やあ"), MessagePage.empty())#text)

    @Test
    def testNarrationIsNotQuoted(): Unit \ Assert =
        Assert.assertEq(expected = "朝", MessagePage.lineOf(config(), "A", said("", "朝"), MessagePage.empty())#text)

    @Test
    def testLineKeepsTheScriptSource(): Unit \ Assert =
        Assert.assertEq(expected = Some("t.yarn:3"), MessagePage.lineOf(config(), "A", said("a", "x"), MessagePage.empty())#source |> Option.map(Yarn.sourceText))

    // ── 入るか ──

    def rowsOne(_: MessagePage.Line): Int32 = 1

    @Test
    def testMakeFitsIsTrueAtExactlyMaxRows(): Unit \ Assert =
        Assert.assertTrue(MessagePage.makeFits(3, rowsOne)(line("a") :: line("b") :: line("c") :: Nil))

    @Test
    def testMakeFitsIsFalseOneRowOver(): Unit \ Assert =
        Assert.assertFalse(MessagePage.makeFits(3, rowsOne)(line("a") :: line("b") :: line("c") :: line("d") :: Nil))

    @Test
    def testMakeFitsCountsABigLineByItsScale(): Unit \ Assert =
        Assert.assertFalse(MessagePage.makeFits(3, rowsOne)(line("a") :: { scale = 2.0 | line("b") } :: { scale = 1.0 | line("c") } :: { scale = 2.0 | line("d") } :: Nil))

    @Test
    def testComputeRowsCountsFullWidthAsTheSize(): Unit \ Assert =
        Assert.assertEq(expected = 2, MessagePage.computeRows(10.0, 5.0, 30.0, line("あいうえお")))

    @Test
    def testComputeRowsCountsHalfWidthAsHalfTheSize(): Unit \ Assert =
        Assert.assertEq(expected = 1, MessagePage.computeRows(10.0, 5.0, 30.0, line("abcdef")))

    // ── <<text>> ──

    @Test
    def testTextSizeIsRead(): Unit \ Assert =
        Assert.assertEq(expected = Ok("big"), parsed(nvl(), "size=big" :: Nil) |> Result.map(s -> s#size))

    @Test
    def testTextUnknownSizeIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(parsed(nvl(), "size=nosuch" :: Nil)))

    @Test
    def testTextPlaceInAdvIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(parsed(MessagePage.empty(), "at=center" :: Nil)))

    @Test
    def testTextPlaceInNvlIsKept(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some("center")), parsed(nvl(), "at=center" :: Nil) |> Result.map(s -> s#place))

    @Test
    def testTextKeepsTheEarlierSizeWhenOnlySpeedIsGiven(): Unit \ Assert =
        Assert.assertEq(expected = Ok(("big", 0.5)), parsed(withSize("big", nvl()), "speed=0.5" :: Nil) |> Result.map(s -> (s#size, s#speed)))

    // ── Json ──

    def readPage(json: Json): Option[MessagePage.Page] = MessagePage.fromJson(json) |> Result.toOption

    def stacked(): MessagePage.Page =
        let page = MessagePage.recordLine(config(), cap(9), said("a", "一"), { page = withSize("big", nvl()) })#page;
        MessagePage.recordLine(config(), cap(9), said("b", "二"), { page = page })#page

    @Test
    def testJsonRoundTripKeepsTheLinesAndScales(): Unit \ Assert =
        let back = readPage(MessagePage.toJson(stacked()));
        Assert.assertEq(expected = Some((("「一」" :: Nil, Some("「二」")), 2.0 :: Nil)),
                        back |> Option.map(p -> ((texts(p), currentText(p)), p#lines |> List.map(l -> l#scale))))

    @Test
    def testJsonRoundTripKeepsModeAndStyle(): Unit \ Assert =
        let back = readPage(MessagePage.toJson(stacked()));
        Assert.assertTrue(back |> Option.exists(p -> p#mode == Mode.Nvl and p#style#size == "big"))

    @Test
    def testJsonRoundTripKeepsTheNextLineFlag(): Unit \ Assert =
        let back = readPage(MessagePage.toJson(MessagePage.turn(stacked())));
        Assert.assertTrue(back |> Option.exists(p -> p#next == NextLine.NewPage))

    @Test
    def testJsonRoundTripKeepsTheSource(): Unit \ Assert =
        let back = readPage(MessagePage.toJson(stacked()));
        Assert.assertEq(expected = Some(Some("t.yarn:3")), back |> Option.map(p -> p#current |> Option.flatMap(l -> l#source) |> Option.map(Yarn.sourceText)))

    @Test
    def testJsonSourceWithAColonInThePathSplitsAtTheLastColon(): Unit \ Assert =
        let page = { current = Some({ source = Some({ file = "C:/g/t.yarn", line = 7 }) | line("x") }) | MessagePage.empty() };
        let back = readPage(MessagePage.toJson(page));
        Assert.assertEq(expected = Some(Some(("C:/g/t.yarn", 7))),
                        back |> Option.map(p -> p#current |> Option.flatMap(l -> l#source) |> Option.map(s -> (s#file, s#line))))

    @Test
    def testJsonLineWithoutASourceComesBackWithoutOne(): Unit \ Assert =
        let page = { current = Some(MessagePage.choiceLine("はい")) | MessagePage.empty() };
        Assert.assertEq(expected = Some(Some(None)), readPage(MessagePage.toJson(page)) |> Option.map(p -> p#current |> Option.map(l -> Option.map(Yarn.sourceText, l#source))))

    @Test
    def testFromJsonRejectsALineWithoutText(): Unit \ Assert =
        let bad = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{ Json.JObject(Map#{ "speaker" => Json.JString("a") }) }) });
        Assert.assertEq(expected = None, readPage(bad) |> Option.map(texts))

    @Test
    def testRecordLineShowsTheLineAsTheCurrentOne(): Unit \ Assert =
        Assert.assertEq(expected = Some("「一」"), currentText(MessagePage.recordLine(config(), cap(9), said("a", "一"), { page = MessagePage.empty() })#page))

    @Test
    def testTextAlignIsKeptInTheStyle(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some("center")), parsed(nvl(), "align=center" :: Nil) |> Result.map(s -> s#align))

    @Test
    def testTextAlignRejectsAnUnknownWord(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(parsed(nvl(), "align=right" :: Nil)))

    @Test
    def testFromJsonRejectsAScaleThatIsNotANumber(): Unit \ Assert =
        let bad = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{ Json.JObject(Map#{ "text" => Json.JString("a"), "scale" => Json.JString("big") }) }) });
        Assert.assertTrue(Result.isErr(MessagePage.fromJson(bad)))

    @Test
    def testFromJsonRejectsAnUnknownMode(): Unit \ Assert =
        let bad = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{}), "mode" => Json.JString("Nvll") });
        Assert.assertTrue(Result.isErr(MessagePage.fromJson(bad)))

    @Test
    def testFromJsonReadsAnOldShapeWithoutModeAsAdv(): Unit \ Assert =
        let old = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{}) });
        Assert.assertTrue(readPage(old) |> Option.exists(p -> p#mode == Mode.Adv))

    // ── Config ──

    def parseJson(text: String): Json =
        Json.parse(String.replace(src = "'", dst = "\"", text)) |> Result.getWithDefault(Json.JNull)

    @Test
    def testConfigOfReadsSizesAndQuotes(): Unit \ Assert =
        Assert.assertEq(expected = Ok((Some(2.0), true)),
                        MessagePage.configOf(parseJson("{'textSizes': {'big': 2.0}, 'quotes': true}")) |> Result.map(c -> (Map.get("big", c#textSizes), c#quotes)))

    @Test
    def testConfigOfRejectsANonNumberSize(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(MessagePage.configOf(parseJson("{'textSizes': {'big': 'x'}}"))))

    @Test
    def testConfigOrReadsAValidConfig(): Unit \ Assert =
        Assert.assertFalse(MessagePage.configOr(config(), parseJson("{'quotes': false}"))#quotes)

    // ── 窓を隠す（Off）──

    @Test
    def testOffHidesTheWindow(): Unit \ Assert =
        Assert.assertFalse(MessagePage.isVisible(MessagePage.withMode(Mode.Off, MessagePage.empty())))

    @Test
    def testAdvAndNvlShowTheWindow(): Unit \ Assert =
        Assert.assertTrue(MessagePage.isVisible(nvl()))

    @Test
    def testTurningOffClearsTheCurrentLine(): Unit \ Assert =
        Assert.assertEq(expected = None, currentText(MessagePage.withMode(Mode.Off, shown(Mode.Adv, 9, "a" :: Nil))))

    @Test
    def testOffStillHoldsTheLinesItIsGiven(): Unit \ Assert =
        Assert.assertEq(expected = Some("b"), currentText(shown(Mode.Off, 9, "a" :: "b" :: Nil)))

    @Test
    def testShowingTheWindowAgainFromOffClearsThePage(): Unit \ Assert =
        Assert.assertEq(expected = None, currentText(MessagePage.withMode(Mode.Adv, shown(Mode.Off, 9, "a" :: Nil))))

    @Test
    def testJsonRoundTripKeepsOff(): Unit \ Assert =
        Assert.assertTrue(readPage(MessagePage.toJson(MessagePage.withMode(Mode.Off, MessagePage.empty()))) |> Option.exists(p -> p#mode == Mode.Off))

    // ── 既読 ──

    @Test
    def testLineIsUnreadByDefault(): Unit \ Assert =
        Assert.assertFalse(MessagePage.lineOf(config(), "a", said("a", "一"), MessagePage.empty())#wasRead)

    @Test
    def testWithReadMarksTheLine(): Unit \ Assert =
        Assert.assertTrue(MessagePage.withRead(true, line("x"))#wasRead)

    @Test
    def testReadLineKeepsItsFlagInThePage(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), MessagePage.show(cap(9), MessagePage.withRead(true, line("x")), MessagePage.empty())#current |> Option.map(l -> l#wasRead))

    @Test
    def testJsonRoundTripKeepsTheReadFlag(): Unit \ Assert =
        let page = { current = Some(MessagePage.withRead(true, line("x"))) | MessagePage.empty() };
        Assert.assertEq(expected = Some(Some(true)), readPage(MessagePage.toJson(page)) |> Option.map(p -> p#current |> Option.map(l -> l#wasRead)))

    // ── 窓フェード（<<window>>）──

    def runWindow(args: List[String], page: MessagePage.Page): MessagePage.Page =
        let cmd = { name = "window", args = args, tags = Nil, source = { file = "test", line = 1 } };
        YarnCommands.parse(MessagePage.windowSpec(Nil), cmd)
            |> Result.map(a -> MessagePage.applyWindowArgs(0.4, Mode.Adv, a, page))
            |> Result.getWithDefault(page)

    @Test
    def testWindowOffFadesAlphaOverTime(): Unit \ Assert =
        let p = runWindow("off" :: "time=1" :: Nil, MessagePage.empty()) |> MessagePage.stepFade(0.5);
        Assert.assertTrue(Float64.abs(MessagePage.fadeAlpha(p) - 0.5) < 0.0001)

    @Test
    def testWindowOffMarksIsFadingMidway(): Unit \ Assert =
        let p = runWindow("off" :: "time=1" :: Nil, MessagePage.empty()) |> MessagePage.stepFade(0.5);
        Assert.assertTrue(MessagePage.isFading(p))

    @Test
    def testWindowOffBecomesHiddenAfterDuration(): Unit \ Assert =
        let p = runWindow("off" :: "time=0.5" :: Nil, MessagePage.empty()) |> MessagePage.stepFade(0.5);
        Assert.assertFalse(MessagePage.isVisible(p))

    @Test
    def testWindowOnRestoresMode(): Unit \ Assert =
        let hidden = MessagePage.withMode(Mode.Off, MessagePage.empty());
        let p = runWindow("on" :: "time=1" :: Nil, hidden) |> MessagePage.stepFade(0.5);
        Assert.assertEq(expected = Mode.Adv, p#mode)

    @Test
    def testWindowOnFadesAlphaBackIn(): Unit \ Assert =
        let hidden = MessagePage.withMode(Mode.Off, MessagePage.empty());
        let p = runWindow("on" :: "time=1" :: Nil, hidden) |> MessagePage.stepFade(0.5);
        Assert.assertTrue(Float64.abs(MessagePage.fadeAlpha(p) - 0.5) < 0.0001)

    @Test
    def testWindowClearEmptiesLines(): Unit \ Assert =
        let p = runWindow("clear" :: Nil, shown(Mode.Nvl, 9, "a" :: Nil));
        Assert.assertEq(expected = None, currentText(p))

    @Test
    def testJsonOfAnOldLineWithoutTheFlagIsUnread(): Unit \ Assert =
        let old = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{ Json.JObject(Map#{ "text" => Json.JString("a") }) }) });
        Assert.assertEq(expected = Some(false), readPage(old) |> Option.flatMap(p -> List.head(p#lines)) |> Option.map(l -> l#wasRead))

    @Test
    def testFromJsonRejectsAReadFlagThatIsNotABool(): Unit \ Assert =
        let bad = Json.JObject(Map#{ "lines" => Json.JArray(Vector#{ Json.JObject(Map#{ "text" => Json.JString("a"), "wasRead" => Json.JString("yes") }) }) });
        Assert.assertTrue(Result.isErr(MessagePage.fromJson(bad)))

    // ── 標準レイアウト（枠と選択肢が重ならない）──

    @Test
    def testPortraitAdvLayoutPlacesTextAboveChoices(): Unit \ Assert =
        let lay = MessagePage.layout({ w = 540.0, h = 960.0 }, Mode.Adv, 2, 160.0);
        let textBottom = lay#text#position#y + lay#text#size#y;
        let firstChoiceTop = List.head(lay#choices) |> Option.map(r -> r#position#y) |> Option.getWithDefault(0.0);
        Assert.assertTrue(textBottom < firstChoiceTop)

    @Test
    def testLandscapeAdvLayoutPlacesChoicesAboveWindow(): Unit \ Assert =
        let lay = MessagePage.layout({ w = 1280.0, h = 720.0 }, Mode.Adv, 2, 80.0);
        let lastChoiceBottom = List.last(lay#choices) |> Option.map(r -> r#position#y + r#size#y) |> Option.getWithDefault(9999.0);
        Assert.assertTrue(lastChoiceBottom < lay#window#position#y)

    @Test
    def testPortraitNvlLayoutShrinksTextAboveChoices(): Unit \ Assert =
        let lay = MessagePage.layout({ w = 540.0, h = 960.0 }, Mode.Nvl, 2, 200.0);
        let textBottom = lay#text#position#y + lay#text#size#y;
        let firstChoiceTop = List.head(lay#choices) |> Option.map(r -> r#position#y) |> Option.getWithDefault(0.0);
        Assert.assertTrue(textBottom < firstChoiceTop)
}
