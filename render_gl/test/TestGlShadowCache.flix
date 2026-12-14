// TestGlShadowCache — GL の描き手が、動かない物（staticGroup）の影の地図の控え（Render3d.GlShadowCache）をコマをまたいで使い、
// 鍵（光の行列・集まり）が替わった時だけ描き直す事を、GL を呼ばない記録の GL（Render3d.FakeGl）で固定する。
mod Render3d.TestGlShadowCache {
    use Render3d.FakeGl.{cmdOf, freshRecorded, freshState, paint, recordingGl, sceneOf, timesCalled}

    def triangle(): Scene3d.Instance3d = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity())

    def lampAt(z: Float64): Scene3d.PointLight = { position = Vec3.v3(0.0, 1.0, z), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 20.0 }

    /// 集まり 1 つと、z の灯り 1 本の点光源の影の場面。
    def sceneAt(z: Float64): Scene3d.RenderCmd =
        let base = sceneOf(Nil);
        let shadowed = { maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() };
        let group = Scene3d.staticGroup("town", ("a", triangle()) :: Nil);
        cmdOf({ pointShadows = Some(shadowed), pointLights = lampAt(z) :: Nil, groups = group :: Nil | base })

    /// cmds を 1 コマずつ同じ描き手で描き、コマごとの (控えを使い回した数, 描き直した数)。
    def countsOf(frames: List[Scene3d.RenderCmd]): List[(Int32, Int32)] \ IO =
        let state = freshState();
        let gl = recordingGl(freshRecorded());
        frames |> List.map(cmd -> {
            paint(gl, state, cmd :: Nil);
            let c = Render3d.Counts.takeCounts(state#counts);
            (c#shadowMapsReused, c#shadowMapsRedrawn)
        })

    // 同じ場面を 3 コマ描くと、atlas の面 6 つの控えを最初のコマに描き、続くコマは面の pass ごと積まない（控えも数えない）。
    @Test
    def testSameLightReusesCache(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0, 6) :: (0, 0) :: (0, 0) :: Nil, countsOf(sceneAt(5.0) :: sceneAt(5.0) :: sceneAt(5.0) :: Nil))

    // 灯りが動いたコマは 6 面とも描き直し、元の位置へ戻ったコマは前の控えを使い回す。
    @Test
    def testMovedLightRedrawsAndReturningReuses(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0, 6) :: (0, 6) :: (6, 0) :: Nil, countsOf(sceneAt(5.0) :: sceneAt(4.0) :: sceneAt(5.0) :: Nil))

    // 控えを使い回して面を描き直すコマは、控えを地図へ写す（面ごとに glBlitFramebuffer を 1 回）。
    @Test
    def testReusedCacheIsBlittedPerFace(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let state = freshState();
        let gl = recordingGl(log);
        paint(gl, state, sceneAt(5.0) :: Nil);
        let first = timesCalled("blitFramebuffer", log);
        paint(gl, state, sceneAt(4.0) :: Nil);
        paint(gl, state, sceneAt(5.0) :: Nil);
        Assert.assertEq(expected = (6, 18), (first, timesCalled("blitFramebuffer", log)))

    /// 動く物（毎コマ違う場所の三角）と動かない集まりと灯りの場面を、カメラも動かして描いた (pass を積んだ数, 省いた数) のコマごとの列。
    def passCountsOf(frames: List[Scene3d.RenderCmd]): List[(Int32, Int32)] \ IO =
        let state = freshState();
        let gl = recordingGl(freshRecorded());
        frames |> List.map(cmd -> {
            paint(gl, state, cmd :: Nil);
            let c = Render3d.Counts.takeCounts(state#counts);
            (c#shadowPasses, c#shadowPassesSkipped)
        })

    def sceneWith(z: Float64, mover: Float64, camera: Float64): Scene3d.RenderCmd =
        let base = sceneOf(Nil);
        let moving = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.translate(Vec3.v3(mover, 0.0, 0.0)));
        let shadowed = { maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() };
        let group = Scene3d.staticGroup("town", ("a", triangle()) :: Nil);
        let cam = { eye = Vec3.v3(camera, 0.0, 0.0) | base#camera };
        cmdOf({ pointShadows = Some(shadowed), pointLights = lampAt(z) :: Nil, groups = group :: Nil, instances = moving :: Nil, camera = cam | base })

    // カメラだけが動くコマは、灯りも物も同じなので 6 面とも pass を積まない。
    @Test
    def testMovingCameraSkipsEveryFace(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (6, 0) :: (0, 6) :: (0, 6) :: Nil, passCountsOf(sceneWith(5.0, 0.0, 0.0) :: sceneWith(5.0, 0.0, 0.1) :: sceneWith(5.0, 0.0, 0.2) :: Nil))

    // 動く物の位置が替わったコマは、その物が入る面を描き直す（三角は灯りの周りの全部の面に掛からないので、描き直す数は 1 〜 6 面）。
    @Test
    def testMovingCasterRedrawsItsFaces(): Unit \ {Assert, IO} =
        let counts = passCountsOf(sceneWith(5.0, 0.0, 0.0) :: sceneWith(5.0, 0.5, 0.0) :: Nil);
        let (drawn, skipped) = List.last(counts) |> Option.getWithDefault((0, 0));
        Assert.assertTrue(drawn >= 1 and drawn + skipped == 6)

    def sceneWithBoard(withBoard: Bool): Scene3d.RenderCmd =
        let board = Scene3d.billboard("chars", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 24.0 } }, Vec3.v3(0.0, 0.0, 0.5), { x = 0.1, y = 0.2 })
            |> Scene3d.withCastShadows(true);
        let base = sceneOf(triangle() :: Nil);
        let shadowed = { maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() };
        cmdOf({ pointShadows = Some(shadowed), pointLights = lampAt(5.0) :: Nil, billboards = if (withBoard) board :: Nil else Nil | base })

    // 絵が見つからなくて描けない板の入る面は、次のコマも描き直す（描けた面だけ省く）。
    @Test
    def testBoardWithoutTextureIsNotCarried(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let plain = passCountsOf(sceneWithBoard(false) :: sceneWithBoard(false) :: Nil) |> List.last |> Option.getWithDefault((0, 0));
        let out = Ref.fresh(Static, (0, 0));
        discard Render3d.FakeGl.stderrOf(() -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(passCountsOf(sceneWithBoard(true) :: sceneWithBoard(true) :: Nil) |> List.last |> Option.getWithDefault((0, 0)), out) });
        let missing = Ref.get(out);
        Assert.assertEq(expected = (true, true), (snd(plain) == 6, snd(missing) < 6 and fst(missing) >= 1))
    }
}
