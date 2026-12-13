mod Flight.Test {
    use fge::{App, GameEngine}

    def idle(): App.Frame = {dt = 0.05 | App.emptyFrame()}

    def tap(key: GameEngine.Key): App.Frame = {justPressed = Set#{key} | idle()}

    @Test
    def testSpaceBoostsOnlyInWarp(): Unit \ Assert =
        let space = tap(GameEngine.Key.Space);
        let start = Flight.initial();
        let braid = Flight.step(tap(GameEngine.Key.Digit2), start);
        let warp = Flight.step(tap(GameEngine.Key.Digit3), braid);
        let fast = Flight.step(space, warp);
        Assert.assertTrue(Flight.step(space, start)#wave < 0.0 and Flight.step(space, braid)#wave < 0.0
            and fast#wave == warp#wave and fast#boost > 0.0 and fast#warpTime > fast#time
            and Flight.camera(fast)#fovY > Flight.camera(warp)#fovY)

    @Test
    def testHoldPauseReleaseAndSwitch(): Unit \ Assert =
        let hold = {down = Set#{GameEngine.Key.Space} | idle()};
        let warp = Flight.step(tap(GameEngine.Key.Digit3), Flight.initial());
        let full = Flight.step(hold, Flight.step(hold, Flight.step(hold, warp)));
        let next = Flight.step(hold, full);
        let paused = Flight.step(idle(), Flight.step(tap(GameEngine.Key.P), next));
        let slower = Flight.step(idle(), next);
        let cruise = List.foldLeft((w, _) -> Flight.step(idle(), w), slower, List.range(0, 20));
        let galaxy = Flight.step(tap(GameEngine.Key.Digit1), full);
        Assert.assertTrue(full#boost == 1.0 and Float64.abs(next#warpTime - full#warpTime - 0.175) < 0.000001
            and paused#warpTime == next#warpTime and paused#boost == next#boost
            and slower#warpTime > next#warpTime and slower#boost < next#boost
            and cruise#boost == 0.0 and Float64.abs(Flight.step(idle(), cruise)#warpTime - cruise#warpTime - 0.05) < 0.000001
            and galaxy#boost == 0.0 and galaxy#warpTime == galaxy#time)
}
