// SoftRaster.blendPixel の合成式を具体値で固定する。
// GL 側（RenderSprite.applyBlend + シェーダの premultiply）と同じ式であることの pin:
//   Normal   = ふつうの半透明合成（SrcOver）
//   Add      = 明るく足す（255 でクランプ）
//   Multiply = 暗く沈める（白は素通し・黒は黒・alpha 0 で何も変えない）
mod TestSoftRaster {
    import java.awt.image.BufferedImage
    import java.io.File
    import javax.imageio.ImageIO

    /// ARGB int の組み立て（テスト入力用）。
    def argb(a: Int32, r: Int32, g: Int32, b: Int32): Int32 =
        Int32.leftShift(a, 24)
            |> Int32.bitwiseOr(Int32.leftShift(r, 16))
            |> Int32.bitwiseOr(Int32.leftShift(g, 8))
            |> Int32.bitwiseOr(b)

    /// 出力の比較は (a, r, g, b) のタプルで行う（負の ARGB int を直接比べると読みにくい）。
    def channels(p: Int32): (Int32, Int32, Int32, Int32) =
        let c = shift -> Int32.bitwiseAnd(Int32.logicalRightShift(dist = shift, p), 255);
        (c(24), c(16), c(8), c(0))

    // ── Add ──

    // 加算は dst + src×a/255。b は 240+25=265 → 255 にクランプされる。
    @Test
    def testAddSumsAndClamps(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Add,
            argb(128, 200, 100, 50), argb(255, 100, 200, 240));
        Assert.assertEq(expected = (255, 200, 250, 255), channels(out))

    // ── Multiply ──

    // 白は乗算の単位元 — 白い光を掛けても下の絵は変わらない。
    @Test
    def testMultiplyWhiteIsIdentity(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Multiply,
            argb(255, 255, 255, 255), argb(255, 12, 34, 56));
        Assert.assertEq(expected = (255, 12, 34, 56), channels(out))

    // 黒は全部を吸収する — 不透明な黒のオーバーレイは下の絵を真っ黒にする。
    @Test
    def testMultiplyBlackAbsorbs(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Multiply,
            argb(255, 0, 0, 0), argb(255, 200, 100, 50));
        Assert.assertEq(expected = (255, 0, 0, 0), channels(out))

    // alpha 0 は恒等 — 完全にフェードアウトしたオーバーレイは絵を明るくも暗くもしない
    // （glBlendFunc の因子切替だけで作ると a=0 で逆に明るくなる。この pin がその再発防止）。
    @Test
    def testMultiplyZeroAlphaIsIdentity(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Multiply,
            argb(0, 0, 0, 0), argb(255, 77, 88, 99));
        Assert.assertEq(expected = (255, 77, 88, 99), channels(out))

    // 半透明の黒（a=128）は半分だけ暗くする。
    @Test
    def testMultiplyHalfAlphaDims(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Multiply,
            argb(128, 0, 0, 0), argb(255, 200, 100, 50));
        Assert.assertEq(expected = (255, 99, 49, 24), channels(out))

    // ── Normal（SrcOver）──

    // 半透明の赤を緑の上に重ねると、赤と緑が半々に混ざる。
    @Test
    def testNormalIsSrcOver(): Unit \ Assert =
        let out = SoftRaster.blendPixel(DrawCmd.BlendMode.Normal,
            argb(128, 200, 0, 0), argb(255, 0, 200, 0));
        Assert.assertEq(expected = (255, 100, 99, 0), channels(out))

    // ── 描き出せない指定の報告（バックエンド同値の見張り） ──

    /// 最小の Drawable（属性は個々のテストで上書きする）。
    def drawable(texture: String, style: Option[GameEngine.BoxStyle]): GameEngine.Drawable =
        DrawCmd.make({
          texture = texture, position = { x = 0.0, y = 0.0 }, scale = { x = 1.0, y = 1.0 },
          rotation = 0.0, color = { r = 1.0, g = 1.0, b = 1.0 }, alpha = 1.0,
          centered = false, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
          zIndex = 0, style = style, clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0 })

