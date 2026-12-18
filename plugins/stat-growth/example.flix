// レベル確定時にゲームの乱数列を渡し、返った番号に対応する能力を上げる。
mod StatGrowthExample {
    pub def improvements(draw: Int32 -> Int32): List[Int32] =
        Plugin.StatGrowth.roll(Vector#{70, 50, 20}, draw)
}
