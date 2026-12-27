// KeyRepeat のテスト。押した時の 1 回・待ちの後の繰り返し・押したまま開いた画面・向きの切り替え。

mod TestKeyRepeat {

    def press(key: Int32): { pressed = Option[Int32], held = List[Int32] } =
        { pressed = Some(key), held = key :: Nil }

    def hold(key: Int32): { pressed = Option[Int32], held = List[Int32] } =
        { pressed = None, held = key :: Nil }

    def stepWith(keys: { pressed = Option[Int32], held = List[Int32] }, dt: Float64,
                 s: KeyRepeat.State[Int32]): (KeyRepeat.State[Int32], Option[Int32]) =
        KeyRepeat.step(KeyRepeat.defaults(), keys, dt, s)

    /// 押して frames フレーム押し続けた時に、動かした回数。
    def countAt(hz: Float64, frames: Int32): Int32 =
        let dt = 1.0 / hz;
        let (first, _) = stepWith(press(1), dt, KeyRepeat.empty());
        List.range(0, frames) |> List.foldLeft((acc, _) -> {
            let (state, count) = acc;
            let (next, fired) = stepWith(hold(1), dt, state);
            (next, if (Option.isEmpty(fired)) count else count + 1)
        }, (first, 1)) |> snd

    /// 2 秒押し続けた回数は 60 Hz と 120 Hz で同じ（差 1 まで）。
    @Test
    def testSameCountAcrossFrameRates(): Unit \ Assert =
        Assert.assertTrue(Int32.abs(countAt(60.0, 120) - countAt(120.0, 240)) <= 1)

    /// 押した時に 1 回、0.35 秒たつまでは出ず、届いたフレームで次が出る。
    @Test
    def testWaitsDelayBeforeRepeating(): Unit \ Assert =
        let (s0, onPress) = stepWith(press(1), 0.1, KeyRepeat.empty());
        let (s1, early) = stepWith(hold(1), 0.3, s0);
        let (s2, late) = stepWith(hold(1), 0.1, s1);
        Assert.assertEq(expected = (Some(1), None, Some(1), (false, true)),
            (onPress, early, late, (KeyRepeat.isRepeating(s1), KeyRepeat.isRepeating(s2))))

    /// 重いフレームが 1 回あっても、返すのは 1 回で余りは持ち越さない。
    @Test
    def testHeavyFrameFiresOnce(): Unit \ Assert =
        let (s0, _) = stepWith(press(1), 0.0, KeyRepeat.empty());
        let (s1, heavy) = stepWith(hold(1), 1.0, s0);
        let (_, after) = stepWith(hold(1), 0.01, s1);
        Assert.assertEq(expected = (Some(1), None), (heavy, after))

    /// interval が 0 以下なら、繰り返しに入った後は毎回 1 回。
    @Test
    def testZeroIntervalFiresEveryStep(): Unit \ Assert =
        let cfg = { delay = 0.1, interval = 0.0 };
        let (s0, _) = KeyRepeat.step(cfg, press(1), 0.0, KeyRepeat.empty());
        let (s1, a) = KeyRepeat.step(cfg, hold(1), 0.1, s0);
        let (_, b) = KeyRepeat.step(cfg, hold(1), 0.001, s1);
        Assert.assertEq(expected = (Some(1), Some(1)), (a, b))

    /// 固定刻みで押した入力だけが次のフレームへ届き、もう離れている場合も 1 回は動く。
    @Test
    def testShortPressAlreadyReleasedFiresOnce(): Unit \ Assert =
        let (s0, fired) = stepWith({ pressed = Some(1), held = Nil }, 0.016, KeyRepeat.empty());
        let (_, after) = stepWith({ pressed = None, held = Nil }, 1.0, s0);
        Assert.assertEq(expected = (Some(1), None), (fired, after))

    /// 押したまま画面を開いても（pressed が無ければ）動かない。
    @Test
    def testHeldWithoutPressDoesNotFire(): Unit \ Assert =
        let (s0, a) = stepWith(hold(1), 1.0, KeyRepeat.empty());
        let (_, b) = stepWith(hold(1), 1.0, s0);
        Assert.assertEq(expected = (None, None), (a, b))

    /// 後から押した向きが勝ち、それを離すと前の向きを押していても止まる。
    @Test
    def testLaterPressWinsAndReleaseStops(): Unit \ Assert =
        let (s0, _) = stepWith(press(1), 0.0, KeyRepeat.empty());
        let (s1, _) = stepWith({ pressed = Some(2), held = 1 :: 2 :: Nil }, 0.3, s0);
        let (s2, repeated) = stepWith({ pressed = None, held = 1 :: 2 :: Nil }, 0.4, s1);
        let (_, released) = stepWith(hold(1), 1.0, s2);
        Assert.assertEq(expected = (Some(2), None), (repeated, released))
}
