// Plugin.Conversation の規則のテスト（ゲームの Mod と .yarn を引かない。木の JSON を手で書く）。
mod TestPluginConversation {

    use fge::{Clock, Yarn, YarnRunner, YarnStorage}
    use Plugin.Conversation
    use Util.Json.Json

    pub enum Story

    /// seen = hooks が受けた行の控え（"Live:本文"・"Silent:本文"・"chose:本文"）。新しい物が頭。stage = コマンドと reset が書く舞台の字。
    type alias W = { conversation = Conversation.State[Story], seen = List[String], stage = String }

    def treeText(): String =
        "{'version': 2, 'files': ['t.yarn'], 'variables': [], 'nodes': ["
        + "{'title': 'A', 'file': 't.yarn', 'line': 1, 'headers': [], 'body': ["
        + "{'kind': 'line', 'line': 3, 'speaker': 'p', 'text': 'one'},"
        + "{'kind': 'command', 'line': 4, 'name': 'se', 'args': ['bang']},"
        + "{'kind': 'line', 'line': 5, 'speaker': 'p', 'text': 'two'},"
        + "{'kind': 'options', 'line': 6, 'options': ["
        + "{'line': 6, 'text': 'yes', 'body': [{'kind': 'line', 'line': 7, 'speaker': 'p', 'text': 'three'}]},"
        + "{'line': 8, 'text': 'no', 'body': []}]}]},"
        + "{'title': 'B', 'file': 't.yarn', 'line': 20, 'headers': [], 'body': ["
        + "{'kind': 'command', 'line': 22, 'name': 'hold', 'args': []},"
        + "{'kind': 'line', 'line': 23, 'speaker': 'p', 'text': 'late'}]},"
        + "{'title': 'C', 'file': 't.yarn', 'line': 30, 'headers': [], 'body': ["
        + "{'kind': 'set', 'line': 31, 'name': '$ran', 'expr': {'kind': 'value', 'value': true}},"
        + "{'kind': 'line', 'line': 32, 'speaker': 'p', 'text': 'set'}]}]}"

    def program(): Yarn.Program =
        Yarn.fromJson(String.replace(src = "'", dst = "\"", treeText())) |> Option.getWithDefault(Yarn.empty())

