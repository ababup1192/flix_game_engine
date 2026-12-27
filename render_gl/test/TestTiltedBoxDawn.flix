// 傾いた箱の縁がなめらかになる事と、軸に平行な箱の画素が変わらない事を、PC の Dawn で塗った画素で固定する。
// 組まずに通すのは、WebGPU で開けない機械だけ（`[tilted-box-dawn] SKIP:` の行を出す）。
// WhyNot: GL の側をここで塗らない — テストの糸は窓サーバへ繋げない。GLSL は式の行が WGSL と対になる事を字で見る。
mod GpuOffscreen.TestTiltedBoxDawn {
    use GpuOffscreen.SessionData
    import java.awt.image.BufferedImage

    def width(): Int32 = 256
    def height(): Int32 = 128

    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = width(), designHeight = height(), windowWidth = width(), windowHeight = height(),
          title = "tilted-box", textureManifest = Nil,
          fontManifest = { name = "default", path = "test/assets/fonts/PixelMplus10-Regular.ttf", fontSize = 28.0, effectRange = None, antialias = true } :: Nil,
          soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    type alias Box = { x = Float64, y = Float64, w = Float64, h = Float64, turn = Float64, radius = Float64 }

    def red(): Color = Color.rgb(1.0, 0.0, 0.0)

