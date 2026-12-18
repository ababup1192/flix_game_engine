mod TestPluginStatGrowth {
    use Plugin.StatGrowth
    @Test
    def percentageBoundary(): Unit \ Assert =
        Assert.assertEq(expected = List#{1, 3}, StatGrowth.roll(Vector#{0, 51, 50, 100}, _ -> 50))

    @Test
    def partialCount(): Unit \ Assert =
        let bits = StatGrowth.mask(Vector#{100, 0, 100}, _ -> 0);
        Assert.assertEq(expected = (5, 1, 1), (bits, StatGrowth.count(bits, 2), StatGrowth.gain(bits, 2)))
}
