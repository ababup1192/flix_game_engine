mod TestRiver3d {
    def settings(speed: Float64): River3d.Current =
        { origin=Vec2.v2(-2.0,-2.0), spacing=0.125, width=33, height=33, speed=speed, rocks=Nil }

    def grid(c: River3d.Current): River3d.Grid = match River3d.build(c,36) {
        case Ok(g) => g
        case Err(e) => bug!(e)
    }

    def rock(): River3d.Grid = grid({rocks=List#{{center=Vec2.zero(),radius=0.625}} | settings(1.0)})

    @Test
    def testSolidBlocksWake(): Unit \ Assert =
        let v = River3d.velocityAt(rock(),Vec2.zero(),List#{{tail=Vec2.zero(),radius=1.0,strength=1.0,phase=0.4}});
        Assert.assertEq(expected=(0.0,0.0),(v#x,v#y))

    @Test
    def testFlowDeflectsBeforeRock(): Unit \ Assert =
        Assert.assertTrue((River3d.velocityAt(rock(),Vec2.v2(-0.75,0.375),Nil))#y > 0.0)

    @Test
    def testUniformReverse(): Unit \ Assert =
        let p = River3d.advect(grid(settings(0.5)),Vec2.zero(),Nil,-0.5);
        Assert.assertEq(expected=(-0.25,0.0),(p#x,p#y))

    @Test
    def testStillWaterOnBoundary(): Unit \ Assert =
        let v = River3d.velocityAt(grid(settings(0.0)),Vec2.v2(2.0,2.0),Nil);
        Assert.assertEq(expected=(0.0,0.0),(v#x,v#y))

    @Test
    def testInvalidCellSize(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(River3d.build({spacing=0.0 | settings(1.0)},1)))

    @Test
    def testWakeIsLocal(): Unit \ Assert =
        let g = grid(settings(0.5));
        let wake = {tail=Vec2.zero(),radius=0.5,strength=0.2,phase=0.0};
        let sample = x -> (River3d.velocityAt(g,Vec2.v2(x,0.0),wake :: Nil))#x;
        Assert.assertEq(expected=(0.5,0.7,0.5),(sample(-0.1),sample(0.0),sample(0.6)))

    @Test
    def testWakeChangesUniforms(): Unit \ Assert =
        let m = Scene3d.solidMaterial(Color.rgb(0.0,0.0,0.0));
        let wake = {tail=Vec2.zero(),radius=0.5,strength=0.2,phase=0.0};
        let fields = x -> Scene3d.materialFieldsOf(River3d.withWakes({phase=x | wake} :: Nil,m));
        Assert.assertEq(expected=Some(2.0),Map.get("wake_0_phase",(fields(2.0))#params))

    @Test
    def testLargeStepCannotCrossRock(): Unit \ Assert =
        let p = River3d.advect(rock(),Vec2.v2(-1.5,0.0),Nil,8.0);
        Assert.assertTrue(p#x < -0.625)

    @Test
    def testTraceSamplesHistoricalWake(): Unit \ Assert =
        let g = grid(settings(0.0));
        let source = t -> if (t >= 0.0) Nil else List#{{tail=Vec2.zero(),radius=1.0,strength=0.2,phase=0.0}};
        let p = River3d.trace(g,Vec2.zero(),source,-0.5,1.0,8);
        Assert.assertTrue(p#x > 0.05 and p#x < 0.11)

    @Test
    def testWakeFadesBeforeRadius(): Unit \ Assert =
        let g = grid(settings(0.25));
        let w = {tail=Vec2.zero(),radius=1.0,phase=0.2,strength=0.8};
        let v = River3d.velocityAt(g,Vec2.v2(0.999,0.0),w :: Nil);
        Assert.assertTrue(v#x >= 0.25 and v#x < 0.25001)
}
