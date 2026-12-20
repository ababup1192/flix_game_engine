// PhysicsWorld3d.Internal.Step — 1 刻みの中身。起きている体と動かない体だけを 1 本の Float64 の配列へ詰め、region の中で書き換えて回し、最後に Vector へ戻す。
// 順: 詰める → 体ごとの AABB → 眠った体に触れたら島ごと起こして最初から → x の左端で並べて掃く（sweep and prune）→ 箱どうしの接触 → 解く → 島ごとの眠り。
// 決まり: 回る順は id の順（体は id の昇順）・並べ替えは long の並べ替えだけ・三角関数を使わない。ゲームからは呼ばない。
pub mod PhysicsWorld3d.Internal.Step {
    use PhysicsWorld3d.Internal.Data.Data
    use PhysicsWorld3d.Internal.Solver.Solve
    import java.util.Arrays

    def bStride(): Int32 = PhysicsWorld3d.Internal.Data.bStride()
    def stateStride(): Int32 = PhysicsWorld3d.Internal.Data.stateStride()
    def margin(): Float64 = PhysicsWorld3d.Internal.Narrowphase.margin()
    def sleepAfter(): Float64 = 0.5

    /// 1 刻み進める。返すのは (World の中身, 中で NaN・無限大になった体の id)。
    pub def step(d: Data): (Data, List[Int32]) =
        if (d#awake == 0) ({ steps = d#steps + 1i64 | d }, Nil) else movingStep(d)

    def movingStep(d: Data): (Data, List[Int32]) = region rc {
        let act0 = activeIndices(rc, d);
        let n0 = Array.length(act0);
        let bs0 = Array.repeat(rc, n0 * bStride(), 0.0);
        let dyn0 = Array.repeat(rc, n0, false);
        let he0 = Array.repeat(rc, n0 * 3, 0.0);
        let lid0 = Array.repeat(rc, n0, 0);
        let sph0 = Array.repeat(rc, n0, false);
        let proxy0 = Array.repeat(rc, n0, false);
        packAll(d, act0, proxy0, bs0, dyn0, he0, lid0, sph0, 0, n0);
        let rot0 = Array.repeat(rc, n0 * 9, 0.0);
        let box0 = Array.repeat(rc, n0 * 6, 0.0);
        fillRotAndBox(bs0, he0, sph0, rot0, box0, 0, n0);
        let s = d#settings;
        let wLin = s#sleepLinearThreshold * 1.5;
        let wAng = s#sleepAngularThreshold * 1.5;
        let (toWake, toProxy0) = classifySleepers(d, act0, bs0, dyn0, box0, wLin * wLin, wAng * wAng, 0, n0, Set#{}, Set#{});
        let hasWake = not Set.isEmpty(toWake);
        if (not hasWake and Set.isEmpty(toProxy0))
            solveActive(rc, d, (act0, bs0, dyn0, he0, lid0, rot0, box0, sph0, proxy0), n0, false)
        else {
            let d1 = if (hasWake) wakeBodiesNoCache(rc, d, toWake) else d;
            let toProxy1 = if (hasWake) addWakeNeighborProxies(d#cache, toWake, toProxy0) else toProxy0;
            let toProxy = if (hasWake) Set.difference(toProxy1, toWake) else toProxy1;
            let extraVec = Set.toList(if (hasWake) Set.union(toWake, toProxy) else toProxy) |> List.toVector;
            let ne = Vector.length(extraVec);
            let n = n0 + ne;
            let act = Array.repeat(rc, n, 0);
            let proxy = Array.repeat(rc, n, false);
            let bs = Array.repeat(rc, n * bStride(), 0.0);
            let dyn = Array.repeat(rc, n, false);
            let he = Array.repeat(rc, n * 3, 0.0);
            let lid = Array.repeat(rc, n, 0);
            let sph = Array.repeat(rc, n, false);
            let rot = Array.repeat(rc, n * 9, 0.0);
            let box = Array.repeat(rc, n * 6, 0.0);
            mergePacked(d1, (act0, bs0, dyn0, he0, lid0, rot0, box0, sph0), n0, extraVec, ne, toProxy,
                        (act, bs, dyn, he, lid, rot, box, sph, proxy), 0, 0, 0);
            solveActive(rc, d1, (act, bs, dyn, he, lid, rot, box, sph, proxy), n, hasWake)
        }
    }

    /// 起こした体の AABB（d#cache 内の既存の値）に触れる他の眠った体を静的 proxy に加える。
    def addWakeNeighborProxies(cache: PhysicsWorld3d.Internal.Data.Cache, toWake: Set[Int32], acc: Set[Int32]): Set[Int32] =
        let (sorted, sbox, width) = cache;
        addWakeNeighborLoop(sorted, sbox, width, toWake, 0, Vector.length(sorted), acc)

    def addWakeNeighborLoop(sorted: Vector[Int32], sbox: Vector[Float64], width: Float64, toWake: Set[Int32],
                            k: Int32, n: Int32, acc: Set[Int32]): Set[Int32] =
        if (k >= n) acc
        else if (Set.memberOf(Vector.get(k, sorted), toWake)) {
            let minX = Vector.get(k * 6, sbox);
            let lo = firstFrom(sbox, minX - width - margin() - 0.001, 0, n);
            let next = scanSleepersBox(sorted, sbox, minX, Vector.get(k * 6 + 1, sbox), Vector.get(k * 6 + 2, sbox),
                                       Vector.get(k * 6 + 3, sbox), Vector.get(k * 6 + 4, sbox), Vector.get(k * 6 + 5, sbox), lo, acc);
            addWakeNeighborLoop(sorted, sbox, width, toWake, k + 1, n, next)
        } else addWakeNeighborLoop(sorted, sbox, width, toWake, k + 1, n, acc)

    /// すでに詰めた act0 を再利用しつつ、追加分（起こした体＋静的 proxy）だけ packOne + fillRotAndBoxOne して id 順に並べる。
    def mergePacked(d: Data, src: (Array[Int32, r], Array[Float64, r], Array[Bool, r], Array[Float64, r], Array[Int32, r], Array[Float64, r], Array[Float64, r], Array[Bool, r]),
                    n0: Int32, extra: Vector[Int32], ne: Int32, proxySet: Set[Int32],
                    dst: (Array[Int32, r], Array[Float64, r], Array[Bool, r], Array[Float64, r], Array[Int32, r], Array[Float64, r], Array[Float64, r], Array[Bool, r], Array[Bool, r]),
                    i: Int32, j: Int32, k: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n0 and j >= ne) ()
        else {
            let (act0, bs0, dyn0, he0, lid0, rot0, box0, sph0) = src;
            let (act, bs, dyn, he, lid, rot, box, sph, proxy) = dst;
            if (j >= ne or (i < n0 and Array.get(i, act0) < Vector.get(j, extra))) {
                Array.put(Array.get(i, act0), k, act);
                Array.put(false, k, proxy);
                copyOut(bs0, i * bStride(), 0, bs, k * bStride(), bStride());
                Array.put(Array.get(i, dyn0), k, dyn);
                copyOut(he0, i * 3, 0, he, k * 3, 3);
                Array.put(Array.get(i, lid0), k, lid);
                Array.put(Array.get(i, sph0), k, sph);
                copyOut(rot0, i * 9, 0, rot, k * 9, 9);
                copyOut(box0, i * 6, 0, box, k * 6, 6);
                mergePacked(d, src, n0, extra, ne, proxySet, dst, i + 1, j, k + 1)
            } else {
                let g = Vector.get(j, extra);
                let isProxy = Set.memberOf(g, proxySet);
                Array.put(g, k, act);
                Array.put(isProxy, k, proxy);
                packOne(d, g, isProxy, bs, dyn, he, lid, sph, k);
                fillRotAndBoxOne(bs, he, sph, rot, box, k);
                mergePacked(d, src, n0, extra, ne, proxySet, dst, i, j + 1, k + 1)
            }
        }

    def solveActive(rc: Region[r], d: Data, a: (Array[Int32, r], Array[Float64, r], Array[Bool, r], Array[Float64, r], Array[Int32, r], Array[Float64, r], Array[Float64, r], Array[Bool, r], Array[Bool, r]),
                    n: Int32, needCache: Bool): (Data, List[Int32]) \ Read[r] + Write[r] =
        let (act, bs, dyn, he, lid, rot, box, sph, proxy) = a;
        let adj = MutList.empty(rc);
        let out = newFound(rc);
        let sc = PhysicsWorld3d.Internal.Narrowphase.newScratch(rc);
        let st = (dyn, rot, he, bs, lid, out, sc, adj, sph);
        let keys = Array.repeat(rc, n, 0i64);
        if (d#awake == 1) {
            let i = firstDynamic(dyn, 0);
            let count = candidates(box, keys, i, 0, n, 0);
            if (count > 1) unchecked_cast(Arrays.sort(keys, 0, count) as _ \ Read[r] + Write[r]) else ();
            collideOne(st, keys, i, 0, count)
        } else {
            let order = Array.repeat(rc, n, 0);
            sortByLeft(box, keys, order, n);
            sweepEach(st, order, keys, box, 0, n)
        };
        let (ptF, ptI, ptK, mKeys, mSpans) = out;
        let ptKv = MutList.toVector(ptK);
        let pts = (MutList.toVector(ptF), MutList.toVector(ptI), ptKv);
        let ptCount = Vector.length(ptKv);
        let pab = Array.repeat(rc, (ptCount + Vector.length(d#joints)) * 2, 0);
        if (not Vector.isEmpty(d#joints)) bindJointsOrBug(Array.toVector(lid), d#joints, pab, 0, ptCount) else ();
        let loads = Array.repeat(rc, 2 * Vector.length(d#joints), 0.0);
        let sv: Solve[_] = { chain = PhysicsWorld3d.Internal.Solver.chainOrder(rc, d#joints, pab, ptCount, n), loads = loads, props = d#properties, active = act, joints = d#joints, bs = bs, dyn = dyn, pab = pab, n = n };
        let s = d#settings;
        let impulses = PhysicsWorld3d.Internal.Solver.solveStep(rc, sv, pts, d#warm,
            { dt = d#stepSeconds, gx = s#gravity#x, gy = s#gravity#y, gz = s#gravity#z, substeps = Int32.max(1, s#solverSubsteps), friction = s#friction, restitution = s#restitution });
        let warm = PhysicsWorld3d.Internal.Solver.warmOf(rc, pts, (MutList.toVector(mKeys), MutList.toVector(mSpans)), impulses);
        updateTimers(bs, dyn, d#stepSeconds, s#sleepLinearThreshold, s#sleepAngularThreshold, 0, n);
        keepJointBodiesAwake(bs, pab, ptCount * 2);
        let sleepNow = Array.repeat(rc, n, false);
        initCanSleep(bs, dyn, sleepNow, 0, n);
        let adjVec = MutList.toVector(adj);
        blockMovingNeighbors(bs, adjVec, sleepNow, 0, Vector.length(adjVec));
        let slept = countSleepers(sleepNow, 0, n, 0);
        zeroSleepers(bs, sleepNow, 0, n);
        let next = Vector.toArray(rc, d#state);
        let prev = Vector.toArray(rc, d#prev);
        unpackAll(bs, act, proxy, next, prev, 0, n);
        let broken = brokenFrom(bs, dyn, lid, 0, n, Nil);
        let measured = if (Vector.isEmpty(d#joints)) d#joints else
            Vector.range(0, Vector.length(d#joints)) |> Vector.map(i ->
                { reaction = Some({meanForce = Array.get(2 * i, loads) / d#stepSeconds, peak = Array.get(2 * i + 1, loads)}) | Vector.get(i, d#joints) });
        let base = { joints = measured, state = Array.toVector(next), prev = Array.toVector(prev), warm = warm, steps = d#steps + 1i64, points = ptCount | d };
        let finalData =
            if (slept > 0) putToSleep(rc, base, act, sleepNow, n, slept)
            else if (needCache) { cache = buildCache(rc, base) | base }
            else base;
        (finalData, broken)

    /// 位置・速さ・向きのどれかが NaN・無限大になった動く体の id（id の順）。
    // WhyNot: 13 個の和が有限かで見る — 1 個ずつ比べると体の数 × 13 回の分岐が毎刻み乗る。
    def brokenFrom(bs: Array[Float64, r], dyn: Array[Bool, r], lid: Array[Int32, r], i: Int32, n: Int32, acc: List[Int32]): List[Int32] \ Read[r] + Write[r] =
        if (i >= n) List.reverse(acc)
        else if (Array.get(i, dyn) and not Physics.Internal.Keys.isFinite(sumOf(bs, i * bStride(), 0, 0.0))) brokenFrom(bs, dyn, lid, i + 1, n, Array.get(i, lid) :: acc)
        else brokenFrom(bs, dyn, lid, i + 1, n, acc)

    def sumOf(bs: Array[Float64, r], o: Int32, k: Int32, acc: Float64): Float64 \ Read[r] + Write[r] =
        if (k >= 13) acc else sumOf(bs, o, k + 1, acc + Array.get(o + k, bs))

    /// 眠っていない体（動く体の起きている物と、動かない体）の番号を id の順に。
    def activeIndices(rc: Region[r], d: Data): Array[Int32, r] \ Read[r] + Write[r] =
        let n = Vector.length(d#ids);
        let count = countActive(d#asleep, 0, n, 0);
        let out = Array.repeat(rc, count, 0);
        fillActive(d#asleep, out, 0, n, 0);
        out

    def countActive(asleep: Vector[Bool], i: Int32, n: Int32, acc: Int32): Int32 =
        if (i >= n) acc else countActive(asleep, i + 1, n, if (Vector.get(i, asleep)) acc else acc + 1)

    def fillActive(asleep: Vector[Bool], out: Array[Int32, r], i: Int32, n: Int32, at: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else if (Vector.get(i, asleep)) fillActive(asleep, out, i + 1, n, at)
        else {
            Array.put(i, at, out);
            fillActive(asleep, out, i + 1, n, at + 1)
        }

    // ---- 詰める・戻す ----

    def packAll(d: Data, act: Array[Int32, r], proxy: Array[Bool, r], bs: Array[Float64, r], dyn: Array[Bool, r], he: Array[Float64, r], lid: Array[Int32, r],
                sph: Array[Bool, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            packOne(d, Array.get(i, act), Array.get(i, proxy), bs, dyn, he, lid, sph, i);
            packAll(d, act, proxy, bs, dyn, he, lid, sph, i + 1, n)
        }

    def packOne(d: Data, g: Int32, isProxy: Bool, bs: Array[Float64, r], dyn: Array[Bool, r], he: Array[Float64, r], lid: Array[Int32, r],
                sph: Array[Bool, r], i: Int32): Unit \ Read[r] + Write[r] =
        let o = i * bStride();
        let so = g * stateStride();
        copyState(d#state, so, bs, o, 0);
        Array.put(Vector.get(so + 13, d#state), o + 31, bs);
        Array.put(1.0, o + 35, bs);
        Array.put(Array.get(o, bs), o + 24, bs); Array.put(Array.get(o + 1, bs), o + 25, bs); Array.put(Array.get(o + 2, bs), o + 26, bs);
        Array.put(Array.get(o + 3, bs), o + 27, bs); Array.put(Array.get(o + 4, bs), o + 28, bs);
        Array.put(Array.get(o + 5, bs), o + 29, bs); Array.put(Array.get(o + 6, bs), o + 30, bs);
        let hx = Vector.get(g * 3, d#halfs);
        let hy = Vector.get(g * 3 + 1, d#halfs);
        let hz = Vector.get(g * 3 + 2, d#halfs);
        Array.put(hx, i * 3, he); Array.put(hy, i * 3 + 1, he); Array.put(hz, i * 3 + 2, he);
        Array.put(Vector.get(g, d#ids), i, lid);
        let isDyn = (not isProxy) and Vector.get(g, d#isDynamic);
        let isSph = Vector.get(g, d#isSphere);
        Array.put(isDyn, i, dyn);
        Array.put(isSph, i, sph);
        if (isDyn) loadMass(d, g, bs, o) else ()

    pub def loadMass(d: Data, g: Int32, bs: Array[Float64, r], o: Int32): Unit \ Read[r] + Write[r] =
            let isSph = Vector.get(g, d#isSphere);
            let hx = Vector.get(g * 3, d#halfs);
            let hy = Vector.get(g * 3 + 1, d#halfs);
            let hz = Vector.get(g * 3 + 2, d#halfs);
            let kg = Vector.get(g, d#massOverrides);
            let m = if (kg > 0.0) kg else PhysicsWorld3d.Internal.Shape.massOfParts(isSph, hx, hy, hz);
            Array.put(1.0 / m, o + 13, bs);
            Array.put(PhysicsWorld3d.Internal.Shape.inverseInertiaForMass(m, isSph, 0, (hx, hy, hz)), o + 20, bs);
            Array.put(PhysicsWorld3d.Internal.Shape.inverseInertiaForMass(m, isSph, 1, (hx, hy, hz)), o + 21, bs);
            Array.put(PhysicsWorld3d.Internal.Shape.inverseInertiaForMass(m, isSph, 2, (hx, hy, hz)), o + 22, bs);
            PhysicsWorld3d.Internal.Solver.refreshInertia(bs, o)

    def copyState(src: Vector[Float64], so: Int32, bs: Array[Float64, r], o: Int32, k: Int32): Unit \ Read[r] + Write[r] =
        if (k >= 13) ()
        else {
            Array.put(Vector.get(so + k, src), o + k, bs);
            copyState(src, so, bs, o, k + 1)
        }

    /// 起きている体の行だけを、全体の配列の自分の番号の所へ書き戻す（眠った proxy は触らない）。
    def unpackAll(bs: Array[Float64, r], act: Array[Int32, r], proxy: Array[Bool, r], next: Array[Float64, r], prev: Array[Float64, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            if (not Array.get(i, proxy)) {
                let g = Array.get(i, act);
                let o = i * bStride();
                copyOut(bs, o, 0, next, g * stateStride(), 13);
                Array.put(Array.get(o + 31, bs), g * stateStride() + 13, next);
                copyOut(bs, o + 24, 0, prev, g * 7, 7)
            } else ();
            unpackAll(bs, act, proxy, next, prev, i + 1, n)
        }

    def copyOut(src: Array[Float64, r], so: Int32, k: Int32, dst: Array[Float64, r], d: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (k >= n) ()
        else {
            Array.put(Array.get(so + k, src), d + k, dst);
            copyOut(src, so, k + 1, dst, d, n)
        }

    // ---- 2 段階ローカル眠り（眠った体は静的扱い・速い接触だけ個別に起こす） ----

    def updateTimers(bs: Array[Float64, r], dyn: Array[Bool, r], dt: Float64, lin: Float64, ang: Float64, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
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

    /// sleepAfter に届いた動く体を眠り候補にする。
    def initCanSleep(bs: Array[Float64, r], dyn: Array[Bool, r], sleepNow: Array[Bool, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            if (Array.get(i, dyn) and Array.get(i * bStride() + 31, bs) >= sleepAfter()) Array.put(true, i, sleepNow) else ();
            initCanSleep(bs, dyn, sleepNow, i + 1, n)
        }

    /// 動いている隣（静かな時間が 0）に触れている体は眠らせない（1 ホップ緩衝で浮きを防ぐ）。
    def blockMovingNeighbors(bs: Array[Float64, r], adj: Vector[Int32], sleepNow: Array[Bool, r], k: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (k >= n) ()
        else {
            let a = Vector.get(k, adj);
            let b = Vector.get(k + 1, adj);
            if (Array.get(a * bStride() + 31, bs) == 0.0) Array.put(false, b, sleepNow) else ();
            if (Array.get(b * bStride() + 31, bs) == 0.0) Array.put(false, a, sleepNow) else ();
            blockMovingNeighbors(bs, adj, sleepNow, k + 2, n)
        }

    def countSleepers(sleepNow: Array[Bool, r], i: Int32, n: Int32, acc: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) acc
        else countSleepers(sleepNow, i + 1, n, if (Array.get(i, sleepNow)) acc + 1 else acc)

    def zeroSleepers(bs: Array[Float64, r], sleepNow: Array[Bool, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            if (Array.get(i, sleepNow)) {
                let o = i * bStride();
                Array.put(0.0, o + 7, bs); Array.put(0.0, o + 8, bs); Array.put(0.0, o + 9, bs);
                Array.put(0.0, o + 10, bs); Array.put(0.0, o + 11, bs); Array.put(0.0, o + 12, bs)
            } else ();
            zeroSleepers(bs, sleepNow, i + 1, n)
        }

    /// 眠る体を Data へ反映する（眠りの欄・島の番号・起きている数・眠った体の控え）。
    def putToSleep(rc: Region[r], d: Data, act: Array[Int32, r], sleepNow: Array[Bool, r], n: Int32, slept: Int32): Data \ Read[r] + Write[r] =
        let asleep = Vector.toArray(rc, d#asleep);
        let group = Vector.toArray(rc, d#group);
        markAsleep(act, sleepNow, asleep, group, 0, n);
        let d1 = { asleep = Array.toVector(asleep), group = Array.toVector(group), awake = d#awake - slept | d };
        { cache = buildCache(rc, d1) | d1 }

    def markAsleep(act: Array[Int32, r], sleepNow: Array[Bool, r], asleep: Array[Bool, r], group: Array[Int32, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            if (Array.get(i, sleepNow)) {
                let g = Array.get(i, act);
                Array.put(true, g, asleep);
                Array.put(g, g, group)
            } else ();
            markAsleep(act, sleepNow, asleep, group, i + 1, n)
        }

    /// 眠った体の AABB を左端の刻みで並べた控え。眠った体の集合が変わった刻みにだけ作り直す。
    def buildCache(rc: Region[r], d: Data): PhysicsWorld3d.Internal.Data.Cache \ Read[r] + Write[r] =
        let n = Vector.length(d#ids);
        let count = Vector.count(x -> x, d#asleep);
        let idx = Array.repeat(rc, count, 0);
        fillSleeping(d#asleep, idx, 0, n, 0);
        let bs = Array.repeat(rc, count * bStride(), 0.0);
        let he = Array.repeat(rc, count * 3, 0.0);
        let sph = Array.repeat(rc, count, false);
        packSleepers(d, idx, bs, he, sph, 0, count);
        let rot = Array.repeat(rc, count * 9, 0.0);
        let box = Array.repeat(rc, count * 6, 0.0);
        fillRotAndBox(bs, he, sph, rot, box, 0, count);
        let keys = Array.repeat(rc, count, 0i64);
        let order = Array.repeat(rc, count, 0);
        sortByLeft(box, keys, order, count);
        let sorted = Array.repeat(rc, count, 0);
        let sbox = Array.repeat(rc, count * 6, 0.0);
        let width = permute(idx, box, order, sorted, sbox, 0, count, 0.0);
        (Array.toVector(sorted), Array.toVector(sbox), width)

    def fillSleeping(asleep: Vector[Bool], out: Array[Int32, r], i: Int32, n: Int32, at: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else if (Vector.get(i, asleep)) {
            Array.put(i, at, out);
            fillSleeping(asleep, out, i + 1, n, at + 1)
        } else fillSleeping(asleep, out, i + 1, n, at)

    def packSleepers(d: Data, idx: Array[Int32, r], bs: Array[Float64, r], he: Array[Float64, r], sph: Array[Bool, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            let g = Array.get(i, idx);
            copyState(d#state, g * stateStride(), bs, i * bStride(), 0);
            Array.put(Vector.get(g * 3, d#halfs), i * 3, he);
            Array.put(Vector.get(g * 3 + 1, d#halfs), i * 3 + 1, he);
            Array.put(Vector.get(g * 3 + 2, d#halfs), i * 3 + 2, he);
            Array.put(Vector.get(g, d#isSphere), i, sph);
            packSleepers(d, idx, bs, he, sph, i + 1, n)
        }

    /// 並べた順に体の番号と AABB を並べ直し、一番大きい x の幅を返す。
    def permute(idx: Array[Int32, r], box: Array[Float64, r], order: Array[Int32, r], sorted: Array[Int32, r], sbox: Array[Float64, r],
                k: Int32, n: Int32, width: Float64): Float64 \ Read[r] + Write[r] =
        if (k >= n) width
        else {
            let i = Array.get(k, order);
            Array.put(Array.get(i, idx), k, sorted);
            copyOut(box, i * 6, 0, sbox, k * 6, 6);
            permute(idx, box, order, sorted, sbox, k + 1, n, Float64.max(width, Array.get(i * 6 + 1, box) - Array.get(i * 6, box)))
        }

    /// 起きている動く体の AABB が眠った体の AABB に触れたら、速い接触は起こす集合へ、遅い接触は静的 proxy 集合へ分ける。
    def classifySleepers(d: Data, act: Array[Int32, r], bs: Array[Float64, r], dyn: Array[Bool, r], box: Array[Float64, r],
                         wLinSq: Float64, wAngSq: Float64, i: Int32, n: Int32, toWake: Set[Int32], toProxy: Set[Int32]): (Set[Int32], Set[Int32]) \ Read[r] + Write[r] =
        let (sorted, sbox, width) = d#cache;
        if (i >= n or Vector.isEmpty(sorted)) (toWake, toProxy)
        else if (not Array.get(i, dyn)) classifySleepers(d, act, bs, dyn, box, wLinSq, wAngSq, i + 1, n, toWake, toProxy)
        else {
            let o = i * bStride();
            let v2 = Array.get(o + 7, bs) * Array.get(o + 7, bs) + Array.get(o + 8, bs) * Array.get(o + 8, bs) + Array.get(o + 9, bs) * Array.get(o + 9, bs);
            let w2 = Array.get(o + 10, bs) * Array.get(o + 10, bs) + Array.get(o + 11, bs) * Array.get(o + 11, bs) + Array.get(o + 12, bs) * Array.get(o + 12, bs);
            let isFast = v2 > wLinSq or w2 > wAngSq;
            let b6 = i * 6;
            let (minX, maxX, minY, maxY, minZ, maxZ) = if (isFast) {
                let g = Array.get(i, act);
                let dx = Vector.get(g * 7, d#prev) - Array.get(o, bs);
                let dy = Vector.get(g * 7 + 1, d#prev) - Array.get(o + 1, bs);
                let dz = Vector.get(g * 7 + 2, d#prev) - Array.get(o + 2, bs);
                (Float64.min(Array.get(b6, box), Array.get(b6, box) + dx),
                 Float64.max(Array.get(b6 + 1, box), Array.get(b6 + 1, box) + dx),
                 Float64.min(Array.get(b6 + 2, box), Array.get(b6 + 2, box) + dy),
                 Float64.max(Array.get(b6 + 3, box), Array.get(b6 + 3, box) + dy),
                 Float64.min(Array.get(b6 + 4, box), Array.get(b6 + 4, box) + dz),
                 Float64.max(Array.get(b6 + 5, box), Array.get(b6 + 5, box) + dz))
            } else (Array.get(b6, box), Array.get(b6 + 1, box), Array.get(b6 + 2, box), Array.get(b6 + 3, box), Array.get(b6 + 4, box), Array.get(b6 + 5, box));
            let lo = firstFrom(sbox, minX - width - margin() - 0.001, 0, Vector.length(sorted));
            if (isFast) {
                let nextWake = scanSleepersBox(sorted, sbox, minX, maxX, minY, maxY, minZ, maxZ, lo, toWake);
                classifySleepers(d, act, bs, dyn, box, wLinSq, wAngSq, i + 1, n, nextWake, toProxy)
            } else {
                let nextProxy = scanSleepersBox(sorted, sbox, minX, maxX, minY, maxY, minZ, maxZ, lo, toProxy);
                classifySleepers(d, act, bs, dyn, box, wLinSq, wAngSq, i + 1, n, toWake, nextProxy)
            }
        }

    /// 左端が x 以上の最初の位置（並びは左端の刻みの順）。
    def firstFrom(sbox: Vector[Float64], x: Float64, lo: Int32, hi: Int32): Int32 =
        if (lo >= hi) lo
        else {
            let mid = lo + (hi - lo) / 2;
            if (Vector.get(mid * 6, sbox) < x) firstFrom(sbox, x, mid + 1, hi) else firstFrom(sbox, x, lo, mid)
        }

    def scanSleepersBox(sorted: Vector[Int32], sbox: Vector[Float64], minX: Float64, maxX: Float64, minY: Float64, maxY: Float64,
                        minZ: Float64, maxZ: Float64, k: Int32, acc: Set[Int32]): Set[Int32] =
        if (k >= Vector.length(sorted)) acc
        else if (Vector.get(k * 6, sbox) > maxX + margin()) acc
        else {
            let touching = not (Vector.get(k * 6 + 1, sbox) < minX - margin() or Vector.get(k * 6 + 2, sbox) > maxY + margin()
                                or Vector.get(k * 6 + 3, sbox) < minY - margin() or Vector.get(k * 6 + 4, sbox) > maxZ + margin()
                                or Vector.get(k * 6 + 5, sbox) < minZ - margin());
            let next = if (touching) Set.insert(Vector.get(k, sorted), acc) else acc;
            scanSleepersBox(sorted, sbox, minX, maxX, minY, maxY, minZ, maxZ, k + 1, next)
        }

    /// 指定した番号の眠った体を起こす（cache はまだ作り直さない — solveActive の終わりで 1 回だけ作り直す）。
    def wakeBodiesNoCache(rc: Region[r], d: Data, bodies: Set[Int32]): Data \ Read[r] + Write[r] =
        let n = Vector.length(d#ids);
        let asleep = Vector.toArray(rc, d#asleep);
        let group = Vector.toArray(rc, d#group);
        let state = Vector.toArray(rc, d#state);
        let count = wakeEach(bodies, asleep, group, state, 0, n, 0);
        { asleep = Array.toVector(asleep), group = Array.toVector(group), state = Array.toVector(state), awake = d#awake + count | d }

    /// 指定した番号の眠った体を起こす（静かな時間は 0 に戻す・cache も更新する）。
    def wakeBodies(d: Data, bodies: Set[Int32]): Data = region rc {
        let d1 = wakeBodiesNoCache(rc, d, bodies);
        { cache = buildCache(rc, d1) | d1 }
    }

    def wakeEach(bodies: Set[Int32], asleep: Array[Bool, r], group: Array[Int32, r], state: Array[Float64, r], i: Int32, n: Int32, acc: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) acc
        else if (Array.get(i, asleep) and Set.memberOf(i, bodies)) {
            Array.put(false, i, asleep);
            Array.put(-1, i, group);
            Array.put(0.0, i * stateStride() + 13, state);
            wakeEach(bodies, asleep, group, state, i + 1, n, acc + 1)
        } else wakeEach(bodies, asleep, group, state, i + 1, n, acc)

    // ---- AABB と並べ替え ----

    /// 向きの軸（stride 9）と、AABB（minx maxx miny maxy minz maxz）を作る。
    def fillRotAndBox(bs: Array[Float64, r], he: Array[Float64, r], sph: Array[Bool, r], rot: Array[Float64, r], box: Array[Float64, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            fillRotAndBoxOne(bs, he, sph, rot, box, i);
            fillRotAndBox(bs, he, sph, rot, box, i + 1, n)
        }

    def fillRotAndBoxOne(bs: Array[Float64, r], he: Array[Float64, r], sph: Array[Bool, r], rot: Array[Float64, r], box: Array[Float64, r], i: Int32): Unit \ Read[r] + Write[r] =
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
        let isSph = Array.get(i, sph);
        let hx = if (isSph) ex else Float64.abs(ax0) * ex + Float64.abs(ay0) * ey + Float64.abs(az0) * ez;
        let hy = if (isSph) ex else Float64.abs(ax1) * ex + Float64.abs(ay1) * ey + Float64.abs(az1) * ez;
        let hz = if (isSph) ex else Float64.abs(ax2) * ex + Float64.abs(ay2) * ey + Float64.abs(az2) * ez;
        let px = Array.get(o, bs);
        let py = Array.get(o + 1, bs);
        let pz = Array.get(o + 2, bs);
        let b6 = i * 6;
        Array.put(px - hx, b6, box); Array.put(px + hx, b6 + 1, box);
        Array.put(py - hy, b6 + 2, box); Array.put(py + hy, b6 + 3, box);
        Array.put(pz - hz, b6 + 4, box); Array.put(pz + hz, b6 + 5, box);
        ()

    def leftScale(): Float64 = 8192.0

    /// 左端の刻み（下へ丸めた整数・32 bit に収まる範囲で抑える）。
    // WhyNot: 抑える幅を 32 bit より広くしない — (刻み << 32) が Int64 を超えて並びが壊れ、当たる組を取りこぼす。
    def leftStep(x: Float64): Int64 =
        let limit = 2147483647.0 / leftScale();
        Float64.tryToInt64(Float64.floor(Float64.max(-limit, Float64.min(limit, x)) * leftScale())) |> Option.getWithDefault(0i64)

    /// AABB の左端の刻みで並べた番号（同じ刻みは番号 = id の順）を order へ。
    // WhyNot: 比べる関数を渡す並べ替えにしない — 毎刻み List と閉包を作る代金が大きい。前の刻みの並びも持ち越さない。
    def sortByLeft(box: Array[Float64, r], keys: Array[Int64, r], order: Array[Int32, r], n: Int32): Unit \ Read[r] + Write[r] =
        fillLeftKeys(box, keys, 0, n);
        unchecked_cast(Arrays.sort(keys) as _ \ Read[r] + Write[r]);
        fillOrder(keys, order, 0, n)

    def leftKey(box: Array[Float64, r], i: Int32): Int64 \ Read[r] =
        Int64.bitwiseOr(Int64.leftShift(leftStep(Array.get(i * 6, box)), 32), Int32.toInt64(i))

    def keyIndex(key: Int64): Int32 =
        Int64.tryToInt32(Int64.bitwiseAnd(key, 4294967295i64)) |> Option.getWithDefault(0)

    def fillLeftKeys(box: Array[Float64, r], keys: Array[Int64, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            Array.put(leftKey(box, i), i, keys);
            fillLeftKeys(box, keys, i + 1, n)
        }

    def fillOrder(keys: Array[Int64, r], order: Array[Int32, r], k: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (k >= n) ()
        else {
            Array.put(keyIndex(Array.get(k, keys)), k, order);
            fillOrder(keys, order, k + 1, n)
        }

    // ---- 掃く ----

    type alias Found[r: Region] = (MutList[Float64, r], MutList[Int32, r], MutList[Int64, r], MutList[Int64, r], MutList[Int32, r])

    def newFound(rc: Region[r]): Found[r] \ Write[r] =
        (MutList.empty(rc), MutList.empty(rc), MutList.empty(rc), MutList.empty(rc), MutList.empty(rc))

    type alias Sweep[r: Region] = (Array[Bool, r], Array[Float64, r], Array[Float64, r], Array[Float64, r], Array[Int32, r], Found[r],
                                   PhysicsWorld3d.Internal.Narrowphase.Scratch[r], MutList[Int32, r], Array[Bool, r])

    def firstDynamic(dyn: Array[Bool, r], i: Int32): Int32 \ Read[r] =
        if (Array.get(i, dyn)) i else firstDynamic(dyn, i + 1)

    // id 順のまま解くと同時接触の結果が変わる。動く体が一つなら、通常の sweep で出会う順は相手の左端順と一致する。
    def candidates(box: Array[Float64, r], keys: Array[Int64, r], i: Int32, j: Int32, n: Int32, count: Int32): Int32 \ Read[r] + Write[r] =
        if (j >= n) count
        else if (i != j and overlapsAabb(box, i * 6, j * 6)) {
            Array.put(leftKey(box, j), count, keys);
            candidates(box, keys, i, j + 1, n, count + 1)
        } else candidates(box, keys, i, j + 1, n, count)

    def collideOne(st: Sweep[r], keys: Array[Int64, r], i: Int32, k: Int32, count: Int32): Unit \ Read[r] + Write[r] =
        if (k >= count) ()
        else {
            let j = keyIndex(Array.get(k, keys));
            pairOf(st, Int32.min(i, j), Int32.max(i, j));
            collideOne(st, keys, i, k + 1, count)
        }

    def sweepEach(st: Sweep[r], order: Array[Int32, r], keys: Array[Int64, r], box: Array[Float64, r], k: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (k >= n) ()
        else {
            let i = Array.get(k, order);
            let right = leftStep(Array.get(i * 6 + 1, box) + margin());
            sweepFrom(st, order, keys, box, i, right, k + 1, n);
            sweepEach(st, order, keys, box, k + 1, n)
        }

    def sweepFrom(st: Sweep[r], order: Array[Int32, r], keys: Array[Int64, r], box: Array[Float64, r], i: Int32, right: Int64, k: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (k >= n) ()
        // 並びは左端の刻みの順なので、刻みが right を超えた後の体は本当の左端も i の右端 + 余白を超える。
        else if (Int64.rightShift(Array.get(k, keys), 32) > right) ()
        else {
            let j = Array.get(k, order);
            let a = Int32.min(i, j);
            let b = Int32.max(i, j);
            let (dyn, _, _, _, _, _, _, _, _) = st;
            if ((Array.get(a, dyn) or Array.get(b, dyn)) and overlapsAabb(box, a * 6, b * 6)) { joinIsland(st, a, b); pairOf(st, a, b) } else ();
            sweepFrom(st, order, keys, box, i, right, k + 1, n)
        }

    def overlapsAabb(box: Array[Float64, r], a: Int32, b: Int32): Bool \ Read[r] =
        if (Array.get(a + 2, box) > Array.get(b + 3, box) + margin() or Array.get(b + 2, box) > Array.get(a + 3, box) + margin()
            or Array.get(a + 4, box) > Array.get(b + 5, box) + margin() or Array.get(b + 4, box) > Array.get(a + 5, box) + margin()
            or Array.get(a, box) > Array.get(b + 1, box) + margin() or Array.get(b, box) > Array.get(a + 1, box) + margin()) false
        else true

    /// 組 1 つ（a < b の番号）。動かない体どうしは組を作らない。動く体どうしが触れたら島をつなぐ。
    def pairOf(st: Sweep[r], a: Int32, b: Int32): Unit \ Read[r] + Write[r] =
        let (dyn, rot, he, bs, lid, found, sc, _, sph) = st;
        if (not Array.get(a, dyn) and not Array.get(b, dyn)) ()
        else {
            let sa = Array.get(a, sph);
            let sb = Array.get(b, sph);
            if (sa and sb) PhysicsWorld3d.Internal.Narrowphase.collideSpheres(sc, he, bs, bStride(), a, b)
            else if (sa) PhysicsWorld3d.Internal.Narrowphase.collideSphereBox(sc, rot, he, bs, bStride(), a, b, true)
            else if (sb) PhysicsWorld3d.Internal.Narrowphase.collideSphereBox(sc, rot, he, bs, bStride(), b, a, false)
            else PhysicsWorld3d.Internal.Narrowphase.collideBoxes(sc, rot, he, bs, bStride(), a, b);
            let count = PhysicsWorld3d.Internal.Narrowphase.countOf(sc);
            if (count == 0) ()
            else {
                let (_, _, ptK, mKeys, mSpans) = found;
                let key = Physics.Internal.Keys.pairKey(Array.get(a, lid), Array.get(b, lid));
                MutList.push(key, mKeys);
                MutList.push(MutList.size(ptK), mSpans);
                MutList.push(count, mSpans);
                pushPoints(found, sc, a, b, key, 0, count);
                ()
            }
        }

    /// 動く体どうしの隣接組を記録する（眠り判定の 1 ホップ緩衝に使う）。
    def joinIsland(st: Sweep[r], a: Int32, b: Int32): Unit \ Read[r] + Write[r] =
        let (dyn, _, _, _, _, _, _, adj, _) = st;
        if (Array.get(a, dyn) and Array.get(b, dyn)) { MutList.push(a, adj); MutList.push(b, adj); () } else ()

    def pushPoints(found: Found[r], sc: PhysicsWorld3d.Internal.Narrowphase.Scratch[r], a: Int32, b: Int32, key: Int64, k: Int32, count: Int32): Unit \ Read[r] + Write[r] =
        if (k >= count) ()
        else {
            let (ptF, ptI, ptK, _, _) = found;
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 0), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 1), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.normalOf(sc, 2), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.contactOf(sc, k, 0), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.contactOf(sc, k, 1), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.contactOf(sc, k, 2), ptF);
            MutList.push(PhysicsWorld3d.Internal.Narrowphase.contactOf(sc, k, 3), ptF);
            MutList.push(a, ptI); MutList.push(b, ptI); MutList.push(PhysicsWorld3d.Internal.Narrowphase.featureOf(sc, k), ptI);
            MutList.push(key, ptK);
            pushPoints(found, sc, a, b, key, k + 1, count)
        }

    // ---- 体を足す・消す ----

    def insertAt(at: Int32, stride: Int32, items: Vector[a], v: Vector[a]): Vector[a] =
        Vector.append(Vector.append(Vector.slice(start = 0, end = at * stride, v), items), Vector.slice(start = at * stride, end = Vector.length(v), v))

    def dropAt(at: Int32, stride: Int32, v: Vector[a]): Vector[a] =
        Vector.append(Vector.slice(start = 0, end = at * stride, v), Vector.slice(start = (at + 1) * stride, end = Vector.length(v), v))

    /// 同じ id を置換しても、挿入順によって解く順番が変わらないようにする。
    pub def insertJoint(id: Int32, joint: Joint3d.Joint3d, d: Data): Data =
        match PhysicsWorld3d.Internal.Data.jointIndices(joint, d#ids, d#isDynamic) {
            case None => d
            case Some((a, b)) =>
                let base = if (Vector.get(a, d#asleep) or Vector.get(b, d#asleep)) wakeBodies(d, Set#{a, b}) else d;
                let (before, after) = Vector.toList(d#joints) |> List.span(e -> e#id < id);
                let rest = List.dropWhile(e -> e#id == id, after);
                { joints = List.toVector(List.append(before, { id = id, reaction = None, joint = joint } :: rest)) | base }
        }

    /// スリープ中の剛体を除いた配列でも、アンカーが指す相手は変えない。
    def bindJointsOrBug(ids: Vector[Int32], joints: Vector[PhysicsWorld3d.Internal.Data.JointEntry], pab: Array[Int32, r], k: Int32, m: Int32): Unit \ Write[r] =
        if (k >= Vector.length(joints)) ()
        else {
            let j = Vector.get(k, joints)#joint;
            match (Physics.Internal.Keys.indexOf(j#a, ids), Physics.Internal.Keys.indexOf(j#b, ids)) {
                case (Some(a), Some(b)) =>
                    Array.put(a, (m + k) * 2, pab);
                    Array.put(b, (m + k) * 2 + 1, pab)
                case _ => bug!("missing 3D joint endpoint")
            };
            bindJointsOrBug(ids, joints, pab, k + 1, m)
        }

    /// 片側だけが眠ると次のステップで拘束が消える。拘束中の動体は両方起こしておく。
    def keepJointBodiesAwake(bs: Array[Float64, r], pab: Array[Int32, r], i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= Array.length(pab)) ()
        else {
            Array.put(0.0, Array.get(i, pab) * bStride() + 31, bs);
            keepJointBodiesAwake(bs, pab, i + 1)
        }

    /// 体を 1 つ足す（id が居ない前提・居るなら先に removeBody）。触れる眠った島は起こす。位置・向きは有限で向きは長さ 1 の前提。
    // WhyNot: 眠った体の控えを足し引きで直さない — 番号が 1 つずれるたびに島の根の番号も控えも変わるので、起こした後に作り直すほうが短い。
    pub def insertBody(id: Int32, kg: Float64, props: Vector[Float64], isDyn: Bool, isSph: Bool, half: (Float64, Float64, Float64), pos: (Float64, Float64, Float64),
                       rot: (Float64, Float64, Float64, Float64), d0: Data): Data = region rc {
        let (hx, hy, hz) = half;
        let (px, py, pz) = pos;
        let (qx, qy, qz, qw) = rot;
        let d1 = wakeTouching(rc, (px, py, pz, qx, qy, qz, qw), (hx, hy, hz), isSph, d0);
        let at = Physics.Internal.Keys.insertionPoint(id, d1#ids);
        let shift = Vector.map(g -> if (g >= at) g + 1 else g, d1#group);
        let (sorted1, sbox1, width1) = d1#cache;
        let shiftedCache = (Vector.map(g -> if (g >= at) g + 1 else g, sorted1), sbox1, width1);
        let d2 = { properties = insertAt(at, 4, props, d1#properties), massOverrides = insertAt(at, 1, Vector#{kg}, d1#massOverrides),
                   ids = insertAt(at, 1, Vector#{id}, d1#ids), isDynamic = insertAt(at, 1, Vector#{isDyn}, d1#isDynamic),
                   isSphere = insertAt(at, 1, Vector#{isSph}, d1#isSphere), halfs = insertAt(at, 3, Vector#{hx, hy, hz}, d1#halfs),
                   state = insertAt(at, stateStride(), Vector#{px, py, pz, qx, qy, qz, qw, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}, d1#state),
                   prev = insertAt(at, 7, Vector#{px, py, pz, qx, qy, qz, qw}, d1#prev), asleep = insertAt(at, 1, Vector#{false}, d1#asleep),
                   group = insertAt(at, 1, Vector#{-1}, shift), awake = d1#awake + (if (isDyn) 1 else 0), cache = shiftedCache | d1 };
        d2
    }

    /// 支えが外れた体も起こすため、移動後だけでなく移動前の範囲も見る。
    pub def afterMove(before: Data, after: Data, touched: Vector[Int32]): Data =
        let (sleepers, _, _) = before#cache;
        if (Vector.isEmpty(sleepers)) after else region rc {
            let wake = (d, i, st) -> {
                let o = i * stateStride();
                let pose = (Vector.get(o, st), Vector.get(o + 1, st), Vector.get(o + 2, st), Vector.get(o + 3, st),
                            Vector.get(o + 4, st), Vector.get(o + 5, st), Vector.get(o + 6, st));
                let half = (Vector.get(i * 3, d#halfs), Vector.get(i * 3 + 1, d#halfs), Vector.get(i * 3 + 2, d#halfs));
                wakeTouching(rc, pose, half, Vector.get(i, d#isSphere), d)
            };
            Vector.foldLeft((d, i) -> wake(wake(d, i, before#state), i, after#state), after, touched)
        }

    /// 姿勢 pose・寸法 half の体の AABB に（余白つきで）触れている眠った体を起こす。
    def wakeTouching(rc: Region[r], pose: (Float64, Float64, Float64, Float64, Float64, Float64, Float64), half: (Float64, Float64, Float64),
                     isSph: Bool, d: Data): Data \ Read[r] + Write[r] =
        let (sorted, sbox, width) = d#cache;
        if (Vector.isEmpty(sorted)) d
        else {
            let (px, py, pz, qx, qy, qz, qw) = pose;
            let (hx, hy, hz) = half;
            let bs = Array.repeat(rc, bStride(), 0.0);
            let he = Array.repeat(rc, 3, 0.0);
            let sph = Array.repeat(rc, 1, isSph);
            Array.put(px, 0, bs); Array.put(py, 1, bs); Array.put(pz, 2, bs);
            Array.put(qx, 3, bs); Array.put(qy, 4, bs); Array.put(qz, 5, bs); Array.put(qw, 6, bs);
            Array.put(hx, 0, he); Array.put(hy, 1, he); Array.put(hz, 2, he);
            let rot = Array.repeat(rc, 9, 0.0);
            let box = Array.repeat(rc, 6, 0.0);
            fillRotAndBox(bs, he, sph, rot, box, 0, 1);
            let minX = Array.get(0, box);
            let lo = firstFrom(sbox, minX - width - margin() - 0.001, 0, Vector.length(sorted));
            let woken = scanSleepersBox(sorted, sbox, minX, Array.get(1, box), Array.get(2, box), Array.get(3, box), Array.get(4, box), Array.get(5, box), lo, Set#{});
            wakeBodies(d, woken)
        }

    /// 体を消す（居なければそのまま）。触れていた眠った島は起こし、その体の組の控えも捨てる。
    pub def removeBody(id: Int32, d0: Data): Data = region rc {
        match Physics.Internal.Keys.indexOf(id, d0#ids) {
            case None => d0
            case Some(at) =>
                let pose = (Vector.get(at * stateStride(), d0#state), Vector.get(at * stateStride() + 1, d0#state), Vector.get(at * stateStride() + 2, d0#state),
                            Vector.get(at * stateStride() + 3, d0#state), Vector.get(at * stateStride() + 4, d0#state), Vector.get(at * stateStride() + 5, d0#state),
                            Vector.get(at * stateStride() + 6, d0#state));
                let half = (Vector.get(at * 3, d0#halfs), Vector.get(at * 3 + 1, d0#halfs), Vector.get(at * 3 + 2, d0#halfs));
                let d1 = wakeTouching(rc, pose, half, Vector.get(at, d0#isSphere), d0);
                let shift = Vector.map(g -> if (g > at) g - 1 else g, dropAt(at, 1, d1#group));
                let d2 = { properties = dropAt(at, 4, d1#properties), massOverrides = dropAt(at, 1, d1#massOverrides),
                           joints = Vector.filter(e -> e#joint#a != id and e#joint#b != id, d1#joints),
                           ids = dropAt(at, 1, d1#ids), isDynamic = dropAt(at, 1, d1#isDynamic), isSphere = dropAt(at, 1, d1#isSphere),
                           halfs = dropAt(at, 3, d1#halfs), state = dropAt(at, stateStride(), d1#state), prev = dropAt(at, 7, d1#prev),
                           asleep = dropAt(at, 1, d1#asleep), group = shift, warm = dropWarm(id, d1#warm),
                           awake = d1#awake - (if (Vector.get(at, d1#isDynamic)) 1 else 0) | d1 };
                { cache = buildCache(rc, d2) | d2 }
        }
    }

    /// 組に id を含む控えを捨てる。
    def dropWarm(id: Int32, w: PhysicsWorld3d.Internal.Data.Warm): PhysicsWorld3d.Internal.Data.Warm =
        let (keys, features, impulses) = w;
        let keep = Vector.range(0, Vector.length(keys))
            |> Vector.filter(i -> Physics.Internal.Keys.pairA(Vector.get(i, keys)) != id and Physics.Internal.Keys.pairB(Vector.get(i, keys)) != id);
        (Vector.map(i -> Vector.get(i, keys), keep),
         Vector.flatMap(i -> Vector.slice(start = i * 4, end = i * 4 + 4, features), keep),
         Vector.flatMap(i -> Vector.slice(start = i * 16, end = i * 16 + 16, impulses), keep))
}
