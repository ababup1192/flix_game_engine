mod TestPluginBreakable3d {
    use Plugin.Breakable3d
    use fge::{Collider3d, Joint3d, PhysicsWorld3d, RigidBody3d, Vec3}

    @Test
    def testOnlyOverloadBreaksInstantly(): Unit \ Assert =
        let s = { limit = 25.0, duration = 0.0 };
        Assert.assertTrue(not Breakable3d.step(s, 25.0, 0.01, 0.0)#broken);
        Assert.assertTrue(Breakable3d.step(s, -25.1, 0.01, 0.0)#broken)

    @Test
    def testOverloadMustContinue(): Unit \ Assert =
        let s = { limit = 4.0, duration = 0.5 };
        let a = Breakable3d.step(s, 8.0, 0.25, 0.0);
        let b = Breakable3d.step(s, 0.0, 0.25, a#elapsed);
        Assert.assertTrue(not a#broken and not b#broken and b#elapsed == 0.0);
        Assert.assertTrue(not Breakable3d.step(s, -8.0, 0.25, b#elapsed)#broken);
        Assert.assertTrue(Breakable3d.step(s, -8.0, 0.25, a#elapsed)#broken)

    /// 60 Hz で 0.1 秒はちょうど 6 刻み。浮動小数点の丸めで 7 刻みにならない。
    @Test
    def testDurationAtSixtyHz(): Unit \ Assert =
        let settings = { limit = 5.0, duration = 0.1 };
        let fifth = Breakable3d.step(settings, 10.0, 1.0 / 60.0, 4.0 / 60.0);
        let sixth = Breakable3d.step(settings, 10.0, 1.0 / 60.0, fifth#elapsed);
        Assert.assertEq(expected = (false, true), (fifth#broken, sixth#broken))

    /// 質量 1 kg の球を長さ 1 m のロープで 2 個つるす。静止荷重はそれぞれ約 9.8 N。
    def suspended(): PhysicsWorld3d.PhysicsWorld3d =
        PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 0.01)
        |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.zero(), Collider3d.sphere(0.1)))
        |> PhysicsWorld3d.insert(2, RigidBody3d.dynamic(Vec3.v3(0.0, -1.0, 0.0), Collider3d.sphere(0.1)) |> RigidBody3d.withMass(1.0))
        |> PhysicsWorld3d.insert(3, RigidBody3d.fixed(Vec3.v3(2.0, 0.0, 0.0), Collider3d.sphere(0.1)))
        |> PhysicsWorld3d.insert(4, RigidBody3d.dynamic(Vec3.v3(2.0, -1.0, 0.0), Collider3d.sphere(0.1)) |> RigidBody3d.withMass(1.0))
        |> PhysicsWorld3d.insertJoint(20, Joint3d.rope(1, 2, 1.0))
        |> PhysicsWorld3d.insertJoint(10, Joint3d.rope(3, 4, 1.0))

    /// 2 本とも 2 刻み連続で超過したときだけ解除し、イベントは id 昇順で 1 回だけ返す。
    @Test
    def testSimultaneousBreakOnlyOnce(): Unit \ Assert =
        let settings = { limit = 5.0, duration = 0.02 };
        let state = Breakable3d.empty() |> Breakable3d.watch(20, settings) |> Breakable3d.watch(10, settings);
        let first = Breakable3d.update(0.01, PhysicsWorld3d.step(suspended()), state);
        let second = Breakable3d.update(0.01, PhysicsWorld3d.step(first#world), first#state);
        let third = Breakable3d.update(0.01, PhysicsWorld3d.step(second#world), second#state);
        Assert.assertEq(expected = (Nil, List#{10, 20}, Nil, true, true),
            (first#broken, second#broken, third#broken, Vector.isEmpty(PhysicsWorld3d.jointReactions(second#world)),
             Option.isEmpty(Breakable3d.watchOf(10, second#state))))

    /// 外部から解除した 20 は通知せず除外する。10 は設定を差し替えてから監視を外しても残る。
    @Test
    def testRemovedAndUnwatched(): Unit \ Assert =
        let settings = { limit = 5.0, duration = 0.02 };
        let state = Breakable3d.empty() |> Breakable3d.watch(10, settings) |> Breakable3d.watch(20, settings);
        let first = Breakable3d.update(0.01, PhysicsWorld3d.step(suspended()), state);
        let replaced = Breakable3d.watch(10, settings, first#state);
        let w = first#world |> PhysicsWorld3d.removeJoint(20) |> PhysicsWorld3d.step;
        let result = Breakable3d.update(0.01, w, Breakable3d.unwatch(10, replaced));
        Assert.assertEq(expected = (Some(0.0), Nil, true, true, false),
            (Option.map(item -> item#elapsed, Breakable3d.watchOf(10, replaced)), result#broken,
             Option.isEmpty(Breakable3d.watchOf(20, result#state)), Option.isEmpty(Breakable3d.watchOf(10, result#state)),
             Option.isEmpty(PhysicsWorld3d.jointOf(10, result#world))))

    /// セーブ復元後は測定を再開するまで加算しない。5 N を超えた 10 だけが 2 刻み目に切れる。
    @Test
    def testRestoreWaitsForMeasurement(): Unit \ Assert =
        let state = Breakable3d.empty()
            |> Breakable3d.watch(10, { limit = 5.0, duration = 0.02 })
            |> Breakable3d.watch(20, { limit = 50.0, duration = 0.0 });
        let first = Breakable3d.update(0.01, PhysicsWorld3d.step(suspended()), state);
        let saved = match Breakable3d.watchOf(10, first#state) {
            case Some(item) => item
            case _ => bug!("missing watch")
        };
        let w = match PhysicsWorld3d.fromBytes(PhysicsWorld3d.toBytes(first#world)) {
            case Ok(world) => world
            case _ => bug!("invalid snapshot")
        };
        let loaded = Breakable3d.update(0.01, w, Breakable3d.restore(10, saved, Breakable3d.unwatch(10, first#state)));
        let result = Breakable3d.update(0.01, PhysicsWorld3d.step(loaded#world), loaded#state);
        Assert.assertEq(expected = (Nil, Some(0.01), List#{10}, Some(0.0)),
            (loaded#broken, Option.map(item -> item#elapsed, Breakable3d.watchOf(10, loaded#state)),
             result#broken, Option.map(item -> item#elapsed, Breakable3d.watchOf(20, result#state))))
}
