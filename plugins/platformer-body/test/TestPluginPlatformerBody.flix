// Plugin.PlatformerBody の規則のテスト（ゲームの Mod を引かない。写したての骨組みに足しても緑になる）。
// 升は 16px・床の上の面は y = 160（行 10 から下が壁）・体は幅 12 高さ 14（defaults）。
mod TestPluginPlatformerBody {

    use Plugin.PlatformerBody
    use fge::{Grid, Vec2}

    def ts(): Float64 = 16.0

    def settings(): PlatformerBody.Settings = PlatformerBody.defaults()

    def floor(): Grid.Cell -> Bool = c -> c#y >= 10

    def nothing(): Grid.Cell -> Bool = _ -> false

    /// 行 8（y 128 から 144）がすり抜け床。
    def platform(): Grid.Cell -> Bool = c -> c#y == 8

    def idle(): PlatformerBody.Input = { move = 0.0, jump = PlatformerBody.Jump.Off, down = false }

    def at(x: Float64, y: Float64): PlatformerBody.Body = PlatformerBody.init({ x = x, y = y })

    /// 1 フレーム（1/60 秒）進める。
    def tick(solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool, input: PlatformerBody.Input, b: PlatformerBody.Body): PlatformerBody.Body =
        PlatformerBody.step(settings(), solid, oneWay, ts(), input, 1.0 / 60.0, b)

    /// f を n 回かける。
    def times(n: Int32, f: PlatformerBody.Body -> PlatformerBody.Body, b: PlatformerBody.Body): PlatformerBody.Body =
        List.foldLeft((acc, _) -> f(acc), b, List.range(0, n))

    /// 床の上に降りて止まった体（足元 160）。
    def standing(): PlatformerBody.Body = times(60, b -> tick(floor(), nothing(), idle(), b), at(80.0, 100.0))

    /// 立った所からジャンプを押し続けた（after が Off なら 1 フレーム目で離した）時の、40 フレームの一番高い足元（y の小さい方）。
    def apexY(solid: Grid.Cell -> Bool, after: PlatformerBody.Jump): Float64 =
        let press = { jump = PlatformerBody.Jump.Pressed | idle() };
        let hold = { jump = after | idle() };
        let first = tick(solid, nothing(), press, standing());
        List.foldLeft((acc, _) -> (tick(solid, nothing(), hold, fst(acc)), Float64.min(snd(acc), fst(acc)#pos#y)), (first, first#pos#y), List.range(0, 40)) |> snd

    @Test
    def testFallsAndStopsOnTheFloor(): Unit \ Assert =
        Assert.assertEq(expected = (160.0, true), (standing()#pos#y, standing()#onGround))

    @Test
    def testRunSpeedIsReachedAndHeld(): Unit \ Assert =
        let running = times(30, b -> tick(floor(), nothing(), { move = 1.0 | idle() }, b), standing());
        Assert.assertEq(expected = settings()#runSpeed, running#vel#x)

    @Test
    def testWallStopsTheBody(): Unit \ Assert =
        let walled = c -> c#y >= 10 or c#x >= 10;
        let pushed = times(90, b -> tick(walled, nothing(), { move = 1.0 | idle() }, b), standing());
        Assert.assertEq(expected = (160.0 - settings()#size#x / 2.0, 0.0), (pushed#pos#x, pushed#vel#x))

    @Test
    def testFacingFollowsTheMove(): Unit \ Assert =
        Assert.assertEq(expected = -1.0, tick(floor(), nothing(), { move = -1.0 | idle() }, standing())#facing)

    @Test
    def testHeldJumpGoesHigherThanARelease(): Unit \ Assert =
        Assert.assertEq(expected = true, 160.0 - apexY(floor(), PlatformerBody.Jump.Held) > 3.0 * (160.0 - apexY(floor(), PlatformerBody.Jump.Off)))

    @Test
    def testHeldJumpClearsFiftyPixels(): Unit \ Assert =
        Assert.assertEq(expected = true, 160.0 - apexY(floor(), PlatformerBody.Jump.Held) > 50.0)

    @Test
    def testCeilingStopsTheHead(): Unit \ Assert =
        let ceiling = c -> c#y >= 10 or c#y == 7;
        Assert.assertEq(expected = 128.0 + settings()#size#y, apexY(ceiling, PlatformerBody.Jump.Held))

    @Test
    def testCoyoteTimeAllowsAJumpJustAfterTheEdge(): Unit \ Assert =
        let off = times(3, b -> tick(nothing(), nothing(), idle(), b), standing());
        Assert.assertEq(expected = true, tick(nothing(), nothing(), { jump = PlatformerBody.Jump.Pressed | idle() }, off)#vel#y < 0.0)

    @Test
    def testCoyoteTimeRunsOut(): Unit \ Assert =
        let off = times(12, b -> tick(nothing(), nothing(), idle(), b), standing());
        Assert.assertEq(expected = true, tick(nothing(), nothing(), { jump = PlatformerBody.Jump.Pressed | idle() }, off)#vel#y > 0.0)

    @Test
    def testJumpPressedJustBeforeLandingStillJumps(): Unit \ Assert =
        let falling = { vel = { x = 0.0, y = 300.0 } | at(80.0, 150.0) };
        let early = tick(floor(), nothing(), { jump = PlatformerBody.Jump.Pressed | idle() }, falling);
        let later = times(8, b -> tick(floor(), nothing(), { jump = PlatformerBody.Jump.Held | idle() }, b), early);
        Assert.assertEq(expected = true, later#pos#y < 150.0)

    @Test
    def testWithoutThePressTheBodyJustLands(): Unit \ Assert =
        let falling = { vel = { x = 0.0, y = 300.0 } | at(80.0, 150.0) };
        let later = times(9, b -> tick(floor(), nothing(), { jump = PlatformerBody.Jump.Held | idle() }, b), falling);
        Assert.assertEq(expected = 160.0, later#pos#y)

    @Test
    def testOneWayPlatformLetsTheBodyUpAndCarriesItDown(): Unit \ Assert =
        let jumped = tick(floor(), platform(), { jump = PlatformerBody.Jump.Pressed | idle() }, standing());
        let landed = times(120, b -> tick(floor(), platform(), { jump = PlatformerBody.Jump.Held | idle() }, b), jumped);
        Assert.assertEq(expected = 128.0, landed#pos#y)

    @Test
    def testOneWayPlatformHoldsABodyThatFellFromAbove(): Unit \ Assert =
        let onTop = times(60, b -> tick(floor(), platform(), idle(), b), at(80.0, 100.0));
        Assert.assertEq(expected = (128.0, true), (onTop#pos#y, onTop#onGround))

    @Test
    def testDownDropsThroughAOneWayPlatform(): Unit \ Assert =
        let onTop = times(60, b -> tick(floor(), platform(), idle(), b), at(80.0, 100.0));
        let dropped = times(60, b -> tick(floor(), platform(), { down = true | idle() }, b), onTop);
        Assert.assertEq(expected = 160.0, dropped#pos#y)

    @Test
    def testALongStepDoesNotFallThroughTheFloor(): Unit \ Assert =
        Assert.assertEq(expected = 160.0, PlatformerBody.step(settings(), floor(), nothing(), ts(), idle(), 0.5, at(80.0, 100.0))#pos#y)
}
