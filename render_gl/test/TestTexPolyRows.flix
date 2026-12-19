// 絵つきの多角形（PolygonRenderCmd#texture）が RenderList の行になる所（GL を呼ばない前半）を固定する。
// 並べた物（Merged）を emitRowItem へ順に渡して run を閉じ、行の欄と vertices を読む（倍率 1・Pass の絵は無し）。
// WhyNot: mod TestTexPolyRows にしない — 行を作る関数は RenderFrame の中の pub でない関数で、子のモジュールからしか呼べない。
mod RenderFrame.TestTexPolyRows {
    import java.nio.FloatBuffer
    use RenderFrame.{Merged, closeRuns, emitRowItem, polyVertCap, stateSize}
    use RenderFrame.Internal.RenderList.{ListRowKind, RenderList, instanceFloats, newRenderList, nextVertexOf, rowCountOf, rowsOf, setDesignSize, valuesOf, vertexFloats}

    // ── 組み立て ──

    def v(x: Float64, y: Float64): Vec2.Vec2 = { x = x, y = y }

    def square(): List[Vec2.Vec2] = v(0.0, 0.0) :: v(10.0, 0.0) :: v(10.0, 10.0) :: v(0.0, 10.0) :: Nil

    def corners(): List[Vec2.Vec2] = v(0.0, 0.0) :: v(1.0, 0.0) :: v(1.0, 1.0) :: v(0.0, 1.0) :: Nil

    def plainPoly(): DrawCmd.PolygonRenderCmd =
        { vertices = v(0.0, 0.0) :: v(10.0, 0.0) :: v(10.0, 10.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 }, alpha = 1.0,
          zIndex = 0, clip = None, blend = DrawCmd.BlendMode.Normal, grad = None, triangles = None, texture = None }

    /// 絵 name を貼った四角（三角形 2 枚 = 6 頂点）。
    def texPolyOf(name: String): DrawCmd.PolygonRenderCmd =
        { vertices = square(), color = { r = 1.0, g = 0.5, b = 0.25 }, alpha = 0.75, zIndex = 0, clip = None,
          blend = DrawCmd.BlendMode.Add, grad = None, triangles = None, texture = Some(DrawCmd.polyTexture(name, corners())) }

    def texPoly(): Merged = Merged.MPoly(texPolyOf("skin"))

