// PhysicsWorld3d.Internal.Narrowphase — 箱どうし（分離軸 15 本 + 面の切り取り）・球どうし・球と箱の接触。割り当てなしで Scratch の配列だけを書き換える。
// 面 対 面は基準の面へ相手の面を切り取って最大 4 点、辺 対 辺は 1 点。法線は a から b へ向く。
// Scratch の Float64 の並び: 0-8 a の軸 / 9-17 b の軸 / 18-26 C / 27-35 |C| / 36-38 tA / 39-41 tB / 42-44 t / 45-47 pa / 48-50 pb /
//   51-53 ea / 54-56 eb / 57-59 法線 / 60-74 15 本の離れ / 80-115 多角形 0 / 116-151 多角形 1 / 160-191 候補 8 点 / 200-215 結果 4 点 /
//   216-219 切り取る面 (方向 3・限界)。Int32 の並び: 0 点の数 / 1-4 結果の特徴 / 8-19 多角形 0 の印 / 20-31 多角形 1 の印 / 32-39 候補の特徴 / 40 候補の数。
pub mod PhysicsWorld3d.Internal.Narrowphase {

    pub type alias Scratch[r: Region] = (Array[Float64, r], Array[Int32, r])

    pub def newScratch(rc: Region[r]): Scratch[r] \ Write[r] = (Array.repeat(rc, 224, 0.0), Array.repeat(rc, 48, 0))

    /// 離れがこの値以下の組は点を作る（先回りの接触）。
    pub def margin(): Float64 = 0.02

    pub def countOf(sc: Scratch[r]): Int32 \ Read[r] = let (_, ints) = sc; Array.get(0, ints)
    pub def normalOf(sc: Scratch[r], c: Int32): Float64 \ Read[r] = let (f, _) = sc; Array.get(57 + c, f)
    /// 点 k の欄（0-2 位置・3 離れ）。
    pub def contactOf(sc: Scratch[r], k: Int32, field: Int32): Float64 \ Read[r] = let (f, _) = sc; Array.get(200 + k * 4 + field, f)
    pub def featureOf(sc: Scratch[r], k: Int32): Int32 \ Read[r] = let (_, ints) = sc; Array.get(1 + k, ints)

    /// 体 a・b（rot = 体ごとの軸 9・he = 体ごとの半分の寸法 3・bs = 体の欄で先頭 3 つが位置）の箱どうしの接触を Scratch へ書く。
    pub def collideBoxes(sc: Scratch[r], rot: Array[Float64, r], he: Array[Float64, r], bs: Array[Float64, r], bStride: Int32, a: Int32, b: Int32): Unit \ Read[r] + Write[r] =
        let (f, ints) = sc;
        Array.put(0, 0, ints);
        loadPair(f, rot, he, bs, bStride, a, b);
        if (basisAndFaceA(f, 0)) ()
        else if (faceB(f, 0)) ()
        else if (edgeSepsEarly(f, 0)) ()
        else { build(f, ints); () }

    def loadPair(f: Array[Float64, r], rot: Array[Float64, r], he: Array[Float64, r], bs: Array[Float64, r], bStride: Int32, a: Int32, b: Int32): Unit \ Read[r] + Write[r] =
        copyN(rot, a * 9, f, 0, 9, 0);
        copyN(rot, b * 9, f, 9, 9, 0);
        copyN(bs, a * bStride, f, 45, 3, 0);
        copyN(bs, b * bStride, f, 48, 3, 0);
        copyN(he, a * 3, f, 51, 3, 0);
        copyN(he, b * 3, f, 54, 3, 0);
        Array.put(Array.get(48, f) - Array.get(45, f), 42, f);
        Array.put(Array.get(49, f) - Array.get(46, f), 43, f);
        Array.put(Array.get(50, f) - Array.get(47, f), 44, f)

    def copyN(src: Array[Float64, r], so: Int32, dst: Array[Float64, r], d: Int32, n: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            Array.put(Array.get(so + i, src), d + i, dst);
            copyN(src, so, dst, d, n, i + 1)
        }

    def dot3(f: Array[Float64, r], a: Int32, b: Int32): Float64 \ Read[r] =
        Array.get(a, f) * Array.get(b, f) + Array.get(a + 1, f) * Array.get(b + 1, f) + Array.get(a + 2, f) * Array.get(b + 2, f)

