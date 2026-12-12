// TestScene3dBakedShadows — ベイクした影（Scene3d.withBakedShadows・Scene3d.BakedShadows.load・Scene3d.Internal.Baked）: ベイクした時と合う物だけに 2 本目の uv と目印を付けること・
// 同じ形を分け合う名前違いの物の形を控えること・古いベイクした物（形・world・影の地図の設定が違う）は影の地図へ落として動く物に数え、1 行ずつ知らせること・
// 場面に無い控えの物と灯りの届く長さの違いを知らせること・点光源の影より前に付けた時は使わないこと・灯りの枠の表（動く物・影を落とす板・MultiMesh・地図を読む物）・JSON の往復と読む口。

mod TestScene3dBakedShadows {
    import java.io.{ByteArrayOutputStream, PrintStream}
    import java.lang.{Object, System}
    import java.nio.file.Files
    import java.nio.file.Path

    def camera(): Camera3d.Camera3d = { near = 0.1, far = 100.0 | Camera3d.camera(Vec3.v3(1.0, 4.0, -6.0), 0.0, -0.4, 1.0) }

    def lampAt(): Vec3.Vec3 = Vec3.v3(1.0, 2.0, 1.0)

    def lamp(): Scene3d.PointLight = { position = lampAt(), color = Color.rgb(1.0, 1.0, 1.0), intensity = 1.0, range = 6.0 }

    def material(): Scene3d.Material3d = Scene3d.texturedMaterial("tex3d:floor", ShaderDoc.FilterMode.Nearest)

