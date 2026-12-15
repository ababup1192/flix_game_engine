mod TestSurface3d {
    def defaults(): Surface3d.Settings =
        let dark = Color.rgb(0.0, 0.0, 0.0);
        let c = ShaderDoc.Field.Const;
        {albedo = {r = c(0.8), g = c(0.5), b = c(0.2)}, metallic = c(0.0), roughness = c(0.38),
         probe = {texture = "room", px = dark, nx = dark, py = Color.rgb(0.25, 0.0, 0.0), ny = dark, pz = dark, nz = dark},
         layer = Surface3d.Layer.Ordinary, bounce = 1.0, reflection = 0.0, wear = 0.0, light = Vec3.v3(0.0, 1.0, 0.0)}

    def observed(s: Surface3d.Settings, eye: Vec3.Vec3): Scene3d.MaterialFields =
        let item = Scene3d.meshInstance(Mesh3d.fromPolygons(Nil), Mat4.identity())
            |> Scene3d.withMaterial(Surface3d.material(s)) |> Surface3d.view(eye);
        let i = Scene3d.instanceFieldsOf(item);
        match i#material {
            case Some(m) => Scene3d.materialFieldsOf(m)
            case None => bug!("missing surface")
        }

    def sample(s: Surface3d.Settings, eye: Vec3.Vec3): ShaderEval.MaterialSample =
        let f = observed(s, eye);
        let tex = {width = 1, height = 1, pixels = Vector#{-1}};
        let input = {spec = f#spec, params = f#params, emission = f#emission, metallicRoughness = f#metallicRoughnessShade,
            readsMaterialOcclusion = false, textures = Map.insert("room", Vector#{tex}, Map.empty()), repeat = false};
        let p = {normal = Vec3.v3(0.0, 1.0, 0.0), world = Vec3.zero(), offset = Vec3.zero(), uv = {x = 0.2, y = 0.3}, color = Color.rgb(1.0, 1.0, 1.0)};
        ShaderEval.evalMaterial3d(ShaderEval.compileMaterial(input), p, 0.0)

    def atlasRed(index: Float64): Float64 =
        let s = {bounce = 0.0, reflection = 1.0, roughness = ShaderDoc.Field.Const(0.0),
            layer = Surface3d.Layer.Glass({ior = 3.0, distortion = 0.0}) | defaults()};
        let atlas = {columns = 2, rows = 1, inset = 0.49, frame = ShaderDoc.Field.Const(index)};
        let f = Scene3d.materialFieldsOf(Surface3d.materialWithAtlas(atlas, s));
        let tex = {width = 2, height = 1, pixels = Vector#{-16777216,-1}};
        let input = {spec = f#spec, params = Map.insert("surfEyeY", 1.0, f#params), emission = f#emission,
            metallicRoughness = f#metallicRoughnessShade, readsMaterialOcclusion = false,
            textures = Map.insert("room", Vector#{tex}, Map.empty()), repeat = false};
        let p = {normal = Vec3.v3(0.0,1.0,0.0), world = Vec3.zero(), offset = Vec3.zero(),
            uv = {x = 0.5,y = 0.5},color = Color.rgb(1.0,1.0,1.0)};
        ShaderEval.evalMaterial3d(ShaderEval.compileMaterial(input),p,0.0)#emission#r

    @Test
    def testAtlasClampsBothEnds(): Unit \ Assert =
        Assert.assertEq(expected = (atlasRed(0.0),atlasRed(1.0)), (atlasRed(-1.0),atlasRed(2.0)));
        Assert.assertEq(expected = true, atlasRed(0.0) < 0.01 and atlasRed(1.0) > 0.5)

    @Test
    def testAtlasBlendsInLinearLight(): Unit \ Assert =
        // 反射率 0.25、白と黒の中点。線形光の 0.125 は sRGB で約 0.389。
        let value = atlasRed(0.5);
        Assert.assertEq(expected = true, value > 0.385 and value < 0.395)

    @Test
    def testScatteringHasStableShaderAndUsesDepth(): Unit \ Assert =
        let make = LightVolume3d.projector({right = Vec3.v3(1.0,0.0,0.0),up = Vec3.v3(0.0,1.0,0.0),
            towardLight = Vec3.v3(0.0,0.0,1.0), width = 2.0, height = 2.0, depth = 2.0, range = 5.0,
            steps = 4, tint = Color.rgb(1.0,1.0,1.0), mask = "window"});
        let fields = density -> match Scene3d.instanceFieldsOf(make({eye = Vec3.zero(), center = Vec3.v3(0.0,0.0,1.0), density = density}))#material {
            case Some(m) => Scene3d.materialFieldsOf(m)
            case None => bug!("expected scatter material")
        };
        let a = fields(0.0);
        let b = fields(0.1);
        Assert.assertEq(expected = true, a#blend and a#doubleSided and (force a#shaderHash) == (force b#shaderHash) and a#params != b#params);
        Assert.assertEq(expected = true, ShaderDoc.readsOpaqueCopy(a#spec,a#emission,a#metallicRoughnessShade))

    @Test
    def testDiffuseProbeFace(): Unit \ Assert =
        let a = sample(defaults(), Vec3.v3(0.0, 2.0, 0.0));
        let b = sample(defaults(), Vec3.v3(0.0, -2.0, 0.0));
        Assert.assertEq(expected = (Num.roundInt(1000.0 * Texture3d.linearToSrgb(0.25 * Texture3d.srgbToLinear(0.8))), 0), (Num.roundInt(a#emission#r * 1000.0), Num.roundInt(b#emission#r * 1000.0)))

    @Test
    def testAnisotropicAxis(): Unit \ Assert =
        let brightness = axis -> {
            let s = {bounce = 0.0, layer = Surface3d.Layer.Brushed({axis = axis, anisotropy = 0.8}) | defaults()};
            let hit = sample(s, Vec3.v3(0.6, 1.0, 0.0));
            hit#emission#r
        };
        Assert.assertEq(expected = true, brightness(Vec3.v3(1.0, 0.0, 0.0)) > brightness(Vec3.v3(0.0, 0.0, 1.0)))

    @Test
    def testParallelTangentAndEyeAtSurface(): Unit \ Assert =
        let s = {roughness = ShaderDoc.Field.Const(0.0), layer = Surface3d.Layer.Brushed({axis = Vec3.v3(0.0, 1.0, 0.0), anisotropy = 1.0}) | defaults()};
        let a = sample(s, Vec3.zero());
        Assert.assertEq(expected = true, a#emission#r >= 0.0 and a#emission#r < 2.0)

    @Test
    def testBrushedRetainsPolishedRoughness(): Unit \ Assert =
        let s = {metallic = ShaderDoc.Field.Const(1.0), roughness = ShaderDoc.Field.Const(0.25),
                 layer = Surface3d.Layer.Brushed({axis = Vec3.v3(1.0, 0.0, 0.0), anisotropy = 0.8}) | defaults()};
        let hit = sample(s, Vec3.v3(0.0, 1.0, 0.0));
        Assert.assertEq(expected = Some((1.0, 0.25)), hit#metallicRoughness)

    @Test
    def testFabricResponseToRoughness(): Unit \ Assert =
        let s = {bounce = 0.0, layer = Surface3d.Layer.Cloth({sheen = 1.0}) | defaults()};
        let eye = Vec3.v3(1.0, 0.5, 0.0);
        let fine = sample({roughness = ShaderDoc.Field.Const(0.25) | s}, eye);
        let coarse = sample({roughness = ShaderDoc.Field.Const(1.0) | s}, eye);
        Assert.assertEq(expected = true, coarse#emission#r > fine#emission#r)

    @Test
    def testZeroSheenDisablesFiberLight(): Unit \ Assert =
        let s = {bounce = 0.0, layer = Surface3d.Layer.Cloth({sheen = 0.0}) | defaults()};
        let hit = sample(s, Vec3.v3(1.0, 0.1, 0.0));
        Assert.assertEq(expected = 0.0, hit#emission#r)

    @Test
    def testSheen(): Unit \ Assert =
        let s = {bounce = 0.0, layer = Surface3d.Layer.Cloth({sheen = 0.7}) | defaults()};
        let a = sample(s, Vec3.v3(0.0, 1.0, 0.0));
        let b = sample(s, Vec3.v3(1.0, 0.1, 0.0));
        Assert.assertEq(expected = true, b#emission#r > a#emission#r)

    @Test
    def testGlassReflectsMoreAtGrazingAngles(): Unit \ Assert =
        let s = {reflection = 1.0, layer = Surface3d.Layer.Glass({ior = 1.5, distortion = 0.002}) | defaults()};
        let a = sample(s, Vec3.v3(0.0, 1.0, 0.0));
        let b = sample(s, Vec3.v3(1.0, 0.1, 0.0));
        Assert.assertEq(expected = true, b#emission#r > a#emission#r and a#alpha < 1.0)

    @Test
    def testGlassNeutralTransmission(): Unit \ Assert =
        let one = ShaderDoc.Field.Const(1.0);
        let s = {albedo = {r = one, g = one, b = one}, layer = Surface3d.Layer.Glass({ior = 1.0, distortion = 0.0}) | defaults()};
        let f = observed(s, Vec3.v3(0.0, 1.0, 0.0));
        let input = {spec = f#spec, params = f#params, emission = f#emission, metallicRoughness = None,
            readsMaterialOcclusion = false, textures = Map.empty(), repeat = false};
        let p = {normal = Vec3.v3(0.0, 1.0, 0.0), world = Vec3.zero(), offset = Vec3.zero(), uv = {x = 0.2, y = 0.3}, color = Color.rgb(1.0, 1.0, 1.0)};
        let copy = ShaderEval.hdrTextureOf(1, 1, Vector#{0.25, 0.5, 0.75, 10.0});
        let compiled = ShaderEval.compileMaterialWithCopy(input, copy);
        let hit = ShaderEval.evalMaterial3dMipCopy(compiled, p, p, p, 0.0, 0.5, 0.5, 0.0, 0.0, 1.0, -1.0);
        let rgb = hit#emission;
        Assert.assertEq(expected = (250, 500, 750), (Num.roundInt(rgb#r * 1000.0), Num.roundInt(rgb#g * 1000.0), Num.roundInt(rgb#b * 1000.0)))

    @Test
    def testUnrelatedMaterialRetainsParams(): Unit \ Assert =
        let mat = Scene3d.solidMaterial(Color.rgb(1.0, 0.5, 0.0)) |> Scene3d.withParams(Map.insert("x", 42.0, Map.empty()));
        let item = Scene3d.meshInstance(Mesh3d.fromPolygons(Nil), Mat4.identity()) |> Scene3d.withMaterial(mat) |> Surface3d.view(Vec3.one());
        let i = Scene3d.instanceFieldsOf(item);
        let names = Option.map(m -> {let f = Scene3d.materialFieldsOf(m); f#params}, i#material);
        Assert.assertEq(expected = Some(Map.insert("x", 42.0, Map.empty())), names)

    @Test
    def testThinSheetDistinctFromDoubleSided(): Unit \ Assert =
        let base = Scene3d.solidMaterial(Color.rgb8(40, 90, 10));
        let sheet = Scene3d.materialFieldsOf(Scene3d.withThinSheet(base));
        let plain = Scene3d.materialFieldsOf(Scene3d.withDoubleSided(true, base));
        Assert.assertEq(expected = (true, true, false), (sheet#doubleSided, sheet#thinSheet, plain#thinSheet))

    @Test
    def testScreenGlass(): Unit \ Assert =
        let m = Scene3d.materialFieldsOf(Surface3d.glass({transmittance = {r = 0.9, g = 0.92, b = 0.95}, distortion = 0.003, roughness = 0.1}));
        Assert.assertEq(expected = (true, true, true), (force m#seesThrough, m#transmissionFresnel, m#reflections == Scene3d.Reflections.ScreenSpace))
}
