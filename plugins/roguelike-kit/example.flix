// フロア生成時に rooms へ乱数関数を渡す。pick(i, n) は i 回目に 0 以上 n 未満の整数を返す。
// 各マスで isFloor を呼び、通路と合成する。ここでは長方形と左右に偏った部屋を 1 つずつ配置する。
mod RoguelikeKitExample {
    use Plugin.RoguelikeKit

    pub def rooms(pick: (Int32, Int32) -> Int32): Vector[RoguelikeKit.Room] =
        let shapes = RoguelikeKit.draw(2, 2, pick);
        Vector.map(i -> {
            shape = Vector.get(i, shapes), centerX = 4 + 10 * i, centerY = 4,
            radiusX = 3, radiusY = 3, flipX = i == 1, flipY = false
        }, Vector.range(0, 2))

    pub def isFloor(room: RoguelikeKit.Room, x: Int32, y: Int32): Bool =
        RoguelikeKit.contains((shape, dx, dy) -> shape == 0 or dx <= 0 or dy >= 0, room, x, y)

    pub def route(): Set[(Int32, Int32)] =
        Plugin.Corridor.connect((1, 1) :: (4, 3) :: (2, 6) :: Nil, true)
}
