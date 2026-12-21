mod TestWeather3d {
    @Test
    def testWindChangeKeepsTravel(): Unit \ Assert =
        let a = Weather3d.advance(2.0, { wind = { x = 5.0, y = 0.0 } | Weather3d.defaults() });
        let b = Weather3d.advance(1.0, { wind = { x = 0.0, y = -3.0 } | a });
        Assert.assertEq(expected = (10.0, -3.0), (b#travel#x, b#travel#y))

    @Test
    def testDaylightUsesIncomingLightAndTurnsOffAtNight(): Unit \ Assert =
        let noon = Weather3d.lightOf(Weather3d.withDaylight(0.5, 0.0, Weather3d.defaults()));
        let night = Weather3d.lightOf(Weather3d.withDaylight(0.0, 0.0, Weather3d.defaults()));
        Assert.assertEq(expected = (1.0, true, 0.0), (noon#intensity, noon#direction#y < -0.99, night#intensity))

    @Test
    def testNoWindLeavesPlantsStill(): Unit \ Assert =
        let w = { wind = { x = 0.0, y = 0.0 } | Weather3d.defaults() };
        let v = Weather3d.windOf(w, Scene3d.WindWeight.Height(1.0));
        Assert.assertEq(expected = (0.0, 0.0), (v#frequency, v#strength))

    @Test
    def testFieldFrameLayout(): Unit \ Assert =
        let w = Weather3d.advance(2.0, Weather3d.defaults());
        let s = { style = Weather3d.Style.Pixel, quality = Weather3d.Quality.Fast,
                  contact = Some({ center = { x = 2.0, y = 3.0 }, radius = 0.5, strength = 1.0 }) | Weather3d.settings() };
        Assert.assertEq(expected = Vector#{1.0,5.0,1.0,1.0, 3.0,0.5,6.0,1.0, 0.36,0.12,0.925,1.0,
            0.5,0.45,20.0,0.0, 2.0,3.0,0.5,1.0, 1.0,0.5,1.52,0.012}, Weather3d.inputsOf(w, s))

    @Test
    def testStormKeepsWaterResolutionAndCurrent(): Unit \ Assert =
        let w = { wind = { x = 10.0, y = 0.0 }, power = 0.0 | Weather3d.defaults() };
        let s = { style = Weather3d.Style.Anime, quality = Weather3d.Quality.Fast | Weather3d.settings() };
        let base = Water3d.profile();
        let p = Weather3d.waterFor(w, s, base);
        Assert.assertEq(expected = (1.5, 0.0, true, true, true),
            (p#ripples, p#glints, p#speed == base#speed, p#quality == base#quality, p#style == Water3d.Style.Toon))

    @Test
    def testColdLavaEmitsNoLight(): Unit \ Assert =
        let s = { heat = 0.0 | Weather3d.settings() };
        let lamp = Weather3d.heatLight(Weather3d.defaults(), s, Vec3.zero(), 3.0);
        Assert.assertEq(expected = 0.0, lamp#intensity)

    @Test
    def testEmberRespondsToWindGroundAndHumidity(): Unit \ Assert =
        let w = { humidity = 1.0 | Weather3d.defaults() };
        let e = { position = Vec3.v3(0.0, 2.0, 0.0), velocity = Vec3.zero(), life = 1.0 };
        let next = (dt, height) -> Weather3d.advanceEmber(dt, height, w, Weather3d.settings(), e);
        let blown = match next(0.5, 0.0) {
            case Some(p) => p#position#x > 0.0 and p#life == 0.25
            case None => false
        };
        Assert.assertTrue(blown and Option.isEmpty(next(0.0, 2.0)) and Option.isEmpty(next(1.0, 0.0)))

    @Test
    def testGridUpdatePreservesTextureKey(): Unit \ Assert =
        let w = Weather3d.defaults();
        let original = match Texture3d.fromArgb(1, 1, Vector#{-1}) {
            case Ok(t) => t
            case Err(e) => bug!(e)
        };
        let tex = Texture3d.withComputeGrid({hz = 120, step = "step", resolve = "resolve", a = 1.0, b = 1.0, c = 1.0}, original);
        let ok = match Weather3d.withWeather(w, Weather3d.settings(), tex) {
            case Ok(t) => Texture3d.name(t) == Texture3d.name(tex) and Vector.length(Texture3d.gridInputsOf(t)) == 24
            case Err(_) => false
        };
        Assert.assertTrue(ok)
}
