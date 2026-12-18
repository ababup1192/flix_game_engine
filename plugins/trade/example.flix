// TradeExample.visitShop() で売買後の所持金を確認し、ゲームでは取引ごとに最新の残高と在庫を渡します。
mod TradeExample {
    pub def visitShop(): Plugin.Trade.Market =
        let market = { gold = 10, owned = 0, stock = 2 };
        let bought = Plugin.Trade.buy(6, market);
        Plugin.Trade.sell(3, bought)
}
