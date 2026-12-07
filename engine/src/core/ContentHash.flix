// ContentHash — 値の中身（数の並び・字）から 64 bit の鍵を作る非暗号のハッシュ。描き手の表（Render3d.MeshTable・Render3d.TextureTable3d）が
// 形と絵を引く鍵の元で、引き当てた後は中身を比べて確かめる（違う中身が同じ鍵になることはありうる）。
// WhyNot: SHA-256 にしない — ブラウザ（wasm）では 2048 × 2048 の絵 1 枚で 60 ms を超え、読み込みのコマが止まる。表の鍵は確かめの道があるので 64 bit で足りる。
// WhyNot: ディスクやテープに残す鍵（DrawHash）に使わない — 確かめの道が無く、鍵が同じなら絵が同じ、を約束できない（DrawHash は SHA-256 のまま）。
pub mod ContentHash {
    import java.lang.Double
    import java.lang.Object
    import java.lang.ref.WeakReference

    /// 何も混ぜていない鍵。
    pub def start(): Int64 = -3750763034362895579i64

    /// 鍵 h へ 64 bit の語 word を 1 つ強く混ぜる（ShaderDoc の材質の鍵も同じ混ぜ方）。
    pub def combine(word: Int64, h: Int64): Int64 =
        finalize(Int64.bitwiseXor(h * 1099511628211i64, word))

    /// FNV-1a の 1 段（x 全体を 1 度に混ぜる）。散らしが弱いので、最後に finalize を通して使う。
    pub def fnv1aStep(h: Int64, x: Int64): Int64 = Int64.bitwiseXor(h, x) * 1099511628211i64

    /// murmur3 の finalizer（最後の数ビットまで散らす）。
    pub def finalize(h: Int64): Int64 =
        let a = Int64.bitwiseXor(h, Int64.logicalRightShift(dist = 33, h)) * -49064778989728563i64;
        let b = Int64.bitwiseXor(a, Int64.logicalRightShift(dist = 33, a)) * -4265267296055464877i64;
        Int64.bitwiseXor(b, Int64.logicalRightShift(dist = 33, b))

    /// 字 s（長さと UTF-16 の並び）を混ぜる。
    pub def combineString(s: String, h: Int64): Int64 =
        let n = String.length(s);
        String.foldLeft((acc, c) -> combine(Int32.toInt64(Char.toBmpCodePoint(c)), acc), combine(Int32.toInt64(n), h), s)

    /// 数の並び v（長さと値のビット）を混ぜる。
    pub def combineInt32s(v: Vector[Int32], h: Int64): Int64 =
        combine(int32Lanes(v, Vector.length(v), 0, lane0(), lane1()), h)

    /// 数の並び v（長さと値のビット）を混ぜる。
    pub def combineInt16s(v: Vector[Int16], h: Int64): Int64 =
        combine(int16Lanes(v, Vector.length(v), 0, lane0(), lane1()), h)

    /// 浮動小数の並び v（長さと値のビット。NaN は 1 つのビットにまとめ、-0.0 と 0.0 は分ける）を混ぜる。
    // WhyNot: -0.0 を 0.0 にそろえない — 中身の確かめ（java.util.Arrays.equals）が 2 つを違う値と見るので、鍵も分ける。
    pub def combineFloat64s(v: Vector[Float64], h: Int64): Int64 =
        combine(float64Lanes(v, Vector.length(v), 0, lane0(), lane1()), h)

    // ── 中身の比べ（鍵で引き当てた後の確かめ）──
    // WhyNot: Vector の == で比べない — Float64 の == は -0.0 と 0.0 を同じに・NaN を違うと見て、鍵（ビット）と食い違う。

    /// a と b が同じ並びか（同じ値の並びなら比べずに真）。
    pub def isSameInt32s(a: Vector[Int32], b: Vector[Int32]): Bool =
        isSameVector(a, b) or (Vector.length(a) == Vector.length(b) and sameInt32sFrom(a, b, Vector.length(a), 0))

    /// a と b が同じ並びか（同じ値の並びなら比べずに真）。
    pub def isSameInt16s(a: Vector[Int16], b: Vector[Int16]): Bool =
        isSameVector(a, b) or (Vector.length(a) == Vector.length(b) and sameInt16sFrom(a, b, Vector.length(a), 0))

    /// a と b のビットが同じ並びか（NaN は 1 つのビットにまとめ、-0.0 と 0.0 は分ける。同じ値の並びなら比べずに真）。
    pub def isSameFloat64s(a: Vector[Float64], b: Vector[Float64]): Bool =
        isSameVector(a, b) or (Vector.length(a) == Vector.length(b) and sameFloat64sFrom(a, b, Vector.length(a), 0))

