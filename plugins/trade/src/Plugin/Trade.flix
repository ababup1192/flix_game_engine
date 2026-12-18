pub mod Plugin.Trade {
    pub type alias Market = { gold = Int32, owned = Int32, stock = Int32 }

    def valid(price: Int32, m: Market): Bool =
        price >= 0 and m#gold >= 0 and m#owned >= 0 and m#stock >= 0

    pub def buy(price: Int32, m: Market): Market =
        if (valid(price, m) and m#gold >= price and m#stock > 0 and m#owned < 2147483647)
            { gold = m#gold - price, owned = m#owned + 1, stock = m#stock - 1 }
        else m

    pub def sell(price: Int32, m: Market): Market =
        if (valid(price, m) and m#owned > 0 and m#stock < 2147483647 and m#gold <= 2147483647 - price)
            { gold = m#gold + price, owned = m#owned - 1, stock = m#stock + 1 }
        else m
}
