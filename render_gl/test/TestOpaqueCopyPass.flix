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
        Assert.assertEq(expected = (true, false, false), (kindOf(glass())#opaqueCopy, kindOf(plain())#opaqueCopy, kindOf(glass())#normalLayers))

    /// opaqueCopy の版の鍵は +oc が付き、ほかは付かない（材質のプログラムの鍵・frag の鍵）。
    @Test
    def testKeysCarryTheFlag(): Unit \ Assert =
        let key = (m: Scene3d.MaterialFields) -> Render3d.ProgramKey.materialKey(m, kindOf(m));
        Assert.assertEq(expected = (true, false), (String.contains(substr = "+oc", key(glass())), String.contains(substr = "+oc", key(plain()))))

    /// 今ある画面の上の pass は全部 BeforeColor の段（動きを変えない）。
    @Test
    def testExistingPassesAreBeforeColor(): Unit \ Assert =
        let inputs = Scene3d.screenInputs({ depth = "d", depthRange = 10.0, ambientOcclusion = Some(ScreenEffects3d.ambientOcclusion()), show = None });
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
}
