// TaskPool.Internal — 区間の数を引数に取る本体（テストが 1〜8 で回す）と、機種の区間の数。ゲームからは呼ばない。

/// TaskPool の中身。ゲームからは呼ばない。
pub mod TaskPool.Internal {
    import java.lang.Runtime

    /// 機種の区間の数。ブラウザの wasm は Rewrite が availableProcessors を 1 にする（TeaVM の Thread は緑スレッドで並列にならない）。
    pub def chunkCount(): Int32 =
        let cpus = Runtime.getRuntime().availableProcessors();
        Int32.max(1, Int32.min(8, cpus - 2))

    /// chunks 個の区間で並べる。呼んだスレッドが最初の区間を受け持ち、残りは後ろの区間から起こす
    /// （約束を破った書き方が、順に流した時と違う順で走って手元で割れやすいように）。
    /// WhyNot: f を IO へ unchecked_cast する — spawn は effect が {} か IO 系の関数だけを受ける（f: \ r のままだと E6469）。
    /// 外した effect は、f が自分の区間の番号の所だけを書くという約束が守られる前提で region の外から見えないことにしている。
    pub def forEachChunkOf(_rc: Region[r], chunks: Int32, n: Int32, f: (Int32, Int32) -> Unit \ { Read[r], Write[r] }): Unit \ { Read[r], Write[r] } =
        if (n <= 0) ()
        else if (chunks <= 1) f(0, n)
        else {
            let g = unchecked_cast(f as (Int32, Int32) -> Unit \ IO);
            let size = (n + chunks - 1) / chunks;
            unchecked_cast((region inner {
                foreach (c <- List.range(1, chunks) |> List.reverse) {
                    let lo = c * size;
                    if (lo < n) spawn g(lo, Int32.min(n, lo + size)) @ inner else ()
                };
                g(0, Int32.min(n, size))
            }) as _ \ { Read[r], Write[r] })
        }
}
