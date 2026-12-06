// Level — 段差と坂のある小さな広場（1 単位 = 1 m）。見える形（多角形）と当たりの箱を同じ表から作り、Res が 1 度だけ組む。
// 広場は高さ 0.6 m の台（南に 3 段・東に坂）・中央に噴水・まわりに木と小物。小物は 1 つずつ位置・大きさ・向きをずらしてある。
// 場所の名前と点は Doc（mygame.places.json）が持つ。ここを動かしたら Doc の点も合わせる（TestLevel が照らす）。
mod Level {
    use fge::{Color, CollisionShape3d, CollisionWorld3d, Mat4, Mesh3d, Num, Scene3d}
    use Shapes.{Rgb, v, color, jitter}

    /// 見える物（毎コマ同じ値を使い回す）・当たりの箱・箱を格子に入れた集まり。
    pub type alias Built = { instances = List[Scene3d.Instance3d], boxes = List[CollisionShape3d.Box3d], world = CollisionWorld3d.CollisionWorld3d }

    def edge(): Float64 = 14.0

    pub def platformTop(): Float64 = 0.6

    /// 噴水の縁の南の端の z（足元がこれを越えて北へは進めない）。
    pub def fountainSouthEdge(): Float64 = -0.7

    def grass(): Rgb = (0.30, 0.52, 0.22)
    def stone(): Rgb = (0.62, 0.60, 0.56)
    def stoneDark(): Rgb = (0.50, 0.48, 0.46)
    def wood(): Rgb = (0.52, 0.34, 0.18)
    def bark(): Rgb = (0.34, 0.22, 0.13)
    def dirt(): Rgb = (0.62, 0.50, 0.32)

    pub def build(): Built =
        let bs = boxes();
        { instances = meshNamed("ground", ground()) :: meshNamed("paving", paving()) :: meshNamed("terrain", terrain()) :: meshNamed("props", props()) :: Nil,
          boxes = bs, world = CollisionWorld3d.build(2.0, bs) }

