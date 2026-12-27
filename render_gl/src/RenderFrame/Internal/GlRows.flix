// RenderFrame.Internal.GlRows — RenderList の行を GL へ流す（GL の backend）。pass を開いて閉じ（clear・viewport・後始末）、
// instance と頂点の入れ物を貸し、行 1 つを draw 1 回にする（スプライトの run・多角形の run・タイルの層・static layer の範囲・面・絵つきの多角形。mask つきスプライトと mask つきの面は 2 回）。
// 3D の場面を貼る行は、その場で場面を描き先へ直に描く（Design の解像度の場面は先に描いた texture を貼る。Render3d.GlRenderer.drawItem）。
// WhyNot: Native の解像度の場面を中間の texture に描いてから貼らない — 標本つきの描き先で場面の MSAA が消え、中間の 8 bit の丸めで GL の絵が変わる
//   （plans/engine-webgpu.md の 12.21）。
pub mod RenderFrame.Internal.GlRows {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.FloatBuffer
    use RenderFrame.Internal.LayerTable
    use RenderFrame.Internal.MultiMeshRows
    use RenderFrame.{TexPolyParts, mergedByZ, newRunState, emitMerged, addCountsTo, closeRuns, blendOf, countPolyDraw, countSceneRow, countSingleDraw, countSpriteDraw, polyVertCap, spriteCaps, surfaceMaskCap,
                     upsideDownTargetsOf}
    use RenderFrame.Internal.RenderList.{ColorAttachment, DepthStencil, Letterbox, PassHistory, PassSpec, PassTarget, RenderList, clearRenderList, glViewportOf,
                                         ListRowKind, blendAt, bufferAt, clipFlagAt, clipX0At, clipX1At, clipY0At, clipY1At, countAt, drawCountCodeOf, firstAt,
                                         hasClipColumns, instanceFloats, kindAt, maskFirstVertexAt, maskInstanceAt, maskStencilRefAt, maskVertexCountAt, newRenderListWith,
                                         setDesignSize, readsOf, rowCountOf, sceneIndexAt, surfaceMaskCountAt, surfaceMaskFirstAt, surfaceStencilAt, textureAt, valuesAt,
                                         rowsOf, screenPass, targetPass, valuesOf, vertexFloats}

    /// スプライト・タイル・多角形を描く program と uniform の location と、VAO と、1 フレームぶんを書き溜める入れ物。
    pub type alias BatchParts = {
        tileShader = Int32, instShader = Int32, polyBatchShader = Int32,
        tileUniforms = RenderShader.TileUniforms, instMultiplyBlend = Int32, polyBatchUniforms = RenderShader.PolyBatchUniforms,
        vao = Int32, quadVBO = Int32, polyBatchVao = Int32, polyBatchVbo = Int32, instVao = Int32, instVbo = Int32,
        instBuf = RenderBuf.Buf, polyBuf = RenderBuf.Buf, texPoly = TexPolyParts, layers = LayerParts
    }

    /// 層の値の表と、それを写した RGBA32F のテクスチャ。
    pub type alias LayerParts = { table = LayerTable.LayerTable, texture = Int32 }

    /// 初期化時に固定した GL のハンドルと uniform location。viewport は pass ごとに設定する。
    pub enum Bindings { case Bindings(Vector[Int32]) }

