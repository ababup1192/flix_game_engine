// LwjglNet — デスクトップ（JVM）版の WebSocket.Client effect ハンドラ。
// 標準 Java Socket（ws:// と wss:// + HTTPS ホスト名検証）+ Virtual Thread で RFC 6455 バイナリ WebSocket クライアントを動かす。
// 送信は非同期キュー（ArrayBlockingQueue）＋専用 writer スレッドで呼び出し元スレッドをブロックしない。
pub mod LwjglNet {
    import java.io.BufferedInputStream
    import java.io.BufferedOutputStream
    import java.io.ByteArrayOutputStream
    import java.io.OutputStream
    import java.lang.Exception
    import java.lang.Object
    import java.lang.Throwable
    import java.net.InetSocketAddress
    import java.net.Socket
    import java.net.URI
    import java.nio.charset.StandardCharsets
    import java.security.MessageDigest
    import java.security.SecureRandom
    import java.util.Base64
    import java.util.Objects
    import java.util.concurrent.ArrayBlockingQueue
    import java.util.concurrent.ConcurrentHashMap
    import java.util.concurrent.atomic.AtomicInteger
    import java.util.concurrent.atomic.AtomicReference
    import javax.net.ssl.SSLParameters
    import javax.net.ssl.SSLSocket
    import javax.net.ssl.SSLSocketFactory

    type alias OutFrame = {
        opcode = Int32,
        payload = Vector[Int8]
    }

    type alias Conn = {
        id = Int32,
        state = AtomicInteger,
        socket = AtomicReference[Object],
        outbox = ArrayBlockingQueue[Object],
        inbox = ArrayBlockingQueue[Object],
        rng = SecureRandom
    }

    type alias ParsedUrl = {
        secure = Bool,
        host = String,
        port = Int32,
        path = String
    }

    def wsGuid(): String = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    def maxInboundBytes(): Int32 = 8388608 // 8 MiB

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
                        if (Objects.isNull(host)) None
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
            if (count > 8192) None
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

    def readFully(inStream: BufferedInputStream, buf: Array[Int8, r], n: Int32): Bool \ IO + Read[r] + Write[r] =
        def loop(off: Int32): Bool \ IO + Read[r] + Write[r] = {
            if (off >= n) true
            else {
                let r = inStream.read(buf, off, n - off);
                if (r < 0) false else loop(off + r)
            }
        };
        loop(0)

    /// HTTP 101 Switching Protocols と Sec-WebSocket-Accept の一致を検証する。
    def readUpgradeResponse(inStream: BufferedInputStream, expectedAccept: String): Bool \ IO =
        match readHttpLine(inStream) {
            case None => false
            case Some(statusLine) =>
                if (not String.startsWith(prefix = "HTTP/1.1 101", statusLine)) false
                else {
                    def readHeaders(lines: Int32, acceptOk: Bool): Bool \ IO = {
                        if (lines > 64) false
                        else match readHttpLine(inStream) {
                            case None     => false
                            case Some("") => acceptOk
                            case Some(line) =>
                                let lower = String.toLowerCase(line);
                                if (String.startsWith(prefix = "sec-websocket-accept:", lower)) {
                                    let got = String.trim(String.drop(21, line));
                                    readHeaders(lines + 1, got == expectedAccept)
                                } else {
                                    readHeaders(lines + 1, acceptOk)
                                }
                        }
                    };
                    readHeaders(0, false)
                }
        }

