mod TestCaptureSize {
    @Test
    def defaultScale(): Unit \ Assert =
        Assert.assertEq(expected = 3, CaptureSize.scale("", 480, 300, 3))

    @Test
    def atEdge(): Unit \ Assert =
        Assert.assertEq(expected = 8, CaptureSize.scale("8", 1024, 512, 1))

    @Test
    def portraitOverflow(): Unit \ Assert =
        Assert.assertEq(expected = 2, CaptureSize.scale("2147483647", 300, 480, 2))
}
