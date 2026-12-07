// 音の決まり（World の値だけで決まる）と、Game.app への配線。
mod TestSound {
    use fge::{App, GameEngine, Resources}

    def pressed(key: GameEngine.Key): App.Frame =
        { justPressed = Set#{key}, down = Set#{key}, dt = 0.016 | App.emptyFrame() }

    def started(): World.World = World.begin(TestRules.res(), World.initial())

    /// 始める（表紙から遊びへ）と Ok が鳴る。
    @Test
    def testBeginRingsOk(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Se.Ok :: Nil, Sound.cuesOf({ before = World.initial(), after = started() }))

    /// 終了の確認の窓を開くと Blip が鳴る。
    @Test
    def testAskQuitRingsBlip(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Se.Blip :: Nil, Sound.cuesOf({ before = started(), after = World.askQuit(started()) }))

    /// 変わらないフレームでは鳴らさない。
    @Test
    def testNoChangeRingsNothing(): Unit \ Assert =
        Assert.assertEq(expected = Nil, Sound.cuesOf({ before = started(), after = started() }))

    /// 曲は表紙から Field が流れ続ける。
    @Test
    def testFieldPlaysFromTheStart(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Bgm.Field :: Nil, Sound.bgmOf(World.initial()))

    /// Game.app の配線: Enter で始めたフレームに se_ok が入り、起動から bgm_field が宣言される。
    @Test
    def testGameAppWiresTheCues(): Unit \ Assert =
        let loaded = TestRules.res();
        let steps = App.trace(Game.app(loaded), pressed(GameEngine.Key.Enter) :: Nil, Resources.of(loaded, World.initial()));
        Assert.assertEq(expected = Some((Sound.seName(Sound.Se.Ok) :: Nil, Sound.bgmName(Sound.Bgm.Field) :: Nil)),
            List.head(steps) |> Option.map(step -> (step#sounds, Sound.bedNamesOf(step#sustained))))
}
