mod TestVisibleFire {
    @Test
    def testFireCanSpreadBeyondSight(): Unit \ Assert =
        let hall = Plugin.Rpg2dKit.observe(Set#{(0, 0), (1, 0), (2, 0)}, Plugin.Rpg2dKit.empty());
        let corner = Plugin.Rpg2dKit.observe(Set#{(0, 0), (1, 0)}, hall);
        let flames = Plugin.SurfaceReaction.spread(Set#{(1, 0)}, Set#{(0, 0), (2, 0)});
        Assert.assertEq(expected = Set#{(0, 0), (2, 0)}, flames);
        Assert.assertEq(expected = Set#{(0, 0)}, Set.filter(p -> Set.memberOf(p, corner#visible), flames))
}
