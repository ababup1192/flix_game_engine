// PhysicsWorld3d.Internal.Solver — 6 自由度の接触の解き手（Box2D 3 の soft step）。region の配列を書き換えて回す。
// 重力は substep ごとに足す半陰的オイラー（落差は g·h²·N(N+1)/2・連続の ½·g·t² ではない）。
// 刻みを substep に割り、毎回「重力 → warm start → ばねで柔らかくした接触を 1 回 → 位置を進める → relax」。最後に跳ね返りを 1 回。
// 体の欄（stride 36）: 0-2 位置 / 3-6 向き(x y z w) / 7-9 線速度 / 10-12 角速度 / 13 逆質量 / 14-19 世界の逆慣性(xx xy xz yy yz zz) /
//   20-22 局所の逆慣性 / 24-26 刻みの頭の位置 / 27-30 刻みの頭の向き / 31 静かな時間 / 32-35 刻みの頭からの回転(x y z w)。
// 点の欄（stride 32）: 0-2 法線 / 3-5 接線 1 / 6-8 接線 2 / 9-11 腕 a / 12-14 腕 b / 15-17 法線・接線 1・接線 2 の重さ / 18 刻みの頭の離れ(調整済み) /
//   19 摩擦 / 20 跳ね返り / 21-23 法線・接線 1・接線 2 の衝撃の貯め / 24 近づく速さ / 25 法線の衝撃の最大 / 26-31 作業用。
// 決まり: 足し引き掛け割りと平方根だけ・点を解く順は回ごとに前から・後ろから入れ替える。ゲームからは呼ばない。
pub mod PhysicsWorld3d.Internal.Solver {
    use PhysicsWorld3d.Internal.Data.Warm
    import java.util.Arrays

    def bStride(): Int32 = 36
    def sStride(): Int32 = 32
    def slop(): Float64 = 0.005
    def bounceThreshold(): Float64 = 1.0
    def contactHertz(): Float64 = 30.0
    def contactDamping(): Float64 = 10.0
    def maxPushout(): Float64 = 3.0

    /// 点の列: (7 つずつの (法線 3・位置 3・離れ), 3 つずつの (体 a・体 b・特徴), 組の鍵)。
    pub type alias Points = (Vector[Float64], Vector[Int32], Vector[Int64])

    pub type alias Solve[r: Region] = { chain = Int32, loads = Array[Float64, r], props = Vector[Float64], active = Array[Int32, r], joints = Vector[PhysicsWorld3d.Internal.Data.JointEntry], bs = Array[Float64, r], dyn = Array[Bool, r], pab = Array[Int32, r], n = Int32 }

    type alias Soft = (Float64, Float64, Float64, Float64, Float64)

    def softOf(h: Float64): Soft =
        let omega = 2.0 * Num.pi() * Float64.min(contactHertz(), 0.25 / h);
        let a1 = 2.0 * contactDamping() + h * omega;
        let a2 = h * omega * a1;
        let a3 = 1.0 / (1.0 + a2);
        (omega / a1, a2 * a3, a3, 1.0 / h, h)

    /// 世界の逆慣性 = R · diag(局所の逆慣性) · Rᵀ を向きから作り直す。
    pub def refreshInertia(bs: Array[Float64, r], o: Int32): Unit \ Read[r] + Write[r] =
        let x = Array.get(o + 3, bs);
        let y = Array.get(o + 4, bs);
        let z = Array.get(o + 5, bs);
        let w = Array.get(o + 6, bs);
        let r00 = 1.0 - 2.0 * (y * y + z * z);
        let r01 = 2.0 * (x * y - w * z);
        let r02 = 2.0 * (x * z + w * y);
        let r10 = 2.0 * (x * y + w * z);
        let r11 = 1.0 - 2.0 * (x * x + z * z);
        let r12 = 2.0 * (y * z - w * x);
        let r20 = 2.0 * (x * z - w * y);
        let r21 = 2.0 * (y * z + w * x);
        let r22 = 1.0 - 2.0 * (x * x + y * y);
        let l0 = Array.get(o + 20, bs);
        let l1 = Array.get(o + 21, bs);
        let l2 = Array.get(o + 22, bs);
        Array.put(r00 * r00 * l0 + r01 * r01 * l1 + r02 * r02 * l2, o + 14, bs);
        Array.put(r00 * r10 * l0 + r01 * r11 * l1 + r02 * r12 * l2, o + 15, bs);
        Array.put(r00 * r20 * l0 + r01 * r21 * l1 + r02 * r22 * l2, o + 16, bs);
        Array.put(r10 * r10 * l0 + r11 * r11 * l1 + r12 * r12 * l2, o + 17, bs);
        Array.put(r10 * r20 * l0 + r11 * r21 * l1 + r12 * r22 * l2, o + 18, bs);
        Array.put(r20 * r20 * l0 + r21 * r21 * l1 + r22 * r22 * l2, o + 19, bs)