    def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    def writeClientFrame(out: OutputStream, rng: SecureRandom, opcode: Int32, data: Vector[Int8]): Bool \ IO =
        try {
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
            // RFC 6455: クライアント→サーバーは暗号学的に安全なランダム 4B マスク鍵を使用
            region rc {
                let maskArr = Array.repeat(rc, 4, 0i8);
                rng.nextBytes(maskArr);
                out.write(maskArr);
                let m0 = Int32.bitwiseAnd(Int8.toInt32(Array.get(0, maskArr)), 255);
                let m1 = Int32.bitwiseAnd(Int8.toInt32(Array.get(1, maskArr)), 255);
                let m2 = Int32.bitwiseAnd(Int8.toInt32(Array.get(2, maskArr)), 255);
                let m3 = Int32.bitwiseAnd(Int8.toInt32(Array.get(3, maskArr)), 255);
                if (len > 0) {
                    let buf = Array.repeat(rc, len, 0i8);
                    def fill(i: Int32): Unit \ Read[rc] + Write[rc] = {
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
                } else ()
            };
            out.flush();
            true
        } catch {
            case _: Exception => false
        }

    /// サーバーからの 1 フレームを (fin, opcode, payload) で読む。
    def readServerFrame(inStream: BufferedInputStream): Option[(Bool, Int32, Vector[Int8])] \ IO =
        let b0 = inStream.read();
        if (b0 < 0) None
        else {
            let b1 = inStream.read();
            if (b1 < 0) None
            else {
                let fin = Int32.bitwiseAnd(b0, 128) != 0;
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
                            else if (Array.get(0, ext) != 0i8 or Array.get(1, ext) != 0i8 or Array.get(2, ext) != 0i8 or Array.get(3, ext) != 0i8) -1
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
                    };
                let maxLen = if (opcode >= 8) 125 else maxInboundBytes();
                if (payloadLen < 0 or payloadLen > maxLen) None
                else region rc {
                    let maskKey = Array.repeat(rc, 4, 0i8);
                    let maskOk = if (masked) readFully(inStream, maskKey, 4) else true;
                    if (not maskOk) None
                    else {
                        let payload = Array.repeat(rc, payloadLen, 0i8);
                        if (not readFully(inStream, payload, payloadLen)) None
                        else {
                            if (masked) {
                                def unmask(i: Int32): Unit \ Read[rc] + Write[rc] = {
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
                            Some((fin, opcode, Array.toVector(payload)))
                        }
                    }
                }
            }
        }

    def closeConn(c: Conn): Unit \ IO =
        c#state.set(2);
        let sentinel: OutFrame = { opcode = -1, payload = Vector#{} };
        discard c#outbox.offer(unchecked_cast(sentinel as Object));
        let rawSock = c#socket.getAndSet(unchecked_cast(null as Object));
        if (Objects.isNull(rawSock)) ()
        else {
            let sock: Socket = unchecked_cast(rawSock as Socket);
            try { sock.close() } catch { case _: Exception => () }
        }

    def writeOne(c: Conn, out: OutputStream): Bool \ IO =
        try {
            let raw = c#outbox.take();
            let f: OutFrame = unchecked_cast(raw as OutFrame);
            if (f#opcode < 0 or c#state.get() != 1) false
            else {
                let ok = writeClientFrame(out, c#rng, f#opcode, f#payload);
                if (not ok) {
                    closeConn(c);
                    false
                } else {
                    true
                }
            }
        } catch {
            case _: Throwable =>
                closeConn(c);
                false
        }

    def writerLoop(c: Conn, out: OutputStream): Unit \ IO =
        if (writeOne(c, out)) writerLoop(c, out) else ()

    def pushInbox(c: Conn, payload: Vector[Int8]): Unit \ IO =
        let obj: Object = unchecked_cast(payload as Object);
        if (not c#inbox.offer(obj)) {
            discard c#inbox.poll();
            discard c#inbox.offer(obj)
        } else ()

    def openAndReadLoop(c: Conn, url: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match parseWsUrl(url) {
            case None => c#state.set(2)
            case Some(u) =>
                try {
                    let sock: Socket = if (u#secure) {
                        let ssl: SSLSocket = unchecked_cast(SSLSocketFactory.getDefault().createSocket() as SSLSocket);
                        let params: SSLParameters = ssl.getSSLParameters();
                        params.setEndpointIdentificationAlgorithm("HTTPS");
                        ssl.setSSLParameters(params);
                        ssl.connect(new InetSocketAddress(u#host, u#port), 5000);
                        ssl.setSoTimeout(5000);
                        ssl.startHandshake();
                        unchecked_cast(ssl as Socket)
                    } else {
                        let s = new Socket();
                        s.connect(new InetSocketAddress(u#host, u#port), 5000);
                        s.setSoTimeout(5000);
                        s
                    };
                    sock.setTcpNoDelay(true);
                    let inStream = new BufferedInputStream(sock.getInputStream());
                    let out: OutputStream = unchecked_cast(new BufferedOutputStream(sock.getOutputStream(), 8192) as OutputStream);

                    // 暗号学的ランダム 16B 鍵を生成し、期待される Sec-WebSocket-Accept を計算
                    let keyRaw = Array.repeat(Static, 16, 0i8);
                    c#rng.nextBytes(keyRaw);
                    let keyB64 = Base64.getEncoder().encodeToString(keyRaw);
                    let sha1 = MessageDigest.getInstance("SHA-1");
                    let expectedAccept = Base64.getEncoder().encodeToString(
                        sha1.digest("${keyB64}${wsGuid()}".getBytes(StandardCharsets.UTF_8))
                    );

                    let req = "GET ${u#path} HTTP/1.1\r\nHost: ${u#host}:${u#port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ${keyB64}\r\nSec-WebSocket-Version: 13\r\n\r\n";
                    out.write(req.getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    if (not readUpgradeResponse(inStream, expectedAccept)) {
                        try { sock.close() } catch { case _: Exception => () };
                        c#state.set(2)
                    } else if (c#state.get() == 2) {
                        try { sock.close() } catch { case _: Exception => () }
                    } else {
                        sock.setSoTimeout(0);
                        let sockObj: Object = checked_cast(sock);
                        c#socket.set(sockObj);
                        c#state.set(1);
                        spawn writerLoop(c, out) @ Static;

                        // 受信ループ（分割フレーム FIN=0 + opcode=0 を結合）
                        let fragBuf = new ByteArrayOutputStream();
                        def readLoop(inFrag: Bool): Unit \ IO = {
                            if (c#state.get() != 1) ()
                            else match readServerFrame(inStream) {
                                case None => ()
                                case Some((fin, op, payload)) =>
                                    if (op == 8) ()
                                    else if (op == 9) {
                                        let pong: OutFrame = { opcode = 10, payload = payload };
                                        discard c#outbox.offer(unchecked_cast(pong as Object));
                                        readLoop(inFrag)
                                    } else if (op == 10) {
                                        readLoop(inFrag)
                                    } else if (op == 2 or op == 1) {
                                        if (fin and not inFrag) {
                                            pushInbox(c, payload);
                                            readLoop(false)
                                        } else if (not fin and not inFrag) {
                                            fragBuf.reset();
                                            region rc {
                                                let arr = Vector.toArray(rc, payload);
                                                fragBuf.write(arr, 0, Array.length(arr))
                                            };
                                            readLoop(true)
                                        } else {
                                            () // プロトコル違反（分割中に新規データフレーム）
                                        }
                                    } else if (op == 0 and inFrag) {
                                        if (fragBuf.size() + Vector.length(payload) > maxInboundBytes()) ()
                                        else {
                                            region rc {
                                                let arr = Vector.toArray(rc, payload);
                                                fragBuf.write(arr, 0, Array.length(arr))
                                            };
                                            if (fin) {
                                                let full = unsafe { Read[Global], Write[Global] } as IO { Array.toVector(fragBuf.toByteArray()) };
                                                fragBuf.reset();
                                                pushInbox(c, full);
                                                readLoop(false)
                                            } else {
                                                readLoop(true)
                                            }
                                        }
                                    } else {
                                        ()
                                    }
                            }
                        };
                        readLoop(false);
                        closeConn(c)
                    }
                } catch {
                    case _: Throwable => closeConn(c)
                }
        }
    }

    def lookupConn(conns: ConcurrentHashMap[String, Object], id: Int32): Option[Conn] \ IO =
        let raw = conns.get("${id}");
        if (Objects.isNull(raw)) None else Some(unchecked_cast(raw as Conn))

    /// WebSocket.Client effect をデスクトップ（JVM）の RFC 6455 WebSocket クライアントで受ける。
    pub def runWithIO(f: Unit -> a \ ef): a \ (ef - WebSocket.Client) + IO =
        let conns: ConcurrentHashMap[String, Object] = new ConcurrentHashMap();
        let nextId = new AtomicInteger(1);
        let result = run f() with handler WebSocket.Client {
            def connect(url, k) = {
                let id = nextId.getAndIncrement();
                let conn: Conn = {
                    id = id,
                    state = new AtomicInteger(0),
                    socket = new AtomicReference(),
                    outbox = new ArrayBlockingQueue(256),
                    inbox = new ArrayBlockingQueue(512),
                    rng = new SecureRandom()
                };
                discard conns.put("${id}", unchecked_cast(conn as Object));
                spawn openAndReadLoop(conn, url) @ Static;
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
                            let frame: OutFrame = { opcode = 2, payload = data };
                            c#outbox.offer(unchecked_cast(frame as Object))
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
        let vals = conns.values().toArray();
        let n = Array.length(vals);
        def cleanup(i: Int32): Unit \ IO = {
            if (i >= n) ()
            else {
                let raw = unsafe { Read[Global], Write[Global] } as IO { Array.get(i, vals) };
                if (not Objects.isNull(raw)) closeConn(unchecked_cast(raw as Conn)) else ();
                cleanup(i + 1)
            }
        };
        cleanup(0);
        result
}
