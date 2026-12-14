mod TestPluginDaylight {
    use Plugin.Daylight
    use fge::{Camera3d, Color, Scene3d, Texture3d, Vec3}

    @Test
    def testChangingTimePreservesShadowsAndAlignsSun(): Unit \ Assert =
        let light = {shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(Vec3.v3(0.0, -1.0, 0.0))};
        let scene = {directionalLight = Some(light), time = 2.0 |
            Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0})};
        let valid = t -> {
            let next = Daylight.lighting(Daylight.preset(t))(scene);
            match (next#directionalLight, Option.flatMap(s -> Scene3d.skyFieldsOf(s)#sun, next#sky)) {
                case (Some(l), Some(s)) => l#direction#x == s#direction#x and l#direction#y == s#direction#y and l#direction#z == s#direction#z and Option.nonEmpty(l#shadow) and next#time == scene#time
                case _ => false
            }
        };
        Assert.assertTrue(valid(Daylight.Time.Dawn) and valid(Daylight.Time.Day))

    @Test
    def testAuthoredBackgroundWins(): Unit \ Assert =
        let black = Color.rgb8(0, 0, 0);
        let base = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0), {x = 320.0, y = 180.0});
        let light = Daylight.lighting({ambient = black | Daylight.preset(Daylight.Time.Day)});
        let solid = light({environment = {background = Some(black), toonSteps = 3 | base#environment} | base});
        let sky = Scene3d.gradientSky(black, black, black)
            |> Scene3d.withSkySun(Scene3d.skySun(Vec3.v3(0.0, -1.0, 0.0)));
        let authored = light({sky = Some(sky) | base});
        let panorama = match Texture3d.fromArgb(2, 1, Vector#{-1, -1}) {
            case Ok(t) => Scene3d.environmentMap(t) |> Scene3d.withEnvironmentAsBackground(true)
            case Err(_) => bug!("invalid test panorama")
        };
        let indoor = light({environmentMap = Some(panorama) | base});
        Assert.assertTrue(Option.isEmpty(solid#sky) and Option.map(c -> c#r, solid#environment#background) == Some(0.0) and
            solid#environment#ambient#r == 0.0 and solid#environment#toonSteps == 3 and
            Option.isEmpty(indoor#sky) and Option.nonEmpty(indoor#environmentMap) and
            Option.map(s -> Scene3d.skyFieldsOf(s)#zenith#r, authored#sky) == Some(0.0) and
            Option.map(l -> l#direction#y, authored#directionalLight) == Some(-1.0))
}
