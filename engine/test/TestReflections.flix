// TestReflections — Scene3d.withReflections の材質の値・鍵と、PostStack の画質 Low で切る入力。
mod TestReflections {
    def specOf(): ShaderDoc.Spec =
        { name = "wet", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.2, 0.3, 0.4)), alpha = ShaderDoc.Field.Const(1.0) }) }

    def glossy(): Scene3d.Material3d = Scene3d.material(specOf()) |> Scene3d.withMetallicRoughness(0.0, 0.1)

    def fieldsOf(m: Scene3d.Material3d): Scene3d.MaterialFields = Scene3d.materialFieldsOf(m)

    /// 何も付けない材質は EnvironmentMap で、材質の鍵と形のつなぎの鍵は withReflections(EnvironmentMap) を付けても今と同じ。
    @Test
    def testEnvironmentMapKeepsTheKeys(): Unit \ Assert =
        let plain = fieldsOf(glossy());
        let named = fieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.EnvironmentMap));
        Assert.assertEq(expected = (true, true, true),
                        (plain#reflections == Scene3d.Reflections.EnvironmentMap,
                         Scene3d.Internal.MaterialKey.materialKeyOf(plain) == Scene3d.Internal.MaterialKey.materialKeyOf(named),
                         Scene3d.Internal.MaterialKey.fullMaterialKeyOf(plain) == Scene3d.Internal.MaterialKey.fullMaterialKeyOf(named)))

    /// ScreenSpace にすると材質の鍵が変わる（同じ Spec の 2 つの材質を staticGroup が 1 つにつながない）。
    @Test
    def testScreenSpaceChangesTheKey(): Unit \ Assert =
        let wet = fieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace));
        Assert.assertFalse(Scene3d.Internal.MaterialKey.materialKeyOf(wet) == Scene3d.Internal.MaterialKey.materialKeyOf(fieldsOf(glossy())))

    /// 後に呼んだ方が勝つ（ScreenSpace → EnvironmentMap で元に戻る）。
    @Test
    def testLastCallWins(): Unit \ Assert =
        let back = fieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace) |> Scene3d.withReflections(Scene3d.Reflections.EnvironmentMap));
        Assert.assertEq(expected = Scene3d.Reflections.EnvironmentMap, back#reflections)

    /// 映り込みを辿るだけの材質は奥が透ける読みを持たず、影の地図に描く（SSR の床の下の影は消えない）。
    @Test
    def testScreenSpaceStillCastsShadow(): Unit \ Assert =
        let triangle = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let wet = Scene3d.meshInstance(triangle, Mat4.identity()) |> Scene3d.withMaterial(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace));
        Assert.assertEq(expected = (false, true),
                        (force fieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace))#seesThrough,
                         Scene3d.Internal.Instances.castsShadowFields(Scene3d.instanceFieldsOf(wet))))

    /// 画面の上の技の入力が無い場面は切らず、reflections が偽の入力を持つ場面は切る。
    @Test
    def testReflectionsOffFollowsScreenInputs(): Unit \ Assert =
        let scene = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), { x = 100.0, y = 100.0 });
        let inputs = (on: Bool) -> Scene3d.screenInputs({ depth = "d", depthRange = 10.0, ambientOcclusion = None, show = None, reflections = on });
        Assert.assertEq(expected = (false, false, true),
                        (Scene3d.Internal.ScreenInputs.reflectionsOff(scene),
                         Scene3d.Internal.ScreenInputs.reflectionsOff({ screenInputs = Some(inputs(true)) | scene }),
                         Scene3d.Internal.ScreenInputs.reflectionsOff({ screenInputs = Some(inputs(false)) | scene })))
}
