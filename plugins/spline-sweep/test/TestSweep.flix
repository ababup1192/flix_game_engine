mod TestSweep {
    use fge::{Color, Mesh3d, Vec3}
    use Plugin.Sweep

    def triangles(faces: List[Mesh3d.Polygon]): Int32 =
        List.count(p -> List.length(p#points) == 3, faces)

    def outward(p: Mesh3d.Polygon): Bool = match p#points {
        case a :: b :: c :: _ =>
            let n = Vec3.cross(Vec3.sub(b,a), Vec3.sub(c,a));
            Vec3.dot(n, Vec3.sub(a, Vec3.v3(0.0,1.0,0.0))) > 0.0
        case _ => false
    }

    @Test
    def testTube(): Unit \ Assert =
        let path = (Vec3.zero(), 0.0) :: (Vec3.v3(0.0, 1.0, 0.0), 0.3) :: (Vec3.v3(0.1, 2.0, 0.1), 0.0) :: Nil;
        let faces = Sweep.tube(path, 3, 8, Color.rgb(1.0, 1.0, 1.0));
        Assert.assertEq(expected = 48, List.length(faces));
        Assert.assertEq(expected = 16, triangles(faces));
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
