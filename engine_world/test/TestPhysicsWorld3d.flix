// PhysicsWorld3d（3D の剛体の物理・最小版）: 落下・床に載る・跳ね返り・斜面の摩擦・慣性・箱と箱の当たり・決定性・足す消す。
// NaN の入力は知らせの文面を先に覚えさせた World で通す（flix test は stderr に 1 字でも出ると FAIL にし、LogCapture は engine_tools にあって engine_world から見えない）。
// 期待値は式から出す。落下は解き手の離散の式（substep ごとに重力を足す半陰的オイラー: N 回後の落差は g·h²·N(N+1)/2）。

mod TestPhysicsWorld3d {

    def dt(): Float64 = 1.0 / 60.0

    def worldWith(s: PhysicsWorld3d.Settings): PhysicsWorld3d.PhysicsWorld3d = PhysicsWorld3d.empty(s, dt())

    def emptyWorld(): PhysicsWorld3d.PhysicsWorld3d = worldWith(PhysicsWorld3d.settings())

    def advance(steps: Int32, w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.PhysicsWorld3d =
        if (steps <= 0) w else advance(steps - 1, PhysicsWorld3d.step(w))

    def bodyOf(id: Int32, w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.BodyState =
        match Vector.find(b -> b#id == id, PhysicsWorld3d.bodies(w)) {
            case Some(b) => b
            case None => bug!("body ${id} not found")
        }

    def yOf(id: Int32, w: PhysicsWorld3d.PhysicsWorld3d): Float64 = bodyOf(id, w)#position#y

    /// 上の面が y = 0 の床（id 1）。
    def withFloor(w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.PhysicsWorld3d =
        PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, -0.5, 0.0), Collider3d.box(20.0, 0.5, 20.0)), w)

    /// 離散の式: substep 4 つで 1 刻みなので、刻み n のあとの落差。
    def discreteDrop(steps: Int32): Float64 =
        let h = dt() / 4.0;
        let n = Int32.toFloat64(steps * 4);
        9.8 * h * h * n * (n + 1.0) / 2.0

    // ── 落ちる・載る・跳ねる ──

