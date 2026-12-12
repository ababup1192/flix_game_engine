// PhysicsWorld3d.toBytes / fromBytes の直列化・復元とビット単位の決定論テスト。

mod TestPhysicsWorld3dSnapshot {

    def stepN(n: Int32, w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.PhysicsWorld3d =
        if (n <= 0) w else stepN(n - 1, PhysicsWorld3d.step(w))

    /// 床と 10 個の箱・球を落として衝突・跳ね返り・積み上がりが起きている途中の World を作る。
    def activeCollisionWorld(): PhysicsWorld3d.PhysicsWorld3d =
        let ground = RigidBody3d.fixed(Vec3.v3(0.0, -0.5, 0.0), Collider3d.box(20.0, 0.5, 20.0));
        let base = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 1.0 / 20.0)
            |> PhysicsWorld3d.insert(0, ground);
        List.range(1, 11) |> List.foldLeft((w, i) -> {
            let x = Int32.toFloat64(Int32.modulo(i, 3) - 1) * 0.45;
            let y = 1.0 + Int32.toFloat64(i) * 0.95;
            let z = Int32.toFloat64(Int32.modulo(i, 2)) * 0.35;
            let col = if (Int32.modulo(i, 2) == 0) Collider3d.sphere(0.45) else Collider3d.box(0.4, 0.4, 0.4);
            let body = RigidBody3d.dynamic(Vec3.v3(x, y, z), col);
            PhysicsWorld3d.insert(i, body, w)
        }, base) |> stepN(25)

    @Test
    def testEmptyWorldRoundTripMatchesStateHash(): Unit \ Assert =
        let w = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 1.0 / 60.0);
        let restored = PhysicsWorld3d.toBytes(w) |> PhysicsWorld3d.fromBytes;
        let ok = match restored {
            case Ok(rw) => PhysicsWorld3d.stateHash(rw) == PhysicsWorld3d.stateHash(w)
            case Err(_) => false
        };
        Assert.assertTrue(ok)

    @Test
    def testActiveCollisionWorldRoundTripMatchesStateHashImmediately(): Unit \ Assert =
        let w = activeCollisionWorld();
        let restored = PhysicsWorld3d.toBytes(w) |> PhysicsWorld3d.fromBytes;
        let ok = match restored {
            case Ok(rw) => PhysicsWorld3d.stateHash(rw) == PhysicsWorld3d.stateHash(w)
            case Err(_) => false
        };
        Assert.assertTrue(ok)

    @Test
    def testRestoredWorldMatchesStateHashAfter60MoreSteps(): Unit \ Assert =
        let w = activeCollisionWorld();
        let restored = PhysicsWorld3d.toBytes(w) |> PhysicsWorld3d.fromBytes;
        let ok = match restored {
            case Ok(rw) =>
                let wNext = stepN(60, w);
                let rwNext = stepN(60, rw);
                PhysicsWorld3d.stateHash(rwNext) == PhysicsWorld3d.stateHash(wNext)
            case Err(_) => false
        };
        Assert.assertTrue(ok)

    @Test
    def testFromBytesRejectsInvalidMagic(): Unit \ Assert =
        let bad = Vector#{ 0i8, 1i8, 2i8, 3i8, 0i8, 0i8, 0i8, 1i8 };
        Assert.assertTrue(Result.isErr(PhysicsWorld3d.fromBytes(bad)))

    @Test
    def testFromBytesRejectsTruncatedBytes(): Unit \ Assert =
        let full = PhysicsWorld3d.toBytes(activeCollisionWorld());
        let cut = Vector.take(Vector.length(full) - 5, full);
        Assert.assertTrue(Result.isErr(PhysicsWorld3d.fromBytes(cut)))

    @Test
    def testFromBytesRejectsTrailingBytes(): Unit \ Assert =
        let full = PhysicsWorld3d.toBytes(activeCollisionWorld());
        let extended = Vector.append(full, Vector#{ 0i8 });
        Assert.assertTrue(Result.isErr(PhysicsWorld3d.fromBytes(extended)))

    /// 80 個の箱・球が落下・衝突・積み上がりしている最中に Snapshot 復元し、その後も追加落下しながら 100 step 回して stateHash が完全一致する。
    @Test
    def test80DynamicBodiesMidFlightReconnectMatchesStateHash(): Unit \ Assert =
        let ground = RigidBody3d.fixed(Vec3.v3(0.0, -0.5, 0.0), Collider3d.box(50.0, 0.5, 50.0));
        let initW = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 1.0 / 20.0)
            |> PhysicsWorld3d.insert(0, ground);
        let spawnBody = (id, w) -> {
            let x = Int32.toFloat64(Int32.modulo(id * 7, 9) - 4) * 0.7;
            let y = 5.0 + Int32.toFloat64(Int32.modulo(id, 4)) * 1.1;
            let z = Int32.toFloat64(Int32.modulo(id * 11, 9) - 4) * 0.7;
            let col = if (Int32.modulo(id, 2) == 0) Collider3d.sphere(0.45) else Collider3d.box(0.4, 0.4, 0.4);
            PhysicsWorld3d.insert(id, RigidBody3d.dynamic(Vec3.v3(x, y, z), col), w)
        };
        // 前半: 80 個を 2 step ごとに降らせる (160 step)
        let midW = List.range(1, 81) |> List.foldLeft((w, i) ->
            spawnBody(i, w) |> stepN(2),
            initW
        );
        let bytes = PhysicsWorld3d.toBytes(midW);
        let ok = match PhysicsWorld3d.fromBytes(bytes) {
            case Err(_) => false
            case Ok(reconnW) =>
                // 後半: 両方の World に同じ追加落下＆入れ替えを 100 step 適用
                let advanceBoth = (w0) -> List.range(81, 131) |> List.foldLeft((w, i) ->
                    PhysicsWorld3d.remove(i - 80, w) |> spawnBody(i) |> stepN(2),
                    w0
                );
                let finalSrv = advanceBoth(midW);
                let finalReconn = advanceBoth(reconnW);
                PhysicsWorld3d.stateHash(finalSrv) == PhysicsWorld3d.stateHash(finalReconn)
                    and Vector.length(bytes) > 0
        };
        Assert.assertTrue(ok)
}
