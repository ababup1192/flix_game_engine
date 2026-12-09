// Plugin.AutoSkip の規則のテスト（ゲームの Mod を引かない）。
mod TestPluginAutoSkip {

    use fge::{Clock, Yarn}
    use Plugin.{AutoSkip, Conversation}
    use Util.Json.Json

    pub enum Story

    type alias W = { conversation = Conversation.State[Story], autoSkip = AutoSkip.State }

    def treeText(): String =
        "{'version': 2, 'files': ['a.yarn'], 'variables': [], 'nodes': ["
        + "{'title': 'A', 'file': 'a.yarn', 'line': 1, 'headers': [], 'body': ["
        + "{'kind': 'line', 'line': 2, 'speaker': '', 'text': 'one'},"
        + "{'kind': 'line', 'line': 3, 'speaker': '', 'text': 'two'},"
        + "{'kind': 'options', 'line': 4, 'options': ["
        + "{'line': 4, 'text': 'go', 'body': []}]}]},"
        + "{'title': 'H', 'file': 'a.yarn', 'line': 10, 'headers': [], 'body': ["
        + "{'kind': 'command', 'line': 11, 'name': 'hold', 'args': []},"
        + "{'kind': 'line', 'line': 12, 'speaker': '', 'text': 'after'}]}]}"

    def program(): Yarn.Program =
        Yarn.fromJson(String.replace(src = "'", dst = "\"", treeText())) |> Option.getWithDefault(Yarn.empty())

    def hooks(): Conversation.Hooks[W] = {
        command = (_replay, cmd, w) ->
            if (cmd#name == "hold") (w, Conversation.Wants.Wait(2.0))
            else (w, Conversation.Wants.Nothing),
        line = (_, _, w) -> w,
        chose = (_, _, w) -> w,
        snapshot = _ -> Json.JNull,
        reset = (_, w) -> w
    }

    def cfg(skipUnread: Bool): AutoSkip.Config =
        { autoDelay = 1.0, skipInterval = 0.05, skipUnread = skipUnread }

    def open(node: String): W =
        Conversation.open(program(), node, Clock.zero(), hooks(),
            { conversation = Conversation.empty(), autoSkip = AutoSkip.empty() })

    @Test
    def testAutoAdvancesAfterDelayWhenTyped(): Unit \ Assert =
        let w0 = open("A") |> Conversation.revealAll |> AutoSkip.toggleAuto;
        let w1 = AutoSkip.tick(program(), cfg(false), 0.5, Clock.zero(), false, hooks(), w0);
        let w2 = AutoSkip.tick(program(), cfg(false), 0.6, Clock.zero(), false, hooks(), w1);
        Assert.assertEq(expected = ("one", "two"), (Conversation.view(w1)#line, Conversation.view(w2)#line))

    @Test
    def testSkipStopsOnUnreadLineWhenSkipUnreadIsFalse(): Unit \ Assert =
        let w0 = open("A") |> AutoSkip.toggleSkip;
        let w1 = AutoSkip.tick(program(), cfg(false), 0.1, Clock.zero(), false, hooks(), w0);
        Assert.assertEq(expected = (AutoSkip.Mode.Off, "one"), (AutoSkip.modeOf(w1), Conversation.view(w1)#line))

    @Test
    def testSkipAdvancesReadLineAndStopsAtChoices(): Unit \ Assert =
        let w0 = open("A") |> AutoSkip.toggleSkip;
        let w1 = AutoSkip.tick(program(), cfg(false), 0.1, Clock.zero(), true, hooks(), w0);
        let w2 = AutoSkip.tick(program(), cfg(false), 0.1, Clock.zero(), true, hooks(), w1);
        let w3 = AutoSkip.tick(program(), cfg(false), 0.1, Clock.zero(), true, hooks(), w2);
        Assert.assertEq(expected = (AutoSkip.Mode.Off, 1),
                        (AutoSkip.modeOf(w3), List.length(Conversation.view(w3)#options)))

    @Test
    def testSkipAdvancesUnreadWhenSkipUnreadIsTrue(): Unit \ Assert =
        let w0 = open("A") |> AutoSkip.toggleSkip;
        let w1 = AutoSkip.tick(program(), cfg(true), 0.1, Clock.zero(), false, hooks(), w0);
        Assert.assertEq(expected = (AutoSkip.Mode.Skip, "two"), (AutoSkip.modeOf(w1), Conversation.view(w1)#line))

    @Test
    def testSkipWaitsDuringHoldingWithoutStopping(): Unit \ Assert =
        let w0 = open("H") |> AutoSkip.toggleSkip;
        let w1 = AutoSkip.tick(program(), cfg(true), 0.1, Clock.zero(), true, hooks(), w0);
        Assert.assertEq(expected = (AutoSkip.Mode.Skip, Conversation.Phase.Holding),
                        (AutoSkip.modeOf(w1), Conversation.view(w1)#phase))
}
