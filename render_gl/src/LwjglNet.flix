// LwjglNet — デスクトップ（JVM）版の Net.WebSocket effect ハンドラ。
// 標準 Java Socket（ws:// と wss://）+ Virtual Thread で RFC 6455 バイナリ WebSocket クライアントを動かす。
pub mod LwjglNet {
    import java.io.BufferedInputStream
    import java.io.ByteArrayOutputStream
    import java.io.OutputStream
    import java.lang.Exception
    import java.lang.Object
    import java.net.InetSocketAddress
    import java.net.Socket
    import java.net.URI
    import java.nio.charset.StandardCharsets
    import java.util.Base64
    import java.util.Objects
    import java.util.concurrent.ConcurrentHashMap
    import java.util.concurrent.ConcurrentLinkedQueue
    import java.util.concurrent.atomic.AtomicInteger
    import java.util.concurrent.atomic.AtomicReference
    import java.util.concurrent.locks.ReentrantLock
    import javax.net.ssl.SSLSocketFactory

    type alias Conn = {
        id = Int32,
        state = AtomicInteger,
        socket = AtomicReference[Object],
        out = AtomicReference[Object],
        writeLock = ReentrantLock,
        inbox = ConcurrentLinkedQueue[Object]
    }

    type alias ParsedUrl = {
        secure = Bool,
        host = String,
        port = Int32,
        path = String
    }

    def parseWsUrl(url: String): Option[ParsedUrl] \ IO =
        try {
            let uri = new URI(url);
            let scheme = uri.getScheme();
            if (Objects.isNull(scheme)) None
            else {
                let lower = String.toLowerCase(scheme);
                let secureOpt = if (lower == "ws") Some(false) else if (lower == "wss") Some(true) else None;
                match secureOpt {
                    case None => None
                    case Some(secure) =>
                        let host = uri.getHost();
                        if (Objects.isNull(host) or String.isEmpty(host)) None
                        else {
                            let rawPort = uri.getPort();
                            let port = if (rawPort > 0) rawPort else if (secure) 443 else 80;
                            let rawPath = uri.getRawPath();
                            let basePath = if (Objects.isNull(rawPath) or String.isEmpty(rawPath)) "/" else rawPath;
                            let rawQuery = uri.getRawQuery();
                            let fullPath = if (Objects.isNull(rawQuery) or String.isEmpty(rawQuery)) basePath else "${basePath}?${rawQuery}";
                            Some({ secure = secure, host = host, port = port, path = fullPath })
                        }
                }
            }
        } catch {
            case _: Exception => None
        }

