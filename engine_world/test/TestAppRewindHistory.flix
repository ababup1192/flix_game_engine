// TestRewindHistory — キーフレーム＋入力ログによる無制限巻き戻しの純粋テスト。
mod TestRewindHistory {

    def counterApp(): App.App[Int32, {}] =
        App.game({
            init = 0,
            update = (frame, w) ->
                if (App.isDown(GameEngine.Key.Right, frame)) w + 10
                else w + 1,
            view = (_, _) -> Nil,
            reloads = Nil
        })

    def frameWithRight(down: Bool): App.Frame =
        let keys = if (down) Set.singleton(GameEngine.Key.Right) else Set.empty();
        App.frameOf(prev = Set.empty(), current = keys, 1.0 / 60.0, { x = 320.0, y = 240.0 },
            { prevCursor = None, cursor = { x = 0.0, y = 0.0 } },
            { prevDown = false, down = false, wheel = 0.0 })

    def runFrames(app: App.App[Int32, {}], n: Int32): (Int32, App.StepState, App.Internal.RewindHistory.Tape[Int32], Map[Int32, Int32]) =
        def loop(i, w, s, tape, expected) =
            if (i >= n) (w, s, tape, Map.insert(i, w, expected))
            else {
                let inp = frameWithRight(Int32.modulo(i, 7) == 0);
                let nextTape = App.Internal.RewindHistory.record(Int32.toInt64(i), inp, w, s, tape);
                let (traced, nextS) = App.traceFrame(app, inp, s, w);
                loop(i + 1, traced#after, nextS, nextTape, Map.insert(i, w, expected))
            };
        loop(0, 0, App.freshStepState(), App.Internal.RewindHistory.empty(), Map.empty())

    @Test
    pub def testReconstructsExactWorldBeyondRecentRingUsingKeyframesAndInputs(): Unit \ Assert =
        let app = counterApp();
        let (finalW, finalS, tape, expected) = runFrames(app, 420);
        // recent = Nil（直近リング外を強制）にしてキーフレーム＋入力ログから復元
        let (w50, _, tape1) = App.Internal.RewindHistory.resolveAt(app, 420 - 50, finalW, finalS, Nil, tape);
        let (w180, _, tape2) = App.Internal.RewindHistory.resolveAt(app, 420 - 180, finalW, finalS, Nil, tape1);
        let (w365, _, _) = App.Internal.RewindHistory.resolveAt(app, 420 - 365, finalW, finalS, Nil, tape2);
        let exp50 = Map.getWithDefault(50, -1, expected);
        let exp180 = Map.getWithDefault(180, -1, expected);
        let exp365 = Map.getWithDefault(365, -1, expected);
        Assert.assertEq(
            expected = (exp50, exp180, exp365, 7),
            (w50, w180, w365, App.Internal.RewindHistory.keyframeCount(tape))
        )

    @Test
    pub def testTruncateAtDropsFutureAndAllowsCleanBranching(): Unit \ Assert =
        let app = counterApp();
        let (finalW, finalS, tape, expected) = runFrames(app, 400);
        let (w200, s200, _) = App.Internal.RewindHistory.resolveAt(app, 200, finalW, finalS, Nil, tape);
        let truncated = App.Internal.RewindHistory.truncateAt(200, tape);
        let inp = frameWithRight(true);
        let branchedTape = App.Internal.RewindHistory.record(200i64, inp, w200, s200, truncated);
        let (traced, s201) = App.traceFrame(app, inp, s200, w200);
        let (w200Again, _, _) = App.Internal.RewindHistory.resolveAt(app, 1, traced#after, s201, Nil, branchedTape);
        Assert.assertEq(
            expected = (201, Map.getWithDefault(200, -1, expected)),
            (App.Internal.RewindHistory.totalLength(Nil, branchedTape), w200Again)
        )
}