    def meshNamed(name: String, polys: List[Mesh3d.Polygon]): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(polys), Mat4.identity()) |> Scene3d.withName(name)

    // ── 見える形 ──

    /// 地面（1 m の格子。草の明るさを 1 枚ずつずらし、ところどころ土を混ぜる）。
    def ground(): List[Mesh3d.Polygon] =
        let n = Float64.tryToInt32(edge()) |> Option.getWithDefault(14);
        List.range(0 - n, n) |> List.flatMap(i -> List.range(0 - n, n) |> List.map(j -> {
            let k = 0.78 + 0.4 * jitter(i + 20, j + 20);
            let base = if (jitter(i * 3, j * 5) > 0.88) dirt() else grass();
            Shapes.flat(Int32.toFloat64(i), Int32.toFloat64(i + 1), Int32.toFloat64(j), Int32.toFloat64(j + 1), 0.0, color(base, k))
        }))

    /// 台の上の舗装（1 m の市松に明るさのずれ）。
    def paving(): List[Mesh3d.Polygon] =
        List.range(-5, 5) |> List.flatMap(i -> List.range(-4, 4) |> List.map(j -> {
            let base = if (Int32.modulo(i + j, 2) == 0) stone() else stoneDark();
            Shapes.flat(Int32.toFloat64(i), Int32.toFloat64(i + 1), Int32.toFloat64(j), Int32.toFloat64(j + 1), platformTop(), color(base, 0.85 + 0.25 * jitter(i + 9, j + 9)))
        }))

    /// 台の側面・南の 3 段・東の坂（x 5 の高さ 0.6 から x 8 の高さ 0 へ。細い帯 3 本と、横をふさぐ三角）。
    def terrain(): List[Mesh3d.Polygon] =
        let top = platformTop() - 0.005;
        let steps = List.range(0, 3) |> List.flatMap(i -> {
            let z0 = -5.8 + 0.6 * Int32.toFloat64(i);
            Shapes.slab(-2.0, 2.0, 0.0, 0.2 * Int32.toFloat64(i + 1), z0, z0 + 0.6, stone())
        });
        let strip = (i: Int32) -> {
            let xa = 5.0 + Int32.toFloat64(i);
            let ha = platformTop() - 0.2 * Int32.toFloat64(i);
            Shapes.facing(v(0.3, 1.0, 0.0), v(xa, ha, 1.0) :: v(xa, ha, 4.0) :: v(xa + 1.0, ha - 0.2, 4.0) :: v(xa + 1.0, ha - 0.2, 1.0) :: Nil, color(dirt(), 0.85 + 0.15 * jitter(i, 4)))
        };
        let wall = (z: Float64, out: Float64) -> Shapes.facing(v(0.0, 0.0, out), v(5.0, platformTop(), z) :: v(8.0, 0.0, z) :: v(5.0, 0.0, z) :: Nil, color(stoneDark(), 0.9));
        List.flatten(Shapes.slab(-5.0, 5.0, 0.0, top, -4.0, 4.0, stoneDark()) :: steps :: List.map(strip, List.range(0, 3)) :: (wall(1.0, -1.0) :: wall(4.0, 1.0) :: Nil) :: Nil)

    /// 噴水・石・木箱・樽・街灯・木。
    def props(): List[Mesh3d.Polygon] =
        List.flatten(
            Shapes.frustum(8, 0.0, 0.5, 0.6, 0.7, 1.35, 1.2, 0.2, stone()) ::
            Shapes.disc(8, 0.0, 0.5, 1.25, 1.05, 0.2, Color.rgb(0.25, 0.50, 0.70)) ::
            Shapes.frustum(6, 0.0, 0.5, 0.6, 1.5, 0.22, 0.14, 0.4, stoneDark()) ::
            Shapes.frustum(8, 0.0, 0.5, 2.0, 0.22, 0.34, 0.5, 0.0, stone()) ::
            Shapes.frustum(5, 7.6, -0.9, 0.0, 0.55, 0.62, 0.36, 0.3, (0.46, 0.46, 0.48)) ::
            Shapes.frustum(5, 8.7, -1.7, 0.0, 0.3, 0.38, 0.22, 1.1, (0.40, 0.40, 0.42)) ::
            Shapes.frustum(6, -6.3, -6.4, 0.0, 0.42, 0.5, 0.3, 0.7, (0.52, 0.50, 0.48)) ::
            Shapes.box(3.7, -2.6, 0.6, 0.8, 0.8, 0.35, wood()) ::
            Shapes.box(3.65, -2.55, 1.4, 0.5, 0.5, 1.1, (0.58, 0.40, 0.22)) ::
            Shapes.box(-7.6, -4.6, 0.0, 1.0, 1.0, 0.9, (0.46, 0.30, 0.16)) ::
            Shapes.frustum(8, -3.7, -2.9, 0.6, 0.95, 0.34, 0.36, 0.0, wood()) ::
            Shapes.frustum(7, -3.05, -3.5, 0.6, 0.72, 0.28, 0.29, 0.5, (0.45, 0.30, 0.16)) ::
            Shapes.frustum(8, 6.2, -2.6, 0.0, 0.88, 0.33, 0.35, 0.8, (0.50, 0.33, 0.19)) ::
            Shapes.frustum(6, 3.4, 2.6, 0.6, 2.7, 0.07, 0.05, 0.0, (0.16, 0.16, 0.18)) ::
            Shapes.box(3.4, 2.6, 3.3, 0.32, 0.3, 0.2, (1.0, 0.86, 0.45)) ::
            tree(-8.5, 3.5, 2.4, 1.0, 0.0) :: tree(-10.2, -2.4, 1.6, 0.75, 0.4) :: tree(9.8, 6.4, 1.8, 0.8, 0.7) :: Nil)

    /// 木 1 本（幹と、上へ小さくなる葉の段 3 つ）。height = 幹の高さ・size = 葉の大きさの倍率。
    def tree(x: Float64, z: Float64, height: Float64, size: Float64, yaw: Float64): List[Mesh3d.Polygon] =
        let tier = (i: Int32) -> {
            let f = Int32.toFloat64(i);
            Shapes.frustum(7, x, z, height * (0.5 + 0.3 * f), 1.4 * size - 0.1 * f, (1.7 - 0.4 * f) * size, 0.0, yaw + 0.7 * f, (0.20 + 0.02 * f, 0.45 + 0.03 * f, 0.20 + 0.02 * f))
        };
        List.flatten(Shapes.frustum(6, x, z, 0.0, height, 0.26, 0.2, yaw, bark()) :: List.map(tier, List.range(0, 3)))

    // ── 当たり ──

    /// 動けない所の箱（地面・台・段・坂・噴水・小物・木の幹・外の縁）。形は見える物の外形に合わせる。
    def boxes(): List[CollisionShape3d.Box3d] =
        let b = (cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64) -> CollisionShape3d.box3d(v(cx, cy, cz), v(hx, hy, hz));
        let e = edge();
        b(0.0, -1.0, 0.0, e + 1.0, 1.0, e + 1.0) :: b(0.0, 0.3, 0.0, 5.0, 0.3, 4.0) ::
        b(0.0, 0.1, -5.5, 2.0, 0.1, 0.3) :: b(0.0, 0.2, -4.9, 2.0, 0.2, 0.3) :: b(0.0, 0.3, -4.3, 2.0, 0.3, 0.3) :: ramp() ::
        b(0.0, 0.95, 0.5, 1.2, 0.35, 1.2) :: b(3.7, 1.0, -2.6, 0.4, 0.4, 0.4) :: b(3.65, 1.65, -2.55, 0.25, 0.25, 0.25) :: b(-7.6, 0.5, -4.6, 0.7, 0.5, 0.7) ::
        b(-3.7, 1.075, -2.9, 0.34, 0.475, 0.34) :: b(-3.05, 0.96, -3.5, 0.28, 0.36, 0.28) :: b(6.2, 0.44, -2.6, 0.33, 0.44, 0.33) ::
        b(7.6, 0.275, -0.9, 0.55, 0.275, 0.55) :: b(8.7, 0.15, -1.7, 0.35, 0.15, 0.35) :: b(-6.3, 0.21, -6.4, 0.45, 0.21, 0.45) :: b(3.4, 2.0, 2.6, 0.08, 1.4, 0.08) ::
        b(-8.5, 1.2, 3.5, 0.25, 1.2, 0.25) :: b(-10.2, 0.8, -2.4, 0.2, 0.8, 0.2) :: b(9.8, 0.9, 6.4, 0.25, 0.9, 0.25) ::
        b(0.0, 2.0, e + 0.5, e + 1.0, 2.0, 0.5) :: b(0.0, 2.0, 0.0 - e - 0.5, e + 1.0, 2.0, 0.5) ::
        b(e + 0.5, 2.0, 0.0, 0.5, 2.0, e + 1.0) :: b(0.0 - e - 0.5, 2.0, 0.0, 0.5, 2.0, e + 1.0) :: Nil

    /// 坂の当たり（傾けた箱）。上の面が見える坂の帯（x 5〜8・高さ 0.6〜0）と重なる。
    def ramp(): CollisionShape3d.Box3d =
        let a = Num.atan2(0.6, 3.0);
        let thick = 0.2;
        let up = v(Num.sin(a), Num.cos(a), 0.0);
        let center = v(6.5 - thick * up#x, 0.3 - thick * up#y, 2.5);
        { ax = v(Num.cos(a), 0.0 - Num.sin(a), 0.0), ay = up, az = v(0.0, 0.0, 1.0) | CollisionShape3d.box3d(center, v(Num.sqrt(9.0 + 0.36) / 2.0, thick, 1.5)) }
}
