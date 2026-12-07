mod TestSound {
    use fge::{App, GameEngine, Resources}

    def pressed(key: GameEngine.Key): App.Frame =
        { justPressed = Set#{key}, down = Set#{key}, dt = 0.016 | App.emptyFrame() }

    def started(): World.World = World.begin(TestRules.res(), World.initial())

    @Test
    def testBeginRingsOk(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Se.Ok :: Nil, Sound.cuesOf({ before = World.initial(), after = started() }))

    @Test
    def testAskQuitRingsBlip(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Se.Blip :: Nil, Sound.cuesOf({ before = started(), after = World.askQuit(started()) }))

    @Test
    def testNoChangeRingsNothing(): Unit \ Assert =
        Assert.assertEq(expected = Nil, Sound.cuesOf({ before = started(), after = started() }))

    @Test
    def testFieldPlaysFromTheStart(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Bgm.Field :: Nil, Sound.bgmOf(World.initial()))

    @Test
    def testGameAppWiresTheCues(): Unit \ Assert =
        let loaded = TestRules.res();
        let steps = App.trace(Game.app(loaded), pressed(GameEngine.Key.Enter) :: Nil, Resources.of(loaded, World.initial()));
        Assert.assertEq(expected = Some((Sound.seName(Sound.Se.Ok) :: Nil, Sound.bgmName(Sound.Bgm.Field) :: Nil)),
            List.head(steps) |> Option.map(step -> (step#sounds, Sound.bedNamesOf(step#sustained))))
}
