mod TestSound {
    use fge::{App, GameEngine, Resources}

    def pressed(key: GameEngine.Key): App.Frame =
        { justPressed = Set#{key}, down = Set#{key}, dt = 0.016 | App.emptyFrame() }

    @Test
    def testBeginRingsOk(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Se.Ok :: Nil, Sound.cuesOf({ before = World.initial(), after = World.begin(World.initial()) }))

    @Test
    def testAskQuitRingsBlip(): Unit \ Assert =
        let w = World.begin(World.initial());
        Assert.assertEq(expected = Sound.Se.Blip :: Nil, Sound.cuesOf({ before = w, after = World.askQuit(w) }))

    @Test
    def testNoChangeRingsNothing(): Unit \ Assert =
        let w = World.begin(World.initial());
        Assert.assertEq(expected = Nil, Sound.cuesOf({ before = w, after = w }))

    @Test
    def testFieldPlaysFromTheStart(): Unit \ Assert =
        Assert.assertEq(expected = Sound.Bgm.Field :: Nil, Sound.bgmOf(World.initial()))

    @Test
    def testGameAppWiresTheCues(): Unit \ Assert =
        let loaded = Res.defaults();
        let steps = App.trace(Game.app(loaded), pressed(GameEngine.Key.Enter) :: Nil, Resources.of(loaded, World.initial()));
        Assert.assertEq(expected = Some((Sound.seName(Sound.Se.Ok) :: Nil, Sound.bgmName(Sound.Bgm.Field) :: Nil)),
            List.head(steps) |> Option.map(step -> (step#sounds, Sound.bedNamesOf(step#sustained))))
}
