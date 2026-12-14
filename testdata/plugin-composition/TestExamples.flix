// ゲーム側の接続例は配色と時間を呼び手から受け取り、既存の配置を残す。
mod TestExamples {
    use Plugin.Daylight
    use Plugin.ProfileMesh
    use Plugin.Population
    use fge::{Camera3d, Color, Mesh3d, Mesh3dShapes, MultiMesh3d, Scene3d, Vec3}

    @Test
    def testPartsSharePlacementAndTime(): Unit \ Assert =
        let c = Color.rgb8(105, 203, 255);
        let mesh = Mesh3d.fromPolygons(ProfileMesh.revolve((0.0, 0.0) :: (0.6, 0.4) :: Nil, 6, c));
        let part = {mesh = mesh, material = Scene3d.solidMaterial(c), color = (_: Int32) -> c};
        let draw = PopulationExample.parts(part :: {material = Scene3d.emissiveMaterial(c, 1.5) | part} :: Nil,
            { count = 2, place = _ -> Population.at(Vec3.v3(1.0, 0.0, 0.0)),
              motion = Population.Motion.Drift(Vec3.v3(2.0, 0.0, 0.0)), bob = None });
        let scene = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let xs = List.map(m -> Vector.get(3, MultiMesh3d.fieldsOf(m)#transforms), draw({time = 3.0 | scene})#multiMeshes);
        Assert.assertEq(expected = 7.0 :: 7.0 :: Nil, xs)

    @Test
    def testLayerOrderAndTime(): Unit \ Assert =
        let red = Color.rgb8(240, 41, 20);
        let blue = Color.rgb8(8, 24, 70);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 0.3, 0.1), red));
        let light = DaylightExample.build(Daylight.Time.Day, red, blue);
        let move = PopulationExample.build(mesh, Scene3d.emissiveMaterial(red, 1.0), 9,
            _ -> Vec3.zero(), _ -> blue, Population.Motion.Drift(Vec3.v3(3.0, 0.0, 0.0)));
        let base = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let early = move(light(base));
        let late = light(move({time = 2.0 | base}));
        let positions = (s: Scene3d.Scene3dCmd) -> List.map(m -> Vector.get(3, MultiMesh3d.fieldsOf(m)#transforms), s#multiMeshes);
        Assert.assertEq(expected = (0.0 :: Nil, 6.0 :: Nil, 6.0 :: 6.0 :: Nil),
            (positions(early), positions(late), positions(move(late))));
        Assert.assertEq(expected = (blue#b, blue#b), (early#environment#ambient#b, late#environment#ambient#b))
}
