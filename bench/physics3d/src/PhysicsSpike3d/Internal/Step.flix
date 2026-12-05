// PhysicsSpike3d.Internal.Step — 1 刻みの中身。体の欄を 1 本の Float64 の配列へ詰め、region の中で書き換えて回し、最後に Vector へ戻す。
// 順: 詰める → 体ごとの AABB → x の左端で並べて掃く（sweep and prune）→ 箱どうしの接触 → 解く → 眠り。
// 決まり: 回る順は id の順（体は id の昇順）・並べ替えは long の並べ替えだけ・三角関数を使わない。ゲームからは呼ばない。
pub mod PhysicsSpike3d.Internal.Step {
    use PhysicsSpike3d.Internal.Data.Data
    use PhysicsSpike3d.Internal.Solver.Solve
    use fge::PortableMath
    import java.util.Arrays

    def bStride(): Int32 = PhysicsSpike3d.Internal.Data.bStride()
    def stateStride(): Int32 = PhysicsSpike3d.Internal.Data.stateStride()
    def margin(): Float64 = PhysicsSpike3d.Internal.Narrowphase.margin()
    def sleepAfter(): Float64 = 0.5

    pub def step(d: Data): Data =
        if (d#asleepAll) { steps = d#steps + 1i64 | d } else movingStep(d)

    def movingStep(d: Data): Data = region rc {
        let n = Vector.length(d#ids);
        let bs = Array.repeat(rc, n * bStride(), 0.0);
        let dyn = Array.repeat(rc, n, false);
        let he = Array.repeat(rc, n * 3, 0.0);
        packAll(d, bs, dyn, he, 0, n);
        let rot = Array.repeat(rc, n * 9, 0.0);
        let box = Array.repeat(rc, n * 6, 0.0);
        fillRotAndBox(bs, he, rot, box, 0, n);
        let keys = Array.repeat(rc, n, 0i64);
        let order = Array.repeat(rc, n, 0);
        sortByLeft(box, keys, order, n);
        let out = newFound(rc);
        let sc = PhysicsSpike3d.Internal.Narrowphase.newScratch(rc);
        sweepEach((dyn, rot, he, bs, d#ids, out, sc), order, keys, box, 0, n);
        let (ptF, ptI, ptK, mKeys, mSpans) = out;
        let pts = (MutList.toVector(ptF), MutList.toVector(ptI), MutList.toVector(ptK));
        let pab = Array.repeat(rc, MutList.size(ptK) * 2, 0);
        let sv: Solve[_] = { bs = bs, dyn = dyn, pab = pab, n = n };
        let s = d#settings;
        let impulses = PhysicsSpike3d.Internal.Solver.solveStep(rc, sv, pts, d#warm,
            { dt = d#stepSeconds, gy = s#gravityY, substeps = Int32.max(1, s#solverSubsteps), friction = s#friction, restitution = s#restitution });
        let warm = PhysicsSpike3d.Internal.Solver.warmOf(rc, pts, (MutList.toVector(mKeys), MutList.toVector(mSpans)), impulses);
        updateTimers(bs, dyn, d#stepSeconds, s#sleepLinearThreshold, s#sleepAngularThreshold, 0, n);
        let allQuiet = allSleepy(bs, dyn, 0, n, false);
        let next = Array.repeat(rc, n * stateStride(), 0.0);
        let prev = Array.repeat(rc, n * 7, 0.0);
        unpackAll(bs, next, prev, 0, n);
        { state = Array.toVector(next), prev = Array.toVector(prev), asleepAll = allQuiet, warm = warm, steps = d#steps + 1i64 | d }
    }

    // ---- 詰める・戻す ----

    def packAll(d: Data, bs: Array[Float64, r], dyn: Array[Bool, r], he: Array[Float64, r], i: Int32, n: Int32): Unit \ r =
        if (i >= n) ()
        else {
            let o = i * bStride();
            let so = i * stateStride();
            copyState(d#state, so, bs, o, 0);
            Array.put(Vector.get(so + 13, d#state), o + 31, bs);
            Array.put(Array.get(o, bs), o + 24, bs); Array.put(Array.get(o + 1, bs), o + 25, bs); Array.put(Array.get(o + 2, bs), o + 26, bs);
            Array.put(Array.get(o + 3, bs), o + 27, bs); Array.put(Array.get(o + 4, bs), o + 28, bs);
            Array.put(Array.get(o + 5, bs), o + 29, bs); Array.put(Array.get(o + 6, bs), o + 30, bs);
            let hx = Vector.get(i * 3, d#halfs);
            let hy = Vector.get(i * 3 + 1, d#halfs);
            let hz = Vector.get(i * 3 + 2, d#halfs);
            Array.put(hx, i * 3, he); Array.put(hy, i * 3 + 1, he); Array.put(hz, i * 3 + 2, he);
            let isDyn = Vector.get(i, d#isDynamic);
            Array.put(isDyn, i, dyn);
            if (isDyn) {
                let m = 8.0 * hx * hy * hz;
                Array.put(1.0 / m, o + 13, bs);
                Array.put(3.0 / (m * (hy * hy + hz * hz)), o + 20, bs);
                Array.put(3.0 / (m * (hx * hx + hz * hz)), o + 21, bs);
                Array.put(3.0 / (m * (hx * hx + hy * hy)), o + 22, bs);
                PhysicsSpike3d.Internal.Solver.refreshInertia(bs, o)
            } else ();
            packAll(d, bs, dyn, he, i + 1, n)
        }

    def copyState(src: Vector[Float64], so: Int32, bs: Array[Float64, r], o: Int32, k: Int32): Unit \ r =
        if (k >= 13) ()
        else {
            Array.put(Vector.get(so + k, src), o + k, bs);
            copyState(src, so, bs, o, k + 1)
        }

    def unpackAll(bs: Array[Float64, r], next: Array[Float64, r], prev: Array[Float64, r], i: Int32, n: Int32): Unit \ r =
        if (i >= n) ()
        else {
            let o = i * bStride();
            let so = i * stateStride();
            let po = i * 7;
            copyOut(bs, o, 0, next, so, 13);
            Array.put(Array.get(o + 31, bs), so + 13, next);
            copyOut(bs, o + 24, 0, prev, po, 7);
            unpackAll(bs, next, prev, i + 1, n)
        }

    def copyOut(src: Array[Float64, r], so: Int32, k: Int32, dst: Array[Float64, r], d: Int32, n: Int32): Unit \ r =
        if (k >= n) ()
        else {
            Array.put(Array.get(so + k, src), d + k, dst);
            copyOut(src, so, k + 1, dst, d, n)
        }

    // ---- 眠り ----

    def updateTimers(bs: Array[Float64, r], dyn: Array[Bool, r], dt: Float64, lin: Float64, ang: Float64, i: Int32, n: Int32): Unit \ r =
        if (i >= n) ()
        else {
            if (Array.get(i, dyn)) {
                let o = i * bStride();
                let v2 = Array.get(o + 7, bs) * Array.get(o + 7, bs) + Array.get(o + 8, bs) * Array.get(o + 8, bs) + Array.get(o + 9, bs) * Array.get(o + 9, bs);
                let w2 = Array.get(o + 10, bs) * Array.get(o + 10, bs) + Array.get(o + 11, bs) * Array.get(o + 11, bs) + Array.get(o + 12, bs) * Array.get(o + 12, bs);
                Array.put(if (v2 < lin * lin and w2 < ang * ang) Array.get(o + 31, bs) + dt else 0.0, o + 31, bs)
            } else ();
            updateTimers(bs, dyn, dt, lin, ang, i + 1, n)
        }

    /// 動く体が 1 つ以上あり、全部が sleepAfter 以上静かか。
    def allSleepy(bs: Array[Float64, r], dyn: Array[Bool, r], i: Int32, n: Int32, any: Bool): Bool \ r =
        if (i >= n) any
        else if (Array.get(i, dyn)) {
            if (Array.get(i * bStride() + 31, bs) >= sleepAfter()) allSleepy(bs, dyn, i + 1, n, true) else false
        } else allSleepy(bs, dyn, i + 1, n, any)

    // ---- AABB と並べ替え ----

    /// 向きの軸（stride 9）と、AABB（minx maxx miny maxy minz maxz）を作る。
    def fillRotAndBox(bs: Array[Float64, r], he: Array[Float64, r], rot: Array[Float64, r], box: Array[Float64, r], i: Int32, n: Int32): Unit \ r =
        if (i >= n) ()
        else {
            let o = i * bStride();
            let x = Array.get(o + 3, bs);
            let y = Array.get(o + 4, bs);
            let z = Array.get(o + 5, bs);
            let w = Array.get(o + 6, bs);
            let r9 = i * 9;
            let ax0 = 1.0 - 2.0 * (y * y + z * z);
            let ax1 = 2.0 * (x * y + w * z);
            let ax2 = 2.0 * (x * z - w * y);
            let ay0 = 2.0 * (x * y - w * z);
            let ay1 = 1.0 - 2.0 * (x * x + z * z);
            let ay2 = 2.0 * (y * z + w * x);
            let az0 = 2.0 * (x * z + w * y);
            let az1 = 2.0 * (y * z - w * x);
            let az2 = 1.0 - 2.0 * (x * x + y * y);
            Array.put(ax0, r9, rot); Array.put(ax1, r9 + 1, rot); Array.put(ax2, r9 + 2, rot);
            Array.put(ay0, r9 + 3, rot); Array.put(ay1, r9 + 4, rot); Array.put(ay2, r9 + 5, rot);
            Array.put(az0, r9 + 6, rot); Array.put(az1, r9 + 7, rot); Array.put(az2, r9 + 8, rot);
            let ex = Array.get(i * 3, he);
            let ey = Array.get(i * 3 + 1, he);
            let ez = Array.get(i * 3 + 2, he);
            let hx = Float64.abs(ax0) * ex + Float64.abs(ay0) * ey + Float64.abs(az0) * ez;
            let hy = Float64.abs(ax1) * ex + Float64.abs(ay1) * ey + Float64.abs(az1) * ez;
            let hz = Float64.abs(ax2) * ex + Float64.abs(ay2) * ey + Float64.abs(az2) * ez;
            let px = Array.get(o, bs);
            let py = Array.get(o + 1, bs);
            let pz = Array.get(o + 2, bs);
            let b6 = i * 6;
            Array.put(px - hx, b6, box); Array.put(px + hx, b6 + 1, box);
            Array.put(py - hy, b6 + 2, box); Array.put(py + hy, b6 + 3, box);
            Array.put(pz - hz, b6 + 4, box); Array.put(pz + hz, b6 + 5, box);
            fillRotAndBox(bs, he, rot, box, i + 1, n)
        }

    def leftScale(): Float64 = 8192.0

    /// 左端の刻み（下へ丸めた整数・32 bit に収まる範囲で抑える）。
    // WhyNot: 抑える幅を 32 bit より広くしない — (刻み << 32) が Int64 を超えて並びが壊れ、当たる組を取りこぼす。
    def leftStep(x: Float64): Int64 =
        let limit = 2147483647.0 / leftScale();
        Float64.tryToInt64(Float64.floor(Float64.max(-limit, Float64.min(limit, x)) * leftScale())) |> Option.getWithDefault(0i64)

    /// AABB の左端の刻みで並べた番号（同じ刻みは番号 = id の順）を order へ。
    // WhyNot: 比べる関数を渡す並べ替えにしない — 毎刻み List と閉包を作る代金が大きい。前の刻みの並びも持ち越さない。
    def sortByLeft(box: Array[Float64, r], keys: Array[Int64, r], order: Array[Int32, r], n: Int32): Unit \ r =
        fillLeftKeys(box, keys, 0, n);
        unchecked_cast(Arrays.sort(keys) as _ \ r);
        fillOrder(keys, order, 0, n)

    def fillLeftKeys(box: Array[Float64, r], keys: Array[Int64, r], i: Int32, n: Int32): Unit \ r =
        if (i >= n) ()
        else {
            Array.put(Int64.bitwiseOr(Int64.leftShift(leftStep(Array.get(i * 6, box)), 32), Int32.toInt64(i)), i, keys);
            fillLeftKeys(box, keys, i + 1, n)
        }

    def fillOrder(keys: Array[Int64, r], order: Array[Int32, r], k: Int32, n: Int32): Unit \ r =
        if (k >= n) ()
        else {
            Array.put(Int64.tryToInt32(Int64.bitwiseAnd(Array.get(k, keys), 4294967295i64)) |> Option.getWithDefault(0), k, order);
            fillOrder(keys, order, k + 1, n)
        }

    // ---- 掃く ----

    type alias Found[r: Region] = (MutList[Float64, r], MutList[Int32, r], MutList[Int64, r], MutList[Int64, r], MutList[Int32, r])

    def newFound(rc: Region[r]): Found[r] \ r =
        (MutList.empty(rc), MutList.empty(rc), MutList.empty(rc), MutList.empty(rc), MutList.empty(rc))

    type alias Sweep[r: Region] = (Array[Bool, r], Array[Float64, r], Array[Float64, r], Array[Float64, r], Vector[Int32], Found[r],
                                   PhysicsSpike3d.Internal.Narrowphase.Scratch[r])

    def sweepEach(st: Sweep[r], order: Array[Int32, r], keys: Array[Int64, r], box: Array[Float64, r], k: Int32, n: Int32): Unit \ r =
        if (k >= n) ()
        else {
            let i = Array.get(k, order);
            let right = leftStep(Array.get(i * 6 + 1, box) + margin());
            sweepFrom(st, order, keys, box, i, right, k + 1, n);
            sweepEach(st, order, keys, box, k + 1, n)
        }

    def sweepFrom(st: Sweep[r], order: Array[Int32, r], keys: Array[Int64, r], box: Array[Float64, r], i: Int32, right: Int64, k: Int32, n: Int32): Unit \ r =
        if (k >= n) ()
        // 並びは左端の刻みの順なので、刻みが right を超えた後の体は本当の左端も i の右端 + 余白を超える。
        else if (Int64.rightShift(Array.get(k, keys), 32) > right) ()
        else {
            let j = Array.get(k, order);
            let a = Int32.min(i, j);
            let b = Int32.max(i, j);
            if (overlapsYZ(box, a * 6, b * 6)) pairOf(st, a, b) else ();
            sweepFrom(st, order, keys, box, i, right, k + 1, n)
        }

    def overlapsYZ(box: Array[Float64, r], a: Int32, b: Int32): Bool \ r =
        not (Array.get(a + 2, box) > Array.get(b + 3, box) + margin() or Array.get(b + 2, box) > Array.get(a + 3, box) + margin()
             or Array.get(a + 4, box) > Array.get(b + 5, box) + margin() or Array.get(b + 4, box) > Array.get(a + 5, box) + margin()
             or Array.get(a, box) > Array.get(b + 1, box) + margin() or Array.get(b, box) > Array.get(a + 1, box) + margin())

    /// 組 1 つ（a < b の番号）。動かない体どうしは組を作らない。
    def pairOf(st: Sweep[r], a: Int32, b: Int32): Unit \ r =
        let (dyn, rot, he, bs, ids, found, sc) = st;
        if (not Array.get(a, dyn) and not Array.get(b, dyn)) ()
        else {
            PhysicsSpike3d.Internal.Narrowphase.collideBoxes(sc, rot, he, bs, bStride(), a, b);
            let count = PhysicsSpike3d.Internal.Narrowphase.countOf(sc);
            if (count == 0) ()
            else {
                let (_, _, ptK, mKeys, mSpans) = found;
                let key = PhysicsSpike3d.Internal.Data.pairKey(Vector.get(a, ids), Vector.get(b, ids));
                MutList.push(key, mKeys);
                MutList.push(MutList.size(ptK), mSpans);
                MutList.push(count, mSpans);
                pushPoints(found, sc, a, b, key, 0, count)
            }
        }

    def pushPoints(found: Found[r], sc: PhysicsSpike3d.Internal.Narrowphase.Scratch[r], a: Int32, b: Int32, key: Int64, k: Int32, count: Int32): Unit \ r =
        if (k >= count) ()
        else {
            let (ptF, ptI, ptK, _, _) = found;
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.normalOf(sc, 0), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.normalOf(sc, 1), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.normalOf(sc, 2), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.contactOf(sc, k, 0), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.contactOf(sc, k, 1), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.contactOf(sc, k, 2), ptF);
            MutList.push(PhysicsSpike3d.Internal.Narrowphase.contactOf(sc, k, 3), ptF);
            MutList.push(a, ptI); MutList.push(b, ptI); MutList.push(PhysicsSpike3d.Internal.Narrowphase.featureOf(sc, k), ptI);
            MutList.push(key, ptK);
            pushPoints(found, sc, a, b, key, k + 1, count)
        }
}
