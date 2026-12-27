// PostStack（後がけの値の束）を具体値で固定する: どの欄でどの Pass が並ぶか・場面の Pass の形式・面に渡す数・
// 奥行きの絵の切り出し・組み方の問題・post.json の上書きの決まり・App.withPostStack の絵と計画。
mod TestPostStack {

    def size(): Vec2.Vec2 = { x = 320.0, y = 180.0 }

    def black(): Color = Color.rgb(0.0, 0.0, 0.0)

    def camera(): Camera3d.Camera3d = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    def sceneItem(): Render.PlacedItem = Render.scene3d(Vec2.zero(), Scene3d.scene(camera(), size()))

    def built(world: List[Render.PlacedItem], s: PostStack.Stack): { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[PostStack.Issue] } =
        PostStack.build({ size = size(), clear = black(), world = world }, s)

    def passNames(s: PostStack.Stack): List[String] =
        built(sceneItem() :: Nil, s)#plan#passes |> List.map(p -> p#name)

    def sceneFormat(s: PostStack.Stack): RenderTarget.Format =
        Render.targetDescriptorOf(built(Nil, s)#plan, PostStack.sceneName())#format

    def specNameOf(item: Render.PlacedItem): String = match item#item {
        case Render.Item.Shader(sh) => sh#spec#name
        case _                      => ""
    }

    def paramOf(name: String, item: Render.PlacedItem): Option[Float64] = match item#item {
        case Render.Item.Shader(sh) => Map.get(name, sh#params)
        case _                      => None
    }

    def neutral(): PostStack.Stack = PostStack.preset(PostStack.Preset.Neutral)

    def bloom(): PostStack.Bloom = { threshold = 1.0, smoothness = 0.5, size = 0.04, strength = 0.6, source = PostStack.BloomSource.Luminance }

    def band(): PostStack.DepthOfField = PostStack.DepthOfField.DepthBand({ focusDistance = 10.0, range = 4.0, band = 0.25, soft = 0.5, blur = 0.004 })

    // ── Pass の並び ──

    @Test
    def testNeutralDrawsOnlyTheScenePass(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: Nil, passNames(neutral()))

    def temporal(weight: Float64, shutter: Float64, previous: Option[Camera3d.Camera3d]): PostStack.Stack =
        PostStack.withTemporal({ frame = 1, previous = previous, pixels = size(), historyWeight = weight,
                                 shutter = shutter, protectNear = 0.0 }, neutral())

    def temporalItems(stack: PostStack.Stack, name: String): List[Render.PlacedItem] =
        built(sceneItem() :: Nil, stack)#plan#passes |> List.filter(pass -> pass#name == name) |> List.flatMap(pass -> pass#items)

    @Test
    def testTemporalOffHasNoDepthCost(): Unit \ Assert =
        Assert.assertEq(expected = passNames(neutral()), passNames(temporal(0.0, 0.0, None)))

    @Test
    def testTemporalSharesDepthAndStoresHistoryBeforeBlur(): Unit \ Assert =
        Assert.assertEq(expected = "ps_depth_far" :: "ps_current" :: "ps_taa" :: "ps_scene" :: Nil,
                        passNames(temporal(0.8, 0.4, Some(camera()))))

    @Test
    def testTemporalCutRejectsOldHistory(): Unit \ Assert =
        Assert.assertEq(expected = Some(0.0) :: Nil, temporalItems(temporal(0.8, 0.4, None), "ps_taa") |> List.map(paramOf("tr_weight")))

    @Test
    def testTemporalCutHasNoMotion(): Unit \ Assert =
        Assert.assertEq(expected = Some(0.0) :: Nil, temporalItems(temporal(0.8, 0.4, None), "ps_scene") |> List.map(paramOf("tr_shutter")))

    def automaticFrame(prev: Option[PostStack.Skeleton], pixels: Vec2.Vec2, cam: Camera3d.Camera3d): PostStack.Reused =
        let item = Render.scene3d(Vec2.zero(),Scene3d.scene(cam,size()));
        PostStack.buildReusingAt(prev, Display.SizeClass.Large, pixels,
            { size = size(), clear = black(), world = item :: Nil }, PostStack.withTaa(0.75, 2.0, neutral()), PostStack.noParams())

