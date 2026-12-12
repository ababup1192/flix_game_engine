// GameClient — PC（LwjglNet）とブラウザ（WebNet / Wasm）で完全共有するマルチプレイクライアント。
// 通信は WebSocket.Client effect だけを呼ぶため、実行環境の差し替えや WebSocket.runMock での単体テストがそのまま動く。
pub mod GameClient {
    use fge::{App, Color, GameEngine, Hash01, PhysicsWorld3d, RawDraw, Render, RigidBody3d, WebSocket}
    use Plugin.NetplayCore.{ClientId, Downlink}
    use Shared.GameProtocol.GameCmd
    use Shared.GameWorld.{Avatar, World}

    pub enum NetStatus with Eq, ToString {
        case Connecting
        case OnlineOk
        case OnlineDesync
    }

    pub type alias ClientState = {
        wsUrl = String,
        autoMove = Bool,
        sockId = Int32,
        status = NetStatus,
        myClientId = ClientId,
        nextSeq = Int32,
        snapCount = Int32,
        batchCount = Int32,
        elapsed = Float64,
        nextSendAt = Float64,
        world = World
    }

    pub def initialState(wsUrl: String, autoMove: Bool): ClientState = {
        wsUrl = wsUrl,
        autoMove = autoMove,
        sockId = 0,
        status = NetStatus.Connecting,
        myClientId = 0,
        nextSeq = 1,
        snapCount = 0,
        batchCount = 0,
        elapsed = 0.0,
        nextSendAt = 0.5,
        world = Shared.GameWorld.initialWorld()
    }

    def isOnline(st: ClientState): Bool =
        st#status != NetStatus.Connecting

