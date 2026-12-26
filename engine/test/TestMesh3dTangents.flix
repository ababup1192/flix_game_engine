/// 頂点のタンジェントの値。式どおりに 1 つずつ書いた計算と、最後のビットまで同じになる。
mod TestMesh3dTangents {
    type alias Shape = { positions = Vector[Float64], normals = Vector[Float64], uvs = Vector[Float64], indices = Vector[Int32] }

    def vertices(): Int32 = 240

    def random(k: Int32, column: Int32): Float64 = Noise.hash2Unit(k, column, 41) * 2.0 - 1.0

    // 頂点を共有し、uv の潰れた三角形・同じ頂点を 2 度使う三角形・どの三角形も使わない頂点・真上を向く法線が混ざる形。
    def mixedShape(): Shape =
        let n = vertices();
        let normalAt = k ->
            if (Int32.modulo(k, 5) == 0) Vec3.v3(0.0, 1.0, 0.0)
            else if (Int32.modulo(k, 5) == 1) Vec3.v3(-1.0, 0.0, 0.0)
            else Vec3.normalized(Vec3.v3(random(k, 4), random(k, 5), random(k, 6) + 2.0));
        let part = (v: Vec3.Vec3, c: Int32) -> if (c == 0) v#x else if (c == 1) v#y else v#z;
        let used = n - 20;
        let corner = (t, c) -> Int32.modulo(t * 7 + c * (if (Int32.modulo(t, 11) == 0) 0 else 13) + (t * t) / 3, used);
        { positions = Vector.init(at -> random(at / 3, Int32.remainder(at, 3)) * 5.0, n * 3),
          normals = Vector.init(at -> part(normalAt(at / 3), Int32.remainder(at, 3)), n * 3),
          uvs = Vector.init(at -> if (Int32.modulo(at / 2, 9) < 3) 0.25 else random(at / 2, 7 + Int32.remainder(at, 2)), n * 2),
          indices = Vector.init(at -> corner(at / 3, Int32.remainder(at, 3)), 400 * 3) }

    def tangentsOf(shape: Shape): Vector[Float64] =
        let arrays = { positions = shape#positions, normals = shape#normals, colors = Vector.map(_ -> 1.0, shape#positions), indices = shape#indices, skin = None };
        match Mesh3d.fromArrays(arrays) |> Result.flatMap(Mesh3d.withUvs(shape#uvs)) {
            case Ok(mesh) => Mesh3d.tangents(mesh) |> Option.getWithDefault(Vector.empty())
            case Err(why) => bug!("TestMesh3dTangents: ${why}")
        }

    def at3(k: Int32, v: Vector[Float64]): Vec3.Vec3 = Vec3.v3(Vector.get(k * 3, v), Vector.get(k * 3 + 1, v), Vector.get(k * 3 + 2, v))

    // 三角形 1 つの (u が増える向き, v が増える向き)。uv が潰れていれば None。
    def faceAxes(shape: Shape, i0: Int32, i1: Int32, i2: Int32): Option[(Vec3.Vec3, Vec3.Vec3)] =
        let uv = (k, c) -> Vector.get(k * 2 + c, shape#uvs);
        let e1 = Vec3.sub(at3(i1, shape#positions), at3(i0, shape#positions));
        let e2 = Vec3.sub(at3(i2, shape#positions), at3(i0, shape#positions));
        let du1 = uv(i1, 0) - uv(i0, 0);
        let dv1 = uv(i1, 1) - uv(i0, 1);
        let du2 = uv(i2, 0) - uv(i0, 0);
        let dv2 = uv(i2, 1) - uv(i0, 1);
        let det = du1 * dv2 - du2 * dv1;
        if (Float64.abs(det) < 1.0e-12) None
        else Some((Vec3.mul(Vec3.sub(Vec3.mul(e1, dv2), Vec3.mul(e2, dv1)), 1.0 / det), Vec3.mul(Vec3.sub(Vec3.mul(e2, du1), Vec3.mul(e1, du2)), 1.0 / det)))

    def expectedAt(shape: Shape, k: Int32): List[Float64] =
        let corner = (t, c) -> Vector.get(t * 3 + c, shape#indices);
        let (t, b) = List.range(0, Vector.length(shape#indices) / 3) |> List.foldLeft((sums, face) ->
            List.range(0, 3) |> List.foldLeft((acc, c) ->
                if (corner(face, c) != k) acc
                else match faceAxes(shape, corner(face, 0), corner(face, 1), corner(face, 2)) {
                    case Some((tangent, bitangent)) => (Vec3.add(fst(acc), tangent), Vec3.add(snd(acc), bitangent))
                    case None => acc
                }, sums), (Vec3.zero(), Vec3.zero()));
        let n = at3(k, shape#normals);
        let ortho = Vec3.sub(t, Vec3.mul(n, Vec3.dot(n, t)));
        let side = if (Float64.abs(n#y) < 0.9) Vec3.v3(0.0, 1.0, 0.0) else Vec3.v3(1.0, 0.0, 0.0);
        let unit = if (Vec3.length(ortho) < 1.0e-12) Vec3.normalized(Vec3.cross(side, n)) else Vec3.normalized(ortho);
        let w = if (Vec3.dot(Vec3.cross(n, unit), Vec3.mul(b, -1.0)) < 0.0) -1.0 else 1.0;
        unit#x :: unit#y :: unit#z :: w :: Nil

    def bitsOf(v: Vector[Float64]): Int64 = ContentHash.combineFloat64s(v, ContentHash.start())

    @Test
    def testMatchesTheFormulaToTheLastBit(): Unit \ Assert =
        let shape = mixedShape();
        let expected = List.range(0, vertices()) |> List.flatMap(k -> expectedAt(shape, k)) |> List.toVector;
        let actual = tangentsOf(shape);
        Assert.assertEq(expected = (expected, bitsOf(expected)), (actual, bitsOf(actual)))

    /// 比べる形に、潰れた uv・使われない頂点・向きの違う w が本当に入っている。
    @Test
    def testTheShapeCoversTheSpecialCases(): Unit \ Assert =
        let shape = mixedShape();
        let corner = (t, c) -> Vector.get(t * 3 + c, shape#indices);
        let flat = List.range(0, 400) |> List.count(t -> Option.isEmpty(faceAxes(shape, corner(t, 0), corner(t, 1), corner(t, 2))));
        let unused = List.range(0, vertices()) |> List.count(k -> not Vector.memberOf(k, shape#indices));
        let sides = List.range(0, vertices()) |> List.map(k -> Vector.get(k * 4 + 3, tangentsOf(shape))) |> List.toSet;
        Assert.assertEq(expected = (true, true, Set#{-1.0, 1.0}), (flat > 10 and flat < 390, unused >= 20, sides))
}
