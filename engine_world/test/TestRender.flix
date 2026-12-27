// Render の単体テスト: draw の 2 系統振り分け（Box→Drawable / Poly→PolygonRenderCmd と
// 置き場所の頂点織り込み）、修飾（半透明・角丸素通し・枠・縞・ブレンド）、置き配管
// （atCenter・movedAll・scaledAllAround・rotatedAround・turnedAll・glyphFingerprint）を
// 具体値で固定する。図形そのものの幾何は TestRawDraw を見る。
mod TestRender {

    def red(): Color = { r = 1.0, g = 0.0, b = 0.0 }

    /// Sprite なら squashY、ほかの描き物なら None。
    def squashOf(item: Render.Item): Option[Float64] = match item {
        case Render.Item.Sprite(s) => Some(s#squashY)
        case _                     => None
    }

    // squashedY は Sprite にだけ縦のつぶしを載せ、Box には何も足さない。
    @Test
    def testSquashedYTouchesOnlySprites(): Unit \ Assert =
        Assert.assertEq(expected = (Some(0.5), None),
            (squashOf(Render.squashedY(0.5, Render.sprite("tex", 0))),
             squashOf(Render.squashedY(0.5, RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0)))))

    // draw の振り分け: Box は Drawable に、Poly は PolygonRenderCmd に出る。
    // Poly の頂点は置き場所相対 → 出力では加算済み（(0,0) が (100,200) になる）。
    @Test
    def testDrawSplitsAndOffsetsPoly(): Unit \ Assert =
        let items =
            { at = { x = 1.0, y = 2.0 }, item = RawDraw.box({ x = 10.0, y = 5.0 }, red(), 3) } ::
            { at = { x = 100.0, y = 200.0 },
              item = RawDraw.polygon({ x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 3.0 } :: Nil, red(), 7) } :: Nil;
        let (drawables, polygons) = Render.draw(items);
        let firstVertex = polygons |> List.head |> Option.flatMap(p -> List.head(p#vertices)) |> Option.map(v -> (v#x, v#y));
        Assert.assertEq(expected = (1, 1, Some((100.0, 200.0)), Some(7)),
            (List.length(drawables), List.length(polygons), firstVertex,
             polygons |> List.head |> Option.map(p -> p#zIndex)))

    // flipH: 頂点の x が符号反転し（y 不変）、2 回で元に戻る。
    @Test
    def testFlipHMirrorsVerticesAndIsInvolutive(): Unit \ Assert =
        let verts = { x = 4.0, y = 0.0 } :: { x = 0.0, y = 3.0 } :: Nil;
        let once = Render.flipH(verts);
        let twice = Render.flipH(once);
        let headOf = vs -> List.head(vs) |> Option.map(v -> (v#x, v#y));
        Assert.assertEq(expected = (Some((-4.0, 0.0)), Some((4.0, 0.0))), (headOf(once), headOf(twice)))

    // flipV: 頂点の y が符号反転する（x 不変）。
    @Test
    def testFlipVMirrorsVerticesVertically(): Unit \ Assert =
        let verts = { x = 4.0, y = 3.0 } :: Nil;
        Assert.assertEq(expected = Some((4.0, -3.0)),
            List.head(Render.flipV(verts)) |> Option.map(v -> (v#x, v#y)))

    // spriteFlipped: 名前渡しの flip がそのまま Sprite のフィールドに立つ。
    @Test
    def testSpriteFlippedSetsFlags(): Unit \ Assert =
        let flags = match Render.spriteFlipped("hero", 5, { flipH = true, flipV = false }) {
            case Render.Item.Sprite(s) => Some((s#flipH, s#flipV, s#centered))
            case _                           => None
        };
        Assert.assertEq(expected = Some((true, false, true)), flags)

    // 修飾: fade は Box の α を差し替え、rounded は Poly には効かず素通し（Poly は Poly のまま出る）。
    @Test
    def testModifiersApplyAndPassThrough(): Unit \ Assert =
        let faded = RawDraw.box({ x = 1.0, y = 1.0 }, red(), 0) |> Render.fade(0.5);
        let (ds, _) = Render.draw({ at = { x = 0.0, y = 0.0 }, item = faded } :: Nil);
        let untouched = RawDraw.polygon({ x = 0.0, y = 0.0 } :: Nil, red(), 0) |> Render.rounded(4.0);
        let (_, ps) = Render.draw({ at = { x = 9.0, y = 9.0 }, item = untouched } :: Nil);
        Assert.assertEq(expected = (Some(0.5), 1),
            (ds |> List.head |> Option.map(d -> DrawCmd.alphaOf(d)), List.length(ps)))

    // fadeAll は字にも効く: 字の画素 1 つずつの α が薄めた値になり、色（tint）はそのまま。
    @Test
    def testFadeAllReachesTextGlyphs(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 },
                       item = Render.textTinted("AB", testAtlas(), 1.0, red(), 0) };
        let (ds, _) = Render.draw(Render.fadeAll(0.25, placed :: Nil));
        Assert.assertEq(expected = (0.25 :: 0.25 :: Nil, Some((1.0, 0.0, 0.0))),
            (ds |> List.map(DrawCmd.alphaOf),
             ds |> List.head |> Option.map(DrawCmd.colorOf) |> Option.map(c -> (c#r, c#g, c#b))))

    // 薄めていない字は不透明のまま（fade(1.0) を掛けても濃さは変わらない）。
    @Test
    def testUnfadedTextStaysOpaque(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 }, item = Render.text("AB", testAtlas(), 1.0, 0) };
        let (plain, _) = Render.draw(placed :: Nil);
        let (once, _) = Render.draw(Render.fadeAll(1.0, placed :: Nil));
        Assert.assertEq(expected = (1.0 :: 1.0 :: Nil, 1.0 :: 1.0 :: Nil),
            (plain |> List.map(DrawCmd.alphaOf), once |> List.map(DrawCmd.alphaOf)))

    // outline と striped は同じ Box の style に重なる（枠幅・縞の濃度と周期を同時に pin）。
    @Test
    def testOutlineAndStripedStack(): Unit \ Assert =
        let item = RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0)
            |> Render.outline(red(), 1.5)
            |> Render.striped({ color = red(), alpha = 0.25, width = 2.0, period = 6.0, dir = 0 });
        let (ds, _) = Render.draw({ at = { x = 0.0, y = 0.0 }, item = item } :: Nil);
        let style = ds |> List.head |> Option.flatMap(d -> DrawCmd.styleOf(d));
        Assert.assertEq(expected = (Some(1.5), Some(0.25), Some(6.0)),
            (style |> Option.map(s -> DrawCmd.styleToSpec(s)#borderWidth),
             style |> Option.map(s -> DrawCmd.styleToSpec(s)#stripeAlpha),
             style |> Option.map(s -> DrawCmd.styleToSpec(s)#stripePeriod)))

    // striped の dir（0 = 斜め / 1 = 横 / 2 = 縦）がそのまま style の stripeDir に載る。
    @Test
    def testStripedDirVariants(): Unit \ Assert =
        let dirOf = dir -> {
            let item = RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0)
                |> Render.striped({ color = red(), alpha = 0.25, width = 2.0, period = 6.0, dir = dir });
            let (ds, _) = Render.draw({ at = { x = 0.0, y = 0.0 }, item = item } :: Nil);
            ds |> List.head |> Option.flatMap(d -> DrawCmd.styleOf(d)) |> Option.map(s -> DrawCmd.styleToSpec(s)#stripeDir)
        };
        Assert.assertEq(expected = (Some(0), Some(1), Some(2)), (dirOf(0), dirOf(1), dirOf(2)))

    // checker は Box の style に市松（色・濃度・セル辺）を書き込む。
    @Test
    def testCheckerSetsStyle(): Unit \ Assert =
        let item = RawDraw.box({ x = 8.0, y = 8.0 }, red(), 0)
            |> Render.checker({ color = red(), alpha = 0.5, cell = 4.0 });
        let (ds, _) = Render.draw({ at = { x = 0.0, y = 0.0 }, item = item } :: Nil);
        let style = ds |> List.head |> Option.flatMap(d -> DrawCmd.styleOf(d));
        Assert.assertEq(expected = (Some(0.5), Some(4.0)),
            (style |> Option.map(s -> DrawCmd.styleToSpec(s)#checkerAlpha),
             style |> Option.map(s -> DrawCmd.styleToSpec(s)#checkerCell)))

    // ── blend（ピクセルの重ね方）──

    /// blend テスト用の小さな三角形。
    def triangle(): List[Vec2.Vec2] =
        { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 3.0 } :: Nil

    // 何も指定しなければ全部 Normal — 既存の描画の見た目が 1 ビットも変わらない前提条件。
    @Test
    def testBlendDefaultsToNormal(): Unit \ Assert =
        let items =
            { at = Vec2.zero(), item = Render.sprite("ball", 0) } ::
            { at = Vec2.zero(), item = RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0) } ::
            { at = Vec2.zero(), item = RawDraw.polygon(triangle(), red(), 0) } :: Nil;
        let (ds, ps) = Render.draw(items);
        Assert.assertEq(
            expected = (Some(DrawCmd.BlendMode.Normal), Some(DrawCmd.BlendMode.Normal), Some(DrawCmd.BlendMode.Normal)),
            (ds |> List.head |> Option.map(d -> DrawCmd.blendOf(d)),
             ds |> List.drop(1) |> List.head |> Option.map(d -> DrawCmd.blendOf(d)),
             ps |> List.head |> Option.map(p -> p#blend)))

    // blended は Sprite / Box / Poly に効き、draw の出口（Drawable / PolygonRenderCmd）まで届く。
    @Test
    def testBlendedReachesDrawOutput(): Unit \ Assert =
        let items =
            { at = Vec2.zero(), item = Render.sprite("ball", 0) |> Render.blended(DrawCmd.BlendMode.Add) } ::
            { at = Vec2.zero(), item = RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0) |> Render.blended(DrawCmd.BlendMode.Multiply) } ::
            { at = Vec2.zero(), item = RawDraw.polygon(triangle(), red(), 0) |> Render.blended(DrawCmd.BlendMode.Add) } :: Nil;
        let (ds, ps) = Render.draw(items);
        Assert.assertEq(
            expected = (Some(DrawCmd.BlendMode.Add), Some(DrawCmd.BlendMode.Multiply), Some(DrawCmd.BlendMode.Add)),
            (ds |> List.head |> Option.map(d -> DrawCmd.blendOf(d)),
             ds |> List.drop(1) |> List.head |> Option.map(d -> DrawCmd.blendOf(d)),
             ps |> List.head |> Option.map(p -> p#blend)))

    // blended は Clipped の clip 矩形越しに葉へ届く（fade と同じ onLeaf 規約）。clip 矩形（clip）はそのまま残る。
    @Test
    def testBlendedThroughClip(): Unit \ Assert =
        let clipRect = { position = Vec2.zero(), size = { x = 4.0, y = 4.0 } };
        let boxed = Render.clipped(clipRect, RawDraw.box({ x = 2.0, y = 2.0 }, red(), 0))
            |> Render.blended(DrawCmd.BlendMode.Add);
        let (ds, _) = Render.draw({ at = Vec2.zero(), item = boxed } :: Nil);
        Assert.assertEq(expected = (Some(DrawCmd.BlendMode.Add), Some(true)),
            (ds |> List.head |> Option.map(d -> DrawCmd.blendOf(d)),
             ds |> List.head |> Option.map(d -> Option.nonEmpty(DrawCmd.clipOf(d)))))

    // atCenter は「左上原点の item」の中心置き — 同じ box なら boxAt と同じ場所に着地する
    // （2 つの公開 API の整合。Poly を渡す誤用は bug! で loud に落ちる設計なのでテストしない）。
    @Test
    def testAtCenterAgreesWithBoxAt(): Unit \ Assert =
        let viaAtCenter = RawDraw.box({ x = 40.0, y = 30.0 }, red(), 0)
            |> Render.atCenter({ x = 100.0, y = 50.0 }, { x = 40.0, y = 30.0 });
        let viaBoxAt = RawDraw.boxAt({ x = 100.0, y = 50.0 }, { x = 40.0, y = 30.0 }, red(), 0);
        Assert.assertEq(expected = (viaBoxAt#at#x, viaBoxAt#at#y),
            (viaAtCenter#at#x, viaAtCenter#at#y))

    // ── rotated / rotatedAround / 半周超の扇形 ──

    // 1/4 回転（時計回り）: 真上 (0,-10) は右 (10,0) へ。1 周でちょうど元へ戻る。
    @Test
    def testRotatedQuarterTurnMovesTopToRight(): Unit \ Assert =
        let top = { x = 0.0, y = -10.0 } :: Nil;
        let quarter = Render.rotated(0.25, top) |> List.map(v -> (round4(v#x), round4(v#y)));
        let full = Render.rotated(1.0, top) |> List.map(v -> (round4(v#x), round4(v#y)));
        Assert.assertEq(expected = ((10.0, 0.0) :: Nil, (0.0, -10.0) :: Nil), (quarter, full))

    // 蝶番回転: 根元を pivot にした針は、半回転しても根元が動かず先端だけ反対側へ移る。
    @Test
    def testRotatedAroundKeepsPivotStill(): Unit \ Assert =
        let hand = { x = 5.0, y = 5.0 } :: { x = 5.0, y = -15.0 } :: Nil;
        let swung = Render.rotatedAround(0.5, { x = 5.0, y = 5.0 }, hand)
            |> List.map(v -> (round4(v#x), round4(v#y)));
        Assert.assertEq(expected = (5.0, 5.0) :: (5.0, 25.0) :: Nil, swung)

    // 群回転 rotatedAroundAll: 1/4 回転で at は pivot（原点）まわりに公転し、
    // Box は rotation に 0.25 が乗る（自転と公転で 1 枚の破片のように回る）。
    @Test
    def testRotatedAroundAllRevolvesAtAndSpinsBox(): Unit \ Assert =
        let placed = { at = { x = 10.0, y = 0.0 }, item = RawDraw.box({ x = 4.0, y = 2.0 }, red(), 0) };
        let got = Render.rotatedAroundAll(0.25, Vec2.zero(), placed :: Nil)
            |> List.head
            |> Option.flatMap(p -> match p#item {
                case Render.Item.Box(b) => Some((round4(p#at#x), round4(p#at#y), round4(b#rotation)))
                case _                  => None
            });
        Assert.assertEq(expected = Some((0.0, 10.0, 0.25)), got)

    // 群回転 rotatedAroundAll: at が pivot と一致する Poly は at が動かず、
    // 頂点だけが原点まわりに 1/4 回る（右 (5,0) → 下 (0,5)。全体では pivot まわりの剛体回転）。
    @Test
    def testRotatedAroundAllSpinsPolyVerticesInPlace(): Unit \ Assert =
        let placed = { at = { x = 10.0, y = 10.0 },
                       item = RawDraw.polygon({ x = 5.0, y = 0.0 } :: Nil, red(), 0) };
        let got = Render.rotatedAroundAll(0.25, { x = 10.0, y = 10.0 }, placed :: Nil)
            |> List.head
            |> Option.flatMap(p -> match p#item {
                case Render.Item.Poly(poly) => poly#vertices |> List.head
                    |> Option.map(v -> (round4(p#at#x), round4(p#at#y), round4(v#x), round4(v#y)))
                case _                      => None
            });
        Assert.assertEq(expected = Some((10.0, 10.0, 0.0, 5.0)), got)

    // ── 傾き（回転数 → 描画命令のラジアン・群回転）──

    // 傾きの単位は回転数。1/4 周を渡すと描画命令には τ/4 ラジアンで届く。
    @Test
    def testTurnedBoxIsQuarterTurnInRadians(): Unit \ Assert =
        let item = RawDraw.box({ x = 4.0, y = 2.0 }, red(), 0) |> Render.turned(0.25);
        let (ds, _) = Render.draw({ at = { x = 0.0, y = 0.0 }, item = item } :: Nil);
        Assert.assertEq(expected = Some(round4(Num.tau() / 4.0)),
            ds |> List.head |> Option.map(d -> round4(DrawCmd.rotationOf(d))))

    // 自分の中心を軸にすれば、群回転をかけても置き場所は動かない（その場で回るだけ）。
    @Test
    def testTurnedAllAroundOwnCenterKeepsPlace(): Unit \ Assert =
        let center = { x = 100.0, y = 50.0 };
        let placed = RawDraw.boxAt(center, { x = 20.0, y = 10.0 }, red(), 0);
        let turned = Render.turnedAll(0.25, center, placed :: Nil) |> List.head;
        Assert.assertEq(expected = Some((90.0, 45.0)),
            turned |> Option.map(p -> (round4(p#at#x), round4(p#at#y))))

    // 半周を 2 回かけると元の並びに戻る（群回転が可逆＝ずれを溜め込まない）。
    @Test
    def testTurnedAllHalfTurnTwiceIsIdentity(): Unit \ Assert =
        let pivot = { x = 0.0, y = 0.0 };
        let items = RawDraw.boxAt({ x = 30.0, y = 10.0 }, { x = 4.0, y = 4.0 }, red(), 0) :: Nil;
        let back = items |> Render.turnedAll(0.5, pivot) |> Render.turnedAll(0.5, pivot) |> List.head;
        Assert.assertEq(expected = Some((28.0, 8.0)),
            back |> Option.map(p -> (round4(p#at#x), round4(p#at#y))))

    // テキストは置き場所が軸なので、群回転では pivot のまわりを公転して自分も同じだけ傾く。
    // 1/4 周（時計回り）で (10,0) は (0,10) へ移る。
    @Test
    def testTurnedAllOrbitsTextAndSpinsIt(): Unit \ Assert =
        let item = Render.text("A", testAtlas(), 1.0, 0);
        let turned = Render.turnedAll(0.25, { x = 0.0, y = 0.0 },
                                      { at = { x = 10.0, y = 0.0 }, item = item } :: Nil) |> List.head;
        let spin = turned |> Option.map(p -> match p#item {
            case Render.Item.Text(t) => t#rotation
            case _                   => 0.0
        });
        Assert.assertEq(expected = (Some((0.0, 10.0)), Some(0.25)),
            (turned |> Option.map(p -> (round4(p#at#x), round4(p#at#y))), spin))

    // 半周傾けた文字は、文字の四角が置き場所を挟んで反対側へ回る（文字列が 1 枚の板として
    // 回っている証拠 — 文字ごとにその場で回るだけなら中心は動かない）。
    @Test
    def testHalfTurnedTextMirrorsGlyphCenters(): Unit \ Assert =
        let pos = { x = 100.0, y = 40.0 };
        let centersOf = t -> {
            let item = Render.text("AB", testAtlas(), 1.0, 0) |> Render.turned(t);
            let (ds, _) = Render.draw({ at = pos, item = item } :: Nil);
            ds |> List.map(dd -> {
                let d = DrawCmd.toSpec(dd);
                (round4(d#position#x + d#scale#x / 2.0),
                 round4(d#position#y + d#scale#y / 2.0))
            })
        };
        let mirrored = centersOf(0.0) |> List.map(c -> {
            let (x, y) = c; (round4(2.0 * pos#x - x), round4(2.0 * pos#y - y))
        });
        Assert.assertEq(expected = mirrored, centersOf(0.5))

    /// 幅・高さのある四角を持つ小さなアトラス（textureSize=1 なので scale がそのまま px）。
    def testAtlas(): FontAtlas =
        let gm = { xOff = 0.0, yOff = 0.0, glyphW = 6.0, glyphH = 8.0, advance = 10.0,
                   s0 = 0.0, t0 = 0.0, s1 = 1.0, t1 = 1.0 };
        { textureName = "test", fontSize = 1.0, textureSize = 1.0,
          ascent = 1.0, descent = 0.0, lineGap = 0.0, effectRange = 0.0,
          glyphs = Map.insert(66, gm, Map.insert(65, gm, Map.empty())) }

    /// 小数4桁へ丸める（円周上の点の浮動小数比較用）。
    def round4(x: Float64): Float64 = Float64.floor(x * 10000.0 + 0.5) / 10000.0
    /// 列の先頭の (置き場所, 大きさ, z)。動かしたとき何が変わって何が変わらないかを見る。
    def shapeOf(items: List[Render.PlacedItem]): (Float64, Float64, Float64, Int32) =
        match List.head(items) {
            case None => (0.0, 0.0, -1.0, -1)
            case Some(p) => match p#item {
                case Render.Item.Box(b) => (p#at#x, p#at#y, b#size#x, b#zIndex)
                case _                  => (p#at#x, p#at#y, -1.0, -1)
            }
        }

    @Test
    def testMovedAllShiftsPlacesOnly(): Unit \ Assert =
        // 置き場所だけが動き、中身（大きさ・z）は触られない。
        let items = { at = { x = 1.0, y = 2.0 }, item = RawDraw.box({ x = 4.0, y = 4.0 }, red(), 7) } :: Nil;
        Assert.assertEq(expected = (11.0, 22.0, 4.0, 7),
            shapeOf(Render.movedAll({ x = 10.0, y = 20.0 }, items)))

    @Test
    def testMovedAllComposes(): Unit \ Assert =
        // 2 度動かすのは、足した量で 1 度動かすのと同じ。
        let items = { at = { x = 3.0, y = 5.0 }, item = RawDraw.box(Vec2.one(), red(), 0) } :: Nil;
        let twice = items |> Render.movedAll({ x = 1.0, y = 2.0 }) |> Render.movedAll({ x = 4.0, y = 8.0 });
        Assert.assertEq(expected = shapeOf(items |> Render.movedAll({ x = 5.0, y = 10.0 })),
            shapeOf(twice))

    /// 列の先頭の Clipped の clip 矩形 (x, y, w, h)。clip 矩形が追随したかを見る。
    def clipRectOf(items: List[Render.PlacedItem]): (Float64, Float64, Float64, Float64) =
        match List.head(items) {
            case Some(p) => match p#item {
                case Render.Item.Clipped(c) =>
                    (c#rect#position#x, c#rect#position#y, c#rect#size#x, c#rect#size#y)
                case _ => (-1.0, -1.0, -1.0, -1.0)
            }
            case None => (-1.0, -1.0, -1.0, -1.0)
        }

    def clippedBox(): List[Render.PlacedItem] =
        RawDraw.box({ x = 4.0, y = 4.0 }, red(), 7)
            |> Render.clipped({ position = { x = 10.0, y = 20.0 }, size = { x = 30.0, y = 40.0 } })
            |> Render.at({ x = 12.0, y = 24.0 })
            |> (p -> p :: Nil)

    @Test
    def testMovedAllShiftsClipRectToo(): Unit \ Assert =
        // clip 矩形の規約: 平行移動は clip 矩形 rect も追随する（中身だけ clip 矩形の外へ歩かない）。
        Assert.assertEq(expected = (15.0, 26.0, 30.0, 40.0),
            clipRectOf(Render.movedAll({ x = 5.0, y = 6.0 }, clippedBox())))

    @Test
    def testScaledAllAroundStretchesAtAndSize(): Unit \ Assert =
        // pivot を不動点に、at は pivot からの距離が factor 倍・中身の大きさも factor 倍。
        let items = { at = { x = 10.0, y = 20.0 }, item = RawDraw.box({ x = 4.0, y = 6.0 }, red(), 7) } :: Nil;
        Assert.assertEq(expected = (18.0, 36.0, 8.0, 7),
            shapeOf(Render.scaledAllAround(2.0, { x = 2.0, y = 4.0 }, items)))

    @Test
    def testScaledAllAroundStretchesClipRectToo(): Unit \ Assert =
        // clip 矩形の規約: 一様 scale は clip 矩形 rect も追随する（位置は pivot 不動点・大きさは factor 倍）。
        Assert.assertEq(expected = (20.0, 40.0, 60.0, 80.0),
            clipRectOf(Render.scaledAllAround(2.0, Vec2.zero(), clippedBox())))

    @Test
    def testAtPlacesTopLeft(): Unit \ Assert =
        // Render.at は { at = pos, item = item } の純糖衣（パイプ末尾に載る形）。
        let placed = RawDraw.box({ x = 4.0, y = 4.0 }, red(), 7) |> Render.at({ x = 3.0, y = 5.0 });
        Assert.assertEq(expected = (3.0, 5.0, 4.0, 7), shapeOf(placed :: Nil))

    // ── glyphFingerprint（前フレームと同じ字を描くかを見分ける鍵）──

    /// テクスチャ名だけ差し替えたアトラス。
    def testAtlasNamed(name: String): FontAtlas =
        { textureName = name | testAtlas() }

    def textPlaced(content: String, atlas: FontAtlas): Render.PlacedItem =
        { at = { x = 0.0, y = 0.0 }, item = Render.text(content, atlas, 1.0, 0) }

    // 同じ items からは同じ指紋が出る。実装が変わったら気付けるよう具体値で pin する。
    @Test
    def testGlyphFingerprintIsStableForSameItems(): Unit \ Assert =
        let items = textPlaced("AB", testAtlas()) :: textPlaced("A", testAtlasNamed("other")) :: Nil;
        Assert.assertEq(expected = -8678883010997511569i64, Render.glyphFingerprint(items))

    // 文が 1 字変わると指紋が変わる。
    @Test
    def testGlyphFingerprintChangesWhenTextChanges(): Unit \ Assert =
        let a = Render.glyphFingerprint(textPlaced("AB", testAtlas()) :: Nil);
        let b = Render.glyphFingerprint(textPlaced("AA", testAtlas()) :: Nil);
        Assert.assertEq(expected = false, a == b)

    // Text 2 個の並びを入れ替えると指紋が変わる（acc を可換に混ぜていない証拠 —
    // 多項式 fold を可換な演算に戻す退行が起きたらここで落ちる）。
    @Test
    def testGlyphFingerprintIsOrderSensitive(): Unit \ Assert =
        let forward = textPlaced("AB", testAtlas()) :: textPlaced("A", testAtlasNamed("other")) :: Nil;
        let backward = textPlaced("A", testAtlasNamed("other")) :: textPlaced("AB", testAtlas()) :: Nil;
        Assert.assertEq(expected = false, Render.glyphFingerprint(forward) == Render.glyphFingerprint(backward))

    // 同じ文でも textureName（フォントの出処）が違えば別の指紋になる。
    @Test
    def testGlyphFingerprintChangesWhenTextureNameChanges(): Unit \ Assert =
        let a = Render.glyphFingerprint(textPlaced("AB", testAtlas()) :: Nil);
        let b = Render.glyphFingerprint(textPlaced("AB", testAtlasNamed("other")) :: Nil);
        Assert.assertEq(expected = false, a == b)

    // Text を含まない items（Box だけなど）は基底値そのまま。
    @Test
    def testGlyphFingerprintOfNonTextItemsIsBase(): Unit \ Assert =
        let items = { at = { x = 0.0, y = 0.0 }, item = RawDraw.box({ x = 1.0, y = 1.0 }, red(), 0) } :: Nil;
        Assert.assertEq(expected = -3750763034362895579i64, Render.glyphFingerprint(items))

    // ── assetNames（描く物が名前で引く絵とフォント）──

    // sprite は texture の名前を出す。
    @Test
    def testAssetNamesHasTheSpriteTexture(): Unit \ Assert =
        Assert.assertEq(expected = Set#{"ball"}, Render.assetNames({ at = Vec2.zero(), item = Render.sprite("ball", 0) } :: Nil))

    // 字はフォントのアトラスの texture 名を出す。
    @Test
    def testAssetNamesHasTheFontTexture(): Unit \ Assert =
        Assert.assertEq(expected = Set#{"font_gothic"}, Render.assetNames(textPlaced("AB", testAtlasNamed("font_gothic")) :: Nil))

    // Shader 面は tex 場が読む絵の名前を出す。
    @Test
    def testAssetNamesHasTheSurfaceTexture(): Unit \ Assert =
        let read = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R });
        Assert.assertEq(expected = Set#{"pieces"}, Render.assetNames(Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6) :: Nil))

    // Clipped は中身の名前を出す。
    @Test
    def testAssetNamesLooksInsideClipped(): Unit \ Assert =
        let clipped = Render.sprite("ball", 0) |> Render.clipped({ position = Vec2.zero(), size = { x = 4.0, y = 4.0 } });
        Assert.assertEq(expected = Set#{"ball"}, Render.assetNames({ at = Vec2.zero(), item = clipped } :: Nil))

    // 箱と 3D の場面は名前を出さない（3D の場面の中は BackgroundLoad が受け持つ）。
    @Test
    def testAssetNamesSkipsBoxesAndScenes3d(): Unit \ Assert =
        let camera = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let scene = Render.scene3d(Vec2.zero(), Scene3d.scene(camera, { x = 32.0, y = 18.0 }));
        let box = { at = Vec2.zero(), item = RawDraw.box({ x = 1.0, y = 1.0 }, red(), 0) };
        Assert.assertEq(expected = Set.empty(), Render.assetNames(scene :: box :: Nil))

    // ========================================================================
    // drawWith: テクスチャ 1 枚を読むだけの面（F8 の止めた画面・注釈のスクショ）
    // ========================================================================

    // 面がテクスチャの一部を灰色にして読む式なら、その一部を貼るスプライトになる（色の計算は落ちる）。
    @Test
    def testTextureReadSurfaceDrawsItsRegion(): Unit \ Assert =
        let area = { position = { x = 0.25, y = 0.5 }, size = { x = 0.5, y = 0.25 } };
        let surface = Render.shaderFill(grayReadSpec("pieces", area),
                          { position = { x = 10.0, y = 20.0 }, size = { x = 32.0, y = 16.0 } }, 0.0, 6);
        Assert.assertEq(
            expected = DrawCmd.fromParts("pieces", { x = 10.0, y = 20.0 }, { x = 1.0, y = 1.0 }, 0.0,
                           { r = 1.0, g = 1.0, b = 1.0 }, 1.0, false, area#position, area#size, 6,
                           None, None, DrawCmd.BlendMode.Normal, Nil) :: Nil,
            drawnWith(_ -> Some(texture64()), surface))

    // 読む位置を scaled が曲げる式は矩形 1 枚に写せないので、代表色で塗る。
    @Test
    def testScaledTextureReadKeepsRepresentativeColor(): Unit \ Assert =
        let read = ShaderDoc.Field.Scaled({ factor = 2.0, scroll = { x = 0.0, y = 0.0 },
                       of = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R }) });
        let surface = Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // bindings の tex を scaled の下で ref で読む式も、どの uv で読むかをここでは辿らないので代表色で塗る。
    @Test
    def testScaledRefToTextureKeepsRepresentativeColor(): Unit \ Assert =
        let read = ShaderDoc.Field.Scaled({ factor = 2.0, scroll = { x = 0.0, y = 0.0 }, of = ShaderDoc.Field.Ref("img") });
        let img = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R });
        let surface = Render.shaderFill(rgbSpec(("img", img) :: Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // shift のずらし量が uv で波打つ（ripples）式は、2 隅が合っても矩形に写せないので代表色で塗る。
    @Test
    def testRippledShiftKeepsRepresentativeColor(): Unit \ Assert =
        let read = ShaderDoc.Field.Shift({
            dx = ShaderDoc.Field.Ripples({ freq = 3.0, amp = 0.1, speed = 0.0, seed = 1 }),
            dy = ShaderDoc.Field.Const(0.0),
            of = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R }) });
        let surface = Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // ずらし量が uv × uv（許す場だけで組めるが曲がる）の式は、真ん中がずれるので代表色で塗る。
    @Test
    def testCurvedShiftKeepsRepresentativeColor(): Unit \ Assert =
        let u = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.U });
        let read = ShaderDoc.Field.Shift({
            dx = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = u, b = u }),
            dy = ShaderDoc.Field.Const(0.0),
            of = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R }) });
        let surface = Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // dx に v が入る（斜めの歪み）式は、2 隅が合っても矩形に写せないので代表色で塗る。
    @Test
    def testShiftSkewedByOtherAxisKeepsRepresentativeColor(): Unit \ Assert =
        let read = ShaderDoc.Field.Shift({
            dx = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.V }),
            dy = ShaderDoc.Field.Const(0.0),
            of = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R }) });
        let surface = Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // dx が min(u, 0.5)（折れ線）の式は、2 隅が合っても矩形に写せないので代表色で塗る。
    @Test
    def testShiftFoldedByMinKeepsRepresentativeColor(): Unit \ Assert =
        let read = ShaderDoc.Field.Shift({
            dx = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Min, a = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.U }),
                                       b = ShaderDoc.Field.Const(0.5) }),
            dy = ShaderDoc.Field.Const(0.0),
            of = ShaderDoc.Field.Tex({ name = "pieces", chan = ShaderDoc.TexChan.R }) });
        let surface = Render.shaderFill(rgbSpec(Nil, read), square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> Some(texture64()), surface))

    // テクスチャの大きさが引けない（まだ読み込んでいない）ときは、代表色で塗る。
    @Test
    def testTextureReadSurfaceWithoutTextureInfoKeepsRepresentativeColor(): Unit \ Assert =
        let surface = Render.shaderFill(grayReadSpec("pieces", { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } }),
                          square8(), 0.0, 6);
        Assert.assertEq(expected = graySquare8() :: Nil, drawnWith(_ -> None, surface))

    def drawnWith(textureInfoOf: String -> Option[GameEngine.TextureInfo], surface: Render.PlacedItem): List[GameEngine.Drawable] =
        fst(Render.drawWith(textureInfoOf, surface :: Nil))

    /// square8 に置いた rgb の面の代表色（中間の灰）の箱 1 枚。
    def graySquare8(): GameEngine.Drawable =
        DrawCmd.fromParts("", { x = 0.0, y = 0.0 }, { x = 8.0, y = 8.0 }, 0.0, { r = 0.5, g = 0.5, b = 0.5 }, 1.0, false,
                          { x = 0.0, y = 0.0 }, { x = 1.0, y = 1.0 }, 6, None, None, DrawCmd.BlendMode.Normal, Nil)

    def square8(): Rect2.Rect2 = { position = { x = 0.0, y = 0.0 }, size = { x = 8.0, y = 8.0 } }

    /// read を r・g・b にそのまま使う面（alpha は 1）。
    def rgbSpec(bindings: List[(String, ShaderDoc.Field)], read: ShaderDoc.Field): ShaderDoc.Spec =
        { name = "read", cycleRate = 0.0, bindings = bindings,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = read, g = read, b = read }),
                                     alpha = ShaderDoc.Field.Const(1.0) }) }

    def texture64(): GameEngine.TextureInfo = { id = GpuHandle.wrapTextureId(0), width = 64.0, height = 64.0 }

    /// テクスチャの area（uv 0〜1）を shift で読み、r・g・b を混ぜて灰色にする面（alpha もテクスチャから）。
    def grayReadSpec(texture: String, area: Rect2.Rect2): ShaderDoc.Spec =
        let mapped = (axis, start, span) -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
            a = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Uv({ axis = axis }),
                                      b = ShaderDoc.Field.Const(span - 1.0) }),
            b = ShaderDoc.Field.Const(start) });
        let read = chan -> ShaderDoc.Field.Shift({
            dx = mapped(ShaderDoc.Axis.U, area#position#x, area#size#x),
            dy = mapped(ShaderDoc.Axis.V, area#position#y, area#size#y),
            of = ShaderDoc.Field.Tex({ name = texture, chan = chan }) });
        let gray = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
            a = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(0.5), b = read(ShaderDoc.TexChan.R) }),
            b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(0.5), b = read(ShaderDoc.TexChan.G) }) });
        { name = "grayRead", cycleRate = 0.0, bindings = ("gray", gray) :: Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Ref("gray"),
                                                                     g = ShaderDoc.Field.Ref("gray"),
                                                                     b = ShaderDoc.Field.Ref("gray") }),
                                     alpha = read(ShaderDoc.TexChan.A) }) }

    // ── 面に渡す数（withShaderParams） ──

    def paramSurface(): Render.PlacedItem =
        let spec: ShaderDoc.Spec = { name = "p", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(red()),
                alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
                    a = ShaderDoc.Field.Param({ name = "focus" }), b = ShaderDoc.Field.Param({ name = "lift" }) }) }) };
        Render.shaderFill(spec, { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, 0.0, 0)

    /// 後から付けた値が勝ち、GL の描画依頼には正典順（focus, lift）の値が並ぶ。渡していない名前は知らせる物に出る。
    @Test
    def testWithShaderParamsReachesTheDrawCommand(): Unit \ Assert =
        let placed = paramSurface() |> Render.withShaderParams(Map#{ "focus" => 0.25 }) |> Render.withShaderParams(Map#{ "focus" => 0.5 });
        let cmds = Render.drawShaders(_ -> GpuHandle.wrapShaderProgram(0), placed :: Nil);
        Assert.assertEq(expected = ((0.5 :: 0.0 :: Nil) :: Nil, ("p", "lift") :: Nil),
                        (cmds |> List.map(c -> c#params), Render.missingShaderParams(placed :: Nil)))

    /// Param を 1 つ（zoom）だけ読む、paramSurface と別の Spec の面。
    def zoomSurface(): Render.PlacedItem =
        let spec: ShaderDoc.Spec = { name = "z", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(red()), alpha = ShaderDoc.Field.Param({ name = "zoom" }) }) };
        Render.shaderFill(spec, { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, 0.0, 0)

    /// 同じ Spec（同じ物）の面を 2 枚、間に別の Spec を挟んで並べても、値は面ごと・名前は Spec ごと。
    /// 知らせる物は (Spec の名前, Param の名前) ごとに 1 つ（2 枚目の lift と、zoom の面の zoom）。
    @Test
    def testSharedSpecKeepsParamsPerSurface(): Unit \ Assert =
        let base = paramSurface();
        let first = base |> Render.withShaderParams(Map#{ "focus" => 0.25, "lift" => 1.0 });
        let second = base |> Render.withShaderParams(Map#{ "focus" => 0.5 });
        let items = first :: zoomSurface() :: second :: Nil;
        let cmds = Render.drawShaders(_ -> GpuHandle.wrapShaderProgram(0), items);
        Assert.assertEq(expected = ((0.25 :: 1.0 :: Nil) :: (0.0 :: Nil) :: (0.5 :: 0.0 :: Nil) :: Nil,
                                    ("z", "zoom") :: ("p", "lift") :: Nil),
                        (cmds |> List.map(c -> c#params), Render.missingShaderParams(items)))

    /// 描き出しの面は Param を値の Const に置き換えて渡す（focus 0.25 + lift 0.5 = 0.75 の濃さ）。
    @Test
    def testShaderSurfacesBindTheParams(): Unit \ Assert =
        let placed = paramSurface() |> Render.withShaderParams(Map#{ "focus" => 0.25, "lift" => 0.5 });
        Assert.assertEq(expected = 0.75 :: Nil,
            Render.shaderSurfaces(placed :: Nil) |> List.map(sc -> ShaderEval.evalAlpha(sc#spec, { x = 0.5, y = 0.5 }, 0.0)))

    // ── 切り出した Sprite の大きさ（表示 = 切り出した矩形 × scale・描き手は「絵の全体 × Drawable の scale」で張る）──

    /// drawWith が作った Drawable の scale（描き手はこれに絵の全体の寸法を掛けて張る）。
    def drawnScales(textureInfoOf: String -> Option[GameEngine.TextureInfo], placed: Render.PlacedItem): List[(Float64, Float64)] =
        fst(Render.drawWith(textureInfoOf, placed :: Nil)) |> List.map(d -> { let v = DrawCmd.scaleOf(d); (v#x, v#y) })

    def infoOf(width: Float64, height: Float64): String -> Option[GameEngine.TextureInfo] =
        _ -> Some({ id = GpuHandle.wrapTextureId(0), width = width, height = height })

    def rectOf(x: Float64, y: Float64, w: Float64, h: Float64): Rect2.Rect2 =
        { position = { x = x, y = y }, size = { x = w, y = h } }

    /// 512 の絵から 480×270 を切り出して scale 1 なら 480×270 に描く（Drawable の scale = 480/512・270/512）。
    @Test
    def testSpriteRegionShowsTheRectSize(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 }, item = Render.spriteRegion("bg", rectOf(16.0, 16.0, 480.0, 270.0), 0) };
        Assert.assertEq(expected = (0.9375, 0.52734375) :: Nil, drawnScales(infoOf(512.0, 512.0), placed))

    /// 横長の絵（1024×256）から 128×64 を切り出しても、幅と高さを別々に割るので 128×64 に描く（128/1024・64/256）。
    @Test
    def testSpriteRegionOnWideTextureKeepsTheRectSize(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 }, item = Render.spriteRegion("strip", rectOf(256.0, 64.0, 128.0, 64.0), 0) };
        Assert.assertEq(expected = (0.125, 0.25) :: Nil, drawnScales(infoOf(1024.0, 256.0), placed))

    /// 切り出しに掛けた scale 2 は、切り出した矩形の 2 倍（64 の絵の 16×8 → 32×16・Drawable の scale = 32/64・16/64）。
    @Test
    def testSpriteRegionScaleMultipliesTheRect(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 }, item = Render.spriteRegion("sheet", rectOf(0.0, 0.0, 16.0, 8.0), 0) |> Render.scaled(2.0) };
        Assert.assertEq(expected = (0.5, 0.25) :: Nil, drawnScales(infoOf(64.0, 64.0), placed))

    /// 寸法が引けない絵は、切り出しを諦めて絵の全体を scale 倍で描く（scale 2 がそのまま残る）。
    @Test
    def testSpriteRegionOfUnknownTextureShowsTheWholeTextureTimesScale(): Unit \ Assert =
        let placed = { at = { x = 0.0, y = 0.0 }, item = Render.spriteRegion("missing", rectOf(0.0, 0.0, 16.0, 8.0), 0) |> Render.scaled(2.0) };
        Assert.assertEq(expected = (2.0, 2.0) :: Nil, drawnScales(_ -> None, placed))

    /// blitRegion は src（80×45）を size（160×90）へ伸ばす。ターゲットが design の 2 倍（640×360）でも
    /// 160×90 に描く（Drawable の scale = 160/640・90/360）。
    @Test
    def testBlitRegionDrawsAtSizeWhateverTheTargetResolution(): Unit \ Assert =
        let placed = Render.blitRegion({ name = "p", src = rectOf(0.0, 0.0, 80.0, 45.0),
                                         at = { x = 160.0, y = 90.0 }, size = { x = 160.0, y = 90.0 }, z = 2 });
        Assert.assertEq(expected = (0.25, 0.25) :: Nil, drawnScales(infoOf(640.0, 360.0), placed))

    // ── silhouette（光る Pass の黒い影絵）: 表の行ごとに 1 本 ──

    def isBlack(c: Color): Bool = c#r == 0.0 and c#g == 0.0 and c#b == 0.0

    def rgb(r: Float64, g: Float64, b: Float64): Color = { r = r, g = g, b = b }

    def styleColors(style: Option[GameEngine.BoxStyle]): List[Color] = match style {
        case None     => Nil
        case Some(st) =>
            let DrawCmd.BoxStyle.BoxStyle(_, _, br, bg, bb, _, sr, sg, sb, _, _, _, _, kr, kg, kb, _, _) = st;
            rgb(br, bg, bb) :: rgb(sr, sg, sb) :: rgb(kr, kg, kb) :: Nil
    }

    /// 描き物が持つ色を全部（Box の枠・縞・市松と Poly の頂点色を含む）。色を持たない Shader と Scene3d は空。
    def colorsOf(item: Render.Item): List[Color] = match item {
        case Render.Item.Sprite(sp) => sp#tint :: Nil
        case Render.Item.Text(x)    => x#tint :: Nil
        case Render.Item.Styled(x)  => LayerStyle.fillColorOf(match x#shape { case Render.StyledShape.TextShape(t) => t#tint }, x#style) :: Nil
        case Render.Item.Box(b)     => b#color :: styleColors(b#style)
        case Render.Item.Poly(po)   => po#color :: (po#grad |> Option.map(List.map(v -> v#color)) |> Option.getWithDefault(Nil))
        case Render.Item.Clipped(c) => colorsOf(c#inner)
        case Render.Item.Shader(_)  => Nil
        case Render.Item.Scene3d(_) => Nil
        case Render.Item.MultiMesh2d(g) => Option.toList(g#tint)
    }

    def alphaOf(item: Render.Item): Float64 = match item {
        case Render.Item.Sprite(sp) => sp#alpha
        case Render.Item.Text(x)    => x#alpha
        case Render.Item.Styled(x)  => x#alpha
        case Render.Item.Box(b)     => b#alpha
        case Render.Item.Poly(po)   => po#alpha
        case Render.Item.Clipped(c) => alphaOf(c#inner)
        case Render.Item.Shader(sh) => sh#alpha
        case Render.Item.Scene3d(_) => 1.0
        case Render.Item.MultiMesh2d(g) => g#alpha
    }

    /// (影絵にする前に黒でない色がある, 影絵の色が全部黒)。前を確かめないと、元から黒の物で通ってしまう。
    def blackening(item: Render.Item): (Bool, Option[Bool]) =
        (not List.forAll(isBlack, colorsOf(item)), Render.silhouette(item) |> Option.map(sh -> List.forAll(isBlack, colorsOf(sh))))

    def litBox(): Render.Item =
        RawDraw.box({ x = 4.0, y = 4.0 }, red(), 0)
            |> Render.outline(rgb(0.0, 1.0, 0.0), 1.0)
            |> Render.striped({ color = rgb(0.0, 0.0, 1.0), alpha = 1.0, width = 1.0, period = 2.0, dir = 1 })
            |> Render.checker({ color = rgb(1.0, 1.0, 0.0), alpha = 1.0, cell = 2.0 })

    def gradPoly(): Render.Item =
        Render.gradPolygon({ pos = { x = 0.0, y = 0.0 }, color = red(), alpha = 1.0 }
            :: { pos = { x = 4.0, y = 0.0 }, color = rgb(0.0, 1.0, 0.0), alpha = 1.0 }
            :: { pos = { x = 0.0, y = 3.0 }, color = rgb(0.0, 0.0, 1.0), alpha = 0.5 } :: Nil, 0)

    def addAndMultiply(item: Render.Item): List[Option[Render.Item]] =
        Render.silhouette(Render.blended(DrawCmd.BlendMode.Add, item)) :: Render.silhouette(Render.blended(DrawCmd.BlendMode.Multiply, item)) :: Nil

    @Test
    def testSilhouetteSpriteTintsBlackAndKeepsAlpha(): Unit \ Assert =
        let lit = Render.sprite("t", 0) |> Render.tinted(red()) |> Render.fade(0.4);
        Assert.assertEq(expected = ((true, Some(true)), Some(0.4)),
                        (blackening(lit), Render.silhouette(lit) |> Option.map(alphaOf)))

    @Test
    def testSilhouetteBoxPaintsTheColorAndTheBorderStripeAndCheckerBlack(): Unit \ Assert =
        Assert.assertEq(expected = (true, Some(true)), blackening(litBox()))

    def widthsOf(item: Render.Item): Option[(Float64, Float64)] = match item {
        case Render.Item.Box(b) => b#style |> Option.map(borderAndCell)
        case _                  => None
    }

    def borderAndCell(st: GameEngine.BoxStyle): (Float64, Float64) =
        let DrawCmd.BoxStyle.BoxStyle(_, bw, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, kc) = st;
        (bw, kc)

    @Test
    def testSilhouetteBoxKeepsTheBorderWidthAndTheCheckerCell(): Unit \ Assert =
        Assert.assertEq(expected = Some((1.0, 2.0)), Render.silhouette(litBox()) |> Option.flatMap(widthsOf))

    @Test
    def testSilhouettePolyPaintsTheColorBlack(): Unit \ Assert =
        Assert.assertEq(expected = (true, Some(true)),
                        blackening(RawDraw.polygon({ x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 3.0 } :: Nil, red(), 0)))

    @Test
    def testSilhouetteGradientPolyPaintsEveryVertexBlackAndKeepsTheVertexAlpha(): Unit \ Assert =
        let alphas = (item: Render.Item) -> match item {
            case Render.Item.Poly(po) => po#grad |> Option.map(List.map(v -> v#alpha))
            case _                    => None
        };
        Assert.assertEq(expected = ((true, Some(true)), Some(Some(1.0 :: 1.0 :: 0.5 :: Nil))),
                        (blackening(gradPoly()), Some(Render.silhouette(gradPoly()) |> Option.flatMap(alphas))))

    @Test
    def testSilhouetteSpriteBoxAndPolyWithAddOrMultiplyAreNone(): Unit \ Assert =
        let items = Render.sprite("t", 0) :: litBox() :: gradPoly() :: Nil;
        Assert.assertEq(expected = true,
                        List.forAll(Option.isEmpty, List.flatMap(addAndMultiply, items)))

    @Test
    def testSilhouetteTextPaintsTheColorBlack(): Unit \ Assert =
        Assert.assertEq(expected = (true, Some(true)), blackening(Render.textTinted("AB", testAtlas(), 1.0, red(), 0)))

    @Test
    def testSilhouetteShaderIsNone(): Unit \ Assert =
        let spec: ShaderDoc.Spec = { name = "water", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.3, b = 1.0 }), alpha = ShaderDoc.Field.Const(0.5) }) };
        let placed = Render.shaderFill(spec, rectOf(0.0, 0.0, 4.0, 4.0), 0.0, 0);
        Assert.assertEq(expected = true, Option.isEmpty(Render.silhouette(placed#item)))

    @Test
    def testSilhouetteScene3dIsNone(): Unit \ Assert =
        let camera = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let placed = Render.scene3d(Vec2.zero(), Scene3d.scene(camera, { x = 8.0, y = 8.0 }));
        Assert.assertEq(expected = true, Option.isEmpty(Render.silhouette(placed#item)))

    @Test
    def testSilhouetteClippedPaintsTheInnerBlackAndKeepsTheRect(): Unit \ Assert =
        let clipped = Render.clipped(rectOf(1.0, 2.0, 3.0, 4.0), litBox());
        let rectOfClip = (item: Render.Item) -> match item {
            case Render.Item.Clipped(c) => Some((c#rect#position#x, c#rect#position#y, c#rect#size#x, c#rect#size#y))
            case _                      => None
        };
        Assert.assertEq(expected = ((true, Some(true)), Some(Some((1.0, 2.0, 3.0, 4.0)))),
                        (blackening(clipped), Some(Render.silhouette(clipped) |> Option.flatMap(rectOfClip))))

    @Test
    def testSilhouetteClippedAroundAnAddItemIsNone(): Unit \ Assert =
        Assert.assertEq(expected = true, Option.isEmpty(Render.silhouette(Render.clipped(rectOf(0.0, 0.0, 4.0, 4.0), Render.blended(DrawCmd.BlendMode.Add, litBox())))))

    @Test
    def testSilhouetteAllDropsTheItemsWithoutOneAndKeepsThePlacement(): Unit \ Assert =
        let items = { at = { x = 5.0, y = 6.0 }, item = litBox() }
            :: { at = { x = 0.0, y = 0.0 }, item = Render.blended(DrawCmd.BlendMode.Add, litBox()) } :: Nil;
        Assert.assertEq(expected = ((5.0, 6.0) :: Nil), Render.silhouetteAll(items) |> List.map(p -> (p#at#x, p#at#y)))
}
