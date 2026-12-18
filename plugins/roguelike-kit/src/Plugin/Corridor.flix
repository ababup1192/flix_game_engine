pub mod Plugin.Corridor {
    pub def connect(centers: List[(Int32, Int32)], horizontalFirst: Bool): Set[(Int32, Int32)] =
        link(centers, horizontalFirst, Set#{})

    def link(centers: List[(Int32, Int32)], horizontalFirst: Bool, cells: Set[(Int32, Int32)]): Set[(Int32, Int32)] =
        match centers {
            case Nil => cells
            case p :: Nil => Set.insert(p, cells)
            case (x, y) :: (u, v) :: rest =>
                let (a, b) = if (horizontalFirst) (u, y) else (x, v);
                let first = line(x, y, a, b, cells);
                link((u, v) :: rest, horizontalFirst, line(a, b, u, v, first))
        }

    def line(x: Int32, y: Int32, u: Int32, v: Int32, cells: Set[(Int32, Int32)]): Set[(Int32, Int32)] =
        let next = Set.insert((x, y), cells);
        if (x != u) line(if (x < u) x + 1 else x - 1, y, u, v, next)
        else if (y != v) line(x, if (y < v) y + 1 else y - 1, u, v, next)
        else next
}
