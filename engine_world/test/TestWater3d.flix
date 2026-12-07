mod TestWater3d {

    def layerValues(l: Scene3d.NormalLayer): List[Float64] = l#strength :: l#tiling :: l#scroll#x :: l#scroll#y :: Nil

    def rgbValues(c: Color): List[Float64] = c#r :: c#g :: c#b :: Nil

    /// record は Eq / ToString を持たないので、欄を字と数の列に並べて比べる。
    def flat(s: Water3d.Settings): (String, List[Float64]) =
        (s#normalTexture, List.flatten(layerValues(s#flowA) :: layerValues(s#flowB) :: rgbValues(s#shallowColor) :: rgbValues(s#deepColor) :: rgbValues(s#absorption)
            :: (s#refraction :: s#roughness :: s#foamWidth :: s#unitsPerMeter :: s#crestFoam :: s#crestStart :: Nil) :: rgbValues(s#foamColor) :: wavesValues(s) :: Nil))

    /// Doc の字を既定値の上に読む。返すのは読んだ値と言った行（JSON として読めなければ既定値と 1 行）。
    def settled(text: String): (Water3d.Settings, List[String]) =
        DocJson.parse(text) |> Option.map(DocSpec.read(Water3d.Internal.Doc.spec(), Water3d.defaults()))
            |> Option.getWithDefault((Water3d.defaults(), "JSON として読めない" :: Nil))

    @Test
    def testMissingFieldsReadAsDefaults(): Unit \ Assert =
        let d = Water3d.defaults();
        let (s, line) = settled("{ \"version\": 1, \"roughness\": 0.5, \"flowA\": { \"tiling\": 2.0 } }");
        Assert.assertEq(expected = (flat({ roughness = 0.5, flowA = { tiling = 2.0 | d#flowA } | d }), Nil), (flat(s), line))

    @Test
    def testEmptyDocReadsAsDefaults(): Unit \ Assert =
        let (s, line) = settled("{}");
        Assert.assertEq(expected = (flat(Water3d.defaults()), Nil), (flat(s), line))

    @Test
    def testBrokenFieldSaysOneLineWithTheKeyAndReason(): Unit \ Assert =
        let (_, lines) = settled("{ \"roughness\": \"smooth\" }");
        Assert.assertEq(expected = (1, true), (List.length(lines), List.forAll(l -> String.contains(substr = "roughness", l), lines)))

    @Test
    def testBrokenFieldKeepsTheOtherFields(): Unit \ Assert =
        let d = Water3d.defaults();
        let (s, _) = settled("{ \"roughness\": \"smooth\", \"foamWidth\": 0.5 }");
        Assert.assertEq(expected = flat({ foamWidth = 0.5 | d }), flat(s))

    @Test
    def testNotAnObjectFallsBackToDefaults(): Unit \ Assert =
        let (s, lines) = settled("[1]");
        Assert.assertEq(expected = (flat(Water3d.defaults()), 1), (flat(s), List.length(lines)))

    @Test
    def testZeroUnitsPerMeterKeepsTheDefaultAndSaysOneLine(): Unit \ Assert =
        let (s, lines) = settled("{ \"unitsPerMeter\": 0 }");
        Assert.assertEq(expected = (1.0, 1), (s#unitsPerMeter, List.length(lines)))

    @Test
    def testNonPositiveTilingKeepsTheWholeLayerAndSaysOneLine(): Unit \ Assert =
        let (s, lines) = settled("{ \"flowA\": { \"strength\": 0.9, \"tiling\": 0 } }");
        Assert.assertEq(expected = (flat(Water3d.defaults()), 1), (flat(s), List.length(lines)))

    /// 入れ子の欄の知らない鍵（打ち間違い）は黙って捨てず 1 行。
    @Test
    def testMisspelledKeyInsideFlowIsSaid(): Unit \ Assert =
        let (_, lines) = settled("{ \"flowA\": { \"tilng\": 2.0 } }");
        Assert.assertEq(expected = 1, List.length(lines))

    /// 古い版が読んでいた形（全欄・色は [r, g, b]・scroll は [x, y]）を前と同じ値で読む。
    @Test
    def testOldShapedDocReadsTheSameValues(): Unit \ Assert =
        let text = "{ \"version\": 1, \"normalTexture\": \"canal_n\","
            + " \"flowA\": { \"strength\": 0.5, \"tiling\": 3.0, \"scroll\": [0.1, 0.2] },"
            + " \"flowB\": { \"strength\": 0.3, \"tiling\": 5.0, \"scroll\": [-0.1, 0.05] },"
            + " \"shallowColor\": [0.5, 0.6, 0.7], \"deepColor\": [0.01, 0.02, 0.03], \"absorption\": [0.4, 0.1, 0.05],"
            + " \"refraction\": 0.1, \"roughness\": 0.2, \"foamWidth\": 0.3, \"foamColor\": [0.9, 0.8, 0.7], \"unitsPerMeter\": 2.0 }";
        let (s, lines) = settled(text);
        let expected = {
            normalTexture = "canal_n", flowA = { strength = 0.5, tiling = 3.0, scroll = Vec2.v2(0.1, 0.2) },
            flowB = { strength = 0.3, tiling = 5.0, scroll = Vec2.v2(-0.1, 0.05) },
            shallowColor = { r = 0.5, g = 0.6, b = 0.7 }, deepColor = { r = 0.01, g = 0.02, b = 0.03 }, absorption = { r = 0.4, g = 0.1, b = 0.05 },
            refraction = 0.1, roughness = 0.2, foamWidth = 0.3, foamColor = { r = 0.9, g = 0.8, b = 0.7 }, unitsPerMeter = 2.0,
            waves = Water3d.defaults()#waves, crestFoam = 0.0, crestStart = 0.6
        };
        Assert.assertEq(expected = (flat(expected), Nil), (flat(s), lines))

    /// docs/water.schema.json は spec から書いた物と同じ。書き直すのは DocSpec.writeSchemas。
    @Test
    def testWaterSchemaFileMatchesTheSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(List#{
            DocSpec.file(Water3d.Internal.Doc.spec(), Water3d.defaults(), "test/assets/docspec/empty.water.json", "../docs/water.schema.json") }))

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
            unitsPerMeter = 1.0,
            waves = Scene3d.waves(18.0, 0.0),
            crestFoam = 0.0,
            crestStart = 0.6
        };
        Assert.assertEq(expected = flat(expected), flat(Water3d.defaults()))

    def fieldsOf(s: Water3d.Settings): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Water3d.material(s))

    def triangle(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    /// 水の材質は不透明（半透明にしない）。
    @Test
    def testMaterialIsOpaque(): Unit \ Assert =
        Assert.assertFalse(fieldsOf(Water3d.defaults())#blend)

    /// 水の材質は奥が透ける読みを持つ。
    @Test
    def testMaterialSeesThrough(): Unit \ Assert =
        Assert.assertTrue(force fieldsOf(Water3d.defaults())#seesThrough)

    /// 映り込みは画面の上で辿る。
    @Test
    def testMaterialReflectsInScreenSpace(): Unit \ Assert =
        Assert.assertEq(expected = Scene3d.Reflections.ScreenSpace, fieldsOf(Water3d.defaults())#reflections)

    /// 水は（1 − Fresnel）の旗を立てる。
    @Test
    def testWaterSetsTransmissionFresnel(): Unit \ Assert =
        Assert.assertTrue(fieldsOf(Water3d.defaults())#transmissionFresnel)

    /// 旗を立てない材質は立てない。
    @Test
    def testPlainMaterialDoesNotSetTransmissionFresnel(): Unit \ Assert =
        Assert.assertFalse(Scene3d.materialFieldsOf(Scene3d.material(Water3d.Internal.Spec.spec(Water3d.defaults())))#transmissionFresnel)

    /// 旗は材質の鍵に入る。
    @Test
    def testTransmissionFresnelIsInTheMaterialKey(): Unit \ Assert =
        Assert.assertTrue(String.contains(substr = "|tf", Scene3d.Internal.MaterialKey.materialKeyOf(fieldsOf(Water3d.defaults()))))

    /// 旗の無い材質の鍵の字は変わらない。
    @Test
    def testPlainMaterialKeyHasNoTransmissionField(): Unit \ Assert =
        Assert.assertFalse(String.contains(substr = "|tf", Scene3d.Internal.MaterialKey.materialKeyOf(Scene3d.materialFieldsOf(Scene3d.material(Water3d.Internal.Spec.spec(Water3d.defaults()))))))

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

    def keyOf(s: Water3d.Settings): Int64 = force fieldsOf(s)#shaderHash

    /// unitsPerMeter を替えると木が変わる（長さの直しは木の中に効く）。
    @Test
    def testUnitsPerMeterChangesTheShaderKey(): Unit \ Assert =
        Assert.assertTrue(keyOf({ unitsPerMeter = 2.0 | Water3d.defaults() }) != keyOf(Water3d.defaults()))

    /// roughness は params なので木は変わらない。
    @Test
    def testRoughnessDoesNotChangeTheShaderKey(): Unit \ Assert =
        Assert.assertEq(expected = keyOf(Water3d.defaults()), keyOf({ roughness = 0.3 | Water3d.defaults() }))

    /// unitsPerMeter が 0 以下なら 1e-6 に直す。
    @Test
    def testNonPositiveUnitsPerMeterBecomesTiny(): Unit \ Assert =
        Assert.assertEq(expected = 1.0e-6, Water3d.Internal.Spec.validLength({ unitsPerMeter = 0.0 | Water3d.defaults() }) |> fst |> (s -> s#unitsPerMeter))

    /// 直した時は 1 行知らせる。
    @Test
    def testNonPositiveUnitsPerMeterSaysOneLine(): Unit \ Assert =
        Assert.assertTrue(Water3d.Internal.Spec.validLength({ unitsPerMeter = -1.0 | Water3d.defaults() }) |> snd |> Option.nonEmpty)

    /// 正の値は黙ってそのまま。
    @Test
    def testPositiveUnitsPerMeterIsQuiet(): Unit \ Assert =
        Assert.assertTrue(Water3d.Internal.Spec.validLength(Water3d.defaults()) |> snd |> Option.isEmpty)

    /// foamWidth 0 は泡を作らない（木が変わる）。
    @Test
    def testZeroFoamWidthDropsTheFoamTree(): Unit \ Assert =
        Assert.assertTrue(keyOf({ foamWidth = 0.0 | Water3d.defaults() }) != keyOf(Water3d.defaults()))

    def depthPoint(): ShaderEval.SurfacePoint =
        { world = Vec3.zero(), normal = Vec3.v3(0.0, 1.0, 0.0), uv = { x = 0.0, y = 0.0 }, color = Color.rgb(1.0, 1.0, 1.0), offset = Vec3.zero() }

    /// 底の色が白・屈折と泡なしの水を、奥まで 1 m の画素で評価した emission の成分（線形の量）。残る割合がそのまま出る。
    def remainingAtOneMeter(pick: Color -> Float64): Float64 =
        let s = { shallowColor = { r = 1.0, g = 1.0, b = 1.0 }, refraction = 0.0, foamWidth = 0.0 | Water3d.defaults() };
        let input = { spec = Water3d.Internal.Spec.spec(s), emission = Some(Water3d.Internal.Spec.emission(s)), metallicRoughness = None,
                      readsMaterialOcclusion = false, params = Map.empty(), textures = Map.empty(), repeat = false };
        let copy = ShaderEval.hdrTextureOf(2, 1, Vector#{ 1.0, 1.0, 1.0, 5.0, 1.0, 1.0, 1.0, 5.0 });
        let e = ShaderEval.evalMaterial3dMipCopy(ShaderEval.compileMaterialWithCopy(input, copy), depthPoint(), depthPoint(), depthPoint(), 0.0, 0.5, 0.5, 0.0, 0.0, 4.0, 0.0)#emission;
        Texture3d.srgbToLinear(pick({ r = e#r, g = e#g, b = e#b }))

    def closeWithin(expected: Float64, tolerance: Float64, got: Float64): Bool = Float64.abs(got - expected) <= expected * tolerance

    /// 深さ 1 m で赤が e^(−absorption) だけ残る（近似のずれは 1% 以内）。
    @Test
    def testRedRemainsAsExponentialAfterOneMeter(): Unit \ Assert =
        Assert.assertTrue(closeWithin(Float64.exp(0.0 - Water3d.defaults()#absorption#r), 0.01, remainingAtOneMeter(c -> c#r)))

    /// 緑も同じ式で残る。
    @Test
    def testGreenRemainsAsExponentialAfterOneMeter(): Unit \ Assert =
        Assert.assertTrue(closeWithin(Float64.exp(0.0 - Water3d.defaults()#absorption#g), 0.01, remainingAtOneMeter(c -> c#g)))


    // ── 波（waves）と波の頂の泡（crestFoam） ──

    /// 波の欄（波長・高さ・速さ・とがり・頂点の色の重み）を並べる。
    def wavesValues(s: Water3d.Settings): List[Float64] =
        let w = s#waves;
        w#direction#x :: w#direction#y :: w#wavelength :: w#amplitude :: w#speed :: w#choppiness :: (if (w#vertexColorWeight) 1.0 else 0.0) :: Nil

    /// Doc の waves は、書いた欄だけを替え、残りを既定（波長 18・高さ 0）の値で読む。
    @Test
    def testDocWavesReadMissingFieldsAsDefaults(): Unit \ Assert =
        let (s, _) = settled("{ \"version\": 1, \"waves\": { \"wavelength\": 12.0, \"direction\": [0.0, -1.0] } }");
        Assert.assertEq(expected = 0.0 :: -1.0 :: 12.0 :: 0.0 :: 1.0 :: 1.0 :: 0.0 :: Nil, wavesValues(s))

    /// 既定の水は揺らさない（高さ 0）。
    @Test
    def testDefaultWaterDoesNotWave(): Unit \ Assert =
        Assert.assertEq(expected = None, Scene3d.wavesOf(Water3d.material(Water3d.defaults())) |> Option.map(w -> w#amplitude))

    /// 波長が 0 の波は読めない（波の欄ぜんぶを既定値のまま 1 行言う）。
    @Test
    def testDocRejectsZeroWavelength(): Unit \ Assert =
        let (s, lines) = settled("{ \"waves\": { \"wavelength\": 0.0, \"amplitude\": 0.5 } }");
        Assert.assertEq(expected = (wavesValues(Water3d.defaults()), true), (wavesValues(s), List.exists(l -> String.contains(substr = "waves", l), lines)))

    /// 波のある水の材質は、長さを m から場面の長さへ直した波を持つ（unitsPerMeter 2 なら波長も高さも 2 倍）。
    @Test
    def testWavesAreScaledToSceneLength(): Unit \ Assert =
        let s = { waves = Scene3d.waves(10.0, 0.25), unitsPerMeter = 2.0 | Water3d.defaults() };
        let got = Scene3d.wavesOf(Water3d.material(s)) |> Option.map(w -> (w#wavelength, w#amplitude));
        Assert.assertEq(expected = Some((20.0, 0.5)), got)

    /// 波の頂の泡を出す水の材質だけが、頂点を動かした量を読む（既定の水は読まない）。
    @Test
    def testCrestFoamReadsPositionOffset(): Unit \ Assert =
        let foamy = { waves = Scene3d.waves(10.0, 0.25), crestFoam = 0.6 | Water3d.defaults() };
        Assert.assertEq(expected = (false, true), (force fieldsOf(Water3d.defaults())#readsOffset, force fieldsOf(foamy)#readsOffset))

    /// 波があっても crestFoam が 0 なら、水の材質の木は波の無い水と同じ。
    @Test
    def testWavesWithoutCrestFoamKeepTheTree(): Unit \ Assert =
        let wavy = { waves = Scene3d.waves(10.0, 0.25) | Water3d.defaults() };
        Assert.assertEq(expected = force fieldsOf(Water3d.defaults())#shaderHash, force fieldsOf(wavy)#shaderHash)

    /// 既定の値の材質の木の鍵（水の式を直したら気づくための 1 本）。
    @Test
    def testDefaultMaterialShaderKey(): Unit \ Assert =
        Assert.assertEq(expected = -4635947413998450189i64, force fieldsOf(Water3d.defaults())#shaderHash)
}
