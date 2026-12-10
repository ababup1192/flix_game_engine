// TestPluginNovelStage — Plugin.NovelStage（不透明 ADT・Driver 版）の純粋テスト。
mod TestPluginNovelStage {

    use fge::{App, Clock, Yarn, YarnStorage}
    use Plugin.NovelStage

    pub enum Story

    def fitsAll(_lines: List[Plugin.MessagePage.Line]): Bool = true

    def sampleProgram(): Yarn.Program =
        let tree =
            "{'version': 2, 'files': ['assets/talk/01_start.yarn'], 'variables': [{'name': '$trust', 'value': 3}], 'nodes': ["
            + "{'title': 'Start', 'file': 'assets/talk/01_start.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'command', 'line': 3, 'name': 'window', 'args': ['adv']},"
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
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), ());
        let (st2, _) = NovelStage.tick(drv, 1.0, Clock.after(1.0, now0()), st1, ());
        let curText = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, Clock.after(1.0, now0()), cfg, st2)
            |> Option.flatMap(v -> NovelStage.frameViewRec(v)#page)
            |> Option.map(p -> p#currentText)
            |> Option.getWithDefault("");
        Assert.assertEq(expected = "こんにちは", curText)

    @Test
    pub def testDriverRoutesNamedCommandsFallbackAndOnLine(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[List[String]] =
            NovelStage.driver(sampleProgram(), cfg, fitsAll)
                |> NovelStage.withCommand("audio", (_r, cmd, acc) -> ("named:${cmd#name}" :: acc, Plugin.Conversation.Wants.Nothing))
                |> NovelStage.withFallback((_r, cmd, acc) -> ("fb:${cmd#name}" :: acc, Plugin.Conversation.Wants.Nothing))
                |> NovelStage.withOnLine((_r, ln, acc) -> "line:${ln#speaker}" :: acc);
        let (_, seen) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), Nil);
        Assert.assertEq(expected = "named:audio" :: "fb:give_item" :: "line:chinatsu" :: Nil, List.reverse(seen))

    @Test
    pub def testAdvanceProgressesToSecondLineThenCloses(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), ());
        let (st2, _) = NovelStage.tick(drv, 2.0, Clock.after(2.0, now0()), st1, ());
        let (st3, _) = NovelStage.advance(drv, Clock.after(2.0, now0()), st2, ());
        let (st4, _) = NovelStage.tick(drv, 2.0, Clock.after(4.0, now0()), st3, ());
        let (st5, _) = NovelStage.advance(drv, Clock.after(4.0, now0()), st4, ());
        Assert.assertTrue(NovelStage.isClosed(st5))

    @Test
    pub def testViewModelAdaptsToPortraitAndLandscape(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), ());
        let wLandscape = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, now0(), cfg, st1)
            |> Option.flatMap(v -> NovelStage.frameViewRec(v)#page)
            |> Option.map(p -> p#layout#window#size#x)
            |> Option.getWithDefault(0.0);
        let wPortrait = NovelStage.viewModel({ x = 360.0, y = 640.0 }, 16.0, now0(), cfg, st1)
            |> Option.flatMap(v -> NovelStage.frameViewRec(v)#page)
            |> Option.map(p -> p#layout#window#size#x)
            |> Option.getWithDefault(0.0);
        Assert.assertTrue(wLandscape > wPortrait)

    @Test
    pub def testClosedRoundtripPreservesYarnStorage(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let storage = YarnStorage.set("$trust", Yarn.Value.Number(9.0), YarnStorage.empty());
        let st1 = NovelStage.withStorage(storage, st0);
        let json = NovelStage.toJson(st1);
        let restored = NovelStage.fromJson(drv, now0(), json, ())
            |> Result.toOption
            |> Option.flatMap(pair -> YarnStorage.get("$trust", NovelStage.storageOf(fst(pair))));
        Assert.assertEq(expected = Some(Yarn.Value.Number(9.0)), restored)

    @Test
    pub def testActiveRoundtripAndInvalidJsonRejected(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), ());
        let okRes = NovelStage.fromJson(drv, now0(), NovelStage.toJson(st1), ());
        let badRes = NovelStage.fromJson(drv, now0(), Util.Json.Json.JObject(Map.empty()), ());
        let isOk = match okRes { case Ok((s, _)) => NovelStage.isActive(s) case Err(_) => false };
        let isErr = match badRes { case Err(_) => true case Ok(_) => false };
        Assert.assertTrue(isOk and isErr)

    @Test
    pub def testLiveStatusLineFormatsFileLineAndVars(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), ());
        let line = NovelStage.liveStatusLine(st1);
        Assert.assertTrue(String.contains({ substr = "line=assets/talk/01_start.yarn:6" }, line))

    @Test
    pub def testRollbackRestoresAdditiveExtViaSnapshot(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let toJ = (n: Int32) -> Util.Json.Json.JNumber(Int32.toBigDecimal(n));
        let reset = (j: Util.Json.Json, fallback: Int32) -> match j {
            case Util.Json.Json.JNumber(bd) => BigDecimal.tryToInt32(bd) |> Option.getWithDefault(fallback)
            case _                          => fallback
        };
        let drv: NovelStage.Driver[Int32] =
            NovelStage.driver(sampleProgram(), cfg, fitsAll)
                |> NovelStage.withOnLine((_r, _ln, count) -> count + 1)
                |> NovelStage.withExtSnapshot(toJ, reset);
        let (st1, c1) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), 0);
        let (st2, c2) = NovelStage.tick(drv, 2.0, Clock.after(2.0, now0()), st1, c1);
        let (st3, c3) = NovelStage.advance(drv, Clock.after(2.0, now0()), st2, c2);
        let (_, cBack) = NovelStage.rollback(drv, Clock.after(3.0, now0()), st3, c3);
        Assert.assertEq(expected = (1, 2, 1), (c1, c3, cBack))

    @Test
    pub def testWithCommandAfterRunsAfterStandardCommand(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[List[String]] =
            NovelStage.driver(sampleProgram(), cfg, fitsAll)
                |> NovelStage.withCommandAfter("window", (_r, cmd, acc) -> (cmd#name :: acc, Plugin.Conversation.Wants.Nothing));
        let (st1, seen) = NovelStage.open(drv, "Start", now0(), NovelStage.empty(cfg), Nil);
        let hasPage = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, now0(), cfg, st1)
            |> Option.flatMap(v -> NovelStage.frameViewRec(v)#page)
            |> Option.nonEmpty;
        Assert.assertEq(expected = (true, "window" :: Nil), (hasPage, seen))

    @Test
    pub def testToJsonWithNullExtPreservesCallerExtOnSnapshotDriver(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let st0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let plainJson = NovelStage.toJson(st0);
        let drv: NovelStage.Driver[Int32] =
            NovelStage.driver(sampleProgram(), cfg, fitsAll)
                |> NovelStage.withExtSnapshot(
                    n -> Util.Json.Json.JNumber(Int32.toBigDecimal(n)),
                    (_j, _fallback) -> -999
                );
        let restoredExt = NovelStage.fromJson(drv, now0(), plainJson, 42)
            |> Result.map(snd);
        Assert.assertEq(expected = Ok(42), restoredExt)

    @Test
    pub def testAttachLiveUpdatesExtOnTalkStart(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let makeDrv = (p: Yarn.Program) ->
            NovelStage.driver(p, cfg, fitsAll)
                |> NovelStage.withCommand("audio", (_r, cmd, acc) -> (cmd#name :: acc, Plugin.Conversation.Wants.Nothing));
        let initW = { prog = prog, stage = (NovelStage.empty(cfg): NovelStage.Stage[Story]), seen = (Nil: List[String]) };
        let app = App.game({ init = initW, update = (_, w) -> w, view = (_, _) -> Nil, reloads = Nil })
            |> NovelStage.attachLive({
                programOf = w -> w#prog,
                setProgram = (p, w) -> { prog = p | w },
                driverOf = (p, _) -> makeDrv(p),
                nowOf = _ -> now0(),
                getStage = w -> w#stage,
                setStage = (s, w) -> { stage = s | w },
                extOf = w -> w#seen,
                setExt = (e, w) -> { seen = e | w }
            });
        let starts = App.RemoteDebug.startsText(app);
        Assert.assertTrue(String.contains({ substr = "talk\t" }, starts))

    @Test
    pub def testOverlayAutoAdvancesIndependentlyOfAutoSkip(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (st1, _) = NovelStage.openAs(drv, NovelStage.Presentation.Overlay, "Start", now0(), NovelStage.empty(cfg), ());
        let (st2, _) = NovelStage.tick(drv, 1.0, Clock.after(1.0, now0()), st1, ());
        let (st3, _) = NovelStage.tick(drv, 2.0, Clock.after(3.0, now0()), st2, ());
        let (st4, _) = NovelStage.tick(drv, 1.0, Clock.after(4.0, now0()), st3, ());
        let text4 = NovelStage.viewModel({ x = 480.0, y = 300.0 }, 16.0, Clock.after(4.0, now0()), cfg, st4)
            |> Option.flatMap(v -> NovelStage.frameViewRec(v)#page)
            |> Option.map(p -> p#currentText)
            |> Option.getWithDefault("");
        Assert.assertEq(expected = (Some(NovelStage.Presentation.Overlay), "よろしくお願いします"),
                        (NovelStage.presentationOf(st4), text4))

    @Test
    pub def testModalInterruptsOverlayAndRestartPreventsRollbackToBanter(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(sampleProgram(), cfg, fitsAll);
        let (stOv, _) = NovelStage.openAs(drv, NovelStage.Presentation.Overlay, "Start", now0(), NovelStage.empty(cfg), ());
        let (stMod, _) = NovelStage.openAs(drv, NovelStage.Presentation.Modal, "Start", Clock.after(1.0, now0()), stOv, ());
        let rowsCount = List.length(NovelStage.backlogView(stMod));
        Assert.assertEq(expected = (Some(NovelStage.Presentation.Modal), 1), (NovelStage.presentationOf(stMod), rowsCount))

    @Test
    pub def testDialogueEventsOfEmitsLineAndClosedEvents(): Unit \ Assert =
        let cfg = NovelStage.defaultConfig();
        let prog = sampleProgram();
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(prog, cfg, fitsAll);
        let w0: NovelStage.Stage[Story] = NovelStage.empty(cfg);
        let (w1, _) = NovelStage.openAs(drv, NovelStage.Presentation.Overlay, "Start", now0(), w0, ());
        let access: NovelStage.LiveAccess[NovelStage.Stage[Story], Story, Unit] = {
            programOf = _ -> prog,
            setProgram = (_, s) -> s,
            driverOf = (_, _) -> drv,
            nowOf = _ -> now0(),
            getStage = s -> s,
            setStage = (s, _) -> s,
            extOf = _ -> (),
            setExt = (_, s) -> s
        };
        let evsOpen = NovelStage.dialogueEventsOf(access)({ before = w0, after = w1 });
        let evsClose = NovelStage.dialogueEventsOf(access)({ before = w1, after = w0 });
        let openIds = evsOpen |> List.map(e -> e#id);
        let closeIds = evsClose |> List.map(e -> e#id);
        Assert.assertEq(expected = ("dialogue_line" :: Nil, "dialogue_closed" :: Nil), (openIds, closeIds))

    @Test
    pub def testKeepBackdropOnClosePreservesLastBackdrop(): Unit \ Assert =
        let cfgDefault = NovelStage.defaultConfig();
        let cfgKeep = NovelStage.withKeepBackdropOnClose(true, cfgDefault);
        let tree =
            "{'version': 2, 'files': ['assets/talk/end.yarn'], 'variables': [], 'nodes': ["
            + "{'title': 'End', 'file': 'assets/talk/end.yarn', 'line': 1, 'headers': [], 'body': ["
            + "{'kind': 'command', 'line': 2, 'name': 'bg', 'args': ['sunset']},"
            + "{'kind': 'line', 'line': 3, 'speaker': 'A', 'text': '終わり。'}"
            + "]}]}";
        let prog = Yarn.fromJson(String.replace(src = "'", dst = "\"", tree)) |> Option.getWithDefault(Yarn.empty());
        let drv: NovelStage.Driver[Unit] = NovelStage.driver(prog, cfgKeep, fitsAll);
        let (st1, _) = NovelStage.open(drv, "End", now0(), NovelStage.empty(cfgKeep), ());
        let (st2, _) = NovelStage.tick(drv, 5.0, Clock.after(5.0, now0()), st1, ());
        let (stClosed, _) = NovelStage.advance(drv, Clock.after(5.1, now0()), st2, ());
        let whenFalse = NovelStage.closedBackdropView(Clock.after(5.2, now0()), cfgDefault, stClosed) |> Option.isEmpty;
        let whenTrue = not Option.isEmpty(NovelStage.closedBackdropView(Clock.after(5.2, now0()), cfgKeep, stClosed));
        Assert.assertEq(expected = (true, true, true), (NovelStage.isClosed(stClosed), whenFalse, whenTrue))
}
