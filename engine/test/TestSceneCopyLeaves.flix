// TestSceneCopyLeaves — 不透明の写しを読む葉 ShaderDoc.Field.SceneColor・SceneDepthDifference の JSON・鍵・値・材質の seesThrough と、影の地図から外す決まり。
mod TestSceneCopyLeaves {
    def zero(): ShaderDoc.Field = ShaderDoc.Field.Const(0.0)

    def behind(chan: ShaderDoc.TexChan, refraction: Float64): ShaderDoc.Field =
        ShaderDoc.Field.SceneColor({ chan = chan, refraction = refraction, dx = zero(), dy = zero() })

    def depthGap(vertical: Bool): ShaderDoc.Field = ShaderDoc.Field.SceneDepthDifference({ vertical = vertical })

    def specOf(shade: ShaderDoc.Shade, alpha: ShaderDoc.Field): ShaderDoc.Spec =
        { name = "copy", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = shade, alpha = alpha }) }

    def solid(): ShaderDoc.Shade = ShaderDoc.Shade.Solid(Color.rgb(0.2, 0.4, 0.8))

    def plainSpec(): ShaderDoc.Spec = specOf(solid(), ShaderDoc.Field.Const(1.0))

    def glassMaterial(): Scene3d.Material3d =
        Scene3d.material(plainSpec())
            |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R, 0.03), g = behind(ShaderDoc.TexChan.G, 0.03), b = behind(ShaderDoc.TexChan.B, 0.03) }))

    def softMaterial(): Scene3d.Material3d =
        Scene3d.material(specOf(solid(), ShaderDoc.Field.Smoothstep({ lo = 0.0, hi = 0.3, of = depthGap(false) })))

    def triangle(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def seesThroughOf(m: Scene3d.Material3d): Bool = force Scene3d.materialFieldsOf(m)#seesThrough

    def castsOf(i: Scene3d.Instance3d): Bool = Scene3d.Internal.Instances.castsShadowFields(Scene3d.instanceFieldsOf(i))

    /// SceneColor を emission に書いた材質も、SceneDepthDifference を α に書いた材質も、奥が透ける読みを持つ。ほかは持たない。
    @Test
    def testSeesThroughFollowsTheLeaves(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, false), (seesThroughOf(glassMaterial()), seesThroughOf(softMaterial()), seesThroughOf(Scene3d.material(plainSpec()))))

    /// 奥が透ける材質の置いた物は影の地図に描かない（withInstanceCastShadows を書かなくても）。普通の物は描く。
    @Test
    def testSeeThroughInstanceDoesNotCastShadow(): Unit \ Assert =
        let at = (m: Scene3d.Material3d) -> Scene3d.meshInstance(triangle(), Mat4.identity()) |> Scene3d.withMaterial(m);
        Assert.assertEq(expected = (false, false, true), (castsOf(at(glassMaterial())), castsOf(at(softMaterial())), castsOf(at(Scene3d.material(plainSpec())))))

    /// 偽にした置いた物は、奥が透けない材質でも影を落とさない。
    @Test
    def testQuietPlainInstanceDoesNotCast(): Unit \ Assert =
        Assert.assertFalse(castsOf(Scene3d.meshInstance(triangle(), Mat4.identity()) |> Scene3d.withInstanceCastShadows(false)))

    /// 2 つの葉の JSON は書いて読み直すと同じ（葉の中の dx・dy の場も）。
    @Test
    def testLeavesRoundTripThroughJson(): Unit \ Assert =
        let spec = specOf(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R, 0.05), g = zero(), b = zero() }),
                          ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(1.0), b = depthGap(true) }));
        let json = ShaderJson.toJson(spec);
        Assert.assertEq(expected = Ok(ToString.toString(json)), ShaderJson.parse(json) |> Result.map(s -> ToString.toString(ShaderJson.toJson(s))))

    /// 葉の違い（chan・refraction・vertical）は材質の木の鍵を変える。
    @Test
    def testLeafFieldsChangeTheShaderKey(): Unit \ Assert =
        let keyOf = (f: ShaderDoc.Field) -> ShaderGen.hashMaterial(plainSpec(), Some(ShaderDoc.Shade.Rgb({ r = f, g = zero(), b = zero() })), None);
        Assert.assertTrue(keyOf(behind(ShaderDoc.TexChan.R, 0.03)) != keyOf(behind(ShaderDoc.TexChan.G, 0.03))
                          and keyOf(behind(ShaderDoc.TexChan.R, 0.03)) != keyOf(behind(ShaderDoc.TexChan.R, 0.04))
                          and keyOf(depthGap(true)) != keyOf(depthGap(false))
                          and keyOf(depthGap(true)) != keyOf(behind(ShaderDoc.TexChan.R, 0.03)))

    /// 写しを読める描き手が無い所の値: SceneColor は 0・SceneDepthDifference は 1000（GLSL の式も同じ定数）。
    @Test
    def testUnreadableValuesAreZeroAndThousand(): Unit \ Assert =
        let glsl = ShaderGen.compile3d(specOf(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R, 0.03), g = depthGap(false), b = zero() }), ShaderDoc.Field.Const(1.0)), None, None, false);
        Assert.assertTrue(String.contains(substr = "1000.0", glsl#functions))
}
