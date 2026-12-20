// PhysicsWorld3d（3D の剛体の物理・最小版）: 落下・床に載る・跳ね返り・斜面の摩擦・慣性・箱と箱の当たり・決定性・足す消す。
// NaN の入力は知らせの文面を先に覚えさせた World で通す（flix test は stderr に 1 字でも出ると FAIL にし、LogCapture は engine_tools にあって engine_world から見えない）。
// 期待値は式から出す。落下は解き手の離散の式（substep ごとに重力を足す半陰的オイラー: N 回後の落差は g·h²·N(N+1)/2）。

mod TestPhysicsWorld3d {

    @Test
    def testOffCenterImpulseAndTorque(): Unit \ Assert =
        let b = RigidBody3d.dynamic(Vec3.zero(), Collider3d.sphere(0.5)) |> RigidBody3d.withMass(2.0);
        let w = emptyWorld() |> PhysicsWorld3d.insert(2, b) |> PhysicsWorld3d.updateBodies(
            PhysicsWorld3d.BodyUpdate.ApplyImpulseAt(2, {point = Vec3.v3(0.0, 0.5, 0.0), value = Vec3.v3(2.0, 0.0, 0.0)}) ::
            PhysicsWorld3d.BodyUpdate.ApplyForce(2, Vec3.v3(120.0, 0.0, 0.0)) ::
            PhysicsWorld3d.BodyUpdate.ApplyTorque(2, Vec3.v3(0.0, 0.0, 12.0)) :: Nil);
        Assert.assertTrue(bodyOf(2, w)#linearVelocity#x == 2.0);
        Assert.assertTrue(Float64.abs(bodyOf(2, w)#angularVelocity#z + 4.0) < 0.0001)

    @Test
    def testDampingRestores(): Unit \ Assert =
        let b = RigidBody3d.dynamic(Vec3.zero(), Collider3d.sphere(0.5)) |> RigidBody3d.withDamping({linear = 2.0, angular = 3.0});
        let v = Vec3.v3(1.0, 0.0, 0.0);
        let w = emptyWorld() |> PhysicsWorld3d.insert(2, b) |> PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.SetVelocity(2, v, v) :: Nil);
        match PhysicsWorld3d.fromBytes(PhysicsWorld3d.toBytes(w)) {
            case Err(_) => Assert.assertTrue(false)
            case Ok(r) =>
                let next = advance(60, r);
                let s = bodyOf(2, next);
                Assert.assertTrue(PhysicsWorld3d.stateHash(next) == PhysicsWorld3d.stateHash(advance(60, w)));
                Assert.assertTrue(Float64.abs(s#linearVelocity#x - 0.135) < 0.003 and Float64.abs(s#angularVelocity#x - 0.05) < 0.002)
        }

    @Test
    def testImpactPhases(): Unit \ Assert =
        let b = RigidBody3d.dynamic(Vec3.v3(0.0, 0.25, 0.0), Collider3d.sphere(0.25)) |> RigidBody3d.withMaterial({friction = 0.0, restitution = 0.7});
        let w = worldWith({gravity = Vec3.zero() | PhysicsWorld3d.settings()}) |> withFloor |> PhysicsWorld3d.insert(2, b)
            |> PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.ApplyImpulse(2, Vec3.v3(0.0, -1.0, 0.0)) :: Nil);
        let hit = PhysicsWorld3d.step(w);
        Assert.assertTrue(Vector.length(PhysicsWorld3d.collisionEvents(w, hit)#started) == 1);
        Assert.assertTrue(Vector.length(PhysicsWorld3d.collisionEvents(hit, PhysicsWorld3d.step(hit))#stopped) == 1);
        Assert.assertTrue(Float64.abs(bodyOf(2, hit)#linearVelocity#y / bodyOf(2, w)#linearVelocity#y + 0.7) < 0.001)

    @Test
    def testSuspendedMassReaction(): Unit \ Assert =
        let check = n -> {
            let w = worldWith({solverSubsteps = n | PhysicsWorld3d.settings()})
                |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, 2.0, 0.0), Collider3d.sphere(0.1)))
                |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(zero(), Collider3d.sphere(0.1)) |> RigidBody3d.withMass(2.0))
                |> PhysicsWorld3d.insertJoint(9, Joint3d.rope(1, 2, 2.0)) |> PhysicsWorld3d.step;
            let longer = PhysicsWorld3d.setJointLength(9, 3.0, w);
            match (PhysicsWorld3d.jointReactionOf(9, w), PhysicsWorld3d.jointReactionOf(9, longer), PhysicsWorld3d.jointReactionOf(9, PhysicsWorld3d.step(longer))) {
                case (Some(taut), None, Some(slack)) => Float64.abs(taut#meanForce - 19.6) < 1.0e-6 and Float64.abs(taut#peak - 19.6) < 1.0e-6 and slack#peak == 0.0
                case _ => false
            }
        };
        Assert.assertTrue(check(1) and check(4) and check(8))

    @Test
    def testQueryRotatedBoxAndSphere(): Unit \ Assert =
        let z = Vec3.v3(0.0, 0.0, 1.0);
        let q = Quat.fromAxisAngle(z, Num.pi() / 2.0);
        let w = emptyWorld()
            |> PhysicsWorld3d.insert(8, RigidBody3d.fixed(Vec3.v3(0.0, 0.0, 5.0), Collider3d.box(2.0, 0.1, 0.5)) |> RigidBody3d.withRotation(q))
            |> PhysicsWorld3d.insert(3, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 2.0), Collider3d.sphere(0.25)));
        let ray = Ray3d.ray3d(Vec3.v3(0.0, 1.0, 0.0), z);
        Assert.assertTrue(match PhysicsWorld3d.raycast(ray, 10.0, w) {
            case Some(h) => h#id == 3 and h#hit#distance == 1.75
            case None => false
        });
        Assert.assertTrue(match PhysicsWorld3d.raycast(ray, 1.0, w) { case None => true case _ => false });
        Assert.assertTrue(Vector.toList(PhysicsWorld3d.overlapSphere(Vec3.v3(0.0, 1.0, 5.0), 0.25, w)) == 8 :: Nil)

    def motorSpace(j: Joint3d.Joint3d): PhysicsWorld3d.PhysicsWorld3d =
        worldWith({gravity = zero() | PhysicsWorld3d.settings()})
        |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(zero(), Collider3d.sphere(0.1)))
        |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(1.0, 0.0, 0.0), Collider3d.sphere(0.25)) |> RigidBody3d.withMass(1.0))
        |> PhysicsWorld3d.insertJoint(3, j)

    /// 重心間隔 1 m の固定部品。直線と回転の両方に衝撃を加えても、アンカーと向きが保たれる。
    @Test
    def testFixedMountResistsImpulse(): Unit \ Assert =
        let mount = Joint3d.fixed(1, 2) |> Joint3d.withAnchors({a = Vec3.v3(1.0, 0.0, 0.0), b = zero()});
        let w = motorSpace(mount)
            |> PhysicsWorld3d.updateBodies(List#{
                PhysicsWorld3d.BodyUpdate.ApplyImpulse(2, Vec3.v3(2.0, 1.0, 0.0)),
                PhysicsWorld3d.BodyUpdate.ApplyAngularImpulse(2, Vec3.v3(0.0, 0.0, 0.1))})
            |> advance(60);
        let body = bodyOf(2, w);
        Assert.assertTrue(Vec3.length(Vec3.sub(body#position, Vec3.v3(1.0, 0.0, 0.0))) < 0.001 and
            Float64.abs(body#rotation#w) > 0.99999 and Vec3.length(body#angularVelocity) < 0.001)

    /// 1 kg のスライダーを逆転させ、駆動を切ると惰性で動く。最初の 1 刻みの速度は -2 N × dt / 1 kg。
    @Test
    def testMotorReverseAndCoast(): Unit \ Assert =
        let rail = Joint3d.slider(1, 2, {axis = Vec3.v3(1.0, 0.0, 0.0), lower = 0.5, upper = 1.5, speed = 1.0, maxEffort = 0.0});
        let w = motorSpace(rail) |> PhysicsWorld3d.setMotorSpeed(3, -1.0)
            |> PhysicsWorld3d.setMotorMaxEffort(3, 2.0) |> PhysicsWorld3d.step;
        let coast = w |> PhysicsWorld3d.setMotorMaxEffort(3, 0.0) |> PhysicsWorld3d.step;
        Assert.assertTrue(Float64.abs(bodyOf(2, w)#linearVelocity#x + 2.0 * dt()) < 1.0e-8 and
            Float64.abs(bodyOf(2, coast)#linearVelocity#x + 2.0 * dt()) < 1.0e-8)

    /// 不正な指令、固定・ロープへの指令、解除後の指令で接続や設定を変えない。
    @Test
    def testMotorRejectsInvalidCommands(): Unit \ Assert =
        let door = Joint3d.hinge(1, 2, {axis = Vec3.v3(0.0, 0.0, 1.0), lower = -1.0, upper = 1.0, speed = 1.0, maxEffort = 5.0});
        let w = motorSpace(door) |> PhysicsWorld3d.insertJoint(1, Joint3d.fixed(1, 2))
            |> PhysicsWorld3d.insertJoint(2, Joint3d.rope(1, 2, 2.0));
        let after = w |> PhysicsWorld3d.setMotorMaxEffort(1, 5.0) |> PhysicsWorld3d.setMotorSpeed(2, -1.0)
            |> PhysicsWorld3d.setMotorSpeed(3, Float64.nan()) |> PhysicsWorld3d.setMotorMaxEffort(3, -1.0);
        let detached = after |> PhysicsWorld3d.removeJoint(3)
            |> PhysicsWorld3d.setMotorSpeed(3, 2.0) |> PhysicsWorld3d.setMotorMaxEffort(3, 5.0);
        Assert.assertEq(expected = (PhysicsWorld3d.stateHash(w), true),
            (PhysicsWorld3d.stateHash(after), Option.isEmpty(PhysicsWorld3d.jointOf(3, detached))))

    /// 反力は距離系だけを id 順に返す。未計測を区別し、一括解除した後も残った軸力を読める。
    @Test
    def testJointReactionsAndBatchRemoval(): Unit \ Assert =
        let initial = motorSpace(Joint3d.distance(1, 2, 1.0))
            |> PhysicsWorld3d.insertJoint(4, Joint3d.rope(1, 2, 2.0))
            |> PhysicsWorld3d.insertJoint(1, Joint3d.rope(1, 2, 1.5));
        let w = PhysicsWorld3d.step(initial);
        let after = PhysicsWorld3d.removeJoints(List#{4, 1, 7, 1}, w);
        let before = PhysicsWorld3d.jointReactions(initial);
        let remaining = PhysicsWorld3d.jointReactions(after);
        Assert.assertEq(expected = (Vector#{1, 3, 4}, true, Vector#{3}, Some(0.0)),
            (Vector.map(e -> e#id, before), Option.isEmpty(Vector.get(0, before)#reaction),
             Vector.map(e -> e#id, remaining), Option.map(r -> r#peak, Vector.get(0, remaining)#reaction)))

    /// ヒンジの上限まで開いて反転する。トルクを変更しても支点と下限が保たれる。
    @Test
    def testHingeDoorMotorAndStop(): Unit \ Assert =
        let j = Joint3d.hinge(1, 2, {axis = Vec3.v3(0.0, 0.0, 1.0), lower = -0.6, upper = 0.6, speed = 1.0, maxEffort = 20.0})
                |> Joint3d.withAnchors({a = zero(), b = Vec3.v3(-1.0, 0.0, 0.0)});
        let start = motorSpace(j);
        let endWorld = advance(120, start);
        let p = bodyOf(2, endWorld)#position;
        let reverse = endWorld |> PhysicsWorld3d.setMotorSpeed(3, -1.0) |> PhysicsWorld3d.setMotorMaxEffort(3, 10.0);
        Assert.assertTrue(Float64.abs(p#x - Num.cos(0.6)) < 0.01 and Float64.abs(p#y - Num.sin(0.6)) < 0.01 and
            Float64.abs(bodyOf(2, advance(120, reverse))#position#y + Num.sin(0.6)) < 0.01)

    @Test
    def testSliderMotorForceAndRestore(): Unit \ Assert =
        let cfg = {axis = Vec3.v3(2.0, 0.0, 0.0), lower = 0.5, upper = 1.5, speed = 4.0, maxEffort = 2.0};
        let w = motorSpace(Joint3d.slider(1, 2, cfg))
            |> PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.SetVelocity(2, Vec3.v3(0.0, 4.0, 0.0), Vec3.v3(3.0, 2.0, 1.0)) :: Nil)
            |> PhysicsWorld3d.step;
        let b = bodyOf(2, w);
        Assert.assertTrue(Float64.abs(b#linearVelocity#x - 2.0 * dt()) < 1.0e-8);
        Assert.assertTrue(Vec3.length(b#angularVelocity) < 1.0e-8 and Float64.abs(b#position#y) < 1.0e-8);
        let both = w |> PhysicsWorld3d.insertJoint(4, Joint3d.rope(1, 2, 3.0));
        match PhysicsWorld3d.fromBytes(PhysicsWorld3d.toBytes(both)) {
            case Err(_) => Assert.assertTrue(false)
            case Ok(restored) =>
                Assert.assertEq(expected = PhysicsWorld3d.stateHash(both), PhysicsWorld3d.stateHash(restored));
                let endWorld = advance(120, restored);
                Assert.assertTrue(Float64.abs(bodyOf(2, endWorld)#position#x - 1.5) < 0.0001);
                Assert.assertTrue(PhysicsWorld3d.stateHash(endWorld) == PhysicsWorld3d.stateHash(advance(120, both)))
        }

    @Test
    def testMaterialMassJointSnapshot(): Unit \ Assert =
        let body = RigidBody3d.dynamic(zero(), Collider3d.sphere(0.2))
            |> RigidBody3d.withMass(2.0)
            |> RigidBody3d.withMaterial({friction = 0.4, restitution = 0.25});
        let w = emptyWorld() |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, 2.0, 0.0), Collider3d.sphere(0.2)))
            |> PhysicsWorld3d.insert(2, body) |> PhysicsWorld3d.insertJoint(3, Joint3d.distance(1, 2, 2.0)) |> PhysicsWorld3d.step;
        match PhysicsWorld3d.fromBytes(PhysicsWorld3d.toBytes(w)) {
            case Err(_) => Assert.assertTrue(false)
            case Ok(restored) =>
                Assert.assertTrue(match PhysicsWorld3d.jointReactionOf(3, restored) { case None => true case _ => false });
                Assert.assertEq(expected = PhysicsWorld3d.stateHash(advance(5, w)), PhysicsWorld3d.stateHash(advance(5, restored)))
        }

    @Test
    def testLongDoorStopsWithoutRadialSlip(): Unit \ Assert =
        let j = Joint3d.hinge(1, 2, {axis = Vec3.v3(0.0, 0.0, 1.0), lower = -1.15, upper = 1.15, speed = 0.0, maxEffort = 0.0})
                |> Joint3d.withAnchors({a = zero(), b = Vec3.v3(-3.1, 0.0, 0.0)});
        let w = motorSpace(j) |> PhysicsWorld3d.updateBodies(
            PhysicsWorld3d.BodyUpdate.SetPose(2, Vec3.v3(3.1, 0.0, 0.0), Quat.identity()) ::
            PhysicsWorld3d.BodyUpdate.SetVelocity(2, Vec3.v3(0.0, 3.8, 0.0), zero()) :: Nil);
        let last = List.foldLeft((prev, _) -> {
            let next = PhysicsWorld3d.step(prev);
            let p = bodyOf(2, next)#position;
            Assert.assertTrue(Float64.abs(Vec3.length(p) - 3.1) < 0.001 and Num.atan2(p#y, p#x) < 1.151);
            next
        }, w, List.range(0, 120));
        Assert.assertTrue(bodyOf(2, last)#position#y > 2.8)

    @Test
    def testHeavyChainUnderGravity(): Unit \ Assert =
        let chain = reverse -> List.foldLeft((w, i) -> {
            let p = Vec3.v3(0.0, -1.0 * Int32.toFloat64(i), 0.0);
            let sphere = Collider3d.sphere(0.1);
            if (i == 0) PhysicsWorld3d.insert(i, RigidBody3d.fixed(p, sphere), w)
            else w |> PhysicsWorld3d.insert(i, RigidBody3d.dynamic(p, sphere) |> RigidBody3d.withMass(if (i == 100) 100.0 else 1.0))
                   |> PhysicsWorld3d.insertJoint(if (reverse) 101 - i else i, Joint3d.distance(i - 1, i, 1.0))
        }, emptyWorld(), List.range(0, 101));
        let w = advance(30, chain(false));
        let rev = advance(30, chain(true));
        Assert.assertTrue(Float64.abs(yOf(100, w) + 100.0) < 1.0e-6);
        Assert.assertTrue(yOf(100, w) == yOf(100, rev));
        Assert.assertTrue(match PhysicsWorld3d.jointReactionOf(1, w) {
            case Some(r) => Float64.abs(r#meanForce - 199.0 * 9.8) < 0.001
            case None => false
        })

    @Test
    def testSlackBridgeDoesNotExplode(): Unit \ Assert =
        let bridge = List.foldLeft((w, i) -> {
            let p = Vec3.v3(Int32.toFloat64(i) * 8.0 / 12.0, 0.0, 0.0);
            let shape = Collider3d.sphere(0.1);
            let b = if (i == 0 or i == 12) RigidBody3d.fixed(p, shape) else RigidBody3d.dynamic(p, shape);
            let next = PhysicsWorld3d.insert(i, b, w);
            if (i == 0) next else PhysicsWorld3d.insertJoint(i, Joint3d.distance(i - 1, i, 0.71), next)
        }, emptyWorld(), List.range(0, 13));
        let after = advance(2, bridge);
        List.forEach(i -> {
            let b = bodyOf(i, after);
            let len = Vec3.length(Vec3.sub(b#position, bodyOf(i - 1, after)#position));
            Assert.assertTrue(Float64.abs(len - 0.71) < 0.0035 and Vec3.length(b#linearVelocity) < 2.0)
        }, List.range(1, 13))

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

    /// 遠くに別の動体を置いて通常の sweep にしても、左右と床に同時に触れる箱の軌道は同じ。
    @Test
    def testSingleDynamicContactOrder(): Unit \ Assert =
        let wall = x -> RigidBody3d.fixed(Vec3.v3(x, 0.5, 0.0), Collider3d.box(0.25, 0.5, 0.5));
        let one = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(2, wall(0.74))
            |> PhysicsWorld3d.insert(3, RigidBody3d.dynamic(Vec3.v3(0.0, 0.49, 0.0), Collider3d.box(0.5, 0.5, 0.5)))
            |> PhysicsWorld3d.insert(4, wall(-0.74));
        let two = PhysicsWorld3d.insert(5, RigidBody3d.dynamic(Vec3.v3(50.0, 5.0, 0.0), Collider3d.sphere(0.2)), one);
        let path = w -> List.range(1, 12) |> List.map(n -> { let p = bodyOf(3, advance(n, w))#position; (p#x, p#y, p#z) });
        Assert.assertEq({ expected = path(two) }, path(one))

    /// 同じ id の更新は順に適用し、固定体への速度と存在しない id は無視する。
    @Test
    def testBodyUpdateOrder(): Unit \ Assert =
        let w = withFloor(emptyWorld()) |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.zero(), Collider3d.sphere(0.2)));
        let v = Vec3.v3(1.0, 2.0, 3.0);
        let next = PhysicsWorld3d.updateBodies(List#{
            PhysicsWorld3d.BodyUpdate.SetPose(2, v, Quat.identity()),
            PhysicsWorld3d.BodyUpdate.Translate(List#{1, 2, 99}, v),
            PhysicsWorld3d.BodyUpdate.SetVelocity(1, v, v),
            PhysicsWorld3d.BodyUpdate.SetVelocity(2, v, v)
        }, w);
        let b = PhysicsWorld3d.bodyOf(2, next) |> Option.getWithDefault(bodyOf(2, w));
        let (p, _) = PhysicsWorld3d.interpolatedPoseOf(2, 0.0, next) |> Option.getWithDefault((Vec3.zero(), Quat.identity()));
        Assert.assertEq(expected = (2.0, 4.0, 3.0, 2.0, 0.0, 1.5, 0.0),
            (p#x, b#position#y, b#linearVelocity#z, b#angularVelocity#y, bodyOf(1, next)#linearVelocity#x, yOf(1, next), yOf(2, w)))

    /// 眠った箱の下から床を動かすと箱が落ちる。
    @Test
    def testTranslateSupportWakesBox(): Unit \ Assert =
        let w = advance(240, withFloor(emptyWorld()) |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 0.3, 0.0), Collider3d.box(0.25, 0.2, 0.25))));
        let moved = PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.Translate(List#{1}, Vec3.v3(0.0, -3.0, 0.0))}, w);
        Assert.assertTrue(bodyOf(10, w)#isSleeping and yOf(10, advance(30, moved)) < 0.0)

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

    // ── 質量とジョイント ──

    /// 体積 0.5 m³、密度 2 の箱と 3 kg の球をつなぐ。合計の運動量は 4 kg·m/s。
    @Test
    def testDistanceJointSharesMomentumByMass(): Unit \ Assert =
        let box = RigidBody3d.dynamic(zero(), Collider3d.box(0.5, 0.5, 0.25)) |> RigidBody3d.withDensity(2.0);
        let ball = RigidBody3d.dynamic(Vec3.v3(0.0, 0.0, 2.0), Collider3d.sphere(0.2)) |> RigidBody3d.withMass(3.0);
        let w = emptyWorld() |> PhysicsWorld3d.insert(2, ball) |> PhysicsWorld3d.insert(1, box)
            |> PhysicsWorld3d.insertJoint(1, Joint3d.distance(1, 2, 2.0))
            |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.SetVelocity(1, Vec3.v3(0.0, 0.0, 4.0), zero())})
            |> PhysicsWorld3d.step;
        Assert.assertTrue(Float64.abs(bodyOf(1, w)#linearVelocity#z - 1.0) < 1.0e-9 and Float64.abs(bodyOf(2, w)#linearVelocity#z - 1.0) < 1.0e-9)

    /// 半径 0.5、質量 2 の球の慣性は 0.2。上端の水平速度を 0 にすると、中心は 2.5 m/s、回転は 5 rad/s。
    @Test
    def testLocalAnchorUsesWorldRotationAndInertia(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 0.0, 1.0), Num.pi() / 2.0);
        let ball = RigidBody3d.dynamic(Vec3.v3(2.0, 0.0, 0.0), Collider3d.sphere(0.5))
            |> RigidBody3d.withMass(2.0) |> RigidBody3d.withRotation(q);
        let joint = Joint3d.distance(1, 2, 2.0) |> Joint3d.withAnchors({ a = zero(), b = Vec3.v3(0.5, 0.0, 0.0) });
        let b = worldWith({ gravity = zero(), solverSubsteps = 1 | PhysicsWorld3d.settings() })
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, 0.5, 0.0), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insert(2, ball) |> PhysicsWorld3d.insertJoint(10, joint)
            |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.SetVelocity(2, Vec3.v3(3.5, 0.0, 0.0), zero())})
            |> PhysicsWorld3d.step |> bodyOf(2);
        Assert.assertTrue(Float64.abs(b#linearVelocity#x - 2.5) < 1.0e-8 and Float64.abs(b#angularVelocity#z - 5.0) < 1.0e-8)

    /// 重力 10、質量 2、バネ定数 100 で静止時は自然長 1 から mg/k = 0.2 m 伸びる。
    @Test
    def testDampedSpringReachesStaticExtension(): Unit \ Assert =
        let w = worldWith({ gravity = Vec3.v3(0.0, -10.0, 0.0) | PhysicsWorld3d.settings() })
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(zero(), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, -1.0, 0.0), Collider3d.sphere(0.2)) |> RigidBody3d.withMass(2.0))
            |> PhysicsWorld3d.insertJoint(1, Joint3d.spring(1, 2, { restLength = 1.0, stiffness = 100.0, damping = 20.0 }));
        Assert.assertTrue(Float64.abs(yOf(2, advance(180, w)) + 1.2) < 0.001)

    /// たるんだロープでは自由落下し、長さ 2 m で止まり、支点へ向かう運動は妨げない。
    @Test
    def testRopeOnlyLimitsExtension(): Unit \ Assert =
        let w = emptyWorld()
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(zero(), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, -1.0, 0.0), Collider3d.sphere(0.2)))
            |> PhysicsWorld3d.insertJoint(1, Joint3d.rope(1, 2, 2.0));
        let taut = advance(60, w);
        let up = taut |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.SetVelocity(2, Vec3.v3(0.0, 2.0, 0.0), zero())})
                      |> PhysicsWorld3d.step;
        Assert.assertTrue(Float64.abs(yOf(2, advance(10, w)) + 1.0 + discreteDrop(10)) < 1.0e-9 and
            Float64.abs(yOf(2, taut) + 2.0) < 0.001 and yOf(2, up) > -1.98)

    /// 眠った球をつないで引き上げ、支点を動かしてから解除すると床に戻る。
    @Test
    def testJointWakesSleepingBodyAndReleasesIt(): Unit \ Assert =
        let rest = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, 0.2, 0.0), Collider3d.sphere(0.2)))
            |> PhysicsWorld3d.insert(3, RigidBody3d.fixed(Vec3.v3(0.0, 2.0, 0.0), Collider3d.sphere(0.1)))
            |> advance(120);
        let lifted = rest |> PhysicsWorld3d.insertJoint(4, Joint3d.distance(3, 2, 1.0)) |> advance(60)
            |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.Translate(List#{3}, Vec3.v3(0.0, 1.0, 0.0))})
            |> advance(60);
        let dropped = lifted |> PhysicsWorld3d.removeJoint(4) |> advance(120);
        Assert.assertTrue(bodyOf(2, rest)#isSleeping and Float64.abs(yOf(2, lifted) - 2.0) < 0.001 and Float64.abs(yOf(2, dropped) - 0.2) < 0.01)

    /// 床に押し付けるバネがあっても半径 0.2 の球は床を通過しない。
    @Test
    def testSpringAndFloorSolveTogether(): Unit \ Assert =
        let w = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.sphere(0.2)) |> RigidBody3d.withMass(1.0))
            |> PhysicsWorld3d.insert(3, RigidBody3d.fixed(Vec3.v3(0.0, 2.0, 0.0), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insertJoint(1, Joint3d.spring(3, 2, { restLength = 2.0, stiffness = 50.0, damping = 5.0 }));
        Assert.assertTrue(Float64.abs(yOf(2, advance(180, w)) - 0.2) < 0.01)

    /// 同じ id の更新で不正な指定をしても元の拘束を維持し、剛体の置換時は解除する。
    @Test
    def testInvalidJointDoesNotReplaceExistingJoint(): Unit \ Assert =
        let ball = RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.sphere(0.2));
        let w = withFloor(emptyWorld()) |> PhysicsWorld3d.insert(2, ball)
            |> PhysicsWorld3d.insertJoint(5, Joint3d.rope(1, 2, 3.0))
            |> PhysicsWorld3d.insertJoint(5, Joint3d.distance(1, 2, 2.0))
            |> PhysicsWorld3d.insertJoint(5, Joint3d.distance(2, 2, 1.0))
            |> PhysicsWorld3d.insertJoint(5, Joint3d.rope(1, 9, 1.0))
            |> PhysicsWorld3d.insertJoint(5, Joint3d.spring(1, 2, { restLength = 1.0, stiffness = -1.0, damping = 1.0 }));
        let length = world -> PhysicsWorld3d.jointOf(5, world) |> Option.map(j -> j#length);
        Assert.assertEq(expected = (Some(2.0), None), (length(w), length(PhysicsWorld3d.insert(2, ball, w))))

    /// 3 種類の拘束と質量を保存する。登録順を変えても復元しても 1 秒後に一致する。
    @Test
    def testJointSnapshotAndInsertionOrder(): Unit \ Assert =
        let w = emptyWorld()
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(zero(), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(1.0, 0.0, 0.0), Collider3d.sphere(0.2)) |> RigidBody3d.withMass(2.0))
            |> PhysicsWorld3d.insert(3, RigidBody3d.dynamic(Vec3.v3(2.0, 0.0, 0.0), Collider3d.sphere(0.2)));
        let rod = Joint3d.distance(1, 2, 1.0);
        let spring = Joint3d.spring(2, 3, { restLength = 1.0, stiffness = 50.0, damping = 1.0 })
            |> Joint3d.withAnchors({ a = Vec3.v3(0.0, 0.0, 0.1), b = zero() });
        let rope = Joint3d.rope(1, 3, 2.0);
        let a = w |> PhysicsWorld3d.insertJoint(1, rod) |> PhysicsWorld3d.insertJoint(3, rope) |> PhysicsWorld3d.insertJoint(2, spring) |> advance(20);
        let b = w |> PhysicsWorld3d.insertJoint(2, spring) |> PhysicsWorld3d.insertJoint(1, rod) |> PhysicsWorld3d.insertJoint(3, rope) |> advance(20);
        let restored = match PhysicsWorld3d.fromBytes(PhysicsWorld3d.toBytes(a)) {
            case Ok(world) => world
            case Err(msg) => bug!(msg)
        };
        let hash = world -> PhysicsWorld3d.stateHash(advance(60, world));
        let expectedHash = hash(a);
        Assert.assertEq(expected = (expectedHash, expectedHash), (hash(b), hash(restored)))

    /// 遠くにあるロープの有無で、同じ床に積んだ箱の接触計算が変わらない。
    @Test
    def testDistantRopeDoesNotChangeStack(): Unit \ Assert =
        let box = Collider3d.box(0.5, 0.5, 0.5);
        let w = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, 0.5, 0.0), box))
            |> PhysicsWorld3d.insert(3, RigidBody3d.dynamic(Vec3.v3(0.1, 1.5, 0.0), box))
            |> PhysicsWorld3d.insert(4, RigidBody3d.dynamic(Vec3.v3(10.0, 2.0, 0.0), Collider3d.sphere(0.2)));
        let linked = PhysicsWorld3d.insertJoint(5, Joint3d.rope(1, 4, 15.0), w);
        let position = world -> {
            let p = bodyOf(3, advance(10, world))#position;
            (p#x, p#y, p#z)
        };
        Assert.assertEq(expected = position(w), position(linked))

    /// 同じ半径で 1 kg と 3 kg の球が反発係数 0 で正面衝突すると両方 1 m/s になる。
    @Test
    def testCollisionUsesIndividualMasses(): Unit \ Assert =
        let sphere = Collider3d.sphere(0.5);
        let w = worldWith({ gravity = zero() | PhysicsWorld3d.settings() })
            |> PhysicsWorld3d.insert(1, RigidBody3d.dynamic(zero(), sphere) |> RigidBody3d.withMass(1.0))
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(1.0, 0.0, 0.0), sphere) |> RigidBody3d.withMass(3.0))
            |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.SetVelocity(1, Vec3.v3(4.0, 0.0, 0.0), zero())})
            |> advance(10);
        Assert.assertTrue(Float64.abs(bodyOf(1, w)#linearVelocity#x - 1.0) < 0.001 and Float64.abs(bodyOf(2, w)#linearVelocity#x - 1.0) < 0.001)

    /// 支点を含めて 4 体をつなぎ、先端を奥に打ち出しても 5 秒後に各リンクの長さは 1 m ± 1 cm。
    @Test
    def testDistanceChainHoldsAfterTransverseKick(): Unit \ Assert =
        let ball = y -> RigidBody3d.dynamic(Vec3.v3(0.0, y, 0.0), Collider3d.sphere(0.2));
        let w = emptyWorld()
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(zero(), Collider3d.sphere(0.1)))
            |> PhysicsWorld3d.insert(2, ball(-1.0)) |> PhysicsWorld3d.insert(3, ball(-2.0)) |> PhysicsWorld3d.insert(4, ball(-3.0))
            |> PhysicsWorld3d.insertJoint(1, Joint3d.distance(1, 2, 1.0))
            |> PhysicsWorld3d.insertJoint(2, Joint3d.distance(2, 3, 1.0))
            |> PhysicsWorld3d.insertJoint(3, Joint3d.distance(3, 4, 1.0))
            |> PhysicsWorld3d.updateBodies(List#{PhysicsWorld3d.BodyUpdate.SetVelocity(4, Vec3.v3(1.0, 0.0, 2.0), zero())})
            |> advance(300);
        let pos = id -> bodyOf(id, w)#position;
        let near = (a, b) -> Float64.abs(Vec3.length(Vec3.sub(pos(a), pos(b))) - 1.0) < 0.01;
        Assert.assertTrue(near(1, 2) and near(2, 3) and near(3, 4))

    /// 質量未指定の World は従来の形式を使い、ジョイントがある場合は途中で切れた追加データを拒否する。
    @Test
    def testJointSnapshotRejectsIncompleteExtension(): Unit \ Assert =
        let w = withFloor(emptyWorld())
            |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.sphere(0.2)));
        let original = PhysicsWorld3d.toBytes(w);
        let full = PhysicsWorld3d.insertJoint(1, Joint3d.distance(1, 2, 1.5), w) |> PhysicsWorld3d.toBytes;
        let cut = Vector.take(Vector.length(full) - 1, full);
        Assert.assertEq(expected = (1i8, 2i8, true), (Vector.get(7, original), Vector.get(7, full), Result.isErr(PhysicsWorld3d.fromBytes(cut))))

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
