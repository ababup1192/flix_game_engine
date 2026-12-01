// TestOpaqueCopy — 不透明の写しの距離の式（Scene3d.Internal.OpaqueCopy）と、葉 SceneColor・SceneDepthDifference を ShaderEval が写しから読む値。
mod TestOpaqueCopy {
    def zero(): ShaderDoc.Field = ShaderDoc.Field.Const(0.0)

    def behind(chan: ShaderDoc.TexChan, refraction: Float64): ShaderDoc.Field =
        ShaderDoc.Field.SceneColor({ chan = chan, refraction = refraction, dx = zero(), dy = zero() })

    /// 発光が (写しの R, 写しの G, SceneDepthDifference) の材質。
    def input(refraction: Float64, vertical: Bool): ShaderEval.MaterialInput =
        { spec = { name = "copy", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.0, 0.0, 0.0)), alpha = ShaderDoc.Field.Const(1.0) }) },
          emission = Some(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R, refraction), g = behind(ShaderDoc.TexChan.G, refraction),
                                                 b = ShaderDoc.Field.SceneDepthDifference({ vertical = vertical }) })),
          metallicRoughness = None, readsMaterialOcclusion = false, params = Map.empty(), textures = Map.empty(), repeat = false }

    /// 2 × 1 の写し（左の画素と右の画素の rgb と距離）。
    def copyOf(left: (Float64, Float64, Float64, Float64), right: (Float64, Float64, Float64, Float64)): ShaderEval.HdrTexture =
        let (a, b, c, d) = left;
        let (e, f, g, h) = right;
        ShaderEval.hdrTextureOf(2, 1, Vector#{ a, b, c, d, e, f, g, h })

    def point(): ShaderEval.SurfacePoint =
        { world = Vec3.zero(), normal = Vec3.v3(0.0, 0.0, 1.0), uv = { x = 0.0, y = 0.0 }, color = Color.rgb(1.0, 1.0, 1.0) }

    /// 画素の位置 (fragX, 0.5)・傾き bendX・目からの距離 4・向きの y viewY で材質を評価した発光 (r, g, b)。
    def read(compiled: ShaderEval.CompiledSpec, fragX: Float64, bendX: Float64, viewY: Float64): (Float64, Float64, Float64) =
        let e = ShaderEval.evalMaterial3MipCopy(compiled, point(), point(), point(), 0.0, fragX, 0.5, bendX, 0.0, 4.0, viewY)#emission;
        (e#r, e#g, e#b)

    def plain(): ShaderEval.HdrTexture = copyOf((0.25, 0.5, 0.0, 10.0), (1.0, 0.0, 0.0, 20.0))

    /// 画素の真ん中を読むと、その画素の色が返り、SceneDepthDifference は奥の距離 − この画素の距離。
    @Test
    def testReadsColorAndDepthGapAtTheTexel(): Unit \ Assert =
        Assert.assertEq(expected = (0.25, 0.5, 6.0), read(ShaderEval.compileMaterialWithCopy(input(0.0, false), plain()), 0.5, 0.0, 0.0))

    /// vertical は距離の差に目の向きの y の大きさを掛ける。
    @Test
    def testVerticalScalesTheGapByViewY(): Unit \ Assert =
        let (_, _, gap) = read(ShaderEval.compileMaterialWithCopy(input(0.0, true), plain()), 0.5, 0.0, -0.5);
        Assert.assertEq(expected = 3.0, gap)

    /// 法線マップの傾き × refraction だけずらした先を Linear で読む（0.5 + 0.5 × 0.5 = 画素の境で 2 つの平均）。
    @Test
    def testBendShiftsTheRead(): Unit \ Assert =
        let (r, _, _) = read(ShaderEval.compileMaterialWithCopy(input(0.5, false), plain()), 0.5, 0.5, 0.0);
        Assert.assertEq(expected = 0.625, r)

    /// ずらした先の距離がこの画素より手前（2 < 4）なら、ずらさない点で読み直す。
    @Test
    def testNearerShiftedPointFallsBackToHere(): Unit \ Assert =
        let copy = copyOf((0.25, 0.5, 0.0, 10.0), (1.0, 0.0, 0.0, 2.0));
        let (r, _, _) = read(ShaderEval.compileMaterialWithCopy(input(0.5, false), copy), 0.5, 0.5, 0.0);
        Assert.assertEq(expected = 0.25, r)

    /// 奥に何も無い画素（距離 65504）の SceneDepthDifference は 1000。
    @Test
    def testEmptyPixelGapIsThousand(): Unit \ Assert =
        let copy = copyOf((0.0, 0.0, 0.0, 65504.0), (0.0, 0.0, 0.0, 65504.0));
        let (_, _, gap) = read(ShaderEval.compileMaterialWithCopy(input(0.0, false), copy), 0.5, 0.0, 0.0);
        Assert.assertEq(expected = 1000.0, gap)

    /// 写しを渡さずに組むと、読めない所の値（SceneColor 0・SceneDepthDifference 1000）。
    @Test
    def testWithoutCopyReadsUnreadableValues(): Unit \ Assert =
        let e = ShaderEval.evalMaterial3(ShaderEval.compileMaterial(input(0.0, false)), point(), 0.0)#emission;
        Assert.assertEq(expected = (0.0, 0.0, 1000.0), (e#r, e#g, e#b))

    /// 距離の式: 射影した点を戻すと、目からの直線の距離（画面の端でも view の z でない）に戻る。
    @Test
    def testDistanceRoundTripsAProjectedPoint(): Unit \ Assert =
        let c = Vector.toList(Mat4.toColumns(Camera3d.projectionMatrix(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), 1.5)));
        let at = (k: Int32) -> List.nth(k, c) |> Option.getWithDefault(0.0);
        let (p00, p11, p22, p32) = (at(0), at(5), at(10), at(14));
        let (x, y, z) = (1.5, -0.5, -4.0);
        let w = -z;
        let depth = ((p22 * z + p32) / w + 1.0) / 2.0;
        let d = Scene3d.Internal.OpaqueCopy.distanceOf(p00, p11, p22, p32, p00 * x / w, p11 * y / w, depth);
        Assert.assertTrue(Float64.abs(d - Num.sqrt(x * x + y * y + z * z)) < 1.0e-9)

    /// 奥行き 1 以上は何も無い（65504）。
    @Test
    def testDepthOneIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = 65504.0, Scene3d.Internal.OpaqueCopy.distanceOf(1.0, 1.0, -1.0, -0.2, 0.0, 0.0, 1.0))
}
