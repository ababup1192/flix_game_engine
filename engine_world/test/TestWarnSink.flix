// WarnSink の出し先ごとの振る舞い。
mod TestWarnSink {

    def freshBuffer(): Ref[List[String], Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, Nil)
    }

    /// 1 本の糸が同じ文を知らせる（返す値を足し込んで使うので、呼び出しが消えない）。
    def fire(w: WarnSink.WarnSink, total: Ref[Int32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Ref.get(total) + WarnSink.warnThen(w, "same", 1), total)
    }

    /// value を先に評価してから集まった数を読む（純粋な let は読みの後ろへ動かされうるので引数で渡す）。
    def collectedAfter(buffer: Ref[List[String], Global], value: a): (a, Int32) \ IO =
        (value, List.length(WarnSink.collected(buffer)))

    // 出た順に集まる（順を見るのはこの 1 本だけ）。
    @Test
    def testCollectingKeepsTheOrderOfWarnings(): Unit \ { Assert, IO } =
        let buffer = freshBuffer();
        let w = WarnSink.collecting(buffer);
        let n = WarnSink.warnThen(w, "a", 1) + WarnSink.warnThen(w, "b", 2);
        Assert.assertEq(expected = (3, "a" :: "b" :: Nil), (n, WarnSink.collected(buffer)))

    // 同じ文は 1 回だけ中の出し先へ届く。
    @Test
    def testDeduplicatingPassesTheSameLineOnce(): Unit \ { Assert, IO } =
        let buffer = freshBuffer();
        let w = WarnSink.deduplicating(WarnSink.collecting(buffer));
        let n = WarnSink.warnThen(w, "a", 1) + WarnSink.warnThen(w, "a", 2) + WarnSink.warnThen(w, "b", 3);
        Assert.assertEq(expected = (6, "a" :: "b" :: Nil), (n, WarnSink.collected(buffer)))

    // 別の糸 4 本から同時に同じ文を知らせても 1 回。
    @Test
    def testDeduplicatingPassesTheSameLineOnceFromFourThreads(): Unit \ { Assert, IO } = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = freshBuffer();
        let total = Ref.fresh(Global, 0);
        let w = WarnSink.deduplicating(WarnSink.collecting(buffer));
        region rc {
            spawn fire(w, total) @ rc;
            spawn fire(w, total) @ rc;
            spawn fire(w, total) @ rc;
            spawn fire(w, total) @ rc
        };
        Assert.assertEq(expected = "same" :: Nil, WarnSink.collected(buffer))
    }

    // 黙る出し先は何も集めず、値だけ返す。
    @Test
    def testQuietReturnsTheValue(): Unit \ Assert =
        Assert.assertEq(expected = 7, WarnSink.warnThen(WarnSink.quiet(), "a", 7))

    // 行が無ければ出し先を見ずに値を返し、何も集めない。
    @Test
    def testWarnAllThenWithNoLinesCollectsNothing(): Unit \ { Assert, IO } =
        let buffer = freshBuffer();
        let n = WarnSink.warnAllThen(WarnSink.collecting(buffer), Nil, 5);
        Assert.assertEq(expected = (5, Nil), (n, WarnSink.collected(buffer)))

    // 複数行は 1 回で全部知らせる。
    @Test
    def testWarnAllThenCollectsEveryLine(): Unit \ { Assert, IO } =
        let buffer = freshBuffer();
        let n = WarnSink.warnAllThen(WarnSink.collecting(buffer), "x" :: "y" :: Nil, 5);
        Assert.assertEq(expected = (5, "x" :: "y" :: Nil), (n, WarnSink.collected(buffer)))

    // 純粋な関数を通した map・foldLeft の値として使っても知らせは消えない。
    @Test
    def testWarningsSurvivePureMapAndFold(): Unit \ { Assert, IO } =
        let buffer = freshBuffer();
        let w = WarnSink.deduplicating(WarnSink.collecting(buffer));
        let mapped = List.map(n -> WarnSink.warnThen(w, "m${n}", n), 1 :: 2 :: Nil);
        let folded = List.foldLeft((acc, n) -> WarnSink.warnThen(w, "f${n}", acc + n), 0, 3 :: 4 :: Nil);
        Assert.assertEq(expected = ((1 :: 2 :: Nil, 7), 4), collectedAfter(buffer, (mapped, folded)))
}
