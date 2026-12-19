// 影の地図の光ごとに描く物の選び方（Render3d.ScenePlan.ShadowCasters）: 点光源の届く球の外の物を面から外すこと・視錐台で間引かない物は外さないこと・
// 灯りごとの選びを取り違えないこと・スポットは全部の物を視錐台で見ること・ベイクした物しか受けない灯りの面は物を選ばないこと。GL を呼ばない。
mod Render3d.TestShadowCasters {
    use Render3d.FakeGl.{cmdOf, plainTriangle, shadowSpot}
    use Render3d.ScenePlan.{ScenePlan, freshPlanner, groupScenes, planScenes}

    def caps(): Render3d.ScenePlan.PlanCaps = { alphaToOne = false, poseRowLimit = 4096 }

    /// FakeGl のカメラ（原点から 5 だけ手前・+Z を見る）の場面に、置いた物と灯りを並べた物（点光源の影つき・影を落とす灯りは 2 本まで）。
    def sceneWith(instances: List[Scene3d.Instance3d], lamps: List[Scene3d.PointLight]): Scene3d.Scene3dCmd =
        { pointShadows = Some({ maxShadowedLights = 2, mapSize = 32 | Scene3d.pointShadowMap() }), pointLights = lamps | Render3d.FakeGl.sceneOf(instances) }

    /// 位置 p・届く長さ range（far = max(2, range)）の点光源。
    def lampAt(p: Vec3.Vec3, range: Float64): Scene3d.PointLight = { position = p, color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = range }

