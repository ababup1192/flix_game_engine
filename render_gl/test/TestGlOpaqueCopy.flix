// GL の不透明の写しの作業の絵の置き場の鍵と、標本つきの描き先の中継の大きさ（GL を呼ばない）。
mod Render3d.TestGlOpaqueCopy {
    use Render3d.GlOpaqueCopy.Internal.{keyOf, isCopyable, roundedExtent}

    def msaaOf(format: RenderTarget.Format, w: Int32, h: Int32): Option[Render3d.GlOpaqueCopy.Internal.MsaaSource] =
        Some({ format = format, extentW = w, extentH = h })

    /// 置き場の鍵は、標本つきの描き先の色の形式や中継の大きさが変われば別になり、標本なしとも別になる。
    @Test
    def testKeyFollowsTheMsaaSource(): Unit \ Assert =
        let keys = keyOf(60, 40, None) :: keyOf(60, 40, msaaOf(RenderTarget.Format.Rgba8Unorm, 128, 64)) :: keyOf(60, 40, msaaOf(RenderTarget.Format.Rgba16Float, 128, 64)) ::
                   keyOf(60, 40, msaaOf(RenderTarget.Format.Rgba8Unorm, 192, 64)) :: Nil;
        Assert.assertEq(expected = 4, Set.size(List.toSet(keys)))

    /// 中継の大きさは 64 画素の倍数へ切り上げる（矩形が少し動いても同じ鍵になる）。
    @Test
    def testRoundedExtentIsAMultipleOf64(): Unit \ Assert =
        Assert.assertEq(expected = (64, 64, 128, 0), (roundedExtent(1), roundedExtent(64), roundedExtent(65), roundedExtent(0)))

    /// 奥行きの書き出しの R32Float の描き先は写さない。
    @Test
    def testOnlyColorTargetsAreCopyable(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, false),
                        (isCopyable(RenderTarget.Format.Rgba8Unorm), isCopyable(RenderTarget.Format.Rgba16Float), isCopyable(RenderTarget.Format.R32Float)))
}
