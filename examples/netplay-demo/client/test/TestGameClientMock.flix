// TestGameClientMock — WebSocket.runMock を使って実ソケット無しで GameClient.step を決定論テストする。
mod TestGameClientMock {
    use fge::{App, WebSocket}
    use Plugin.NetplayCore.{Envelope, FrameBatch, Snapshot}
    use Shared.GameProtocol.GameCmd

    def dummyFrame(dt: Float64): App.Frame =
        { dt = dt | App.emptyFrame() }

    @Test
    def testMockSnapAndBatchRestoreAndAdvanceWorld(): Unit \ Assert =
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

        let (st1, log) = WebSocket.runMock(incoming, () -> {
            let st0 = GameClient.initialState("ws://127.0.0.1:8080/ws", false);
            GameClient.step(dummyFrame(0.05), st0)
        });

        let expectedWorld = Shared.GameWorld.stepFrame(1, joinEnv :: Nil, w0);
        let hashOk = Shared.GameWorld.stateHashOf(st1#world) == Shared.GameWorld.stateHashOf(expectedWorld);
        Assert.assertEq(
            expected = (7, 1, GameClient.NetStatus.OnlineOk, 1, true, 1),
            (st1#myClientId, st1#snapCount, st1#status, st1#batchCount, hashOk, List.length(log#connectedUrls))
        )
}
