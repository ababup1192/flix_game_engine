// App.Internal.Net — 純粋な App[w, {}] にフレーム境界の WebSocket 連携を繋ぐ内部ヘルパ。
pub mod App.Internal.Net {

    /// 純粋な netStep（NetInput -> (w, List[NetCommand])）を App のフレーム境界で実行する。
    pub def runWithNet(hooks: App.Internal.DevTools.Hooks[w, {}, efTools],
                       netStep: (App.Frame, WebSocket.NetInput, w) -> (w, List[WebSocket.NetCommand]),
                       app: App.App[w, {}]): Unit \ (efTools + Platform.Services + LoadProgress + Fs.FileRead + Fs.FileWrite + WebSocket.Client + IO) =
        region rc {
            let sockRef = Ref.fresh(rc, 0);
            def drainIncoming(sid: Int32, rem: Int32, acc: List[Vector[Int8]]): List[Vector[Int8]] \ WebSocket.Client = {
                if (sid <= 0 or rem <= 0) List.reverse(acc)
                else match WebSocket.Client.pollBytes(sid) {
                    case None     => List.reverse(acc)
                    case Some(bs) => drainIncoming(sid, rem - 1, bs :: acc)
                }
            };
            def execCmds(cmds: List[WebSocket.NetCommand]): Unit \ (Read[rc] + Write[rc] + WebSocket.Client) = {
                match cmds {
                    case Nil => ()
                    case WebSocket.NetCommand.Connect(url) :: rest =>
                        let prev = Ref.get(sockRef);
                        if (prev > 0) WebSocket.Client.close(prev) else ();
                        let nextId = WebSocket.Client.connect(url);
                        Ref.put(nextId, sockRef);
                        execCmds(rest)
                    case WebSocket.NetCommand.Send(bs) :: rest =>
                        let sid = Ref.get(sockRef);
                        if (sid > 0) discard WebSocket.Client.sendBytes(sid, bs) else ();
                        execCmds(rest)
                    case WebSocket.NetCommand.Close :: rest =>
                        let sid = Ref.get(sockRef);
                        if (sid > 0) {
                            WebSocket.Client.close(sid);
                            Ref.put(0, sockRef)
                        } else ();
                        execCmds(rest)
                }
            };
            let netSys: (App.Frame, w) -> w \ (Read[rc] + Write[rc] + WebSocket.Client) = (frame, w) -> {
                let sid = Ref.get(sockRef);
                let st = if (sid <= 0) WebSocket.State.Closed else WebSocket.Client.state(sid);
                let incoming = drainIncoming(sid, 256, Nil);
                let (nextW, cmds) = netStep(frame, { state = st, incoming = incoming }, w);
                execCmds(cmds);
                nextW
            };
            let liftedApp: App.App[w, Read[rc] + Write[rc] + WebSocket.Client] = unchecked_cast(app as App.App[w, Read[rc] + Write[rc] + WebSocket.Client]);
            let wiredApp = App.addSystem(netSys, liftedApp);
            let liftedHooks: App.Internal.DevTools.Hooks[w, Read[rc] + Write[rc] + WebSocket.Client, efTools] =
                unchecked_cast(hooks as App.Internal.DevTools.Hooks[w, Read[rc] + Write[rc] + WebSocket.Client, efTools]);
            let downloads = LoadProgress.downloads();
            App.Internal.Runner.runLoop(wiredApp, liftedHooks, Some(downloads), (done, total) -> LoadProgress.report("preload3d", done, total));
            let finalSid = Ref.get(sockRef);
            if (finalSid > 0) WebSocket.Client.close(finalSid) else ()
        }
}
