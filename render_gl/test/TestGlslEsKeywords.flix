// デスクトップの GL では通るが GLSL ES 3.00（WebGL2）では予約語でコンパイルが落ちる語が、render_gl の組み立てる GLSL のどの版にも入っていないこと。
// 版は ShaderVariant（点の影・物理の明るさ・PS1 風）と ProgramKind の全部の組み合わせ・2D のシェーダー・空と blit。
mod Render3d.TestGlslEsKeywords {
    import java.util.regex.Pattern

    /// GLSL ES 3.00 の仕様の「予約語」（将来のための予約）の節から、デスクトップの GLSL（330 以上・ドライバが緩い時を含む）では使える語。
    def esReserved(): List[String] = List#{
        "noperspective", "sample", "patch", "subroutine",
        "attribute", "varying",
        "double", "dvec2", "dvec3", "dvec4", "dmat2", "dmat3", "dmat4",
        "coherent", "volatile", "restrict", "readonly", "writeonly", "atomic_uint",
        "sampler1D", "sampler1DShadow", "sampler1DArray", "sampler1DArrayShadow", "isampler1D", "isampler1DArray", "usampler1D", "usampler1DArray",
        "sampler2DRect", "sampler2DRectShadow", "isampler2DRect", "usampler2DRect",
        "samplerBuffer", "isamplerBuffer", "usamplerBuffer",
        "sampler2DMS", "isampler2DMS", "usampler2DMS", "sampler2DMSArray", "isampler2DMSArray", "usampler2DMSArray",
        "image1D", "image2D", "image3D", "imageCube", "imageBuffer"
    }

    /// source の中で reserved の語に丸ごと当たる所（識別子の一部は数えない）。字を語（英数字と _ の続き）に 1 回だけ区切り、Set で引く。
    // WhyNot: 予約語を `\b(a|b|…)\b` の 1 本の正規表現にしない — 数十個の選択肢を字の全部の位置で試すので、数千本 × 数十 KB の字の全部で秒の単位になる。
    def reservedWordsIn(words: Pattern, reserved: Set[String], source: String): List[String] = unsafe IO {
        let m = words.matcher(source);
        def loop(acc) =
            if (not m.find()) List.reverse(acc)
            else {
                let w = m.group();
                if (Set.memberOf(w, reserved)) loop(w :: acc) else loop(acc)
            };
        loop(Nil)
    }

    def bools(): List[Bool] = true :: false :: Nil

    def flagsName(flags: List[(String, Bool)]): String =
        flags |> List.filter(snd) |> List.map(fst) |> List.join("+")

    def variantName(v: Render3d.ProgramKey.ShaderVariant): String =
        "[" + flagsName(("pointShadows", v#pointShadows) :: ("physicalUnits", v#physicalUnits) :: ("psx", v#psx) :: ("bakedShadows", v#bakedShadows) :: Nil) + "]"

    def kindName(k: Render3d.ProgramKey.ProgramKind): String =
        "[" + flagsName(("skinned", Render3d.ProgramKey.skinnedOfKind(k)) :: ("uv", Render3d.ProgramKey.uvOfKind(k)) :: ("normalMap", Render3d.ProgramKey.normalMapOfKind(k)) :: ("lightmap", Render3d.ProgramKey.lightmapOfKind(k)) :: ("blend", Render3d.ProgramKey.blendOfKind(k)) ::
                        ("doubleSided", Render3d.ProgramKey.doubleSidedOfKind(k)) :: ("coverage", Render3d.ProgramKey.coverageOfKind(k)) :: ("metallicRoughness", Render3d.ProgramKey.metallicRoughnessOfKind(k)) :: ("materialOcclusion", Render3d.ProgramKey.materialOcclusionOfKind(k)) ::
                        ("pointShadows", Render3d.ProgramKey.variantOfKind(k)#pointShadows) :: ("physicalUnits", Render3d.ProgramKey.variantOfKind(k)#physicalUnits) :: ("psx", Render3d.ProgramKey.variantOfKind(k)#psx) :: ("bakedShadows", Render3d.ProgramKey.variantOfKind(k)#bakedShadows) :: Nil) + "]"

    def variants(): List[Render3d.ProgramKey.ShaderVariant] =
        List.flatMap(ps -> List.flatMap(pu -> List.map(px -> { pointShadows = ps, physicalUnits = pu, psx = px, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false }, bools()), bools()), bools()) :::
        { pointShadows = false, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = true, bakedShadows = false, softShadows = false } ::
        { pointShadows = true, physicalUnits = true, psx = true, skyIrradiance = true, ambientOcclusion = true, bakedShadows = false, softShadows = false } ::
        { pointShadows = true, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = true, softShadows = false } :: Nil

    def kindsOf(v: Render3d.ProgramKey.ShaderVariant): List[Render3d.ProgramKey.ProgramKind] =
        List.flatMap(sk -> List.flatMap(uv -> List.flatMap(nm -> List.flatMap(lm -> List.flatMap(bl -> List.flatMap(ds -> List.flatMap(cv -> List.map(mr ->
            Render3d.TestKind.pack({ skinned = sk, uv = uv, normalMap = nm, lightmap = lm, blend = bl, doubleSided = ds, coverage = cv, metallicRoughness = mr,
              screenAoOnBlend = false, materialOcclusion = false, wind = false, normalLayers = false, opaqueCopy = false, screenReflections = false, thinSheet = false, transmissionFresnel = false, clearcoat = false, vertexTint = false, bumpField = false, variant = v }),
            bools()), bools()), bools()), bools()), bools()), bools()), bools()), bools())
            |> List.flatMap(k -> if (Render3d.ProgramKey.metallicRoughnessOfKind(k)) k :: Render3d.TestKind.pack({ materialOcclusion = true | Render3d.TestKind.unpack(k) }) :: Nil else k :: Nil)

    def solidGlsl(): ShaderGen.MaterialGlsl =
        { uniforms = "uniform float uTime;\n", functions = "void materialEval(out vec4 albedo, out vec3 emission) {}\n",
          paramNames = Nil, texReads = Nil, cutoutAlpha = "albedo.a" }

    def sources(): List[(String, String)] \ IO =
        let fixed =
            ("meshVertex", Render3dGlsl.meshVertexSource()) ::
            ("skinnedMeshVertex", Render3dGlsl.skinnedMeshVertexSource()) ::
            ("depthFragment", Render3dGlsl.depthFragmentSource()) ::
            ("skyVertex", Render3dGlsl.skyVertexSource()) ::
            ("skyFragment", Render3dGlsl.skyFragmentSource()) ::
            ("blitVertex", Render3dGlsl.blitVertexSource()) ::
            ("blitFragment", Render3dGlsl.blitFragmentSource()) ::
            ("screenVertex", ShaderAst.Glsl.vertex(Render3dShaders.skyVertex())) ::
            ("screenAoMask", ShaderAst.Glsl.fragment(Render3d.ScreenPasses.fragment(Render3d.ScreenPasses.ScreenPassKind.AoMask, Nil))) ::
            ("screenAoBlur", ShaderAst.Glsl.fragment(Render3d.ScreenPasses.fragment(Render3d.ScreenPasses.ScreenPassKind.AoBlurH, Nil))) ::
            ("screenAoShow", ShaderAst.Glsl.fragment(Render3d.ScreenPasses.fragment(Render3d.ScreenPasses.ScreenPassKind.ShowAo, Nil))) ::
            ("tileVertex", RenderShader.tileVertexShaderSource()) ::
            ("tileFragment", RenderShader.tileFragmentShaderSource()) ::
            ("spriteInstancedVertex", RenderShader.spriteInstancedVertexShaderSource()) ::
            ("spriteInstancedFragment", RenderShader.spriteInstancedFragmentShaderSource()) ::
            ("polyBatchVertex", RenderShader.polyBatchVertexShaderSource()) ::
            ("polyBatchFragment", RenderShader.polyBatchFragmentShaderSource()) ::
            ("fallbackFragment", RenderShader.fallbackFragmentSource()) :: Nil;
        let perVariant = variants() |> RenderGlTestCorpus.parMap(v ->
            ("litVertex ${variantName(v)}", Render3dGlsl.litVertexSourceFor(false, v)) ::
            ("litVertex skinned ${variantName(v)}", Render3dGlsl.litVertexSourceFor(true, v)) ::
            ("litFragment ${variantName(v)}", Render3dGlsl.litFragmentSourceFor(v)) ::
            ("billboardVertex ${variantName(v)}", Render3dGlsl.billboardVertexSourceFor(v)) ::
            ("billboardFragment ${variantName(v)}", Render3dGlsl.billboardFragmentSourceFor(v)) :: Nil) |> List.flatten;
        let materialVertex = bools() |> List.flatMap(sk -> bools() |> List.flatMap(uv -> bools() |> List.flatMap(lm -> bools() |> List.map(px ->
            ("materialVertex skinned=${sk} uv=${uv} lightmap=${lm} psx=${px}", Render3dGlsl.materialVertexSourceFor({ skinned = sk, uv = uv, lightmap = lm }, px))))));
        let materialFragment = variants() |> List.flatMap(kindsOf) |> RenderGlTestCorpus.parMap(k ->
            ("materialFragment ${kindName(k)}", Render3dGlsl.materialFragmentSource(solidGlsl(), k)));
        fixed ::: perVariant ::: materialVertex ::: materialFragment

    @Test
    def testNoShaderUsesWordsReservedInGlslEs300(): Unit \ {Assert, IO} =
        let words = Pattern.compile("\\w+");
        let reserved = List.toSet(esReserved());
        let found = sources() |> RenderGlTestCorpus.parMap(entry -> {
            let (name, source) = entry;
            reservedWordsIn(words, reserved, source) |> List.distinct |> List.map(w -> "${name}: ${w}")
        }) |> List.flatten;
        Assert.assertEq(expected = Nil, List.take(10, found))
}
