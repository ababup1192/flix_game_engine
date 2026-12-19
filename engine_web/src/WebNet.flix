// WebNet — ブラウザ版（engine_web / TeaVM Wasm）の WebSocket.Client effect ハンドラ。
// fge.web.WebSocketBridge（fge-web.js の fgeWs*）を通じてブラウザ標準の WebSocket バイナリ通信を行う。
pub mod WebNet {
    import fge.web.WebSocketBridge
    import java.util.Objects

    /// WebSocket.Client effect をブラウザ標準の WebSocket で受ける。
    pub def runWithIO(f: Unit -> a \ ef): a \ (ef - WebSocket.Client) + IO =
        run f() with handler WebSocket.Client {
            def connect(url, k) = k(WebSocketBridge.connect(url))
            def state(id, k) = {
                let st = match WebSocketBridge.state(id) {
                    case 0 => WebSocket.State.Connecting
                    case 1 => WebSocket.State.Open
                    case _ => WebSocket.State.Closed
                };
                k(st)
            }
            def sendBytes(id, data, k) = {
                let arr = unsafe Write[Global] as IO { Vector.toArray(Global, data) };
                k(WebSocketBridge.send(id, arr))
            }
            def pollBytes(id, k) = {
                let arr = WebSocketBridge.poll(id);
                let out = if (Objects.isNull(arr)) None else Some(unsafe Read[Global] as IO { Array.toVector(arr) });
                k(out)
            }
            def close(id, k) = {
                WebSocketBridge.close(id);
                k(())
            }
        }
}
