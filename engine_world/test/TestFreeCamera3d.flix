// FreeCamera3d — 止めた画面の 3D の自由カメラ（回り込み・pan・dolly・主役・差し替え・入り切り）の純粋な関数。
mod TestFreeCamera3d {
    use App.Internal.FreeCamera3d

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 0.000001

    def nearV(a: Vec3.Vec3, b: Vec3.Vec3): Bool = near(a#x, b#x) and near(a#y, b#y) and near(a#z, b#z)

    def tup(v: Vec3.Vec3): (Float64, Float64, Float64) = (v#x, v#y, v#z)

    def pi(): Float64 = 3.141592653589793

    /// lensShift と roll が 0 でないカメラ。
    def base(): Camera3d.Camera3d =
        { eye = Vec3.v3(1.0, 2.0, 3.0), yaw = 0.5, pitch = 0.3, fovY = 1.0, near = 0.1, far = 100.0,
          lensShift = Vec2.v2(0.1, -0.05), roll = 0.2 }

    def size(): Vec2.Vec2 = Vec2.v2(100.0, 50.0)

    def sceneOf(c: Camera3d.Camera3d): Scene3d.Scene3dCmd = Scene3d.scene(c, size())

    def sceneSized(c: Camera3d.Camera3d, w: Float64, h: Float64): Scene3d.Scene3dCmd = Scene3d.scene(c, Vec2.v2(w, h))

    def quadAt(z: Float64): Scene3d.Instance3d =
        let quad = Mesh3d.fromPolygons({ points = Vec3.v3(-1.0, -1.0, 0.0) :: Vec3.v3(-1.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, -1.0, 0.0) :: Nil,
                                         color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        Scene3d.meshInstance(quad, Mat4.translate(Vec3.v3(0.0, 0.0, z)))

    /// 原点から +z を見る、遠くまで見えるカメラ。
    def straight(): Camera3d.Camera3d = { far = 1000.0 | Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0) }

    def pivotAt(): Annotate.OrbitState = FreeCamera3d.orbitOf(base(), { pivot = Vec3.add(base()#eye, Vec3.mul(Camera3d.forward(base()), 10.0)), dist = 10.0 })

    def stateWith(c: Camera3d.Camera3d): Annotate.OrbitState = FreeCamera3d.orbitOf(c, FreeCamera3d.pivotOf(sceneOf(c)))

    def noGesture(): FreeCamera3d.Gesture = { orbit = Vec2.zero(), pan = Vec2.zero(), scroll = 0.0 }

    def idle(): { left = Bool, middle = Bool, right = Bool, alt = Bool, shift = Bool, space = Bool, drag = Vec2.Vec2, scroll = Float64 } =
        { left = false, middle = false, right = false, alt = false, shift = false, space = false, drag = Vec2.v2(7.0, 3.0), scroll = 0.0 }

    def isOrbit(fc: Annotate.FreeCamera): Bool = match fc {
        case Annotate.FreeCamera.Orbit(_) => true
        case _                            => false
    }

    def isFlat(fc: Annotate.FreeCamera): Bool = not isOrbit(fc)

    def flat(): { center = Vec2.Vec2, zoom = Float64 } = { center = Vec2.v2(5.0, 6.0), zoom = 2.0 }

    // ── orbit・pan・dolly ──

    @Test
    def testOrbitKeepsDistanceToPivot(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { orbit = Vec2.v2(30.0, 12.0) | noGesture() }, 50.0);
        Assert.assertEq(expected = true, near(Vec3.length(Vec3.sub(FreeCamera3d.cameraOf(s)#eye, s#pivot)), pivotAt()#dist))

    @Test
    def testOrbitPitchStaysWithin89Degrees(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { orbit = Vec2.v2(0.0, 100000.0) | noGesture() }, 50.0);
        Assert.assertEq(expected = true, near(s#pitch, 89.0 * pi() / 180.0))

    @Test
    def testOrbitDraggingRightTurnsYawByTheDragFraction(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { orbit = Vec2.v2(10.0, 0.0) | noGesture() }, 50.0);
        Assert.assertEq(expected = true, near(s#yaw, pivotAt()#yaw + 2.0 * pi() * 10.0 / 50.0))

    @Test
    def testOrbitDraggingDownRaisesTheCamera(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { orbit = Vec2.v2(0.0, 5.0) | noGesture() }, 50.0);
        Assert.assertEq(expected = true, FreeCamera3d.cameraOf(s)#eye#y > base()#eye#y)

    @Test
    def testPanWithoutOrbitKeepsPitchEvenOutsideTheLimit(): Unit \ Assert =
        let c = { pitch = pi() / 2.0 | base() };
        let s = FreeCamera3d.orbitStep(stateWith(c), { pan = Vec2.v2(3.0, 4.0) | noGesture() }, 50.0);
        Assert.assertEq(expected = pi() / 2.0, s#pitch)

    @Test
    def testOrbitOfThenCameraOfReturnsTheEye(): Unit \ Assert =
        Assert.assertEq(expected = true, nearV(FreeCamera3d.cameraOf(pivotAt())#eye, base()#eye))

    @Test
    def testDollyMultipliesDistanceByInverseStep(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { scroll = 2.0 | noGesture() }, 50.0);
        Assert.assertEq(expected = true, near(s#dist, 10.0 * Float64.pow({ base = 1.25 }, -2.0)))

    @Test
    def testDollyOutGrowsTheDistance(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { scroll = -1.0 | noGesture() }, 50.0);
        Assert.assertEq(expected = true, near(s#dist, 12.5))

    @Test
    def testDollyInStopsAtTwiceNear(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { scroll = 1000.0 | noGesture() }, 50.0);
        Assert.assertEq(expected = base()#near * 2.0, s#dist)

    @Test
    def testDollyOutStopsAtHalfFar(): Unit \ Assert =
        let s = FreeCamera3d.orbitStep(pivotAt(), { scroll = -1000.0 | noGesture() }, 50.0);
        Assert.assertEq(expected = base()#far / 2.0, s#dist)

    @Test
    def testPanMovesEyeAgainstTheDragInScreenAxes(): Unit \ Assert =
        let before = FreeCamera3d.cameraOf(pivotAt());
        let after = FreeCamera3d.cameraOf(FreeCamera3d.orbitStep(pivotAt(), { pan = Vec2.v2(4.0, -6.0) | noGesture() }, 50.0));
        let k = 2.0 * 10.0 * Num.sin(base()#fovY / 2.0) / Num.cos(base()#fovY / 2.0) / 50.0;
        let expected = Vec3.add(before#eye, Vec3.mul(Vec3.add(Vec3.mul(Camera3d.right(before), -4.0), Vec3.mul(Camera3d.up(before), -6.0)), k));
        Assert.assertEq(expected = true, nearV(after#eye, expected))

    @Test
    def testPanMovesPivotAndEyeBySameAmount(): Unit \ Assert =
        let before = pivotAt();
        let after = FreeCamera3d.orbitStep(before, { pan = Vec2.v2(4.0, -6.0) | noGesture() }, 50.0);
        let eyeMove = Vec3.sub(FreeCamera3d.cameraOf(after)#eye, FreeCamera3d.cameraOf(before)#eye);
        Assert.assertEq(expected = true, nearV(eyeMove, Vec3.sub(after#pivot, before#pivot)))

    // ── 入った瞬間に跳ばない ──

    @Test
    def testEnteringWithLensShiftAndRollKeepsTheEye(): Unit \ Assert =
        Assert.assertEq(expected = true, nearV(FreeCamera3d.cameraOf(stateWith(base()))#eye, base()#eye))

    @Test
    def testEnteringKeepsTheForward(): Unit \ Assert =
        Assert.assertEq(expected = true, nearV(Camera3d.forward(FreeCamera3d.cameraOf(stateWith(base()))), Camera3d.forward(base())))

    @Test
    def testEnteringKeepsLensShiftAndRoll(): Unit \ Assert =
        let c = FreeCamera3d.cameraOf(stateWith(base()));
        Assert.assertEq(expected = (base()#lensShift#x, base()#lensShift#y, base()#roll), (c#lensShift#x, c#lensShift#y, c#roll))

    @Test
    def testEnteringKeepsTheEyeWhenTheHitIsBeyondHalfFar(): Unit \ Assert =
        let c = { far = 100.0 | straight() };
        let sc = { instances = quadAt(80.0) :: Nil | sceneOf(c) };
        Assert.assertEq(expected = true, nearV(FreeCamera3d.cameraOf(FreeCamera3d.orbitOf(c, FreeCamera3d.pivotOf(sc)))#eye, c#eye))

    @Test
    def testEnteringKeepsTheEyeWhenNothingIsHit(): Unit \ Assert =
        let c = { far = 100.0 | Camera3d.camera(Vec3.v3(0.0, 0.0, 0.0), 0.0, 0.0, 1.0) };
        let sc = { unitsPerMeter = 16.0 | sceneOf(c) };
        Assert.assertEq(expected = true, nearV(FreeCamera3d.cameraOf(FreeCamera3d.orbitOf(c, FreeCamera3d.pivotOf(sc)))#eye, c#eye))

    @Test
    def testEnteringKeepsTheEyeWhenTheHitIsCloserThanTwiceNear(): Unit \ Assert =
        let c = straight();
        let sc = { instances = quadAt(0.05) :: Nil | sceneOf(c) };
        Assert.assertEq(expected = true, nearV(FreeCamera3d.cameraOf(FreeCamera3d.orbitOf(c, FreeCamera3d.pivotOf(sc)))#eye, c#eye))

    @Test
    def testEnteringLookingStraightDownKeepsEyeAndForward(): Unit \ Assert =
        let c = { pitch = pi() / 2.0 | base() };
        let after = FreeCamera3d.cameraOf(stateWith(c));
        Assert.assertEq(expected = (true, true), (nearV(after#eye, c#eye), nearV(Camera3d.forward(after), Camera3d.forward(c))))

    // ── pivotOf ──

    @Test
    def testPivotOfGroundIntersectionWhenLookingDown(): Unit \ Assert =
        let c = { far = 1000.0 | Camera3d.camera(Vec3.v3(0.0, 10.0, 0.0), 0.0, pi() / 4.0, 1.0) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sceneOf(c))#pivot#y, 0.0))

    @Test
    def testPivotOfLookingUpIsTenMetersAhead(): Unit \ Assert =
        let c = { far = 1000.0 | Camera3d.camera(Vec3.v3(0.0, 10.0, 0.0), 0.0, 0.0 - pi() / 4.0, 1.0) };
        let sc = { unitsPerMeter = 2.0 | sceneOf(c) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sc)#dist, 10.0 * 2.0))

    @Test
    def testPivotOfEyeBelowGroundIsTenMetersAhead(): Unit \ Assert =
        let c = { far = 1000.0 | Camera3d.camera(Vec3.v3(0.0, -5.0, 0.0), 0.0, pi() / 4.0, 1.0) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sceneOf(c))#dist, 10.0))

    @Test
    def testPivotOfHitsAnInstance(): Unit \ Assert =
        let sc = { instances = quadAt(5.0) :: Nil | sceneOf(straight()) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sc)#dist, 5.0))

    @Test
    def testPivotOfHitsAnInstanceInAGroup(): Unit \ Assert =
        let sc = { groups = Scene3d.staticGroup("g", ("a", quadAt(6.0)) :: Nil) :: Nil | sceneOf(straight()) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sc)#dist, 6.0))

    @Test
    def testPivotOfHitsAnInstanceInAMultiMesh(): Unit \ Assert =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(-1.0, -1.0, 0.0) :: Vec3.v3(-1.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, -1.0, 0.0) :: Nil,
                                         color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let mm = MultiMesh3d.build(mesh, 1, _ -> Mat4.translate(Vec3.v3(0.0, 0.0, 7.0)));
        let sc = { multiMeshes = mm :: Nil | sceneOf(straight()) };
        Assert.assertEq(expected = true, near(FreeCamera3d.pivotOf(sc)#dist, 7.0))

    // ── gesture ──

    @Test
    def testGestureLeftIsOrbit(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ left = true | idle() });
        Assert.assertEq(expected = (7.0, 3.0, 0.0, 0.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureAltLeftIsOrbit(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ left = true, alt = true | idle() });
        Assert.assertEq(expected = (7.0, 3.0, 0.0, 0.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureShiftLeftIsPan(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ left = true, shift = true | idle() });
        Assert.assertEq(expected = (0.0, 0.0, 7.0, 3.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureSpaceLeftIsPan(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ left = true, space = true | idle() });
        Assert.assertEq(expected = (0.0, 0.0, 7.0, 3.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureMiddleIsPan(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ middle = true | idle() });
        Assert.assertEq(expected = (0.0, 0.0, 7.0, 3.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureRightIsPan(): Unit \ Assert =
        let g = FreeCamera3d.gesture({ right = true | idle() });
        Assert.assertEq(expected = (0.0, 0.0, 7.0, 3.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureWithoutButtonsDoesNotMove(): Unit \ Assert =
        let g = FreeCamera3d.gesture(idle());
        Assert.assertEq(expected = (0.0, 0.0, 0.0, 0.0), (g#orbit#x, g#orbit#y, g#pan#x, g#pan#y))

    @Test
    def testGestureWheelIsScroll(): Unit \ Assert =
        Assert.assertEq(expected = 2.5, FreeCamera3d.gesture({ scroll = 2.5 | idle() })#scroll)

    // ── step（2D との同値） ──

    def flatTup(fc: Annotate.FreeCamera): (Float64, Float64, Float64) = match FreeCamera3d.flatOf(Some(fc)) {
        case Some(f) => (f#center#x, f#center#y, f#zoom)
        case None    => (0.0, 0.0, 0.0)
    }

    @Test
    def testStepFlatMatchesFreeCameraStep(): Unit \ Assert =
        let g = { orbit = Vec2.v2(8.0, -4.0), scroll = 1.0 | noGesture() };
        let cursor = Vec2.v2(10.0, 20.0);
        let e = Annotate.freeCameraStep({ drag = Vec2.v2(8.0, -4.0), scroll = 1.0, cursorFromCenter = cursor }, flat());
        Assert.assertEq(expected = (e#center#x, e#center#y, e#zoom),
                        flatTup(FreeCamera3d.step(Annotate.FreeCamera.Flat(flat()), g, { cursorFromCenter = cursor, height = 50.0 })))

    @Test
    def testStepFlatReadsPanLikeOrbit(): Unit \ Assert =
        let a = FreeCamera3d.step(Annotate.FreeCamera.Flat(flat()), { orbit = Vec2.v2(8.0, -4.0) | noGesture() }, { cursorFromCenter = Vec2.zero(), height = 50.0 });
        let b = FreeCamera3d.step(Annotate.FreeCamera.Flat(flat()), { pan = Vec2.v2(8.0, -4.0) | noGesture() }, { cursorFromCenter = Vec2.zero(), height = 50.0 });
        Assert.assertEq(expected = flatTup(b), flatTup(a))

    // ── mainScene ──

    def at0(sc: Scene3d.Scene3dCmd): FreeCamera3d.Scene = (Vec2.zero(), sc)

    def design(): Vec2.Vec2 = Vec2.v2(100.0, 100.0)

    def eyeX(x: Float64): Camera3d.Camera3d = { eye = Vec3.v3(x, 0.0, 0.0) | straight() }

    @Test
    def testMainSceneIsTheLargest(): Unit \ Assert =
        let scenes = at0(sceneSized(eyeX(1.0), 100.0, 60.0)) :: at0(sceneSized(eyeX(2.0), 100.0, 90.0)) :: Nil;
        Assert.assertEq(expected = Some(2.0), FreeCamera3d.mainScene(design(), scenes) |> Option.map(sc -> sc#camera#eye#x))

    @Test
    def testMainSceneTieGoesToTheEarlier(): Unit \ Assert =
        let scenes = at0(sceneSized(eyeX(1.0), 100.0, 80.0)) :: at0(sceneSized(eyeX(2.0), 100.0, 80.0)) :: Nil;
        Assert.assertEq(expected = Some(1.0), FreeCamera3d.mainScene(design(), scenes) |> Option.map(sc -> sc#camera#eye#x))

    @Test
    def testMainSceneExactlyHalfTheDesignIsMain(): Unit \ Assert =
        Assert.assertEq(expected = true, FreeCamera3d.mainScene(design(), at0(sceneSized(eyeX(1.0), 100.0, 50.0)) :: Nil) |> Option.nonEmpty)

    @Test
    def testMainSceneBelowHalfIsNone(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.mainScene(design(), at0(sceneSized(eyeX(1.0), 100.0, 49.0)) :: Nil) |> Option.nonEmpty)

    @Test
    def testMainSceneOfNoScenesIsNone(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.mainScene(design(), Nil) |> Option.nonEmpty)

    @Test
    def testScenesOfReadsPassesBeforeItems(): Unit \ Assert =
        let inPass = Render.scene3d(Vec2.zero(), sceneSized(eyeX(1.0), 10.0, 10.0));
        let plan = Render.passPlan({ name = "p", clear = RenderTarget.LoadOp.Keep, items = inPass :: Nil } :: Nil);
        let scenes = FreeCamera3d.scenesOf(plan, Render.scene3d(Vec2.zero(), sceneSized(eyeX(2.0), 10.0, 10.0)) :: Nil);
        Assert.assertEq(expected = 1.0 :: 2.0 :: Nil, List.map(s -> snd(s)#camera#eye#x, scenes))

    @Test
    def testScenesOfLooksInsideClipped(): Unit \ Assert =
        let clipped = { item = Render.Item.Clipped({ rect = { position = Vec2.zero(), size = Vec2.v2(5.0, 5.0) }, inner = Render.Item.Scene3d(sceneOf(straight())) }) | Render.at(Vec2.zero(), Render.sprite("hud", 0)) };
        Assert.assertEq(expected = 1, List.length(FreeCamera3d.scenesOf(Render.passPlan(Nil), clipped :: Nil)))

    // ── enter・toggle ──

    @Test
    def testEnterWithMainSceneIsOrbit(): Unit \ Assert =
        Assert.assertEq(expected = true, isOrbit(FreeCamera3d.enter(design(), at0(sceneSized(straight(), 100.0, 50.0)) :: Nil, flat())))

    @Test
    def testEnterBelowHalfIsFlat(): Unit \ Assert =
        Assert.assertEq(expected = true, isFlat(FreeCamera3d.enter(design(), at0(sceneSized(straight(), 100.0, 49.0)) :: Nil, flat())))

    @Test
    def testEnterWithoutScenesIsFlat(): Unit \ Assert =
        Assert.assertEq(expected = true, isFlat(FreeCamera3d.enter(design(), Nil, flat())))

    def entering(): Unit -> Annotate.FreeCamera = _ -> Annotate.FreeCamera.Flat(flat())

    @Test
    def testToggleCEntersWhenOff(): Unit \ Assert =
        Assert.assertEq(expected = true, FreeCamera3d.toggle(None, true, false, entering()) |> Option.nonEmpty)

    @Test
    def testToggleCLeavesWhenOn(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.toggle(Some(Annotate.FreeCamera.Flat(flat())), true, false, entering()) |> Option.nonEmpty)

    @Test
    def testToggleCameraEntryEntersWhenOff(): Unit \ Assert =
        Assert.assertEq(expected = true, FreeCamera3d.toggle(None, false, true, entering()) |> Option.nonEmpty)

    @Test
    def testToggleCameraEntryKeepsWhenOn(): Unit \ Assert =
        Assert.assertEq(expected = true, FreeCamera3d.toggle(Some(Annotate.FreeCamera.Flat(flat())), false, true, entering()) |> Option.nonEmpty)

    @Test
    def testToggleWithoutKeysStaysOff(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.toggle(None, false, false, entering()) |> Option.nonEmpty)

    @Test
    def testFlatOfOrbitIsNone(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.flatOf(Some(Annotate.FreeCamera.Orbit(pivotAt()))) |> Option.nonEmpty)

    @Test
    def testPoseOfFlatIsNone(): Unit \ Assert =
        Assert.assertEq(expected = false, FreeCamera3d.poseOf(Some(Annotate.FreeCamera.Flat(flat()))) |> Option.nonEmpty)

    @Test
    def testPoseOfOrbitIsTheCameraOfIt(): Unit \ Assert =
        Assert.assertEq(expected = true, FreeCamera3d.poseOf(Some(Annotate.FreeCamera.Orbit(pivotAt()))) |> Option.forAll(c -> nearV(c#eye, base()#eye)))

    // ── swapSceneCamera ──

    def free(): Camera3d.Camera3d = { eye = Vec3.v3(9.0, 8.0, 7.0), yaw = 1.0, pitch = 0.1 | base() }

    def placed(sc: Scene3d.Scene3dCmd): Render.PlacedItem = Render.scene3d(Vec2.zero(), sc)

    def camerasOf(plan: Render.PassPlan, items: List[Render.PlacedItem]): List[Camera3d.Camera3d] =
        FreeCamera3d.scenesOf(plan, items) |> List.map(s -> snd(s)#camera)

    def emptyPlan(): Render.PassPlan = Render.passPlan(Nil)

    def swapped(items: List[Render.PlacedItem]): List[Camera3d.Camera3d] =
        let r = FreeCamera3d.swapSceneCamera(free(), design(), emptyPlan(), items);
        camerasOf(emptyPlan(), r#items)

    @Test
    def testSwapReplacesBothScenesWithTheSameCamera(): Unit \ Assert =
        let items = placed(sceneSized(base(), 100.0, 100.0)) :: placed(sceneSized(base(), 100.0, 60.0)) :: Nil;
        Assert.assertEq(expected = tup(free()#eye) :: tup(free()#eye) :: Nil, swapped(items) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapKeepsASceneWithAnotherCamera(): Unit \ Assert =
        let other = { eye = Vec3.v3(-4.0, 0.0, 0.0) | base() };
        let items = placed(sceneSized(base(), 100.0, 100.0)) :: placed(sceneSized(other, 100.0, 60.0)) :: Nil;
        Assert.assertEq(expected = tup(free()#eye) :: tup(other#eye) :: Nil, swapped(items) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapReplacesOnlyThePoseOfAScene(): Unit \ Assert =
        let items = placed(sceneSized({ far = 500.0 | base() }, 100.0, 100.0)) :: Nil;
        Assert.assertEq(expected = (500.0, base()#fovY, base()#lensShift#x, base()#roll),
                        swapped(items) |> List.map(c -> (c#far, c#fovY, c#lensShift#x, c#roll)) |> List.head |> Option.getWithDefault((0.0, 0.0, 0.0, 0.0)))

    @Test
    def testSwapKeepsEachFar(): Unit \ Assert =
        let items = placed(sceneSized(base(), 100.0, 100.0)) :: placed(sceneSized({ far = 500.0 | base() }, 100.0, 60.0)) :: Nil;
        Assert.assertEq(expected = base()#far :: 500.0 :: Nil, swapped(items) |> List.map(c -> c#far))

    @Test
    def testSwapReplacesBothScenesPosedLikeTheMainWithAnotherFar(): Unit \ Assert =
        let items = placed(sceneSized(base(), 100.0, 100.0)) :: placed(sceneSized({ far = 500.0 | base() }, 100.0, 60.0)) :: Nil;
        Assert.assertEq(expected = tup(free()#eye) :: tup(free()#eye) :: Nil, swapped(items) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapKeepsTheMainFarWhenItDiffersFromTheEnteredBase(): Unit \ Assert =
        let items = placed(sceneSized({ far = 300.0, eye = Vec3.v3(5.0, 5.0, 5.0) | base() }, 100.0, 100.0)) :: Nil;
        Assert.assertEq(expected = (tup(free()#eye), 300.0), swapped(items) |> List.map(c -> (tup(c#eye), c#far)) |> List.head |> Option.getWithDefault(((0.0, 0.0, 0.0), 0.0)))

    @Test
    def testSwapLeavesTheHudAlone(): Unit \ Assert =
        let hud = Render.at(Vec2.v2(1.0, 2.0), Render.sprite("hud", 3));
        let r = FreeCamera3d.swapSceneCamera(free(), design(), emptyPlan(), placed(sceneSized(base(), 100.0, 100.0)) :: hud :: Nil);
        let textureOf = (p: Render.PlacedItem) -> match p#item {
            case Render.Item.Sprite(s) => s#texture
            case _                     => ""
        };
        Assert.assertEq(expected = ("", "hud"), (r#items |> List.head |> Option.map(textureOf) |> Option.getWithDefault("?"),
                                                  r#items |> List.drop(1) |> List.head |> Option.map(textureOf) |> Option.getWithDefault("?")))

    @Test
    def testSwapReplacesInsideClipped(): Unit \ Assert =
        let clipped = { item = Render.Item.Clipped({ rect = { position = Vec2.zero(), size = Vec2.v2(5.0, 5.0) }, inner = Render.Item.Scene3d(sceneSized(base(), 100.0, 100.0)) }) | placed(sceneOf(base())) };
        Assert.assertEq(expected = tup(free()#eye) :: Nil, swapped(clipped :: Nil) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapReplacesInsideAPass(): Unit \ Assert =
        let plan = Render.passPlan({ name = "p", clear = RenderTarget.LoadOp.Keep, items = placed(sceneSized(base(), 100.0, 100.0)) :: Nil } :: Nil);
        let r = FreeCamera3d.swapSceneCamera(free(), design(), plan, Nil);
        Assert.assertEq(expected = tup(free()#eye) :: Nil, camerasOf(r#plan, r#items) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapPassCopyAndItemsBothFollow(): Unit \ Assert =
        let plan = Render.passPlan({ name = "p", clear = RenderTarget.LoadOp.Keep, items = placed(sceneSized(base(), 100.0, 100.0)) :: Nil } :: Nil);
        let r = FreeCamera3d.swapSceneCamera(free(), design(), plan, placed(sceneSized(base(), 100.0, 100.0)) :: Nil);
        Assert.assertEq(expected = tup(free()#eye) :: tup(free()#eye) :: Nil, camerasOf(r#plan, r#items) |> List.map(c -> tup(c#eye)))

    @Test
    def testSwapWithoutMainSceneChangesNothing(): Unit \ Assert =
        let items = placed(sceneSized(base(), 100.0, 20.0)) :: Nil;
        Assert.assertEq(expected = tup(base()#eye) :: Nil, swapped(items) |> List.map(c -> tup(c#eye)))

    def orbiting(): Annotate.State = { freeCamera = Some(Annotate.FreeCamera.Orbit(pivotAt())) | Annotate.initial() }

    def eyeOfPose(st: Annotate.State): Option[(Float64, Float64, Float64)] =
        FreeCamera3d.poseOf(st#freeCamera) |> Option.map(c -> tup(c#eye))

    @Test
    def testResetViewLeavesTheCameraMode(): Unit \ Assert =
        Assert.assertEq(expected = false, Annotate.resetView(orbiting())#freeCamera |> Option.nonEmpty)

    @Test
    def testScrubStepKeepsTheOrbitPose(): Unit \ Assert =
        let st = orbiting();
        let after = Annotate.scrubStep({ back = true, backEdge = true, fwd = false, fwdEdge = false }, 10, st);
        Assert.assertEq(expected = eyeOfPose(st), eyeOfPose(after))

    @Test
    def testJumpStepKeepsTheOrbitPose(): Unit \ Assert =
        let st = orbiting();
        let after = Annotate.jumpStep({ home = true, end = false, next = false, prev = false, play = false }, 10, st);
        Assert.assertEq(expected = eyeOfPose(st), eyeOfPose(after))

    def dragging(): Annotate.State = { dragStart = Some(Vec2.v2(3.0, 4.0)) | Annotate.initial() }

    @Test
    def testEnteringTheCameraDropsTheRectDrag(): Unit \ Assert =
        let after = FreeCamera3d.afterToggle(None, Some(Annotate.FreeCamera.Flat(flat())), dragging());
        Assert.assertEq(expected = false, Option.nonEmpty(after#dragStart))

    @Test
    def testStayingOutKeepsTheRectDrag(): Unit \ Assert =
        let after = FreeCamera3d.afterToggle(None, None, dragging());
        Assert.assertEq(expected = true, Option.nonEmpty(after#dragStart))
}
