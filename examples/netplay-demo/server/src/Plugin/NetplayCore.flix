// Plugin.NetplayCore — 決定論ネットプレイの共通プロトコル・バイナリ Codec・純粋 Relay。
// Java 依存は java.lang.Double のみ（TeaVM Wasm 互換）。PC・ブラウザ・サーバーの 3 箇所で共有できる。
pub mod Plugin.NetplayCore {
    use Plugin.NetplayCore.Internal.Codec
    use fge::{Sort}

    pub type alias ClientId = Int32
    pub type alias SessionId = Int32
    pub type alias ClientSeq = Int32

    pub type alias Peer = {
        clientId = ClientId,
        sessionId = SessionId
    }

    pub type alias Envelope[cmd] = {
        clientId = ClientId,
        sessionId = SessionId,
        clientSeq = ClientSeq,
        payload = cmd
    }

    pub type alias FrameBatch[cmd] = {
        frame = Int32,
        commands = List[Envelope[cmd]]
    }

    pub type alias Snapshot = {
        targetClientId = ClientId,
        targetSessionId = SessionId,
        snapshotFrame = Int32,
        lastAcceptedSeq = ClientSeq,
        expectedHash = Int64,
        worldBytes = Vector[Int8]
    }

    pub enum Downlink[cmd] {
        case Snap(Snapshot)
        case Batch(FrameBatch[cmd])
    }

    /// 破棄理由。優先順: WireMalformed -> InvalidSession -> StaleSeq -> PayloadMalformed / NonFinite。
    pub enum DropReason with Eq, ToString {
        case WireMalformed
        case InvalidSession
        case StaleSeq
        case PayloadMalformed
        case NonFinite
    }

    pub type alias DropCounts = {
        wireMalformed = Int32,
        invalidSession = Int32,
        staleSeq = Int32,
        payloadMalformed = Int32,
        nonFinite = Int32
    }

    pub enum RelayEvent {
        case Connect(Peer)
        case Disconnect(Peer)
        case RawCommand(Peer, Vector[Int8])
    }

    pub type alias RelayHooks[cmd] = {
        decodeCmd = Vector[Int8] -> Result[DropReason, cmd],
        onConnectCmd = Option[Peer -> cmd],
        onDisconnectCmd = Option[Peer -> cmd]
    }

    pub type alias RelayState = {
        activeSessions = Map[SessionId, ClientId],
        lastSeq = Map[SessionId, ClientSeq],
        drops = DropCounts
    }

    pub type alias RelayOutput[cmd] = {
        nextState = RelayState,
        connects = List[Peer],
        disconnects = List[Peer],
        batch = FrameBatch[cmd]
    }

    pub def protocolVersion(): Int8 = Codec.protocolVersion()

    pub def emptyDropCounts(): DropCounts = {
        wireMalformed = 0,
        invalidSession = 0,
        staleSeq = 0,
        payloadMalformed = 0,
        nonFinite = 0
    }

