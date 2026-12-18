mod TestPluginCorridor {
    @Test
    def testBendAndReverse(): Unit \ Assert =
        let cells = Set#{(1, 1), (2, 1), (2, 2)};
        Assert.assertEq(expected = cells, Plugin.Corridor.connect((1, 1) :: (2, 2) :: Nil, true));
        Assert.assertEq(expected = cells, Plugin.Corridor.connect((2, 2) :: (1, 1) :: Nil, false))

    @Test
    def testRepeatedCenterAndEmptyFloor(): Unit \ Assert =
        Assert.assertEq(expected = Set#{}, Plugin.Corridor.connect(Nil, false));
        Assert.assertEq(expected = Set#{(0, 0)}, Plugin.Corridor.connect((0, 0) :: (0, 0) :: Nil, true))
}
