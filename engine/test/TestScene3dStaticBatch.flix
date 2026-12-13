// TestScene3dStaticBatch — 動かない物の集まりの、1 回しか使わない形を 1 つの形につなぐ計画（Scene3d.StaticBatch）:
// どの物をつなぐか（1 回しか使わない・つなぐ単位・つながない物）・並びの順・つないだ形の頂点（world・tint の掛け方）・中身の鍵。

mod TestScene3dStaticBatch {
    use Scene3d.StaticBatch.{PlanEntry}

    /// 幅 side の三角形（頂点の色 color）を x に置いた物。
    def triAt(side: Float64, x: Float64, color: Color): Scene3d.Instance3d =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(side, 0.0, 0.0) :: Vec3.v3(0.0, side, 0.0) :: Nil, color = color } :: Nil);
        Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0)))

    def white(): Color = Color.rgb(1.0, 1.0, 1.0)

    def plainAt(side: Float64): Scene3d.Instance3d = triAt(side, side, white())

    def textured(): Scene3d.Material3d = Scene3d.texturedMaterial("tex3d:checker", ShaderDoc.FilterMode.Nearest)

    def texturedAt(side: Float64, tint: Color): Scene3d.Instance3d =
        let i = triAt(side, side, white());
        Scene3d.meshInstance(Mesh3d.withBoxUvs(1.0, Scene3d.instanceFieldsOf(i)#mesh), Scene3d.instanceFieldsOf(i)#world)
            |> Scene3d.withMaterial(textured()) |> Scene3d.withTint(tint)

    /// 計画の 1 つを (Single なら 1・Combine なら中の物の数) の字にした並び。
    def shapeOf(plan: Vector[PlanEntry]): List[String] =
        plan |> Vector.toList |> List.map(e -> match e {
            case PlanEntry.Single(_)     => "1"
            case PlanEntry.Combine(list) => "c${List.length(list)}"
        })

    // ── どの物をつなぐか ──

    @Test
    def testOnceUsedPlainShapesBecomeOneCombine(): Unit \ Assert =
        Assert.assertEq(expected = "c3" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(plainAt(1.0) :: plainAt(2.0) :: plainAt(3.0) :: Nil)))

    @Test
    def testShapeUsedTwiceStaysSingle(): Unit \ Assert =
        let twice = plainAt(1.0);
        let again = Scene3d.meshInstance(Scene3d.instanceFieldsOf(twice)#mesh, Mat4.translate(Vec3.v3(9.0, 0.0, 0.0)));
        Assert.assertEq(expected = "1" :: "c2" :: "1" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(twice :: plainAt(2.0) :: again :: plainAt(3.0) :: Nil)))

    @Test
    def testSameContentInAnotherValueCountsAsUsedTwice(): Unit \ Assert =
        Assert.assertEq(expected = "1" :: "1" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(plainAt(1.0) :: triAt(1.0, 5.0, white()) :: Nil)))

    @Test
    def testTexturedShapesWithDifferentTintsAreSeparateUnits(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let items = texturedAt(1.0, red) :: texturedAt(2.0, white()) :: texturedAt(3.0, red) :: Nil;
        Assert.assertEq(expected = "c2" :: "1" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testPlainAndTexturedAreSeparateUnits(): Unit \ Assert =
        let items = plainAt(1.0) :: texturedAt(2.0, white()) :: plainAt(3.0) :: texturedAt(4.0, white()) :: Nil;
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testNormalMappedMaterialIsNotCombinable(): Unit \ Assert =
        let mapped = texturedAt(1.0, white()) |> (i -> Scene3d.withMaterial(textured() |> Scene3d.withNormalMap({ texture = "tex3d:n", strength = 1.0 }), i));
        Assert.assertFalse(Scene3d.StaticBatch.isCombinable(mapped))

    @Test
    def testPlainShapeIsCombinable(): Unit \ Assert =
        Assert.assertTrue(Scene3d.StaticBatch.isCombinable(plainAt(1.0)))

    @Test
    def testBlendedMaterialIsNotCombinable(): Unit \ Assert =
        Assert.assertFalse(Scene3d.StaticBatch.isCombinable(texturedAt(1.0, white()) |> (i -> Scene3d.withMaterial(textured() |> Scene3d.withAlphaBlend(true), i))))

    @Test
    def testPlainShapesWithAndWithoutUvsShareOneUnit(): Unit \ Assert =
        let withUv = Scene3d.meshInstance(Mesh3d.withBoxUvs(1.0, Scene3d.instanceFieldsOf(plainAt(1.0))#mesh), Mat4.identity());
        Assert.assertEq(expected = "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(withUv :: plainAt(2.0) :: Nil)))

    @Test
    def testPlainCombinedDropsUvs(): Unit \ Assert =
        let withUv = (side: Float64) -> Scene3d.meshInstance(Mesh3d.withBoxUvs(1.0, Scene3d.instanceFieldsOf(plainAt(side))#mesh), Mat4.identity());
        Assert.assertTrue(Option.isEmpty(Mesh3d.uvs(Scene3d.instanceFieldsOf(Scene3d.StaticBatch.combine(withUv(1.0) :: withUv(2.0) :: Nil))#mesh)))

    @Test
    def testTexturedShapesWithAndWithoutUvsAreSeparateUnits(): Unit \ Assert =
        let noUv = plainAt(1.0) |> Scene3d.withMaterial(textured());
        let items = noUv :: texturedAt(2.0, white()) :: (plainAt(3.0) |> Scene3d.withMaterial(textured())) :: texturedAt(4.0, white()) :: Nil;
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testMaterialParamsSplitUnits(): Unit \ Assert =
        let other = (side: Float64) -> texturedAt(side, white()) |> Scene3d.withMaterial(textured() |> Scene3d.withParams(Map#{ "k" => 2.0 }));
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(texturedAt(1.0, white()) :: other(2.0) :: texturedAt(3.0, white()) :: other(4.0) :: Nil)))

    @Test
    def testEmissionIntensitySplitsUnits(): Unit \ Assert =
        let bright = (side: Float64) -> texturedAt(side, white()) |> Scene3d.withMaterial(textured() |> Scene3d.withEmissionIntensity(3.0));
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(texturedAt(1.0, white()) :: bright(2.0) :: texturedAt(3.0, white()) :: bright(4.0) :: Nil)))

    @Test
    def testCutoutSplitsUnits(): Unit \ Assert =
        let cut = (side: Float64) -> texturedAt(side, white()) |> Scene3d.withMaterial(textured() |> Scene3d.withCutout(true));
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(texturedAt(1.0, white()) :: cut(2.0) :: texturedAt(3.0, white()) :: cut(4.0) :: Nil)))

    @Test
    def testCutoutThresholdSplitsUnits(): Unit \ Assert =
        let cut = (t: Float64, side: Float64) -> texturedAt(side, white()) |> Scene3d.withMaterial(textured() |> Scene3d.withAlphaCutoff(t));
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(cut(0.5, 1.0) :: cut(0.3, 2.0) :: cut(0.5, 3.0) :: cut(0.3, 4.0) :: Nil)))

    /// 補い（withDitherComplement）の物もつながず、そのまま描く。
    @Test
    def testComplementItemStaysSingle(): Unit \ Assert =
        Assert.assertEq(expected = "c2" :: "1" :: Nil,
            shapeOf(Scene3d.StaticBatch.planOf(plainAt(1.0) :: (plainAt(2.0) |> Scene3d.withDitherComplement(0.5)) :: plainAt(3.0) :: Nil)))

    /// 画素の模様で透かしかけの物（ditherOpacity が 1 でない）はつながず、そのまま描く。
    @Test
    def testDitheredItemStaysSingle(): Unit \ Assert =
        Assert.assertEq(expected = "c2" :: "1" :: Nil,
            shapeOf(Scene3d.StaticBatch.planOf(plainAt(1.0) :: (plainAt(2.0) |> Scene3d.withDitherOpacity(0.5)) :: plainAt(3.0) :: Nil)))

    @Test
    def testLightmappedShapeIsNotCombinable(): Unit \ Assert =
        let i = texturedAt(1.0, white());
        let f = Scene3d.instanceFieldsOf(i);
        let baked = Scene3d.meshInstance(Mesh3d.withUvs2(Mesh3d.uvs(f#mesh) |> Option.getWithDefault(Vector.empty()), f#mesh) |> Result.getWithDefault(f#mesh), f#world)
            |> Scene3d.withMaterial(textured()) |> Scene3d.withLightmap(Scene3d.lightmap("tex3d:lm"));
        Assert.assertFalse(Scene3d.StaticBatch.isCombinable(baked))

    @Test
    def testSkinWeightedShapeIsNotCombinable(): Unit \ Assert =
        let skin = { joints = Vector.repeat(12, 0), weights = Vector#{1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0} };
        let m = Mesh3d.fromArrays({ positions = Vector#{0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0}, normals = Vector#{0.0, 0.0, -1.0, 0.0, 0.0, -1.0, 0.0, 0.0, -1.0},
                                    colors = Vector.repeat(9, 1.0), indices = Vector#{0, 1, 2}, skin = Some(skin) });
        Assert.assertEq(expected = Ok(false), Result.map(mesh -> Scene3d.StaticBatch.isCombinable(Scene3d.meshInstance(mesh, Mat4.identity())), m))

    /// 頂点 count 個（3 の倍数）の、x にずらした三角形の並び（形の中身は x ごとに違う）。
    def bigAt(count: Int32, x: Float64): Scene3d.Instance3d =
        let positions = Vector.range(0, count * 3) |> Vector.map(k -> Int32.toFloat64(k) * 0.001 + (if (Int32.remainder(k, 3) == 0) x else 0.0));
        let mesh = Mesh3d.fromArrays({ positions = positions, normals = Vector.repeat(count * 3, 0.5), colors = Vector.repeat(count * 3, 1.0),
                                       indices = Vector.range(0, count), skin = None });
        match mesh {
            case Ok(m)  => Scene3d.meshInstance(m, Mat4.identity())
            case Err(e) => bug!(e)
        }

    @Test
    def testUnitOverTheVertexLimitIsSplit(): Unit \ Assert =
        let items = bigAt(3999, 0.0) :: bigAt(3999, 1.0) :: bigAt(3999, 2.0) :: bigAt(3999, 3.0) :: Nil;
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    // ── 並びの順 ──

    @Test
    def testCombineSitsAtItsFirstMember(): Unit \ Assert =
        let twice = plainAt(1.0);
        let again = Scene3d.meshInstance(Scene3d.instanceFieldsOf(twice)#mesh, Mat4.identity());
        let items = twice :: texturedAt(2.0, white()) :: plainAt(3.0) :: texturedAt(4.0, white()) :: again :: plainAt(5.0) :: Nil;
        Assert.assertEq(expected = "1" :: "c2" :: "c2" :: "1" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testCombineAllKeepsOneDrawnItemPerEntry(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(Scene3d.StaticBatch.combineAll(plainAt(1.0) :: plainAt(2.0) :: plainAt(3.0) :: Nil)))

    // ── つないだ形 ──

    def combined(items: List[Scene3d.Instance3d]): Scene3d.InstanceFields = Scene3d.instanceFieldsOf(Scene3d.StaticBatch.combine(items))

    @Test
    def testCombinedMeshHasEveryVertexAndIndex(): Unit \ Assert =
        let m = combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#mesh;
        Assert.assertEq(expected = (6, 2), (Mesh3d.vertexCount(m), Mesh3d.triangleCount(m)))

    @Test
    def testCombinedPositionsAreInWorld(): Unit \ Assert =
        let m = combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#mesh;
        Assert.assertEq(expected = Some(2.0), Vector.nth(9, Mesh3d.positions(m)))

    @Test
    def testSecondShapeIndicesPointPastTheFirst(): Unit \ Assert =
        let m = combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#mesh;
        Assert.assertEq(expected = Vector#{0, 1, 2, 3, 4, 5}, Mesh3d.indices(m))

    @Test
    def testIdentityBatchPreservesRoundedNormals(): Unit \ Assert =
        let normals = Vector#{0.0, 0.6, 0.80000003, 0.0, 0.6, 0.80000003, 0.0, 0.6, 0.80000003};
        let raw = Mesh3d.fromArrays({ positions = Vector#{0.0,0.0,0.0, 1.0,0.0,0.0, 0.0,1.0,0.0},
            normals = normals, colors = Vector#{1.0,1.0,1.0, 1.0,1.0,1.0, 1.0,1.0,1.0}, indices = Vector#{0,1,2}, skin = None });
        let item = match raw {
            case Ok(m) => Scene3d.meshInstance(m, Mat4.identity())
            case Err(reason) => bug!(reason)
        };
        Assert.assertEq(expected = Vector.append(normals,normals), Mesh3d.normals(combined(item :: item :: Nil)#mesh))

    @Test
    def testCombinedPlacementIsIdentity(): Unit \ Assert =
        Assert.assertEq(expected = Mat4.asRows(Mat4.identity()), Mat4.asRows(combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#world))

    @Test
    def testPlainTintIsBakedLinearlyIntoVertexColors(): Unit \ Assert =
        let half = Color.rgb(0.5, 0.5, 0.5);
        let items = triAt(1.0, 0.0, half) |> Scene3d.withTint(half) :: plainAt(2.0) :: Nil;
        let expected = Texture3d.linearToSrgb(Texture3d.srgbToLinear(0.5) * Texture3d.srgbToLinear(0.5));
        Assert.assertEq(expected = Some(expected), Vector.head(Mesh3d.colors(combined(items)#mesh)))

    @Test
    def testPlainCombinedTintIsWhite(): Unit \ Assert =
        let items = plainAt(1.0) |> Scene3d.withTint(Color.rgb(0.2, 0.3, 0.4)) :: plainAt(2.0) :: Nil;
        let t = combined(items)#tint;
        Assert.assertEq(expected = (1.0, 1.0, 1.0), (t#r, t#g, t#b))

    @Test
    def testTexturedKeepsTintOnThePlacement(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let t = combined(texturedAt(1.0, red) :: texturedAt(2.0, red) :: Nil)#tint;
        Assert.assertEq(expected = (1.0, 0.5, 0.5), (t#r, t#g, t#b))

    @Test
    def testTexturedKeepsVertexColorsUnbaked(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        Assert.assertEq(expected = Some(1.0), Vector.nth(1, Mesh3d.colors(combined(texturedAt(1.0, red) :: texturedAt(2.0, red) :: Nil)#mesh)))

    @Test
    def testTexturedCombinedKeepsUvs(): Unit \ Assert =
        Assert.assertTrue(Option.nonEmpty(Mesh3d.uvs(combined(texturedAt(1.0, white()) :: texturedAt(2.0, white()) :: Nil)#mesh)))

    @Test
    def testNormalsFollowTheRotation(): Unit \ Assert =
        let turned = Scene3d.meshInstance(Scene3d.instanceFieldsOf(plainAt(1.0))#mesh, Mat4.rotateY(3.141592653589793));
        let n = Mesh3d.normals(combined(turned :: plainAt(2.0) :: Nil)#mesh);
        let z = Vector.nth(2, n) |> Option.getWithDefault(0.0);
        let original = Vector.nth(2, Mesh3d.normals(Scene3d.instanceFieldsOf(plainAt(1.0))#mesh)) |> Option.getWithDefault(0.0);
        Assert.assertTrue(Float64.abs(z + original) < 1.0e-9)

    // ── 中身の鍵 ──

    @Test
    def testSameInputsGiveSameContentKey(): Unit \ Assert =
        let items = plainAt(1.0) :: plainAt(2.0) :: Nil;
        Assert.assertEq(expected = Mesh3d.contentHash(combined(items)#mesh), Mesh3d.contentHash(combined(items)#mesh))

    @Test
    def testMovedMemberChangesContentKey(): Unit \ Assert =
        let a = combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#mesh;
        let b = combined(plainAt(1.0) :: triAt(2.0, 7.0, white()) :: Nil)#mesh;
        Assert.assertFalse(Mesh3d.contentHash(a) == Mesh3d.contentHash(b))

    @Test
    def testPlainTintChangesContentKey(): Unit \ Assert =
        let a = combined(plainAt(1.0) :: plainAt(2.0) :: Nil)#mesh;
        let b = combined(plainAt(1.0) |> Scene3d.withTint(Color.rgb(0.5, 1.0, 1.0)) :: plainAt(2.0) :: Nil)#mesh;
        Assert.assertFalse(Mesh3d.contentHash(a) == Mesh3d.contentHash(b))

    // ── 頂点ごとの tint（Mesh3d.Internal.withVertexTintsOrBug）──

    def plainMesh(): Mesh3d.Mesh3d = Scene3d.instanceFieldsOf(plainAt(1.0))#mesh

    def tintsOf(r: Float64): Vector[Float64] = Vector#{r, 0.5, 0.25, r, 0.5, 0.25, r, 0.5, 0.25}

    @Test
    def testVertexTintsAreReadBack(): Unit \ Assert =
        Assert.assertEq(expected = (None, Some(tintsOf(0.75))),
            (Mesh3d.Internal.vertexTintsOf(plainMesh()), Mesh3d.Internal.vertexTintsOf(Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.75), plainMesh()))))

    @Test
    def testVertexTintsMakeDifferentContent(): Unit \ Assert =
        Assert.assertFalse(Mesh3d.isSameContent(plainMesh(), Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.75), plainMesh())))

    @Test
    def testDifferentVertexTintsMakeDifferentContent(): Unit \ Assert =
        Assert.assertFalse(Mesh3d.isSameContent(Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.75), plainMesh()), Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.5), plainMesh())))

    @Test
    def testSameVertexTintsMakeSameContent(): Unit \ Assert =
        Assert.assertTrue(Mesh3d.isSameContent(Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.75), plainMesh()), Mesh3d.Internal.withVertexTintsOrBug(tintsOf(0.75), plainMesh())))

    // ── 頂点の tint で繋ぐ（CombineMode の vertexTints）──

    def tintMode(): Scene3d.StaticBatch.CombineMode = { vertexTints = true, sharedShapes = false }

    def planWith(mode: Scene3d.StaticBatch.CombineMode, items: List[Scene3d.Instance3d]): Vector[PlanEntry] =
        let all = List.toVector(items);
        Scene3d.StaticBatch.planFromKeysWith(mode, Vector.map(Scene3d.StaticBatch.keysWith(mode), all), all)

    def combinedWith(items: List[Scene3d.Instance3d]): Scene3d.InstanceFields =
        Scene3d.instanceFieldsOf(Scene3d.StaticBatch.combineWith(tintMode(), items))

    @Test
    def testVertexTintsJoinTexturedTintsIntoOneUnit(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let items = texturedAt(1.0, red) :: texturedAt(2.0, white()) :: texturedAt(3.0, red) :: Nil;
        Assert.assertEq(expected = "c3" :: Nil, shapeOf(planWith(tintMode(), items)))

    @Test
    def testFalseFlagsKeepThePlan(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let items = texturedAt(1.0, red) :: texturedAt(2.0, white()) :: texturedAt(3.0, red) :: Nil;
        Assert.assertEq(expected = shapeOf(Scene3d.StaticBatch.planOf(items)), shapeOf(planWith({ vertexTints = false, sharedShapes = false }, items)))

    @Test
    def testMixedTintsGoToVerticesAndPlacementIsWhite(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let f = combinedWith(texturedAt(1.0, red) :: texturedAt(2.0, white()) :: Nil);
        let half = Texture3d.srgbToLinear(0.5);
        let expected = Vector#{1.0, half, half, 1.0, half, half, 1.0, half, half, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0};
        Assert.assertEq(expected = (Some(expected), (1.0, 1.0, 1.0)), (Mesh3d.Internal.vertexTintsOf(f#mesh), (f#tint#r, f#tint#g, f#tint#b)))

    @Test
    def testSameTintsKeepTheOldShape(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let f = combinedWith(texturedAt(1.0, red) :: texturedAt(2.0, red) :: Nil);
        Assert.assertEq(expected = (None, (1.0, 0.5, 0.5)), (Mesh3d.Internal.vertexTintsOf(f#mesh), (f#tint#r, f#tint#g, f#tint#b)))

    @Test
    def testVertexTintsKeepVertexColorsUnbaked(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        Assert.assertEq(expected = Some(1.0), Vector.nth(1, Mesh3d.colors(combinedWith(texturedAt(1.0, red) :: texturedAt(2.0, white()) :: Nil)#mesh)))

    @Test
    def testVertexTintsSplitContentKey(): Unit \ Assert =
        let red = Color.rgb(1.0, 0.5, 0.5);
        let blue = Color.rgb(0.5, 0.5, 1.0);
        let a = combinedWith(texturedAt(1.0, red) :: texturedAt(2.0, white()) :: Nil)#mesh;
        let b = combinedWith(texturedAt(1.0, blue) :: texturedAt(2.0, white()) :: Nil)#mesh;
        Assert.assertFalse(Mesh3d.contentHash(a) == Mesh3d.contentHash(b))

    @Test
    def testPlainItemsStillBakeWithVertexTints(): Unit \ Assert =
        let half = Color.rgb(0.5, 0.5, 0.5);
        let f = combinedWith(triAt(1.0, 0.0, half) |> Scene3d.withTint(half) :: plainAt(2.0) :: Nil);
        Assert.assertEq(expected = None, Mesh3d.Internal.vertexTintsOf(f#mesh))

    // ── 2 回以上使う小さな形も繋ぐ（CombineMode の sharedShapes）──

    def sharedMode(): Scene3d.StaticBatch.CombineMode = { vertexTints = false, sharedShapes = true }

    /// 形 mesh を xs の位置に置いた物。
    def placedAt(mesh: Mesh3d.Mesh3d, xs: List[Float64]): List[Scene3d.Instance3d] =
        xs |> List.map(x -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0))))

    @Test
    def testSharedSmallShapeIsCombined(): Unit \ Assert =
        let items = placedAt(plainMesh(), 1.0 :: 2.0 :: 3.0 :: Nil) ::: plainAt(5.0) :: Nil;
        Assert.assertEq(expected = "c4" :: Nil, shapeOf(planWith(sharedMode(), items)))

    @Test
    def testSharedShapeStaysInstancedWithoutTheFlag(): Unit \ Assert =
        let items = placedAt(plainMesh(), 1.0 :: 2.0 :: 3.0 :: Nil) ::: plainAt(5.0) :: Nil;
        Assert.assertEq(expected = "1" :: "1" :: "1" :: "1" :: Nil, shapeOf(planWith({ vertexTints = false, sharedShapes = false }, items)))

    /// 使う回数 × 頂点の数が 4096 以下の形は繋ぎ、超える形は繋がない（頂点 1365 × 3 回 = 4095・1368 × 3 回 = 4104）。
    @Test
    def testSharedShapeLimitIsUsesTimesVertices(): Unit \ Assert =
        let mesh = (count: Int32) -> Scene3d.instanceFieldsOf(bigAt(count, 0.0))#mesh;
        let inside = placedAt(mesh(1365), 1.0 :: 2.0 :: 3.0 :: Nil);
        let outside = placedAt(mesh(1368), 1.0 :: 2.0 :: 3.0 :: Nil);
        Assert.assertEq(expected = ("c3" :: Nil, "1" :: "1" :: "1" :: Nil), (shapeOf(planWith(sharedMode(), inside)), shapeOf(planWith(sharedMode(), outside))))

    /// 2 回使う頂点 2046 の形（4092）は繋ぐ。
    @Test
    def testSharedShapeUsedTwiceUnderTheLimit(): Unit \ Assert =
        let mesh = Scene3d.instanceFieldsOf(bigAt(2046, 0.0))#mesh;
        Assert.assertEq(expected = "c2" :: Nil, shapeOf(planWith(sharedMode(), placedAt(mesh, 1.0 :: 2.0 :: Nil))))

    // ── 鍵の同じ違う中身（make hash-collide-check で鍵を絞ると、ここでぶつかる）──

    /// 色 k の材質（木が k ごとに違う）。
    def solidMaterial(k: Int32): Scene3d.Material3d =
        Scene3d.material({ name = "collide:${k}", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(Int32.toFloat64(k) / 20.0, 0.5, 0.5)), alpha = ShaderDoc.Field.Const(1.0) }) })

    def specNameOf(i: Scene3d.Instance3d): String =
        Scene3d.instanceFieldsOf(i)#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#spec#name) |> Option.getWithDefault("-")

    /// 木の違う材質 18 個に 2 つずつ、1 回しか使わない形を置くと、材質ごとに 1 つずつつなぎ、つないだ物の材質はどれも 1 つ。
    @Test
    def testEveryMaterialTreeBecomesItsOwnCombine(): Unit \ Assert =
        let items = List.range(0, 36) |> List.map(k -> triAt(1.0 + Int32.toFloat64(k) * 0.1, 0.0, white()) |> Scene3d.withMaterial(solidMaterial(k / 2)));
        let plan = Scene3d.StaticBatch.planOf(items) |> Vector.toList;
        let namesOf = (e: PlanEntry) -> match e {
            case PlanEntry.Single(i)     => specNameOf(i) :: Nil
            case PlanEntry.Combine(list) => List.map(specNameOf, list) |> List.distinct
        };
        Assert.assertEq(expected = (List.repeat(18, "c2"), List.range(0, 18) |> List.map(k -> "collide:${k}" :: Nil)),
            (shapeOf(List.toVector(plan)), List.map(namesOf, plan)))

    // ── ベイクした影の 2 本目の uv ──

    /// texturedAt の形に、ベイクした影の鍵 key の 2 本目の uv（頂点 i が (base + i, base + i)）を付けた物。
    def maskedAt(side: Float64, key: String, base: Float64): Scene3d.Instance3d =
        let i = texturedAt(side, white());
        let f = Scene3d.instanceFieldsOf(i);
        let count = Mesh3d.vertexCount(f#mesh);
        let uvs = Vector.range(0, count * 2) |> Vector.map(k -> base + Int32.toFloat64(k / 2));
        match Mesh3d.Internal.withShadowmaskUvs(key, uvs, f#mesh) {
            case Ok(m)  => Scene3d.meshInstance(m, f#world) |> Scene3d.withMaterial(textured())
            case Err(e) => bug!(e)
        }

    @Test
    def testBakedAndUnbakedAreSeparateUnits(): Unit \ Assert =
        let items = maskedAt(1.0, "k", 0.0) :: texturedAt(2.0, white()) :: maskedAt(3.0, "k", 10.0) :: texturedAt(4.0, white()) :: Nil;
        Assert.assertEq(expected = "c2" :: "c2" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testDifferentBakedShadowsAreSeparateUnits(): Unit \ Assert =
        let items = maskedAt(1.0, "a", 0.0) :: maskedAt(2.0, "b", 0.0) :: maskedAt(3.0, "a", 10.0) :: Nil;
        Assert.assertEq(expected = "c2" :: "1" :: Nil, shapeOf(Scene3d.StaticBatch.planOf(items)))

    @Test
    def testCombinedBakedShapeKeepsTheSecondUvsInOrder(): Unit \ Assert =
        let combined = Scene3d.StaticBatch.combine(maskedAt(1.0, "k", 0.0) :: maskedAt(3.0, "k", 10.0) :: Nil);
        Assert.assertEq(expected = Some(Vector#{0.0, 0.0, 1.0, 1.0, 2.0, 2.0, 10.0, 10.0, 11.0, 11.0, 12.0, 12.0}), Mesh3d.uvs2(Scene3d.instanceFieldsOf(combined)#mesh))

    @Test
    def testCombinedBakedShapeKeepsTheBakedShadowKey(): Unit \ Assert =
        let combined = Scene3d.StaticBatch.combine(maskedAt(1.0, "k", 0.0) :: maskedAt(3.0, "k", 10.0) :: Nil);
        Assert.assertEq(expected = Some("k"), Mesh3d.Internal.shadowmaskOf(Scene3d.instanceFieldsOf(combined)#mesh))

    @Test
    def testCombinedUnbakedShapeHasNoSecondUvs(): Unit \ Assert =
        let combined = Scene3d.StaticBatch.combine(texturedAt(1.0, white()) :: texturedAt(3.0, white()) :: Nil);
        Assert.assertEq(expected = None, Mesh3d.uvs2(Scene3d.instanceFieldsOf(combined)#mesh))
}