    /// a の軸 i ごとに C[i][0..2]・|C|・tA[i] と a 面の離れを計算し、margin を超えたら即座に true（分離）で打ち切る。
    def basisAndFaceA(f: Array[Float64, r], i: Int32): Bool \ Read[r] + Write[r] =
        if (i >= 3) false
        else {
            let ai = i * 3;
            let c0 = dot3(f, ai, 9);
            let c1 = dot3(f, ai, 12);
            let c2 = dot3(f, ai, 15);
            let a0 = Float64.abs(c0) + 0.000001;
            let a1 = Float64.abs(c1) + 0.000001;
            let a2 = Float64.abs(c2) + 0.000001;
            let k = i * 3;
            Array.put(c0, 18 + k, f); Array.put(c1, 19 + k, f); Array.put(c2, 20 + k, f);
            Array.put(a0, 27 + k, f); Array.put(a1, 28 + k, f); Array.put(a2, 29 + k, f);
            let ta = dot3(f, 42, ai);
            Array.put(ta, 36 + i, f);
            let ra = Array.get(51 + i, f) + Array.get(54, f) * a0 + Array.get(55, f) * a1 + Array.get(56, f) * a2;
            let sep = Float64.abs(ta) - ra;
            Array.put(sep, 60 + i, f);
            if (sep > margin()) true else basisAndFaceA(f, i + 1)
        }

    /// b の軸 j ごとに tB[j] と b 面の離れを計算し、margin を超えたら即座に true（分離）で打ち切る。
    def faceB(f: Array[Float64, r], j: Int32): Bool \ Read[r] + Write[r] =
        if (j >= 3) false
        else {
            let tb = dot3(f, 42, 9 + j * 3);
            Array.put(tb, 39 + j, f);
            let rb = Array.get(54 + j, f) + Array.get(51, f) * Array.get(27 + j, f) + Array.get(52, f) * Array.get(30 + j, f) + Array.get(53, f) * Array.get(33 + j, f);
            let sep = Float64.abs(tb) - rb;
            Array.put(sep, 63 + j, f);
            if (sep > margin()) true else faceB(f, j + 1)
        }

    /// 辺どうしの 9 軸の離れを順に計算し、margin を超えたら即座に true（分離）で打ち切る。
    def edgeSepsEarly(f: Array[Float64, r], k: Int32): Bool \ Read[r] + Write[r] =
        if (k >= 9) false
        else {
            let i = k / 3;
            let j = Int32.modulo(k, 3);
            let i1 = Int32.modulo(i + 1, 3);
            let i2 = Int32.modulo(i + 2, 3);
            let j1 = Int32.modulo(j + 1, 3);
            let j2 = Int32.modulo(j + 2, 3);
            let c = Array.get(18 + k, f);
            let len2 = 1.0 - c * c;
            if (len2 < 0.0001) {
                Array.put(-1.0e30, 66 + k, f);
                edgeSepsEarly(f, k + 1)
            } else {
                let ra = Array.get(51 + i1, f) * Array.get(27 + i2 * 3 + j, f) + Array.get(51 + i2, f) * Array.get(27 + i1 * 3 + j, f);
                let rb = Array.get(54 + j1, f) * Array.get(27 + i * 3 + j2, f) + Array.get(54 + j2, f) * Array.get(27 + i * 3 + j1, f);
                let tp = Float64.abs(Array.get(36 + i2, f) * Array.get(18 + i1 * 3 + j, f) - Array.get(36 + i1, f) * Array.get(18 + i2 * 3 + j, f));
                let sep = (tp - ra - rb) / PortableMath.sqrt(len2);
                Array.put(sep, 66 + k, f);
                if (sep > margin()) true else edgeSepsEarly(f, k + 1)
            }
        }

    /// off から n 個のうち最大の位置（同値は小さい番号）。
    def argMax(f: Array[Float64, r], off: Int32, n: Int32, i: Int32, best: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) best
        else argMax(f, off, n, i + 1, if (Array.get(off + i, f) > Array.get(off + best, f)) i else best)

