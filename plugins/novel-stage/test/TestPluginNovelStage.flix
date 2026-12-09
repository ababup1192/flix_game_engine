// Plugin.NovelStage の規則のテスト（ゲームの Mod を引かない）。
mod TestPluginNovelStage {

    use fge::{Clock, Yarn}
    use Plugin.{Conversation, NovelStage}

    pub enum Story

    type alias W = { conversation = Conversation.State[Story], stage = NovelStage.State }

    def treeText(): String =
        "{'version': 2, 'files': ['s.yarn'], 'variables': [], 'nodes': ["
        + "{'title': 'A', 'file': 's.yarn', 'line': 1, 'headers': [], 'body': ["
        + "{'kind': 'command', 'line': 2, 'name': 'bg', 'args': ['harbor', 'grade=morning', 'time=2']},"
        + "{'kind': 'command', 'line': 3, 'name': 'window', 'args': ['nvl']},"
        + "{'kind': 'command', 'line': 4, 'name': 'audio', 'args': ['ambience', 'amb_waves']},"
        + "{'kind': 'line', 'line': 5, 'speaker': '', 'text': 'first'},"
        + "{'kind': 'command', 'line': 6, 'name': 'show', 'args': ['minato', 'plain', 'at=right']},"
        + "{'kind': 'command', 'line': 7, 'name': 'fx', 'args': ['rain']},"
        + "{'kind': 'command', 'line': 8, 'name': 'shake', 'args': []},"
        + "{'kind': 'line', 'line': 9, 'speaker': 'minato', 'text': 'hello'},"
        + "{'kind': 'command', 'line': 10, 'name': 'window', 'args': ['clear']},"
        + "{'kind': 'command', 'line': 11, 'name': 'hide', 'args': ['minato']},"
        + "{'kind': 'line', 'line': 12, 'speaker': '', 'text': 'cleared'}]}]}"

    def program(): Yarn.Program =
        Yarn.fromJson(String.replace(src = "'", dst = "\"", treeText())) |> Option.getWithDefault(Yarn.empty())

    def hooks(): Conversation.Hooks[W] = {
        command = NovelStage.onCommand,
        line = (r, l, w) -> NovelStage.onLine(r, l, false, w),
        chose = (_, _, w) -> w,
        snapshot = NovelStage.snapshot,
        reset = NovelStage.reset
    }

    def opened(): W =
        Conversation.open(program(), "A", Clock.zero(), hooks(),
            { conversation = Conversation.empty(), stage = NovelStage.empty() })

    def next(w: W): W =
        Conversation.revealAll(w) |> Conversation.advance(program(), Clock.zero(), hooks())

    @Test
    def testBgWindowAndAmbienceAreApplied(): Unit \ Assert =
        let v = NovelStage.view(opened());
        Assert.assertEq(expected = ("harbor", "morning", NovelStage.WindowMode.Nvl, "amb_waves", 1),
                        (v#bg, v#grade, v#windowMode, v#ambience, List.length(v#nvlLines)))

    @Test
    def testShowFxShakeAndNvlAccumulate(): Unit \ Assert =
        let w = next(opened());
        let v = NovelStage.view(w);
        let actor = NovelStage.actorOf("minato", w) |> Option.map(a -> (a#expr, a#pos));
        Assert.assertEq(expected = (Some(("plain", "right")), "rain", true, 2),
                        (actor, v#fx, v#flash > 0.5, List.length(v#nvlLines)))

    @Test
    def testWindowClearAndHideUpdateState(): Unit \ Assert =
        let w = next(next(opened()));
        let v = NovelStage.view(w);
        Assert.assertEq(expected = (None, 1), (NovelStage.actorOf("minato", w) |> Option.map(a -> a#id), List.length(v#nvlLines)))

    @Test
    def testSnapshotAndResetRoundTripStage(): Unit \ Assert =
        let w1 = next(opened());
        let snap = NovelStage.snapshot(w1);
        let w2 = NovelStage.reset(snap, { conversation = Conversation.empty(), stage = NovelStage.empty() });
        let v = NovelStage.view(w2);
        Assert.assertEq(expected = ("harbor", "morning", "amb_waves", "rain", Some("plain")),
                        (v#bg, v#grade, v#ambience, v#fx, NovelStage.actorOf("minato", w2) |> Option.map(a -> a#expr)))
}
