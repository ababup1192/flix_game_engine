// ルールだけをテストする（方針どおり）。座標の写経や描画はテストしない。
// 期待値はリテラルでなく Doc の既定値や広場の形（Level）から導く。
mod TestRules {

    use fge::{Num, SortingLayer, Vec3}

    pub def res(): Res.Res = Res.defaults(Nil)

    /// 遊びの途中（表紙を抜けた所）。
    pub def w0(): World.World = World.begin(res(), World.initial())

    def input(forward: Float64): World.Input = { forward = forward, strafe = 0.0, turn = 0.0, look = { x = 0.0, y = 0.0 } }

    /// 0.05 秒ずつ seconds 秒だけ入力を押し続ける（1 コマ 0.05 秒は project.json の maxDeltaTime 以下）。
    pub def hold(i: World.Input, seconds: Float64, w: World.World): World.World = holdWith(res(), i, seconds, w)

    /// hold と同じで、Doc の束（Res）を渡す版。
    def holdWith(r: Res.Res, i: World.Input, seconds: Float64, w: World.World): World.World =
        List.range(0, Float64.tryToInt32(Float64.round(seconds / 0.05)) |> Option.getWithDefault(0))
            |> List.foldLeft((acc, _) -> World.step(r, i, 0.05, acc), w)

    def feet(w: World.World): (Float64, Float64, Float64) =
        World.feetOf(w) |> Option.map(p -> (p#x, p#y, p#z)) |> Option.getWithDefault((0.0, 0.0, 0.0))

    def cm(v: Float64): Int32 = Float64.tryToInt32(Float64.round(v * 100.0)) |> Option.getWithDefault(0)

    @Test
    def testGameStartsAtTheTitle(): Unit \ Assert =
        Assert.assertEq(expected = (true, true), (World.isTitle(World.initial()), Option.isEmpty(World.feetOf(World.initial()))))

    @Test
    def testBeginLeavesTheTitleForPlay(): Unit \ Assert =
        Assert.assertEq(expected = (false, false), (World.isTitle(w0()), Option.isEmpty(World.feetOf(w0()))))

    @Test
    def testTitleDoesNotMoveAnything(): Unit \ Assert =
        Assert.assertEq(expected = true, Option.isEmpty(World.feetOf(hold(input(1.0), 0.5, World.initial()))))

    @Test
    def testHeroWalksTheDocSpeedAlongTheCameraYaw(): Unit \ Assert =
        // 速さは Doc（speed）の値。カメラが +Z を向いている間、前へ押すと 0.5 秒でその距離だけ +Z へ進む（噴水に届かない範囲）。
        let speed = WalkDoc.rec(res()#walk)#speed;
        let (_, _, z0) = feet(w0());
        let (_, _, z1) = feet(hold(input(1.0), 0.5, w0()));
        Assert.assertEq(expected = cm(speed * 0.5), cm(z1 - z0))

    @Test
    def testHeroWalksTheFixtureSpeed(): Unit \ Assert =
        // テストが値を自分で置く（1.0）。出荷した JSON を調整しても落ちない。
        let fixture = { walk = WalkDoc.Doc.Doc({ speed = 1.0 | WalkDoc.rec(WalkDoc.defaults()) }) | res() };
        let (_, _, z0) = feet(w0());
        let (_, _, z1) = feet(holdWith(fixture, input(1.0), 0.5, w0()));
        Assert.assertEq(expected = cm(0.5), cm(z1 - z0))

    @Test
    def testBeginFacesTheDocStartYaw(): Unit \ Assert =
        // テストが値を自分で置く（90 度）。表紙を抜けた時のカメラの向きが Doc の yawStartDeg になる。
        let fixture = { walk = WalkDoc.Doc.Doc({ yawStartDeg = 90.0 | WalkDoc.rec(WalkDoc.defaults()) }) | res() };
        let begun = World.begin(fixture, World.initial());
        Assert.assertEq(expected = cm(Num.pi() / 2.0), cm(World.yawOf(begun)))

    @Test
    def testFountainBlocksTheWalk(): Unit \ Assert =
        // 噴水の縁は段より高いので、押し続けても通り抜けない（足元の z は縁の手前に残る）。
        let rim = Level.fountainSouthEdge();
        let (_, _, z) = feet(hold(input(1.0), 3.0, w0()));
        Assert.assertEq(expected = true, z < rim)

    @Test
    def testSouthStairsLeadUpToThePlatform(): Unit \ Assert =
        // 3 段（0.2 m ずつ）は体の段差（stepHeight）以下なので、段の下から北へ歩くと台の高さまで上がる。
        let w = hold(input(1.0), 1.5, World.placeAt(res(), Vec3.v3(0.0, 0.0, -7.0), 0.0, World.initial()));
        let (_, y, _) = feet(w);
        Assert.assertEq(expected = cm(Level.platformTop()), cm(y))

    @Test
    def testRampLeadsUpToThePlatform(): Unit \ Assert =
        // 東の坂（傾けた箱）を西へ上ると台の高さまで上がる。
        let w = hold(input(1.0), 2.0, World.placeAt(res(), Vec3.v3(8.4, 0.0, 2.5), -1.5707963, World.initial()));
        let (_, y, _) = feet(w);
        Assert.assertEq(expected = cm(Level.platformTop()), cm(y))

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
    def testHeroStaysWhileAskingQuit(): Unit \ Assert =
        // 確認の窓が出ている間は押しても動かない。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = feet(asked), feet(hold(input(1.0), 0.5, asked)))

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
        let after = Controls.tapAt(res(), { x = 1.0, y = 1.0 }, asked);
        Assert.assertEq(expected = (false, false), (World.isAskingQuit(after), World.isQuitting(after)))

    @Test
    def testMouseCaptureFollowsTheSession(): Unit \ Assert =
        // 取り込むと宣言し、確認の窓が出ている間と Esc で放した後は宣言しない。
        let held = World.captureMouse(w0());
        Assert.assertEq(expected = (true, false, false),
            (World.wantsMouseCapture(held), World.wantsMouseCapture(World.askQuit(held)), World.wantsMouseCapture(World.releaseMouse(held))))

    @Test
    def testLayersAreStackedBackToFront(): Unit \ Assert =
        // 層の表が奥から手前へ交ざらずに並ぶ（範囲を書き換えたときの取り違えを止める）。
        Assert.assertEq(expected = true, SortingLayer.isStacked(ZOrder.layers()))
}
