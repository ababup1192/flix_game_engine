// 映り込みを写しの上で辿る材質（Scene3d.Reflections.ScreenSpace）: ProgramKind の版・鍵・frag の字（GLSL・WGSL）・画質 Low で環境マップへ戻す道。GL・WebGPU を呼ばない。
mod Render3d.TestScreenReflections {
    def specOf(): ShaderDoc.Spec =
        { name = "wet", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.2, g = 0.3, b = 0.4 }), alpha = ShaderDoc.Field.Const(1.0) }) }

    def glossy(): Scene3d.Material3d = Scene3d.material(specOf()) |> Scene3d.withMetallicRoughness(0.0, 0.1)

    def wet(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace))

    def dry(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(glossy())

    def noPbr(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Scene3d.material(specOf()) |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace))

    def draw(): Render3d.MeshDraw =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(mesh, Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(m: Scene3d.MaterialFields): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), draw(), m)

    /// ScreenSpace で metallicRoughness のある材質だけが screenReflections の版になり、写しも読む（opaqueCopy）。EnvironmentMap の材質と、PBR の無い材質は今のまま。
    @Test
    def testKindFollowsReflectionsAndPbr(): Unit \ Assert =
        let pair = (m: Scene3d.MaterialFields) -> (kindOf(m)#screenReflections, kindOf(m)#opaqueCopy);
        Assert.assertEq(expected = ((true, true), (false, false), (false, false)), (pair(wet()), pair(dry()), pair(noPbr())))

    /// 映り込みを辿るだけの材質は奥が透ける読みを持たないので、SceneList の段は写し 1（映り込みだけ）になる。
    @Test
    def testScreenSpaceOnlyIsNotSeeThrough(): Unit \ Assert =
        Assert.assertFalse(force wet()#seesThrough)

    /// 鍵に +sr が付くのは映り込みを辿る版だけ（+oc も付く）。
    @Test
    def testKeysCarryTheFlag(): Unit \ Assert =
        let key = (m: Scene3d.MaterialFields) -> Render3d.ProgramKey.materialKey(m, kindOf(m));
        Assert.assertEq(expected = (true, true, false), (String.contains(substr = "+sr", key(wet())), String.contains(substr = "+oc", key(wet())), String.contains(substr = "+sr", key(dry()))))

    def glslFragment(m: Scene3d.MaterialFields): String =
        let kind = kindOf(m);
        Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, kind#opaqueCopy), kind)

    def wgslFragment(m: Scene3d.MaterialFields): String =
        let kind = kindOf(m);
        Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, 1, kind#opaqueCopy), kind)

    /// 映り込みを辿る材質の GLSL は写しの上で sg_ssr を呼び、確からしさを掛けた色と環境に残す割合を pbrAt へ渡す。辿らない材質は呼ばない。
    @Test
    def testGlslCallsTheTrace(): Unit \ Assert =
        let wetText = glslFragment(wet());
        let dryText = glslFragment(dry());
        Assert.assertEq(expected = (true, true, false, false),
                        (String.contains(substr = "sg_ssr(", wetText), String.contains(substr = "ssrColor", wetText),
                         String.contains(substr = "sg_ssr", dryText), String.contains(substr = "ssrKeep", dryText)))

    /// 辿る式の定数は ScreenEffects3d.Internal の表から出る（歩数・二分・歩幅の伸び）。
    @Test
    def testGlslTraceUsesTheTable(): Unit \ Assert =
        let text = glslFragment(wet());
        Assert.assertEq(expected = (true, true, true),
                        (String.contains(substr = "k < ${ScreenEffects3d.Internal.ssrSteps()};", text), String.contains(substr = "j < ${ScreenEffects3d.Internal.ssrRefineSteps()};", text),
                         String.contains(substr = "step *= ${ScreenEffects3d.Internal.ssrStrideGrowth()};", text)))

    /// WGSL は camera の binding（r3dCamera）を frag に宣言し、textureLoad と textureSampleLevel だけで写しを読む（textureSample は使わない）。
    @Test
    def testWgslDeclaresTheCameraAndReadsWithoutImplicitDerivatives(): Unit \ Assert =
        let text = wgslFragment(wet());
        let dryText = wgslFragment(dry());
        Assert.assertEq(expected = (true, true, true, false, false),
                        (String.contains(substr = "r3dCamera.uView", text), String.contains(substr = "var<uniform> r3dCamera", text),
                         String.contains(substr = "textureSampleLevel(uOpaqueCopy", text), String.contains(substr = "textureSample(uOpaqueCopy", text),
                         String.contains(substr = "r3dCamera", dryText)))
}
