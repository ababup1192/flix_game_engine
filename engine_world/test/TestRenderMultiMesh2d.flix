// TestRenderMultiMesh2d — 群れ（MultiMesh2d）の item が、同じ値の Sprite を並べた時と同じ Drawable の列を作ること。
// 割れる所（単体の turned・scaled が群れごと at を軸に掛かる・z が 1 つ）は決めた形を固定する。
// 3 匹の値は 2 進で割り切れる数にして、丸めの差を作らない。
mod TestRenderMultiMesh2d {

    /// SortingLayer に渡す層（底 100）。
    enum Tier with Eq, ToString { case Front }

    instance SortingLayer[Tier] {
        pub def zRange(tier: Tier): (Int32, Int32) = match tier {
            case Tier.Front => (100, 199)
        }
    }

    def textureInfo(): String -> Option[GameEngine.TextureInfo] =
        _ -> Some({ id = GpuHandle.wrapTextureId(0), width = 64.0, height = 32.0 })

    def noInfo(): String -> Option[GameEngine.TextureInfo] = _ -> None

    def cell(): Rect2.Rect2 = { position = { x = 16.0, y = 8.0 }, size = { x = 32.0, y = 16.0 } }

    /// Drawable の見る欄（record と Drawable は比べられないので 3 つの組へ）。
    type alias Shape = ((String, Float64, Float64, Float64, Float64), (Float64, Float64, Float64, Float64, Float64),
                        (Float64, Float64, Float64, Float64, Int32), (DrawCmd.BlendMode, Bool))

