// Camera3d の roll（画面ごとの傾き）: 向き・行列・画面との行き来・視錐台・ビルボードの板の向き。
mod TestCamera3dRoll {

    def tilted(roll: Float64): Camera3d.Camera3d =
        { roll = roll | Camera3d.camera(Vec3.v3(1.0, 1.5, -2.0), 0.3, 0.2, 1.0) }

    def gap(a: Vec3.Vec3, b: Vec3.Vec3): Float64 = Vec3.length(Vec3.sub(a, b))

    /// roll 0 の viewMatrix は、yaw・pitch だけから組んだ行列とビットまで同じ。
    @Test
    def testZeroRollKeepsTheViewMatrix(): Unit \ Assert =
        let c = tilted(0.0);
        let right = Vec3.v3(Num.cos(c#yaw), 0.0, 0.0 - Num.sin(c#yaw));
        let up = Vec3.v3(Num.sin(c#yaw) * Num.sin(c#pitch), Num.cos(c#pitch), Num.cos(c#yaw) * Num.sin(c#pitch));
        let expected = Mat4.mul(Mat4.ofLinearRows(right, up, Vec3.mul(Camera3d.forward(c), -1.0)), Mat4.translate(Vec3.mul(c#eye, -1.0)));
        Assert.assertEq(expected = Mat4.asRows(expected), Mat4.asRows(Camera3d.viewMatrix(c)))

    /// roll π/2 の right は、傾ける前の up と同じ向き（差が 1e-12 より小さい）。
    @Test
    def testQuarterRollTurnsRightIntoTheLevelUp(): Unit \ Assert =
        Assert.assertTrue(gap(Camera3d.right(tilted(Num.pi() / 2.0)), Camera3d.up(tilted(0.0))) < 1.0e-12)

    /// roll π/2 の up は、傾ける前の right の逆向き（差が 1e-12 より小さい）。
    @Test
    def testQuarterRollTurnsUpIntoTheLevelLeft(): Unit \ Assert =
        Assert.assertTrue(gap(Camera3d.up(tilted(Num.pi() / 2.0)), Vec3.mul(Camera3d.right(tilted(0.0)), -1.0)) < 1.0e-12)

    /// roll を変えても forward は変わらない。
    @Test
    def testRollKeepsForward(): Unit \ Assert =
        Assert.assertTrue(gap(Camera3d.forward(tilted(0.7)), Camera3d.forward(tilted(0.0))) < 1.0e-12)

    /// 正の roll は左へ傾く: 傾ける前に画面の真上に写った点が、roll π/2 では画面の右（真ん中の高さ）に写る。
    @Test
    def testPositiveRollMovesTheTopToTheRight(): Unit \ Assert =
        let size = Vec2.v2(200.0, 200.0);
        let level = tilted(0.0);
        let above = Vec3.add(Vec3.add(level#eye, Vec3.mul(Camera3d.forward(level), 5.0)), Vec3.mul(Camera3d.up(level), 1.0));
        Assert.assertEq(expected = Some((true, true)),
            Camera3d.worldToScreen(tilted(Num.pi() / 2.0), size, above) |> Option.map(p -> (p#x > 130.0,Float64.abs(p#y - 100.0) < 1.0e-6)))

    /// 傾けた（roll 0.7・lensShift あり）カメラで、点を画面へ写してからその画素のレイを伸ばすと、レイは元の点を通る（差が 1e-6 より小さい）。
    @Test
    def testWorldToScreenAndScreenPointToRayRoundTripWithRoll(): Unit \ Assert =
        let c = { lensShift = Vec2.v2(0.1, -0.2) | tilted(0.7) };
        let size = Vec2.v2(320.0, 180.0);
        let p = Vec3.v3(2.0, 2.0, 6.0);
        let back = Camera3d.worldToScreen(c, size, p) |> Option.map(Camera3d.screenPointToRay(c, size))
            |> Option.map(r -> gap(p, Ray3d.pointAt(r, Vec3.dot(Vec3.sub(p, Ray3d.origin(r)), Ray3d.direction(r)))));
        Assert.assertTrue(back |> Option.exists(g -> g < 1.0e-6))

    /// 横長（縦横の比 2・縦の画角 90°）のカメラを roll π/2 で傾けると、視錐台も回る:
    /// 横に 1.5 倍離れた点は傾ける前だけ中、縦に 1.5 倍離れた点は傾けた後だけ中。
    @Test
    def testRollTurnsTheFrustum(): Unit \ Assert =
        let level = { near = 1.0 | Camera3d.camera(Vec3.zero(), 0.0, 0.0, Num.pi() / 2.0) };
        let turned = { roll = Num.pi() / 2.0 | level };
        let side = Vec3.v3(15.0, 0.0, 10.0);
        let top = Vec3.v3(0.0, 15.0, 10.0);
        Assert.assertEq(expected = (true, false, false, true),
            (Frustum.containsPoint(Camera3d.frustum(level, 2.0), side), Frustum.containsPoint(Camera3d.frustum(turned, 2.0), side),
             Frustum.containsPoint(Camera3d.frustum(level, 2.0), top), Frustum.containsPoint(Camera3d.frustum(turned, 2.0), top)))

    /// ビルボードは画面と一緒に傾く（板の上の向きは roll したカメラの up で、画面の中では立ったまま）。
    /// 板の上の端の真ん中（position + up × 高さ）は、傾けたカメラでも画面の真上に写る。
    @Test
    def testBillboardTopStaysAboveOnTheTiltedScreen(): Unit \ Assert =
        let size = Vec2.v2(200.0, 200.0);
        let c = tilted(0.9);
        let foot = Vec3.add(c#eye, Vec3.mul(Camera3d.forward(c), 5.0));
        let head = Vec3.add(foot, Vec3.mul(Camera3d.up(c), 1.0));
        Assert.assertEq(expected = Some((true, true)),
            Camera3d.worldToScreen(c, size, head) |> Option.map(p -> (Float64.abs(p#x - 100.0) < 1.0e-6, p#y < 100.0)))

    /// roll があっても、影の板の横の向き（太陽の無い場面の fallback）は水平のまま。
    @Test
    def testShadowBoardRightIgnoresRoll(): Unit \ Assert =
        let scene = Scene3d.scene(tilted(0.9), Vec2.v2(64.0, 64.0));
        Assert.assertEq(expected = 0.0, Scene3d.Backend.billboardShadowRightOfScene(scene)#y)
}