    def someStyle(): Option[GameEngine.BoxStyle] =
        Some(DrawCmd.defaultStyle({ r = 1.0, g = 1.0, b = 1.0 }))

    /// 単色の box に付けた style は描ける（＝報告に出ない）。テクスチャと文字に付けた style は
    /// この経路では絵に出ないので、件数つきで報告される。
    @Test
    def testDroppedReportsStyleOnTexturedAndText(): Unit \ Assert =
        let ds = drawable("", someStyle()) ::
                 drawable("hero", someStyle()) ::
                 drawable("font_ui", someStyle()) ::
                 drawable("hero", None) :: Nil;
        let got = SoftRaster.dropped(ds) |> List.map(x -> (x#attr, x#count));
        Assert.assertEq(expected = ("style on textured sprite", 1) :: ("style on text", 1) :: Nil, got)

    /// 落とす物が無ければ報告は空（毎回の描き出しに無意味な行を出さない）。
    @Test
    def testDroppedIsEmptyWhenNothingLost(): Unit \ Assert =
        let ds = drawable("", someStyle()) :: drawable("hero", None) :: Nil;
        Assert.assertEq(expected = 0, List.length(SoftRaster.dropped(ds)))

    // ══════════════════════════════════════════════════════════════
    // 頂点色つき多角形（grad）の補間 — GL の頂点色補間と同じ線形の式であることの pin
    // ══════════════════════════════════════════════════════════════

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }
    def white(): Color = { r = 1.0, g = 1.0, b = 1.0 }

    /// 上 2 頂点 top・下 2 頂点 bottom の縦グラデ四角（0,0)-(4,4)。
    def vgradQuad(top: Color, bottom: Color): GameEngine.PolygonRenderCmd =
        { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 }
                  :: { x = 4.0, y = 4.0 } :: { x = 0.0, y = 4.0 } :: Nil,
          color = top, alpha = 1.0, zIndex = 0, clip = None,
          blend = DrawCmd.BlendMode.Normal,
          triangles = None, texture = None, grad = Some({ color = top, alpha = 1.0 } :: { color = top, alpha = 1.0 }
                   :: { color = bottom, alpha = 1.0 } :: { color = bottom, alpha = 1.0 } :: Nil) }

