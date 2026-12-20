mod TestPluginPhysicsGrab3d {
    use Plugin.PhysicsGrab3d
    use fge::{PhysicsWorld3d, RigidBody3d, Collider3d, Vec3, Quat, Num}

    def sphere(): PhysicsWorld3d.PhysicsWorld3d =
        let ball = RigidBody3d.dynamic(Vec3.v3(1.0, 0.0, 0.0), Collider3d.sphere(0.5))
            |> RigidBody3d.withMass(1.0);
        PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 0.01) |> PhysicsWorld3d.insert(3, ball)

    def body(w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.BodyState =
        match PhysicsWorld3d.bodyOf(3, w) {
            case Some(b) => b
            case None => bug!("missing body")
        }

    @Test
    def testRotationAndForceCap(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.0, 0.0, 1.0), Num.pi() / 2.0);
        let w = sphere() |> PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.SetPose(3, Vec3.v3(1.0, 0.0, 0.0), q) :: Nil);
        let anchor = PhysicsGrab3d.localPoint(Vec3.v3(1.0, 0.5, 0.0), body(w));
        Assert.assertTrue(Vec3.distanceSquared(anchor, Vec3.v3(0.5, 0.0, 0.0)) < 1.0e-10);
        let s = { stiffness = 100.0, damping = 10.0, maxForce = 20.0 };
        let edit = PhysicsGrab3d.pull(s, Vec3.v3(2.0, 0.5, 0.0), anchor, body(w));
        let b = body(PhysicsWorld3d.updateBodies(edit :: Nil, w));
        Assert.assertTrue(Float64.abs(b#linearVelocity#x - 0.2) < 1.0e-8);
        Assert.assertTrue(Float64.abs(b#angularVelocity#z + 1.0) < 1.0e-8)

    @Test
    def testDampingUsesPointVelocity(): Unit \ Assert =
        let s = { stiffness = 10.0, damping = 2.0, maxForce = 50.0 };
        let spin = Vec3.v3(0.0, 0.0, 4.0);
        let w = sphere() |> PhysicsWorld3d.updateBodies(PhysicsWorld3d.BodyUpdate.SetVelocity(3, Vec3.zero(), spin) :: Nil);
        let anchor = Vec3.v3(0.0, 0.5, 0.0);
        let target = Vec3.v3(1.0, 0.5, 0.0);
        let edit = PhysicsGrab3d.pull(s, target, anchor, body(w));
        let b = body(PhysicsWorld3d.updateBodies(edit :: Nil, w));
        Assert.assertTrue(Float64.abs(b#linearVelocity#x - 0.04) < 1.0e-8);
        let follow = PhysicsGrab3d.pullWithVelocity(s, target, Vec3.v3(-2.0, 0.0, 0.0), anchor, body(w));
        Assert.assertTrue(body(PhysicsWorld3d.updateBodies(follow :: Nil, w))#angularVelocity#z == 4.0)
}