    def floorMesh(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 0.0) :: Nil,
                              color = Color.rgb(1.0, 1.0, 1.0) } :: Nil)

    /// 形 mesh を world に置いた、名前 name の材質つきの物。
    def placedAt(mesh: Mesh3d.Mesh3d, name: String, world: Mat4.Mat4): Scene3d.Instance3d =
        Scene3d.meshInstance(mesh, world) |> Scene3d.withMaterial(material()) |> Scene3d.withName(name)

    /// 2 × 2 の床（y = 0）を world に置いた、名前 name の材質つきの物。
    def floorAt(name: String, world: Mat4.Mat4): Scene3d.Instance3d = placedAt(floorMesh(), name, world)

    def floor(): Scene3d.Instance3d = floorAt("floor", Mat4.identity())

    def sceneOf(instances: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd =
        { instances = instances, pointLights = lamp() :: Nil | Scene3d.scene(camera(), Vec2.v2(160.0, 90.0)) } |> Scene3d.withPointShadows(Scene3d.pointShadowMap())

    def orBug(r: Result[String, a]): a = match r {
        case Ok(x)  => x
        case Err(e) => bug!(e)
    }

    /// 置いた物 i の控え（並べ方は texel 0.5・余白 1・絵の幅 64・塊の左上 (x, 0)）。
    def objectOf(x: Int32, i: Scene3d.Instance3d): Scene3d.Internal.Baked.BakedObject =
        let f = Scene3d.instanceFieldsOf(i);
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        let islands = orBug(Scene3d.Internal.BakedLayout.islandsOf(0.5, positions, normals, Mesh3d.indices(f#mesh)));
        let width = orBug(Scene3d.Internal.BakedLayout.blockWidthOf(islands, 1, 64));
        let (_, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, width, 1);
        { x = x, y = 0, width = width, height = height, hash = Mesh3d.contentHash(f#mesh), world = Mat4.asRows(f#world), vertices = Mesh3d.vertexCount(f#mesh) }

    /// items をベイクした時の表（灯りは lampAt の 1 本を channel channel・絵は無い）。
    def tableOf(channel: Int32, items: List[Scene3d.Instance3d]): Scene3d.Internal.Baked.Table =
        { texelSize = 0.5, margin = 1, atlasWidth = 64, atlasHeight = 64, settings = Scene3d.Internal.Baked.settingsOf(Scene3d.pointShadowMap()),
          lights = { position = lampAt(), range = lamp()#range, channel = channel } :: Nil,
          objects = items |> List.mapWithIndex((k, i) -> (Scene3d.instanceFieldsOf(i)#name, objectOf(16 * k, i))) |> List.toMap,
          images = Nil }

    /// 表 t の JSON を、絵 textures で読んだベイクした影。
    def bakedOfTable(t: Scene3d.Internal.Baked.Table, textures: List[Texture3d.Texture3d]): Scene3d.BakedShadows \ IO =
        orBug(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(t), textures))

    /// 64 × 64 の白い絵（channel 0 の灯りに要る絵 1 枚）。
    def whiteAtlas(): Texture3d.Texture3d = orBug(Texture3d.fromArgb(64, 64, Vector.repeat(64 * 64, -1)))

    /// items をベイクした影（灯りは lampAt の 1 本を channel 0・絵は白 1 枚）。
    def bakedOfAll(items: List[Scene3d.Instance3d]): Scene3d.BakedShadows \ IO = bakedOfTable(tableOf(0, items), whiteAtlas() :: Nil)

    def bakedOf(i: Scene3d.Instance3d): Scene3d.BakedShadows \ IO = bakedOfAll(i :: Nil)

    def isMarked(i: Scene3d.Instance3d): Bool = Scene3d.Internal.Baked.isBakedFields(Scene3d.instanceFieldsOf(i))

    def marks(scene: Scene3d.Scene3dCmd): List[Bool] = scene#instances |> List.map(isMarked)

    def frameOf(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): Scene3d.Internal.Baked.Frame = Scene3d.Internal.Baked.frameOf(b, scene)

    def warningKeys(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): List[String] =
        Scene3d.Internal.Baked.warningsOf(b, frameOf(b, scene), scene) |> List.map(fst)

    def slotOfLamp(b: Scene3d.BakedShadows, scene: Scene3d.Scene3dCmd): Scene3d.Internal.Baked.Slot =
        let atlas = match Scene3d.PointShadows.atlasOf(Scene3d.Backend.pickLights(scene)) { case Some(a) => a case None => bug!("atlas が無い") };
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
    def testSceneWithoutPointShadowsMarksNothing(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = Scene3d.withBakedShadows(b, { pointShadows = None | sceneOf(floor() :: Nil) });
        Assert.assertEq(expected = (false :: Nil, false), (marks(scene), Scene3d.preloadVariantOf(scene)#bakedShadows))

    // ── 形の控え ──

    /// 場面 scene の名前 name の置いた物の形を、参照で引く鍵にした物。
    def meshKeyOf(scene: Scene3d.Scene3dCmd, name: String): Object =
        let found = scene#instances |> List.map(Scene3d.instanceFieldsOf) |> List.find(f -> f#name == name);
        match found {
            case Some(f) => unchecked_cast(f#mesh as Object)
            case None    => bug!("${name} が無い")
        }

    /// 同じ形を分け合う名前違いの物は、名前ごとの形を控え、2 コマ目も 1 コマ目と同じ参照の形を返す。
    @Test
    def testSharedShapeWithOtherNamesKeepsTheSameMeshNextFrame(): Unit \ Assert + IO =
        let shared = floorMesh();
        let left = placedAt(shared, "lampA", Mat4.identity());
        let right = placedAt(shared, "lampB", Mat4.translate(Vec3.v3(3.0, 0.0, 0.0)));
        let b = bakedOfAll(left :: right :: Nil);
        let first = Scene3d.withBakedShadows(b, sceneOf(left :: right :: Nil));
        let second = Scene3d.withBakedShadows(b, sceneOf(left :: right :: Nil));
        let seen = IdentityCache.fresh();
        IdentityCache.put(seen, meshKeyOf(first, "lampA"), meshKeyOf(first, "lampA"));
        IdentityCache.put(seen, meshKeyOf(first, "lampB"), meshKeyOf(first, "lampB"));
        Assert.assertEq(expected = (true, true), (Option.nonEmpty(IdentityCache.lookup(seen, meshKeyOf(second, "lampA"))), Option.nonEmpty(IdentityCache.lookup(seen, meshKeyOf(second, "lampB")))))

    /// 同じ形を分け合う物どうしで、2 本目の uv はそれぞれの塊を指す（片方の形で上書きしない）。
    @Test
    def testSharedShapeWithOtherNamesReadsItsOwnBlock(): Unit \ Assert + IO =
        let shared = floorMesh();
        let left = placedAt(shared, "lampA", Mat4.identity());
        let right = placedAt(shared, "lampB", Mat4.translate(Vec3.v3(3.0, 0.0, 0.0)));
        let b = bakedOfAll(left :: right :: Nil);
        let scene = Scene3d.withBakedShadows(b, sceneOf(left :: right :: Nil));
        let firstU = scene#instances |> List.map(i -> Mesh3d.uvs2(Scene3d.instanceFieldsOf(i)#mesh) |> Option.flatMap(Vector.head) |> Option.getWithDefault(-1.0));
        Assert.assertEq(expected = 2, List.length(List.distinct(firstU)))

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
        Assert.assertEq(expected = ("floor" :: Nil, true), (frameOf(b, scene)#dynamicCasters |> List.map(fst), slotOfLamp(b, scene)#moving))

    @Test
    def testMovedObjectIsReportedOnceAsStale(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let moved = floorAt("floor", Mat4.translate(Vec3.v3(0.5, 0.0, 0.0)));
        Assert.assertEq(expected = "@baked-stale" :: Nil, warningKeys(b, Scene3d.withBakedShadows(b, sceneOf(moved :: Nil))))

    @Test
    def testOtherShapeWithTheSameNameFallsBackToTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let other = placedAt(Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 1.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
                                                   color = Color.rgb(1.0, 1.0, 1.0) } :: Nil), "floor", Mat4.identity());
        Assert.assertEq(expected = false :: Nil, marks(Scene3d.withBakedShadows(b, sceneOf(other :: Nil))))

    @Test
    def testRemovedObjectIsReportedOnceAsMissing(): Unit \ Assert + IO =
        let b = bakedOfAll(floor() :: floorAt("lid", Mat4.translate(Vec3.v3(0.0, 1.0, 0.0))) :: Nil);
        let scene = Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil));
        Assert.assertEq(expected = ("@baked-missing" :: Nil, "lid" :: Nil), (warningKeys(b, scene), frameOf(b, scene)#missing))

    @Test
    def testSameNameTwiceDoesNotHideMissingObject(): Unit \ Assert + IO =
        let b = bakedOfAll(floor() :: floorAt("lid", Mat4.translate(Vec3.v3(0.0, 1.0, 0.0))) :: Nil);
        let scene = Scene3d.withBakedShadows(b, sceneOf(floor() :: floor() :: Nil));
        Assert.assertEq(expected = "lid" :: Nil, frameOf(b, scene)#missing)

    @Test
    def testMissingIsFoundAfterTheObjectIsRemoved(): Unit \ Assert + IO =
        let lid = floorAt("lid", Mat4.translate(Vec3.v3(0.0, 1.0, 0.0)));
        let b = bakedOfAll(floor() :: lid :: Nil);
        let before = frameOf(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: lid :: Nil)))#missing;
        Assert.assertEq(expected = (Nil, "lid" :: Nil), (before, frameOf(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil)))#missing))

    @Test
    def testMissingIsEmptyAfterTheObjectComesBack(): Unit \ Assert + IO =
        let lid = floorAt("lid", Mat4.translate(Vec3.v3(0.0, 1.0, 0.0)));
        let b = bakedOfAll(floor() :: lid :: Nil);
        let before = frameOf(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil)))#missing;
        Assert.assertEq(expected = ("lid" :: Nil, Nil), (before, frameOf(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: lid :: Nil)))#missing))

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

    @Test
    def testLampWithOtherRangeIsReportedAndUnbaked(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = Scene3d.withBakedShadows(b, { pointLights = { range = 9.0 | lamp() } :: Nil | sceneOf(floor() :: Nil) });
        Assert.assertEq(expected = ("@baked-lights" :: Nil, -1), (warningKeys(b, scene), slotOfLamp(b, scene)#channel))

    @Test
    def testReplacedTexturesAreReportedAndReadTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let scene = { textures = Nil | Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil)) };
        Assert.assertEq(expected = ("@baked-images" :: Nil, -1), (warningKeys(b, scene), slotOfLamp(b, scene)#channel))

    // ── 点光源の影より前に付けた ──

    @Test
    def testBakedBeforePointShadowsIsNotUsed(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let early = Scene3d.withBakedShadows(b, { pointShadows = None | sceneOf(floor() :: Nil) }) |> Scene3d.withPointShadows(Scene3d.pointShadowMap());
        Assert.assertEq(expected = (false :: Nil, false), (marks(early), Scene3d.preloadVariantOf(early)#bakedShadows))

    @Test
    def testBakedBeforePointShadowsIsReported(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let early = Scene3d.withBakedShadows(b, { pointShadows = None | sceneOf(floor() :: Nil) }) |> Scene3d.withPointShadows(Scene3d.pointShadowMap());
        Assert.assertEq(expected = Some("@baked-order"), Scene3d.Internal.Baked.orderWarningOf(early) |> Option.map(fst))

    @Test
    def testBakedAfterPointShadowsIsNotReportedAsOrder(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        Assert.assertEq(expected = None, Scene3d.Internal.Baked.orderWarningOf(Scene3d.withBakedShadows(b, sceneOf(floor() :: Nil))) |> Option.map(fst))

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
        Assert.assertEq(expected = (true, true, "billboard:tex3d:board" :: Nil), (s#moving, s#readsMap, s#dynamicCasters))

    @Test
    def testNonCastingBillboardInRangeReadsTheMapButIsNotMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let board = Scene3d.billboard("tex3d:board", Rect2.fromSize(Vec2.v2(16.0, 16.0)), Vec3.v3(1.0, 0.0, 1.5), Vec2.v2(0.5, 1.0));
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, { billboards = board :: Nil | sceneOf(floor() :: Nil) }));
        Assert.assertEq(expected = (false, true), (s#moving, s#readsMap))

    @Test
    def testMultiMeshInRangeIsMovingAndReadsTheMap(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let crowd = MultiMesh3d.build(floorMesh(), 2, k -> Mat4.translate(Vec3.v3(Int32.toFloat64(k), 0.5, 0.0)));
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, { multiMeshes = crowd :: Nil | sceneOf(floor() :: Nil) }));
        Assert.assertEq(expected = (true, true, "multiMesh" :: Nil), (s#moving, s#readsMap, s#dynamicCasters))

    @Test
    def testUnbakedObjectOutOfRangeIsNotMoving(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let far = floorAt("far", Mat4.translate(Vec3.v3(40.0, 0.0, 0.0)));
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: far :: Nil)));
        Assert.assertEq(expected = (false, false), (s#moving, s#readsMap))

    @Test
    def testUnnamedStaticInRangeIsMovingWithItsReason(): Unit \ Assert + IO =
        let b = bakedOf(floor());
        let unnamed = Scene3d.meshInstance(floorMesh(), Mat4.translate(Vec3.v3(0.0, 0.5, 0.0))) |> Scene3d.withMaterial(material());
        let s = slotOfLamp(b, Scene3d.withBakedShadows(b, sceneOf(floor() :: unnamed :: Nil)));
        Assert.assertEq(expected = (true, "（名前の無い物）" :: Nil), (s#moving, s#dynamicCasters))

    // ── JSON ──

    @Test
    def testJsonRoundTripKeepsTheTable(): Unit \ Assert + IO =
        let t = { images = "a_0.png" :: Nil | tableOf(-1, floor() :: Nil) };
        let text = Scene3d.Internal.Baked.toJson(t);
        Assert.assertEq(expected = Ok(text), Scene3d.Internal.Baked.parse(text, Nil) |> Result.map(_ -> text))

    @Test
    def testJsonOfAnotherVersionIsNotRead(): Unit \ Assert + IO =
        let text = String.replace(src = "\"version\": 3", dst = "\"version\": 2", Scene3d.Internal.Baked.toJson(tableOf(-1, floor() :: Nil)));
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(text, Nil)))

    @Test
    def testJsonWithoutEnoughImagesIsNotRead(): Unit \ Assert + IO =
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(tableOf(0, floor() :: Nil)), Nil)))

    @Test
    def testJsonWithTooLargeChannelIsNotRead(): Unit \ Assert + IO =
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(tableOf(6, floor() :: Nil)), whiteAtlas() :: whiteAtlas() :: whiteAtlas() :: Nil)))

    @Test
    def testImageOfOtherSizeIsNotRead(): Unit \ Assert + IO =
        let small = orBug(Texture3d.fromArgb(32, 32, Vector.repeat(32 * 32, -1)));
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(tableOf(0, floor() :: Nil)), small :: Nil)))

    @Test
    def testZeroTexelSizeIsNotRead(): Unit \ Assert + IO =
        Assert.assertTrue(Result.isErr(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson({ texelSize = 0.0 | tableOf(-1, floor() :: Nil) }), Nil)))

    // ── 読む口 ──

    /// 字 text を書いた一時の JSON の道。
    def writeJson(text: String): String \ IO =
        let dir = Files.createTempDirectory("fge-baked-load");
        let path = Path.of(dir.toString(), "room.json");
        discard Files.writeString(path, text);
        path.toString()

    def load(path: String): Option[Scene3d.BakedShadows] \ Fs.FileRead + IO = LoadProgress.runNoop(() -> Scene3d.BakedShadows.load(path))

    /// load と、読む間に stderr へ shadowmask の 1 行が出たか。
    def loadWarned(path: String): (Bool, Bool) \ Fs.FileRead + IO =
        let old = System.err;
        let buf = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buf, true));
        let loaded = load(path);
        System.setErr(old);
        (Option.nonEmpty(loaded), String.contains(substr = "shadowmask", buf.toString()))

    @Test
    def testLoadOfMissingFileIsNoneAndSilent(): Unit \ {Assert, Fs.FileRead, IO} =
        let dir = Files.createTempDirectory("fge-baked-load").toString();
        Assert.assertEq(expected = (false, false), loadWarned("${dir}/none.json"))

    @Test
    def testLoadOfBrokenJsonIsNoneAndTold(): Unit \ {Assert, Fs.FileRead, IO} =
        Assert.assertEq(expected = (false, true), loadWarned(writeJson("{ \"version\": ")))

    @Test
    def testLoadWithoutEnoughImagesIsNoneAndTold(): Unit \ {Assert, Fs.FileRead, IO} =
        Assert.assertEq(expected = (false, true), loadWarned(writeJson(Scene3d.Internal.Baked.toJson(tableOf(0, floor() :: Nil)))))

    @Test
    def testLoadOfTableWithoutImagesIsSome(): Unit \ {Assert, Fs.FileRead, IO} =
        Assert.assertTrue(Option.nonEmpty(load(writeJson(Scene3d.Internal.Baked.toJson(tableOf(-1, floor() :: Nil))))))

    // ── 面の並べ方 ──

    /// 離れた 2 つの面が頂点の番号 0 を分け合う形（床の四角 2 枚と、1 枚目の角を使う三角形が 3 枚目）は、2 本目の uv を 1 つしか持てないので並べない。
    @Test
    def testVertexInTwoFacesIsNotLaidOut(): Unit \ Assert =
        let positions = Vector#{ 0.0, 0.0, 0.0,  0.0, 0.0, 1.0,  1.0, 0.0, 1.0,  1.0, 0.0, 0.0,
                                 5.0, 0.0, 0.0,  5.0, 0.0, 1.0,  6.0, 0.0, 1.0,  6.0, 0.0, 0.0,
                                 -1.0, 0.0, 0.0,  -1.0, 0.0, -1.0 };
        let normals = Vector.range(0, 10) |> Vector.flatMap(_ -> Vector#{ 0.0, 1.0, 0.0 });
        let indices = Vector#{ 0, 1, 2,  0, 2, 3,  4, 5, 6,  4, 6, 7,  0, 8, 9 };
        Assert.assertTrue(Result.isErr(Scene3d.Internal.BakedLayout.islandsOf(0.5, positions, normals, indices)))
}
