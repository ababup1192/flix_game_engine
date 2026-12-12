// LwjglNet.runWithIO の実 TCP / RFC 6455 バイナリ WebSocket 送受信テスト。

mod TestLwjglNet {
    import java.io.BufferedInputStream
    import java.io.ByteArrayOutputStream
    import java.lang.Exception
    import java.lang.Thread
    import java.net.ServerSocket
    import java.nio.charset.StandardCharsets
    import java.security.MessageDigest
    import java.util.Base64

    def readLine(inStream: BufferedInputStream): Option[String] \ IO =
        let baos = new ByteArrayOutputStream();
        def loop(n: Int32): Option[String] \ IO = {
            if (n > 4096) None
            else {
                let b = inStream.read();
                if (b == -1) if (n == 0) None else Some(baos.toString(StandardCharsets.UTF_8))
                else if (b == 10) Some(baos.toString(StandardCharsets.UTF_8))
                else if (b == 13) loop(n + 1)
                else { baos.write(b); loop(n + 1) }
            }
        };
        loop(0)

    /// 1 接続だけ受けて RFC 6455 ハンドシェイク後、1 フレーム読んでそのままバイナリでエコーバックする最小テストサーバー。
    def runOneShotEchoServer(ss: ServerSocket): Unit \ IO =
        try {
            let sock = ss.accept();
            let inStream = new BufferedInputStream(sock.getInputStream());
            let out = sock.getOutputStream();
            def findKey(acc: String): String \ IO = {
                match readLine(inStream) {
                    case None     => acc
                    case Some("") => acc
                    case Some(line) =>
                        if (String.startsWith(prefix = "Sec-WebSocket-Key:", line))
                            findKey(String.trim(String.drop(18, line)))
                        else findKey(acc)
                }
            };
            let key = findKey("");
            let sha1 = MessageDigest.getInstance("SHA-1");
            let digest = sha1.digest("${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11".getBytes(StandardCharsets.UTF_8));
            let accept = Base64.getEncoder().encodeToString(digest);
            let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n";
            out.write(resp.getBytes(StandardCharsets.UTF_8));
            out.flush();

            // 1 フレーム受信（クライアントからの短フレーム < 126B・マスク付き）
            let b0 = inStream.read();
            let b1 = inStream.read();
            if (b0 >= 0 and b1 >= 0) {
                let len = Int32.bitwiseAnd(b1, 127);
                let m0 = inStream.read();
                let m1 = inStream.read();
                let m2 = inStream.read();
                let m3 = inStream.read();
                // サーバー→クライアントはマスクなしでエコーバック
                out.write(130); // FIN + Binary(2)
                out.write(len);
                def echo(i: Int32): Unit \ IO = {
                    if (i >= len) ()
                    else {
                        let raw = inStream.read();
                        let mk = match Int32.modulo(i, 4) {
                            case 0 => m0
                            case 1 => m1
                            case 2 => m2
                            case _ => m3
                        };
                        out.write(Int32.bitwiseXor(raw, mk));
                        echo(i + 1)
                    }
                };
                echo(0);
                out.flush();
                Thread.sleep(50i64)
            } else ();
            sock.close();
            ss.close()
        } catch {
            case _: Exception => try { ss.close() } catch { case _: Exception => () }
        }

    @Test
    def testLwjglNetBinaryEchoRoundTrip(): Unit \ Assert + IO =
        let ss = new ServerSocket(0);
        let port = ss.getLocalPort();
        spawn runOneShotEchoServer(ss) @ Static;
        let payload = Vector#{ 10i8, -20i8, 0i8, 127i8, -128i8, 42i8 };
        let received = run {
            let id = WebSocket.Client.connect("ws://127.0.0.1:${port}/ws");
            def waitOpen(tries: Int32): Bool \ WebSocket.Client + IO = {
                if (tries <= 0) false
                else if (WebSocket.Client.state(id) == WebSocket.State.Open) true
                else { Thread.sleep(10i64); waitOpen(tries - 1) }
            };
            if (not waitOpen(200)) None
            else {
                let ok = WebSocket.Client.sendBytes(id, payload);
                if (not ok) None
                else {
                    def waitMsg(tries: Int32): Option[Vector[Int8]] \ WebSocket.Client + IO = {
                        if (tries <= 0) None
                        else match WebSocket.Client.pollBytes(id) {
                            case Some(bs) => Some(bs)
                            case None     => Thread.sleep(10i64); waitMsg(tries - 1)
                        }
                    };
                    let msg = waitMsg(200);
                    WebSocket.Client.close(id);
                    msg
                }
            }
        } with LwjglNet.runWithIO;
        Assert.assertEq(expected = Some(payload), received)
}
