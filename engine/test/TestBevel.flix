mod TestBevel {
    def cube(): List[Mesh3d.Polygon] =
        Mesh3dShapes.box(Vec3.v3(2.0, 2.0, 2.0), Color.rgb(1.0, 1.0, 1.0))

    @Test
    def cubeHasClosedCornersAndOutwardFaces(): Unit \ Assert =
        let faces = Mesh3dShapes.bevel(0.1, cube());
        Assert.assertTrue(List.length(faces) == 54);
        Assert.assertTrue(List.forAll(p -> match p#points {
            case a :: b :: c :: _ => Vec3.dot(a, Vec3.cross(Vec3.sub(b, a), Vec3.sub(c, a))) > 0.0
            case _ => false
        }, faces))

    @Test
    def openMeshAndZeroWidthAreUnchanged(): Unit \ Assert =
        Assert.assertTrue(List.length(Mesh3dShapes.bevel(0.1, List.take(5, cube()))) == 5);
        Assert.assertTrue(List.length(Mesh3dShapes.bevel(0.0, cube())) == 6)
}
