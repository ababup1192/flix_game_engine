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
        let s = pcg(seed);
        let left = pcg(ix + s);
        let right = pcg(ix + 1 + s);
        let top = mix(toUnit(pcg(iy + left)), toUnit(pcg(iy + right)), tx);
        let bottom = mix(toUnit(pcg(iy + 1 + left)), toUnit(pcg(iy + 1 + right)), tx);
        mix(top, bottom, ty)

    /// value を octaves 枚（1 以上）重ねた noise（0..1）。1 枚ごとに座標を 2 倍・強さを半分にし、強さの合計で割って 0..1 に収める。
    /// 枚ごとに seed を 1 ずつずらす。octaves が 1 未満なら 1 枚。
    /// 重ねるほど値は 0.5 付近に寄る。色を段に分ける時は、使う側で値を広げ直す（端の色が出にくい）。
    pub def fbm(x: Float64, y: Float64, octaves: Int32, seed: Int32): Float64 =
        fbmLoop(x, y, Int32.max(1, octaves), seed, 0, 1.0, 0.0, 0.0)

    /// fbm の 1 枚ずつの足し込み（i 枚目・scale = 2^i・sum = 重ねた値・norm = 強さの合計）。
    def fbmLoop(x: Float64, y: Float64, octaves: Int32, seed: Int32, i: Int32, scale: Float64, sum: Float64, norm: Float64): Float64 =
        if (i >= octaves) sum / norm
        else {
            let amp = 1.0 / scale;
            fbmLoop(x, y, octaves, seed, i + 1, scale * 2.0, sum + amp * value(x * scale, y * scale, seed + i), norm + amp)
        }

    /// 周期つきの value（0..1）。格子の番号を period（横・縦の格子の数・1 未満は 1）で折り返して hash に渡すので、
    /// x と x + period#x（y も同じ）が同じ値になり、敷き詰めても・横に流しても継ぎ目が出ない。負の座標も同じ周期で数える。
    /// 0 <= x < period#x の範囲では value と同じ値。x + period#x は浮動小数の丸めで最下位ビットが揃わない事がある（格子の上や 2 の冪の刻みでは揃う）。
    /// ShaderDoc の fbmTile の period と同じ意味（GPU 側は別の hash なので値は一致しない）。
    pub def valueTile(x: Float64, y: Float64, period: {x = Int32, y = Int32}, seed: Int32): Float64 =
        valueWrapped(x, y, Int32.max(1, period#x), Int32.max(1, period#y), seed)

    /// valueTile を octaves 枚（1 以上）重ねた周期つきの fbm（0..1）。fbm と同じく枚ごとに座標を 2 倍・強さを半分・seed を 1 ずつずらし、
    /// 枚ごとに周期も 2 倍にするので、どの枚も x と x + period#x で巡る。period が 2^(octaves−1) 倍して Int32 に収まる大きさで使う。
    /// 0 <= x < period#x の範囲では fbm と同じ値。
    pub def fbmTile(x: Float64, y: Float64, octaves: Int32, period: {x = Int32, y = Int32}, seed: Int32): Float64 =
        fbmTileLoop(x, y, Int32.max(1, octaves), Int32.max(1, period#x), Int32.max(1, period#y), seed, 0, 1.0, 1, 0.0, 0.0)

    /// fbmTile の 1 枚ずつの足し込み（cells = 2^i・px・py は 1 枚目の周期）。
    def fbmTileLoop(x: Float64, y: Float64, octaves: Int32, px: Int32, py: Int32, seed: Int32, i: Int32, scale: Float64, cells: Int32, sum: Float64, norm: Float64): Float64 =
        if (i >= octaves) sum / norm
        else {
            let amp = 1.0 / scale;
            fbmTileLoop(x, y, octaves, px, py, seed, i + 1, scale * 2.0, cells * 2,
                        sum + amp * valueWrapped(x * scale, y * scale, px * cells, py * cells, seed + i), norm + amp)
        }

    /// 周期（px・py は 1 以上）で格子の番号を折り返す value。
    def valueWrapped(x: Float64, y: Float64, px: Int32, py: Int32, seed: Int32): Float64 =
        let fx0 = Float64.floor(x);
        let fy0 = Float64.floor(y);
        let ix = Int32.modulo(toCell(fx0), px);
        let iy = Int32.modulo(toCell(fy0), py);
        let ix1 = Int32.modulo(ix + 1, px);
        let iy1 = Int32.modulo(iy + 1, py);
        let tx = fade(x - fx0);
        let ty = fade(y - fy0);
        let s = pcg(seed);
        let left = pcg(ix + s);
        let right = pcg(ix1 + s);
        let top = mix(toUnit(pcg(iy + left)), toUnit(pcg(iy + right)), tx);
        let bottom = mix(toUnit(pcg(iy1 + left)), toUnit(pcg(iy1 + right)), tx);
        mix(top, bottom, ty)

    /// セル状のノイズ（0..1）。各セルに 1 つ置いた点のうち、一番近い点までの距離（1 を超えたら 1）。点の上で 0・セルの境で大きい。
    pub def worley(x: Float64, y: Float64, seed: Int32): Float64 =
        Float64.min(1.0, PortableMath.sqrt(worleyLoop(x, y, toCell(x), toCell(y), seed, 0, 4.0)))

    /// worley の隣 9 セルの走査（i = 0〜8 が左上から右下。best = ここまでの距離の 2 乗の最小）。
    def worleyLoop(x: Float64, y: Float64, cx: Int32, cy: Int32, seed: Int32, i: Int32, best: Float64): Float64 =
        if (i >= 9) best
        else {
            let gx = cx + Int32.remainder(i, 3) - 1;
            let gy = cy + i / 3 - 1;
            let dx = Int32.toFloat64(gx) + hash2Unit(gx, gy, seed) - x;
            let dy = Int32.toFloat64(gy) + hash2Unit(gx, gy, Int32.bitwiseXor(seed, 0x5bd1e995)) - y;
            worleyLoop(x, y, cx, cy, seed, i + 1, Float64.min(best, dx * dx + dy * dy))
        }

    /// 格子の番号（floor した値。Int32 に収まらない座標は 0）。
    /// WhyNot: tryToInt32 の Option を使わない — 画素ごとに通り、ブラウザ版（wasm）では Option の割り当てが時間に出る。NaN は比較が偽で 0。
    def toCell(v: Float64): Int32 = Num.floorInt(v)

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
