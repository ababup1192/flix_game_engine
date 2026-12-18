mod TestRoute {
    use Plugin.{Population, Sweep}
    use fge::{Color, Mat4, Mesh3d, Mesh3dShapes, MultiMesh3d, Scene3d, Vec3}

    @Test
    def testConvoyUsesDistanceAcrossUnequalSegments(): Unit \ Assert =
        let path = (Vec3.zero(), 0.2) :: (Vec3.v3(2.0,0.0,0.0), 0.2) :: (Vec3.v3(2.0,0.0,6.0), 0.2) :: Nil;
        let white = Color.rgb(1.0,1.0,1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0,1.0,1.0),white));
        let result = Option.map(route -> {
            let sample = Population.loopAlong({mesh=mesh, material=Scene3d.emissiveMaterial(white,1.0),
                count=2, seconds=8.0, color=_ -> white, pose=u -> Mat4.translate(route#at(u)#position)});
            let rows = t -> MultiMesh3d.fieldsOf(sample(t))#transforms;
            let pos = (t,i) -> (Vector.get(12*i+3,rows(t)),Vector.get(12*i+11,rows(t)));
            (pos(1.0,0),pos(1.0,1),pos(4.0,1),pos(8.0,0))
        }, Sweep.route(path,1));
        Assert.assertEq(expected=Some(((1.0,0.0),(2.0,3.0),(0.0,0.0),(0.0,0.0))), result)
}
