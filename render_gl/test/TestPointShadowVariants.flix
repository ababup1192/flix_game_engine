// 点光源の影（+ps）と Physical の光（+pu）の変種のプログラム: 既定の GLSL・WGSL の字が変わらないこと・変種の鍵と字・uniform の入れ方・atlas の pass。
mod Render3d.TestPointShadowVariants {
    import java.security.MessageDigest
    import java.util.HexFormat
    use Render3d.FakeGl.{cmdOf, freshRecorded, freshState, paint, paintWithChars, recordingGl, sceneOf, timesCalled}

    def sha256(text: String): String = unsafe IO {
        HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(String.toBytes(text)))
    }

    def solidGlsl(): ShaderGen.MaterialGlsl =
        { uniforms = "uniform float uTime;\n", functions = "void materialEval(out vec4 albedo, out vec3 emission) {}\n",
          paramNames = Nil, texReads = Nil, cutoutAlpha = "albedo.a" }

    def solidWgsl(): ShaderGen.Wgsl.MaterialWgsl =
        { declarations = "", functions = "fn materialEval(vUv: vec2f, vWorld: vec3f, vNormal: vec3f, vColor: vec3f) -> SgMaterial {}\n",
          slots = Nil, paramNames = Nil, texReads = Nil, cutoutAlpha = "albedo.a" }

    def bits(n: Int32): List[List[Bool]] =
        if (n <= 0) Nil :: Nil
        else bits(n - 1) |> List.flatMap(rest -> (false :: rest) :: (true :: rest) :: Nil)

    def kindOf(b: List[Bool]): Render3d.ProgramKey.ProgramKind =
        let at = (i: Int32) -> List.nth(i, b) |> Option.getWithDefault(false);
        Render3d.TestKind.pack({ skinned = false, uv = at(0), normalMap = at(1), lightmap = at(2), blend = at(3), doubleSided = at(4), coverage = at(5),
          metallicRoughness = at(6), screenAoOnBlend = false, materialOcclusion = false, wind = false, normalLayers = false, opaqueCopy = false, screenReflections = false, thinSheet = false, transmissionFresnel = false, clearcoat = false, vertexTint = false, bumpField = false, variant = { pointShadows = false, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false } })

    def defaultGlsl(): String =
        Render3dGlsl.lightSource() + Render3dGlsl.litFragmentSource() + Render3dGlsl.billboardFragmentSource() +
        Render3dGlsl.metallicRoughnessSource() + Render3dGlsl.lightmapLightSource() +
        (bits(7) |> List.map(b -> Render3dGlsl.materialFragmentSource(solidGlsl(), kindOf(b))) |> String.flatten)

    def defaultWgsl(): String =
        Render3dWgsl.lightSource() + Render3dWgsl.litFragmentSource() + Render3dWgsl.billboardFragmentSource() +
        Render3dWgsl.metallicRoughnessSource() + Render3dWgsl.sceneDeclarations() +
        (bits(7) |> List.map(b -> Render3dWgsl.materialFragmentSource(solidWgsl(), kindOf(b))) |> String.flatten)

    @Test
    def testDefaultGlslIsUnchanged(): Unit \ Assert =
        Assert.assertEq(expected = "67ca15e3c9016846c4eaa9baf9b5a30c0e37830d2c0a0ab3c6a14a0f6697f8fe", sha256(defaultGlsl()))

    @Test
    def testDefaultWgslIsUnchanged(): Unit \ Assert =
        Assert.assertEq(expected = "8a7e75b61876c77adb26105db38f181bbe8b7f8f4bb663f84ec0a8c823f2c526", sha256(defaultWgsl()))

    @Test
    def testParallaxRequiresNormalUvAndOpaque(): Unit \ Assert =
        let base = kindOf(Nil);
        let normal = Render3d.TestKind.pack({ uv = true, normalMap = true | Render3d.TestKind.unpack(base) });
        let fragment = k -> Render3dWgsl.materialFragmentSource(solidWgsl(), k);
        let containsRay = k -> String.contains(substr = "if (r3dDraw.uHeightDepth > 0.0)", fragment(k));
        Assert.assertTrue(containsRay(normal));
        Assert.assertTrue(String.contains(substr = "materialEval(pomUv,", fragment(normal)));
        let src = fragment(normal);
        Assert.assertTrue(String.contains(substr = "let albedo = material.albedo;", src));
        Assert.assertTrue(String.contains(substr = "best = score; pomIndex = i;", src));
        Assert.assertTrue(not String.contains(substr = "pomIndex = i;", fragment(base)));
        Assert.assertTrue(String.contains(substr = "r3d_sunLit *= 1.0 - pomBlocked", src));
        Assert.assertTrue(String.contains(substr = "r3d_pom.y", src));
        Assert.assertTrue(String.contains(substr = "i == i32(r3d_pom.x)", src));
        Assert.assertTrue(not containsRay(base));
        Assert.assertTrue(not containsRay(Render3d.TestKind.pack({ blend = true | Render3d.TestKind.unpack(normal) })));
        Assert.assertTrue(not containsRay(Render3d.TestKind.pack({ normalLayers = true | Render3d.TestKind.unpack(normal) })))

    // ── 変種の鍵と字（GL）──

    def has(part: String, s: String): Bool = String.contains(substr = part, s)

    def shadowed(): Render3d.ProgramKey.ShaderVariant = { pointShadows = true, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false }

    def physical(): Render3d.ProgramKey.ShaderVariant = { pointShadows = false, physicalUnits = true, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false }

    def plainKind(): Render3d.ProgramKey.ProgramKind = kindOf(Nil)

    def keyPrefix(kind: Render3d.ProgramKey.ProgramKind): String =
        let key = Render3d.ProgramKey.materialKey(Scene3d.materialFieldsOf(Scene3d.texturedMaterial("tex3d:a", ShaderDoc.FilterMode.Linear)), kind);
        String.takeWhile(c -> c != ':', key)

    @Test
    def testVariantKeysAppendPsAndPu(): Unit \ Assert =
        Assert.assertEq(expected = "3d" :: "3d+ps" :: "3d+pu" :: "3d+ps+pu" :: Nil,
            keyPrefix(plainKind()) :: keyPrefix(Render3d.TestKind.pack({ variant = { pointShadows = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) })) :: keyPrefix(Render3d.TestKind.pack({ variant = { physicalUnits = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) }))
                :: keyPrefix(Render3d.TestKind.pack({ variant = { pointShadows = true, physicalUnits = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) })) :: Nil)

    @Test
    def testPointShadowMaterialFillsPointLitBeforeLight(): Unit \ Assert =
        let source = Render3dGlsl.materialFragmentSource(solidGlsl(), Render3d.TestKind.pack({ variant = { pointShadows = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) }));
        let fill = String.indexOf(substr = "    r3d_pointShadowsAt(vWorld, normalize(vNormal), n);\n", source) |> Option.getWithDefault(-1);
        let light = String.indexOf(substr = "    vec3 light = lightAt(vWorld, n);\n", source) |> Option.getWithDefault(-1);
        Assert.assertTrue(fill >= 0 and fill < light)

    /// ベイクした影の変種（+ps+smask）の材質。
    def bakedKind(): Render3d.ProgramKey.ProgramKind = Render3d.TestKind.pack({ uv = true, variant = { pointShadows = true, bakedShadows = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) })

    @Test
    def testBakedMaterialFillsPointLitFromTheBakedAtlasBeforeLight(): Unit \ Assert =
        let source = Render3dGlsl.materialFragmentSource(solidGlsl(), bakedKind());
        let fill = String.indexOf(substr = "    r3d_pointShadowsBaked(vWorld, normalize(vNormal), n, vUv2);\n", source) |> Option.getWithDefault(-1);
        let light = String.indexOf(substr = "    vec3 light = lightAt(vWorld, n);\n", source) |> Option.getWithDefault(-1);
        Assert.assertTrue(fill >= 0 and fill < light)

    @Test
    def testBakedMaterialDeclaresTheBakedUniforms(): Unit \ Assert =
        let source = Render3dGlsl.materialFragmentSource(solidGlsl(), bakedKind());
        Assert.assertEq(expected = (true, true, true, true),
            (has("uniform sampler2D uBakedA;", source), has("uniform sampler2D uBakedB;", source), has("uniform vec4 uBaked[8];", source), has("in vec2 vUv2;", source)))

    @Test
    def testBakedMaterialReadsTheSecondUvInTheVertex(): Unit \ Assert =
        Assert.assertTrue(Render3d.ProgramKey.readsUv2(bakedKind()))

    @Test
    def testUnbakedMaterialDoesNotReadTheBakedAtlas(): Unit \ Assert =
        Assert.assertFalse(has("uBaked", Render3dGlsl.materialFragmentSource(solidGlsl(), Render3d.TestKind.pack({ variant = { pointShadows = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) }))))

    @Test
    def testBakedValuesOfAnEmptyTableAreUnbaked(): Unit \ Assert =
        Assert.assertEq(expected = (-1.0f32, 0.0f32), Render3d.Shadow.bakedValuesAt(Vector.empty(), 3))

    @Test
    def testBakedValuesCarryChannelAndMoving(): Unit \ Assert =
        let slots = Vector#{ Scene3d.Internal.Baked.unbakedSlot(), { channel = 4, moving = true, readsMap = true, dynamicCasters = "a" :: Nil } };
        Assert.assertEq(expected = (4.0f32, 1.0f32), Render3d.Shadow.bakedValuesAt(slots, 1))

    /// r3d_pointShadowsBaked の GLSL と WGSL の本文が、同じ決め方（読む絵・channel の選び・濃さの式・動く物の時の暗い方）を同じ順で持つ。
    /// 手書きの 2 本なので、片方だけ直すとここで止まる。
    def bakedBodyLines(): List[(String, String)] =
        ("textureLod(uBakedA, uv2, 0.0)", "textureSampleLevel(uBakedA, uEnvSampler, uv2, 0.0)") ::
        ("textureLod(uBakedB, uv2, 0.0)", "textureSampleLevel(uBakedB, uEnvSampler, uv2, 0.0)") ::
        ("i < 8;", "i < 8;") ::
        ("vec4 shadowed = uPointShadow[i];", "let shadowed = r3dLight.uPointShadow[i];") ::
        ("vec4 baked = uBaked[i];", "let baked = r3dLight.uBaked[i];") ::
        ("if (baked.x < 0.0 || shadowed.x < 0.0) {", "if (baked.x < 0.0 || shadowed.x < 0.0) {") ::
        ("r3d_pointLit[i] = r3d_pointShadowLit(i, p, g, n);", "r3d_pointLit[i] = r3d_pointShadowLit(i, p, g, n);") ::
        ("int c = int(baked.x);", "let c = i32(baked.x);") ::
        ("vec4 t = c >= 3 ? tb : ta;", "let t = select(ta, tb, c >= 3);") ::
        ("int k = c - (c >= 3 ? 3 : 0);", "let k = c - select(0, 3, c >= 3);") ::
        ("float v = k == 0 ? t.x : (k == 1 ? t.y : t.z);", "let v = select(select(t.x, t.y, k == 1), t.z, k == 2);") ::
        ("float lit = 1.0 - shadowed.w * (1.0 - v);", "var lit = 1.0 - shadowed.w * (1.0 - v);") ::
        ("if (baked.y > 0.5) { lit = min(lit, r3d_pointShadowLit(i, p, g, n)); }", "if (baked.y > 0.5) { lit = min(lit, r3d_pointShadowLit(i, p, g, n)); }") ::
        ("r3d_pointLit[i] = lit;", "r3d_pointLit[i] = lit;") :: Nil

    /// text の中に parts が前から順に出てくるか。
    def inOrder(parts: List[String], text: String): Bool =
        parts |> List.foldLeft((acc, part) -> acc |> Option.flatMap(start ->
            String.indexOf(substr = part, String.dropLeft(start, text)) |> Option.map(found -> start + found + String.length(part))), Some(0)) |> Option.nonEmpty

    @Test
    def testBakedBodiesOfBothLanguagesHaveTheSameSteps(): Unit \ Assert =
        let glsl = Render3dGlsl.materialFragmentSource(solidGlsl(), bakedKind());
        let wgsl = Render3dWgsl.materialFragmentSource(solidWgsl(), bakedKind());
        Assert.assertEq(expected = (true, true), (inOrder(List.map(fst, bakedBodyLines()), glsl), inOrder(List.map(snd, bakedBodyLines()), wgsl)))

    /// 2 枚目の絵（channel 3〜5）は、channel から 3 を引いた位置の成分を 2 枚目から読む（GLSL と WGSL の両方）。
    @Test
    def testBakedBodiesReadTheSecondImageFromChannelThree(): Unit \ Assert =
        let glsl = Render3dGlsl.materialFragmentSource(solidGlsl(), bakedKind());
        let wgsl = Render3dWgsl.materialFragmentSource(solidWgsl(), bakedKind());
        Assert.assertEq(expected = (true, true, true, true),
            (has("c >= 3 ? tb : ta", glsl), has("(c >= 3 ? 3 : 0)", glsl), has("select(ta, tb, c >= 3)", wgsl), has("select(0, 3, c >= 3)", wgsl)))

    @Test
    def testPointShadowDeclaresAtlasUniformsOnlyInPs(): Unit \ Assert =
        Assert.assertEq(expected = (true, false),
            (has("uniform vec4 uPointShadow[8];", Render3dGlsl.lightSourceFor(shadowed())), has("uPointShadow", Render3dGlsl.lightSourceFor(physical()))))

    @Test
    def testPhysicalDeclaresUnitsUniformOnlyInPu(): Unit \ Assert =
        Assert.assertEq(expected = (true, false),
            (has("uniform float uInverseUnitsPerMeterSquared;", Render3dGlsl.lightSourceFor(physical())),
             has("uInverseUnitsPerMeterSquared", Render3dGlsl.lightSourceFor(shadowed()))))

    @Test
    def testPhysicalTreeReadsUnitsUniform(): Unit \ Assert =
        Assert.assertTrue(has("* uInverseUnitsPerMeterSquared", Render3dGlsl.lightSourceFor(physical())))

    @Test
    def testPointShadowTreeReadsPointLit(): Unit \ Assert =
        Assert.assertTrue(has("r3d_pointLit[i]", Render3dGlsl.lightSourceFor(shadowed())))

    @Test
    def testLitFragmentFillsPointLitWithFaceNormal(): Unit \ Assert =
        Assert.assertTrue(has("    r3d_pointShadowsAt(vWorld, n, n);\n", Render3dGlsl.litFragmentSourceFor(shadowed())))

    @Test
    def testBillboardIgnoresPointShadows(): Unit \ Assert =
        Assert.assertEq(expected = Render3dGlsl.billboardFragmentSource(), Render3dGlsl.billboardFragmentSourceFor(shadowed()))

    @Test
    def testBillboardTakesPhysicalUnits(): Unit \ Assert =
        let source = Render3dGlsl.billboardFragmentSourceFor({ pointShadows = true, physicalUnits = true, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false });
        Assert.assertEq(expected = (true, false), (has("uInverseUnitsPerMeterSquared", source), has("uPointShadow", source)))

    @Test
    def testPbrAndLightmapUseTheVariantTree(): Unit \ Assert =
        let v = { pointShadows = true, physicalUnits = true, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false };
        Assert.assertEq(expected = (true, true),
            (has("r3d_pointLit[i]", Render3dGlsl.metallicRoughnessSourceFor(v)), has("uInverseUnitsPerMeterSquared", Render3dGlsl.lightmapLightSourceFor(v))))

    // ── 変種の字（WebGPU）──

    @Test
    def testWgslPointShadowFillsPointLitBeforeLight(): Unit \ Assert =
        let source = Render3dWgsl.materialFragmentSource(solidWgsl(), Render3d.TestKind.pack({ variant = { pointShadows = true | Render3d.ProgramKey.variantOfKind(plainKind()) } | Render3d.TestKind.unpack(plainKind()) }));
        let fill = String.indexOf(substr = "    r3d_pointShadowsAt(i.vWorld, normalize(i.vNormal), n);\n", source) |> Option.getWithDefault(-1);
        let light = String.indexOf(substr = "    let light = lightAt(i.vWorld, n);\n", source) |> Option.getWithDefault(-1);
        Assert.assertTrue(fill >= 0 and fill < light)

    @Test
    def testWgslVariantBindingsFollowTheSceneGroup(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, false),
            (has("@group(0) @binding(6) var<uniform> r3dLight: R3dLight;", Render3dWgsl.variantDeclarations(physical())),
             has("@group(0) @binding(7) var uPointShadowMap: texture_depth_2d_array;", Render3dWgsl.variantDeclarations(shadowed())),
             has("binding(7)", Render3dWgsl.variantDeclarations(physical()))))

    @Test
    def testWgslFaceRowIsFlippedOnlyWhenRead(): Unit \ Assert =
        let wgsl = Render3dWgsl.lightSourceFor(shadowed());
        Assert.assertEq(expected = (true, true),
            (has("let t = clamp(center + vec2i(dx, dy), vec2i(0), last);", wgsl), has("textureLoad(uPointShadowMap, vec2i(t.x, last.y - t.y), layer, 0)", wgsl)))

    @Test
    def testWgslBillboardIgnoresPointShadows(): Unit \ Assert =
        Assert.assertEq(expected = Render3dWgsl.billboardFragmentSource(), Render3dWgsl.billboardFragmentSourceFor(shadowed()))

    @Test
    def testLightValueBytesHoldEightCastersAndTail(): Unit \ Assert =
        Assert.assertEq(expected = 464, Render3dWgsl.lightValueBytes())

    /// +sh の GLSL だけが景色の拡散の光の uniform を持つ（既定の字には無い）。
    @Test
    def testShVariantDeclaresShUniforms(): Unit \ Assert =
        let sky = { skyIrradiance = true | Render3d.ProgramKey.defaultShaderVariant() };
        let has = (s: String) -> String.contains(substr = "uniform vec3 uSh[9];", s);
        Assert.assertEq(expected = (true, false), (has(Render3dGlsl.lightSourceFor(sky)), has(Render3dGlsl.lightSource())))

    /// +sh の WGSL は R3dLight を binding 6 で宣言する。
    @Test
    def testShVariantDeclaresLightBuffer(): Unit \ Assert =
        Assert.assertTrue(String.contains(substr = "var<uniform> r3dLight: R3dLight;", Render3dWgsl.variantDeclarations({ skyIrradiance = true | Render3d.ProgramKey.defaultShaderVariant() })))

    @Test
    def testLayoutCodesAreDefaultLightAtlas(): Unit \ Assert =
        Assert.assertEq(expected = 0 :: 1 :: 1 :: 3 :: 3 :: Nil,
            Render3d.WebGpuRenderer.layoutCodeOf(Render3d.ProgramKey.defaultShaderVariant()) :: Render3d.WebGpuRenderer.layoutCodeOf(physical())
                :: Render3d.WebGpuRenderer.layoutCodeOf({ skyIrradiance = true | Render3d.ProgramKey.defaultShaderVariant() })
                :: Render3d.WebGpuRenderer.layoutCodeOf(shadowed()) :: Render3d.WebGpuRenderer.layoutCodeOf({ pointShadows = true, physicalUnits = true, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false }) :: Nil)

    // ── 場面の変種 ──

    def lamp(): Scene3d.PointLight = { position = Vec3.v3(0.0, 1.0, 0.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 10.0 }

    def triangle(): Scene3d.Instance3d = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity())

    def smallMap(): Scene3d.PointShadowMap = { maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() }

    def lampScene(lights: List[Scene3d.PointLight]): Scene3d.Scene3dCmd =
        { pointShadows = Some(smallMap()), pointLights = lights | sceneOf(triangle() :: Nil) }

    @Test
    def testSceneWithoutShadowedLampsKeepsPs(): Unit \ Assert =
        Assert.assertTrue(Render3d.ProgramKey.shaderVariantOf(lampScene(Nil))#pointShadows)

    @Test
    def testDefaultSceneIsDefaultVariant(): Unit \ Assert =
        Assert.assertEq(expected = "", Render3d.ProgramKey.variantKeyOf(Render3d.ProgramKey.shaderVariantOf(sceneOf(triangle() :: Nil))))

    @Test
    def testPhysicalSceneIsPu(): Unit \ Assert =
        Assert.assertEq(expected = "+pu", Render3d.ProgramKey.variantKeyOf(Render3d.ProgramKey.shaderVariantOf({ lightUnits = Scene3d.LightUnits.Physical | sceneOf(triangle() :: Nil) })))

    // ── uniform の値 ──

    def atlasOf(scene: Scene3d.Scene3dCmd): Scene3d.PointShadows.Atlas =
        match Scene3d.PointShadows.atlasOf(Scene3d.Backend.pickLights(scene)) {
            case Some(a) => a
            case None    => bug!("atlas が無い")
        }

    @Test
    def testCastersPutSlotAtThePointIndex(): Unit \ Assert =
        let side = { position = Vec3.v3(8.0, 1.0, 0.0) | lamp() };
        let values = Render3d.Shadow.pointShadowUseOf(5, atlasOf(lampScene(side :: lamp() :: Nil)), Vector.empty());
        let slotAt = (i: Int32) -> { let (slot, _, _, _) = Vector.get(i, values#lights); slot };
        Assert.assertEq(expected = (-1.0f32, 0.0f32), (slotAt(0), slotAt(1)))

    @Test
    def testShadowedCasterCarriesDepthTerms(): Unit \ Assert =
        let atlas = atlasOf(lampScene(lamp() :: Nil));
        let values = Render3d.Shadow.pointShadowUseOf(5, atlas, Vector.empty());
        let expected = atlas#lights |> List.map(light -> {
            let (a, b) = Scene3d.PointShadows.depthTermsOf(light);
            (0.0f32, RenderUtil.f32(a), RenderUtil.f32(b), RenderUtil.f32(light#strength))
        });
        Assert.assertEq(expected = expected, Vector.get(0, values#lights) :: Nil)

    @Test
    def testUnusedCastersAreMinusOne(): Unit \ Assert =
        let values = Render3d.Shadow.pointShadowUseOf(5, atlasOf(lampScene(lamp() :: Nil)), Vector.empty());
        Assert.assertTrue(Vector.forAll(c -> { let (slot, _, _, _) = c; slot == -1.0f32 }, Vector.drop(1, values#lights)))

    @Test
    def testAtlasUniformIsTileFacesPerLightScalePcf(): Unit \ Assert =
        let atlas = atlasOf(lampScene(lamp() :: Nil));
        let values = Render3d.Shadow.pointShadowUseOf(5, atlas, Vector.empty());
        Assert.assertEq(expected = (32.0f32, 6.0f32, RenderUtil.f32(atlas#guardScale), 1.0f32), values#atlas)

    // ── atlas の pass（GL）──

    @Test
    def testAtlasIsOneDepthArrayOfSixFaces(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paint(recordingGl(log), freshState(), cmdOf(lampScene(lamp() :: Nil)) :: Nil);
        Assert.assertEq(expected = (32, 32, 6) :: Nil, atlasArrays(log))

    @Test
    def testAtlasFacesAttachTheirLayerAndDrawIntoTheWholeLayer(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = freshRecorded();
        paint(recordingGl(log), freshState(), cmdOf(lampScene(lamp() :: Nil)) :: Nil);
        let faces = Ref.get(log#viewports) |> List.reverse |> List.filter(v -> { let (_, _, w, _) = v; w == 32 });
        // 先頭の 0 は描き先を作る時に付ける layer 0。
        Assert.assertEq(expected = (0 :: 1 :: 2 :: 3 :: 4 :: 5 :: Nil, List.repeat(6, (0, 0, 32, 32))), (List.drop(1, List.reverse(Ref.get(log#attachedLayers))), faces))
    }

    @Test
    def testEveryAtlasFaceIsCleared(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paint(recordingGl(log), freshState(), cmdOf({ pointLights = Nil | lampScene(Nil) }) :: Nil);
        let base = timesCalled("clear", log);
        let log2 = freshRecorded();
        paint(recordingGl(log2), freshState(), cmdOf(lampScene(lamp() :: Nil)) :: Nil);
        Assert.assertEq(expected = base + 6, timesCalled("clear", log2))

    @Test
    def testNoShadowedLampDrawsNoAtlas(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paint(recordingGl(log), freshState(), cmdOf(lampScene(Nil)) :: Nil);
        Assert.assertEq(expected = (0, Nil), (timesCalled("texImageDepth24", log), atlasArrays(log)))

    @Test
    def testTwoShadowedScenesUseTwoAtlases(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paint(recordingGl(log), freshState(), cmdOf(lampScene(lamp() :: Nil)) :: cmdOf(lampScene(lamp() :: Nil)) :: Nil);
        Assert.assertEq(expected = 2, List.length(atlasArrays(log)))

    /// atlas の 2d-array（点光源の影が無い間に貼る 1 × 1 × 1 の blank は除く）。
    def atlasArrays(log: Render3d.FakeGl.Recorded): List[(Int32, Int32, Int32)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(log#depthArrays) |> List.reverse |> List.filter(a -> { let (_, _, layers) = a; layers > 1 })
    }

    @Test
    def testShrunkAtlasWarnsOnce(): Unit \ {Assert, IO} =
        let scene = { pointShadows = Some({ maxShadowedLights = 1, mapSize = 4096 | Scene3d.pointShadowMap() }), pointLights = lamp() :: Nil | sceneOf(triangle() :: Nil) };
        let state = freshState();
        let printed = Render3d.FakeGl.stderrOf(() -> {
            paint(recordingGl(freshRecorded()), state, cmdOf(scene) :: Nil);
            paint(recordingGl(freshRecorded()), state, cmdOf(scene) :: Nil)
        });
        Assert.assertEq(expected = 1, String.split(regex = "点光源の影の mapSize", printed) |> List.length |> (n -> n - 1))

    // ── ビルボードの影の板（点光源の面・倍率）──

    def boardAt(x: Float64): Scene3d.Billboard3d =
        Scene3d.billboard("chars", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 16.0 } }, Vec3.v3(x, 0.0, 0.0), { x = 1.0, y = 2.0 })

    def boardScene(boards: List[Scene3d.Billboard3d]): Scene3d.Scene3dCmd = { billboards = boards | lampScene(lamp() :: Nil) }

    def drawsWith(scene: Scene3d.Scene3dCmd): Int32 \ IO =
        let log = freshRecorded();
        paintWithChars(log, scene);
        timesCalled("drawArraysInstanced", log)

    @Test
    def testCastingBillboardIsDrawnIntoPointFaces(): Unit \ {Assert, IO} =
        let plain = drawsWith(boardScene(boardAt(0.5) :: Nil));
        let casting = drawsWith(boardScene((boardAt(0.5) |> Scene3d.withCastShadows(true)) :: Nil));
        Assert.assertEq(expected = (1, true), (plain, casting > 1))

    @Test
    def testZeroCasterScaleDrawsNoPointShadowBoard(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 1, drawsWith(boardScene((boardAt(0.5) |> Scene3d.withCastShadows(true) |> Scene3d.withShadowCasterScale({ x = 0.0, y = 1.0 })) :: Nil)))

    def rightToward(x: Float64): (Float32, Float32, Float32) =
        let r = Scene3d.Backend.billboardShadowRightOf(Vec3.sub(lamp()#position, Vec3.v3(x, 0.0, 0.0)), Camera3d.right(Render3d.FakeGl.camera()));
        (RenderUtil.f32(r#x), RenderUtil.f32(r#y), RenderUtil.f32(r#z))

    @Test
    def testEachPointShadowBoardTurnsToTheLamp(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paintWithChars(log, boardScene((boardAt(0.5) |> Scene3d.withCastShadows(true)) :: (boardAt(-0.7) |> Scene3d.withCastShadows(true)) :: Nil));
        let put = Render3d.FakeGl.boardValuesAt(log, 12, 3) |> List.filterMap(v -> match v {
            case x :: y :: z :: _ => Some((x, y, z))
            case _                => None
        });
        Assert.assertEq(expected = (true, true, false), (List.memberOf(rightToward(0.5), put), List.memberOf(rightToward(-0.7), put), rightToward(0.5) == rightToward(-0.7)))

    def sunBoardScene(scale: Vec2.Vec2): Scene3d.Scene3dCmd =
        let sun = { shadow = Some({ mapSize = 64, pcfRadius = 1 | Scene3d.directionalShadow() }) | Scene3d.directionalLight(Vec3.v3(0.3, -1.0, 0.4)) };
        { billboards = (boardAt(0.5) |> Scene3d.withCastShadows(true) |> Scene3d.withShadowCasterScale(scale)) :: Nil, directionalLight = Some(sun) | sceneOf(triangle() :: Nil) }

    @Test
    def testCasterScaleShrinksTheSunShadowBoard(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paintWithChars(log, sunBoardScene({ x = 0.5, y = 0.25 }));
        let put = boardSizes(log);
        Assert.assertEq(expected = (true, true), (List.memberOf((0.5f32, 0.5f32), put), List.memberOf((1.0f32, 2.0f32), put)))

    @Test
    def testDefaultCasterScaleKeepsTheSunShadowBoard(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        paintWithChars(log, sunBoardScene({ x = 1.0, y = 1.0 }));
        Assert.assertEq(expected = 2, boardSizes(log) |> List.count(v -> v == (1.0f32, 2.0f32)))

    /// 送った板の値の size（欄 6・7）の並び。
    def boardSizes(log: Render3d.FakeGl.Recorded): List[(Float32, Float32)] \ IO =
        Render3d.FakeGl.boardValuesAt(log, 6, 2) |> List.filterMap(v -> match v {
            case w :: h :: _ => Some((w, h))
            case _           => None
        })

    @Test
    def testRowRightVertexSourceOnlyChangesTheRight(): Unit \ Assert =
        let base = Render3dWgsl.billboardVertexSource();
        Assert.assertEq(expected = (true, base), (has("let right = r3dCamera.uRight.xyz;", base),
            String.replace(src = "let right = v.aTintOffset.xyz;", dst = "let right = r3dCamera.uRight.xyz;", Render3dWgsl.billboardRowRightVertexSource())))
}

// WebGPU の材質の pipeline の鍵: 同じ program でも group 0 の layout（+smask の場面のベイクしていない物は場面の layout で描く）が違えば別の pipeline。
mod Render3d.WebGpuMaterials.TestPipelineKey {

    @Test
    def testPipelineKeyHoldsTheSceneLayout(): Unit \ Assert =
        let key = (layout: Int32) -> Render3d.WebGpuMaterials.materialPipelineSlotOf({ program = 1, format = 0, samples = 1, stride = 48, sceneLayout = layout });
        Assert.assertFalse(key(1) == key(3))
}
