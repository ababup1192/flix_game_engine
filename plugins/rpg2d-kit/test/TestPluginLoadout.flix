mod TestPluginLoadout {
    @Test
    def testSwitchHandsAndReplace(): Unit \ Assert =
        let left = Plugin.Loadout.equip(0, 7, Plugin.Loadout.empty());
        let right = Plugin.Loadout.equip(1, 7, left);
        let replaced = Plugin.Loadout.equip(1, 8, right);
        Assert.assertEq(expected = Some(7), Plugin.Loadout.at(0, left));
        Assert.assertEq(expected = None, Plugin.Loadout.at(0, right));
        Assert.assertEq(expected = Some(7), Plugin.Loadout.at(1, right));
        Assert.assertEq(expected = Some(8), Plugin.Loadout.at(1, replaced))

    @Test
    def testRemoveLeavesOtherSlotsAlone(): Unit \ Assert =
        let first = Plugin.Loadout.equip(0, 7, Plugin.Loadout.empty());
        let both = Plugin.Loadout.equip(1, 8, first);
        let remaining = Plugin.Loadout.remove(7, both);
        Assert.assertEq(expected = None, Plugin.Loadout.at(0, remaining));
        Assert.assertEq(expected = Some(8), Plugin.Loadout.at(1, remaining));
        Assert.assertEq(expected = remaining, Plugin.Loadout.remove(7, remaining))
}
