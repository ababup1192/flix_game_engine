mod TestPreloadScenes {
    def scene(): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        Scene3d.scene(camera, Vec2.v2(320.0, 180.0))

    @Test
    def testEmptyAndDefault(): Unit \ Assert =
        let empty: App.Preload3d[Int32] = App.Preload.fromScenes("none", None, Nil);
        let full: App.Preload3d[Int32] = App.Preload.fromScenes("one", None, scene() :: scene() :: Nil);
        Assert.assertEq(expected = (0, 1, 0, "one"), (List.length(empty#scenes(0)), List.length(full#scenes(0)), List.length(full#variants(0)), full#key(5)))

    @Test
    def testSharedGroupAndDifferentMeshes(): Unit \ Assert =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.zero() :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let item = Scene3d.meshInstance(mesh, Mat4.identity());
        let g = Scene3d.staticGroup("shed", ("gate", item) :: Nil);
        let a = { groups = g :: Nil, instances = item :: Nil | scene() };
        let b = { groups = g :: Nil, multiMeshes = MultiMesh3d.build(mesh, 8, _ -> Mat4.identity()) :: Nil | scene() };
        let p: App.Preload3d[Int32] = App.Preload.fromScenes("two", None, a :: b :: Nil);
        Assert.assertEq(expected = (1, 1, 3), (List.length(p#scenes(0)), List.length(p#groups(0)), List.length(p#instances(0))))

    @Test
    def testHdrWithoutDepthPreservesReflectionMode(): Unit \ Assert =
        let stack = PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withExposure(1.0);
        let names = s -> {
            let p: App.Preload3d[Int32] = App.Preload.fromScenes("hdr", Some(s), scene() :: Nil);
            List.map(App.Internal.AutoPreload.variantKeyOf, p#scenes(0))
        };
        Assert.assertEq(expected = "color+hdr" :: Nil, names(stack));
        Assert.assertEq(expected = "color+hdr+nossr" :: Nil, names(PostStack.withQuality(PostStack.Quality.Low, stack)))

    @Test
    def testPostStackAddsDepthAndAoOnce(): Unit \ Assert =
        let stack = PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(PostStack.ambientOcclusion()));
        let p: App.Preload3d[Int32] = App.Preload.fromScenes("ao", Some(stack), scene() :: scene() :: Nil);
        let names = List.map(App.Internal.AutoPreload.variantKeyOf, p#scenes(0));
        Assert.assertTrue(List.memberOf("depth", names));
        Assert.assertEq(expected = (2, "+ao" :: Nil), (List.length(names), List.map(Scene3d.Backend.preloadVariantKey, p#variants(0))))
}
