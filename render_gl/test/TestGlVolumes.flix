mod Render3d.TestGlVolumes {
    use Render3d.FakeGl.{cmdOf, dest, freshRecorded, freshState, paintTo, passDest, plainTriangle, recordingGl, sceneOf, timesCalled}

    def copies(target: Scene3dRenderer.Dest, volumes: List[Scene3d.RayVolume]): Int32 \ IO =
        let log = freshRecorded();
        let triangle = Scene3d.meshInstance(plainTriangle(), Mat4.identity());
        let scene = { rayVolumes = volumes, volumeDivisor = 3 | sceneOf(triangle :: Nil) };
        paintTo(recordingGl(log), freshState(), target, cmdOf(scene) :: Nil);
        timesCalled("blitFramebuffer", log)

    /// WGSL 専用のボリュームを含む場合も、窓とオフスクリーンの深度コピー回数は通常のシーンと同じ。
    @Test
    def testWgslVolumesDoNotCopyDepthOnGl(): Unit \ {Assert, IO} =
        let volume: Scene3d.RayVolume = {
            language = Scene3d.RayLanguage.Wgsl, name = "fog", steps = 8, parameters = Vector#{}, seed = 0,
            source = "fn sampleVolume(p:vec3f,t:f32,e:f32,ds:f32)->vec4f{return vec4f(0.);}",
            world = Mat4.identity(), low = Vec3.zero(), high = Vec3.v3(1.0,1.0,1.0), time = 0.0,
            density = 1.0, emission = 1.0, tint = Color.rgb(1.0,1.0,1.0)
        };
        let targets = dest() :: passDest() :: Nil;
        Assert.assertEq(expected = List.map(t -> copies(t,Nil), targets), List.map(t -> copies(t,volume :: Nil), targets))
}
