mod Render3d.Internal.GridLod.TestMeshGridLod {
    use Render3d.Internal.GridLod.indicesOf

    def grid(tint: Color, z: Float64): Mesh3d.Mesh3d =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let p = Vec3.v3;
        let a = p(0.0, 0.0, 0.0);
        let b = p(1.0, 0.0, 0.0);
        let c = p(2.0, 0.0, 0.0);
        let d = p(3.0, 0.0, 0.0);
        let e = p(0.0, 1.0, 0.0);
        let f = p(1.0, 1.0, 0.0);
        let g = p(2.0, 1.0, 0.0);
        let h = p(3.0, 1.0, 0.0);
        let i = p(0.0, 2.0, 0.0);
        let j = p(1.0, 2.0, 0.0);
        let k = p(2.0, 2.0, 0.0);
        let l = p(3.0, 2.0, z);
        Mesh3d.fromPolygons(
            { color = white, points = a :: e :: f :: b :: Nil } ::
            { color = white, points = b :: f :: g :: c :: Nil } ::
            { color = white, points = c :: g :: h :: d :: Nil } ::
            { color = white, points = e :: i :: j :: f :: Nil } ::
            { color = tint, points = f :: j :: k :: g :: Nil } ::
            { color = white, points = g :: k :: l :: h :: Nil } :: Nil)

    @Test
    def testFanKeepsEveryBoundaryEdgeInOrder(): Unit \ Assert =
        let mesh = grid(Color.rgb(1.0, 1.0, 1.0), 0.0);
        Assert.assertEq(expected =
            16 :: 0 :: 1 :: 16 :: 12 :: 13 ::
            16 :: 13 :: 14 :: 16 :: 17 :: 18 :: 16 :: 21 :: 22 ::
            16 :: 22 :: 23 :: 16 :: 10 :: 11 ::
            16 :: 11 :: 8 :: 16 :: 7 :: 4 :: 16 :: 3 :: 0 :: Nil, indicesOf(mesh))

    @Test
    def testNoLodAcrossColorSeam(): Unit \ Assert =
        Assert.assertEq(expected = Nil, indicesOf(grid(Color.rgb(0.5, 1.0, 1.0), 0.0)))

    @Test
    def testNoLodForWarpedSurface(): Unit \ Assert =
        Assert.assertEq(expected = Nil, indicesOf(grid(Color.rgb(1.0, 1.0, 1.0), 0.5)))

    @Test
    def testNoLodWithUvs(): Unit \ Assert =
        let mesh = grid(Color.rgb(1.0, 1.0, 1.0), 0.0);
        Assert.assertEq(expected = Nil, indicesOf(Mesh3d.withBoxUvs(1.0, mesh)))
}