    /// 床なしで球を 2 m から落とし 0.5 秒後の高さが、離散の式（約 1.235 m 落ちる）と 1 mm で合う。
    @Test
    def testSphereFallsByTheDiscreteFormula(): Unit \ Assert =
        let w = emptyWorld() |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 2.0, 0.0), Collider3d.sphere(0.2)));
        Assert.assertTrue(Float64.abs(yOf(10, advance(30, w)) - (2.0 - discreteDrop(30))) < 0.001)

    /// 箱 1 個が床へ落ちて 2 秒後、高さが半分の厚み（0.2）の 1 cm 以内。
    @Test
    def testBoxRestsOnFloorAtHalfThickness(): Unit \ Assert =
        let w = withFloor(emptyWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.box(0.25, 0.2, 0.25)));
        Assert.assertTrue(Float64.abs(yOf(10, advance(120, w)) - 0.2) < 0.01)

    /// 跳ね返り 0.5 の球の 1 回目の頂点の高さ（中心）が、床に載る高さ 0.2 から落下の高さ 1.0 の 0.25 倍（e²）上。
    @Test
    def testSphereBounceApexIsRestitutionSquared(): Unit \ Assert =
        let s = { restitution = 0.5 | PhysicsWorld3d.settings() };
        let w = withFloor(worldWith(s)) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 1.2, 0.0), Collider3d.sphere(0.2)));
        Assert.assertTrue(Float64.abs(firstApex(10, 90, w) - 0.45) < 0.03)

    /// 上へ動き始めてから、その後の高さの最大。
    def firstApex(id: Int32, steps: Int32, w: PhysicsWorld3d.PhysicsWorld3d): Float64 =
        let (_, _, top) = List.range(0, steps) |> List.foldLeft((acc, _) -> {
            let (cur, risen, best) = acc;
            let next = PhysicsWorld3d.step(cur);
            let b = bodyOf(id, next);
            let up = risen or b#linearVelocity#y > 0.1;
            (next, up, if (up) Float64.max(best, b#position#y) else best)
        }, (w, false, 0.0));
        top

    // ── 斜面 ──

    def slopeAngle(): Float64 = 20.0 * Num.pi() / 180.0

    /// 20° の斜面（向きのある Fixed の箱）と、その面にぴったり載せた箱の 2 秒後の動いた距離。
    def slopeSlide(mu: Float64): Float64 =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 0.0, 1.0), slopeAngle());
        let s = PortableMath.sin(slopeAngle());
        let c = PortableMath.cos(slopeAngle());
        let local = 0.2 + 0.001;
        let start = Vec3.v3(0.0 - local * s, local * c, 0.0);
        let w = worldWith({ friction = mu | PhysicsWorld3d.settings() })
            |> PhysicsWorld3d.insert(1, RigidBody3d.withRotation(q, RigidBody3d.fixed(Vec3.v3(0.0, 0.0, 0.0), Collider3d.box(4.0, 0.1, 2.0))))
            |> PhysicsWorld3d.insert(10, RigidBody3d.withRotation(q, RigidBody3d.dynamic(start, Collider3d.box(0.1, 0.1, 0.1))));
        let p = bodyOf(10, advance(120, w))#position;
        PortableMath.sqrt(Vec3.distanceSquared(p, start))

    /// 摩擦 0.5（tan 20° = 0.36 より大きい）の箱は斜面で止まる。
    @Test
    def testBoxStaysOnSlopeWhenFrictionIsHigh(): Unit \ Assert =
        Assert.assertTrue(slopeSlide(0.5) < 0.05)

    /// 摩擦 0.2 の箱は斜面を滑る（2 秒で約 3 m・0.5 m 以上動く）。
    @Test
    def testBoxSlidesOnSlopeWhenFrictionIsLow(): Unit \ Assert =
        Assert.assertTrue(slopeSlide(0.2) > 0.5)

    // ── 慣性 ──

    /// 立方体（半分の寸法 0.3）の慣性の逆数が Doc の式（I = m·(2h)²/6）の逆数と 1e-9 で同じ。
    @Test
    def testCubeInverseInertiaMatchesFormula(): Unit \ Assert =
        let h = 0.3;
        let m = 8.0 * h * h * h;
        let expected = 1.0 / (m * (2.0 * h) * (2.0 * h) / 6.0);
        Assert.assertTrue(Float64.abs(PhysicsWorld3d.Internal.Shape.inverseInertiaAxis(false, 1, h, h, h) - expected) < 1.0e-9)

    /// 球の慣性の逆数は 2/5·m·r² の逆数（半径 0.5・質量は体積）。
    @Test
    def testSphereInverseInertiaMatchesFormula(): Unit \ Assert =
        let r = 0.5;
        let m = 4.0 / 3.0 * Num.pi() * r * r * r;
        Assert.assertTrue(Float64.abs(PhysicsWorld3d.Internal.Shape.inverseInertiaAxis(true, 0, r, r, r) - 1.0 / (0.4 * m * r * r)) < 1.0e-9)

    // ── 箱と箱の当たり（純関数・Narrowphase を直に） ──

    /// 向き q の軸（体のローカルの x・y・z が世界のどの向きか）9 個。
    def axesOf(q: Quat.Quat): List[Float64] =
        let x = q#x; let y = q#y; let z = q#z; let w = q#w;
        1.0 - 2.0 * (y * y + z * z) :: 2.0 * (x * y + w * z) :: 2.0 * (x * z - w * y)
        :: 2.0 * (x * y - w * z) :: 1.0 - 2.0 * (x * x + z * z) :: 2.0 * (y * z + w * x)
        :: 2.0 * (x * z + w * y) :: 2.0 * (y * z - w * x) :: 1.0 - 2.0 * (x * x + y * y) :: Nil

    /// 箱 a（位置 pa・向き qa・半分の寸法 1 つ）と箱 b の接触: (点の数, 法線 x y z, 最初の点の特徴, 全部の特徴)。
    def collide(pa: Vec3.Vec3, qa: Quat.Quat, pb: Vec3.Vec3, qb: Quat.Quat): (Int32, Float64, Float64, Float64, Int32, List[Int32]) = region rc {
        let stride = PhysicsWorld3d.Internal.Data.bStride();
        let bs = Array.repeat(rc, 2 * stride, 0.0);
        let he = Array.repeat(rc, 6, 0.5);
        let rot = Array.repeat(rc, 18, 0.0);
        List.forEachWithIndex((i, v) -> Array.put(v, i, rot), List.append(axesOf(qa), axesOf(qb)));
        Array.put(pa#x, 0, bs); Array.put(pa#y, 1, bs); Array.put(pa#z, 2, bs);
        Array.put(pb#x, stride, bs); Array.put(pb#y, stride + 1, bs); Array.put(pb#z, stride + 2, bs);
        let sc = PhysicsWorld3d.Internal.Narrowphase.newScratch(rc);
        PhysicsWorld3d.Internal.Narrowphase.collideBoxes(sc, rot, he, bs, stride, 0, 1);
        let n = PhysicsWorld3d.Internal.Narrowphase.countOf(sc);
        (n, PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 0), PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 1),
         PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 2), if (n > 0) PhysicsWorld3d.Internal.Narrowphase.featureOf(sc, 0) else -1,
         List.map(k -> PhysicsWorld3d.Internal.Narrowphase.featureOf(sc, k), List.range(0, n)))
    }

    def zero(): Vec3.Vec3 = Vec3.v3(0.0, 0.0, 0.0)

    /// 面と面（同じ向きで 1 cm 食い込んで積む）は 4 点。
    @Test
    def testFaceOnFaceMakesFourPoints(): Unit \ Assert =
        let (n, _, _, _, _, _) = collide(zero(), Quat.identity(), Vec3.v3(0.0, 0.99, 0.0), Quat.identity());
        Assert.assertEq(expected = 4, n)

    /// 辺と辺（a を x 軸まわりに 45°・b を z 軸まわりに 45° 回して 1 cm 食い込ませる）は 1 点。
    @Test
    def testEdgeOnEdgeMakesOnePoint(): Unit \ Assert =
        let qa = Quat.fromAxisAngle(Vec3.v3(1.0, 0.0, 0.0), Num.pi() / 4.0);
        let qb = Quat.fromAxisAngle(Vec3.v3(0.0, 0.0, 1.0), Num.pi() / 4.0);
        let edge = PortableMath.sqrt(0.5);
        let (n, _, _, _, _, _) = collide(zero(), qa, Vec3.v3(0.0, 2.0 * edge - 0.01, 0.0), qb);
        Assert.assertEq(expected = 1, n)

    /// b を y 軸まわりに 90° 回しても、積んだ面の法線は a から b へ +y。
    @Test
    def testNormalPointsUpWhenTopBoxIsTurnedNinetyDegrees(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 1.0, 0.0), Num.pi() / 2.0);
        let (_, nx, ny, nz, _, _) = collide(zero(), Quat.identity(), Vec3.v3(0.0, 0.99, 0.0), q);
        Assert.assertTrue(Float64.abs(nx) < 1.0e-9 and Float64.abs(ny - 1.0) < 1.0e-9 and Float64.abs(nz) < 1.0e-9)

    /// 90° 回した箱でも 4 点。
    @Test
    def testTurnedBoxStillMakesFourPoints(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 1.0, 0.0), Num.pi() / 2.0);
        let (n, _, _, _, _, _) = collide(zero(), Quat.identity(), Vec3.v3(0.0, 0.99, 0.0), q);
        Assert.assertEq(expected = 4, n)

    /// 同じ姿勢で 2 回続けて当たりを出すと、特徴の番号の並びが同じ（warm start の鍵が続く）。
    @Test
    def testFeaturesStayTheSameForTheSamePose(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 1.0, 0.0), 0.3);
        let (_, _, _, _, _, first) = collide(zero(), Quat.identity(), Vec3.v3(0.1, 0.99, 0.05), q);
        let (_, _, _, _, _, second) = collide(zero(), Quat.identity(), Vec3.v3(0.1, 0.99, 0.05), q);
        Assert.assertEq(expected = first, second)

    /// 姿勢が 1e-6 動くだけなら、特徴の番号の並びは変わらない。
    @Test
    def testFeaturesStayTheSameForATinyMove(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 1.0, 0.0), 0.3);
        let (_, _, _, _, _, first) = collide(zero(), Quat.identity(), Vec3.v3(0.1, 0.99, 0.05), q);
        let (_, _, _, _, _, second) = collide(zero(), Quat.identity(), Vec3.v3(0.100001, 0.990001, 0.05), q);
        Assert.assertEq(expected = first, second)

    // ── 球の当たり ──

    /// 箱（原点・半分の寸法 0.5）の上へ球（半径 0.2・中心が y = 0.65）が 5 cm 食い込む時の法線の y（a から b の向き）。
    def sphereBoxNormalY(sphereIsA: Bool): Float64 = region rc {
        let stride = PhysicsWorld3d.Internal.Data.bStride();
        let bs = Array.repeat(rc, 2 * stride, 0.0);
        let he = Array.repeat(rc, 6, 0.5);
        let rot = Array.repeat(rc, 18, 0.0);
        List.forEachWithIndex((i, v) -> Array.put(v, i, rot), List.append(axesOf(Quat.identity()), axesOf(Quat.identity())));
        let (sphere, box) = if (sphereIsA) (0, 1) else (1, 0);
        Array.put(0.65, sphere * stride + 1, bs);
        Array.put(0.2, sphere * 3, he); Array.put(0.2, sphere * 3 + 1, he); Array.put(0.2, sphere * 3 + 2, he);
        let sc = PhysicsWorld3d.Internal.Narrowphase.newScratch(rc);
        PhysicsWorld3d.Internal.Narrowphase.collideSphereBox(sc, rot, he, bs, stride, sphere, box, sphereIsA);
        PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 1)
    }

    /// 球が a の時の法線は下向き（箱へ向かう）。
    @Test
    def testSphereAboveBoxAsAHasDownwardNormal(): Unit \ Assert =
        Assert.assertTrue(sphereBoxNormalY(true) < -0.99)

    /// 球が b の時の法線は上向き（a の箱から球へ向かう）。
    @Test
    def testSphereAboveBoxAsBHasUpwardNormal(): Unit \ Assert =
        Assert.assertTrue(sphereBoxNormalY(false) > 0.99)

    /// 球の山（箱の上に球 20 個）が床より下へ抜けない。
    @Test
    def testSpheresDoNotFallThroughFloor(): Unit \ Assert =
        let w = List.range(0, 20) |> List.foldLeft((acc, k) ->
            PhysicsWorld3d.insert(10 + k, RigidBody3d.dynamic(Vec3.v3(Int32.toFloat64(Int32.modulo(k, 5)) * 0.45, 0.5 + Int32.toFloat64(k / 5) * 0.5, Int32.toFloat64(Int32.modulo(k, 3)) * 0.01), Collider3d.sphere(0.2)), acc),
            withFloor(emptyWorld()));
        let lowest = advance(300, w) |> PhysicsWorld3d.bodies |> Vector.map(b -> if (b#id >= 10) b#position#y else 100.0) |> Vector.foldLeft(Float64.min, 100.0);
        Assert.assertTrue(lowest > 0.19)

    // ── 決定性 ──

    /// 箱 20 個の場面（id 10 から。決まった並びで少しずらして落とす）。
    def pile(order: List[Int32]): PhysicsWorld3d.PhysicsWorld3d =
        order |> List.foldLeft((w, k) -> {
            let col = Int32.modulo(k, 5);
            let row = k / 5;
            let pos = Vec3.v3(Int32.toFloat64(col) * 0.45 - 0.9 + Int32.toFloat64(Int32.modulo(k * 7, 3)) * 0.02, 0.4 + Int32.toFloat64(row) * 0.45, Int32.toFloat64(Int32.modulo(k * 5, 4)) * 0.03);
            let q = Quat.fromAxisAngle(Vec3.v3(0.0, 1.0, 0.0), Int32.toFloat64(k) * 0.37);
            PhysicsWorld3d.insert(10 + k, RigidBody3d.withRotation(q, RigidBody3d.dynamic(pos, Collider3d.box(0.2, 0.15, 0.2))), w)
        }, withFloor(emptyWorld()))

    /// 同じ場面の 300 刻み後の指紋が、(1) 流し直しても、(2) 体を足す順を逆にしても、(3) 150 刻み目の World から流し直しても（巻き戻し）同じ。
    // WhyNot: 3 本の @Test に分けない — 3 本とも同じ 300 刻みの基準を別々に流す代金がかかる。基準 1 回を 3 つの比べに使う。
    @Test
    def testSameHashWhenReplayedReorderedOrRewound(): Unit \ Assert =
        let order = List.range(0, 20);
        let saved = advance(150, pile(order));
        let base = PhysicsWorld3d.stateHash(advance(150, saved));
        let replay = PhysicsWorld3d.stateHash(advance(300, pile(order)));
        let reversed = PhysicsWorld3d.stateHash(advance(300, pile(List.reverse(order))));
        Assert.assertEq(expected = (base, base), (replay, reversed))

    // ── 足す・消す・不正な入力 ──

    /// 知らせの文面を覚えさせた World（NaN の入力を通しても stderr へ出ない）。
    def quietWorld(): PhysicsWorld3d.PhysicsWorld3d =
        match emptyWorld() {
            case PhysicsWorld3d.Internal.Data.WorldOf.WorldOf(d) =>
                PhysicsWorld3d.Internal.Data.WorldOf.WorldOf({ warned = Set#{PhysicsWorld3d.Internal.Data.nonFiniteLine()} | d })
        }

    /// 位置が NaN の体を足しても World は壊れず、10 刻み進めた後の体の位置は全部有限。
    @Test
    def testNaNPositionIsCleanedAndWorldStaysFinite(): Unit \ Assert =
        let w = withFloor(quietWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(Float64.nan(), 1.0, 0.0), Collider3d.sphere(0.2)));
        let ok = advance(10, w) |> PhysicsWorld3d.bodies |> Vector.forAll(b -> Physics.Internal.Keys.isFinite(b#position#x + b#position#y + b#position#z));
        Assert.assertTrue(ok)

    /// 寸法が NaN の形の体は足されない（体の数が変わらない）。
    @Test
    def testNaNShapeIsNotInserted(): Unit \ Assert =
        let w = withFloor(quietWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.box(Float64.nan(), 0.2, 0.2)));
        Assert.assertEq(expected = 1, Vector.length(PhysicsWorld3d.bodies(w)))

    /// 向きが NaN の体は回さない向きで足される。
    @Test
    def testNaNRotationBecomesIdentity(): Unit \ Assert =
        let q = { x = Float64.nan(), y = 0.0, z = 0.0, w = 1.0 };
        let w = withFloor(quietWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.withRotation(q, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.sphere(0.2))));
        Assert.assertEq(expected = 1.0, bodyOf(10, w)#rotation#w)

    /// remove した体は bodies から消える。
    @Test
    def testRemoveDropsTheBody(): Unit \ Assert =
        let w = pile(List.range(0, 3)) |> PhysicsWorld3d.remove(11);
        Assert.assertEq(expected = 1 :: 10 :: 12 :: Nil, PhysicsWorld3d.bodies(w) |> Vector.toList |> List.map(b -> b#id))

    /// 同じ id を足し直すと置き換わる（体の数は増えない）。
    @Test
    def testInsertWithSameIdReplaces(): Unit \ Assert =
        let w = pile(List.range(0, 3)) |> PhysicsWorld3d.insert(11, RigidBody3d.dynamic(Vec3.v3(5.0, 5.0, 5.0), Collider3d.sphere(0.1)));
        Assert.assertEq(expected = 4, Vector.length(PhysicsWorld3d.bodies(w)))

    /// bodies は Fixed の体も返し、bodyType で見分けられる。
    @Test
    def testBodiesIncludesFixedBodyWithType(): Unit \ Assert =
        let w = pile(List.range(0, 1));
        Assert.assertEq(expected = RigidBody3d.BodyType.Fixed, bodyOf(1, w)#bodyType)

    /// 箱 1 個は静かになって眠り、眠った体は 1 歩で指紋が変わらない。
    @Test
    def testSleepingBodyKeepsTheHash(): Unit \ Assert =
        let w = advance(240, withFloor(emptyWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 0.3, 0.0), Collider3d.box(0.25, 0.2, 0.25))));
        Assert.assertEq(expected = (true, PhysicsWorld3d.stateHash(w)), (bodyOf(10, w)#isSleeping, PhysicsWorld3d.stateHash(PhysicsWorld3d.step(w))))

    /// 眠った箱へ球を落とすと起きる。
    @Test
    def testSleepingBodyWakesWhenHit(): Unit \ Assert =
        let asleep = advance(240, withFloor(emptyWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 0.3, 0.0), Collider3d.box(0.25, 0.2, 0.25))));
        let hit = asleep |> PhysicsWorld3d.insert(11, RigidBody3d.dynamic(Vec3.v3(0.0, 0.9, 0.0), Collider3d.sphere(0.2)));
        Assert.assertFalse(bodyOf(10, advance(30, hit))#isSleeping)

    /// 眠った箱の上へそっと置いた箱はすり抜けずに載る（眠った体が静的扱いとして効く）。
    @Test
    def testSlowBoxRestsOnSleepingBoxWithoutTunneling(): Unit \ Assert =
        let asleep = advance(240, withFloor(emptyWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 0.2, 0.0), Collider3d.box(0.25, 0.2, 0.25))));
        let top = asleep |> PhysicsWorld3d.insert(11, RigidBody3d.dynamic(Vec3.v3(0.0, 0.605, 0.0), Collider3d.box(0.2, 0.2, 0.2)));
        Assert.assertTrue(Float64.abs(yOf(11, advance(120, top)) - 0.6) < 0.02)

    /// 2 段積みで眠った下の箱を消すと、上の箱も起きて床へ落ちる（宙に浮かない）。
    @Test
    def testUpperSleepingBoxFallsWhenSupportRemoved(): Unit \ Assert =
        let stack = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 0.2, 0.0), Collider3d.box(0.25, 0.2, 0.25)))
            |> PhysicsWorld3d.insert(11, RigidBody3d.dynamic(Vec3.v3(0.0, 0.6, 0.0), Collider3d.box(0.25, 0.2, 0.25)));
        let asleep = advance(240, stack);
        let removed = PhysicsWorld3d.remove(10, asleep);
        Assert.assertTrue(Float64.abs(yOf(11, advance(120, removed)) - 0.2) < 0.02)

    /// 補間: alpha 0 は前の刻み・1 は今の刻み（落ちている球の高さ）。
    @Test
    def testInterpolatedPoseSpansPreviousAndCurrentStep(): Unit \ Assert =
        let before = emptyWorld() |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 5.0, 0.0), Collider3d.sphere(0.2)));
        let w = advance(2, before);
        let cur = yOf(10, w);
        let prev = yOf(10, advance(1, before));
        let at = a -> PhysicsWorld3d.interpolatedPoseOf(10, a, w) |> Option.map(p -> fst(p)#y) |> Option.getWithDefault(0.0);
        Assert.assertTrue(Float64.abs(at(0.0) - prev) < 1.0e-12 and Float64.abs(at(1.0) - cur) < 1.0e-12)
}
