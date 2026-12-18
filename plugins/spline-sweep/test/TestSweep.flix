mod TestSweep {
    use fge::{Color, Mesh3d, Vec3}
    use Plugin.Sweep

    def outward(p: Mesh3d.Polygon): Bool =
        let vertices = List.toVector(p#points);
        let a = Vector.get(0,vertices);
        let b = Vector.get(1,vertices);
        let c = Vector.get(2,vertices);
        let n = Vec3.cross(Vec3.sub(b,a), Vec3.sub(c,a));
        Vec3.dot(n, Vec3.sub(a, Vec3.v3(0.0,1.0,0.0))) > 0.0

    @Test
    def testCurvePassesThroughMiddleKnotAtHalfLength(): Unit \ Assert =
        let path = (Vec3.v3(-4.0,0.0,0.0),0.1) :: (Vec3.v3(0.0,2.0,0.0),0.2) :: (Vec3.v3(4.0,0.0,0.0),0.1) :: Nil;
        Assert.assertEq(expected=Some(true), Option.map(r ->
            Vec3.length(Vec3.sub(r#at(0.5)#position, Vec3.v3(0.0,2.0,0.0))) < 0.000001, Sweep.route(path,8)))

    @Test
    def testRouteSkipsZeroLengthSegmentsAndClamps(): Unit \ Assert =
        let a = (Vec3.zero(), 0.2);
        let b = (Vec3.v3(0.0,0.0,4.0), 0.2);
        let route = Sweep.route(a :: a :: b :: Nil,1);
        Assert.assertEq(expected=Some((4.0,0.0,4.0,1.0)), Option.map(r ->
            (r#length,r#at(-1.0)#position#z,r#at(2.0)#position#z,r#at(0.5)#direction#z), route))

    @Test
    def testRouteRejectsEmptyOrStationaryPaths(): Unit \ Assert =
        let a = (Vec3.zero(), 0.2);
        Assert.assertEq(expected=(true,true,true), (Option.isEmpty(Sweep.route(Nil,4)),
            Option.isEmpty(Sweep.route(a :: a :: Nil,4)), Option.isEmpty(Sweep.route(a :: a :: Nil,0))))

    @Test
    def testTube(): Unit \ Assert =
        let path = (Vec3.zero(), 0.0) :: (Vec3.v3(0.0, 1.0, 0.0), 0.3) :: (Vec3.v3(0.1, 2.0, 0.1), 0.0) :: Nil;
        let faces = Sweep.tube(path, 3, 8, Color.rgb(1.0, 1.0, 1.0));
        Assert.assertEq(expected = 48, List.length(faces));
        Assert.assertTrue(List.forAll(p -> List.length(p#points) == 3, List.take(8,faces)));
        Assert.assertTrue(List.forAll(p -> List.length(p#points) == 4, List.take(32,List.drop(8,faces))));
        Assert.assertTrue(List.forAll(p -> List.length(p#points) == 3, List.drop(40,faces)));
        Assert.assertTrue(List.forAll(outward, faces))

    @Test
    def testEmptyTube(): Unit \ Assert =
        let c = Color.rgb(0.1, 0.1, 0.1);
        Assert.assertTrue(List.isEmpty(Sweep.tube(Nil, 3, 12, c)));
        Assert.assertTrue(List.isEmpty(Sweep.tube((Vec3.zero(), 0.1) :: (Vec3.zero(), 0.1) :: Nil, 1, 12, c)))

    @Test
    def testOnTriangle(): Unit \ Assert =
        let p = Sweep.onTriangle(Vec3.zero(), Vec3.v3(4.0,0.0,0.0), Vec3.v3(0.0,2.0,0.0), 0.25, 0.5);
        Assert.assertEq(expected = (1.0,1.0,0.0), (p#x,p#y,p#z))
    @Test
    def testPatch(): Unit \ Assert =
        let a = Vec3.zero() :: Vec3.v3(1.0,0.0,0.0) :: Nil;
        let b = Vec3.v3(0.0,1.0,0.0) :: Vec3.v3(1.0,1.0,0.0) :: Nil;
        Assert.assertEq(expected = 9,List.length(Sweep.patch(a :: b :: Nil,1,Color.rgb(1.0,1.0,1.0))))

    @Test
    def testWeights(): Unit \ Assert =
        let a = Vec3.zero();
        let b = Vec3.v3(0.0,2.0,0.0);
        let skin = Sweep.axialSkin(Vec3.v3(0.0,1.5,0.0) :: Nil,a,b,3);
        Assert.assertEq(expected = Some(Vector#{1,2,0,0}),Option.map(s -> s#joints,skin));
        Assert.assertEq(expected = Some(Vector#{0.5,0.5,0.0,0.0}),Option.map(s -> s#weights,skin))
}
