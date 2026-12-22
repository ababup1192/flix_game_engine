// CPU の描き手の映り込みの辿り（ScreenReflections.at）: 壁に当たる・何も無いと当たらない・粗い面と目の方へ戻る線と正射影は辿らない。
mod SoftRaster3d.TestSoftRaster3dScreenReflections {
    use SoftRaster3d.Internal.ScreenReflections
    def identityRows(): Vector[Float64] =
        Vector#{ 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0 }

    /// 目の空間の z = -6 に赤い壁がある写し（32 × 32。a = 目から壁までの直線の距離。wall が偽なら何も無い画素の 65504）。
    def copyOf(wall: Bool): ShaderEval.HdrTexture =
        let n = 32;
        let at = (x: Int32, y: Int32) -> {
            let ndcX = (Int32.toFloat64(x) + 0.5) / Int32.toFloat64(n) * 2.0 - 1.0;
            let ndcY = (Int32.toFloat64(y) + 0.5) / Int32.toFloat64(n) * 2.0 - 1.0;
            let (wx, wy) = (ndcX * 6.0, ndcY * 6.0);
            (1.0, 0.0, 0.0, if (wall) Num.sqrt(wx * wx + wy * wy + 36.0) else 65504.0)
        };
        let cells = List.range(0, n * n) |> List.flatMap(i -> { let (r, g, b, a) = at(Int32.remainder(i, n), i / n); r :: g :: b :: a :: Nil });
        ShaderEval.hdrTextureOf(n, n, List.toVector(cells))

    /// 透視（clip.w = -z）と正射影（clip.w = 1）の射影の行列（行優先）。
    def projRows(perspective: Bool): Vector[Float64] =
        if (perspective) Vector#{ 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, -1.02, -0.2, 0.0, 0.0, -1.0, 0.0 }
        else Vector#{ 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, -0.02, -1.0, 0.0, 0.0, 0.0, 1.0 }

    def source(wall: Bool, perspective: Bool): ScreenReflections.Source =
        { copy = copyOf(wall), view = identityRows(), proj = projRows(perspective), steps = 16, mips = Vector.empty() }

    /// 床の点（目の前 2・下 1）の法線を上へ向けた時の (確からしさ, 当たった色の赤)。
    def floorHit(src: ScreenReflections.Source, roughness: Float64): (Float64, Float64) =
        let (r, _, _, conf) = ScreenReflections.at(src, (0.0, -1.0, -2.0), (0.0, 1.0, 0.0), roughness);
        (conf, r)

    /// 遠い青い面と隣り合う赤い壁に当たる。青の成分は混ざらない。
    @Test
    def testNeighborAcrossSilhouette(): Unit \ Assert =
        let n = 32;
        let cells = List.range(0, n * n) |> List.flatMap(i ->
            if (Int32.remainder(i, n) < n / 2) 0.0 :: 0.0 :: 1.0 :: 30.0 :: Nil
            else 1.0 :: 0.0 :: 0.0 :: 6.0 :: Nil);
        let src = { copy = ShaderEval.hdrTextureOf(n, n, List.toVector(cells)) | source(true, true) };
        let (conf, red) = floorHit(src, 0.1);
        Assert.assertTrue(conf > 0.0 and red > 0.99)

    /// 粗さの上限へ近づくと、反射が急に消えずに弱まる。
    @Test
    def testRoughnessFade(): Unit \ Assert =
        let src = source(true, true);
        let (strong, _) = floorHit(src, 0.2);
        let (middle, _) = floorHit(src, 0.27);
        let (weak, _) = floorHit(src, 0.3);
        Assert.assertTrue(strong > middle and middle > weak and weak == 0.0)

