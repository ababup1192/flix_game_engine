// PostStack の骨組みの使い回し: Param で渡る欄は骨組みを作り直さず、Const に書き込まれる欄・場面から決まる形が替われば作り直す。
// どの場合も答えは、毎コマ組み直す道（PostStack.build）と同じ。
mod TestPostStackReuse {

    def size(): Vec2.Vec2 = { x = 320.0, y = 180.0 }

    def camera(far: Float64): Camera3d.Camera3d =
        { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = far, lensShift = Vec2.zero(), roll = 0.0 }

    def worldOf(far: Float64): List[Render.PlacedItem] = Render.scene3d(Vec2.zero(), Scene3d.scene(camera(far), size())) :: Nil

    def inputOf(world: List[Render.PlacedItem]): PostStack.BuildInput = { size = size(), clear = Color.rgb(0.0, 0.0, 0.0), world = world }

    def bloom(): PostStack.Bloom = { threshold = 1.0, smoothness = 0.5, size = 0.04, strength = 0.6, source = PostStack.BloomSource.Luminance }

    def vignette(): PostStack.Vignette = PostStack.vignette()

    def grade(): PostStack.ColorGrade = PostStack.colorGrade()

    def haze(): PostStack.Distortion = { strength = { x = 3.0, y = 2.0 }, noiseSize = 24.0, speed = { x = 0.0, y = -20.0 }, mask = PostStack.DistortionMask.Full }

    def physical(focus: Float64, fStop: Float64): PostStack.DepthOfField = PostStack.DepthOfField.Physical({ focusDistance = focus, fStop = fStop })

    def aces(white: Float64): PostStack.ViewTransform = PostStack.ViewTransform.AcesNarkowicz({ whitePoint = white, saturationAfter = 0.1 })

    def base(): PostStack.Stack =
        PostStack.preset(PostStack.Preset.Neutral)
            |> PostStack.withViewTransform(aces(4.0))
            |> PostStack.withBloom(Some(bloom()))
            |> PostStack.withVignette(Some(vignette()))
            |> PostStack.withColorGrade(Some(grade()))
            |> PostStack.withDepthOfField(Some(physical(8.0, 2.8)))
            |> PostStack.withDistortion(Some(haze()))
            |> PostStack.withFxaa(true)

    def at(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    def reuse(prev: Option[PostStack.Skeleton], s: PostStack.Stack, p: PostStack.PostParams, world: List[Render.PlacedItem]): PostStack.Reused =
        PostStack.buildReusing(prev, Display.SizeClass.Large, inputOf(world), s, p)

    def fresh(s: PostStack.Stack, world: List[Render.PlacedItem]): { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] } =
        PostStack.build(inputOf(world), PostStack.resolveQuality(Display.SizeClass.Large, s))