    def build(f: Array[Float64, r], ints: Array[Int32, r]): Unit \ Read[r] + Write[r] =
        let iA = argMax(f, 60, 3, 1, 0);
        let jB = argMax(f, 63, 3, 1, 0);
        let kE = argMax(f, 66, 9, 1, 0);
        let sepA = Array.get(60 + iA, f);
        let sepB = Array.get(63 + jB, f);
        let useB = sepB > sepA + 0.001;
        let faceSep = if (useB) sepB else sepA;
        // WhyNot: 辺 対 辺を面と同じ重さで比べない — 面を優先しないと積んだ箱が揺れる。
        let useEdge = Array.get(66 + kE, f) > 0.95 * faceSep + 0.002;
        if (useEdge) edgeContact(f, ints, kE / 3, Int32.modulo(kE, 3))
        else if (useB) faceContact(f, ints, (9, 48, 54), (0, 45, 51), jB, if (Array.get(39 + jB, f) >= 0.0) -1.0 else 1.0, true)
        else faceContact(f, ints, (0, 45, 51), (9, 48, 54), iA, if (Array.get(36 + iA, f) >= 0.0) 1.0 else -1.0, false)

    // ---- 辺 対 辺 ----

    def edgeContact(f: Array[Float64, r], ints: Array[Int32, r], i: Int32, j: Int32): Unit \ Read[r] + Write[r] =
        let ax = Array.get(i * 3, f);
        let ay = Array.get(i * 3 + 1, f);
        let az = Array.get(i * 3 + 2, f);
        let bx = Array.get(9 + j * 3, f);
        let by = Array.get(9 + j * 3 + 1, f);
        let bz = Array.get(9 + j * 3 + 2, f);
        let cx = ay * bz - az * by;
        let cy = az * bx - ax * bz;
        let cz = ax * by - ay * bx;
        let len = PortableMath.sqrt(cx * cx + cy * cy + cz * cz);
        let flip = if (cx * Array.get(42, f) + cy * Array.get(43, f) + cz * Array.get(44, f) < 0.0) -1.0 else 1.0;
        let nx = flip * cx / len;
        let ny = flip * cy / len;
        let nz = flip * cz / len;
        Array.put(nx, 57, f); Array.put(ny, 58, f); Array.put(nz, 59, f);
        // a の辺は n 向きの端・b の辺は -n 向きの端（辺の向きの成分は 0）
        let qa = supportOnEdge(f, 0, 45, 51, i, nx, ny, nz, 1.0);
        let qb = supportOnEdge(f, 9, 48, 54, j, nx, ny, nz, -1.0);
        let (pax, pay, paz) = qa;
        let (pbx, pby, pbz) = qb;
        let wx = pax - pbx;
        let wy = pay - pby;
        let wz = paz - pbz;
        let b = ax * bx + ay * by + az * bz;
        let d = ax * wx + ay * wy + az * wz;
        let e = bx * wx + by * wy + bz * wz;
        let denom = 1.0 - b * b;
        let s = (b * e - d) / denom;
        let u = (e - b * d) / denom;
        let qax = pax + s * ax;
        let qay = pay + s * ay;
        let qaz = paz + s * az;
        let qbx = pbx + u * bx;
        let qby = pby + u * by;
        let qbz = pbz + u * bz;
        Array.put(0.5 * (qax + qbx), 200, f);
        Array.put(0.5 * (qay + qby), 201, f);
        Array.put(0.5 * (qaz + qbz), 202, f);
        Array.put((qbx - qax) * nx + (qby - qay) * ny + (qbz - qaz) * nz, 203, f);
        Array.put(100000 + i * 3 + j, 1, ints);
        Array.put(1, 0, ints)

    /// 箱の中心から、辺の軸 skip 以外の 2 軸を n と同じ向き（sgn = -1 なら逆向き）へ半分の寸法だけ進めた点。
    def supportOnEdge(f: Array[Float64, r], axes: Int32, c: Int32, e: Int32, skip: Int32, nx: Float64, ny: Float64, nz: Float64, sgn: Float64): (Float64, Float64, Float64) \ Read[r] =
        let k1 = Int32.modulo(skip + 1, 3);
        let k2 = Int32.modulo(skip + 2, 3);
        let d1 = (Array.get(axes + k1 * 3, f) * nx + Array.get(axes + k1 * 3 + 1, f) * ny + Array.get(axes + k1 * 3 + 2, f) * nz) * sgn;
        let d2 = (Array.get(axes + k2 * 3, f) * nx + Array.get(axes + k2 * 3 + 1, f) * ny + Array.get(axes + k2 * 3 + 2, f) * nz) * sgn;
        let s1 = (if (d1 >= 0.0) 1.0 else -1.0) * Array.get(e + k1, f);
        let s2 = (if (d2 >= 0.0) 1.0 else -1.0) * Array.get(e + k2, f);
        (Array.get(c, f) + s1 * Array.get(axes + k1 * 3, f) + s2 * Array.get(axes + k2 * 3, f),
         Array.get(c + 1, f) + s1 * Array.get(axes + k1 * 3 + 1, f) + s2 * Array.get(axes + k2 * 3 + 1, f),
         Array.get(c + 2, f) + s1 * Array.get(axes + k1 * 3 + 2, f) + s2 * Array.get(axes + k2 * 3 + 2, f))