    /// mip の全部の段を緑にした写し（どれだけmipを読んだかが緑の量で分かる）。
    def greenBlurred(src: ScreenReflections.Source): ScreenReflections.Source =
        let level = (n: Int32) -> ShaderEval.hdrTextureOf(n, n, List.range(0, n * n) |> List.flatMap(_ -> 0.0 :: 1.0 :: 0.0 :: -1.0 :: Nil) |> List.toVector);
        { mips = Vector#{ level(16), level(8) } | src }

    /// なめらかな面は写しそのものを読み、粗い面ほど mip の色が増える。
    @Test
    def testRoughSurfaceReadsTheBlurredCopy(): Unit \ Assert =
        let greenAt = (roughness: Float64) -> { let (_, g, _, _) = ScreenReflections.at(greenBlurred(source(true, true)), (0.0, -1.0, -2.0), (0.0, 1.0, 0.0), roughness); g };
        Assert.assertTrue(greenAt(0.02) == 0.0 and greenAt(0.18) > 0.0 and greenAt(0.18) < greenAt(0.22))

    /// 同じ粗さでも、当たるまでが遠い点ほど mip の色が増える。
    @Test
    def testFartherHitBlursMore(): Unit \ Assert =
        let greenFrom = (z: Float64) -> { let (_, g, _, _) = ScreenReflections.at(greenBlurred(source(true, true)), (0.0, -1.0, z), (0.0, 1.0, 0.0), 0.22); g };
        Assert.assertTrue(greenFrom(-2.0) > greenFrom(-3.0) and greenFrom(-3.0) > 0.0)

    /// mip の段の数: 短い辺が 8 画素を切る手前まで・多くて 6 段。
    @Test
    def testBlurTopLevelStopsAtEightPixels(): Unit \ Assert =
        Assert.assertEq(expected = (0, 1, 6), (ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(100, 15), ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(16, 100), ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(4000, 4000)))

    /// mip は線形の光で平均する（白と黒の市松の 1 段目は画面の値で約 0.735。画面の値のままの平均なら 0.5）。
    @Test
    def testCopyMipAveragesLight(): Unit \ {Assert, IO} =
        let n = 16;
        let cells = List.range(0, n * n) |> List.flatMap(i -> { let v = if (Int32.remainder(i + i / n, 2) == 0) 1.0 else 0.0; v :: v :: v :: 5.0 :: Nil });
        let levels = SoftRaster3d.OpaqueCopy.mipsOf(ShaderEval.hdrTextureOf(n, n, List.toVector(cells)), (count, row) -> List.range(0, count) |> List.forEach(row));
        let value = ShaderEval.hdrChannelOf(Vector.get(0, levels), 0);
        Assert.assertEq(expected = (1, true), (Vector.length(levels), Float64.abs(value - 0.7354) < 0.001))

    /// 奥に何も無い画素はmip の色に混ざらず、物のある割合（a の符号を返した物）だけが下がる。
    @Test
    def testCopyMipLeavesOutTheEmptyBackground(): Unit \ {Assert, IO} =
        let n = 16;
        let cells = List.range(0, n * n) |> List.flatMap(i -> if (Int32.remainder(i, 2) == 0) 1.0 :: 0.0 :: 0.0 :: 5.0 :: Nil else 0.0 :: 0.0 :: 1.0 :: 65504.0 :: Nil);
        let level = Vector.get(0, SoftRaster3d.OpaqueCopy.mipsOf(ShaderEval.hdrTextureOf(n, n, List.toVector(cells)), (count, row) -> List.range(0, count) |> List.forEach(row)));
        let at = (chan: Int32) -> ShaderEval.hdrChannelOf(level, chan);
        Assert.assertTrue(Float64.abs(at(0) - 0.5) < 0.001 and at(2) == 0.0 and Float64.abs(at(3) + 0.5) < 0.001)

    /// 前の壁に当たり、当たった色（写しの赤）と 0 より大きい確からしさを返す。
    @Test
    def testReflectionHitsTheWallAhead(): Unit \ Assert =
        let (conf, red) = floorHit(source(true, true), 0.1);
        Assert.assertTrue(conf > 0.0 and red > 0.9)

    /// 写しに何も無ければ（距離が 65504）確からしさは 0。
    @Test
    def testEmptyCopyDoesNotHit(): Unit \ Assert =
        Assert.assertEq(expected = (0.0, 0.0), floorHit(source(false, true), 0.1))

    /// roughness が 0.3 を超えたら辿らない。
    @Test
    def testRoughSurfaceIsNotTraced(): Unit \ Assert =
        Assert.assertEq(expected = (0.0, 0.0), floorHit(source(true, true), 0.5))

    /// 正射影は辿らない。
    @Test
    def testOrthographicIsNotTraced(): Unit \ Assert =
        Assert.assertEq(expected = (0.0, 0.0), floorHit(source(true, false), 0.1))

    /// 目の方へ戻る線（法線が目へ向く面）は確からしさ 0。
    @Test
    def testRayBackToTheEyeIsNotTraced(): Unit \ Assert =
        let (_, _, _, conf) = ScreenReflections.at(source(true, true), (0.0, 0.0, -2.0), (0.0, 0.0, 1.0), 0.1);
        Assert.assertEq(expected = 0.0, conf)

    def confAt(x: Float64): Float64 =
        let (_, _, _, conf) = ScreenReflections.at(source(true, true), (x, -1.0, -2.0), (0.0, 1.0, 0.0), 0.1);
        conf

    /// 画面の外の点から出る反射の線は辿らず、確からしさ 0（端の 1 割の絞りは当たった点の位置が端に近い時に掛かる）。
    @Test
    def testRayLeavingTheScreenIsNotTraced(): Unit \ Assert =
        Assert.assertEq(expected = 0.0, confAt(40.0))

    /// 目の空間の z = -wallZ に赤い壁がある 256 × 256 の写しで、床の点 (0, -scale, -2 scale) から出た線の (確からしさ, 赤)。
    def wallHit(wallZ: Float64, scale: Float64): (Float64, Float64) = wallHitFrom(wallZ, (0.0, -scale, -2.0 * scale))

    def wallHitFrom(wallZ: Float64, p: (Float64, Float64, Float64)): (Float64, Float64) =
        let n = 256;
        let ndc = (i: Int32) -> (Int32.toFloat64(i) + 0.5) / Int32.toFloat64(n) * 2.0 - 1.0;
        let cells = List.range(0, n * n) |> List.flatMap(i -> {
            let (x, y) = (ndc(Int32.remainder(i, n)), ndc(i / n));
            1.0 :: 0.0 :: 0.0 :: wallZ * Num.sqrt(x * x + y * y + 1.0) :: Nil
        });
        let src = { copy = ShaderEval.hdrTextureOf(n, n, List.toVector(cells)) | source(true, true) };
        let (r, _, _, conf) = ScreenReflections.at(src, p, (0.0, 1.0, 0.0), 0.1);
        (conf, r)

    /// 場面の長さを全部 10 倍にしても、同じ確からしさで当たる（1 m を長さいくつにした場面でも映り込みが変わらない）。
    @Test
    def testSceneScaleDoesNotChangeTheHit(): Unit \ Assert =
        let (small, _) = wallHit(6.0, 1.0);
        let (large, _) = wallHit(60.0, 10.0);
        Assert.assertTrue(small > 0.5 and Float64.abs(small - large) < 1.0e-6)

    /// 床の点の奥行きの 20 倍の所にある壁も映る。
    @Test
    def testDistantWallIsReached(): Unit \ Assert =
        let (conf, red) = wallHit(40.0, 1.0);
        Assert.assertTrue(conf > 0.5 and red > 0.9)

    /// 壁の根元のすぐ手前の床にも、壁が映る（線の始まりを離した分で切れない）。
    @Test
    def testContactIsReflected(): Unit \ Assert =
        let (conf, red) = wallHitFrom(12.0, (0.0, -1.5, -11.7));
        Assert.assertTrue(conf > 0.5 and red > 0.9)
}
