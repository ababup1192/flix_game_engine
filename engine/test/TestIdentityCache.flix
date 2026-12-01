// TestIdentityCache — 参照の鍵の 2 世代の控え（IdentityCache）: 参照で引く・2 世代引かなかった組は落ちる・引いた組は持ち越す・上限を超えたら古い方から落ちる。
mod TestIdentityCache {
    import java.lang.Object
    import java.lang.StringBuilder
    import java.util.Objects

    def keyOf(i: Int32): Object \ IO = checked_cast(new StringBuilder("k${i}"))

    def isFound(c: IdentityCache.IdentityCache, key: Object, value: Object): Bool \ IO =
        IdentityCache.lookup(c, key) |> Option.exists(found -> Objects.equals(found, value))

    @Test
    def testPutThenGetReturnsValue(): Unit \ {Assert, IO} =
        let c = IdentityCache.fresh();
        let (k, v) = (keyOf(1), keyOf(2));
        IdentityCache.put(c, k, v);
        Assert.assertTrue(isFound(c, k, v))

    /// 中身の同じ別の値は鍵として当たらない。
    @Test
    def testEqualButOtherKeyMisses(): Unit \ {Assert, IO} =
        let c = IdentityCache.fresh();
        IdentityCache.put(c, keyOf(1), keyOf(2));
        Assert.assertTrue(Option.isEmpty(IdentityCache.lookup(c, keyOf(1))))

    /// 世代を 1 つ進めても残り、2 つ進めると落ちる。
    @Test
    def testPairDropsAfterTwoIdleGenerations(): Unit \ {Assert, IO} =
        let c = IdentityCache.fresh();
        let (k, v) = (keyOf(1), keyOf(2));
        IdentityCache.put(c, k, v);
        IdentityCache.advance(c);
        let afterOne = Option.nonEmpty(IdentityCache.lookup(c, k));
        let d = IdentityCache.fresh();
        IdentityCache.put(d, k, v);
        IdentityCache.advance(d);
        IdentityCache.advance(d);
        Assert.assertEq(expected = (true, false), (afterOne, Option.nonEmpty(IdentityCache.lookup(d, k))))

    /// 1 つ前の世代の組を引くと今の世代へ移り、毎世代引く組は落ちない。
    @Test
    def testPairUsedEveryGenerationStays(): Unit \ {Assert, IO} =
        let c = IdentityCache.fresh();
        let (k, v) = (keyOf(1), keyOf(2));
        IdentityCache.put(c, k, v);
        List.range(0, 10) |> List.forEach(_ -> { IdentityCache.advance(c); discard IdentityCache.lookup(c, k) });
        Assert.assertTrue(isFound(c, k, v))

    /// 4,096 組を超えて置くと、先に置いた組から落ち、後から置いた組は残る（落ちた組は呼ぶ側が比べ直す）。
    @Test
    def testOverLimitDropsOldestFirst(): Unit \ {Assert, IO} =
        let c = IdentityCache.fresh();
        let keys = List.range(0, 4097) |> List.map(keyOf);
        keys |> List.forEach(k -> IdentityCache.put(c, k, k));
        let found = (i: Int32) -> List.nth(i, keys) |> Option.exists(k -> Option.nonEmpty(IdentityCache.lookup(c, k)));
        Assert.assertEq(expected = (false, true, true), (found(0), found(2048), found(4096)))
}
