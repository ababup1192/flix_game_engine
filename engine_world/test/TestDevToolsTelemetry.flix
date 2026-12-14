// telemetry の組（App.Internal.DevTools.telemetryOf）が、コマを数え、頁の時計で 1 秒に 1 回だけ要約を渡し、診断を取り続けること。
mod App.Internal.DevTools.TestTelemetry {

    def timing(): App.Internal.Hitch.FrameTiming =
        { frame = 0i64, start = 0i64, updateNs = 2000000i64, renderNs = 3000000i64, pressed = Set#{}, reloaded = false }

    /// 受け渡しの口。due の答えと、送られた字の控えを持つ。
    def portOf(due: Bool, sent: Ref[List[String], Static]): App.Internal.DevTools.TelemetryPort =
        { due = _ -> due, send = json -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(json :: Ref.get(sent), sent) }, take = _ -> None, reply = _ -> () }

    def openState(hooks: App.Internal.DevTools.Hooks[Int32, {}, {}]): App.Internal.DevTools.State \ IO =
        let (_, tools) = run { App.Internal.DevTools.hookOpen(hooks, (_, _) -> checked_ecast(Ok((0, None)))) } with Fs.FileRead.runWithIO;
        tools

    def endFrameOf(hooks: App.Internal.DevTools.Hooks[Int32, {}, {}], st: App.Internal.DevTools.State): App.Internal.DevTools.State \ IO =
        App.Internal.DevTools.hookEndFrame(hooks, st, timing(), None, 0)

    @Test
    def testSendsSummaryWithOwnFrameCountWhenDue(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let sent = Ref.fresh(Static, Nil);
        let app = App.make(0) |> App.withStatusLine(w -> "hp=${w}");
        let hooks = App.Internal.DevTools.telemetryOf(app, None, portOf(true, sent));
        discard endFrameOf(hooks, endFrameOf(hooks, openState(hooks)));
        match Ref.get(sent) {
            case last :: _ :: Nil =>
                Assert.assertTrue(String.contains(substr = "\"frame\":2", last) and String.contains(substr = "\"status\":\"hp=0\"", last) and String.contains(substr = "\"updateMs\":2.0", last))
            case other => Assert.assertEq(expected = 2, List.length(other))
        }
    }

    def diagOf(instances: Int32): FrameDiagnostics.Diagnostics =
        { submitNs = 1000000i64, swapNs = 500000i64,
          scene3dCounts = { instances = instances, instanceKinds = { loose = instances, looseBatchable = instances | FrameDiagnostics.emptyInstanceKinds() }
                            | FrameDiagnostics.emptyScene3dCounts() } | FrameDiagnostics.empty() }

    /// diag つきでコマを締め、頁が置いた要求 request を捌かせて、返した応答の字（無ければ None）を返す。
    def askOver(request: String, frames: Int32): Option[String] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let replies = Ref.fresh(Static, Nil);
        let port = { take = _ -> checked_ecast(Some(request)), reply = text -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(text :: Ref.get(replies), replies) } | portOf(false, Ref.fresh(Static, Nil)) };
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, port);
        let st = List.range(0, frames) |> List.foldLeft((acc, _) -> App.Internal.DevTools.hookEndFrame(hooks, acc, timing(), Some(diagOf(900)), 0), openState(hooks));
        discard App.Internal.DevTools.answerDiag(port, st, request);
        List.head(Ref.get(replies))
    }

    // GET /diag は最後の診断を JSON 1 行で返し、frame・diag の内訳・timing の buildMs（描く所 − submit − swap）を含む。
    @Test
    def testGetDiagAnswersTheLastFrameAsJson(): Unit \ {Assert, IO} =
        match askOver("GET /diag", 3) {
            case Some(json) =>
                Assert.assertTrue(String.contains(substr = "{\"frame\":3,\"diag\":{", json) and String.contains(substr = "\"looseBatchable\":900", json)
                                  and String.contains(substr = "\"timing\":{\"updateMs\":2.0,\"buildMs\":1.5,", json) and not String.contains(substr = "\n", json))
            case None => Assert.assertTrue(false)
        }

    // 診断を受ける前の GET /diag は error の 1 行（空を返さない）。
    @Test
    def testGetDiagBeforeAnyFrameSaysSo(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Some("{\"error\":\"no frame diagnosed yet\"}"), askOver("GET /diag", 0))

    // GET /state など GET /diag でない要求は横取りせず、RemoteDebug の handleRemote へ渡す（/state の書式は RemoteDebug のまま）。
    @Test
    def testOtherRequestsAreNotIntercepted(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (None, None, None), (askOver("GET /state", 1), askOver("POST /diag", 1), askOver("GET /diagram", 1)))

    // GET /diag は /help の一覧に出る。
    @Test
    def testHelpListsDiag(): Unit \ Assert =
        Assert.assertTrue(String.contains(substr = "GET  /diag", App.RemoteDebug.helpText()))

    // sample の JSON に buildMs と diag が入る（既存の鍵はそのまま）。
    @Test
    def testSummaryCarriesBuildMsAndDiag(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let sent = Ref.fresh(Static, Nil);
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, portOf(true, sent));
        discard App.Internal.DevTools.hookEndFrame(hooks, openState(hooks), timing(), Some(diagOf(900)), 0);
        match Ref.get(sent) {
            case json :: _ =>
                Assert.assertTrue(String.contains(substr = "\"buildMs\":1.5", json) and String.contains(substr = "\"inst3d\":900", json)
                                  and String.contains(substr = "\"diag\":{\"submitMs\":1.00", json) and String.contains(substr = "\"looseBatchable\":900", json))
            case Nil => Assert.assertTrue(false)
        }
    }

    @Test
    def testSendsNothingWhenNotDue(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let sent = Ref.fresh(Static, Nil);
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, portOf(false, sent));
        discard endFrameOf(hooks, openState(hooks));
        Assert.assertEq(expected = 0, List.length(Ref.get(sent)))
    }

    @Test
    def testKeepsCollectingDiagnostics(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let sent = Ref.fresh(Static, Nil);
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, portOf(false, sent));
        Assert.assertTrue(App.Internal.DevTools.hookWantsDiagnostics(hooks, openState(hooks)))
    }

    @Test
    def testSummaryEscapesQuotesAndNewlinesInStatusLine(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let sent = Ref.fresh(Static, Nil);
        let app = App.make(0) |> App.withStatusLine(_ -> "say \"hi\"\nthere");
        let hooks = App.Internal.DevTools.telemetryOf(app, None, portOf(true, sent));
        discard endFrameOf(hooks, openState(hooks));
        match Ref.get(sent) {
            case json :: _ => Assert.assertTrue(String.contains(substr = "\"status\":\"say \\\"hi\\\" there\"", json))
            case Nil       => Assert.assertTrue(false)
        }
    }
}
