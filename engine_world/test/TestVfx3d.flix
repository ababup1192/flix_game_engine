mod TestVfx3d {
    def asset(): String =
        "{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"fire\",\"layers\":[{\"id\":\"glow\",\"kind\":\"light\",\"start\":0.5,\"life\":1,\"offset\":[1,0,0],\"range\":4,\"intensity\":[[0,1],[1,3]]}]},{\"id\":\"dust\",\"layers\":[{\"id\":\"puffs\",\"kind\":\"particles\",\"life\":2,\"count\":4,\"rate\":2,\"particleLife\":0.75}]}]}"

    def playerWith(seed: Int32): Vfx3d.Player =
        match Vfx3dDoc.parse(asset()) {
            case Err(why) => bug!(why)
            case Ok(spec) => Vfx3d.prepare(spec, { id = "placed", position = Vec3.v3(3.0, 0.0, 0.0), rotation = Vec3.zero(), seed = seed }, Nil)
        }

    @Test
    def testLayerTimePlacementAndSolo(): Unit \ Assert =
        let p = playerWith(11);
        let sample = t -> Vfx3d.sampleAt(p, t, Some("glow"));
        let clocks = List#{ -0.1, 0.49, 0.5, 1.0, 1.499, 1.5, 2.0 };
        Assert.assertEq(expected = List#{0,0,1,1,1,0,0}, List.map(t -> List.length((sample(t))#pointLights), clocks));
        let probes = s -> List.map(light -> (light#position#x, light#intensity), s#pointLights);
        Assert.assertEq(expected = List#{(4.0, 2.0)}, probes(sample(1.0)));
        Assert.assertEq(expected = probes(sample(1.0)), probes(Vfx3d.sampleAt(p, 1.0, Some("fire"))));
        Assert.assertEq(expected = probes(sample(1.0)), probes(Vfx3d.sampleAt(p, 1.0, None)));
        Assert.assertEq(expected = 0, List.length((sample(1.0))#instances))

    @Test
    def testBirthsCanBeSampledInReverse(): Unit \ Assert =
        let p = playerWith(11);
        let count = t -> List.length((Vfx3d.sampleAt(p, t, Some("dust")))#instances);
        Assert.assertEq(expected = List#{0,2,1,2,1,1,0},
            List.map(count, List#{2.0,1.5,1.25,0.5,0.49,0.0,-0.1}))

    @Test
    def testSoloKeepsParticleTransforms(): Unit \ Assert =
        let p = playerWith(11);
        let positions = (placed, filter) -> Vfx3d.sampleAt(placed, 0.6, filter)#instances
            |> List.map(item -> Mat4.asRows(Scene3d.instanceFieldsOf(item)#world));
        let full = positions(p, None);
        Assert.assertEq(expected = full, positions(p, Some("puffs")));
        Assert.assertEq(expected = full, positions(p, Some("dust")));
        Assert.assertEq(expected = full, positions(playerWith(11), None))

    @Test
    def testSeedAndBirthPosition(): Unit \ Assert =
        let text = "{\"version\":1,\"duration\":3,\"groups\":[{\"id\":\"g\",\"layers\":[{\"id\":\"sparks\",\"kind\":\"particles\",\"life\":3,\"count\":1,\"particleLife\":2,\"spread\":[1,1,1],\"path\":{\"travel\":[30,0,0]}}]}]}";
        let p = match Vfx3dDoc.parse(text) {
            case Err(why) => bug!(why)
            case Ok(spec) => Vfx3d.prepare(spec, { id = "seed-vector", position = Vec3.zero(), rotation = Vec3.zero(), seed = 0 }, Nil)
        };
        let xyz = Vfx3d.sampleAt(p, 1.0, None)#instances |> List.map(item -> {
            let at = Mat4.apply(Scene3d.instanceFieldsOf(item)#world, Vec3.zero());
            (Num.floorInt(at#x*1000000.0),Num.floorInt(at#y*1000000.0),Num.floorInt(at#z*1000000.0))
        });
        Assert.assertEq(expected = List#{(-162108,-325407,808359)}, xyz)

    @Test
    def testInvalidAssetsFailAtomically(): Unit \ Assert =
        let examples = List#{
            "{\"version\":2,\"duration\":1,\"groups\":[]}",
            "{\"version\":1,\"duration\":1,\"unexpected\":0,\"groups\":[]}",
            "{\"version\":1,\"duration\":1,\"groups\":[{\"id\":\"a\",\"layers\":[{\"id\":\"a\",\"kind\":\"light\",\"life\":1}]}]}",
            "{\"version\":1,\"duration\":1,\"groups\":[{\"id\":\"a\",\"layers\":[{\"id\":\"b\",\"kind\":\"light\",\"life\":2}]}]}"
        };
        Assert.assertEq(expected = List#{true,true,true,true}, List.map(text -> match Vfx3dDoc.parse(text) {
            case Err(_) => true
            case Ok(_) => false
        }, examples))

    def motionPlayer(kind: String, fields: String): Vfx3d.Player =
        let json = "{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"g\",\"layers\":[{\"id\":\"one\",\"life\":2,\"kind\":\"" + kind + "\"," + fields + "}]}]}";
        match Vfx3dDoc.parse(json) {
            case Err(why) => bug!(why)
            case Ok(s) => Vfx3d.prepare(s,{id = "motion",seed = 73,position = Vec3.zero(),rotation = Vec3.zero()},Nil)
        }

    def firstOf(s: Vfx3d.Sample): Scene3d.InstanceFields = match s#instances {
        case obj :: _ => Scene3d.instanceFieldsOf(obj)
        case Nil => bug!("expected an active layer")
    }

    def sampleCell(values: Vector[Float64], i: Int32): Float64 =
        match List.drop(i,Vector.toList(values)) { case x :: _ => x case Nil => bug!("vertex cell out of range") }

    @Test
    def testBentRibbonHandlesStationaryRow(): Unit \ Assert =
        let p = motionPlayer("ribbon","\"segments\":4,\"width\":1,\"path\":{\"travel\":[1,0,0]},\"centerOffset\":[[0,[0,0,0]],[0.25,[-0.25,1,0]],[0.5,[-0.5,1,0]],[0.75,[-0.75,1,0]],[1,[-1,2,0]]]");
        let m = firstOf(Vfx3d.sampleAt(p,0.5,None))#mesh;
        let n = Mesh3d.normals(m);
        let points = Mesh3d.positions(m);
        Assert.assertTrue(Float64.abs(sampleCell(n,12) - 1.0) < 1.0e-6 and Float64.abs(sampleCell(points,13)-1.0) < 1.0e-6)

    @Test
    def testRibbonTwistUsesSpatialU(): Unit \ Assert =
        let p = motionPlayer("ribbon","\"segments\":4,\"width\":[[0,0],[1,1]],\"path\":{\"travel\":[1,0,0]},\"twist\":[[0,0],[1,12.566370614359172]]");
        let n = Mesh3d.normals(firstOf(Vfx3d.sampleAt(p,0.75,None))#mesh);
        Assert.assertTrue(sampleCell(n,1) < -0.99 and sampleCell(n,7) > 0.99 and sampleCell(n,25) < -0.99)

    @Test
    def testZeroVelocityUsesAxisAndSpinIsLocal(): Unit \ Assert =
        let p = motionPlayer("particles","\"alignment\":\"velocity\",\"axis\":[0,-1,0],\"width\":1,\"angularVelocity\":[0,0,3.141592653589793]");
        let direction = t -> Mat4.applyDir(firstOf(Vfx3d.sampleAt(p,t,None))#world,Vec3.v3(0.0,1.0,0.0));
        Assert.assertTrue(direction(0.0)#y < -0.999 and direction(0.5)#x < -0.999 and direction(0.0)#y < -0.999)

    @Test
    def testParticleMaterialParametersScrubAndSolo(): Unit \ Assert =
        let p = motionPlayer("particles","\"count\":2,\"rate\":2,\"material\":{\"out\":{\"kind\":\"fill\",\"shade\":{\"kind\":\"solid\",\"color\":\"#ffff00\"},\"alpha\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"param\",\"name\":\"vfxParticleRandom\"},\"b\":{\"kind\":\"param\",\"name\":\"vfxParticleAge\"}}}}");
        let values = (t, solo) -> Vfx3d.sampleAt(p,t,solo)#instances |> List.map(obj -> {
            let m = match Scene3d.instanceFieldsOf(obj)#material { case Some(v) => v case None => bug!("expected material") };
            let params = Scene3d.materialFieldsOf(m)#params;
            (Map.get("vfxParticleRandom",params),Map.get("vfxParticleAge",params))
        });
        let a = values(1.0,None);
        let b = values(0.75,Some("g"));
        Assert.assertEq(expected = a,values(1.0,Some("one")));
        Assert.assertEq(expected = List.map(fst,a),List.map(fst,b));
        match a {
            case (Some(r0),Some(age0)) :: (Some(r1),Some(age1)) :: Nil =>
                Assert.assertTrue(r0 >= 0.0 and r0 < 1.0 and r1 >= 0.0 and r1 < 1.0 and r0 != r1 and age0 == 0.5 and Float64.abs(age1-1.0/3.0)<1.0e-7)
            case _ => bug!("expected both params on both births")
        }
}
