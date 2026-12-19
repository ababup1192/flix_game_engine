// TestGameWorldSnapshot — Shared.GameWorld のスナップショット復元・上りなりすまし拒否・2クライアント同時接続 StateHash 一致を検証。
mod TestGameWorldSnapshot {
    import java.io.BufferedInputStream
    import java.io.ByteArrayOutputStream
    import java.io.OutputStream
    import java.lang.Exception
    import java.net.InetSocketAddress
    import java.net.Socket
    import java.nio.charset.StandardCharsets
    use Plugin.NetplayCore.{Downlink, DropReason, Envelope}
    use Plugin.NetplayServer.{GameHooks, ServerConfig}
    use Shared.GameProtocol.GameCmd
    use Shared.GameWorld.World

    @Test
    def testSnapshotRestoreMatchesStateHashAfter40MoreFrames(): Unit \ Assert =
        let w0 = Shared.GameWorld.initialWorld();
        let join1: Envelope[GameCmd] = { clientId = 1, sessionId = 1, clientSeq = 0, payload = GameCmd.Join(1) };
        let drop1: Envelope[GameCmd] = { clientId = 1, sessionId = 1, clientSeq = 1, payload = GameCmd.DropBox(0.5, -0.5) };
        let move1: Envelope[GameCmd] = { clientId = 1, sessionId = 1, clientSeq = 2, payload = GameCmd.MoveTo(3.0, -2.0) };
        let jump1: Envelope[GameCmd] = { clientId = 1, sessionId = 1, clientSeq = 3, payload = GameCmd.Jump };

        let w1 = Shared.GameWorld.stepFrame(1, join1 :: drop1 :: move1 :: jump1 :: Nil, w0);
        def stepN(f: Int32, rem: Int32, w: World): World = {
            if (rem <= 0) w
            else stepN(f + 1, rem - 1, Shared.GameWorld.stepFrame(f, Nil, w))
        };
        let w20 = stepN(2, 19, w1);

        let snapBytes = Shared.GameWorld.encodeSnapshot(w20);
        match Shared.GameWorld.decodeSnapshot(snapBytes) {
            case Err(e) => Assert.fail(e)
            case Ok(restored) =>
                let hashAt20Ok = Shared.GameWorld.stateHashOf(w20) == Shared.GameWorld.stateHashOf(restored);
                let w60A = stepN(21, 40, w20);
                let w60B = stepN(21, 40, restored);
                let hashAt60Ok = Shared.GameWorld.stateHashOf(w60A) == Shared.GameWorld.stateHashOf(w60B);
                Assert.assertEq(expected = (true, true), (hashAt20Ok, hashAt60Ok))
        }

    @Test
    def testUplinkRejectsSpoofedJoinAndLeave(): Unit \ Assert =
        let rJoin = Shared.GameProtocol.decodeUplinkCmd(Shared.GameProtocol.encodeCmd(GameCmd.Join(99)));
        let rLeave = Shared.GameProtocol.decodeUplinkCmd(Shared.GameProtocol.encodeCmd(GameCmd.Leave(1)));
        let rJump = Shared.GameProtocol.decodeUplinkCmd(Shared.GameProtocol.encodeCmd(GameCmd.Jump));
        Assert.assertEq(
            expected = (Err(DropReason.PayloadMalformed), Err(DropReason.PayloadMalformed), Ok(GameCmd.Jump)),
            (rJoin, rLeave, rJump)
        )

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

    def openWs(port: Int32): (Socket, BufferedInputStream, OutputStream) \ IO =
        let sock = new Socket();
        sock.connect(new InetSocketAddress("127.0.0.1", port), 5000);
        sock.setSoTimeout(5000);
        let out = sock.getOutputStream();
        let req =
            "GET /ws HTTP/1.1\r\nHost: 127.0.0.1\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        out.write(req.getBytes(StandardCharsets.UTF_8));
        out.flush();
        let inStream = new BufferedInputStream(sock.getInputStream());
        def drainHeaders(): Unit \ IO = {
            match readHttpLine(inStream) {
                case Some("") => ()
                case None     => ()
                case Some(_)  => drainHeaders()
            }
        };
        drainHeaders();
        (sock, inStream, out)

    def readBinary(inStream: BufferedInputStream): Option[Vector[Int8]] \ IO =
        try {
            let b0 = inStream.read();
            let b1 = inStream.read();
            if (b0 < 0 or b1 < 0) None
            else {
                let len7 = Int32.bitwiseAnd(b1, 127);
                let len =
                    if (len7 < 126) len7
                    else if (len7 == 126) {
                        let e0 = inStream.read();
                        let e1 = inStream.read();
                        if (e0 < 0 or e1 < 0) -1 else Int32.bitwiseOr(Int32.leftShift(e0, 8), e1)
                    } else -1;
                if (len < 0) None
                else region rc {
                    let buf = Array.repeat(rc, len, 0i8);
                    if (readFully(inStream, buf, len)) Some(Array.toVector(buf)) else None
                }
            }
        } catch {
            case _: Exception => None
        }

    def sendUplink(out: OutputStream, seq: Int32, cmd: GameCmd): Unit \ IO =
        let data = Plugin.NetplayCore.encodeUplink(Shared.GameProtocol.encodeCmd, seq, cmd);
        let len = Vector.length(data);
        out.write(130);
        out.write(Int32.bitwiseOr(128, len));
        let m0 = 7; let m1 = 13; let m2 = 29; let m3 = 41;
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
        loop(0);
        out.flush()

