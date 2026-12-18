mod TestPluginRpg2dKit {
    @Test
    def testStreetLeavesSightWhenEnteringShop(): Unit \ Assert =
        let street = Plugin.Rpg2dKit.observe(Set#{(0, 0), (1, 0)}, Plugin.Rpg2dKit.empty());
        let shop = Plugin.Rpg2dKit.observe(Set#{(1, 0), (1, 1)}, street);
        Assert.assertEq(expected = Set#{(1, 0), (1, 1)}, shop#visible);
        Assert.assertEq(expected = Set#{(0, 0), (1, 0), (1, 1)}, shop#seen)

    @Test
    def testDarkRoomKeepsMap(): Unit \ Assert =
        let hall = Plugin.Rpg2dKit.observe(Set#{(0, 0)}, Plugin.Rpg2dKit.empty());
        let dark = Plugin.Rpg2dKit.observe(Set#{}, hall);
        Assert.assertEq(expected = Set#{}, dark#visible);
        Assert.assertEq(expected = hall#seen, dark#seen)
}
