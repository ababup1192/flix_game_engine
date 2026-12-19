// 重い字の一覧（全部の組のシェーダー）を、テストの間で 1 回だけ作って使い回す入れ物。
mod RenderGlTestCorpus {
    import java.util.Objects
    import java.lang.System
    import java.lang.Throwable
    import java.util.concurrent.locks.ReentrantLock

    def nullableToOption(x: a): Option[a] = if (Objects.isNull(x)) None else Some(x)

    /// key ごとの錠（JVM で 1 つ）。putIfAbsent は原子的なので、同時に呼んでも全員が同じ錠を受け取る。
    def lockOf(key: String): ReentrantLock \ IO =
        let table = System.getProperties();
        let lockKey = key + "#lock";
        discard table.putIfAbsent(lockKey, new ReentrantLock());
        unchecked_cast(table.get(lockKey) as ReentrantLock)

    /// xs を f で作る（CPU の数までのスレッドで回し、結果の並びは xs のまま）。f は字を組むだけの純粋な関数を渡す。
    // WhyNot: 並べ方を List.map のままにしない — flix test は 1 本ずつ流すので、数千本の字を組む所は他のコアが遊ぶ。
    pub def parMap(f: a -> b \ IO, xs: List[a]): List[b] \ IO =
        LwjglLoad.handleWith((_, _, _) -> (), () -> LoadProgress.parMapWithProgress("test corpus", f, xs))

    /// key の値を、JVM の中で 1 回だけ build で作って返す。2 回目からは同じ物（と最初に作った時間 ms）を返す。
    // WhyNot: Flix には大域の値が無く、`Lazy` は呼ぶたびに作り直されて共有にならないので、JVM 全体の System.getProperties()（表）を入れ物に使う。
    // WhyNot: 引いて無ければ作る、だけにしない — テストは並列で走り、同時に外れた全員が作り直して共有の意味が消える。key ごとの錠で 2 人目を待たせる。
    // WhyNot: build が落ちたら bug! で止める — 錠を放してから止めないと、待っている他のテストが永遠に残る。テストの前提の字を組めない時は続けても意味が無い。
    pub def memo(key: String, build: Unit -> a \ IO): (a, Int64) \ IO =
        let lock = lockOf(key);
        lock.lock();
        let valueKey = key;
        let table = System.getProperties();
        let built = try {
            match nullableToOption(table.get(valueKey)) {
                case Some(hit) => Ok(unchecked_cast(hit as (a, Int64)))
                case None =>
                    let start = System.currentTimeMillis();
                    let value = build();
                    let elapsed: Int64 = System.currentTimeMillis() - start;
                    let entry = (value, elapsed);
                    discard table.put(valueKey, entry);
                    Ok(entry)
            }
        } catch {
            case e: Throwable => Err(e.toString())
        };
        lock.unlock();
        match built {
            case Ok(entry) => entry
            case Err(why)  => bug!("RenderGlTestCorpus.memo ${key}: ${why}")
        }
}
