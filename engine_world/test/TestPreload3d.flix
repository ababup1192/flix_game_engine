// App.withPreload3d の宣言を、描き手へ渡す頼みにする所（App.Internal.Paint.preloadCmd）。毎コマ読むのは key だけで、Doc の読み直しでも key が変わる。

mod TestPreload3d {

    /// World の値をそのまま key にし、instances を読むと止まる App。
    def appWithPlan(): App[Int32, ef] =
        App.make(0) |> App.withPreload3d({ textures = _ -> bug!("頼みを作る時は読まない") | App.preload3d(world -> "floor${world}", _ -> bug!("頼みを作る時は読まない")) })

    def keyOf(app: App[Int32, ef], docGen: Int32, world: Int32): Option[String] =
        App.Internal.Paint.preloadCmd(app, docGen, world) |> Option.map(cmd -> cmd#key)

    /// 宣言の無い App は何も頼まない。
    @Test
    def testNoPlanNoRequest(): Unit \ Assert =
        Assert.assertEq(expected = None, keyOf(App.make(0), 0, 1))

    /// ゲームの key が変わると、頼みの key も変わる。
    @Test
    def testGameKeyChangesTheKey(): Unit \ Assert =
        Assert.assertTrue(keyOf(appWithPlan(), 0, 1) != keyOf(appWithPlan(), 0, 2))

    /// Doc を読み直すと、ゲームの key が同じでも頼みの key が変わる。
    @Test
    def testDocReloadChangesTheKey(): Unit \ Assert =
        let cache = App.Internal.Paint.freshTileCache();
        let reloaded = App.Internal.Paint.bumpTileGen(true, cache);
        Assert.assertTrue(keyOf(appWithPlan(), cache#gen, 1) != keyOf(appWithPlan(), reloaded#gen, 1))

    /// 変種を足すと、ゲームの key が同じでも頼みの key が変わり、頼みに変種が乗る。
    @Test
    def testVariantsChangeTheKey(): Unit \ Assert =
        let ps = { pointShadows = true, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false };
        let withVariants = App.make(0) |> App.withPreload3d({ variants = _ -> ps :: Nil | App.preload3d(_ -> "k", _ -> Nil) });
        let plain = App.make(0) |> App.withPreload3d(App.preload3d(_ -> "k", _ -> Nil));
        let variantsOf = (app: App[Int32, {}]) -> App.Internal.Paint.preloadCmd(app, 0, 1) |> Option.map(cmd -> List.map(Scene3d.Backend.preloadVariantKey, cmd#variants));
        Assert.assertEq(expected = (true, Some("+ps" :: Nil)), (keyOf(withVariants, 0, 1) != keyOf(plain, 0, 1), variantsOf(withVariants)))

    /// 頼みの instances は、その時の World でゲームの instances を読む。
    @Test
    def testInstancesReadTheWorld(): Unit \ Assert =
        let mesh = Mesh3d.fromPolygons(Nil);
        let app = App.make(0) |> App.withPreload3d(App.preload3d(_ -> "k", world -> List.repeat(world, Scene3d.meshInstance(mesh, Mat4.identity()))));
        let count = App.Internal.Paint.preloadCmd(app, 0, 3) |> Option.map(cmd -> List.length((cmd#instances)()));
        Assert.assertEq(expected = Some(3), count)

    // ── renderFrame の中の順 ──

    def design(): Vec2.Vec2 = { x = 8.0, y = 8.0 }

    def withOnePass(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withPassPlan(_ -> checked_ecast(Render.passPlan({ name = "pass", clear = RenderTarget.LoadOp.ClearTransparent, items = Nil } :: Nil)))

    def drawing(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withView((_ctx, _world) -> checked_ecast(Nil))

    def planned(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withPreload3d(App.preload3d(_ -> "k", _ -> Nil))

    /// app の 1 コマで描き手が受けた op の並び（preload3d はその key・render = renderCommands。Pass の分と画面の分で 2 回出る）。
    def opsWith(cache: App.Internal.Paint.TileCache, app: App[Int32, {}]): List[String] \ IO =
        snd(RenderStub.frame(app, Display.desktop(design()), 0, cache, Scene3d.noPreload(), WarnSink.quiet()))
            |> List.filterMap(op -> match op {
                case RenderStub.RenderOp.Render(_)    => Some("render")
                case RenderStub.RenderOp.Preload(key, _, _) => Some(key)
                case _                                      => None
            })

    def opsOf(app: App[Int32, {}]): List[String] \ IO = opsWith(App.Internal.Paint.freshTileCache(), app)

    /// 頼みは Pass より先に出る（Pass の場面が読む物も、そのコマの頭で上がっている）。
    @Test
    def testPreloadComesBeforePasses(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "0:k" :: "render" :: "render" :: Nil, opsOf(App.make(0) |> drawing |> withOnePass |> planned))

    /// Doc の読み直しで世代が進むと、renderFrame の頼みの key に世代が入る。
    @Test
    def testRenderFramePassesTheDocGeneration(): Unit \ {Assert, IO} =
        let reloaded = App.Internal.Paint.bumpTileGen(true, App.Internal.Paint.freshTileCache());
        Assert.assertEq(expected = List.head("1:k" :: Nil), List.head(opsWith(reloaded, App.make(0) |> drawing |> planned)))

    /// 宣言の無い App は頼みを出さない。
    @Test
    def testNoPlanSendsNoRequest(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "render" :: "render" :: Nil, opsOf(App.make(0) |> drawing |> withOnePass))

    /// 頼みの groups と scenes は、その時の World でゲームの groups と scenes を読む。
    @Test
    def testGroupsAndScenesReadTheWorld(): Unit \ Assert =
        let group = Scene3d.staticGroup("floor", Nil);
        let scene = Scene3d.scene({ eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 10.0, lensShift = Vec2.zero(), roll = 0.0 }, design());
        let app = App.make(0) |> App.withPreload3d({ groups = world -> List.repeat(world, group), scenes = _ -> scene :: Nil | App.preload3d(_ -> "k", _ -> Nil) });
        let counts = App.Internal.Paint.preloadCmd(app, 0, 2) |> Option.map(cmd -> (List.length((cmd#groups)()), List.length((cmd#scenes)())));
        Assert.assertEq(expected = Some((2, 1)), counts)

    /// 描き手が返した進み具合は、次のコマの ViewCtx#preload3d に入る（最初のコマは、まだ済んでいない 0 / 1）。
    @Test
    def testProgressReachesTheNextViewCtx(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let seen = Ref.fresh(Static, Nil);
        let app = App.make(0) |> App.withView((ctx, _world) -> unsafe IO { unsafe { Read[Global], Write[Global] } as IO { Ref.put(ctx#preload3d :: Ref.get(seen), seen); Nil } }) |> planned;
        let once = (cache: App.Internal.Paint.TileCache) ->
            fst(RenderStub.frame(app, Display.desktop(design()), 0, cache, { done = 1, total = 2 }, WarnSink.quiet()));
        discard once(once(App.Internal.Paint.freshTileCache()));
        Assert.assertEq(expected = (1, 2) :: (0, 1) :: Nil, Ref.get(seen) |> List.map(p -> (p#done, p#total)))
    }

    // ── 最初のコマの前の先作り（preloadBeforeLoop） ──

    def cmdOf(app: App[Int32, {}]): Option[Scene3d.PreloadCmd] = App.Internal.Paint.preloadCmd(app, 0, 0)

    def progress(done: Int32, total: Int32): Scene3d.PreloadProgress = { done = done, total = total }

    def reportedIn(seen: Ref[List[(Int32, Int32)], Static]): (Int32, Int32) -> Unit \ IO =
        (done, total) -> unsafe { Read[Global], Write[Global] } as IO {
            Ref.put((done, total) :: Ref.get(seen), seen)
        }

    /// 済むまで予算つきの頼みを繰り返し、その key と進み具合を最初のコマへ持ち越す。
    @Test
    def testRepeatsUntilTheProgressIsDone(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let seen = Ref.fresh(Static, Nil);
        let (held, ops) = RenderStub.preloadBeforeLoop(cmdOf(planned(App.make(0))), progress(0, 3) :: progress(2, 3) :: progress(3, 3) :: Nil, reportedIn(seen));
        Assert.assertEq(expected = (3, (Some("0:k"), (3, 3))), (List.length(ops), (fst(held), (snd(held)#done, snd(held)#total))))
    }

    /// 繰り返しのたびに report が呼ばれ、済んだ数は増えるだけ。
    @Test
    def testReportsEachRoundWithGrowingDone(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let seen = Ref.fresh(Static, Nil);
        discard RenderStub.preloadBeforeLoop(cmdOf(planned(App.make(0))), progress(0, 3) :: progress(2, 3) :: progress(3, 3) :: Nil, reportedIn(seen));
        Assert.assertEq(expected = (0, 3) :: (2, 3) :: (3, 3) :: Nil, List.reverse(Ref.get(seen)))
    }

    /// 描き手が作らない（撮る文脈・窓なし。total 0）なら 1 回で抜け、何も持ち越さない。
    @Test
    def testNoPreloadLeavesAfterOneRoundAndCarriesNothing(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let seen = Ref.fresh(Static, Nil);
        let (held, ops) = RenderStub.preloadBeforeLoop(cmdOf(planned(App.make(0))), Scene3d.noPreload() :: Nil, reportedIn(seen));
        Assert.assertEq(expected = (1, None, Nil), (List.length(ops), fst(held), Ref.get(seen)))
    }

    /// 最初のコマの頼みの key は持ち越した key と同じ（描き手は上げ直さない）。
    @Test
    def testFirstFrameKeyEqualsTheCarriedKey(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing |> planned;
        let (held, _) = RenderStub.preloadBeforeLoop(cmdOf(app), progress(1, 1) :: Nil, (_, _) -> ());
        let frameOps = snd(RenderStub.frame(app, Display.desktop(design()), 0, App.Internal.Paint.freshTileCacheWith(held), Scene3d.noPreload(), WarnSink.quiet()))
            |> List.filterMap(op -> match op { case RenderStub.RenderOp.Preload(key, _, _) => Some(key) case _ => None });
        Assert.assertEq(expected = (Some("0:k"), "0:k" :: Nil), (fst(held), frameOps))

    /// view の無い App は描かないので、宣言があっても頼みを出さない。
    @Test
    def testNoViewSendsNoRequest(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Nil, opsOf(App.make(0) |> planned))
}
