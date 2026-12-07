// Mesh3dShapes（箱・円柱・円錐・床の板・transformed）: 閉じていて（各辺がちょうど 2 面で共有される）外向きで、
// 大きさが引数どおりなことを、数ではなく性質で確かめる。期待値の箱は size (2, 4, 6) と手で出せる角。
mod TestMesh3dShapes {

    def gray(): Color = Color.rgb(0.5, 0.5, 0.5)

    def r1000(f: Float64): Int32 = Num.roundInt(f * 1000.0)

    def mm(v: Vec3.Vec3): (Int32, Int32, Int32) = (r1000(v#x), r1000(v#y), r1000(v#z))

    def sampleBox(): List[Mesh3d.Polygon] = Mesh3dShapes.box(Vec3.v3(2.0, 4.0, 6.0), gray())

    def sampleCylinder(): List[Mesh3d.Polygon] = Mesh3dShapes.cylinder(1.0, 0.5, 2.0, 6, gray())

    def sampleCone(): List[Mesh3d.Polygon] = Mesh3dShapes.cone(1.0, 2.0, 5, gray())

    /// 多角形の先頭の 3 点の外積（外から見て時計回りなら外を向く）。
    def normalOf(p: Mesh3d.Polygon): Vec3.Vec3 = match p#points {
        case a :: b :: c :: _ => Vec3.cross(Vec3.sub(b, a), Vec3.sub(c, a))
        case _ => Vec3.zero()
    }

    def centroidOf(p: Mesh3d.Polygon): Vec3.Vec3 =
        Vec3.mul(List.foldLeft(Vec3.add, Vec3.zero(), p#points), 1.0 / Int32.toFloat64(List.length(p#points)))

    /// どの面も、法線が center → 面の重心の向きと同じ側を向く。
    def isOutwardFrom(center: Vec3.Vec3, polys: List[Mesh3d.Polygon]): Bool =
        List.forAll(p -> Vec3.dot(normalOf(p), Vec3.sub(centroidOf(p), center)) > 0.0, polys)

    /// 辺（向きを問わない・mm の頂点 2 つ）を全部の面から集めた列。
    def edgeKeysOf(polys: List[Mesh3d.Polygon]): List[((Int32, Int32, Int32), (Int32, Int32, Int32))] =
        List.flatMap(p -> {
            let pts = List.map(mm, p#points);
            let following = List.append(List.drop(1, pts), List.take(1, pts));
            List.zip(pts, following) |> List.map(pair -> {
                let (a, b) = pair;
                if (a < b) (a, b) else (b, a)
            })
        }, polys)

    def isClosed(polys: List[Mesh3d.Polygon]): Bool =
        let edges = edgeKeysOf(polys);
        List.forAll(e -> List.count(x -> x == e, edges) == 2, edges)

    def boundsMm(polys: List[Mesh3d.Polygon]): ((Int32, Int32, Int32), (Int32, Int32, Int32)) =
        let b = Mesh3d.bounds(Mesh3d.fromPolygons(polys));
        (mm(b#min), mm(b#max))

    // ════════════════════════════════════════════════════════════════════
    // box
    // ════════════════════════════════════════════════════════════════════

    /// 箱は 6 面で、どの辺もちょうど 2 面が共有する。
    @Test
    def testBoxIsClosedWithSixFaces(): Unit \ Assert =
        Assert.assertEq(expected = (6, true), (List.length(sampleBox()), isClosed(sampleBox())))

    /// 箱の面は全部、原点から外を向く。
    @Test
    def testBoxFacesPointOutward(): Unit \ Assert =
        Assert.assertEq(expected = true, isOutwardFrom(Vec3.zero(), sampleBox()))

    /// 箱の境界は原点が中心で size どおり（x ±1・y ±2・z ±3）。
    @Test
    def testBoxBoundsMatchSizeAroundOrigin(): Unit \ Assert =
        Assert.assertEq(expected = ((-1000, -2000, -3000), (1000, 2000, 3000)), boundsMm(sampleBox()))

    /// 箱は Mesh3d.fromPolygons を通り、三角形 12・頂点 24 になる。
    @Test
    def testBoxBuildsMesh(): Unit \ Assert =
        let mesh = Mesh3d.fromPolygons(sampleBox());
        Assert.assertEq(expected = (12, 24), (Mesh3d.triangleCount(mesh), Mesh3d.vertexCount(mesh)))

    // ════════════════════════════════════════════════════════════════════
    // cylinder・cone
    // ════════════════════════════════════════════════════════════════════

    /// 円錐台（下 1・上 0.5）は閉じている。
    @Test
    def testCylinderIsClosed(): Unit \ Assert =
        Assert.assertEq(expected = true, isClosed(sampleCylinder()))

    /// 円錐台の面は全部、原点から外を向く。
    @Test
    def testCylinderFacesPointOutward(): Unit \ Assert =
        Assert.assertEq(expected = true, isOutwardFrom(Vec3.zero(), sampleCylinder()))

    /// 円柱の多角形は横 n 枚と蓋 2 枚の n + 2（三角形にすると 4n − 4）。
    @Test
    def testCylinderHasSidesAndTwoCaps(): Unit \ Assert =
        let polys = Mesh3dShapes.cylinder(1.0, 1.0, 2.0, 8, gray());
        Assert.assertEq(expected = (10, 28), (List.length(polys), Mesh3d.triangleCount(Mesh3d.fromPolygons(polys))))

    /// segments が 3 より小さい時は 3 になる（横 3 枚と蓋 2 枚）。
    @Test
    def testCylinderRoundsSegmentsUpToThree(): Unit \ Assert =
        Assert.assertEq(expected = (5, 5), (List.length(Mesh3dShapes.cylinder(1.0, 1.0, 2.0, 0, gray())),
                                           List.length(Mesh3dShapes.cylinder(1.0, 1.0, 2.0, -4, gray()))))

    /// 円柱の境界は原点が中心で、半径と高さどおり（4 分割なら x・z とも ±1・y ±1）。
    @Test
    def testCylinderBoundsMatchRadiusAndHeight(): Unit \ Assert =
        Assert.assertEq(expected = ((-1000, -1000, -1000), (1000, 1000, 1000)),
                        boundsMm(Mesh3dShapes.cylinder(1.0, 1.0, 2.0, 4, gray())))

    /// 円錐は閉じていて（横 n 枚と底 1 枚）、面は全部、原点から外を向く。
    @Test
    def testConeIsClosedAndOutward(): Unit \ Assert =
        Assert.assertEq(expected = (6, true, true), (List.length(sampleCone()), isClosed(sampleCone()), isOutwardFrom(Vec3.zero(), sampleCone())))

    /// 円錐の先は +height/2 の 1 点で、底は -height/2。
    @Test
    def testConeApexIsAtTopAndBaseAtBottom(): Unit \ Assert =
        let b = Mesh3d.bounds(Mesh3d.fromPolygons(sampleCone()));
        Assert.assertEq(expected = (1000, -1000), (r1000(b#max#y), r1000(b#min#y)))

    /// 下の半径 0 の円錐（逆さ）も閉じていて外向き。
    @Test
    def testInvertedConeIsClosedAndOutward(): Unit \ Assert =
        let polys = Mesh3dShapes.cylinder(0.0, 1.0, 2.0, 5, gray());
        Assert.assertEq(expected = (true, true), (isClosed(polys), isOutwardFrom(Vec3.zero(), polys)))

    // ════════════════════════════════════════════════════════════════════
    // plane
    // ════════════════════════════════════════════════════════════════════

    /// 床の板は y = 0 に size.x × size.y（x ±2・z ±1.5）で、法線は上。
    @Test
    def testPlaneLiesOnGroundFacingUp(): Unit \ Assert =
        let polys = Mesh3dShapes.plane({ x = 4.0, y = 3.0 }, gray());
        Assert.assertEq(expected = (((-2000, 0, -1500), (2000, 0, 1500)), true),
                        (boundsMm(polys), List.forAll(p -> normalOf(p)#y > 0.0, polys)))

    // ════════════════════════════════════════════════════════════════════
    // transformed
    // ════════════════════════════════════════════════════════════════════

    /// 底を地面に置く（y 方向に高さの半分だけ動かす）と、境界が y = 0〜4 になる。
    @Test
    def testTransformedTranslateMovesBounds(): Unit \ Assert =
        Assert.assertEq(expected = ((-1000, 0, -3000), (1000, 4000, 3000)),
                        boundsMm(Mesh3dShapes.transformed(Mat4.translate(Vec3.v3(0.0, 2.0, 0.0)), sampleBox())))

    /// 回転して動かしても外向きのまま（動かした先の中心から外を向く）。
    @Test
    def testTransformedRotateStaysOutward(): Unit \ Assert =
        let m = Mat4.mul(Mat4.translate(Vec3.v3(5.0, 0.0, 0.0)), Mat4.rotateY(0.7));
        Assert.assertEq(expected = true, isOutwardFrom(Vec3.v3(5.0, 0.0, 0.0), Mesh3dShapes.transformed(m, sampleBox())))

    /// 鏡（x の向きを反転）でも頂点の並びが反転して、外向きのまま。
    @Test
    def testTransformedMirrorStaysOutward(): Unit \ Assert =
        let polys = Mesh3dShapes.transformed(Mat4.scale(Vec3.v3(-1.0, 1.0, 1.0)), sampleCylinder());
        Assert.assertEq(expected = true, isOutwardFrom(Vec3.zero(), polys))

    /// 鏡でも閉じている（辺の共有は変わらない）。
    @Test
    def testTransformedMirrorStaysClosed(): Unit \ Assert =
        Assert.assertEq(expected = true, isClosed(Mesh3dShapes.transformed(Mat4.scale(Vec3.v3(-1.0, 1.0, 1.0)), sampleBox())))

    /// 180° 回した円錐（x まわり）は先が下を向き、外向きのまま（鏡ではなく回転）。
    @Test
    def testTransformedHalfTurnConePointsDown(): Unit \ Assert =
        let polys = Mesh3dShapes.transformed(Mat4.rotateX(Num.pi()), sampleCone());
        let b = Mesh3d.bounds(Mesh3d.fromPolygons(polys));
        Assert.assertEq(expected = (-1000, true), (r1000(b#min#y), isOutwardFrom(Vec3.zero(), polys)))

    /// 動かした形（2 つをつないだ塔）も Mesh3d.fromPolygons を通り、三角形が足し算になる（箱 12 + 円錐 5 + 底 3 = 20）。
    @Test
    def testTransformedPartsJoinIntoOneMesh(): Unit \ Assert =
        let tower = List.append(sampleBox(), Mesh3dShapes.transformed(Mat4.translate(Vec3.v3(0.0, 3.0, 0.0)), sampleCone()));
        Assert.assertEq(expected = 20, Mesh3d.triangleCount(Mesh3d.fromPolygons(tower)))
}
