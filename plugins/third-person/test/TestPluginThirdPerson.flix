mod TestPluginThirdPerson {
    use Plugin.{ThirdPerson, FollowCamera}
    use fge::{CharacterBody3d, CollisionShape3d, CollisionWorld3d, Num, Vec3}

    def world(): CollisionWorld3d.CollisionWorld3d =
        CollisionWorld3d.build(2.0, CollisionShape3d.box3d(Vec3.v3(0.0, -0.5, 0.0), Vec3.v3(4.0, 0.5, 4.0)) :: Nil)

    def stateAt(y: Float64): ThirdPerson.State = ThirdPerson.stateAt(Vec3.v3(0.0, y, 0.0), 0.0)
    def jump(): ThirdPerson.Input = { forward = 0.0, strafe = 0.0, yaw = 0.0, jump = true }

    @Test
    def testJumpAtSpawnAndNoDoubleJump(): Unit \ Assert =
        let step = s -> ThirdPerson.step(world(), ThirdPerson.settings(), jump(), 0.05, s);
        let first = step(stateAt(0.0));
        let second = step(first);
        let idle = { jump = false | jump() };
        let last = List.range(0, 20) |> List.foldLeft((s, _) -> ThirdPerson.step(world(), ThirdPerson.settings(), idle, 0.05, s), second);
        let uninterrupted = ThirdPerson.step(world(), ThirdPerson.settings(), idle, 0.05, first);
        Assert.assertEq(expected = uninterrupted#body#feet#y, second#body#feet#y);
        Assert.assertEq(expected = (true, true, true), (first#jumping, first#body#feet#y > 0.0, CharacterBody3d.isOnFloor(last#body)))

    @Test
    def testFallIsNotJump(): Unit \ Assert =
        let s = ThirdPerson.step(world(), ThirdPerson.settings(), jump(), 0.05, stateAt(2.0));
        Assert.assertEq(expected = (false, true), (s#jumping, s#body#feet#y > 1.9 and s#body#feet#y < 2.0))

    @Test
    def testDiagonalIsCappedAndCameraRelative(): Unit \ Assert =
        let input = { jump = false, forward = 1.0, strafe = 1.0, yaw = Num.pi() / 2.0 };
        let s = ThirdPerson.step(world(), ThirdPerson.settings(), input, 0.05, stateAt(0.0));
        Assert.assertEq(expected = (true, true, true), (s#body#feet#x > 0.0, s#body#feet#z < 0.0, Float64.abs(s#groundDistance - 0.2) < 0.00001))

    @Test
    def testShortCameraDoesNotBackUpThroughWall(): Unit \ Assert =
        let wall = CollisionShape3d.box3d(Vec3.v3(0.0, 0.0, -0.25), Vec3.v3(1.0, 1.0, 0.05));
        let camera = FollowCamera.follow(wall :: Nil, Vec3.v3(0.0, 0.0, 0.0), 0.0, 0.0, 0.2, 0.9);
        Assert.assertEq(expected = true, camera#eye#z > -0.2)

    def unfilteredSight(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64): Float64 =
        let axis = Vec3.v3(0.0 - Num.sin(yaw) * Num.cos(pitch), Num.sin(pitch), 0.0 - Num.cos(yaw) * Num.cos(pitch));
        let hit = (d: Float64) -> {
            let p = Vec3.add(target, Vec3.mul(axis, d));
            List.exists(b -> CollisionShape3d.sphereDepth(b, p, 0.16) > 0.0, boxes)
        };
        let count = Float64.tryToInt32(Float64.ceil(distance / 0.12)) |> Option.getWithDefault(1);
        let at = (i: Int32) -> Float64.min(distance, Int32.toFloat64(i) * 0.12);
        match List.find(i -> hit(at(i)), List.range(1, count + 1)) {
            case None => distance
            case Some(i) =>
                let (safe, _) = List.range(0, 7) |> List.foldLeft((bounds, _) -> {
                    let (lo, hi) = bounds;
                    let mid = (lo + hi) * 0.5;
                    if (hit(mid)) (lo, mid) else (mid, hi)
                }, (at(i - 1), at(i)));
                safe
        }

    /// 回転した板の端、球がかすめる柱、短いアーム、遮蔽物のない向きで全箱判定と同じ距離になる。
    @Test
    def testSightDistanceMatchesAllBoxes(): Unit \ Assert =
        let target = Vec3.v3(0.0, 1.0, 0.0);
        let wall = CollisionShape3d.box3d(Vec3.v3(1.1, 1.0, -2.0), Vec3.v3(0.02, 0.6, 1.5));
        let tilted = { ax = Vec3.v3(0.6, 0.0, -0.8), az = Vec3.v3(0.8, 0.0, 0.6) | wall };
        let post = CollisionShape3d.box3d(Vec3.v3(0.259, 1.0, -1.0), Vec3.v3(0.1, 0.5, 0.1));
        let far = CollisionShape3d.box3d(Vec3.v3(50.0, 1.0, 80.0), Vec3.v3(5.0, 5.0, 5.0));
        let tip = CollisionShape3d.box3d(Vec3.v3(0.0, 1.0, -0.23), Vec3.v3(0.1, 0.1, 0.01));
        let same = (boxes, yaw, pitch, d) ->
            unfilteredSight(boxes, target, yaw, pitch, d) == FollowCamera.sightDistance(boxes, target, yaw, pitch, d);
        Assert.assertTrue(same(tip :: Nil, 0.0, 0.0, 0.08) and
            same(far :: tilted :: Nil, 0.0, 0.0, 4.0) and
            same(far :: tilted :: post :: Nil, 0.0, 0.0, 4.0) and
            List.forAll(i -> same(far :: post :: tilted :: Nil, Int32.toFloat64(i) * 0.1, 0.15, 4.0), List.range(-32, 33)))
}
