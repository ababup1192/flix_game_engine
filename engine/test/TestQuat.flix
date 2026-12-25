// Quat の合成・逆・ベクトルの回転・向きから向きへの回転
mod TestQuat {

    def a(): Quat.Quat = Quat.normalized({ x = 0.1, y = 0.2, z = 0.3, w = 0.9 })
    def b(): Quat.Quat = Quat.normalized({ x = -0.4, y = 0.1, z = 0.2, w = 0.7 })
    def v(): Vec3.Vec3 = Vec3.v3(1.1, -0.7, 0.3)

    def near(p: Vec3.Vec3, q: Vec3.Vec3, eps: Float64): Bool = Vec3.length(Vec3.sub(p, q)) <= eps

    /// 合成は、b で回してから a で回すのと同じ
    @Test
    def testMulAppliesTheRightSideFirst(): Unit \ Assert =
        Assert.assertTrue(near(Quat.rotate(Quat.mul(a(), b()), v()), Quat.rotate(a(), Quat.rotate(b(), v())), 1.0e-12))

    /// 合成の行列は、行列の積と同じ
    @Test
    def testMulMatchesMat4(): Unit \ Assert =
        Assert.assertTrue(near(Mat4.apply(Quat.toMat4(Quat.mul(a(), b())), v()), Mat4.apply(Mat4.mul(Quat.toMat4(a()), Quat.toMat4(b())), v()), 1.0e-12))

    /// rotate は toMat4 を掛けるのと同じ
    @Test
    def testRotateMatchesMat4(): Unit \ Assert =
        Assert.assertTrue(near(Quat.rotate(a(), v()), Mat4.apply(Quat.toMat4(a()), v()), 1.0e-12))

    /// 逆の回転で元へ戻る
    @Test
    def testInverseUndoesTheRotation(): Unit \ Assert =
        Assert.assertTrue(near(Quat.rotate(Quat.inverse(a()), Quat.rotate(a(), v())), v(), 1.0e-12))

    /// 長さの違う 2 つの向きをつなぐ
    @Test
    def testRotationArcTurnsAToB(): Unit \ Assert =
        let goal = Vec3.v3(-20.0, 90.0, 50.0);
        Assert.assertTrue(near(Quat.rotate(Quat.rotationArc(v(), goal), Vec3.normalized(v())), Vec3.normalized(goal), 1.0e-12))

    /// 同じ向きと、長さ 0 では回さない
    @Test
    def testRotationArcOfSameOrZeroIsIdentity(): Unit \ Assert =
        let still = q -> near(Quat.rotate(q, v()), v(), 1.0e-12);
        Assert.assertTrue(still(Quat.rotationArc(v(), Vec3.mul(v(), 3.0))) and still(Quat.rotationArc(Vec3.zero(), v())) and still(Quat.rotationArc(v(), Vec3.zero())))

    /// 真逆でも、どの向きからでも b に着く
    @Test
    def testRotationArcHandlesOpposite(): Unit \ Assert =
        let ways = Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Vec3.v3(0.0, 0.0, -1.0) :: Vec3.normalized(Vec3.v3(1.0, 1.0, 1.0)) :: Vec3.normalized(v()) :: Nil;
        Assert.assertEq(expected = 0, ways |> List.count(p -> not near(Quat.rotate(Quat.rotationArc(p, Vec3.mul(p, -1.0)), p), Vec3.mul(p, -1.0), 1.0e-12)))

    /// 真逆の手前でも b に着く（真逆とみなす幅は 1.5e-5 rad ほど）
    @Test
    def testRotationArcNearOpposite(): Unit \ Assert =
        let from2 = Vec3.v3(0.0, 0.0, 1.0);
        let goal = e -> Vec3.v3(Num.sin(e), 0.0, 0.0 - Num.cos(e));
        Assert.assertEq(expected = 0, List#{1.0e-3, 1.0e-4, 1.0e-5, 1.0e-6, 1.0e-7, 1.0e-9}
            |> List.count(e -> not near(Quat.rotate(Quat.rotationArc(from2, goal(e)), from2), goal(e), 2.0e-5)))

    /// JVM と wasm で同じ値になる口の、値のビット
    @Test
    def testMulBits(): Unit \ Assert =
        let q = Quat.mul(a(), b());
        Assert.assertEq(expected = (-0.34335803011158084, 0.11036508110729384, 0.588613765905567, 0.7235044205922595), (q#x, q#y, q#z, q#w))

    @Test
    def testRotateBits(): Unit \ Assert =
        let p = Quat.rotate(a(), v());
        Assert.assertEq(expected = (1.2999999999999998, 0.09999999999999998, -0.3), (p#x, p#y, p#z))

    @Test
    def testRotationArcBits(): Unit \ Assert =
        let q = Quat.rotationArc(v(), Vec3.v3(-0.2, 0.9, 0.5));
        Assert.assertEq(expected = (-0.44133925445652794, -0.43422087938464854, 0.6050618811097562, 0.5005716835879772), (q#x, q#y, q#z, q#w))

    /// 垂直な向きは、どの向きに対しても長さ 1 で垂直
    @Test
    def testAnyPerpendicular(): Unit \ Assert =
        let ways = Vec3.v3(5.0, 0.0, 0.0) :: Vec3.v3(0.0, -2.0, 0.0) :: Vec3.v3(0.0, 0.0, 0.1) :: v() :: Nil;
        Assert.assertEq(expected = 0, ways |> List.count(p -> {
            let q = Vec3.anyPerpendicular(p);
            Float64.abs(Vec3.length(q) - 1.0) > 1.0e-12 or Float64.abs(Vec3.dot(p, q)) > 1.0e-12
        }))
}
