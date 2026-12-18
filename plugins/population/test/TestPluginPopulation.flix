mod TestPluginPopulation {
    use Plugin.Population
    use fge::{Mat4, Color, Mesh3d, Mesh3dShapes, MultiMesh3d, Scene3d, Vec3}

    def moving(motion: Population.Motion): MultiMesh3d.Animation[Float64] =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        Population.animate({mesh = mesh, material = Scene3d.emissiveMaterial(white, 1.2),
            count = 257, place = _ -> Population.at(Vec3.zero()), color = _ -> white,
            motion = motion, bob = None})

    def convoy(seconds: Float64): MultiMesh3d.Animation[Float64] =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        let line = Population.loopBetween(Vec3.v3(10.0, 0.0, 0.0), Vec3.v3(2.0, 0.0, 0.0), 4, seconds);
        Population.animate({+mesh = mesh, +material = Scene3d.emissiveMaterial(white, 1.2), +color = _ -> white | line})

    @Test
    def testLoopAlongWrapsNegativeTimeAndPreservesColors(): Unit \ Assert =
        let white = Color.rgb(1.0,1.0,1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0,1.0,1.0), white));
        let sample = Population.loopAlong({mesh=mesh, material=Scene3d.emissiveMaterial(white,1.0),
            count=2, seconds=4.0, color=i -> Color.rgb(Int32.toFloat64(i),0.0,0.0),
            pose=u -> Mat4.translate(Vec3.v3(u,0.0,0.0))});
        let mm = MultiMesh3d.fieldsOf(sample(-1.0));
        Assert.assertEq(expected=(0.75,0.25,1.0), (Vector.get(3,mm#transforms),Vector.get(15,mm#transforms),
            MultiMesh3d.colorAt(mm#colors,1)#r))

    @Test
    def testConvoyWrapsOnlyTheLeadingInstance(): Unit \ Assert =
        let rows = MultiMesh3d.fieldsOf(convoy(8.0)(2.0))#transforms;
        Assert.assertEq(expected = (8.0, 6.0, 4.0, 10.0), (Vector.get(3,rows), Vector.get(15,rows), Vector.get(27,rows), Vector.get(39,rows)))

    @Test
    def testZeroDurationKeepsSpacing(): Unit \ Assert =
        Assert.assertEq(expected = 4.0, Vector.get(39, MultiMesh3d.fieldsOf(convoy(0.0)(10.0))#transforms))

    @Test
    def testShuttleReturnsAlongTheSamePath(): Unit \ Assert =
        let sample = moving(Population.Motion.Shuttle(Vec3.v3(8.0, 0.0, 0.0), 0.5));
        let x = t -> Vector.get(3, MultiMesh3d.fieldsOf(sample(t))#transforms);
        Assert.assertEq(expected = (0.0, 4.0, 8.0, 4.0, 0.0), (x(0.0), x(0.5), x(1.0), x(1.5), x(2.0)))

    @Test
    def testLoopReusesGpuMotionAcrossBlocks(): Unit \ Assert =
        let sample = moving(Population.Motion.Loop(Vec3.v3(8.0, 0.0, 0.0), 0.5));
        let next = sample(1.0);
        let fields = MultiMesh3d.Backend.blocksOf(next);
        let x = t -> Vector.get(3, MultiMesh3d.fieldsOf(sample(t))#transforms);
        let last = Vector.get(256 * 12 + 3, MultiMesh3d.fieldsOf(next)#transforms);
        Assert.assertEq(expected = (257, true, true, 4.0, 0.0, true),
            (MultiMesh3d.countOf(next), Option.isEmpty(fields#cpuMotion), Option.isEmpty(fields#bounds), x(1.0), x(2.0), last == x(1.0)))

    @Test
    def testIndependentOffsetsAndTransform(): Unit \ Assert =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white));
        let sample = Population.animate({mesh = mesh, material = Scene3d.emissiveMaterial(white, 1.2),
            count = 2, color = _ -> white,
            place = i -> {rotation = Vec3.v3(0.0, 1.5707963267948966, 0.0), scale = 2.0,
                phase = if (i == 0) 0.0 else 30000.5, bobPhase = 0.25 | Population.at(Vec3.zero())},
            motion = Population.Motion.Loop(Vec3.v3(8.0, 0.0, 0.0), 0.5),
            bob = Some({amplitude = 3.0, frequency = 1.0})});
        let group = sample(0.0);
        let rows = MultiMesh3d.fieldsOf(group)#transforms;
        Assert.assertTrue(Option.isEmpty(MultiMesh3d.Backend.blocksOf(group)#cpuMotion) and
            Vector.get(3, rows) == 0.0 and Vector.get(15, rows) == 4.0 and
            Vector.get(7, rows) > 2.99 and Vector.get(19, rows) > 2.99 and
            Float64.abs(Vector.get(2, rows)) > 1.99)
}
