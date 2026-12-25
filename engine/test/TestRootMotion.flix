// RootMotion（クリップが体を運ぶ道のり）の約束
mod TestRootMotion {

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 1.0e-9

    def same(a: RootMotion.Delta, b: RootMotion.Delta): Bool = near(a#side, b#side) and near(a#forward, b#forward) and near(a#yaw, b#yaw)

    def delta(side: Float64, forward: Float64, yaw: Float64): RootMotion.Delta = { side = side, forward = forward, yaw = yaw }

    def key(time: Float64, side: Float64, forward: Float64, yaw: Float64): RootMotion.Key = { time = time, side = side, forward = forward, yaw = yaw }

    def orStop(r: Result[String, a]): a = match r {
        case Ok(v)  => v
        case Err(e) => bug!(e)
    }

    /// 右へ曲がりながら進む 1 秒の道
    def curve(): RootMotion.RootMotion =
        orStop(RootMotion.make({ duration = 1.0, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(0.4, 0.1, 0.8, 0.3), key(1.0, 0.9, 1.5, 1.1) } }))

    /// 1 秒で 2 m まっすぐ
    def straight(): RootMotion.RootMotion =
        orStop(RootMotion.make({ duration = 1.0, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(1.0, 0.0, 2.0, 0.0) } }))

    /// 区間を分けて重ねても同じ移動になる（曲がる道・ループをまたいでも）
    @Test
    def testSplittingTheIntervalGivesTheSameMove(): Unit \ Assert =
        let m = curve();
        let whole = RootMotion.between(m, 0.2, 5.7, true);
        let pieces = List.range(0, 55) |> List.foldLeft((d, i) ->
            RootMotion.compose(d, RootMotion.between(m, 0.2 + Int32.toFloat64(i) * 0.1, 0.2 + Int32.toFloat64(i + 1) * 0.1, true)), RootMotion.zero());
        Assert.assertTrue(same(whole, pieces))

    /// ループをまたいだ分は続けて数える・loop が偽なら端で止まる
    @Test
    def testLoopContinuesAndOnceStops(): Unit \ Assert =
        Assert.assertTrue(same(RootMotion.between(straight(), 0.75, 3.25, true), delta(0.0, 5.0, 0.0))
            and same(RootMotion.between(straight(), 0.75, 3.25, false), delta(0.0, 0.5, 0.0))
            and same(RootMotion.between(straight(), -1.0, 0.5, false), delta(0.0, 1.0, 0.0)))

    /// 終わりちょうどまでと、終わりから先
    @Test
    def testBoundaryIsNotCountedTwice(): Unit \ Assert =
        Assert.assertTrue(same(RootMotion.between(curve(), 0.0, 1.0, true), delta(0.9, 1.5, 1.1))
            and same(RootMotion.between(curve(), 1.0, 2.0, true), delta(0.9, 1.5, 1.1))
            and same(RootMotion.between(curve(), 0.0, 2.0, true), RootMotion.compose(delta(0.9, 1.5, 1.1), delta(0.9, 1.5, 1.1))))

    /// 移動は区間の始めの向きから見た物。右へ 90 度向いた後の「道の前」は、体の左になる
    @Test
    def testMoveIsSeenFromTheStartOfTheInterval(): Unit \ Assert =
        let right = Num.pi() / 2.0;
        let m = orStop(RootMotion.make({ duration = 2.0, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(1.0, 0.0, 0.0, right), key(2.0, 0.0, 1.0, right) } }));
        Assert.assertTrue(same(RootMotion.between(m, 1.0, 2.0, false), delta(-1.0, 0.0, 0.0)))

    /// 右を向いた体の前は +X・右は −Z。高さは動かない
    @Test
    def testWorldOffsetTurnsWithTheHeading(): Unit \ Assert =
        let at = (heading, d) -> RootMotion.worldOffset(heading, d);
        let close = (p: Vec3.Vec3, x: Float64, z: Float64) -> near(p#x, x) and p#y == 0.0 and near(p#z, z);
        Assert.assertTrue(close(at(0.0, delta(0.5, 2.0, 0.0)), 0.5, 2.0) and close(at(Num.pi() / 2.0, delta(0.0, 2.0, 0.0)), 2.0, 0.0) and close(at(Num.pi() / 2.0, delta(0.5, 0.0, 0.0)), 0.0, -0.5))

    /// 先に曲がると、後の前進は曲がった先へ出る
    @Test
    def testComposeTurnsTheSecondMove(): Unit \ Assert =
        Assert.assertTrue(same(RootMotion.compose(delta(0.0, 1.0, Num.pi() / 2.0), delta(0.0, 2.0, 0.1)), delta(2.0, 1.0, Num.pi() / 2.0 + 0.1)))

    @Test
    def testBlendAndScaled(): Unit \ Assert =
        Assert.assertTrue(same(RootMotion.blend(RootMotion.zero(), delta(1.0, 2.0, 0.4), 0.25), delta(0.25, 0.5, 0.1))
            and same(RootMotion.blend(delta(1.0, 2.0, 0.4), RootMotion.zero(), 3.0), RootMotion.zero())
            and same(RootMotion.scaled(0.5, delta(1.0, 2.0, 0.4)), delta(0.5, 1.0, 0.4)))

    /// 戻る区間・有限でない時刻は動かない
    @Test
    def testBrokenIntervalsDoNotMove(): Unit \ Assert =
        let at = (a, b) -> RootMotion.between(curve(), a, b, true);
        Assert.assertEq(expected = (true, true, true), (same(at(0.5, 0.2), RootMotion.zero()), same(at(0.5, Float64.nan()), RootMotion.zero()), same(at(0.0, 1.0 / 0.0), RootMotion.zero())))

    /// 止まっている動きはキー 1 個でもよい
    @Test
    def testSingleKeyStandsStill(): Unit \ Assert =
        let m = orStop(RootMotion.make({ duration = 1.2, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0) } }));
        Assert.assertTrue(same(RootMotion.between(m, 0.3, 9.0, true), RootMotion.zero()))

    /// float32 に丸まったクリップの長さより、最後のキーがわずかに長くても受ける
    @Test
    def testAcceptsAFloat32Duration(): Unit \ Assert =
        let made = last -> RootMotion.make({ duration = 0.6333333253860474, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(last, 0.0, 1.0, 0.0) } });
        Assert.assertEq(expected = (true, false), (Result.isOk(made(0.6333333333333333)), Result.isOk(made(0.6353333333333333))))

    /// 丸めた後も、1 ループで進む長さは変わらない
    @Test
    def testFloat32DurationKeepsTheLength(): Unit \ Assert =
        let d = 0.6333333253860474;
        let m = orStop(RootMotion.make({ duration = d, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(0.6333333333333333, 0.0, 1.0, 0.0) } }));
        Assert.assertTrue(same(RootMotion.between(m, 0.25 * d, 1.25 * d, true), delta(0.0, 1.0, 0.0)))

    /// 途中で体の向きを変えると、残りはその向きへ進む
    @Test
    def testTurningTheBodyMidwayRedirectsTheRest(): Unit \ Assert =
        let step = (heading, a, b) -> RootMotion.worldOffset(heading, RootMotion.between(straight(), a, b, false));
        let p = Vec3.add(step(0.0, 0.0, 0.5), step(Num.pi() / 2.0, 0.5, 1.0));
        Assert.assertTrue(near(p#x, 1.0) and near(p#z, 1.0))

    /// 壊れた割合は 0 と読む（NaN が体の向きに残らない）
    @Test
    def testBrokenRatiosAreZero(): Unit \ Assert =
        let d = delta(1.0, 2.0, 0.4);
        Assert.assertTrue(same(RootMotion.blend(d, RootMotion.zero(), Float64.nan()), d) and same(RootMotion.scaled(Float64.nan(), d), delta(0.0, 0.0, 0.4)))

    /// make が断る物
    @Test
    def testMakeRefusesBrokenSpecs(): Unit \ Assert =
        let start = key(0.0, 0.0, 0.0, 0.0);
        let cases = (0.0, Vector#{ start }) :: (Float64.nan(), Vector#{ start }) :: (1.0, Vector#{}) :: (1.0, Vector#{ key(-0.1, 0.0, 0.0, 0.0) }) ::
            (1.0, Vector#{ start, start }) :: (1.0, Vector#{ start, key(0.5, Float64.nan(), 0.0, 0.0) }) :: (1.0, Vector#{ start, key(0.6, 0.0, 0.0, 0.0), key(0.5, 0.0, 0.0, 0.0) }) :: Nil;
        Assert.assertEq(expected = 0, cases |> List.count(match (duration, keys) -> Result.isOk(RootMotion.make({ duration = duration, keys = keys }))))

    /// 歩き（1 秒で 1 m）と走り（0.5 秒で 2 m）を半々で混ぜた速さは、長さの平均 ÷ 時間の平均（1.5 / 0.75 = 2 m/秒）
    @Test
    def testMixedGaitMovesAtTheRightSpeed(): Unit \ Assert =
        let track = duration -> orStop(SyncTrack.make({ duration = duration, cycles = 1, first = "left", markers = ("left", 0.0) :: ("right", 0.5 * duration) :: Nil }));
        let road = (duration, length) -> orStop(RootMotion.make({ duration = duration, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(duration, 0.0, length, 0.0) } }));
        let (slow, fast) = (track(1.0), track(0.5));
        let gait = orStop(SyncTrack.group(slow :: fast :: Nil));
        let moved = (t, m, a, b) -> { let (t0, t1) = SyncTrack.timeSpanAt(t, a, b); RootMotion.between(m, t0, t1, true) };
        let (_, total) = List.range(0, 90) |> List.foldLeft((acc, _) -> {
            let (phase, sum) = acc;
            let next = SyncTrack.advance(gait, 0.5 :: 0.5 :: Nil, 1.0 / 60.0, phase);
            (next, RootMotion.compose(sum, RootMotion.blend(moved(slow, road(1.0, 1.0), phase, next), moved(fast, road(0.5, 2.0), phase, next), 0.5)))
        }, (0.0, RootMotion.zero()));
        Assert.assertTrue(Float64.abs(total#forward / 1.5 - 2.0) < 1.0e-6)

    /// サイクルの数も印の間も違う組を 0.3 対 0.7 で混ぜた速さも、1 サイクルの長さの平均 ÷ 時間の平均
    @Test
    def testMixedSpeedWithUnevenCycles(): Unit \ Assert =
        let slow = orStop(SyncTrack.make({ duration = 3.0, cycles = 2, first = "left", markers = ("right", 0.2) :: ("left", 0.9) :: ("right", 1.8) :: ("left", 2.3) :: Nil }));
        let fast = orStop(SyncTrack.make({ duration = 0.7, cycles = 1, first = "left", markers = ("left", 0.1) :: ("right", 0.42) :: Nil }));
        let road = (duration, length) -> orStop(RootMotion.make({ duration = duration, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(duration, 0.0, length, 0.0) } }));
        let gait = orStop(SyncTrack.group(slow :: fast :: Nil));
        let moved = (t, m, a, b) -> { let (t0, t1) = SyncTrack.timeSpanAt(t, a, b); RootMotion.between(m, t0, t1, true) };
        // 2 サイクル = 0.3 × 3.0 + 0.7 × 1.4 = 1.88 秒で、0.3 × 3.0 + 0.7 × 5.6 = 4.82 m
        let (phase, total) = List.range(0, 188) |> List.foldLeft((acc, _) -> {
            let (at, sum) = acc;
            let next = SyncTrack.advance(gait, 0.3 :: 0.7 :: Nil, 0.01, at);
            (next, RootMotion.compose(sum, RootMotion.blend(moved(slow, road(3.0, 3.0), at, next), moved(fast, road(0.7, 2.8), at, next), 0.7)))
        }, (0.0, RootMotion.zero()));
        Assert.assertTrue(near(phase, 2.0) and near(total#forward, 4.82))

    /// SyncTrack の頭の使い方の通りに姿勢と移動を混ぜると、長さの違うクリップでも、着いている足は床の上で動かない
    @Test
    def testPlantedFootStaysOnTheFloor(): Unit \ Assert =
        let rest = { translation = Vec3.zero(), rotation = Quat.identity(), scale = Vec3.one() };
        let skin = orStop(Skin3d.make({ names = Vector#{ "foot" }, parents = Vector#{ -1 }, rest = Vector#{ rest }, inverseBinds = None, rootTransform = Mat4.identity() }));
        // 足が 1 ループかけて length だけ後ろへ流れるクリップと、同じ長さだけ前へ出る道のり
        let gaitOf = (duration, length) -> {
            let channel = { joint = 0, path = AnimationClip3d.Path.Translation, times = Vector#{ 0.0, duration }, values = Vector#{ 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 - length }, interpolation = AnimationClip3d.Interpolation.Linear };
            (orStop(AnimationClip3d.make("gait", channel :: Nil)),
             orStop(SyncTrack.make({ duration = duration, cycles = 1, first = "left", markers = ("left", 0.0) :: ("right", 0.5 * duration) :: Nil })),
             orStop(RootMotion.make({ duration = duration, keys = Vector#{ key(0.0, 0.0, 0.0, 0.0), key(duration, 0.0, length, 0.0) } })))
        };
        let (walkClip, walk, walkRoot) = gaitOf(1.0, 1.0);
        let (sprintClip, sprint, sprintRoot) = gaitOf(0.5, 2.0);
        let gait = orStop(SyncTrack.group(walk :: sprint :: Nil));
        let k = 0.4;
        let (_, _, slips) = List.range(0, 40) |> List.foldLeft((acc, _) -> {
            let (phase, body, out) = acc;
            let next = SyncTrack.advance(gait, (1.0 - k) :: k :: Nil, 1.0 / 60.0, phase);
            let (w0, w1) = SyncTrack.timeSpanAt(walk, phase, next);
            let (r0, r1) = SyncTrack.timeSpanAt(sprint, phase, next);
            let pose = Pose3d.blend(AnimationClip3d.sample(skin, walkClip, w1, true), AnimationClip3d.sample(skin, sprintClip, r1, true), k);
            let moved = RootMotion.blend(RootMotion.between(walkRoot, w0, w1, true), RootMotion.between(sprintRoot, r0, r1, true), k);
            let at = Vec3.add(body, RootMotion.worldOffset(0.0, moved));
            (next, at, Float64.abs(at#z + Vector.get(0, pose)#translation#z) :: out)
        }, (0.0, Vec3.zero(), Nil));
        Assert.assertEq(expected = 0, slips |> List.count(x -> not (x < 1.0e-9)))
}
