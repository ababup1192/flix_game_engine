// App.addPhysics3d（遊びの時計で貯めた固定刻みで PhysicsWorld3d を進める）

mod TestAppPhysics3d {

    pub enum Play
    enum Halt { case Menu }

    type alias World = { physics = PhysicsWorld3d.PhysicsWorld3d, play = Clock.Clock[Play], paused = Bool }

    def stepSeconds(): Float64 = 1.0 / 60.0

    /// 床なしで高さ 100 m から落とす球（id 10）。
    def worldWith(step: Float64): World =
        { physics = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), step)
              |> PhysicsWorld3d.insert(10, RigidBody3d.dynamic(Vec3.v3(0.0, 100.0, 0.0), Collider3d.sphere(0.2))),
          play = Clock.start(), paused = false }

    def appWith(fixedDt: Float64): App.App[World, {}] =
        App.make(worldWith(fixedDt))
            |> App.withFixedStep(fixedDt)
            |> App.addClock({ clockOf = w -> w#play, withClock = (c, w) -> { play = c | w },
                              paceOf = w -> Clock.paceOf(if (w#paused) Clock.Run.Paused(Halt.Menu) else Clock.Run.Running) })
            |> App.addPhysics3d({ physicsOf = w -> w#physics, withPhysics = (p, w) -> { physics = p | w }, clockOf = w -> w#play })

    @Test
    def testHooksForEveryPhysicsTick(): Unit \ Assert =
        let dt = 0.02;
        let shift = (x, w) -> { physics = PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.Translate(10 :: Nil, Vec3.v3(x, 0.0, 0.0)) :: Nil, w#physics) | w };
        let app = App.make(worldWith(dt)) |> App.withFixedStep(dt)
            |> App.addClock({ clockOf = w -> w#play, withClock = (c, w) -> { play = c | w },
                              paceOf = _ -> Clock.paceOf(Clock.Run.Running) })
            |> App.addPhysics3dWith({ physicsOf = w -> w#physics, withPhysics = (p, w) -> {physics = p | w}, clockOf = w -> w#play },
               { before = (h, w) -> shift(h, w), after = (prev, w) -> shift(if (PhysicsWorld3d.stateHash(prev) != PhysicsWorld3d.stateHash(w#physics)) 1.0 else 0.0, w) });
        let (endWorld, _) = frames(3, dt * 2.0, app, (worldWith(dt), App.freshStepState()));
        Assert.assertTrue(Float64.abs(Vector.get(0, PhysicsWorld3d.bodies(endWorld#physics))#position#x - 6.12) < 1.0e-8)

    def frameOf(dt: Float64): App.Frame = { dt = dt | App.emptyFrame() }

    def frames(n: Int32, dt: Float64, a: App.App[World, {}], start: (World, App.StepState)): (World, App.StepState) =
        List.range(0, n) |> List.foldLeft((acc, _) -> {
            let (w, s) = acc;
            App.advanceFrame(a, frameOf(dt), s, w)
        }, start)

    def heightOf(w: World): Float64 =
        PhysicsWorld3d.bodies(w#physics) |> Vector.toList |> List.map(b -> b#position#y) |> List.head |> Option.getWithDefault(0.0)

    /// 1/60 秒のフレームを 60 回流すと、物理はちょうど 60 刻み進む（落差は離散の式 g·h²·N(N+1)/2・N = 240・約 4.9205 m）。
    @Test
    def testSixtyFramesSixtySteps(): Unit \ Assert =
        let (w, _) = frames(60, 1.0 / 60.0, appWith(stepSeconds()), (worldWith(stepSeconds()), App.freshStepState()));
        let h = stepSeconds() / 4.0;
        Assert.assertTrue(Float64.abs(heightOf(w) - (100.0 - 9.8 * h * h * 240.0 * 241.0 / 2.0)) < 1.0e-6)

    /// 遊びの時計が止まっている間は、物理は進まない。
    @Test
    def testPausedClockStopsPhysics3d(): Unit \ Assert =
        let (w, _) = frames(60, 1.0 / 60.0, appWith(stepSeconds()), ({ paused = true | worldWith(stepSeconds()) }, App.freshStepState()));
        Assert.assertEq(expected = 100.0, heightOf(w))
}
