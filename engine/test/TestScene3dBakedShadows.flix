// TestScene3dBakedShadows — ベイクした影（Scene3d.withBakedShadows・Scene3d.Internal.Baked）: ベイクした時と合う物だけに 2 本目の uv と目印を付けること・
// 古いベイクした物（形・world・影の地図の設定が違う）は影の地図へ落として動く物に数え、1 行ずつ知らせること・灯りの枠の表（動く物・影を落とす板・地図を読む物）・JSON の往復。

mod TestScene3dBakedShadows {

    def camera(): Camera3d.Camera3d = { eye = Vec3.v3(1.0, 4.0, -6.0), yaw = 0.0, pitch = -0.4, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    def lampAt(): Vec3.Vec3 = Vec3.v3(1.0, 2.0, 1.0)

    def lamp(): Scene3d.PointLight = { position = lampAt(), color = Color.rgb(1.0, 1.0, 1.0), intensity = 1.0, range = 6.0 }

    def material(): Scene3d.Material3d = Scene3d.texturedMaterial("tex3d:floor", ShaderDoc.FilterMode.Nearest)

    /// 2 × 2 の床（y = 0）を world に置いた、名前 name の材質つきの物。
    def floorAt(name: String, world: Mat4.Mat4): Scene3d.Instance3d =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 0.0) :: Nil,
                                         color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        Scene3d.meshInstance(mesh, world) |> Scene3d.withMaterial(material()) |> Scene3d.withName(name)

    def floor(): Scene3d.Instance3d = floorAt("floor", Mat4.identity())

