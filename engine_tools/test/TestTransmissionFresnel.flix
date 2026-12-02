// TestTransmissionFresnel — emission に掛ける 1 − Fresnel（水の透けた底。GL と WGSL は Render3dShaders の同じ式）の値。
mod TestTransmissionFresnel {

    def close(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 1.0e-12

    /// 真上から見る（n·v = 1）と F は F0 の 4% だけで、96% が透ける。
    @Test
    def testFacingOnTransmitsAllButF0(): Unit \ Assert =
        Assert.assertTrue(close(0.96, SoftRaster3d.Internal.Pixel.transmissionOf(0.08, 1.0)))

    /// 縁すれすれ（n·v → 0）では F が max(1 − roughness, F0) まで上がり、透ける割合は roughness のまま。
    @Test
    def testGrazingTransmitsRoughness(): Unit \ Assert =
        Assert.assertTrue(close(0.08, SoftRaster3d.Internal.Pixel.transmissionOf(0.08, 0.0)))

    /// 粗さが 1 の面は角度で F が上がらず、いつも 96%。
    @Test
    def testRoughestSurfaceKeepsF0(): Unit \ Assert =
        Assert.assertTrue(close(0.96, SoftRaster3d.Internal.Pixel.transmissionOf(1.0, 0.0)))
}