    // ---- 面 対 面 ----

    /// ref = (軸の頭・中心・寸法の頭)・inc も同じ。k = 基準の面の軸・sgn = 外向き法線の符号・flipped = 基準が b。
    def faceContact(f: Array[Float64, r], ints: Array[Int32, r], ref: (Int32, Int32, Int32), inc: (Int32, Int32, Int32),
                    k: Int32, sgn: Float64, flipped: Bool): Unit \ Read[r] + Write[r] =
        let (rAx, rC, rE) = ref;
        let (iAx, iC, iE) = inc;
        let nrx = sgn * Array.get(rAx + k * 3, f);
        let nry = sgn * Array.get(rAx + k * 3 + 1, f);
        let nrz = sgn * Array.get(rAx + k * 3 + 2, f);
        let flipSign = if (flipped) -1.0 else 1.0;
        Array.put(flipSign * nrx, 57, f); Array.put(flipSign * nry, 58, f); Array.put(flipSign * nrz, 59, f);
        let m = incidentAxis(f, iAx, nrx, nry, nrz);
        let dm = nrx * Array.get(iAx + m * 3, f) + nry * Array.get(iAx + m * 3 + 1, f) + nrz * Array.get(iAx + m * 3 + 2, f);
        let si = if (dm > 0.0) -1.0 else 1.0;
        let fcx = Array.get(iC, f) + si * Array.get(iE + m, f) * Array.get(iAx + m * 3, f);
        let fcy = Array.get(iC + 1, f) + si * Array.get(iE + m, f) * Array.get(iAx + m * 3 + 1, f);
        let fcz = Array.get(iC + 2, f) + si * Array.get(iE + m, f) * Array.get(iAx + m * 3 + 2, f);
        let m1 = Int32.modulo(m + 1, 3);
        let m2 = Int32.modulo(m + 2, 3);
        let e1 = Array.get(iE + m1, f);
        let e2 = Array.get(iE + m2, f);
        writeCorner(f, ints, 0, 0, fcx, fcy, fcz, iAx, m1, m2, e1, e2, 1.0, 1.0);
        writeCorner(f, ints, 1, 1, fcx, fcy, fcz, iAx, m1, m2, e1, e2, -1.0, 1.0);
        writeCorner(f, ints, 2, 2, fcx, fcy, fcz, iAx, m1, m2, e1, e2, -1.0, -1.0);
        writeCorner(f, ints, 3, 3, fcx, fcy, fcz, iAx, m1, m2, e1, e2, 1.0, -1.0);
        let ku = Int32.modulo(k + 1, 3);
        let kv = Int32.modulo(k + 2, 3);
        let ux = Array.get(rAx + ku * 3, f);
        let uy = Array.get(rAx + ku * 3 + 1, f);
        let uz = Array.get(rAx + ku * 3 + 2, f);
        let vx = Array.get(rAx + kv * 3, f);
        let vy = Array.get(rAx + kv * 3 + 1, f);
        let vz = Array.get(rAx + kv * 3 + 2, f);
        let cu = Array.get(rC, f) * ux + Array.get(rC + 1, f) * uy + Array.get(rC + 2, f) * uz;
        let cv = Array.get(rC, f) * vx + Array.get(rC + 1, f) * vy + Array.get(rC + 2, f) * vz;
        let eu = Array.get(rE + ku, f);
        let ev = Array.get(rE + kv, f);
        setPlane(f, ux, uy, uz, cu + eu);
        let n1 = clipEdge(f, ints, 80, 116, 8, 20, 4, 1, 0, 0);
        setPlane(f, -ux, -uy, -uz, -cu + eu);
        let n2 = clipEdge(f, ints, 116, 80, 20, 8, n1, 2, 0, 0);
        setPlane(f, vx, vy, vz, cv + ev);
        let n3 = clipEdge(f, ints, 80, 116, 8, 20, n2, 3, 0, 0);
        setPlane(f, -vx, -vy, -vz, -cv + ev);
        let n4 = clipEdge(f, ints, 116, 80, 20, 8, n3, 4, 0, 0);
        let faceId = k * 2 + (if (sgn > 0.0) 0 else 1) + (if (flipped) 6 else 0);
        let refx = Array.get(rC, f) + nrx * Array.get(rE + k, f);
        let refy = Array.get(rC + 1, f) + nry * Array.get(rE + k, f);
        let refz = Array.get(rC + 2, f) + nrz * Array.get(rE + k, f);
        let cand = collectCandidates(f, ints, (refx, refy, refz), (nrx, nry, nrz), faceId, n4, 0, 0);
        Array.put(cand, 40, ints);
        reduce(f, ints, cand)