    def isSameVector(a: Vector[t], b: Vector[t]): Bool =
        unsafe IO { new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object)) }

    def sameInt32sFrom(a: Vector[Int32], b: Vector[Int32], n: Int32, i: Int32): Bool =
        if (i >= n) true else if (Vector.get(i, a) != Vector.get(i, b)) false else sameInt32sFrom(a, b, n, i + 1)

    def sameInt16sFrom(a: Vector[Int16], b: Vector[Int16], n: Int32, i: Int32): Bool =
        if (i >= n) true else if (Vector.get(i, a) != Vector.get(i, b)) false else sameInt16sFrom(a, b, n, i + 1)

    def sameFloat64sFrom(a: Vector[Float64], b: Vector[Float64], n: Int32, i: Int32): Bool =
        if (i >= n) true
        else if (Double.doubleToLongBits(Vector.get(i, a)) != Double.doubleToLongBits(Vector.get(i, b))) false
        else sameFloat64sFrom(a, b, n, i + 1)

    /// 鍵の 16 進の字（いつも 16 字）。
    pub def toHex(h: Int64): String =
        List.range(0, 16) |> List.map(k -> {
            let digit = Int64.truncateToInt32(Int64.bitwiseAnd(Int64.logicalRightShift(dist = 60 - 4 * k, h), 15i64));
            Char.toString(String.charAt(digit, "0123456789abcdef"))
        }) |> String.flatten

    // ── 並びを 2 本の lane で混ぜる（1 語に掛け算 1 回・並びの終わりに 1 回だけ mix で強く混ぜる）──
    // 偶数番の値は lane l0・奇数番の値は lane l1 へ（32 bit の値は 2 つを 1 語に詰め、4 つずつ）。答えは 2 本と長さ n を 1 語にした物（呼ぶ側が mix で混ぜる）。
    // WhyNot: 1 値ずつ mix で混ぜない — 掛け算 3 回が前の答えを待つ鎖になり、JVM の 2048 × 2048 の絵で SHA-256（8.6 ms）より遅い（22.4 ms）。
    // WhyNot: 1 本の lane で混ぜない — 前の答えを待つ鎖が値の数だけ伸びる。2 本に分けると鎖が半分になる。
    // WhyNot: 配列を IO の中で引いて回さない — effect のある末尾再帰は続きの入れ物を返して回り、JIT されずに 1 値 100 ns を超える。Vector.get の純粋な再帰はただのループになる。
    // WhyNot: 2 本を組（タプル）で返さない — ループの終わりで 1 語にすれば組を作らずに済む。

    def lane0(): Int64 = -7046029254386353131i64

    def lane1(): Int64 = -4417276706812531889i64

    // WhyNot: Int64.rotateLeft・logicalRightShift を使わない — 引数の record（dist =）を呼ぶたびに作り、1 値の代金が 4 倍になる。
    def rotl29(x: Int64): Int64 = Int64.bitwiseOr(Int64.leftShift(x, 29), Int64.bitwiseAnd(Int64.rightShift(x, 35), 536870911i64))

    def rotl31(x: Int64): Int64 = Int64.bitwiseOr(Int64.leftShift(x, 31), Int64.bitwiseAnd(Int64.rightShift(x, 33), 2147483647i64))

    def pack2(hi: Int32, lo: Int32): Int64 =
        Int64.bitwiseOr(Int64.leftShift(Int32.toInt64(hi), 32), Int64.bitwiseAnd(Int32.toInt64(lo), 4294967295i64))

    def joinLanes(n: Int32, l0: Int64, l1: Int64): Int64 =
        Int64.bitwiseXor(Int64.bitwiseXor(l0, Int64.rotateLeft(dist = 17, l1)), Int32.toInt64(n))

    // 32 bit の値は 2 つを 1 語に詰めて混ぜる（4 つで 1 巡）。
    def int32Lanes(v: Vector[Int32], n: Int32, i: Int32, l0: Int64, l1: Int64): Int64 =
        if (i + 3 < n) int32Lanes(v, n, i + 4,
            rotl29(Int64.bitwiseXor(l0, pack2(Vector.get(i, v), Vector.get(i + 1, v))) * 1099511628211i64),
            rotl31(Int64.bitwiseXor(l1, pack2(Vector.get(i + 2, v), Vector.get(i + 3, v))) * 1099511628211i64))
        else if (i + 1 < n) int32Lanes(v, n, i + 2,
            rotl29(Int64.bitwiseXor(l0, Int32.toInt64(Vector.get(i, v))) * 1099511628211i64),
            rotl31(Int64.bitwiseXor(l1, Int32.toInt64(Vector.get(i + 1, v))) * 1099511628211i64))
        else if (i < n) joinLanes(n, Int64.bitwiseXor(l0, Int32.toInt64(Vector.get(i, v))) * 1099511628211i64, l1)
        else joinLanes(n, l0, l1)

    def int16Lanes(v: Vector[Int16], n: Int32, i: Int32, l0: Int64, l1: Int64): Int64 =
        if (i + 1 < n) int16Lanes(v, n, i + 2,
            rotl29(Int64.bitwiseXor(l0, Int16.toInt64(Vector.get(i, v))) * 1099511628211i64),
            rotl31(Int64.bitwiseXor(l1, Int16.toInt64(Vector.get(i + 1, v))) * 1099511628211i64))
        else if (i < n) joinLanes(n, Int64.bitwiseXor(l0, Int16.toInt64(Vector.get(i, v))) * 1099511628211i64, l1)
        else joinLanes(n, l0, l1)

    def float64Lanes(v: Vector[Float64], n: Int32, i: Int32, l0: Int64, l1: Int64): Int64 =
        if (i + 1 < n) float64Lanes(v, n, i + 2,
            rotl29(Int64.bitwiseXor(l0, Double.doubleToLongBits(Vector.get(i, v))) * 1099511628211i64),
            rotl31(Int64.bitwiseXor(l1, Double.doubleToLongBits(Vector.get(i + 1, v))) * 1099511628211i64))
        else if (i < n) joinLanes(n, Int64.bitwiseXor(l0, Double.doubleToLongBits(Vector.get(i, v))) * 1099511628211i64, l1)
        else joinLanes(n, l0, l1)
}
