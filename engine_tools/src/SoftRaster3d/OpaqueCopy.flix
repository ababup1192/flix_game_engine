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
}
