// Plugin.NetplayCore の独立ユニットテスト（ゲームの Mod を一切参照しない）。

mod TestPluginNetplayCore {
    use Plugin.NetplayCore.{DropReason, Downlink, Envelope, FrameBatch, Peer, RelayEvent, RelayHooks, Snapshot}

    enum SampleCmd with Eq, ToString {
        case Joined
        case Left
        case Move(Float64, Float64)
    }

    def encodeSample(cmd: SampleCmd): Vector[Int8] = region rc {
        match cmd {
            case SampleCmd.Joined => Vector#{ 1i8 }
            case SampleCmd.Left   => Vector#{ 2i8 }
            case SampleCmd.Move(x, z) =>
                let buf = Array.repeat(rc, 17, 0i8);
                Array.put(3i8, 0, buf);
                discard (1 |> Plugin.NetplayCore.writeF64(x, buf) |> Plugin.NetplayCore.writeF64(z, buf));
                Array.toVector(buf)
        }
    }

    def decodeSample(bs: Vector[Int8]): Result[DropReason, SampleCmd] =
        if (Vector.length(bs) < 1) Err(DropReason.PayloadMalformed)
        else match Vector.get(0, bs) {
            case 1i8 => if (Vector.length(bs) == 1) Ok(SampleCmd.Joined) else Err(DropReason.PayloadMalformed)
            case 2i8 => if (Vector.length(bs) == 1) Ok(SampleCmd.Left) else Err(DropReason.PayloadMalformed)
            case 3i8 =>
                if (Vector.length(bs) != 17) Err(DropReason.PayloadMalformed)
                else forM (
                    (x, p1) <- Plugin.NetplayCore.readFiniteF64(1, bs);
                    (z, _)  <- Plugin.NetplayCore.readFiniteF64(p1, bs)
                ) yield SampleCmd.Move(x, z)
            case _ => Err(DropReason.PayloadMalformed)
        }

    def sampleHooks(): RelayHooks[SampleCmd] = {
        decodeCmd = decodeSample,
        onConnectCmd = Some(_ -> SampleCmd.Joined),
        onDisconnectCmd = Some(_ -> SampleCmd.Left)
    }

    @Test
    def testUplinkRoundTrip(): Unit \ Assert =
        let wire = Plugin.NetplayCore.encodeUplink(encodeSample, 7, SampleCmd.Move(12.5, -3.25));
        let decoded = Plugin.NetplayCore.decodeUplink(decodeSample, wire);
        Assert.assertEq(expected = Ok((7, SampleCmd.Move(12.5, -3.25))), decoded)

    @Test
    def testSnapshotWireRoundTrip(): Unit \ Assert =
        let snap: Snapshot = {
            targetClientId = 10,
            targetSessionId = 20,
            snapshotFrame = 42,
            lastAcceptedSeq = 5,
            expectedHash = 123456789012345i64,
            worldBytes = Vector#{ 1i8, -2i8, 3i8, 127i8 }
        };
        let wire = Plugin.NetplayCore.encodeSnapshotWire(snap);
        let ok = match Plugin.NetplayCore.decodeDownlink(decodeSample, wire) {
            case Ok(Downlink.Snap(s)) =>
                s#targetClientId == 10
                and s#targetSessionId == 20
                and s#snapshotFrame == 42
                and s#lastAcceptedSeq == 5
                and s#expectedHash == 123456789012345i64
                and s#worldBytes == Vector#{ 1i8, -2i8, 3i8, 127i8 }
            case _ => false
        };
        Assert.assertTrue(ok)