    pub type alias FrameArgs = {
        bindings = Bindings,
        registry = RenderAsset.TextureRegistry,
        clearColor = Color,
        designW = Float64,
        designH = Float64,
        fbW = Int32,
        fbH = Int32,
        sprites = List[RenderType.Drawable],
        tileMaps = List[RenderType.TileMapRenderCmd],
        polygons = List[RenderType.PolygonCmd],
        // 1 度だけ GPU に生成して使い回す静的多角形のレンジ列（無ければ Nil）。動的 polygons と
        // 同じ z 安定ソート列に混ぜて描くので重なり順は壊れない。camera（viewOffset/viewScale）
        // は各レンジが持ち、halfDesign は design/2 をここで計算して当てる。
        staticRanges = List[RenderStatic.Range],
        // 1 フレームぶんの instance / 頂点を直に書き溜める使い回しの入れ物
        // （バックエンドが起動時に 1 つずつ作って毎フレーム貸す）。
        instBuf = RenderBuf.Buf,
        polyBuf = RenderBuf.Buf,
        layers = LayerParts,
        // 宣言シェーダー面の描画依頼列。sprites/polygons/静的レンジと同じ z 安定ソート列に
        // 第 4 の run 種として混ぜ、各面の zIndex の位置で描く（水を床の上・壁の下に置ける）。
        surfaces = List[DrawCmd.SurfaceRenderCmd],
        multiMeshes = List[DrawCmd.MultiMesh2dRenderCmd],
        // 面の行 1 つの面を GL へ描くクロージャ（program の uniform location を知る塗りのコアが提供する。GlRows.RowDrawers#surface）。
        // stencil の始末と draw call の数えは GlRows が受け持つ。
        drawSurface = SurfaceDrawer,
        // 先に準備した 3D の場面の並び。番号ごとの z で 2D の並びに混ぜ、同じ z の中では surfaces の後に描く。
        scenes = Scene3dRenderer.Prepared,
        // None = 画面へのフレーム・Some(op) = レンダーターゲット（FBO）へのフレームで、op が前の中身の始末（RenderTarget.LoadOp の doc）。
        // 読むのは GlRows.passOfArgs だけ（描き先の始末と viewport は GlRows.renderPass が受ける PassSpec が決める）。
        targetClear = Option[RenderTarget.LoadOp],
        // レンダーターゲットのテクスチャ名の集合。上下逆に格納する backend（GlRows.targetUpsideDown が真）だけが引き、
        // この名前のスプライトの uv を標本時に上下反転する（emitSprite が見る）。
        targetNames = Set[String],
        // テクスチャが registry に無くて描かなかった名前の控え。フレームをまたいで残るものを
        // バックエンドが持って毎フレーム貸す — 毎フレーム作り直すと同じ知らせが 60 回/秒 出る。
        texWarnLog = Ref[Set[String], Global],
        // 2D の draw call の数と切れた理由の数を足し込む先（コマの中の描き先をまたいで溜め、塗りのコアが画面へ塗り終えた時に締める）。
        drawCounts = RenderDrawCounts.Holder
    }

    /// 面の行の面を塗る口: (gl, rows, 行, reads, values)。行の program と values と reads の絵で塗る（stencil は GlRows が張ってから呼ぶ）。
    pub type alias SurfaceDrawer = (GlContext, Array[Int32, Global], Int32, Array[Int32, Global], Array[Float32, Global]) -> Unit \ IO

    /// 行を流す時に GL の backend の外へ頼む描き物。scene = 3D の場面を貼る行で番号の場面を描く・
    /// surface = 面の行の面を塗る（SurfaceDrawer）。
    pub type alias RowDrawers = {
        scene = Int32 -> Unit \ IO,
        surface = SurfaceDrawer
    }

    /// GL の描き先（FBO）は行 0 が下で、上下逆に格納される。
    pub def targetUpsideDown(): Bool = true

