// TestPluginNetplayServer — Plugin.NetplayServer の単体・ループバック結合テスト。
// port = 0 で空きポートを起動し、LwjglNet へ頼らず素の java.net.Socket で RFC 6455 通信を検証する。
mod TestPluginNetplayServer {
    import java.io.BufferedInputStream
    import java.io.ByteArrayOutputStream
    import java.io.OutputStream
    import java.lang.Exception
    import java.lang.Thread
    import java.net.InetSocketAddress
    import java.net.Socket
    import java.nio.charset.StandardCharsets
    use Plugin.NetplayCore.{Downlink, DropReason, Envelope, Peer}
    use Plugin.NetplayServer.{GameHooks, ServerConfig}

    enum TestCmd with Eq {
        case Join(Int32)
        case Leave(Int32)
        case Add(Int32)
        case Pad(Int32)
    }

    def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    def encodeCmd(cmd: TestCmd): Vector[Int8] =
        match cmd {
            case TestCmd.Join(id)  => Vector#{ 1i8, byteOf(id) }
            case TestCmd.Leave(id) => Vector#{ 2i8, byteOf(id) }
            case TestCmd.Add(n)    => Vector#{ 3i8, byteOf(n) }
            case TestCmd.Pad(n)    =>
                let len = Int32.max(2, n);
                Vector.init(i -> if (i == 0) 4i8 else 88i8, len)
        }

    def decodeCmd(bs: Vector[Int8]): Result[DropReason, TestCmd] =
        if (Vector.length(bs) < 2) Err(DropReason.PayloadMalformed)
        else {
            let tag = Vector.get(0, bs);
            let v = Int32.bitwiseAnd(Int8.toInt32(Vector.get(1, bs)), 255);
            if (tag == 1i8) Ok(TestCmd.Join(v))
            else if (tag == 2i8) Ok(TestCmd.Leave(v))
            else if (tag == 3i8) Ok(TestCmd.Add(v))
            else if (tag == 4i8) Ok(TestCmd.Pad(Vector.length(bs)))
            else Err(DropReason.PayloadMalformed)
        }

