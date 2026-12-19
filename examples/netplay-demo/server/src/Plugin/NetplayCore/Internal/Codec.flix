// Plugin.NetplayCore.Internal.Codec — TeaVM Wasm 互換の純 Flix ビッグエンディアンバイナリ読み書き。
// Java 依存は java.lang.Double のみ。
pub mod Plugin.NetplayCore.Internal.Codec {
    import java.lang.Double

    pub def protocolVersion(): Int8 = 1i8
    pub def tagSnapshot(): Int8 = 1i8
    pub def tagBatch(): Int8 = 2i8
    pub def tagUplink(): Int8 = 3i8

    pub def isFinite(x: Float64): Bool =
        not Double.isNaN(x) and not Double.isInfinite(x)

    pub def byteOf(v: Int32): Int8 =
        let u = Int32.bitwiseAnd(v, 255);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    pub def byteOf64(v: Int64): Int8 =
        let u = Int64.tryToInt32(Int64.bitwiseAnd(v, 255i64)) |> Option.getWithDefault(0);
        Int32.tryToInt8(if (u >= 128) u - 256 else u) |> Option.getWithDefault(0i8)

    pub def writeI32(v: Int32, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        Array.put(byteOf(Int32.logicalRightShift(dist = 24, v)), pos, buf);
        Array.put(byteOf(Int32.logicalRightShift(dist = 16, v)), pos + 1, buf);
        Array.put(byteOf(Int32.logicalRightShift(dist = 8, v)), pos + 2, buf);
        Array.put(byteOf(v), pos + 3, buf);
        pos + 4

    pub def writeI64(v: Int64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        Array.put(byteOf64(Int64.logicalRightShift(dist = 56, v)), pos, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 48, v)), pos + 1, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 40, v)), pos + 2, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 32, v)), pos + 3, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 24, v)), pos + 4, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 16, v)), pos + 5, buf);
        Array.put(byteOf64(Int64.logicalRightShift(dist = 8, v)), pos + 6, buf);
        Array.put(byteOf64(v), pos + 7, buf);
        pos + 8

    pub def writeF64(x: Float64, buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        writeI64(Double.doubleToLongBits(x + 0.0), buf, pos)

    pub def writeBytesRaw(src: Vector[Int8], buf: Array[Int8, r], pos: Int32): Int32 \ Write[r] =
        let n = Vector.length(src);
        def loop(i: Int32): Unit \ Write[r] = {
            if (i >= n) ()
            else {
                Array.put(Vector.get(i, src), pos + i, buf);
                loop(i + 1)
            }
        };
        loop(0);
        pos + n

    pub def ubyteAt(i: Int32, bs: Vector[Int8]): Int32 =
        let b = Int8.toInt32(Vector.get(i, bs));
        if (b < 0) b + 256 else b

    pub def readI32(pos: Int32, bs: Vector[Int8]): Result[String, (Int32, Int32)] =
        if (pos < 0 or pos > Vector.length(bs) - 4) Err("unexpected EOF reading Int32")
        else {
            let v = Int32.bitwiseOr(
                Int32.bitwiseOr(Int32.leftShift(ubyteAt(pos, bs), 24), Int32.leftShift(ubyteAt(pos + 1, bs), 16)),
                Int32.bitwiseOr(Int32.leftShift(ubyteAt(pos + 2, bs), 8), ubyteAt(pos + 3, bs))
            );
            Ok((v, pos + 4))
        }

    pub def readI64(pos: Int32, bs: Vector[Int8]): Result[String, (Int64, Int32)] =
        forM ((hi, p1) <- readI32(pos, bs);
              (lo, p2) <- readI32(p1, bs)) yield {
            let hi64 = Int64.leftShift(Int32.toInt64(hi), 32);
            let lo64 = Int64.bitwiseAnd(Int32.toInt64(lo), 4294967295i64);
            (Int64.bitwiseOr(hi64, lo64), p2)
        }

    pub def readF64(pos: Int32, bs: Vector[Int8]): Result[String, (Float64, Int32)] =
        forM ((bits, p1) <- readI64(pos, bs)) yield (Double.longBitsToDouble(bits), p1)

    pub def readSlice(len: Int32, pos: Int32, bs: Vector[Int8]): Result[String, (Vector[Int8], Int32)] =
        if (len < 0 or pos < 0 or pos > Vector.length(bs) or len > Vector.length(bs) - pos) Err("invalid slice length")
        else Ok(region rc {
            let out = Array.repeat(rc, len, 0i8);
            def loop(i: Int32): Unit \ Write[rc] = {
                if (i >= len) ()
                else {
                    Array.put(Vector.get(pos + i, bs), i, out);
                    loop(i + 1)
                }
            };
            loop(0);
            (Array.toVector(out), pos + len)
        })
}
