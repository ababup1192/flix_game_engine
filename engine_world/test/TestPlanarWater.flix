mod TestPlanarWater {
    @Test
    def testMirrorPreservesWaterline(): Unit \ Assert =
        let cam = {roll=0.14,lensShift=Vec2.v2(0.02,0.06) | Camera3d.camera(Vec3.v3(0.5,2.0,0.0),0.1,0.24,1.2)};
        let mirror = Water3d.Planar.mirror(0.5,cam);
        let size = Vec2.v2(960.0,600.0);
        let at = Vec3.v3(1.5,0.5,5.0);
        match (Camera3d.worldToScreen(cam,size,at),Camera3d.worldToScreen(mirror,size,at)) {
            case (Some(a),Some(b)) =>
                Assert.assertTrue(Float64.abs(a#x-b#x) < 0.00001);
                Assert.assertTrue(Float64.abs(a#y+b#y-size#y) < 0.00001)
            case _ => Assert.assertTrue(false)
        }

    @Test
    def testPassOrder(): Unit \ Assert =
        let scene = Scene3d.scene(Camera3d.camera(Vec3.v3(0.0,1.0,0.0),0.0,0.3,1.0),Vec2.v2(960.0,600.0));
        let plan = Water3d.Planar.passes(0.0,scene,scene);
        List.forEach(pass -> {
            let desc = Map.getWithDefault(pass#name,RenderTarget.defaultDescriptor(),plan#targets);
            Assert.assertEq(expected=RenderTarget.Format.Rgba16Float,desc#format)
        },plan#passes);
        Assert.assertEq(expected=List#{"water3d_mirror","water3d_mirror_depth","water3d_through","water3d_depth"},List.map(p -> p#name,plan#passes))

    @Test
    def testPortAndDepth(): Unit \ Assert =
        let scene = Scene3d.scene(Camera3d.camera(Vec3.v3(0.0,0.0,0.0),0.0,0.0,1.0),Vec2.v2(960.0,600.0));
        let m = Water3d.Planar.material(Water3d.defaults()) |> Water3d.Planar.withView(0.0,scene);
        let line = Vector.range(0,9) |> Vector.map(i -> Int32.toFloat64(i)/8.0);
        let f = Scene3d.materialFieldsOf(Water3d.Planar.withPort(line,m));
        Assert.assertEq(expected=Some(0.5),Map.get("wlens4",f#params));
        Assert.assertEq(expected=Some(1.0),Map.get("wportOn",f#params));
        Assert.assertEq(expected=Some(scene#camera#far),Map.get("wfar",f#params));
        let unchanged = Scene3d.materialFieldsOf(Water3d.Planar.withPort(Vector#{0.1},m));
        Assert.assertTrue(not Map.memberOf("wportOn",unchanged#params))

    @Test
    def testMirrorAndGridFitMaterialSlots(): Unit \ Assert =
        let flow = {vx=ShaderDoc.Field.Const(0.0),vz=ShaderDoc.Field.Const(0.0),turbulence=ShaderDoc.Field.Const(0.0)};
        let g = {name="water",origin=Vec2.v2(-4.0,-3.0),size=Vec2.v2(8.0,12.0),width=1.0/3.0};
        let m = Water3d.Planar.materialWithGrid(Water3d.defaults(),flow#vx,flow#vz,flow,Some(g));
        let reads = Scene3d.Backend.materialTexReadsOf(Scene3d.materialFieldsOf(m));
        Assert.assertTrue(List.length(reads) <= Scene3d.Backend.maxMaterialTextures());
        Assert.assertTrue(List.memberOf(("water3d_mirror_depth",ShaderDoc.FilterMode.Nearest),reads));
        Assert.assertEq(expected=Some(("water",ShaderDoc.FilterMode.Linear)),List.head(reads))

    @Test
    def testRiverOpticsOnlyUsesOneReflection(): Unit \ Assert =
        let zero = ShaderDoc.Field.Const(0.0);
        let flow = {vx=zero,vz=zero,turbulence=zero};
        let g = {name="water",origin=Vec2.v2(-5.0,-6.0),size=Vec2.v2(10.0,22.0),width=0.25};
        let water = Water3d.Planar.materialWithRiverOptics(Water3d.defaults(),zero,zero,flow,g);
        let fields = Scene3d.materialFieldsOf(water);
        Assert.assertTrue(Option.isEmpty(fields#metallicRoughnessShade));
        Assert.assertTrue(not Option.isEmpty(fields#emission));
        Assert.assertTrue(List.length(Scene3d.Backend.materialTexReadsOf(fields)) <= Scene3d.Backend.maxMaterialTextures())
}
