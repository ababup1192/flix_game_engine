// PostStack の高さの霧（HeightFog）を具体値で固定する: 使わない時の計画・Pass の並びと奥行きの絵の大きさ・
// CPU で描いた霧の濃さ（下向きほど濃い・遠いほど濃い・式の値・上限）・灯りのにじみ・むら・post.json。
// 場面は目の高さ 2・+z を水平に見るカメラ（far 100）。場面の色の絵と奥行きの絵は一様な絵を ShaderEval に渡す。
mod TestPostStackFog {

    use ShaderEval.TexImage

    def size(): Vec2.Vec2 = { x = 320.0, y = 180.0 }

    def camera(): Camera3d.Camera3d = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    def sceneWith(lights: List[Scene3d.PointLight]): Render.PlacedItem =
        Render.scene3d(Vec2.zero(), { pointLights = lights | Scene3d.scene(camera(), size()) })

    def neutral(): PostStack.Stack = PostStack.preset(PostStack.Preset.Neutral)

    def white(): Color = Color.rgb(1.0, 1.0, 1.0)

    def fog(): PostStack.HeightFog =
        { color = white(), density = 0.05, baseHeight = 0.0, heightFalloff = 0.3, startDistance = 0.0, maxOpacity = 1.0, noise = None, lightGlow = 0.0, sunScatter = 0.0, skyAffect = 1.0 }

