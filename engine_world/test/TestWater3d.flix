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
}
