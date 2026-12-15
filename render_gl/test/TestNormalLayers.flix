// 流れる法線マップの材質（Scene3d.withNormalLayers）の、プログラムの版・鍵・記録・frag の字・WebGPU の値の並び。GL を呼ばずに決まる所。
mod Render3d.TestNormalLayers {
    use Render3d.Batch.{batchKeyOf}
    use Render3d.DrawMode
    use Render3d.ShaderLibrary.{collectionOfJson, collectionToJson, shapeKeys}

    def solidMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "flow", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.2, g = 0.4, b = 0.8 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def layer(strength: Float64, tiling: Float64, sy: Float64): Scene3d.NormalLayer = { strength = strength, tiling = tiling, scroll = { x = 0.0, y = sy } }

    def steadyFields(): Scene3d.MaterialFields =
        Scene3d.materialFieldsOf(solidMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 0.0), None))

    def flowFields(sy: Float64): Scene3d.MaterialFields =
        Scene3d.materialFieldsOf(solidMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, sy), Some(layer(0.4, 2.7, -sy))))

    def card(): Mesh3d.Mesh3d =
        Mesh3d.withBoxUvs(1.0, Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil))

    def cardDraw(): Render3d.MeshDraw =
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(card(), Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(m: Scene3d.MaterialFields): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), cardDraw(), m)

    def plainKind(): Render3d.ProgramKey.ProgramKind =
        Render3d.TestKind.pack({ skinned = false, uv = true, normalMap = true, lightmap = false, blend = false, doubleSided = false, coverage = false, metallicRoughness = false, screenAoOnBlend = false, materialOcclusion = false, wind = false, normalLayers = false, opaqueCopy = false, screenReflections = false, thinSheet = false, transmissionFresnel = false, clearcoat = false, vertexTint = false, bumpField = false, variant = Render3d.ProgramKey.defaultShaderVariant() })

    def layeredKind(): Render3d.ProgramKey.ProgramKind = Render3d.TestKind.pack({ normalLayers = true | Render3d.TestKind.unpack(plainKind()) })

    def glslOf(kind: Render3d.ProgramKey.ProgramKind): String =
        let f = Scene3d.materialFieldsOf(solidMaterial());
        Render3dGlsl.materialFragmentSource(ShaderGen.compile3d(f#spec, f#emission, f#metallicRoughnessShade, false), kind)

    def wgslOf(kind: Render3d.ProgramKey.ProgramKind): String =
        let f = Scene3d.materialFieldsOf(solidMaterial());
        Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3d(f#spec, f#emission, f#metallicRoughnessShade, false, 1), kind)

    // ── 版と鍵 ──

    /// 流れる材質は normalLayers の版・止めた法線マップと流れの無い材質は normalLayers でない版（opaqueCopy はどれも偽）。
    @Test
    def testKindFollowsFlows(): Unit \ Assert =
        let flowing = kindOf(flowFields(0.1));
        let steady = kindOf(steadyFields());
        Assert.assertEq(expected = (true, true, false, true, false), (Render3d.ProgramKey.normalLayersOfKind(flowing), Render3d.ProgramKey.normalMapOfKind(flowing), Render3d.ProgramKey.normalLayersOfKind(steady), Render3d.ProgramKey.normalMapOfKind(steady), Render3d.ProgramKey.opaqueCopyOfKind(flowing)))

    /// 材質のプログラムの鍵は、流れる版だけ +nl が付き、ほかは流れの無い版と同じ字。
    @Test
    def testMaterialKeyAddsLayersFlag(): Unit \ Assert =
        let m = flowFields(0.1);
        let plain = Render3d.ProgramKey.materialKey(m, Render3d.TestKind.pack({ normalLayers = false | Render3d.TestKind.unpack(kindOf(m)) }));
        Assert.assertEq(expected = String.replace(src = "+nm", dst = "+nm+nl", plain), Render3d.ProgramKey.materialKey(m, kindOf(m)))

    /// 材質の frag の鍵の字は、流れる版だけ +nl が付く。
    @Test
    def testFragmentKeyStringAddsLayersFlag(): Unit \ Assert =
        let key = (k: Render3d.ProgramKey.ProgramKind) -> Render3d.ShaderSourceKey.toKeyString(Render3d.ShaderSourceKey.MaterialFragmentTemplate(k, false));
        Assert.assertEq(expected = (String.replace(src = "+nm", dst = "+nm+nl", key(plainKind())), true), (key(layeredKind()), key(layeredKind()) != key(plainKind())))

    /// 流れの値の違う材質は違う batch の鍵（1 回の draw に混ぜない）・同じ流れは同じ鍵。
    @Test
    def testFlowsSplitBatchOnlyWhenDifferent(): Unit \ Assert =
        let keyOf2 = (m: Scene3d.MaterialFields) -> batchKeyOf(DrawMode.Instanced, cardDraw(), Some((m, kindOf(m))));
        Assert.assertTrue(keyOf2(flowFields(0.1)) != keyOf2(flowFields(0.2)) and keyOf2(flowFields(0.1)) == keyOf2(flowFields(0.1)) and keyOf2(flowFields(0.1)) != keyOf2(steadyFields()))

    // ── 記録（web/shader-variants.json） ──

    /// 流れる形を記録して読み直すと、流れる形のまま戻る。
    @Test
    def testLayersShapeRoundTrips(): Unit \ Assert =
        let c = shapeKeys(kindOf(flowFields(0.1)), false, false);
        Assert.assertEq(expected = Ok(Map.keysOf(c#materialShapes)), collectionOfJson(collectionToJson(c)) |> Result.map(r -> Map.keysOf(r#materialShapes)))

    /// 流れの無い形の記録の字に normalLayers・opaqueCopy の欄は出ない。
    @Test
    def testPlainShapeDoesNotWriteLayers(): Unit \ Assert =
        let text = collectionToJson(shapeKeys(kindOf(steadyFields()), false, false));
        Assert.assertFalse(String.contains(substr = "normalLayers", text) or String.contains(substr = "opaqueCopy", text))

    /// 流れる形の記録から、流れる版の frag の鍵が作られる。
    @Test
    def testLayersShapeRequiresLayeredFragment(): Unit \ Assert =
        let c = shapeKeys(kindOf(flowFields(0.1)), false, false);
        let names = Render3d.ShaderLibrary.requiredKeysOf(c) |> List.map(Render3d.ShaderSourceKey.toKeyString) |> List.toSet;
        Assert.assertTrue(Set.toList(names) |> List.exists(n -> String.contains(substr = "material.fs", n) and String.contains(substr = "+nl", n)))

    // ── frag の字 ──

    /// GLSL の流れる版は normalLayered を呼び、2 通りの uniform を宣言する。流れの無い版は normalMapped のまま。
    @Test
    def testGlslLayeredFragmentCallsNormalLayered(): Unit \ Assert =
        let layered = glslOf(layeredKind());
        let plain = glslOf(plainKind());
        Assert.assertEq(expected = (true, true, true, false, true),
                        (String.contains(substr = "normalLayered(normalize(vNormal), vUv, vTangent)", layered), String.contains(substr = "uniform vec4 uNormalLayerOffsets;", layered),
                         String.contains(substr = "uniform vec4 uNormalLayerParams;", layered), String.contains(substr = "NormalLayer", plain),
                         String.contains(substr = "normalMapped(normalize(vNormal), vUv, vTangent)", plain)))

    /// 読みの uv は uv × 倍率 + 流れの順（Spec の Scaled と同じ）で、2 回とも段つきの読みに渡す。
    @Test
    def testGlslLayersReadScaledThenShifted(): Unit \ Assert =
        let layered = glslOf(layeredKind());
        Assert.assertEq(expected = (true, true),
                        (String.contains(substr = "uv * uNormalLayerParams.x + uNormalLayerOffsets.xy", layered), String.contains(substr = "uv * uNormalLayerParams.y + uNormalLayerOffsets.zw", layered)))

    /// WGSL の流れる版の R3dDraw は、風の欄の場所を空けて 80〜112 バイトに 2 つの vec4 を置く。流れの無い版の struct は変わらない。
    @Test
    def testWgslLayeredDrawStructPadsWindSlots(): Unit \ Assert =
        let layered = wgslOf(layeredKind());
        let plain = wgslOf(plainKind());
        Assert.assertEq(expected = (true, false),
                        (String.contains(substr = "uLightmapUvRect: vec4f, uWindPad0: vec4f, uWindPad1: vec4f, uNormalLayerOffsets: vec4f, uNormalLayerParams: vec4f };", layered),
                         String.contains(substr = "uNormalLayer", plain)))

    /// 二つの通りの重ね方は whiteout（x・y は足し算・z は掛け算）で、2 通り目の強さが 0 なら z は 1。
    @Test
    def testApplyNormalLayersIsWhiteout(): Unit \ Assert =
        let source = Render3dGlsl.applyNormalLayersSource();
        Assert.assertEq(expected = (true, true),
                        (String.contains(substr = "vec3 m = vec3(", source), String.contains(substr = "0.0 < sb ? ", source)))

    // ── WebGPU の値の並び ──

    /// 流れる版の物ごとの値は 20〜27 番に offsets と params（風の欄の 12〜19 番とは重ならない）。WebGPU の binding は 112 バイト。
    @Test
    def testWebGpuDrawBytesCoverTheLayerValues(): Unit \ Assert =
        Assert.assertEq(expected = (112i64, 48i64), (Render3d.WebGpuMaterials.drawValueBytesOf(layeredKind()), Render3d.WebGpuMaterials.drawValueBytesOf(plainKind())))
}
