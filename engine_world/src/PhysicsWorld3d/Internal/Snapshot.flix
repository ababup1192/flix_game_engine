// PhysicsWorld3d.Internal.Snapshot — PhysicsWorld3d の全状態をバイナリ（Vector[Int8]）へ直列化・復元する。
// ネットワーク同期の Snapshot やチェックポイント保存で、速度・スリープ状態・warm start を含めて
// stateHash とその後の step 結果がビット単位で一致するように保存・復元する。
pub mod PhysicsWorld3d.Internal.Snapshot {
    import java.lang.Double
    use PhysicsWorld3d.Internal.Data.{Cache, Data, Settings, Warm}

    def magic0(): Int8 = 80i8  // 'P'
    def magic1(): Int8 = 87i8  // 'W'
    def magic2(): Int8 = 51i8  // '3'
    def magic3(): Int8 = 68i8  // 'D'
    def formatVersion(): Int32 = 4

    def jointBytes(): Int32 = 4 * 4 + 9 * 8

    // ── エンコード（書き込みバッファ） ──

    def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    def writeI32(v: Int32, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        Array.put(byteOf(Int32.logicalRightShift(dist = 24, v)), pos, buf);
        Array.put(byteOf(Int32.logicalRightShift(dist = 16, v)), pos + 1, buf);
        Array.put(byteOf(Int32.logicalRightShift(dist = 8, v)), pos + 2, buf);
        Array.put(byteOf(v), pos + 3, buf);
        pos + 4

    def byteOf64(v: Int64): Int8 =
        let u = Int64.tryToInt32(Int64.bitwiseAnd(v, 255i64)) |> Option.getWithDefault(0);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    def writeI64(v: Int64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        Array.put(byteOf64(Int64.logicalRightShift(dist = 56, v)), pos, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 48, v)), pos + 1, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 40, v)), pos + 2, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 32, v)), pos + 3, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 24, v)), pos + 4, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 16, v)), pos + 5, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 8, v)), pos + 6, buf);
        Array.put(byteOf64(v), pos + 7, buf);
        pos + 8

    def writeF64(x: Float64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        writeI64(Double.doubleToLongBits(x + 0.0), buf, pos)

    def writeInt32Vec(vs: Vector[Int32], buf: Array[Int8, r], pos: Int32): Int32 \ Read[r] + Write[r] =
        let n = Vector.length(vs);
        def loop(i: Int32, p: Int32): Int32 \ Read[r] + Write[r] =
            if (i >= n) p else loop(i + 1, writeI32(Vector.get(i, vs), buf, p));
        loop(0, pos)

    def writeInt64Vec(vs: Vector[Int64], buf: Array[Int8, r], pos: Int32): Int32 \ Read[r] + Write[r] =
        let n = Vector.length(vs);
        def loop(i: Int32, p: Int32): Int32 \ Read[r] + Write[r] =
            if (i >= n) p else loop(i + 1, writeI64(Vector.get(i, vs), buf, p));
        loop(0, pos)

    def writeFloat64Vec(vs: Vector[Float64], buf: Array[Int8, r], pos: Int32): Int32 \ Read[r] + Write[r] =
        let n = Vector.length(vs);
        def loop(i: Int32, p: Int32): Int32 \ Read[r] + Write[r] =
            if (i >= n) p else loop(i + 1, writeF64(Vector.get(i, vs), buf, p));
        loop(0, pos)

    def writeFlags(isDyn: Vector[Bool], isSph: Vector[Bool], asleep: Vector[Bool], buf: Array[Int8, r], pos: Int32, n: Int32): Int32 \ Read[r] + Write[r] =
        def loop(i: Int32, p: Int32): Int32 \ Read[r] + Write[r] =
            if (i >= n) p
            else {
                let b0 = if (Vector.get(i, isDyn)) 1 else 0;
                let b1 = if (Vector.get(i, isSph)) 2 else 0;
                let b2 = if (Vector.get(i, asleep)) 4 else 0;
                Array.put(byteOf(b0 + b1 + b2), p, buf);
                loop(i + 1, p + 1)
            };
        loop(0, pos)

    def writeJoints(d: Data, axes: Bool, buf: Array[Int8, r], pos: Int32): Int32 \ Read[r] + Write[r] =
        let n = Vector.length(d#joints);
        def loop(i: Int32, p: Int32): Int32 \ Read[r] + Write[r] =
            if (i >= n) p
            else {
                let entry = Vector.get(i, d#joints);
                let j = entry#joint;
                let (tag, k, c) = PhysicsWorld3d.Internal.Data.jointParts(j#kind);
                let next = p |> writeI32(entry#id, buf) |> writeI32(j#a, buf) |> writeI32(j#b, buf) |> writeI32(tag, buf)
                    |> writeF64(j#length, buf) |> writeF64(k, buf) |> writeF64(c, buf)
                    |> writeF64(j#anchorA#x, buf) |> writeF64(j#anchorA#y, buf) |> writeF64(j#anchorA#z, buf)
                    |> writeF64(j#anchorB#x, buf) |> writeF64(j#anchorB#y, buf) |> writeF64(j#anchorB#z, buf);
                let endPos = if (not axes) next else {
                    let values = PhysicsWorld3d.Internal.Data.axisValues(j#kind);
                    if (Vector.isEmpty(values)) next + 56 else writeFloat64Vec(values, buf, next)
                };
                loop(i + 1, endPos)
            };
        loop(0, pos |> writeFloat64Vec(d#massOverrides, buf) |> writeI32(n, buf))

    /// Data 全体をビッグエンディアンのバイナリバイト列へ直列化する。
    pub def toBytes(d: Data): Vector[Int8] = region rc {
        let n = Vector.length(d#ids);
        let (cacheIds, cacheBoxes, cacheMaxW) = d#cache;
        let cn = Vector.length(cacheIds);
        let cbn = Vector.length(cacheBoxes);
        let (wKeys, wFeats, wImps) = d#warm;
        let wn = Vector.length(wKeys);
        let fn = Vector.length(wFeats);
        let imn = Vector.length(wImps);

        // 必要バイト数を事前に厳密計算して 1 回だけ確保する
        let headerBytes = 4 + 4; // magic + version
        let settingsBytes = 8 * 7 + 4; // gravity(3) + solverSubsteps(1) + sleepLin/Ang(2) + friction/restitution(2)
        let metaBytes = 8 + 8 + 4 + 4 + 4; // stepSeconds + steps + points + awake + n
        let bodyBytes = n * (4 + 1 + 4) + Vector.length(d#halfs) * 8 + Vector.length(d#state) * 8 + Vector.length(d#prev) * 8;
        let cacheBytes = 4 + 4 + cn * 4 + cbn * 8 + 8;
        let warmBytes = 4 + 4 + 4 + wn * 8 + fn * 4 + imn * 8;
        let axes = Vector.exists(e -> e#joint#length == 0.0, d#joints);
        let props = axes or PhysicsWorld3d.Internal.Data.custom(d#properties, 0);
        let extended = props or not Vector.isEmpty(d#joints) or Vector.exists(x -> x != 0.0, d#massOverrides);
        let extra = if (extended) (if (props) n * 40 else n * 8) + 4 + Vector.length(d#joints) * (jointBytes() + (if (axes) 56 else 0)) else 0;
        let total = headerBytes + settingsBytes + metaBytes + bodyBytes + cacheBytes + warmBytes + extra;

        let buf = Array.repeat(rc, total, 0i8);
        Array.put(magic0(), 0, buf);
        Array.put(magic1(), 1, buf);
        Array.put(magic2(), 2, buf);
        Array.put(magic3(), 3, buf);
        let s = d#settings;
        discard (4
            |> writeI32(if (axes) formatVersion() else if (props) 3 else if (extended) 2 else 1, buf)
            |> writeF64(s#gravity#x, buf)
            |> writeF64(s#gravity#y, buf)
            |> writeF64(s#gravity#z, buf)
            |> writeI32(s#solverSubsteps, buf)
            |> writeF64(s#sleepLinearThreshold, buf)
            |> writeF64(s#sleepAngularThreshold, buf)
            |> writeF64(s#friction, buf)
            |> writeF64(s#restitution, buf)
            |> writeF64(d#stepSeconds, buf)
            |> writeI64(d#steps, buf)
            |> writeI32(d#points, buf)
            |> writeI32(d#awake, buf)
            |> writeI32(n, buf)
            |> writeInt32Vec(d#ids, buf)
            |> pos0 -> writeFlags(d#isDynamic, d#isSphere, d#asleep, buf, pos0, n)
            |> writeInt32Vec(d#group, buf)
            |> writeFloat64Vec(d#halfs, buf)
            |> writeFloat64Vec(d#state, buf)
            |> writeFloat64Vec(d#prev, buf)
            |> writeI32(cn, buf)
            |> writeI32(cbn, buf)
            |> writeInt32Vec(cacheIds, buf)
            |> writeFloat64Vec(cacheBoxes, buf)
            |> writeF64(cacheMaxW, buf)
            |> writeI32(wn, buf)
            |> writeI32(fn, buf)
            |> writeI32(imn, buf)
            |> writeInt64Vec(wKeys, buf)
            |> writeInt32Vec(wFeats, buf)
            |> writeFloat64Vec(wImps, buf)
            |> (p -> if (props) writeFloat64Vec(d#properties, buf, p) else p)
            |> endPos -> if (extended) writeJoints(d, axes, buf, endPos) else endPos);
        Array.toVector(buf)
    }

    // ── デコード（読み込みと検証） ──

    def ubyteAt(i: Int32, bytes: Vector[Int8]): Int32 =
        let b = Int8.toInt32(Vector.get(i, bytes));
        if (b < 0) b + 256 else b

    def readI32(pos: Int32, bytes: Vector[Int8]): Result[String, (Int32, Int32)] =
        if (pos + 4 > Vector.length(bytes)) Err("unexpected EOF while reading Int32")
        else {
            let b0 = ubyteAt(pos, bytes);
            let b1 = ubyteAt(pos + 1, bytes);
            let b2 = ubyteAt(pos + 2, bytes);
            let b3 = ubyteAt(pos + 3, bytes);
            let v = Int32.bitwiseOr(
                Int32.bitwiseOr(Int32.leftShift(b0, 24), Int32.leftShift(b1, 16)),
                Int32.bitwiseOr(Int32.leftShift(b2, 8), b3)
            );
            Ok((v, pos + 4))
        }

    def readI64(pos: Int32, bytes: Vector[Int8]): Result[String, (Int64, Int32)] =
        forM ((hi, p1) <- readI32(pos, bytes);
              (lo, p2) <- readI32(p1, bytes)) yield {
            let hi64 = Int64.leftShift(Int32.toInt64(hi), 32);
            let lo64 = Int64.bitwiseAnd(Int32.toInt64(lo), 4294967295i64);
            (Int64.bitwiseOr(hi64, lo64), p2)
        }

    def readF64(pos: Int32, bytes: Vector[Int8]): Result[String, (Float64, Int32)] =
        forM ((bits, p1) <- readI64(pos, bytes)) yield {
            let x = Double.longBitsToDouble(bits);
            (x, p1)
        }

    def readFiniteF64(pos: Int32, bytes: Vector[Int8]): Result[String, (Float64, Int32)] =
        forM ((x, p1) <- readF64(pos, bytes);
              _ <- if (Physics.Internal.Keys.isFinite(x)) Ok(()) else Err("non-finite Float64 in snapshot")) yield (x, p1)

    def readInt32Vec(count: Int32, pos: Int32, bytes: Vector[Int8]): Result[String, (Vector[Int32], Int32)] =
        if (count < 0 or pos + count * 4 > Vector.length(bytes)) Err("invalid Int32 vector length")
        else Ok(region rc {
            let out = Array.repeat(rc, count, 0);
            def loop(i: Int32, p: Int32): Int32 \ Read[rc] + Write[rc] =
                if (i >= count) p
                else {
                    let b0 = ubyteAt(p, bytes);
                    let b1 = ubyteAt(p + 1, bytes);
                    let b2 = ubyteAt(p + 2, bytes);
                    let b3 = ubyteAt(p + 3, bytes);
                    let v = Int32.bitwiseOr(
                        Int32.bitwiseOr(Int32.leftShift(b0, 24), Int32.leftShift(b1, 16)),
                        Int32.bitwiseOr(Int32.leftShift(b2, 8), b3)
                    );
                    Array.put(v, i, out);
                    loop(i + 1, p + 4)
                };
            let endPos = loop(0, pos);
            (Array.toVector(out), endPos)
        })

    def readInt64Vec(count: Int32, pos: Int32, bytes: Vector[Int8]): Result[String, (Vector[Int64], Int32)] =
        if (count < 0 or pos + count * 8 > Vector.length(bytes)) Err("invalid Int64 vector length")
        else Ok(region rc {
            let out = Array.repeat(rc, count, 0i64);
            def loop(i: Int32, p: Int32): Int32 \ Read[rc] + Write[rc] =
                if (i >= count) p
                else {
                    let hi = Int32.bitwiseOr(
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p, bytes), 24), Int32.leftShift(ubyteAt(p + 1, bytes), 16)),
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 2, bytes), 8), ubyteAt(p + 3, bytes))
                    );
                    let lo = Int32.bitwiseOr(
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 4, bytes), 24), Int32.leftShift(ubyteAt(p + 5, bytes), 16)),
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 6, bytes), 8), ubyteAt(p + 7, bytes))
                    );
                    let v = Int64.bitwiseOr(Int64.leftShift(Int32.toInt64(hi), 32), Int64.bitwiseAnd(Int32.toInt64(lo), 4294967295i64));
                    Array.put(v, i, out);
                    loop(i + 1, p + 8)
                };
            let endPos = loop(0, pos);
            (Array.toVector(out), endPos)
        })

    def readFiniteFloat64Vec(count: Int32, pos: Int32, bytes: Vector[Int8]): Result[String, (Vector[Float64], Int32)] =
        if (count < 0 or pos + count * 8 > Vector.length(bytes)) Err("invalid Float64 vector length")
        else region rc {
            let out = Array.repeat(rc, count, 0.0);
            def loop(i: Int32, p: Int32): Result[String, Int32] \ Read[rc] + Write[rc] =
                if (i >= count) Ok(p)
                else {
                    let hi = Int32.bitwiseOr(
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p, bytes), 24), Int32.leftShift(ubyteAt(p + 1, bytes), 16)),
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 2, bytes), 8), ubyteAt(p + 3, bytes))
                    );
                    let lo = Int32.bitwiseOr(
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 4, bytes), 24), Int32.leftShift(ubyteAt(p + 5, bytes), 16)),
                        Int32.bitwiseOr(Int32.leftShift(ubyteAt(p + 6, bytes), 8), ubyteAt(p + 7, bytes))
                    );
                    let bits = Int64.bitwiseOr(Int64.leftShift(Int32.toInt64(hi), 32), Int64.bitwiseAnd(Int32.toInt64(lo), 4294967295i64));
                    let x = Double.longBitsToDouble(bits);
                    if (not Physics.Internal.Keys.isFinite(x)) Err("non-finite Float64 in snapshot vector")
                    else {
                        Array.put(x, i, out);
                        loop(i + 1, p + 8)
                    }
                };
            forM (endPos <- loop(0, pos)) yield (Array.toVector(out), endPos)
        }

    def readFlags(count: Int32, pos: Int32, bytes: Vector[Int8]): Result[String, (Vector[Bool], Vector[Bool], Vector[Bool], Int32)] =
        if (count < 0 or pos + count > Vector.length(bytes)) Err("invalid flags length")
        else Ok(region rc {
            let dyn = Array.repeat(rc, count, false);
            let sph = Array.repeat(rc, count, false);
            let slp = Array.repeat(rc, count, false);
            def loop(i: Int32, p: Int32): Int32 \ Read[rc] + Write[rc] =
                if (i >= count) p
                else {
                    let f = ubyteAt(p, bytes);
                    Array.put(Int32.bitwiseAnd(f, 1) != 0, i, dyn);
                    Array.put(Int32.bitwiseAnd(f, 2) != 0, i, sph);
                    Array.put(Int32.bitwiseAnd(f, 4) != 0, i, slp);
                    loop(i + 1, p + 1)
                };
            let endPos = loop(0, pos);
            (Array.toVector(dyn), Array.toVector(sph), Array.toVector(slp), endPos)
        })

    def isStrictlyAscending(vs: Vector[Int32]): Bool =
        let n = Vector.length(vs);
        def loop(i: Int32): Bool =
            if (i >= n) true
            else if (Vector.get(i - 1, vs) >= Vector.get(i, vs)) false
            else loop(i + 1);
        if (n <= 1) true else loop(1)

    def allInRange(vs: Vector[Int32], lo: Int32, hiExclusive: Int32): Bool =
        let n = Vector.length(vs);
        def loop(i: Int32): Bool =
            if (i >= n) true
            else {
                let v = Vector.get(i, vs);
                if (v < lo or v >= hiExclusive) false else loop(i + 1)
            };
        loop(0)

    def allPositive(vs: Vector[Float64]): Bool =
        let n = Vector.length(vs);
        def loop(i: Int32): Bool =
            if (i >= n) true
            else if (Vector.get(i, vs) <= 0.0) false
            else loop(i + 1);
        loop(0)

    type alias JointEntry = PhysicsWorld3d.Internal.Data.JointEntry

    def readJoint(pos: Int32, axes: Bool, bytes: Vector[Int8]): Result[String, JointEntry] =
        forM (
            (id, p1) <- readI32(pos, bytes);
            (a, p2) <- readI32(p1, bytes);
            (b, p3) <- readI32(p2, bytes);
            (tag, p4) <- readI32(p3, bytes);
            (values, _) <- readFiniteFloat64Vec(if (axes) 16 else 9, p4, bytes);
            _ <- if (axes and tag < 3 and Vector.exists(v -> v != 0.0, Vector.slice(start = 9, end = 16, values))) Err("invalid axis padding") else Ok(());
            kind <- match (tag, Vector.get(1, values), Vector.get(2, values)) {
                case (0, 0.0, 0.0) => Ok(Joint3d.Kind.Distance)
                case (1, 0.0, 0.0) => Ok(Joint3d.Kind.Rope)
                case (2, k, c) => Ok(Joint3d.Kind.Spring({ stiffness = k, damping = c }))
                case (t, 0.0, 0.0) if axes and (t == 3 or t == 4) =>
                    let v = i -> Vector.get(i, values);
                    let cfg = {axis = Vec3.v3(v(9), v(10), v(11)), lower = v(12), upper = v(13), speed = v(14), maxEffort = v(15)};
                    Ok(if (t == 3) Joint3d.Kind.Hinge(cfg) else Joint3d.Kind.Slider(cfg))
                case _ => Err("invalid 3D joint kind")
            }
        ) yield {
            let anchor = i -> Vec3.v3(Vector.get(i, values), Vector.get(i + 1, values), Vector.get(i + 2, values));
            { id = id, reaction = None, joint = { a = a, b = b, kind = kind, length = Vector.get(0, values), anchorA = anchor(3), anchorB = anchor(6) } }
        }

    def readExtras(ver: Int32, ids: Vector[Int32], dyn: Vector[Bool], asleep: Vector[Bool], pos: Int32, bytes: Vector[Int8]):
        Result[String, (Vector[Float64], Vector[JointEntry])] =
        let n = Vector.length(ids);
        def validMasses(ms: Vector[Float64], i: Int32): Bool =
            if (i >= n) true
            else {
                let kg = Vector.get(i, ms);
                if (kg != 0.0 and (kg < 0.0 or not Vector.get(i, dyn) or not Physics.Internal.Keys.isFinite(1.0 / kg))) false
                else validMasses(ms, i + 1)
            };
        def loop(p: Int32, acc: List[JointEntry]): Result[String, Vector[JointEntry]] =
            if (p == Vector.length(bytes)) Ok(List.toVector(List.reverse(acc)))
            else match readJoint(p, ver == 4, bytes) {
                case Err(msg) => Err(msg)
                case Ok(entry) =>
                    let sorted = match acc {
                        case Nil => true
                        case prev :: _ => prev#id < entry#id
                    };
                    match PhysicsWorld3d.Internal.Data.jointIndices(entry#joint, ids, dyn) {
                        case Some((a, b)) if sorted and not Vector.get(a, asleep) and not Vector.get(b, asleep) =>
                            loop(p + jointBytes() + (if (ver == 4) 56 else 0), entry :: acc)
                        case _ => Err("invalid 3D joint endpoints, parameters or order")
                    }
            };
        if (ver == 1) {
            if (pos == Vector.length(bytes)) Ok((Vector.map(_ -> 0.0, ids), Vector.empty()))
            else Err("trailing bytes in snapshot")
        } else forM (
            (masses, p1) <- readFiniteFloat64Vec(n, pos, bytes);
            _ <- if (validMasses(masses, 0)) Ok(()) else Err("invalid mass in snapshot");
            (count, p2) <- readI32(p1, bytes);
            _ <- if (Int32.toInt64(count) * Int32.toInt64(jointBytes() + (if (ver == 4) 56 else 0)) == Int32.toInt64(Vector.length(bytes) - p2)) Ok(())
                 else Err("invalid joint count in snapshot");
            entries <- loop(p2, Nil)
        ) yield (masses, entries)

    /// バイナリバイト列から Data を検証つきで復元する。
    pub def fromBytes(bytes: Vector[Int8]): Result[String, Data] =
        if (Vector.length(bytes) < 8) Err("snapshot too short")
        else if (Vector.get(0, bytes) != magic0() or Vector.get(1, bytes) != magic1()
                 or Vector.get(2, bytes) != magic2() or Vector.get(3, bytes) != magic3())
            Err("invalid PhysicsWorld3d snapshot magic")
        else {
            forM (
                (ver, p0) <- readI32(4, bytes);
                _ <- if (ver == 1 or ver == 2 or ver == 3 or ver == formatVersion()) Ok(()) else Err("unsupported PhysicsWorld3d snapshot version: ${ver}");
                (gx, p1) <- readFiniteF64(p0, bytes);
                (gy, p2) <- readFiniteF64(p1, bytes);
                (gz, p3) <- readFiniteF64(p2, bytes);
                (substeps, p4) <- readI32(p3, bytes);
                (sleepLin, p5) <- readFiniteF64(p4, bytes);
                (sleepAng, p6) <- readFiniteF64(p5, bytes);
                (fric, p7) <- readFiniteF64(p6, bytes);
                (rest, p8) <- readFiniteF64(p7, bytes);
                _ <- if (substeps >= 1 and substeps <= 64 and fric >= 0.0 and rest >= 0.0) Ok(())
                     else Err("invalid PhysicsWorld3d settings in snapshot");
                (stepSec, p9) <- readFiniteF64(p8, bytes);
                _ <- if (stepSec > 0.0) Ok(()) else Err("invalid stepSeconds in snapshot");
                (steps, p10) <- readI64(p9, bytes);
                (points, p11) <- readI32(p10, bytes);
                (awake, p12) <- readI32(p11, bytes);
                (n, p13) <- readI32(p12, bytes);
                _ <- if (n >= 0 and awake >= 0 and awake <= n and points >= 0) Ok(())
                     else Err("invalid body or awake count in snapshot");
                (ids, p14) <- readInt32Vec(n, p13, bytes);
                _ <- if (isStrictlyAscending(ids)) Ok(()) else Err("body ids are not strictly ascending");
                (isDyn, isSph, asleep, p15) <- readFlags(n, p14, bytes);
                (group, p16) <- readInt32Vec(n, p15, bytes);
                (halfs, p17) <- readFiniteFloat64Vec(n * 3, p16, bytes);
                _ <- if (allPositive(halfs)) Ok(()) else Err("non-positive collider half extents in snapshot");
                (state, p18) <- readFiniteFloat64Vec(n * PhysicsWorld3d.Internal.Data.stateStride(), p17, bytes);
                (prev, p19) <- readFiniteFloat64Vec(n * PhysicsWorld3d.Internal.Data.prevStride(), p18, bytes);
                (cn, p20) <- readI32(p19, bytes);
                (cbn, p21) <- readI32(p20, bytes);
                _ <- if (cn >= 0 and cn <= n and cbn == cn * 6) Ok(()) else Err("invalid sleep cache length in snapshot");
                (cacheIds, p22) <- readInt32Vec(cn, p21, bytes);
                _ <- if (allInRange(cacheIds, 0, n)) Ok(()) else Err("sleep cache index out of range");
                (cacheBoxes, p23) <- readFiniteFloat64Vec(cbn, p22, bytes);
                (cacheMaxW, p24) <- readFiniteF64(p23, bytes);
                (wn, p25) <- readI32(p24, bytes);
                (fn, p26) <- readI32(p25, bytes);
                (imn, p27) <- readI32(p26, bytes);
                _ <- if (wn >= 0 and fn == wn * 4 and imn == wn * 16) Ok(()) else Err("invalid warm start length in snapshot");
                (wKeys, p28) <- readInt64Vec(wn, p27, bytes);
                (wFeats, p29) <- readInt32Vec(fn, p28, bytes);
                (wImps, p30) <- readFiniteFloat64Vec(imn, p29, bytes);
                (props, p31) <- if (ver >= 3) readFiniteFloat64Vec(Vector.length(ids) * 4, p30, bytes)
                    else Ok((Vector.flatMap(_ -> Vector#{-1.0, -1.0, 0.0, 0.0}, ids), p30));
                _ <- if (PhysicsWorld3d.Internal.Data.validProperties(props, 0)) Ok(()) else Err("invalid body properties");
                (masses, joints) <- readExtras(ver, ids, isDyn, asleep, p31, bytes)
            ) yield {
                let settings: Settings = {
                    gravity = Vec3.v3(gx, gy, gz),
                    solverSubsteps = substeps,
                    sleepLinearThreshold = sleepLin,
                    sleepAngularThreshold = sleepAng,
                    friction = fric,
                    restitution = rest
                };
                let cache: Cache = (cacheIds, cacheBoxes, cacheMaxW);
                let warm: Warm = (wKeys, wFeats, wImps);
                {
                    properties = props, massOverrides = masses,
                    joints = joints,
                    ids = ids,
                    isDynamic = isDyn,
                    isSphere = isSph,
                    halfs = halfs,
                    state = state,
                    prev = prev,
                    asleep = asleep,
                    group = group,
                    awake = awake,
                    cache = cache,
                    warm = warm,
                    settings = settings,
                    stepSeconds = stepSec,
                    steps = steps,
                    points = points,
                    warned = Set.empty()
                }
            }
        }
}
