// TestGameClientMock — 純粋関数 GameClient.netStep を実ソケット無しで決定論テストする。
mod TestGameClientMock {
    use fge::{App, WebSocket}
    use Plugin.NetplayCore.{Envelope, FrameBatch, Snapshot}
    use Shared.GameProtocol.GameCmd

    def dummyFrame(dt: Float64): App.Frame =
        { dt = dt | App.emptyFrame() }

    @Test
    def testPureNetStepSnapAndBatchRestoreAndAdvanceWorld(): Unit \ Assert =
        let w0 = Shared.GameWorld.initialWorld();
        let snap: Snapshot = {
            targetClientId = 7,
            targetSessionId = 7,
            snapshotFrame = 0,
            lastAcceptedSeq = 0,
            expectedHash = Shared.GameWorld.stateHashOf(w0),
            worldBytes = Shared.GameWorld.encodeSnapshot(w0)
        };
        let joinEnv: Envelope[GameCmd] = { clientId = 7, sessionId = 7, clientSeq = 0, payload = GameCmd.Join(7) };
        let batch: FrameBatch[GameCmd] = { frame = 1, commands = joinEnv :: Nil };

        let incoming =
            Plugin.NetplayCore.encodeSnapshotWire(snap)
            :: Plugin.NetplayCore.encodeFrameBatchWire(Shared.GameProtocol.encodeCmd, batch)
            :: Nil;

        let st0 = GameClient.initialState("ws://127.0.0.1:8080/ws", false);
        let netIn: WebSocket.NetInput = { state = WebSocket.State.Open, incoming = incoming };
        let (st1, cmds) = GameClient.netStep(dummyFrame(0.05), netIn, st0);

        let expectedWorld = Shared.GameWorld.stepFrame(1, joinEnv :: Nil, w0);
        let hashOk = Shared.GameWorld.stateHashOf(st1#world) == Shared.GameWorld.stateHashOf(expectedWorld);
        let connectIssued = List.exists(c -> match c {
            case WebSocket.NetCommand.Connect("ws://127.0.0.1:8080/ws") => true
            case _ => false
        }, cmds);
        Assert.assertEq(
            expected = (7, 1, GameClient.NetStatus.OnlineOk, 1, true, true),
            (st1#myClientId, st1#snapCount, st1#status, st1#batchCount, hashOk, connectIssued)
        )
}
