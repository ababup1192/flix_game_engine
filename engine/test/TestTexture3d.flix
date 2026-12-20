// TestTexture3d — 3D の材質が読む絵（寸法の検査・PNG の読み戻し・中身の鍵と名前）。
mod TestTexture3d {
    import java.awt.image.BufferedImage
    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.System
    import javax.imageio.ImageIO

    /// 左上が赤・右上が緑・左下が青・右下が白の 2 × 2（不透明）。
    def quad(): Vector[Int32] = Vector#{ -65536, -16711936, -16776961, -1 }

    def quadTexture(): Texture3d.Texture3d =
        match Texture3d.fromArgb(2, 2, quad()) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    /// argb の 2 × 2 を PNG のバイトにする。
    def pngOf(argb: Vector[Int32]): Vector[Int8] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let image = new BufferedImage(2, 2, BufferedImage.TYPE_INT_ARGB);
        Vector.forEachWithIndex((k, c) -> image.setRGB(Int32.remainder(k, 2), k / 2, c), argb);
        let out = new ByteArrayOutputStream();
        discard ImageIO.write(image, "png", out);
        Array.toVector(out.toByteArray())
    }

    /// 画素の数が幅 × 高さでなければ Err。
    @Test
    def testFromArgbRejectsCountMismatch(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Texture3d.fromArgb(2, 2, Vector#{ 0, 0, 0 })))

    /// 辺が 0 なら Err。
    @Test
    def testFromArgbRejectsZeroSide(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Texture3d.fromArgb(0, 1, Vector.empty())))

    /// 辺が上限を超えれば Err。
    @Test
    def testFromArgbRejectsTooWide(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Texture3d.fromArgb(Texture3d.maxSide() + 1, 1, Vector.repeat(Texture3d.maxSide() + 1, 0))))

    /// 2 × 2 の PNG を読むと、行 0 が絵の上の ARGB に戻る。
    @Test
    def testDecodeReadsPngRows(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Ok(quad()), Texture3d.decodeUsing(TestDecoder.imageIo(), pngOf(quad())) |> Result.map(TestDecoder.pixelsOf))

    /// PNG でも JPEG でもないバイトは Err。
    @Test
    def testDecodeRejectsGarbage(): Unit \ {Assert, IO} =
        Assert.assertTrue(Result.isErr(Texture3d.decodeUsing(TestDecoder.imageIo(), Vector#{ 1i8, 2i8, 3i8 })))

    /// decoder が返す画素から作る（バイトを解くのは decoder だけ）。
    @Test
    def testDecodeUsingBuildsFromTheDecodedImage(): Unit \ {Assert, IO} =
        let decoder = ImageData.decoderOf(_ -> checked_ecast(Ok({ width = 2, height = 2, argb = quad() })));
        Assert.assertEq(expected = Ok(quad()), Texture3d.decodeUsing(decoder, Vector#{ 1i8 }) |> Result.map(TestDecoder.pixelsOf))

    /// decoder の Err はそのまま Err。
    @Test
    def testDecodeUsingKeepsTheDecoderError(): Unit \ {Assert, IO} =
        Assert.assertTrue(Result.isErr(Texture3d.decodeUsing(ImageData.failingDecoder("読めない"), Vector#{ 1i8 })))

    /// decoder の画素の数が寸法と合わなければ Err（fromArgb と同じ決まり）。
    @Test
    def testDecodeUsingRejectsCountMismatch(): Unit \ {Assert, IO} =
        let decoder = ImageData.decoderOf(_ -> checked_ecast(Ok({ width = 2, height = 2, argb = Vector#{ 0 } })));
        Assert.assertTrue(Result.isErr(Texture3d.decodeUsing(decoder, Vector#{ 1i8 })))

    def computeGrid(): Texture3d.ComputeGrid =
        { hz = 60, step = "step", resolve = "resolve", a = 1.0, b = 0.0, c = 0.0 }

    /// 追加値が空なら従来の材質と同じテクスチャとして読める。
    @Test
    def testEmptyGridParamsKeepTextureName(): Unit \ Assert =
        let old = Texture3d.withComputeGrid(computeGrid(), quadTexture());
        let next = Texture3d.withComputeGridParams(computeGrid(), Vector#{}, quadTexture());
        Assert.assertEq(expected = Ok(Texture3d.name(old)), Result.map(Texture3d.name, next))

    /// 初期画像が同じでも異なる固定値は履歴を共有しない。動的入力の更新は同じ状態を使う。
    @Test
    def testGridInputsKeepDistinctSimulations(): Unit \ Assert =
        let first = Texture3d.withComputeGridParams(computeGrid(), Vector#{1.0}, quadTexture());
        let second = Texture3d.withComputeGridParams(computeGrid(), Vector#{2.0}, quadTexture());
        let checked = forM (
            a <- first;
            b <- second;
            updated <- Texture3d.withGridInputs(Vector#{0.5}, a);
            other <- Texture3d.withGridInputs(Vector#{0.5}, b)
        ) yield (
            Texture3d.name(a) == Texture3d.name(updated),
            Texture3d.isSameContent(a, updated),
            Texture3d.name(updated) != Texture3d.name(other),
            Texture3d.contentSha256(updated) != Texture3d.contentSha256(other),
            not Texture3d.isSameContent(updated, other),
            Texture3d.gridInputsOf(updated)
        );
        Assert.assertEq(expected = Ok((true, true, true, true, true, Vector#{0.5})), checked)

    /// 先頭 vec4f を除き、残り 240 バイトに収まる 60 個まで。格子以外と f32 の範囲外は拒否。
    @Test
    def testGridInputBounds(): Unit \ Assert =
        let grid = Texture3d.withComputeGrid(computeGrid(), quadTexture());
        let limit = Vector.repeat(60, 1.0);
        let overflow = Vector.repeat(61, 1.0);
        Assert.assertEq(expected = (true, true, true, true), (
            Result.isOk(Texture3d.withGridInputs(limit, grid)),
            Result.isErr(Texture3d.withComputeGridParams(computeGrid(), overflow, quadTexture())),
            Result.isErr(Texture3d.withGridInputs(Vector#{1.0e40}, grid)),
            Result.isErr(Texture3d.withGridInputs(Vector#{}, quadTexture()))
        ))

    /// 同じ画素なら同じ鍵。
    @Test
    def testContentHashFollowsPixels(): Unit \ Assert =
        let again = Texture3d.fromArgb(2, 2, quad()) |> Result.map(Texture3d.contentHash);
        Assert.assertEq(expected = Ok(Texture3d.contentHash(quadTexture())), again)

    /// 1 画素違えば名前（中身の 64 bit の鍵）が違う。
    // WhyNot: contentHash の違いで見ない — make hash-collide-check は contentHash を下位 4 bit に絞り、違う画素を同じ鍵にする（名前は絞らない）。
    @Test
    def testNameFollowsPixels(): Unit \ Assert =
        let changed = Texture3d.fromArgb(2, 2, Vector.update(0, -1, quad())) |> Result.map(Texture3d.name);
        Assert.assertTrue(changed != Ok(Texture3d.name(quadTexture())))

    /// 寸法が違えば、画素の並びが同じでも名前が違う（2 × 2 と 4 × 1）。
    @Test
    def testNameIncludesSize(): Unit \ Assert =
        Assert.assertEq(expected = false,
            Texture3d.fromArgb(4, 1, quad()) |> Result.map(Texture3d.name) == Ok(Texture3d.name(quadTexture())))

    /// 名前は "tex3d:" と 16 進 16 字。
    @Test
    def testNameIsPrefixAndSixteenHexDigits(): Unit \ Assert =
        let t = quadTexture();
        let digits = String.drop(6, Texture3d.name(t));
        Assert.assertEq(expected = (true, 16, true),
            (String.startsWith(prefix = "tex3d:", Texture3d.name(t)), String.length(digits), String.forAll(c -> Char.isDigit(c) or (c >= 'a' and c <= 'f'), digits)))

    /// 画素の同じ 2 枚は同じ中身・1 画素違う絵と寸法の違う絵は違う中身。
    @Test
    def testIsSameContentComparesPixelsAndSize(): Unit \ Assert =
        let other = (w: Int32, h: Int32, argb: Vector[Int32]) -> Texture3d.fromArgb(w, h, argb) |> Result.map(Texture3d.isSameContent(quadTexture()));
        Assert.assertEq(expected = (Ok(true), Ok(false), Ok(false)),
            (other(2, 2, quad()), other(2, 2, Vector.update(0, -1, quad())), other(4, 1, quad())))

    /// 中身の SHA-256 は 16 進 64 字で、1 画素違えば違う。
    @Test
    def testContentSha256FollowsPixels(): Unit \ Assert =
        let changed = Texture3d.fromArgb(2, 2, Vector.update(0, -1, quad())) |> Result.map(Texture3d.contentSha256);
        Assert.assertEq(expected = (64, true), (String.length(Texture3d.contentSha256(quadTexture())), changed != Ok(Texture3d.contentSha256(quadTexture()))))

    /// srgbToLinearColor は 3 成分をそれぞれ srgbToLinear へ通す（0.5 は約 0.214）。
    @Test
    def testSrgbToLinearColorConvertsEachChannel(): Unit \ Assert =
        let c = Texture3d.srgbToLinearColor(Color.rgb(0.5, 0.25, 1.5));
        Assert.assertEq(expected = (Texture3d.srgbToLinear(0.5), Texture3d.srgbToLinear(0.25), Texture3d.srgbToLinear(1.5)), (c#r, c#g, c#b))

    /// 段の平均の色空間: 材質の絵は Srgb。
    @Test
    def testMipSpaceOfMaterialTextureIsSrgb(): Unit \ Assert =
        Assert.assertEq(expected = Texture3d.ColorSpace.Srgb, Texture3d.mipSpaceOf(Texture3d.TextureUse.MaterialTexture))

    /// 段の平均の色空間: 法線マップは Linear。
    @Test
    def testMipSpaceOfNormalMapIsLinear(): Unit \ Assert =
        Assert.assertEq(expected = Texture3d.ColorSpace.Linear, Texture3d.mipSpaceOf(Texture3d.TextureUse.NormalMap))

    /// 段の平均の色空間: lightmap はその colorSpace のまま。
    @Test
    def testMipSpaceOfLightmapIsItsSpace(): Unit \ Assert =
        Assert.assertEq(expected = Texture3d.ColorSpace.Linear, Texture3d.mipSpaceOf(Texture3d.TextureUse.Lightmap(Texture3d.ColorSpace.Linear)))

    /// Srgb の絵は SrgbCurve で平均する。
    @Test
    def testMipAverageOfSrgbIsSrgbCurve(): Unit \ Assert =
        Assert.assertEq(expected = Mip.Average.SrgbCurve, Texture3d.mipAverageOf(Texture3d.ColorSpace.Srgb))

    /// 0〜1 を 1/20000 刻みで見た、表の版と式の差の最大（srgbToLinear と linearToSrgb の大きい方）。
    def maxLutError(): Float64 =
        let lut = Texture3d.colorLut();
        List.range(0, 20001) |> List.foldLeft((acc, k) -> {
            let x = Int32.toFloat64(k) / 20000.0;
            let a = Float64.abs(Texture3d.srgbToLinearLut(lut, x) - Texture3d.srgbToLinear(x));
            let b = Float64.abs(Texture3d.linearToSrgbLut(lut, x) - Texture3d.linearToSrgb(x));
            Float64.max(acc, Float64.max(a, b))
        }, 0.0)

    /// 表の版と式の差は 8bit の 1 段の 1/100（3.9e-5）未満。
    @Test
    def testColorLutStaysWithinHundredthOfAStep(): Unit \ Assert =
        Assert.assertTrue(maxLutError() < 3.9e-5)

    /// 0〜1 の外は式と同じ値（1 を超える値は伸ばし、負は linearToSrgb で 0）。
    @Test
    def testColorLutOutsideRangeIsFormula(): Unit \ Assert =
        let lut = Texture3d.colorLut();
        Assert.assertEq(expected = (Texture3d.srgbToLinear(1.5), Texture3d.linearToSrgb(2.0), Texture3d.linearToSrgb(-0.5)),
            (Texture3d.srgbToLinearLut(lut, 1.5), Texture3d.linearToSrgbLut(lut, 2.0), Texture3d.linearToSrgbLut(lut, -0.5)))

    // ── 機種の側の絵 ──

    def platformImage(key: String): ImageData.PlatformImage = { key = key, width = 4, height = 2 }

    /// 道の絵を持てる decoder（platformImage は Some(key = 道 + "@v1")・decode はいつも Err）。
    def holdingDecoder(): ImageData.ImageDecoder =
        { platformImage = path -> checked_ecast(Some(platformImage("${path}@v1"))) | ImageData.failingDecoder("bytes を解いた") }

    /// 機種の側の絵は key を在りかに持つ。
    @Test
    def testFromPlatformImageKeepsTheKey(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Texture3d.Source.PlatformImage("a.jpg@v1")),
            Texture3d.fromPlatformImage(platformImage("a.jpg@v1")) |> Result.map(Texture3d.sourceOf))

    /// 同じ key なら同じ中身の鍵。
    @Test
    def testPlatformImageHashFollowsKey(): Unit \ Assert =
        Assert.assertEq(expected = Texture3d.fromPlatformImage(platformImage("a.jpg@v1")) |> Result.map(Texture3d.contentHash),
            Texture3d.fromPlatformImage(platformImage("a.jpg@v1")) |> Result.map(Texture3d.contentHash))

    /// 版が違えば違う名前（中身の 64 bit の鍵）で、違う中身。
    @Test
    def testPlatformImageNameDiffersByVersion(): Unit \ Assert =
        let v1 = Texture3d.fromPlatformImage(platformImage("a.jpg@v1"));
        let v2 = Texture3d.fromPlatformImage(platformImage("a.jpg@v2"));
        Assert.assertEq(expected = (true, Ok(false)),
            ((v1 |> Result.map(Texture3d.name)) != (v2 |> Result.map(Texture3d.name)),
             Result.flatMap(a -> Result.map(Texture3d.isSameContent(a), v2), v1)))

    /// 機種の側の絵も辺が 0 なら Err。
    @Test
    def testFromPlatformImageRejectsZeroSide(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Texture3d.fromPlatformImage({ key = "a.jpg@v1", width = 0, height = 2 })))

    /// 道の絵を持てる decoder なら、bytes を解かずに機種の側の絵を使う。
    @Test
    def testDecodeAtUsingPrefersThePlatformImage(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Ok(Texture3d.Source.PlatformImage("a.jpg@v1")),
            Texture3d.decodeAtUsing(holdingDecoder(), "a.jpg", Vector#{ 1i8 }) |> Result.map(Texture3d.sourceOf))

    /// 道の絵を持てない decoder なら bytes を解く。
    @Test
    def testDecodeAtUsingFallsBackToBytes(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Ok(Texture3d.Source.Argb(quad())),
            Texture3d.decodeAtUsing(TestDecoder.imageIo(), "a.jpg", pngOf(quad())) |> Result.map(Texture3d.sourceOf))

    /// 機種の側の絵は上限を超えても縮めず、縮めないことを 1 行言う。
    @Test
    def testLimitSizeKeepsPlatformImage(): Unit \ {Assert, IO} =
        let old = System.err;
        let buf = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buf, true));
        let size = Texture3d.fromPlatformImage(platformImage("a.jpg@v1")) |> Result.map(Texture3d.limitSize(1)) |> Result.map(t -> (Texture3d.width(t), Texture3d.height(t)));
        System.setErr(old);
        Assert.assertEq(expected = (Ok((4, 2)), true), (size, String.contains(substr = "a.jpg@v1", buf.toString())))

    @Test
    def testTiledHeightNormals(): Unit \ Assert =
        let pixel = (r,g,b) -> -16777216 + r * 65536 + g * 256 + b;
        let flat = pixel(128,128,255);
        let neg = pixel(38,128,218);
        let pos = pixel(218,128,218);
        let got = Texture3d.normalFromHeights(3,1,Vector#{0.0,2.0,0.0});
        Assert.assertEq(expected = Texture3d.fromArgb(3,1,Vector#{neg,flat,pos}) |> Result.map(Texture3d.name), Result.map(Texture3d.name,got));
        Assert.assertTrue(Result.isErr(Texture3d.normalFromHeights(2,2,Vector#{0.0})));
        Assert.assertTrue(Result.isErr(Texture3d.normalFromHeights(0,2,Vector#{})))
}
