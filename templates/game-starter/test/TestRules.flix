// ルールだけをテストする（方針どおり）。座標の写経や描画はテストしない。
// 期待値はリテラルでなく Doc の既定値や絵から導く。主人公の規則のテストは test/TestHero。
mod TestRules {

    use fge::{App, GameEngine, Resources, SortingLayer}

    pub def res(): Res.Res = Res.defaults()

    /// 遊びの途中（表紙を抜けた所）。
    pub def w0(): World.World = World.begin(World.initial())

    @Test
    def testGameStartsAtTheTitle(): Unit \ Assert =
        Assert.assertEq(expected = (true, true), (World.isTitle(World.initial()), Option.isEmpty(World.heroAt(World.initial()))))

    @Test
    def testBeginLeavesTheTitleForPlay(): Unit \ Assert =
        Assert.assertEq(expected = (false, false), (World.isTitle(w0()), Option.isEmpty(World.heroAt(w0()))))

    @Test
    def testTitleDoesNotMoveAnything(): Unit \ Assert =
        Assert.assertEq(expected = true, Option.isEmpty(World.heroAt(World.step(res(), { x = 1.0, y = 1.0 }, 0.1, World.initial()))))

    @Test
    def testQuitAskedThenNoReturnsToPlay(): Unit \ Assert =
        // Esc・閉じるボタンで確認へ、いいえで遊びへ戻る（すぐには終わらない）。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = (true, false, false),
            (World.isAskingQuit(asked), World.isQuitting(asked), World.isAskingQuit(World.answerQuit(false, asked))))

    @Test
    def testQuitConfirmedOnlyAfterYes(): Unit \ Assert =
        Assert.assertEq(expected = true, World.isQuitting(World.answerQuit(true, World.askQuit(w0()))))

    @Test
    def testStartButtonLeavesTheTitle(): Unit \ Assert =
        Assert.assertEq(expected = "Play", World.screenName(World.press(World.Press.Start, World.initial())))

    @Test
    def testQuitWindowStartsOnBack(): Unit \ Assert =
        // 確認の窓が出た直後の Enter は、終わらずに遊びへ戻る（押し間違いで閉じない）。
        let loaded = res();
        let after = App.trace(Game.app(loaded), enter() :: Nil, Resources.of(loaded, World.askQuit(w0())));
        Assert.assertEq(expected = Some((false, false)),
            List.last(after) |> Option.map(s -> (World.isAskingQuit(s#after#world), World.isQuitting(s#after#world))))

    def enter(): App.Frame =
        let key = Set#{GameEngine.Key.Enter};
        { justPressed = key, down = key, dt = 0.016 | App.emptyFrame() }

    @Test
    def testLayersAreStackedBackToFront(): Unit \ Assert =
        // 層の表が奥から手前へ交ざらずに並ぶ（範囲を書き換えたときの取り違えを止める）。
        Assert.assertEq(expected = true, SortingLayer.isStacked(ZOrder.layers()))
}
