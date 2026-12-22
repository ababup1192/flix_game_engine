// SoftRaster3d.OpaqueCopy — 不透明の物を描き終えた層の色と奥行きから、不透明の写し（葉 SceneColor・SceneDepthDifference の元の 1 枚）を作る。
// rgb = 場面の色・a = 目からの直線の距離（奥に何も無い画素は 65504）。GL と WebGPU の写しの pass（Render3d.OpaqueCopyPass）と同じ値で、
// 行は GL の絵と同じく下が 0（層の行 y は 高さ − 1 − y へ置く）。値は half に丸める。距離の式は Scene3d.Internal.OpaqueCopy の 1 か所。
pub mod SoftRaster3d.OpaqueCopy {
    /// 層（lw × lh）の写し。color = 1 画素に r, g, b, α の 4 つ（行は上が 0・切らない）・depth = NDC の奥行き（−1..1。何も覆わない画素は 2）・
    /// projection = 射影の行列の [0][0]・[1][1]・[2][2]・[3][2]・[2][0]・[2][1]（GL の列の並び。後ろの 2 つはレンズシフト）の 6 つ・clampColor = 色を 0..1 に切るか（8bit の描き先は 1 で頭打ち）・eachRow = 行 0..lh−1 を並べて回す口（SoftRaster3d の forEachRow）。
    pub def build(lw: Int32, lh: Int32, color: Array[Float64, Global], depth: Array[Float64, Global],
                  projection: Vector[Float64], clampColor: Bool,
                  eachRow: (Int32 -> Unit \ IO) -> Unit \ IO): ShaderEval.HdrTexture \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let halves: Array[Float32, Global] = Array.repeat(Global, lw * lh * 4, 0.0f32);
        let (p00, p11, p22, p32) = (Vector.get(0, projection), Vector.get(1, projection), Vector.get(2, projection), Vector.get(3, projection));
        let (p20, p21) = (Vector.get(4, projection), Vector.get(5, projection));
        let fw = Int32.toFloat64(lw);
        let fh = Int32.toFloat64(lh);
        let half = (v: Float64) -> Float64.truncateToFloat32(ShaderEval.roundToHalf(v));
        let keep = (v: Float64) -> if (clampColor) Num.clamp01(v) else v;
        let rowOf = (y: Int32) -> unsafe { Read[Global], Write[Global] } as IO {
            let ndcY = 1.0 - (Int32.toFloat64(y) + 0.5) / fh * 2.0;
            let out = (lh - 1 - y) * lw;
            List.range(0, lw) |> List.forEach(x -> {
                let i = y * lw + x;
                let o = (out + x) * 4;
                let ndcX = (Int32.toFloat64(x) + 0.5) / fw * 2.0 - 1.0;
                Array.put(half(keep(Array.get(i * 4, color))), o, halves);
                Array.put(half(keep(Array.get(i * 4 + 1, color))), o + 1, halves);
                Array.put(half(keep(Array.get(i * 4 + 2, color))), o + 2, halves);
                Array.put(half(Scene3d.Internal.OpaqueCopy.distanceOf(p00, p11, p22, p32, p20, p21, ndcX, ndcY, (Array.get(i, depth) + 1.0) / 2.0)), o + 3, halves)
            })
        };
        eachRow(rowOf);
        ShaderEval.hdrTextureOfHalves(lw, lh, Array.toVector(halves))
    }

    /// 写し copy の色のmipの段 1 から先（段の順）。式は Render3d.OpaqueCopyPass.downsampleFragment と同じ（a = −（物のある割合）・rgb は画面の値 × その割合）。eachRow = (行の数, 行ごとの仕事) を回す口。
    pub def mipsOf(copy: ShaderEval.HdrTexture, eachRow: (Int32, Int32 -> Unit \ IO) -> Unit \ IO): Vector[ShaderEval.HdrTexture] \ IO =
        let topLevel = ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(ShaderEval.hdrWidthOf(copy), ShaderEval.hdrHeightOf(copy));
        let (_, levels) = List.range(0, topLevel) |> List.foldLeft((acc, _) -> {
            let (above, made) = acc;
            let next = halved(above, eachRow);
            (next, next :: made)
        }, (copy, Nil));
        List.toVector(List.reverse(levels))

    def halved(above: ShaderEval.HdrTexture, eachRow: (Int32, Int32 -> Unit \ IO) -> Unit \ IO): ShaderEval.HdrTexture \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (w, h) = (ShaderEval.hdrWidthOf(above), ShaderEval.hdrHeightOf(above));
        let (lw, lh) = (Int32.max(1, w / 2), Int32.max(1, h / 2));
        let halves: Array[Float32, Global] = Array.repeat(Global, lw * lh * 4, 1.0f32);
        let along = (q: Int32, n: Int32, m: Int32) -> (Int32.toFloat64(q) + 0.5) * Int32.toFloat64(n) / Int32.toFloat64(m) - 0.5;
        let floorOf = (v: Float64) -> Float64.tryToInt32(Float64.floor(v)) |> Option.getWithDefault(0);
        let inside = (i: Int32, n: Int32) -> Int32.max(0, Int32.min(n - 1, i));
        let rowOf = (y: Int32) -> unsafe { Read[Global], Write[Global] } as IO {
            let sy = along(y, h, lh);
            let fy = sy - Float64.floor(sy);
            let (y0, y1) = (inside(floorOf(sy), h) * w, inside(floorOf(sy) + 1, h) * w);
            List.range(0, lw) |> List.forEach(x -> {
                let sx = along(x, w, lw);
                let fx = sx - Float64.floor(sx);
                let (x0, x1) = (inside(floorOf(sx), w), inside(floorOf(sx) + 1, w));
                let coverOf = (i: Int32) -> { let a = ShaderEval.hdrChannelOf(above, i * 4 + 3); if (a >= 60000.0) 0.0 else if (a > 0.0) 1.0 else -a };
                let (a, b, c, d) = (y0 + x0, y0 + x1, y1 + x0, y1 + x1);
                let (ka, kb, kc, kd) = (coverOf(a), coverOf(b), coverOf(c), coverOf(d));
                let (wa, wb, wc, wd) = (ka * (1.0 - fx) * (1.0 - fy), kb * fx * (1.0 - fy), kc * (1.0 - fx) * fy, kd * fx * fy);
                let total = wa + wb + wc + wd;
                let put = (chan: Int32, v: Float64) -> Array.put(Float64.truncateToFloat32(ShaderEval.roundToHalf(v)), (y * lw + x) * 4 + chan, halves);
                List.range(0, 3) |> List.forEach(chan -> {
                    let light = (i: Int32, cover: Float64) -> Texture3d.srgbToLinear(ShaderEval.hdrChannelOf(above, i * 4 + chan) / Float64.max(cover, 0.0001));
                    let sum = light(a, ka) * wa + light(b, kb) * wb + light(c, kc) * wc + light(d, kd) * wd;
                    put(chan, Texture3d.linearToSrgb(sum / Float64.max(total, 0.0001)) * total)
                });
                put(3, -total)
            })
        };
        eachRow(lh, rowOf);
        ShaderEval.hdrTextureOfHalves(lw, lh, Array.toVector(halves))
    }
}
