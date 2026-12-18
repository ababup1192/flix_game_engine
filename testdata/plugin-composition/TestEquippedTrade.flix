mod TestEquippedTrade {
    def sellSword(price: Int32, m: Plugin.Trade.Market, slots: Plugin.Loadout.Slots): Plugin.Loadout.Slots =
        let sold = Plugin.Trade.sell(price, m);
        if (sold#owned < m#owned) Plugin.Loadout.remove(7, slots) else slots

    @Test
    def testUnequipOnlyWhenSaleSucceeds(): Unit \ Assert =
        let m = { gold = 2, owned = 1, stock = 0 };
        let sword = Plugin.Loadout.equip(0, 7, Plugin.Loadout.empty());
        Assert.assertEq(expected = Some(7), Plugin.Loadout.at(0, sellSword(-1, m, sword)));
        Assert.assertEq(expected = None, Plugin.Loadout.at(0, sellSword(3, m, sword)))
}
