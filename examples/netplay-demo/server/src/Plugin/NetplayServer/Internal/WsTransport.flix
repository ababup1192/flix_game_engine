// Plugin.NetplayServer.Internal.WsTransport — GPU ゼロ・外部依存ゼロの RFC 6455 バイナリ WebSocket トランスポート。
// Virtual Threads + Semaphore 接続上限 + 接続ごとの非同期送信キュー（slow drop）+ /health を提供する。
pub mod Plugin.NetplayServer.Internal.WsTransport {
    import java.io.BufferedInputStream
    import java.io.BufferedOutputStream
    import java.io.ByteArrayOutputStream
    import java.io.OutputStream
    import java.lang.Exception
    import java.lang.Object
    import java.lang.Thread
    import java.lang.Throwable
    import java.net.InetSocketAddress
    import java.net.ServerSocket
    import java.net.Socket
    import java.nio.charset.StandardCharsets
    import java.security.MessageDigest
    import java.util.Base64
    import java.util.Objects
    import java.util.concurrent.ArrayBlockingQueue
    import java.util.concurrent.ConcurrentHashMap
    import java.util.concurrent.ConcurrentLinkedQueue
    import java.util.concurrent.Semaphore
    import java.util.concurrent.atomic.AtomicBoolean
    import java.util.concurrent.atomic.AtomicInteger
    import java.util.concurrent.atomic.AtomicLong
    import java.util.concurrent.atomic.AtomicReference
    use Plugin.NetplayCore.{Peer, RelayEvent, SessionId}

    pub type alias TransportConfig = {
        port = Int32,
        maxConnections = Int32,
        sendQueueCap = Int32,
        maxSendQueueBytes = Int32,
        maxSnapshotBytes = Int32,
        maxUplinkBytes = Int32,
        maxCommandsPerClientPerTick = Int32
    }

    /// 送信キューへ積む RFC 6455 フレーム済みパケット（同一フレームを全接続で共有できる）。
    pub type alias FramedPacket = {
        opcode = Int32,
        payloadLen = Int32,
        wire = Array[Int8, Static]
    }

    type alias QueuedFrame = {
        packet = FramedPacket,
        countsTowardBatchBudget = Bool
    }

    type alias Conn = {
        peer = Peer,
        socket = Socket,
        out = OutputStream,
        sendQueue = ArrayBlockingQueue[Object],
        batchQueuedBytes = AtomicInteger,
        uplinkWindowFrame = AtomicLong,
        uplinkWindowCount = AtomicInteger,
        alive = AtomicBoolean,
        disconnectEmitted = AtomicBoolean
    }

    pub type alias Transport = {
        serverSocket = ServerSocket,
        port = Int32,
        config = TransportConfig,
        limiter = Semaphore,
        running = AtomicBoolean,
        tickHealthy = AtomicBoolean,
        nextClientId = AtomicInteger,
        nextSessionId = AtomicInteger,
        currentFrame = AtomicLong,
        totalConnects = AtomicInteger,
        slowDropped = AtomicInteger,
        conns = ConcurrentHashMap[String, Object],
        inbound = ConcurrentLinkedQueue[Object]
    }