    def setPlane(f: Array[Float64, r], dx: Float64, dy: Float64, dz: Float64, lim: Float64): Unit \ Write[r] =
        Array.put(dx, 216, f); Array.put(dy, 217, f); Array.put(dz, 218, f); Array.put(lim, 219, f)

    def incidentAxis(f: Array[Float64, r], iAx: Int32, nx: Float64, ny: Float64, nz: Float64): Int32 \ Read[r] =
        let d0 = Float64.abs(nx * Array.get(iAx, f) + ny * Array.get(iAx + 1, f) + nz * Array.get(iAx + 2, f));
        let d1 = Float64.abs(nx * Array.get(iAx + 3, f) + ny * Array.get(iAx + 4, f) + nz * Array.get(iAx + 5, f));
        let d2 = Float64.abs(nx * Array.get(iAx + 6, f) + ny * Array.get(iAx + 7, f) + nz * Array.get(iAx + 8, f));
        if (d1 > d0 and d1 >= d2) 1 else if (d2 > d0 and d2 > d1) 2 else 0

    def writeCorner(f: Array[Float64, r], ints: Array[Int32, r], slot: Int32, tag: Int32, cx: Float64, cy: Float64, cz: Float64,
                    iAx: Int32, m1: Int32, m2: Int32, e1: Float64, e2: Float64, s1: Float64, s2: Float64): Unit \ Read[r] + Write[r] =
        Array.put(cx + s1 * e1 * Array.get(iAx + m1 * 3, f) + s2 * e2 * Array.get(iAx + m2 * 3, f), 80 + slot * 3, f);
        Array.put(cy + s1 * e1 * Array.get(iAx + m1 * 3 + 1, f) + s2 * e2 * Array.get(iAx + m2 * 3 + 1, f), 81 + slot * 3, f);
        Array.put(cz + s1 * e1 * Array.get(iAx + m1 * 3 + 2, f) + s2 * e2 * Array.get(iAx + m2 * 3 + 2, f), 82 + slot * 3, f);
        Array.put(tag, 8 + slot, ints)

    /// 多角形 src（n 点）を面 (216-219) の内側へ切り取り dst へ。出した点の数を返す。
    def clipEdge(f: Array[Float64, r], ints: Array[Int32, r], src: Int32, dst: Int32, srcT: Int32, dstT: Int32, n: Int32, plane: Int32,
                 i: Int32, out: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) out
        else {
            let j = if (i + 1 >= n) 0 else i + 1;
            let cx = Array.get(src + i * 3, f);
            let cy = Array.get(src + i * 3 + 1, f);
            let cz = Array.get(src + i * 3 + 2, f);
            let nx = Array.get(src + j * 3, f);
            let ny = Array.get(src + j * 3 + 1, f);
            let nz = Array.get(src + j * 3 + 2, f);
            let dx = Array.get(216, f);
            let dy = Array.get(217, f);
            let dz = Array.get(218, f);
            let lim = Array.get(219, f);
            let dc = cx * dx + cy * dy + cz * dz - lim;
            let dn = nx * dx + ny * dy + nz * dz - lim;
            let tagC = Array.get(srcT + i, ints);
            let tagN = Array.get(srcT + j, ints);
            let out1 = if (dc <= 0.0) {
                Array.put(cx, dst + out * 3, f); Array.put(cy, dst + out * 3 + 1, f); Array.put(cz, dst + out * 3 + 2, f);
                Array.put(tagC, dstT + out, ints);
                out + 1
            } else out;
            let out2 = if ((dc <= 0.0) != (dn <= 0.0)) {
                let t = dc / (dc - dn);
                Array.put(cx + t * (nx - cx), dst + out1 * 3, f); Array.put(cy + t * (ny - cy), dst + out1 * 3 + 1, f);
                Array.put(cz + t * (nz - cz), dst + out1 * 3 + 2, f);
                Array.put(Int32.modulo((if (dc <= 0.0) tagC else tagN) * 7 + plane, 4096), dstT + out1, ints);
                out1 + 1
            } else out1;
            clipEdge(f, ints, src, dst, srcT, dstT, n, plane, i + 1, out2)
        }

