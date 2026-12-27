// ルールだけをテストする（方針どおり）。座標の写経や描画はテストしない。
// 期待値はリテラルでなく Doc の既定値や広場の形（Level）から導く。
mod TestRules {

    use fge::{App, GameEngine, Num, Resources, SortingLayer, Vec3}

    pub def res(): Res.Res = Res.withLevel(Nil, Level.buildOn(Stage.Ground.Plaza))

    /// 遊びの途中（表紙を抜けた所）。
    pub def w0(): World.World = World.begin(res(), World.initial())

    def input(forward: Float64): World.Input = { jump = false, forward = forward, strafe = 0.0, turn = 0.0, look = { x = 0.0, y = 0.0 } }

    @Test
    def testJumpAndLand(): Unit \ Assert =
        let takeoff = hold({ jump = true | input(0.0) }, 1, w0());
        let landed = hold(input(0.0), 24, takeoff);
        Assert.assertEq(expected = (false, true), (World.isOnFloor(takeoff), World.isOnFloor(landed)))

    /// 0.05 秒のコマを frames 回だけ入力を押し続ける（1 コマ 0.05 秒は project.json の maxDeltaTime 以下）。
    pub def hold(i: World.Input, frames: Int32, w: World.World): World.World = holdWith(res(), i, frames, w)

    /// hold と同じで、Doc の束（Res）を渡す版。
    def holdWith(r: Res.Res, i: World.Input, frames: Int32, w: World.World): World.World =
        List.range(0, frames) |> List.foldLeft((acc, _) -> World.step(r, i, 0.05, acc), w)

    /// センチへ丸めた値（Float64 のまま。Option のまま比べるため）。
    def cm(v: Float64): Float64 = Float64.round(v * 100.0)

    /// 足元の座標（無ければ None）。
    def feet(w: World.World): Option[(Float64, Float64, Float64)] = World.feetOf(w) |> Option.map(p -> (p#x, p#y, p#z))

    /// 足元の高さ（センチ）。足元が無ければ None。
    def feetY(w: World.World): Option[Float64] = World.feetOf(w) |> Option.map(p -> cm(p#y))

    /// 前から後へ足元が奥行き（z）方向へ進んだ距離（センチ）。どちらかに足元が無ければ None。
    def walkedZ(before: World.World, after: World.World): Option[Float64] =
        World.feetOf(before) |> Option.flatMap(a -> World.feetOf(after) |> Option.map(b -> cm(b#z - a#z)))

    @Test
    def testFloorWithoutStartUsesGroundHeight(): Unit \ Assert =
        let r = Res.withLevel(Nil, Level.buildOn(Stage.Ground.Floor(Surface.neutral())));
        Assert.assertEq(expected = Some(0.0), feetY(World.begin(r, World.initial())))

    @Test
    def testFloorWalksThroughPlazaCenter(): Unit \ Assert =
        let level = Level.buildOn(Stage.Ground.Floor(Surface.neutral()));
        let r = Res.withLevel(Nil, level);
        let w = holdWith(r, input(1.0), 40, World.placeAt(r, Vec3.v3(0.0, 0.0, -2.0), 0.0, World.initial()));
        Assert.assertEq(expected = Some(true), World.feetOf(w) |> Option.map(p -> p#z > 1.7 and cm(p#y) == 0.0))

    @Test
    def testGameStartsAtTheTitle(): Unit \ Assert =
        Assert.assertEq(expected = (true, true), (World.isTitle(World.initial()), Option.isEmpty(World.feetOf(World.initial()))))

    @Test
    def testBeginLeavesTheTitleForPlay(): Unit \ Assert =
        Assert.assertEq(expected = (false, false), (World.isTitle(w0()), Option.isEmpty(World.feetOf(w0()))))

    @Test
    def testTitleDoesNotMoveAnything(): Unit \ Assert =
        Assert.assertEq(expected = true, Option.isEmpty(World.feetOf(hold(input(1.0), 10, World.initial()))))

    @Test
    def testHeroWalksTheDocSpeedAlongTheCameraYaw(): Unit \ Assert =
        // 速さは Doc（speed）の値。カメラが +Z を向いている間、前へ押すと 0.5 秒でその距離だけ +Z へ進む（噴水に届かない範囲）。
        let speed = WalkDoc.rec(res()#walk)#speed;
        Assert.assertEq(expected = Some(cm(speed * 0.5)), walkedZ(w0(), hold(input(1.0), 10, w0())))

    @Test
    def testHeroWalksTheFixtureSpeed(): Unit \ Assert =
        // テストが値を自分で置く（1.0）。出荷した JSON を調整しても落ちない。
        let fixture = { walk = WalkDoc.Doc.Doc({ speed = 1.0 | WalkDoc.rec(WalkDoc.defaults()) }) | res() };
        Assert.assertEq(expected = Some(cm(0.5)), walkedZ(w0(), holdWith(fixture, input(1.0), 10, w0())))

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
        Assert.assertEq(expected = Some(true), World.feetOf(hold(input(1.0), 60, w0())) |> Option.map(p -> p#z < rim))

    @Test
    def testSouthStairsLeadUpToThePlatform(): Unit \ Assert =
        // 3 段（0.2 m ずつ）は体の段差（stepHeight）以下なので、段の下から北へ歩くと台の高さまで上がる。
        let w = hold(input(1.0), 30, World.placeAt(res(), Vec3.v3(0.0, 0.0, -7.0), 0.0, World.initial()));
        Assert.assertEq(expected = Some(cm(Level.platformTop())), feetY(w))

    @Test
    def testRampLeadsUpToThePlatform(): Unit \ Assert =
        // 東の坂（傾けた箱）を西へ上ると台の高さまで上がる。
        let w = hold(input(1.0), 40, World.placeAt(res(), Vec3.v3(8.4, 0.0, 2.5), -1.5707963, World.initial()));
        Assert.assertEq(expected = Some(cm(Level.platformTop())), feetY(w))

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
        Assert.assertEq(expected = feet(asked), feet(hold(input(1.0), 10, asked)))

    @Test
    def testStartButtonLeavesTheTitle(): Unit \ Assert =
        Assert.assertEq(expected = "Play", World.screenName(World.press(res(), World.Press.Start, World.initial())))

    @Test
    def testQuitWindowStartsOnBack(): Unit \ Assert =
        // 確認の窓が出た直後の Enter は、終わらずに遊びへ戻る（押し間違いで閉じない）。
        let loaded = res();
        let after = App.trace(Game.app(loaded), enter() :: Nil, Resources.of(loaded, World.askQuit(w0())));
        Assert.assertEq(expected = Some((false, false)),
            List.last(after) |> Option.map(s -> (World.isAskingQuit(s#after#world), World.isQuitting(s#after#world))))

    def enter(): App.Frame =
        let key = Set#{GameEngine.Key.Enter};
        { justPressed = key, down = key, dt = 0.016 | App.emptyFrame() }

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