    def hooks(): Conversation.Hooks[W] =
        { command = onCommand,
          line = (r, l, w) -> noted("${r}", l#text, w),
          chose = (_, l, w) -> noted("chose", l#text, w),
          snapshot = w -> Json.JString(w#stage),
          reset = (j, w) -> match j { case Json.JString(s) => { stage = s | w } case _ => w } }

    def noted(tag: String, text: String, w: W): W = { seen = "${tag}:${text}" :: w#seen | w }

    def onCommand(_: Conversation.Replay, cmd: Yarn.Command, w: W): (W, Conversation.Wants) =
        if (cmd#name == "hold") (w, Conversation.Wants.Wait(5.0))
        else ({ stage = cmd#name | w }, Conversation.Wants.Nothing)

    def initial(): W = { conversation = Conversation.empty(), seen = Nil, stage = "" }

    def openA(): W = Conversation.open(program(), "A", Clock.zero(), hooks(), initial())

    /// 字を出し切って送る。
    def next(w: W): W = Conversation.advance(program(), Clock.zero(), hooks(), Conversation.revealAll(w))

    def seenOf(w: W): List[String] = List.reverse(w#seen)

    def emptyMark(): Conversation.Mark =
        { bookmark = { node = "A", storage = YarnRunner.storageOf(YarnRunner.closed()), steps = Nil }, entry = Json.JNull, serial = 0 }

    /// 2 行目（two）を出している所の戻る先。
    def markAtTwo(): Conversation.Mark = Conversation.markOf(next(openA())) |> Option.getWithDefault(emptyMark())

    @Test
    def testLineHookRunsForEachLineShown(): Unit \ Assert =
        Assert.assertEq(expected = "Live:one" :: "Live:two" :: Nil, seenOf(next(openA())))

    @Test
    def testLiveCommandsAreTakenOnceInOrder(): Unit \ Assert =
        let (cmds, w) = Conversation.takeCommands(next(openA()));
        let (again, _) = Conversation.takeCommands(w);
        Assert.assertEq(expected = ("se" :: Nil, 0), (List.map(c -> c#name, cmds), List.length(again)))

    @Test
    def testRestoreReplaysEachLineSilently(): Unit \ Assert =
        let w1 = Conversation.restoreTo(program(), Clock.zero(), hooks(), markAtTwo(), { seen = Nil | next(next(openA())) });
        Assert.assertEq(expected = "Silent:one" :: "Silent:two" :: Nil, seenOf(w1))

    @Test
    def testRestoreEmitsNoCommands(): Unit \ Assert =
        let w1 = Conversation.restoreTo(program(), Clock.zero(), hooks(), markAtTwo(), openA());
        let (cmds, _) = Conversation.takeCommands(w1);
        Assert.assertEq(expected = 0, List.length(cmds))

    @Test
    def testRestoreResetsTheStageToTheNodeHead(): Unit \ Assert =
        let mark = { entry = Json.JString("head") | markAtTwo() };
        let w1 = Conversation.restoreTo(program(), Clock.zero(), hooks(), mark, openA());
        Assert.assertEq(expected = "se", w1#stage)

    @Test
    def testRestoreKeepsTheMarkSerial(): Unit \ Assert =
        let mark = { serial = 7 | markAtTwo() };
        let w1 = Conversation.restoreTo(program(), Clock.zero(), hooks(), mark, openA());
        Assert.assertEq(expected = 7, Conversation.view(w1)#serial)

    @Test
    def testPickWithoutAFollowingLineClearsTheOptions(): Unit \ Assert =
        let w1 = Conversation.pick(program(), 1, Clock.zero(), hooks(), next(next(openA())));
        Assert.assertEq(expected = (0, "chose:no" :: Nil), (List.length(Conversation.view(w1)#options), List.take(1, w1#seen)))

    @Test
    def testReleaseShowsTheHeldLineAndCallsTheLineHook(): Unit \ Assert =
        let w0 = Conversation.open(program(), "B", Clock.zero(), hooks(), initial());
        let w1 = Conversation.release(hooks(), w0);
        Assert.assertEq(expected = ("", "late", "Live:late" :: Nil), (Conversation.view(w0)#line, Conversation.view(w1)#line, seenOf(w1)))

    @Test
    def testPointCursorMovesToAnAvailableOptionOnly(): Unit \ Assert =
        let w = next(next(openA()));
        let moved = Conversation.pointCursor(1, w);
        let kept = Conversation.pointCursor(9, moved);
        let selected = v -> List.nth(1, Conversation.view(v)#options) |> Option.exists(o -> o#selected);
        Assert.assertEq(expected = (true, true), (selected(moved), selected(kept)))

    @Test
    def testOpenAtStartsAtThatSourceLineWithoutEmitting(): Unit \ Assert =
        let w = Conversation.openAt(program(), "A", 5, Clock.zero(), hooks(), initial());
        let (cmds, _) = Conversation.takeCommands(w);
        Assert.assertEq(expected = ("two", 0), (Conversation.view(w)#line, List.length(cmds)))

    def seeded(): YarnStorage.Storage = YarnStorage.set("$hp", Yarn.Value.Number(3.0), YarnStorage.empty())

    /// コマンドの行（4）から遊ぶ手順: 直前の台詞（3。YarnLines.sayLineBefore の答え）から始めて 1 回送る。
    // WhyNot: sayLineBefore を呼ばない — 写し先のゲームが固定した engine の版に YarnLines が無いと、このテストが緑にならない。
    def playFromCommand(): W =
        next(Conversation.openAtWith(seeded(), program(), "A", 3, Clock.zero(), hooks(), initial()))

    @Test
    def testOpenAtWithStartsAtThatLine(): Unit \ Assert =
        let w = Conversation.openAtWith(seeded(), program(), "A", 5, Clock.zero(), hooks(), initial());
        Assert.assertEq(expected = "two", Conversation.view(w)#line)

    @Test
    def testOpenAtWithKeepsTheGivenVariables(): Unit \ Assert =
        let w = Conversation.openAtWith(seeded(), program(), "A", 5, Clock.zero(), hooks(), initial());
        Assert.assertEq(expected = Some(Yarn.Value.Number(3.0)), YarnStorage.get("$hp", Conversation.storageOf(w)))

    @Test
    def testOpenAtWithEmitsNoCommandsBeforeTheLine(): Unit \ Assert =
        let w = Conversation.openAtWith(seeded(), program(), "A", 5, Clock.zero(), hooks(), initial());
        Assert.assertEq(expected = 0, List.length(fst(Conversation.takeCommands(w))))

    @Test
    def testOpenAtWithAMissingLineShowsNothing(): Unit \ Assert =
        let w = Conversation.openAtWith(seeded(), program(), "A", 99, Clock.zero(), hooks(), initial());
        Assert.assertEq(expected = "", Conversation.view(w)#line)

    @Test
    def testPlayFromCommandRunsThatCommandLive(): Unit \ Assert =
        Assert.assertEq(expected = "se" :: Nil, List.map(c -> c#name, fst(Conversation.takeCommands(playFromCommand()))))

    @Test
    def testPlayFromCommandStopsAtTheNextLine(): Unit \ Assert =
        Assert.assertEq(expected = "two", Conversation.view(playFromCommand())#line)

    @Test
    def testRevealAllShowsTheWholeLine(): Unit \ Assert =
        Assert.assertEq(expected = 3, Conversation.view(Conversation.revealAll(openA()))#visible)

    @Test
    def testStorageOfTheClosedTalkSeedsTheNextOpenWith(): Unit \ Assert =
        let first = Conversation.open(program(), "C", Clock.zero(), hooks(), initial());
        let second = Conversation.openWith(Conversation.storageOf(first), program(), "A", Clock.zero(), hooks(), initial());
        Assert.assertEq(expected = Some(Yarn.Value.Bool(true)), YarnStorage.get("$ran", Conversation.storageOf(second)))

    @Test
    def testOpenStartsWithEmptyVariables(): Unit \ Assert =
        Assert.assertEq(expected = None, YarnStorage.get("$ran", Conversation.storageOf(openA())))

    @Test
    def testViewExposesRubiesOfTheCurrentLine(): Unit \ Assert =
        let json = String.replace(src = "'", dst = "\"",
            "{'version': 2, 'files': ['r.yarn'], 'variables': [], 'nodes': ["
            + "{'title': 'R', 'file': 'r.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'line', 'line': 2, 'speaker': '', 'text': '舳先', 'parts': ["
            + "{'markup': 'ruby', 'value': 'へさき'},"
            + "{'text': '舳先'},"
            + "{'close': 'ruby'}]}]}]}");
        let prog = Yarn.fromJson(json) |> Option.getWithDefault(Yarn.empty());
        let w = Conversation.open(prog, "R", Clock.zero(), hooks(), initial());
        let rubyTexts = Conversation.view(w)#rubies |> List.map(r -> (r#start, r#length, r#text));
        Assert.assertEq(expected = (0, 2, "へさき") :: Nil, rubyTexts)

    @Test
    def testYarnWaitReportsHoldingAndIsWaiting(): Unit \ Assert =
        let json = String.replace(src = "'", dst = "\"",
            "{'version': 2, 'files': ['w.yarn'], 'variables': [], 'nodes': ["
            + "{'title': 'W', 'file': 'w.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'line', 'line': 2, 'speaker': '', 'text': 'before'},"
            + "{'kind': 'command', 'line': 3, 'name': 'wait', 'args': ['1.5']},"
            + "{'kind': 'line', 'line': 4, 'speaker': '', 'text': 'after'}]}]}");
        let prog = Yarn.fromJson(json) |> Option.getWithDefault(Yarn.empty());
        let w0 = Conversation.open(prog, "W", Clock.zero(), hooks(), initial());
        let w1 = Conversation.revealAll(w0) |> Conversation.advance(prog, Clock.zero(), hooks());
        Assert.assertEq(expected = (Conversation.Phase.Holding, true, true),
                        (Conversation.view(w1)#phase, Conversation.isWaiting(w1), Conversation.isBlocked(w1)))
}
