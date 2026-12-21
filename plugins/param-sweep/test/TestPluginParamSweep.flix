mod TestPluginParamSweep {
    use Plugin.ParamSweep

    @Test
    def grid(): Unit \ Assert =
        Assert.assertEq(expected = Ok(560), ParamSweep.fold(560, List#{5, 7, 4, 4}, 0, (n, _) -> n + 1))

    @Test
    def stableOrder(): Unit \ Assert =
        let actual = ParamSweep.fold(4, List#{2, 2}, Nil, (rows, row) -> row :: rows);
        Assert.assertEq(expected = Ok(List#{List#{1, 1}, List#{1, 0}, List#{0, 1}, List#{0, 0}}), actual)

    @Test
    def preflight(): Unit \ Assert =
        Assert.assertEq(expected = Err(ParamSweep.Error.TooManyTrials), ParamSweep.count(2147483647, List#{65536, 65536}))

    @Test
    def invalidAxis(): Unit \ Assert =
        Assert.assertEq(expected = Err(ParamSweep.Error.InvalidAxis), ParamSweep.count(4, List#{2, 0}))

    @Test
    def quotes(): Unit \ Assert =
        Assert.assertEq(expected = "\"a,b\",\"c\"\"d\",\"e\nf\"", ParamSweep.csvRow(List#{"a,b", "c\"d", "e\nf"}))
}
