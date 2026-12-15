// 頂点ごとの tint の版（Scene3d.StaticBatch が tint の違う物を繋いだ形・Render3d.ProgramKey.vertexTintOfKind）の、版・鍵・字の表・頂点シェーダーの字。GL を呼ばずに決まる所。
mod Render3d.TestVertexTint {
    use Render3d.Batch.{batchKeyOf}
    use Render3d.DrawMode
    use Render3d.ShaderLibrary.{shapeKeys}

    def solidMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "vt", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.3, g = 0.8, b = 0.2 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def solidFields(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(solidMaterial())

    def card(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def tintedCard(): Mesh3d.Mesh3d = Mesh3d.Internal.withVertexTintsOrBug(Vector#{0.5, 0.25, 1.0, 0.5, 0.25, 1.0, 0.5, 0.25, 1.0}, card())

    def drawOf(mesh: Mesh3d.Mesh3d): Render3d.MeshDraw =
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(mesh, Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(mesh: Mesh3d.Mesh3d): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), drawOf(mesh), solidFields())

    def vertexKey(psx: Bool, tint: Bool): Render3d.ShaderSourceKey =
        Render3d.ShaderSourceKey.MaterialVertex({ skinned = false, uv = true, lightmap = false, psx = psx, wind = false, tint = tint })

    def namesOf(c: Render3d.ShaderLibrary.CollectionKeys): Set[String] =
        Render3d.ShaderLibrary.requiredKeysOf(c) |> List.map(Render3d.ShaderSourceKey.toKeyString) |> List.toSet

    // ── 版と鍵 ──

    /// 頂点の tint を持つ形だけが vertexTint の版。
    @Test
    def testKindFollowsVertexTints(): Unit \ Assert =
        Assert.assertEq(expected = (true, false), (Render3d.ProgramKey.vertexTintOfKind(kindOf(tintedCard())), Render3d.ProgramKey.vertexTintOfKind(kindOf(card()))))

    /// 材質のプログラムの鍵は、頂点の tint の版だけ変種の字の前に +vt が付く。
    @Test
    def testMaterialKeyAddsVertexTintFlag(): Unit \ Assert =
        let k = kindOf(tintedCard());
        let plain = Render3d.ProgramKey.materialKey(solidFields(), Render3d.TestKind.pack({ vertexTint = false | Render3d.TestKind.unpack(k) }));
        Assert.assertEq(expected = String.replace(src = "3d", dst = "3d+vt", plain), Render3d.ProgramKey.materialKey(solidFields(), k))

    /// 材質の頂点の鍵の字は、頂点の tint の版だけ末尾に +vt が付く。
    @Test
    def testVertexKeyStringAddsTintLast(): Unit \ Assert =
        Assert.assertEq(expected = ("material.vs+uv+psx", "material.vs+uv+psx+vt"),
                        (Render3d.ShaderSourceKey.toKeyString(vertexKey(true, false)), Render3d.ShaderSourceKey.toKeyString(vertexKey(true, true))))

    /// 頂点の tint の版と無い版は違う batch の鍵（1 回の draw に混ぜない）。
    @Test
    def testVertexTintSplitsBatch(): Unit \ Assert =
        let keyOf = (mesh: Mesh3d.Mesh3d) -> batchKeyOf(DrawMode.Instanced, drawOf(mesh), Some((solidFields(), kindOf(mesh))));
        Assert.assertTrue(keyOf(tintedCard()) != keyOf(card()))

    // ── 字の表（ブラウザ） ──

    /// 繋いでよい形の記録から、頂点の tint の版の頂点の鍵も作られる（記録し直さなくてよい）。
    @Test
    def testPlainShapeRequiresTintedVertex(): Unit \ Assert =
        Assert.assertTrue(Set.memberOf("material.vs+vt", namesOf(shapeKeys(kindOf(card()), false, false))))

    /// 風の形（繋がない形）の記録からは、頂点の tint の版を作らない。
    @Test
    def testWindShapeDoesNotRequireTintedVertex(): Unit \ Assert =
        let windy = Scene3d.materialFieldsOf(Scene3d.withWind({ strength = 0.2 | Scene3d.defaultWind() }, solidMaterial()));
        let k = Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), drawOf(card()), windy);
        Assert.assertFalse(namesOf(shapeKeys(k, false, false)) |> Set.exists(n -> String.endsWith(suffix = "+vt", n)))

    /// 字の表には頂点の tint の版の GLSL だけが入り、WGSL は入らない。
    @Test
    def testBakeTableHasOnlyGlslTintedVertex(): Unit \ Assert =
        let names = Render3d.ShaderLibrary.bakeTableOf(Render3dShaders.makeRuntimeProvider(), shapeKeys(kindOf(card()), false, false)) |> List.map(fst) |> List.toSet;
        Assert.assertEq(expected = (true, false), (Set.memberOf("glsl:material.vs+vt", names), Set.memberOf("wgsl:material.vs+vt", names)))

    // ── 頂点シェーダーの字 ──

    def plainGlsl(): String = Render3dGlsl.materialVertexSourceOf({ skinned = false, uv = true, lightmap = false }, true, false)

    def tintedGlsl(): String = Render3dGlsl.materialVertexSourceTinted({ skinned = false, uv = true, lightmap = false }, true, false, true)

    /// tint の偽の版は、今の版と 1 字も同じ。
    @Test
    def testUntintedGlslIsUnchanged(): Unit \ Assert =
        Assert.assertEq(expected = plainGlsl(), Render3dGlsl.materialVertexSourceTinted({ skinned = false, uv = true, lightmap = false }, true, false, false))

    /// tint の版は、location 8 の宣言と vTint に掛ける 1 行だけが足される。
    @Test
    def testTintedGlslAddsDeclarationAndOneLine(): Unit \ Assert =
        let removed = tintedGlsl()
            |> String.replace(src = "layout (location = 8) in vec3 aTint;\n", dst = "")
            |> String.replace(src = "    vTint = instanceTint.rgb * aTint;\n", dst = "");
        Assert.assertEq(expected = (plainGlsl(), true), (removed, String.length(tintedGlsl()) > String.length(plainGlsl())))

    /// vTint に掛ける行は、1 体ごとの tint を読んだ行の後にある（1 体ごとの値を上書きする）。
    @Test
    def testTintedGlslMultipliesAfterInstanceTint(): Unit \ Assert =
        let source = tintedGlsl();
        let at = (text: String) -> String.indexOf(substr = text, source) |> Option.getWithDefault(-1);
        Assert.assertTrue(at("    vTint = instanceTint.rgb;\n") >= 0 and at("    vTint = instanceTint.rgb * aTint;\n") > at("    vTint = instanceTint.rgb;\n"))

    /// WGSL の provider は頂点の tint の版の字を持たない（WebGPU の描き手は頂点の tint で繋がない）。
    @Test
    def testWgslProviderHasNoTintedVertex(): Unit \ Assert =
        let provider = Render3dShaders.makeRuntimeProvider();
        Assert.assertEq(expected = (true, false), (Option.nonEmpty(provider#wgsl(vertexKey(false, false))), Option.nonEmpty(provider#wgsl(vertexKey(false, true)))))
}
