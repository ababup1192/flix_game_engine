/// Noise — 2D の画素の道具。コードで絵を作る時の、むらのある値（地形・霧・石肌）を返す CPU の noise。
/// Scene3d.NormalMap・SfxSynth.noise（音）・ShaderEval の noise（GPU 側の式）とは別の物。
/// 整数の hash（PCG）と float の四則・floor・sqrt だけで書くので、PC（JVM）とブラウザ（wasm）で同じ値になる。
/// WhyNot: ShaderEval の `fract(sin(x) * 43758.5)` の hash を使わない — sin が JVM と wasm で最下位ビットずれる。
/// WhyNot: GPU のシェーダーと同じ値は求めない — GPU の noise は別の式で、そろえると整数 hash を捨てることになる。
/// 座標は Int32 に収まる範囲（±2^31 未満）で使う。
pub mod Noise {

    /// 格子点 (x, y) と seed から決まる 32 bit の hash（PCG）。同じ入力は PC でもブラウザでも同じ値。
    pub def hash2(x: Int32, y: Int32, seed: Int32): Int32 =
        pcg(y + pcg(x + pcg(seed)))

    /// hash2 を 0 以上 1 未満の値にしたもの（下 8 bit を捨てた 24 bit を 2^24 で割る）。画素ごとのばらつきの元。
    pub def hash2Unit(x: Int32, y: Int32, seed: Int32): Float64 =
        toUnit(hash2(x, y, seed))

    /// 値のノイズ（0..1）。整数の格子点に hash2Unit の値を置き、間を 3x²−2x³ のなめらかな重みでつなぐ。
    /// 格子点の上ではその点の hash2Unit そのものになる。
    pub def value(x: Float64, y: Float64, seed: Int32): Float64 =
        let fx0 = Float64.floor(x);
        let fy0 = Float64.floor(y);
        let ix = toCell(fx0);
        let iy = toCell(fy0);
        let tx = fade(x - fx0);
        let ty = fade(y - fy0);
        let top = mix(hash2Unit(ix, iy, seed), hash2Unit(ix + 1, iy, seed), tx);
        let bottom = mix(hash2Unit(ix, iy + 1, seed), hash2Unit(ix + 1, iy + 1, seed), tx);
        mix(top, bottom, ty)

    /// value を octaves 枚（1 以上）重ねた noise（0..1）。1 枚ごとに座標を 2 倍・強さを半分にし、強さの合計で割って 0..1 に収める。
    /// 枚ごとに seed を 1 ずつずらす。octaves が 1 未満なら 1 枚。
    pub def fbm(x: Float64, y: Float64, octaves: Int32, seed: Int32): Float64 =
        let (sum, norm, _) = List.range(0, Int32.max(1, octaves))
            |> List.foldLeft(((acc, i) -> {
                let (s, n, scale) = acc;
                let amp = 1.0 / scale;
                (s + amp * value(x * scale, y * scale, seed + i), n + amp, scale * 2.0)
            }), (0.0, 0.0, 1.0));
        sum / norm

    /// セル状のノイズ（0..1）。各セルに 1 つ置いた点のうち、一番近い点までの距離（1 を超えたら 1）。点の上で 0・セルの境で大きい。
    pub def worley(x: Float64, y: Float64, seed: Int32): Float64 =
        let cx = toCell(x);
        let cy = toCell(y);
        let nearest = neighborOffsets()
            |> List.foldLeft((best, offset) -> {
                let (ox, oy) = offset;
                let gx = cx + ox;
                let gy = cy + oy;
                let dx = Int32.toFloat64(gx) + hash2Unit(gx, gy, seed) - x;
                let dy = Int32.toFloat64(gy) + hash2Unit(gx, gy, Int32.bitwiseXor(seed, 0x5bd1e995)) - y;
                Float64.min(best, dx * dx + dy * dy)
            }, 4.0);
        Float64.min(1.0, PortableMath.sqrt(nearest))

    /// 格子の番号（floor した値。Int32 に収まらない座標は 0）。
    def toCell(v: Float64): Int32 = Float64.tryToInt32(Float64.floor(v)) |> Option.getWithDefault(0)

    def neighborOffsets(): List[(Int32, Int32)] =
        (-1, -1) :: (0, -1) :: (1, -1) :: (-1, 0) :: (0, 0) :: (1, 0) :: (-1, 1) :: (0, 1) :: (1, 1) :: Nil

    /// PCG の出力段（O'Neill の pcg_hash）。Int32 の掛け算はあふれて丸まるので、JVM と wasm で同じビットになる。
    def pcg(v: Int32): Int32 =
        let state = v * 747796405 + -1403630843;
        let shift = Int32.logicalRightShift(dist = 28, state) + 4;
        let word = Int32.bitwiseXor(Int32.logicalRightShift(dist = shift, state), state) * 277803737;
        Int32.bitwiseXor(Int32.logicalRightShift(dist = 22, word), word)

    def toUnit(h: Int32): Float64 =
        Int32.toFloat64(Int32.logicalRightShift(dist = 8, h)) / 16777216.0

    def fade(t: Float64): Float64 = t * t * (3.0 - 2.0 * t)

    def mix(a: Float64, b: Float64, t: Float64): Float64 = a + (b - a) * t
}
