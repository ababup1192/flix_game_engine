mod TestShopVisit {
    def buyAtCounter(memory: Plugin.Rpg2dKit.Memory, m: Plugin.Trade.Market): Plugin.Trade.Market =
        if (Set.memberOf((1, 1), memory#visible)) Plugin.Trade.buy(2, m) else m

    @Test
    def testRememberedCounterDoesNotAllowRemotePurchase(): Unit \ Assert =
        let shop = Plugin.Rpg2dKit.observe(Set#{(1, 1)}, Plugin.Rpg2dKit.empty());
        let street = Plugin.Rpg2dKit.observe(Set#{(0, 0)}, shop);
        let m = { gold = 4, owned = 0, stock = 2 };
        let first = buyAtCounter(shop, m);
        let second = buyAtCounter(street, first);
        Assert.assertEq(expected = 1, first#owned);
        Assert.assertEq(expected = 1, second#owned)
}