    def wsGuid(): String = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    /// サーバー→クライアント用の RFC 6455 フレームを 1 つの連続配列に事前エンコードする。
    /// FrameBatch 配信時に tick スレッドで 1 回だけ作り、全接続の送信キューへ同じ参照を渡す。
    pub def frameServerPacket(opcode: Int32, payload: Vector[Int8]): FramedPacket \ IO =
        let len = Vector.length(payload);
        let headLen =
            if (len < 126) 2
            else if (len <= 65535) 4
            else 10;
        let wire = Array.repeat(Static, headLen + len, 0i8);
        Array.put(byteOf(Int32.bitwiseOr(128, Int32.bitwiseAnd(opcode, 15))), 0, wire);
        if (len < 126) {
            Array.put(byteOf(len), 1, wire)
        } else if (len <= 65535) {
            Array.put(byteOf(126), 1, wire);
            Array.put(byteOf(Int32.logicalRightShift(dist = 8, len)), 2, wire);
            Array.put(byteOf(len), 3, wire)
        } else {
            Array.put(byteOf(127), 1, wire);
            Array.put(0i8, 2, wire); Array.put(0i8, 3, wire); Array.put(0i8, 4, wire); Array.put(0i8, 5, wire);
            Array.put(byteOf(Int32.logicalRightShift(dist = 24, len)), 6, wire);
            Array.put(byteOf(Int32.logicalRightShift(dist = 16, len)), 7, wire);
            Array.put(byteOf(Int32.logicalRightShift(dist = 8, len)), 8, wire);
            Array.put(byteOf(len), 9, wire)
        };
        def copyPayload(i: Int32): Unit \ IO = {
            if (i >= len) ()
            else {
                Array.put(Vector.get(i, payload), headLen + i, wire);
                copyPayload(i + 1)
            }
        };
        copyPayload(0);
        { opcode = opcode, payloadLen = len, wire = wire }

    def readHttpLine(inStream: BufferedInputStream, maxBytes: Int32): Option[String] \ IO =
        let baos = new ByteArrayOutputStream();
        def loop(count: Int32): Option[String] \ IO = {
            if (count > maxBytes) None
            else {
                let b = inStream.read();
                if (b == -1) {
                    if (count == 0) None else Some(baos.toString(StandardCharsets.UTF_8))
                } else if (b == 10) {
                    Some(baos.toString(StandardCharsets.UTF_8))
                } else if (b == 13) {
                    loop(count + 1)
                } else {
                    baos.write(b);
                    loop(count + 1)
                }
            }
        };
        loop(0)

    def readFully(inStream: BufferedInputStream, buf: Array[Int8, r], n: Int32): Bool \ IO + r =
        def loop(off: Int32): Bool \ IO + r = {
            if (off >= n) true
            else {
                let r = inStream.read(buf, off, n - off);
                if (r < 0) false else loop(off + r)
            }
        };
        loop(0)

    def writeHttpResponse(out: OutputStream, status: String, contentType: String, body: String): Unit \ IO =
        let bodyBytes = body.getBytes(StandardCharsets.UTF_8);
        let head = "HTTP/1.1 ${status}\r\nContent-Type: ${contentType}\r\nContent-Length: ${Array.length(bodyBytes)}\r\nConnection: close\r\n\r\n";
        try {
            out.write(head.getBytes(StandardCharsets.UTF_8));
            out.write(bodyBytes);
            out.flush()
        } catch {
            case _: Exception => ()
        }

