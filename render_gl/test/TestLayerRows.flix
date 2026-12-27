// 層を掛けた字が instance と層の値の表へ書く数を固定する（シェーダーが読む約束）。
mod RenderFrame.TestLayerRows {
    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.System
    import java.nio.ByteBuffer
    import java.nio.FloatBuffer
    use RenderFrame.{closeSpriteRun, emitSprite, stateSize}
    use RenderFrame.Internal.LayerTable
    use RenderFrame.Internal.RenderList.{RenderList, instanceFloats, newRenderListWith, rowCountOf}

    def registry(): RenderAsset.TextureRegistry =
        Map#{"font_a" => { id = GpuHandle.wrapTextureId(5), width = 100.0, height = 100.0 }}

    def glyph(row: Vector[Float64], range: Float64): DrawCmd.Drawable =
        let rect = (x, y, w, h) -> ({ position = { x = x, y = y }, size = { x = w, y = h } }: Rect2.Rect2);
        let gm = { xOff = 0.0, yOff = 0.0, glyphW = 10.0, glyphH = 10.0, advance = 8.0, s0 = 0.25, t0 = 0.5, s1 = 0.5, t1 = 0.75 };
        DrawCmd.glyphLayer("font_a", { x = 7.0, y = 9.0 }, { x = 0.2, y = 0.2 }, 0.0, { r = 1.0, g = 1.0, b = 1.0 }, 1.0, gm, 0, DrawCmd.BlendMode.Normal,
            DrawCmd.LayerRef.GlyphLayer({ row = row, pxPerUv = 80.0, range = range, line = rect(1.0, 2.0, 3.0, 4.0), glyphTop = 5.0, glyphBottom = 6.0,
                                          block = rect(11.0, 12.0, 13.0, 14.0), cut = { x = 8.0, y = -16.0 } }, 30.0, 40.0))

    def rowOf(style: LayerStyle.LayerStyle): Vector[Float64] =
        LayerStyle.passesOf(style) |> List.head |> Option.map(p -> p#row) |> Option.getWithDefault(Vector#{})

    def outline(width: Float64): Vector[Float64] = rowOf(LayerStyle.outlined({ r = 0.0, g = 0.0, b = 0.0 }, width))

    def drawn(table: LayerTable.LayerTable, warnLog: Ref[Set[String], Global], drawables: List[DrawCmd.Drawable]): RenderList \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let st: Array[Int32, Global] = Array.empty(Global, stateSize());
        let list = newRenderListWith(FloatBuffer.allocate(instanceFloats() * Int32.max(1, List.length(drawables))), FloatBuffer.allocate(0), table);
        List.forEach(d -> emitSprite(st, list, 1.0, 1.0, registry(), Set.empty(), warnLog, d), drawables);
        closeSpriteRun(st, list);
        list
    }

    def noWarn(): Ref[Set[String], Global] \ IO = unsafe Write[Global] as IO { Ref.fresh(Global, Set.empty()) }

    /// instance の 17〜37 番の欄（並びは RenderFrame.writeLayer の doc）。
    @Test
    def testGlyphLayerWritesInstanceFields(): Unit \ Assert + IO =
        let list = drawn(LayerTable.fresh(), noWarn(), glyph(outline(2.0), 10.0) :: Nil);
        let read = List.range(17, 38) |> List.map(i -> Float32.toFloat64(list#instances.get(i)));
        Assert.assertEq(expected = 1.0 :: 80.0 :: 10.0 :: 10.0 :: 0.0 :: 0.25 :: 0.5 :: 0.5 :: 0.75 ::
                                   1.0 :: 2.0 :: 3.0 :: 4.0 :: 5.0 :: 6.0 :: Float32.toFloat64(0.1f32) :: Float32.toFloat64(-0.2f32) :: 11.0 :: 12.0 :: 13.0 :: 14.0 :: Nil, read)

    /// 層の違う字も同じ run に入り、描く回数は増えない。
    @Test
    def testLayersStayInOneRun(): Unit \ Assert + IO =
        Assert.assertEq(expected = 1, rowCountOf(drawn(LayerTable.fresh(), noWarn(), glyph(outline(2.0), 10.0) :: glyph(outline(3.0), 10.0) :: glyph(outline(2.0), 10.0) :: Nil)))

    /// 作り直した同じ中身の row は同じ行を使う。
    @Test
    def testSameContentSharesTableRow(): Unit \ Assert + IO =
        let table = LayerTable.fresh();
        discard drawn(table, noWarn(), glyph(outline(2.0), 10.0) :: glyph(outline(3.0), 10.0) :: glyph(outline(2.0), 10.0) :: Nil);
        Assert.assertEq(expected = 2, LayerTable.rowCountOf(table))

    /// 増えた行だけを 1 回渡す。
    @Test
    def testPendingRowsAreSentOnce(): Unit \ Assert + IO =
        let table = LayerTable.fresh();
        let sent = () -> unsafe { Read[Global], Write[Global] } as IO {
            let log = Ref.fresh(Global, (Nil: List[(Int32, Int32)]));
            LayerTable.takePending(table, (_: ByteBuffer, first, count) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put((first, count) :: Ref.get(log), log) });
            Ref.get(log)
        };
        discard LayerTable.indexOf(table, outline(1.0));
        discard LayerTable.indexOf(table, outline(2.0));
        let a = sent();
        let b = sent();
        discard LayerTable.indexOf(table, outline(3.0));
        Assert.assertEq(expected = ((0, 2) :: Nil, Nil, (2, 1) :: Nil), (a, b, sent()))

    /// 空へ戻した後に引いた row は 0 番から並び、もう 1 度上げる。
    @Test
    def testResetStartsOver(): Unit \ Assert + IO =
        let table = LayerTable.fresh();
        let row = outline(1.0);
        discard LayerTable.indexOf(table, outline(9.0));
        discard LayerTable.indexOf(table, row);
        LayerTable.reset(table);
        Assert.assertEq(expected = (0, true), LayerTable.indexOf(table, row))

    /// 一杯の表は 0 番を返し、isFull が立つ。
    @Test
    def testFullTableFallsBackToFirstRow(): Unit \ Assert + IO =
        let table = LayerTable.fresh();
        List.range(0, LayerTable.height()) |> List.forEach(i -> discard LayerTable.indexOf(table, Vector#{Int32.toFloat64(i)}));
        let before = LayerTable.isFull(table);
        let (index, _) = LayerTable.indexOf(table, Vector#{-1.0});
        Assert.assertEq(expected = (false, 0, true), (before, index, LayerTable.isFull(table)))

    /// 描いた間に stderr へ出た行の数。
    def warnedLines(drawables: List[DrawCmd.Drawable]): Int32 \ IO =
        let old = System.err;
        let buf = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buf, true));
        discard drawn(LayerTable.fresh(), noWarn(), drawables);
        System.setErr(old);
        String.lines(buf.toString()) |> List.count(line -> String.contains(substr = "font_a", line))

    /// 距離を持つ幅より太い縁は、書体の名前つきで 1 回だけ知らせる（細い縁は黙る）。
    @Test
    def testOutlineWiderThanRangeWarnsOnce(): Unit \ Assert + IO =
        Assert.assertEq(expected = (0, 1),
            (warnedLines(glyph(outline(2.0), 10.0) :: Nil), warnedLines(glyph(outline(12.0), 10.0) :: glyph(outline(13.0), 10.0) :: Nil)))
}
