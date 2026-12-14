// 割り当てを減らして書き換えた計算（Texture3d.srgbToLinear・Scene3d.worldBoundsOf と blendOrderOf・
// CollisionShape3d.pushOutHorizontal / sphereDepth / penetration・CollisionWorld3d.boxesNear）が、書き換える前の式と
// ビットまで同じ値を返すかの前後比べ。書き換える前の式はここに写して残す（plans の frame-alloc・move-slide）。
// 値の比べは NaN でなければ生のビット（−0.0 と +0.0 を分ける）、NaN なら NaN であることだけ（payload は JIT の前後でずれうる）。
mod TestFrameAllocBits {
    import java.lang.Double

    def bitsOf(x: Float64): Int64 =
        if (Float64.isNan(x)) Double.doubleToLongBits(x) else Double.doubleToRawLongBits(x)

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
        let now = Scene3d.Backend.blendOrderOf(eye, p -> Scene3d.instanceFieldsOf(snd(p)), xs) |> List.map(fst);
        let before = xs |> Sort.sortStableBy(p -> 0.0 - Vec3.distanceSquared(oldDrawCenter(Scene3d.instanceFieldsOf(snd(p))), eye)) |> List.map(fst);
        Assert.assertEq(expected = before, now)

    // ── 当たり判定（CollisionShape3d の 3 つの問いと CollisionWorld3d.boxesNear。plans の move-slide） ──

