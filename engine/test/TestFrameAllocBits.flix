// 割り当てを減らして書き換えた計算（Texture3d.srgbToLinear・Scene3d.worldBoundsOf と blendOrderOf）が、書き換える前の式と
// ビットまで同じ値を返すかの前後比べ。書き換える前の式はここに写して残す（plans の frame-alloc）。
mod TestFrameAllocBits {
    import java.lang.Double

    def bitsOf(x: Float64): Int64 = Double.doubleToRawLongBits(x)

    // ── srgbToLinear（Float64.pow のレコードの口から Math.pow を直に呼ぶ形へ） ──

    /// 書き換える前の srgbToLinear（0.04045・12.92・0.055・2.4 は Texture3d の srgbEdge・srgbSlope・srgbOffset・srgbGamma と同じ数）。
    def oldSrgbToLinear(s: Float64): Float64 =
        if (s <= 0.04045) s / 12.92
        else Float64.pow({ base = (s + 0.055) / (1.0 + 0.055) }, 2.4)

    /// 0〜1 を 4096 段に刻んだ点・境目の前後・負・1 を超える値・NaN・−0.0 で、新しい式と古い式の生のビットが同じ。
    @Test
    def testSrgbToLinearKeepsBits(): Unit \ Assert =
        let steps = List.range(0, 4097) |> List.map(k -> Int32.toFloat64(k) / 4096.0);
        let edges = 0.04045 :: 0.040449999999999996 :: 0.04045000000000001 :: 1.0 :: 0.0 :: -0.0 :: -0.5 :: 1.0000000000000002 :: 1.7 :: 25.0 :: (0.0 / 0.0) :: Nil;
        let bad = List.append(steps, edges) |> List.filter(s -> bitsOf(Texture3d.srgbToLinear(s)) != bitsOf(oldSrgbToLinear(s)));
        Assert.assertEq(expected = Nil, bad |> List.map(Float64.toString))

    // ── worldBoundsOf（cornersOf・List.map(Mat4.apply)・boundsOfPoints から、角を展開した形へ） ──

