pub mod Render3d.Internal.CacheBudget {
    /// 置き場の上限で捨てる物を選ぶ時の 1 つ。size = 大きさ（絵はバイト・形は頂点の数）・
    /// counted = 枚数の上限に数える（場面の絵は数え、段つきの写しは大きさにだけ数える）・preloaded = 先に上げた物。
    pub type alias BudgetEntry = { lastUsed = Int64, size = Int64, counted = Bool, preloaded = Bool }

    /// 置き場の上限。count = 枚数（counted の物だけ）・size = 大きさの合計。
    pub type alias Budget = { count = Int32, size = Int64 }

    /// entries が budget を超えているか。
    pub def isOverBudget(budget: Budget, entries: List[(k, BudgetEntry)]): Bool =
        let (n, size) = budgetTotals(entries);
        n > budget#count or size > budget#size

    def budgetTotals(entries: List[(k, BudgetEntry)]): (Int32, Int64) =
        entries |> List.foldLeft((acc, ke) -> {
            let (n, size) = acc;
            let e = snd(ke);
            (if (e#counted) n + 1 else n, size + e#size)
        }, (0, 0i64))

    /// entries を budget に収めるために捨てる物の鍵（捨てる順）。最後に使った世代が keepFrom より前の物だけを、先に上げていない物から、
    /// 古い物から選ぶ（同じ世代は鍵の順）。大きさが収まっていて枚数だけが超えている間は、枚数に数えない物を飛ばす。収まっていれば Nil。
    pub def budgetEvictions(budget: Budget, keepFrom: Int64, entries: List[(k, BudgetEntry)]): List[k] with Order[k] =
        let (n, size) = budgetTotals(entries);
        if (n <= budget#count and size <= budget#size) Nil
        else {
            let inDropOrder = entries |> List.filter(ke -> snd(ke)#lastUsed < keepFrom)
                |> Sort.sortStableBy(ke -> (snd(ke)#preloaded, snd(ke)#lastUsed, fst(ke)));
            let (victims, _, _) = inDropOrder |> List.foldLeft((acc, ke) -> {
                let (picked, leftN, leftSize) = acc;
                let (k, e) = ke;
                if (leftSize > budget#size or (leftN > budget#count and e#counted))
                    (k :: picked, if (e#counted) leftN - 1 else leftN, leftSize - e#size)
                else acc
            }, (Nil, n, size));
            List.reverse(victims)
        }
}
