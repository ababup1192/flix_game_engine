mod Render3d.WebGpuRenderer.Preloader.TestPreloadReuse {

    def scene(): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        Scene3d.scene(camera, { x = 64.0, y = 64.0 })

    @Test
    def testColorFormatsOfOneVariant(): Unit \ Assert =
        let sdr = scene();
        let fields = { depth = "depth", depthRange = 100.0, ambientOcclusion = None, show = None, reflections = true };
        let hdr = { screenInputs = Some(Scene3d.screenInputsForTarget(fields, true)) | sdr };
        let low = { reflections = false | fields };
        let lowHdr = { screenInputs = Some(Scene3d.screenInputsForTarget(low, true)) | sdr };
        let lowSdr = { screenInputs = Some(Scene3d.screenInputs(low)) | sdr };
        let depth = { output = Scene3d.Output.Depth({ near = 1.0, range = 100.0 }) | sdr };
        let variant = Scene3d.preloadVariantOf(sdr);
        let formats = scenes -> Render3d.WebGpuRenderer.Preloader.targetFormats(scenes, variant);
        let high = RenderTarget.Format.Rgba16Float :: Nil;
        let normal = RenderTarget.Format.Rgba8Unorm :: Nil;
        let both = (false, RenderTarget.Format.Rgba16Float :: normal) :: Nil;
        Assert.assertEq(expected = both, formats(hdr :: sdr :: hdr :: Nil));
        Assert.assertEq(expected = both, formats(sdr :: hdr :: sdr :: Nil));
        Assert.assertEq(expected = (false, high) :: Nil, formats(hdr :: depth :: Nil));
        Assert.assertEq(expected = (true, normal) :: Nil, formats(lowSdr :: depth :: Nil));
        Assert.assertEq(expected = (false, high) :: (true, normal) :: Nil, formats(lowSdr :: hdr :: lowSdr :: Nil));
        Assert.assertEq(expected = (false, normal) :: (true, high) :: Nil, formats(lowHdr :: sdr :: Nil));
        Assert.assertEq(expected = (false, high) :: (true, high) :: Nil, formats(hdr :: lowHdr :: Nil));
        Assert.assertEq(expected = (false, normal) :: Nil, formats(Nil));
        Assert.assertEq(expected = (false, normal) :: Nil,
            Render3d.WebGpuRenderer.Preloader.targetFormats(hdr :: Nil, { psx = not variant#psx | variant }))

    /// 済んだ組を通常のコマでは触るだけにし、再確認で外れた組を次のコマで作り直す。
    @Test
    def testSettledGroupsRefreshAndRecover(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let pairs = Vector#{(Scene3d.staticGroup("yard", Nil), scene())};
        let cell = Array#{62i64} @ Global;
        let missing = (_, _) -> checked_ecast(None);
        let (p, settled, meshes, kept) = Render3d.Preload.stepGroups(pairs, Set#{0}, Vector#{cell}, 63i64, missing);
        Assert.assertEq(expected = (1, 1, 63i64), (p#done, p#total, Array.get(0, Vector.get(0, kept))));
        Assert.assertEq(expected = true, Set.isEmpty(meshes));
        let (refresh, pending, _, empty) = Render3d.Preload.stepGroups(pairs, settled, kept, 64i64, missing);
        Assert.assertEq(expected = (0, 1, 64i64, 0), (refresh#done, refresh#total, Array.get(0, cell), Vector.length(empty)));
        let replacement = Array#{65i64} @ Global;
        let (again, _, _, cells) = Render3d.Preload.stepGroups(pairs, pending, empty, 65i64, (_, _) -> checked_ecast(Some(Vector#{replacement})));
        Assert.assertEq(expected = (1, 1, 65i64), (again#done, again#total, Array.get(0, Vector.get(0, cells))))
    }
}
