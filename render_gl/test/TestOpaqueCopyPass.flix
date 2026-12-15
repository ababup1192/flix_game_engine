// 不透明の写し（C1b）: ProgramKind の opaqueCopy が葉を読む材質で立つこと・ScreenPass の stage・写しの pass の frag の字（GLSL・WGSL）。GL・WebGPU を呼ばない。
mod Render3d.TestOpaqueCopyPass {
    use Render3d.ScreenPasses.{ScreenPassKind, ScreenStage}

    def specOf(shade: ShaderDoc.Shade): ShaderDoc.Spec =
        { name = "copy", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = shade, alpha = ShaderDoc.Field.Const(1.0) }) }

    def glass(): Scene3d.MaterialFields =
        let z = ShaderDoc.Field.Const(0.0);
        let behind = (c: ShaderDoc.TexChan) -> ShaderDoc.Field.SceneColor({ chan = c, refraction = 0.03, dx = z, dy = z });
        Scene3d.materialFieldsOf(Scene3d.material(specOf(ShaderDoc.Shade.Solid({ r = 0.5, g = 0.5, b = 0.5 }))))
            |> (base -> Scene3d.materialFieldsOf(Scene3d.material(base#spec) |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R), g = behind(ShaderDoc.TexChan.G), b = behind(ShaderDoc.TexChan.B) }))))

    def plain(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Scene3d.material(specOf(ShaderDoc.Shade.Solid({ r = 0.5, g = 0.5, b = 0.5 }))))

    def draw(): Render3d.MeshDraw =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(mesh, Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(m: Scene3d.MaterialFields): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), draw(), m)

    /// 葉を読む材質は opaqueCopy の版・読まない材質は opaqueCopy でない版（normalLayers とは別の欄）。
    @Test
    def testKindFollowsSeesThrough(): Unit \ Assert =
        Assert.assertEq(expected = (true, false, false), (Render3d.ProgramKey.opaqueCopyOfKind(kindOf(glass())), Render3d.ProgramKey.opaqueCopyOfKind(kindOf(plain())), Render3d.ProgramKey.normalLayersOfKind(kindOf(glass()))))

    /// opaqueCopy の版の鍵は +oc が付き、ほかは付かない（材質のプログラムの鍵・frag の鍵）。
    @Test
    def testKeysCarryTheFlag(): Unit \ Assert =
        let key = (m: Scene3d.MaterialFields) -> Render3d.ProgramKey.materialKey(m, kindOf(m));
        Assert.assertEq(expected = (true, false), (String.contains(substr = "+oc", key(glass())), String.contains(substr = "+oc", key(plain()))))

    /// 今ある画面の上の pass は全部 BeforeColor の段（動きを変えない）。
    @Test
    def testExistingPassesAreBeforeColor(): Unit \ Assert =
        let inputs = Scene3d.screenInputs({ depth = "d", depthRange = 10.0, ambientOcclusion = Some(ScreenEffects3d.ambientOcclusion()), show = None, reflections = true });
        Assert.assertTrue(Render3d.ScreenPasses.passesOf(inputs) |> List.forAll(p -> p#stage == ScreenStage.BeforeColor))

    /// 写しの pass の GLSL は色と奥行きの絵を texelFetch で読み、距離の外（奥行き 1）は 65504 を返す。
    @Test
    def testCopyFragmentGlsl(): Unit \ Assert =
        let glsl = ShaderAst.Glsl.fragment(Render3d.ScreenPasses.fragment(ScreenPassKind.OpaqueCopy, Nil));
        Assert.assertEq(expected = (true, true, true), (String.contains(substr = "uniform sampler2D uCopyColor;", glsl), String.contains(substr = "uniform sampler2D uCopyDepth;", glsl),
                                                        String.contains(substr = "65504.0", glsl)))

    /// 写しの pass の WGSL: 標本つきでない版は texture_depth_2d・標本つきの版は texture_depth_multisampled_2d の標本 0 を読む。
    @Test
    def testCopyFragmentWgslDepthTypes(): Unit \ Assert =
        let wgsl = (kind: ScreenPassKind) -> ShaderAst.Wgsl.fragment(Render3d.ScreenPasses.fragment(kind, Render3d.ScreenPasses.wgslBindingsOf(kind) :: Nil));
        let one = wgsl(ScreenPassKind.OpaqueCopy);
        let many = wgsl(ScreenPassKind.OpaqueCopyMs);
        Assert.assertEq(expected = (true, false, true, true),
                        (String.contains(substr = "var uCopyDepth: texture_depth_2d;", one), String.contains(substr = "multisampled", one),
                         String.contains(substr = "var uCopyDepth: texture_depth_multisampled_2d;", many), String.contains(substr = "textureDimensions(uCopyDepth).y", many)))

    // ── 葉の字（C1b の残り）──

    def copyKind(): Render3d.ProgramKey.ProgramKind = Render3d.TestKind.pack({ normalMap = true, uv = true | Render3d.TestKind.unpack(kindOf(glass())) })

    def glslFragment(kind: Render3d.ProgramKey.ProgramKind): String =
        let f = glass();
        Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(f#spec, f#emission, f#metallicRoughnessShade, false, Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.screenReflectionsOfKind(kind)), kind)

    def indexOfText(needle: String, hay: String): Int32 =
        Option.getWithDefault(-1, String.indexOf(substr = needle, hay))

    /// 写しを読む材質の frag は materialEval に sg_frag・sg_bend・sg_view を渡し、読まない材質は今のまま（引数が増えない）。
    @Test
    def testGlslPassesCopyArguments(): Unit \ Assert =
        let copy = glslFragment(copyKind());
        let plainText = glslFragment(Render3d.TestKind.pack({ opaqueCopy = false | Render3d.TestKind.unpack(copyKind()) }));
        Assert.assertEq(expected = (true, true, false, false),
                        (String.contains(substr = "materialEval(albedo, emission, sg_frag, sg_bend, sg_view);", copy), String.contains(substr = "uniform sampler2D uOpaqueCopy;", copy),
                         String.contains(substr = "sg_frag", plainText), String.contains(substr = "uOpaqueCopy", plainText)))

    /// 写しを読む材質だけ、法線マップの法線 n を materialEval より先に求める（sg_bend が法線マップの後の法線を読むため）。
    @Test
    def testNormalComesBeforeMaterialEvalOnlyForCopy(): Unit \ Assert =
        let before = (text: String) -> indexOfText("vec3 n = ", text) < indexOfText("materialEval(albedo", text);
        Assert.assertEq(expected = (true, false), (before(glslFragment(copyKind())), before(glslFragment(Render3d.TestKind.pack({ opaqueCopy = false | Render3d.TestKind.unpack(copyKind()) })))))

    /// 葉の GLSL は写しを Linear で 1 回・距離を texelFetch で 1 回読み、ずらした先が手前なら元の点で読み直す。
    @Test
    def testLeafReadsCopyOnceEachAndFallsBackWhenNearer(): Unit \ Assert =
        let glsl = glslFragment(copyKind());
        Assert.assertEq(expected = (true, true, true),
                        (String.contains(substr = "texelFetch(uOpaqueCopy, texel, 0).a", glsl), String.contains(substr = "textureLod(uOpaqueCopy, nearer < view.x ? here : there, 0.0)", glsl),
                         String.contains(substr = "sg_copyRead(0.03", glsl)))

    /// 写しを読まない版（ShaderGen.compile3d）の葉は 0 と 1000 のまま。
    @Test
    def testPlainCompileKeepsUnreadableValues(): Unit \ Assert =
        let f = glass();
        let m = ShaderGen.compile3d(f#spec, f#emission, f#metallicRoughnessShade, false);
        Assert.assertEq(expected = (false, true), (String.contains(substr = "sg_copyRead", m#functions), String.contains(substr = "emission = vec3(0.0, 0.0, 0.0);", m#functions) or String.contains(substr = "emission = vec3(0.0", m#functions)))

    // ── GL の描き手（呼び出しの記録）──

    def painted(m: Scene3d.Material3d): List[String] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = Render3d.FakeGl.freshRecorded();
        let quad = Mesh3d.fromPolygons({ points = Vec3.v3(-1.0, -1.0, 3.0) :: Vec3.v3(-1.0, 1.0, 3.0) :: Vec3.v3(1.0, 1.0, 3.0) :: Vec3.v3(1.0, -1.0, 3.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        Render3d.FakeGl.paintWithChars(log, Render3d.FakeGl.sceneOf(Scene3d.meshInstance(quad, Mat4.identity()) |> Scene3d.withMaterial(m) :: Nil));
        Ref.get(log#calls)
    }

    def callsTo(name: String, calls: List[String]): Int32 = List.length(List.filter(c -> String.startsWith(prefix = name, c), calls))

    /// 写しを読む材質のある場面は、深度の絵（DEPTH24_STENCIL8）を作って色と深度を blit する。読まない場面は作らず blit もしない。
    @Test
    def testCopySceneBlitsDepthAndColor(): Unit \ {Assert, IO} =
        let behind = (c: ShaderDoc.TexChan) -> ShaderDoc.Field.SceneColor({ chan = c, refraction = 0.0, dx = ShaderDoc.Field.Const(0.0), dy = ShaderDoc.Field.Const(0.0) });
        let reading = Scene3d.material(glass()#spec) |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R), g = behind(ShaderDoc.TexChan.G), b = behind(ShaderDoc.TexChan.B) }));
        let withCopy = painted(reading);
        let without = painted(Scene3d.material(plain()#spec));
        Assert.assertEq(expected = (1, true, 0, 0),
                        (callsTo("texImageDepth24Stencil8", withCopy), callsTo("blitFramebuffer", withCopy) >= 2, callsTo("texImageDepth24Stencil8", without), callsTo("blitFramebuffer", without)))
}
