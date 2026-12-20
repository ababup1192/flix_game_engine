mod TestPluginJointBuilder3d {
    use Plugin.JointBuilder3d
    use fge::{PhysicsWorld3d, RigidBody3d, Collider3d, Vec3, Joint3d}

    @Test
    def testLabelsAndEndpoints(): Unit \ Assert =
        let make = (a, b) -> (a, b);
        Assert.assertEq(expected = (7, 8) :: (8, 9) :: (9, 10) :: Nil, JointBuilder3d.chain(7, 3, make));
        Assert.assertTrue(List.isEmpty(JointBuilder3d.chain(7, 0, make)));
        Assert.assertTrue(List.isEmpty(JointBuilder3d.chain(2147483646, 2, make)))

    @Test
    def testInsertsInOrder(): Unit \ Assert =
        let empty = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 1.0 / 60.0);
        let bodies = List.foldLeft((w, i) -> {
            let pos = Vec3.v3(Int32.toFloat64(i), 1.0, 0.0);
            PhysicsWorld3d.insert(i, RigidBody3d.dynamic(pos, Collider3d.sphere(0.2)), w)
        }, empty, List.range(10, 13));
        let links = JointBuilder3d.chain(10, 2, (a, b) -> Joint3d.distance(a, b, 1.0));
        let world = JointBuilder3d.insert(20, links, bodies);
        let endpoints = id -> PhysicsWorld3d.jointOf(id, world) |> Option.map(j -> (j#a, j#b));
        Assert.assertEq(expected = Some((10, 11)), endpoints(20));
        Assert.assertEq(expected = Some((11, 12)), endpoints(21));
        Assert.assertEq(expected = None, endpoints(22))
}
