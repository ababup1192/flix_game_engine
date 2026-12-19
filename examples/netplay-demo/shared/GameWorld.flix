// Shared.GameWorld — サーバーとクライアントで完全共有する決定論ワールド（アバター + PhysicsWorld3d）。
// Snapshot は PhysicsWorld3d.toBytes / fromBytes を内包し、途中参加でも StateHash がビット一致する。
pub mod Shared.GameWorld {
    use fge::{Collider3d, PhysicsWorld3d, PortableMath, RigidBody3d, StateHash}
    use Plugin.NetplayCore.{ClientId, Envelope}
    use Plugin.NetplayCore.Internal.Codec
    use Shared.GameProtocol.GameCmd

    pub type alias Avatar = {
        id = ClientId,
        x = Float64,
        y = Float64,
        z = Float64,
        vy = Float64,
        tx = Float64,
        tz = Float64
    }

    pub type alias World = {
        frame = Int32,
        avatars = Map[ClientId, Avatar],
        nextBoxId = Int32,
        physics = PhysicsWorld3d.PhysicsWorld3d
    }

    def dt(): Float64 = 0.05 // 20Hz 固定刻み
    def maxBoxes(): Int32 = 24
    def firstBoxId(): Int32 = 100

    def clampCoord(v: Float64, limit: Float64): Float64 =
        if (v < 0.0 - limit) 0.0 - limit
        else if (v > limit) limit
        else v

