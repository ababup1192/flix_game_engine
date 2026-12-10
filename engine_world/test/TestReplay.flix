mod TestReplay {
    use Assert.assertEq

    type alias DemoWorld = { x = Float64, hits = Int32 }

    def demoSpec(): Replay.Spec[Float64, DemoWorld] = {
        init = _ -> { x = 0.0, hits = 0 },
        step = (speed, bits, w) -> {
            let dir = if (bits == 2) 1.0 else if (bits == 1) -1.0 else 0.0;
            let nx = w#x + dir * speed;
            let hitNow = w#x < 10.0 and nx >= 10.0;
            let evs = if (hitNow) "goal" :: Nil else Nil;
            ({ x = nx, hits = if (hitNow) w#hits + 1 else w#hits }, evs)
        },
        previewPoint = w -> Some({ x = w#x, y = 0.0 })
    }

    @Test
    pub def testArmedWaitUntilFirstInput(): Unit \ Assert =
        let spec = demoSpec();
        let s0 = Replay.make(5.0, spec);
        let sIdle = Replay.step(5.0, spec, 0, s0);
        let sMove = Replay.step(5.0, spec, 2, sIdle);
        assertEq(expected = (0, 1), (sIdle#frame, sMove#frame))

    @Test
    pub def testLoadFlowAndCheckExpect(): Unit \ Assert =
        let spec = demoSpec();
        let loaded = Replay.loadFlow(5.0, spec, "2:3,0:2", 2);
        let okStatus = Replay.checkExpect("goal" :: Nil, loaded);
        let missStatus = Replay.checkExpect("boss" :: Nil, loaded);
        assertEq(expected = (2, 5, Replay.ExpectStatus.Match, Replay.ExpectStatus.Missing),
            (loaded#frame, Replay.lengthOf(loaded), okStatus, missStatus))

    @Test
    pub def testReSimulateUpdatesNewPathOnDocChange(): Unit \ Assert =
        let spec = demoSpec();
        let loaded = Replay.loadFlow(2.0, spec, "2:10", 0);
        let updated = Replay.reSimulate(6.0, spec, loaded);
        let changed = match updated#anchor {
            case Some(a) => List.map(p -> p#x, a#oldPath) != List.map(p -> p#x, a#newPath)
            case None    => false
        };
        assertEq(expected = true, changed)

    @Test
    pub def testSetModeLoopFramesAndStatusLine(): Unit \ Assert =
        let spec = demoSpec();
        let loaded = Replay.loadFlow(5.0, spec, "2:5", 2);
        let resized = Replay.setLoopFrames(5.0, spec, 90, loaded);
        let paused = Replay.setMode(5.0, spec, "pause", resized);
        let line = Replay.statusLine("score=10", paused);
        assertEq(expected = true, String.contains(substr = "loopLen=90", line) and String.contains(substr = "score=10", line))
}
