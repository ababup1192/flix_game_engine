// PixelBuffer・ImageData.generate（コードで作る絵の画素）

/// generate は (x, y) を行優先で並べ、負の大きさは空の絵にする。get は絵の外を 0 で返す。
@Test
def testImageDataGenerateIsRowMajor(): Unit \ Assert =
    let image = ImageData.generate(3, 2, (x, y) -> y * 10 + x);
    Assert.assertEq(expected = (Vector#{0, 1, 2, 10, 11, 12}, 12, 0, 0), (image#argb, ImageData.get({ x = 2, y = 1 }, image), ImageData.get({ x = 3, y = 0 }, image), ImageData.generate(-1, 4, (_, _) -> 1)#width))

/// fill は全画素が同じ色。
@Test
def testImageDataFillIsUniform(): Unit \ Assert =
    Assert.assertEq(expected = Vector#{7, 7, 7, 7}, ImageData.fill(2, 2, 7)#argb)

/// fillRect は左上からはみ出した分を捨て、範囲内だけ塗る。
@Test
def testPixelBufferFillRectClips(): Unit \ Assert =
    let image: ImageData.ImageData = region rc {
        let buffer = PixelBuffer.empty(rc, 4, 3);
        PixelBuffer.fillRect({ x = -1, y = 1, width = 3, height = 5 }, 9, buffer);
        PixelBuffer.toImage(buffer)
    };
    Assert.assertEq(expected = Vector#{0, 0, 0, 0, 9, 9, 0, 0, 9, 9, 0, 0}, image#argb)

/// 半径 1 の円は十字の 5 画素（距離 √2 の角は入らない）・半径 0 は 1 画素・負は何もしない。
@Test
def testPixelBufferDiskShape(): Unit \ Assert =
    let image: ImageData.ImageData = region rc {
        let buffer = PixelBuffer.empty(rc, 5, 3);
        PixelBuffer.disk({ center = { x = 1, y = 1 }, radius = 1 }, 1, buffer);
        PixelBuffer.disk({ center = { x = 4, y = 1 }, radius = 0 }, 2, buffer);
        PixelBuffer.disk({ center = { x = 3, y = 1 }, radius = -1 }, 3, buffer);
        PixelBuffer.toImage(buffer)
    };
    Assert.assertEq(expected = Vector#{0, 1, 0, 0, 0, 1, 1, 1, 0, 2, 0, 1, 0, 0, 0}, image#argb)

/// 円が範囲の外へはみ出しても落ちず、範囲内の分だけ塗る。
@Test
def testPixelBufferDiskClipsAtEdges(): Unit \ Assert =
    let image: ImageData.ImageData = region rc {
        let buffer = PixelBuffer.empty(rc, 2, 2);
        PixelBuffer.disk({ center = { x = -1, y = -1 }, radius = 2 }, 5, buffer);
        PixelBuffer.toImage(buffer)
    };
    Assert.assertEq(expected = Vector#{5, 0, 0, 0}, image#argb)

/// 線は両端を含み、斜めは 1 画素ずつ進み、範囲の外へ伸びても落ちない。
@Test
def testPixelBufferLineIncludesEndpoints(): Unit \ Assert =
    let image: ImageData.ImageData = region rc {
        let buffer = PixelBuffer.empty(rc, 4, 4);
        PixelBuffer.line({ x = 0, y = 0 }, { x = 3, y = 3 }, 1, buffer);
        PixelBuffer.line({ x = 3, y = 0 }, { x = 8, y = 0 }, 2, buffer);
        PixelBuffer.toImage(buffer)
    };
    Assert.assertEq(expected = Vector#{1, 0, 0, 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1}, image#argb)

/// a から b への線を 6×4 に引いた画素。
def lineImage(a: PixelBuffer.Point, b: PixelBuffer.Point): Vector[Int32] = region rc {
    let buffer = PixelBuffer.empty(rc, 6, 4);
    PixelBuffer.line(a, b, 1, buffer);
    PixelBuffer.toImage(buffer)#argb
}

/// 逆向きの線も同じ画素を塗る。
@Test
def testPixelBufferLineIsSymmetric(): Unit \ Assert =
    Assert.assertEq(expected = lineImage({ x = 0, y = 0 }, { x = 5, y = 2 }), lineImage({ x = 5, y = 2 }, { x = 0, y = 0 }))

/// toImage の後に描き足しても、出した絵は変わらない。
@Test
def testPixelBufferToImageIsSnapshot(): Unit \ Assert =
    let (before, after) = region rc {
        let buffer = PixelBuffer.empty(rc, 2, 1);
        let image = PixelBuffer.toImage(buffer);
        PixelBuffer.set({ x = 0, y = 0 }, 4, buffer);
        (image#argb, PixelBuffer.get({ x = 0, y = 0 }, buffer))
    };
    Assert.assertEq(expected = (Vector#{0, 0}, 4), (before, after))

/// 12×8 の画素（x は −6.. ・y は −3..・負の座標を含む）の v = 0.3 + i / 400・段 3 での段の番号。
def ditherSweep(size: Dither.BayerSize): Vector[Int32] =
    List.toVector(List.map(i -> Dither.toLevels(0.3 + Int32.toFloat64(i) / 400.0, 3, size, Int32.remainder(i, 12) - 6, i / 12 - 3), List.range(0, 96)))

/// toLevels の Bayer4 での段の並び。
@Test
def testDitherToLevelsBayer4Sweep(): Unit \ Assert =
    Assert.assertEq(expected = Vector#{0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 0, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 2, 1}, ditherSweep(Dither.BayerSize.Bayer4))

/// toLevels の Bayer8 での段の並び。
@Test
def testDitherToLevelsBayer8Sweep(): Unit \ Assert =
    Assert.assertEq(expected = Vector#{0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 1, 2, 1}, ditherSweep(Dither.BayerSize.Bayer8))

/// 範囲の外の値は端の段へ寄り、段が 2 未満なら 0。
@Test
def testDitherToLevelsClampsAndDegenerate(): Unit \ Assert =
    Assert.assertEq(expected = Vector#{0, 1, 0, 6}, Vector#{Dither.toLevels(-0.5, 2, Dither.BayerSize.Bayer4, 0, 0), Dither.toLevels(1.5, 2, Dither.BayerSize.Bayer4, 0, 0), Dither.toLevels(0.7, 1, Dither.BayerSize.Bayer8, 1, 1), Dither.toLevels(0.7, 9, Dither.BayerSize.Bayer8, -3, -5)})
