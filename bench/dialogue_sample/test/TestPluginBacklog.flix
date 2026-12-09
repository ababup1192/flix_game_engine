// Plugin.Backlog の規則のテスト（ゲームの Mod と .yarn を引かない。木の JSON を手で書く）。
mod TestPluginBacklog {

    use fge::{Clock, Yarn, YarnRunner}
    use Plugin.Backlog
    use Plugin.Conversation
    use Util.Json.Json

    pub enum Story

    type alias W = { conversation = Conversation.State[Story], backlog = Backlog.State }

    def treeText(): String =
        "{'version': 2, 'files': ['t.yarn'], 'variables': [], 'nodes': ["
        + "{'title': 'A', 'file': 't.yarn', 'line': 1, 'headers': [], 'body': ["
        + "{'kind': 'line', 'line': 3, 'speaker': 'p', 'text': 'one'},"
        + "{'kind': 'line', 'line': 5, 'speaker': 'p', 'text': 'two'},"
        + "{'kind': 'options', 'line': 6, 'options': ["
        + "{'line': 6, 'text': 'yes', 'body': [{'kind': 'set', 'line': 7, 'name': '$ran', 'expr': {'kind': 'value', 'value': true}}, {'kind': 'line', 'line': 7, 'speaker': 'p', 'text': 'three'}]},"
        + "{'line': 8, 'text': 'no', 'body': []}]}]}]}"

    def program(): Yarn.Program =
        Yarn.fromJson(String.replace(src = "'", dst = "\"", treeText())) |> Option.getWithDefault(Yarn.empty())

    def hooks(): Conversation.Hooks[W] =
        { command = (_, _, w) -> (w, Conversation.Wants.Nothing),
          line = Backlog.recordLine,
          chose = Backlog.recordChoice,
          snapshot = _ -> Json.JNull,
          reset = (_, w) -> w }

    def openWith(limit: Int32): W =
        Conversation.open(program(), "A", Clock.zero(), hooks(), { conversation = Conversation.empty(), backlog = Backlog.empty(limit) })

    def opened(): W = openWith(50)

    def next(w: W): W = Conversation.advance(program(), Clock.zero(), hooks(), Conversation.revealAll(w))

    def pickYes(w: W): W = Conversation.pick(program(), 0, Clock.zero(), hooks(), w)

    def textsOf(w: W): List[String] = List.map(item -> item#text, Backlog.view(w))

    @Test
    def testLinesAreRecordedOldestFirst(): Unit \ Assert =
        Assert.assertEq(expected = "one" :: "two" :: Nil, textsOf(next(opened())))

    @Test
    def testAChosenOptionIsRecordedBetweenTheLines(): Unit \ Assert =
        Assert.assertEq(expected = "one" :: "two" :: "yes" :: "three" :: Nil, textsOf(pickYes(next(next(opened())))))

    @Test
    def testAChosenOptionCannotBeReturnedTo(): Unit \ Assert =
        let w = pickYes(next(next(opened())));
        Assert.assertEq(expected = false :: Nil, List.filter(i -> i#kind == Backlog.Kind.Chose, Backlog.view(w)) |> List.map(i -> i#canReturn))

    @Test
    def testTheSameLineIsRecordedOnce(): Unit \ Assert =
        let w = opened();
        let again = Backlog.recordLine(Conversation.Replay.Live, { speaker = "p", text = "one", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } }, w);
        Assert.assertEq(expected = 1, List.length(Backlog.view(again)))

    @Test
    def testOldRowsDropWhenOverTheLimit(): Unit \ Assert =
        Assert.assertEq(expected = "two" :: Nil, textsOf(next(openWith(1))))

    @Test
    def testLineIsReadOnceShown(): Unit \ Assert =
        let w = opened();
        let line = { speaker = "p", text = "one", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } };
        let other = { text = "two", source = { file = "t.yarn", line = 5 } | line };
        Assert.assertEq(expected = (true, false), (Backlog.isRead(line, w), Backlog.isRead(other, w)))

    @Test
    def testReadKeysSurviveARoundTrip(): Unit \ Assert =
        let keys = Backlog.readKeys(opened());
        let w = Backlog.withRead(keys, { backlog = Backlog.empty(5) | opened() });
        Assert.assertEq(expected = keys, Backlog.readKeys(w))

    @Test
    def testRollbackGoesToThePreviousLineAndDropsTheLatest(): Unit \ Assert =
        let w = Backlog.rollback(program(), Clock.zero(), hooks(), next(opened()));
        Assert.assertEq(expected = ("one", "one" :: Nil), (Conversation.view(w)#line, textsOf(w)))

    @Test
    def testRollbackAtTheFirstLineChangesNothing(): Unit \ Assert =
        let w = Backlog.rollback(program(), Clock.zero(), hooks(), opened());
        Assert.assertEq(expected = "one" :: Nil, textsOf(w))

    @Test
    def testRollbackToALineOverAChoiceDropsTheChoiceToo(): Unit \ Assert =
        let w = Backlog.rollbackTo(program(), Clock.zero(), hooks(), 1, pickYes(next(next(opened()))));
        Assert.assertEq(expected = ("two", "one" :: "two" :: Nil), (Conversation.view(w)#line, textsOf(w)))

    def isSet(w: W): Bool =
        YarnRunner.valueOf("$ran", w#conversation#runner) |> Option.exists(v -> v == Yarn.Value.Bool(true))

    @Test
    def testRollbackOverAChoiceUndoesItsVariables(): Unit \ Assert =
        let chose = pickYes(next(next(opened())));
        let back = Backlog.rollbackTo(program(), Clock.zero(), hooks(), 1, chose);
        Assert.assertEq(expected = (true, false), (isSet(chose), isSet(back)))

    @Test
    def testRestartKeepsOnlyTheShownLine(): Unit \ Assert =
        Assert.assertEq(expected = "two" :: Nil, textsOf(Backlog.restart(next(opened()))))

    @Test
    def testRollbackToAChoiceRowDoesNothing(): Unit \ Assert =
        let w = pickYes(next(next(opened())));
        Assert.assertEq(expected = textsOf(w), textsOf(Backlog.rollbackTo(program(), Clock.zero(), hooks(), 2, w)))

    @Test
    def testLastWasReadIsFalseFirstTimeAndTrueWhenRevisited(): Unit \ Assert =
        let first = opened();
        let line1 = first#conversation#line;
        let dup = match line1 {
            case Some(l) => Backlog.recordLine(Conversation.Replay.Live, l, first)
            case None    => first
        };
        let second = next(dup);
        let back = Backlog.rollback(program(), Clock.zero(), hooks(), second);
        Assert.assertEq(expected = (false, false, true),
                        (Backlog.lastWasRead(first), Backlog.lastWasRead(dup), Backlog.lastWasRead(back)))
}