    def readHttpLine(inStream: BufferedInputStream): Option[String] \ IO =
        let baos = new ByteArrayOutputStream();
        def loop(count: Int32): Option[String] \ IO = {
            if (count > 4096) None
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

    def readUpgradeResponse(inStream: BufferedInputStream): Bool \ IO =
        match readHttpLine(inStream) {
            case None => false
            case Some(statusLine) =>
                if (not String.contains(substr = "101", statusLine)) false
                else {
                    def skipHeaders(lines: Int32): Bool \ IO = {
                        if (lines > 64) false
                        else match readHttpLine(inStream) {
                            case None     => false
                            case Some("") => true
                            case Some(_)  => skipHeaders(lines + 1)
                        }
                    };
                    skipHeaders(0)
                }
        }

    def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    def writeClientFrame(out: OutputStream, lock: ReentrantLock, opcode: Int32, data: Vector[Int8]): Bool \ IO =
        lock.lock();
        let ok = try {
            let len = Vector.length(data);
            out.write(Int32.bitwiseOr(128, Int32.bitwiseAnd(opcode, 15)));
            if (len < 126) {
                out.write(Int32.bitwiseOr(128, len))
            } else if (len <= 65535) {
                out.write(Int32.bitwiseOr(128, 126));
                out.write(Int32.bitwiseAnd(Int32.logicalRightShift(dist = 8, len), 255));
                out.write(Int32.bitwiseAnd(len, 255))
            } else {
                out.write(Int32.bitwiseOr(128, 127));
                out.write(0); out.write(0); out.write(0); out.write(0);
                out.write(Int32.bitwiseAnd(Int32.logicalRightShift(dist = 24, len), 255));
                out.write(Int32.bitwiseAnd(Int32.logicalRightShift(dist = 16, len), 255));
                out.write(Int32.bitwiseAnd(Int32.logicalRightShift(dist = 8, len), 255));
                out.write(Int32.bitwiseAnd(len, 255))
            };
            // RFC 6455 クライアント→サーバーの固定マスク鍵（4B）
            let m0 = 58; let m1 = 167; let m2 = 91; let m3 = 213;
            out.write(m0); out.write(m1); out.write(m2); out.write(m3);
            region rc {
                let buf = Array.repeat(rc, len, 0i8);
                def fill(i: Int32): Unit \ rc = {
                    if (i >= len) ()
                    else {
                        let raw = Int32.bitwiseAnd(Int8.toInt32(Vector.get(i, data)), 255);
                        let mk = match Int32.modulo(i, 4) {
                            case 0 => m0
                            case 1 => m1
                            case 2 => m2
                            case _ => m3
                        };
                        Array.put(byteOf(Int32.bitwiseXor(raw, mk)), i, buf);
                        fill(i + 1)
                    }
                };
                fill(0);
                out.write(buf)
            };
            out.flush();
            true
        } catch {
            case _: Exception => false
        };
        lock.unlock();
        ok

    def readServerFrame(inStream: BufferedInputStream): Option[(Int32, Vector[Int8])] \ IO =
        let b0 = inStream.read();
        if (b0 < 0) None
        else {
            let b1 = inStream.read();
            if (b1 < 0) None
            else {
                let opcode = Int32.bitwiseAnd(b0, 15);
                let masked = Int32.bitwiseAnd(b1, 128) != 0;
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
                if (payloadLen < 0 or payloadLen > 4194304) None
                else region rc {
                    let maskKey = Array.repeat(rc, 4, 0i8);
                    let maskOk = if (masked) readFully(inStream, maskKey, 4) else true;
                    if (not maskOk) None
                    else {
                        let payload = Array.repeat(rc, payloadLen, 0i8);
                        if (not readFully(inStream, payload, payloadLen)) None
                        else {
                            if (masked) {
                                def unmask(i: Int32): Unit \ rc = {
                                    if (i >= payloadLen) ()
                                    else {
                                        let v = Int32.bitwiseAnd(Int8.toInt32(Array.get(i, payload)), 255);
                                        let mk = Int32.bitwiseAnd(Int8.toInt32(Array.get(Int32.modulo(i, 4), maskKey)), 255);
                                        Array.put(byteOf(Int32.bitwiseXor(v, mk)), i, payload);
                                        unmask(i + 1)
                                    }
                                };
                                unmask(0)
                            } else ();
                            Some((opcode, Array.toVector(payload)))
                        }
                    }
                }
            }
        }

    def closeConn(c: Conn): Unit \ IO =
        c#state.set(2);
        let rawSock = c#socket.getAndSet(unchecked_cast(null as Object));
        discard c#out.getAndSet(unchecked_cast(null as Object));
        if (Objects.isNull(rawSock)) ()
        else {
            let sock: Socket = unchecked_cast(rawSock as Socket);
            try { sock.close() } catch { case _: Exception => () }
        }

    def openAndReadLoop(c: Conn, url: String): Unit \ IO =
        match parseWsUrl(url) {
            case None => c#state.set(2)
            case Some(u) =>
                try {
                    let sock = if (u#secure) {
                        SSLSocketFactory.getDefault().createSocket(u#host, u#port)
                    } else {
                        let s = new Socket();
                        s.connect(new InetSocketAddress(u#host, u#port), 5000);
                        s
                    };
                    sock.setTcpNoDelay(true);
                    let inStream = new BufferedInputStream(sock.getInputStream());
                    let out = sock.getOutputStream();
                    let keyStr = "fge-ws-key-${c#id}-0000";
                    let keyRaw = keyStr.getBytes(StandardCharsets.UTF_8);
                    let keyB64 = Base64.getEncoder().encodeToString(keyRaw);
                    let req = "GET ${u#path} HTTP/1.1\r\nHost: ${u#host}:${u#port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ${keyB64}\r\nSec-WebSocket-Version: 13\r\n\r\n";
                    out.write(req.getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    if (not readUpgradeResponse(inStream)) {
                        try { sock.close() } catch { case _: Exception => () };
                        c#state.set(2)
                    } else if (c#state.get() == 2) {
                        try { sock.close() } catch { case _: Exception => () }
                    } else {
                        let sockObj: Object = checked_cast(sock);
                        let outObj: Object = checked_cast(out);
                        c#socket.set(sockObj);
                        c#out.set(outObj);
                        c#state.set(1);
                        def readLoop(): Unit \ IO = {
                            if (c#state.get() != 1) ()
                            else match readServerFrame(inStream) {
                                case None => ()
                                case Some((op, payload)) =>
                                    if (op == 8) ()
                                    else if (op == 9) {
                                        discard writeClientFrame(out, c#writeLock, 10, payload);
                                        readLoop()
                                    } else if (op == 2 or op == 1) {
                                        let msgObj: Object = unchecked_cast(payload as Object);
                                        discard c#inbox.add(msgObj);
                                        readLoop()
                                    } else {
                                        readLoop()
                                    }
                            }
                        };
                        readLoop();
                        closeConn(c)
                    }
                } catch {
                    case _: Exception => closeConn(c)
                }
        }

    def lookupConn(conns: ConcurrentHashMap[String, Object], id: Int32): Option[Conn] \ IO =
        let raw = conns.get("${id}");
        if (Objects.isNull(raw)) None else Some(unchecked_cast(raw as Conn))

    /// WebSocket.Client effect をデスクトップ（JVM）の RFC 6455 WebSocket クライアントで受ける。
    pub def runWithIO(f: Unit -> a \ ef): a \ (ef - WebSocket.Client) + IO =
        let nextId = new AtomicInteger(1);
        let conns: ConcurrentHashMap[String, Object] = new ConcurrentHashMap();
        let result = run f() with handler WebSocket.Client {
            def connect(url, k) = {
                let id = nextId.getAndIncrement();
                let c: Conn = {
                    id = id,
                    state = new AtomicInteger(0),
                    socket = new AtomicReference(),
                    out = new AtomicReference(),
                    writeLock = new ReentrantLock(),
                    inbox = new ConcurrentLinkedQueue()
                };
                let connObj: Object = unchecked_cast(c as Object);
                discard conns.put("${id}", connObj);
                spawn openAndReadLoop(c, url) @ Static;
                k(id)
            }
            def state(id, k) = {
                let st = match lookupConn(conns, id) {
                    case None => WebSocket.State.Closed
                    case Some(c) =>
                        match c#state.get() {
                            case 0 => WebSocket.State.Connecting
                            case 1 => WebSocket.State.Open
                            case _ => WebSocket.State.Closed
                        }
                };
                k(st)
            }
            def sendBytes(id, data, k) = {
                let ok = match lookupConn(conns, id) {
                    case None => false
                    case Some(c) =>
                        if (c#state.get() != 1) false
                        else {
                            let rawOut = c#out.get();
                            if (Objects.isNull(rawOut)) false
                            else writeClientFrame(unchecked_cast(rawOut as OutputStream), c#writeLock, 2, data)
                        }
                };
                k(ok)
            }
            def pollBytes(id, k) = {
                let out = match lookupConn(conns, id) {
                    case None => None
                    case Some(c) =>
                        let raw = c#inbox.poll();
                        if (Objects.isNull(raw)) None
                        else Some(unchecked_cast(raw as Vector[Int8]))
                };
                k(out)
            }
            def close(id, k) = {
                match lookupConn(conns, id) {
                    case None => ()
                    case Some(c) => closeConn(c)
                };
                discard conns.remove("${id}");
                k(())
            }
        };
        // 終了時に残っている接続をすべて閉じる
        let maxId = nextId.get();
        def cleanup(i: Int32): Unit \ IO = {
            if (i >= maxId) ()
            else {
                match lookupConn(conns, i) {
                    case None    => ()
                    case Some(c) => closeConn(c)
                };
                cleanup(i + 1)
            }
        };
        cleanup(1);
        result
}