    def drawableOf(b: Box, style: DrawCmd.BoxStyle): DrawCmd.Drawable =
        DrawCmd.make({
          texture = "", position = { x = b#x, y = b#y }, scale = { x = b#w, y = b#h },
          rotation = b#turn * 3.14159265358979 / 180.0, color = red(), alpha = 1.0,
          centered = false, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
          zIndex = 0, style = Some(DrawCmd.withCornerRadius(b#radius, style)), clip = None,
          blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0 })

    def plain(b: Box): DrawCmd.Drawable = drawableOf(b, DrawCmd.defaultStyle(red()))

    def paint(drawables: List[DrawCmd.Drawable]): Option[BufferedImage] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = 1 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                GpuOffscreen.handle(session, () -> Platform.Draw2d.renderCommands(drawables, Nil, Nil, Nil));
                let image = GpuOffscreen.readImage(session);
                GpuOffscreen.close(session);
                Some(image)
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    def withPicture(drawables: List[DrawCmd.Drawable], check: BufferedImage -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match paint(drawables) {
            case None =>
                println("[tilted-box-dawn] SKIP: WebGPU で開かない");
                Assert.assertEq(expected = 0, 0)
            case Some(image) => check(image)
        }

    def redOf(image: BufferedImage, x: Int32, y: Int32): Int32 \ IO = Int32.bitwiseAnd(Int32.rightShift(image.getRGB(x, y), 16), 255)

    def greenOf(image: BufferedImage, x: Int32, y: Int32): Int32 \ IO = Int32.bitwiseAnd(Int32.rightShift(image.getRGB(x, y), 8), 255)

    def pixels(): List[(Int32, Int32)] =
        List.range(0, height()) |> List.flatMap(y -> List.range(0, width()) |> List.map(x -> (x, y)))

    /// 画面の点から箱の辺までの距離（負 = 内側）。
    def distanceOf(b: Box, px: Float64, py: Float64): Float64 =
        let a = b#turn * 3.14159265358979 / 180.0;
        let dx = px - (b#x + b#w / 2.0);
        let dy = py - (b#y + b#h / 2.0);
        RenderSdf.roundedBox(Num.cos(a) * dx + Num.sin(a) * dy, Num.cos(a) * dy - Num.sin(a) * dx, b#w / 2.0, b#h / 2.0, b#radius)

    /// 画素が箱に覆われる割合（8×8 の点で数える = 8 倍で描いて縮めた物と同じ）。
    def coverageOf(b: Box, x: Int32, y: Int32): Float64 =
        let inside = List.range(0, 8) |> List.foldLeft((acc, j) ->
            List.range(0, 8) |> List.foldLeft((n, i) -> {
                let px = Int32.toFloat64(x) + (Int32.toFloat64(i) + 0.5) / 8.0;
                let py = Int32.toFloat64(y) + (Int32.toFloat64(j) + 0.5) / 8.0;
                if (distanceOf(b, px, py) <= 0.0) n + 1 else n
            }, acc), 0);
        Int32.toFloat64(inside) / 64.0

    def tiltedBoxes(radius: Float64): List[Box] =
        { x = 20.0, y = 30.0, w = 48.0, h = 32.0, turn = 3.0, radius = radius } ::
        { x = 100.0, y = 30.0, w = 48.0, h = 32.0, turn = 15.0, radius = radius } ::
        { x = 180.0, y = 30.0, w = 48.0, h = 32.0, turn = 45.0, radius = radius } ::
        Nil

    /// 縁の画素（割合が 0 でも 1 でもない所）の、正との差の平均と最大（0..1）。
    def edgeError(image: BufferedImage, b: Box): (Float64, Float64) \ IO =
        let edge = pixels() |> List.filter(p -> Float64.abs(distanceOf(b, Int32.toFloat64(fst(p)) + 0.5, Int32.toFloat64(snd(p)) + 0.5)) < 1.0);
        let (sum, worst, count) = edge |> List.foldLeft((acc, p) -> {
            let (x, y) = p;
            let truth = coverageOf(b, x, y);
            if (truth <= 0.0 or truth >= 1.0) acc
            else {
                let (s, w, n) = acc;
                let e = Float64.abs(Int32.toFloat64(redOf(image, x, y)) / 255.0 - truth);
                (s + e, Float64.max(w, e), n + 1)
            }
        }, (0.0, 0.0, 0));
        (sum / Int32.toFloat64(Int32.max(count, 1)), worst)

    def checkTilted(radius: Float64): Unit \ {Assert, IO} =
        withPicture(List.map(plain, tiltedBoxes(radius)), image -> {
            let errors = List.map(b -> edgeError(image, b), tiltedBoxes(radius));
            println("[tilted-box-dawn] radius=${radius} 縁の差（平均, 最大）${errors}");
            Assert.assertTrue(List.forAll(e -> fst(e) < 0.06 and snd(e) < 0.3, errors))
        })

    @Test
    def testTiltedEdgesFollowTheCoverage(): Unit \ {Assert, IO} = checkTilted(0.0)

    @Test
    def testTiltedRoundedEdgesFollowTheCoverage(): Unit \ {Assert, IO} = checkTilted(8.0)

    /// 軸に平行な物（整数・小数の位置、1px の線、90 度）。
    def axisBoxes(): List[Box] =
        { x = 10.0, y = 10.0, w = 40.0, h = 20.0, turn = 0.0, radius = 0.0 } ::
        { x = 60.25, y = 10.75, w = 40.0, h = 20.0, turn = 0.0, radius = 0.0 } ::
        { x = 110.0, y = 10.5, w = 40.0, h = 1.0, turn = 0.0, radius = 0.0 } ::
        { x = 170.3, y = 10.0, w = 1.0, h = 40.0, turn = 0.0, radius = 0.0 } ::
        { x = 180.25, y = 60.0, w = 40.0, h = 20.0, turn = 90.0, radius = 0.0 } ::
        Nil

    @Test
    def testAxisAlignedBoxesStayHardEdged(): Unit \ {Assert, IO} =
        withPicture(List.map(plain, axisBoxes()), image -> {
            let mixed = List.count(p -> { let v = redOf(image, fst(p), snd(p)); v != 0 and v != 255 }, pixels());
            let lit = List.count(p -> redOf(image, fst(p), snd(p)) == 255, pixels());
            Assert.assertEq(expected = (0, 800 + 800 + 40 + 40 + 800), (mixed, lit))
        })

    /// 軸に平行な枠なしの角丸は今の画素のまま。1px の白い枠は指定の濃さ。
    @Test
    def testAxisAlignedRoundedAndBorderedPixelsArePinned(): Unit \ {Assert, IO} =
        let rounded = plain({ x = 10.0, y = 10.0, w = 40.0, h = 30.0, turn = 0.0, radius = 8.0 });
        let white = Color.rgb(1.0, 1.0, 1.0);
        let framed = drawableOf({ x = 80.0, y = 10.0, w = 40.0, h = 30.0, turn = 0.0, radius = 0.0 },
                                DrawCmd.withBorder(white, 1.0, 1.0, DrawCmd.defaultStyle(red())));
        withPicture(rounded :: framed :: Nil, image -> {
            let picked = (10, 10) :: (11, 11) :: (12, 12) :: (13, 10) :: (10, 13) :: (15, 10) :: (17, 10) :: (30, 10) :: (80, 25) :: (81, 25) :: Nil;
            let got = picked |> List.map(p -> (redOf(image, fst(p), snd(p)), greenOf(image, fst(p), snd(p))));
            Assert.assertEq(expected = (0, 0) :: (2, 0) :: (255, 0) :: (51, 0) :: (51, 0) :: (255, 0) :: (255, 0) :: (255, 0) :: (255, 255) :: (255, 0) :: Nil, got)
        })

    /// 傾いた角丸の箱の外の縁に、枠の色の初期値（白）が混ざらない。箱から 1px より離れた画素は地のまま。
    @Test
    def testTiltedRoundedBoxHasNoWhiteFringe(): Unit \ {Assert, IO} =
        let box = { x = 40.0, y = 30.0, w = 64.0, h = 48.0, turn = 15.0, radius = 16.0 };
        let white = Color.rgb(1.0, 1.0, 1.0);
        let drawable = drawableOf(box, DrawCmd.withBorder(white, 0.0, 0.0, DrawCmd.defaultStyle(red())));
        withPicture(drawable :: Nil, image -> {
            let fringe = List.count(p -> greenOf(image, fst(p), snd(p)) != 0, pixels());
            let stray = List.count(p -> {
                let (x, y) = p;
                redOf(image, x, y) != 0 and distanceOf(box, Int32.toFloat64(x) + 0.5, Int32.toFloat64(y) + 0.5) > 1.0
            }, pixels());
            Assert.assertEq(expected = (0, 0), (fringe, stray))
        })

    /// 傾いた箱に枠・縞・市松を付けても、中は今の色で、箱の外へはみ出さない。
    @Test
    def testTiltedDecoratedBoxStaysInside(): Unit \ {Assert, IO} =
        let box = { x = 40.0, y = 30.0, w = 64.0, h = 48.0, turn = 15.0, radius = 8.0 };
        let green = Color.rgb(0.0, 1.0, 0.0);
        let style = DrawCmd.defaultStyle(red())
            |> DrawCmd.withBorder(green, 4.0, 1.0)
            |> DrawCmd.withStripe(Color.rgb(0.0, 0.0, 1.0), 1.0, 4.0, 8.0, 1i32)
            |> DrawCmd.withChecker(Color.rgb(0.0, 0.0, 0.0), 0.5, 4.0);
        withPicture(drawableOf(box, style) :: Nil, image -> {
            let distance = p -> distanceOf(box, Int32.toFloat64(fst(p)) + 0.5, Int32.toFloat64(snd(p)) + 0.5);
            let stray = List.count(p -> distance(p) > 1.0 and Int32.bitwiseAnd(image.getRGB(fst(p), snd(p)), 16777215) != 0, pixels());
            let frame = List.filter(p -> distance(p) < -1.0 and distance(p) > -3.0, pixels());
            let offFrame = List.count(p -> greenOf(image, fst(p), snd(p)) != 255 or redOf(image, fst(p), snd(p)) != 0, frame);
            Assert.assertEq(expected = (0, 0), (stray, offFrame))
        })

    /// 箱の縁の式は WGSL と GLSL で 1 行ずつ対になる（GL とブラウザの WebGL2 はここでは塗れないので字で見る）。
    @Test
    def testGlslCarriesTheSameEdgeFormulaAsWgsl(): Unit \ Assert =
        let wgsl = RenderPaint.Internal.WebGpuShader.spriteWgsl();
        let glsl = RenderShader.spriteInstancedVertexShaderSource() + RenderShader.spriteInstancedFragmentShaderSource();
        let pairs =
            ("min(abs(inst1.x), abs(inst1.y)) > 0.0001 * max(abs(inst1.x), abs(inst1.y))",
             "min(abs(inst1.x), abs(inst1.y)) > 0.0001 * max(abs(inst1.x), abs(inst1.y))") ::
            ("(vertex.xy * 2.0 - 1.0) * (vec2f(2.0) / inst6.xy)", "(vertex.xy * 2.0 - 1.0) * (vec2(2.0) / inst6.xy)") ::
            ("max(0.5 * (length(pdx) + length(pdy)), 0.0001)", "max(0.5 * (length(dFdx(p)) + length(dFdy(p))), 0.0001)") ::
            ("clamp(0.5 - dOuter / pxLen, 0.0, 1.0)", "clamp(0.5 - dOuter / pxLen, 0.0, 1.0)") ::
            ("clamp(0.5 - dInner / pxLen, 0.0, 1.0)", "clamp(0.5 - dInner / pxLen, 0.0, 1.0)") ::
            ("floor(-dOuter / pxLen + 0.001) + 1.0 - i.rect.w / pxLen", "floor(-dOuter / pxLen + 0.001) + 1.0 - InstRect.w / pxLen") ::
            ("clamp(2.0 * min(hi.x, hi.y) / pxLen, 0.0, 1.0)", "clamp(2.0 * min(hi.x, hi.y) / pxLen, 0.0, 1.0)") ::
            ("rgb = (fillRgb * fa + i.border.rgb * ba) / max(fa + ba, 0.0001);", "rgb = (fillRgb * fa + InstBorder.rgb * ba) / max(fa + ba, 0.0001);") ::
            ("a = (fa + ba) * outer;", "a = (fa + ba) * outer;") ::
            Nil;
        Assert.assertTrue(List.forAll(p -> String.contains({substr = fst(p)}, wgsl) and String.contains({substr = snd(p)}, glsl), pairs))
}
