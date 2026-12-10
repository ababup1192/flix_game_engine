// TestPluginNovelStage — Plugin.NovelStage の純粋テスト（ゲームの Mod を引かない）。
mod TestPluginNovelStage {

    use fge::{App, Clock, Yarn}

    pub enum Story

    def sampleProgram(): Yarn.Program =
        let tree =
            "{'version': 2, 'files': ['01_start.yarn'], 'variables': [{'name': '$stars', 'value': 0}], 'nodes': ["
            + "{'title': 'Start', 'file': '01_start.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'command', 'line': 3, 'name': 'audio', 'args': ['se', 'se_chime']},"
            + "{'kind': 'command', 'line': 4, 'name': 'audio', 'args': ['bgm', 'bgm_night']},"
            + "{'kind': 'command', 'line': 5, 'name': 'give_item', 'args': ['potion', '1']},"
            + "{'kind': 'line', 'line': 6, 'speaker': 'chinatsu', 'text': 'こんにちは'},"
            + "{'kind': 'options', 'line': 7, 'options': ["
            + "{'line': 7, 'text': 'はい', 'body': [{'kind': 'set', 'line': 8, 'name': '$stars', 'expr': {'kind': 'value', 'value': 1}}, {'kind': 'line', 'line': 9, 'speaker': 'chinatsu', 'text': 'ありがとう'}]},"
            + "{'line': 10, 'text': 'いいえ', 'body': [{'kind': 'line', 'line': 11, 'speaker': 'chinatsu', 'text': 'またね'}]}]}]}]}";
        Yarn.fromJson(String.replace(src = "'", dst = "\"", tree)) |> Option.getWithDefault(Yarn.empty())

    def alwaysFits(_lines: List[Plugin.MessagePage.Line]): Bool = true

    @Test
    def testEmptyKeepsBgmUnsetForHybridGames(): Unit \ Assert =
        let st: Plugin.NovelStage.State[Story] = Plugin.NovelStage.empty(Plugin.NovelStage.defaultConfig());
        Assert.assertEq(expected = None, st#bgm)

    @Test
    def testOpenRecordsSfxBgmAndCustomCommand(): Unit \ Assert =
        let cfg = Plugin.NovelStage.defaultConfig();
        let st = Plugin.NovelStage.open(sampleProgram(), "Start", Clock.zero(), cfg, alwaysFits, Plugin.NovelStage.empty(cfg));
        let (sfx, st1) = Plugin.NovelStage.takeSfx(st);
        let (custom, _) = Plugin.NovelStage.takeCustomCommands(st1);
        Assert.assertEq(expected = ("se_chime" :: Nil, Some("bgm_night"), ("give_item", "potion" :: "1" :: Nil) :: Nil),
                        (sfx, st1#bgm, custom))

    @Test
    def testTakeSfxClearsQueueToAvoidDoublePlay(): Unit \ Assert =
        let cfg = Plugin.NovelStage.defaultConfig();
        let st = Plugin.NovelStage.open(sampleProgram(), "Start", Clock.zero(), cfg, alwaysFits, Plugin.NovelStage.empty(cfg));
        let (_, st1) = Plugin.NovelStage.takeSfx(st);
        let (second, _) = Plugin.NovelStage.takeSfx(st1);
        Assert.assertEq(expected = Nil, second)

    @Test
    def testViewModelAdaptsToBothLandscapeAndPortrait(): Unit \ Assert =
        let cfg = Plugin.NovelStage.defaultConfig();
        let st = Plugin.NovelStage.open(sampleProgram(), "Start", Clock.zero(), cfg, alwaysFits, Plugin.NovelStage.empty(cfg));
        let land = Plugin.NovelStage.viewModel({ x = 480.0, y = 300.0 }, 40.0, Clock.zero(), cfg, st);
        let port = Plugin.NovelStage.viewModel({ x = 360.0, y = 640.0 }, 40.0, Clock.zero(), cfg, st);
        Assert.assertTrue(land#layout#window#size#x > port#layout#window#size#x and port#layout#window#size#y >= 0.0)

    @Test
    def testLiveStatusLineEmitsFileLineAndVars(): Unit \ Assert =
        let cfg = Plugin.NovelStage.defaultConfig();
        let st = Plugin.NovelStage.open(sampleProgram(), "Start", Clock.zero(), cfg, alwaysFits, Plugin.NovelStage.empty(cfg));
        let line = Plugin.NovelStage.liveStatusLine(Some(st));
        Assert.assertTrue(String.contains(substr = "line=01_start.yarn:", line) and String.contains(substr = "vars=", line))

    @Test
    def testToJsonRoundTripRestoresBgmAndFx(): Unit \ Assert =
        let cfg = Plugin.NovelStage.defaultConfig();
        let st = { bgm = Some("bgm_night"), fx = "rain" | Plugin.NovelStage.empty(cfg) };
        let restored = Plugin.NovelStage.fromJson(Plugin.NovelStage.empty(cfg), Plugin.NovelStage.toJson(st));
        Assert.assertEq(expected = (Some("bgm_night"), "rain"), (restored#bgm, restored#fx))

    @Test
    def testAttachLivePreservesExistingStarts(): Unit \ Assert =
        let prog = sampleProgram();
        let cfg = Plugin.NovelStage.defaultConfig();
        let initW = { prog = prog, stage = (None: Option[Plugin.NovelStage.State[Story]]), now = Clock.zero() };
        let titleStart = { name = "title", doc = "Title", args = Map.empty(), build = (w, _) -> Ok(w) };
        let app = App.game({ init = initW, update = (_, w) -> w, view = (_, _) -> Nil, reloads = Nil })
            |> App.withStarts(titleStart :: Nil)
            |> Plugin.NovelStage.attachLive({
                programOf = w -> w#prog,
                setProgram = (p, w) -> { prog = p | w },
                configOf = _ -> cfg,
                fitsOf = _ -> alwaysFits,
                nowOf = w -> w#now,
                getStage = w -> w#stage,
                setStage = (s, w) -> { stage = Some(s) | w }
            });
        Assert.assertTrue(String.startsWith(prefix = "title\tTitle\ntalk\t", App.RemoteDebug.startsText(app)))
}
