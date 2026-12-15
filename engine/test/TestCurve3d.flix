mod TestCurve3d {
    def mesh(shape: Curve3d.Shape): Mesh3d.Mesh3d =
        match Curve3d.build(shape, Color.rgb(1.0, 1.0, 1.0)) {
            case Err(e) => bug!("${e}")
            case Ok(m) => m
        }

    def triple(xs: Vector[Float64], i: Int32): Vec3.Vec3 =
        Vec3.v3(Vector.get(i * 3, xs), Vector.get(i * 3 + 1, xs), Vector.get(i * 3 + 2, xs))

    def check(m: Mesh3d.Mesh3d, triangles: Int32): Unit \ Assert =
        Assert.assertEq(expected = triangles, Mesh3d.triangleCount(m));
        let n = i -> triple(Mesh3d.normals(m), i);
        let p = i -> triple(Mesh3d.positions(m), i);
        let index = i -> Vector.get(i, Mesh3d.indices(m));
        Vector.range(0, Mesh3d.vertexCount(m)) |> Vector.forEach(i ->
            Assert.assertEq(expected = 100000, Num.roundInt(Vec3.length(n(i)) * 100000.0)));
        Vector.range(0, triangles) |> Vector.forEach(i -> {
            let a = index(i * 3);
            let b = index(i * 3 + 1);
            let c = index(i * 3 + 2);
            let f = Vec3.cross(Vec3.sub(p(b), p(a)), Vec3.sub(p(c), p(a)));
            Assert.assertEq(expected = true, Vec3.dot(f, n(a)) > 0.0 and Vec3.dot(f, n(b)) > 0.0 and Vec3.dot(f, n(c)) > 0.0)
        })

    @Test
    def testTorusSeams(): Unit \ Assert =
        let m = mesh(Curve3d.Shape.Torus({radius = 2.0, thickness = 0.3, segments = 16, sides = 8}));
        check(m, 256);
        let uv = Option.getWithDefault(Vector#{}, Mesh3d.uvs(m));
        Assert.assertEq(expected = 0.0, Vector.get(0, uv));
        Assert.assertEq(expected = 1.0, Vector.get(32, uv));
        Assert.assertEq(expected = 1.0, Vector.get(273, uv));
        List.forEach(a -> Vector.range(0, 3) |> Vector.forEach(i -> {
            Assert.assertEq(expected = Vector.get(i, a), Vector.get(48 + i, a));
            Assert.assertEq(expected = Vector.get(i, a), Vector.get(408 + i, a))
        }), Mesh3d.positions(m) :: Mesh3d.normals(m) :: Nil)

    @Test
    def testSweepAndTube(): Unit \ Assert =
        let path = Vector#{Vec3.zero(), Vec3.v3(0.0, 1.0, 0.0), Vec3.v3(1.0, 1.0, 0.0), Vec3.v3(1.0, 1.0, 1.0)};
        check(mesh(Curve3d.Shape.Tube({path = path, radius = 0.1, sides = 12})), 72);
        let rect = Vector#{{x = -0.1, y = -0.1}, {x = 0.1, y = -0.1}, {x = 0.1, y = 0.1}, {x = -0.1, y = 0.1}};
        check(mesh(Curve3d.Shape.Sweep({path = path, up = Vec3.v3(1.0, 0.0, 0.0), section = rect})), 24)

    @Test
    def testLoftTaper(): Unit \ Assert =
        let ring = (r, z) -> Vector#{Vec3.v3(r, 0.0, z), Vec3.v3(0.0, r, z), Vec3.v3(-r, 0.0, z), Vec3.v3(0.0, -r, z)};
        let m = mesh(Curve3d.Shape.Loft({sections = Vector#{ring(2.0, 0.0), ring(1.5, 1.0), ring(1.0, 2.0)}}));
        check(m, 16);
        let normal = i -> triple(Mesh3d.normals(m), i);
        Assert.assertEq(expected = true, (normal(5))#z > 0.0);
        Assert.assertEq(expected = (normal(5))#x, (normal(9))#x);
        Assert.assertEq(expected = 1.0, (triple(Mesh3d.positions(m), 10))#x)

    @Test
    def testRoundedBoxAndPoles(): Unit \ Assert =
        check(mesh(Curve3d.Shape.RoundedBox({size = Vec3.one(), radius = 0.2, steps = 2})), 300);
        let profile = Vector#{{x = 0.0, y = -1.0}, {x = 1.0, y = 0.0}, {x = 0.0, y = 1.0}};
        check(mesh(Curve3d.Shape.Lathe({profile = profile, segments = 12})), 24)

    @Test
    def testBadShapes(): Unit \ Assert =
        let rejected = shape -> match Curve3d.build(shape, Color.rgb(1.0, 1.0, 1.0)) {
            case Err(_) => true
            case Ok(_) => false
        };
        let tube = path -> Curve3d.Shape.Tube({path = path, radius = 1.0, sides = 8});
        let z = Vec3.zero();
        let loft = rows -> Curve3d.Shape.Loft({sections = rows});
        let row = Vector#{z, Vec3.v3(1.0, 0.0, 0.0), Vec3.v3(0.0, 1.0, 0.0)};
        Assert.assertEq(expected = true, rejected(loft(Vector#{})));
        Assert.assertEq(expected = true, rejected(loft(Vector#{row, Vector#{z}})));
        Assert.assertEq(expected = true, rejected(loft(Vector#{row, row})));
        let turn = profile -> Curve3d.Shape.Lathe({profile = profile, segments = 12});
        Assert.assertEq(expected = true, rejected(turn(Vector#{{x = 1.0, y = 1.0}, {x = 1.0, y = 0.0}})));
        Assert.assertEq(expected = true, rejected(turn(Vector#{{x = 1.0, y = 0.0}, {x = 1.0, y = 0.5}, {x = 1.0, y = 0.25}, {x = 1.0, y = 0.5}})));
        Assert.assertEq(expected = true, rejected(tube(Vector#{z, z})));
        Assert.assertEq(expected = true, rejected(tube(Vector#{z, Vec3.one(), z})));
        Assert.assertEq(expected = true, rejected(Curve3d.Shape.Torus({segments = 2147483647, sides = 32, radius = 1.0, thickness = 0.1})));
        Assert.assertEq(expected = true, rejected(Curve3d.Shape.RoundedBox({size = Vec3.one(), radius = 0.51, steps = 3})))

    @Test
    def testSurfaceFields(): Unit \ Assert =
        let d = SurfaceField.roundedRectSdf(0.5);
        let height = SurfaceField.bevel(d, 0.1);
        let at = (f, u) -> ShaderEval.evalField(f, {x = u, y = 0.5}, 0.0);
        Assert.assertEq(expected = -0.5, at(d, 0.5));
        Assert.assertEq(expected = 0.0, at(height, 0.0));
        Assert.assertEq(expected = 1.0, at(height, 0.5));
        let grain = SurfaceField.brushed(ShaderDoc.Axis.U, 6);
        Assert.assertEq(expected = 5000, Num.roundInt(at(grain, 1.0) * 10000.0))
}