    /// 初期ワールド（固定床 1 枚 + 落下テスト用の初期箱 2 つ）。
    pub def initialWorld(): World =
        let p0 = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), dt());
        let floor = RigidBody3d.fixed({ x = 0.0, y = -0.5, z = 0.0 }, Collider3d.box(12.0, 0.5, 12.0));
        let boxA = RigidBody3d.dynamic({ x = -2.0, y = 3.0, z = -1.0 }, Collider3d.box(0.5, 0.5, 0.5));
        let boxB = RigidBody3d.dynamic({ x = 2.0, y = 4.5, z = 1.0 }, Collider3d.box(0.5, 0.5, 0.5));
        let phys = p0
            |> PhysicsWorld3d.insert(1, floor)
            |> PhysicsWorld3d.insert(100, boxA)
            |> PhysicsWorld3d.insert(101, boxB);
        {
            frame = 0,
            avatars = Map.empty(),
            nextBoxId = 102,
            physics = phys
        }

    def spawnAvatar(cid: ClientId): Avatar =
        let angle = Int32.toFloat64(cid) * 1.1;
        let sx = PortableMath.cos(angle) * 4.0;
        let sz = PortableMath.sin(angle) * 4.0;
        { id = cid, x = sx, y = 0.0, z = sz, vy = 0.0, tx = sx, tz = sz }

    def applyCmd(w: World, env: Envelope[GameCmd]): World =
        match env#payload {
            case GameCmd.Join(cid) =>
                if (Map.memberOf(cid, w#avatars)) w
                else { avatars = Map.insert(cid, spawnAvatar(cid), w#avatars) | w }
            case GameCmd.Leave(cid) =>
                { avatars = Map.remove(cid, w#avatars) | w }
            case GameCmd.MoveTo(x, z) =>
                match Map.get(env#clientId, w#avatars) {
                    case None => w
                    case Some(a) =>
                        let nx = clampCoord(x, 10.0);
                        let nz = clampCoord(z, 10.0);
                        { avatars = Map.insert(env#clientId, { tx = nx, tz = nz | a }, w#avatars) | w }
                }
            case GameCmd.Jump =>
                match Map.get(env#clientId, w#avatars) {
                    case None => w
                    case Some(a) =>
                        if (a#y <= 0.01) {
                            { avatars = Map.insert(env#clientId, { vy = 6.5 | a }, w#avatars) | w }
                        } else w
                }
            case GameCmd.DropBox(x, z) =>
                let bx = clampCoord(x, 8.0);
                let bz = clampCoord(z, 8.0);
                let id = w#nextBoxId;
                let oldest = id - maxBoxes();
                let phys0 = if (oldest >= firstBoxId()) PhysicsWorld3d.remove(oldest, w#physics) else w#physics;
                let body = RigidBody3d.dynamic({ x = bx, y = 5.5, z = bz }, Collider3d.box(0.5, 0.5, 0.5));
                let phys1 = PhysicsWorld3d.insert(id, body, phys0);
                { nextBoxId = id + 1, physics = phys1 | w }
        }

    def stepAvatar(a: Avatar): Avatar =
        let dx = a#tx - a#x;
        let dz = a#tz - a#z;
        let dist2 = dx * dx + dz * dz;
        let stepDist = 5.0 * dt();
        let (nx, nz) =
            if (dist2 <= stepDist * stepDist) (a#tx, a#tz)
            else {
                let inv = stepDist / PortableMath.sqrt(dist2);
                (a#x + dx * inv, a#z + dz * inv)
            };
        let vy1 = a#vy - 18.0 * dt();
        let y1 = a#y + vy1 * dt();
        let (ny, nvy) = if (y1 <= 0.0) (0.0, 0.0) else (y1, vy1);
        { x = nx, y = ny, z = nz, vy = nvy | a }

    /// 1 フレーム（20Hz）を決定論的に進める。
    pub def stepFrame(frame: Int32, cmds: List[Envelope[GameCmd]], w: World): World =
        let w1 = List.foldLeft(applyCmd, w, cmds);
        let nextAvatars = Map.map(stepAvatar, w1#avatars);
        let nextPhys = PhysicsWorld3d.step(w1#physics);
        { frame = frame, avatars = nextAvatars, physics = nextPhys | w1 }

    /// Snapshot バイナリ化（アバター一覧 + PhysicsWorld3d.toBytes）。
    pub def encodeSnapshot(w: World): Vector[Int8] =
        let avList = Map.toList(w#avatars);
        let avCount = List.length(avList);
        let physBytes = PhysicsWorld3d.toBytes(w#physics);
        let physLen = Vector.length(physBytes);
        let total = 12 + avCount * 52 + 4 + physLen;
        region rc {
            let buf = Array.repeat(rc, total, 0i8);
            let p1 = Codec.writeI32(w#frame, buf, 0);
            let p2 = Codec.writeI32(w#nextBoxId, buf, p1);
            let p3 = Codec.writeI32(avCount, buf, p2);
            def writeAvs(xs: List[(ClientId, Avatar)], pos: Int32): Int32 \ Write[rc] = {
                match xs {
                    case Nil => pos
                    case (_, a) :: rest =>
                        let q1 = Codec.writeI32(a#id, buf, pos);
                        let q2 = Codec.writeF64(a#x, buf, q1);
                        let q3 = Codec.writeF64(a#y, buf, q2);
                        let q4 = Codec.writeF64(a#z, buf, q3);
                        let q5 = Codec.writeF64(a#vy, buf, q4);
                        let q6 = Codec.writeF64(a#tx, buf, q5);
                        let q7 = Codec.writeF64(a#tz, buf, q6);
                        writeAvs(rest, q7)
                }
            };
            let p4 = writeAvs(avList, p3);
            let p5 = Codec.writeI32(physLen, buf, p4);
            discard Codec.writeBytesRaw(physBytes, buf, p5);
            Array.toVector(buf)
        }

    def readFinite(pos: Int32, bs: Vector[Int8]): Result[String, (Float64, Int32)] =
        match Codec.readF64(pos, bs) {
            case Err(e) => Err(e)
            case Ok((v, nextPos)) =>
                if (Codec.isFinite(v)) Ok((v, nextPos)) else Err("snapshot: non-finite float")
        }

    /// Snapshot バイナリから World を復元する（PhysicsWorld3d.fromBytes を含む）。
    pub def decodeSnapshot(bs: Vector[Int8]): Result[String, World] =
        let hdrRes = forM (
            (frame, o1)     <- Codec.readI32(0, bs);
            (nextBoxId, o2) <- Codec.readI32(o1, bs);
            (count, o3)     <- Codec.readI32(o2, bs)
        ) yield (frame, nextBoxId, count, o3);
        Result.flatMap(hdr -> {
            let (frame, nextBoxId, count, o3) = hdr;
            if (count < 0 or count > 10000) Err("snapshot: invalid avatarCount")
            else {
                def readAvatars(rem: Int32, off: Int32, acc: Map[ClientId, Avatar]): Result[String, (Map[ClientId, Avatar], Int32)] = {
                    if (rem <= 0) Ok((acc, off))
                    else {
                        let oneRes = forM (
                            (cid, a1) <- Codec.readI32(off, bs);
                            (x, a2)   <- readFinite(a1, bs);
                            (y, a3)   <- readFinite(a2, bs);
                            (z, a4)   <- readFinite(a3, bs);
                            (vy, a5)  <- readFinite(a4, bs);
                            (tx, a6)  <- readFinite(a5, bs);
                            (tz, a7)  <- readFinite(a6, bs)
                        ) yield {
                            let av: Avatar = { id = cid, x = x, y = y, z = z, vy = vy, tx = tx, tz = tz };
                            (av, a7)
                        };
                        Result.flatMap(pair -> {
                            let (av, nextOff) = pair;
                            readAvatars(rem - 1, nextOff, Map.insert(av#id, av, acc))
                        }, oneRes)
                    }
                };
                let bodyRes = forM (
                    (avatars, o4)    <- readAvatars(count, o3, Map.empty());
                    (physLen, o5)    <- Codec.readI32(o4, bs);
                    (physBytes, end) <- Codec.readSlice(physLen, o5, bs)
                ) yield (avatars, physBytes, end);
                Result.flatMap(res -> {
                    let (avatars, physBytes, end) = res;
                    if (end != Vector.length(bs)) Err("snapshot: trailing bytes")
                    else match PhysicsWorld3d.fromBytes(physBytes) {
                        case Err(pe)  => Err("snapshot: physics: ${pe}")
                        case Ok(phys) => Ok({ frame = frame, avatars = avatars, nextBoxId = nextBoxId, physics = phys })
                    }
                }, bodyRes)
            }
        }, hdrRes)

    /// World 全体の決定論 StateHash（frame + nextBoxId + 全アバター + PhysicsWorld3d.stateHash）。
    pub def stateHashOf(w: World): Int64 =
        let h0 = StateHash.start()
            |> StateHash.combineInt32(w#frame)
            |> StateHash.combineInt32(w#nextBoxId);
        let h1 = Map.foldLeftWithKey((acc, _, a) ->
            acc
                |> StateHash.combineInt32(a#id)
                |> StateHash.combineFloat64(a#x)
                |> StateHash.combineFloat64(a#y)
                |> StateHash.combineFloat64(a#z)
                |> StateHash.combineFloat64(a#vy)
                |> StateHash.combineFloat64(a#tx)
                |> StateHash.combineFloat64(a#tz),
            h0,
            w#avatars
        );
        h1
            |> StateHash.combineInt64(PhysicsWorld3d.stateHash(w#physics))
            |> StateHash.toInt64
}