    def drainInbox(st: ClientState): ClientState \ WebSocket.Client =
        if (st#sockId <= 0) st
        else match WebSocket.Client.pollBytes(st#sockId) {
            case None => st
            case Some(wire) =>
                let nextSt = match Plugin.NetplayCore.decodeDownlink(Shared.GameProtocol.decodeCmd, wire) {
                    case Err(_) => st
                    case Ok(Downlink.Snap(snap)) =>
                        match Shared.GameWorld.decodeSnapshot(snap#worldBytes) {
                            case Err(_) => { status = NetStatus.OnlineDesync | st }
                            case Ok(w) =>
                                let h = Shared.GameWorld.stateHashOf(w);
                                let nextStatus = if (h == snap#expectedHash) NetStatus.OnlineOk else NetStatus.OnlineDesync;
                                {
                                    myClientId = snap#targetClientId,
                                    snapCount = st#snapCount + 1,
                                    status = nextStatus,
                                    world = w
                                    | st
                                }
                        }
                    case Ok(Downlink.Batch(batch)) =>
                        if (batch#frame <= st#world#frame) st
                        else {
                            let w1 = Shared.GameWorld.stepFrame(batch#frame, batch#commands, st#world);
                            { batchCount = st#batchCount + 1, world = w1 | st }
                        }
                };
                drainInbox(nextSt)
        }

    def sendCmd(cmd: GameCmd, st: ClientState): ClientState \ WebSocket.Client =
        if (not isOnline(st) or st#sockId <= 0 or st#myClientId <= 0) st
        else {
            let wire = Plugin.NetplayCore.encodeUplink(Shared.GameProtocol.encodeCmd, st#nextSeq, cmd);
            if (WebSocket.Client.sendBytes(st#sockId, wire)) { nextSeq = st#nextSeq + 1 | st }
            else st
        }

    /// 1 フレーム分の通信・入力処理（WebSocket.Client effect のみ）。
    pub def step(ctx: App.Frame, st: ClientState): ClientState \ WebSocket.Client =
        let s0 = if (st#sockId == 0) {
            let id = WebSocket.Client.connect(st#wsUrl);
            { sockId = id | st }
        } else st;

        let openNow = WebSocket.Client.state(s0#sockId) == WebSocket.State.Open;
        let nextStatus =
            if (not openNow) NetStatus.Connecting
            else if (s0#status == NetStatus.OnlineDesync) NetStatus.OnlineDesync
            else NetStatus.OnlineOk;
        let s1 = drainInbox({ status = nextStatus, elapsed = s0#elapsed + ctx#dt | s0 });

        if (not isOnline(s1) or s1#myClientId <= 0) s1
        else {
            let myAv = Map.get(s1#myClientId, s1#world#avatars);
            let s2 = if (App.justPressed(GameEngine.Key.Space, ctx)) sendCmd(GameCmd.Jump, s1) else s1;
            let s3 = if (App.justPressed(GameEngine.Key.B, ctx)) {
                let (bx, bz) = match myAv { case Some(a) => (a#x, a#z) case None => (0.0, 0.0) };
                sendCmd(GameCmd.DropBox(bx, bz), s2)
            } else s2;

            // 矢印 / WASD 移動（または autoMove 時の定期移動）
            let dx =
                (if (App.isDown(GameEngine.Key.Right, ctx) or App.isDown(GameEngine.Key.D, ctx)) 1.0 else 0.0)
                - (if (App.isDown(GameEngine.Key.Left, ctx) or App.isDown(GameEngine.Key.A, ctx)) 1.0 else 0.0);
            let dz =
                (if (App.isDown(GameEngine.Key.Down, ctx) or App.isDown(GameEngine.Key.S, ctx)) 1.0 else 0.0)
                - (if (App.isDown(GameEngine.Key.Up, ctx) or App.isDown(GameEngine.Key.W, ctx)) 1.0 else 0.0);

            if ((dx != 0.0 or dz != 0.0) and s3#elapsed >= s3#nextSendAt) {
                let (cx, cz) = match myAv { case Some(a) => (a#x, a#z) case None => (0.0, 0.0) };
                let s4 = sendCmd(GameCmd.MoveTo(cx + dx * 2.5, cz + dz * 2.5), s3);
                { nextSendAt = s4#elapsed + 0.15 | s4 }
            } else if (s3#autoMove and s3#elapsed >= s3#nextSendAt) {
                let seq = s3#nextSeq;
                let tx = (Hash01.at(s3#myClientId * 1009 + seq, 11) - 0.5) * 14.0;
                let tz = (Hash01.at(s3#myClientId * 1009 + seq, 13) - 0.5) * 14.0;
                let s4 = sendCmd(GameCmd.MoveTo(tx, tz), s3);
                let s5 = if (Int32.modulo(seq, 4) == 0) sendCmd(GameCmd.DropBox(tx * 0.5, tz * 0.5), s4) else s4;
                { nextSendAt = s5#elapsed + 1.2 | s5 }
            } else s3
        }

    def avatarColor(cid: ClientId, myId: ClientId): Color =
        if (cid == myId) { r = 0.22, g = 0.95, b = 1.0 }
        else {
            let h = Hash01.at(cid, 77);
            if (h < 0.25)      { r = 0.96, g = 0.48, b = 0.42 }
            else if (h < 0.50) { r = 0.42, g = 0.90, b = 0.58 }
            else if (h < 0.75) { r = 0.96, g = 0.80, b = 0.34 }
            else               { r = 0.76, g = 0.58, b = 0.98 }
        }

    def worldToScreen(wx: Float64, wz: Float64): { x = Float64, y = Float64 } =
        { x = 360.0 + wx * 24.0, y = 290.0 + wz * 18.0 }

    /// 2.5D トップダウンビュー（グラデーション背景・枠付きアリーナ・楕円影・物理箱・多角形アバター・HUD）。
    pub def view(ctx: App.ViewCtx, st: ClientState): List[Render.PlacedItem] =
        let bg = Render.at(
            { x = 360.0, y = 270.0 },
            Render.vgrad({ x = 720.0, y = 540.0 }, { top = { r = 0.06, g = 0.09, b = 0.16 }, bottom = { r = 0.11, g = 0.15, b = 0.24 } }, 0)
        );
        let arena = Render.at(
            { x = 360.0, y = 290.0 },
            Render.outline(
                { r = 0.30, g = 0.42, b = 0.62 },
                2.0,
                Render.vgrad({ x = 520.0, y = 390.0 }, { top = { r = 0.14, g = 0.19, b = 0.29 }, bottom = { r = 0.10, g = 0.14, b = 0.22 } }, 5)
            )
        );
        let gridH = RawDraw.lineSeg({ x = 100.0, y = 290.0 }, { x = 620.0, y = 290.0 }, 1.0, { r = 0.20, g = 0.28, b = 0.42 }, 6);
        let gridV = RawDraw.lineSeg({ x = 360.0, y = 95.0 }, { x = 360.0, y = 485.0 }, 1.0, { r = 0.20, g = 0.28, b = 0.42 }, 6);

        // PhysicsWorld3d の動的剛体（落下する箱）を描画
        let bodies = PhysicsWorld3d.bodies(st#world#physics);
        let boxItems = Vector.foldLeft((acc, b) -> {
            match b#bodyType {
                case RigidBody3d.BodyType.Fixed => acc
                case RigidBody3d.BodyType.Dynamic =>
                    let p = worldToScreen(b#position#x, b#position#z);
                    let lift = b#position#y * 14.0;
                    let shadow = RawDraw.ellipseAt({ x = p#x, y = p#y + 5.0 }, { x = 12.0, y = 6.0 }, { r = 0.04, g = 0.06, b = 0.10 }, 10);
                    let box = Render.at(
                        { x = p#x, y = p#y - lift },
                        Render.outline(
                            { r = 0.45, g = 0.24, b = 0.08 },
                            1.5,
                            Render.vgrad({ x = 22.0, y = 22.0 }, { top = { r = 0.99, g = 0.74, b = 0.34 }, bottom = { r = 0.86, g = 0.46, b = 0.16 } }, 20)
                        )
                    );
                    shadow :: box :: acc
            }
        }, Nil, bodies);

        // アバターを描画（多角形 + 枠線 + 楕円影）
        let avItems = Map.foldLeftWithKey((acc, _, a) -> {
            let p = worldToScreen(a#x, a#z);
            let lift = a#y * 16.0;
            let col = avatarColor(a#id, st#myClientId);
            let shadow = RawDraw.ellipseAt({ x = p#x, y = p#y + 7.0 }, { x = 11.0, y = 5.0 }, { r = 0.04, g = 0.06, b = 0.10 }, 12);
            let body = Render.at(
                { x = p#x, y = p#y - lift },
                Render.outline({ r = 0.05, g = 0.09, b = 0.14 }, 2.0, RawDraw.ngon(6, 13.0, col, 30))
            );
            shadow :: body :: acc
        }, Nil, st#world#avatars);

        // HUD
        let statusStr = match st#status {
            case NetStatus.Connecting   => "CONNECTING"
            case NetStatus.OnlineOk     => "ONLINE"
            case NetStatus.OnlineDesync => "DESYNC"
        };
        let snapOkStr = if (st#status == NetStatus.OnlineOk) "true" else "false";
        let hashVal = Shared.GameWorld.stateHashOf(st#world);
        let dynCount = Vector.count(b -> b#bodyType == RigidBody3d.BodyType.Dynamic, bodies);
        let hudBg = Render.at(
            { x = 360.0, y = 28.0 },
            Render.outline(
                { r = 0.22, g = 0.32, b = 0.48 },
                1.0,
                Render.vgrad({ x = 720.0, y = 56.0 }, { top = { r = 0.05, g = 0.08, b = 0.14 }, bottom = { r = 0.03, g = 0.05, b = 0.10 } }, 40)
            )
        );
        let hud1 = Render.at({ x = 16.0, y = 8.0 }, Render.Item.Text({
            text = "${statusStr} | CID=${st#myClientId} | FRAME=${st#world#frame} | AVATARS=${Map.size(st#world#avatars)} | BOXES=${dynCount}",
            fontAtlas = ctx#atlas,
            fontSize = 13.0,
            tint = { r = 0.92, g = 0.96, b = 1.0 },
            alpha = 1.0,
            rotation = 0.0,
            zIndex = 50,
            wrapWidth = None
        }));
        let hud2 = Render.at({ x = 16.0, y = 28.0 }, Render.Item.Text({
            text = "SNAP=${st#snapCount} (OK=${snapOkStr}) | BATCH=${st#batchCount} | HASH=${hashVal} | WASD:Move Space:Jump B:DropBox",
            fontAtlas = ctx#atlas,
            fontSize = 11.0,
            tint = { r = 0.68, g = 0.85, b = 0.98 },
            alpha = 1.0,
            rotation = 0.0,
            zIndex = 50,
            wrapWidth = None
        }));

        bg :: arena :: gridH :: gridV :: hudBg :: hud1 :: hud2 :: List.append(boxItems, avItems)

    pub def app(wsUrl: String, autoMove: Bool): App.App[ClientState, WebSocket.Client] =
        App.make(initialState(wsUrl, autoMove))
            |> App.addSystem(step)
            |> App.withView((ctx, st) -> checked_ecast(view(ctx, st)))
}
