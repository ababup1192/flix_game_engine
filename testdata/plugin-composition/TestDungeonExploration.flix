mod TestDungeonExploration {
    @Test
    def testScoutCorridorAndChangeFloor(): Unit \ Assert =
        let path = Plugin.Corridor.connect((0, 0) :: (1, 1) :: (2, 1) :: Nil, true);
        let start = Plugin.Rpg2dKit.observe(Set#{(0, 0), (1, 0)}, Plugin.Rpg2dKit.empty());
        let endRoom = Plugin.Rpg2dKit.observe(Set#{(1, 1), (2, 1)}, start);
        Assert.assertEq(expected = path, endRoom#seen);
        let next = Plugin.Rpg2dKit.observe(Set#{(2, 1)}, Plugin.Rpg2dKit.empty());
        Assert.assertEq(expected = Set#{(2, 1)}, next#seen)
}
