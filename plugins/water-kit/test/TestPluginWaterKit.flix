mod TestPluginWaterKit {
    use Plugin.WaterKit
    use fge::{Camera3d, Scene3d, Texture3d, Vec2, Vec3, Water3d}

    def assets(): WaterKit.Assets =
        let img = match Texture3d.fromArgb(32,8,Vector.map(_ -> -1,Vector.range(0,256))) {
            case Ok(v) => v
            case Err(e) => bug!(e)
        };
        {config={columns=1,rows=1 | WaterKit.defaults()},channel=img,spectrum=img,step="step",resolve="resolve"}

    @Test
    def testFallbackHasNoExtraPassesOrGrid(): Unit \ Assert =
        let p = {quality=Water3d.Quality.Low | Water3d.profile()};
        let layer = match WaterKit.build(assets(),p) {
            case Ok(l) => l
            case Err(e) => bug!(e)
        };
        let scene = Scene3d.scene(Camera3d.camera(Vec3.zero(),0.0,0.0,1.0),Vec2.v2(64.0,36.0));
        let result = WaterKit.frame(layer,scene);
        Assert.assertTrue(List.isEmpty(result#plan#passes));
        Assert.assertTrue(List.isEmpty(result#frame#textures));
        Assert.assertEq(expected=1,List.length(result#frame#instances));
        Assert.assertTrue(Result.isErr(WaterKit.withSources(Nil,layer)))

    @Test
    def testChangingSourcesPreservesName(): Unit \ Assert =
        let layer = match WaterKit.build(assets(),Water3d.profile()) {
            case Ok(l) => l
            case Err(e) => bug!(e)
        };
        let source = {center=Vec2.zero(),radius=0.4,strength=0.7};
        let next = WaterKit.withSources(source :: Nil,layer);
        Assert.assertEq(expected=Ok(layer#atlas#name),Result.map(l -> Texture3d.name(l#tex),next));
        Assert.assertTrue(Result.isErr(WaterKit.withSources(source :: Nil,{config={wakeSlots=0 | layer#config} | layer})))
}
