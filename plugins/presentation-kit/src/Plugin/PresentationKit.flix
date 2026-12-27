pub mod Plugin.PresentationKit {
    pub type alias Timing = { progress = Float64, arrived = Bool, elapsed = Float64,
        hold = Float64, finish = Float64, locked = Bool }

    pub def zoom(ease: Float64 -> Float64, t: Timing): Option[(Float64, Float64)] =
        if (t#elapsed >= t#finish or (t#progress <= 0.0 and not t#arrived)) None
        else {
            let exit = if (t#locked or t#finish <= t#hold) 0.0 else ease((t#elapsed - t#hold) / (t#finish - t#hold));
            let entry = if (t#arrived) 1.0 else ease(t#progress);
            Some((entry * (1.0 - exit), exit))
        }

    // WhyNot: 欄の名前を from にしない — Flix の予約語。
    pub type alias CountUp = { start = Int64, goal = Int64 }

    /// 上の行から順に perRow ずつかけて増える、elapsed の時点の値の列。perRow <= 0 は全部終わった値。
    pub def countUpValues(rows: List[CountUp], perRow: Float64, elapsed: Float64): List[Int64] =
        rows |> List.zipWithIndex |> List.map(p -> { let (i, row) = p; countUpValue(row, i, perRow, elapsed) })

    def countUpValue(row: CountUp, i: Int32, perRow: Float64, elapsed: Float64): Int64 =
        let local = elapsed - perRow * Int32.toFloat64(i);
        // WhyNot: 行の区切りを割り算で求めない — 丸めの誤差で区切りちょうどが次の行へ入る。
        if (perRow <= 0.0 or elapsed >= perRow * Int32.toFloat64(i + 1)) row#goal
        else if (local <= 0.0) row#start
        // WhyNot: 先に perRow で割らない — 30 コマ中の 10 コマが 0.333… になり、値が 1 小さくなる。
        else {
            let rise = Int64.toFloat64(row#goal - row#start) * local / perRow;
            row#start + (Float64.tryToInt64(rise) |> Option.getWithDefault(0i64))
        }

    /// 今増えている行（0 始まり）。区切りちょうどは終わった方の行。行が無ければ 0。
    pub def countUpRowAt(rows: List[CountUp], perRow: Float64, elapsed: Float64): Int32 =
        let last = Int32.max(0, List.length(rows) - 1);
        if (perRow <= 0.0) last
        else List.range(0, last) |> List.find(i -> elapsed <= perRow * Int32.toFloat64(i + 1)) |> Option.getWithDefault(last)

    /// 全部の行が終わる時刻。
    pub def countUpEnd(rows: List[CountUp], perRow: Float64): Float64 =
        if (perRow <= 0.0) 0.0 else perRow * Int32.toFloat64(List.length(rows))

    /// 早送り先 = elapsed より後の最初の区切り。
    pub def countUpSkip(perRow: Float64, elapsed: Float64): Float64 =
        if (perRow <= 0.0) elapsed
        else {
            // WhyNot: 区切りを 1 つずつ数えない — 大きい elapsed や極端に小さい perRow で終わらなくなる。
            let k = Float64.max(1.0, Float64.floor(elapsed / perRow));
            // 割り算の丸めで 1 つずれるので、前後の区切りも見る。
            (k :: k + 1.0 :: k + 2.0 :: Nil)
                |> List.map(n -> perRow * n)
                |> List.find(at -> at > elapsed)
                |> Option.getWithDefault(elapsed)
        }

    pub def waitForConfirm(remaining: Int32, rest: Int32, confirm: Bool): Int32 =
        if (remaining <= 0 or (remaining <= rest and confirm)) 0
        else if (remaining <= rest) remaining else remaining - 1
}
