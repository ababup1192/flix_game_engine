mod TestCine3d {
    @Test
    def testAimAndSpan(): Unit \ Assert =
        let a = Vec3.v3(3.0,2.0,1.0);
        List.forEach(b -> {
            let m = Cine3d.span(a,b,0.2);
            Assert.assertTrue(Vec3.length(Vec3.sub(Mat4.apply(m,Vec3.v3(0.0,0.0,1.0)),b)) < 1.0e-6);
            let cam = Cine3d.camera({ eye = a, focus = b, roll = 0.0, fov = 1.0 },0.0);
            Assert.assertTrue(Vec3.dot(Camera3d.forward(cam),Vec3.normalized(Vec3.sub(b,a))) > 0.99999)
        }, Vec3.v3(-2.0,6.0,0.0) :: Vec3.v3(3.0,-1.0,1.0) :: Nil)

    @Test
    def testBlendRollTakesShortArc(): Unit \ Assert =
        let a = { eye = Vec3.zero(), focus = Vec3.v3(0.0,0.0,1.0), fov = 1.0, roll = 3.0 };
        let mid = Cine3d.blend(a,{ roll = -3.0, fov = 0.5 | a },0.5);
        Assert.assertEq(expected = 0.75,mid#fov);
        Assert.assertTrue(Float64.abs(mid#roll - Num.pi()) < 1.0e-6)

    @Test
    def testImpulseWindow(): Unit \ Assert =
        Assert.assertEq(expected = 0.0,Cine3d.impulse(-0.1,0.2,1.0));
        Assert.assertEq(expected = 0.0,Cine3d.impulse(0.2,0.2,1.0));
        Assert.assertEq(expected = 0.5,Cine3d.ease(1.0,3.0,2.0))
}
