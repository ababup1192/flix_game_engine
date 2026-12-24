mod TestPluginAimPick {
    use Plugin.AimPick
    use fge::{CollisionShape3d, Ray3d, Vec3}

    /// 目は (0, 1.5, 0)。(x, y, z) は箱の真ん中で、half は半分の大きさ。
    def cube(x: Float64, y: Float64, z: Float64, half: Float64): CollisionShape3d.Box3d = CollisionShape3d.box3d(Vec3.v3(x, y, z), Vec3.v3(half, half, half))
    def target(id: String, box: CollisionShape3d.Box3d): AimPick.Target[String] = { id = id, box = box, reach = AimPick.within(5.0) }
    def toward(x: Float64, y: Float64, z: Float64): Ray3d.Ray3d = Ray3d.ray3d(Vec3.v3(0.0, 1.5, 0.0), Vec3.v3(x, y - 1.5, z))
    /// 2 m 先で、線の右 0.1 m（約 2.9 度）にある物。
    def beside(): List[AimPick.Target[String]] = target("right", cube(0.11, 1.5, 2.0, 0.01)) :: Nil
    /// 線の左右、約 2.6 度と約 2.9 度にある物。
    def pair(): List[AimPick.Target[String]] = target("left", cube(-0.10, 1.5, 2.0, 0.01)) :: beside()
    def ahead(): Ray3d.Ray3d = toward(0.0, 1.5, 2.0)

    @Test
    def testRayHitWinsOverNearbyTarget(): Unit \ Assert =
        Assert.assertEq(expected = Some("right"), AimPick.pick(AimPick.settings(), toward(0.11, 1.5, 2.0), Nil, pair()))
    @Test
    def testNearestOfTargetsOnTheRay(): Unit \ Assert =
        Assert.assertEq(expected = Some("near"), AimPick.pick(AimPick.settings(), ahead(), Nil, target("far", cube(0.0, 1.5, 3.0, 0.1)) :: target("near", cube(0.0, 1.5, 2.0, 0.1)) :: Nil))
    @Test
    def testMissIsPickedWithinCone(): Unit \ Assert =
        Assert.assertEq(expected = Some("right"), AimPick.pick(AimPick.settings(), ahead(), Nil, beside()))
    @Test
    def testMissOutsideConeIsNotPicked(): Unit \ Assert =
        Assert.assertEq(expected = None, AimPick.pick({ coneDeg = 2.0 | AimPick.settings() }, ahead(), Nil, beside()))
    @Test
    def testWideTargetIsMeasuredFromItsEdge(): Unit \ Assert =
        Assert.assertEq(expected = Some("wide"), AimPick.pick(AimPick.settings(), ahead(), Nil, target("wide", cube(1.1, 1.5, 3.0, 1.0)) :: Nil))
    @Test
    def testBlockerHidesTargetOnTheRay(): Unit \ Assert =
        Assert.assertEq(expected = None, AimPick.pick(AimPick.settings(), ahead(), cube(0.0, 1.5, 1.0, 0.5) :: Nil, target("behind", cube(0.0, 1.5, 2.0, 0.1)) :: Nil))
    @Test
    def testBlockerHidesTargetInCone(): Unit \ Assert =
        Assert.assertEq(expected = None, AimPick.pick(AimPick.settings(), ahead(), cube(0.55, 1.5, 1.0, 0.5) :: Nil, beside()))
    @Test
    def testAnotherTargetAlsoHides(): Unit \ Assert =
        let front = { reach = AimPick.within(0.1) | target("front", cube(0.0, 1.5, 1.0, 0.5)) };
        Assert.assertEq(expected = None, AimPick.pick(AimPick.settings(), ahead(), Nil, front :: target("behind", cube(0.0, 1.5, 2.0, 0.1)) :: Nil))
    @Test
    def testTargetTouchingBlockerIsVisible(): Unit \ Assert =
        Assert.assertEq(expected = Some("onWall"), AimPick.pick(AimPick.settings(), ahead(), cube(0.0, 1.5, 3.1, 1.0) :: Nil, target("onWall", cube(0.0, 1.5, 2.05, 0.05)) :: Nil))
    @Test
    def testFloorTargetUsesHorizontalReach(): Unit \ Assert =
        let low = { reach = { horizontal = 1.0, straight = 4.0 } | target("low", cube(0.0, 0.1, 0.9, 0.1)) };
        Assert.assertEq(expected = Some("low"), AimPick.pick(AimPick.settings(), toward(0.0, 0.1, 0.9), Nil, low :: Nil))
    @Test
    def testStraightReachLimitsHighTarget(): Unit \ Assert =
        let high = { reach = { horizontal = 1.0, straight = 1.5 } | target("high", cube(0.0, 3.5, 0.5, 0.1)) };
        Assert.assertEq(expected = None, AimPick.pick(AimPick.settings(), toward(0.0, 3.5, 0.5), Nil, high :: Nil))

    /// right に線を当てた後、2 つの間を見たまま dt 秒たった時の対象。left の方が線に近い。
    def after(dt: Float64): Option[String] =
        let looked = AimPick.step(AimPick.settings(), 0.0, toward(0.11, 1.5, 2.0), Nil, pair(), AimPick.noFocus());
        (AimPick.step(AimPick.settings(), dt, ahead(), Nil, pair(), AimPick.step(AimPick.settings(), dt, ahead(), Nil, pair(), looked)))#target
    @Test
    def testRecentTargetIsKeptForAWhile(): Unit \ Assert = Assert.assertEq(expected = Some("right"), after(0.02))
    @Test
    def testRecentTargetIsReleasedLater(): Unit \ Assert = Assert.assertEq(expected = Some("left"), after(1.0))
    @Test
    def testRayHitSwitchesAtOnce(): Unit \ Assert =
        let looked = AimPick.step(AimPick.settings(), 0.0, toward(0.11, 1.5, 2.0), Nil, pair(), AimPick.noFocus());
        Assert.assertEq(expected = Some("left"), (AimPick.step(AimPick.settings(), 0.016, toward(-0.10, 1.5, 2.0), Nil, pair(), looked))#target)
    @Test
    def testAngleOfAllowsWiderLimitThanCone(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), beside() |> List.head |> Option.flatMap(AimPick.angleOf(20.0, ahead(), Nil, beside())) |> Option.map(deg -> deg > 2.0 and deg < 4.0))
}
