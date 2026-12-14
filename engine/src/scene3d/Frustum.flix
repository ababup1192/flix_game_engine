// Frustum — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 視錐台（カメラに写る範囲の 6 つの面。閉じた型）。Camera3d.frustum で作る。
/// 判定は外れる側に倒してある（迷ったら中）: 描き手は「外」と言われた物だけを描かずに済ませ、絵は変わらない。
pub mod Frustum {

    /// 面 1 つ = 内向きの法線 n（長さ 1）と d。点 p は n·p + d ≧ −margin の時に面の内側。
    type alias Plane = { nx = Float64, ny = Float64, nz = Float64, d = Float64 }

    // 面 6 つを 5 個ずつ（nx, ny, nz, d, marginOf）平らに並べた Float64 の列。
    // WhyNot: Plane の record を物ごとに引かない — 置いた物 1 つにつき面 6 つ×角 8 つの判定が 1 コマに 3 回走り、record の欄の引きが時間の大半になる。
    enum FrustumData { case FrustumData(Vector[Float64]) }

    def planeStride(): Int32 = 5

    pub type alias Frustum = FrustumData

    /// 面 p の外と見なす距離の余裕（world の長さ）: 1e-4 に、面の距離の項 |d| の 1e-5 倍を足す。
    // WhyNot: 一定の 1e-4 にしない — GL は単精度の行列で深度を出すので、far が大きい場面や原点から遠い場面では
    //   面のすぐ外の三角形を描く丸めが 1e-4 を超える。横の面は画素の中心まで半画素あるので余計に描くだけで済む。
    def marginOf(p: Plane): Float64 = 0.0001 + Float64.abs(p#d) * 0.00001

    /// clip の行列（projectionMatrix × viewMatrix）の行から 6 つの面を取り出す（左・右・下・上・near・far）。
    pub def ofClipMatrix(clip: Mat4.Mat4): Frustum =
        region rc {
            // WhyNot: 列優先への転置と、面ごとのリストを連結してから Vector に変換する割り当てを避ける。
            let rows = Mat4.asRows(clip);
            let planes = Array.repeat(rc, 6 * planeStride(), 0.0);
            let put = (index: Int32, row: Int32, sign: Float64) -> {
                let at = (col: Int32) -> Vector.get(12 + col, rows) + sign * Vector.get(row * 4 + col, rows);
                let p = normalized(at(0), at(1), at(2), at(3));
                let offset = index * planeStride();
                Array.put(p#nx, offset, planes);
                Array.put(p#ny, offset + 1, planes);
                Array.put(p#nz, offset + 2, planes);
                Array.put(p#d, offset + 3, planes);
                Array.put(marginOf(p), offset + 4, planes)
            };
            put(0, 0, 1.0); put(1, 0, -1.0);
            put(2, 1, 1.0); put(3, 1, -1.0);
            put(4, 2, 1.0); put(5, 2, -1.0);
            FrustumData.FrustumData(Array.toVector(planes))
        }

    // WhyNot: 長さ 0 の面で割らない — 潰れた行列（fovY 0 など）の面は全部の点を内側と見なす（間引かない）。
    def normalized(a: Float64, b: Float64, c: Float64, d: Float64): Plane =
        let len = Num.sqrt(a * a + b * b + c * c);
        if (len < 1.0e-12 or Float64.isNan(len)) { nx = 0.0, ny = 0.0, nz = 0.0, d = 1.0 }
        else { nx = a / len, ny = b / len, nz = c / len, d = d / len }

    /// 形の座標の箱（min・max）を world で写した物が、視錐台に掛かりうるか。8 つの角が 1 つの面の外に全部あれば偽。
    // WhyNot: 角を Vec3 の List にして Mat4.apply で写さない — 角と面の組ごとに record を作って引くので、1 コマに何百回も走ると確保と欄の引きが支配する。
    //   写す式は Mat4.apply と同じ順で足す（丸めを変えない — GL と CPU と影の地図が同じ判定を使う）。
    pub def intersectsBox(f: Frustum, min: Vec3.Vec3, max: Vec3.Vec3, world: Mat4.Mat4): Bool =
        let FrustumData.FrustumData(planes) = f;
        let m = Mat4.asRows(world);
        // WhyNot: `isSphereInside(…) or cornersIntersect(…)` で返さない — 末尾が呼び出しになり、影の面ごと・物ごとに続きの入れ物を作る（docs/performance.md の 13 節）。
        if (isSphereInside(planes, m, min, max)) true
        else if (cornersIntersect(planes, m, min, max)) true
        else false

    // 箱を囲む球が 6 つの面の内側に余裕を持って収まるか（収まれば角を写さずに「掛かる」と言える）。
    // 球の半径は箱の対角の半分 × 3×3 の部分の Frobenius の長さ（どの向きの伸びよりも大きい）。
    // WhyNot: 余裕に margin を足さない — 角の判定は「margin より外」で外と言うので、球を 0 の内側に収めれば丸めがずれても角の判定と答えが食い違わない。
    // WhyNot: 面 6 つを再帰や閉包で回さない — 末尾の呼び出しと閉包が、判定ごとに入れ物を作る。
    def isSphereInside(planes: Vector[Float64], m: Vector[Float64], min: Vec3.Vec3, max: Vec3.Vec3): Bool =
        let cx = (min#x + max#x) * 0.5; let cy = (min#y + max#y) * 0.5; let cz = (min#z + max#z) * 0.5;
        let hx = (max#x - min#x) * 0.5; let hy = (max#y - min#y) * 0.5; let hz = (max#z - min#z) * 0.5;
        let m0 = Vector.get(0, m); let m1 = Vector.get(1, m); let m2 = Vector.get(2, m);
        let m4 = Vector.get(4, m); let m5 = Vector.get(5, m); let m6 = Vector.get(6, m);
        let m8 = Vector.get(8, m); let m9 = Vector.get(9, m); let m10 = Vector.get(10, m);
        let stretch = Num.sqrt(m0 * m0 + m1 * m1 + m2 * m2 + m4 * m4 + m5 * m5 + m6 * m6 + m8 * m8 + m9 * m9 + m10 * m10);
        let reach = Num.sqrt(hx * hx + hy * hy + hz * hz) * stretch * 1.000001 + 1.0e-9;
        let wx = rowAt(m, 0, cx, cy, cz); let wy = rowAt(m, 4, cx, cy, cz); let wz = rowAt(m, 8, cx, cy, cz);
        isSpherePast(planes, 0, wx, wy, wz, reach) and isSpherePast(planes, 1, wx, wy, wz, reach) and isSpherePast(planes, 2, wx, wy, wz, reach)
            and isSpherePast(planes, 3, wx, wy, wz, reach) and isSpherePast(planes, 4, wx, wy, wz, reach) and isSpherePast(planes, 5, wx, wy, wz, reach)

    def isSpherePast(planes: Vector[Float64], i: Int32, x: Float64, y: Float64, z: Float64, reach: Float64): Bool =
        let o = i * planeStride();
        Vector.get(o, planes) * x + Vector.get(o + 1, planes) * y + Vector.get(o + 2, planes) * z + Vector.get(o + 3, planes) >= reach

    // WhyNot: 角 8 つを Vector に詰めない — 影の面ごと・物ごとに 24 個の配列を作り、1 コマに数十 MB になる。
    def cornersIntersect(planes: Vector[Float64], m: Vector[Float64], min: Vec3.Vec3, max: Vec3.Vec3): Bool =
        let x0 = min#x; let y0 = min#y; let z0 = min#z;
        let x1 = max#x; let y1 = max#y; let z1 = max#z;
        let ax = rowAt(m, 0, x0, y0, z0); let ay = rowAt(m, 4, x0, y0, z0); let az = rowAt(m, 8, x0, y0, z0);
        let bx = rowAt(m, 0, x1, y0, z0); let by = rowAt(m, 4, x1, y0, z0); let bz = rowAt(m, 8, x1, y0, z0);
        let cx = rowAt(m, 0, x0, y1, z0); let cy = rowAt(m, 4, x0, y1, z0); let cz = rowAt(m, 8, x0, y1, z0);
        let dx = rowAt(m, 0, x1, y1, z0); let dy = rowAt(m, 4, x1, y1, z0); let dz = rowAt(m, 8, x1, y1, z0);
        let ex = rowAt(m, 0, x0, y0, z1); let ey = rowAt(m, 4, x0, y0, z1); let ez = rowAt(m, 8, x0, y0, z1);
        let fx = rowAt(m, 0, x1, y0, z1); let fy = rowAt(m, 4, x1, y0, z1); let fz = rowAt(m, 8, x1, y0, z1);
        let gx = rowAt(m, 0, x0, y1, z1); let gy = rowAt(m, 4, x0, y1, z1); let gz = rowAt(m, 8, x0, y1, z1);
        let hx = rowAt(m, 0, x1, y1, z1); let hy = rowAt(m, 4, x1, y1, z1); let hz = rowAt(m, 8, x1, y1, z1);
        not isOutsideSomePlane(planes, 0, ax, ay, az, bx, by, bz, cx, cy, cz, dx, dy, dz, ex, ey, ez, fx, fy, fz, gx, gy, gz, hx, hy, hz)

    // 行列の行（cells の o から 4 つ）で点を写した 1 成分。Mat4.apply と同じ足す順。
    def rowAt(m: Vector[Float64], o: Int32, x: Float64, y: Float64, z: Float64): Float64 =
        Vector.get(o, m) * x + Vector.get(o + 1, m) * y + Vector.get(o + 2, m) * z + Vector.get(o + 3, m)

    // 面 i（番号）から先に、8 つの角が全部外にある面があるか。
    def isOutsideSomePlane(planes: Vector[Float64], i: Int32, ax: Float64, ay: Float64, az: Float64, bx: Float64, by: Float64, bz: Float64,
                           cx: Float64, cy: Float64, cz: Float64, dx: Float64, dy: Float64, dz: Float64, ex: Float64, ey: Float64, ez: Float64,
                           fx: Float64, fy: Float64, fz: Float64, gx: Float64, gy: Float64, gz: Float64, hx: Float64, hy: Float64, hz: Float64): Bool =
        if (i >= 6) false
        else if (isAllBelow(planes, i, ax, ay, az, bx, by, bz, cx, cy, cz, dx, dy, dz, ex, ey, ez, fx, fy, fz, gx, gy, gz, hx, hy, hz)) true
        else isOutsideSomePlane(planes, i + 1, ax, ay, az, bx, by, bz, cx, cy, cz, dx, dy, dz, ex, ey, ez, fx, fy, fz, gx, gy, gz, hx, hy, hz)

    // 面 i の外（距離 < −margin）に 8 つの角が全部あるか。
    def isAllBelow(planes: Vector[Float64], i: Int32, ax: Float64, ay: Float64, az: Float64, bx: Float64, by: Float64, bz: Float64,
                   cx: Float64, cy: Float64, cz: Float64, dx: Float64, dy: Float64, dz: Float64, ex: Float64, ey: Float64, ez: Float64,
                   fx: Float64, fy: Float64, fz: Float64, gx: Float64, gy: Float64, gz: Float64, hx: Float64, hy: Float64, hz: Float64): Bool =
        let o = i * planeStride();
        let nx = Vector.get(o, planes); let ny = Vector.get(o + 1, planes); let nz = Vector.get(o + 2, planes); let d = Vector.get(o + 3, planes);
        let limit = 0.0 - Vector.get(o + 4, planes);
        nx * ax + ny * ay + nz * az + d < limit and nx * bx + ny * by + nz * bz + d < limit
            and nx * cx + ny * cy + nz * cz + d < limit and nx * dx + ny * dy + nz * dz + d < limit
            and nx * ex + ny * ey + nz * ez + d < limit and nx * fx + ny * fy + nz * fz + d < limit
            and nx * gx + ny * gy + nz * gz + d < limit and nx * hx + ny * hy + nz * hz + d < limit

    /// 中心 center・半径 radius の球が、視錐台に掛かりうるか。
    pub def intersectsSphere(f: Frustum, center: Vec3.Vec3, radius: Float64): Bool =
        let FrustumData.FrustumData(planes) = f;
        let cx = center#x; let cy = center#y; let cz = center#z;
        let reach = Float64.abs(radius);
        let outside = (i: Int32) -> {
            let o = i * planeStride();
            Vector.get(o, planes) * cx + Vector.get(o + 1, planes) * cy + Vector.get(o + 2, planes) * cz + Vector.get(o + 3, planes)
                < 0.0 - reach - Vector.get(o + 4, planes)
        };
        not (outside(0) or outside(1) or outside(2) or outside(3) or outside(4) or outside(5))

    /// 中心 center・半径 radius の球が視錐台の中へ入っている度合い（0〜1）。6 つの面の「球が面の内側へ入っている長さ ÷ 直径」の一番小さい物。
    /// 0 = 掛からない（intersectsSphere が偽）・1 = 6 つの面の内側に球がまるごとある。半径 0 は、中なら 1・外なら 0。半径が無限大は 1。
    /// 球が画面の端から出入りする時に 0 と 1 の間をなめらかに動くので、光を選ぶ点数のように、出入りでぱっと変えたくない値に掛ける。
    pub def sphereInsideRatio(f: Frustum, center: Vec3.Vec3, radius: Float64): Float64 =
        let FrustumData.FrustumData(planes) = f;
        let reach = Float64.abs(radius);
        let ratioAt = (i: Int32) -> {
            let o = i * planeStride();
            let depth = Vector.get(o, planes) * center#x + Vector.get(o + 1, planes) * center#y + Vector.get(o + 2, planes) * center#z
                + Vector.get(o + 3, planes) + reach + Vector.get(o + 4, planes);
            if (Float64.isInfinite(reach)) 1.0
            else if (reach > 0.0) Num.clamp01(depth / (2.0 * reach))
            else if (depth >= 0.0) 1.0
            else 0.0
        };
        List.range(0, 6) |> List.foldLeft((acc, i) -> Float64.min(acc, ratioAt(i)), 1.0)

    /// 点 p が視錐台の中か（面の上は中）。
    pub def containsPoint(f: Frustum, p: Vec3.Vec3): Bool = intersectsSphere(f, p, 0.0)

}
