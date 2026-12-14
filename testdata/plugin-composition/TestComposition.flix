// 併用検査専用。どちらのPluginにも同梱せず、単独導入時に相手を要求しない。
mod TestComposition {
    use Plugin.Daylight
    use Plugin.Population
    use fge::{Camera3d, Color, Mat4, Mesh3d, Mesh3dShapes, MultiMesh3d, Scene3d, Vec3}

    @Test
    def testOrdersAndRemoval(): Unit \ Assert =
        let white = Color.rgb8(255, 255, 255);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        let old = MultiMesh3d.build(mesh, 3, _ -> Mat4.identity());
        let sample = Population.animate({mesh = mesh, material = Scene3d.emissiveMaterial(white, 1.0),
            count = 7, color = _ -> white, place = _ -> Population.at(Vec3.zero()),
            motion = Population.Motion.Drift(Vec3.v3(1.0, 0.0, 0.0)), bob = None});
        let light = Daylight.lighting(Daylight.preset(Daylight.Time.Day));
        let add = (s: Scene3d.Scene3dCmd) -> {multiMeshes = sample(s#time) :: s#multiMeshes | s};
        let empty = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let fog = Some({color = white, near = 2.0, far = 7.0});
        let sun = {shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(Vec3.v3(0.0, -1.0, 0.0))};
        let level = Scene3d.staticGroup("level", ("wall", Scene3d.meshInstance(mesh, Mat4.identity())) :: Nil);
        let base = {groups = level :: Nil, multiMeshes = old :: Nil, time = 2.0, directionalLight = Some(sun),
            environment = {fog = fog, background = Some(white) | empty#environment} | empty};
        let check = (s: Scene3d.Scene3dCmd, counts) ->
            List.map(MultiMesh3d.countOf, s#multiMeshes) == counts and List.length(s#groups) == 1 and
            Option.nonEmpty(Option.flatMap(l -> l#shadow, s#directionalLight)) and
            s#time == 2.0 and Option.map(f -> (f#near, f#far), s#environment#fog) == Some((2.0, 7.0)) and
            Option.map(c -> c#r, s#environment#background) == Some(1.0) and Option.isEmpty(s#sky);
        let both = 7 :: 3 :: Nil;
        Assert.assertTrue(check(light(add(base)), both) and check(add(light(base)), both) and
            check(add(base), both) and check(light(base), 3 :: Nil) and check(base, 3 :: Nil))
}