    def registry(): RenderAsset.TextureRegistry =
        Map#{
            "skin" => { id = GpuHandle.wrapTextureId(7), width = 16.0, height = 16.0 },
            "mask" => { id = GpuHandle.wrapTextureId(9), width = 16.0, height = 16.0 }
        }

    /// 並べた物を順に積んで run を閉じた RenderList（"missing" は知らせ済み）。upsideDown = 上下逆に格納された描き先の名前。
    def listWith(upsideDown: Set[String], items: List[Merged]): RenderList \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let st: Array[Int32, Global] = Array.empty(Global, stateSize());
        let list = newRenderList(FloatBuffer.allocate(instanceFloats() * 8), FloatBuffer.allocate(vertexFloats() * 64));
        setDesignSize(list, 100.0, 100.0);
        let warnLog = Ref.fresh(Global, Set#{"missing"});
        List.forEach(item -> emitRowItem(st, list, 1.0, 1.0, registry(), upsideDown, warnLog, item), items);
        closeRuns(st, list);
        list
    }

    def listOf(items: List[Merged]): RenderList \ IO = listWith(Set.empty(), items)

    def cell(list: RenderList, row: Int32, col: Int32): Int32 \ IO = RenderFrame.TestRenderList.cellAt(rowsOf(list), row, col)

    def kindsOf(list: RenderList): List[Int32] \ IO = List.range(0, rowCountOf(list)) |> List.map(row -> cell(list, row, 0))

    def code(kind: ListRowKind): Int32 = RenderFrame.TestRenderList.codeOf(kind)

    /// 行 0 の頭の頂点の (u, v)（1 頂点 12 floats の 6・7 番目）。
    def firstUv(list: RenderList): (Float32, Float32) \ IO =
        let base = cell(list, 0, 1) * vertexFloats();
        (list#vertices.get(base + 6), list#vertices.get(base + 7))

    // ── 行 ──

    /// 絵つきの多角形の行は (種類 TexPoly, 頂点 6, 絵の番号 7, blend Add)。
    @Test
    def testTexturedPolygonRowCells(): Unit \ {Assert, IO} =
        let list = listOf(texPoly() :: Nil);
        Assert.assertEq(expected = (code(ListRowKind.TexPoly), 6, 7, RenderFrame.blendCode(DrawCmd.BlendMode.Add)),
                        (cell(list, 0, 0), cell(list, 0, 2), cell(list, 0, 3), cell(list, 0, 4)))

    /// 絵つきの多角形 2 個は run にまとめず 2 行。
    @Test
    def testTexturedPolygonsAreOneRowEach(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, rowCountOf(listOf(texPoly() :: texPoly() :: Nil)))

    /// 色だけの多角形・絵つき・色だけは、列の順のまま 3 行。
    @Test
    def testTexturedPolygonKeepsOrderAmongPolygons(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = code(ListRowKind.Poly) :: code(ListRowKind.TexPoly) :: code(ListRowKind.Poly) :: Nil,
                        kindsOf(listOf(Merged.MPoly(plainPoly()) :: texPoly() :: Merged.MPoly(plainPoly()) :: Nil)))

    /// 色だけの多角形（3 頂点）の後ろの絵つきの多角形の頭は、偶数の 4 にそろう。
    @Test
    def testTexturedPolygonStartsAtEvenSlot(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 4, cell(listOf(Merged.MPoly(plainPoly()) :: texPoly() :: Nil), 1, 1))

    /// 絵つきの多角形 6 頂点の後の書く位置は 12 枠（1 頂点 2 枠）。
    @Test
    def testTexturedPolygonTakesTwoSlotsPerVertex(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 12, nextVertexOf(listOf(texPoly() :: Nil)))

    /// 絵の無い名前の絵つきの多角形は行にしない。
    @Test
    def testMissingTextureDrawsNothing(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 0, rowCountOf(listOf(Merged.MPoly(texPolyOf("missing")) :: Nil)))

    /// 頭の頂点 (0, 0) の uv は (0, 0)。
    @Test
    def testFirstVertexUv(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0.0f32, 0.0f32), firstUv(listOf(texPoly() :: Nil)))

    /// 上下逆に格納された描き先の絵なら、頭の頂点の v は 1 − 0 = 1。
    @Test
    def testUpsideDownTargetFlipsV(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0.0f32, 1.0f32), firstUv(listWith(Set#{"skin"}, texPoly() :: Nil)))

    // ── 入れ物の大きさ ──

    /// 絵つきの四角の頂点の上限は 2 × 12 + 1 = 25 枠（色だけなら 12）。
    @Test
    def testTexturedPolygonVertexCap(): Unit \ Assert =
        Assert.assertEq(expected = 25, polyVertCap(texPolyOf("skin") :: Nil))

    // ── alphaOnly と alphaMask ──

    /// alphaOnly = true のとき、頂点の 10 番目の float に 1.0f32 が入る。
    @Test
    def testAlphaOnlySetsVertexFlag(): Unit \ {Assert, IO} =
        let baseTex = DrawCmd.polyTexture("skin", corners());
        let cmd = { texture = Some({ alphaOnly = true | baseTex }) | texPolyOf("skin") };
        let list = listOf(Merged.MPoly(cmd) :: Nil);
        let base = cell(list, 0, 1) * vertexFloats();
        Assert.assertEq(expected = 1.0f32, list#vertices.get(base + 10))

    /// alphaMask を付けた行は、col 10 にマスクの絵の番号、values に半テクセル内側の (minU, minV, maxU, maxV, channel, invert) が入る。
    @Test
    def testAlphaMaskedRowStoresMaskTexAndParams(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let mask: DrawCmd.PolyAlphaMask = {
            texture = "mask",
            uvRect = { position = { x = 0.25, y = 0.5 }, size = { x = 0.5, y = 0.25 } },
            channel = DrawCmd.MaskChannel.Green,
            mode = DrawCmd.MaskMode.Inverted
        };
        let baseTex = DrawCmd.polyTexture("skin", corners());
        let cmd = { texture = Some({ alphaMask = Some(mask) | baseTex }) | texPolyOf("skin") };
        let list = listOf(Merged.MPoly(cmd) :: Nil);
        let maskTexId = cell(list, 0, 10);
        let valStart = cell(list, 0, 11);
        let vs = valuesOf(list);
        // mask は 16×16 なので半テクセル = 0.5 / 16 = 0.03125。
        Assert.assertEq(
            expected = (9, 0.28125f32, 0.53125f32, 0.71875f32, 0.71875f32, 1.0f32, 1.0f32),
            (maskTexId, Array.get(valStart, vs), Array.get(valStart + 1, vs), Array.get(valStart + 2, vs),
             Array.get(valStart + 3, vs), Array.get(valStart + 4, vs), Array.get(valStart + 5, vs)))
    }

    /// alphaMask が参照する絵が無いときはマスク無し行（col 10 = 0）へフォールバックする。
    @Test
    def testAlphaMaskedMissingMaskTexFallsBackToUnmasked(): Unit \ {Assert, IO} =
        let mask: DrawCmd.PolyAlphaMask = {
            texture = "missing",
            uvRect = { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } },
            channel = DrawCmd.MaskChannel.Red,
            mode = DrawCmd.MaskMode.Normal
        };
        let baseTex = DrawCmd.polyTexture("skin", corners());
        let cmd = { texture = Some({ alphaMask = Some(mask) | baseTex }) | texPolyOf("skin") };
        let list = listOf(Merged.MPoly(cmd) :: Nil);
        Assert.assertEq(expected = (1, 0), (rowCountOf(list), cell(list, 0, 10)))
}
