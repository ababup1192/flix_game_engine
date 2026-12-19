// ブラウザ版の組（App.DevTools.startOfQuery）が、URL のクエリを始まりの名前と引数に変えること。
mod App.DevTools.TestBrowser {

    @Test
    def testFirstKeyNamesTheStartAndEveryPairIsAnArg(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("talk", "Lair") :: ("line", "46") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair", "line" => "46"})), start)

    @Test
    def testPageSwitchKeyIsLeftOut(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("fge", "fps,webgl2") :: ("talk", "Lair") :: ("line", "46") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair", "line" => "46"})), start)

    @Test
    def testServiceWorkerEscapeKeyIsLeftOut(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("sw", "0") :: ("talk", "Lair") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair"})), start)

    @Test
    def testPageKeysAreOnlyFgeAndSw(): Unit \ Assert =
        Assert.assertEq(expected = Set#{"fge", "sw"}, App.DevTools.pageQueryKeys())

    @Test
    def testOnlyPageSwitchKeyHasNoStart(): Unit \ Assert =
        Assert.assertEq(expected = None, App.DevTools.startOfQuery(("fge", "fps") :: ("sw", "0") :: Nil))

    @Test
    def testOldPageKeysAreLeftOut(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("input", "touch") :: ("talk", "Lair") :: ("size", "small") :: ("line", "46") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair", "line" => "46"})), start)

    @Test
    def testOldLoaderKeysAreLeftOut(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(
            ("backend", "webgl2") :: ("talk", "Lair") :: ("net", "4g") :: ("deferred", "0") ::
            ("sw", "0") :: ("usedAssets", "1") :: ("webgpuFail", "prepare") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair"})), start)

    @Test
    def testEmptyQueryHasNoStart(): Unit \ Assert =
        Assert.assertEq(expected = None, App.DevTools.startOfQuery(Nil))

    @Test
    def testOnlyOldPageKeysHaveNoStart(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("glcheck", "1") :: ("orientation", "portrait") :: ("capture", "30") :: Nil);
        Assert.assertEq(expected = None, start)

    @Test
    def testKeyWithoutNameIsLeftOut(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("", "x") :: ("talk", "Lair") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair"})), start)

    @Test
    def testValuesKeepSpacesAndNewlines(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("talk", "Lair") :: ("edit.38", "おや、\nそう だね") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair", "edit.38" => "おや、\nそう だね"})), start)

    @Test
    def testLaterDuplicateKeyWins(): Unit \ Assert =
        let start = App.DevTools.startOfQuery(("talk", "Lair") :: ("line", "1") :: ("line", "46") :: Nil);
        Assert.assertEq(expected = Some(("talk", Map#{"talk" => "Lair", "line" => "46"})), start)

    @Test
    def testBrowserWithTouchNotifiesOnlyOnChange(): Unit \ {Assert, IO} =
        let calls = unsafe { Read[Global], Write[Global] } as IO { Ref.fresh(Global, Nil) };
        let app = App.make("village") |> App.withTouchPreset(w -> w);
        let App.DevToolsFactory.DevToolsFactory(makeHooks) = App.DevTools.browserWithTouch(Nil, name -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(name :: Ref.get(calls), calls) });
        let hooks = makeHooks(app);
        let (_, st0) = run { App.Internal.DevTools.hookOpen(hooks, (_, _) -> checked_ecast(Ok(("village", None)))) } with Fs.FileRead.runWithIO;
        let timing = { frame = 1i64, start = 0i64, updateNs = 0i64, renderNs = 0i64, pressed = Set#{}, reloaded = false };
        let st1 = App.Internal.DevTools.hookEndFrame(hooks, st0, timing, None, "village");
        let st2 = App.Internal.DevTools.hookEndFrame(hooks, st1, timing, None, "village");
        let _st3 = App.Internal.DevTools.hookEndFrame(hooks, st2, timing, None, "race");
        let port = { due = _ -> checked_ecast(false), send = _ -> checked_ecast(()), take = _ -> checked_ecast(None), reply = _ -> checked_ecast(()) };
        let App.DevToolsFactory.DevToolsFactory(makeTel) = App.DevTools.browserWithTelemetryAndTouch(Nil, port, _ -> checked_ecast(()));
        let _telHooks = makeTel(app);
        Assert.assertEq(expected = "village" :: "race" :: Nil, List.reverse(unsafe { Read[Global], Write[Global] } as IO { Ref.get(calls) }))
}
