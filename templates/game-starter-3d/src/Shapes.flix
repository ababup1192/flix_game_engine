// WhyNot: 座標の決まりを変えない。左手系・Y = 上・1 単位 = 1 m。
mod Shapes {
    use fge::{Color, Mesh3d, Num, Vec3}

    pub type alias Rgb = (Float64, Float64, Float64)

    pub def v(x: Float64, y: Float64, z: Float64): Vec3.Vec3 = Vec3.v3(x, y, z)

    pub def color(c: Rgb, k: Float64): Color =
        let (r, g, b) = c;
        Color.rgb(Num.clamp(0.0, 1.0, r * k), Num.clamp(0.0, 1.0, g * k), Num.clamp(0.0, 1.0, b * k))

    // WhyNot: 乱数を使わない。i, j から決まるので、同じ番号なら同じ値（描き出しが毎回同じ）。
    pub def jitter(i: Int32, j: Int32): Float64 =
        Int32.toFloat64(Int32.modulo(i * 73 + j * 151 + i * j * 31 + 17, 11)) / 10.0

    def sub(a: Vec3.Vec3, b: Vec3.Vec3): Vec3.Vec3 = v(a#x - b#x, a#y - b#y, a#z - b#z)

    def cross(a: Vec3.Vec3, b: Vec3.Vec3): Vec3.Vec3 = v(a#y * b#z - a#z * b#y, a#z * b#x - a#x * b#z, a#x * b#y - a#y * b#x)

    def dot(a: Vec3.Vec3, b: Vec3.Vec3): Float64 = a#x * b#x + a#y * b#y + a#z * b#z

    pub def facing(out: Vec3.Vec3, pts: List[Vec3.Vec3], c: Color): Mesh3d.Polygon = match pts {
        case a :: b :: p :: _ =>
            if (dot(cross(sub(b, a), sub(p, a)), out) < 0.0) { points = List.reverse(pts), color = c } else { points = pts, color = c }
        case _ => { points = pts, color = c }
    }

    pub def flat(x0: Float64, x1: Float64, z0: Float64, z1: Float64, y: Float64, c: Color): Mesh3d.Polygon =
        facing(v(0.0, 1.0, 0.0), v(x0, y, z0) :: v(x0, y, z1) :: v(x1, y, z1) :: v(x1, y, z0) :: Nil, c)

    // WhyNot: Mesh3dShapes に無い形（円盤の扇）だけをここに置く。箱・円柱・円錐は Mesh3dShapes を使う（同じ形を 2 つ持たない）。
    pub def disc(n: Int32, cx: Float64, cz: Float64, y: Float64, r: Float64, yaw: Float64, c: Color): List[Mesh3d.Polygon] =
        let step = 2.0 * Num.pi() / Int32.toFloat64(n);
        let pt = (i: Int32) -> v(cx + r * Num.sin(yaw + step * Int32.toFloat64(i)), y, cz + r * Num.cos(yaw + step * Int32.toFloat64(i)));
        List.range(0, n) |> List.map(i -> facing(v(0.0, 1.0, 0.0), v(cx, y, cz) :: pt(i) :: pt(i + 1) :: Nil, c))
}
