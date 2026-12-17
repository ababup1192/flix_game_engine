// WhyNot: 広場だけ動かさない。場所の名前と点は Doc（mygame.places.json）が持つので、ここを動かしたら Doc の点も合わせる（TestLevel が照らす）。
mod Level {
    use fge::{Color, CollisionShape3d, CollisionWorld3d, Mat4, Mesh3d, Mesh3dShapes, Num, Scene3d, Vec3}
    use Plugin.Occlusion
    use Shapes.{Rgb, v, color, jitter}

    pub type alias Built = { startY = Float64, layers = List[Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd], objects = List[Occlusion.Object], walls = List[CollisionShape3d.Box3d], boxes = List[CollisionShape3d.Box3d], world = CollisionWorld3d.CollisionWorld3d }

    def edge(): Float64 = 14.0

    pub def platformTop(): Float64 = 0.6

    pub def fountainSouthEdge(): Float64 = -0.7

    def grass(): Rgb = (0.30, 0.52, 0.22)
    def stone(): Rgb = (0.62, 0.60, 0.56)
    def stoneDark(): Rgb = (0.50, 0.48, 0.46)
    def wood(): Rgb = (0.52, 0.34, 0.18)
    def bark(): Rgb = (0.34, 0.22, 0.13)
    def dirt(): Rgb = (0.62, 0.50, 0.32)

    pub def build(): Built = { layers = Scenery.build() | buildOn(Stage.ground()) }

    pub def buildOn(stage: Stage.Ground): Built = match stage {
        case Stage.Ground.Plaza => plaza()
        case Stage.Ground.Floor(tint) =>
            let e = edge();
            let floor = Shapes.flat(0.0 - e, e, 0.0 - e, e, 0.0, tint);
            let bs = bounds(e);
            { startY = 0.0, layers = Nil, objects = Occlusion.auto(meshNamed("ground", floor :: Nil)) :: Nil, walls = walls(e),
              boxes = bs, world = CollisionWorld3d.build(2.0, bs) }
    }

    def plaza(): Built =
        let bs = boxes();
        let items = props() |> List.mapWithIndex((i, polys) -> meshNamed("prop-${i}", polys));
        let parts = meshNamed("ground", ground()) :: meshNamed("paving", paving()) :: meshNamed("terrain", terrain()) :: items;
        { startY = platformTop(), layers = Nil, objects = List.map(Occlusion.auto, parts), walls = walls(edge()),
          boxes = bs, world = CollisionWorld3d.build(2.0, bs) }

    def at(x: Float64, y: Float64, z: Float64, yaw: Float64): Mat4.Mat4 =
        Mat4.mul(Mat4.translate(v(x, y, z)), Mat4.rotateY(yaw))

    def shade(c: Rgb): Color = color(c, 1.0)

