// Plugin.NetplayServer — GPU ゼロの汎用決定論マルチプレイゲームサーバー。
// ゲーム側は GameHooks（World とコマンドの純粋関数）を渡すだけで、RFC 6455 WebSocket・
// 20Hz 固定刻みループ・Snapshot 配信・FrameBatch 一斉配信・slow drop・/health がすべて動く。
pub mod Plugin.NetplayServer {
    import java.lang.Exception
    import java.lang.Object
    import java.lang.Runtime
    import java.lang.System
    import java.lang.Thread
    import java.lang.Throwable
    import java.util.Objects
    import java.util.concurrent.Callable
    import java.util.concurrent.CountDownLatch
    import java.util.concurrent.FutureTask
    import java.util.concurrent.TimeUnit
    import java.util.concurrent.atomic.AtomicBoolean
    import java.util.concurrent.atomic.AtomicReference
    use Plugin.NetplayCore.{DropCounts, DropReason, Envelope, FrameBatch, Peer, RelayHooks, Snapshot}
    use Plugin.NetplayServer.Internal.WsTransport

    pub type alias ServerConfig = {
        port = Int32,
        maxConnections = Int32,
        tickHz = Int32,
        sendQueueCap = Int32,
        maxSendQueueBytes = Int32,
        maxSnapshotBytes = Int32,
        maxUplinkBytes = Int32,
        maxCommandsPerClientPerTick = Int32
    }

    pub type alias GameHooks[world, cmd] = {
        initialWorld = world,
        decodeCmd = Vector[Int8] -> Result[DropReason, cmd],
        encodeCmd = cmd -> Vector[Int8],
        onConnectCmd = Option[Peer -> cmd],
        onDisconnectCmd = Option[Peer -> cmd],
        stepFrame = (Int32, List[Envelope[cmd]], world) -> world,
        encodeSnapshot = world -> Vector[Int8],
        stateHashOf = world -> Int64
    }

    pub type alias ServerSummary = {
        port = Int32,
        finalFrame = Int32,
        finalHash = Int64,
        totalConnects = Int32,
        slowDropped = Int32,
        drops = DropCounts
    }

    enum Handle {
        case Handle({
            transport = WsTransport.Transport,
            stopFlag = AtomicBoolean,
            doneLatch = CountDownLatch,
            summaryRef = AtomicReference[Object]
        })
    }

    /// 起動中のサーバーハンドル（外から中身を触らせない）。
    pub type alias ServerHandle = Handle

    /// 既定のサーバー設定（port=8080, maxConnections=512, 20Hz, sendQueueCap=32, 512KB Batch上限, 4MB Snap上限, 1接続8件/tick上限）。
    pub def defaultConfig(): ServerConfig = {
        port = 8080,
        maxConnections = 512,
        tickHz = 20,
        sendQueueCap = 32,
        maxSendQueueBytes = 524288,
        maxSnapshotBytes = 4194304,
        maxUplinkBytes = 65536,
        maxCommandsPerClientPerTick = 8
    }

    /// 起動中のサーバーがリッスンしている実ポート番号を返す（port=0 起動時の取得に使う）。
    pub def portOf(h: ServerHandle): Int32 =
        match h {
            case Handle.Handle(r) => r#transport#port
        }

