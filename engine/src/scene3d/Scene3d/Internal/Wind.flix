// Scene3d.Internal.Wind — 材質の頂点の変形（Scene3d.withWind・withWaves）の、描き手へ渡す値の並びと式の中身。

/// 頂点の変形の値の中身。ゲームは呼ばない（Scene3d.withWind・windOffsetAt・withWaves・waveOffsetAt を使う）。
/// 描き手へ渡す値はどちらの種類も 8 つ（GL の uWindWave・uWindShape・WebGPU の r3dDraw の 12〜19 番）で、8 つ目が種類（0 = 風・1 = 波）。
pub mod Scene3d.Internal.Wind {

    /// 描き手へ渡す風の値 8 つ: (向きの x, 向きの z, strength, frequency, 1 / wavelength, 1 / h, 頂点の色の R を重みにするか, 0)。
    /// 向きは長さ 1 に直す（長さ 0 なら 0 のまま）。wavelength が 0 以下なら 1 / wavelength は 0・VertexColorRed の 1 / h は 0。
    /// GL・WebGPU の uniform と CPU の描き手（Scene3d.windOffsetAt）が同じ値を使う。
    pub def valuesOf(w: Scene3d.Wind): Vector[Float64] =
        let (dx, dz) = unitOf(w#direction);
        let invWave = if (w#wavelength > 0.0) 1.0 / w#wavelength else 0.0;
        let (invHeight, colorWeight) = match w#weight {
            case Scene3d.WindWeight.Height(h)      => (if (h > 0.0) 1.0 / h else 0.0, 0.0)
            case Scene3d.WindWeight.VertexColorRed => (0.0, 1.0)
        };
        Vector#{ dx, dz, w#strength, w#frequency, invWave, invHeight, colorWeight, 0.0 }

    /// 描き手へ渡す波の値 8 つ: (向きの x, 向きの z, amplitude, wavelength, speed, choppiness, 頂点の色の R を重みにするか, 1)。
    /// 向きは長さ 1 に直す。向きの長さか wavelength が 0 以下なら amplitude を 0 にして揺らさない（wavelength は 1 にして 0 で割らない）。
    pub def waveValuesOf(w: Scene3d.Waves): Vector[Float64] =
        let (dx, dz) = unitOf(w#direction);
        let still = (dx == 0.0 and dz == 0.0) or not (w#wavelength > 0.0);
        Vector#{ dx, dz, if (still) 0.0 else w#amplitude, if (still) 1.0 else w#wavelength, w#speed, w#choppiness, if (w#vertexColorWeight) 1.0 else 0.0, 1.0 }

    def unitOf(d: Vec2.Vec2): (Float64, Float64) =
        let len = Num.sqrt(d#x * d#x + d#y * d#y);
        if (len > 0.0) (d#x / len, d#y / len) else (0.0, 0.0)

    /// 動きは風・波と同じ頂点処理の uniform を使う。式の異なる群れは別のプログラムにする。
    pub def withMotion(frame: MultiMesh3d.Internal.Motion.Frame, m: Scene3d.Material3d): Scene3d.Material3d =
        Scene3d.MaterialData.MaterialData({worldPositionOffset=Some(Scene3d.WorldPositionOffset.Motion(frame)) | Scene3d.materialFieldsOf(m)})

    pub def motionOf(m: Scene3d.MaterialFields): Option[MultiMesh3d.Internal.Motion.Frame] = match m#worldPositionOffset {
        case Some(Scene3d.WorldPositionOffset.Motion(frame)) => Some(frame)
        case _ => None
    }

    /// 描き手が uWindWave・uWindShape に入れる値。値の違う材質を 1 回の draw に混ぜない比べにも使う。
    pub def uniformOf(m: Scene3d.MaterialFields): Vector[Float64] = match m#worldPositionOffset {
        case Some(Scene3d.WorldPositionOffset.Wind(w))  => valuesOf(w)
        case Some(Scene3d.WorldPositionOffset.Waves(w)) => waveValuesOf(w)
        case Some(Scene3d.WorldPositionOffset.Motion(f)) => Vector#{f#time,f#control#x,f#control#y,f#control#z,0.0,0.0,0.0,2.0}
        case None                                       => Vector.repeat(8, 0.0)
    }

    /// 頂点シェーダーが world の頂点を動かす材質か（風か波。描き手は頂点を動かす版のプログラムで描き、StaticBatch でつながない）。
    /// 頂点を動かした量（ShaderDoc の PositionOffset）を読む材質も真（動かす量 0 の枠で同じ版で描き、その版の頂点シェーダーだけが動かした量の varying を出す）。
    pub def isOffset(m: Scene3d.MaterialFields): Bool = Option.nonEmpty(m#worldPositionOffset) or force m#readsOffset

    /// 値の並び v が波の値か（8 つ目が種類）。
    pub def isWaves(v: Vector[Float64]): Bool = Vector.get(7, v) == 1.0

    /// 1 本の波の比（一番長い波に対する、向きの回す角（度）・波長の比・とがりの比）。4 本を重ねる。GPU の頂点シェーダーも同じ表から字を作る。
    // WhyNot: 波長の比を整数比にしない — 4 本の繰り返しが揃って同じ模様が大きな格子に見える。向きも左右に振り分け、1 方向へ流れる縞にしない。
    pub def waveRows(): List[{ turn = Float64, length = Float64, steep = Float64 }] =
        { turn = 0.0, length = 1.0, steep = 0.9 } :: { turn = 42.337, length = 0.61, steep = 0.6 } ::
        { turn = 100.222, length = 0.37, steep = 0.45 } :: { turn = -43.493, length = 0.23, steep = 0.3 } :: Nil

    /// 重力の加速度（深い海の波の速さ √(g / k) の g。長さ 1 を 1 m とした値）。
    pub def gravity(): Float64 = 9.8

    /// 波の値 v（waveValuesOf）の 1 本 row の、world の点 (px, pz)・時刻 time での (向きの x, 向きの z, 高さ a, とがり k × a, 位相)。
    /// k = 2π / (wavelength × length)・k × a = 2π × amplitude / wavelength × steep・位相 = k × (向き · p − √(g / k) × speed × time)。
    def waveTermOf(v: Vector[Float64], row: { turn = Float64, length = Float64, steep = Float64 }, px: Float64, pz: Float64, time: Float64): (Float64, Float64, Float64, Float64, Float64) =
        let at = (i: Int32) -> Vector.get(i, v);
        let angle = row#turn * Num.pi() / 180.0;
        let (c, s) = (Num.cos(angle), Num.sin(angle));
        let (dx, dz) = (at(0) * c - at(1) * s, at(0) * s + at(1) * c);
        let k = Num.tau() / (at(3) * row#length);
        let steep = Num.tau() * at(2) / at(3) * row#steep;
        let phase = k * (dx * px + dz * pz - Num.sqrt(gravity() / k) * at(4) * time);
        (dx, dz, steep / k, steep, phase)

    /// 揺れの重み（頂点の色の R を重みにするなら clamp01(R)・ほかは 1）。
    def weightOf(v: Vector[Float64], vertexColorRed: Float64): Float64 =
        if (Vector.get(6, v) > 0.5) Float64.max(0.0, Float64.min(1.0, vertexColorRed)) else 1.0

    /// Scene3d.waveOffsetAt を waveValuesOf の 8 つの値で求める（GPU の r3d_waveOffset と同じ式）。
    /// 1 本ごとに (chop × 向きの x × a × cos 位相, a × sin 位相, chop × 向きの z × a × cos 位相) を足し、重みを掛ける。
    pub def waveOffsetOfValues(v: Vector[Float64], world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3 =
        let chop = Vector.get(5, v);
        let weight = weightOf(v, vertexColorRed);
        let sum = waveRows() |> List.foldLeft((acc, row) -> {
            let (dx, dz, a, _, phase) = waveTermOf(v, row, world#x, world#z, time);
            let (cs, sn) = (Num.cos(phase), Num.sin(phase));
            Vec3.add(acc, Vec3.v3(chop * dx * a * cs, a * sn, chop * dz * a * cs))
        }, Vec3.zero());
        Vec3.mul(sum, weight)

    /// 波の面の法線（長さ 1。GPU の r3d_waveNormal と同じ式）。x 方向と z 方向の接線を 1 本ずつ足し、外積で出す。
    pub def waveNormalOfValues(v: Vector[Float64], world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3 =
        let chop = Vector.get(5, v);
        let weight = weightOf(v, vertexColorRed);
        let (tangent, binormal) = waveRows() |> List.foldLeft((acc, row) -> {
            let (t, b) = acc;
            let (dx, dz, _, steep, phase) = waveTermOf(v, row, world#x, world#z, time);
            let (cs, sn) = (Num.cos(phase), Num.sin(phase) * chop);
            let ks = steep * weight;
            (Vec3.add(t, Vec3.v3(0.0 - dx * dx * ks * sn, dx * ks * cs, 0.0 - dx * dz * ks * sn)),
             Vec3.add(b, Vec3.v3(0.0 - dx * dz * ks * sn, dz * ks * cs, 0.0 - dz * dz * ks * sn)))
        }, (Vec3.v3(1.0, 0.0, 0.0), Vec3.v3(0.0, 0.0, 1.0)));
        Vec3.normalized(Vec3.cross(binormal, tangent))

    /// 頂点を動かす量を値の並び v（uniformOf の 8 つ）で求める（種類で風と波を選ぶ）。
    pub def offsetOfAny(v: Vector[Float64], local: Vec3.Vec3, world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3 =
        if (isWaves(v)) waveOffsetOfValues(v, world, vertexColorRed, time) else offsetOfValues(v, local, world, vertexColorRed, time)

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