    def textOfReused(r: PostStack.Reused): String = planText({ plan = r#plan, present = r#present, issues = r#issues })

    def planText(b: { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] }): String =
        let itemText = (i: Render.PlacedItem) -> match i#item {
            case Render.Item.Shader(sh) => "${ShaderJson.toJson(sh#spec)} ${sh#params} ${sh#t}"
            case _                      => "${i#at#x},${i#at#y}"
        };
        let passes = b#plan#passes |> List.map(p -> {
            let d = Render.targetDescriptorOf(b#plan, p#name);
            "${p#name} ${d#format} ${d#scale} ${d#samples} ${List.map(itemText, p#items)}"
        });
        "${passes} ${itemText(b#present)}"

    /// params と同じ値を Stack の with* で書いた物（毎コマ作り直す道の入力）。
    def stackWith(s: PostStack.Stack, exposure: Float64, bloomStrength: Float64, vignetteStrength: Float64, focus: Float64, fStop: Float64, t: Float64): PostStack.Stack =
        s |> PostStack.withExposure(exposure)
          |> PostStack.withBloom(Some({ strength = bloomStrength | bloom() }))
          |> PostStack.withVignette(Some({ strength = vignetteStrength | vignette() }))
          |> PostStack.withDepthOfField(Some(physical(focus, fStop)))
          |> PostStack.withTime(at(t))

    def paramsWith(exposure: Float64, bloomStrength: Float64, vignetteStrength: Float64, focus: Float64, fStop: Float64, t: Float64): PostStack.PostParams =
        PostStack.noParams() |> PostStack.withParamsExposure(exposure) |> PostStack.withParamsBloomStrength(bloomStrength)
            |> PostStack.withParamsVignetteStrength(vignetteStrength) |> PostStack.withParamsFocusDistance(focus)
            |> PostStack.withParamsFStop(fStop) |> PostStack.withParamsTime(at(t))

    @Test
    def testGiAndTaaKeepCurrentParamsAcrossMissingScene(): Unit \ Assert =
        let s = base() |> PostStack.withScreenSpaceGi(0.6) |> PostStack.withTaa(0.8, 1.0);
        let runFrame = (prev, world) -> reuse(prev, s, PostStack.noParams(), world);
        let a = runFrame(None, worldOf(100.0));
        let b = runFrame(Some(a#skeleton), Nil);
        let c = runFrame(Some(b#skeleton), worldOf(150.0));
        Assert.assertTrue(textOfReused(c) == textOfReused(runFrame(None, worldOf(150.0))) and
            Option.nonEmpty(shaderParamsOfPass(c#plan, "ps_bounce")) and
            Option.isEmpty(shaderParamsOfPass(b#plan, "ps_bounce")))

    @Test
    def testFogKeepsCurrentRangeWhenTheLensChanges(): Unit \ Assert =
        let s = base() |> PostStack.withHeightFog(Some({ density = 0.05 | PostStack.heightFog() }));
        let a = reuse(None, s, PostStack.noParams(), worldOf(100.0));
        let b = reuse(Some(a#skeleton), s, PostStack.noParams(), worldOf(60.0));
        Assert.assertEq(expected = textOfReused(reuse(None, s, PostStack.noParams(), worldOf(60.0))), textOfReused(b))

    @Test
    def testMovingGradeCrossesNeutralAndRetainsProgram(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = PostStack.withColorGrade(Some(grade()), base());
        let a = PostStack.withParamsColorGrade(Color.rgb(1.0, 1.0, 1.0), 0.0, 1.0, PostStack.noParams());
        let b = PostStack.withParamsColorGrade(Color.rgb(0.8, 0.9, 1.0), 15.0, 0.8, PostStack.noParams());
        let r1 = reuse(None, s, a, w);
        let r2 = reuse(Some(r1#skeleton), s, b, w);
        let r3 = reuse(Some(r2#skeleton), s, a, w);
        let r4 = reuse(Some(r3#skeleton), s, PostStack.noParams(), w);
        Assert.assertTrue(PostStack.isSameSkeleton(r1#skeleton, r2#skeleton) and
            PostStack.isSameSkeleton(r2#skeleton, r3#skeleton) and not PostStack.isSameSkeleton(r3#skeleton, r4#skeleton) and
            textOfReused(r1) != textOfReused(r2) and textOfReused(r1) == textOfReused(r3))

    @Test
    def testParamsOnlyChangesKeepTheSkeleton(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, s, paramsWith(0.0, 0.6, 0.3, 8.0, 2.8, 0.0), w);
        let r2 = reuse(Some(r1#skeleton), s, paramsWith(0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w);
        Assert.assertEq(expected = true, PostStack.isSameSkeleton(r1#skeleton, r2#skeleton))

    @Test
    def testReusedSkeletonGivesTheSameAnswerAsBuildingEveryFrame(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, s, paramsWith(0.0, 0.6, 0.3, 8.0, 2.8, 0.0), w);
        let r2 = reuse(Some(r1#skeleton), s, paramsWith(0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w);
        let r3 = reuse(Some(r2#skeleton), s, paramsWith(-1.0, 0.1, 0.0, 12.0, 5.6, 9.5), w);
        Assert.assertEq(expected = (planText(fresh(stackWith(base(), 0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w)), planText(fresh(stackWith(base(), -1.0, 0.1, 0.0, 12.0, 5.6, 9.5), w))),
                        (textOfReused(r2), textOfReused(r3)))

    @Test
    def testFirstFrameGivesTheSameAnswerAsBuildingWithoutAControl(): Unit \ Assert =
        let w = worldOf(100.0);
        Assert.assertEq(expected = planText(fresh(base(), w)), textOfReused(reuse(None, base(), PostStack.noParams(), w)))

    /// Const に書き込まれる欄を 1 欄ずつ替えた Stack（新しい値）。
    def constChanges(): List[(String, PostStack.Stack)] =
        ("lift", base() |> PostStack.withColorGrade(Some({ lift = Color.rgb(0.9, 1.0, 1.0) | grade() })))
            :: ("gamma", base() |> PostStack.withColorGrade(Some({ gamma = Color.rgb(1.0, 1.1, 1.0) | grade() })))
            :: ("gain", base() |> PostStack.withColorGrade(Some({ gain = Color.rgb(1.0, 1.0, 0.8) | grade() })))
            :: ("vignette inner", base() |> PostStack.withVignette(Some({ inner = 0.2 | vignette() })))
            :: ("vignette outer", base() |> PostStack.withVignette(Some({ outer = 0.9 | vignette() })))
            :: ("whitePoint", base() |> PostStack.withViewTransform(aces(6.0)))
            :: ("noiseSize", base() |> PostStack.withDistortion(Some({ noiseSize = 40.0 | haze() })))
            :: ("mask", base() |> PostStack.withDistortion(Some({ mask = PostStack.DistortionMask.BottomBand({ top = 0.5, soft = 0.3 }) | haze() })))
            :: Nil

    @Test
    def testEachConstFieldRebuildsTheSkeletonAndChangesTheAnswer(): Unit \ Assert =
        let w = worldOf(100.0);
        let r0 = reuse(None, base(), PostStack.noParams(), w);
        let stale = constChanges() |> List.filter(c -> {
            let r = reuse(Some(r0#skeleton), snd(c), PostStack.noParams(), w);
            PostStack.isSameSkeleton(r0#skeleton, r#skeleton) or textOfReused(r) == textOfReused(r0) or textOfReused(r) != planText(fresh(snd(c), w))
        }) |> List.map(fst);
        Assert.assertEq(expected = Nil, stale)

    @Test
    def testTargetsTrackSceneDisappearingAndReturning(): Unit \ Assert =
        let s = base();
        let w = worldOf(100.0);
        let first = reuse(None, s, PostStack.noParams(), w);
        let empty = reuse(Some(first#skeleton), s, PostStack.noParams(), Nil);
        let again = reuse(Some(empty#skeleton), s, PostStack.noParams(), w);
        Assert.assertEq(expected = Map.keysOf(fresh(s, Nil)#plan#targets), Map.keysOf(empty#plan#targets));
        Assert.assertEq(expected = Map.keysOf(first#plan#targets), Map.keysOf(again#plan#targets));
        Assert.assertEq(expected = textOfReused(first), textOfReused(again))

    @Test
    def testSameStackWithAnotherCameraFarRebuildsTheSkeleton(): Unit \ Assert =
        let s = base();
        let r1 = reuse(None, s, PostStack.noParams(), worldOf(100.0));
        let r2 = reuse(Some(r1#skeleton), s, PostStack.noParams(), worldOf(50.0));
        Assert.assertEq(expected = (false, planText(fresh(base(), worldOf(50.0)))), (PostStack.isSameSkeleton(r1#skeleton, r2#skeleton), textOfReused(r2)))

    @Test
    def testApertureClosingTheBlurRebuildsTheSkeleton(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, s, PostStack.noParams(), w);
        let r2 = reuse(Some(r1#skeleton), s, PostStack.noParams() |> PostStack.withParamsFStop(0.0), w);
        Assert.assertEq(expected = (false, planText(fresh(base() |> PostStack.withDepthOfField(Some(physical(8.0, 0.0))), w))),
                        (PostStack.isSameSkeleton(r1#skeleton, r2#skeleton), textOfReused(r2)))

    @Test
    def testReadingTheDocAgainRebuildsTheSkeleton(): Unit \ Assert =
        let text = "{\"preset\": \"DuskOutdoor\"}";
        let w = worldOf(100.0);
        match (PostStack.parse(text), PostStack.parse(text)) {
            case (Ok(a), Ok(b)) =>
                let r1 = reuse(None, a, PostStack.noParams(), w);
                let same = reuse(Some(r1#skeleton), a, PostStack.noParams(), w);
                let reread = reuse(Some(r1#skeleton), b, PostStack.noParams(), w);
                Assert.assertEq(expected = (true, false, textOfReused(r1)),
                                (PostStack.isSameSkeleton(r1#skeleton, same#skeleton), PostStack.isSameSkeleton(r1#skeleton, reread#skeleton), textOfReused(reread)))
            case _ => Assert.assertEq(expected = true, false)
        }

    // bench/scene3d の assets/post/dusk.post.json（`*.post.json` の手本）と同じ字。
    @Test
    def testTheExampleDocMatchesTheDuskPresetWithExposure(): Unit \ Assert =
        let text = "{\"version\": 1, \"title\": \"夕方の屋外\", \"note\": \"メモ\", \"preset\": \"DuskOutdoor\", \"exposure\": -0.3}";
        let expected = PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withExposure(-0.3);
        match PostStack.parse(text) {
            case Ok(s)  => Assert.assertEq(expected = planText(fresh(expected, worldOf(100.0))), planText(fresh(s, worldOf(100.0))))
            case Err(_) => Assert.assertEq(expected = true, false)
        }

    @Test
    def testAnotherSizeClassRebuildsTheSkeleton(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, s, PostStack.noParams(), w);
        let r2 = PostStack.buildReusing(Some(r1#skeleton), Display.SizeClass.Small, inputOf(w), s, PostStack.noParams());
        Assert.assertEq(expected = false, PostStack.isSameSkeleton(r1#skeleton, r2#skeleton))

    // ── App.withPostStackParams ──

    def paramsApp(s: PostStack.Stack): App.App[Int32, {}] =
        App.game({ init = 0, update = (_, w) -> w, view = (_, _) -> Nil, reloads = Nil })
            |> App.withPostStackParams(_ -> s, w -> paramsWith(Int32.toFloat64(w), 0.6, 0.3, 8.0, 2.8, Int32.toFloat64(w)))

    def plainApp(): App.App[Int32, {}] =
        App.game({ init = 0, update = (_, w) -> w, view = (_, _) -> Nil, reloads = Nil })
            |> App.withPostStack(w -> stackWith(base(), Int32.toFloat64(w), 0.6, 0.3, 8.0, 2.8, Int32.toFloat64(w)))

    def frameText(f: { plan = Render.PassPlan, items = List[Render.PlacedItem] | r }): String = planText({ plan = f#plan, present = List.head(f#items) |> Option.getWithDefault({ at = Vec2.zero(), item = RawDraw.box({ x = 1.0, y = 1.0 }, Color.rgb(0.0, 0.0, 0.0), 0) }), issues = Nil })

    @Test
    def testAppPathReusesTheSkeletonFromTheNextFrame(): Unit \ Assert =
        let ctx = App.pickCtx(size());
        let s = base();
        let f1 = App.Internal.Paint.buildFrameReusing(paramsApp(s), size(), ctx, UiHost.freshSession(), 1, (_, _) -> worldOf(100.0), None);
        let f2 = App.Internal.Paint.buildFrameReusing(paramsApp(s), size(), ctx, UiHost.freshSession(), 2, (_, _) -> worldOf(100.0), f1#skeleton);
        let same = match (f1#skeleton, f2#skeleton) {
            case (Some(a), Some(b)) => PostStack.isSameSkeleton(a, b)
            case _                  => false
        };
        Assert.assertEq(expected = (true, frameText(App.buildFrame(plainApp(), size(), ctx, 2, (_, _) -> worldOf(100.0)))),
                        (same, frameText({ plan = f2#plan, items = f2#items })))

    // ── カスタムパスの毎コマ Float パラメータ（withParamsFloat / withParamsFloats） ──

    def customPassSpec(name: String): ShaderDoc.Spec =
        let p = ShaderDoc.Field.Param({ name = "blurAmount" });
        { name = name, cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = p, g = p, b = p }), alpha = ShaderDoc.Field.Const(1.0) }) }

    def customPassesStack(): PostStack.Stack =
        let before: PostStack.CustomPass = { name = "my_before", at = PostStack.CustomAt.BeforeBloom, spec = customPassSpec("my_before"), reads = Nil, scale = 1.0 };
        let after: PostStack.CustomPass = { name = "my_after", at = PostStack.CustomAt.AfterViewTransform, spec = customPassSpec("my_after"), reads = Nil, scale = 0.5 };
        PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withFxaa(true) |> PostStack.withCustom(before :: after :: Nil)

    def shaderParamsOfPass(plan: Render.PassPlan, passName: String): Option[Map[String, Float64]] =
        plan#passes
            |> List.find(p -> p#name == passName)
            |> Option.flatMap(p -> List.head(p#items))
            |> Option.flatMap(i -> match i#item { case Render.Item.Shader(sh) => Some(sh#params) case _ => None })

    @Test
    def testCustomFloatParamsKeepSkeletonAndAttachToBeforeAndAfterPasses(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r1 = reuse(None, s, PostStack.noParams() |> PostStack.withParamsFloat("blurAmount", 0.02), w);
        let r2 = reuse(Some(r1#skeleton), s, PostStack.noParams() |> PostStack.withParamsFloat("blurAmount", 0.08), w);
        Assert.assertEq(
            expected = (true, Nil, Some(Map#{ "blurAmount" => 0.08 }), Some(Map#{ "blurAmount" => 0.08 })),
            (PostStack.isSameSkeleton(r1#skeleton, r2#skeleton), r2#issues,
             shaderParamsOfPass(r2#plan, "my_before"), shaderParamsOfPass(r2#plan, "my_after")))

    @Test
    def testCustomFloatParamsRejectReservedPsPrefix(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r = reuse(None, s, PostStack.noParams() |> PostStack.withParamsFloat("ps_hack", 1.0) |> PostStack.withParamsFloat("blurAmount", 0.05), w);
        Assert.assertEq(
            expected = (PostStack.Issue.ReservedParamName("ps_hack") :: Nil, Some(Map#{ "blurAmount" => 0.05 })),
            (r#issues, shaderParamsOfPass(r#plan, "my_after")))

    @Test
    def testCustomFloatParamsRejectInvalidName(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r = reuse(None, s, PostStack.noParams() |> PostStack.withParamsFloat("bad-name", 2.0), w);
        Assert.assertEq(
            expected = (PostStack.Issue.InvalidParamName("bad-name") :: Nil, Some(Map.empty())),
            (r#issues, shaderParamsOfPass(r#plan, "my_after")))

    @Test
    def testWithParamsFloatsMergesMultipleKeys(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let p = PostStack.noParams() |> PostStack.withParamsFloats(Map#{ "blurAmount" => 0.04, "extra" => 1.5 });
        let r = reuse(None, s, p, w);
        Assert.assertEq(expected = Some(Map#{ "blurAmount" => 0.04, "extra" => 1.5 }), shaderParamsOfPass(r#plan, "my_after"))

    @Test
    def testFogReuseTracksLightCountAndDepth(): Unit \ Assert =
        let s = base() |> PostStack.withHeightFog(Some({lightGlow = 0.5, density = 0.02 | PostStack.heightFog()}));
        let world = (x, far) -> {
            let lamp = Scene3d.pointLight(Vec3.v3(x, 1.0, 0.0), 15.0);
            Render.scene3d(Vec2.zero(), {pointLights = lamp :: Nil | Scene3d.scene(camera(far), size())}) :: Nil
        };
        let next = (r: PostStack.Reused, w) -> reuse(Some(r#skeleton), s, PostStack.noParams(), w);
        let a = reuse(None, s, PostStack.noParams(), worldOf(100.0));
        let b = next(a, world(1.0, 100.0));
        let c = next(b, world(2.0, 100.0));
        let d = next(c, world(2.0, 50.0));
        let check = (r,w) -> textOfReused(r) == planText(fresh(s,w));
        Assert.assertEq(expected = true, check(b,world(1.0,100.0)) and check(c,world(2.0,100.0)) and check(d,world(2.0,50.0)))
}