    def writePacket(out: OutputStream, pkt: FramedPacket): Bool \ IO =
        try {
            out.write(pkt#wire);
            out.flush();
            true
        } catch {
            case _: Exception => false
        }

    /// クライアント→サーバーの上り RFC 6455 フレームを読む。
    /// マスク必須・FIN=1 必須・RSV=0 必須・制御フレーム 125B 上限・予約/継続 opcode 拒否・maxUplinkBytes 超過拒否。
    def readClientFrame(inStream: BufferedInputStream, maxUplinkBytes: Int32): Option[(Int32, Vector[Int8])] \ IO =
        let b0 = inStream.read();
        if (b0 < 0) None
        else {
            let b1 = inStream.read();
            if (b1 < 0) None
            else {
                let fin = Int32.bitwiseAnd(b0, 128) != 0;
                let rsv = Int32.bitwiseAnd(b0, 112);
                let opcode = Int32.bitwiseAnd(b0, 15);
                let masked = Int32.bitwiseAnd(b1, 128) != 0;
                let validOp = opcode == 1 or opcode == 2 or opcode == 8 or opcode == 9 or opcode == 10;
                if (not fin or rsv != 0 or not masked or not validOp) None
                else {
                    let len7 = Int32.bitwiseAnd(b1, 127);
                    let payloadLen =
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
                                    if (Array.get(0, ext) != 0i8 or Array.get(1, ext) != 0i8 or Array.get(2, ext) != 0i8 or Array.get(3, ext) != 0i8) -1
                                    else {
                                        let d4 = Int32.bitwiseAnd(Int8.toInt32(Array.get(4, ext)), 255);
                                        let d5 = Int32.bitwiseAnd(Int8.toInt32(Array.get(5, ext)), 255);
                                        let d6 = Int32.bitwiseAnd(Int8.toInt32(Array.get(6, ext)), 255);
                                        let d7 = Int32.bitwiseAnd(Int8.toInt32(Array.get(7, ext)), 255);
                                        if (d4 >= 128) -1
                                        else Int32.bitwiseOr(
                                            Int32.bitwiseOr(Int32.leftShift(d4, 24), Int32.leftShift(d5, 16)),
                                            Int32.bitwiseOr(Int32.leftShift(d6, 8), d7)
                                        )
                                    }
                                }
                            }
                        };
                    let maxAllowed = if (opcode >= 8) Int32.min(125, maxUplinkBytes) else maxUplinkBytes;
                    if (payloadLen < 0 or payloadLen > maxAllowed) None
                    else region rc {
                        let maskKey = Array.repeat(rc, 4, 0i8);
                        if (not readFully(inStream, maskKey, 4)) None
                        else {
                            let payload = Array.repeat(rc, payloadLen, 0i8);
                            if (not readFully(inStream, payload, payloadLen)) None
                            else {
                                def unmask(i: Int32): Unit \ rc = {
                                    if (i >= payloadLen) ()
                                    else {
                                        let v = Int32.bitwiseAnd(Int8.toInt32(Array.get(i, payload)), 255);
                                        let mk = Int32.bitwiseAnd(Int8.toInt32(Array.get(Int32.modulo(i, 4), maskKey)), 255);
                                        Array.put(byteOf(Int32.bitwiseXor(v, mk)), i, payload);
                                        unmask(i + 1)
                                    }
                                };
                                unmask(0);
                                Some((opcode, Array.toVector(payload)))
                            }
                        }
                    }
                }
            }
        }

    def closeConn(tr: Transport, c: Conn): Unit \ IO =
        c#alive.set(false);
        discard tr#conns.remove("${c#peer#sessionId}");
        if (c#disconnectEmitted.compareAndSet(false, true)) {
            let ev: RelayEvent = RelayEvent.Disconnect(c#peer);
            discard tr#inbound.add(unchecked_cast(ev as Object));
            tr#limiter.release()
        } else ();
        let sentinel: QueuedFrame = {
            packet = { opcode = -1, payloadLen = 0, wire = Array.repeat(Static, 0, 0i8) },
            countsTowardBatchBudget = false
        };
        discard c#sendQueue.offer(unchecked_cast(sentinel as Object));
        try { c#socket.close() } catch { case _: Exception => () }

    /// 1 件だけ送信キューから取り出して書き出す（try の外で末尾再帰させるため分離）。
    def writeOneFrame(tr: Transport, c: Conn): Bool \ IO =
        try {
            let raw = c#sendQueue.take();
            let qf: QueuedFrame = unchecked_cast(raw as QueuedFrame);
            let op = qf#packet#opcode;
            if (op < 0) {
                false
            } else if (op == 8) {
                // Close 応答を必ず送出してからソケットを閉じる
                discard writePacket(c#out, qf#packet);
                closeConn(tr, c);
                false
            } else if (not c#alive.get()) {
                false
            } else {
                if (qf#countsTowardBatchBudget) {
                    discard c#batchQueuedBytes.addAndGet(0 - qf#packet#payloadLen)
                } else ();
                let ok = writePacket(c#out, qf#packet);
                if (not ok) {
                    closeConn(tr, c);
                    false
                } else {
                    true
                }
            }
        } catch {
            case _: Throwable =>
                closeConn(tr, c);
                false
        }

    def writerLoop(tr: Transport, c: Conn): Unit \ IO =
        if (writeOneFrame(tr, c)) writerLoop(tr, c) else ()

    def requestPathOf(reqLine: String): String =
        match String.indexOf(substr = " ", reqLine) {
            case None => ""
            case Some(s1) =>
                let rest = String.drop(s1 + 1, reqLine);
                let rawPath = match String.indexOf(substr = " ", rest) {
                    case None     => rest
                    case Some(s2) => String.sliceLeft(end = s2, rest)
                };
                match String.indexOf(substr = "?", rawPath) {
                    case None      => rawPath
                    case Some(idx) => String.sliceLeft(end = idx, rawPath)
                }
        }

    def handleClient(tr: Transport, sock: Socket): Unit \ IO =
        let acquired = new AtomicBoolean(false);
        let connRef: AtomicReference[Object] = new AtomicReference();
        try {
            sock.setSoTimeout(5000);
            sock.setTcpNoDelay(true);
            let inStream = new BufferedInputStream(sock.getInputStream());
            let out: OutputStream = unchecked_cast(new BufferedOutputStream(sock.getOutputStream(), 8192) as OutputStream);
            match readHttpLine(inStream, 4096) {
                case None => try { sock.close() } catch { case _: Exception => () }
                case Some(reqLine) =>
                    let path = requestPathOf(reqLine);
                    def readHeaders(lines: Int32, wsKey: String): Option[String] \ IO = {
                        if (lines > 64) None
                        else match readHttpLine(inStream, 4096) {
                            case None     => None
                            case Some("") => Some(wsKey)
                            case Some(line) =>
                                let lower = String.toLowerCase(line);
                                if (String.startsWith(prefix = "sec-websocket-key:", lower))
                                    readHeaders(lines + 1, String.trim(String.drop(18, line)))
                                else readHeaders(lines + 1, wsKey)
                        }
                    };
                    match readHeaders(0, "") {
                        case None => try { sock.close() } catch { case _: Exception => () }
                        case Some(wsKey) =>
                            if (path == "/health") {
                                let healthy = tr#tickHealthy.get();
                                let status = if (healthy) "200 OK" else "503 Service Unavailable";
                                let json = "{\"ok\":${healthy},\"connections\":${tr#conns.size()},\"frame\":${tr#currentFrame.get()},\"slowDropped\":${tr#slowDropped.get()}}";
                                writeHttpResponse(out, status, "application/json", json);
                                try { sock.close() } catch { case _: Exception => () }
                            } else if (path != "/ws") {
                                writeHttpResponse(out, "404 Not Found", "text/plain", "not found");
                                try { sock.close() } catch { case _: Exception => () }
                            } else if (String.isEmpty(wsKey)) {
                                writeHttpResponse(out, "400 Bad Request", "text/plain", "missing Sec-WebSocket-Key");
                                try { sock.close() } catch { case _: Exception => () }
                            } else if (not tr#limiter.tryAcquire()) {
                                writeHttpResponse(out, "503 Service Unavailable", "text/plain", "server full");
                                try { sock.close() } catch { case _: Exception => () }
                            } else {
                                acquired.set(true);
                                let sha1 = MessageDigest.getInstance("SHA-1");
                                let digest = sha1.digest("${wsKey}${wsGuid()}".getBytes(StandardCharsets.UTF_8));
                                let accept = Base64.getEncoder().encodeToString(digest);
                                let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n";
                                out.write(resp.getBytes(StandardCharsets.UTF_8));
                                out.flush();
                                sock.setSoTimeout(0);

                                let cid = tr#nextClientId.getAndIncrement();
                                let sid = tr#nextSessionId.getAndIncrement();
                                let peer: Peer = { clientId = cid, sessionId = sid };
                                let conn: Conn = {
                                    peer = peer,
                                    socket = sock,
                                    out = out,
                                    sendQueue = new ArrayBlockingQueue(Int32.max(2, tr#config#sendQueueCap)),
                                    batchQueuedBytes = new AtomicInteger(0),
                                    uplinkWindowFrame = new AtomicLong(-1i64),
                                    uplinkWindowCount = new AtomicInteger(0),
                                    alive = new AtomicBoolean(true),
                                    disconnectEmitted = new AtomicBoolean(false)
                                };
                                connRef.set(unchecked_cast(conn as Object));
                                discard tr#totalConnects.incrementAndGet();
                                discard tr#conns.put("${sid}", unchecked_cast(conn as Object));
                                let connEv: RelayEvent = RelayEvent.Connect(peer);
                                discard tr#inbound.add(unchecked_cast(connEv as Object));

                                spawn writerLoop(tr, conn) @ Static;

                                // 受信ループ（Close 応答を writer に委ねた時は true を返す）
                                def readLoop(): Bool \ IO = {
                                    if (not conn#alive.get() or not tr#running.get()) false
                                    else match readClientFrame(inStream, tr#config#maxUplinkBytes) {
                                        case None => false
                                        case Some((op, payload)) =>
                                            if (op == 8) {
                                                let closePayload = if (Vector.length(payload) >= 2) Vector.take(2, payload) else Vector#{};
                                                let qf: QueuedFrame = {
                                                    packet = frameServerPacket(8, closePayload),
                                                    countsTowardBatchBudget = false
                                                };
                                                conn#sendQueue.offer(unchecked_cast(qf as Object))
                                            } else if (op == 9) {
                                                let qf: QueuedFrame = {
                                                    packet = frameServerPacket(10, payload),
                                                    countsTowardBatchBudget = false
                                                };
                                                discard conn#sendQueue.offer(unchecked_cast(qf as Object));
                                                readLoop()
                                            } else if (op == 2) {
                                                let curF = tr#currentFrame.get();
                                                let prevF = conn#uplinkWindowFrame.getAndSet(curF);
                                                let cnt =
                                                    if (prevF != curF) {
                                                        conn#uplinkWindowCount.set(1);
                                                        1
                                                    } else {
                                                        conn#uplinkWindowCount.incrementAndGet()
                                                    };
                                                let cap = Int32.max(1, tr#config#maxCommandsPerClientPerTick);
                                                if (cnt <= cap) {
                                                    let ev: RelayEvent = RelayEvent.RawCommand(peer, payload);
                                                    discard tr#inbound.add(unchecked_cast(ev as Object));
                                                    readLoop()
                                                } else if (cnt <= cap * 4) {
                                                    // 軽度の上限超過は破棄して継続
                                                    readLoop()
                                                } else {
                                                    // 極端なフラッドは切断
                                                    false
                                                }
                                            } else {
                                                readLoop()
                                            }
                                    }
                                };
                                let handedCloseToWriter = readLoop();
                                if (not handedCloseToWriter) closeConn(tr, conn) else ()
                            }
                    }
            }
        } catch {
            case _: Throwable =>
                let rawConn = connRef.get();
                if (not Objects.isNull(rawConn)) {
                    closeConn(tr, unchecked_cast(rawConn as Conn))
                } else {
                    if (acquired.compareAndSet(true, false)) {
                        tr#limiter.release()
                    } else ();
                    try { sock.close() } catch { case _: Exception => () }
                }
        }

    def acceptOne(tr: Transport): Unit \ IO =
        try {
            let sock = tr#serverSocket.accept();
            spawn handleClient(tr, sock) @ Static
        } catch {
            case _: Exception =>
                if (tr#running.get()) {
                    try { Thread.sleep(20i64) } catch { case _: Exception => () }
                } else ()
        }

    def acceptLoop(tr: Transport): Unit \ IO =
        if (not tr#running.get()) ()
        else {
            acceptOne(tr);
            acceptLoop(tr)
        }

    pub def start(cfg: TransportConfig): Transport \ IO =
        let ss = new ServerSocket();
        ss.setReuseAddress(true);
        ss.bind(new InetSocketAddress("0.0.0.0", cfg#port), 1024);
        let actualPort = ss.getLocalPort();
        let tr: Transport = {
            serverSocket = ss,
            port = actualPort,
            config = cfg,
            limiter = new Semaphore(Int32.max(1, cfg#maxConnections)),
            running = new AtomicBoolean(true),
            tickHealthy = new AtomicBoolean(true),
            nextClientId = new AtomicInteger(1),
            nextSessionId = new AtomicInteger(1),
            currentFrame = new AtomicLong(0i64),
            totalConnects = new AtomicInteger(0),
            slowDropped = new AtomicInteger(0),
            conns = new ConcurrentHashMap(),
            inbound = new ConcurrentLinkedQueue()
        };
        spawn acceptLoop(tr) @ Static;
        tr

    pub def setCurrentFrame(tr: Transport, frame: Int32): Unit \ IO =
        tr#currentFrame.set(Int32.toInt64(frame))

    pub def setTickHealthy(tr: Transport, healthy: Bool): Unit \ IO =
        tr#tickHealthy.set(healthy)

    pub def drainEvents(tr: Transport): List[RelayEvent] \ IO =
        def loop(acc: List[RelayEvent]): List[RelayEvent] \ IO = {
            let raw = tr#inbound.poll();
            if (Objects.isNull(raw)) List.reverse(acc)
            else loop(unchecked_cast(raw as RelayEvent) :: acc)
        };
        loop(Nil)

    def lookupConn(tr: Transport, sid: SessionId): Option[Conn] \ IO =
        let raw = tr#conns.get("${sid}");
        if (Objects.isNull(raw)) None else Some(unchecked_cast(raw as Conn))

    /// 初回 Snapshot を送信キューへ投入する（maxSnapshotBytes 以下なら Batch 用バイト予算には加算しない）。
    pub def sendSnapshot(tr: Transport, sid: SessionId, wire: Vector[Int8]): Bool \ IO =
        match lookupConn(tr, sid) {
            case None => false
            case Some(c) =>
                if (not c#alive.get()) false
                else if (Vector.length(wire) > tr#config#maxSnapshotBytes) {
                    discard tr#slowDropped.incrementAndGet();
                    closeConn(tr, c);
                    false
                } else {
                    let qf: QueuedFrame = {
                        packet = frameServerPacket(2, wire),
                        countsTowardBatchBudget = false
                    };
                    if (c#sendQueue.offer(unchecked_cast(qf as Object))) true
                    else {
                        discard tr#slowDropped.incrementAndGet();
                        closeConn(tr, c);
                        false
                    }
                }
        }

    /// 事前フレーム化済み FrameBatch を 1 接続へ投入する（件数または Batch 滞留バイト上限超過で slow drop）。
    pub def sendBatchPacket(tr: Transport, sid: SessionId, pkt: FramedPacket): Bool \ IO =
        match lookupConn(tr, sid) {
            case None => false
            case Some(c) =>
                if (not c#alive.get()) false
                else {
                    let msgLen = pkt#payloadLen;
                    let nextBytes = c#batchQueuedBytes.addAndGet(msgLen);
                    if (nextBytes > tr#config#maxSendQueueBytes) {
                        discard c#batchQueuedBytes.addAndGet(0 - msgLen);
                        discard tr#slowDropped.incrementAndGet();
                        closeConn(tr, c);
                        false
                    } else {
                        let qf: QueuedFrame = { packet = pkt, countsTowardBatchBudget = true };
                        if (c#sendQueue.offer(unchecked_cast(qf as Object))) true
                        else {
                            discard c#batchQueuedBytes.addAndGet(0 - msgLen);
                            discard tr#slowDropped.incrementAndGet();
                            closeConn(tr, c);
                            false
                        }
                    }
                }
        }

    pub def stop(tr: Transport): Unit \ IO =
        tr#running.set(false);
        try { tr#serverSocket.close() } catch { case _: Exception => () };
        let vals = tr#conns.values().toArray();
        let n = Array.length(vals);
        def closeAll(i: Int32): Unit \ IO = {
            if (i >= n) ()
            else {
                let raw = Array.get(i, vals);
                if (not Objects.isNull(raw)) closeConn(tr, unchecked_cast(raw as Conn)) else ();
                closeAll(i + 1)
            }
        };
        closeAll(0)
}