    /// 切り取った点のうち基準の面から margin 以内の物を候補へ（位置は 2 面の真ん中）。候補の数を返す。
    def collectCandidates(f: Array[Float64, r], ints: Array[Int32, r], face: (Float64, Float64, Float64), nr: (Float64, Float64, Float64),
                          faceId: Int32, n: Int32, i: Int32, out: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) out
        else {
            let (fx, fy, fz) = face;
            let (nx, ny, nz) = nr;
            let x = Array.get(80 + i * 3, f);
            let y = Array.get(81 + i * 3, f);
            let z = Array.get(82 + i * 3, f);
            let sep = (x - fx) * nx + (y - fy) * ny + (z - fz) * nz;
            if (sep > margin()) collectCandidates(f, ints, face, nr, faceId, n, i + 1, out)
            else {
                Array.put(x - nx * sep * 0.5, 160 + out * 4, f);
                Array.put(y - ny * sep * 0.5, 161 + out * 4, f);
                Array.put(z - nz * sep * 0.5, 162 + out * 4, f);
                Array.put(sep, 163 + out * 4, f);
                Array.put(faceId * 4096 + Array.get(8 + i, ints), 32 + out, ints);
                collectCandidates(f, ints, face, nr, faceId, n, i + 1, out + 1)
            }
        }

    // ---- 4 点へ減らす ----

    def reduce(f: Array[Float64, r], ints: Array[Int32, r], n: Int32): Unit \ Read[r] + Write[r] =
        if (n <= 4) {
            copyCandidate(f, ints, 0, 0, n);
            Array.put(n, 0, ints)
        } else {
            let a = deepest(f, n, 1, 0);
            let b = farthest(f, n, a, 0, -1, -1.0);
            let c = areaPick(f, n, a, b, 1.0, -1, 0, -1, -1.0e30);
            let d = areaPick(f, n, a, b, -1.0, c, 0, -1, -1.0e30);
            copyOne(f, ints, a, 0);
            copyOne(f, ints, b, 1);
            copyOne(f, ints, c, 2);
            copyOne(f, ints, d, 3);
            Array.put(4, 0, ints)
        }

    def copyCandidate(f: Array[Float64, r], ints: Array[Int32, r], i: Int32, o: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            copyOne(f, ints, i, o + i);
            copyCandidate(f, ints, i + 1, o, n)
        }

    def copyOne(f: Array[Float64, r], ints: Array[Int32, r], src: Int32, dst: Int32): Unit \ Read[r] + Write[r] =
        Array.put(Array.get(160 + src * 4, f), 200 + dst * 4, f);
        Array.put(Array.get(161 + src * 4, f), 201 + dst * 4, f);
        Array.put(Array.get(162 + src * 4, f), 202 + dst * 4, f);
        Array.put(Array.get(163 + src * 4, f), 203 + dst * 4, f);
        Array.put(Array.get(32 + src, ints), 1 + dst, ints)

    def deepest(f: Array[Float64, r], n: Int32, i: Int32, best: Int32): Int32 \ Read[r] + Write[r] =
        if (i >= n) best
        else deepest(f, n, i + 1, if (Array.get(163 + i * 4, f) < Array.get(163 + best * 4, f)) i else best)

    def farthest(f: Array[Float64, r], n: Int32, a: Int32, i: Int32, best: Int32, bestD: Float64): Int32 \ Read[r] + Write[r] =
        if (i >= n) best
        else if (i == a) farthest(f, n, a, i + 1, best, bestD)
        else {
            let dx = Array.get(160 + i * 4, f) - Array.get(160 + a * 4, f);
            let dy = Array.get(161 + i * 4, f) - Array.get(161 + a * 4, f);
            let dz = Array.get(162 + i * 4, f) - Array.get(162 + a * 4, f);
            let d2 = dx * dx + dy * dy + dz * dz;
            if (d2 > bestD) farthest(f, n, a, i + 1, i, d2) else farthest(f, n, a, i + 1, best, bestD)
        }