    /// 1 刻み解く。返すのは点ごとの (法線の衝撃, 接線の衝撃の世界のベクトル 3) の貯め（stride 4）。
    pub def solveStep(rc: Region[r], sv: Solve[r], pts: Points, warm: Warm,
                      step: { dt = Float64, gx = Float64, gy = Float64, gz = Float64, substeps = Int32, friction = Float64, restitution = Float64 }): Array[Float64, r] \ Read[r] + Write[r] =
        let bs = sv#bs;
        let pab = sv#pab;
        let (_, _, ptK) = pts;
        let m = Vector.length(ptK);
        let h = step#dt / Int32.toFloat64(step#substeps);
        let ps = Array.repeat(rc, (m + Vector.length(sv#joints)) * sStride(), 0.0);
        prepareAll(sv, ps, pab, warm, pts, step#friction, step#restitution, 0, m);
        substepLoop(sv, ps, m, { contacts = jointContacts(rc, sv, m), gx = step#gx * h, gy = step#gy * h, gz = step#gz * h, soft = softOf(h) }, step#substeps);
        restitutionAll(bs, ps, pab, 0, m);
        let out = Array.repeat(rc, m * 4, 0.0);
        copyImpulses(ps, out, 0, m);
        out

    def copyImpulses(ps: Array[Float64, r], out: Array[Float64, r], k: Int32, m: Int32): Unit \ Read[r] + Write[r] =
        if (k >= m) ()
        else {
            let o = k * sStride();
            let tx = Array.get(o + 3, ps);
            let ty = Array.get(o + 4, ps);
            let tz = Array.get(o + 5, ps);
            let ux = Array.get(o + 6, ps);
            let uy = Array.get(o + 7, ps);
            let uz = Array.get(o + 8, ps);
            let j1 = Array.get(o + 22, ps);
            let j2 = Array.get(o + 23, ps);
            Array.put(Array.get(o + 21, ps), k * 4, out);
            Array.put(j1 * tx + j2 * ux, k * 4 + 1, out);
            Array.put(j1 * ty + j2 * uy, k * 4 + 2, out);
            Array.put(j1 * tz + j2 * uz, k * 4 + 3, out);
            copyImpulses(ps, out, k + 1, m)
        }

    /// 控えの組 at の中で特徴 feature の枠の番号（無ければ -1）。
    def warmSlot(at: Int32, feature: Int32, features: Vector[Int32]): Int32 =
        if (at < 0) -1
        else if (Vector.get(at * 4, features) == feature) at * 4
        else if (Vector.get(at * 4 + 1, features) == feature) at * 4 + 1
        else if (Vector.get(at * 4 + 2, features) == feature) at * 4 + 2
        else if (Vector.get(at * 4 + 3, features) == feature) at * 4 + 3
        else -1

    /// 鍵を小さい順に並べた Vector。
    pub def sortedKeys(rc: Region[r], keys: Vector[Int64]): Vector[Int64] \ Read[r] + Write[r] =
        let arr = Vector.toArray(rc, keys);
        unchecked_cast(Arrays.sort(arr) as _ \ Read[r] + Write[r]);
        Array.toVector(arr)

    /// 組の鍵を小さい順に並べ、組ごとの 4 枠へ衝撃を置いた控え。manifolds = (組の鍵の列, (最初の点の番号, 点の数) の列)。
    pub def warmOf(rc: Region[r], pts: Points, manifolds: (Vector[Int64], Vector[Int32]), impulses: Array[Float64, r]): Warm \ Read[r] + Write[r] =
        let (mKeys, mSpans) = manifolds;
        let (_, ptI, _) = pts;
        let count = Vector.length(mKeys);
        let sorted = sortedKeys(rc, mKeys);
        let features = Array.repeat(rc, count * 4, -1);
        let slots = Array.repeat(rc, count * 16, 0.0);
        fillWarm((mKeys, mSpans, ptI, sorted), (features, slots), impulses, 0, count);
        (sorted, Array.toVector(features), Array.toVector(slots))

    def fillWarm(src: (Vector[Int64], Vector[Int32], Vector[Int32], Vector[Int64]), dst: (Array[Int32, r], Array[Float64, r]),
                 impulses: Array[Float64, r], i: Int32, count: Int32): Unit \ Read[r] + Write[r] =
        if (i >= count) ()
        else {
            let (mKeys, mSpans, ptI, sorted) = src;
            let first = Vector.get(i * 2, mSpans);
            let n = Vector.get(i * 2 + 1, mSpans);
            let at = Physics.Internal.Keys.searchKey(Vector.get(i, mKeys), sorted, 0, count - 1);
            copySlots(ptI, dst, impulses, first, at, 0, Int32.min(n, 4));
            fillWarm(src, dst, impulses, i + 1, count)
        }

    def copySlots(ptI: Vector[Int32], dst: (Array[Int32, r], Array[Float64, r]), impulses: Array[Float64, r],
                  first: Int32, at: Int32, s: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (s >= n) ()
        else {
            let (features, slots) = dst;
            Array.put(Vector.get((first + s) * 3 + 2, ptI), at * 4 + s, features);
            Array.put(Array.get((first + s) * 4, impulses), (at * 4 + s) * 4, slots);
            Array.put(Array.get((first + s) * 4 + 1, impulses), (at * 4 + s) * 4 + 1, slots);
            Array.put(Array.get((first + s) * 4 + 2, impulses), (at * 4 + s) * 4 + 2, slots);
            Array.put(Array.get((first + s) * 4 + 3, impulses), (at * 4 + s) * 4 + 3, slots);
            copySlots(ptI, dst, impulses, first, at, s + 1, n)
        }

    def prepareAll(sv: Solve[r], ps: Array[Float64, r], pab: Array[Int32, r], warm: Warm, pts: Points,
                   friction: Float64, restitution: Float64, k: Int32, m: Int32): Unit \ Read[r] + Write[r] =
        if (k >= m) ()
        else {
            let (_, inds, _) = pts;
            let a = Array.get(Vector.get(k * 3, inds), sv#active) * 4;
            let b = Array.get(Vector.get(k * 3 + 1, inds), sv#active) * 4;
            let fa = Vector.get(a, sv#props);
            let fb = Vector.get(b, sv#props);
            let e = Float64.max(Vector.get(a + 1, sv#props), Vector.get(b + 1, sv#props));
            let f = if (fa < 0.0) (if (fb < 0.0) friction else fb) else if (fb < 0.0) fa else PortableMath.sqrt(fa) * PortableMath.sqrt(fb);
            prepare(sv#bs, ps, pab, warm, pts, f, if (e < 0.0) restitution else e, k);
            prepareAll(sv, ps, pab, warm, pts, friction, restitution, k + 1, m)
        }

    /// 点 k の欄を詰める。
    def prepare(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], warm: Warm, pts: Points,
                friction: Float64, restitution: Float64, k: Int32): Unit \ Read[r] + Write[r] =
        let (ptF, ptI, ptK) = pts;
        let ia = Vector.get(k * 3, ptI);
        let ib = Vector.get(k * 3 + 1, ptI);
        let feature = Vector.get(k * 3 + 2, ptI);
        let nx = Vector.get(k * 7, ptF);
        let ny = Vector.get(k * 7 + 1, ptF);
        let nz = Vector.get(k * 7 + 2, ptF);
        let oa = ia * bStride();
        let ob = ib * bStride();
        let o = k * sStride();
        let rax = Vector.get(k * 7 + 3, ptF) - Array.get(oa, bs);
        let ray = Vector.get(k * 7 + 4, ptF) - Array.get(oa + 1, bs);
        let raz = Vector.get(k * 7 + 5, ptF) - Array.get(oa + 2, bs);
        let rbx = Vector.get(k * 7 + 3, ptF) - Array.get(ob, bs);
        let rby = Vector.get(k * 7 + 4, ptF) - Array.get(ob + 1, bs);
        let rbz = Vector.get(k * 7 + 5, ptF) - Array.get(ob + 2, bs);
        // WhyNot: 接線の基底を前の刻みから持ち越さない — 法線から決まる式にして、控えには世界のベクトルで置く。
        let useX = Float64.abs(nx) >= 0.57735;
        let t1l = if (useX) PortableMath.sqrt(nx * nx + ny * ny) else PortableMath.sqrt(ny * ny + nz * nz);
        let t1x = if (useX) ny / t1l else 0.0;
        let t1y = if (useX) -nx / t1l else nz / t1l;
        let t1z = if (useX) 0.0 else -ny / t1l;
        let t2x = ny * t1z - nz * t1y;
        let t2y = nz * t1x - nx * t1z;
        let t2z = nx * t1y - ny * t1x;
        Array.put(nx, o, ps); Array.put(ny, o + 1, ps); Array.put(nz, o + 2, ps);
        Array.put(t1x, o + 3, ps); Array.put(t1y, o + 4, ps); Array.put(t1z, o + 5, ps);
        Array.put(t2x, o + 6, ps); Array.put(t2y, o + 7, ps); Array.put(t2z, o + 8, ps);
        Array.put(rax, o + 9, ps); Array.put(ray, o + 10, ps); Array.put(raz, o + 11, ps);
        Array.put(rbx, o + 12, ps); Array.put(rby, o + 13, ps); Array.put(rbz, o + 14, ps);
        Array.put(massAlong(bs, oa, ob, ps, o, nx, ny, nz), o + 15, ps);
        Array.put(massAlong(bs, oa, ob, ps, o, t1x, t1y, t1z), o + 16, ps);
        Array.put(massAlong(bs, oa, ob, ps, o, t2x, t2y, t2z), o + 17, ps);
        Array.put(Vector.get(k * 7 + 6, ptF) - ((rbx - rax) * nx + (rby - ray) * ny + (rbz - raz) * nz), o + 18, ps);
        Array.put(friction, o + 19, ps);
        Array.put(restitution, o + 20, ps);
        let (warmKeys, warmFeatures, warmImpulses) = warm;
        // WhyNot: 点ごとに二分探索しない — 同じ組の点は続けて並ぶので、組の控えの位置は前の点から引き継ぐ（作業の欄 30 を借りる）。
        let key = Vector.get(k, ptK);
        let at = if (k > 0 and Vector.get(k - 1, ptK) == key) Float64.tryToInt32(Array.get((k - 1) * sStride() + 30, ps)) |> Option.getWithDefault(-1)
                 else Physics.Internal.Keys.searchKey(key, warmKeys, 0, Vector.length(warmKeys) - 1);
        Array.put(Int32.toFloat64(at), o + 30, ps);
        let slot = warmSlot(at, feature, warmFeatures);
        if (slot < 0) {
            Array.put(0.0, o + 21, ps); Array.put(0.0, o + 22, ps); Array.put(0.0, o + 23, ps)
        } else {
            let wx = Vector.get(slot * 4 + 1, warmImpulses);
            let wy = Vector.get(slot * 4 + 2, warmImpulses);
            let wz = Vector.get(slot * 4 + 3, warmImpulses);
            Array.put(Vector.get(slot * 4, warmImpulses), o + 21, ps);
            Array.put(wx * t1x + wy * t1y + wz * t1z, o + 22, ps);
            Array.put(wx * t2x + wy * t2y + wz * t2z, o + 23, ps)
        };
        Array.put(relativeAlong(bs, oa, ob, ps, o, nx, ny, nz), o + 24, ps);
        Array.put(0.0, o + 25, ps);
        Array.put(ia, k * 2, pab); Array.put(ib, k * 2 + 1, pab); ()

    /// 方向 d の有効な逆質量（1 / (ma⁻¹ + mb⁻¹ + (r×d)ᵀ I⁻¹ (r×d) を両側）。
    def massAlong(bs: Array[Float64, r], oa: Int32, ob: Int32, ps: Array[Float64, r], o: Int32, dx: Float64, dy: Float64, dz: Float64): Float64 \ Read[r] =
        let rax = Array.get(o + 9, ps);
        let ray = Array.get(o + 10, ps);
        let raz = Array.get(o + 11, ps);
        let rbx = Array.get(o + 12, ps);
        let rby = Array.get(o + 13, ps);
        let rbz = Array.get(o + 14, ps);
        let cax = ray * dz - raz * dy;
        let cay = raz * dx - rax * dz;
        let caz = rax * dy - ray * dx;
        let cbx = rby * dz - rbz * dy;
        let cby = rbz * dx - rbx * dz;
        let cbz = rbx * dy - rby * dx;
        let k = Array.get(oa + 13, bs) + Array.get(ob + 13, bs) + quadratic(bs, oa, cax, cay, caz) + quadratic(bs, ob, cbx, cby, cbz);
        if (k > 0.0) 1.0 / k else 0.0

    /// cᵀ I⁻¹ c（体 o の世界の逆慣性）。
    def quadratic(bs: Array[Float64, r], o: Int32, cx: Float64, cy: Float64, cz: Float64): Float64 \ Read[r] =
        cx * (Array.get(o + 14, bs) * cx + Array.get(o + 15, bs) * cy + Array.get(o + 16, bs) * cz)
        + cy * (Array.get(o + 15, bs) * cx + Array.get(o + 17, bs) * cy + Array.get(o + 18, bs) * cz)
        + cz * (Array.get(o + 16, bs) * cx + Array.get(o + 18, bs) * cy + Array.get(o + 19, bs) * cz)

    /// 接点での b の a に対する相対速度の d 成分。
    def relativeAlong(bs: Array[Float64, r], oa: Int32, ob: Int32, ps: Array[Float64, r], o: Int32, dx: Float64, dy: Float64, dz: Float64): Float64 \ Read[r] =
        let rax = Array.get(o + 9, ps);
        let ray = Array.get(o + 10, ps);
        let raz = Array.get(o + 11, ps);
        let rbx = Array.get(o + 12, ps);
        let rby = Array.get(o + 13, ps);
        let rbz = Array.get(o + 14, ps);
        let wax = Array.get(oa + 10, bs);
        let way = Array.get(oa + 11, bs);
        let waz = Array.get(oa + 12, bs);
        let wbx = Array.get(ob + 10, bs);
        let wby = Array.get(ob + 11, bs);
        let wbz = Array.get(ob + 12, bs);
        let vx = Array.get(ob + 7, bs) + wby * rbz - wbz * rby - Array.get(oa + 7, bs) - (way * raz - waz * ray);
        let vy = Array.get(ob + 8, bs) + wbz * rbx - wbx * rbz - Array.get(oa + 8, bs) - (waz * rax - wax * raz);
        let vz = Array.get(ob + 9, bs) + wbx * rby - wby * rbx - Array.get(oa + 9, bs) - (wax * ray - way * rax);
        vx * dx + vy * dy + vz * dz

    /// アンカーを現在の姿勢で回す。刻みの先頭の姿勢のままでは高速回転でずれる。
    def rotatedAnchor(bs: Array[Float64, r], o: Int32, anchor: Vec3.Vec3): Vec3.Vec3 \ Read[r] =
        let x = Array.get(o + 3, bs); let y = Array.get(o + 4, bs);
        let z = Array.get(o + 5, bs); let w = Array.get(o + 6, bs);
        let tx = 2.0 * (y * anchor#z - z * anchor#y);
        let ty = 2.0 * (z * anchor#x - x * anchor#z);
        let tz = 2.0 * (x * anchor#y - y * anchor#x);
        Vec3.v3(anchor#x + w * tx + y * tz - z * ty,
                anchor#y + w * ty + z * tx - x * tz,
                anchor#z + w * tz + x * ty - y * tx)

    def prepareAxis(bs: Array[Float64, r], ps: Array[Float64, r], oa: Int32, ob: Int32, o: Int32, h: Float64,
                    cfg: Joint3d.Axis, hinge: Bool, delta: Vec3.Vec3): Unit \ Read[r] + Write[r] =
        let put = (i, d) -> {
            Array.put(d#x, o + i, ps);
            Array.put(d#y, o + i + 1, ps);
            Array.put(d#z, o + i + 2, ps)
        };
        let local = Vec3.normalized(cfg#axis);
        let seed = if (Float64.abs(local#x) < 0.8) Vec3.v3(1.0, 0.0, 0.0) else Vec3.v3(0.0, 1.0, 0.0);
        let tangent = Vec3.normalized(Vec3.cross(local, seed));
        let n = rotatedAnchor(bs, oa, local);
        let u = rotatedAnchor(bs, oa, tangent);
        let v = Vec3.cross(n, u);
        let nb = rotatedAnchor(bs, ob, local);
        let ub = rotatedAnchor(bs, ob, tangent);
        let angle = PortableMath.atan2(Vec3.dot(ub, v), Vec3.dot(ub, u));
        let travel = Vec3.dot(delta, n);
        let cross = Vec3.cross(n, nb);
        let sine = Vec3.length(cross);
        let cosine = Vec3.dot(n, nb);
        let tilt = if (sine > 1.0e-10) Vec3.mul(cross, PortableMath.atan2(sine, cosine) / sine)
                   else if (cosine < 0.0) Vec3.mul(u, Num.pi()) else Vec3.zero();
        put(0, n); put(3, u); put(6, v);
        if (not hinge) {
            // レールの回転に伴うアンカー速度も移動量に含める。
            let a = Vec3.v3(Array.get(o + 9, ps), Array.get(o + 10, ps), Array.get(o + 11, ps));
            put(9, Vec3.add(a, Vec3.mul(n, travel)))
        } else ();
        put(15, delta);
        put(18, if (hinge) tilt else Vec3.add(tilt, Vec3.mul(n, angle)));
        Array.put(0.0, o + 21, ps);
        Array.put(if (hinge) angle else travel, o + 22, ps);
        Array.put(h, o + 23, ps)

    def driveImpulse(ps: Array[Float64, r], o: Int32, cfg: Joint3d.Axis, hinge: Bool, speed: Float64, mass: Float64): Float64 \ Read[r] + Write[r] =
        let at = i -> Array.get(o + i, ps);
        let h = at(23);
        let old = at(21);
        let cap = cfg#maxEffort * h;
        let motor = Num.clamp(-cap, cap, old + mass * (cfg#speed - speed));
        Array.put(motor, o + 21, ps);
        let coord = at(22);
        if (hinge and cfg#lower <= -1.0 * Num.pi() and cfg#upper >= Num.pi()) motor - old
        else {
            let limit = d -> if (d > 0.0) Float64.min(maxPushout(), 0.25 * d / h) else d / h;
            let lo = mass * (limit(cfg#lower - coord) - speed);
            let hi = mass * (-1.0 * limit(coord - cfg#upper) - speed);
            Num.clamp(lo, hi, motor - old)
        }

    // 支点から重心が遠いと、並進を拘束する反復と角速度を止める反復が互いに打ち消し合う。
    // 片端が固定なら、支点まわりの角運動量を保存して残り 1 自由度を直接解ける。
    def solvePivot(bs: Array[Float64, r], ps: Array[Float64, r], o: Int32, body: Int32, fixedA: Bool, cfg: Joint3d.Axis): Unit \ Read[r] + Write[r] =
        let read = (a, i) -> Vec3.v3(Array.get(i, a), Array.get(i + 1, a), Array.get(i + 2, a));
        let put = (i, v) -> {
            Array.put(v#x, i, bs); Array.put(v#y, i + 1, bs); Array.put(v#z, i + 2, bs)
        };
        let sign = if (fixedA) 1.0 else -1.0;
        let local = Vec3.normalized(cfg#axis);
        let n = if (fixedA) read(ps, o) else rotatedAnchor(bs, body, local);
        let lever = read(ps, o + (if (fixedA) 12 else 9));
        let tangent = Vec3.cross(lever, n);
        let gain = -0.25 * sign / Array.get(o + 23, ps);
        let correct = d -> Vec3.mul(d, Num.clamp(-maxPushout(), maxPushout(), gain * Vec3.length(d)) / Float64.max(1.0e-12, Vec3.length(d)));
        let tilt = correct(read(ps, o + 18));
        let drift = Vec3.add(correct(read(ps, o + 15)), Vec3.cross(lever, tilt));
        let x = rotatedAnchor(bs, body, Vec3.v3(1.0, 0.0, 0.0));
        let y = rotatedAnchor(bs, body, Vec3.v3(0.0, 1.0, 0.0));
        let z = rotatedAnchor(bs, body, Vec3.v3(0.0, 0.0, 1.0));
        let col = (u, i) -> Vec3.mul(u, Vec3.dot(n, u) / Array.get(body + i, bs));
        let inertia = Vec3.add(col(x, 20), Vec3.add(col(y, 21), col(z, 22)));
        let mass = 1.0 / Array.get(body + 13, bs);
        let moment = Vec3.dot(inertia, n) + mass * Vec3.dot(tangent, tangent);
        let momentum = Vec3.dot(inertia, Vec3.sub(read(bs, body + 10), tilt))
            + mass * Vec3.dot(tangent, Vec3.sub(read(bs, body + 7), drift));
        let motor = driveImpulse(ps, o, cfg, true, sign * momentum / moment, moment);
        let rate = (momentum + sign * motor) / moment;
        put(body + 10, Vec3.add(tilt, Vec3.mul(n, rate)));
        put(body + 7, Vec3.add(drift, Vec3.mul(tangent, rate)))

    def solveAxis(sv: Solve[r], ps: Array[Float64, r], k: Int32, oa: Int32, ob: Int32, cfg: Joint3d.Axis, hinge: Bool): Unit \ Read[r] + Write[r] =
        let bs = sv#bs;
        let o = k * sStride();
        let at = i -> Array.get(o + i, ps);
        let h = at(23);
        let row = (i, angular, drive) -> {
            let x = at(i); let y = at(i + 1); let z = at(i + 2);
            let speed = if (angular) {
                let diff = t -> Array.get(ob + t, bs) - Array.get(oa + t, bs);
                x * diff(10) + y * diff(11) + z * diff(12)
            } else relativeAlong(bs, oa, ob, ps, o, x, y, z);
            let mass = if (angular) {
                let inv = quadratic(bs, oa, x, y, z) + quadratic(bs, ob, x, y, z);
                if (inv > 0.0) 1.0 / inv else 0.0
            } else massAlong(bs, oa, ob, ps, o, x, y, z);
            let impulse = if (drive) {
                driveImpulse(ps, o, cfg, hinge, speed, mass)
            } else {
                let j = if (angular) 18 else 15;
                let err = x * at(j) + y * at(j + 1) + z * at(j + 2);
                -1.0 * mass * (speed + Num.clamp(-maxPushout(), maxPushout(), 0.25 * err / h))
            };
            if (impulse == 0.0) ()
            else if (angular) {
                spin(bs, oa, -1.0, x * impulse, y * impulse, z * impulse);
                spin(bs, ob, 1.0, x * impulse, y * impulse, z * impulse)
            } else impulseAt(bs, ps, sv#pab, k, x * impulse, y * impulse, z * impulse)
        };
        row(3, false, false); row(6, false, false);
        row(3, true, false); row(6, true, false);
        row(0, not hinge, false);
        row(0, hinge, true)

    /// 接触と同じ有効質量・角速度・インパルスの計算を使うため、接触の後ろに同じ幅で並べる。
    def prepareJoints(sv: Solve[r], ps: Array[Float64, r], h: Float64, m: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= Vector.length(sv#joints)) ()
        else {
            let j = Vector.get(i, sv#joints)#joint;
            let k = m + i;
            let o = k * sStride();
            let oa = Array.get(k * 2, sv#pab) * bStride();
            let ob = Array.get(k * 2 + 1, sv#pab) * bStride();
            let a = rotatedAnchor(sv#bs, oa, j#anchorA);
            let b = rotatedAnchor(sv#bs, ob, j#anchorB);
            Array.put(a#x, o + 9, ps); Array.put(a#y, o + 10, ps); Array.put(a#z, o + 11, ps);
            Array.put(b#x, o + 12, ps); Array.put(b#y, o + 13, ps); Array.put(b#z, o + 14, ps);
            let dx = Array.get(ob, sv#bs) - Array.get(oa, sv#bs) + b#x - a#x;
            let dy = Array.get(ob + 1, sv#bs) - Array.get(oa + 1, sv#bs) + b#y - a#y;
            let dz = Array.get(ob + 2, sv#bs) - Array.get(oa + 2, sv#bs) + b#z - a#z;
            match j#kind {
                case Joint3d.Kind.Hinge(cfg) => prepareAxis(sv#bs, ps, oa, ob, o, h, cfg, true, Vec3.v3(dx, dy, dz))
                case Joint3d.Kind.Slider(cfg) => prepareAxis(sv#bs, ps, oa, ob, o, h, cfg, false, Vec3.v3(dx, dy, dz))
                case _ => {
                    let len = PortableMath.sqrt(dx * dx + dy * dy + dz * dz);
                    let (x, y, z) = if (len > 1.0e-12) (dx / len, dy / len, dz / len) else (1.0, 0.0, 0.0);
                    Array.put(x, o, ps); Array.put(y, o + 1, ps); Array.put(z, o + 2, ps);
                    let mass = massAlong(sv#bs, oa, ob, ps, o, x, y, z);
                    Array.put(len, o + 24, ps);
                    let error = len - j#length;
                    // バネは陰的に積分する。反復ごとにバネの力を丸ごと加えると反復数で硬さが変わる。
                    let (scale, bias, feedback) = match j#kind {
                        case Joint3d.Kind.Spring(s) =>
                            let stiff = h * h * s#stiffness > mass or h * s#damping > mass;
                            let t = if (stiff) h * (s#damping + h * s#stiffness) else h * s#damping;
                            let f = mass / (mass + t);
                            (t * f, h * s#stiffness * error * f, f)
                        case Joint3d.Kind.Rope if error < 0.0 => (mass, mass * error / h, 0.0)
                        case _ => (mass, mass * Float64.max(-maxPushout(), Float64.min(maxPushout(), 0.25 * error / h)), 0.0)
                    };
                    Array.put(scale, o + 15, ps);
                    Array.put(bias, o + 16, ps);
                    Array.put(feedback, o + 17, ps);
                    Array.put(0.0, o + 21, ps)
                }
            };
            prepareJoints(sv, ps, h, m, i + 1)
        }

    /// ロープの制限は累積値にかける。接触で速度が変わったら、余分に加えた張力を戻せる。
    def solveJoints(sv: Solve[r], ps: Array[Float64, r], m: Int32, i: Int32, stride: Int32): Unit \ Read[r] + Write[r] =
        if (i < 0 or i >= Vector.length(sv#joints)) ()
        else {
            let k = m + i;
            let o = k * sStride();
            let oa = Array.get(k * 2, sv#pab) * bStride();
            let ob = Array.get(k * 2 + 1, sv#pab) * bStride();
            match Vector.get(i, sv#joints)#joint#kind {
                case Joint3d.Kind.Hinge(cfg) =>
                    if (Array.get(oa + 13, sv#bs) == 0.0) solvePivot(sv#bs, ps, o, ob, true, cfg)
                    else if (Array.get(ob + 13, sv#bs) == 0.0) solvePivot(sv#bs, ps, o, oa, false, cfg)
                    else solveAxis(sv, ps, k, oa, ob, cfg, true)
                case Joint3d.Kind.Slider(cfg) => solveAxis(sv, ps, k, oa, ob, cfg, false)
                case _ => {
                    let x = Array.get(o, ps); let y = Array.get(o + 1, ps); let z = Array.get(o + 2, ps);
                    let v = relativeAlong(sv#bs, oa, ob, ps, o, x, y, z);
                    let old = Array.get(o + 21, ps);
                    let next = old - (Array.get(o + 15, ps) * v + Array.get(o + 16, ps) + Array.get(o + 17, ps) * old);
                    let total = match Vector.get(i, sv#joints)#joint#kind {
                        case Joint3d.Kind.Rope => Float64.min(0.0, next)
                        case _ => next
                    };
                    Array.put(total, o + 21, ps);
                    let delta = total - old;
                    if (delta != 0.0) impulseAt(sv#bs, ps, sv#pab, k, delta * x, delta * y, delta * z) else ()
                }
            };
            solveJoints(sv, ps, m, i + stride, stride)
        }

    /// 固定された支点を共有するだけの接触まで反復すると、離れた剛体の軌道が変わる。
    def jointContacts(rc: Region[r], sv: Solve[r], m: Int32): Vector[Int32] \ Read[r] + Write[r] =
        if (m == 0 or Vector.isEmpty(sv#joints)) Vector.empty()
        else {
            let linked = Array.repeat(rc, sv#n, false);
            let contacts = MutList.empty(rc);
            def mark(i: Int32): Unit \ Read[r] + Write[r] =
                if (i >= Array.length(sv#pab)) ()
                else {
                    let body = Array.get(i, sv#pab);
                    Array.put(Array.get(body, sv#dyn), body, linked);
                    mark(i + 1)
                };
            def collect(k: Int32): Unit \ Read[r] + Write[r] =
                if (k >= m) ()
                else {
                    if (Array.get(Array.get(k * 2, sv#pab), linked) or Array.get(Array.get(k * 2 + 1, sv#pab), linked))
                        MutList.push(k, contacts) else ();
                    collect(k + 1)
                };
            mark(m * 2);
            collect(0);
            MutList.toVector(contacts)
        }

    def solveJointContacts(sv: Solve[r], ps: Array[Float64, r], sub: Substep, i: Int32, stride: Int32): Unit \ Read[r] + Write[r] =
        if (i < 0 or i >= Vector.length(sub#contacts)) ()
        else {
            let k = Vector.get(i, sub#contacts);
            solveNormal(sv#bs, ps, sv#pab, sub#soft, true, k);
            solveFriction(sv#bs, ps, sv#pab, k);
            solveJointContacts(sv, ps, sub, i + stride, stride)
        }

    // 隣接する二行だけが動体を共有する場合に限る。枝分かれや閉路では行列の帯の外にも項が残る。
    pub def chainOrder(rc: Region[r], js: Vector[PhysicsWorld3d.Internal.Data.JointEntry], pab: Array[Int32, r], m: Int32, count: Int32): Int32 \ Read[r] + Write[r] =
        let n = Vector.length(js);
        def loop(i: Int32, last: Int32, seen: Array[Bool, r], dir: Int32): Int32 \ Read[r] + Write[r] =
            if (i < 0 or i >= n) dir else {
                let j = Vector.get(i, js)#joint;
                let centered = p -> p#x == 0.0 and p#y == 0.0 and p#z == 0.0;
                let b = Array.get(2 * (m + i) + 1, pab);
                let used = Array.get(b, seen);
                match j#kind {
                    case Joint3d.Kind.Distance if j#a == last and centered(j#anchorA) and centered(j#anchorB) and not used =>
                        Array.put(true, b, seen);
                        loop(i + dir, j#b, seen, dir)
                    case _ => 0
                }
            };
        if (n < 2) 0 else {
            let first = if (Vector.get(0, js)#joint#b == Vector.get(1, js)#joint#a) 0 else n - 1;
            let a = Vector.get(first, js)#joint#a;
            let seen = Array.repeat(rc, count, false);
            Array.put(true, Array.get(2 * (m + first), pab), seen);
            loop(first, a, seen, if (first == 0) 1 else -1)
        }

    def anchored(sv: Solve[r], m: Int32): Bool \ Read[r] =
        let end = m + Vector.length(sv#joints) - 1;
        let fixed = i -> not Array.get(Array.get(i, sv#pab), sv#dyn);
        sv#chain != 0 and fixed(2 * (if (sv#chain == 1) m else end)) and fixed(2 * (if (sv#chain == 1) end else m) + 1)

    // 両端固定の直線は特異になる。余長の解消を速度に混ぜると折れ始めに巨大な速度が出る。
    def projectLinks(sv: Solve[r], m: Int32, i: Int32, dir: Int32, left: Int32, worst: Float64): Unit \ Read[r] + Write[r] =
        if (i < 0 or i >= Vector.length(sv#joints)) {
            if (left <= 1 or worst < 1.0e-7) () else projectLinks(sv, m, i - dir, -dir, left - 1, 0.0)
        } else {
            let a = Array.get((m + i) * 2, sv#pab) * bStride();
            let b = Array.get((m + i) * 2 + 1, sv#pab) * bStride();
            let ma = Array.get(a + 13, sv#bs);
            let mb = Array.get(b + 13, sv#bs);
            let diff = t -> Array.get(b + t, sv#bs) - Array.get(a + t, sv#bs);
            let x = diff(0); let y = diff(1); let z = diff(2);
            let len = PortableMath.sqrt(x*x + y*y + z*z);
            let rest = Vector.get(i, sv#joints)#joint#length;
            let err = len - rest;
            let shift = (t, d) -> {
                let correction = d * err / (ma + mb);
                Array.put(Array.get(a + t, sv#bs) + ma * correction, a + t, sv#bs);
                Array.put(Array.get(b + t, sv#bs) - mb * correction, b + t, sv#bs)
            };
            if (len > 1.0e-12) { shift(0, x / len); shift(1, y / len); shift(2, z / len) } else ();
            projectLinks(sv, m, i + dir, dir, left, Float64.max(worst, Float64.abs(err) / rest))
        }

    // 三重対角行列の前進消去。ピボットを全て確認するまで速度は変更しない。
    def chainForward(sv: Solve[r], ps: Array[Float64, r], m: Int32, i: Int32, h: Float64): Bool \ Read[r] + Write[r] =
        if (i < 0 or i >= Vector.length(sv#joints)) true else {
            let k = m + i;
            let o = k * sStride();
            let prev = o - sv#chain * sStride();
            let a = Array.get(k * 2, sv#pab) * bStride();
            let b = Array.get(k * 2 + 1, sv#pab) * bStride();
            let ma = Array.get(a + 13, sv#bs);
            let diag = ma + Array.get(b + 13, sv#bs);
            let first = i - sv#chain < 0 or i - sv#chain >= Vector.length(sv#joints);
            let dot = d -> Array.get(o + d, ps) * Array.get(prev + d, ps);
            let off = if (first) 0.0 else -ma * (dot(0) + dot(1) + dot(2));
            let factor = if (first) 0.0 else off / Array.get(prev + 25, ps);
            let pivot = diag - factor * off;
            if (pivot <= 1.0e-10 * diag) false else {
                let dv = t -> Array.get(b + t, sv#bs) - Array.get(a + t, sv#bs);
                let x = dv(7); let y = dv(8); let z = dv(9);
                let speed = x * Array.get(o, ps) + y * Array.get(o + 1, ps) + z * Array.get(o + 2, ps);
                let len = Vector.get(i, sv#joints)#joint#length;
                let sideways = Float64.max(0.0, x*x + y*y + z*z - speed*speed);
                let target = PortableMath.sqrt(Float64.max(0.5 * len * len, len * len - h * h * sideways));
                let rhs = if (h == 0.0) -speed else Num.clamp(-maxPushout(), maxPushout(), (target - Array.get(o + 24, ps)) / h) - speed;
                Array.put(pivot, o + 25, ps);
                Array.put(if (first) rhs else rhs - factor * Array.get(prev + 26, ps), o + 26, ps);
                Array.put(off, o + 27, ps);
                chainForward(sv, ps, m, i + sv#chain, h)
            }
        }

    def chainBack(sv: Solve[r], ps: Array[Float64, r], m: Int32, i: Int32, carry: Float64): Unit \ Read[r] + Write[r] =
        if (i < 0 or i >= Vector.length(sv#joints)) () else {
            let o = (m + i) * sStride();
            let j = (Array.get(o + 26, ps) - carry) / Array.get(o + 25, ps);
            Array.put(Array.get(o + 21, ps) + j, o + 21, ps);
            impulseAt(sv#bs, ps, sv#pab, m + i, j * Array.get(o, ps), j * Array.get(o + 1, ps), j * Array.get(o + 2, ps));
            chainBack(sv, ps, m, i - sv#chain, j * Array.get(o + 27, ps))
        }

    /// 接触と拘束が同じ剛体を押す場合に、双方のインパルスを反復して合わせる。
    def jointRounds(sv: Solve[r], ps: Array[Float64, r], sub: Substep, m: Int32, direction: Int32, left: Int32): Unit \ Read[r] + Write[r] =
        if (left <= 0) ()
        else {
            let stride = if (direction == 0) 1 else -1;
            let (_, _, _, _, h) = sub#soft;
            let last = Vector.length(sv#joints) - 1;
            if (sv#chain != 0 and chainForward(sv, ps, m, if (sv#chain == 1) 0 else last, if (anchored(sv, m)) 0.0 else h))
                chainBack(sv, ps, m, if (sv#chain == 1) last else 0, 0.0)
            else solveJoints(sv, ps, m, if (direction == 0) 0 else Vector.length(sv#joints) - 1, stride);
            if (left > 1) solveJointContacts(sv, ps, sub, if (direction == 0) Vector.length(sub#contacts) - 1 else 0, -stride) else ();
            jointRounds(sv, ps, sub, m, 1 - direction, left - 1)
        }

    type alias Substep = { contacts = Vector[Int32], gx = Float64, gy = Float64, gz = Float64, soft = Soft }

    // 反復の途中の力積を足すと、反復回数によって荷重が変わる。
    def recordLoads(sv: Solve[r], ps: Array[Float64, r], m: Int32, h: Float64, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= Vector.length(sv#joints)) () else {
            let tension = -1.0 * Array.get((m + i) * sStride() + 21, ps);
            Array.put(Array.get(i * 2, sv#loads) + tension, i * 2, sv#loads);
            Array.put(Float64.max(Array.get(i * 2 + 1, sv#loads), Float64.abs(tension) / h), i * 2 + 1, sv#loads);
            recordLoads(sv, ps, m, h, i + 1)
        }

    def substepLoop(sv: Solve[r], ps: Array[Float64, r], m: Int32, sub: Substep, left: Int32): Unit \ Read[r] + Write[r] =
        if (left <= 0) ()
        else {
            let soft = sub#soft;
            gravityFrom(sv, sub, 0, sv#n);
            warmAll(sv#bs, ps, sv#pab, 0, m);
            let (_, _, _, _, h) = soft;
            let direction = Int32.modulo(left, 2);
            softRounds(sv#bs, ps, sv#pab, soft, true, m, direction);
            if (not Vector.isEmpty(sv#joints)) {
                prepareJoints(sv, ps, h, m, 0);
                jointRounds(sv, ps, sub, m, direction, 6);
                recordLoads(sv, ps, m, h, 0)
            } else ();
            integrateFrom(sv#bs, sv#dyn, h, 0, sv#n);
            if (anchored(sv, m)) projectLinks(sv, m, 0, 1, 24, 0.0) else ();
            softRounds(sv#bs, ps, sv#pab, soft, false, m, Int32.modulo(left + 1, 2));
            substepLoop(sv, ps, m, sub, left - 1)
        }

    // WhyNot: 0 の成分を足さない — 速さの 0.0 に 0.0 を足すと -0.0 が +0.0 に変わり、指紋が重力の向きだけで分かれる。
    def gravityFrom(sv: Solve[r], g: Substep, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            let bs = sv#bs;
            if (Array.get(i, sv#dyn)) {
                let o = i * bStride();
                if (g#gx != 0.0) Array.put(Array.get(o + 7, bs) + g#gx, o + 7, bs) else ();
                if (g#gy != 0.0) Array.put(Array.get(o + 8, bs) + g#gy, o + 8, bs) else ();
                if (g#gz != 0.0) Array.put(Array.get(o + 9, bs) + g#gz, o + 9, bs) else ();
                let p = Array.get(i, sv#active) * 4;
                let (_, _, _, _, h) = g#soft;
                Array.put(Array.get(o + 7, bs) / (1.0 + h * Vector.get(p + 2, sv#props)), o + 7, bs);
                Array.put(Array.get(o + 8, bs) / (1.0 + h * Vector.get(p + 2, sv#props)), o + 8, bs);
                Array.put(Array.get(o + 9, bs) / (1.0 + h * Vector.get(p + 2, sv#props)), o + 9, bs);
                Array.put(Array.get(o + 10, bs) / (1.0 + h * Vector.get(p + 3, sv#props)), o + 10, bs);
                Array.put(Array.get(o + 11, bs) / (1.0 + h * Vector.get(p + 3, sv#props)), o + 11, bs);
                Array.put(Array.get(o + 12, bs) / (1.0 + h * Vector.get(p + 3, sv#props)), o + 12, bs)
            } else ();
            gravityFrom(sv, g, i + 1, n)
        }

    def integrateFrom(bs: Array[Float64, r], dyn: Array[Bool, r], dt: Float64, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            if (Array.get(i, dyn)) integrateOne(bs, dt, i * bStride()) else ();
            integrateFrom(bs, dyn, dt, i + 1, n)
        }

    // WhyNot: ジャイロの項（ω × Iω）を入れない — 箱の山では効かず、入れると陰的に解く要がある（Bullet の既定も入れない）。
    /// 位置と向きを進める。向きは q + ½·dt·(ω·q) を足して長さ 1 へ戻す（三角関数なし）。
    def integrateOne(bs: Array[Float64, r], dt: Float64, o: Int32): Unit \ Read[r] + Write[r] =
        Array.put(Array.get(o, bs) + Array.get(o + 7, bs) * dt, o, bs);
        Array.put(Array.get(o + 1, bs) + Array.get(o + 8, bs) * dt, o + 1, bs);
        Array.put(Array.get(o + 2, bs) + Array.get(o + 9, bs) * dt, o + 2, bs);
        let wx = Array.get(o + 10, bs);
        let wy = Array.get(o + 11, bs);
        let wz = Array.get(o + 12, bs);
        let qx = Array.get(o + 3, bs);
        let qy = Array.get(o + 4, bs);
        let qz = Array.get(o + 5, bs);
        let qw = Array.get(o + 6, bs);
        let hd = 0.5 * dt;
        let x1 = qx + hd * (qw * wx + wy * qz - wz * qy);
        let y1 = qy + hd * (qw * wy + wz * qx - wx * qz);
        let z1 = qz + hd * (qw * wz + wx * qy - wy * qx);
        let w1 = qw + hd * (-(wx * qx + wy * qy + wz * qz));
        let len = PortableMath.sqrt(x1 * x1 + y1 * y1 + z1 * z1 + w1 * w1);
        let nx = x1 / len;
        let ny = y1 / len;
        let nz = z1 / len;
        let nw = w1 / len;
        Array.put(nx, o + 3, bs); Array.put(ny, o + 4, bs);
        Array.put(nz, o + 5, bs); Array.put(nw, o + 6, bs);
        let x0 = Array.get(o + 27, bs);
        let y0 = Array.get(o + 28, bs);
        let z0 = Array.get(o + 29, bs);
        let w0 = Array.get(o + 30, bs);
        Array.put(-nw * x0 + nx * w0 - ny * z0 + nz * y0, o + 32, bs);
        Array.put(-nw * y0 + ny * w0 - nz * x0 + nx * z0, o + 33, bs);
        Array.put(-nw * z0 + nz * w0 - nx * y0 + ny * x0, o + 34, bs);
        Array.put(nw * w0 + nx * x0 + ny * y0 + nz * z0, o + 35, bs);
        refreshInertia(bs, o);
        ()

    def warmAll(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], k: Int32, m: Int32): Unit \ Read[r] + Write[r] =
        if (k >= m) ()
        else {
            let o = k * sStride();
            let jn = Array.get(o + 21, ps);
            let j1 = Array.get(o + 22, ps);
            let j2 = Array.get(o + 23, ps);
            if (jn != 0.0 or j1 != 0.0 or j2 != 0.0) {
                impulseAt(bs, ps, pab, k,
                          jn * Array.get(o, ps) + j1 * Array.get(o + 3, ps) + j2 * Array.get(o + 6, ps),
                          jn * Array.get(o + 1, ps) + j1 * Array.get(o + 4, ps) + j2 * Array.get(o + 7, ps),
                          jn * Array.get(o + 2, ps) + j1 * Array.get(o + 5, ps) + j2 * Array.get(o + 8, ps))
            } else ();
            warmAll(bs, ps, pab, k + 1, m)
        }

    /// count は 0 なら前から・1 なら後ろから 1 回（回ごとに入れ替える）。
    // WhyNot: いつも同じ順で解かない — 先に解いた側へ偏って、積んだ箱の塔が倒れた（2D の記録）。
    def softRounds(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], soft: Soft, useBias: Bool, m: Int32, direction: Int32): Unit \ Read[r] + Write[r] =
        if (direction == 1) { solveBack(bs, ps, pab, soft, useBias, m - 1); () } else { solveAll(bs, ps, pab, soft, useBias, 0, m); () }

    def solveBack(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], soft: Soft, useBias: Bool, k: Int32): Unit \ Read[r] + Write[r] =
        if (k < 0) ()
        else {
            solveNormal(bs, ps, pab, soft, useBias, k);
            solveFriction(bs, ps, pab, k);
            solveBack(bs, ps, pab, soft, useBias, k - 1)
        }

    def solveAll(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], soft: Soft, useBias: Bool, k: Int32, m: Int32): Unit \ Read[r] + Write[r] =
        if (k >= m) ()
        else {
            solveNormal(bs, ps, pab, soft, useBias, k);
            solveFriction(bs, ps, pab, k);
            solveAll(bs, ps, pab, soft, useBias, k + 1, m)
        }

    /// 点 k の法線（ばねで柔らかくした押し返し）を 1 回解く。
    // WhyNot: 離れを刻みの頭の離れに体の動きを足して出す — substep ごとにナローフェーズを回さない。
    def solveNormal(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], soft: Soft, useBias: Bool, k: Int32): Unit \ Read[r] + Write[r] =
        let o = k * sStride();
        let oa = Array.get(k * 2, pab) * bStride();
        let ob = Array.get(k * 2 + 1, pab) * bStride();
        let rax = Array.get(o + 9, ps);
        let ray = Array.get(o + 10, ps);
        let raz = Array.get(o + 11, ps);
        let rbx = Array.get(o + 12, ps);
        let rby = Array.get(o + 13, ps);
        let rbz = Array.get(o + 14, ps);
        let (ax, ay, az) = if (Array.get(oa + 13, bs) == 0.0) (rax, ray, raz) else {
            let qx = Array.get(oa + 32, bs); let qy = Array.get(oa + 33, bs); let qz = Array.get(oa + 34, bs); let qw = Array.get(oa + 35, bs);
            let tx = 2.0 * (qy * raz - qz * ray); let ty = 2.0 * (qz * rax - qx * raz); let tz = 2.0 * (qx * ray - qy * rax);
            (rax + qw * tx + (qy * tz - qz * ty), ray + qw * ty + (qz * tx - qx * tz), raz + qw * tz + (qx * ty - qy * tx))
        };
        let (bx, by, bz) = if (Array.get(ob + 13, bs) == 0.0) (rbx, rby, rbz) else {
            let qx = Array.get(ob + 32, bs); let qy = Array.get(ob + 33, bs); let qz = Array.get(ob + 34, bs); let qw = Array.get(ob + 35, bs);
            let tx = 2.0 * (qy * rbz - qz * rby); let ty = 2.0 * (qz * rbx - qx * rbz); let tz = 2.0 * (qx * rby - qy * rbx);
            (rbx + qw * tx + (qy * tz - qz * ty), rby + qw * ty + (qz * tx - qx * tz), rbz + qw * tz + (qx * ty - qy * tx))
        };
        let nx = Array.get(o, ps);
        let ny = Array.get(o + 1, ps);
        let nz = Array.get(o + 2, ps);
        let dx = Array.get(ob, bs) - Array.get(ob + 24, bs) - (Array.get(oa, bs) - Array.get(oa + 24, bs)) + bx - ax;
        let dy = Array.get(ob + 1, bs) - Array.get(ob + 25, bs) - (Array.get(oa + 1, bs) - Array.get(oa + 25, bs)) + by - ay;
        let dz = Array.get(ob + 2, bs) - Array.get(ob + 26, bs) - (Array.get(oa + 2, bs) - Array.get(oa + 26, bs)) + bz - az;
        let sep = Array.get(o + 18, ps) + dx * nx + dy * ny + dz * nz;
        let speculative = sep > 0.0;
        let (biasRate, softMass, softImpulse, invH, _) = soft;
        let bias = if (speculative) sep * invH else if (useBias) Float64.max(biasRate * Float64.min(0.0, sep + slop()), -maxPushout()) else 0.0;
        let massScale = if (speculative or not useBias) 1.0 else softMass;
        let impulseScale = if (speculative or not useBias) 0.0 else softImpulse;
        let wax = Array.get(oa + 10, bs); let way = Array.get(oa + 11, bs); let waz = Array.get(oa + 12, bs);
        let wbx = Array.get(ob + 10, bs); let wby = Array.get(ob + 11, bs); let wbz = Array.get(ob + 12, bs);
        let rvx = Array.get(ob + 7, bs) + wby * rbz - wbz * rby - Array.get(oa + 7, bs) - (way * raz - waz * ray);
        let rvy = Array.get(ob + 8, bs) + wbz * rbx - wbx * rbz - Array.get(oa + 8, bs) - (waz * rax - wax * raz);
        let rvz = Array.get(ob + 9, bs) + wbx * rby - wby * rbx - Array.get(oa + 9, bs) - (wax * ray - way * rax);
        let vn = rvx * nx + rvy * ny + rvz * nz;
        let old = Array.get(o + 21, ps);
        let delta = -Array.get(o + 15, ps) * massScale * (vn + bias) - impulseScale * old;
        let total = Float64.max(old + delta, 0.0);
        Array.put(total, o + 21, ps);
        Array.put(Float64.max(Array.get(o + 25, ps), total), o + 25, ps);
        let d = total - old;
        if (d != 0.0) impulseAt(bs, ps, pab, k, d * nx, d * ny, d * nz) else ();
        ()

    /// 点 k の摩擦（法線の衝撃 × 摩擦係数の円で挟む）を 1 回解く。
    def solveFriction(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], k: Int32): Unit \ Read[r] + Write[r] =
        let o = k * sStride();
        let oa = Array.get(k * 2, pab) * bStride();
        let ob = Array.get(k * 2 + 1, pab) * bStride();
        let t1x = Array.get(o + 3, ps);
        let t1y = Array.get(o + 4, ps);
        let t1z = Array.get(o + 5, ps);
        let t2x = Array.get(o + 6, ps);
        let t2y = Array.get(o + 7, ps);
        let t2z = Array.get(o + 8, ps);
        let rax = Array.get(o + 9, ps); let ray = Array.get(o + 10, ps); let raz = Array.get(o + 11, ps);
        let rbx = Array.get(o + 12, ps); let rby = Array.get(o + 13, ps); let rbz = Array.get(o + 14, ps);
        let wax = Array.get(oa + 10, bs); let way = Array.get(oa + 11, bs); let waz = Array.get(oa + 12, bs);
        let wbx = Array.get(ob + 10, bs); let wby = Array.get(ob + 11, bs); let wbz = Array.get(ob + 12, bs);
        let vx = Array.get(ob + 7, bs) + wby * rbz - wbz * rby - Array.get(oa + 7, bs) - (way * raz - waz * ray);
        let vy = Array.get(ob + 8, bs) + wbz * rbx - wbx * rbz - Array.get(oa + 8, bs) - (waz * rax - wax * raz);
        let vz = Array.get(ob + 9, bs) + wbx * rby - wby * rbx - Array.get(oa + 9, bs) - (wax * ray - way * rax);
        let v1 = vx * t1x + vy * t1y + vz * t1z;
        let v2 = vx * t2x + vy * t2y + vz * t2z;
        let old1 = Array.get(o + 22, ps);
        let old2 = Array.get(o + 23, ps);
        let a1 = old1 - Array.get(o + 16, ps) * v1;
        let a2 = old2 - Array.get(o + 17, ps) * v2;
        let limit = Array.get(o + 19, ps) * Array.get(o + 21, ps);
        let mag2 = a1 * a1 + a2 * a2;
        let scale = if (mag2 > limit * limit) (if (mag2 > 0.0) limit / PortableMath.sqrt(mag2) else 0.0) else 1.0;
        let n1 = a1 * scale;
        let n2 = a2 * scale;
        Array.put(n1, o + 22, ps);
        Array.put(n2, o + 23, ps);
        let d1 = n1 - old1;
        let d2 = n2 - old2;
        if (d1 != 0.0 or d2 != 0.0) impulseAt(bs, ps, pab, k, d1 * t1x + d2 * t2x, d1 * t1y + d2 * t2y, d1 * t1z + d2 * t2z) else ();
        ()

    /// 跳ね返り（刻みの頭に bounceThreshold より速く近づいていて、押し返しが働いた点だけ）。
    def restitutionAll(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], k: Int32, m: Int32): Unit \ Read[r] + Write[r] =
        if (k >= m) ()
        else {
            let o = k * sStride();
            let e = Array.get(o + 20, ps);
            let vn0 = Array.get(o + 24, ps);
            if (e > 0.0 and vn0 < -bounceThreshold() and Array.get(o + 25, ps) > 0.0) {
                let oa = Array.get(k * 2, pab) * bStride();
                let ob = Array.get(k * 2 + 1, pab) * bStride();
                let nx = Array.get(o, ps);
                let ny = Array.get(o + 1, ps);
                let nz = Array.get(o + 2, ps);
                let vn = relativeAlong(bs, oa, ob, ps, o, nx, ny, nz);
                let old = Array.get(o + 21, ps);
                let total = Float64.max(old - Array.get(o + 15, ps) * (vn + e * vn0), 0.0);
                Array.put(total, o + 21, ps);
                let d = total - old;
                impulseAt(bs, ps, pab, k, d * nx, d * ny, d * nz)
            } else ();
            restitutionAll(bs, ps, pab, k + 1, m)
        }

    /// 点 k に衝撃 J を掛ける（a から引き、b へ足す）。
    def impulseAt(bs: Array[Float64, r], ps: Array[Float64, r], pab: Array[Int32, r], k: Int32, jx: Float64, jy: Float64, jz: Float64): Unit \ Read[r] + Write[r] =
        let o = k * sStride();
        let oa = Array.get(k * 2, pab) * bStride();
        let ob = Array.get(k * 2 + 1, pab) * bStride();
        let ima = Array.get(oa + 13, bs);
        let imb = Array.get(ob + 13, bs);
        if (ima != 0.0) {
            Array.put(Array.get(oa + 7, bs) - jx * ima, oa + 7, bs);
            Array.put(Array.get(oa + 8, bs) - jy * ima, oa + 8, bs);
            Array.put(Array.get(oa + 9, bs) - jz * ima, oa + 9, bs);
            let rax = Array.get(o + 9, ps);
            let ray = Array.get(o + 10, ps);
            let raz = Array.get(o + 11, ps);
            spin(bs, oa, -1.0, ray * jz - raz * jy, raz * jx - rax * jz, rax * jy - ray * jx)
        } else ();
        if (imb != 0.0) {
            Array.put(Array.get(ob + 7, bs) + jx * imb, ob + 7, bs);
            Array.put(Array.get(ob + 8, bs) + jy * imb, ob + 8, bs);
            Array.put(Array.get(ob + 9, bs) + jz * imb, ob + 9, bs);
            let rbx = Array.get(o + 12, ps);
            let rby = Array.get(o + 13, ps);
            let rbz = Array.get(o + 14, ps);
            spin(bs, ob, 1.0, rby * jz - rbz * jy, rbz * jx - rbx * jz, rbx * jy - rby * jx)
        } else ();
        ()

    /// 体 o の角速度へ sgn · I⁻¹ · (トルクの衝撃) を足す。
    pub def spin(bs: Array[Float64, r], o: Int32, sgn: Float64, tx: Float64, ty: Float64, tz: Float64): Unit \ Read[r] + Write[r] =
        Array.put(Array.get(o + 10, bs) + sgn * (Array.get(o + 14, bs) * tx + Array.get(o + 15, bs) * ty + Array.get(o + 16, bs) * tz), o + 10, bs);
        Array.put(Array.get(o + 11, bs) + sgn * (Array.get(o + 15, bs) * tx + Array.get(o + 17, bs) * ty + Array.get(o + 18, bs) * tz), o + 11, bs);
        Array.put(Array.get(o + 12, bs) + sgn * (Array.get(o + 16, bs) * tx + Array.get(o + 18, bs) * ty + Array.get(o + 19, bs) * tz), o + 12, bs)
}
