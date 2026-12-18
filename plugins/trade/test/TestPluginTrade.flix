mod TestPluginTrade {
    def counts(m: Plugin.Trade.Market): (Int32, Int32, Int32) =
        (m#gold, m#owned, m#stock)

    @Test
    def testBuyLastItemAndSellBack(): Unit \ Assert =
        let m = { gold = 5, owned = 0, stock = 1 };
        let bought = Plugin.Trade.buy(5, m);
        Assert.assertEq(expected = (0, 1, 0), counts(bought));
        Assert.assertEq(expected = (3, 0, 1), counts(Plugin.Trade.sell(3, bought)))

    @Test
    def testRejectInvalidTransactions(): Unit \ Assert =
        let m = { gold = 5, owned = 0, stock = 1 };
        Assert.assertEq(expected = counts(m), counts(Plugin.Trade.buy(6, m)));
        Assert.assertEq(expected = counts(m), counts(Plugin.Trade.sell(1, m)));
        Assert.assertEq(expected = counts(m), counts(Plugin.Trade.buy(-1, m)));
        let free = Plugin.Trade.buy(0, m);
        Assert.assertEq(expected = (5, 1, 0), counts(free));
        Assert.assertEq(expected = counts(free), counts(Plugin.Trade.buy(1, free)));
        Assert.assertEq(expected = counts(free), counts(Plugin.Trade.sell(-1, free)))

    @Test
    def testOverflowLeavesAllCountsAlone(): Unit \ Assert =
        let full = { gold = 1, owned = 2147483647, stock = 1 };
        let rich = { gold = 2147483646, owned = 1, stock = 1 };
        let store = { gold = 1, owned = 1, stock = 2147483647 };
        Assert.assertEq(expected = counts(full), counts(Plugin.Trade.buy(1, full)));
        Assert.assertEq(expected = counts(rich), counts(Plugin.Trade.sell(2, rich)));
        Assert.assertEq(expected = (2147483647, 0, 2), counts(Plugin.Trade.sell(1, rich)));
        Assert.assertEq(expected = counts(store), counts(Plugin.Trade.sell(1, store)))
}
