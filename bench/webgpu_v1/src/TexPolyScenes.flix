// 絵つきの多角形（Render.texturedPolygon）を GL と WebGPU で突き合わせる場面。
// texturedPolygon は bench/gl_parity の同じ名前の場面と同じ中身（atlas を斜めに歪めた 4 頂点と、波打たせた 3×3 頂点の格子に貼る）。
// texturedPolygonPass は Pass の絵を絵つきの多角形で貼る（GL は Pass を上下逆に格納し、WebGPU はしないので、uv の返し方の違いを見る）。
// lint-view: 対象外 — GL と WebGPU の描き手の画素の一致を見る門の場面。画面に出す絵ではない。
mod V1TexPolyScenes {

    use V1Scenes.Scene

    def v(x: Float64, y: Float64): Vec2.Vec2 = { x = x, y = y }

    def c8(r: Int32, g: Int32, b: Int32): Color =
        { r = Int32.toFloat64(r) / 255.0, g = Int32.toFloat64(g) / 255.0, b = Int32.toFloat64(b) / 255.0 }

    def corner(x: Float64, y: Float64, u: Float64, w: Float64): { pos = Vec2.Vec2, uv = Vec2.Vec2 } = { pos = v(x, y), uv = v(u, w) }

    def at(x: Float64, y: Float64, item: Render.Item): Render.PlacedItem = { at = { x = x, y = y }, item = item }

    /// 4 隅を斜めにずらした四角（uv は絵の全面）。
    def skewedQuad(texture: String, z: Int32): Render.Item =
        Render.texturedPolygon(texture,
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

    /// 歪めた四角・色を掛けた歪めた四角・波打つ格子（重なりで後ろの箱の上に乗る）。
    pub def texturedPolygon(): Scene =
        { name = "texturedPolygon", warmup = Nil, tiles = () -> checked_ecast(Nil), staticLayers = Nil, passes = Nil, targets = Map.empty(),
          submits = Some(1), items = () -> checked_ecast(
            at(100.0, 100.0, RawDraw.box({ x = 60.0, y = 60.0 }, Color.rgb8(0, 51, 102), 0)) ::
            at(16.0, 20.0, skewedQuad("atlas", 1)) ::
            at(100.0, 100.0, Render.tinted(Color.rgb8(255, 153, 51), skewedQuad("atlas", 1))) ::
            at(190.0, 24.0, wavyGrid(3, 48.0, row -> if (row == 1) 12.0 else 0.0, 1)) ::
            Nil) }

    /// Pass に上下で色の違う箱を描き、その絵を歪めた四角で本編へ貼る（上の箱が上に来れば uv の向きが合っている）。
    pub def texturedPolygonPass(): Scene =
        let tp: Render.Pass = { name = "tp", clear = RenderTarget.LoadOp.Clear(c8(16, 24, 40)), items =
            at(0.0, 0.0, RawDraw.box({ x = 320.0, y = 60.0 }, c8(200, 60, 60), 1)) ::
            at(40.0, 120.0, RawDraw.box({ x = 240.0, y = 40.0 }, c8(60, 200, 60), 1)) :: Nil };
        { name = "texturedPolygonPass", warmup = Nil, tiles = () -> checked_ecast(Nil), staticLayers = Nil, passes = tp :: Nil, targets = Map.empty(),
          submits = Some(1), items = () -> checked_ecast(
            at(40.0, 30.0, skewedQuad("tp", 1)) ::
            at(180.0, 40.0, Render.texturedPolygon("tp",
                corner(0.0, 0.0, 0.0, 0.0) :: corner(120.0, 0.0, 1.0, 0.0) :: corner(120.0, 100.0, 1.0, 1.0) :: corner(0.0, 100.0, 0.0, 1.0) :: Nil,
                Vector#{0, 1, 2, 0, 2, 3}, 1)) ::
            Nil) }
}
