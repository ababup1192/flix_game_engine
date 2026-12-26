// use Plugin.Scatter。Scatter.place(density, area) を初期化時に 1 回呼び、結果を World か Res に持つ。
// 敵やアイテムは ScatterExample.enemies(start, clear, size, seed)。返る (場所, 種類) を敵の初期値にする。
// 石畳・ひび割れ・陣地の境は ScatterExample.tiles(size, seed)。輪郭の点を多角形として塗るか、Mesh3d.fromPolygons に渡す。
mod ScatterExample {
    use Plugin.Scatter
    use fge::Vec2

    pub enum Enemy with Eq, ToString { case Slime, Bat, Knight }

    /// start から clear 以内を空けて敵を置く。同じ敵は 6.0 より近くに並べない。
    pub def enemies(start: Vec2.Vec2, clear: Float64, size: Vec2.Vec2, seed: Int32): List[(Vec2.Vec2, Enemy)] =
        let density = p -> {
            let dx = p#x - start#x;
            let dy = p#y - start#y;
            if (dx * dx + dy * dy < clear * clear) 0.0 else 1.0
        };
        let layout = Scatter.place(density, { size = size, sizes = (1.0, 0.8) :: Nil, spacing = 1.6, seed = seed });
        let kinds = Scatter.assignKinds((5.0, Enemy.Slime) :: (3.0, Enemy.Bat) :: (1.0, Enemy.Knight) :: Nil, 6.0, layout);
        Vector.zip(Scatter.spotsOf(layout), kinds) |> Vector.map(e -> (fst(e)#at, snd(e))) |> Vector.toList

    /// 大小の混ざった石畳。石ごとの輪郭の点（面の座標）。
    pub def tiles(size: Vec2.Vec2, seed: Int32): List[Vector[Vec2.Vec2]] =
        let layout = Scatter.place(_ -> 1.0, { size = size, sizes = (0.5, 0.6) :: (0.32, 0.9) :: (0.18, 1.2) :: Nil, spacing = 0.75, seed = seed });
        Scatter.spotsOf(layout) |> Vector.toList |> List.map(s ->
            Scatter.outlineOf({ gap = 0.03, spread = 2.0 }, s, layout) |> Vector.map(p -> Vec2.v2(p#x + s#at#x, p#y + s#at#y)))
}