    def automaticWeight(frame: PostStack.Reused): List[Option[Float64]] =
        frame#plan#passes |> List.filter(pass -> pass#name == "ps_scene")
            |> List.flatMap(pass -> pass#items) |> List.map(paramOf("tr_weight"))

    @Test
    def testAutomaticTaaKeepsAdjacentFramesOnly(): Unit \ Assert =
        let a = automaticFrame(None, size(), camera());
        let b = automaticFrame(Some(a#skeleton), size(), { yaw = 0.05 | camera() });
        let cut = automaticFrame(Some(b#skeleton), size(), { yaw = 1.5 | camera() });
        let moved = automaticFrame(Some(b#skeleton), size(), { eye = Vec3.zero() | camera() });
        let resized = automaticFrame(Some(b#skeleton), Vec2.v2(777.0, 450.0), camera());
        Assert.assertEq(expected = Some(0.0) :: Some(0.75) :: Some(0.0) :: Some(0.0) :: Some(0.0) :: Nil,
            List.flatMap(automaticWeight, a :: b :: cut :: moved :: resized :: Nil))

    @Test
    def testAutomaticTaaJittersInPhysicalPixels(): Unit \ Assert =
        let pixels = Vec2.v2(1600.0, 900.0);
        let a = automaticFrame(None, pixels, camera());
        let b = automaticFrame(Some(a#skeleton), pixels, camera());
        let shifts = b#plan#passes |> List.flatMap(pass -> pass#items) |> List.filterMap(item -> match item#item {
            case Render.Item.Scene3d(cmd) => Some(cmd#camera#lensShift#x)
            case _ => None
        });
        let dx = 0.125 / pixels#x;
        Assert.assertEq(expected = dx :: dx :: Nil, shifts)

    @Test
    def testGiSharesDepthAndComposesBeforeHistory(): Unit \ Assert =
        Assert.assertEq(expected = "ps_depth_far" :: "ps_direct" :: "ps_bounce" :: "ps_current" :: "ps_scene" :: Nil,
            passNames(PostStack.withScreenSpaceGi(0.8, temporal(0.7, 0.0, Some(camera())))))

    @Test
    def testGiStandaloneDepth(): Unit \ Assert =
        Assert.assertEq(expected = "ps_depth_far" :: "ps_direct" :: "ps_bounce" :: "ps_scene" :: Nil,
            passNames(PostStack.withScreenSpaceGi(1.0, neutral())))

    @Test
    def testGiDisabledNoPassesAdded(): Unit \ Assert =
        Assert.assertEq(expected = passNames(neutral()), passNames(PostStack.withScreenSpaceGi(0.0, neutral())))

    @Test
    def testTemporalOnlyUsesSceneHistory(): Unit \ Assert =
        Assert.assertEq(expected = "ps_temporalResolve" :: Nil, temporalItems(temporal(0.8, 0.0, Some(camera())), "ps_scene") |> List.map(specNameOf))

    @Test
    def testMotionOnlyDoesNotJitterProjection(): Unit \ Assert =
        let items = temporalItems(temporal(0.0, 0.5, Some(camera())), "ps_current");
        let shifts = items |> List.filterMap(item -> match item#item {
            case Render.Item.Scene3d(cmd) => Some(cmd#camera#lensShift#x)
            case _ => None
        });
        Assert.assertEq(expected = 0.0 :: Nil, shifts)

    @Test
    def testTemporalUsesSameJitterForDepthAndColor(): Unit \ Assert =
        let s = temporal(0.8, 0.0, Some(camera()));
        let shifts = built(sceneItem() :: Nil, s)#plan#passes |> List.flatMap(pass -> pass#items)
            |> List.filterMap(item -> match item#item {
                case Render.Item.Scene3d(cmd) => Some(cmd#camera#lensShift#x)
                case _ => None
            });
        let dx = 0.125 / size()#x;
        Assert.assertEq(expected = dx :: dx :: Nil, shifts)

    @Test
    def testTemporalNoSceneSkipsDepthAndReportsIssue(): Unit \ Assert =
        Assert.assertEq(expected = PostStack.Issue.NoScene3d :: Nil, built(Nil, temporal(0.8, 0.4, None))#issues)

    @Test
    def testNeutralPresentsTheMainSurfaceDirectly(): Unit \ Assert =
        Assert.assertEq(expected = "ps_main", specNameOf(built(Nil, neutral())#present))

    @Test
    def testFxaaAddsThePostPassAndSmoothsIt(): Unit \ Assert =
        let b = built(Nil, neutral() |> PostStack.withFxaa(true));
        Assert.assertEq(expected = ("ps_scene" :: "ps_post" :: Nil, "fxaa:ps_post"), (List.map(p -> p#name, b#plan#passes), specNameOf(b#present)))

    /// Medium の明るい所（0.5）から窓の 1 / 256 まで縮める 7 段と、戻す 7 段。
    def bloomPassNames(): List[String] =
        "ps_bright" :: List.append(List.range(1, 8) |> List.map(i -> "ps_bloom_down${Int32.toString(i)}"),
                                   List.range(0, 7) |> List.reverse |> List.map(i -> "ps_bloom_up${Int32.toString(i)}"))

    @Test
    def testBloomAddsBrightThenSevenDownAndSevenUpPasses(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: bloomPassNames(),
                        passNames(neutral() |> PostStack.withBloom(Some(bloom()))))

    @Test
    def testLowQualityBloomStopsAtTheSameDeepestLevel(): Unit \ Assert =
        let plan = built(Nil, neutral() |> PostStack.withBloom(Some(bloom())) |> PostStack.withQuality(PostStack.Quality.Low))#plan;
        Assert.assertEq(expected = 1.0 / 256.0, Render.targetDescriptorOf(plan, "ps_bloom_down6")#scale)

    @Test
    def testBrightReadsEachOfTheThirteenPointsOnce(): Unit \ Assert =
        let glsl = built(Nil, neutral() |> PostStack.withBloom(Some(bloom())))#plan#passes
            |> List.find(p -> p#name == "ps_bright")
            |> Option.flatMap(p -> List.head(p#items))
            |> Option.flatMap(specOf)
            |> Option.map(ShaderGen.compile)
            |> Option.getWithDefault("");
        Assert.assertEq(expected = 13, List.length(String.splitOn({ substr = "texture(uTex" }, glsl)) - 1)

    def glowBloom(): PostStack.Bloom = { source = PostStack.BloomSource.Pass({ name = "glow" }) | bloom() }

    def brightReads(b: PostStack.Bloom): List[String] =
        built(Nil, neutral() |> PostStack.withBloom(Some(b)))#plan#passes
            |> List.find(p -> p#name == "ps_bright")
            |> Option.map(p -> List.flatMap(shaderReads, p#items))
            |> Option.getWithDefault(Nil)

    def shaderReads(item: Render.PlacedItem): List[String] = match item#item {
        case Render.Item.Shader(sh) => ShaderDoc.texNames(sh#spec)
        case _                      => Nil
    }

    @Test
    def testLuminanceSourceKeepsTheSamePassOrder(): Unit \ Assert =
        Assert.assertEq(expected = passNames(neutral() |> PostStack.withBloom(Some(bloom()))),
                        passNames(neutral() |> PostStack.withBloom(Some({ source = PostStack.BloomSource.Luminance | bloom() }))))

    @Test
    def testPassSourceKeepsTheSamePassOrder(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: bloomPassNames(),
                        passNames(neutral() |> PostStack.withBloom(Some(glowBloom()))))

    @Test
    def testLuminanceSourceBrightReadsTheScene(): Unit \ Assert =
        Assert.assertEq(expected = PostStack.sceneName() :: Nil, brightReads(bloom()))

    @Test
    def testPassSourceBrightReadsTheNamedPass(): Unit \ Assert =
        Assert.assertEq(expected = "glow" :: Nil, brightReads(glowBloom()))

    @Test
    def testPassSourceKeepsTheSceneEightBit(): Unit \ Assert =
        Assert.assertEq(expected = RenderTarget.Format.Rgba8Unorm, sceneFormat(neutral() |> PostStack.withBloom(Some(glowBloom()))))

    @Test
    def testPassSourceAskedForAnUndeclaredPassIsReportedOnlyByThePassPlan(): Unit \ Assert =
        let b = built(Nil, neutral() |> PostStack.withBloom(Some(glowBloom())));
        let resolved = Render.resolvePassReads(Set#{ "glow" }, b#plan);
        Assert.assertEq(expected = (Nil, Render.PassPlanIssue.ReadsUndeclaredTarget("ps_bright", "glow") :: Nil),
                        (b#issues, resolved#issues))

    @Test
    def testDocReadsThePassSourceAndKeepsItWhenOnlyTheStrengthIsWritten(): Unit \ Assert =
        let read = parsed("{\"bloom\": {\"source\": {\"kind\": \"Pass\", \"name\": \"glow\"}, \"strength\": 1.5}}")
            |> Result.toOption |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#bloom) |> Option.map(b -> (b#source, b#strength));
        Assert.assertEq(expected = Some((PostStack.BloomSource.Pass({ name = "glow" }), 1.5)), read)

    @Test
    def testDocReadsTheLuminanceSourceByDefault(): Unit \ Assert =
        let read = parsed("{\"bloom\": {\"strength\": 1.5}}") |> Result.toOption |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#bloom) |> Option.map(b -> b#source);
        Assert.assertEq(expected = Some(PostStack.BloomSource.Luminance), read)

    @Test
    def testDocPassSourceNeedsAName(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(parsed("{\"bloom\": {\"source\": {\"kind\": \"Pass\"}}}")))

    @Test
    def testDepthBandAddsDepthAndSoftPasses(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: "ps_depth" :: "ps_linear" :: "ps_soft" :: Nil,
                        passNames(neutral() |> PostStack.withDepthOfField(Some(band()))))

    @Test
    def testAcesNarkowiczBlursTheScenePassAsIs(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: "ps_depth" :: "ps_soft" :: Nil,
                        passNames(neutral() |> PostStack.withViewTransform(PostStack.ViewTransform.AcesNarkowicz({ whitePoint = 4.0, saturationAfter = 0.0 }))
                                            |> PostStack.withDepthOfField(Some(band()))))

    @Test
    def testLowQualityShrinksTheBrightPassToAQuarter(): Unit \ Assert =
        let plan = built(Nil, neutral() |> PostStack.withBloom(Some(bloom())) |> PostStack.withQuality(PostStack.Quality.Low))#plan;
        Assert.assertEq(expected = 0.25, Render.targetDescriptorOf(plan, "ps_bright")#scale)

    // ── 場面の Pass の形式 ──

    @Test
    def testStandardWithoutBloomKeepsTheScenePassEightBit(): Unit \ Assert =
        Assert.assertEq(expected = RenderTarget.Format.Rgba8Unorm, sceneFormat(neutral()))

    @Test
    def testBloomMakesTheScenePassHalfFloat(): Unit \ Assert =
        Assert.assertEq(expected = RenderTarget.Format.Rgba16Float, sceneFormat(neutral() |> PostStack.withBloom(Some(bloom()))))

    @Test
    def testExposureMakesTheScenePassHalfFloat(): Unit \ Assert =
        Assert.assertEq(expected = RenderTarget.Format.Rgba16Float, sceneFormat(neutral() |> PostStack.withExposure(-1.0)))

    @Test
    def testMsaaX4ReachesTheScenePass(): Unit \ Assert =
        Assert.assertEq(expected = 4, Render.targetDescriptorOf(built(Nil, neutral() |> PostStack.withMsaa(PostStack.Msaa.X4))#plan, PostStack.sceneName())#samples)

    // ── 面に渡す数 ──

    @Test
    def testExposureIsPassedAsTwoToTheStops(): Unit \ Assert =
        Assert.assertEq(expected = Some(0.5), paramOf("ps_exposure", built(Nil, neutral() |> PostStack.withExposure(-1.0))#present))

    @Test
    def testSaturationAfterIsPassedAsOnePlusTheAmount(): Unit \ Assert =
        let s = neutral() |> PostStack.withViewTransform(PostStack.ViewTransform.AcesNarkowicz({ whitePoint = 4.0, saturationAfter = 0.25 }));
        Assert.assertEq(expected = Some(1.25), paramOf("ps_satAfter", built(Nil, s)#present))

    @Test
    def testChangingExposureKeepsTheSameSpec(): Unit \ Assert =
        let a = built(Nil, neutral() |> PostStack.withExposure(-1.0))#present;
        let b = built(Nil, neutral() |> PostStack.withExposure(1.0))#present;
        let specOf = (item: Render.PlacedItem) -> match item#item {
            case Render.Item.Shader(sh) => "${ShaderJson.toJson(sh#spec)}"
            case _                      => ""
        };
        Assert.assertEq(expected = specOf(a), specOf(b))

    // ── 奥行きの絵 ──

    @Test
    def testDepthBandCutsTheBandAroundTheFocus(): Unit \ Assert =
        let depthPass = built(sceneItem() :: Nil, neutral() |> PostStack.withDepthOfField(Some(band())))#plan#passes
            |> List.find(p -> p#name == PostStack.depthName());
        let outputs = depthPass |> Option.map(p -> p#items |> List.filterMap(i -> match i#item {
            case Render.Item.Scene3d(cmd) => match cmd#output {
                case Scene3d.Output.Depth(d) => Some((d#near, d#range))
                case Scene3d.Output.Color    => None
            }
            case _ => None
        }));
        Assert.assertEq(expected = Some((6.0, 8.0) :: Nil), outputs)

    // ── 組み方の問題 ──

    @Test
    def testDepthOfFieldWithoutSceneIsReported(): Unit \ Assert =
        Assert.assertEq(expected = PostStack.Issue.NoScene3d :: Nil, built(Nil, neutral() |> PostStack.withDepthOfField(Some(band())))#issues)

    @Test
    def testTwoScenesAreReported(): Unit \ Assert =
        Assert.assertEq(expected = PostStack.Issue.SeveralScenes(2) :: Nil,
                        built(sceneItem() :: sceneItem() :: Nil, neutral() |> PostStack.withDepthOfField(Some(band())))#issues)

    @Test
    def testTwoScenesWithoutDepthAreNotReported(): Unit \ Assert =
        Assert.assertEq(expected = Nil, built(sceneItem() :: sceneItem() :: Nil, neutral())#issues)

    @Test
    def testCustomPassWithReservedNameIsDroppedAndReported(): Unit \ Assert =
        let spec: ShaderDoc.Spec = { name = "mine", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(black()), alpha = ShaderDoc.Field.Const(1.0) }) };
        let custom = { name = "ps_mine", at = PostStack.CustomAt.BeforeBloom, spec = spec, reads = Nil, scale = 1.0 };
        let b = built(Nil, neutral() |> PostStack.withCustom(custom :: Nil));
        Assert.assertEq(expected = (PostStack.Issue.ReservedPassName("ps_mine") :: Nil, "ps_scene" :: Nil), (b#issues, List.map(p -> p#name, b#plan#passes)))

    @Test
    def testAutoQualityIsLowOnSmallScreens(): Unit \ Assert =
        let low = match PostStack.fieldsOf(PostStack.resolveQuality(Display.SizeClass.Small, neutral()))#quality {
            case PostStack.Quality.Low => true
            case _                     => false
        };
        Assert.assertEq(expected = true, low)

    // ── post.json ──

    def parsed(text: String): Result[String, PostStack.Stack] = PostStack.parse(text) |> Result.mapErr(e -> "${e}")

    @Test
    def testDocOverridesOnlyTheWrittenVignetteField(): Unit \ Assert =
        let inner = parsed("{\"version\": 1, \"preset\": \"DuskOutdoor\", \"vignette\": {\"strength\": 0.5}}")
            |> Result.toOption |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#vignette) |> Option.map(v -> (v#strength, v#inner));
        Assert.assertEq(expected = Some((0.5, 0.35)), inner)

    @Test
    def testDocNullRemovesTheBloom(): Unit \ Assert =
        let removed = parsed("{\"preset\": \"DuskOutdoor\", \"bloom\": null}") |> Result.toOption |> Option.map(s -> Option.isEmpty(PostStack.fieldsOf(s)#bloom));
        Assert.assertEq(expected = Some(true), removed)

    @Test
    def testDocKeepsTheWhitePointWhenTheKindIsTheSame(): Unit \ Assert =
        let vt = parsed("{\"preset\": \"DuskOutdoor\", \"viewTransform\": {\"kind\": \"AcesNarkowicz\", \"saturationAfter\": 0.2}}")
            |> Result.toOption |> Option.map(stack -> PostStack.fieldsOf(stack)#viewTransform);
        let pair = match vt {
            case Some(PostStack.ViewTransform.AcesNarkowicz(a)) => Some((a#whitePoint, a#saturationAfter))
            case _                                               => None
        };
        Assert.assertEq(expected = Some((4.0, 0.2)), pair)

    @Test
    def testDocPresetIsTheStartingPoint(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), parsed("{\"preset\": \"DuskOutdoor\"}") |> Result.toOption |> Option.map(s -> PostStack.fieldsOf(s)#fxaa))

    @Test
    def testDocNumberAsStringIsAnError(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(parsed("{\"exposure\": \"high\"}")))

    // ── 計画を足す ──

    @Test
    def testMergingPlansWithTheSameNameIsAnIssue(): Unit \ Assert =
        let a = Render.passPlan({ name = "ps_scene", clear = RenderTarget.LoadOp.ClearTransparent, items = Nil } :: Nil);
        let b = built(Nil, neutral())#plan;
        Assert.assertEq(expected = Err(Render.PassPlanIssue.DuplicatePass("ps_scene") :: Nil), Render.mergePassPlans(a, b) |> Result.map(_ -> ()))

    @Test
    def testMergingPlansPutsTheGamePassesFirst(): Unit \ Assert =
        let a = Render.passPlan({ name = "light", clear = RenderTarget.LoadOp.ClearTransparent, items = Nil } :: Nil);
        let names = Render.mergePassPlans(a, built(Nil, neutral())#plan) |> Result.map(p -> List.map(q -> q#name, p#passes));
        Assert.assertEq(expected = Ok("light" :: "ps_scene" :: Nil), names)

    // ── App.withPostStack ──

    def boxAt(x: Float64): Render.PlacedItem = { at = { x = x, y = 0.0 }, item = RawDraw.box({ x = 4.0, y = 4.0 }, black(), 0) }

    def postApp(): App.App[Int32, {}] =
        App.game({ init = 0, update = (_, w) -> w, view = (_, _) -> boxAt(1.0) :: Nil, reloads = Nil })
            |> App.withHudView((_, _) -> boxAt(2.0) :: Nil)
            |> App.withPostStack(_ -> neutral())

    @Test
    def testPostStackPutsTheViewIntoTheScenePass(): Unit \ Assert =
        let frame = App.buildFrame(postApp(), size(), App.pickCtx(size()), 0, (_, _) -> boxAt(1.0) :: Nil);
        let scene = frame#plan#passes |> List.find(p -> p#name == PostStack.sceneName()) |> Option.map(p -> List.map(i -> i#at#x, p#items));
        Assert.assertEq(expected = Some(1.0 :: Nil), scene)

    @Test
    def testPostStackLeavesTheHudOnTheScreen(): Unit \ Assert =
        let frame = App.buildFrame(postApp(), size(), App.pickCtx(size()), 0, (_, _) -> boxAt(1.0) :: Nil);
        Assert.assertEq(expected = "ps_main" :: "" :: Nil, List.map(specNameOf, frame#items))

    // ── 本編の面の形 ──

    def specOf(item: Render.PlacedItem): Option[ShaderDoc.Spec] = match item#item {
        case Render.Item.Shader(sh) => Some(sh#spec)
        case _                      => None
    }

    def bindingNames(s: PostStack.Stack): List[String] =
        built(sceneItem() :: Nil, s)#present |> specOf |> Option.map(sp -> List.map(fst, sp#bindings)) |> Option.getWithDefault(Nil)

    def physical(focus: Float64, fStop: Float64): PostStack.DepthOfField =
        PostStack.DepthOfField.Physical({ focusDistance = focus, fStop = fStop })

    /// 焦点外でも一様な HDR の明るさと色相を保つ。明暗の境界は明部を優先する。
    @Test
    def testLensHighlightWeight(): Unit \ Assert =
        let stack = neutral() |> PostStack.withDepthOfField(Some(physical(4.0, 1.4)));
        let soft = built(sceneItem() :: Nil, stack)#plan#passes
            |> List.find(p -> p#name == "ps_soft") |> Option.flatMap(p -> List.head(p#items)) |> Option.flatMap(specOf);
        match soft {
            case None => Assert.assertTrue(false)
            case Some(spec) =>
                let sample = level -> {
                    let pixels = List.range(0, 256) |> List.flatMap(i -> {
                        let x = level(Int32.modulo(i, 64));
                        x :: (x * 0.5) :: 0.0 :: 1.0 :: Nil
                    });
                    let tex = ShaderEval.TexImage.Rgba16Float(ShaderEval.hdrTextureOf(64, 4, List.toVector(pixels)));
                    let c = ShaderEval.compile(spec, Map#{ "ps_linear" => tex });
                    ShaderEval.evalCompiled(c, 0.5, 0.5, 0.0)
                };
                let (r,g,b,_) = sample(_ -> 4.0);
                Assert.assertTrue(Float64.abs(r-4.0)<0.001 and Float64.abs(g-2.0)<0.001 and b==0.0);
                let (edge,_,_,_) = sample(x -> if (x<32) 0.0 else 4.0);
                Assert.assertTrue(edge>2.0 and edge<4.0)
        }

    def everything(v: PostStack.ViewTransform): PostStack.Stack =
        neutral() |> PostStack.withViewTransform(v) |> PostStack.withBloom(Some(bloom()))
            |> PostStack.withVignette(Some({ strength = 0.3, inner = 0.35, outer = 1.05, center = { x = 0.5, y = 0.5 } }))
            |> PostStack.withColorGrade(Some(PostStack.colorGrade()))
            |> PostStack.withDepthOfField(Some(physical(8.0, 2.8)))

    // GLSL と WGSL は binding ごとに変数を 1 つ宣言するので、同じ名前が 2 つあると shader が作れない。
    @Test
    def testBindingNamesAreUniqueWithEveryEffect(): Unit \ Assert =
        let views = PostStack.ViewTransform.Standard :: PostStack.ViewTransform.KhronosNeutral :: PostStack.ViewTransform.AgX
            :: PostStack.ViewTransform.AcesNarkowicz({ whitePoint = 4.0, saturationAfter = 0.1 }) :: Nil;
        let dupes = views |> List.flatMap(v -> { let names = bindingNames(everything(v)); if (List.length(names) == Set.size(List.toSet(names))) Nil else names :: Nil });
        Assert.assertEq(expected = Nil, dupes)

    @Test
    def testMovingThePhysicalFocusKeepsTheSameSpec(): Unit \ Assert =
        let a = built(sceneItem() :: Nil, neutral() |> PostStack.withDepthOfField(Some(physical(4.0, 2.8))))#present |> specOf;
        let b = built(sceneItem() :: Nil, neutral() |> PostStack.withDepthOfField(Some(physical(9.0, 1.4))))#present |> specOf;
        Assert.assertEq(expected = Option.map(sp -> "${ShaderJson.toJson(sp)}", a), Option.map(sp -> "${ShaderJson.toJson(sp)}", b))

    @Test
    def testPhysicalFocusIsPassedInSceneUnits(): Unit \ Assert =
        let world = Render.scene3d(Vec2.zero(), { unitsPerMeter = 16.0 | Scene3d.scene(camera(), size()) }) :: Nil;
        Assert.assertEq(expected = Some(128.0), paramOf("ps_focus", built(world, neutral() |> PostStack.withDepthOfField(Some(physical(8.0, 2.8))))#present))

    @Test
    def testPhysicalWithoutApertureDrawsNoDepthPass(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: Nil, passNames(neutral() |> PostStack.withDepthOfField(Some(physical(8.0, 0.0)))))

    @Test
    def testNeutralColorGradeKeepsTheColor(): Unit \ Assert =
        let grade = PostStack.colorGrade();
        let present = built(Nil, neutral() |> PostStack.withColorGrade(Some(grade)))#present;
        let out = match present#item {
            case Render.Item.Shader(sh) =>
                let tex = ShaderEval.hdrTextureOf(1, 1, Vector#{0.5, 0.25, 0.75, 1.0});
                let compiled = ShaderEval.compile(ShaderDoc.bindParams(sh#params, sh#spec), Map#{ PostStack.sceneName() => ShaderEval.TexImage.Rgba16Float(tex) });
                let (r, g, b, _) = ShaderEval.evalCompiled(compiled, 0.5, 0.5, 0.0);
                Some((Float64.round(r * 255.0), Float64.round(g * 255.0), Float64.round(b * 255.0)))
            case _ => None
        };
        Assert.assertEq(expected = Some((128.0, 64.0, 191.0)), out)

    /// 場面の Pass の (r, g, b)（画面の値。0.46135612 が線形の 0.18）の 1 画素に grade を掛け、Standard の曲線を通した 0..255 の値。
    def gradedPixel(grade: PostStack.ColorGrade, r: Float64, g: Float64, b: Float64): Option[(Float64, Float64, Float64)] =
        let present = built(Nil, neutral() |> PostStack.withColorGrade(Some(grade)))#present;
        match present#item {
            case Render.Item.Shader(sh) =>
                let tex = ShaderEval.hdrTextureOf(1, 1, Vector#{r, g, b, 1.0});
                let compiled = ShaderEval.compile(ShaderDoc.bindParams(sh#params, sh#spec), Map#{ PostStack.sceneName() => ShaderEval.TexImage.Rgba16Float(tex) });
                let (cr, cg, cb, _) = ShaderEval.evalCompiled(compiled, 0.5, 0.5, 0.0);
                Some((Float64.round(cr * 255.0), Float64.round(cg * 255.0), Float64.round(cb * 255.0)))
            case _ => None
        }

    @Test
    def testWarmTemperatureTurnsGreyOrange(): Unit \ Assert =
        let warm = gradedPixel({ temperature = 50.0 | PostStack.colorGrade() }, 0.2, 0.2, 0.2) |> Option.map(c -> { let (r, _, b) = c; r > b });
        Assert.assertEq(expected = Some(true), warm)

    @Test
    def testCoolTemperatureTurnsGreyBlue(): Unit \ Assert =
        let cool = gradedPixel({ temperature = -50.0 | PostStack.colorGrade() }, 0.2, 0.2, 0.2) |> Option.map(c -> { let (r, _, b) = c; b > r });
        Assert.assertEq(expected = Some(true), cool)

    @Test
    def testContrastKeepsMiddleGrey(): Unit \ Assert =
        Assert.assertEq(expected = gradedPixel(PostStack.colorGrade(), 0.46135612, 0.46135612, 0.46135612),
                        gradedPixel({ contrast = 60.0 | PostStack.colorGrade() }, 0.46135612, 0.46135612, 0.46135612))

    @Test
    def testContrastDarkensTheShadows(): Unit \ Assert =
        let darker = Option.map2((a, b) -> { let (ar, _, _) = a; let (br, _, _) = b; br < ar },
                                 gradedPixel(PostStack.colorGrade(), 0.05, 0.05, 0.05), gradedPixel({ contrast = 60.0 | PostStack.colorGrade() }, 0.05, 0.05, 0.05));
        Assert.assertEq(expected = Some(true), darker)

    @Test
    def testZeroTemperatureAndContrastLeaveTheSpecAlone(): Unit \ Assert =
        let specOf = (g: PostStack.ColorGrade) -> match built(Nil, neutral() |> PostStack.withColorGrade(Some(g)))#present#item {
            case Render.Item.Shader(sh) => Some(sh#spec)
            case _                      => None
        };
        let same = Option.map2(ShaderGen.eqSpec, specOf({ saturation = 1.2 | PostStack.colorGrade() }),
                               specOf({ saturation = 1.2, temperature = 0.0, contrast = 0.0 | PostStack.colorGrade() }));
        Assert.assertEq(expected = Some(true), same)

    @Test
    def testDocReadsTemperatureAndContrast(): Unit \ Assert =
        let grade = parsed("{\"preset\": \"Neutral\", \"colorGrade\": {\"temperature\": 30, \"contrast\": -20}}") |> Result.toOption
            |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#colorGrade) |> Option.map(c -> (c#temperature, c#contrast));
        Assert.assertEq(expected = Some((30.0, -20.0)), grade)

    @Test
    def testDocWithoutKindAndWithoutStartingDepthOfFieldIsAnError(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(parsed("{\"preset\": \"Neutral\", \"depthOfField\": {\"fStop\": 4.0}}")))

    @Test
    def testDocWithoutKindKeepsTheStartingViewTransform(): Unit \ Assert =
        let vt = parsed("{\"preset\": \"DuskOutdoor\", \"viewTransform\": {\"whitePoint\": 8.0}}") |> Result.toOption |> Option.map(stack -> PostStack.fieldsOf(stack)#viewTransform);
        let agx = match vt {
            case Some(PostStack.ViewTransform.AgX) => true
            case _                                 => false
        };
        Assert.assertEq(expected = true, agx)

    @Test
    def testNamedPresetsUseAgX(): Unit \ Assert =
        let isAgx = (p: PostStack.Preset) -> match PostStack.fieldsOf(PostStack.preset(p))#viewTransform {
            case PostStack.ViewTransform.AgX => true
            case _                           => false
        };
        Assert.assertEq(expected = Nil, PostStack.presets() |> List.filter(p -> p != PostStack.Preset.Neutral and not isAgx(p)))

    @Test
    def testScreenClearIsTheDefaultBackground(): Unit \ Assert =
        let frame = App.buildFrame(postApp() |> App.withScreenClear(Color.rgb(0.1, 0.2, 0.3)), size(), App.pickCtx(size()), 0, (_, _) -> Nil);
        let clear = frame#plan#passes |> List.find(p -> p#name == PostStack.sceneName()) |> Option.map(p -> match p#clear {
            case RenderTarget.LoadOp.Clear(c) => (c#r, c#g, c#b)
            case _                            => (-1.0, -1.0, -1.0)
        });
        Assert.assertEq(expected = Some((0.1, 0.2, 0.3)), clear)

    @Test
    def testDocOtherKindReplacesTheWholeField(): Unit \ Assert =
        let fd = parsed("{\"preset\": \"Neutral\", \"depthOfField\": {\"kind\": \"DepthBand\", \"blur\": 0.01}}") |> Result.toOption
            |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#depthOfField);
        let band = match fd {
            case Some(PostStack.DepthOfField.DepthBand(b)) => Some((b#blur, b#band))
            case _                                         => None
        };
        Assert.assertEq(expected = Some((0.01, 0.25)), band)

    @Test
    def testBackgroundClearsTheScenePass(): Unit \ Assert =
        let frame = App.buildFrame(postApp() |> App.withPostStack(_ -> neutral() |> PostStack.withBackground(Color.rgb(0.2, 0.4, 0.6))),
                                   size(), App.pickCtx(size()), 0, (_, _) -> Nil);
        let clear = frame#plan#passes |> List.find(p -> p#name == PostStack.sceneName()) |> Option.map(p -> match p#clear {
            case RenderTarget.LoadOp.Clear(c) => (c#r, c#g, c#b)
            case _                            => (-1.0, -1.0, -1.0)
        });
        Assert.assertEq(expected = Some((0.2, 0.4, 0.6)), clear)

    // ── 画面の歪み（Distortion） ──

    def haze(mask: PostStack.DistortionMask): PostStack.Distortion =
        { strength = { x = 3.0, y = 2.0 }, noiseSize = 24.0, speed = { x = 0.0, y = -20.0 }, mask = mask }

    def at(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    /// 計画と画面の面を字にした物（Pass の名前・描き先・面の Spec と数と時刻）。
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

    @Test
    def testTimeWithoutDistortionKeepsThePlanAndThePicture(): Unit \ Assert =
        let s = PostStack.preset(PostStack.Preset.DuskOutdoor);
        Assert.assertEq(expected = planText(built(sceneItem() :: Nil, s)), planText(built(sceneItem() :: Nil, s |> PostStack.withTime(at(5.0)))))

    @Test
    def testZeroStrengthDrawsNoDistortPass(): Unit \ Assert =
        let still = { strength = { x = 0.0, y = 0.0 } | haze(PostStack.DistortionMask.Full) };
        Assert.assertEq(expected = planText(built(Nil, neutral())), planText(built(Nil, neutral() |> PostStack.withDistortion(Some(still)))))

    @Test
    def testZeroNoiseSizeDrawsNoDistortPass(): Unit \ Assert =
        let flat = { noiseSize = 0.0 | haze(PostStack.DistortionMask.Full) };
        Assert.assertEq(expected = planText(built(Nil, neutral())), planText(built(Nil, neutral() |> PostStack.withDistortion(Some(flat)))))

    @Test
    def testDistortionAddsOnePassAfterTheScene(): Unit \ Assert =
        Assert.assertEq(expected = "ps_scene" :: "ps_distort" :: bloomPassNames(),
                        passNames(neutral() |> PostStack.withBloom(Some(bloom())) |> PostStack.withDistortion(Some(haze(PostStack.DistortionMask.Full)))))

    @Test
    def testMainSurfaceReadsTheDistortedScene(): Unit \ Assert =
        let spec = built(Nil, neutral() |> PostStack.withDistortion(Some(haze(PostStack.DistortionMask.Full))))#present |> specOf;
        Assert.assertEq(expected = Some(true), spec |> Option.map(sp -> String.contains(substr = "ps_distort", "${ShaderJson.toJson(sp)}")))

    @Test
    def testDistortPassHasNoMsaa(): Unit \ Assert =
        let b = built(Nil, neutral() |> PostStack.withMsaa(PostStack.Msaa.X4) |> PostStack.withDistortion(Some(haze(PostStack.DistortionMask.Full))));
        Assert.assertEq(expected = (4, 1), (Render.targetDescriptorOf(b#plan, "ps_scene")#samples, Render.targetDescriptorOf(b#plan, "ps_distort")#samples))

    def distortItem(s: PostStack.Stack): Option[Render.PlacedItem] =
        built(Nil, s)#plan#passes |> List.find(p -> p#name == "ps_distort") |> Option.flatMap(p -> List.head(p#items))

    def distortSpecText(s: PostStack.Stack): Option[String] =
        distortItem(s) |> Option.flatMap(specOf) |> Option.map(sp -> "${ShaderJson.toJson(sp)}")

    @Test
    def testChangingStrengthAndTimeKeepsTheSameSpec(): Unit \ Assert =
        let a = neutral() |> PostStack.withDistortion(Some(haze(PostStack.DistortionMask.Full)));
        let b = neutral() |> PostStack.withDistortion(Some({ strength = { x = 6.0, y = 0.5 } | haze(PostStack.DistortionMask.Full) })) |> PostStack.withTime(at(12.5));
        Assert.assertEq(expected = distortSpecText(a), distortSpecText(b))

    @Test
    def testStrengthIsPassedAsAShareOfTheScreen(): Unit \ Assert =
        let item = distortItem(neutral() |> PostStack.withDistortion(Some(haze(PostStack.DistortionMask.Full))));
        Assert.assertEq(expected = (Some(3.0 / 320.0), Some(2.0 / 180.0)),
                        (item |> Option.flatMap(i -> paramOf("ps_distortX", i)), item |> Option.flatMap(i -> paramOf("ps_distortY", i))))

    // ── 画面の歪みを CPU で描いた絵 ──
    // 場面は r = 横の位置・g = 縦の位置の傾きの絵。Linear で読むので、出た r・g と位置の差が、そのまま読んだ位置のずれ（uv）になる。

    def gradeW(): Int32 = 64

    def gradeH(): Int32 = 36

    def gradient(): ShaderEval.TexImage =
        let rgba = List.range(0, gradeH()) |> List.flatMap(y -> List.range(0, gradeW()) |> List.flatMap(x ->
            (Int32.toFloat64(x) + 0.5) / Int32.toFloat64(gradeW()) :: (Int32.toFloat64(y) + 0.5) / Int32.toFloat64(gradeH()) :: 0.0 :: 1.0 :: Nil));
        ShaderEval.TexImage.Rgba16Float(ShaderEval.hdrTextureOf(gradeW(), gradeH(), List.toVector(rgba)))

    /// 傾きの絵の画素の真ん中の位置（端の 4 画素は除く。端は張り付きで読むので、ずれが測れない）。
    def samplePoints(): List[(Float64, Float64)] =
        List.range(4, gradeH() - 4) |> List.flatMap(y -> List.range(4, gradeW() - 4) |> List.map(x ->
            ((Int32.toFloat64(x) + 0.5) / Int32.toFloat64(gradeW()), (Int32.toFloat64(y) + 0.5) / Int32.toFloat64(gradeH()))))

    /// 画素 (u, v) で読んだ位置のずれ（design の px）。
    def offsetsAt(s: PostStack.Stack, points: List[(Float64, Float64)]): List[(Float64, Float64)] =
        match distortItem(s) |> Option.map(i -> i#item) {
            case Some(Render.Item.Shader(sh)) =>
                let compiled = ShaderEval.compile(ShaderDoc.bindParams(sh#params, sh#spec), Map#{ PostStack.sceneName() => gradient() });
                points |> List.map(pt -> {
                    let (u, v) = pt;
                    let (r, g, _, _) = ShaderEval.evalCompiled(compiled, u, v, sh#t);
                    ((r - u) * size()#x, (g - v) * size()#y)
                })
            case _ => Nil
        }

    def hazy(mask: PostStack.DistortionMask, seconds: Float64): PostStack.Stack =
        neutral() |> PostStack.withDistortion(Some(haze(mask))) |> PostStack.withTime(at(seconds))

    def isMoved(o: (Float64, Float64)): Bool = let (dx, dy) = o; Float64.abs(dx) > 0.05 or Float64.abs(dy) > 0.05

    @Test
    def testCpuDistortionMovesPixelsWithinTheStrength(): Unit \ Assert =
        let offs = offsetsAt(hazy(PostStack.DistortionMask.Full, 1.5), samplePoints());
        let maxX = offs |> List.map(o -> Float64.abs(fst(o))) |> List.maximum |> Option.getWithDefault(0.0);
        let maxY = offs |> List.map(o -> Float64.abs(snd(o))) |> List.maximum |> Option.getWithDefault(0.0);
        Assert.assertEq(expected = (true, true, true), (List.count(isMoved, offs) > List.length(offs) / 2, maxX <= 3.0 + 0.2, maxY <= 2.0 + 0.2))

    @Test
    def testCpuDistortionAveragesToNoShift(): Unit \ Assert =
        let offs = offsetsAt(hazy(PostStack.DistortionMask.Full, 0.0), samplePoints());
        let n = Int32.toFloat64(Int32.max(1, List.length(offs)));
        let meanX = (offs |> List.map(fst) |> List.foldLeft((a, x) -> a + x, 0.0)) / n;
        let meanY = (offs |> List.map(snd) |> List.foldLeft((a, x) -> a + x, 0.0)) / n;
        Assert.assertEq(expected = (true, true), (Float64.abs(meanX) < 0.75, Float64.abs(meanY) < 0.5))

    @Test
    def testCpuBottomBandLeavesTheTopHalfStill(): Unit \ Assert =
        let pts = samplePoints();
        let offs = List.zip(pts, offsetsAt(hazy(PostStack.DistortionMask.BottomBand({ top = 0.5, soft = 0.0 }), 2.0), pts));
        let movedAbove = offs |> List.count(e -> snd(fst(e)) < 0.49 and isMoved(snd(e)));
        let movedBelow = offs |> List.count(e -> snd(fst(e)) > 0.51 and isMoved(snd(e)));
        Assert.assertEq(expected = (0, true), (movedAbove, movedBelow > 0))

    @Test
    def testCpuSameTimeDrawsTheSamePicture(): Unit \ Assert =
        Assert.assertEq(expected = offsetsAt(hazy(PostStack.DistortionMask.Full, 3.0), samplePoints()),
                        offsetsAt(hazy(PostStack.DistortionMask.Full, 3.0), samplePoints()))

    @Test
    def testCpuOtherTimeDrawsAnotherPicture(): Unit \ Assert =
        Assert.assertEq(expected = false, offsetsAt(hazy(PostStack.DistortionMask.Full, 0.0), samplePoints()) == offsetsAt(hazy(PostStack.DistortionMask.Full, 0.5), samplePoints()))

    /// 模様が speed（design の px / 秒）で流れるか: 時刻 t の点 p のずれと、時刻 0 の点 p − speed × t のずれの差の最大（px）。
    def flowGap(speed: Vec2.Vec2, seconds: Float64): Float64 =
        let d = { speed = speed | haze(PostStack.DistortionMask.Full) };
        let stackAt = (sec: Float64) -> neutral() |> PostStack.withDistortion(Some(d)) |> PostStack.withTime(at(sec));
        let pts = samplePoints() |> List.filter(pt -> { let (u, v) = pt; u > 0.25 and u < 0.75 and v > 0.25 and v < 0.75 });
        let back = pts |> List.map(pt -> { let (u, v) = pt; (u - speed#x * seconds / size()#x, v - speed#y * seconds / size()#y) });
        List.zip(offsetsAt(stackAt(seconds), pts), offsetsAt(stackAt(0.0), back))
            |> List.map(e -> { let ((ax, ay), (bx, by)) = e; Float64.max(Float64.abs(ax - bx), Float64.abs(ay - by)) })
            |> List.maximum |> Option.getWithDefault(99.0)

    @Test
    def testCpuPatternFlowsUpAtTheSpeed(): Unit \ Assert =
        Assert.assertEq(expected = true, flowGap({ x = 0.0, y = -20.0 }, 0.5) < 0.2)

    @Test
    def testCpuPatternFlowsSidewaysAtTheSpeedOnAWideScreen(): Unit \ Assert =
        Assert.assertEq(expected = true, flowGap({ x = 30.0, y = 0.0 }, 0.5) < 0.2)

    @Test
    def testFlowAfterALongTimeKeepsThePhasesWithinOneTurn(): Unit \ Assert =
        let item = distortItem(hazy(PostStack.DistortionMask.Full, 1000000.0));
        let phases = List.range(0, 8) |> List.filterMap(i -> item |> Option.flatMap(it -> paramOf("ps_dph${i}", it)));
        let turn = 2.0 * 3.141592653589793;
        Assert.assertEq(expected = (8, true), (List.length(phases), List.forAll(ph -> ph >= 0.0 and ph < turn, phases)))

    @Test
    def testCpuDistortionNeverPassesTheStrength(): Unit \ Assert =
        let offs = List.range(0, 6) |> List.flatMap(i -> offsetsAt(hazy(PostStack.DistortionMask.Full, Int32.toFloat64(i) * 0.37), samplePoints()));
        Assert.assertEq(expected = true, List.forAll(o -> Float64.abs(fst(o)) <= 3.0 + 0.05 and Float64.abs(snd(o)) <= 2.0 + 0.05, offs))

    @Test
    def testCpuMissingMaskTextureLeavesThePictureStill(): Unit \ Assert =
        Assert.assertEq(expected = 0, offsetsAt(hazy(PostStack.DistortionMask.Texture("no_such_mask"), 1.0), samplePoints()) |> List.count(isMoved))

    // ── post.json の歪み ──

    def bandOf(m: PostStack.DistortionMask): (Float64, Float64) = match m {
        case PostStack.DistortionMask.BottomBand(b) => (b#top, b#soft)
        case _                                      => (-1.0, -1.0)
    }

    @Test
    def testDocReadsTheDistortion(): Unit \ Assert =
        let read = parsed("{\"distortion\": {\"strength\": [1.5, 0.5], \"noiseSize\": 30, \"mask\": {\"kind\": \"BottomBand\", \"top\": 0.6}}}")
            |> Result.toOption |> Option.flatMap(stack -> PostStack.fieldsOf(stack)#distortion)
            |> Option.map(x -> (x#strength#x, x#strength#y, x#noiseSize, x#speed#y, bandOf(x#mask)));
        Assert.assertEq(expected = Some((1.5, 0.5, 30.0, -20.0, (0.6, 0.3))), read)

    @Test
    def testDocTextureMaskNeedsAName(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(parsed("{\"distortion\": {\"mask\": {\"kind\": \"Texture\"}}}")))

    @Test
    def testDocWithoutDistortionHasNone(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), parsed("{\"preset\": \"DuskOutdoor\"}") |> Result.toOption |> Option.map(x -> Option.isEmpty(PostStack.fieldsOf(x)#distortion)))

    // ── CRT のにじみ ──

    def crt(): PostStack.Crt = { compositeBlur = 1.5, scanlines = 0.3, chromaBleed = 2.0 }

    @Test
    def testCrtAllZeroKeepsThePlanAndThePicture(): Unit \ Assert =
        let off = { compositeBlur = 0.0, scanlines = 0.0, chromaBleed = 0.0 };
        Assert.assertEq(expected = planText(built(Nil, neutral())), planText(built(Nil, neutral() |> PostStack.withCrt(Some(off)))))

    @Test
    def testCrtDrawsThePostPass(): Unit \ Assert =
        let b = built(Nil, neutral() |> PostStack.withCrt(Some(crt())));
        Assert.assertEq(expected = PostStack.postName() :: Nil,
                        b#plan#passes |> List.map(p -> p#name) |> List.filter(n -> n != PostStack.sceneName()))

    @Test
    def testCrtPresentsTheCrtSurface(): Unit \ Assert =
        let b = built(Nil, neutral() |> PostStack.withCrt(Some(crt())));
        Assert.assertTrue(specOf(b#present) |> Option.exists(sp -> String.startsWith(prefix = "ps_crt:", sp#name)))

    @Test
    def testCrtAfterFxaaReadsTheFxaaPass(): Unit \ Assert =
        Assert.assertTrue(List.memberOf("ps_fxaa", passNames(neutral() |> PostStack.withFxaa(true) |> PostStack.withCrt(Some(crt())))))

    @Test
    def testDocReadsCrt(): Unit \ Assert =
        Assert.assertEq(expected = Some(Some(2.5)), parsed("{\"crt\": {\"compositeBlur\": 2.5}}") |> Result.toOption |> Option.map(x -> PostStack.fieldsOf(x)#crt |> Option.map(c -> c#compositeBlur)))
}

// 奥行きのぼかしの奥行きの絵（PostStack.Internal.Passes.depthItemOf）が、場面の描く物を全部写すか。
mod PostStack.Internal.Passes.TestDepthItem {

    /// 奥行きの絵の場面は、元の場面の MultiMesh を持つ（落とすと奥行きのぼかしで MultiMesh の物が消える）。
    @Test
    def testDepthSceneKeepsMultiMeshes(): Unit \ Assert =
        let tri = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let crowd = MultiMesh3d.build(tri, 3, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)));
        let camera = { eye = Vec3.v3(0.0, 0.0, -5.0), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let scene = { multiMeshes = crowd :: Nil | Scene3d.scene(camera, Vec2.v2(32.0, 32.0)) };
        let kept = match PostStack.Internal.Passes.depthItemOf((Vec2.zero(), scene), 0.5, 10.0, false)#item {
            case Render.Item.Scene3d(cmd) => List.sumWith(MultiMesh3d.countOf, cmd#multiMeshes)
            case _                        => -1
        };
        Assert.assertEq(expected = 3, kept)

    /// 奥行きの絵の場面は、元の場面の共通の値を持つ（落とすと、値で形の抜き方が変わる材質の奥行きがずれる）。
    @Test
    def testDepthSceneKeepsShaderParams(): Unit \ Assert =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let scene = Scene3d.scene(camera, Vec2.v2(32.0, 32.0)) |> Scene3d.withShaderParams(Map#{ "cut" => 0.5 });
        let kept = match PostStack.Internal.Passes.depthItemOf((Vec2.zero(), scene), 0.5, 10.0, false)#item {
            case Render.Item.Scene3d(cmd) => cmd#shaderParams
            case _                        => Map.empty()
        };
        Assert.assertEq(expected = Map#{ "cut" => 0.5 }, kept)
}
