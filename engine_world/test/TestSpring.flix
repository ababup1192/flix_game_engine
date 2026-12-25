// Spring — 動く目標を追うばね
mod TestSpring {

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 1.0e-9

    /// 行き過ぎる・ちょうど・行き過ぎない の 3 つ
    def kinds(): List[Spring.Settings] =
        { stiffness = 330.0, damping = 23.0 } :: Spring.critical(0.1) :: { stiffness = 40.0, damping = 30.0 } :: Nil

    def moving(): Spring.State = { value = 0.3, velocity = -4.0 }

    /// n 回に分けて seconds 秒進める
    def advance(cfg: Spring.Settings, n: Int32, seconds: Float64, target: Float64, s: Spring.State): Spring.State =
        List.range(0, n) |> List.foldLeft((a, _) -> Spring.step(cfg, seconds / Int32.toFloat64(n), target, a), s)

    def same(a: Spring.State, b: Spring.State): Bool = near(a#value, b#value) and near(a#velocity, b#velocity)

    /// 止まった所から halfLife 秒で、残りがちょうど半分
    @Test
    def testCriticalIsHalfwayAtHalfLife(): Unit \ Assert =
        Assert.assertTrue(near(Spring.step(Spring.critical(0.25), 0.25, 8.0, Spring.atRest(4.0))#value, 6.0))

    /// 止まった所から追うと、目標を越えない
    @Test
    def testCriticalNeverOvershoots(): Unit \ Assert =
        let worst = List.range(1, 200) |> List.map(i -> Spring.step(Spring.critical(0.1), Int32.toFloat64(i) * 0.01, 1.0, Spring.atRest(0.0))#value) |> List.foldLeft(Float64.max, 0.0);
        Assert.assertTrue(worst <= 1.0)

    /// 1 回で進めても 1 コマずつ進めても、値も速さも同じ
    @Test
    def testSplittingTimeGivesTheSameResult(): Unit \ Assert =
        Assert.assertEq(expected = 0, kinds() |> List.count(cfg -> not same(advance(cfg, 1, 0.5, 2.0, moving()), advance(cfg, 37, 0.5, 2.0, moving()))))

    /// 返す速さは、値の変わり方と合っている
    @Test
    def testVelocityIsTheSlopeOfTheValue(): Unit \ Assert =
        let h = 1.0e-5;
        Assert.assertEq(expected = 0, kinds() |> List.count(cfg -> {
            let at = t -> Spring.step(cfg, t, 2.0, moving());
            Float64.abs((at(0.1 + h)#value - at(0.1 - h)#value) / (2.0 * h) - at(0.1)#velocity) > 1.0e-5
        }))

    /// 強いばねと 1 秒のコマでも発散せず、目標に着く
    @Test
    def testLongFramesDoNotBlowUp(): Unit \ Assert =
        let strong = { stiffness = 40000.0, damping = 60.0 } :: { stiffness = 40000.0, damping = 4000.0 } :: Nil;
        Assert.assertEq(expected = 0, strong |> List.count(cfg -> Float64.abs(advance(cfg, 5, 5.0, 2.0, moving())#value - 2.0) > 1.0e-6))

    /// 抑えがとても強くても、少しずつ目標へ進む（遅い側の動きが丸めで消えない）
    @Test
    def testHeavyDampingStillMoves(): Unit \ Assert =
        // 残りは e^(−40/1e9 × 1e7) = e^−0.4
        let s = Spring.step({ stiffness = 40.0, damping = 1.0e9 }, 1.0e7, 1.0, Spring.atRest(0.0));
        Assert.assertTrue(Float64.abs(s#value - (1.0 - Float64.exp(-0.4))) < 1.0e-6)

    /// 行き過ぎる・行き過ぎない の境目をまたいでも、答えが急に変わらない
    @Test
    def testNoJumpAcrossTheCriticalPoint(): Unit \ Assert =
        let at = k -> Spring.step({ stiffness = 100.0 * k, damping = 20.0 }, 0.1, 2.0, moving())#value;
        Assert.assertEq(expected = 0, List#{1.0e-6, 1.0e-8, 2.0e-9, 1.0e-10} |> List.count(e -> Float64.abs(at(1.0 + e) - at(1.0)) > 1.0e-5 or Float64.abs(at(1.0 - e) - at(1.0)) > 1.0e-5))

    /// 時間が進まない・目標が数でない時は、元のまま
    @Test
    def testBadInputsKeepTheState(): Unit \ Assert =
        let cfg = Spring.critical(0.1);
        let nan = Num.sqrt(-1.0);
        let inf = 1.0 / 0.0;
        let kept = (dt, target) -> { let s = Spring.step(cfg, dt, target, moving()); s#value == 0.3 and s#velocity == -4.0 };
        Assert.assertTrue(kept(0.0, 2.0) and kept(-1.0, 2.0) and kept(nan, 2.0) and kept(inf, 2.0) and kept(0.1, nan) and kept(0.1, inf))

    /// 引く強さも抑えも無ければ、そのままの速さで進む（負の設定は 0 と読む）
    @Test
    def testNoForceKeepsTheVelocity(): Unit \ Assert =
        let s = Spring.step({ stiffness = -5.0, damping = -1.0 }, 0.5, 9.0, moving());
        Assert.assertTrue(near(s#value, -1.7) and near(s#velocity, -4.0))

    /// 引く強さが 0 なら、抑えで止まるだけ
    @Test
    def testDampingAloneOnlySlowsDown(): Unit \ Assert =
        let s = Spring.step({ stiffness = 0.0, damping = 4.0 }, 60.0, 9.0, moving());
        Assert.assertTrue(near(s#value, -0.7) and near(s#velocity, 0.0))

    /// halfLife が 0 以下でも、数のまま目標へ着く
    @Test
    def testZeroHalfLifeArrivesAtOnce(): Unit \ Assert =
        Assert.assertTrue(near(Spring.step(Spring.critical(0.0), 0.016, 2.0, moving())#value, 2.0) and near(Spring.step(Spring.critical(-3.0), 0.016, 2.0, moving())#value, 2.0))

    /// 抑えの無い 2 Hz は、0.25 秒で反対側・0.5 秒で元へ戻る
    @Test
    def testFrequencyIsCyclesPerSecond(): Unit \ Assert =
        let at = t -> Spring.step(Spring.fromFrequency(2.0, 0.0), t, 0.0, Spring.atRest(1.0))#value;
        Assert.assertTrue(near(at(0.25), -1.0) and near(at(0.5), 1.0))

    /// 境の向こうの角へは近い側から回り、値は折り返さずに続く
    @Test
    def testAngleTakesTheShortWayWithoutWrapping(): Unit \ Assert =
        let s = List.range(0, 120) |> List.foldLeft((a, _) -> Spring.stepAngle(Spring.critical(0.05), 1.0 / 60.0, -3.0, a), Spring.atRest(3.0));
        Assert.assertTrue(Float64.abs(s#value - (Num.tau() - 3.0)) < 1.0e-6)

    /// 2 次元・3 次元は成分ごと。数でない成分だけが止まる
    @Test
    def testVectorsWorkPerComponent(): Unit \ Assert =
        let cfg = Spring.fromFrequency(3.0, 0.4);
        let one = (goal, x) -> Spring.step(cfg, 0.1, goal, Spring.atRest(x));
        let p = Spring.step2(cfg, 0.1, { x = 1.0, y = -2.0 }, Spring.atRest2({ x = 0.5, y = 4.0 }));
        let q = Spring.step3(cfg, 0.1, Vec3.v3(1.0, Num.sqrt(-1.0), -2.0), Spring.atRest3(Vec3.v3(0.5, 7.0, 4.0)));
        Assert.assertTrue(p#value#x == one(1.0, 0.5)#value and p#velocity#y == one(-2.0, 4.0)#velocity
            and q#value#x == one(1.0, 0.5)#value and q#value#y == 7.0 and q#velocity#z == one(-2.0, 4.0)#velocity)
}
