// 絵つきの多角形（PolygonRenderCmd#texture）が RenderList の行になる所（GL を呼ばない前半）を固定する。
// 並べた物（Merged）を emitRowItem へ順に渡して run を閉じ、行の欄と vertices を読む（倍率 1・Pass の絵は無し）。
// WhyNot: mod TestTexPolyRows にしない — 行を作る関数は RenderFrame の中の pub でない関数で、子のモジュールからしか呼べない。
mod RenderFrame.TestTexPolyRows {
    import java.nio.FloatBuffer
    use RenderFrame.{Merged, closeRuns, emitRowItem, polyVertCap, stateSize}
    use RenderFrame.Internal.RenderList.{ListRowKind, RenderList, instanceFloats, newRenderList, nextVertexOf, rowCountOf, rowsOf, vertexFloats}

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
          blend = DrawCmd.BlendMode.Add, grad = None, triangles = None, texture = Some({ name = name, uvs = corners() }) }

    def texPoly(): Merged = Merged.MPoly(texPolyOf("skin"))

    def registry(): RenderAsset.TextureRegistry =
        Map#{"skin" => { id = GpuHandle.wrapTextureId(7), width = 16.0, height = 16.0 }}

    /// 並べた物を順に積んで run を閉じた RenderList（"missing" は知らせ済み）。upsideDown = 上下逆に格納された描き先の名前。
    def listWith(upsideDown: Set[String], items: List[Merged]): RenderList \ IO =
        let st: Array[Int32, Static] = Array.empty(Static, stateSize());
        let list = newRenderList(FloatBuffer.allocate(instanceFloats() * 8), FloatBuffer.allocate(vertexFloats() * 64));
        let warnLog = Ref.fresh(Static, Set#{"missing"});
        List.forEach(item -> emitRowItem(st, list, 1.0, 1.0, registry(), upsideDown, warnLog, item), items);
        closeRuns(st, list);
        list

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
}