    /// 書き換える前の toLocal（Local の包みを外した形）。
    def oldToLocal(b: CollisionShape3d.Box3d, p: Vec3.Vec3): Vec3.Vec3 =
        let d = Vec3.sub(p, b#center);
        Vec3.v3(Vec3.dot(d, b#ax), Vec3.dot(d, b#ay), Vec3.dot(d, b#az))

    /// 書き換える前の toWorldDir。
    def oldToWorldDir(b: CollisionShape3d.Box3d, l: Vec3.Vec3): Vec3.Vec3 =
        Vec3.add(Vec3.add(Vec3.mul(b#ax, l#x), Vec3.mul(b#ay, l#y)), Vec3.mul(b#az, l#z))

    def oldClampTo(h: Float64, v: Float64): Float64 = Float64.max(0.0 - h, Float64.min(h, v))

    /// 書き換える前の clampInside。
    def oldClampInside(b: CollisionShape3d.Box3d, l: Vec3.Vec3): Vec3.Vec3 =
        Vec3.v3(oldClampTo(b#half#x, l#x), oldClampTo(b#half#y, l#y), oldClampTo(b#half#z, l#z))

    /// 書き換える前の closestPoint（toWorldPoint = center + toWorldDir）。
    def oldClosestPoint(b: CollisionShape3d.Box3d, p: Vec3.Vec3): Vec3.Vec3 =
        Vec3.add(b#center, oldToWorldDir(b, oldClampInside(b, oldToLocal(b, p))))

    /// 書き換える前の sphereDepth。
    def oldSphereDepth(b: CollisionShape3d.Box3d, center: Vec3.Vec3, radius: Float64): Float64 =
        Float64.max(0.0, radius - Vec3.length(Vec3.sub(center, oldClosestPoint(b, center))))

    /// 書き換える前の sphereCentersOf。
    def oldSphereCentersOf(c: CollisionShape3d.Capsule3d): List[Vec3.Vec3] =
        let r = Float64.max(0.0, c#radius);
        let lo = c#feet#y + r;
        let hi = Float64.max(lo, c#feet#y + c#height - r);
        let spacing = Float64.max(0.01, r);
        let n = Int32.min(256, Float64.tryToInt32(Float64.ceil((hi - lo) / spacing)) |> Option.getWithDefault(0));
        if (n <= 0) Vec3.v3(c#feet#x, lo, c#feet#z) :: Nil
        else List.range(0, n + 1) |> List.map(i -> Vec3.v3(c#feet#x, lo + (hi - lo) * Int32.toFloat64(i) / Int32.toFloat64(n), c#feet#z))

    /// 書き換える前の penetration。
    def oldPenetration(b: CollisionShape3d.Box3d, capsule: CollisionShape3d.Capsule3d): Float64 =
        oldSphereCentersOf(capsule) |> List.foldLeft((acc, c) -> Float64.max(acc, oldSphereDepth(b, c, capsule#radius)), 0.0)

    /// 書き換える前の limitLength。
    def oldLimitLength(m: Float64, p: Vec3.Vec3): Vec3.Vec3 =
        let len = Vec3.length(p);
        if (len <= m) p else Vec3.mul(p, m / len)

    /// 書き換える前の insidePush（l は箱の向きの座標）。
    def oldInsidePush(b: CollisionShape3d.Box3d, l: Vec3.Vec3, radius: Float64): Option[Vec3.Vec3] =
        ((b#ax, b#half#x, l#x) :: (b#ay, b#half#y, l#y) :: (b#az, b#half#z, l#z) :: Nil)
            |> List.filter(e -> { let (a, _, _) = e; Num.sqrt(a#x * a#x + a#z * a#z) > 0.5 })
            |> List.map(e -> { let (a, h, v) = e; (h - Float64.abs(v), a, if (v >= 0.0) 1.0 else -1.0) })
            |> List.minimumBy((p, q) -> { let (dp, _, _) = p; let (dq, _, _) = q; Order.compare(dp, dq) })
            |> Option.map(e -> {
                let (depth, a, sign) = e;
                let k = (depth + radius) * sign;
                Vec3.v3(a#x * k, 0.0, a#z * k)
            })

    /// 書き換える前の pushOutHorizontal。
    def oldPushOutHorizontal(b: CollisionShape3d.Box3d, center: Vec3.Vec3, radius: Float64): Option[Vec3.Vec3] =
        let l = oldToLocal(b, center);
        let d = oldToWorldDir(b, Vec3.sub(l, oldClampInside(b, l)));
        let dist = Vec3.length(d);
        if (not (dist < radius)) None
        else if (dist > 0.000001) {
            let flat = Num.sqrt(d#x * d#x + d#z * d#z);
            let v2 = Float64.max(0.0, dist * dist - flat * flat);
            if (flat > 0.02 * radius) {
                let k = (Num.sqrt(radius * radius - v2) - flat) / flat;
                Some(Vec3.v3(d#x * k, 0.0, d#z * k))
            }
            else oldInsidePush(b, l, radius) |> Option.map(oldLimitLength(radius))
        }
        else oldInsidePush(b, l, radius)

    def vecBits(v: Vec3.Vec3): (Int64, Int64, Int64) = (bitsOf(v#x), bitsOf(v#y), bitsOf(v#z))

    def boxBits(b: CollisionShape3d.Box3d): List[(Int64, Int64, Int64)] =
        vecBits(b#center) :: vecBits(b#ax) :: vecBits(b#ay) :: vecBits(b#az) :: vecBits(b#half) :: Nil

    /// 箱の種類: 軸ぞろえ・Y / X / Z まわりに回した物・厚さ 0 の板・half に −0.0 と 0 を含む物・NaN を含む物・向きの長さが 1 でない物（insidePush の None を通す）・地面の大きな板。
    def collisionBoxes(): List[CollisionShape3d.Box3d] =
        let aligned = CollisionShape3d.box3d(Vec3.v3(0.3, 0.5, -0.2), Vec3.v3(0.8, 0.5, 0.6));
        aligned ::
        CollisionShape3d.transformBox(Mat4.rotateY(0.7), aligned) ::
        CollisionShape3d.transformBox(Mat4.rotateX(-1.3), aligned) ::
        CollisionShape3d.transformBox(Mat4.mul(Mat4.translate(Vec3.v3(1.0, -0.0, 2.0)), Mat4.rotateZ(2.1)), aligned) ::
        CollisionShape3d.box3d(Vec3.v3(-1.0, 1.0, 0.0), Vec3.v3(0.0, 1.0, 1.5)) ::
        { center = Vec3.v3(-0.0, 0.0, -0.0), ax = Vec3.v3(1.0, 0.0, 0.0), ay = Vec3.v3(0.0, 1.0, 0.0), az = Vec3.v3(0.0, 0.0, 1.0), half = Vec3.v3(-0.0, 0.5, 0.0) } ::
        { center = Vec3.v3(0.0, 0.0 / 0.0, 0.5), ax = Vec3.v3(1.0, 0.0, 0.0), ay = Vec3.v3(0.0, 1.0, 0.0), az = Vec3.v3(0.0, 0.0, 1.0), half = Vec3.v3(1.0, 1.0, 1.0) } ::
        { center = Vec3.v3(0.5, 0.5, 0.5), ax = Vec3.v3(0.3, 0.9, 0.0), ay = Vec3.v3(0.0, 0.9, 0.3), az = Vec3.v3(0.2, 0.9, 0.2), half = Vec3.v3(0.5, 0.5, 0.5) } ::
        CollisionShape3d.box3d(Vec3.v3(0.0, -0.5, 0.0), Vec3.v3(50.0, 0.5, 50.0)) :: Nil

    /// 点: 決まった種の数の列から 2000 点（NaN・−0.0・1e300 を含む）と、各箱の真ん中・面の上（±1 ulp）・角・真上・真下。
    def collisionPoints(): List[Vec3.Vec3] =
        let xs = List.toVector(numbersFrom(91i64, 6000));
        let random = List.range(0, 2000) |> List.map(i -> Vec3.v3(Vector.get(3 * i, xs), Vector.get(3 * i + 1, xs), Vector.get(3 * i + 2, xs)));
        let up = 1.1102230246251565e-16;   // 0.5〜1 の数の 1 ulp
        let special = collisionBoxes() |> List.flatMap(b -> {
            let c = b#center;
            let hx = b#half#x;
            c :: Vec3.add(c, Vec3.mul(b#ax, hx)) :: Vec3.add(c, Vec3.mul(b#ax, hx + up)) :: Vec3.add(c, Vec3.mul(b#ax, hx - up)) ::
            Vec3.add(c, Vec3.mul(b#ax, hx + 0.1)) :: Vec3.add(c, Vec3.add(Vec3.mul(b#ax, hx), Vec3.mul(b#az, b#half#z))) ::
            Vec3.add(c, Vec3.v3(0.0, b#half#y + 0.1, 0.0)) :: Vec3.add(c, Vec3.v3(0.0, 0.0 - b#half#y - 0.1, 0.0)) ::
            Vec3.add(c, Vec3.v3(0.01, b#half#y + 0.2, 0.0)) :: Vec3.add(c, Vec3.v3(0.0, 0.0, 0.0 - b#half#z - 0.2)) :: Nil
        });
        List.append(random, special)

    def collisionRadii(): List[Float64] = 0.25 :: 0.0 :: -1.0 :: (0.0 / 0.0) :: 1.0e-9 :: 0.6 :: Nil

    /// 全部の箱・点・半径で、新しい pushOutHorizontal と書き換える前の式の答え（有無と x・y・z のビット）が同じ。
    @Test
    def testPushOutHorizontalBits(): Unit \ Assert =
        let pts = collisionPoints();
        let bad = collisionBoxes() |> List.flatMap(b -> pts |> List.flatMap(p -> collisionRadii() |> List.filterMap(r ->
            if (Option.map(vecBits, CollisionShape3d.pushOutHorizontal(b, p, r)) == Option.map(vecBits, oldPushOutHorizontal(b, p, r))) None
            else Some((boxBits(b), vecBits(p), bitsOf(r))))));
        Assert.assertEq(expected = Nil, List.take(5, bad))

    /// 全部の箱・点・半径で、新しい sphereDepth と書き換える前の式のビットが同じ。
    @Test
    def testSphereDepthBits(): Unit \ Assert =
        let pts = collisionPoints();
        let bad = collisionBoxes() |> List.flatMap(b -> pts |> List.flatMap(p -> collisionRadii() |> List.filterMap(r ->
            if (bitsOf(CollisionShape3d.sphereDepth(b, p, r)) == bitsOf(oldSphereDepth(b, p, r))) None
            else Some((boxBits(b), vecBits(p), bitsOf(r))))));
        Assert.assertEq(expected = Nil, List.take(5, bad))

    /// xs の要素ごとに f を別のスレッドで回し、結果を xs の並びで返す（箱 1 つが数百 ms の重さなので、要素ごとに 1 本で足りる）。
    // WhyNot: render_gl の RenderGlTestCorpus.parMap を使わない — engine の層から LwjglLoad の pool は見えない。
    def parMapEach(f: a -> b \ IO, xs: List[a]): List[b] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = List.length(xs);
        let out: Array[Option[b], Static] = Array.repeat(Static, n, None);
        region rc {
            xs |> List.forEachWithIndex((i, x) -> spawn Array.put(Some(f(x)), i, out) @ rc)
        };
        Array.toList(out) |> List.map(y -> match y {
            case Some(v) => v
            case None    => bug!("TestFrameAllocBits.parMapEach: 仕事が結果を置かずに終わった")
        })
    }

    /// 全部の箱と、点を足元にしたカプセル（半径 × 高さ 1.3・0.4・0・NaN・2.0・−1）で、新しい penetration と書き換える前の式のビットが同じ。
    @Test
    def testPenetrationBits(): Unit \ {Assert, IO} =
        let pts = collisionPoints() |> List.take(800);
        let heights = 1.3 :: 0.4 :: 0.0 :: (0.0 / 0.0) :: 2.0 :: -1.0 :: Nil;
        let caps = pts |> List.flatMap(p -> collisionRadii() |> List.flatMap(r -> heights |> List.map(h -> { feet = p, radius = r, height = h })));
        let bad = collisionBoxes() |> parMapEach(b -> caps |> List.filterMap(c ->
            if (bitsOf(CollisionShape3d.penetration(b, c)) == bitsOf(oldPenetration(b, c))) None
            else Some((boxBits(b), vecBits(c#feet), bitsOf(c#radius), bitsOf(c#height))))) |> List.flatten;
        Assert.assertEq(expected = Nil, List.take(5, bad))

    /// 書き換える前の footprintOf（向きのある箱を囲む水平の広がり）。
    def oldFootprint(b: CollisionShape3d.Box3d): (Float64, Float64, Float64, Float64) =
        let ex = Float64.abs(b#ax#x) * b#half#x + Float64.abs(b#ay#x) * b#half#y + Float64.abs(b#az#x) * b#half#z;
        let ez = Float64.abs(b#ax#z) * b#half#x + Float64.abs(b#ay#z) * b#half#y + Float64.abs(b#az#z) * b#half#z;
        (b#center#x - ex, b#center#x + ex, b#center#z - ez, b#center#z + ez)

    /// boxesNear の約束（build の並びの順・重複なし・全部の箱を同じ条件で絞った物と同じ）をそのまま書いた比べる相手。
    def oldBoxesNear(w: CollisionWorld3d.CollisionWorld3d, p: Vec3.Vec3, reach: Float64): List[CollisionShape3d.Box3d] =
        let d = if (reach > 0.0) reach else 0.0;
        let (ax0, ax1, az0, az1) = (p#x - d, p#x + d, p#z - d, p#z + d);
        CollisionWorld3d.boxes(w) |> List.filter(b -> {
            let (bx0, bx1, bz0, bz1) = oldFootprint(b);
            ax0 <= bx1 and bx0 <= ax1 and az0 <= bz1 and bz0 <= az1
        })

    /// 番号から作った大きさも向きもばらばらの箱 n 個（地面の板と、格子に入れない広い箱を混ぜる）。
    def scatteredBoxes(n: Int32): List[CollisionShape3d.Box3d] =
        let xs = List.toVector(numbersFrom(7i64, 6 * n));
        let at = (i: Int32) -> { let v = Vector.get(i, xs); if (Float64.isFinite(v) and Float64.abs(v) <= 3.0) v else 0.5 };
        List.range(0, n) |> List.map(i -> {
            let b = CollisionShape3d.box3d(Vec3.v3(at(6 * i) * 10.0, 0.0, at(6 * i + 1) * 10.0), Vec3.v3(0.1 + Float64.abs(at(6 * i + 2)), 0.5, 0.1 + Float64.abs(at(6 * i + 3))));
            if (i == n / 2) CollisionShape3d.box3d(Vec3.v3(0.0, -0.5, 0.0), Vec3.v3(50.0, 0.5, 50.0))
            else CollisionShape3d.transformBox(Mat4.rotateY(at(6 * i + 4)), b)
        })

    /// 多くの点と reach（0・NaN・負・体の周りの 1.5 m・候補が多くなる 8 m と 14 m・格子を引かない 60 m）で、新しい boxesNear が約束どおりの並びと同じ。
    @Test
    def testBoxesNearSame(): Unit \ Assert =
        let boxes = scatteredBoxes(400);
        let w = CollisionWorld3d.build(2.0, boxes);
        let pts = collisionPoints() |> List.take(300) |> List.map(p -> Vec3.v3(p#x * 9.0, p#y, p#z * 9.0));
        let reaches = 0.0 :: (0.0 / 0.0) :: -1.0 :: 1.52 :: 3.0 :: 8.0 :: 14.0 :: 60.0 :: Nil;
        let bad = pts |> List.flatMap(p -> reaches |> List.filterMap(r ->
            if (List.map(boxBits, CollisionWorld3d.boxesNear(w, p, r)) == List.map(boxBits, oldBoxesNear(w, p, r))) None
            else Some((vecBits(p), bitsOf(r)))));
        Assert.assertEq(expected = Nil, List.take(5, bad))
}
