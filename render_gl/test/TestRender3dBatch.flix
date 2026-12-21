// 同じ形と材質の物の batch（Render3d.Batch）の分け方と、1 体ごとの値の詰め方（Render3d.InstanceValues）。GL を呼ばずに決まる所。
mod Render3d.TestBatch {
    import java.nio.FloatBuffer
    use Render3d.Batch.{BatchKey, batchKeyOf, batchOf, groupByTextures, groupInOrder, shapeBatches}
    use Render3d.DrawMode
    use Render3d.FakeGl.{poseAt}
    use Render3d.InstanceValues.{PackMode, numberBatch, packDraw}
    use Render3d.GlRows.Instancing.{rowsFor}

    def triangle(side: Float64): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(side, 0.0, 0.0) :: Vec3.v3(0.0, side, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def drawOf(placed: Scene3d.Instance3d, culled: Bool): Render3d.MeshDraw =
        { fields = Scene3d.instanceFieldsOf(placed), pose = None, poseRow = 0, culled = culled }

    def plainDraw(side: Float64, culled: Bool): Render3d.MeshDraw =
        drawOf(Scene3d.meshInstance(triangle(side), Mat4.identity()), culled)

    def solidMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "batch", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.5, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def solidFields(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(solidMaterial())

    def plainKind(): Render3d.ProgramKey.ProgramKind =
        Render3d.TestKind.pack({ skinned = false, uv = false, normalMap = false, lightmap = false, blend = false, doubleSided = false, coverage = false, metallicRoughness = false, screenAoOnBlend = false, materialOcclusion = false, wind = false, normalLayers = false, opaqueCopy = false, screenReflections = false, thinSheet = false, transmissionFresnel = false, clearcoat = false, vertexTint = false, bumpField = false, variant = { pointShadows = false, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false } })

    def surfaceKey(m: Scene3d.MaterialFields, kind: Render3d.ProgramKey.ProgramKind): Option[BatchKey] =
        batchKeyOf(DrawMode.Instanced, plainDraw(1.0, false), Some((m, kind)))

    def keyOf(m: Scene3d.MaterialFields): Option[BatchKey] = surfaceKey(m, plainKind())

    /// emissionIntensity の違う材質は同じ鍵。
    @Test
    def testEmissionIntensityStaysInOneBatch(): Unit \ Assert =
        Assert.assertTrue(keyOf(solidFields()) == keyOf(Scene3d.materialFieldsOf(solidMaterial() |> Scene3d.withEmissionIntensity(6.0))))

    /// tint の違う物は同じ鍵。
    @Test
    def testTintStaysInOneBatch(): Unit \ Assert =
        let tinted = drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withTint({ r = 1.0, g = 0.0, b = 0.0 }), false);
        Assert.assertTrue(batchKeyOf(DrawMode.Instanced, plainDraw(1.0, false), None) == batchKeyOf(DrawMode.Instanced, tinted, None))

    /// 形の違う物はバケツで分かれる。
    @Test
    def testDifferentMeshSplits(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, List.length(shapeBatches(DrawMode.Instanced, plainDraw(1.0, false) :: plainDraw(2.0, false) :: Nil)))

    /// 骨つきの物は骨の無い物と違う鍵。
    @Test
    def testSkinnedSplits(): Unit \ Assert =
        let posed = { pose = Some(poseAt(1.0)) | plainDraw(1.0, false) };
        Assert.assertTrue(batchKeyOf(DrawMode.Instanced, posed, None) != batchKeyOf(DrawMode.Instanced, plainDraw(1.0, false), None))

    /// mip のレベルの数の上限の違う材質は違う鍵（batch の頭の材質の上限で全部を描かない）。
    @Test
    def testMaxMipLevelsSplits(): Unit \ Assert =
        Assert.assertTrue(keyOf(Scene3d.materialFieldsOf(solidMaterial() |> Scene3d.withMaxMipLevels(5))) != keyOf(solidFields()))

    @Test
    def testOpaqueProgramUsesSeparateCacheEntry(): Unit \ Assert =
        let base = plainKind();
        let solid = Render3d.ProgramKey.withoutDiscard(base);
        let key = k -> Render3d.ProgramKey.materialKey(solidFields(), k);
        let template = k -> Render3d.ShaderSourceKey.toKeyString(Render3d.ShaderSourceKey.MaterialFragmentTemplate(k, true));
        Assert.assertTrue(template(base) != template(solid) and key(base) != key(solid) and key(solid) == key(Render3d.ProgramKey.withoutDiscard(solid)))

    @Test
    def testLaterCutoutAndFadingInstancesKeepDiscard(): Unit \ Assert =
        let mesh = Scene3d.meshInstance(triangle(1.0), Mat4.identity());
        let a = Scene3d.withMaterial(solidMaterial(), mesh);
        let b = Scene3d.withMaterial(Scene3d.withCutout(true, solidMaterial()), mesh);
        let eligible = Render3d.WebGpuRenderer.canSkipDiscard;
        Assert.assertEq(expected = (true, false, false), (eligible(a :: Nil), eligible(a :: b :: Nil), eligible(a :: Scene3d.withDitherOpacity(0.5, a) :: Nil)))

    /// cutout の違う材質は違う鍵。
    @Test
    def testCutoutSplits(): Unit \ Assert =
        Assert.assertTrue(keyOf({ cutout = true | solidFields() }) != keyOf({ cutout = false | solidFields() }))

    /// cutout のしきい値の違う材質は違う鍵（0.3 と 0.5）。
    @Test
    def testCutoutThresholdSplits(): Unit \ Assert =
        Assert.assertTrue(keyOf({ cutout = true, cutoutThreshold = 0.3 | solidFields() }) != keyOf({ cutout = true, cutoutThreshold = 0.5 | solidFields() }))

    /// params の違う材質は違う鍵。
    @Test
    def testParamsSplit(): Unit \ Assert =
        Assert.assertTrue(keyOf({ params = Map#{ "a" => 1.0 } | solidFields() }) != keyOf({ params = Map#{ "a" => 2.0 } | solidFields() }))

    /// wrap の違う材質は違う鍵。
    @Test
    def testWrapSplits(): Unit \ Assert =
        Assert.assertTrue(keyOf({ wrap = Scene3d.Wrap.Clamp | solidFields() }) != keyOf({ wrap = Scene3d.Wrap.Repeat | solidFields() }))

    /// 法線マップの絵の名前の違う材質は違う鍵。
    @Test
    def testNormalNameSplits(): Unit \ Assert =
        let bumped = (name: String) -> keyOf({ normalMap = Some({ texture = name, strength = 1.0 }) | solidFields() });
        Assert.assertTrue(bumped("a") != bumped("b"))

    /// 高さマップの深さが違う材質を分ける。
    @Test
    def testHeightDepthSplits(): Unit \ Assert =
        let raised = (d: Float64) -> keyOf({ normalMap = Some({ texture = "n", strength = 1.0 }), heightDepth = d | solidFields() });
        Assert.assertTrue(raised(0.04) != raised(0.01))

    /// 法線マップの強さの違う材質は違う鍵。
    @Test
    def testNormalStrengthSplits(): Unit \ Assert =
        let bumped = (s: Float64) -> keyOf({ normalMap = Some({ texture = "n", strength = s }) | solidFields() });
        Assert.assertTrue(bumped(1.0) != bumped(0.5))

    /// プログラムの版の欄（skinned・uv・normalMap・doubleSided・coverage・metallicRoughness）は、どの 2 つも違う鍵になる。
    @Test
    def testEveryProgramKindFieldSplits(): Unit \ Assert =
        let base = plainKind();
        let kinds = base :: Render3d.TestKind.pack({ skinned = true | Render3d.TestKind.unpack(base) }) :: Render3d.TestKind.pack({ uv = true | Render3d.TestKind.unpack(base) }) :: Render3d.TestKind.pack({ normalMap = true | Render3d.TestKind.unpack(base) }) :: Render3d.TestKind.pack({ doubleSided = true | Render3d.TestKind.unpack(base) }) :: Render3d.TestKind.pack({ coverage = true | Render3d.TestKind.unpack(base) }) :: Render3d.TestKind.pack({ metallicRoughness = true | Render3d.TestKind.unpack(base) }) :: Nil;
        Assert.assertEq(expected = 7, kinds |> List.map(k -> surfaceKey(solidFields(), k)) |> List.toSet |> Set.size)

    /// 半透明の物は batch にしない。
    @Test
    def testBlendedStaysAlone(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(keyOf({ blend = true | solidFields() })))

    /// lightmap つきの版は batch にしない。
    @Test
    def testLightmappedStaysAlone(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(surfaceKey(solidFields(), Render3d.TestKind.pack({ lightmap = true | Render3d.TestKind.unpack(plainKind()) }))))

    /// OneByOne は全部の物を batch にしない。
    @Test
    def testOneByOneHasNoKey(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(batchKeyOf(DrawMode.OneByOne, plainDraw(1.0, false), None)))

    /// batch の中は来た順・batch どうしは頭の物が来た順。鍵の無い物は 1 体の batch。
    @Test
    def testGroupsKeepFirstSeenOrder(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (2 :: 2 :: Nil) :: (1 :: 1 :: 1 :: Nil) :: (3 :: Nil) :: (0 :: Nil) :: (0 :: Nil) :: Nil,
            groupInOrder(_ -> "", x -> if (x == 0) None else Some(x), 2 :: 1 :: 2 :: 3 :: 1 :: 1 :: 0 :: 0 :: Nil))

    /// 同じ鍵でもバケツの字が違えば別の batch。
    @Test
    def testBucketSplitsSameKey(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, List.length(groupInOrder(x -> Int32.toString(x), _ -> Some(0), 1 :: 2 :: 1 :: Nil)))

    /// 形 X・Y・X は、X の 2 体・Y の 1 体の順に描く（同じ深さの面の勝ち方はこの順で決まる）。
    @Test
    def testShapesXyxDrawXxThenY(): Unit \ {Assert, IO} =
        let x = plainDraw(1.0, false);
        let y = plainDraw(2.0, false);
        Assert.assertEq(expected = (Mesh3d.contentHash(x#fields#mesh), 2) :: (Mesh3d.contentHash(y#fields#mesh), 1) :: Nil,
            shapeBatches(DrawMode.Instanced, x :: y :: x :: Nil) |> List.map(b -> (Mesh3d.contentHash(b#head#fields#mesh), b#count)))

    /// 絵の名前だけが違う材質は別の batch で、同じ名前の物は同じ batch。
    @Test
    def testTextureNamesSplitInsideOneKey(): Unit \ {Assert, IO} =
        let fieldsOf = (name: String) -> Some(Scene3d.materialFieldsOf(Scene3d.texturedMaterial(name, ShaderDoc.FilterMode.Nearest)));
        Assert.assertEq(expected = 2 :: 1 :: Nil,
            groupByTextures(identity, fieldsOf("a") :: fieldsOf("b") :: fieldsOf("a") :: Nil) |> List.map(List.length))

    /// 同じ材質の値の物は木を辿らず 1 つの batch。材質の無い物も 1 つの batch。
    @Test
    def testSameMaterialValueIsOneGroup(): Unit \ {Assert, IO} =
        let shared = Some(solidFields());
        Assert.assertEq(expected = (1, 1), (List.length(groupByTextures(identity, shared :: shared :: Nil)), List.length(groupByTextures(identity, None :: None :: Nil))))

    /// 間引いた物は batch の描く物に入らず、頭の物としては残る。
    @Test
    def testCulledDrawIsNotInBatch(): Unit \ Assert =
        let hidden = plainDraw(1.0, true);
        let batch = batchOf(hidden, hidden :: plainDraw(1.0, false) :: Nil);
        Assert.assertEq(expected = (1, 1, true), (batch#count, List.length(batch#draws), batch#head#culled))

    /// 全部間引いた batch は描く物が 0 で残る（形の使った記録を付けるため）。
    @Test
    def testAllCulledBatchRemainsEmpty(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 0 :: Nil, shapeBatches(DrawMode.Instanced, plainDraw(1.0, true) :: plainDraw(1.0, true) :: Nil) |> List.map(b -> b#count))

    // ── 1 体ごとの値 ──

    def scratch(): Array[Float32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.repeat(Global, 32, 0.0f32)
    }

    def packed(mode: PackMode, d: Render3d.MeshDraw): FloatBuffer \ IO =
        let out = FloatBuffer.allocate(32);
        packDraw(out, scratch(), mode, d);
        out

    /// 回した上に軸ごとに違う倍率の world（行列が対称でない）。
    def stretched(): Mat4.Mat4 =
        Transform3d.toMat4({ yaw = 0.7, scale = Vec3.v3(2.0, 3.0, 4.0) | Transform3d.of(Vec3.v3(3.0, 0.0, 0.0)) })

    /// world は 0 個目から列の順。
    @Test
    def testPackPutsWorldColumns(): Unit \ {Assert, IO} =
        let columns = Mat4.toColumns(stretched());
        let out = packed(PackMode.Lit, drawOf(Scene3d.meshInstance(triangle(1.0), stretched()), false));
        Assert.assertEq(expected = (RenderUtil.f32(Vector.get(2, columns)), RenderUtil.f32(Vector.get(8, columns)), 3.0f32), (out.get(2), out.get(8), out.get(12)))

    /// 法線の行列の列は 16・20・24 個目から（行と列を取り違えると値が変わる世界で見る）。
    @Test
    def testPackPutsNormalColumns(): Unit \ {Assert, IO} =
        let n = Mat4.toColumns(Mat4.normalMatrix(stretched()));
        let at = i -> RenderUtil.f32(Vector.get(i, n));
        let out = packed(PackMode.Lit, drawOf(Scene3d.meshInstance(triangle(1.0), stretched()), false));
        Assert.assertEq(expected = (true, at(2), at(8), at(6)), (at(2) != at(8), out.get(18), out.get(24), out.get(22)))

    /// emissionIntensity は 19 個目（材質の無い物は 1）。
    @Test
    def testPackPutsEmissionIntensity(): Unit \ {Assert, IO} =
        let d = drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withMaterial(solidMaterial() |> Scene3d.withEmissionIntensity(6.0)), false);
        Assert.assertEq(expected = (6.0f32, 1.0f32), (packed(PackMode.Lit, d).get(19), packed(PackMode.Lit, plainDraw(1.0, false)).get(19)))

    /// 姿勢の行は 23 個目で、影の道でも入る。
    @Test
    def testPackPutsPoseRowInBothModes(): Unit \ {Assert, IO} =
        let d = { poseRow = 5 | plainDraw(1.0, false) };
        Assert.assertEq(expected = (5.0f32, 5.0f32), (packed(PackMode.Lit, d).get(23), packed(PackMode.ShadowDepth, d).get(23)))

    /// tint は 28 個目から線形の量で入る（白は 1）。
    @Test
    def testPackPutsLinearTint(): Unit \ {Assert, IO} =
        let c = Texture3d.srgbToLinearColor({ r = 0.5, g = 1.0, b = 0.0 });
        let d = drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withTint({ r = 0.5, g = 1.0, b = 0.0 }), false);
        Assert.assertEq(expected = (RenderUtil.f32(c#r), 1.0f32, 0.0f32), { let out = packed(PackMode.Lit, d); (out.get(28), out.get(29), out.get(30)) })

    /// 補い（withDitherComplement）の 1 超の値も丸めず 31 個目に入る。
    @Test
    def testPackCarriesComplementUnrounded(): Unit \ {Assert, IO} =
        let d = drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withDitherComplement(0.5), false);
        Assert.assertEq(expected = 1.5f32, packed(PackMode.Lit, d).get(31))

    /// 画素の模様で残す割合は 31 個目に入る（既定は 1）。
    @Test
    def testPackPutsDitherOpacity(): Unit \ {Assert, IO} =
        let d = drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withDitherOpacity(0.25), false);
        Assert.assertEq(expected = (0.25f32, 1.0f32), (packed(PackMode.Lit, d).get(31), packed(PackMode.Lit, plainDraw(1.0, false)).get(31)))

    /// 前の物が透かしかけでも、次の物の 31 個目はその物の割合で書き直す（scratch を使い回しても前の値が残らない）。
    @Test
    def testPackOverwritesDitherOpacityOfPreviousDraw(): Unit \ {Assert, IO} =
        let s = scratch();
        let out = FloatBuffer.allocate(64);
        packDraw(out, s, PackMode.Lit, drawOf(Scene3d.meshInstance(triangle(1.0), Mat4.identity()) |> Scene3d.withDitherOpacity(0.25), false));
        packDraw(out, s, PackMode.Lit, plainDraw(1.0, false));
        Assert.assertEq(expected = 1.0f32, out.get(63))

    /// 1 体は 32 個。
    @Test
    def testPackWritesOneInstanceWidth(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (32, 32), (packed(PackMode.Lit, plainDraw(1.0, false)).position(), packed(PackMode.ShadowDepth, plainDraw(1.0, false)).position()))

    /// テクスチャの幅は 1 体の幅で割り切れる（1 体が行をまたがない）。
    @Test
    def testInstanceDoesNotCrossRows(): Unit \ Assert =
        Assert.assertEq(expected = 0, Int32.remainder(Render3dGlsl.dataTextureWidth(), Render3dGlsl.texelsPerInstance()))

    /// 行の数は 1 行の体の数で切り上げる。
    @Test
    def testRowsRoundUp(): Unit \ Assert =
        let perRow = Render3dGlsl.instancesPerRow();
        Assert.assertEq(expected = (1, 1, 2), (rowsFor(1), rowsFor(perRow), rowsFor(perRow + 1)))

    /// batch の番号は next から続き、入り切らない物は描く物の数から落ちる。
    @Test
    def testNumberingStopsAtCapacity(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let out = FloatBuffer.allocate(32 * 4);
        let next = Array#{0} @ Global;
        let three = batchOf(plainDraw(1.0, false), List.repeat(3, plainDraw(1.0, false)));
        let first = numberBatch(out, scratch(), 4, next, PackMode.Lit, three);
        let second = numberBatch(out, scratch(), 4, next, PackMode.Lit, three);
        Assert.assertEq(expected = (0, 3, 3, 1, 4), (first#first, first#count, second#first, second#count, Array.get(0, next)))
    }

    /// bumpField の strength が違っても shaderHash（プログラム鍵）は同一だが、BatchKey は別になる（instanced draw で先頭の値に上書きされない）。
    @Test
    def testBumpFieldStrengthSharesShaderHashButSplitsBatchKey(): Unit \ Assert =
        let h = ShaderDoc.Field.Fbm({ octaves = 2, scale = 4.0, seed = 7 });
        let m1 = Scene3d.materialFieldsOf(Scene3d.solidMaterial(Color.rgb(0.5, 0.5, 0.5)) |> Scene3d.withBumpField(h, 0.1));
        let m2 = Scene3d.materialFieldsOf(Scene3d.solidMaterial(Color.rgb(0.5, 0.5, 0.5)) |> Scene3d.withBumpField(h, 0.4));
        let k = Render3d.TestKind.pack({ bumpField = true | Render3d.TestKind.unpack(plainKind()) });
        let draw = plainDraw(1.0, false);
        Assert.assertEq(
            expected = (true, false),
            (force m1#shaderHash == force m2#shaderHash,
             batchKeyOf(DrawMode.Instanced, draw, Some((m1, k))) == batchKeyOf(DrawMode.Instanced, draw, Some((m2, k)))))

    /// bumpField 有効版の WGSL / GLSL に uBumpStrength が生成される。
    @Test
    def testBumpFieldGeneratesUBumpStrengthInGlslAndWgsl(): Unit \ Assert =
        let h = ShaderDoc.Field.Const(0.5);
        let m = Scene3d.materialFieldsOf(Scene3d.solidMaterial(Color.rgb(0.5, 0.5, 0.5)) |> Scene3d.withBumpField(h, 0.2));
        let k = Render3d.TestKind.pack({ bumpField = true | Render3d.TestKind.unpack(plainKind()) });
        let glsl = Render3dGlsl.materialFragmentSource(ShaderGen.compile3dWithBump(m#spec, m#emission, m#metallicRoughnessShade, m#bumpField, false, false, false), k);
        let wgsl = Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3dWithBump(m#spec, m#emission, m#metallicRoughnessShade, m#bumpField, false, 1, false, false), k);
        Assert.assertEq(expected = (true, true), (String.contains(substr = "uBumpStrength", glsl), String.contains(substr = "uBumpStrength", wgsl)))
}
