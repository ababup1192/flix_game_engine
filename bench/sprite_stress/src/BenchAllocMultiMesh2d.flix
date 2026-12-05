// BenchAllocMultiMesh2d — 同じ数の絵を MultiMesh2d の群れで描く時と Sprite を並べて描く時の確保バイトを比べる使い捨ての入口。
// 差は 1 割ほどで機械の混み具合で入れ替わるので、テストの門にせずここで測る。
// 実行: ../../bin/flix run --entrypoint BenchAllocMultiMesh2d.main
mod BenchAllocMultiMesh2d {

    use fge::{AllocMeter, Color, MultiMesh2d, Render}

    pub def main(): Unit \ IO =
        let n = 2000;
        let sprites = AllocMeter.measureBytes(5, _ -> spritesDrawn(n));
        let group = AllocMeter.measureBytes(5, _ -> groupDrawn(n, false));
        let colored = AllocMeter.measureBytes(5, _ -> groupDrawn(n, true));
        let ratio = (b: Int64) -> Int64.toFloat64(b) / Int64.toFloat64(sprites);
        println("N=${n} Sprite=${sprites}B 群れ=${group}B（${ratio(group)} 倍） 色つきの群れ=${colored}B（${ratio(colored)} 倍）")

    def spritesDrawn(n: Int32): Int32 =
        List.length(fst(Render.draw(
            List.range(0, n) |> List.map(i -> ({ at = { x = Int32.toFloat64(i), y = 0.0 }, item = Render.sprite("fish", 3) }: Render.PlacedItem)))))

    def groupDrawn(n: Int32, colored: Bool): Int32 =
        let xs = Vector.range(0, n) |> Vector.map(i -> Int32.toFloat64(i));
        let mm = MultiMesh2d.build("fish", None, xs, xs);
        let made = if (colored) MultiMesh2d.withColors(_ -> Color.rgb(0.5, 0.5, 0.5), mm) else mm;
        List.length(fst(Render.draw(Render.multiMesh2d(made, 3) :: Nil)))
}
