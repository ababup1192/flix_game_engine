mod TestVfx3dVolume {
    @Test
    def testWebGpuMaterialSelectionAndParameters(): Unit \ Assert =
        let frame = Vfx3d.sampleAt(player(4),0.75,None);
        let target = scene(-4.0);
        let m = {source = "test", steps = 32, parameters = List.toVector(1.25 :: Nil)};
        let gpu = Vfx3d.applyToWithWebGpuVolumes(frame,target,Map.singleton("fog",m));
        let fallback = Vfx3d.applyToWithWebGpuVolumes(frame,target,Map.empty());
        let rows = List.map(v -> (v#language == Scene3d.RayLanguage.Wgsl,v#time,Vector.toList(v#parameters)),gpu#rayVolumes);
        Assert.assertEq(expected = ((true,0.75,1.25 :: 0.0 :: 0.0 :: 0.0 :: 0.0 :: 0.0 :: 0.0 :: 0.0 :: Nil) :: Nil,true,true),
            (rows,List.isEmpty(gpu#instances),not List.isEmpty(fallback#instances)))

    @Test
    def testSharedVolumeMaterialUsesRegisteredId(): Unit \ Assert =
        let json = "{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"scene\",\"layers\":[{\"kind\":\"volume\",\"id\":\"first\",\"materialId\":\"fog\",\"life\":2},{\"kind\":\"volume\",\"id\":\"second\",\"materialId\":\"fog\",\"life\":2}]}]}";
        let spec = match Vfx3dDoc.parse(json) { case Ok(value) => value case Err(error) => bug!(error) };
        let effect = Vfx3d.prepare(spec,{id = "room", position = Vec3.zero(), rotation = Vec3.zero(), seed = 13},Nil);
        let materials = Map.singleton("fog",{source = "test", steps = 16, parameters = List.toVector(Nil)});
        let drawn = Vfx3d.applyToWithWebGpuVolumes(Vfx3d.sampleAt(effect,0.75,None),scene(-4.0),materials);
        Assert.assertEq(expected = (Ok(()),Err("WebGPU volume 'first': unknown materialId 'fog'"),2,2),
            (Vfx3d.validateWebGpuVolumes(spec,Set.singleton("fog")),Vfx3d.validateWebGpuVolumes(spec,Set.empty()),
             List.length(drawn#rayVolumes),Set.size(List.toSet(List.map(v -> v#seed,drawn#rayVolumes)))))

    def player(slices: Int32): Vfx3d.Player =
        withField(slices,(_p,t) -> {density = 1.0+t, emission = 0.5})

    def withField(slices: Int32, field: Vfx3dVolume.Field): Vfx3d.Player =
        let text = "{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"all\",\"layers\":[{\"id\":\"fog\",\"kind\":\"volume\",\"life\":2,\"size\":[2,2,2],\"resolution\":2,\"slices\":${slices}}]}]}";
        let spec = match Vfx3dDoc.parse(text) {case Err(why) => bug!(why) case Ok(s) => s};
        let fields = Map.singleton("fog",field);
        Vfx3d.prepareWithVolumes(spec,{id = "test", position = Vec3.zero(), rotation = Vec3.zero(), seed = 0},Nil,fields)

    def scene(z: Float64): Scene3d.Scene3dCmd =
        Scene3d.scene(Camera3d.camera(Vec3.v3(0.0,1.0,z),0.0,0.0,0.7),Vec2.v2(100.0,100.0))

    def transmission(p: Vfx3d.Player, seconds: Float64, z: Float64): Float64 =
        let items = Vfx3d.applyTo(Vfx3d.sampleAt(p,seconds,None),scene(z))#instances;
        List.foldLeft((t,item) -> {
            let mesh = Scene3d.instanceFieldsOf(item)#mesh;
            let values = Option.getWithDefault(Vector.empty(),Mesh3d.uvs(mesh));
            t * (1.0 - unsafe OutOfBounds { values[8] })
        },1.0,items)

    @Test
    def testChangingSliceCountPreservesIntegratedDensity(): Unit \ Assert =
        let a = transmission(player(4),0.0,-4.0);
        let b = transmission(player(12),0.0,-4.0);
        Assert.assertTrue(Float64.abs(a - 0.1353352832366) < 1.0e-10);
        Assert.assertTrue(Float64.abs(b - a) < 1.0e-10)

    @Test
    def testCameraInsideAndBehind(): Unit \ Assert =
        let p = player(8);
        Assert.assertTrue(Float64.abs(transmission(p,0.0,0.0) - 0.4065696597406) < 1.0e-10);
        Assert.assertEq(expected = 1.0,transmission(p,0.0,2.0))

    @Test
    def testNonfiniteFieldSamplesAreTransparent(): Unit \ Assert =
        let p = withField(4,(pos,_) -> if (pos#x == 0.0) {density = 0.0/0.0, emission = 1.0}
            else if (pos#x > 0.0) {density = 1.0, emission = 1.0/0.0}
            else {density = 1.0, emission = 1.0});
        let items = Vfx3d.applyTo(Vfx3d.sampleAt(p,0.5,None),scene(-4.0))#instances;
        Assert.assertTrue(not List.isEmpty(items));
        Assert.assertEq(expected = 1.0,transmission(p,0.5,-4.0))

    @Test
    def testSeekAndEmissionOverride(): Unit \ Assert =
        let p = player(4);
        let first = transmission(p,0.25,-4.0);
        let later = transmission(p,1.5,-4.0);
        Assert.assertTrue(later < first);
        Assert.assertEq(expected = first,transmission(p,0.25,-4.0));
        let sample = Vfx3d.sampleAt(p,1.0,Some("fog"));
        let emissions = s -> List.map(v -> v#emission,s#volumes);
        Assert.assertEq(expected = 2.0 :: Nil,emissions(Vfx3d.withVolumeEmission("fog",2.0,sample)));
        Assert.assertEq(expected = 0.0 :: Nil,emissions(Vfx3d.withVolumeEmission("other",2.0,sample)));
        Assert.assertTrue(List.isEmpty(Vfx3d.sampleAt(p,2.0,None)#volumes))

    @Test
    def testRayMaterialPreservesSliceFallbackAndLocalClock(): Unit \ Assert =
        let spec = match Vfx3dDoc.parse("{\"version\":1,\"duration\":2,\"groups\":[{\"id\":\"effect\",\"layers\":[{\"id\":\"gas\",\"kind\":\"volume\",\"start\":0.25,\"life\":1.5,\"size\":[2,3,2]},{\"id\":\"smoke\",\"kind\":\"volume\",\"life\":2,\"slices\":4,\"resolution\":8}]}]}") {
            case Err(why) => bug!(why)
            case Ok(s) => s
        };
        let placement = {id = "shot", position = Vec3.zero(), rotation = Vec3.zero(), seed = 1};
        let p = Vfx3d.prepare(spec,placement,Nil);
        let target = Scene3d.scene(Camera3d.camera(Vec3.v3(0.0,0.5,-4.0),0.0,0.0,0.7),Vec2.v2(64.0,64.0));
        let materials = Map.singleton("gas",{source = "field", steps = 999});
        let capture = (time,solo) -> {
            let frame = Vfx3d.sampleAt(p,time,solo) |> Vfx3d.withVolumeEmission("gas",0.75);
            let drawn = Vfx3d.applyToWithRayVolumes(frame,target,materials);
            (List.map(v -> (v#name,v#time,v#emission,v#steps,v#high#y),drawn#rayVolumes),not List.isEmpty(drawn#instances))
        };
        let hit = t -> ("shot/gas",t,0.75,192,3.0) :: Nil;
        Assert.assertEq(expected = ((hit(0.75),true),(hit(0.25),false),(Nil,true),(Nil,false)),
            (capture(1.0,None),capture(0.5,Some("gas")),capture(0.5,Some("smoke")),capture(1.75,Some("gas"))))
}
