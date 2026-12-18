mod TestPluginSurfaceReaction {
    @Test
    def testThermalChanges(): Unit \ Assert =
        let oil = Plugin.SurfaceReaction.Surface.Oil;
        let water = Plugin.SurfaceReaction.Surface.Water;
        let fire = Plugin.SurfaceReaction.heat(oil);
        let ice = Plugin.SurfaceReaction.chill(water);
        Assert.assertEq(expected = true, fire == Plugin.SurfaceReaction.Surface.Fire);
        Assert.assertEq(expected = true, ice == Plugin.SurfaceReaction.Surface.Ice);
        Assert.assertEq(expected = true, Plugin.SurfaceReaction.chill(fire) == Plugin.SurfaceReaction.Surface.Dry);
        Assert.assertEq(expected = true, Plugin.SurfaceReaction.heat(ice) == water);
        Assert.assertEq(expected = true, Plugin.SurfaceReaction.heat(water) == water);
        Assert.assertEq(expected = true, Plugin.SurfaceReaction.chill(oil) == oil)

    @Test
    def testOnlyAdjacentOilIgnitesOnce(): Unit \ Assert =
        let oil = Set#{(0, 0), (1, 0), (2, 0), (-1, 0), (0, 1), (0, -1), (1, 1)};
        let fire = Set#{(0, 0), (0, 1)};
        Assert.assertEq(expected = Set#{(1, 0), (-1, 0), (0, -1), (1, 1)}, Plugin.SurfaceReaction.spread(fire, oil));
        Assert.assertEq(expected = Set#{}, Plugin.SurfaceReaction.spread(Set#{(0, 0)}, Set#{(1, 1), (2, 0)}));
        Assert.assertEq(expected = Set#{}, Plugin.SurfaceReaction.spread(Set#{}, oil))

    @Test
    def testNoWrapping(): Unit \ Assert =
        Assert.assertEq(expected = Set#{}, Plugin.SurfaceReaction.spread(Set#{(-2147483648, 0)}, Set#{(2147483647, 0)}))
}
