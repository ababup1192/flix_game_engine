pub mod Plugin.NetplayServer.StateSync {
    use Plugin.NetplayCore.RelayEvent
    use Plugin.NetplayServer.Internal.WsTransport
    import java.lang.Exception

    /// 同じ tick の確定状態から、必要な形式だけをエンコードする。
    pub type alias Demand = { snapshot = Bool, delta = Bool }
    pub type alias Frame = { tick = Int32, snapshot = Vector[Int8], delta = Vector[Int8] }

    /// next はゲームの更新周期で呼び出し元を待機させ、終了時に None を返す。
    pub def serve(cfg: Plugin.NetplayServer.ServerConfig, next: Demand -> Option[Frame] \ IO): Result[String, Unit] \ IO =
        serveWithEvents(cfg, _ -> (), next)

    /// 接続・入力・切断を受信順にゲームへ渡してから、同じ tick の状態を生成する。
    pub def serveWithEvents(cfg: Plugin.NetplayServer.ServerConfig, onEvent: RelayEvent -> Unit \ IO,
                            next: Demand -> Option[Frame] \ IO): Result[String, Unit] \ IO = {
        serveWithPrivatePackets(cfg, onEvent, demand ->
            Option.map(frame -> (frame, Nil), next(demand)))
    }

    /// 同じ tick の共通フレームを投入した後、各 payload を指定された接続にのみ送る。
    pub type alias PrivatePacket = { sessionId = Int32, payload = Vector[Int8] }

    pub def serveWithPrivatePackets(cfg: Plugin.NetplayServer.ServerConfig, onEvent: RelayEvent -> Unit \ IO,
                                    next: Demand -> Option[(Frame, List[PrivatePacket])] \ IO): Result[String, Unit] \ IO = {
        let tr = WsTransport.start({
            port = cfg#port, maxConnections = cfg#maxConnections, sendQueueCap = cfg#sendQueueCap,
            maxSendQueueBytes = cfg#maxSendQueueBytes, maxSnapshotBytes = cfg#maxSnapshotBytes,
            maxUplinkBytes = cfg#maxUplinkBytes, maxCommandsPerClientPerTick = cfg#maxCommandsPerClientPerTick
        });
        def loop(peers: Set[Int32]): Unit \ IO = {
            let events = WsTransport.drainEvents(tr);
            List.forEach(onEvent, events);
            let active = List.foldLeft((acc, event) -> match event {
                case RelayEvent.Connect(p) => Set.insert(p#sessionId, acc)
                case RelayEvent.Disconnect(p) => Set.remove(p#sessionId, acc)
                case RelayEvent.RawCommand(_, _) => acc
            }, peers, events);
            let joining = Set.difference(active, peers);
            let continuing = Set.intersection(active, peers);
            let demand = {snapshot = not Set.isEmpty(joining), delta = not Set.isEmpty(continuing)};
            match next(demand) {
                case None => ()
                case Some((frame, packets)) =>
                    WsTransport.setCurrentFrame(tr, frame#tick);
                    Set.forEach(sid -> discard WsTransport.sendSnapshot(tr, sid, frame#snapshot), joining);
                    if (demand#delta) {
                        let pkt = WsTransport.frameServerPacket(2, frame#delta);
                        Set.forEach(sid -> discard WsTransport.sendBatchPacket(tr, sid, pkt), continuing)
                    } else ();
                    List.forEach(packet -> {
                        if (Set.memberOf(packet#sessionId, active)) {
                            let wire = WsTransport.frameServerPacket(2, packet#payload);
                            discard WsTransport.sendBatchPacket(tr, packet#sessionId, wire)
                        } else ()
                    }, packets);
                    loop(active)
            }
        };
        let result = try { loop(Set.empty()); Ok(()) } catch {
            case e: Exception => Err(e.toString())
        };
        WsTransport.stop(tr);
        result
    }
}