    def built(world: List[Render.PlacedItem], s: PostStack.Stack): { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] } =
        PostStack.build({ size = size(), clear = Color.rgb(0.0, 0.0, 0.0), world = world }, s)

    def passNames(s: PostStack.Stack): List[String] = built(sceneWith(Nil) :: Nil, s)#plan#passes |> List.map(p -> p#name)

    def at(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    /// 計画と画面の面を字にした物。
    def planText(b: { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] }): String =
        let itemText = (i: Render.PlacedItem) -> match i#item {
            case Render.Item.Shader(sh) => "${ShaderJson.toJson(sh#spec)} ${sh#params} ${sh#t}"
            case _                      => "${i#at#x},${i#at#y}"
        };
        let passes = b#plan#passes |> List.map(p -> {
            let d = Render.targetDescriptorOf(b#plan, p#name);
            "${p#name} ${d#format} ${d#scale} ${d#samples} ${List.length(p#items)}"
        });
        "${passes} ${itemText(b#present)}"

    // ── 計画 ──

    @Test
    def testNoneFogKeepsThePlan(): Unit \ Assert =
        let s = PostStack.preset(PostStack.Preset.DuskOutdoor);
        Assert.assertEq(expected = planText(built(sceneWith(Nil) :: Nil, s)), planText(built(sceneWith(Nil) :: Nil, s |> PostStack.withHeightFog(None))))

    @Test
    def testZeroDensityDrawsNoFogPass(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: Nil, passNames(neutral() |> PostStack.withHeightFog(Some({ density = 0.0 | fog() }))))

    @Test
    def testFogAddsDepthAndFogPasses(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: "ps_depth" :: "ps_fog" :: Nil, passNames(neutral() |> PostStack.withHeightFog(Some(fog()))))

    @Test
    def testFogDrawsTheDepthAtWindowPixels(): Unit \ Assert =
        let b = built(sceneWith(Nil) :: Nil, neutral() |> PostStack.withHeightFog(Some(fog())));
        Assert.assertEq(expected = 1.0, Render.targetDescriptorOf(b#plan, "ps_depth")#scale)

    @Test
    def testFogBeforeDistortion(): Unit \ Assert =
        let d = { strength = { x = 2.0, y = 1.0 }, noiseSize = 24.0, speed = { x = 0.0, y = -20.0 }, mask = PostStack.DistortionMask.Full };
        Assert.assertEq(expected = "ps_scene" :: "ps_depth" :: "ps_fog" :: "ps_distort" :: Nil,
                        passNames(neutral() |> PostStack.withHeightFog(Some(fog())) |> PostStack.withDistortion(Some(d))))

    @Test
    def testDepthBandWithFogDrawsItsOwnFogDepth(): Unit \ Assert =
        let band = PostStack.DepthOfField.DepthBand({ focusDistance = 10.0, range = 4.0, band = 0.25, soft = 0.5, blur = 0.004 });
        let b = built(sceneWith(Nil) :: Nil, neutral() |> PostStack.withHeightFog(Some(fog())) |> PostStack.withDepthOfField(Some(band)));
        Assert.assertEq(expected = (true, 0.5, 1.0),
                        (List.exists(p -> p#name == "ps_fogdepth", b#plan#passes),
                         Render.targetDescriptorOf(b#plan, "ps_depth")#scale, Render.targetDescriptorOf(b#plan, "ps_fogdepth")#scale))

    @Test
    def testFogWithoutSceneIsReported(): Unit \ Assert =
        Assert.assertEq(expected = PostStack.Issue.NoScene3d :: Nil, built(Nil, neutral() |> PostStack.withHeightFog(Some(fog())))#issues)

    @Test
    def testMovingTheCameraKeepsTheSameSpec(): Unit \ Assert =
        let specAt = (eye: Vec3.Vec3) -> {
            let item = Render.scene3d(Vec2.zero(), Scene3d.scene({ eye = eye | camera() }, size()));
            fogItem(item :: Nil, neutral() |> PostStack.withHeightFog(Some(fog())))
                |> Option.flatMap(i -> match i#item {
                    case Render.Item.Shader(sh) => Some("${ShaderJson.toJson(sh#spec)}")
                    case _                      => None
                })
        };
        Assert.assertEq(expected = specAt(Vec3.v3(0.0, 2.0, 10.0)), specAt(Vec3.v3(3.0, 5.0, -4.0)))

    /// 画角と far を替えた時の霧の面（spec の字・Param）。
    def fogWithLens(fovY: Float64, far: Float64): Option[(String, Map[String, Float64])] =
        let item = Render.scene3d(Vec2.zero(), Scene3d.scene({ fovY = fovY, far = far | camera() }, size()));
        fogItem(item :: Nil, neutral() |> PostStack.withHeightFog(Some(fog())))
            |> Option.flatMap(i -> match i#item {
                case Render.Item.Shader(sh) => Some(("${ShaderJson.toJson(sh#spec)}", sh#params))
                case _                      => None
            })

    @Test
    def testChangingTheLensKeepsTheSameSpec(): Unit \ Assert =
        Assert.assertEq(expected = fogWithLens(0.8, 100.0) |> Option.map(fst), fogWithLens(0.5, 60.0) |> Option.map(fst))

    @Test
    def testChangingTheLensMovesTheFogRange(): Unit \ Assert =
        let rangeAt = (fovY, far) -> fogWithLens(fovY, far) |> Option.flatMap(p -> Map.get("ps_fogRange", snd(p)));
        Assert.assertNeq(unexpected = rangeAt(0.8, 100.0), rangeAt(0.8, 60.0))

    // ── CPU で描いた霧 ──

    def fogItem(world: List[Render.PlacedItem], s: PostStack.Stack): Option[Render.PlacedItem] =
        built(world, s)#plan#passes |> List.find(p -> p#name == "ps_fog") |> Option.flatMap(p -> List.head(p#items))

    def flat(r: Float64, g: Float64, b: Float64): TexImage =
        TexImage.Rgba16Float(ShaderEval.hdrTextureOf(4, 4, List.toVector(List.flatMap(_ -> r :: g :: b :: 1.0 :: Nil, List.range(0, 16)))))

    /// 霧の面を (u, v) で評価した r（場面は黒・霧は白なので、霧の濃さを sRGB の曲線で縮めた値）。distance = 面までの距離。
    def fogAt(world: List[Render.PlacedItem], s: PostStack.Stack, distance: Float64, u: Float64, v: Float64): Float64 =
        match fogItem(world, s) |> Option.map(i -> i#item) {
            case Some(Render.Item.Shader(sh)) =>
                let d = distance / camera()#far;
                let compiled = ShaderEval.compile(ShaderDoc.bindParams(sh#params, sh#spec),
                    Map#{ PostStack.sceneName() => flat(0.0, 0.0, 0.0), PostStack.depthName() => flat(d, d, d), "probe-test" => flat(1.0, 0.0, 0.0) });
                let (r, _, _, _) = ShaderEval.evalCompiled(compiled, u, v, sh#t);
                r
            case _ => -1.0
        }

    def fogged(h: PostStack.HeightFog): PostStack.Stack = neutral() |> PostStack.withHeightFog(Some(h))

    def decode(c: Float64): Float64 = if (c <= 0.04045) c / 12.92 else Float64.pow(base = (c + 0.055) / 1.055, 2.4)

    /// 光が direction へ進む太陽のある場面。
    def sunScene(direction: Vec3.Vec3): Render.PlacedItem =
        Render.scene3d(Vec2.zero(), { directionalLight = Some(Scene3d.directionalLight(direction)) | Scene3d.scene(camera(), size()) })

    def greyFog(): PostStack.HeightFog = { color = Color.rgb(0.3, 0.3, 0.3) | fog() }

    @Test
    def testSunScatterBrightensTheFogTowardTheSun(): Unit \ Assert =
        let world = sunScene(Vec3.v3(0.0, 0.0, -1.0)) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged({ sunScatter = 1.0 | greyFog() }), 30.0, 0.5, 0.5) > fogAt(world, fogged(greyFog()), 30.0, 0.5, 0.5) + 0.05)

    @Test
    def testSunScatterLeavesTheFogAwayFromTheSun(): Unit \ Assert =
        let world = sunScene(Vec3.v3(0.0, 0.0, 1.0)) :: Nil;
        Assert.assertEq(expected = fogAt(world, fogged(greyFog()), 30.0, 0.5, 0.5), fogAt(world, fogged({ sunScatter = 1.0 | greyFog() }), 30.0, 0.5, 0.5))

    @Test
    def testSunShaftsUseVisibleSky(): Unit \ Assert =
        let world = sunScene(Vec3.v3(0.0, 0.0, -1.0)) :: Nil;
        let base = fogged({ sunScatter = 0.05 | greyFog() });
        let rays = PostStack.withSunShafts(true, base);
        let read = (s, d) -> fogAt(world, s, d, 0.5, 0.5);
        Assert.assertTrue(read(rays, camera()#far) > read(base, camera()#far));
        Assert.assertEq(expected = read(base, 30.0), read(rays, 30.0));
        Assert.assertEq(expected = read(base, camera()#far), read(PostStack.withSunShafts(false, rays), camera()#far))

    @Test
    def testSunScatterWithoutSunLeavesTheFog(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        Assert.assertEq(expected = fogAt(world, fogged(greyFog()), 30.0, 0.5, 0.5), fogAt(world, fogged({ sunScatter = 1.0 | greyFog() }), 30.0, 0.5, 0.5))

    @Test
    def testZeroSkyAffectLeavesTheSkyClear(): Unit \ Assert =
        Assert.assertEq(expected = 0.0, fogAt(sceneWith(Nil) :: Nil, fogged({ skyAffect = 0.0 | fog() }), camera()#far, 0.5, 0.5))

    @Test
    def testZeroSkyAffectKeepsTheFogOnTheGround(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        Assert.assertEq(expected = fogAt(world, fogged(fog()), 30.0, 0.5, 0.9), fogAt(world, fogged({ skyAffect = 0.0 | fog() }), 30.0, 0.5, 0.9))

    @Test
    def testHalfSkyAffectHalvesTheSkyFog(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        let full = decode(fogAt(world, fogged(fog()), camera()#far, 0.5, 0.5));
        let half = decode(fogAt(world, fogged({ skyAffect = 0.5 | fog() }), camera()#far, 0.5, 0.5));
        Assert.assertEq(expected = Float64.round(full * 500.0), Float64.round(half * 1000.0))

    @Test
    def testDocReadsSunScatterAndSkyAffect(): Unit \ Assert =
        let read = PostStack.parse("{\"preset\": \"Neutral\", \"heightFog\": {\"sunScatter\": 0.4, \"skyAffect\": 0.25}}") |> Result.toOption
            |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#heightFog) |> Option.map(h -> (h#sunScatter, h#skyAffect));
        Assert.assertEq(expected = Some((0.4, 0.25)), read)

    @Test
    def testLookingDownIsFoggierThanLookingUp(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged(fog()), 30.0, 0.5, 0.9) > fogAt(world, fogged(fog()), 30.0, 0.5, 0.1) + 0.05)

    @Test
    def testFartherIsFoggier(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged(fog()), 60.0, 0.5, 0.5) > fogAt(world, fogged(fog()), 10.0, 0.5, 0.5) + 0.05)

    // 水平な目の線では高さが変わらないので、霧は 1 − e^(−濃さ(目の高さ) × 距離)。
    @Test
    def testLevelRayMatchesTheFormula(): Unit \ Assert =
        let h = fog();
        let tau = h#density * Float64.exp(0.0 - h#heightFalloff * (2.0 - h#baseHeight)) * 40.0;
        let want = 1.0 - Float64.exp(0.0 - tau);
        let got = decode(fogAt(sceneWith(Nil) :: Nil, fogged(h), 40.0, 0.5, 0.5));
        Assert.assertEq(expected = true, Float64.abs(got - want) < 0.01)

    /// 目の線を細かく刻んで積んだ霧（1 − e^(−∫濃さ)）。dirY = 目の線の y の向き（長さ 1）。
    def integratedFog(h: PostStack.HeightFog, dirY: Float64, distance: Float64): Float64 =
        let n = 4000;
        let start = h#startDistance;
        let dt = Float64.max(0.0, distance - start) / Int32.toFloat64(n);
        let tau = List.range(0, n) |> List.foldLeft((acc, i) -> {
            let y = 2.0 + dirY * (start + (Int32.toFloat64(i) + 0.5) * dt);
            acc + h#density * Float64.exp(0.0 - h#heightFalloff * (y - h#baseHeight)) * dt
        }, 0.0);
        1.0 - Float64.exp(0.0 - tau)

    /// 画面の (0.5, v) を通る目の線の y の向き（camera の fovY 0.8・水平に見る）。
    def dirYAt(v: Float64): Float64 =
        let tanHalf = Num.sin(0.4) / Num.cos(0.4);
        let up = (1.0 - 2.0 * v) * tanHalf;
        up / Float64.pow(base = 1.0 + up * up, 0.5)

    // 下を向いた目の線（積み始めを先へずらした物も）で、細かく刻んで積んだ値と 0.02 以内。
    @Test
    def testTiltedRayMatchesTheIntegral(): Unit \ Assert =
        let h = { heightFalloff = 0.5, startDistance = 10.0 | fog() };
        let world = sceneWith(Nil) :: Nil;
        let gap = (v: Float64, d: Float64) -> Float64.abs(decode(fogAt(world, fogged(h), d, 0.5, v)) - integratedFog(h, dirYAt(v), d));
        Assert.assertEq(expected = true, gap(0.95, 40.0) < 0.02 and gap(0.8, 90.0) < 0.02 and gap(0.2, 60.0) < 0.02)

    @Test
    def testOutsideTheSceneRectHasNoFog(): Unit \ Assert =
        let small = Render.scene3d({ x = 80.0, y = 45.0 }, Scene3d.scene(camera(), { x = 160.0, y = 90.0 }));
        Assert.assertEq(expected = (true, true), (fogAt(small :: Nil, fogged(fog()), 90.0, 0.05, 0.05) < 0.001,
                                                  fogAt(small :: Nil, fogged(fog()), 90.0, 0.5, 0.6) > 0.05))

    @Test
    def testStartDistanceKeepsTheNearClear(): Unit \ Assert =
        Assert.assertEq(expected = true, fogAt(sceneWith(Nil) :: Nil, fogged({ startDistance = 20.0 | fog() }), 15.0, 0.5, 0.5) < 0.001)

    @Test
    def testMaxOpacityCapsTheFog(): Unit \ Assert =
        let got = decode(fogAt(sceneWith(Nil) :: Nil, fogged({ density = 50.0, maxOpacity = 0.6 | fog() }), 90.0, 0.5, 0.9));
        Assert.assertEq(expected = true, got <= 0.6 + 0.002 and got >= 0.6 - 0.02)

    @Test
    def testFogColorIsMixedInLinear(): Unit \ Assert =
        let gray = { color = Color.rgb(0.5, 0.5, 0.5), density = 50.0 | fog() };
        Assert.assertEq(expected = true, Float64.abs(fogAt(sceneWith(Nil) :: Nil, fogged(gray), 90.0, 0.5, 0.5) - 0.5) < 0.01)

    // ── 灯りのにじみ ──

    def lamp(): Scene3d.PointLight = { position = Vec3.v3(0.0, 2.0, 30.0), color = Color.rgb(1.0, 0.8, 0.5), intensity = 2.0, range = 6.0 }

    def glowFog(): PostStack.HeightFog = { color = Color.rgb(0.0, 0.0, 0.0), lightGlow = 1.0 | fog() }

    @Test
    def testLampGlowsInTheFog(): Unit \ Assert =
        let world = sceneWith(lamp() :: Nil) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged(glowFog()), 90.0, 0.5, 0.5) > fogAt(world, fogged(glowFog()), 90.0, 0.05, 0.1) + 0.05)

    @Test
    def testWallInFrontOfTheLampHidesTheGlow(): Unit \ Assert =
        let world = sceneWith(lamp() :: Nil) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged(glowFog()), 5.0, 0.5, 0.5) < 0.01)

    @Test
    def testNoGlowWithoutLightGlow(): Unit \ Assert =
        let world = sceneWith(lamp() :: Nil) :: Nil;
        Assert.assertEq(expected = true, fogAt(world, fogged({ lightGlow = 0.0 | glowFog() }), 90.0, 0.5, 0.5) < 0.001)

    // ── むら ──

    def patchy(): PostStack.HeightFog = { noise = Some({ size = 6.0, amount = 0.8, speed = { x = 1.0, y = 0.5 } }) | fog() }

    @Test
    def testNoiseMakesTheFogUneven(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        let values = List.range(0, 8) |> List.map(i -> fogAt(world, fogged(patchy()), 30.0, 0.1 + Int32.toFloat64(i) * 0.1, 0.8));
        let hi = List.maximum(values) |> Option.getWithDefault(0.0);
        let lo = List.minimum(values) |> Option.getWithDefault(0.0);
        Assert.assertEq(expected = true, hi - lo > 0.02)

    @Test
    def testNoiseFlowsWithTime(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        let a = fogAt(world, fogged(patchy()) |> PostStack.withTime(at(0.0)), 30.0, 0.4, 0.8);
        let b = fogAt(world, fogged(patchy()) |> PostStack.withTime(at(2.0)), 30.0, 0.4, 0.8);
        Assert.assertEq(expected = true, Float64.abs(a - b) > 0.001)

    // ── post.json ──

    def parsed(text: String): Result[String, PostStack.Stack] = PostStack.parse(text) |> Result.mapErr(e -> "${e}")

    @Test
    def testDocReadsTheHeightFog(): Unit \ Assert =
        let h = parsed("{\"heightFog\": {\"density\": 0.1, \"color\": [0.2, 0.3, 0.4], \"lightGlow\": 0.5, \"noise\": {\"size\": 12}}}")
            |> Result.toOption |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#heightFog)
            |> Option.map(x -> (x#density, x#color#g, x#lightGlow, x#heightFalloff, x#noise |> Option.map(n -> (n#size, n#amount))));
        Assert.assertEq(expected = Some((0.1, 0.3, 0.5, 0.2, Some((12.0, 0.4)))), h)

    @Test
    def testDocNullRemovesTheHeightFog(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), parsed("{\"heightFog\": null}") |> Result.toOption |> Option.map(x -> Option.isEmpty(PostStack.fieldsOf(x)#heightFog)))

    /// 体積の外や寸法ゼロでは光を加えない。テクスチャは赤一色。
    @Test
    def testLightGridBounds(): Unit \ Assert =
        let world = sceneWith(Nil) :: Nil;
        let sample = (x, rows) -> {
            let grid = {texture="probe-test", cells={x=4,y=rows,z=5}, min=Vec3.v3(x,0.0,9.0),
                        max=Vec3.v3(x+6.0,4.0,50.0), strength=0.02, distance=20.0};
            let stack = fogged(glowFog()) |> PostStack.withLightGrid(Some(grid));
            fogAt(world, stack, 20.0, 0.5, 0.5)
        };
        Assert.assertEq(expected=(true,true,true),(sample(-3.0,3)>0.1,sample(7.0,3)<0.001,sample(-3.0,0)<0.001))

    @Test
    def testScatterOnlySplitsLargeLightGrid(): Unit \ Assert =
        let grid = {texture="probe-test",cells={x=4,y=3,z=5},min=Vec3.v3(-3.0,0.0,9.0),
                    max=Vec3.v3(3.0,4.0,50.0),strength=0.02,distance=20.0};
        let scales = (sz, volume) -> {
            let s = fogged(glowFog()) |> PostStack.withLightGrid(volume);
            let world = Render.scene3d(Vec2.zero(), Scene3d.scene(camera(),sz)) :: Nil;
            let plan = PostStack.build({size=sz,clear=Color.rgb(0.0,0.0,0.0),world=world},s)#plan;
            plan#passes |> List.filter(p -> p#name == "ps_fog" or p#name == "ps_fog_scatter")
                |> List.map(p -> (p#name,Render.targetDescriptorOf(plan,p#name)#scale))
        };
        let full = Vec2.v2(1920.0,1080.0);
        let one = ("ps_fog",1.0) :: Nil;
        Assert.assertEq(expected=(one,one,("ps_fog_scatter",0.5) :: one),
            (scales(size(),Some(grid)),scales(full,None),scales(full,Some(grid))))
}
