// TestPluginNovelStage — Plugin.NovelStage（ADT 版）の純粋テスト（ゲームの Mod を引かない）。
mod TestPluginNovelStage {

    use fge::{Clock, Yarn}
    use Plugin.NovelStage

    pub enum Story

    def fitsAll(_lines: List[Plugin.MessagePage.Line]): Bool = true

    def sampleProgram(): Yarn.Program =
        let tree =
            "{'version': 2, 'files': ['assets/talk/01_start.yarn'], 'variables': [{'name': '$trust', 'value': 3}], 'nodes': ["
            + "{'title': 'Start', 'file': 'assets/talk/01_start.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'command', 'line': 3, 'name': 'window', 'args': ['bottom']},"
            + "{'kind': 'command', 'line': 4, 'name': 'audio', 'args': ['se', 'se_chime']},"
            + "{'kind': 'command', 'line': 5, 'name': 'give_item', 'args': ['potion', '1']},"
            + "{'kind': 'line', 'line': 6, 'speaker': 'chinatsu', 'text': 'こんにちは'},"
            + "{'kind': 'line', 'line': 7, 'speaker': 'minato', 'text': 'よろしくお願いします'}"
            + "]}]}";
        Yarn.fromJson(String.replace(src = "'", dst = "\"", tree)) |> Option.getWithDefault(Yarn.empty())

    def now0(): Clock.Time[Story] = Clock.zero()

    @Test
    pub def testEmptyStartsClosedAndViewModelIsNone(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let st: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let vm = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, now0(), cfg, st);
        Assert.assertTrue(NovelStage.isClosed(st) and Option.isEmpty(vm))

    @Test
    pub def testOpenEntersActiveAndShowsFirstLine(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let st1 = NovelStage.open(prog, "Start", now0(), cfg, fitsAll, st0);
        let st2 = NovelStage.tick(prog, 1.0, Clock.after(1.0, now0()), cfg, fitsAll, st1);
        let curText = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, Clock.after(1.0, now0()), cfg, st2)
            |> Option.flatMap(v -> v#page)
            |> Option.map(p -> p#currentText)
            |> Option.getWithDefault("");
        Assert.assertEq(expected = "こんにちは", curText)

    @Test
    pub def testOpenWithRoutesExtraCommandsPurely(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let onCmd = (_replay, cmd: Yarn.Command, acc: List[String]) -> (cmd#name :: acc, Plugin.Conversation.Wants.Nothing);
        let (_, seen) = NovelStage.openWith(prog, "Start", now0(), cfg, fitsAll, onCmd, st0, Nil);
        Assert.assertEq(expected = "audio" :: "give_item" :: Nil, List.reverse(seen))

    @Test
    pub def testAdvanceProgressesToSecondLineThenCloses(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let st1 = NovelStage.open(prog, "Start", now0(), cfg, fitsAll, st0);
        let st2 = NovelStage.tick(prog, 2.0, Clock.after(2.0, now0()), cfg, fitsAll, st1);
        let st3 = NovelStage.advance(prog, Clock.after(2.0, now0()), cfg, fitsAll, st2);
        let st4 = NovelStage.tick(prog, 2.0, Clock.after(4.0, now0()), cfg, fitsAll, st3);
        let st5 = NovelStage.advance(prog, Clock.after(4.0, now0()), cfg, fitsAll, st4);
        Assert.assertTrue(NovelStage.isClosed(st5))

    @Test
    pub def testViewModelAdaptsToPortraitAndLandscape(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let st1 = NovelStage.open(prog, "Start", now0(), cfg, fitsAll, st0);
        let wLandscape = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, now0(), cfg, st1)
            |> Option.flatMap(v -> v#page)
            |> Option.map(p -> p#layout#window#size#x)
            |> Option.getWithDefault(0.0);
        let wPortrait = NovelStage.viewModel({ x = 360.0, y = 640.0 }, 16.0, now0(), cfg, st1)
            |> Option.flatMap(v -> v#page)
            |> Option.map(p -> p#layout#window#size#x)
            |> Option.getWithDefault(0.0);
        Assert.assertTrue(wLandscape > wPortrait)

    @Test
    pub def testLiveStatusLineFormatsFileLineAndVars(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let st1 = NovelStage.open(prog, "Start", now0(), cfg, fitsAll, st0);
        let line = NovelStage.liveStatusLine(st1);
        Assert.assertTrue(String.contains({ substr = "line=assets/talk/01_start.yarn:6" }, line))

    @Test
    pub def testToJsonAndFromJsonRoundtrip(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let st1 = NovelStage.open(prog, "Start", now0(), cfg, fitsAll, st0);
        let json = NovelStage.toJson(st1);
        let restored = NovelStage.fromJson(prog, now0(), cfg, fitsAll, json);
        Assert.assertTrue(Option.map(NovelStage.isActive, restored) == Some(true))
}
