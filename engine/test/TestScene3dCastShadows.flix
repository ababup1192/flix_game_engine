// TestScene3dCastShadows — 置いた物ごとに影の地図へ描くかを決める Scene3d.withInstanceCastShadows の欄と、StaticBatch でつながない決まり。
mod TestScene3dCastShadows {
    def tri(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def plain(): Scene3d.Instance3d = Scene3d.meshInstance(tri(), Mat4.identity())

    def castsOf(i: Scene3d.Instance3d): Bool = Scene3d.instanceFieldsOf(i)#castShadows

    /// 既定は影を落とす。
    @Test
    def testDefaultCastsShadows(): Unit \ Assert = Assert.assertTrue(castsOf(plain()))

    /// 偽にして真に戻せる（後に呼んだ方が勝つ）。
    @Test
    def testLastCallWins(): Unit \ Assert =
        Assert.assertEq(expected = (false, true),
                        (castsOf(plain() |> Scene3d.withInstanceCastShadows(false)), castsOf(plain() |> Scene3d.withInstanceCastShadows(false) |> Scene3d.withInstanceCastShadows(true))))

    /// 影を落とさない物は StaticBatch でつながない（影の束から外す決まりを物ごとに守るため）。
    @Test
    def testQuietInstanceIsNotCombinable(): Unit \ Assert =
        Assert.assertEq(expected = (true, false), (Scene3d.StaticBatch.isCombinable(plain()), Scene3d.StaticBatch.isCombinable(plain() |> Scene3d.withInstanceCastShadows(false))))

    /// 偽にしても形・位置・色・材質・透かしの欄は変わらない。
    @Test
    def testOnlyTheFlagChanges(): Unit \ Assert =
        let a = Scene3d.instanceFieldsOf(plain());
        let b = Scene3d.instanceFieldsOf(plain() |> Scene3d.withInstanceCastShadows(false));
        Assert.assertEq(expected = (true, true, true), (a#ditherOpacity == b#ditherOpacity, a#name == b#name, Option.isEmpty(b#material)))
}
