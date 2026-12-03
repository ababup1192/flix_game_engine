// TestScene3dWind — 材質の風（Scene3d.withWind）の欄と、頂点を動かす量の式 Scene3d.windOffsetAt。
// GL・WebGPU の頂点シェーダー（Render3dShaders.windOffset）と CPU の描き手が同じ値と式を使うので、ここで値を固める。
mod TestScene3dWind {
    /// 色だけの材質。
    def plainMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "wind", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) })

    /// +x へ・幅 strength・1 秒に frequency 回・波の間隔 4・高さ 2 で幅いっぱいの風。
    def windOf(strength: Float64, frequency: Float64): Scene3d.Wind =
        { direction = { x = 1.0, y = 0.0 }, strength = strength, frequency = frequency, wavelength = 4.0, weight = Scene3d.WindWeight.Height(2.0) }

    /// 2 つの点の距離。
    def gap(a: Vec3.Vec3, b: Vec3.Vec3): Float64 =
        Num.sqrt((a#x - b#x) * (a#x - b#x) + (a#y - b#y) * (a#y - b#y) + (a#z - b#z) * (a#z - b#z))

    /// 点の長さ。
    def lengthOf(a: Vec3.Vec3): Float64 = gap(a, Vec3.zero())

    // ════════════════════════════════════════════════════════════════════
    // 動かす量
    // ════════════════════════════════════════════════════════════════════

    /// 根元（形の座標の y = 0）の頂点は、どの時刻でも動かない。
    @Test
    def testRootDoesNotMove(): Unit \ Assert =
        let w = windOf(0.3, 0.5);
        let moved = List.range(0, 20) |> List.map(k -> lengthOf(Scene3d.windOffsetAt(w, Vec3.v3(0.4, 0.0, 0.0), Vec3.v3(3.0, 1.0, 2.0), 1.0, Int32.toFloat64(k) * 0.13)));
        Assert.assertEq(expected = List.repeat(20, 0.0), moved)

    /// 一番上（y = 高さ）の頂点は、sin が 1 になる時刻（1 / (4 × frequency)）に strength だけ +x へ動く。
    @Test
    def testTopMovesByStrengthAtPeak(): Unit \ Assert =
        let (strength, frequency) = (0.3, 0.5);
        let d = Scene3d.windOffsetAt(windOf(strength, frequency), Vec3.v3(0.0, 2.0, 0.0), Vec3.zero(), 1.0, 1.0 / (4.0 * frequency));
        Assert.assertTrue(gap(d, Vec3.v3(strength, 0.0, 0.0)) < 1.0e-12)

    /// どの時刻・どの位置・どの高さでも、動く長さは strength 以下。
    @Test
    def testOffsetIsBoundedByStrength(): Unit \ Assert =
        let strength = 0.25;
        let w = windOf(strength, 0.7);
        let lengths = List.range(0, 50) |> List.map(k -> {
            let t = Int32.toFloat64(k) * 0.37;
            lengthOf(Scene3d.windOffsetAt(w, Vec3.v3(0.0, Int32.toFloat64(Int32.remainder(k, 7)), 0.0), Vec3.v3(t * 3.0, 0.0, -t), 1.0, t))
        });
        Assert.assertTrue(List.forAll(l -> l <= strength + 1.0e-12, lengths))

    /// 時刻を 1 / frequency 進めると同じ量に戻る。
    @Test
    def testOffsetRepeatsEveryPeriod(): Unit \ Assert =
        let frequency = 0.8;
        let w = windOf(0.2, frequency);
        let at = (t: Float64) -> Scene3d.windOffsetAt(w, Vec3.v3(0.0, 1.3, 0.0), Vec3.v3(1.7, 0.0, 0.4), 1.0, t);
        Assert.assertTrue(gap(at(0.31), at(0.31 + 1.0 / frequency)) < 1.0e-12)

    /// 高さより上の頂点は高さの頂点と同じだけ動く（重みは 1 で止まる）。
    @Test
    def testWeightStopsAtHeight(): Unit \ Assert =
        let w = windOf(0.2, 0.5);
        let at = (y: Float64) -> Scene3d.windOffsetAt(w, Vec3.v3(0.0, y, 0.0), Vec3.zero(), 1.0, 0.3);
        Assert.assertTrue(gap(at(2.0), at(5.0)) < 1.0e-12)

    /// 波の間隔の半分だけ風下の頂点は、逆の向きに同じだけ動く（位相が π ずれる）。
    @Test
    def testHalfWavelengthDownwindMovesOpposite(): Unit \ Assert =
        let w = windOf(0.2, 0.5);
        let at = (x: Float64) -> Scene3d.windOffsetAt(w, Vec3.v3(0.0, 2.0, 0.0), Vec3.v3(x, 0.0, 0.0), 1.0, 0.4);
        let (a, b) = (at(1.0), at(1.0 + w#wavelength / 2.0));
        Assert.assertTrue(gap(a, Vec3.v3(-b#x, -b#y, -b#z)) < 1.0e-12)

    /// VertexColorRed の重みは頂点の色の R（0.5 なら R = 1 の時の半分）。
    @Test
    def testVertexColorRedScalesOffset(): Unit \ Assert =
        let w = { weight = Scene3d.WindWeight.VertexColorRed | windOf(0.2, 0.5) };
        let at = (red: Float64) -> Scene3d.windOffsetAt(w, Vec3.v3(0.0, 9.0, 0.0), Vec3.zero(), red, 0.4);
        let (full, half) = (at(1.0), at(0.5));
        Assert.assertTrue(gap(half, Vec3.v3(full#x * 0.5, full#y * 0.5, full#z * 0.5)) < 1.0e-12)

    /// 向き (3, 4) は長さ 1 に直して (0.6, 0.8) の向きへ動かす（y は動かさない）。
    @Test
    def testDirectionIsNormalized(): Unit \ Assert =
        let strength = 0.5;
        let w = { direction = { x = 3.0, y = 4.0 }, wavelength = 0.0 | windOf(strength, 0.5) };
        let d = Scene3d.windOffsetAt(w, Vec3.v3(0.0, 2.0, 0.0), Vec3.zero(), 1.0, 0.5);
        Assert.assertTrue(gap(d, Vec3.v3(0.6 * strength, 0.0, 0.8 * strength)) < 1.0e-12)

    /// 向きの長さが 0 の風は動かさない。
    @Test
    def testZeroDirectionDoesNotMove(): Unit \ Assert =
        let w = { direction = { x = 0.0, y = 0.0 } | windOf(0.5, 0.5) };
        Assert.assertEq(expected = 0.0, lengthOf(Scene3d.windOffsetAt(w, Vec3.v3(0.0, 2.0, 0.0), Vec3.zero(), 1.0, 0.5)))

    // ════════════════════════════════════════════════════════════════════
    // 材質の欄
    // ════════════════════════════════════════════════════════════════════

    /// 材質の既定は風なし。
    @Test
    def testMaterialHasNoWindByDefault(): Unit \ Assert =
        Assert.assertEq(expected = None, Scene3d.windOf(plainMaterial()) |> Option.map(Scene3d.Internal.Wind.valuesOf))

    /// withWind で入れた風を windOf で読める。
    @Test
    def testWithWindRoundTrips(): Unit \ Assert =
        let w = windOf(0.3, 0.9);
        Assert.assertEq(expected = Some(Scene3d.Internal.Wind.valuesOf(w)), Scene3d.windOf(Scene3d.withWind(w, plainMaterial())) |> Option.map(Scene3d.Internal.Wind.valuesOf))

    /// withoutWorldPositionOffset で風を外す。
    @Test
    def testWithoutWorldPositionOffsetRemovesWind(): Unit \ Assert =
        let m = plainMaterial() |> Scene3d.withWind(windOf(0.3, 0.9)) |> Scene3d.withoutWorldPositionOffset;
        Assert.assertEq(expected = None, Scene3d.windOf(m) |> Option.map(Scene3d.Internal.Wind.valuesOf))

    /// 描き手へ渡す値は (向きの x, 向きの z, strength, frequency, 1 / wavelength, 1 / 高さ, 頂点の色を使うか, 0)。
    @Test
    def testWindValuesLayout(): Unit \ Assert =
        let w = windOf(0.3, 0.9);
        Assert.assertEq(expected = Vector#{ 1.0, 0.0, 0.3, 0.9, 1.0 / 4.0, 1.0 / 2.0, 0.0, 0.0 }, Scene3d.Internal.Wind.valuesOf(w))

    /// 風の無い材質の描き手の値は 0 が 8 つ。
    @Test
    def testWindUniformIsZeroWithoutWind(): Unit \ Assert =
        Assert.assertEq(expected = Vector.repeat(8, 0.0), Scene3d.Internal.Wind.uniformOf(Scene3d.materialFieldsOf(plainMaterial())))

    /// 風の材質の物は StaticBatch でつながない（形の座標が world になると高さの重みが狂う）。
    @Test
    def testWindInstanceIsNotCombinable(): Unit \ Assert =
        let quad = { points = Vec3.v3(-1.0, 0.0, 0.0) :: Vec3.v3(-1.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
                     color = Color.rgb(1.0, 1.0, 1.0) };
        let at = (m: Scene3d.Material3d) -> Scene3d.StaticBatch.isCombinable(Scene3d.meshInstance(Mesh3d.fromPolygons(quad :: Nil), Mat4.identity()) |> Scene3d.withMaterial(m));
        Assert.assertEq(expected = (true, false), (at(plainMaterial()), at(Scene3d.withWind(windOf(0.2, 0.5), plainMaterial()))))

    /// デカールのつなぎの鍵は、風の無い材質では変わらず、風の値が違えば違う。
    @Test
    def testFullMaterialKeyCarriesWind(): Unit \ Assert =
        let key = (m: Scene3d.Material3d) -> Scene3d.Internal.MaterialKey.fullMaterialKeyOf(Scene3d.materialFieldsOf(m));
        let plain = key(plainMaterial());
        let a = key(Scene3d.withWind(windOf(0.2, 0.5), plainMaterial()));
        let b = key(Scene3d.withWind(windOf(0.3, 0.5), plainMaterial()));
        Assert.assertEq(expected = (false, false, true), (plain == a, a == b, String.startsWith(prefix = plain, a)))

    // ════════════════════════════════════════════════════════════════════
    // 波（Scene3d.withWaves）
    // ════════════════════════════════════════════════════════════════════

    /// 波長 8・高さ 0.3 で +z へ進む、とがり chop の波。
    def wavesOf(chop: Float64): Scene3d.Waves = { direction = { x = 0.0, y = 1.0 }, choppiness = chop | Scene3d.waves(8.0, 0.3) }

    /// 波を付けた材質は、風ではなく波を持つ。
    @Test
    def testWithWavesReplacesWind(): Unit \ Assert =
        let m = plainMaterial() |> Scene3d.withWind(windOf(0.2, 0.5)) |> Scene3d.withWaves(wavesOf(1.0));
        Assert.assertEq(expected = (false, true), (Option.nonEmpty(Scene3d.windOf(m)), Option.nonEmpty(Scene3d.wavesOf(m))))

    /// 波長が 0 の波は、どの時刻でも頂点を動かさない。
    @Test
    def testWavesWithoutWavelengthDoNotMove(): Unit \ Assert =
        let w = { wavelength = 0.0 | wavesOf(1.0) };
        let moved = List.range(0, 10) |> List.map(k -> lengthOf(Scene3d.waveOffsetAt(w, Vec3.v3(1.0, 0.0, 2.0), 1.0, Int32.toFloat64(k) * 0.37)));
        Assert.assertEq(expected = List.repeat(10, 0.0), moved)

    /// とがり 0 の波は、頂点を縦にだけ動かす。
    @Test
    def testFlatChoppinessMovesOnlyUp(): Unit \ Assert =
        let sideways = List.range(0, 10) |> List.map(k -> {
            let d = Scene3d.waveOffsetAt(wavesOf(0.0), Vec3.v3(Int32.toFloat64(k) * 0.7, 0.0, Int32.toFloat64(k) * 1.3), 1.0, 0.4);
            Float64.abs(d#x) + Float64.abs(d#z)
        });
        Assert.assertEq(expected = List.repeat(10, 0.0), sideways)

    /// 頂点の色の R を重みにする波は、R が 0 の頂点を動かさない。
    @Test
    def testVertexColorWeightStopsWavesAtZero(): Unit \ Assert =
        let w = { vertexColorWeight = true | wavesOf(1.0) };
        Assert.assertEq(expected = 0.0, lengthOf(Scene3d.waveOffsetAt(w, Vec3.v3(1.0, 0.0, 2.0), 0.0, 0.9)))

    /// とがり 0 の波の法線は、高さの坂（差で測った傾き）に垂直。
    @Test
    def testWaveNormalFollowsTheSlope(): Unit \ Assert =
        let v = Scene3d.Internal.Wind.waveValuesOf(wavesOf(0.0));
        let p = Vec3.v3(1.3, 0.0, 2.1);
        let h = (dx: Float64, dz: Float64) -> Scene3d.Internal.Wind.waveOffsetOfValues(v, Vec3.v3(p#x + dx, 0.0, p#z + dz), 1.0, 0.6)#y;
        let e = 1.0e-5;
        let slope = Vec3.normalized(Vec3.v3(0.0 - (h(e, 0.0) - h(0.0 - e, 0.0)) / (2.0 * e), 1.0, 0.0 - (h(0.0, e) - h(0.0, 0.0 - e)) / (2.0 * e)));
        Assert.assertTrue(gap(slope, Scene3d.Internal.Wind.waveNormalOfValues(v, p, 1.0, 0.6)) < 1.0e-6)

    /// 波の値の 8 つ目は 1（描き手が風と見分ける）・風の値の 8 つ目は 0。
    @Test
    def testWaveValuesAreMarkedAsWaves(): Unit \ Assert =
        Assert.assertEq(expected = (true, false),
                        (Scene3d.Internal.Wind.isWaves(Scene3d.Internal.Wind.waveValuesOf(wavesOf(1.0))), Scene3d.Internal.Wind.isWaves(Scene3d.Internal.Wind.valuesOf(windOf(0.2, 0.5)))))

    /// 波の材質は StaticBatch でつながない（頂点シェーダーが world の頂点を動かす）。
    @Test
    def testWavesAreNotCombinable(): Unit \ Assert =
        let quad = { points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 1.0) :: Vec3.v3(1.0, 0.0, 1.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) };
        let placed = Scene3d.meshInstance(Mesh3d.fromPolygons(quad :: Nil), Mat4.identity()) |> Scene3d.withMaterial(Scene3d.withWaves(wavesOf(1.0), plainMaterial()));
        Assert.assertFalse(Scene3d.StaticBatch.isCombinable(placed))
}
