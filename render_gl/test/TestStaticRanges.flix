mod Render3d.TestStaticRanges {
    def view(z: Float64): Frustum.Frustum =
        Camera3d.frustum({ eye = Vec3.v3(0.0, 0.0, z), yaw = 0.0, pitch = 0.0, fovY = Num.pi() / 2.0,
                           near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }, 1.0)

    def block(i: Int32, z: Float64): Render3d.StaticRanges.Block =
        { start = i, box = { min = Vec3.v3(-0.1, 0.0, z), max = Vec3.v3(0.1, 1.0, z + 0.5) } }

    /// 離れた可視区間は順序を保ち、隣り合う区間だけつなぐ。末尾は端数。
    @Test
    def testConsecutiveAndPartial(): Unit \ Assert =
        let bs = block(0, -5.0) :: block(6, 5.0) :: block(12, 6.0) :: block(18, -8.0) :: block(24, 7.0) :: Nil;
        let rows = { first = 4, blocks = bs, count = 27 } :: Nil;
        Assert.assertEq(expected = (4, (6, 12) :: (24, 3) :: Nil) :: Nil, Render3d.StaticRanges.selectionOf(view(0.0), rows));
        Assert.assertEq(expected = (4, Nil) :: Nil, Render3d.StaticRanges.selectionOf(view(10.0), rows));
        Assert.assertEq(expected = Nil, Render3d.StaticRanges.selectionOf(view(-20.0), rows))

    /// 負の倍率で前後が反転した 2 区間。実際の頂点から作った箱で判定し、near 面に掛かる三角形は残す。
    @Test
    def testTransformedIndices(): Unit \ Assert =
        let tri = (z: Float64) -> { points = Vec3.v3(0.0, 0.0, z) :: Vec3.v3(1.0, 0.0, z) :: Vec3.v3(0.0, 1.0, z) :: Nil,
                                    color = { r = 1.0, g = 1.0, b = 1.0 } };
        let mesh = Mesh3d.fromPolygons(List.repeat(2048, tri(4.0)) ::: (tri(-1.0) :: Nil));
        let inst = Scene3d.meshInstance(mesh, Mat4.scale(Vec3.v3(1.0, 1.0, -1.0)));
        let draw = { fields = Scene3d.instanceFieldsOf(inst), pose = None, poseRow = 0, culled = false };
        let rows = Render3d.StaticRanges.rowOf(17, draw) |> Option.toList;
        Assert.assertEq(expected = (17, (6144, 3) :: Nil) :: Nil, Render3d.StaticRanges.selectionOf(view(0.0), rows))
}
