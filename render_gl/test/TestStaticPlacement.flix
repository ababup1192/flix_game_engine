mod Render3d.TestStaticPlacement {
    use Render3d.FakeGl.{plainTriangle, sceneOf}
    use Render3d.ScenePlan.StaticPlacement

    def placed(cache: StaticPlacement.Cache, frame: Int64, items: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd \ IO =
        let cmd = { at = Vec2.zero(), clip = None, scene = sceneOf(items) };
        StaticPlacement.prepare(cache, frame, (_, _) -> checked_ecast(Some(Vector.empty())), cmd)#scene

    def tile(x: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(x, 0.0, 0.0)))

    def solid(red: Float64): Scene3d.Material3d =
        Scene3d.material({ name = "paint", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = red, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def row(n: Int32): List[Scene3d.Instance3d] =
        Vector.range(0, n) |> Vector.map(i -> tile(Int32.toFloat64(i)) |> Scene3d.withMaterial(solid(0.3))) |> Vector.toList

    def mixed(n: Int32, t: Float64): List[Scene3d.Instance3d] =
        row(n) |> List.flatMap(i -> tile(t) :: i :: Nil)

    def count(scene: Scene3d.Scene3dCmd): Int32 =
        List.foldLeft((n, g) -> n + List.length(Scene3d.staticGroupFieldsOf(g)#items), 0, scene#groups)

    def prepareGroups(cache: StaticPlacement.Cache, frame: Int64, items: List[Scene3d.Instance3d], groups: List[Scene3d.StaticGroup], ready: Bool): Scene3d.Scene3dCmd \ IO =
        let cmd = { at = Vec2.zero(), clip = None, scene = { groups = groups | sceneOf(items) } };
        StaticPlacement.prepare(cache, frame, (_, _) -> checked_ecast(if (ready) Some(Vector.empty()) else None), cmd)#scene

    def group(name: String): Scene3d.StaticGroup =
        Scene3d.staticGroup(name, ("one", tile(0.0)) :: Nil)

    @Test
    def testSharedMovingMeshKeepsOneBatch(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let mesh = plainTriangle();
        let make = x -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0)))
            |> Scene3d.withInstanceCastShadows(false);
        let stable = List.map(i -> make(Int32.toFloat64(i)), List.range(0, 80));
        discard placed(cache, 1i64, make(-1.0) :: stable);
        discard placed(cache, 2i64, make(-2.0) :: stable);
        let current = placed(cache, 3i64, make(-3.0) :: stable);
        Assert.assertEq(expected = (0, 81), (count(current), List.length(current#instances)))

    @Test
    def testRebuiltUnshadowedRunStaysBatchedButReusedRunPromotes(): Unit \ {Assert, IO} =
        let mesh = plainTriangle();
        let build = () -> Vector.range(0, 96) |> Vector.map(i ->
            Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)))
                |> Scene3d.withInstanceCastShadows(false)) |> Vector.toList;
        let cache = StaticPlacement.fresh();
        discard placed(cache, 1i64, build());
        discard placed(cache, 2i64, build());
        let fixed = build();
        let rebuilt = placed(cache, 3i64, fixed);
        discard placed(cache, 4i64, fixed);
        let reused = placed(cache, 5i64, fixed);
        Assert.assertEq(expected = (0, 96, 96), (count(rebuilt), List.length(rebuilt#instances), count(reused)))

    @Test
    def testVisibleKeepsManualGroupsBeforeOffscreenCells(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let items = List.repeat(64, tile(1000.0));
        let groups = group("a") :: group("b") :: Nil;
        discard prepareGroups(cache, 1i64, items, groups, true);
        discard prepareGroups(cache, 2i64, items, groups, true);
        let scene = prepareGroups(cache, 3i64, items, groups, true);
        let names = scene#groups |> List.map(g -> Scene3d.staticGroupFieldsOf(g)#name);
        let lit = StaticPlacement.visible(cache, scene, names);
        Assert.assertEq(expected = (0, 66, "a" :: "b" :: Nil, "a" :: "b" :: Nil),
            (List.length(scene#instances), count(scene), List.take(2,names), lit))

    @Test
    def testChangingManualGroupsDoesNotInvalidateStaticItems(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let items = row(64);
        discard prepareGroups(cache, 1i64, items, group("a") :: Nil, true);
        discard prepareGroups(cache, 2i64, items, Nil, true);
        let waiting = prepareGroups(cache, 3i64, items, group("b") :: Nil, false);
        let ready = prepareGroups(cache, 4i64, items, group("c") :: Nil, true);
        let names = ready#groups |> List.map(g -> Scene3d.staticGroupFieldsOf(g)#name);
        let lit = StaticPlacement.visible(cache, ready, names);
        Assert.assertEq(expected = (64, 1, 65, 2, Some("c")),
            (List.length(waiting#instances), count(waiting), count(ready), List.length(lit), List.head(lit)))

    @Test
    def testManualNameCollisionLeavesItemsInPlace(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let items = row(64);
        discard placed(cache, 1i64, items);
        discard placed(cache, 2i64, items);
        let scene = prepareGroups(cache, 3i64, items, group("fge.auto.0.0") :: Nil, true);
        Assert.assertEq(expected = (64, 1), (List.length(scene#instances), count(scene)))

    @Test
    def testRebuiltInterleavedInstancesKeepCurrentActors(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        discard placed(cache, 1i64, mixed(64, 1.0));
        discard placed(cache, 2i64, mixed(64, 2.0));
        let first = placed(cache, 3i64, mixed(64, 3.0));
        let next = placed(cache, 4i64, mixed(64, 4.0));
        let current = next#instances |> List.forAll(i -> Vector.get(3, Mat4.asRows(Scene3d.instanceFieldsOf(i)#world)) == 4.0);
        Assert.assertEq(expected = (64, 64, 64, true), (count(first), count(next), List.length(next#instances), current))

    @Test
    def testRebuiltBackgroundTracksEffectsWithoutHidingEdits(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        discard placed(cache, 1i64, mixed(64, 1.0));
        discard placed(cache, 2i64, mixed(64, 2.0));
        discard placed(cache, 3i64, mixed(64, 3.0));
        let added = placed(cache, 4i64, tile(-1.0) :: mixed(64, 4.0));
        let removed = placed(cache, 5i64, mixed(64, 5.0));
        let edited = placed(cache, 6i64, tile(-2.0) :: List.append(mixed(63, 6.0), tile(6.0) :: tile(-3.0) :: Nil));
        Assert.assertEq(expected = (64, 65, 64, 0, 129),
                        (count(added), List.length(added#instances), count(removed), count(edited), List.length(edited#instances)))

    @Test
    def testMovingActorsDoNotCountTowardMinimum(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        discard placed(cache, 1i64, mixed(63, 1.0));
        discard placed(cache, 2i64, mixed(63, 2.0));
        let scene = placed(cache, 3i64, mixed(63, 3.0));
        Assert.assertEq(expected = (0, 126), (count(scene), List.length(scene#instances)))

    @Test
    def testEditAfterGapDropsBatchImmediately(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let items = (t, last) -> List.append(row(63), tile(t) :: last :: Nil);
        let item = tile(9.0) |> Scene3d.withMaterial(solid(0.3));
        discard placed(cache, 1i64, items(1.0, item));
        discard placed(cache, 2i64, items(2.0, item));
        let stable = placed(cache, 3i64, items(3.0, item));
        let edits = (item |> Scene3d.withInstanceCastShadows(false)) ::
                    (item |> Scene3d.withMaterial(solid(0.4))) ::
                    (item |> Scene3d.withMaterial(solid(0.3) |> Scene3d.withDoubleSided(true))) ::
                    (item |> Scene3d.withTint(Color.rgb(0.3, 0.5, 0.4))) ::
                    (item |> Scene3d.withLightmap(Scene3d.lightmap("sun"))) ::
                    (item |> Scene3d.withDitherOpacity(0.7)) :: Nil;
        let fallback = edits |> List.forAll(x -> List.length(placed(cache, 4i64, items(4.0, x))#instances) == 65);
        Assert.assertEq(expected = (64, true), (count(stable), fallback))

    @Test
    def testSamePositionDoesNotHideMeshRotationOrTextureChanges(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let street = row(63);
        let surface = (mesh, world, name) -> Scene3d.meshInstance(mesh, world)
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(name, ShaderDoc.FilterMode.Linear));
        let original = surface(plainTriangle(), Mat4.identity(), "wall");
        let items = original :: street;
        discard placed(cache, 1i64, items);
        discard placed(cache, 2i64, items);
        let stable = placed(cache, 3i64, items);
        let different = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(2.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil,
                                              color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let changed = surface(different, Mat4.identity(), "wall") ::
                      surface(plainTriangle(), Mat4.rotateY(0.2), "wall") ::
                      surface(plainTriangle(), Mat4.identity(), "door") :: Nil;
        let counts = changed |> List.map(x -> count(placed(cache, 4i64, x :: street)));
        Assert.assertEq(expected = 64 :: 0 :: 0 :: 0 :: Nil, count(stable) :: counts)

    @Test
    def testLooseOrderAroundAndBetweenRuns(): Unit \ {Assert, IO} =
        let cache = StaticPlacement.fresh();
        let actor = (x, label) -> tile(x) |> Scene3d.withName(label);
        let items = t -> actor(t, "first") :: List.append(row(30),
            actor(t, "a") :: actor(t, "b") :: List.append(row(34), actor(t, "last") :: Nil));
        discard placed(cache, 1i64, items(1.0));
        discard placed(cache, 2i64, items(2.0));
        let scene = placed(cache, 3i64, items(3.0));
        let names = scene#instances |> List.map(i -> Scene3d.instanceFieldsOf(i)#name);
        Assert.assertEq(expected = (64, "first" :: "a" :: "b" :: "last" :: Nil), (count(scene), names))

    // 街全体を覆う床は先頭のまま。軽い街は draw call を増やさず、重い街だけ左右に分ける。
    @Test
    def testLargeGroundKeepsOrderAcrossCells(): Unit \ {Assert, IO} =
        let gray = Color.rgb(0.5, 0.5, 0.5);
        let ground = Scene3d.meshInstance(Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(100.0, 0.5, 20.0), gray)), Mat4.identity());
        let city = mesh -> {
            let side = x -> List.repeat(512, Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 1.0, 0.0))));
            let items = ground :: List.append(side(-24.0), side(24.0));
            let cache = StaticPlacement.fresh();
            discard placed(cache, 1i64, items);
            discard placed(cache, 2i64, items);
            let scene = placed(cache, 3i64, items);
            List.map(g -> List.length(Scene3d.staticGroupFieldsOf(g)#items), scene#groups)
        };
        let heavy = Mesh3d.fromPolygons(Mesh3dShapes.cylinder(0.5, 0.5, 1.0, 1024, gray));
        Assert.assertEq(expected = (List#{1025}, List#{1, 512, 512}), (city(plainTriangle()), city(heavy)))
}
