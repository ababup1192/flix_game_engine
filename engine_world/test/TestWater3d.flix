mod TestWater3d {

    def layerValues(l: Scene3d.NormalLayer): List[Float64] = l#strength :: l#tiling :: l#scroll#x :: l#scroll#y :: Nil

    def rgbValues(c: Color): List[Float64] = c#r :: c#g :: c#b :: Nil

    /// record は Eq / ToString を持たないので、欄を字と数の列に並べて比べる。
    def flat(s: Water3d.Settings): (String, List[Float64]) =
        (s#normalTexture, List.flatten(layerValues(s#flowA) :: layerValues(s#flowB) :: rgbValues(s#shallowColor) :: rgbValues(s#deepColor) :: rgbValues(s#absorption)
            :: (s#refraction :: s#roughness :: s#foamWidth :: s#unitsPerMeter :: Nil) :: rgbValues(s#foamColor) :: Nil))

    def read(text: String): Result[Util.Json.JsonError, Water3d.Settings] =
        Water3d.Internal.Doc.parse(Water3d.defaults(), text)

    def settled(text: String): (Water3d.Settings, Option[String]) =
        Water3d.Internal.Doc.orFallback(Water3d.defaults(), "canal.water.json", read(text))

    @Test
    def testMissingFieldsReadAsDefaults(): Unit \ Assert =
        let d = Water3d.defaults();
        let (s, line) = settled("{ \"version\": 1, \"roughness\": 0.5, \"flowA\": { \"tiling\": 2.0 } }");
        Assert.assertEq(expected = (flat({ roughness = 0.5, flowA = { tiling = 2.0 | d#flowA } | d }), None), (flat(s), line))

    @Test
    def testEmptyDocReadsAsDefaults(): Unit \ Assert =
        let (s, line) = settled("{}");
        Assert.assertEq(expected = (flat(Water3d.defaults()), None), (flat(s), line))

    @Test
    def testBrokenDocFallsBackToDefaults(): Unit \ Assert =
        let (s, _) = settled("{ \"roughness\": \"smooth\" }");
        Assert.assertEq(expected = flat(Water3d.defaults()), flat(s))

    @Test
    def testBrokenDocSaysOneLineWithPathAndReason(): Unit \ Assert =
        let line = snd(settled("{ \"roughness\": \"smooth\" }")) |> Option.getWithDefault("");
        Assert.assertEq(expected = (true, true, false),
            (String.contains(substr = "canal.water.json", line), String.contains(substr = "roughness は数で書く", line), String.contains(substr = "\n", line)))

    @Test
    def testNotJsonSaysOneLineAndFallsBack(): Unit \ Assert =
        let (s, line) = settled("{ broken");
        Assert.assertEq(expected = (flat(Water3d.defaults()), true), (flat(s), Option.nonEmpty(line)))

    @Test
    def testZeroUnitsPerMeterIsRejected(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(read("{ \"unitsPerMeter\": 0 }")))

    @Test
    def testMissingFileIsNormalAndReadsAsDefaults(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = flat(Water3d.defaults()), flat(Water3d.loadOr("no-such-dir/none.water.json")))

    /// 既定値を替えたらここも直す（絵が変わるので気づくための 1 本）。
    @Test
    def testDefaultsAreStable(): Unit \ Assert =
        let expected = {
            normalTexture = "water_normal",
            flowA = { strength = 0.6, tiling = 4.0, scroll = Vec2.v2(0.02, 0.01) },
            flowB = { strength = 0.4, tiling = 6.7, scroll = Vec2.v2(-0.015, 0.025) },
            shallowColor = { r = 0.55, g = 0.80, b = 0.85 },
            deepColor = { r = 0.04, g = 0.14, b = 0.20 },
            absorption = { r = 0.45, g = 0.12, b = 0.06 },
            refraction = 0.04,
            roughness = 0.08,
            foamWidth = 0.25,
            foamColor = { r = 0.85, g = 0.92, b = 0.95 },
            unitsPerMeter = 1.0
        };
        Assert.assertEq(expected = flat(expected), flat(Water3d.defaults()))

    def fieldsOf(s: Water3d.Settings): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Water3d.material(s))

    def triangle(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    /// 水の材質は不透明で、奥が透ける読みを持ち、映り込みは画面の上で辿る。
    @Test
    def testMaterialIsOpaqueSeeThroughAndScreenSpace(): Unit \ Assert =
        let f = fieldsOf(Water3d.defaults());
        Assert.assertEq(expected = (false, true, Scene3d.Reflections.ScreenSpace), (f#blend, force f#seesThrough, f#reflections))

    /// 水だけが（1 − Fresnel）の旗を立てる。旗は材質の鍵に入り、立てない材質の鍵の字は変わらない。
    @Test
    def testOnlyWaterSetsTransmissionFresnel(): Unit \ Assert =
        let plain = Scene3d.material(Water3d.Internal.Spec.spec(Water3d.defaults()));
        let water = fieldsOf(Water3d.defaults());
        let plainFields = Scene3d.materialFieldsOf(plain);
        Assert.assertEq(expected = (true, false, true, false),
                        (water#transmissionFresnel, plainFields#transmissionFresnel,
                         String.contains(substr = "|tf", Scene3d.Internal.MaterialKey.materialKeyOf(water)),
                         String.contains(substr = "|tf", Scene3d.Internal.MaterialKey.materialKeyOf(plainFields))))

    /// 水の板は写しを読むので影の地図に描かれない。
    @Test
    def testWaterInstanceDoesNotCastShadow(): Unit \ Assert =
        let i = Scene3d.meshInstance(triangle(), Mat4.identity()) |> Scene3d.withMaterial(Water3d.material(Water3d.defaults()));
        Assert.assertFalse(Scene3d.Internal.Instances.castsShadowFields(Scene3d.instanceFieldsOf(i)))

    /// 流れる法線マップは flowA・flowB のまま材質に入る。
    @Test
    def testMaterialCarriesBothNormalFlows(): Unit \ Assert =
        let d = Water3d.defaults();
        let got = match fieldsOf(d)#normalFlows {
            case Some((a, Some(b))) => layerValues(a) ::: layerValues(b)
            case _                  => Nil
        };
        Assert.assertEq(expected = layerValues(d#flowA) ::: layerValues(d#flowB), got)

    /// unitsPerMeter を替えると木が変わる（長さの直しは木の中に効く）。roughness は params なので木は変わらない。
    @Test
    def testUnitsPerMeterChangesTheShaderKeyButRoughnessDoesNot(): Unit \ Assert =
        let key = (s: Water3d.Settings) -> force fieldsOf(s)#shaderHash;
        let d = Water3d.defaults();
        Assert.assertEq(expected = (true, true), (key({ unitsPerMeter = 2.0 | d }) != key(d), key({ roughness = 0.3 | d }) == key(d)))

    /// foamWidth 0 は泡を作らない（木が変わる）。
    @Test
    def testZeroFoamWidthDropsTheFoamTree(): Unit \ Assert =
        let d = Water3d.defaults();
        Assert.assertTrue((force fieldsOf({ foamWidth = 0.0 | d })#shaderHash) != (force fieldsOf(d)#shaderHash))

    /// 既定の値の材質の木の鍵（水の式を直したら気づくための 1 本）。
    @Test
    def testDefaultMaterialShaderKey(): Unit \ Assert =
        Assert.assertEq(expected = -4208466494921189531i64, force fieldsOf(Water3d.defaults())#shaderHash)
}
