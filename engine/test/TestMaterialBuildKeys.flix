// 材質の木から導く欄（shaderHash・texReads）を引き継ぐ口（Scene3d.withSpecName・withoutMetallicRoughness）と、
// 絵の名前まで比べる木の比べ（ShaderDoc.Internal.SpecKey.eqMaterialExact）。
mod TestMaterialBuildKeys {

    def texField(name: String): ShaderDoc.Field =
        ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear, of = ShaderDoc.Field.Tex({ name = name, chan = ShaderDoc.TexChan.R }) })

    /// 名前 name の、絵 "base" を読む spec。
    def specNamed(name: String): ShaderDoc.Spec =
        { name = name, cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = texField("base"), g = texField("base"), b = texField("base") }), alpha = ShaderDoc.Field.Const(1.0) }) }

    /// withSpecName の後の鍵と絵の組は、初めからその名前で作った材質と同じ。
    @Test
    def testSpecNameKeysMatchAFreshMaterial(): Unit \ Assert =
        let renamed = Scene3d.materialFieldsOf(Scene3d.material(specNamed("a")) |> Scene3d.withSpecName("b"));
        let fresh = Scene3d.materialFieldsOf(Scene3d.material(specNamed("b")));
        Assert.assertEq(expected = (force fresh#shaderHash, Scene3d.Backend.materialTexReadsOf(fresh)),
                        (force renamed#shaderHash, Scene3d.Backend.materialTexReadsOf(renamed)))

    /// withSpecName で名前を替えると鍵も替わる（名前は GLSL のプログラムの名前に出る）。
    @Test
    def testSpecNameChangesTheHash(): Unit \ Assert =
        let before = Scene3d.materialFieldsOf(Scene3d.material(specNamed("a")));
        let after = Scene3d.materialFieldsOf(Scene3d.material(specNamed("a")) |> Scene3d.withSpecName("b"));
        Assert.assertFalse(force before#shaderHash == force after#shaderHash)

    /// withoutMetallicRoughness の後は、metallic と roughness の絵を読まない。
    @Test
    def testWithoutMetallicRoughnessDropsItsTexture(): Unit \ Assert =
        let m = Scene3d.material(specNamed("a")) |> Scene3d.withMetallicRoughnessTexture("mr") |> Scene3d.withoutMetallicRoughness;
        Assert.assertEq(expected = "base" :: Nil, Scene3d.Backend.materialTexReadsOf(Scene3d.materialFieldsOf(m)) |> List.map(fst) |> List.distinct)

    /// emission だけが別の絵を読む 2 つの材質は、名前まで比べると違い、番号で比べる eqMaterial では同じ。
    @Test
    def testExactComparisonTellsEmissionTexturesApart(): Unit \ Assert =
        let glow = (name: String) -> Scene3d.materialFieldsOf(Scene3d.material(specNamed("a")) |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = texField(name), g = texField(name), b = texField(name) })));
        let (a, b) = (glow("e1"), glow("e2"));
        Assert.assertEq(expected = (false, true),
            (ShaderDoc.Internal.SpecKey.eqMaterialExact(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade),
             ShaderGen.eqMaterial(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade)))

    /// solidMaterial は単色の不透明 Spec を持ち、絵も発光も持たない。
    @Test
    def testSolidMaterialUsesSolidShadeAndOpaqueAlpha(): Unit \ Assert =
        let c = Color.rgb(0.2, 0.5, 0.8);
        let f = Scene3d.materialFieldsOf(Scene3d.solidMaterial(c));
        let ok = match f#spec#out {
            case ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(s), alpha = ShaderDoc.Field.Const(a) }) =>
                s#r == c#r and s#g == c#g and s#b == c#b and a == 1.0
            case _ => false
        };
        Assert.assertEq(expected = (true, true, Nil), (ok, Option.isEmpty(f#emission), Scene3d.Backend.materialTexReadsOf(f)))

    /// emissiveMaterial はベース色と発光色に同じ色を入れ、強さを emissionIntensity に設定する。
    @Test
    def testEmissiveMaterialSetsEmissionAndIntensity(): Unit \ Assert =
        let c = Color.rgb(1.0, 0.6, 0.2);
        let lit = Scene3d.materialFieldsOf(Scene3d.emissiveMaterial(c, 2.5));
        let hasGlow = match lit#emission {
            case Some(ShaderDoc.Shade.Solid(s)) => s#r == c#r and s#g == c#g and s#b == c#b
            case _ => false
        };
        Assert.assertEq(expected = (true, 2.5), (hasGlow, lit#emissionIntensity))

    @Test
    def testWithClearcoatClampsAndRequiresMetallicRoughness(): Unit \ Assert =
        let plain = Scene3d.solidMaterial(Color.rgb(0.8, 0.1, 0.1)) |> Scene3d.withClearcoat(1.5, -0.2);
        let pbr = plain |> Scene3d.withMetallicRoughness(0.1, 0.4);
        let stripped = pbr |> Scene3d.withoutClearcoat;
        let stored = Scene3d.materialFieldsOf(pbr)#clearcoat |> Option.map(c -> (c#strength, c#roughness));
        Assert.assertEq(
            expected = (Some((1.0, 0.0)), false, true, None),
            (stored, Scene3d.Backend.hasClearcoat(Scene3d.materialFieldsOf(plain)), Scene3d.Backend.hasClearcoat(Scene3d.materialFieldsOf(pbr)), Scene3d.materialFieldsOf(stripped)#clearcoat |> Option.map(c -> c#strength))
        )
}
