// ルールだけをテストする（方針どおり）。座標の写経や描画はテストしない。
// 期待値はリテラルでなく Doc の既定値や絵から導く。主人公の規則のテストは test/TestHero。
mod TestRules {

    use fge::{PxSpriteDoc, ShaderDoc, SortingLayer}

    pub def res(): Res.Res =
        Res.build({ game = GameDoc.defaults(), keys = KeysDoc.defaults(), theme = ThemeDoc.defaults(),
                    sprites = PxSpriteDoc.empty(), shader = ShaderDoc.demoSurface() })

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
    def testClickInsideQuitWindowQuits(): Unit \ Assert =
        // 確認の窓の真ん中を押すと Enter と同じ（はい）。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = true,
            World.isQuitting(Controls.tapAt(res(), { x = World.width() / 2.0, y = World.height() / 2.0 }, asked)))

    @Test
    def testClickOutsideQuitWindowReturnsToPlay(): Unit \ Assert =
        // 窓の外（奥の場面の上）を押すと Esc と同じ（いいえ）。奥の場面には届かない。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = (false, false),
            (World.isAskingQuit(Controls.tapAt(res(), { x = 1.0, y = 1.0 }, asked)), World.isQuitting(Controls.tapAt(res(), { x = 1.0, y = 1.0 }, asked))))

    @Test
    def testLayersAreStackedBackToFront(): Unit \ Assert =
        // 層の表が奥から手前へ交ざらずに並ぶ（範囲を書き換えたときの取り違えを止める）。
        Assert.assertEq(expected = true, SortingLayer.isStacked(ZOrder.layers()))
}