    @Test
    def testFrameBatchWireRoundTrip(): Unit \ Assert =
        let e1: Envelope[SampleCmd] = { clientId = 1, sessionId = 10, clientSeq = 0, payload = SampleCmd.Joined };
        let e2: Envelope[SampleCmd] = { clientId = 2, sessionId = 11, clientSeq = 3, payload = SampleCmd.Move(1.0, 2.0) };
        let batch: FrameBatch[SampleCmd] = { frame = 99, commands = e1 :: e2 :: Nil };
        let wire = Plugin.NetplayCore.encodeFrameBatchWire(encodeSample, batch);
        let ok = match Plugin.NetplayCore.decodeDownlink(decodeSample, wire) {
            case Ok(Downlink.Batch(b)) =>
                match b#commands {
                    case c1 :: c2 :: Nil =>
                        b#frame == 99
                        and c1#clientId == 1 and c1#payload == SampleCmd.Joined
                        and c2#clientId == 2 and c2#clientSeq == 3 and c2#payload == SampleCmd.Move(1.0, 2.0)
                    case _ => false
                }
            case _ => false
        };
        Assert.assertTrue(ok)

    @Test
    def testDownlinkRejectsWrongProtocolVersion(): Unit \ Assert =
        let bad = Vector#{ 99i8, 2i8, 0i8, 0i8, 0i8, 1i8, 0i8, 0i8, 0i8, 0i8 };
        Assert.assertTrue(Result.isErr(Plugin.NetplayCore.decodeDownlink(decodeSample, bad)))

    @Test
    def testRelayDropsInPriorityOrderWithoutAdvancingSeq(): Unit \ Assert =
        let p1: Peer = { clientId = 1, sessionId = 100 };
        let ghost: Peer = { clientId = 9, sessionId = 999 };
        let wireMalformed = Vector#{ 1i8, 3i8 }; // 6B 未満
        let invalidSessBytes = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(1.0, 1.0));
        let validSeq2 = Plugin.NetplayCore.encodeUplink(encodeSample, 2, SampleCmd.Move(2.0, 3.0));
        let staleSeq1 = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(0.0, 0.0));
        let payloadBad = Plugin.NetplayCore.encodeUplink(_ -> Vector#{ 99i8 }, 5, SampleCmd.Joined);
        // NaN を含む上りパケット（seq = 6 で送るが破棄されるので lastSeq は 2 のまま残るべき）
        let nanBytes = Plugin.NetplayCore.encodeUplink(encodeSample, 6, SampleCmd.Move(Float64.nan(), 0.0));
        // 直後に seq = 3 で送る（もし seq=5 や 6 が lastSeq を進めていたら StaleSeq になるが、進めていないので受理される！）
        let validSeq3 = Plugin.NetplayCore.encodeUplink(encodeSample, 3, SampleCmd.Move(4.0, 5.0));

        let events =
            RelayEvent.Connect(p1) ::
            RelayEvent.RawCommand(p1, wireMalformed) ::
            RelayEvent.RawCommand(ghost, invalidSessBytes) ::
            RelayEvent.RawCommand(p1, validSeq2) ::
            RelayEvent.RawCommand(p1, staleSeq1) ::
            RelayEvent.RawCommand(p1, payloadBad) ::
            RelayEvent.RawCommand(p1, nanBytes) ::
            RelayEvent.RawCommand(p1, validSeq3) ::
            Nil;

        let out = Plugin.NetplayCore.processFrame(10, events, sampleHooks(), Plugin.NetplayCore.initialRelayState());
        let d = out#nextState#drops;
        let lastSeq = Map.getWithDefault(100, -1, out#nextState#lastSeq);
        Assert.assertEq(
            expected = (1, 1, 1, 1, 1, 3, 11, 3),
            (d#wireMalformed, d#invalidSession, d#staleSeq, d#payloadMalformed, d#nonFinite, lastSeq, out#batch#frame, List.length(out#batch#commands))
        )

    @Test
    def testDuplicateConnectDoesNotResetSeqOrEmitDuplicateJoined(): Unit \ Assert =
        let p1: Peer = { clientId = 1, sessionId = 100 };
        let seq2 = Plugin.NetplayCore.encodeUplink(encodeSample, 2, SampleCmd.Move(1.0, 2.0));
        // 1 窓目: 同じ窓で二重 Connect + seq=2
        let out1 = Plugin.NetplayCore.processFrame(
            1,
            RelayEvent.Connect(p1) :: RelayEvent.Connect(p1) :: RelayEvent.RawCommand(p1, seq2) :: Nil,
            sampleHooks(),
            Plugin.NetplayCore.initialRelayState()
        );
        // 2 窓目: 既に接続済みのセッションへ再 Connect + 古い seq=1（lastSeq=2 のままなので StaleSeq になるべき）
        let seq1 = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(9.0, 9.0));
        let out2 = Plugin.NetplayCore.processFrame(
            2,
            RelayEvent.Connect(p1) :: RelayEvent.RawCommand(p1, seq1) :: Nil,
            sampleHooks(),
            out1#nextState
        );
        Assert.assertEq(
            expected = (1, 0, 1, 2),
            (List.length(out1#connects), List.length(out2#connects), out2#nextState#drops#staleSeq, Map.getWithDefault(100, -1, out2#nextState#lastSeq))
        )

    @Test
    def testSnapshotRejectsOverflowWorldLenAndTrailingBytes(): Unit \ Assert =
        // worldLen = 0x7FFFFFF0（pos + len が Int32 オーバーフローする攻撃入力）
        let overflowSnap = region rc {
            let buf = Array.repeat(rc, 30, 0i8);
            Array.put(1i8, 0, buf);
            Array.put(1i8, 1, buf);
            discard Plugin.NetplayCore.writeI32(2147483632, buf, 26);
            Array.toVector(buf)
        };
        let validSnap = Plugin.NetplayCore.encodeSnapshotWire({
            targetClientId = 1, targetSessionId = 2, snapshotFrame = 3,
            lastAcceptedSeq = 0, expectedHash = 0i64, worldBytes = Vector#{ 1i8 }
        });
        let trailingSnap = Vector.append(validSnap, Vector#{ 0i8 });
        Assert.assertEq(
            expected = (true, true),
            (Result.isErr(Plugin.NetplayCore.decodeDownlink(decodeSample, overflowSnap)),
             Result.isErr(Plugin.NetplayCore.decodeDownlink(decodeSample, trailingSnap)))
        )

    @Test
    def testNegativeZeroNormalizesToPositiveZero(): Unit \ Assert =
        let wireNeg = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(-0.0, -0.0));
        let wirePos = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(0.0, 0.0));
        Assert.assertEq(expected = wirePos, wireNeg)

    @Test
    def testNextWindowCommandAfterDisconnectIsInvalidSession(): Unit \ Assert =
        let p1: Peer = { clientId = 1, sessionId = 10 };
        let out1 = Plugin.NetplayCore.processFrame(
            1,
            RelayEvent.Connect(p1) :: RelayEvent.Disconnect(p1) :: Nil,
            sampleHooks(),
            Plugin.NetplayCore.initialRelayState()
        );
        let cmd = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(1.0, 1.0));
        let out2 = Plugin.NetplayCore.processFrame(
            2,
            RelayEvent.RawCommand(p1, cmd) :: Nil,
            sampleHooks(),
            out1#nextState
        );
        Assert.assertEq(expected = (1, 1, 1), (List.length(out1#connects), List.length(out1#disconnects), out2#nextState#drops#invalidSession))

    @Test
    def testRelayOrdersConnectCommandDisconnectDeterministically(): Unit \ Assert =
        let p1: Peer = { clientId = 1, sessionId = 10 };
        let p2: Peer = { clientId = 2, sessionId = 20 };
        let cmd2 = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(2.0, 2.0));
        let cmd1 = Plugin.NetplayCore.encodeUplink(encodeSample, 1, SampleCmd.Move(1.0, 1.0));
        // 逆順に入れても Connect(1,2) -> Command(1,2) -> Disconnect(1) の順で確定する
        let events =
            RelayEvent.Disconnect(p1) ::
            RelayEvent.RawCommand(p2, cmd2) ::
            RelayEvent.Connect(p2) ::
            RelayEvent.RawCommand(p1, cmd1) ::
            RelayEvent.Connect(p1) ::
            Nil;
        let out = Plugin.NetplayCore.processFrame(5, events, sampleHooks(), Plugin.NetplayCore.initialRelayState());
        let summary = List.map(e -> (e#clientId, e#clientSeq, e#payload), out#batch#commands);
        let expected =
            (1, 0, SampleCmd.Joined) ::
            (2, 0, SampleCmd.Joined) ::
            (1, 1, SampleCmd.Move(1.0, 1.0)) ::
            (2, 1, SampleCmd.Move(2.0, 2.0)) ::
            (1, 0, SampleCmd.Left) ::
            Nil;
        Assert.assertEq(expected = expected, summary)
}
