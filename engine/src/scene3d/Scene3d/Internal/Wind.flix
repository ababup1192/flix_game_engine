// Scene3d.Internal.Wind — 材質の風（Scene3d.withWind）の、描き手へ渡す値の並びと式の中身。

/// 風の値の中身。ゲームは呼ばない（Scene3d.withWind・windOffsetAt を使う）。
pub mod Scene3d.Internal.Wind {

    /// 描き手へ渡す風の値 8 つ: (向きの x, 向きの z, strength, frequency, 1 / wavelength, 1 / h, 頂点の色の R を重みにするか, 0)。
    /// 向きは長さ 1 に直す（長さ 0 なら 0 のまま）。wavelength が 0 以下なら 1 / wavelength は 0・VertexColorRed の 1 / h は 0。
    /// GL・WebGPU の uniform と CPU の描き手（Scene3d.windOffsetAt）が同じ値を使う。
    pub def valuesOf(w: Scene3d.Wind): Vector[Float64] =
        let len = Num.sqrt(w#direction#x * w#direction#x + w#direction#y * w#direction#y);
        let (dx, dz) = if (len > 0.0) (w#direction#x / len, w#direction#y / len) else (0.0, 0.0);
        let invWave = if (w#wavelength > 0.0) 1.0 / w#wavelength else 0.0;
        let (invHeight, colorWeight) = match w#weight {
            case Scene3d.WindWeight.Height(h)      => (if (h > 0.0) 1.0 / h else 0.0, 0.0)
            case Scene3d.WindWeight.VertexColorRed => (0.0, 1.0)
        };
        Vector#{ dx, dz, w#strength, w#frequency, invWave, invHeight, colorWeight, 0.0 }

    /// 描き手が uWindWave・uWindShape に入れる値（valuesOf の 8 つ・風の無い材質は 0 が 8 つ）。値の違う材質を 1 回の draw に混ぜない比べにも使う。
    pub def uniformOf(m: Scene3d.MaterialFields): Vector[Float64] = match Scene3d.windOfFields(m) {
        case Some(w) => valuesOf(w)
        case None    => Vector.repeat(8, 0.0)
    }

    /// Scene3d.windOffsetAt を valuesOf の 8 つの値で求める（GPU の r3d_windOffset と同じ式）。
    pub def offsetOfValues(v: Vector[Float64], local: Vec3.Vec3, world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3 =
        let at = (i: Int32) -> Vector.get(i, v);
        let (dx, dz, strength, frequency, invWave, invHeight, colorWeight) = (at(0), at(1), at(2), at(3), at(4), at(5), at(6));
        let clamp01 = (x: Float64) -> Float64.max(0.0, Float64.min(1.0, x));
        let heightWeight = clamp01(local#y * invHeight);
        let k = heightWeight + (clamp01(vertexColorRed) - heightWeight) * colorWeight;
        let phase = 2.0 * Num.pi() * (frequency * time - (world#x * dx + world#z * dz) * invWave);
        let s = strength * k * Num.sin(phase);
        Vec3.v3(dx * s, 0.0, dz * s)
}
