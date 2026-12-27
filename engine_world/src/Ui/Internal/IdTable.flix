// 見分け（String）で引く、並べ済みの列。
// WhyNot: 1 件ずつ足す口を作らない — 足すたびに列を写すと二乗になる。

pub mod Ui.Internal.IdTable {

    pub type alias Table[a] = Vector[(String, a)]

    /// 同じ見分けが 2 つあれば、xs で先の物を残す。
    pub def tableOf(xs: List[(String, a)]): Table[a] =
        Sort.sortStableWith((a, b) -> Order.compare(fst(a), fst(b)), xs) |> firstOfEach(Nil) |> List.toVector

    pub def findIn(id: String, table: Table[a]): Option[a] =
        let at = lowerBound(id, table, 0, Vector.length(table));
        if (at < Vector.length(table) and fst(Vector.get(at, table)) == id) Some(snd(Vector.get(at, table))) else None

    pub def has(id: String, table: Table[a]): Bool = Option.nonEmpty(findIn(id, table))

    /// 並べた見分けの列の中に、id がちょうど 1 つある。
    pub def isSingle(id: String, sorted: Table[a]): Bool =
        let at = lowerBound(id, sorted, 0, Vector.length(sorted));
        let count = Vector.length(sorted);
        at < count and fst(Vector.get(at, sorted)) == id and (at + 1 >= count or fst(Vector.get(at + 1, sorted)) != id)

    /// 重複を残したまま並べる（isSingle で数える物）。
    pub def sortedOf(xs: List[(String, a)]): Table[a] =
        Sort.sortStableWith((a, b) -> Order.compare(fst(a), fst(b)), xs) |> List.toVector

    def firstOfEach(done: List[(String, a)], rest: List[(String, a)]): List[(String, a)] =
        match rest {
            case Nil => List.reverse(done)
            case x :: xs =>
                let isRepeat = Option.exists(y -> fst(y) == fst(x), List.head(done));
                firstOfEach(if (isRepeat) done else x :: done, xs)
        }

    def lowerBound(id: String, table: Table[a], low: Int32, high: Int32): Int32 =
        if (low >= high) low
        else {
            let middle = (low + high) / 2;
            if (Order.compare(fst(Vector.get(middle, table)), id) == Comparison.LessThan)
                lowerBound(id, table, middle + 1, high)
            else lowerBound(id, table, low, middle)
        }
}