    def testHooks(): GameHooks[Int32, TestCmd] = {
        initialWorld = 0,
        decodeCmd = decodeCmd,
        encodeCmd = encodeCmd,
        onConnectCmd = Some(p -> TestCmd.Join(p#clientId)),
        onDisconnectCmd = Some(p -> TestCmd.Leave(p#clientId)),
        stepFrame = (_f, cmds, w) -> List.foldLeft((acc, e) -> match e#payload {
            case TestCmd.Add(n) => acc + n
            case _              => acc
        }, w, cmds),
        encodeSnapshot = w -> Vector#{ byteOf(w) },
        stateHashOf = w -> Int32.toInt64(w)
    }

    def readHttpLine(inStream: BufferedInputStream): Option[String] \ IO =
        let baos = new ByteArrayOutputStream();
        def loop(n: Int32): Option[String] \ IO = {
            if (n > 4096) None
            else {
                let b = inStream.read();
                if (b < 0) { if (n == 0) None else Some(baos.toString(StandardCharsets.UTF_8)) }
                else if (b == 10) Some(baos.toString(StandardCharsets.UTF_8))
                else if (b == 13) loop(n + 1)
                else { baos.write(b); loop(n + 1) }
            }
        };
        loop(0)

    def readFully(inStream: BufferedInputStream, buf: Array[Int8, r], n: Int32): Bool \ IO + Write[r] =
        def loop(off: Int32): Bool \ IO + Write[r] = {
            if (off >= n) true
            else {
                let r = inStream.read(buf, off, n - off);
                if (r < 0) false else loop(off + r)
            }
        };
        loop(0)

    def openWsStatus(port: Int32): (String, Socket, BufferedInputStream, OutputStream) \ IO =
        let sock = new Socket();
        sock.connect(new InetSocketAddress("127.0.0.1", port), 5000);
        sock.setSoTimeout(5000);
        let out = sock.getOutputStream();
        let req =
            "GET /ws HTTP/1.1\r\n" +
            "Host: 127.0.0.1\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n" +
            "Sec-WebSocket-Version: 13\r\n\r\n";
        out.write(req.getBytes(StandardCharsets.UTF_8));
        out.flush();
        let inStream = new BufferedInputStream(sock.getInputStream());
        let statusLine = readHttpLine(inStream) |> Option.getWithDefault("");
        def drainHeaders(): Unit \ IO = {
            match readHttpLine(inStream) {
                case Some("") => ()
                case None     => ()
                case Some(_)  => drainHeaders()
            }
        };
        drainHeaders();
        (statusLine, sock, inStream, out)

    def openWs(port: Int32): (Socket, BufferedInputStream, OutputStream) \ IO =
        let (_, sock, inStream, out) = openWsStatus(port);
        (sock, inStream, out)

    /// サーバーからの 1 フレームを (opcode, payload) として読む（16bit / 64bit 長対応）。
    def readServerFrame(inStream: BufferedInputStream): Option[(Int32, Vector[Int8])] \ IO =
        try {
            let b0 = inStream.read();
            let b1 = inStream.read();
            if (b0 < 0 or b1 < 0) None
            else {
                let op = Int32.bitwiseAnd(b0, 15);
                let len7 = Int32.bitwiseAnd(b1, 127);
                let len =
                    if (len7 < 126) len7
                    else if (len7 == 126) {
                        let e0 = inStream.read();
                        let e1 = inStream.read();
                        if (e0 < 0 or e1 < 0) -1 else Int32.bitwiseOr(Int32.leftShift(e0, 8), e1)
                    } else {
                        region rc {
                            let ext = Array.repeat(rc, 8, 0i8);
                            if (not readFully(inStream, ext, 8)) -1
                            else {
                                let d4 = Int32.bitwiseAnd(Int8.toInt32(Array.get(4, ext)), 255);
                                let d5 = Int32.bitwiseAnd(Int8.toInt32(Array.get(5, ext)), 255);
                                let d6 = Int32.bitwiseAnd(Int8.toInt32(Array.get(6, ext)), 255);
                                let d7 = Int32.bitwiseAnd(Int8.toInt32(Array.get(7, ext)), 255);
                                Int32.bitwiseOr(
                                    Int32.bitwiseOr(Int32.leftShift(d4, 24), Int32.leftShift(d5, 16)),
                                    Int32.bitwiseOr(Int32.leftShift(d6, 8), d7)
                                )
                            }
                        }
                    };
                if (len < 0) None
                else region rc {
                    let buf = Array.repeat(rc, len, 0i8);
                    if (readFully(inStream, buf, len)) Some((op, Array.toVector(buf))) else None
                }
            }
        } catch {
            case _: Exception => None
        }

    def readServerBinary(inStream: BufferedInputStream): Option[Vector[Int8]] \ IO =
        match readServerFrame(inStream) {
            case Some((2, bs)) => Some(bs)
            case _             => None
        }

    def sendClientFrame(out: OutputStream, fin: Bool, opcode: Int32, masked: Bool, data: Vector[Int8]): Unit \ IO =
        let len = Vector.length(data);
        let b0 = Int32.bitwiseOr(if (fin) 128 else 0, Int32.bitwiseAnd(opcode, 15));
        let maskBit = if (masked) 128 else 0;
        out.write(b0);
        if (len < 126) {
            out.write(Int32.bitwiseOr(maskBit, len))
        } else {
            out.write(Int32.bitwiseOr(maskBit, 126));
            out.write(Int32.bitwiseAnd(Int32.logicalRightShift(dist = 8, len), 255));
            out.write(Int32.bitwiseAnd(len, 255))
        };
        if (masked) {
            let m0 = 11; let m1 = 22; let m2 = 33; let m3 = 44;
            out.write(m0); out.write(m1); out.write(m2); out.write(m3);
            def loop(i: Int32): Unit \ IO = {
                if (i >= len) ()
                else {
                    let raw = Int32.bitwiseAnd(Int8.toInt32(Vector.get(i, data)), 255);
                    let mk = match Int32.modulo(i, 4) { case 0 => m0 case 1 => m1 case 2 => m2 case _ => m3 };
                    out.write(Int32.bitwiseXor(raw, mk));
                    loop(i + 1)
                }
            };
            loop(0)
        } else {
            def loop(i: Int32): Unit \ IO = {
                if (i >= len) ()
                else {
                    out.write(Int32.bitwiseAnd(Int8.toInt32(Vector.get(i, data)), 255));
                    loop(i + 1)
                }
            };
            loop(0)
        };
        out.flush()

    def sendMaskedBinary(out: OutputStream, data: Vector[Int8]): Unit \ IO =
        sendClientFrame(out, true, 2, true, data)

    def safeClose(sock: Socket): Unit \ IO =
        try { sock.close() } catch { case _: Exception => () }

    @Test
    def testHealthEndpointReturns200JsonBody(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 20 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);
        let sock = new Socket();
        sock.connect(new InetSocketAddress("127.0.0.1", port), 5000);
        sock.setSoTimeout(5000);
        let out = sock.getOutputStream();
        out.write("GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".getBytes(StandardCharsets.UTF_8));
        out.flush();
        let inStream = new BufferedInputStream(sock.getInputStream());
        let statusLine = readHttpLine(inStream) |> Option.getWithDefault("");
        def readRest(acc: String): String \ IO = {
            match readHttpLine(inStream) {
                case None       => acc
                case Some(line) => readRest("${acc}\n${line}")
            }
        };
        let rest = readRest("");
        safeClose(sock);
        discard Plugin.NetplayServer.stop(h);
        let ok =
            String.contains(substr = "200 OK", statusLine)
            and String.contains(substr = "application/json", rest)
            and String.contains(substr = "\"ok\":true", rest)
            and String.contains(substr = "\"connections\":0", rest)
            and String.contains(substr = "\"frame\":", rest);
        Assert.assertTrue(ok)

    @Test
    def testSnapThenBatchOrderAndCommandSync(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 50 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);
        let (sock, inStream, out) = openWs(port);

        let m1 = readServerBinary(inStream) |> Option.flatMap(bs -> Result.toOption(Plugin.NetplayCore.decodeDownlink(decodeCmd, bs)));
        let m2 = readServerBinary(inStream) |> Option.flatMap(bs -> Result.toOption(Plugin.NetplayCore.decodeDownlink(decodeCmd, bs)));

        let up = Plugin.NetplayCore.encodeUplink(encodeCmd, 1, TestCmd.Add(42));
        sendMaskedBinary(out, up);

        def waitAdd(tries: Int32): Bool \ IO = {
            if (tries <= 0) false
            else match readServerBinary(inStream) {
                case None => false
                case Some(bs) =>
                    match Plugin.NetplayCore.decodeDownlink(decodeCmd, bs) {
                        case Ok(Downlink.Batch(b)) =>
                            if (List.exists(e -> e#payload == TestCmd.Add(42), b#commands)) true
                            else waitAdd(tries - 1)
                        case _ => waitAdd(tries - 1)
                    }
            }
        };
        let gotAdd = waitAdd(30);
        safeClose(sock);
        let summary = Plugin.NetplayServer.stop(h);

        let orderOk = match (m1, m2) {
            case (Some(Downlink.Snap(s)), Some(Downlink.Batch(b))) =>
                b#frame == s#snapshotFrame + 1
                and List.exists(e -> e#payload == TestCmd.Join(s#targetClientId), b#commands)
            case _ => false
        };
        Assert.assertEq(expected = (true, true, 1), (orderOk, gotAdd, summary#totalConnects))

    @Test
    def testMaxConnections503AndPermitReleasedAfterDisconnect(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, maxConnections = 1, tickHz = 20 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);
        let (st1, sock1, _in1, _out1) = openWsStatus(port);
        let (st2, sock2, _in2, _out2) = openWsStatus(port);
        safeClose(sock2);
        safeClose(sock1);
        // サーバー側で切断と permit 解放が完了するまで少し待つ
        try { Thread.sleep(100i64) } catch { case _: Exception => () };
        let (st3, sock3, _in3, _out3) = openWsStatus(port);
        safeClose(sock3);
        discard Plugin.NetplayServer.stop(h);
        Assert.assertEq(
            expected = (true, true, true),
            (
                String.contains(substr = "101", st1),
                String.contains(substr = "503", st2),
                String.contains(substr = "101", st3)
            )
        )

    @Test
    def testSlowClientDroppedAndSingleLeaveEmitted(): Unit \ Assert + IO =
        // sendQueueCap = 2, maxSendQueueBytes = 16384 にして、読まないクライアント1だけを slow drop させる
        let cfg: ServerConfig = {
            port = 0,
            tickHz = 60,
            sendQueueCap = 2,
            maxSendQueueBytes = 16384
            | Plugin.NetplayServer.defaultConfig()
        };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);

        // Client 1: 受信バッファを最小化し、一切読まずに放置する
        let sock1 = new Socket();
        sock1.setReceiveBufferSize(4096);
        sock1.connect(new InetSocketAddress("127.0.0.1", port), 5000);
        sock1.setSoTimeout(5000);
        let out1 = sock1.getOutputStream();
        let req1 =
            "GET /ws HTTP/1.1\r\nHost: 127.0.0.1\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        out1.write(req1.getBytes(StandardCharsets.UTF_8));
        out1.flush();

        // Client 2: 正常に読みつつ 1 tick に 1 通ずつ 8KB の Pad を送る（Client 2 はすぐ読むので詰まらず、Client 1 だけ詰まる）
        let (sock2, in2, out2) = openWs(port);
        let _snap2 = readServerBinary(in2);

        def sendPads(seq: Int32): Unit \ IO = {
            if (seq > 120) ()
            else {
                let up = Plugin.NetplayCore.encodeUplink(encodeCmd, seq, TestCmd.Pad(8000));
                try { sendMaskedBinary(out2, up) } catch { case _: Exception => () };
                try { Thread.sleep(12i64) } catch { case _: Exception => () };
                sendPads(seq + 1)
            }
        };
        // 別スレッドで送りつつ Client 2 は全部読み切って Leave を数える
        spawn sendPads(1) @ Global;

        def countLeaves(tries: Int32, leaves: Int32): Int32 \ IO = {
            if (tries <= 0) leaves
            else match readServerBinary(in2) {
                case None => leaves
                case Some(bs) =>
                    let addLeave = match Plugin.NetplayCore.decodeDownlink(decodeCmd, bs) {
                        case Ok(Downlink.Batch(b)) =>
                            List.count(e -> match e#payload { case TestCmd.Leave(1) => true case _ => false }, b#commands)
                        case _ => 0
                    };
                    let nextLeaves = leaves + addLeave;
                    if (nextLeaves >= 1 and tries < 100) countLeaves(0, nextLeaves)
                    else countLeaves(tries - 1, nextLeaves)
            }
        };
        let leaveCount = countLeaves(150, 0);
        safeClose(sock1);
        safeClose(sock2);
        let summary = Plugin.NetplayServer.stop(h);
        Assert.assertEq(expected = (1, 1), (summary#slowDropped, leaveCount))

    @Test
    def testProtocolViolationsDisconnectClient(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 20, maxUplinkBytes = 64 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);

        def checkClosedAfter(sendBad: OutputStream -> Unit \ IO): Bool \ IO = {
            let (sock, inStream, out) = openWs(port);
            // Snap を 1 通読んで接続確立を確認
            discard readServerBinary(inStream);
            try { sendBad(out) } catch { case _: Exception => () };
            // サーバーが切断するので最大 20 通以内に EOF (None) になる
            def waitEof(n: Int32): Bool \ IO = {
                if (n <= 0) false
                else match readServerFrame(inStream) {
                    case None    => true
                    case Some(_) => waitEof(n - 1)
                }
            };
            let closed = waitEof(20);
            safeClose(sock);
            closed
        };

        let unmaskedClosed = checkClosedAfter(out -> sendClientFrame(out, true, 2, false, Vector#{ 1i8, 2i8 }));
        let fin0Closed = checkClosedAfter(out -> sendClientFrame(out, false, 2, true, Vector#{ 1i8, 2i8 }));
        let oversizeClosed = checkClosedAfter(out -> sendClientFrame(out, true, 2, true, Vector.init(_ -> 1i8, 100)));
        discard Plugin.NetplayServer.stop(h);
        Assert.assertEq(expected = (true, true, true), (unmaskedClosed, fin0Closed, oversizeClosed))

    @Test
    def testPingReceivesPongAndCloseReceivesClose(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 20 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);
        let (sock, inStream, out) = openWs(port);
        discard readServerBinary(inStream);

        // Ping ("hi") -> Pong ("hi")
        let pingPayload = Vector#{ 104i8, 105i8 };
        sendClientFrame(out, true, 9, true, pingPayload);
        def waitOpcode(targetOp: Int32, tries: Int32): Option[Vector[Int8]] \ IO = {
            if (tries <= 0) None
            else match readServerFrame(inStream) {
                case None => None
                case Some((op, p)) => if (op == targetOp) Some(p) else waitOpcode(targetOp, tries - 1)
            }
        };
        let pongOpt = waitOpcode(10, 20);

        // Close (1000 = 0x03, 0xE8) -> Close (1000)
        let closeCode = Vector#{ 3i8, byteOf(232) };
        sendClientFrame(out, true, 8, true, closeCode);
        let closeOpt = waitOpcode(8, 20);

        safeClose(sock);
        discard Plugin.NetplayServer.stop(h);
        Assert.assertEq(expected = (Some(pingPayload), Some(closeCode)), (pongOpt, closeOpt))

    @Test
    def testTwoClientsReceiveIdenticalBatchAndStaleSeqAndStopDoesNotHang(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 40 | Plugin.NetplayServer.defaultConfig() };
        let h = Plugin.NetplayServer.start(cfg, testHooks());
        let port = Plugin.NetplayServer.portOf(h);
        let (sock1, in1, out1) = openWs(port);
        let (sock2, in2, _out2) = openWs(port);

        // 両方 Snap を受ける
        discard readServerBinary(in1);
        discard readServerBinary(in2);

        // Client 1 が seq=1 を 2 回送る（2 回目は StaleSeq）
        let up1 = Plugin.NetplayCore.encodeUplink(encodeCmd, 1, TestCmd.Add(7));
        sendMaskedBinary(out1, up1);
        sendMaskedBinary(out1, up1);

        def waitAddWire(inS: BufferedInputStream, tries: Int32): Option[Vector[Int8]] \ IO = {
            if (tries <= 0) None
            else match readServerBinary(inS) {
                case None => None
                case Some(bs) =>
                    match Plugin.NetplayCore.decodeDownlink(decodeCmd, bs) {
                        case Ok(Downlink.Batch(b)) =>
                            if (List.exists(e -> e#payload == TestCmd.Add(7), b#commands)) Some(bs)
                            else waitAddWire(inS, tries - 1)
                        case _ => waitAddWire(inS, tries - 1)
                    }
            }
        };
        let w1 = waitAddWire(in1, 40);
        let w2 = waitAddWire(in2, 40);

        // クライアントを繋いだまま stop(h) してもハングしないことを確認
        let summary = Plugin.NetplayServer.stop(h);
        safeClose(sock1);
        safeClose(sock2);

        let sameWire = match (w1, w2) {
            case (Some(a), Some(b)) => a == b
            case _                  => false
        };
        Assert.assertEq(expected = (true, true), (sameWire, summary#drops#staleSeq >= 1))
}
