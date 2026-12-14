// TestTaskPool — 区間に分けて並べる口: 区間の数 1〜8 で各番号をちょうど 1 回書く・n = 0 は呼ばない・区間の例外が呼んだ所へ出る・順に流した時とビット単位で同じ。

mod TestTaskPool {
    import java.lang.ArrayIndexOutOfBoundsException

    use TaskPool.Internal.forEachChunkOf

    def chunkCounts(): List[Int32] = List.range(1, 9)

    /// 番号ごとに書いた回数（区間 chunks 個・長さ n）。
    def writeCounts(chunks: Int32, n: Int32): Vector[Int32] =
        region rc {
            let counts = Array.repeat(rc, n, 0);
            forEachChunkOf(rc, chunks, n, (lo, hi) -> List.forEach(i -> Array.put(Array.get(i, counts) + 1, i, counts), List.range(lo, hi)));
            Array.toVector(counts)
        }

    /// 小さな群れの規則の写し: 前のコマの x を読み、隣の 2 匹との差を足して次の x を作る（Float64）。
    def stepOne(prev: Vector[Float64], i: Int32): Float64 =
        let n = Vector.length(prev);
        let at = (j: Int32) -> Vector.get(Int32.modulo(j + n, n), prev);
        at(i) + (at(i - 1) - at(i)) * 0.1 + (at(i + 1) - at(i)) * 0.3 + Num.sqrt(Float64.abs(at(i)) + 1.0) * 0.01

    def startX(n: Int32): Vector[Float64] =
        Vector.range(0, n) |> Vector.map(i -> Int32.toFloat64(i) * 0.37 - 5.0)

    /// 区間 chunks 個で 5 コマ進めた x を、Float64.toString の並びで返す（-0.0 も別の字になる）。
    def stepFive(chunks: Int32, n: Int32): List[String] =
        let stepOnce = (prev: Vector[Float64]) -> region rc {
            let out = Array.repeat(rc, n, 0.0);
            forEachChunkOf(rc, chunks, n, (lo, hi) -> List.forEach(i -> Array.put(stepOne(prev, i), i, out), List.range(lo, hi)));
            Array.toVector(out)
        };
        let last = List.foldLeft((acc, _) -> stepOnce(acc), startX(n), List.range(0, 5));
        Vector.toList(Vector.map(Float64.toString, last))

    // 割り切れない n（23）でも、区間 1〜8 のどれでも各番号をちょうど 1 回ずつ書く。
    @Test
    def testEveryIndexIsWrittenExactlyOnce(): Unit \ Assert =
        let allOnce = List.map(c -> Vector.forAll(x -> x == 1, writeCounts(c, 23)), chunkCounts());
        Assert.assertEq(expected = List.map(_ -> true, chunkCounts()), allOnce)

    // n = 0 なら f を 1 回も呼ばない（区間 1〜8 の呼ばれた回数の合計）。
    @Test
    def testZeroItemsNeverCallsTheFunction(): Unit \ Assert =
        let calls = region rc {
            let hits = Ref.fresh(rc, 0);
            List.forEach(c -> forEachChunkOf(rc, c, 0, (_lo, _hi) -> Ref.put(Ref.get(hits) + 1, hits)), chunkCounts());
            Ref.get(hits)
        };
        Assert.assertEq(expected = 0, calls)

    /// 区間の 1 つが範囲の外を書いた時、呼んだ所で ArrayIndexOutOfBoundsException を捕まえられたか。
    def caughtFromSpawnedChunk(): Bool =
        try {
            region rc {
                let a = Array.repeat(rc, 10, 0);
                forEachChunkOf(rc, 4, 100, (lo, _hi) -> if (lo == 50) Array.put(1, 99, a) else ());
                false
            }
        } catch {
            case _: ArrayIndexOutOfBoundsException => true
        }

    // 後ろの区間（spawn した側）の投げた Java の例外が、呼んだ所へそのままの型で出る。
    @Test
    def testExceptionFromSpawnedChunkReachesTheCaller(): Unit \ { Assert, IO } = unsafe { Read[Global], Write[Global] } as IO {
        let caught = Ref.fresh(Static, false);
        // WhyNot: テストを回すスレッドで直に呼ばない — 子の例外は親のスレッドへの割り込みで届き、その割り込みが region を出た後に遅れて着くと、
        // 同じスレッドで次に回るテストが InterruptedException で落ちる。使い捨てのスレッドに受けさせる。
        region rc {
            spawn Ref.put(caughtFromSpawnedChunk(), caught) @ rc
        };
        Assert.assertTrue(Ref.get(caught))
    }

    // 区間 1〜8 のどれでも、順に流した時（区間 1 つ）と 5 コマ後の x がビット単位で同じ。
    @Test
    def testChunkedStepsEqualSerialBitForBit(): Unit \ Assert =
        let serial = stepFive(1, 1003);
        let same = List.map(c -> stepFive(c, 1003) == serial, chunkCounts());
        Assert.assertEq(expected = List.map(_ -> true, chunkCounts()), same)
}