    /// args#targetClear から pass を作る（None = 画面）。Pass の描き先の番号と形式は問わない（GL は bind 済みの framebuffer へ描く）。
    /// GL の描き先はいつも stencil を持つ（窓は GLFW_STENCIL_BITS・Pass は RenderTargetGl の renderbuffer）。
    // WhyNot: Pass の標本の数を描き先から引かない — renderFrameMixed（テストが組む）には描き先の表が無い。resolve と history は RenderPaint.GlPaint.paintTarget が
    //   自分で組んだ pass から読むので、ここの pass は描き先の始末と viewport にだけ使う。
    pub def passOfArgs(args: FrameArgs): PassSpec =
        match args#targetClear {
            case None     => screenPass((args#fbW, args#fbH), (args#designW, args#designH), args#clearColor, DepthStencil.DepthAndStencil)
            case Some(op) => targetPass((args#fbW, args#fbH), { texture = -1, format = RenderTarget.Format.Rgba8Unorm, load = op },
                                        DepthStencil.DepthAndStencil, 1, PassHistory.NoHistory)
        }

    /// pass 1 つを今 bind されている framebuffer へ描く。描き先の始末と viewport は pass で決める（args#targetClear は読まない）。
    pub def renderPass(gl: GlContext, args: FrameArgs, pass: PassSpec): Unit \ IO =
        if (pass#width <= 0 or pass#height <= 0) ()
        else {
            beginPass(gl, pass);
            let list = prepareRenderList(gl, args);
            let upsideDown = upsideDownTargetsOf(targetUpsideDown(), () -> args#targetNames);
            emitFrameMixed(gl, glStateOf(args, pass), list, args, pass, upsideDown);
            endPass(gl)
        }

    /// 描き先の前の中身を始末し、viewport を張る。画面は黒帯を含む全面を黒 → design 領域だけ clearColor の 2 段階の clear
    /// （余りを先に塗ってある pass（Letterbox.Kept）は、全面の黒を飛ばして design 領域だけ塗る）。
    def beginPass(gl: GlContext, pass: PassSpec): Unit \ IO =
        let (vpX, vpY, vpW, vpH) = glViewportOf(pass);
        match pass#target {
            case PassTarget.Screen(screen) =>
                let clearColor = screen#clearColor;
                if (screen#letterbox == Letterbox.Kept) () else clearWhole(gl, pass);
                gl.viewport(vpX, vpY, vpW, vpH);
                gl.enable(GlConst.SCISSOR_TEST);
                gl.scissor(vpX, vpY, vpW, vpH);
                gl.clearColor(RenderUtil.f32(clearColor#r), RenderUtil.f32(clearColor#g),
                              RenderUtil.f32(clearColor#b), 1.0f32);
                gl.clear(GlConst.COLOR_BUFFER_BIT);
                gl.disable(GlConst.SCISSOR_TEST)
            case PassTarget.Target(color, _) =>
                gl.viewport(vpX, vpY, vpW, vpH);
                clearColorAttachment(gl, color)
        }

    /// 画面の全面（余りを含む）を黒で塗る。
    def clearWhole(gl: GlContext, pass: PassSpec): Unit \ IO =
        gl.viewport(0, 0, pass#width, pass#height);
        gl.clearColor(0.0f32, 0.0f32, 0.0f32, 1.0f32);
        gl.clear(GlConst.COLOR_BUFFER_BIT)

    /// Pass の色の attachment を load の 3 択で始末する（RenderTarget.LoadOp の doc を参照）。
    def clearColorAttachment(gl: GlContext, color: ColorAttachment): Unit \ IO =
        match color#load {
            case RenderTarget.LoadOp.Clear(c) =>
                gl.clearColor(RenderUtil.f32(c#r), RenderUtil.f32(c#g), RenderUtil.f32(c#b), 1.0f32);
                gl.clear(GlConst.COLOR_BUFFER_BIT)
            case RenderTarget.LoadOp.ClearTransparent =>
                gl.clearColor(0.0f32, 0.0f32, 0.0f32, 0.0f32);
                gl.clear(GlConst.COLOR_BUFFER_BIT)
            case RenderTarget.LoadOp.Keep => ()
        }

    /// pass の後始末。scissor を外し blend を Normal に戻す — 有効なまま・Add / Multiply のまま持ち越すと、次のコマの全画面 clear や
    /// タイルマップ、F8 注釈のスクリーンショットの描き直しが小矩形に切られ、違う重ね方で合成される。
    def endPass(gl: GlContext): Unit \ IO =
        gl.disable(GlConst.SCISSOR_TEST);
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal)

    /// 描く物の数ぶん書ける instance と頂点の入れ物（1 コマ 1 本の使い回し）を貸した空の列。
    /// 行は pass の終わりまで溜まるので、instance はスプライトの数ぶん取る。
    /// 頂点は多角形と mask（スプライトと面）を三角形へほどいた数の上限で先に広げておく（溜めている途中で取り直す＝書きかけを捨てることが起きない）。
    def prepareRenderList(gl: GlContext, args: FrameArgs): RenderList \ IO =
        let instBuf = args#instBuf;
        let polyBuf = args#polyBuf;
        // 群れの匹は sprites に入らないので、入れ物の数へ別に足す。
        let (spriteCount, maskVerts) = spriteCaps(args#sprites);
        RenderBuf.ensure(gl, instBuf, Int32.max(1, spriteCount + MultiMeshRows.multiMeshCaps(args#multiMeshes)) * instanceFloats());
        RenderBuf.ensure(gl, polyBuf, Int32.max(3, polyVertCap(args#polygons) + maskVerts + surfaceMaskCap(args#surfaces)) * vertexFloats());
        let table = args#layers#table;
        // GL は draw を呼んだ順に読むので、前の pass の draw を待たずに空へ戻せる。
        if (LayerTable.needsReset(table)) LayerTable.reset(table) else ();
        newRenderListWith(RenderBuf.buffer(instBuf), RenderBuf.buffer(polyBuf), table)

    // ── GL の backend の状態（Int32 の配列 1 本・gs）──
    // 0=instShader 1=instVao 2=instVbo 3=instMultiplyBlend 4=polyBatchShader 5=polyBatchVao 6=polyBatchVbo
    // 7-10=viewport (x, y, 幅, 高さ・GL の左下原点) 11=tileShader
    // 12-15=多角形のシェーダーの uniform location（multiplyBlend・viewOffset・viewScale・halfDesign）
    // 16-19=tile シェーダーの uniform location（layerPos・tileSize・tileScale・layerColor）
    // 20=絵つきの多角形の program 21=その VAO 22-25=その uniform location（多角形と同じ並び） 26=その sampler
    // WhyNot: record で持ち回らない — 1 item ごとに record の欄を辿る代金が物量の画面で 1 コマに出る（RenderFrame の st と同じ形）。
    pub def bindingsOf(args: BatchParts): Bindings =
        let poly = args#polyBatchUniforms;
        let tile = args#tileUniforms;
        let tex = args#texPoly;
        let texLocs = tex#uniforms;
        Bindings.Bindings(Vector#{args#instShader, args#instVao, args#instVbo, args#instMultiplyBlend,
               args#polyBatchShader, args#polyBatchVao, args#polyBatchVbo,
               0, 0, 0, 0, args#tileShader,
               poly#multiplyBlend, poly#viewOffset, poly#viewScale, poly#halfDesign,
               tile#layerPos, tile#tileSize, tile#tileScale, tile#layerColor,
               tex#shader, tex#vao, texLocs#multiplyBlend, texLocs#viewOffset, texLocs#viewScale, texLocs#halfDesign, tex#sampler,
               tex#maskBoundsLoc, tex#maskParamsLoc})

    def glStateOf(args: FrameArgs, pass: PassSpec): Array[Int32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (vpX, vpY, vpW, vpH) = glViewportOf(pass);
        let Bindings.Bindings(template) = args#bindings;
        let gs = Vector.toArray(Global, template);
        Array.put(vpX, 7, gs);
        Array.put(vpY, 8, gs);
        Array.put(vpW, 9, gs);
        Array.put(vpH, 10, gs);
        gs
    }

    /// 層の値の表を貼る unit。
    // WhyNot: 0〜16 を使わない — 3D の材質と画面の絵（Render3d の *TextureUnit）が貼り替え、2D の行へ戻った時に別の絵を読む。
    pub def layerTextureUnit(): Int32 = 17

    /// 表に増えた行を上げ、sprite の program の読み取り先の unit に貼る（1 行も無ければ、読まれないので何もしない）。
    def syncLayers(gl: GlContext, layers: LayerParts): Unit \ IO =
        if (LayerTable.rowCountOf(layers#table) == 0) ()
        else {
            gl.activeTexture(GlConst.TEXTURE0 + layerTextureUnit());
            gl.bindTexture(GlConst.TEXTURE_2D, layers#texture);
            LayerTable.takePending(layers#table, (pixels, first, count) -> {
                let floats = pixels.asFloatBuffer();
                discard floats.limit((first + count) * LayerTable.rowBytes() / 4);
                discard floats.position(first * LayerTable.rowBytes() / 4);
                gl.texSubImageRgba32f(0, first, LayerTable.width(), count, floats)
            });
            gl.activeTexture(GlConst.TEXTURE0)
        }

    def polyLocsAt(): Int32 = 12

    def tileLocsAt(): Int32 = 16

    def texPolyLocsAt(): Int32 = 22

    /// scissor を張り替える。y は GL の左下原点へ反転し、viewport と交差する
    /// （clip が画面外へ食み出しても letterbox の黒帯を侵さない）。
    /// 幅か高さが 0 以下の矩形は glScissor(…, 0, 0) になり、その run は何も描かない。
    /// clipFlag = 0 は「clip 矩形なし」（scissor 無効化）。
    pub def setScissorAt(gl: GlContext, gs: Array[Int32, Global], clipFlag: Int32,
                         x0: Int32, y0: Int32, x1: Int32, y1: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (clipFlag == 0) gl.disable(GlConst.SCISSOR_TEST)
        else {
            let vpX = Array.get(7, gs);
            let vpY = Array.get(8, gs);
            let vpW = Array.get(9, gs);
            let vpH = Array.get(10, gs);
            let cx0 = Int32.max(0, x0);
            let cx1 = Int32.min(vpW, x1);
            let cy0 = Int32.max(0, y0);
            let cy1 = Int32.min(vpH, y1);
            gl.enable(GlConst.SCISSOR_TEST);
            gl.scissor(vpX + cx0, vpY + vpH - cy1,
                       Int32.max(0, cx1 - cx0), Int32.max(0, cy1 - cy0))
        }
    }

    /// 行を順に GL へ流し、列を空にする。st = front-end の状態（draw call を数える先）・draw = 3D の場面と面を描く口。
    pub def drawRenderList(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], list: RenderList, draw: RowDrawers): Unit \ IO =
        drawRowsFrom(gl, GlCache.GlCache(gs), DrawTally.DrawTally(st), draw#scene, draw#surface, list#instances, list#vertices, rowsOf(list), valuesOf(list),
                     ReadTable.ReadTable(readsOf(list)), 0, rowCountOf(list));
        clearRenderList(list)

    // 行のループの引数で、同じ Array[Int32, Global] が並ぶ物を型で分ける（入口で包み、drawRow の頭で 1 回剥がす）。
    // WhyNot: 葉（RenderSprite・RenderFrame の数え・SurfaceDrawer）まで包んだまま渡さない — 別のモジュールの pub の型を替えることになる。
    /// GL の状態の控え（program・VAO・viewport・uniform の位置）。
    enum GlCache { case GlCache(Array[Int32, Global]) }
    /// front-end の run の状態（draw call を数える先）。
    enum DrawTally { case DrawTally(Array[Int32, Global]) }
    /// 面の行が読む絵の組（RenderList の reads）。
    enum ReadTable { case ReadTable(Array[Int32, Global]) }

    // WhyNot: 行ごとに list と draw の欄を引かない — 行が描く物の数だけある画面で、record の欄を辿る代金が 1 コマに出る。入れ物と配列はここで 1 回取る。
    def drawRowsFrom(gl: GlContext, cache: GlCache, tally: DrawTally, drawScene: Int32 -> Unit \ IO,
                     drawSurface: SurfaceDrawer,
                     instances: FloatBuffer, vertices: FloatBuffer,
                     rows: Array[Int32, Global], values: Array[Float32, Global], readTable: ReadTable, row: Int32, n: Int32): Unit \ IO =
        if (row >= n) ()
        else {
            drawRow(gl, cache, tally, drawScene, drawSurface, instances, vertices, rows, values, readTable, row);
            drawRowsFrom(gl, cache, tally, drawScene, drawSurface, instances, vertices, rows, values, readTable, row + 1, n)
        }

    /// 行 1 つを draw 1 回で描き、draw call を数える（種類ごとの描き方は drawPolyRow などへ）。clip の欄を持たない種類（タイル・面・3D の場面）は scissor を切って描く。
    // WhyNot: 末尾を呼び出しで終えない — 行が描く物の数だけある画面で drawRowsFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def drawRow(gl: GlContext, cache: GlCache, tally: DrawTally, drawScene: Int32 -> Unit \ IO,
                drawSurface: SurfaceDrawer,
                instances: FloatBuffer, vertices: FloatBuffer,
                rows: Array[Int32, Global], values: Array[Float32, Global], readTable: ReadTable, row: Int32): Unit \ IO =
        let GlCache.GlCache(gs) = cache;
        let DrawTally.DrawTally(st) = tally;
        let ReadTable.ReadTable(reads) = readTable;
        let kind = kindAt(rows, row);
        if (hasClipColumns(kind)) setRowScissor(gl, gs, rows, row) else gl.disable(GlConst.SCISSOR_TEST);
        match kind {
            case ListRowKind.Sprite  => drawSpriteRow(gl, gs, st, instances, rows, row)
            case ListRowKind.Poly    => drawPolyRow(gl, gs, st, vertices, rows, values, row)
            case ListRowKind.Tile    => drawTileRow(gl, gs, st, rows, values, row)
            case ListRowKind.StaticRange  => drawStaticRow(gl, gs, st, rows, values, row)
            case ListRowKind.Mask    => drawMaskRow(gl, gs, st, instances, vertices, rows, values, row)
            case ListRowKind.Scene3d => drawSceneRow(st, drawScene, rows, row)
            case ListRowKind.Surface => drawSurfaceRow(gl, gs, st, drawSurface, vertices, rows, values, reads, row)
            case ListRowKind.TexPoly => drawTexPolyRow(gl, gs, st, vertices, rows, values, row)
        };
        ()

    /// 行 row の clip で scissor を張る（clip の欄を持つ種類の行だけ）。
    def setRowScissor(gl: GlContext, gs: Array[Int32, Global], rows: Array[Int32, Global], row: Int32): Unit \ IO =
        setScissorAt(gl, gs, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row))

    /// スプライトの行（instances の run）を 1 回の instanced draw で描く。
    def drawSpriteRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], instances: FloatBuffer,
                      rows: Array[Int32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let texId = textureAt(rows, row);
        let blendC = blendAt(rows, row);
        RenderSprite.drawSpriteInstancedBuf(gl, Array.get(0, gs), Array.get(1, gs), Array.get(2, gs), texId,
                                            Array.get(3, gs), blendOf(blendC), instances, firstAt(rows, row), countAt(rows, row));
        countSpriteDraw(st, texId, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row),
                        blendC, false, 1)
    }

    /// mask つきスプライトの行: stencil の値が 1 なら先に stencil を全部 0 にし（RenderList.nextMaskRef）、mask を stencil へ書いて
    /// その内側だけ 1 体を描く（draw 2 回）。値が 0（mask が 3 頂点未満）なら stencil を使わずに 1 体を描く。
    def drawMaskRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], instances: FloatBuffer, vertices: FloatBuffer,
                    rows: Array[Int32, Global], values: Array[Float32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let texId = textureAt(rows, row);
        let blendC = blendAt(rows, row);
        let ref = maskStencilRefAt(rows, row);
        if (ref == 0)
            RenderSprite.drawSpriteInstancedBuf(gl, Array.get(0, gs), Array.get(1, gs), Array.get(2, gs), texId,
                                                Array.get(3, gs), blendOf(blendC), instances, maskInstanceAt(rows, row), 1)
        else {
            if (ref == 1) {
                RenderSprite.clearStencil(gl);
                setRowScissor(gl, gs, rows, row)
            } else ();
            RenderSprite.writeStencilMask(gl, Array.get(4, gs), Array.get(5, gs), Array.get(6, gs), gs, polyLocsAt(),
                                          values, 0, vertices, maskFirstVertexAt(rows, row), maskVertexCountAt(rows, row), ref);
            RenderSprite.drawSpriteInstancedBuf(gl, Array.get(0, gs), Array.get(1, gs), Array.get(2, gs), texId,
                                                Array.get(3, gs), blendOf(blendC), instances, maskInstanceAt(rows, row), 1);
            RenderSprite.endStencilMask(gl)
        };
        countSpriteDraw(st, texId, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row),
                        blendC, true, if (ref == 0) 1 else 2)
    }

    /// 面の行: stencil の値が 1 なら先に stencil を全部 0 にし、mask を stencil へ書いてその内側だけ面を塗る（draw 2 回）。
    /// 値が 0（mask が無いか 3 頂点未満）なら面をそのまま塗る。塗るのは塗りのコアの drawSurface（program と uniform と絵の bind）。
    def drawSurfaceRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global],
                       drawSurface: SurfaceDrawer,
                       vertices: FloatBuffer, rows: Array[Int32, Global], values: Array[Float32, Global], reads: Array[Int32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let ref = surfaceStencilAt(rows, row);
        if (ref == 0) drawSurface(gl, rows, row, reads, values)
        else {
            if (ref == 1) RenderSprite.clearStencil(gl) else ();
            RenderSprite.writeStencilMask(gl, Array.get(4, gs), Array.get(5, gs), Array.get(6, gs), gs, polyLocsAt(),
                                          values, 0, vertices, surfaceMaskFirstAt(rows, row), surfaceMaskCountAt(rows, row), ref);
            drawSurface(gl, rows, row, reads, values);
            RenderSprite.endStencilMask(gl)
        };
        countSingleDraw(st, drawCountCodeOf(ListRowKind.Surface), if (ref == 0) 1 else 2)
    }

    /// 3D の場面を貼る行: 番号の場面を描く（描き終えた場面は viewport を design の矩形へ戻し・scissor を切り・blend を Normal へ戻す）。
    def drawSceneRow(st: Array[Int32, Global], drawScene: Int32 -> Unit \ IO, rows: Array[Int32, Global], row: Int32): Unit \ IO =
        drawScene(sceneIndexAt(rows, row));
        countSceneRow(st)

    /// 多角形の行（vertices の run）を 1 回の draw で描く。
    def drawPolyRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], vertices: FloatBuffer,
                    rows: Array[Int32, Global], values: Array[Float32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let blendC = blendAt(rows, row);
        RenderSprite.drawPolygonRange(gl, Array.get(4, gs), Array.get(5, gs), Array.get(6, gs), gs, polyLocsAt(), blendOf(blendC),
                                      values, valuesAt(rows, row), vertices, firstAt(rows, row), countAt(rows, row));
        countPolyDraw(st, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row), blendC)
    }

    /// 絵つきの多角形の行（vertices の 1 頂点 2 枠の範囲）を絵の番号の絵で 1 回の draw で描く。
    def drawTexPolyRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], vertices: FloatBuffer,
                       rows: Array[Int32, Global], values: Array[Float32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let count = countAt(rows, row);
        RenderSprite.drawTexturedRange(gl, Array.get(20, gs), Array.get(21, gs), Array.get(6, gs), Array.get(26, gs), textureAt(rows, row),
                                       bufferAt(rows, row), Array.get(27, gs), Array.get(28, gs),
                                       gs, texPolyLocsAt(), blendOf(blendAt(rows, row)), values, valuesAt(rows, row), vertices, firstAt(rows, row), count);
        countSingleDraw(st, drawCountCodeOf(ListRowKind.TexPoly), if (count < 3) 0 else 1)
    }

    /// タイルの層の行を 1 回の instanced draw で描く。TileMapRenderCmd は blend を持たない（いつも Normal）ので、前の行の Add / Multiply を戻す。
    def drawTileRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global],
                    rows: Array[Int32, Global], values: Array[Float32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal);
        RenderSprite.drawTileMapInstanced(gl, Array.get(11, gs), textureAt(rows, row), bufferAt(rows, row), gs, tileLocsAt(),
                                          values, valuesAt(rows, row), countAt(rows, row));
        countSingleDraw(st, drawCountCodeOf(ListRowKind.Tile), 1)
    }

    /// static layer の範囲の行を、頂点の buffer（VAO）の範囲で 1 回の draw で描く（上げも三角形化もしない）。
    def drawStaticRow(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global],
                      rows: Array[Int32, Global], values: Array[Float32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let count = countAt(rows, row);
        RenderSprite.drawStaticRange(gl, Array.get(4, gs), bufferAt(rows, row), gs, polyLocsAt(), blendOf(blendAt(rows, row)),
                                     values, valuesAt(rows, row), firstAt(rows, row), count);
        countSingleDraw(st, drawCountCodeOf(ListRowKind.StaticRange), if (count < 3) 0 else 1)
    }

    /// run を閉じ、溜まった行を GL へ流す（pass の終わりに呼ぶ）。draw = 3D の場面と面を描く口（RowDrawers）。
    def flushRows(gl: GlContext, gs: Array[Int32, Global], st: Array[Int32, Global], list: RenderList, draw: RowDrawers): Unit \ IO =
        closeRuns(st, list);
        if (rowCountOf(list) == 0) () else drawRenderList(gl, gs, st, list, draw)

    /// 1 フレーム描画: タイル層・sprites・polygons・静的レンジ・シェーダー面を
    /// 1 本の安定ソート列に混ぜ、共有の zIndex どおりの重なり順で描く。黒帯部分は scissor で clear する。
    /// 描き先は args#targetClear で決める（None = 画面）。Pass の描き先の番号と形式は問わない（GL は bind 済みの framebuffer へ描き、どちらも読まない）。
    pub def renderFrameMixed(gl: GlContext, args: FrameArgs): Unit \ IO =
        renderPass(gl, args, passOfArgs(args))

    /// 1 つの pass の中身を、z の列にして GL の backend へ流す（clear と後始末は呼ぶ側）。
    /// gs = GL の backend の状態（GlRows の並び）・list = backend が貸した入れ物の空の列。
    def emitFrameMixed(gl: GlContext, gs: Array[Int32, Global], list: RenderList, args: FrameArgs,
                       pass: PassSpec, upsideDownTargets: Set[String]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        // タイル層・sprites・polygons・静的レンジ・シェーダー面を 1 本の安定ソート列に
        // マージして描く。sprite だけ z 順にし polygon を最後へまとめて描くと、ワールド
        // 配置のポリゴン（武器グリフ等）が手前のポップアップを貫通してしまう。全種を
        // 同じ列で並べることで、重なり順が並べ替え鍵の指定どおりになる。静的レンジは
        // 「頂点は既に GPU にある永続 VBO の範囲」を軽い値で表す run 種で、同鍵の
        // 動的アイテムとの前後も入力順で保たれる（洞窟の壁 z=2 が粒 z=2 を正しく隠す等）。
        // 同一鍵内は入力順（tiles → sprites → multiMeshes → polygons → static → surfaces）を保つ
        // （stableByZ が構造的に保証）。シェーダー面は zIndex の位置で両 run を吐いてから
        // 1 枚描くので、水を床(z=0)の上・壁(z=2)の下に置ける（clear 直後の一括描画だと
        // zIndex を無視して最下になり、不透明な背景に覆われて消える）。
        // 同 z 内は入力順 = tiles → sprites → multiMeshes → polygons → static → surfaces なので、
        // 「同 z ならタイル層が奥」が安定ソートの規約としてそのまま立つ
        // （タイル層を手前に出すには大きい zIndex）。
        let sortedMerged = mergedByZ({ tiles = args#tileMaps, sprites = args#sprites, multiMeshes = args#multiMeshes, polygons = args#polygons,
                                      statics = args#staticRanges, surfaces = args#surfaces, sceneZs = args#scenes#zIndexes });
        // clip 矩形 → framebuffer 座標の整数 scissor 矩形 (x0, y0, x1, y1)（top-left 原点）。
        // record に Eq が無いので、run の分断キーはこの int 組で比較する（fb 画素への
        // 量子化を兼ね、1px 未満の差で run を無駄に割らない）。
        let (_, _, vpW, vpH) = pass#viewport;
        let scaleX = Int32.toFloat64(vpW) / args#designW;
        let scaleY = Int32.toFloat64(vpH) / args#designH;
        // 連続する「同じテクスチャ・同じ scissor・同じ blend」のスプライトを 1 回の
        // instanced draw にまとめる（run 収集 → flush）。1 要素 1 draw call だと呼び出しの
        // 固定費が積み上がり、数千体で描画時間のほとんどを占めてしまうため。
        let st = newRunState(args#drawCounts);
        let drawPrepared = args#scenes#draw;
        let sceneViewport = { x = Array.get(7, gs), y = Array.get(8, gs), width = Array.get(9, gs), height = Array.get(10, gs),
                              scaleX = scaleX, scaleY = scaleY };
        let draw = { scene = i -> drawPrepared(sceneViewport, i), surface = args#drawSurface };
        setDesignSize(list, args#designW, args#designH);
        emitMerged(st, list, scaleX, scaleY, args#registry, upsideDownTargets, args#texWarnLog, sortedMerged);
        syncLayers(gl, args#layers);
        flushRows(gl, gs, st, list, draw);
        addCountsTo(args#drawCounts, st)
    }
}
