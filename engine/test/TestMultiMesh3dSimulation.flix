// 見た目の仕事の宣言を持つ MultiMesh3d（MultiMesh3d.Internal）: 置き換える前は空に見える・出口の置き換えは体の数と境界を宣言から作る・
// CPU で解いた置き換えは fallbackCount 体。
mod TestMultiMesh3dSimulation {
    def box(): Mesh3d.Bounds = { min = Vec3.v3(-3.0, -3.0, 7.0), max = Vec3.v3(3.0, 3.0, 13.0) }

    def bird(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-0.15, 0.0, -0.2) :: Vec3.v3(0.15, 0.0, -0.2) :: Vec3.v3(0.0, 0.0, 0.3) :: Nil, color = Color.rgb(0.9, 0.8, 0.3) } :: Nil)

    def flock(count: Int32, fallback: Int32): Simulation3d.Simulation3d[Simulation3d.Elements] =
        Simulation3d.Internal.make("birds", Simulation3d.Internal.flockPreset(Simulation3d.Internal.defaultFlockRules()), count, box(), 0.0)
            |> Simulation3d.Internal.mapFields(f -> { fallbackCount = fallback | f })

    def declared(): MultiMesh3d.MultiMesh3d = MultiMesh3d.Internal.withSimulation(bird(), flock(64, 64))

    @Test
    def testDeclarationHasNoBodiesYet(): Unit \ Assert =
        Assert.assertEq(expected = (0, 0, true), (MultiMesh3d.countOf(declared()), Vector.length(MultiMesh3d.fieldsOf(declared())#transforms),
                                                  Option.nonEmpty(MultiMesh3d.Internal.simulationOf(declared()))))

    @Test
    def testPlainMultiMeshHasNoDeclaration(): Unit \ Assert =
        Assert.assertEq(expected = false, Option.nonEmpty(MultiMesh3d.Internal.simulationOf(MultiMesh3d.build(bird(), 4, _ -> Mat4.identity()))))

    @Test
    def testExternalInstancesCountsTheZeros(): Unit \ Assert =
        let mm = MultiMesh3d.Internal.asExternalInstances(Vector.repeat(64 * 12, 0.0), declared());
        Assert.assertEq(expected = 64, MultiMesh3d.countOf(mm))

    @Test
    def testExternalInstancesBoundsCoverTheDeclaredBox(): Unit \ Assert =
        let mm = MultiMesh3d.Internal.asExternalInstances(Vector.repeat(64 * 12, 0.0), declared());
        match MultiMesh3d.fieldsOf(mm)#bounds {
            case Some(b) => Assert.assertEq(expected = true, b#min#z < 7.0 and b#max#z > 13.0 and b#min#x < -3.0 and b#max#x > 3.0)
            case None => Assert.assertEq(expected = true, false)
        }

    @Test
    def testExternalInstancesWithoutZerosHasNoBounds(): Unit \ Assert =
        let mm = MultiMesh3d.Internal.asExternalInstances(Vector.empty(), declared());
        Assert.assertEq(expected = (0, true), (MultiMesh3d.countOf(mm), Option.isEmpty(MultiMesh3d.fieldsOf(mm)#bounds)))

    @Test
    def testSolveOnCpuMakesFallbackCountBodies(): Unit \ Assert =
        let solved = MultiMesh3d.Internal.solveOnCpu(MultiMesh3d.Internal.withSimulation(bird(), flock(64, 16)));
        Assert.assertEq(expected = (16, false), (MultiMesh3d.countOf(solved), Option.nonEmpty(MultiMesh3d.Internal.simulationOf(solved))))
}