    /// 書き換える前の worldBoundsOfFields（骨の無い物だけを渡す）。
    def oldWorldBounds(r: Scene3d.InstanceFields): Option[Mesh3d.Bounds] =
        if (Mesh3d.vertexCount(r#mesh) == 0) None
        else Some(Mesh3d.boundsOfPoints(Mesh3d.cornersOf(Mesh3d.bounds(r#mesh)) |> List.map(Mat4.apply(r#world))))

    /// 書き換える前の drawCenterOf。
    def oldDrawCenter(r: Scene3d.InstanceFields): Vec3.Vec3 =
        oldWorldBounds(r)
            |> Option.map(b -> Vec3.mul(Vec3.add(b#min, b#max), 0.5))
            |> Option.getWithDefault(Mat4.apply(r#world, Vec3.zero()))

    /// 決まった種から作る数の列（線形合同法）。値は −3〜3 のほか、0・−0・±1・NaN・とても大きい / 小さい数を混ぜる。
    def numbersFrom(seed: Int64, n: Int32): List[Float64] =
        let step = (s: Int64) -> s * 6364136223846793005i64 + 1442695040888963407i64;
        let pick = (s: Int64) -> {
            let k = Int64.remainder(Int64.abs(s / 8589934592i64), 16i64);
            let u = Int64.toFloat64(Int64.remainder(Int64.abs(s / 2048i64), 1000000i64)) / 1000000.0;
            if (k == 0i64) 0.0
            else if (k == 1i64) -0.0
            else if (k == 2i64) 1.0
            else if (k == 3i64) -1.0
            else if (k == 4i64) 0.0 / 0.0
            else if (k == 5i64) 1.0e300
            else if (k == 6i64) -1.0e-300
            else u * 6.0 - 3.0
        };
        List.range(0, n) |> List.foldLeft((acc, _) -> {
            let (s, xs) = acc;
            let next = step(s);
            (next, pick(next) :: xs)
        }, (seed, Nil)) |> snd |> List.reverse

    def matrixFrom(seed: Int64): Mat4.Mat4 =
        match Mat4.ofColumns(List.toVector(numbersFrom(seed, 16))) {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    /// 3 点の面 1 枚の形（境界の角が点の座標そのものになる）。
    def meshOf(a: Vec3.Vec3, b: Vec3.Vec3, c: Vec3.Vec3): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = a :: b :: c :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    /// 境界に −0.0・0・負・大きな値を含む形。
    def meshes(): List[Mesh3d.Mesh3d] =
        meshOf(Vec3.v3(-1.0, -1.0, -1.0), Vec3.v3(1.0, -1.0, -1.0), Vec3.v3(1.0, 1.0, 1.0)) ::
        meshOf(Vec3.v3(-0.0, 0.0, -0.0), Vec3.v3(0.0, -0.0, 0.0), Vec3.v3(-0.0, -0.0, 0.0)) ::
        meshOf(Vec3.v3(-2.5, 0.125, 3.0), Vec3.v3(7.0, -0.0, 1.0e10), Vec3.v3(0.3, 0.7, -4.0)) :: Nil

    def boundsBits(b: Option[Mesh3d.Bounds]): Option[List[Int64]] =
        b |> Option.map(x -> bitsOf(x#min#x) :: bitsOf(x#min#y) :: bitsOf(x#min#z) :: bitsOf(x#max#x) :: bitsOf(x#max#y) :: bitsOf(x#max#z) :: Nil)

    /// 300 個の行列（NaN・−0.0 を含む）× 3 つの形で、新しい worldBoundsOf と古い式の 6 つの値の生のビットが同じ。
    @Test
    def testWorldBoundsKeepsBits(): Unit \ Assert =
        let cases = List.range(0, 300) |> List.flatMap(k -> meshes() |> List.map(mesh -> Scene3d.meshInstance(mesh, matrixFrom(Int32.toInt64(k) + 17i64))));
        let bad = cases |> List.filter(i -> boundsBits(Scene3d.worldBoundsOf(i)) != boundsBits(oldWorldBounds(Scene3d.instanceFieldsOf(i))));
        Assert.assertEq(expected = 0, List.length(bad))

    /// 回転・鏡映・拡大の行列でも、新しい worldBoundsOf と古い式の生のビットが同じ。
    @Test
    def testWorldBoundsKeepsBitsForRotations(): Unit \ Assert =
        let mats = Mat4.rotateY(0.7) :: Mat4.rotateX(-1.3) :: Mat4.scale(Vec3.v3(-1.0, 2.0, -0.5)) ::
                   Mat4.mul(Mat4.translate(Vec3.v3(3.0, -0.0, 2.0)), Mat4.rotateZ(2.1)) :: Mat4.identity() :: Nil;
        let cases = mats |> List.flatMap(m -> meshes() |> List.map(mesh -> Scene3d.meshInstance(mesh, m)));
        let bad = cases |> List.filter(i -> boundsBits(Scene3d.worldBoundsOf(i)) != boundsBits(oldWorldBounds(Scene3d.instanceFieldsOf(i))));
        Assert.assertEq(expected = 0, List.length(bad))

    /// 半透明の物の並べ替え（blendOrderOf）が、古い drawCenterOf で並べた順と同じ（NaN・同じ距離を含む 120 個）。
    @Test
    def testBlendOrderKeepsOrder(): Unit \ Assert =
        let xs = List.range(0, 120) |> List.map(k -> (k, Scene3d.meshInstance(List.nth(Int32.remainder(k, 3), meshes()) |> Option.getWithDefault(meshOf(Vec3.zero(), Vec3.zero(), Vec3.zero())),
                                                                          matrixFrom(Int32.toInt64(k) * 31i64 + 5i64))));
        let eye = Vec3.v3(0.5, -1.0, 2.0);
        let now = Scene3d.blendOrderOf(eye, p -> Scene3d.instanceFieldsOf(snd(p)), xs) |> List.map(fst);
        let before = xs |> Sort.sortStableBy(p -> 0.0 - Vec3.distanceSquared(oldDrawCenter(Scene3d.instanceFieldsOf(snd(p))), eye)) |> List.map(fst);
        Assert.assertEq(expected = before, now)
}