    /// 線 a→b と点 i が作る三角形の、法線向きの符号つき面積（sgn 倍）が最大の点（a・b・skip を除く）。
    def areaPick(f: Array[Float64, r], n: Int32, a: Int32, b: Int32, sgn: Float64, skip: Int32, i: Int32, best: Int32, bestV: Float64): Int32 \ Read[r] + Write[r] =
        if (i >= n) best
        else if (i == a or i == b or i == skip) areaPick(f, n, a, b, sgn, skip, i + 1, best, bestV)
        else {
            let abx = Array.get(160 + b * 4, f) - Array.get(160 + a * 4, f);
            let aby = Array.get(161 + b * 4, f) - Array.get(161 + a * 4, f);
            let abz = Array.get(162 + b * 4, f) - Array.get(162 + a * 4, f);
            let apx = Array.get(160 + i * 4, f) - Array.get(160 + a * 4, f);
            let apy = Array.get(161 + i * 4, f) - Array.get(161 + a * 4, f);
            let apz = Array.get(162 + i * 4, f) - Array.get(162 + a * 4, f);
            let cx = aby * apz - abz * apy;
            let cy = abz * apx - abx * apz;
            let cz = abx * apy - aby * apx;
            let v = sgn * (cx * Array.get(57, f) + cy * Array.get(58, f) + cz * Array.get(59, f));
            if (v > bestV) areaPick(f, n, a, b, sgn, skip, i + 1, i, v) else areaPick(f, n, a, b, sgn, skip, i + 1, best, bestV)
        }

    // ---- 球 ----

    /// 点 1 つの接触を Scratch へ書く（法線は a から b へ・sep は離れで負なら食い込み）。
    def writeOne(f: Array[Float64, r], ints: Array[Int32, r], n: (Float64, Float64, Float64), p: (Float64, Float64, Float64), sep: Float64, feature: Int32): Unit \ Write[r] =
        let (nx, ny, nz) = n;
        let (px, py, pz) = p;
        Array.put(nx, 57, f); Array.put(ny, 58, f); Array.put(nz, 59, f);
        Array.put(px, 200, f); Array.put(py, 201, f); Array.put(pz, 202, f); Array.put(sep, 203, f);
        Array.put(feature, 1, ints);
        Array.put(1, 0, ints)

    /// 体 a・b がどちらも球（he の 3 つ組の先頭が半径）の接触。
    pub def collideSpheres(sc: Scratch[r], he: Array[Float64, r], bs: Array[Float64, r], bStride: Int32, a: Int32, b: Int32): Unit \ Read[r] + Write[r] =
        let (f, ints) = sc;
        Array.put(0, 0, ints);
        let ra = Array.get(a * 3, he);
        let rb = Array.get(b * 3, he);
        let pax = Array.get(a * bStride, bs);
        let pay = Array.get(a * bStride + 1, bs);
        let paz = Array.get(a * bStride + 2, bs);
        let dx = Array.get(b * bStride, bs) - pax;
        let dy = Array.get(b * bStride + 1, bs) - pay;
        let dz = Array.get(b * bStride + 2, bs) - paz;
        let dist = PortableMath.sqrt(dx * dx + dy * dy + dz * dz);
        let sep = dist - ra - rb;
        if (sep > margin()) ()
        else {
            // WhyNot: 中心が重なった時の法線を乱数や前の刻みから決めない — 上向き固定が入力だけで決まる。
            let flat = dist < 1.0e-9;
            let nx = if (flat) 0.0 else dx / dist;
            let ny = if (flat) 1.0 else dy / dist;
            let nz = if (flat) 0.0 else dz / dist;
            let px = 0.5 * ((pax + nx * ra) + (pax + dx - nx * rb));
            let py = 0.5 * ((pay + ny * ra) + (pay + dy - ny * rb));
            let pz = 0.5 * ((paz + nz * ra) + (paz + dz - nz * rb));
            writeOne(f, ints, (nx, ny, nz), (px, py, pz), sep, 400000)
        }

