// 絵つきの多角形（Render.texturedPolygon）を GL と SoftRaster で突き合わせる場面。
// atlas（16×16）を、斜めに歪めた 4 頂点の多角形と、波打たせた 3×3 頂点の格子に貼る。
mod TexPolyScenes {

    use fge::{Color, RawDraw, Render, Vec2}

    def v(x: Float64, y: Float64): Vec2.Vec2 = { x = x, y = y }

    def corner(x: Float64, y: Float64, u: Float64, w: Float64): { pos = Vec2.Vec2, uv = Vec2.Vec2 } = { pos = v(x, y), uv = v(u, w) }

    /// 4 隅を斜めにずらした四角（uv は絵の全面）。
    def skewedQuad(z: Int32): Render.Item =
        Render.texturedPolygon("atlas",
            corner(0.0, 0.0, 0.0, 0.0) :: corner(64.0, 8.0, 1.0, 0.0) :: corner(72.0, 72.0, 1.0, 1.0) :: corner(4.0, 60.0, 0.0, 1.0) :: Nil,
            Vector#{0, 1, 2, 0, 2, 3}, z)

    /// 一辺 n 頂点の格子。行ごとに横へ shift(行) だけずらす（uv は格子の升目どおり）。
    def wavyGrid(n: Int32, cell: Float64, shift: Int32 -> Float64, z: Int32): Render.Item =
        let last = Int32.toFloat64(n - 1);
        let points = List.range(0, n) |> List.flatMap(row -> List.range(0, n) |> List.map(col ->
            corner(Int32.toFloat64(col) * cell + shift(row), Int32.toFloat64(row) * cell,
                   Int32.toFloat64(col) / last, Int32.toFloat64(row) / last)));
        let quads = List.range(0, n - 1) |> List.flatMap(row -> List.range(0, n - 1) |> List.flatMap(col -> {
            let a = row * n + col;
            a :: a + 1 :: a + n + 1 :: a :: a + n + 1 :: a + n :: Nil
        }));
        Render.texturedPolygon("atlas", points, List.toVector(quads), z)

    def at(x: Float64, y: Float64, item: Render.Item): Render.PlacedItem = { at = { x = x, y = y }, item = item }

    /// 歪めた四角・色を掛けた歪めた四角・波打つ格子（重なりで後ろの箱の上に乗る）。
    pub def texturedPolygon(): Scenes.Scene =
        { name = "texturedPolygon", via = Scenes.ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            at(100.0, 100.0, RawDraw.box({ x = 60.0, y = 60.0 }, Color.rgb8(0, 51, 102), 0)) ::
            at(16.0, 20.0, skewedQuad(1)) ::
            at(100.0, 100.0, Render.tinted(Color.rgb8(255, 153, 51), skewedQuad(1))) ::
            at(190.0, 24.0, wavyGrid(3, 48.0, row -> if (row == 1) 12.0 else 0.0, 1)) ::
            Nil }
}
