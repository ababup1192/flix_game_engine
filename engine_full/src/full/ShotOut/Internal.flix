// ShotOut.Internal — 描き出す場面を少しずつ組む。組の World を塗り終えてから次の組を作るので、場面の数だけメモリに残らない。
/// 場面を組ごとに同時に作る。ゲームからは呼ばない。
pub mod ShotOut.Internal {
    import java.lang.{RuntimeException, Throwable}
    import java.util.concurrent.ConcurrentHashMap

    /// 場面を組む途中の例外。shot = 場面の名前。
    pub type alias Failure = { shot = String, why = Throwable }

    /// 同時に組む場面の数。
    // WhyNot: もっと増やさない — 1 場面で 1 GB を超えるゲームがあり、8 では窓なしの既定の上限（6 GB）に収まらない。
    pub def groupSize(): Int32 = 2

    /// 名前の列を、並びのまま groupSize() ごとに分ける。
    pub def groupsOf(names: List[String]): List[List[String]] =
        if (List.isEmpty(names)) Nil else List.take(groupSize(), names) :: groupsOf(List.drop(groupSize(), names))

    /// names の全部を同時に組み、names の並びで返す。例外があれば、names の並びで最初の 1 つを返す。
    // WhyNot: par で書かない — 中で例外が起きると、結果を待つ側が終わらない。
    pub def buildTogether(build: String -> a \ IO, names: List[String]): Result[Failure, List[(String, a)]] \ IO =
        let built: ConcurrentHashMap[String, Result[Failure, a]] = new ConcurrentHashMap();
        region rc {
            names |> List.forEach(name -> spawn {
                let result = try Ok(build(name)) catch { case e: Throwable => Err({ shot = name, why = e }) };
                discard built.put(name, result)
            } @ rc)
        };
        names |> List.map(name -> built.get(name) |> Result.map(a -> (name, a))) |> Result.sequence

    /// 組めなかった理由を、場面の名前を付けて投げ直す。
    pub def raise(failure: Failure): a \ IO =
        throw new RuntimeException("場面 ${failure#shot} を組む途中で例外: ${failure#why.toString()}", failure#why)
}