    def shape(d: GameEngine.Drawable): Shape =
        let spec = DrawCmd.toSpec(d);
        ((spec#texture, spec#position#x, spec#position#y, spec#scale#x, spec#scale#y),
         (spec#rotation, spec#color#r, spec#color#g, spec#color#b, spec#alpha),
         (spec#uvOffset#x, spec#uvOffset#y, spec#uvScale#x, spec#uvScale#y, spec#zIndex),
         (spec#blend, spec#centered))

    /// 数の欄だけを平らに並べた列（丸めの差を許す比べ用）。
    def numbers(d: GameEngine.Drawable): List[Float64] =
        let spec = DrawCmd.toSpec(d);
        spec#position#x :: spec#position#y :: spec#scale#x :: spec#scale#y :: spec#rotation
            :: spec#color#r :: spec#color#g :: spec#color#b :: spec#alpha :: Nil

    def drawnWith(info: String -> Option[GameEngine.TextureInfo], items: List[Render.PlacedItem]): List[GameEngine.Drawable] =
        fst(Render.drawWith(info, items))

    def shapesWith(info: String -> Option[GameEngine.TextureInfo], items: List[Render.PlacedItem]): List[Shape] =
        drawnWith(info, items) |> List.map(shape)

    /// 3 匹: 中心 (10,0)・(20,8)・(30,16)、回転 0・0.25・0.5、大きさ 1・2・0.5、色の赤は 0・0.25・0.5。
    def group(rect: Option[Rect2.Rect2]): MultiMesh2d.MultiMesh2d =
        MultiMesh2d.build("fish", rect, Vector#{10.0, 20.0, 30.0}, Vector#{0.0, 8.0, 16.0})
            |> MultiMesh2d.withRotations(Vector#{0.0, 0.25, 0.5})
            |> MultiMesh2d.withScales(Vector#{1.0, 2.0, 0.5})
            |> MultiMesh2d.withColors(i -> Color.rgb(0.25 * Int32.toFloat64(i), 0.5, 1.0))

    def groupItem(rect: Option[Rect2.Rect2]): Render.PlacedItem = Render.multiMesh2d(group(rect), 3)

    def spriteOf(rect: Option[Rect2.Rect2]): Render.Item = match Render.sprite("fish", 3) {
        case Render.Item.Sprite(s) => Render.Item.Sprite({ sourceRect = rect | s })
        case _                     => bug!("TestRenderMultiMesh2d.spriteOf: sprite は Sprite")
    }

    def fish(x: Float64, y: Float64, turns: Float64, size: Float64, red: Float64, rect: Option[Rect2.Rect2]): Render.PlacedItem =
        { at = { x = x, y = y },
          item = spriteOf(rect) |> Render.turned(turns) |> Render.scaled(size) |> Render.tinted(Color.rgb(red, 0.5, 1.0)) }

    /// 群れと同じ値の Sprite 3 つ。
    def sprites(rect: Option[Rect2.Rect2]): List[Render.PlacedItem] =
        fish(10.0, 0.0, 0.0, 1.0, 0.0, rect) :: fish(20.0, 8.0, 0.25, 2.0, 0.25, rect) :: fish(30.0, 16.0, 0.5, 0.5, 0.5, rect) :: Nil

    /// 群れの item と Sprite 3 つに同じ関数を掛けて描いた列が等しい。
    def sameAfter(f: List[Render.PlacedItem] -> List[Render.PlacedItem]): Unit \ Assert =
        Assert.assertEq(expected = shapesWith(noInfo(), f(sprites(None))), shapesWith(noInfo(), f(groupItem(None) :: Nil)))

    /// sameAfter の、sin・cos の丸めの差（1e-9）を許す版。
    def nearAfter(f: List[Render.PlacedItem] -> List[Render.PlacedItem]): Unit \ Assert =
        Assert.assertTrue(allClose(drawnWith(noInfo(), f(sprites(None))), drawnWith(noInfo(), f(groupItem(None) :: Nil))))

    def allClose(a: List[GameEngine.Drawable], b: List[GameEngine.Drawable]): Bool =
        List.length(a) == List.length(b) and
        List.zip(a, b) |> List.forAll(pair -> List.zip(numbers(fst(pair)), numbers(snd(pair)))
            |> List.forAll(v -> Float64.abs(fst(v) - snd(v)) < 0.000000001))

    def positionsOf(items: List[Render.PlacedItem]): List[(Float64, Float64)] =
        drawnWith(noInfo(), items) |> List.map(d -> { let p = DrawCmd.positionOf(d); (p#x, p#y) })

    // ── 1. 同じ値の Sprite と同じ Drawable の列 ──

    /// 切り出し無し・寸法の引けない絵: 絵の全体 × 大きさ。
    @Test
    def testGroupDrawsLikeSpritesWithoutRect(): Unit \ Assert =
        Assert.assertEq(expected = shapesWith(noInfo(), sprites(None)), shapesWith(noInfo(), groupItem(None) :: Nil))

    /// 切り出しあり・寸法が引ける絵: UV と大きさが切り出しから決まる。
    @Test
    def testGroupDrawsLikeSpritesWithRect(): Unit \ Assert =
        Assert.assertEq(expected = shapesWith(textureInfo(), sprites(Some(cell()))), shapesWith(textureInfo(), groupItem(Some(cell())) :: Nil))

    /// 切り出しあり・寸法が引けない絵: 絵の全体 × 大きさ（Sprite と同じ落ち方）。
    @Test
    def testGroupDrawsLikeSpritesWithRectButNoSize(): Unit \ Assert =
        Assert.assertEq(expected = shapesWith(noInfo(), sprites(Some(cell()))), shapesWith(noInfo(), groupItem(Some(cell())) :: Nil))

    /// 寸法を引かない道（Render.draw）でも、切り出し無しなら Sprite と同じ。
    @Test
    def testDrawPathMatchesSpritesWithoutRect(): Unit \ Assert =
        Assert.assertEq(expected = fst(Render.draw(sprites(None))) |> List.map(shape), fst(Render.draw(groupItem(None) :: Nil)) |> List.map(shape))

    /// 群れに Clipped を包んでも、Drawable は同じで clip が付く。
    @Test
    def testClippedGroupCarriesTheClip(): Unit \ Assert =
        let clip = { position = { x = 1.0, y = 2.0 }, size = { x = 3.0, y = 4.0 } };
        let item = { item = Render.clipped(clip, (groupItem(None))#item) | groupItem(None) };
        Assert.assertEq(expected = Some((1.0, 2.0, 3.0, 4.0)) :: Some((1.0, 2.0, 3.0, 4.0)) :: Some((1.0, 2.0, 3.0, 4.0)) :: Nil,
                        drawnWith(noInfo(), item :: Nil) |> List.map(d -> Option.map(r -> (r#position#x, r#position#y, r#size#x, r#size#y), DrawCmd.clipOf(d))))

    // ── 2. 同じ z の中の前後 ──

    /// Sprite と群れを交互に置くと、群れの 3 匹は置いた所に並ぶ。
    @Test
    def testGroupKeepsItsPlaceAmongSpritesOfTheSameZ(): Unit \ Assert =
        let before = fish(1.0, 1.0, 0.0, 1.0, 0.0, None);
        let after = fish(2.0, 2.0, 0.0, 1.0, 0.0, None);
        Assert.assertEq(expected = shapesWith(noInfo(), before :: List.append(sprites(None), after :: Nil)),
                        shapesWith(noInfo(), before :: groupItem(None) :: after :: Nil))

    // ── 3. 長さの足りない列 ──

    /// 回転が 2 匹ぶんしか無い群れは、3 匹目の回転が 0。
    @Test
    def testShortRotationsFillWithZero(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, 20.0, 30.0}, Vector#{0.0, 0.0, 0.0})
            |> MultiMesh2d.withRotations(Vector#{0.25, 0.5});
        Assert.assertEq(expected = 0.25 * 6.283185307179586 :: 0.5 * 6.283185307179586 :: 0.0 :: Nil,
                        drawnWith(noInfo(), Render.multiMesh2d(mm, 3) :: Nil) |> List.map(DrawCmd.rotationOf))

    // ── 4. 修飾は同じ値の Sprite に掛けた時と同じ ──

    @Test
    def testFadeAllMatchesSprites(): Unit \ Assert = sameAfter(items -> Render.fadeAll(0.5, items))

    /// 群れ全体の色は 1 匹ずつの色（withColors）を捨てて全部その色にする（Sprite の tinted と同じ差し替え）。
    @Test
    def testTintedAllReplacesPerMemberColors(): Unit \ Assert =
        sameAfter(items -> Render.tintedAll(Color.rgb(0.0, 1.0, 0.0), items))

    @Test
    def testBlendedMatchesSprites(): Unit \ Assert =
        sameAfter(items -> items |> List.map(placed -> Render.overItem(Render.blended(DrawCmd.BlendMode.Add), placed)))

    @Test
    def testScaledAllAroundMatchesSprites(): Unit \ Assert =
        sameAfter(items -> Render.scaledAllAround(2.0, { x = 10.0, y = 10.0 }, items))

    @Test
    def testCameraCenterOnMatchesSprites(): Unit \ Assert =
        sameAfter(items -> CameraRig.centerOn({ x = 4.0, y = 4.0 }, { zoom = 2.0 }, { design = { x = 100.0, y = 100.0 } }, items))

    @Test
    def testMovedAllMatchesSprites(): Unit \ Assert = sameAfter(items -> Render.movedAll({ x = 5.0, y = -3.0 }, items))

    @Test
    def testTurnedAllMatchesSprites(): Unit \ Assert =
        nearAfter(items -> Render.turnedAll(0.25, { x = 0.0, y = 0.0 }, items))

    @Test
    def testRotatedAroundAllMatchesSprites(): Unit \ Assert =
        nearAfter(items -> Render.rotatedAroundAll(0.25, { x = 4.0, y = 4.0 }, items))

    /// 置いた直後の群れ（回転 0・大きさ 1）の snappedAll は、位置が 1 匹ずつ升目に載る。
    @Test
    def testSnappedAllMatchesSpritesRightAfterPlacing(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, 21.0, 30.0}, Vector#{0.0, 9.0, 17.0});
        let flat = (x: Float64, y: Float64) -> ({ at = { x = x, y = y }, item = Render.sprite("fish", 3) }: Render.PlacedItem);
        Assert.assertEq(expected = shapesWith(noInfo(), Render.snappedAll(8.0, flat(10.0, 0.0) :: flat(21.0, 9.0) :: flat(30.0, 17.0) :: Nil)),
                        shapesWith(noInfo(), Render.snappedAll(8.0, Render.multiMesh2d(mm, 3) :: Nil)))

    /// 丸めはカメラの前に来る: snappedAll の後に zoom 2 を掛けても Sprite と同じ順で効く。
    @Test
    def testSnappedAllThenCameraMatchesSprites(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, 21.0, 30.0}, Vector#{0.0, 9.0, 17.0});
        let flat = (x: Float64, y: Float64) -> ({ at = { x = x, y = y }, item = Render.sprite("fish", 3) }: Render.PlacedItem);
        let zoomed = items -> CameraRig.centerOn({ x = 4.0, y = 4.0 }, { zoom = 2.0 }, { design = { x = 100.0, y = 100.0 } }, Render.snappedAll(8.0, items));
        Assert.assertEq(expected = shapesWith(noInfo(), zoomed(flat(10.0, 0.0) :: flat(21.0, 9.0) :: flat(30.0, 17.0) :: Nil)),
                        shapesWith(noInfo(), zoomed(Render.multiMesh2d(mm, 3) :: Nil)))

    /// 単体の turned は群れごと at を軸に回る（Poly と同じ）: (10,0) の匹は at の真下 (0,10) へ。
    @Test
    def testTurnedTurnsTheWholeGroupAroundAt(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0}, Vector#{0.0});
        let turned = { item = Render.turned(0.25, (Render.multiMesh2d(mm, 3))#item) | Render.multiMesh2d(mm, 3) };
        Assert.assertTrue(allClose(drawnWith(noInfo(), { at = { x = 0.0, y = 10.0 }, item = Render.sprite("fish", 3) |> Render.turned(0.25) } :: Nil),
                                   drawnWith(noInfo(), turned :: Nil)))

    /// 単体の scaled は群れごと at を軸に広がる（間隔も 2 倍）。
    @Test
    def testScaledSpreadsTheWholeGroupAroundAt(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, 20.0}, Vector#{0.0, 0.0});
        let scaled = { item = Render.scaled(2.0, (Render.multiMesh2d(mm, 3))#item) | Render.multiMesh2d(mm, 3) };
        Assert.assertEq(expected = (20.0, 0.0) :: (40.0, 0.0) :: Nil, positionsOf(scaled :: Nil))

    // ── 13. 回転・大きさが掛かった後の snappedAll ──

    /// 割り算が入る形でも、丸めた位置に 1e-9 の幅で載る。
    @Test
    def testSnappedAllAfterTurnAndScaleLandsOnTheGrid(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", None, Vector#{10.0, 21.0, 30.0}, Vector#{0.0, 9.0, 17.0});
        let placed = Render.multiMesh2d(mm, 3);
        let turned = { item = Render.turned(0.125, Render.scaled(3.0, placed#item)) | placed };
        let rounded = positionsOf(turned :: Nil) |> List.map(p -> (Float64.round(fst(p) / 4.0) * 4.0, Float64.round(snd(p) / 4.0) * 4.0));
        Assert.assertTrue(pairsClose(rounded, positionsOf(Render.snappedAll(4.0, turned :: Nil))))

    def pairsClose(a: List[(Float64, Float64)], b: List[(Float64, Float64)]): Bool =
        List.length(a) == List.length(b) and
        List.zip(a, b) |> List.forAll(pair -> Float64.abs(fst(fst(pair)) - fst(snd(pair))) < 0.000000001
                                              and Float64.abs(snd(fst(pair)) - snd(snd(pair))) < 0.000000001)

    // ── 5. 重なり順 ──

    /// SortingLayer が葉の z を層の底へ詰める時、群れの z も同じだけずれる。
    @Test
    def testSortingLayerShiftsTheGroupZ(): Unit \ Assert =
        let ctx = { atlas = { textureName = "", fontSize = 1.0, textureSize = 1.0, ascent = 0.0, descent = 0.0, lineGap = 0.0, glyphs = Map.empty() },
                    fontOf = _ -> { textureName = "", fontSize = 1.0, textureSize = 1.0, ascent = 0.0, descent = 0.0, lineGap = 0.0, glyphs = Map.empty() },
                    visible = { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } },
                    warnOnce = WarnSink.quiet(), diagnostics = None, display = Display.desktop({ x = 1.0, y = 1.0 }), preload3d = Scene3d.noPreload(), fixedAlpha = 0.0, physicsAlpha = 0.0 };
        let sprite = ({ at = { x = 0.0, y = 0.0 }, item = Render.sprite("fish", 10) }: Render.PlacedItem);
        let items = SortingLayer.stack(ctx, Tier.Front, ZStack.leaf(sprite :: Render.multiMesh2d(group(None), 13) :: Nil));
        Assert.assertEq(expected = 100 :: 103 :: Nil, items |> List.map(p -> Render.zOf(p#item)))

    // ── 6. F8 の注釈 ──

    /// F8 の注釈は群れ 1 つを 1 件で出し、名前に匹の数が入る。
    @Test
    def testAnnotateReportsTheGroupOnce(): Unit \ Assert =
        let everywhere = { position = { x = -100.0, y = -100.0 }, size = { x = 400.0, y = 400.0 } };
        Assert.assertEq(expected = ("multimesh2d", "fish ×3") :: Nil,
                        Annotate.hits(noInfo(), everywhere, groupItem(None) :: Nil) |> List.map(h -> (h#kind, h#name)))

    /// 群れの外形は中心の境界を絵の大きさ × 最大の大きさで広げた矩形（回転した匹が出る分も含む）。
    @Test
    def testAnnotateAabbCoversEveryMember(): Unit \ Assert =
        let mm = MultiMesh2d.build("fish", Some({ position = { x = 0.0, y = 0.0 }, size = { x = 6.0, y = 8.0 } }), Vector#{10.0, 30.0}, Vector#{0.0, 40.0});
        let aabb = Annotate.itemAabb(noInfo(), Render.multiMesh2d(mm, 3));
        // 半径 = 対角 10 の半分 = 5 → 10 − 5 から 30 + 5、0 − 5 から 40 + 5
        Assert.assertEq(expected = (5.0, -5.0, 30.0, 50.0), (aabb#position#x, aabb#position#y, aabb#size#x, aabb#size#y))

    // ── 8. 影絵・9. 読む絵の名前 ──

    @Test
    def testSilhouetteIsBlack(): Unit \ Assert =
        let black = Render.silhouetteAll(groupItem(None) :: Nil);
        Assert.assertEq(expected = (0.0, 0.0, 0.0) :: (0.0, 0.0, 0.0) :: (0.0, 0.0, 0.0) :: Nil,
                        drawnWith(noInfo(), black) |> List.map(d -> { let c = DrawCmd.colorOf(d); (c#r, c#g, c#b) }))

    @Test
    def testAssetNamesIncludeTheGroupTexture(): Unit \ Assert =
        Assert.assertEq(expected = Set#{"fish"}, Render.assetNames(groupItem(None) :: Nil))

    /// Pass が後で描く絵を群れが読めば、Sprite と同じく問題として挙がり、名前は見つからない名前へ替わる。
    @Test
    def testPassReadsSeeTheGroupTexture(): Unit \ Assert =
        let a = ({ name = "a", clear = RenderTarget.LoadOp.ClearTransparent,
                   items = Render.multiMesh2d(MultiMesh2d.build("c", None, Vector#{0.0}, Vector#{0.0}), 1) :: Nil }: Render.Pass);
        let c = ({ name = "c", clear = RenderTarget.LoadOp.ClearTransparent, items = Nil }: Render.Pass);
        let resolved = Render.resolvePassReads(Set.empty(), Render.passPlan(a :: c :: Nil));
        let readName = (p: Render.Pass) -> p#items |> List.map(placed -> match placed#item {
            case Render.Item.MultiMesh2d(g) => MultiMesh2d.fieldsOf(g#mesh)#texture
            case _                          => ""
        });
        Assert.assertEq(expected = (Render.PassPlanIssue.ReadsLaterPass("a", "c") :: Nil, ("@missing:c" :: Nil) :: Nil :: Nil),
                        (resolved#issues, List.map(readName, resolved#plan#passes)))

    // ── 描き出しの予算 ──

    /// softSceneOf は群れごとの匹の数を渡す（Clipped の中の群れも）。
    @Test
    def testSoftSceneCountsGroupsInsideClipped(): Unit \ Assert =
        let clipped = { item = Render.clipped(cell(), (groupItem(None))#item) | groupItem(None) };
        Assert.assertEq(expected = 3 :: 3 :: Nil, Render.softSceneOf(noInfo(), groupItem(None) :: clipped :: Nil)#multiMeshCounts)

    // ── 静的層 ──

    /// 静的層へ渡す前に群れは外れ（Clipped の中も）、外した数が分かる。多角形は残る。
    @Test
    def testStaticLayerDropsTheGroups(): Unit \ Assert =
        let tri = RawDraw.polygon({ x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 4.0 } :: Nil, { r = 1.0, g = 1.0, b = 1.0 }, 1);
        let clipped = { item = Render.clipped(cell(), (groupItem(None))#item) | groupItem(None) };
        let items = groupItem(Some(cell())) :: clipped :: ({ at = { x = 0.0, y = 0.0 }, item = tri }: Render.PlacedItem) :: Nil;
        let (kept, dropped) = Render.Internal.MultiMeshItem.withoutGroups(items);
        Assert.assertEq(expected = (1, 2), (List.length(kept), dropped))

    // ── 割り当て（performance.md の 5 節）──
    // 描く列を作る所は 1 匹 1 個の Drawable が主で、群れが省くのは 1 匹ごとの Item・PlacedItem・置き場所だけ。
    // 計画の「1/3 以下」は届かない（測ると約 0.8 倍）。1 コマの time が 3 倍速いのは、Item の木・compose・Extract を通らない分。

    def spritesBytes(n: Int32): Int64 =
        AllocMeter.measureBytes(3, _ -> List.length(fst(Render.draw(
            List.range(0, n) |> List.map(i -> ({ at = { x = Int32.toFloat64(i), y = 0.0 }, item = Render.sprite("fish", 3) }: Render.PlacedItem))))))

    def groupBytes(n: Int32, colored: Bool): Int64 =
        let xs = Vector.range(0, n) |> Vector.map(i -> Int32.toFloat64(i));
        AllocMeter.measureBytes(3, _ -> {
            let mm = MultiMesh2d.build("fish", None, xs, xs);
            let made = if (colored) MultiMesh2d.withColors(_ -> Color.rgb(0.5, 0.5, 0.5), mm) else mm;
            List.length(fst(Render.draw(Render.multiMesh2d(made, 3) :: Nil)))
        })

    /// 群れは Sprite を並べて描くより割り当てが少ない。
    @Test
    def testGroupAllocatesLessThanSprites(): Unit \ Assert =
        Assert.assertTrue(groupBytes(2000, false) * 10i64 <= spritesBytes(2000) * 9i64)

    /// 1 匹ごとの色（withColors）をつけても、Sprite を並べるより 1 割以上は増えない（測ると約 0.96 倍）。
    @Test
    def testColoredGroupAllocatesNoMoreThanSprites(): Unit \ Assert =
        Assert.assertTrue(groupBytes(2000, true) * 100i64 <= spritesBytes(2000) * 110i64)
}