    def sceneOf(instances: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd =
        { instances = instances, pointLights = lamp() :: Nil | Scene3d.scene(camera(), Vec2.v2(160.0, 90.0)) } |> Scene3d.withPointShadows(Scene3d.pointShadowMap())

    def orBug(r: Result[String, a]): a = match r {
        case Ok(x)  => x
        case Err(e) => bug!(e)
    }

    /// i をベイクした時の控えだけを持つベイクした影（灯りは lampAt の 1 本を channel 0・絵は無い）。
    def bakedOf(i: Scene3d.Instance3d): Scene3d.BakedShadows \ IO =
        let f = Scene3d.instanceFieldsOf(i);
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        let islands = orBug(Scene3d.Internal.BakedLayout.islandsOf(0.5, positions, normals, Mesh3d.indices(f#mesh)));
        let width = orBug(Scene3d.Internal.BakedLayout.blockWidthOf(islands, 1, 64));
        let (_, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, width, 1);
        { uid = "test", texelSize = 0.5, margin = 1, atlasWidth = 64, atlasHeight = 64, settings = Scene3d.Internal.Baked.settingsOf(Scene3d.pointShadowMap()),
          lights = { position = lampAt(), channel = 0 } :: Nil,
          objects = Map#{ f#name => { x = 0, y = 0, width = width, height = height, hash = Mesh3d.contentHash(f#mesh), world = Mat4.asRows(f#world), vertices = Mesh3d.vertexCount(f#mesh) } },
          images = Nil, textures = Nil, cache = IdentityCache.fresh(), frames = IdentityCache.fresh() }

    def isMarked(i: Scene3d.Instance3d): Bool = Scene3d.Internal.Baked.isBakedFields(Scene3d.instanceFieldsOf(i))

    def marks(scene: Scene3d.Scene3dCmd): List[Bool] = scene#instances |> List.map(isMarked)

    def frameOf(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): Scene3d.Internal.Baked.Frame = Scene3d.Internal.Baked.frameOf(b, scene)

    def warningKeys(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): List[String] =
        Scene3d.Internal.Baked.warningsOf(b, frameOf(b, scene), scene) |> List.map(fst)

    def slotOfLamp(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): Scene3d.Internal.Baked.Slot =
        let atlas = match Scene3d.PointShadows.atlasOf(Scene3d.pickLights(scene)) { case Some(a) => a case None => bug!("atlas が無い") };
        Vector.get(0, Scene3d.Internal.Baked.slotsOf(b, frameOf(b, scene), atlas#lights))

    // ── 合う物だけに付ける ──

    @Test
    def testMatchingObjectGetsTheMark(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        Assert.assertEq(expected = true :: Nil, marks(Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil))))

    @Test
    def testMarkedObjectReadsTheAtlasBlock(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil));
        let uvs = scene#instances |> List.head |> Option.flatMap(i -> Mesh3d.uvs2(Scene3d.instanceFieldsOf(i)#mesh)) |> Option.getWithDefault(Vector.empty());
        Assert.assertTrue(Vector.forAll(u -> u > 0.0 and u < 0.2, uvs))

    @Test
    def testSceneWithoutPointShadowsIsUnchanged(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = { pointShadows = None | sceneOf(floor() :: Nil) };
        Assert.assertEq(expected = (false :: Nil, true), (marks(Scene3d.withBakedShadows(b, scene)), Option.isEmpty(Scene3d.withBakedShadows(b, scene)#bakedShadows)))

    // ── 古いベイクした物 ──

    @Test
    def testMovedObjectFallsBackToTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let moved = floorAt("floor", Mat4.translate(Vec3.v3(0.5, 0.0, 0.0)));
        Assert.assertEq(expected = false :: Nil, marks(Scene3d.withBakedShadows(b, sceneOf(moved :: Nil))))

    @Test
    def testMovedObjectCountsAsMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let moved = floorAt("floor", Mat4.translate(Vec3.v3(0.5, 0.0, 0.0)));
        let scene = Scene3d.withBakedShadows(b, sceneOf(moved :: Nil));
        Assert.assertEq(expected = ("floor" :: Nil, true), (frameOf(b, scene)#movers |> List.map(fst), slotOfLamp(b, scene)#moving))

    @Test
    def testMovedObjectIsReportedOnceAsStale(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let moved = floorAt("floor", Mat4.translate(Vec3.v3(0.5, 0.0, 0.0)));
        Assert.assertEq(expected = "@baked-stale" :: Nil, warningKeys(b, Scene3d.withBakedShadows(b, sceneOf(moved :: Nil))))

    @Test
    def testOtherShapeWithTheSameNameFallsBackToTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let other = Scene3d.meshInstance(Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 1.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
                                                               color = Color.rgb(1.0, 1.0, 1.0) } :: Nil), Mat4.identity())
            |> Scene3d.withMaterial(material()) |> Scene3d.withName("floor");
        Assert.assertEq(expected = false :: Nil, marks(Scene3d.withBakedShadows(b, sceneOf(other :: Nil))))

    @Test
    def testOtherShadowSettingsMarkNothing(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = { pointShadows = Some({ pcfRadius = 0 | Scene3d.pointShadowMap() }) | sceneOf(floor() :: Nil) };
        Assert.assertEq(expected = false :: Nil, marks(Scene3d.withBakedShadows(b, scene)))

    @Test
    def testOtherShadowSettingsAreReportedAndReadTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = Scene3d.withBakedShadows(b, { pointShadows = Some({ pcfRadius = 0 | Scene3d.pointShadowMap() }) | sceneOf(floor() :: Nil) });
        Assert.assertEq(expected = ("@baked-settings" :: Nil, -1), (warningKeys(b, scene), slotOfLamp(b, scene)#channel))

    @Test
    def testOtherShadowStrengthStillMatches(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = { pointShadows = Some({ strength = 0.3 | Scene3d.pointShadowMap() }) | sceneOf(floor() :: Nil) };
        Assert.assertEq(expected = true :: Nil, marks(Scene3d.withBakedShadows(b, scene)))

    @Test
    def testMovedLampIsReportedAndUnbaked(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = Scene3d.withBakedShadows(b, { pointLights = { position = Vec3.v3(1.5, 2.0, 1.0) | lamp() } :: Nil | sceneOf(floor() :: Nil) });
        Assert.assertEq(expected = ("@baked-lights" :: Nil, -1), (warningKeys(b, scene), slotOfLamp(b, scene)#channel))

    // ── 灯りの枠 ──

    @Test
    def testOnlyBakedObjectsLeaveTheMapUnread(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil)));
        Assert.assertEq(expected = (0, false, false), (s#channel, s#moving, s#readsMap))

    @Test
    def testCastingBillboardInRangeIsMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let board = Scene3d.billboard("tex3d:board", Rect2.fromSize(Vec2.v2(16.0, 16.0)), Vec3.v3(1.0, 0.0, 1.5), Vec2.v2(0.5, 1.0)) |> Scene3d.withCastShadows(true);
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, { billboards = board :: Nil | sceneOf(floor() :: Nil) }));
        Assert.assertEq(expected = (true, true, "billboard:tex3d:board" :: Nil), (s#moving, s#readsMap, s#movers))

    @Test
    def testNonCastingBillboardInRangeReadsTheMapButIsNotMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let board = Scene3d.billboard("tex3d:board", Rect2.fromSize(Vec2.v2(16.0, 16.0)), Vec3.v3(1.0, 0.0, 1.5), Vec2.v2(0.5, 1.0));
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, { billboards = board :: Nil | sceneOf(floor() :: Nil) }));
        Assert.assertEq(expected = (false, true), (s#moving, s#readsMap))

    @Test
    def testUnbakedObjectOutOfRangeIsNotMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let far = floorAt("far", Mat4.translate(Vec3.v3(40.0, 0.0, 0.0)));
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: far :: Nil)));
        Assert.assertEq(expected = (false, false), (s#moving, s#readsMap))

    // ── JSON ──

    /// bakedOf の灯りの channel を −1 にした物（絵が要らない）。
    def withoutImages(b: Scene3d.BakedShadows): Scene3d.BakedShadows = { lights = { position = lampAt(), channel = -1 } :: Nil | b }

    @Test
    def testJsonRoundTripKeepsTheTable(): Unit \ Assert + IO =
        let b = { images = "a_0.png" :: Nil | withoutImages(bakedOf(floor())) };
        let text = Scene3d.Internal.Baked.toJson(b);
        Assert.assertEq(expected = Ok(text), Scene3d.Internal.Baked.parse(text, Nil) |> Result.map(Scene3d.Internal.Baked.toJson))

    @Test
    def testJsonOfAnotherVersionIsNotRead(): Unit \ Assert + IO =
        let text = String.replace(src = "\"version\": 2", dst = "\"version\": 1", Scene3d.Internal.Baked.toJson(withoutImages(bakedOf(floor()))));
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(text, Nil)))

    @Test
    def testJsonWithoutEnoughImagesIsNotRead(): Unit \ Assert + IO =
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(bakedOf(floor())), Nil)))
}
