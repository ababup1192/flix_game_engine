mod TestBattleExamples {
    @Test
    def fastActorCanActAgain(): Unit \ Assert =
        let fast = { id = 1, speed = 3, gauge = 0 };
        let slow = { id = 2, speed = 1, gauge = 0 };
        Assert.assertEq(expected = List#{1, 1, 1, 2}, TurnGaugeExample.previewIds(6, 4, List#{slow, fast}))

    @Test
    def nextHitUsesRealTime(): Unit \ Assert =
        let at = HitStopExample.doubleStrike(16);
        let after = HitStopExample.doubleStrike(17);
        Assert.assertEq(expected = (14, true, 14, false), (at#frame, at#playSound, after#frame, after#playSound))
}
