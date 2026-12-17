mod TestOcclusion {
    use Plugin.Occlusion
    use fge::{Color, Mat4, Mesh3d, Mesh3dShapes, Scene3d, Vec3}

    def prop(x: Float64, size: Float64): Scene3d.Instance3d =
        let mesh = Mesh3dShapes.box(Vec3.v3(size, size, size), Color.rgb(1.0, 1.0, 1.0)) |> Mesh3d.fromPolygons;
        Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, -2.0)))

    def update(objects: List[Occlusion.Object], dt: Float64, s: Occlusion.State): Occlusion.State =
        Occlusion.step(objects, Nil, Vec3.zero(), 0.0, 0.0, 4.0, dt, s)

    def opacity(objects: List[Occlusion.Object], s: Occlusion.State): List[Float64] =
        Occlusion.instances(objects, s) |> List.map(i -> Scene3d.instanceFieldsOf(i)#ditherOpacity)

    @Test
    def testOnlyPersistentBlockerFadesAndRecovers(): Unit \ Assert =
        let objects = Occlusion.auto(prop(0.0, 1.0)) :: Occlusion.auto(prop(2.0, 1.0)) :: Nil;
        let brief = update(objects, 0.04, Occlusion.initial());
        let held = update(objects, 0.4, brief);
        let moved = Occlusion.auto(prop(2.0, 1.0)) :: Occlusion.auto(prop(2.0, 1.0)) :: Nil;
        let back = update(moved, 0.4, held);
        Assert.assertEq(expected = (1.0 :: 1.0 :: Nil, 0.2 :: 1.0 :: Nil, 1.0 :: 1.0 :: Nil),
            (opacity(objects, brief), opacity(objects, held), opacity(moved, back)))

    @Test
    def testKeepOpaqueTriggersOutlineAndDecorDisappears(): Unit \ Assert =
        let objects = Occlusion.keepOpaque(prop(0.0, 1.0)) :: Occlusion.auto(prop(0.0, 0.4)) :: Nil;
        let s = update(objects, 0.4, Occlusion.initial());
        Assert.assertEq(expected = (1.0 :: 0.0 :: Nil, 1.0), (opacity(objects, s), s#outline))

    @Test
    def testTerrainPullIsLimitedAndReturnsToRest(): Unit \ Assert =
        let wall = Occlusion.withMode(Occlusion.Mode.Terrain, prop(0.0, 1.0)) :: Nil;
        let s = update(wall, 0.5, Occlusion.initial());
        let rest = update(Nil, 1.0, s);
        Assert.assertEq(expected = (true, 0.0), (s#pull > 0.0 and s#pull <= 0.36, rest#pull))
}
