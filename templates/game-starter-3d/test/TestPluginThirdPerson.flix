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
}
