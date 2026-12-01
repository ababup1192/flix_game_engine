// telemetry の組（App.Internal.DevTools.telemetryOf）が、コマを数え、頁の時計で 1 秒に 1 回だけ要約を渡し、診断を取り続けること。
mod App.Internal.DevTools.TestTelemetry {

    def timing(): App.Internal.Hitch.FrameTiming =
        { frame = 0i64, start = 0i64, updateNs = 2000000i64, renderNs = 3000000i64, pressed = Set#{}, reloaded = false }

    /// 受け渡しの口。due の答えと、送られた字の控えを持つ。
    def portOf(due: Bool, sent: Ref[List[String], Static]): App.Internal.DevTools.TelemetryPort =
        { due = _ -> due, send = json -> Ref.put(json :: Ref.get(sent), sent), take = _ -> None, reply = _ -> () }

    def openState(hooks: App.Internal.DevTools.Hooks[Int32, {}, {}]): App.Internal.DevTools.State \ IO =
        let (_, tools) = run { App.Internal.DevTools.hookOpen(hooks, (_, _) -> checked_ecast(Ok((0, None)))) } with Fs.FileRead.runWithIO;
        tools

    def endFrameOf(hooks: App.Internal.DevTools.Hooks[Int32, {}, {}], st: App.Internal.DevTools.State): App.Internal.DevTools.State \ IO =
        App.Internal.DevTools.hookEndFrame(hooks, st, timing(), None, 0)

    @Test
    def testSendsSummaryWithOwnFrameCountWhenDue(): Unit \ {Assert, IO} =
        let sent = Ref.fresh(Static, Nil);
        let app = App.make(0) |> App.withStatusLine(w -> "hp=${w}");
        let hooks = App.Internal.DevTools.telemetryOf(app, None, portOf(true, sent));
        discard endFrameOf(hooks, endFrameOf(hooks, openState(hooks)));
        match Ref.get(sent) {
            case last :: _ :: Nil =>
                Assert.assertTrue(String.contains(substr = "\"frame\":2", last) and String.contains(substr = "\"status\":\"hp=0\"", last) and String.contains(substr = "\"updateMs\":2.0", last))
            case other => Assert.assertEq(expected = 2, List.length(other))
        }

    @Test
    def testSendsNothingWhenNotDue(): Unit \ {Assert, IO} =
        let sent = Ref.fresh(Static, Nil);
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, portOf(false, sent));
        discard endFrameOf(hooks, openState(hooks));
        Assert.assertEq(expected = 0, List.length(Ref.get(sent)))

    @Test
    def testKeepsCollectingDiagnostics(): Unit \ {Assert, IO} =
        let sent = Ref.fresh(Static, Nil);
        let hooks = App.Internal.DevTools.telemetryOf(App.make(0), None, portOf(false, sent));
        Assert.assertTrue(App.Internal.DevTools.hookWantsDiagnostics(hooks, openState(hooks)))

    @Test
    def testSummaryEscapesQuotesAndNewlinesInStatusLine(): Unit \ {Assert, IO} =
        let sent = Ref.fresh(Static, Nil);
        let app = App.make(0) |> App.withStatusLine(_ -> "say \"hi\"\nthere");
        let hooks = App.Internal.DevTools.telemetryOf(app, None, portOf(true, sent));
        discard endFrameOf(hooks, openState(hooks));
        match Ref.get(sent) {
            case json :: _ => Assert.assertTrue(String.contains(substr = "\"status\":\"say \\\"hi\\\" there\"", json))
            case Nil       => Assert.assertTrue(false)
        }
}