    /// 三角形（(0,0,0)・(1,0,0)・(0,1,0)。境界球の半径は √0.5）を (x, y, z) へ動かした物。
    def triangleAt(x: Float64, y: Float64, z: Float64): Scene3d.Instance3d = Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(x, y, z)))

    /// scene を計画した頭の場面（材質は全部使えると答える）。
    @DontInline
    def planOf(scene: Scene3d.Scene3dCmd): ScenePlan[Render3d.Batch.SpanBatch] \ IO =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let grouped = groupScenes(planner, caps(), 1, cmdOf(scene) :: Nil);
        let answer = Vector.range(0, Vector.length(grouped#requests)) |> Vector.map(k -> k + 1);
        let (plans, _) = planScenes(planner, caps(), answer, grouped);
        match List.head(plans) {
            case Some(pl) => pl
            case None     => bug!("plan")
        }

    /// 影の地図の光が、位置 at の点光源の面か。
    def isPointAt(at: Vec3.Vec3, light: Render3d.ShadowLight): Bool = match light {
        case Render3d.ShadowLight.Point(p) => p#light#position#x == at#x and p#light#position#y == at#y and p#light#position#z == at#z
        case _                             => false
    }

    def isPoint(light: Render3d.ShadowLight): Bool = match light {
        case Render3d.ShadowLight.Point(_) => true
        case _                             => false
    }

    /// 位置 p の点光源の面の、batch の描く物の数の合計（plain と skinned）。
    def countAt(p: ScenePlan[Render3d.Batch.SpanBatch], at: Vec3.Vec3): Int32 =
        p#shadowPlans |> List.filter(s -> isPointAt(at, s#light))
            |> List.sumWith(s -> List.sumWith(b -> b#count, s#plain) + List.sumWith(b -> b#count, s#skinned))

    def origin(): Vec3.Vec3 = Vec3.v3(0.0, 0.0, 0.0)

    /// 面 +X の視錐台の中（角 (3.9, 2.9, 2.9) が中）だが、境界球の中心が灯りから 5.6 で、far 4 + 半径 0.71 の届く球の外の物は、どの面にも入らない。
    @Test
    def testObjectBeyondReachIsInNoFace(): Unit \ {Assert, IO} =
        let p = planOf(sceneWith(triangleAt(2.9, 2.9, 2.9) :: Nil, lampAt(origin(), 4.0) :: Nil));
        Assert.assertEq(expected = 0, countAt(p, origin()))

    /// 境界球の中心は far 4 の外（灯りから 4.06）でも、球の端が届く球に掛かる物は面に入る。
    @Test
    def testObjectTouchingReachIsInAFace(): Unit \ {Assert, IO} =
        let p = planOf(sceneWith(triangleAt(2.0, 2.0, 2.0) :: Nil, lampAt(origin(), 4.0) :: Nil));
        Assert.assertTrue(countAt(p, origin()) > 0)

    /// 頂点の無い形は、届く球のずっと外でも 6 面すべてに入る（視錐台で間引かない物）。
    @Test
    def testEmptyShapeFarAwayIsInEveryFace(): Unit \ {Assert, IO} =
        let empty = Scene3d.meshInstance(Mesh3d.fromPolygons(Nil), Mat4.translate(Vec3.v3(30.0, 0.0, 0.0)));
        let p = planOf(sceneWith(triangleAt(0.2, 0.2, 0.5) :: empty :: Nil, lampAt(origin(), 4.0) :: Nil));
        let faces = p#shadowPlans |> List.filter(s -> isPointAt(origin(), s#light));
        Assert.assertTrue(List.length(faces) == 6 and List.forAll(s -> List.sumWith(b -> b#count, s#plain) >= 1, faces))

    /// 骨つきの物は、届く球のずっと外へ動かしても 6 面すべての骨つきの batch に入る（視錐台で間引かない物）。
    @Test
    def testSkinnedFarAwayIsInEveryFace(): Unit \ {Assert, IO} =
        let posed = Render3d.FakeGl.skinnedAt(Render3d.FakeGl.poseAt(30.0));
        let p = planOf(sceneWith(triangleAt(0.2, 0.2, 0.5) :: posed :: Nil, lampAt(origin(), 4.0) :: Nil));
        let faces = p#shadowPlans |> List.filter(s -> isPointAt(origin(), s#light));
        Assert.assertTrue(List.length(faces) == 6 and List.forAll(s -> List.sumWith(b -> b#count, s#skinned) == 1, faces))

    /// 点光源 2 本: A のそばの物は A の面だけに入り、B の面には入らない（B の面 +X の視錐台の中だが、B の届く球の外に置く。A の選びを B に使うと入る）。
    @Test
    def testObjectNearOneLampIsOnlyInItsFaces(): Unit \ {Assert, IO} =
        let (a, b) = (Vec3.v3(1.4, 1.9, 4.9), Vec3.v3(-2.0, -1.5, 2.0));
        let p = planOf(sceneWith(triangleAt(0.9, 1.4, 4.9) :: Nil, lampAt(a, 2.0) :: lampAt(b, 4.0) :: Nil));
        Assert.assertEq(expected = (true, 0), (countAt(p, a) > 0, countAt(p, b)))

    /// スポットは点光源の届く球によらず、置いた物を全部視錐台で見る（点光源の届く球の外の物もスポットの地図には入る）。
    @Test
    def testSpotSeesObjectBeyondPointReach(): Unit \ {Assert, IO} =
        let lamp = Vec3.v3(0.0, 0.0, -3.0);
        let scene = { spotLights = shadowSpot() :: Nil | sceneWith(triangleAt(1.0, 0.0, 1.0) :: Nil, lampAt(lamp, 2.0) :: Nil) };
        let p = planOf(scene);
        let spot = p#shadowPlans |> List.filter(s -> not isPoint(s#light)) |> List.sumWith(s -> List.sumWith(b -> b#count, s#plain));
        Assert.assertEq(expected = (1, 0), (spot, countAt(p, lamp)))

    // ── ベイクした物しか受けない灯りの面 ──

    def material(): Scene3d.Material3d = Scene3d.texturedMaterial("tex3d:floor", ShaderDoc.FilterMode.Nearest)

    def floorMesh(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 0.0) :: Nil,
                              color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def orBug(r: Result[String, a]): a = match r {
        case Ok(x)  => x
        case Err(e) => bug!(e)
    }

    /// 置いた物 i の控え（並べ方は texel 0.5・余白 1・絵の幅 64・塊の左上 (0, 0)）。
    def objectOf(i: Scene3d.Instance3d): Scene3d.Internal.Baked.BakedObject =
        let f = Scene3d.instanceFieldsOf(i);
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        let islands = orBug(Scene3d.Internal.BakedLayout.islandsOf(0.5, positions, normals, Mesh3d.indices(f#mesh)));
        let width = orBug(Scene3d.Internal.BakedLayout.blockWidthOf(islands, 1, 64));
        let (_, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, width, 1);
        { x = 0, y = 0, width = width, height = height, hash = Mesh3d.contentHash(f#mesh), world = Mat4.asRows(f#world), vertices = Mesh3d.vertexCount(f#mesh) }

    /// 床 floor を、位置 at・届く長さ range の灯り 1 本（channel 0）でベイクした影（絵は白 1 枚）。
    def bakedOf(floor: Scene3d.Instance3d, at: Vec3.Vec3, range: Float64): Scene3d.BakedShadows \ IO =
        let table = { texelSize = 0.5, margin = 1, atlasWidth = 64, atlasHeight = 64,
                      settings = Scene3d.Internal.Baked.settingsOf({ maxShadowedLights = 2, mapSize = 32 | Scene3d.pointShadowMap() }),
                      lights = { position = at, range = range, channel = 0 } :: Nil, objects = Map#{ "floor" => objectOf(floor) }, images = Nil };
        orBug(Scene3d.Internal.Baked.parse(Scene3d.Internal.Baked.toJson(table), orBug(Texture3d.fromArgb(64, 64, Vector.repeat(64 * 64, -1))) :: Nil))

    /// ベイクした床だけを照らす灯り A の面は物を選ばず（plain も skinned も空）、同じ場面のベイクしていない灯り B の面には、そばの物が入る。
    @Test
    def testUnreadFacesAreEmptyAndReadFacesPick(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let (a, b) = (Vec3.v3(-2.0, 1.0, 3.0), Vec3.v3(3.0, 0.0, 6.0));
        let floor = Scene3d.meshInstance(floorMesh(), Mat4.translate(Vec3.v3(-3.0, 0.0, 2.0))) |> Scene3d.withMaterial(material()) |> Scene3d.withName("floor");
        let baked = bakedOf(floor, a, 2.0);
        let scene = Scene3d.withBakedShadows(baked, sceneWith(floor :: triangleAt(2.6, -0.5, 6.2) :: Nil, lampAt(a, 2.0) :: lampAt(b, 2.0) :: Nil));
        // WhyNot: 知らせ（B はベイクした時の灯りでない）を stderr へ流さない — テストの出力に混ざると落ちる。
        let got = Ref.fresh(Global, (0, false, false));
        discard Render3d.FakeGl.stderrOf(() -> unsafe { Read[Global], Write[Global] } as IO {
            let p = planOf(scene);
            let aFaces = p#shadowPlans |> List.filter(s -> isPointAt(a, s#light));
            Ref.put((List.length(aFaces), List.forAll(s -> List.isEmpty(s#plain) and List.isEmpty(s#skinned), aFaces), countAt(p, b) > 0), got)
        });
        Assert.assertEq(expected = (6, true, true), Ref.get(got))
    }

}