    /// 体 s が球・体 x が箱の接触。sphereIsA = 球が a（法線は a から b なので、球が a なら箱の外向きの逆）。
    pub def collideSphereBox(sc: Scratch[r], rot: Array[Float64, r], he: Array[Float64, r], bs: Array[Float64, r], bStride: Int32,
                             s: Int32, x: Int32, sphereIsA: Bool): Unit \ Read[r] + Write[r] =
        let (f, ints) = sc;
        Array.put(0, 0, ints);
        let radius = Array.get(s * 3, he);
        let cx = Array.get(s * bStride, bs);
        let cy = Array.get(s * bStride + 1, bs);
        let cz = Array.get(s * bStride + 2, bs);
        let dx = cx - Array.get(x * bStride, bs);
        let dy = cy - Array.get(x * bStride + 1, bs);
        let dz = cz - Array.get(x * bStride + 2, bs);
        let o = x * 9;
        let l0 = dx * Array.get(o, rot) + dy * Array.get(o + 1, rot) + dz * Array.get(o + 2, rot);
        let l1 = dx * Array.get(o + 3, rot) + dy * Array.get(o + 4, rot) + dz * Array.get(o + 5, rot);
        let l2 = dx * Array.get(o + 6, rot) + dy * Array.get(o + 7, rot) + dz * Array.get(o + 8, rot);
        let e0 = Array.get(x * 3, he);
        let e1 = Array.get(x * 3 + 1, he);
        let e2 = Array.get(x * 3 + 2, he);
        let q0 = Float64.max(-e0, Float64.min(e0, l0));
        let q1 = Float64.max(-e1, Float64.min(e1, l1));
        let q2 = Float64.max(-e2, Float64.min(e2, l2));
        let inside = Float64.abs(l0) <= e0 and Float64.abs(l1) <= e1 and Float64.abs(l2) <= e2;
        let flip = if (sphereIsA) -1.0 else 1.0;
        if (not inside) {
            // 箱の上で球の中心に一番近い点 P（箱の局所で押さえた点）から中心へ向かう向きが、箱の外向きの法線。
            let px = Array.get(x * bStride, bs) + q0 * Array.get(o, rot) + q1 * Array.get(o + 3, rot) + q2 * Array.get(o + 6, rot);
            let py = Array.get(x * bStride + 1, bs) + q0 * Array.get(o + 1, rot) + q1 * Array.get(o + 4, rot) + q2 * Array.get(o + 7, rot);
            let pz = Array.get(x * bStride + 2, bs) + q0 * Array.get(o + 2, rot) + q1 * Array.get(o + 5, rot) + q2 * Array.get(o + 8, rot);
            let vx = cx - px;
            let vy = cy - py;
            let vz = cz - pz;
            let dist = PortableMath.sqrt(vx * vx + vy * vy + vz * vz);
            let sep = dist - radius;
            if (sep > margin()) ()
            else {
                let nx = vx / dist;
                let ny = vy / dist;
                let nz = vz / dist;
                let mx = 0.5 * (px + (cx - nx * radius));
                let my = 0.5 * (py + (cy - ny * radius));
                let mz = 0.5 * (pz + (cz - nz * radius));
                writeOne(f, ints, (flip * nx, flip * ny, flip * nz), (mx, my, mz), sep, 410000)
            }
        } else {
            // 中心が箱の中: 一番浅く出られる面（同じ深さなら軸の小さい方）から外へ押す。
            let p0 = e0 - Float64.abs(l0);
            let p1 = e1 - Float64.abs(l1);
            let p2 = e2 - Float64.abs(l2);
            let k = if (p1 < p0 and p1 <= p2) 1 else if (p2 < p0 and p2 < p1) 2 else 0;
            let depth = if (k == 0) p0 else if (k == 1) p1 else p2;
            let lk = if (k == 0) l0 else if (k == 1) l1 else l2;
            let sg = if (lk >= 0.0) 1.0 else -1.0;
            let nx = sg * Array.get(o + k * 3, rot);
            let ny = sg * Array.get(o + k * 3 + 1, rot);
            let nz = sg * Array.get(o + k * 3 + 2, rot);
            let sep = -depth - radius;
            let h = 0.5 * (depth - radius);
            writeOne(f, ints, (flip * nx, flip * ny, flip * nz), (cx + nx * h, cy + ny * h, cz + nz * h), sep, 410001 + k)
        }
}
