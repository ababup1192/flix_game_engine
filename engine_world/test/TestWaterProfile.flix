mod TestWaterProfile {
    def atlas(): FlowAtlas.Atlas =
        {name="river",origin=Vec2.v2(-4.0,-6.0),size=Vec2.v2(8.0,12.0),columns=256,rows=384,tiles=4}

    @Test
    def testDynamicSources(): Unit \ Assert =
        let s = {center=Vec2.v2(1.0,-2.0),radius=0.41,strength=0.07};
        Assert.assertEq(expected=Ok(Vector#{1.0,-2.0,0.41,0.07}),FlowAtlas.inputs(s :: Nil));
        Assert.assertTrue(Result.isErr(FlowAtlas.inputs({radius=0.0 | s} :: Nil)));
        Assert.assertTrue(Result.isErr(FlowAtlas.inputs(List.map(_ -> s,List.range(0,16)))))

    @Test
    def testQuality(): Unit \ Assert =
        let p = Water3d.profile();
        let a = {columns=0 | atlas()};
        let s = Water3d.riverSettings(p,"test");
        Assert.assertTrue(Water3d.Surface.planar(p));
        Assert.assertTrue(Result.isErr(Water3d.Surface.material(p,a,s)));
        Assert.assertTrue(Result.isOk(Water3d.Surface.material({quality=Water3d.Quality.Low | p},a,s)));
        Assert.assertFalse(Water3d.Surface.submerged({style=Water3d.Style.Lava | p}));
        Assert.assertFalse(Water3d.Surface.planar({quality=Water3d.Quality.Medium | p}))

    @Test
    def testWaterlineIsRelativeToSurface(): Unit \ Assert =
        let cam = Camera3d.camera(Vec3.zero(),0.0,0.0,1.0);
        let view = {camera=cam,level=0.0,size=Vec2.v2(480.0,300.0),time=3.0,waves=Scene3d.waves(1.0,0.0)};
        let at = Water3d.Underwater.boundary(view);
        Assert.assertEq(expected=9,Vector.length(at));
        Assert.assertEq(expected=0.5,Vector.get(4,at));
        Assert.assertEq(expected=at,Water3d.Underwater.boundary({level=2.0,camera={eye=Vec3.v3(0.0,2.0,0.0) | cam} | view}))
}
