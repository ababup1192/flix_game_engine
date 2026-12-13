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

    def reuse(prev: Option[PostStack.Internal.Passes.Skel], s: PostStack.Stack, world: List[Render.PlacedItem]): PostStack.Internal.Passes.Reused =
        PostStack.Internal.Passes.buildReusing(prev, Display.desktop(size()), inputOf(world), s)

    def fresh(s: PostStack.Stack, world: List[Render.PlacedItem]): { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] } =
        PostStack.build(inputOf(world), PostStack.resolveQuality(Display.SizeClass.Large, s))

    def textOfReused(r: PostStack.Internal.Passes.Reused): String = planText({ plan = r#plan, present = r#present, issues = r#issues })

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

    @Test
    def testCameraAndFocusReuseShadersWithFreshUniforms(): Unit \ Assert =
        let world = worldOf(100.0);
        let s = base();
        let t = PostStack.temporal();
        let next = {historyWeight=0.61 | t};
        let explicit = {frame=PostStack.TemporalFrame.External({previous=Some(camera(100.0)), frame=1, pixels=size()}) | next};
        let first = reuse(None, PostStack.withTemporal(t, s), world);
        let moved = reuse(Some(first#skeleton), s |> PostStack.withTemporal(next)
            |> PostStack.withDepthOfField(Some(physical(4.0, 2.8))), world);
        let reference = s |> PostStack.withDepthOfField(Some(physical(4.0, 2.8))) |> PostStack.withTemporal(explicit);
        Assert.assertEq(expected = (true, true), (PostStack.Internal.Passes.isSameBare(first#skeleton, moved#skeleton),
            textOfReused(moved) == planText(fresh(reference, world))))

    @Test
    def testChangingTemporalPassesInvalidatesHistoryLayout(): Unit \ Assert =
        let world = worldOf(100.0);
        let s = base();
        let t = PostStack.temporal();
        let first = reuse(None, PostStack.withTemporal(t, s), world);
        let matches = temporal -> {
            let changed = PostStack.withTemporal(temporal, s);
            let next = reuse(Some(first#skeleton), changed, world);
            not PostStack.Internal.Passes.isSameBare(first#skeleton, next#skeleton) and
                textOfReused(next) == planText(fresh(changed, world))
        };
        Assert.assertTrue(matches({shutter=0.4 | t}) and matches({historyWeight=0.0 | t}) and
            matches({shutter=0.4,historyWeight=0.0 | t}))

    @Test
    def testParamsOnlyChangesKeepTheSkeleton(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, stackWith(s, 0.0, 0.6, 0.3, 8.0, 2.8, 0.0), w);
        let r2 = reuse(Some(r1#skeleton), stackWith(s, 0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w);
        Assert.assertEq(expected = true, PostStack.Internal.Passes.isSameBare(r1#skeleton, r2#skeleton))

    @Test
    def testReusedSkeletonGivesTheSameAnswerAsBuildingEveryFrame(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, stackWith(s, 0.0, 0.6, 0.3, 8.0, 2.8, 0.0), w);
        let r2 = reuse(Some(r1#skeleton), stackWith(s, 0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w);
        let r3 = reuse(Some(r2#skeleton), stackWith(s, -1.0, 0.1, 0.0, 12.0, 5.6, 9.5), w);
        Assert.assertEq(expected = (planText(fresh(stackWith(base(), 0.5, 1.2, 0.5, 4.0, 1.4, 3.0), w)), planText(fresh(stackWith(base(), -1.0, 0.1, 0.0, 12.0, 5.6, 9.5), w))),
                        (textOfReused(r2), textOfReused(r3)))

    @Test
    def testFirstFrameGivesTheSameAnswerAsBuildingWithoutAControl(): Unit \ Assert =
        let w = worldOf(100.0);
        Assert.assertEq(expected = planText(fresh(base(), w)), textOfReused(reuse(None, base(), w)))

    /// Const に書き込まれる欄を 1 欄ずつ替えた Stack（新しい値）。
    def constChanges(): List[(String, PostStack.Stack)] =
        ("lift", base() |> PostStack.withColorGrade(Some({ lift = Color.rgb(0.9, 1.0, 1.0) | grade() })))
            :: ("gamma", base() |> PostStack.withColorGrade(Some({ gamma = Color.rgb(1.0, 1.1, 1.0) | grade() })))
            :: ("gain", base() |> PostStack.withColorGrade(Some({ gain = Color.rgb(1.0, 1.0, 0.8) | grade() })))
            :: ("vignette inner", base() |> PostStack.withVignette(Some({ inner = 0.2 | vignette() })))
            :: ("vignette outer", base() |> PostStack.withVignette(Some({ outer = 0.9 | vignette() })))
            :: ("bloom threshold", base() |> PostStack.withBloom(Some({ threshold = 0.8 | bloom() })))
            :: ("temperature", base() |> PostStack.withColorGrade(Some({ temperature = 5.0 | grade() })))
            :: ("contrast", base() |> PostStack.withColorGrade(Some({ contrast = 15.0 | grade() })))
            :: ("quality", base() |> PostStack.withQuality(PostStack.Quality.Low))
            :: ("distortion off", base() |> PostStack.withDistortion(Some({ strength = Vec2.zero() | haze() })))
            :: ("saturationAfter", base() |> PostStack.withViewTransform(PostStack.ViewTransform.AcesNarkowicz({whitePoint = 4.0, saturationAfter = 0.0})))
            :: ("whitePoint", base() |> PostStack.withViewTransform(aces(6.0)))
            :: ("noiseSize", base() |> PostStack.withDistortion(Some({ noiseSize = 40.0 | haze() })))
            :: ("mask", base() |> PostStack.withDistortion(Some({ mask = PostStack.DistortionMask.BottomBand({ top = 0.5, soft = 0.3 }) | haze() })))
            :: Nil

    @Test
    def testEachConstFieldRebuildsTheSkeletonAndChangesTheAnswer(): Unit \ Assert =
        let w = worldOf(100.0);
        let r0 = reuse(None, base(), w);
        let stale = constChanges() |> List.filter(c -> {
            let r = reuse(Some(r0#skeleton), snd(c), w);
            PostStack.Internal.Passes.isSameBare(r0#skeleton, r#skeleton) or textOfReused(r) == textOfReused(r0) or textOfReused(r) != planText(fresh(snd(c), w))
        }) |> List.map(fst);
        Assert.assertEq(expected = Nil, stale)

    @Test
    def testCameraFarReusesTheSkeletonWithFreshDepthRange(): Unit \ Assert =
        let s = base();
        let r1 = reuse(None, s, worldOf(100.0));
        let r2 = reuse(Some(r1#skeleton), s, worldOf(50.0));
        Assert.assertEq(expected = (true, planText(fresh(base(), worldOf(50.0)))), (PostStack.Internal.Passes.isSameBare(r1#skeleton, r2#skeleton), textOfReused(r2)))

    @Test
    def testApertureClosingTheBlurRebuildsTheSkeleton(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base();
        let r1 = reuse(None, s, w);
        let r2 = reuse(Some(r1#skeleton), s |> PostStack.withDepthOfField(Some(physical(8.0, 0.0))), w);
        Assert.assertEq(expected = (false, planText(fresh(base() |> PostStack.withDepthOfField(Some(physical(8.0, 0.0))), w))),
                        (PostStack.Internal.Passes.isSameBare(r1#skeleton, r2#skeleton), textOfReused(r2)))

    @Test
    def testReadingTheSameDocAgainReusesTheSkeleton(): Unit \ Assert =
        let text = "{\"preset\": \"DuskOutdoor\"}";
        let w = worldOf(100.0);
        match (PostStack.parse(text), PostStack.parse(text)) {
            case (Ok(a), Ok(b)) =>
                let r1 = reuse(None, a, w);
                let same = reuse(Some(r1#skeleton), a, w);
                let reread = reuse(Some(r1#skeleton), b, w);
                Assert.assertEq(expected = (true, true, textOfReused(r1)),
                                (PostStack.Internal.Passes.isSameBare(r1#skeleton, same#skeleton), PostStack.Internal.Passes.isSameBare(r1#skeleton, reread#skeleton), textOfReused(reread)))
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
        let r1 = reuse(None, s, w);
        let r2 = PostStack.Internal.Passes.buildReusing(Some(r1#skeleton), { sizeClass = Display.SizeClass.Small | Display.desktop(size()) }, inputOf(w), s);
        Assert.assertEq(expected = false, PostStack.Internal.Passes.isSameBare(r1#skeleton, r2#skeleton))

    // ── App.withPostStackParams ──

    def plainApp(): App.App[Int32, {}] =
        App.game({ init = 0, update = (_, w) -> w, view = (_, _) -> Nil, reloads = Nil })
            |> App.withPostStack(w -> stackWith(base(), Int32.toFloat64(w), 0.6, 0.3, 8.0, 2.8, Int32.toFloat64(w)))

    def frameText(f: { plan = Render.PassPlan, items = List[Render.PlacedItem] | r }): String = planText({ plan = f#plan, present = List.head(f#items) |> Option.getWithDefault({ at = Vec2.zero(), item = RawDraw.box({ x = 1.0, y = 1.0 }, Color.rgb(0.0, 0.0, 0.0), 0) }), issues = Nil })

    @Test
    def testAppPathReusesTheSkeletonFromTheNextFrame(): Unit \ Assert =
        let ctx = App.pickCtx(size());
        let f1 = App.Internal.Paint.buildFrameReusing(plainApp(), size(), ctx, 1, (_, _) -> worldOf(100.0), None);
        let f2 = App.Internal.Paint.buildFrameReusing(plainApp(), size(), ctx, 2, (_, _) -> worldOf(100.0), f1#skeleton);
        let same = match (f1#skeleton, f2#skeleton) {
            case (Some(a), Some(b)) => PostStack.Internal.Passes.isSameBare(a, b)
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

    def historyWeight(r: PostStack.Internal.Passes.Reused): Option[Float64] =
        shaderParamsOfPass(r#plan, "ps_scene") |> Option.flatMap(Map.get("tr_weight"))

    @Test
    def testAutomaticHistoryResetsOnGapOrResize(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = base() |> PostStack.withTemporal(PostStack.temporal());
        let first = reuse(None, s, w);
        let prev = Some(first#skeleton);
        let next = reuse(prev, s, w);
        let resized = PostStack.Internal.Passes.buildReusing(prev, { scaleFactor = 2.0 | Display.desktop(size()) }, inputOf(w), s);
        let skipped = reuse(prev, s, Nil);
        let after = reuse(Some(skipped#skeleton), s, w);
        Assert.assertEq(expected = (Some(0.0), Some(PostStack.temporal()#historyWeight), Some(0.0), Some(0.0)),
            (historyWeight(first), historyWeight(next), historyWeight(resized), historyWeight(after)))

    @Test
    def testIndexedHistoryFollowsCameraCutsAndSkippedFrames(): Unit \ Assert =
        let w = worldOf(100.0);
        let atFrame = i -> base() |> PostStack.withTemporal({ frame = PostStack.TemporalFrame.Index(i) | PostStack.temporal() });
        let prev = Some(reuse(None, atFrame(13), w)#skeleton);
        let weights = List.map(i -> historyWeight(reuse(prev, atFrame(i), w)), 14 :: 0 :: 16 :: 13 :: Nil);
        Assert.assertEq(expected = Some(PostStack.temporal()#historyWeight) :: Some(0.0) :: Some(0.0) :: Some(0.0) :: Nil, weights)

    @Test
    def testNonzeroTemperatureAndSaturationOnlyChangeUniforms(): Unit \ Assert =
        let w = worldOf(100.0);
        let first = base() |> PostStack.withColorGrade(Some({ temperature = 12.0 | grade() }));
        let second = base() |> PostStack.withColorGrade(Some({ temperature = -4.0, saturation = 0.25 | grade() }));
        let old = reuse(None, first, w);
        let next = reuse(Some(old#skeleton), second, w);
        Assert.assertEq(expected = (true, true), (PostStack.Internal.Passes.isSameBare(old#skeleton, next#skeleton),
            textOfReused(next) == planText(fresh(second, w))))

    @Test
    def testRebuiltCustomPassChecksTextureNames(): Unit \ Assert =
        let make = name -> {
            let spec = { out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.0, b = 0.0 }),
                alpha = ShaderDoc.Field.Tex({ name = name, chan = ShaderDoc.TexChan.R }) }) | customPassSpec("mask") };
            let pass: PostStack.CustomPass = { name = "mask", at = PostStack.CustomAt.BeforeBloom, spec = spec, reads = Nil, scale = 1.0 };
            base() |> PostStack.withCustom(pass :: Nil)
        };
        let w = worldOf(100.0);
        let first = reuse(None, make("a"), w);
        let second = reuse(Some(first#skeleton), make("a"), w);
        let changed = reuse(Some(second#skeleton), make("b"), w);
        Assert.assertEq(expected = (true, false, true),
            (PostStack.Internal.Passes.isSameBare(first#skeleton, second#skeleton),
             PostStack.Internal.Passes.isSameBare(second#skeleton, changed#skeleton),
             textOfReused(changed) == planText(fresh(make("b"), w))))

    @Test
    def testCustomFloatParamsKeepSkeletonAndAttachToBeforeAndAfterPasses(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r1 = reuse(None, s |> PostStack.withCustomParams(Map#{ "blurAmount" => 0.02 }), w);
        let r2 = reuse(Some(r1#skeleton), s |> PostStack.withCustomParams(Map#{ "blurAmount" => 0.08 }), w);
        Assert.assertEq(
            expected = (true, Nil, Some(Map#{ "blurAmount" => 0.08 }), Some(Map#{ "blurAmount" => 0.08 })),
            (PostStack.Internal.Passes.isSameBare(r1#skeleton, r2#skeleton), r2#issues,
             shaderParamsOfPass(r2#plan, "my_before"), shaderParamsOfPass(r2#plan, "my_after")))

    @Test
    def testCustomFloatParamsRejectReservedPsPrefix(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r = reuse(None, s |> PostStack.withCustomParams(Map#{ "ps_hack" => 1.0 }) |> PostStack.withCustomParams(Map#{ "blurAmount" => 0.05 }), w);
        Assert.assertEq(
            expected = (PostStack.Issue.ReservedParamName("ps_hack") :: Nil, Some(Map#{ "blurAmount" => 0.05 })),
            (r#issues, shaderParamsOfPass(r#plan, "my_after")))

    @Test
    def testCustomFloatParamsRejectInvalidName(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let r = reuse(None, s |> PostStack.withCustomParams(Map#{ "bad-name" => 2.0 }), w);
        Assert.assertEq(
            expected = (PostStack.Issue.InvalidParamName("bad-name") :: Nil, Some(Map.empty())),
            (r#issues, shaderParamsOfPass(r#plan, "my_after")))

    @Test
    def testCustomParamsMergeMultipleKeys(): Unit \ Assert =
        let w = worldOf(100.0);
        let s = customPassesStack();
        let p = s |> PostStack.withCustomParams(Map#{ "blurAmount" => 0.04, "extra" => 1.5 });
        let r = reuse(None, p, w);
        Assert.assertEq(expected = Some(Map#{ "blurAmount" => 0.04, "extra" => 1.5 }), shaderParamsOfPass(r#plan, "my_after"))
}
