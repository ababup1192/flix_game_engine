// ゲーム側の接続例は配色と時間を呼び手から受け取り、既存の配置を残す。
mod TestExamples {
    use Plugin.Daylight
    use Plugin.ProfileMesh
    use Plugin.Population
    use fge::{Camera3d, Color, Mesh3d, Mesh3dShapes, MultiMesh3d, Scene3d, Vec2, Vec3, Water3d}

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

    @Test
    def testWaterKeepsLightAndPopulationInEitherOrder(): Unit \ Assert =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        let sky = DaylightExample.build(Daylight.Time.Day, white, white);
        let boats = PopulationExample.build(mesh, Scene3d.solidMaterial(white), 4,
            _ -> Vec3.zero(), _ -> white, Population.Motion.Drift(Vec3.zero()));
        let water = WaterSurfaceExample.layer(Vec3.zero(), Vec2.v2(10.0, 10.0), Water3d.defaults());
        let scene = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let counts = (s: Scene3d.Scene3dCmd) -> (List.length(s#instances), List.length(s#textures),
            List.map(MultiMesh3d.countOf, s#multiMeshes), Option.nonEmpty(s#directionalLight));
        let expected = (1, 1, 4 :: Nil, true);
        Assert.assertEq(expected = (expected, expected), (counts(sky(boats(water(scene)))), counts(water(boats(sky(scene))))))

    @Test
    def testLoopKeepsItemsOnTheRouteAcrossWrap(): Unit \ Assert =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        let part = {mesh = mesh, material = Scene3d.solidMaterial(white), color = (_: Int32) -> white};
        let draw = PopulationExample.parts(part :: Nil, {
            count = 2, place = i -> {phase = Int32.toFloat64(i) / 2.0 | Population.at(Vec3.zero())},
            motion = Population.Motion.Loop(Vec3.v3(10.0, 0.0, 0.0), 1.0), bob = None});
        let scene = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let xs = t -> match draw({time = t | scene})#multiMeshes {
            case items :: Nil =>
                let rows = MultiMesh3d.fieldsOf(items)#transforms;
                (Vector.get(3, rows), Vector.get(15, rows))
            case _ => bug!("expected one batch")
        };
        Assert.assertEq(expected = ((0.0, 5.0), (5.0, 0.0), (0.0, 5.0)), (xs(0.0), xs(0.5), xs(1.0)))
}
