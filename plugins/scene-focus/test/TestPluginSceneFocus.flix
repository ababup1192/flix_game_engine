mod TestPluginSceneFocus {
    use Plugin.SceneFocus
    use fge::{Clock}

    @Test
    def firstWins(): Unit \ Assert =
        Assert.assertEq(expected = 2, SceneFocus.firstActive(0, List#{(false, 1), (true, 2), (true, 3)}))

    @Test
    def fallbackWhenEmpty(): Unit \ Assert =
        Assert.assertEq(expected = 7, SceneFocus.firstActive(7, Nil))

    @Test
    def resumeWithoutCatchUp(): Unit \ Assert =
        let initial: Clock.Clock[Unit] = Clock.start();
        let paused = Clock.advance(SceneFocus.pace(true), 5.0, initial);
        let resumed = Clock.advance(SceneFocus.pace(false), 0.25, paused);
        Assert.assertEq(expected = 0.25, Clock.secondsOf(Clock.nowOf(resumed)))
}