    //   (0,0)黒 ── (4,0)黒
    //     │  y=1.5 の点は上下の 0.375 地点 → 灰 0.375（=3/8。二進で正確）
    //   (0,4)白 ── (4,4)白
    @Test
    def testGradSampleInterpolatesVertically(): Unit \ Assert =
        let tris = DrawCmd.gradTriangles(vgradQuad(black(), white()));
        let got = SoftRaster.gradSample(tris, { x = 0.5, y = 1.5 })
            |> Option.map(t -> (t#color#r, t#color#g, t#color#b, t#alpha));
        Assert.assertEq(expected = Some((0.375, 0.375, 0.375, 1.0)), got)

    /// 色列が頂点より短いときは残りを color（ここでは青）で補い、濃さは頂点 α × 全体 α。
    /// 角の真上でサンプルすると重みが (1,0,0) になるので、期待値が丸め無しで決まる。
    @Test
    def testGradShortListFallsBackToBaseColorAndFoldsAlpha(): Unit \ Assert =
        let red: Color = { r = 1.0, g = 0.0, b = 0.0 };
        let blue: Color = { r = 0.0, g = 0.0, b = 1.0 };
        let tri: GameEngine.PolygonRenderCmd =
            { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 4.0 } :: Nil,
              color = blue, alpha = 0.5, zIndex = 0, clip = None,
              blend = DrawCmd.BlendMode.Normal,
              triangles = None, texture = None, grad = Some({ color = red, alpha = 0.5 } :: Nil) };
        let tris = DrawCmd.gradTriangles(tri);
        let sampleAt = at -> SoftRaster.gradSample(tris, at)
            |> Option.map(t -> (t#color#r, t#color#b, t#alpha));
        // 頂点 0 = 渡した赤（α = 0.5×0.5）、頂点 1 = 補われた青（α = 1×0.5）。
        Assert.assertEq(
            expected = (Some((1.0, 0.0, 0.25)), Some((0.0, 1.0, 0.5))),
            (sampleAt({ x = 0.0, y = 0.0 }), sampleAt({ x = 4.0, y = 0.0 })))

    /// 縦グラデ四角を 4×4 の PNG 画素に描き出すと、各行の画素中心 (y+0.5)/4 の位置の
    /// 中間色が出る（0..255 へは argb の四捨五入。黒→白なら 32 / 96 / 159 / 223）。
    /// フォントは描かないが RasterReq の配管上 TTF の実パスが要るため、リポジトリ内の
    /// 資産を相対参照する（テストの cwd = engine_tools/ 前提）。
    @Test
    def testVgradRendersMiddleColors(): Unit \ {Assert, IO} =
        let img: BufferedImage = SoftRaster.renderToImage({
            drawables = Nil, polygons = vgradQuad(black(), white()) :: Nil,
            design = { x = 4.0, y = 4.0 }, scale = 1, background = black(),
            texturePath = Map.empty(),
            fontTtf = "test/assets/Xolonium-Regular.ttf",
            fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                          ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
            outPath = "", shapeAntialias = true, textAntialias = true, scenes = Nil, generated = Nil }, SoftRaster.noExtras());
        let grayAt = y -> { let (_, r, _, _) = channels(img.getRGB(1i32, y)); r };
        Assert.assertEq(expected = 32 :: 96 :: 159 :: 223 :: Nil,
            grayAt(0i32) :: grayAt(1i32) :: grayAt(2i32) :: grayAt(3i32) :: Nil)

    // ── 絵を貼った多角形（PolygonRenderCmd#texture） ──

    /// 2×2 の絵（左上 赤・右上 緑・左下 青・右下 白）を、4×4 の画面いっぱいの四角に uv 0..1 で貼ると、
    /// 四隅の画素にはそれぞれの角の色がそのまま出る（画素中心の uv は 0.125 / 0.875 で、端の外は端の色）。
    @Test
    def testTexturedPolygonMapsCornersOfTexture(): Unit \ {Assert, IO} =
        let quad: GameEngine.PolygonRenderCmd =
            { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 4.0, y = 4.0 } :: { x = 0.0, y = 4.0 } :: Nil,
              color = white(), alpha = 1.0, zIndex = 0, clip = None, blend = DrawCmd.BlendMode.Normal,
              grad = None, triangles = Some(Vector#{0, 1, 2, 0, 2, 3}),
              texture = Some(DrawCmd.polyTexture("corners", { x = 0.0, y = 0.0 } :: { x = 1.0, y = 0.0 } :: { x = 1.0, y = 1.0 } :: { x = 0.0, y = 1.0 } :: Nil)) };
        let corners = Vector#{argb(255, 255, 0, 0), argb(255, 0, 255, 0), argb(255, 0, 0, 255), argb(255, 255, 255, 255)};
        let img: BufferedImage = SoftRaster.renderToImage({
            drawables = Nil, polygons = quad :: Nil,
            design = { x = 4.0, y = 4.0 }, scale = 1, background = black(),
            texturePath = Map.empty(),
            fontTtf = "test/assets/Xolonium-Regular.ttf",
            fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                          ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
            outPath = "", shapeAntialias = true, textAntialias = true, scenes = Nil,
            generated = { name = "corners", key = "corners", image = { width = 2, height = 2, argb = corners } } :: Nil }, SoftRaster.noExtras());
        let at = (x, y) -> channels(img.getRGB(x, y));
        Assert.assertEq(expected = (255, 255, 0, 0) :: (255, 0, 255, 0) :: (255, 0, 0, 255) :: (255, 255, 255, 255) :: Nil,
            at(0i32, 0i32) :: at(3i32, 0i32) :: at(0i32, 3i32) :: at(3i32, 3i32) :: Nil)

    /// alphaOnly = true はテクスチャの RGB を無視して α だけを tint 色で描く。
    @Test
    def testAlphaOnlyMaskWritesAlphaToRedChannel(): Unit \ {Assert, IO} =
        let baseTex = DrawCmd.polyTexture("maskSrc", { x = 0.0, y = 0.0 } :: { x = 1.0, y = 0.0 } :: { x = 1.0, y = 1.0 } :: { x = 0.0, y = 1.0 } :: Nil);
        let quad: GameEngine.PolygonRenderCmd =
            { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 4.0, y = 4.0 } :: { x = 0.0, y = 4.0 } :: Nil,
              color = { r = 1.0, g = 0.0, b = 0.0 }, alpha = 1.0, zIndex = 0, clip = None, blend = DrawCmd.BlendMode.Add,
              grad = None, triangles = Some(Vector#{0, 1, 2, 0, 2, 3}),
              texture = Some({ alphaOnly = true | baseTex }) };
        // 左列は青色だが α=255、右列は白色だが α=0。
        let pixels = Vector#{argb(255, 0, 0, 255), argb(0, 255, 255, 255), argb(255, 0, 0, 255), argb(0, 255, 255, 255)};
        let img: BufferedImage = SoftRaster.renderToImage({
            drawables = Nil, polygons = quad :: Nil,
            design = { x = 4.0, y = 4.0 }, scale = 1, background = black(),
            texturePath = Map.empty(),
            fontTtf = "test/assets/Xolonium-Regular.ttf",
            fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                          ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
            outPath = "", shapeAntialias = true, textAntialias = true, scenes = Nil,
            generated = { name = "maskSrc", key = "maskSrc", image = { width = 2, height = 2, argb = pixels } } :: Nil }, SoftRaster.noExtras());
        let at = (x, y) -> channels(img.getRGB(x, y));
        Assert.assertEq(expected = (255, 255, 0, 0) :: (255, 0, 0, 0) :: Nil,
            at(0i32, 0i32) :: at(3i32, 0i32) :: Nil)

    /// alphaMask はマスクテクスチャの指定チャンネルで α を絞り、Inverted で反転する。
    @Test
    def testAlphaMaskClipsByChannelAndMode(): Unit \ {Assert, IO} =
        let uvs = { x = 0.0, y = 0.0 } :: { x = 1.0, y = 0.0 } :: { x = 1.0, y = 1.0 } :: { x = 0.0, y = 1.0 } :: Nil;
        let renderMode = mode -> {
            let mask: DrawCmd.PolyAlphaMask = {
                texture = "maskAtlas",
                uvRect = { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } },
                channel = DrawCmd.MaskChannel.Red,
                mode = mode
            };
            let baseTex = DrawCmd.polyTexture("solid", uvs);
            let quad: GameEngine.PolygonRenderCmd =
                { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 4.0, y = 4.0 } :: { x = 0.0, y = 4.0 } :: Nil,
                  color = white(), alpha = 1.0, zIndex = 0, clip = None, blend = DrawCmd.BlendMode.Normal,
                  grad = None, triangles = Some(Vector#{0, 1, 2, 0, 2, 3}),
                  texture = Some({ alphaMask = Some(mask) | baseTex }) };
            let solidPx = Vector#{argb(255, 255, 255, 255), argb(255, 255, 255, 255), argb(255, 255, 255, 255), argb(255, 255, 255, 255)};
            // 左半分 R=255・右半分 R=0 のマスク。
            let maskPx = Vector#{argb(255, 255, 0, 0), argb(255, 0, 0, 0), argb(255, 255, 0, 0), argb(255, 0, 0, 0)};
            let img = SoftRaster.renderToImage({
                drawables = Nil, polygons = quad :: Nil,
                design = { x = 4.0, y = 4.0 }, scale = 1, background = black(),
                texturePath = Map.empty(),
                fontTtf = "test/assets/Xolonium-Regular.ttf",
                fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                              ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
                outPath = "", shapeAntialias = true, textAntialias = true, scenes = Nil,
                generated = { name = "solid", key = "solid", image = { width = 2, height = 2, argb = solidPx } }
                         :: { name = "maskAtlas", key = "maskAtlas", image = { width = 2, height = 2, argb = maskPx } } :: Nil }, SoftRaster.noExtras());
            (channels(img.getRGB(0i32, 0i32)), channels(img.getRGB(3i32, 0i32)))
        };
        Assert.assertEq(
            expected = (((255, 255, 255, 255), (255, 0, 0, 0)), ((255, 0, 0, 0), (255, 255, 255, 255))),
            (renderMode(DrawCmd.MaskMode.Normal), renderMode(DrawCmd.MaskMode.Inverted)))

    // ── テクスチャのキャッシュ（コマ列で 1 回だけ読む） ──

    /// 1 色で塗った 4×4 の PNG を書く（テクスチャのファイルの代わり）。
    def writeSolidPng(path: String, rgb: Int32): Unit \ IO =
        let img = new BufferedImage(4i32, 4i32, 2i32);
        List.range(0, 16) |> List.forEach(i -> img.setRGB(Int32.modulo(i, 4), i / 4, rgb));
        discard ImageIO.write(img, "png", new File(path))

    /// テクスチャ 1 枚を画面いっぱい（4×4）に貼った要求。
    def texturedReq(path: String): SoftRaster.RasterReq =
        let sprite = DrawCmd.make({
          texture = "t", position = { x = 0.0, y = 0.0 }, scale = { x = 4.0, y = 4.0 },
          rotation = 0.0, color = { r = 1.0, g = 1.0, b = 1.0 }, alpha = 1.0,
          centered = false, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
          zIndex = 0, style = None, clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0 });
        { drawables = sprite :: Nil, polygons = Nil,
          design = { x = 4.0, y = 4.0 }, scale = 1, background = black(),
          texturePath = Map.singleton("t", path),
          fontTtf = "test/assets/Xolonium-Regular.ttf",
          fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                        ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
          outPath = "", shapeAntialias = true, textAntialias = true, scenes = Nil, generated = Nil }

    def centerOf(img: BufferedImage): Int32 \ IO = img.getRGB(1i32, 1i32)

    /// キャッシュつきの描き出しは、キャッシュ無しと同じ画素を出す。同じキャッシュを使う間は
    /// ファイルを読み直さない（途中で書き換えても最初に読んだ絵のまま）。
    @Test
    def testTextureCacheReadsEachFileOnce(): Unit \ {Assert, IO} =
        let file: File = File.createTempFile("softraster-cache", ".png");
        file.deleteOnExit();
        let path: String = file.getPath();
        let red = argb(255, 255, 0, 0);
        let blue = argb(255, 0, 0, 255);
        writeSolidPng(path, red);
        let req = texturedReq(path);
        let cache = SoftRaster.freshTextureCache();
        let warnLog = SoftRaster.freshTexWarnLog();
        let plain = SoftRaster.renderToImage(req, SoftRaster.noExtras());
        let first = SoftRaster.renderToImage(req, { warnLog = Some(warnLog), cache = Some(cache) | SoftRaster.noExtras() });
        writeSolidPng(path, blue);
        let second = SoftRaster.renderToImage(req, { warnLog = Some(warnLog), cache = Some(cache) | SoftRaster.noExtras() });
        let fresh = SoftRaster.renderToImage(req, SoftRaster.noExtras());
        Assert.assertEq(expected = red :: red :: red :: blue :: Nil,
            centerOf(plain) :: centerOf(first) :: centerOf(second) :: centerOf(fresh) :: Nil)

    // ── シェーダー面の画素の控え（同じ面を 2 回目から使い回す） ──

    /// 画素ごとに色の違う 4×4 の PNG を書く。
    def writeRampPng(path: String): Unit \ IO =
        let img = new BufferedImage(4i32, 4i32, 2i32);
        List.range(0, 16) |> List.forEach(i -> img.setRGB(Int32.modulo(i, 4), i / 4, argb(255, i * 16, 255 - i * 16, 64)));
        discard ImageIO.write(img, "png", new File(path))

    /// name の絵を半透明で全面に素通しする面（下地と混ざる）。
    def halfTexSurface(name: String): SoftRaster.SurfaceCmd =
        let texOf = chan -> ShaderDoc.Field.Tex({ name = name, chan = chan });
        { rect = { position = { x = 0.0, y = 0.0 }, size = { x = 4.0, y = 4.0 } },
          spec = { name = "half", cycleRate = 0.0, bindings = Nil,
                   out = ShaderDoc.Out.Fill({
                       shade = ShaderDoc.Shade.Rgb({ r = texOf(ShaderDoc.TexChan.R), g = texOf(ShaderDoc.TexChan.G),
                                                     b = texOf(ShaderDoc.TexChan.B) }),
                       alpha = ShaderDoc.Field.Const(0.6) }) },
          time = 0.0, mask = Nil, zIndex = 1, blend = DrawCmd.BlendMode.Normal }

    def pixelsOf(img: BufferedImage): List[Int32] \ IO =
        List.range(0, 16) |> List.map(i -> img.getRGB(Int32.modulo(i, 4), i / 4))

    /// 同じキャッシュで同じ面を 3 回描くと（3 回目は控えた画素を使う）、どのコマもキャッシュ無しと同じ画素。
    @Test
    def testSurfaceMemoKeepsPixels(): Unit \ {Assert, IO} =
        let file: File = File.createTempFile("softraster-memo", ".png");
        file.deleteOnExit();
        let path: String = file.getPath();
        writeRampPng(path);
        let req = { background = { r = 0.2, g = 0.4, b = 0.6 } | texturedReq(path) };
        let surfaces = halfTexSurface("t") :: Nil;
        let cache = SoftRaster.freshTextureCache();
        let warnLog = SoftRaster.freshTexWarnLog();
        let fresh = pixelsOf(SoftRaster.renderToImage(req, { surfaces = surfaces | SoftRaster.noExtras() }));
        let cached = List.range(0, 3) |> List.map(_ -> pixelsOf(SoftRaster.renderToImage(req, { surfaces = surfaces, warnLog = Some(warnLog), cache = Some(cache) | SoftRaster.noExtras() })));
        Assert.assertEq(expected = fresh :: fresh :: fresh :: Nil, cached)

    /// Pass の絵を読む面は控えない: 同じ名前の Pass の中身が替われば、同じキャッシュでも新しい中身で描く。
    @Test
    def testSurfaceMemoSkipsPassImages(): Unit \ {Assert, IO} =
        let req = { drawables = Nil, texturePath = Map.empty() | texturedReq("") };
        let surfaces = halfTexSurface("p") :: Nil;
        let solid = rgb -> {
            let img = new BufferedImage(4i32, 4i32, 2i32);
            List.range(0, 16) |> List.forEach(i -> img.setRGB(Int32.modulo(i, 4), i / 4, rgb));
            Map#{"p" => SoftRaster.PassImage.Rgba8Unorm(img)}
        };
        let green = solid(argb(255, 0, 255, 0));
        let red = solid(argb(255, 255, 0, 0));
        let cache = SoftRaster.freshTextureCache();
        let warnLog = SoftRaster.freshTexWarnLog();
        List.range(0, 3) |> List.forEach(_ -> discard SoftRaster.renderToImage(req, { surfaces = surfaces, images = green, warnLog = Some(warnLog), cache = Some(cache) | SoftRaster.noExtras() }));
        let after = centerOf(SoftRaster.renderToImage(req, { surfaces = surfaces, images = red, warnLog = Some(warnLog), cache = Some(cache) | SoftRaster.noExtras() }));
        Assert.assertEq(expected = centerOf(SoftRaster.renderToImage(req, { surfaces = surfaces, images = red | SoftRaster.noExtras() })), after)
}
