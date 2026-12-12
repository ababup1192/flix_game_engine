// WebSocket.Client effect と WebSocket.runMock のユニットテスト。

mod TestWebSocket {

    @Test
    def testMockConnectSetsOpenAndRecordsUrl(): Unit \ Assert =
        let (st, log) = WebSocket.runMock(Nil, () -> {
            let id = WebSocket.Client.connect("ws://127.0.0.1:8080/ws");
            WebSocket.Client.state(id)
        });
        Assert.assertEq(expected = (WebSocket.State.Open, "ws://127.0.0.1:8080/ws" :: Nil), (st, log#connectedUrls))

    @Test
    def testMockSendAndPollRoundTrip(): Unit \ Assert =
        let incoming = Vector#{ 1i8, 2i8, 3i8 } :: Vector#{ 4i8, 5i8 } :: Nil;
        let ((sentOk, m1, m2, m3), log) = WebSocket.runMock(incoming, () -> {
            let id = WebSocket.Client.connect("ws://localhost/ws");
            let ok = WebSocket.Client.sendBytes(id, Vector#{ 9i8, 8i8 });
            let a = WebSocket.Client.pollBytes(id);
            let b = WebSocket.Client.pollBytes(id);
            let c = WebSocket.Client.pollBytes(id);
            (ok, a, b, c)
        });
        let matched = sentOk
            and m1 == Some(Vector#{ 1i8, 2i8, 3i8 })
            and m2 == Some(Vector#{ 4i8, 5i8 })
            and m3 == None
            and List.length(log#sentMessages) == 1;
        Assert.assertTrue(matched)

    @Test
    def testMockCloseRejectsSubsequentSendAndPoll(): Unit \ Assert =
        let incoming = Vector#{ 7i8 } :: Nil;
        let ((st, sentAfter, polledAfter), log) = WebSocket.runMock(incoming, () -> {
            let id = WebSocket.Client.connect("ws://localhost/ws");
            WebSocket.Client.close(id);
            (WebSocket.Client.state(id), WebSocket.Client.sendBytes(id, Vector#{ 1i8 }), WebSocket.Client.pollBytes(id))
        });
        Assert.assertEq(expected = (WebSocket.State.Closed, false, None, 1 :: Nil), (st, sentAfter, polledAfter, log#closedIds))
}
