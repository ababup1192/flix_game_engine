mod TestMeshMotion {
    use fge::{Color, Mesh3d, Scene3d, ShaderDoc, Vec3}


    def triangle(z: Float64): Mesh3d.Mesh3d =
        let pts = Vec3.v3(0.0, 0.0, z) :: Vec3.v3(1.0, 0.0, z) :: Vec3.v3(0.0, 1.0, z) :: Nil;
        Mesh3d.fromPolygons({ points = pts, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil)

    @Test
    def testAdditiveMorph(): Unit \ Assert =
        let base = triangle(0.0);
        let result = Plugin.MorphTarget.between(base, triangle(2.0)) |> Result.flatMap(t ->
            Plugin.MorphTarget.blend(base, (0.25, t) :: (0.5, t) :: Nil));
        Assert.assertEq(expected = Ok(Mesh3d.positions(triangle(1.5))), Result.map(Mesh3d.positions, result))

    @Test
    def testWrongSize(): Unit \ Assert =
        let empty = Mesh3d.fromPolygons(Nil);
        let bad = Plugin.MorphTarget.between(empty, empty) |> Result.flatMap(t -> Plugin.MorphTarget.blend(triangle(0.0), (1.0, t) :: Nil));
        Assert.assertEq(expected = true, match bad { case Err(_) => true case Ok(_) => false })

    @Test
    def testSpringTimeAndLength(): Unit \ Assert =
        let origin = Vec3.zero();
        let offset = Vec3.v3(0.0, -1.0, 0.0);
        let init = Plugin.SpringBone.start(origin, offset);
        let cfg = { gravity = Vec3.v3(4.0, 0.0, 0.0) | Plugin.SpringBone.defaults() };
        let half = s -> Plugin.SpringBone.step(cfg, 1.0 / 60.0, origin, offset, s);
        let end = Plugin.SpringBone.step(cfg, 1.0 / 30.0, origin, offset, init);
        Assert.assertEq(expected = (true, true, true), (end#tip#x > 0.0, Vec3.distanceSquared(end#tip, half(half(init))#tip) < 1.0e-16, Float64.abs(Vec3.length(end#tip) - 1.0) < 1.0e-8))

    @Test
    def testSpringReset(): Unit \ Assert =
        let p = Vec3.one();
        let z = Vec3.zero();
        let s = Plugin.SpringBone.start(p, p);
        Assert.assertEq(expected = (1.0, 0.0), (Plugin.SpringBone.step(Plugin.SpringBone.defaults(), 1.0, z, p, s)#tip#x, Plugin.SpringBone.step(Plugin.SpringBone.defaults(), 0.01, z, z, s)#tip#x))

    @Test
    def testHairMaterial(): Unit \ Assert =
        let spec = { name = "sheet", cycleRate = 0.0, bindings = Nil,
                     out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) };
        let detail = Plugin.SurfaceDetail.cards(0.32);
        let r = Scene3d.material(spec) |> Plugin.SurfaceDetail.applyTo(detail) |> Scene3d.materialFieldsOf;
        Assert.assertEq(expected = (true, true, false, 0.32, Some(detail#pbr#roughness)), (r#cutout, r#doubleSided, r#blend, r#cutoutThreshold, Option.map(a -> a#roughness, r#metallicRoughness)))

    @Test
    def testOppositeRotation(): Unit \ Assert =
        let q = Plugin.SpringBone.rotation(Vec3.v3(1.0, 0.0, 0.0), Plugin.SpringBone.start(Vec3.zero(), Vec3.v3(-1.0, 0.0, 0.0)));
        Assert.assertEq(expected = true, Float64.abs(q#w) < 1.0e-8 and Float64.abs(q#z) > 0.99)

    @Test
    def testCancelledNormalsAndUvs(): Unit \ Assert =
        let base = Mesh3d.withBoxUvs(1.0, triangle(0.0));
        let target = { positions = Vector.map(_ -> 0.0, Mesh3d.positions(base)), normals = Vector.map(n -> -n, Mesh3d.normals(base)) };
        let result = Plugin.MorphTarget.blend(base, (1.0, target) :: Nil);
        Assert.assertEq(expected = Ok((Mesh3d.normals(base), Mesh3d.uvs(base))), Result.map(m -> (Mesh3d.normals(m), Mesh3d.uvs(m)), result))

    @Test
    def testMappedCards(): Unit \ Assert =
        let spec = { name = "hair", cycleRate = 0.0, bindings = Nil,
                     out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) };
        let detail = { pbr = { metallic = 0.0, roughness = 1.0, texture = Some("lock_metallic_roughness") },
                       normal = Some({ texture = "lock_normal", strength = 0.6 }) | Plugin.SurfaceDetail.cards(0.35) };
        let r = Scene3d.material(spec) |> Plugin.SurfaceDetail.applyTo(detail) |> Scene3d.materialFieldsOf;
        Assert.assertEq(expected = (Some("lock_normal"), Some("lock_metallic_roughness")), (Option.map(n -> n#texture, r#normalMap), Option.flatMap(a -> a#texture, r#metallicRoughness)))

    /// 片方のパーツにしかない名前と共通の名前を混ぜても、共通の重みが残る。
    @Test
    def testNamedTransition(): Unit \ Assert =
        let base = triangle(0.0);
        let a = ("wide", 0.25) :: ("other", 1.0) :: Nil;
        let b = ("wide", 0.75) :: ("up", 0.5) :: Nil;
        let result = forM (
            wide <- Plugin.MorphTarget.between(base, triangle(2.0));
            lift <- Plugin.MorphTarget.between(base, triangle(1.0));
            mesh <- Plugin.MorphMixer.blend(base, List.toMap(("wide", wide) :: ("up", lift) :: Nil), Plugin.MorphMixer.transition(a, b, 0.5))
        ) yield Mesh3d.positions(mesh);
        Assert.assertEq(expected = Ok(Mesh3d.positions(triangle(1.25))), result)

    /// 保持中は閉じ切り、開閉時間を 0 に設定しても区間外で 0 に戻る。
    @Test
    def testInstantBlink(): Unit \ Assert =
        let timing = { closing = 0.0, hold = 0.125, opening = 0.0 };
        Assert.assertEq(expected = (0.0, 1.0, 1.0, 0.0),
            (Plugin.Blink.pulse(timing, -0.1), Plugin.Blink.pulse(timing, 0.0),
             Plugin.Blink.pulse(timing, 0.125), Plugin.Blink.pulse(timing, 0.2)))
}
