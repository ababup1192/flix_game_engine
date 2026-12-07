// Lifetime — 誕生時刻＋寿命から経過・進行・生存を導く（now の純関数）。
mod TestLifetime {

    def l(): Lifetime.Lifetime = Lifetime.fire(2.0, 4.0)  // 2.0 に始まり 4.0 続く（6.0 で終わり）

    def span(): Lifetime.Span[Clock.Real] = Lifetime.fireOn(at(2.0), 4.0)

    def at(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    @Test
    def testElapsedIsNowMinusStart(): Unit \ Assert =
        Assert.assertEq(expected = 1.5, Lifetime.elapsedOf(3.5, l()))

    @Test
    def testProgressHalfway(): Unit \ Assert =
        // 経過 2.0 / 寿命 4.0 = 0.5。
        Assert.assertEq(expected = 0.5, Lifetime.progressOn(at(4.0), span()))

    @Test
    def testProgressClampedTo01(): Unit \ Assert =
        // 発火前は 0、寿命超過は 1 にクランプ。
        Assert.assertEq(expected = (0.0, 1.0),
            (Lifetime.progressOn(at(0.0), span()), Lifetime.progressOn(at(99.0), span())))

    @Test
    def testAliveWindow(): Unit \ Assert =
        // 発火前=死・区間内=生・寿命ちょうど=死（0≤経過<寿命）。
        Assert.assertEq(expected = (false, true, false),
            (Lifetime.aliveOn(at(1.0), span()), Lifetime.aliveOn(at(4.0), span()), Lifetime.aliveOn(at(6.0), span())))

    @Test
    def testRemainingNonNegative(): Unit \ Assert =
        Assert.assertEq(expected = (2.5, 0.0),
            (Lifetime.remainingOn(at(3.5), span()), Lifetime.remainingOn(at(99.0), span())))
}