    def advanceToFrame(inStream: BufferedInputStream, targetFrame: Int32, w: World): (World, Bool) \ IO =
        if (w#frame >= targetFrame) (w, true)
        else match readBinary(inStream) {
            case None => (w, false)
            case Some(wire) =>
                match Plugin.NetplayCore.decodeDownlink(Shared.GameProtocol.decodeCmd, wire) {
                    case Ok(Downlink.Snap(s)) =>
                        match Shared.GameWorld.decodeSnapshot(s#worldBytes) {
                            case Ok(rw) => advanceToFrame(inStream, targetFrame, rw)
                            case Err(_) => (w, false)
                        }
                    case Ok(Downlink.Batch(b)) =>
                        let nextW = if (b#frame <= w#frame) w else Shared.GameWorld.stepFrame(b#frame, b#commands, w);
                        advanceToFrame(inStream, targetFrame, nextW)
                    case Err(_) => (w, false)
                }
        }

    @Test
    def testTwoClientsMidJoinLoopbackMatchStateHash(): Unit \ Assert + IO =
        let cfg: ServerConfig = { port = 0, tickHz = 50 | Plugin.NetplayServer.defaultConfig() };
        let hooks: GameHooks[World, GameCmd] = {
            initialWorld = Shared.GameWorld.initialWorld(),
            decodeCmd = Shared.GameProtocol.decodeUplinkCmd,
            encodeCmd = Shared.GameProtocol.encodeCmd,
            onConnectCmd = Some(p -> GameCmd.Join(p#clientId)),
            onDisconnectCmd = Some(p -> GameCmd.Leave(p#clientId)),
            stepFrame = Shared.GameWorld.stepFrame,
            encodeSnapshot = Shared.GameWorld.encodeSnapshot,
            stateHashOf = Shared.GameWorld.stateHashOf
        };
        let h = Plugin.NetplayServer.start(cfg, hooks);
        let port = Plugin.NetplayServer.portOf(h);

        // Client 1 が先に接続して物理箱を落としつつ移動・ジャンプ・なりすまし Leave(1) を送信
        let (sock1, in1, out1) = openWs(port);
        let (w1Snap, snap1Ok) = match readBinary(in1) |> Option.flatMap(bs -> Result.toOption(Plugin.NetplayCore.decodeDownlink(Shared.GameProtocol.decodeCmd, bs))) {
            case Some(Downlink.Snap(s)) =>
                match Shared.GameWorld.decodeSnapshot(s#worldBytes) {
                    case Ok(w)  => (w, Shared.GameWorld.stateHashOf(w) == s#expectedHash)
                    case Err(_) => (Shared.GameWorld.initialWorld(), false)
                }
            case _ => (Shared.GameWorld.initialWorld(), false)
        };
        sendUplink(out1, 1, GameCmd.DropBox(1.5, -1.0));
        sendUplink(out1, 2, GameCmd.MoveTo(4.0, 2.0));
        sendUplink(out1, 3, GameCmd.Jump);
        // なりすまし Leave(1) はサーバーで PayloadMalformed として拒否されるべき
        sendUplink(out1, 4, GameCmd.Leave(1));

        // 10 フレームほど進めた後に Client 2 が途中参加する
        let (w1Mid, ok1Mid) = advanceToFrame(in1, w1Snap#frame + 10, w1Snap);
        let (sock2, in2, out2) = openWs(port);
        let (w2Snap, snap2Ok) = match readBinary(in2) |> Option.flatMap(bs -> Result.toOption(Plugin.NetplayCore.decodeDownlink(Shared.GameProtocol.decodeCmd, bs))) {
            case Some(Downlink.Snap(s)) =>
                match Shared.GameWorld.decodeSnapshot(s#worldBytes) {
                    case Ok(w)  => (w, Shared.GameWorld.stateHashOf(w) == s#expectedHash)
                    case Err(_) => (Shared.GameWorld.initialWorld(), false)
                }
            case _ => (Shared.GameWorld.initialWorld(), false)
        };
        sendUplink(out2, 1, GameCmd.DropBox(-1.5, 1.5));

        // 両クライアントを同じ目標フレームまで進めて StateHash を照合
        let targetFrame = w2Snap#frame + 15;
        let (w1End, ok1End) = advanceToFrame(in1, targetFrame, w1Mid);
        let (w2End, ok2End) = advanceToFrame(in2, targetFrame, w2Snap);

        try { sock1.close() } catch { case _: Exception => () };
        try { sock2.close() } catch { case _: Exception => () };
        let summary = Plugin.NetplayServer.stop(h);

        let sameHash = Shared.GameWorld.stateHashOf(w1End) == Shared.GameWorld.stateHashOf(w2End);
        let twoAvatars = Map.size(w1End#avatars) == 2 and Map.size(w2End#avatars) == 2;
        Assert.assertEq(
            expected = (true, true, true, true, true, true, true, true),
            (snap1Ok, ok1Mid, snap2Ok, ok1End, ok2End, sameHash, twoAvatars, summary#drops#payloadMalformed >= 1)
        )
}