    def meshNamed(name: String, polys: List[Mesh3d.Polygon]): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(polys), Mat4.identity()) |> Scene3d.withName(name)

    def ground(): List[Mesh3d.Polygon] =
        let n = Float64.tryToInt32(edge()) |> Option.getWithDefault(14);
        List.range(0 - n, n) |> List.flatMap(i -> List.range(0 - n, n) |> List.map(j -> {
            let k = 0.78 + 0.4 * jitter(i + 20, j + 20);
            let base = if (jitter(i * 3, j * 5) > 0.88) dirt() else grass();
            Shapes.flat(Int32.toFloat64(i), Int32.toFloat64(i + 1), Int32.toFloat64(j), Int32.toFloat64(j + 1), 0.0, color(base, k))
        }))

    def paving(): List[Mesh3d.Polygon] =
        List.range(-5, 5) |> List.flatMap(i -> List.range(-4, 4) |> List.map(j -> {
            let base = if (Int32.modulo(i + j, 2) == 0) stone() else stoneDark();
            Shapes.flat(Int32.toFloat64(i), Int32.toFloat64(i + 1), Int32.toFloat64(j), Int32.toFloat64(j + 1), platformTop(), color(base, 0.85 + 0.25 * jitter(i + 9, j + 9)))
        }))

    def terrain(): List[Mesh3d.Polygon] =
        let top = platformTop() - 0.005;
        let steps = List.range(0, 3) |> List.flatMap(i -> {
            let z0 = -5.8 + 0.6 * Int32.toFloat64(i);
            let h = 0.2 * Int32.toFloat64(i + 1);
            Mesh3dShapes.transformed(Mat4.translate(v(0.0, h / 2.0, z0 + 0.3)), Mesh3dShapes.box(v(4.0, h, 0.6), shade(stone())))
        });
        let strip = (i: Int32) -> {
            let xa = 5.0 + Int32.toFloat64(i);
            let ha = platformTop() - 0.2 * Int32.toFloat64(i);
            Shapes.facing(v(0.3, 1.0, 0.0), v(xa, ha, 1.0) :: v(xa, ha, 4.0) :: v(xa + 1.0, ha - 0.2, 4.0) :: v(xa + 1.0, ha - 0.2, 1.0) :: Nil, color(dirt(), 0.85 + 0.15 * jitter(i, 4)))
        };
        let wall = (z: Float64, out: Float64) -> Shapes.facing(v(0.0, 0.0, out), v(5.0, platformTop(), z) :: v(8.0, 0.0, z) :: v(5.0, 0.0, z) :: Nil, color(stoneDark(), 0.9));
        List.flatten(Mesh3dShapes.transformed(Mat4.translate(v(0.0, top / 2.0, 0.0)), Mesh3dShapes.box(v(10.0, top, 8.0), shade(stoneDark()))) :: steps :: List.map(strip, List.range(0, 3)) :: (wall(1.0, -1.0) :: wall(4.0, 1.0) :: Nil) :: Nil)

    def props(): List[List[Mesh3d.Polygon]] =
        (
            Mesh3dShapes.transformed(at(0.0, 0.6 + 0.7 / 2.0, 0.5, 0.2 - Num.pi() / 2.0), Mesh3dShapes.cylinder(1.35, 1.2, 0.7, 8, shade(stone()))) ::
            Shapes.disc(8, 0.0, 0.5, 1.25, 1.05, 0.2, Color.rgb(0.25, 0.50, 0.70)) ::
            Mesh3dShapes.transformed(at(0.0, 0.6 + 1.5 / 2.0, 0.5, 0.4 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.22, 0.14, 1.5, 6, shade(stoneDark()))) ::
            Mesh3dShapes.transformed(at(0.0, 2.0 + 0.22 / 2.0, 0.5, 0.0 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.34, 0.5, 0.22, 8, shade(stone()))) ::
            Mesh3dShapes.transformed(at(7.6, 0.0 + 0.55 / 2.0, -0.9, 0.3 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.62, 0.36, 0.55, 5, shade((0.46, 0.46, 0.48)))) ::
            Mesh3dShapes.transformed(at(8.7, 0.0 + 0.3 / 2.0, -1.7, 1.1 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.38, 0.22, 0.3, 5, shade((0.40, 0.40, 0.42)))) ::
            Mesh3dShapes.transformed(at(-6.3, 0.0 + 0.42 / 2.0, -6.4, 0.7 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.5, 0.3, 0.42, 6, shade((0.52, 0.50, 0.48)))) ::
            Mesh3dShapes.transformed(at(3.7, 0.6 + 0.8 / 2.0, -2.6, 0.35), Mesh3dShapes.box(v(0.8, 0.8, 0.8), shade(wood()))) ::
            Mesh3dShapes.transformed(at(3.65, 1.4 + 0.5 / 2.0, -2.55, 1.1), Mesh3dShapes.box(v(0.5, 0.5, 0.5), shade((0.58, 0.40, 0.22)))) ::
            Mesh3dShapes.transformed(at(-7.6, 0.0 + 1.0 / 2.0, -4.6, 0.9), Mesh3dShapes.box(v(1.0, 1.0, 1.0), shade((0.46, 0.30, 0.16)))) ::
            Mesh3dShapes.transformed(at(-3.7, 0.6 + 0.95 / 2.0, -2.9, 0.0 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.34, 0.36, 0.95, 8, shade(wood()))) ::
            Mesh3dShapes.transformed(at(-3.05, 0.6 + 0.72 / 2.0, -3.5, 0.5 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.28, 0.29, 0.72, 7, shade((0.45, 0.30, 0.16)))) ::
            Mesh3dShapes.transformed(at(6.2, 0.0 + 0.88 / 2.0, -2.6, 0.8 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.33, 0.35, 0.88, 8, shade((0.50, 0.33, 0.19)))) ::
            Mesh3dShapes.transformed(at(3.4, 0.6 + 2.7 / 2.0, 2.6, 0.0 - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.07, 0.05, 2.7, 6, shade((0.16, 0.16, 0.18)))) ::
            Mesh3dShapes.transformed(at(3.4, 3.3 + 0.32 / 2.0, 2.6, 0.2), Mesh3dShapes.box(v(0.3, 0.32, 0.3), shade((1.0, 0.86, 0.45)))) ::
            tree(-8.5, 3.5, 2.4, 1.0, 0.0) :: tree(-10.2, -2.4, 1.6, 0.75, 0.4) :: tree(9.8, 6.4, 1.8, 0.8, 0.7) :: Nil)

    def tree(x: Float64, z: Float64, height: Float64, size: Float64, yaw: Float64): List[Mesh3d.Polygon] =
        let tier = (i: Int32) -> {
            let f = Int32.toFloat64(i);
            let h = 1.4 * size - 0.1 * f;
            Mesh3dShapes.transformed(at(x, height * (0.5 + 0.3 * f) + h / 2.0, z, yaw + 0.7 * f - Num.pi() / 2.0), Mesh3dShapes.cylinder((1.7 - 0.4 * f) * size, 0.0, h, 7, shade((0.20 + 0.02 * f, 0.45 + 0.03 * f, 0.20 + 0.02 * f))))
        };
        List.flatten(Mesh3dShapes.transformed(at(x, 0.0 + height / 2.0, z, yaw - Num.pi() / 2.0), Mesh3dShapes.cylinder(0.26, 0.2, height, 6, shade(bark()))) :: List.map(tier, List.range(0, 3)))

    // WhyNot: 見える物と別に動かさない。箱の形は見える物の外形に合わせる。
    def boxes(): List[CollisionShape3d.Box3d] =
        let b = (cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64) -> CollisionShape3d.box3d(v(cx, cy, cz), v(hx, hy, hz));
        let e = edge();
        b(0.0, -1.0, 0.0, e + 1.0, 1.0, e + 1.0) :: b(0.0, 0.3, 0.0, 5.0, 0.3, 4.0) ::
        b(0.0, 0.1, -5.5, 2.0, 0.1, 0.3) :: b(0.0, 0.2, -4.9, 2.0, 0.2, 0.3) :: b(0.0, 0.3, -4.3, 2.0, 0.3, 0.3) :: ramp() ::
        b(0.0, 0.95, 0.5, 1.2, 0.35, 1.2) :: b(3.7, 1.0, -2.6, 0.4, 0.4, 0.4) :: b(3.65, 1.65, -2.55, 0.25, 0.25, 0.25) :: b(-7.6, 0.5, -4.6, 0.7, 0.5, 0.7) ::
        b(-3.7, 1.075, -2.9, 0.34, 0.475, 0.34) :: b(-3.05, 0.96, -3.5, 0.28, 0.36, 0.28) :: b(6.2, 0.44, -2.6, 0.33, 0.44, 0.33) ::
        b(7.6, 0.275, -0.9, 0.55, 0.275, 0.55) :: b(8.7, 0.15, -1.7, 0.35, 0.15, 0.35) :: b(-6.3, 0.21, -6.4, 0.45, 0.21, 0.45) :: b(3.4, 2.0, 2.6, 0.08, 1.4, 0.08) ::
        b(-8.5, 1.2, 3.5, 0.25, 1.2, 0.25) :: b(-10.2, 0.8, -2.4, 0.2, 0.8, 0.2) :: b(9.8, 0.9, 6.4, 0.25, 0.9, 0.25) ::
        walls(e)

    def bounds(e: Float64): List[CollisionShape3d.Box3d] =
        CollisionShape3d.box3d(v(0.0, -1.0, 0.0), v(e + 1.0, 1.0, e + 1.0)) :: walls(e)

    def walls(e: Float64): List[CollisionShape3d.Box3d] =
        let b = (cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64) -> CollisionShape3d.box3d(v(cx, cy, cz), v(hx, hy, hz));
        b(0.0, 2.0, e + 0.5, e + 1.0, 2.0, 0.5) :: b(0.0, 2.0, 0.0 - e - 0.5, e + 1.0, 2.0, 0.5) ::
        b(e + 0.5, 2.0, 0.0, 0.5, 2.0, e + 1.0) :: b(0.0 - e - 0.5, 2.0, 0.0, 0.5, 2.0, e + 1.0) :: Nil

    // WhyNot: 坂の帯（terrain）と別に動かさない。上の面が見える坂の帯（x 5〜8・高さ 0.6〜0）と重なる箱。
    def ramp(): CollisionShape3d.Box3d =
        let a = Num.atan2(0.6, 3.0);
        let thick = 0.2;
        let up = v(Num.sin(a), Num.cos(a), 0.0);
        let center = v(6.5 - thick * up#x, 0.3 - thick * up#y, 2.5);
        { ax = v(Num.cos(a), 0.0 - Num.sin(a), 0.0), ay = up, az = v(0.0, 0.0, 1.0) | CollisionShape3d.box3d(center, v(Num.sqrt(9.0 + 0.36) / 2.0, thick, 1.5)) }
}
