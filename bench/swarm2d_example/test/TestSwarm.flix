// TestSwarm — 実例の規則を具体値で固定する。
mod TestSwarm {
    def lone(): Swarm.Swarm = { xs = Vector#{0.0}, ys = Vector#{0.0}, target = (30.0, 40.0) }

    @Test
    def testALoneMemberStepsTowardTheTargetByOneSpeed(): Unit \ Assert =
        let next = Swarm.step(lone());
        Assert.assertEq(expected = (0.6, 0.8), (Vector.get(0, next#xs), Vector.get(0, next#ys)))

    @Test
    def testTwoCloseMembersPushApart(): Unit \ Assert =
        let pair = { xs = Vector#{100.0, 104.0}, ys = Vector#{100.0, 100.0}, target = (102.0, 1000.0) | lone() };
        let next = Swarm.step(pair);
        Assert.assertTrue(Vector.get(1, next#xs) - Vector.get(0, next#xs) > 4.0)

    @Test
    def testSplittingIntoChunksGivesTheSameSwarmAsOneRun(): Unit \ Assert =
        let swarm = Swarm.start(500);
        let a = Swarm.step(Swarm.step(swarm));
        let b = Swarm.stepInOrder(Swarm.stepInOrder(swarm));
        Assert.assertEq(expected = b#xs, a#xs)
}