    /// サーバーを非同期起動し、ServerHandle を返す（テストや埋め込み用）。
    pub def start(cfg: ServerConfig, hooks: GameHooks[world, cmd]): ServerHandle \ IO =
        let trCfg: WsTransport.TransportConfig = {
            port = cfg#port,
            maxConnections = Int32.max(1, cfg#maxConnections),
            sendQueueCap = Int32.max(2, cfg#sendQueueCap),
            maxSendQueueBytes = Int32.max(1024, cfg#maxSendQueueBytes),
            maxSnapshotBytes = Int32.max(1024, cfg#maxSnapshotBytes),
            maxUplinkBytes = Int32.max(64, cfg#maxUplinkBytes),
            maxCommandsPerClientPerTick = Int32.max(1, cfg#maxCommandsPerClientPerTick)
        };
        let tr = WsTransport.start(trCfg);
        let stopFlag = new AtomicBoolean(false);
        let doneLatch = new CountDownLatch(1);
        let summaryRef: AtomicReference[Object] = new AtomicReference();
        let hz = Int32.max(1, Int32.min(120, cfg#tickHz));
        let tickNs = 1000000000i64 / Int32.toInt64(hz);

        let relayHooks: RelayHooks[cmd] = {
            decodeCmd = hooks#decodeCmd,
            onConnectCmd = hooks#onConnectCmd,
            onDisconnectCmd = hooks#onDisconnectCmd
        };

        spawn {
            def stepOne(
                t: Int32,
                world: world,
                pendingCmds: List[Envelope[cmd]],
                relay: Plugin.NetplayCore.RelayState,
                nextTickNs: Int64
            ): Option[(Int32, world, List[Envelope[cmd]], Plugin.NetplayCore.RelayState, Int64)] \ IO = {
                if (stopFlag.get()) {
                    let finalSummary: ServerSummary = {
                        port = tr#port,
                        finalFrame = Int32.max(0, t - 1),
                        finalHash = (hooks#stateHashOf)(world),
                        totalConnects = tr#totalConnects.get(),
                        slowDropped = tr#slowDropped.get(),
                        drops = relay#drops
                    };
                    summaryRef.set(unchecked_cast(finalSummary as Object));
                    None
                } else {
                    // 1. フレーム t の確定状態を更新
                    let worldT = if (t == 0) world else (hooks#stepFrame)(t, pendingCmds, world);
                    WsTransport.setCurrentFrame(tr, t);

                    // 2. t の窓のイベントを回収して Relay 処理（frame = t + 1 のバッチ確定）
                    let events = WsTransport.drainEvents(tr);
                    let out = Plugin.NetplayCore.processFrame(t, events, relayHooks, relay);
                    let activeMap = out#nextState#activeSessions;

                    // 3. 新規接続（同窓で切断されていない相手）へフレーム t 確定状態の Snapshot を投入
                    let liveConnects = List.filter(p -> Map.memberOf(p#sessionId, activeMap), out#connects);
                    if (not List.isEmpty(liveConnects)) {
                        let wBytes = (hooks#encodeSnapshot)(worldT);
                        let expHash = (hooks#stateHashOf)(worldT);
                        List.forEach(p -> {
                            let snap: Snapshot = {
                                targetClientId = p#clientId,
                                targetSessionId = p#sessionId,
                                snapshotFrame = t,
                                lastAcceptedSeq = 0,
                                expectedHash = expHash,
                                worldBytes = wBytes
                            };
                            let wire = Plugin.NetplayCore.encodeSnapshotWire(snap);
                            discard WsTransport.sendSnapshot(tr, p#sessionId, wire)
                        }, liveConnects)
                    } else ();

                    // 4. FrameBatch (frame = t + 1) を 1 回だけ事前フレーム化し、activeSessions 全員へ同じ参照を投入
                    let batchWire = Plugin.NetplayCore.encodeFrameBatchWire(hooks#encodeCmd, out#batch);
                    let batchPkt = WsTransport.frameServerPacket(2, batchWire);
                    Map.forEach((sid, _) -> {
                        discard WsTransport.sendBatchPacket(tr, sid, batchPkt)
                    }, activeMap);

                    // 5. 次 tick まで待機（遅延時はスパイラル防止のため max でリセット）
                    let nowNs = System.nanoTime();
                    let targetNs = Int64.max(nextTickNs + tickNs, nowNs);
                    let remainNs = targetNs - nowNs;
                    if (remainNs > 1000000i64) {
                        try { Thread.sleep(remainNs / 1000000i64) } catch { case _: Exception => () }
                    } else ();

                    Some((t + 1, worldT, out#batch#commands, out#nextState, targetNs))
                }
            };

            def loop(
                t: Int32,
                world: world,
                pendingCmds: List[Envelope[cmd]],
                relay: Plugin.NetplayCore.RelayState,
                nextTickNs: Int64
            ): Unit \ IO = {
                let nextOpt = try {
                    stepOne(t, world, pendingCmds, relay, nextTickNs)
                } catch {
                    case _: Throwable =>
                        WsTransport.setTickHealthy(tr, false);
                        None
                };
                match nextOpt {
                    case Some((nt, nw, nc, nr, nns)) => loop(nt, nw, nc, nr, nns)
                    case None =>
                        if (Objects.isNull(summaryRef.get())) {
                            let fallback: ServerSummary = {
                                port = tr#port,
                                finalFrame = Int32.max(0, t - 1),
                                finalHash = 0i64,
                                totalConnects = tr#totalConnects.get(),
                                slowDropped = tr#slowDropped.get(),
                                drops = relay#drops
                            };
                            summaryRef.set(unchecked_cast(fallback as Object))
                        } else ();
                        WsTransport.stop(tr);
                        doneLatch.countDown()
                }
            };
            loop(0, hooks#initialWorld, Nil, Plugin.NetplayCore.initialRelayState(), System.nanoTime())
        } @ Global;

        Handle.Handle({
            transport = tr,
            stopFlag = stopFlag,
            doneLatch = doneLatch,
            summaryRef = summaryRef
        })

    /// 起動中のサーバーを停止し、終了時の ServerSummary を返す。
    pub def stop(h: ServerHandle): ServerSummary \ IO =
        match h {
            case Handle.Handle(r) =>
                r#stopFlag.set(true);
                try { discard r#doneLatch.await(5000i64, TimeUnit.MILLISECONDS) } catch { case _: Exception => () };
                let raw = r#summaryRef.get();
                if (Objects.isNull(raw)) {
                    WsTransport.stop(r#transport);
                    {
                        port = r#transport#port,
                        finalFrame = Int64.tryToInt32(r#transport#currentFrame.get()) |> Option.getWithDefault(0),
                        finalHash = 0i64,
                        totalConnects = r#transport#totalConnects.get(),
                        slowDropped = r#transport#slowDropped.get(),
                        drops = Plugin.NetplayCore.emptyDropCounts()
                    }
                } else {
                    unchecked_cast(raw as ServerSummary)
                }
        }

    /// サーバーを常駐実行する（SIGINT / SIGTERM で安全に停止。tick 異常終了時は終了コード 1 で終了）。
    pub def serve(cfg: ServerConfig, hooks: GameHooks[world, cmd]): Unit \ IO =
        let h = start(cfg, hooks);
        println("[netplay-server] listening on 0.0.0.0:${portOf(h)} (maxConnections=${cfg#maxConnections}, tickHz=${cfg#tickHz})");
        let hook = new FutureTask(new Callable[String] {
            def call(_this: Callable[String]): String \ IO = {
                let summary = stop(h);
                println("[netplay-server] stopped: frame=${summary#finalFrame}, connects=${summary#totalConnects}, slowDropped=${summary#slowDropped}");
                ""
            }
        });
        Runtime.getRuntime().addShutdownHook(new Thread(hook));
        match h {
            case Handle.Handle(r) =>
                try { r#doneLatch.await() } catch { case _: Exception => () };
                if (not r#stopFlag.get()) {
                    println("[netplay-server] fatal: tick loop terminated unexpectedly");
                    System.exit(1)
                } else ()
        }
}
