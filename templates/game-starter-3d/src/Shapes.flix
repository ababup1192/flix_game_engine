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

    pub def frustum(n: Int32, cx: Float64, cz: Float64, y0: Float64, h: Float64, r0: Float64, r1: Float64, yaw: Float64, c: Rgb): List[Mesh3d.Polygon] =
        let step = 2.0 * Num.pi() / Int32.toFloat64(n);
        let ang = (i: Int32) -> yaw + step * Int32.toFloat64(i);
        let pt = (i: Int32, y: Float64, r: Float64) -> v(cx + r * Num.sin(ang(i)), y, cz + r * Num.cos(ang(i)));
        let sides = List.range(0, n) |> List.map(i -> {
            let mid = ang(i) + 0.5 * step;
            let pts = if (r1 < 0.001) pt(i, y0, r0) :: pt(i, y0 + h, 0.0) :: pt(i + 1, y0, r0) :: Nil
                      else pt(i, y0, r0) :: pt(i, y0 + h, r1) :: pt(i + 1, y0 + h, r1) :: pt(i + 1, y0, r0) :: Nil;
            facing(v(Num.sin(mid), 0.2, Num.cos(mid)), pts, color(c, 0.88 + 0.16 * jitter(i, n)))
        });
        let cap = if (r1 < 0.001) Nil
                  else List.range(0, n) |> List.map(i -> facing(v(0.0, 1.0, 0.0), v(cx, y0 + h, cz) :: pt(i, y0 + h, r1) :: pt(i + 1, y0 + h, r1) :: Nil, color(c, 1.12)));
        List.append(sides, cap)

    pub def box(cx: Float64, cz: Float64, y0: Float64, h: Float64, w: Float64, yaw: Float64, c: Rgb): List[Mesh3d.Polygon] =
        frustum(4, cx, cz, y0, h, w * 0.7071, w * 0.7071, yaw + Num.pi() / 4.0, c)

    pub def slab(x0: Float64, x1: Float64, y0: Float64, y1: Float64, z0: Float64, z1: Float64, c: Rgb): List[Mesh3d.Polygon] =
        let q = (out: Vec3.Vec3, a: Vec3.Vec3, b: Vec3.Vec3, p: Vec3.Vec3, d: Vec3.Vec3, k: Float64) -> facing(out, a :: b :: p :: d :: Nil, color(c, k));
        q(v(0.0, 1.0, 0.0), v(x0, y1, z0), v(x0, y1, z1), v(x1, y1, z1), v(x1, y1, z0), 1.12) ::
        q(v(0.0, 0.0, -1.0), v(x0, y0, z0), v(x0, y1, z0), v(x1, y1, z0), v(x1, y0, z0), 0.9) ::
        q(v(0.0, 0.0, 1.0), v(x0, y0, z1), v(x0, y1, z1), v(x1, y1, z1), v(x1, y0, z1), 0.95) ::
        q(v(-1.0, 0.0, 0.0), v(x0, y0, z0), v(x0, y1, z0), v(x0, y1, z1), v(x0, y0, z1), 0.85) ::
        q(v(1.0, 0.0, 0.0), v(x1, y0, z0), v(x1, y1, z0), v(x1, y1, z1), v(x1, y0, z1), 1.0) :: Nil

    pub def flat(x0: Float64, x1: Float64, z0: Float64, z1: Float64, y: Float64, c: Color): Mesh3d.Polygon =
        facing(v(0.0, 1.0, 0.0), v(x0, y, z0) :: v(x0, y, z1) :: v(x1, y, z1) :: v(x1, y, z0) :: Nil, c)

    pub def disc(n: Int32, cx: Float64, cz: Float64, y: Float64, r: Float64, yaw: Float64, c: Color): List[Mesh3d.Polygon] =
        let step = 2.0 * Num.pi() / Int32.toFloat64(n);
        let pt = (i: Int32) -> v(cx + r * Num.sin(yaw + step * Int32.toFloat64(i)), y, cz + r * Num.cos(yaw + step * Int32.toFloat64(i)));
        List.range(0, n) |> List.map(i -> facing(v(0.0, 1.0, 0.0), v(cx, y, cz) :: pt(i) :: pt(i + 1) :: Nil, c))
}
