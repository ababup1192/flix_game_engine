pub mod Plugin.ParamSweep {
    pub enum Error with Eq, ToString {
        case InvalidAxis, TooManyTrials
    }

    /// 軸は順に選択肢数を指定する。軸なしは基準条件だけの1試行。
    pub def count(limit: Int32, sizes: List[Int32]): Result[Error, Int32] =
        if (List.exists(n -> n <= 0, sizes)) Err(Error.InvalidAxis)
        else if (limit <= 0) Err(Error.TooManyTrials)
        else product(limit, 1, sizes)

    def product(limit: Int32, total: Int32, sizes: List[Int32]): Result[Error, Int32] =
        match sizes {
            case Nil => Ok(total)
            case n :: more =>
                // WhyNot: 先に積を作るとオーバーフローで上限判定を通過し得る。
                if (total > limit / n) Err(Error.TooManyTrials)
                else product(limit, total * n, more)
        }

    /// 最後の軸が最速で変わる。組み合わせ全体の配列は作らない。
    pub def fold(limit: Int32, sizes: List[Int32], initial: a,
                 trial: (a, List[Int32]) -> a \ ef): Result[Error, a] \ ef =
        match count(limit, sizes) {
            case Err(e) => Err(e)
            case Ok(n) => Ok(loop(0, n, List.reverse(sizes), initial, trial))
        }

    def loop(i: Int32, n: Int32, axes: List[Int32], acc: a,
             trial: (a, List[Int32]) -> a \ ef): a \ ef =
        if (i == n) acc else {
            let (_, row) = List.foldLeft((pair, radix) -> {
                let (remaining, values) = pair;
                (remaining / radix, Int32.modulo(remaining, radix) :: values)
            }, (i, Nil), axes);
            loop(i + 1, n, axes, trial(acc, row), trial)
        }

    pub def csvRow(cells: List[String]): String =
        List.map(cell -> "\"" + String.replace({src = "\""}, {dst = "\"\""}, cell) + "\"", cells)
            |> List.join(",")
}
