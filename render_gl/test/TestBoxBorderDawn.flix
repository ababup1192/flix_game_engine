// 単色の箱の枠が、指定の太さの全部で指定の濃さになる事を、PC の Dawn で塗った画素で固定する。
// 組まずに通すのは、WebGPU で開けない機械だけ（`[box-border-dawn] SKIP:` の行を出す）。
// 塗りは赤・枠は緑にして、赤の量 = 塗り・緑の量 = 枠として読む。
mod GpuOffscreen.TestBoxBorderDawn {
    use GpuOffscreen.SessionData
    import java.awt.image.BufferedImage

    def width(): Int32 = 384
    def height(): Int32 = 192

    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = width(), designHeight = height(), windowWidth = width(), windowHeight = height(),
          title = "box-border", textureManifest = Nil,
          fontManifest = { name = "default", path = "test/assets/fonts/PixelMplus10-Regular.ttf", fontSize = 28.0, effectRange = None, antialias = true } :: Nil,
          soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    type alias Box = { x = Float64, y = Float64, w = Float64, h = Float64, turn = Float64, radius = Float64, border = Float64 }

    def drawableOf(b: Box, borderAlpha: Float64): DrawCmd.Drawable =
        let red = Color.rgb(1.0, 0.0, 0.0);
        let style = DrawCmd.defaultStyle(red)
            |> DrawCmd.withCornerRadius(b#radius)
            |> DrawCmd.withBorder(Color.rgb(0.0, 1.0, 0.0), b#border, borderAlpha);
        DrawCmd.make({
          texture = "", position = { x = b#x, y = b#y }, scale = { x = b#w, y = b#h },
          rotation = b#turn * 3.14159265358979 / 180.0, color = red, alpha = 1.0,
          centered = false, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
          zIndex = 0, style = Some(style), clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0 })

    def withPicture(drawables: List[DrawCmd.Drawable], scale: Int32, check: BufferedImage -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = scale }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                GpuOffscreen.handle(session, () -> Platform.Draw2d.renderCommands(drawables, Nil, Nil, Nil));
                let image = GpuOffscreen.readImage(session);
                GpuOffscreen.close(session);
                check(image)
            case Ok(other) =>
                GpuOffscreen.close(other);
                println("[box-border-dawn] SKIP: WebGPU で開かない");
                Assert.assertEq(expected = 0, 0)
            case Err(_) =>
                println("[box-border-dawn] SKIP: WebGPU で開かない");
                Assert.assertEq(expected = 0, 0)
        }

    /// 画素の (赤, 緑)。
    def pixelAt(image: BufferedImage, x: Int32, y: Int32): (Int32, Int32) \ IO =
        let argb = image.getRGB(x, y);
        (Int32.bitwiseAnd(Int32.rightShift(argb, 16), 255), Int32.bitwiseAnd(Int32.rightShift(argb, 8), 255))

    def toPixel(x: Float64): Int32 = Option.getWithDefault(0i32, Float64.tryToInt32(Float64.floor(x)))

    def near(a: (Int32, Int32), b: (Int32, Int32)): Bool =
        Int32.abs(fst(a) - fst(b)) <= 1 and Int32.abs(snd(a) - snd(b)) <= 1

    def widths(): List[Float64] = 1.0 :: 2.0 :: 3.0 :: Nil

    def radii(): List[Float64] = 0.0 :: 8.0 :: 16.0 :: Nil

    def boxes(turn: Float64): List[Box] =
        List.zip(List.range(0, 3), radii()) |> List.flatMap(match (row, radius) ->
            List.zip(List.range(0, 3), widths()) |> List.map(match (col, border) ->
                { x = 16.0 + Int32.toFloat64(col) * 128.0, y = 12.0 + Int32.toFloat64(row) * 64.0, w = 48.0, h = 40.0,
                  turn = turn, radius = radius, border = border }))

    /// 軸に平行な箱の上の辺の中央の列を、外の縁から内へ 6 画素ぶん読んで、期待と違う画素の数を返す。
    def wrongOnTopEdge(image: BufferedImage, b: Box, scale: Int32): Int32 \ IO =
        let x = toPixel(b#x + b#w / 2.0) * scale;
        let top = toPixel(b#y) * scale;
        let px = toPixel(b#border) * scale;
        List.range(0, 7) |> List.foldLeft((acc, k) -> {
            let want = if (k < px) (0, 255) else (255, 0);
            if (near(pixelAt(image, x, top + k), want)) acc else acc + 1
        }, 0)

    def checkStraight(scale: Int32): Unit \ {Assert, IO} =
        withPicture(List.map(b -> drawableOf(b, 1.0), boxes(0.0)), scale, image -> {
            let wrong = List.map(b -> wrongOnTopEdge(image, b, scale), boxes(0.0));
            println("[box-border-dawn] 倍率 ${scale} 違う画素 ${wrong}");
            Assert.assertEq(expected = List.repeat(9, 0), wrong)
        })

    @Test
    def testStraightEdgeIsFullAtEveryWidthAndRadius(): Unit \ {Assert, IO} = checkStraight(1i32)

    @Test
    def testStraightEdgeIsFullAtDoubleScale(): Unit \ {Assert, IO} = checkStraight(2i32)

    def distanceOf(b: Box, px: Float64, py: Float64, shrink: Float64): Float64 =
        let a = b#turn * 3.14159265358979 / 180.0;
        let dx = px - (b#x + b#w / 2.0);
        let dy = py - (b#y + b#h / 2.0);
        RenderSdf.roundedBox(Num.cos(a) * dx + Num.sin(a) * dy, Num.cos(a) * dy - Num.sin(a) * dx,
                             b#w / 2.0 - shrink, b#h / 2.0 - shrink, Float64.max(b#radius - shrink, 0.0))

    /// 傾いた箱の画素の中の、枠（外の形の内・内の形の外）の割合。8×8 の点で数える。
    def ringCoverage(b: Box, x: Int32, y: Int32, scale: Int32): Float64 =
        let s = Int32.toFloat64(scale);
        let inside = List.range(0, 8) |> List.foldLeft((acc, j) ->
            List.range(0, 8) |> List.foldLeft((n, i) -> {
                let px = (Int32.toFloat64(x) + (Int32.toFloat64(i) + 0.5) / 8.0) / s;
                let py = (Int32.toFloat64(y) + (Int32.toFloat64(j) + 0.5) / 8.0) / s;
                if (distanceOf(b, px, py, 0.0) <= 0.0 and distanceOf(b, px, py, b#border) > 0.0) n + 1 else n
            }, acc), 0);
        Int32.toFloat64(inside) / 64.0

    /// 傾いた箱の枠の辺りの画素で、緑と枠の割合の差の平均（0..1）。
    def ringError(image: BufferedImage, b: Box, scale: Int32): Float64 \ IO =
        let s = Int32.toFloat64(scale);
        let x0 = toPixel((b#x - 8.0) * s);
        let y0 = toPixel((b#y - 8.0) * s);
        let (sum, count) = List.range(y0, y0 + 56 * scale) |> List.foldLeft((acc, y) ->
            List.range(x0, x0 + 64 * scale) |> List.foldLeft((inner, x) -> {
                let cx = (Int32.toFloat64(x) + 0.5) / s;
                let cy = (Int32.toFloat64(y) + 0.5) / s;
                if (distanceOf(b, cx, cy, 0.0) > 1.0 or distanceOf(b, cx, cy, b#border) < -1.0) inner
                else {
                    let truth = ringCoverage(b, x, y, scale);
                    let (total, n) = inner;
                    (total + Float64.abs(Int32.toFloat64(snd(pixelAt(image, x, y))) / 255.0 - truth), n + 1)
                }
            }, acc), (0.0, 0));
        sum / Int32.toFloat64(Int32.max(count, 1))

    def checkTilted(scale: Int32): Unit \ {Assert, IO} =
        withPicture(List.map(b -> drawableOf(b, 1.0), boxes(15.0)), scale, image -> {
            let errors = List.map(b -> ringError(image, b, scale), boxes(15.0));
            println("[box-border-dawn] 傾き 倍率 ${scale} 差の平均 ${errors}");
            Assert.assertTrue(List.forAll(e -> e < 0.08, errors))
        })

    @Test
    def testTiltedBorderFollowsTheCoverage(): Unit \ {Assert, IO} = checkTilted(1i32)

    @Test
    def testTiltedBorderFollowsTheCoverageAtDoubleScale(): Unit \ {Assert, IO} = checkTilted(2i32)

    def plainBox(x: Float64, y: Float64, w: Float64, h: Float64, border: Float64): Box =
        { x = x, y = y, w = w, h = h, turn = 0.0, radius = 0.0, border = border }

    /// 0.5px と 1.5px は端の 1 画素がその割合の濃さ。
    @Test
    def testFractionalWidthHasThatStrength(): Unit \ {Assert, IO} =
        let boxes = drawableOf(plainBox(10.0, 10.0, 40.0, 30.0, 0.5), 1.0) :: drawableOf(plainBox(60.0, 10.0, 40.0, 30.0, 1.5), 1.0) :: Nil;
        withPicture(boxes, 1i32, image -> {
            let got = ((10, 25) :: (11, 25) :: (60, 25) :: (61, 25) :: (62, 25) :: Nil)
                |> List.map(p -> pixelAt(image, fst(p), snd(p)));
            let want = (128, 128) :: (255, 0) :: (0, 255) :: (128, 128) :: (255, 0) :: Nil;
            println("[box-border-dawn] 小数の太さ ${got}");
            Assert.assertTrue(List.zip(got, want) |> List.forAll(p -> near(fst(p), snd(p))))
        })

    /// 半透明の枠は、枠の全部がその濃さ（下の塗りは透けない）。
    @Test
    def testTranslucentBorderIsUniform(): Unit \ {Assert, IO} =
        withPicture(drawableOf(plainBox(10.0, 10.0, 40.0, 30.0, 2.0), 0.5) :: Nil, 1i32, image -> {
            let got = ((10, 25) :: (11, 25) :: (12, 25) :: (30, 10) :: (30, 11) :: Nil) |> List.map(p -> pixelAt(image, fst(p), snd(p)));
            let want = (0, 128) :: (0, 128) :: (255, 0) :: (0, 128) :: (0, 128) :: Nil;
            println("[box-border-dawn] 半透明 ${got}");
            Assert.assertTrue(List.zip(got, want) |> List.forAll(p -> near(fst(p), snd(p))))
        })

    /// 枠が箱の半分より太い箱は、中が全部枠の色。
    @Test
    def testBorderWiderThanHalfTheBoxFillsItWithTheBorderColor(): Unit \ {Assert, IO} =
        withPicture(drawableOf(plainBox(10.0, 10.0, 11.0, 9.0, 8.0), 1.0) :: Nil, 1i32, image -> {
            let others = List.range(10, 19) |> List.flatMap(y -> List.range(10, 21) |> List.map(x -> pixelAt(image, x, y)))
                |> List.count(p -> not near(p, (0, 255)));
            Assert.assertEq(expected = 0, others)
        })

    /// 小数の位置の箱でも、1px の枠は 1 画素の硬い線のまま（次の画素へにじまない）。
    @Test
    def testOnePixelBorderStaysCrispAtFractionalPosition(): Unit \ {Assert, IO} =
        withPicture(drawableOf(plainBox(10.25, 10.25, 40.0, 30.0, 1.0), 1.0) :: Nil, 1i32, image -> {
            let got = ((10, 25) :: (11, 25) :: (48, 25) :: (49, 25) :: (30, 10) :: (30, 11) :: Nil) |> List.map(p -> pixelAt(image, fst(p), snd(p)));
            println("[box-border-dawn] 小数の位置 ${got}");
            Assert.assertEq(expected = (0, 255) :: (255, 0) :: (255, 0) :: (0, 255) :: (0, 255) :: (255, 0) :: Nil, got)
        })
}