    pub def addDrop(reason: DropReason, counts: DropCounts): DropCounts = match reason {
        case DropReason.WireMalformed    => { wireMalformed = counts#wireMalformed + 1 | counts }
        case DropReason.InvalidSession   => { invalidSession = counts#invalidSession + 1 | counts }
        case DropReason.StaleSeq         => { staleSeq = counts#staleSeq + 1 | counts }
        case DropReason.PayloadMalformed => { payloadMalformed = counts#payloadMalformed + 1 | counts }
        case DropReason.NonFinite        => { nonFinite = counts#nonFinite + 1 | counts }
    }

    pub def initialRelayState(): RelayState = {
        activeSessions = Map.empty(),
        lastSeq = Map.empty(),
        drops = emptyDropCounts()
    }

    // ── ゲーム側 Codec 向けバイナリ補助関数 ──

    pub def isFinite(x: Float64): Bool = Codec.isFinite(x)

    pub def writeI32(v: Int32, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] = Codec.writeI32(v, buf, pos)
    pub def writeI64(v: Int64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] = Codec.writeI64(v, buf, pos)
    pub def writeF64(x: Float64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] = Codec.writeF64(x, buf, pos)
    pub def writeBytesRaw(src: Vector[Int8], buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] = Codec.writeBytesRaw(src, buf, pos)

    pub def readI32(pos: Int32, bs: Vector[Int8]): Result[DropReason, (Int32, Int32)] =
        Codec.readI32(pos, bs) |> Result.mapErr(_ -> DropReason.PayloadMalformed)

    pub def readI64(pos: Int32, bs: Vector[Int8]): Result[DropReason, (Int64, Int32)] =
        Codec.readI64(pos, bs) |> Result.mapErr(_ -> DropReason.PayloadMalformed)

    pub def readFiniteF64(pos: Int32, bs: Vector[Int8]): Result[DropReason, (Float64, Int32)] =
        match Codec.readF64(pos, bs) {
            case Err(_) => Err(DropReason.PayloadMalformed)
            case Ok((x, nextPos)) =>
                if (Codec.isFinite(x)) Ok((x + 0.0, nextPos)) else Err(DropReason.NonFinite)
        }

    pub def readSlice(len: Int32, pos: Int32, bs: Vector[Int8]): Result[DropReason, (Vector[Int8], Int32)] =
        Codec.readSlice(len, pos, bs) |> Result.mapErr(_ -> DropReason.PayloadMalformed)

    // ── ワイヤエンコード・デコード ──

    /// 上りパケット（Client -> Server）: [ver:1B=1][tag:1B=3][clientSeq:4B][cmdBytes...]
    pub def encodeUplink(encodeCmd: cmd -> Vector[Int8], seq: ClientSeq, payload: cmd): Vector[Int8] = region rc {
        let cmdBytes = encodeCmd(payload);
        let total = 6 + Vector.length(cmdBytes);
        let buf = Array.repeat(rc, total, 0i8);
        Array.put(Codec.protocolVersion(), 0, buf);
        Array.put(Codec.tagUplink(), 1, buf);
        discard (2 |> Codec.writeI32(seq, buf) |> Codec.writeBytesRaw(cmdBytes, buf));
        Array.toVector(buf)
    }

    /// 上りパケットのワイヤ層ヘッダのみを検証・分離する（payload の decodeCmd は行わない）。
    pub def decodeUplinkHeader(bytes: Vector[Int8]): Result[DropReason, (ClientSeq, Vector[Int8])] =
        if (Vector.length(bytes) < 6) Err(DropReason.WireMalformed)
        else if (Vector.get(0, bytes) != Codec.protocolVersion() or Vector.get(1, bytes) != Codec.tagUplink())
            Err(DropReason.WireMalformed)
        else {
            match Codec.readI32(2, bytes) {
                case Err(_) => Err(DropReason.WireMalformed)
                case Ok((seq, p1)) =>
                    match Codec.readSlice(Vector.length(bytes) - p1, p1, bytes) {
                        case Err(_)            => Err(DropReason.WireMalformed)
                        case Ok((cmdBytes, _)) => Ok((seq, cmdBytes))
                    }
            }
        }

    /// 上りパケット全体をデコードする（ヘッダ検査＋decodeCmd）。
    pub def decodeUplink(decodeCmd: Vector[Int8] -> Result[DropReason, cmd], bytes: Vector[Int8]): Result[DropReason, (ClientSeq, cmd)] =
        forM ((seq, cmdBytes) <- decodeUplinkHeader(bytes);
              cmd <- decodeCmd(cmdBytes)) yield (seq, cmd)

    /// 下り Snapshot（Server -> Client）:
    /// [ver:1B=1][tag:1B=1][targetClientId:4B][targetSessionId:4B][snapshotFrame:4B][lastAcceptedSeq:4B][expectedHash:8B][worldLen:4B][worldBytes...]
    pub def encodeSnapshotWire(snap: Snapshot): Vector[Int8] = region rc {
        let wLen = Vector.length(snap#worldBytes);
        let total = 30 + wLen;
        let buf = Array.repeat(rc, total, 0i8);
        Array.put(Codec.protocolVersion(), 0, buf);
        Array.put(Codec.tagSnapshot(), 1, buf);
        discard (2
            |> Codec.writeI32(snap#targetClientId, buf)
            |> Codec.writeI32(snap#targetSessionId, buf)
            |> Codec.writeI32(snap#snapshotFrame, buf)
            |> Codec.writeI32(snap#lastAcceptedSeq, buf)
            |> Codec.writeI64(snap#expectedHash, buf)
            |> Codec.writeI32(wLen, buf)
            |> Codec.writeBytesRaw(snap#worldBytes, buf));
        Array.toVector(buf)
    }

    /// 下り FrameBatch（Server -> Client）:
    /// [ver:1B=1][tag:1B=2][frame:4B][cmdCount:4B] + each [clientId:4B][sessionId:4B][clientSeq:4B][cmdLen:4B][cmdBytes...]
    pub def encodeFrameBatchWire(encodeCmd: cmd -> Vector[Int8], batch: FrameBatch[cmd]): Vector[Int8] = region rc {
        let encodedCmds = List.map(env -> (env, encodeCmd(env#payload)), batch#commands);
        let bodyBytes = List.foldLeft((acc, pair) -> acc + 16 + Vector.length(snd(pair)), 0, encodedCmds);
        let total = 10 + bodyBytes;
        let buf = Array.repeat(rc, total, 0i8);
        Array.put(Codec.protocolVersion(), 0, buf);
        Array.put(Codec.tagBatch(), 1, buf);
        let p0 = 2
            |> Codec.writeI32(batch#frame, buf)
            |> Codec.writeI32(List.length(encodedCmds), buf);
        discard List.foldLeft((p, pair) -> {
            let (env, bs) = pair;
            p
                |> Codec.writeI32(env#clientId, buf)
                |> Codec.writeI32(env#sessionId, buf)
                |> Codec.writeI32(env#clientSeq, buf)
                |> Codec.writeI32(Vector.length(bs), buf)
                |> Codec.writeBytesRaw(bs, buf)
        }, p0, encodedCmds);
        Array.toVector(buf)
    }

    /// 末尾再帰で Envelope 列をデコードする（コマンド数が多くてもスタックを消費しない）。
    def decodeEnvelopes(
        rem: Int32,
        pos: Int32,
        bs: Vector[Int8],
        decodeCmd: Vector[Int8] -> Result[DropReason, cmd],
        acc: List[Envelope[cmd]]
    ): Result[String, (List[Envelope[cmd]], Int32)] =
        if (rem <= 0) Ok((List.reverse(acc), pos))
        else {
            let one = forM (
                (cid, p1) <- Codec.readI32(pos, bs);
                (sid, p2) <- Codec.readI32(p1, bs);
                (seq, p3) <- Codec.readI32(p2, bs);
                (cLen, p4) <- Codec.readI32(p3, bs);
                (cmdBytes, p5) <- Codec.readSlice(cLen, p4, bs);
                cmd <- decodeCmd(cmdBytes) |> Result.mapErr(r -> "command decode failed: ${r}")
            ) yield ({ clientId = cid, sessionId = sid, clientSeq = seq, payload = cmd }, p5);
            match one {
                case Err(msg)       => Err(msg)
                case Ok((env, p5))  => decodeEnvelopes(rem - 1, p5, bs, decodeCmd, env :: acc)
            }
        }

    /// 下りワイヤメッセージ（Snap / Batch）をデコードする。
    pub def decodeDownlink(
        decodeCmd: Vector[Int8] -> Result[DropReason, cmd],
        bs: Vector[Int8]
    ): Result[String, Downlink[cmd]] =
        if (Vector.length(bs) < 2) Err("downlink packet too short")
        else if (Vector.get(0, bs) != Codec.protocolVersion()) Err("unsupported protocol version")
        else {
            let tag = Vector.get(1, bs);
            if (tag == Codec.tagSnapshot()) {
                forM (
                    (tcid, p1) <- Codec.readI32(2, bs);
                    (tsid, p2) <- Codec.readI32(p1, bs);
                    (sframe, p3) <- Codec.readI32(p2, bs);
                    (lastSeq, p4) <- Codec.readI32(p3, bs);
                    (expHash, p5) <- Codec.readI64(p4, bs);
                    (wLen, p6) <- Codec.readI32(p5, bs);
                    (wBytes, p7) <- Codec.readSlice(wLen, p6, bs);
                    _ <- if (p7 == Vector.length(bs)) Ok(()) else Err("trailing bytes in Snapshot")
                ) yield Downlink.Snap({
                    targetClientId = tcid,
                    targetSessionId = tsid,
                    snapshotFrame = sframe,
                    lastAcceptedSeq = lastSeq,
                    expectedHash = expHash,
                    worldBytes = wBytes
                })
            } else if (tag == Codec.tagBatch()) {
                forM (
                    (frame, p1) <- Codec.readI32(2, bs);
                    (count, p2) <- Codec.readI32(p1, bs);
                    _ <- if (count >= 0) Ok(()) else Err("negative command count");
                    (envs, p3) <- decodeEnvelopes(count, p2, bs, decodeCmd, Nil);
                    _ <- if (p3 == Vector.length(bs)) Ok(()) else Err("trailing bytes in FrameBatch")
                ) yield Downlink.Batch({ frame = frame, commands = envs })
            } else {
                Err("unknown downlink tag")
            }
        }

    // ── 純粋 Relay（3 フェーズ決定論処理） ──

    def cmpPeer(a: Peer, b: Peer): Comparison =
        match Order.compare(a#clientId, b#clientId) {
            case Comparison.EqualTo => Order.compare(a#sessionId, b#sessionId)
            case other              => other
        }

    def cmpEnvelope(a: Envelope[cmd], b: Envelope[cmd]): Comparison =
        match Order.compare(a#clientId, b#clientId) {
            case Comparison.EqualTo =>
                match Order.compare(a#clientSeq, b#clientSeq) {
                    case Comparison.EqualTo => Order.compare(a#sessionId, b#sessionId)
                    case other              => other
                }
            case other => other
        }

    /// 1 窓（フレーム frame）のイベントを決定論的に処理し、frame + 1 用の FrameBatch を確定する。
    /// 3 フェーズ順: 1. Connect（clientId 昇順）-> 2. RawCommand（検証・破棄・lastSeq更新）-> 3. Disconnect（clientId 昇順）。
    pub def processFrame(
        frame: Int32,
        events: List[RelayEvent],
        hooks: RelayHooks[cmd],
        state: RelayState
    ): RelayOutput[cmd] =
        // イベントを 3 種へ分離
        let (connsRev, cmdsRev, discsRev) = List.foldLeft((acc, ev) -> {
            let (cs, rs, ds) = acc;
            match ev {
                case RelayEvent.Connect(p)         => (p :: cs, rs, ds)
                case RelayEvent.RawCommand(p, bs)  => (cs, (p, bs) :: rs, ds)
                case RelayEvent.Disconnect(p)      => (cs, rs, p :: ds)
            }
        }, (Nil, Nil, Nil), events);

        let connectsSorted = Sort.sortStableWith(cmpPeer, List.reverse(connsRev));
        let rawCmdsOrdered = List.reverse(cmdsRev);
        let disconnectsSorted = Sort.sortStableWith(cmpPeer, List.reverse(discsRev));

        // Phase 1: Connect 登録 + onConnectCmd 生成（すでに有効な sessionId の二重 Connect は無視）
        let (stAfterConn, connCmdsRev, actualConnsRev) = List.foldLeft((acc, p) -> {
            let (st, outCmds, doneConns) = acc;
            if (Map.memberOf(p#sessionId, st#activeSessions)) {
                acc
            } else {
                let nextActive = Map.insert(p#sessionId, p#clientId, st#activeSessions);
                let nextSeq = Map.insert(p#sessionId, 0, st#lastSeq);
                let nextSt = { activeSessions = nextActive, lastSeq = nextSeq | st };
                let nextCmds = match hooks#onConnectCmd {
                    case None    => outCmds
                    case Some(f) =>
                        let env: Envelope[cmd] = { clientId = p#clientId, sessionId = p#sessionId, clientSeq = 0, payload = f(p) };
                        env :: outCmds
                };
                (nextSt, nextCmds, p :: doneConns)
            }
        }, (state, Nil, Nil), connectsSorted);

        // Phase 2: RawCommand 検証（WireMalformed -> InvalidSession -> StaleSeq -> PayloadMalformed/NonFinite）
        let (stAfterCmd, validCmdsRev) = List.foldLeft((acc, pair) -> {
            let (st, outCmds) = acc;
            let (p, bytes) = pair;
            match decodeUplinkHeader(bytes) {
                case Err(reason) =>
                    ({ drops = addDrop(reason, st#drops) | st }, outCmds)
                case Ok((seq, cmdBytes)) =>
                    match Map.get(p#sessionId, st#activeSessions) {
                        case None =>
                            ({ drops = addDrop(DropReason.InvalidSession, st#drops) | st }, outCmds)
                        case Some(expectedCid) =>
                            if (expectedCid != p#clientId) {
                                ({ drops = addDrop(DropReason.InvalidSession, st#drops) | st }, outCmds)
                            } else {
                                let prevSeq = Map.getWithDefault(p#sessionId, 0, st#lastSeq);
                                if (seq <= 0 or seq <= prevSeq) {
                                    ({ drops = addDrop(DropReason.StaleSeq, st#drops) | st }, outCmds)
                                } else {
                                    match (hooks#decodeCmd)(cmdBytes) {
                                        case Err(reason) =>
                                            // 破棄時は lastSeq を進めない
                                            ({ drops = addDrop(reason, st#drops) | st }, outCmds)
                                        case Ok(cmd) =>
                                            let nextSeq = Map.insert(p#sessionId, seq, st#lastSeq);
                                            let env: Envelope[cmd] = { clientId = p#clientId, sessionId = p#sessionId, clientSeq = seq, payload = cmd };
                                            ({ lastSeq = nextSeq | st }, env :: outCmds)
                                    }
                                }
                            }
                    }
            }
        }, (stAfterConn, Nil), rawCmdsOrdered);

        let validCmdsSorted = Sort.sortStableWith(cmpEnvelope, List.reverse(validCmdsRev));

        // Phase 3: Disconnect 処理 + onDisconnectCmd 生成（sessionId と clientId の両方を照合）
        let (stAfterDisc, discCmdsRev, actualDiscsRev) = List.foldLeft((acc, p) -> {
            let (st, outCmds, doneDiscs) = acc;
            match Map.get(p#sessionId, st#activeSessions) {
                case None => acc
                case Some(expectedCid) =>
                    if (expectedCid != p#clientId) acc
                    else {
                        let nextActive = Map.remove(p#sessionId, st#activeSessions);
                        let nextSeq = Map.remove(p#sessionId, st#lastSeq);
                        let nextSt = { activeSessions = nextActive, lastSeq = nextSeq | st };
                        let nextCmds = match hooks#onDisconnectCmd {
                            case None    => outCmds
                            case Some(f) =>
                                let env: Envelope[cmd] = { clientId = p#clientId, sessionId = p#sessionId, clientSeq = 0, payload = f(p) };
                                env :: outCmds
                        };
                        (nextSt, nextCmds, p :: doneDiscs)
                    }
            }
        }, (stAfterCmd, Nil, Nil), disconnectsSorted);

        let allCmds = List.append(
            List.reverse(connCmdsRev),
            List.append(validCmdsSorted, List.reverse(discCmdsRev))
        );
        {
            nextState = stAfterDisc,
            connects = List.reverse(actualConnsRev),
            disconnects = List.reverse(actualDiscsRev),
            batch = { frame = frame + 1, commands = allCmds }
        }
}
