// TestSample — 作例の町（assets の地図と小物と手触り）そのものの具体値。ゲームは Doc を書き換えるので、テンプレートの中でだけ流す（new-game.exclude）。
mod TestSample {
    def isBlocked(r: Res.Res, cr: (Int32, Int32)): Bool = Set.memberOf(cr, r#grid#blocked)

    /// 作例の町の具体値を、Res を 1 回だけ組んで 1 つの assertEq にまとめて確かめる。
    /// 町の大きさ 27×64・南の大通りの立ち始めのマス (13, 54)・広場の真ん中 (13, 47)・鳩のいるマス (10, 50) は通れて、
    /// 広場の屋台のマス (8, 46) は塞がる・仲間は 3 人・歩きの速さ 4.85・歩きの絵が 1/4 秒ほどで替わる 0.24 秒。
    // WhyNot: 8 本の @Test に分けない — 各本が Res.loadOrBugIo（町の Doc と地図の読み）を作り直し、テストの時間の大半だった。
    @Test
    def testSampleTownHasItsSizeOpenCellsStallAndWalkFeel(): Unit \ {Assert, IO} =
        let r = Res.loadOrBugIo(Map.empty());
        let m = Res.mapOf(r);
        let e = Res.exploreOf(r);
        Assert.assertEq(expected = ((27, 64), (false, false, true, false), 3, 4.85, 0.24),
            ((m#width, m#height), (isBlocked(r, (13, 54)), isBlocked(r, (13, 47)), isBlocked(r, (8, 46)), isBlocked(r, (10, 50))),
             List.length(e#party), e#speed, e#walkFrameSec))
}
