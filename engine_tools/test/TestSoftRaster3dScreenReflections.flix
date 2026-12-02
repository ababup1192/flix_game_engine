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
        { copy = copyOf(wall), view = identityRows(), proj = projRows(perspective) }

    /// 床の点（目の前 2・下 1）の法線を上へ向けた時の (確からしさ, 当たった色の赤)。
    def floorHit(src: ScreenReflections.Source, roughness: Float64): (Float64, Float64) =
        let (r, _, _, conf) = ScreenReflections.at(src, (0.0, -1.0, -2.0), (0.0, 1.0, 0.0), roughness);
        (conf, r)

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
}
