mod TestPluginProfileMesh {
    use Plugin.ProfileMesh
    use fge::{Color, Mesh3d, Vec3}

    def outward(face: Mesh3d.Polygon): Bool =
        let points = List.toVector(face#points);
        let a = Vector.get(0, points);
        let b = Vector.get(1, points);
        let c = Vector.get(2, points);
        let normal = Vec3.cross(Vec3.sub(b, a), Vec3.sub(c, a));
        Vector.length(points) == 3 and Vec3.dot(normal, a) > 0.0

    @Test
    def testBothPolesAndRepeatedRing(): Unit \ Assert =
        let shape = (-1.0, 0.0) :: (0.0, 1.0) :: (0.0, 1.0) :: (1.0, 0.0) :: Nil;
        let faces = ProfileMesh.revolve(shape, 8, Color.rgb8(120, 30, 40));
        Assert.assertEq(expected = (16, true), (List.length(faces), List.forAll(outward, faces)))

    @Test
    def testLoftClosesSeamAcrossOffsetSections(): Unit \ Assert =
        let u = Vec3.v3(2.0, 0.0, 0.0);
        let v = Vec3.v3(0.0, 0.0, 1.0);
        let bottom = { center = Vec3.v3(0.0, -1.0, 0.0), u = u, v = v };
        let top = { center = Vec3.v3(0.2, 1.0, 0.0), u = Vec3.mul(u, 0.5), v = v };
        let faces = ProfileMesh.loft(bottom :: top :: Nil, 2, Color.rgb8(60, 80, 120));
        Assert.assertEq(expected = (6, true), (List.length(faces), List.forAll(outward, faces)))

    @Test
    def testNoSurfaceAlongTheAxis(): Unit \ Assert =
        let shape = (0.0, 0.0) :: (1.0, -1.0) :: Nil;
        Assert.assertEq(expected = 0, List.length(ProfileMesh.revolve(shape, 8, Color.rgb8(120, 30, 40))))
}
