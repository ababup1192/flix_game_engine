// RenderFrame.Internal.WebGpuRows — 1 回の renderCommands を、GL と同じ前半（mergedByZ → emitMerged が RenderList を作る）で行にし、
// 行を WebGPU の render pass へ流す。device・pipeline・絵と頂点の buffer の表・instance と頂点と values の buffer は呼ぶ側（WebGpuPaint）が持ち、関数の record で渡す。
// 描くのはスプライト・字・箱（mask つきを含む）・多角形・絵つきの多角形・タイルの層・static layer・面（mask つきを含む）と、先に自分の texture へ描いた 3D の場面を z の位置で貼る行。
pub mod RenderFrame.Internal.WebGpuRows {
    import fge.webgpu.RenderPass
    import java.nio.FloatBuffer
    use RenderFrame.{addCountsTo, closeRuns, countPolyDraw, countSceneRow, countSingleDraw, countSpriteDraw, emitMerged, mergedByZ, newRunState,
                     polyVertCap, spriteCaps, surfaceMaskCap, upsideDownTargetsOf, usesStencil, writeInstAt}
    use RenderFrame.Internal.LayerTable
    use RenderFrame.Internal.MultiMeshRows
    use RenderFrame.Internal.RenderList.{DepthStencil, ListRowKind, PassSpec, blendAt, bufferAt, clipFlagAt, clipX0At, clipX1At, clipY0At, clipY1At, countAt,
                                         drawCountCodeOf, firstAt, glViewportOf, hasClipColumns, hasLetterbox, hasTextureColumn, kindAt, maskFirstVertexAt,
                                         maskInstanceAt, maskStencilRefAt, maskVertexCountAt, newRenderListWith, nextInstanceOf, nextVertexOf, readFields, readsOf,
                                         rowCountOf, rowsOf, sceneIndexAt, screenClearColorOf, setDesignSize, stencilRefOf, surfaceFirstReadAt, surfaceMaskCountAt,
                                         surfaceMaskFirstAt, surfaceReadCountAt, surfaceStencilAt, targetTextureOf, texVertexSlots, textureAt, valueCountOf, valuesAt, valuesOf}

    // draw の先頭は要素番号、uniform の位置は byte。両者の変換は転送側で済ませる。
    pub enum InstanceIndex { case InstanceIndex(Int32) }
    pub enum VertexIndex { case VertexIndex(Int32) }
    pub enum UniformOffset { case UniformOffset(Int32) }
    pub type alias UploadBases = (InstanceIndex, VertexIndex, UniformOffset)

    /// 描き先（texture）は上下逆に格納しない（行 0 が上）。
    pub def targetUpsideDown(): Bool = false

    /// pipeline の形（setPipeline に渡す番号）。
    pub def shapeSprite(): Int32 = 0
    pub def shapePoly(): Int32 = 1
    pub def shapeTile(): Int32 = 2
    /// 3D の場面を描いた texture を貼る形（WebGpuShader.sceneWgsl）。blend はいつも blendScene。
    pub def shapeScene(): Int32 = 3
    /// 絵つきの多角形の形（WebGpuShader.texPolyWgsl）。
    pub def shapeTexPoly(): Int32 = 4
    /// マスク参照つきの絵つき多角形の形（WebGpuShader.texPolyMaskedWgsl）。
    pub def shapeTexPolyMasked(): Int32 = 5

    /// 場面を貼る blend の番号（α を掛けた後の値として重ねる。RenderFrame.blendCode の 3 つの後）。
    pub def blendScene(): Int32 = 3

    /// 頂点の buffer の 0 番に積む物（setVertices に渡す番号・geom の 18 番）。Instances = instance の buffer（スプライト・mask の 1 体）・
    /// Poly = 多角形と mask の三角形の頂点・StencilQuad = stencil を 0 に戻す design の全面の 6 頂点・Tile と Static = 表の buffer。
    // WhyNot: 行の種類（ListRowKind）の番号で兼ねない — StencilQuad は行の種類ではなく、mask の行の頂点（Poly）とも別の buffer。
    pub def vertexSourceInstances(): Int32 = 1
    pub def vertexSourcePoly(): Int32 = 2
    pub def vertexSourceTile(): Int32 = 3
    pub def vertexSourceStatic(): Int32 = 4
    pub def vertexSourceStencilQuad(): Int32 = 7

    /// pipeline の stencil の使い方（setPipeline に渡す番号）。None = pass が stencil を持たない・Keep = 持つが比べず書かない・
    /// Write = 色を変えず stencil へ比べる値を書く（mask の多角形）・Equal = stencil が比べる値の画素だけ描く（mask の内側のスプライト）。
    pub def stencilNone(): Int32 = 0
    pub def stencilKeep(): Int32 = 1
    pub def stencilWrite(): Int32 = 2
    pub def stencilEqual(): Int32 = 3

    /// 面の行の面を塗る口（renderFrame の drawSurface の欄）: (pass, rows, 行, reads, stencil の使い方, 行の values の先頭の buffer の中の bytes)。
    pub type alias SurfaceDrawer = (RenderPass, Array[Int32, Global], Int32, Array[Int32, Global], Int32, Int32) -> Unit \ IO

    /// 場面の行の場面を貼る口（renderFrame の drawScene の欄）: (pass, 場面の番号, stencil の使い方)。
    pub type alias SceneDrawer = (RenderPass, Int32, Int32) -> Unit \ IO

    /// 1 回の renderCommands を pass 1 つへ流す。
    /// cfg の欄:
    ///   sprites・tileMaps・polygons・staticRanges・multiMeshes・registry = 描き物と絵の表（GL の FrameArgs と同じ物）・designW/H = 射影の寸
    ///   sceneZs = 3D の場面の z（i 番目 = 番号 i の場面。GL の Scene3dRenderer.Prepared#zIndexes と同じ並び）
    ///   pass = 描き先と、その始末・viewport（描き先と同じ絵を読む行は描かずに知らせる）
    ///   layers = 層の値の表（upload を呼ぶ時に、増えた行も GPU へ送る）
    ///   instancesFor(n)・verticesFor(n) = n 体・n 頂点ぶん書ける入れ物（呼ぶ側の LITTLE_ENDIAN の ByteBuffer の float の見方）
    ///   upload(体数, 頂点数, values, values の数) = 入れ物の頭と values を GPU へ送る。返すのは送った位置（instance の番号, 頂点の番号, values の bytes）
    ///   openPass(pass) = pass の色の始末と depthStencil で render pass を開く（stencil は 0 で clear。instance の buffer を頂点の buffer の 0 番に付けておく）
    ///   setPipeline(形, blend の番号, stencil の使い方)・setTexture(絵の番号, 双線形か) = 行の鍵を pass に積む（0 の絵は呼ばない）。
    ///     双線形 = 絵を双線形・端の外は端の色で読む group（絵つきの多角形）・偽 = 絵が持つ sampler の group
    ///   setVertices(積む物, buffer の番号) = 頂点の buffer の 0 番を、積む物（vertexSource*）の buffer にする（Instances = instance・Poly = 頂点・Tile と Static = 表の buffer・
    ///     StencilQuad = stencil を 0 に戻す design の全面の 6 頂点）。
    ///     返すのはその buffer に入っている要素の数（タイルは枚数・static は頂点の数）。表に無い番号なら 0（その行は描かずに数える）
    ///   setValues(bytes) = 頂点の buffer の 1 番を、values の buffer の bytes の位置にする
    ///   drawSurface(pass, rows, 行, reads, stencil の使い方, 値の bytes) = 面の行の面を塗る（pipeline と group 0・1 を付けて draw 1 本。
    ///     描いた後は group 0 を射影・group 1 を空の絵に戻す）。値の bytes = 行の values の先頭の、values の buffer の中の位置
    ///   drawScene(pass, 場面の番号, stencil の使い方) = 先に描いておいた場面の texture を、場面の矩形の scissor で貼る（pipeline・group 1・scissor を積む。
    ///     group 0 と viewport は替えない）。描く物の無い場面は何もしない
    ///   skip(名前) = 描かない種類を知らせる（名前ごとに 1 回にまとめるのは呼ぶ側）
    pub def renderFrame(cfg: {
        sprites = List[RenderType.Drawable],
        tileMaps = List[RenderType.TileMapRenderCmd],
        polygons = List[RenderType.PolygonCmd],
        staticRanges = List[RenderStatic.Range],
        surfaces = List[DrawCmd.SurfaceRenderCmd],
        multiMeshes = List[DrawCmd.MultiMesh2dRenderCmd],
        sceneZs = Vector[Int32],
        registry = RenderAsset.TextureRegistry,
        designW = Float64,
        designH = Float64,
        pass = PassSpec,
        texWarnLog = Ref[Set[String], Global],
        drawCounts = RenderDrawCounts.Holder,
        layers = LayerTable.LayerTable,
        instancesFor = Int32 -> FloatBuffer \ IO,
        verticesFor = Int32 -> FloatBuffer \ IO,
        upload = (Int32, Int32, Array[Float32, Global], Int32) -> UploadBases \ IO,
        openPass = PassSpec -> RenderPass \ IO,
        setPipeline = (RenderPass, Int32, Int32, Int32) -> Unit \ IO,
        setTexture = (RenderPass, Int32, Bool) -> Unit \ IO,
        setVertices = (RenderPass, Int32, Int32) -> Int32 \ IO,
        setValues = (RenderPass, Int32) -> Unit \ IO,
        drawSurface = SurfaceDrawer,
        drawScene = SceneDrawer,
        skip = String -> Unit \ IO
    }): Unit \ IO =
        let spec = cfg#pass;
        let (fbW, fbH) = (spec#width, spec#height);
        if (fbW <= 0 or fbH <= 0) ()
        else {
            let vp = glViewportOf(spec);
            let (_, _, vpW, vpH) = vp;
            let scaleX = Int32.toFloat64(vpW) / cfg#designW;
            let scaleY = Int32.toFloat64(vpH) / cfg#designH;
            let letterboxed = hasLetterbox(spec);
            let (spriteCount, maskVerts) = spriteCaps(cfg#sprites);
            let instances = cfg#instancesFor(spriteCount + MultiMeshRows.multiMeshCaps(cfg#multiMeshes) + 1);
            let st = newRunState(cfg#drawCounts);
            let list = newRenderListWith(instances, cfg#verticesFor(Int32.max(3, polyVertCap(cfg#polygons) + maskVerts + surfaceMaskCap(cfg#surfaces))),
                                         cfg#layers);
            setDesignSize(list, cfg#designW, cfg#designH);
            // WhyNot: 並べた 1 個ごとに cfg の欄を読まない — 開いた record の欄は読むたびに欄の列を辿り、2 万個の画面ではそれだけで 1 コマに出る。
            let registry = cfg#registry;
            let warnLog = cfg#texWarnLog;
            let skip = cfg#skip;
            // WhyNot: 描き先の表の名前を渡さない — targetUpsideDown が偽なので upsideDownTargetsOf は表を引かない。
            let upsideDown = upsideDownTargetsOf(targetUpsideDown(), () -> Set.empty());
            emitMerged(st, list, scaleX, scaleY, registry, upsideDown, warnLog,
                       mergedByZ({ tiles = cfg#tileMaps, sprites = cfg#sprites, multiMeshes = cfg#multiMeshes, polygons = cfg#polygons,
                                   statics = cfg#staticRanges, surfaces = cfg#surfaces, sceneZs = cfg#sceneZs }));
            closeRuns(st, list);
            let used = nextInstanceOf(list);
            if (letterboxed) writeInstAt(instances, used, 0.0, 0.0, cfg#designW, cfg#designH,
                                         clearBox(screenClearColorOf(spec) |> Option.getWithDefault({ r = 0.0, g = 0.0, b = 0.0 })), false, false) else ();
            let sent = if (letterboxed) used + 1 else used;
            let bases = cfg#upload(sent, nextVertexOf(list), valuesOf(list), valueCountOf(list));
            // WhyNot: いつも stencil つきの pass にしない — mask を使わない画面まで stencil の attachment のメモリと clear・書き出しを払う。
            let stencil = usesStencil(st);
            let pass = cfg#openPass(if (stencil) { depthStencil = DepthStencil.DepthAndStencil | spec } else spec);
            let (vpX, vpY, _, _) = vp;
            pass.setViewport(Int32.toFloat64(vpX), Int32.toFloat64(viewportTop(fbH, vpY, vpH)),
                             Int32.toFloat64(vpW), Int32.toFloat64(vpH), 0.0, 1.0);
            let setPipeline = cfg#setPipeline;
            let geom = geometryOf(fbW, fbH, vp, bases, targetTextureOf(spec),
                                  if (stencil) stencilKeep() else stencilNone());
            if (letterboxed) {
                bindPipeline(pass, geom, setPipeline, shapeSprite(), 0);
                putScissor(geom, 0, 0, fbW, fbH);
                applyScissor(pass, geom);
                let (InstanceIndex.InstanceIndex(base), _, _) = bases;
                pass.draw(6, 1, 0, base + used)
            } else ();
            drawRowsFrom(pass, DrawTally.DrawTally(st), rowsOf(list), ReadTable.ReadTable(readsOf(list)), PassState.PassState(geom), setPipeline, cfg#setTexture, cfg#setVertices, cfg#setValues, cfg#drawSurface, cfg#drawScene, skip, warnLog,
                         0, rowCountOf(list));
            pass.end();
            addCountsTo(cfg#drawCounts, st)
        }

    // ── 行を流す間ずっと同じ値の入れ物（Int32 の配列 1 本）──
    // 0=描き先の幅 1=描き先の高さ 2-5=viewport (x, y, 幅, 高さ・GL の左下原点) 6=行の instance を送った位置 7=描き先と同じ絵の番号
    // 8=今積んである pipeline（(形 × 4 + blend) × 4 + stencil の使い方） 9=今積んである絵（0 = 空の絵・-1 − 番号 = 双線形で読む group。pipeline と絵のどちらも -1 = まだ積んでいないか、面の draw が替えた） 10-13=今の行の scissor (x, y, 幅, 高さ)
    // 14-17=今積んである scissor (x, y, 幅, 高さ・幅 -1 = まだ積んでいない) 18=頂点の buffer の 0 番に積んだ物（vertexSource*） 19=その buffer の番号
    // 20=頂点の buffer の 1 番の values の bytes（-1 = まだ積んでいない） 21=行の頂点を送った位置 22=values を送った位置（bytes）
    // 23=頂点の buffer の 0 番に入っている要素の数 24=mask でない行の stencil の使い方（stencilNone か stencilKeep）
    // 25=pass を開いた後に stencil へ書いたか（1 = 書いた） 26=pass に積んである stencil の比べる値
    // WhyNot: record や組で持ち回らない — 行が描く物の数だけある画面で、行ごとに record の欄を辿る代金と組の割り当てが 1 コマに出る（RenderFrame の st と同じ形）。
    /// sent = 送った位置（instance の番号, 頂点の番号, values の bytes）・readsForbidden = 描き先と同じ絵の番号・stencil = mask でない行の stencil の使い方。
    def geometryOf(fbW: Int32, fbH: Int32, vp: (Int32, Int32, Int32, Int32), sent: UploadBases, readsForbidden: Int32,
                   stencil: Int32): Array[Int32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (vpX, vpY, vpW, vpH) = vp;
        let (InstanceIndex.InstanceIndex(base), VertexIndex.VertexIndex(vertexBase), UniformOffset.UniformOffset(valuesBase)) = sent;
        Array#{fbW, fbH, vpX, vpY, vpW, vpH, base, readsForbidden, -1, 0, 0, 0, 0, 0, 0, 0, -1, 0, vertexSourceInstances(), 0, -1,
               vertexBase, valuesBase, Int32.maxValue(), stencil, 0, 0} @ Global
    }

    // 行のループの引数で、同じ Array[Int32, Global] が並ぶ物を型で分ける（入口で包み、drawRow の頭で 1 回剥がす）。
    // WhyNot: 葉（RenderFrame の数え・SurfaceDrawer）まで包んだまま渡さない — 別のモジュールの pub の型を替えることになる。
    /// front-end の run の状態（draw call を数える先）。
    enum DrawTally { case DrawTally(Array[Int32, Global]) }
    /// 面の行が読む絵の組（RenderList の reads）。
    enum ReadTable { case ReadTable(Array[Int32, Global]) }
    /// 行を流す間ずっと同じ値と、積んだ物の控え（geometryOf の並び）。
    enum PassState { case PassState(Array[Int32, Global]) }

    // WhyNot: 積む関数を record 1 つで渡さない — 行が描く物の数だけある画面で、行ごとに record の欄を辿る代金が 1 コマに出る。
    def drawRowsFrom(pass: RenderPass, tally: DrawTally, rows: Array[Int32, Global], readTable: ReadTable, state: PassState,
                     setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                     setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO,
                     drawSurface: SurfaceDrawer, drawScene: SceneDrawer,
                     skip: String -> Unit \ IO, warnLog: Ref[Set[String], Global], row: Int32, n: Int32): Unit \ IO =
        if (row >= n) ()
        else {
            drawRow(pass, tally, rows, readTable, state, setPipeline, setTexture, setVertices, setValues, drawSurface, drawScene, skip, warnLog, row);
            drawRowsFrom(pass, tally, rows, readTable, state, setPipeline, setTexture, setVertices, setValues, drawSurface, drawScene, skip, warnLog, row + 1, n)
        }

    /// 行 1 つを draw 1 本にし、draw call を GL と同じ物差しで数える（幅か高さが 0 の scissor は draw を出さずに数える）。
    /// 順: stencil を戻す（飛ばす行でも）→ 描き先と同じ絵を読む行は飛ばす → scissor（clip の欄を持たない種類は描き先の全面）→ 種類ごとの枝。
    // WhyNot: 末尾を呼び出しで終えない — 行が描く物の数だけある画面で drawRowsFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def drawRow(pass: RenderPass, tally: DrawTally, rows: Array[Int32, Global], readTable: ReadTable, state: PassState,
                setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO,
                drawSurface: SurfaceDrawer, drawScene: SceneDrawer,
                skip: String -> Unit \ IO, warnLog: Ref[Set[String], Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let DrawTally.DrawTally(st) = tally;
        let ReadTable.ReadTable(reads) = readTable;
        let PassState.PassState(geom) = state;
        let kind = kindAt(rows, row);
        // 描かずに飛ばす行でも戻す — 戻さずに飛ばすと、次の値の mask が前に書いた同じ値と重なる。
        if (stencilRefOf(rows, row) == 1 and Array.get(25, geom) == 1) resetStencil(pass, geom, setPipeline, setVertices, setValues) else ();
        if (readsTargetTexture(rows, row, kind, Array.get(7, geom))) skip("描き先と同じ絵を読む行")
        else {
            if (hasClipColumns(kind)) scissorInto(geom, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row))
            else putScissor(geom, 0, 0, Array.get(0, geom), Array.get(1, geom));
            let visible = Array.get(12, geom) > 0 and Array.get(13, geom) > 0;
            match kind {
                case ListRowKind.Sprite  => drawSpriteRow(pass, st, rows, geom, setPipeline, setTexture, setVertices, row, visible)
                case ListRowKind.Poly    => drawPolyRow(pass, st, rows, geom, setPipeline, setVertices, setValues, row, visible)
                case ListRowKind.Tile    => drawTileRow(pass, st, rows, geom, setPipeline, setTexture, setVertices, setValues, warnLog, row, visible)
                case ListRowKind.StaticRange  => drawStaticRow(pass, st, rows, geom, setPipeline, setVertices, setValues, row, visible)
                case ListRowKind.Mask    => drawMaskRow(pass, st, rows, geom, setPipeline, setTexture, setVertices, setValues, row, visible)
                case ListRowKind.Scene3d => drawSceneRow(pass, st, rows, geom, drawScene, row)
                case ListRowKind.Surface => drawSurfaceRow(pass, st, rows, reads, geom, setPipeline, setVertices, setValues, drawSurface, skip, row)
                case ListRowKind.TexPoly => drawTexPolyRow(pass, st, rows, geom, setPipeline, setTexture, setVertices, setValues, row, visible)
            }
        };
        ()
    }

    /// 行 row が描き先と同じ絵（forbidden・0 でない）を欄 3 で読むか（絵の欄を持つ種類だけ。面の行の reads は drawSurfaceRow が見る）。
    def readsTargetTexture(rows: Array[Int32, Global], row: Int32, kind: ListRowKind, forbidden: Int32): Bool \ IO =
        hasTextureColumn(kind) and { let texId = textureAt(rows, row); texId != 0 and texId == forbidden }

    /// スプライトの行: instance の run を draw 1 本（6 頂点 × 体数・firstInstance で行の頭を引く）。
    def drawSpriteRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                      setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                      setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, row: Int32, visible: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let texId = textureAt(rows, row);
        let blendC = blendAt(rows, row);
        if (visible) {
            bindPipeline(pass, geom, setPipeline, shapeSprite(), blendC);
            discard bindVertices(pass, geom, setVertices, vertexSourceInstances(), 0);
            bindTexture(pass, geom, setTexture, texId);
            applyScissor(pass, geom);
            pass.draw(6, countAt(rows, row), 0, firstInstanceAt(rows, row, Array.get(6, geom)))
        } else ();
        countSpriteDraw(st, texId, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row),
                        blendC, false, 1)
    }

    /// mask つきスプライトの行: mask の三角形を stencil へ比べる値で書き（色は変えない）、stencil がその値の画素だけ 1 体を描く（draw 2 本）。
    /// 値が 1 の行の前で stencil を 0 に戻すのは drawRow（pass を開いた後に stencil へ書いた時だけ。開いた時は 0 で clear 済み）。
    /// 値が 0（mask が 3 頂点未満）なら stencil を使わずに 1 体を描く。
    def drawMaskRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                    setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                    setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO,
                    row: Int32, visible: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let texId = textureAt(rows, row);
        let blendC = blendAt(rows, row);
        let ref = maskStencilRefAt(rows, row);
        if (visible and ref > 0) {
            bindStencilRef(pass, geom, ref);
            bindStencilPipeline(pass, geom, setPipeline, shapePoly(), 0, stencilWrite());
            discard bindVertices(pass, geom, setVertices, vertexSourcePoly(), 0);
            bindValues(pass, geom, setValues, 0);
            applyScissor(pass, geom);
            pass.draw(maskVertexCountAt(rows, row), 1, Array.get(21, geom) + maskFirstVertexAt(rows, row), 0);
            Array.put(1, 25, geom)
        } else ();
        if (visible) {
            bindStencilPipeline(pass, geom, setPipeline, shapeSprite(), blendC, if (ref > 0) stencilEqual() else Array.get(24, geom));
            discard bindVertices(pass, geom, setVertices, vertexSourceInstances(), 0);
            bindTexture(pass, geom, setTexture, texId);
            applyScissor(pass, geom);
            pass.draw(6, 1, 0, Array.get(6, geom) + maskInstanceAt(rows, row))
        } else ();
        countSpriteDraw(st, texId, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row),
                        blendC, true, if (ref > 0) 2 else 1)
    }

    /// 面の行: 値が 0 でなければ mask の三角形を stencil へ比べる値で書き（色は変えない）、stencil がその値の画素だけ面を塗る（draw 2 本）。
    /// 値が 1 の行の前で stencil を 0 に戻すのは drawRow。読む絵に描き先と同じ絵があれば描かずに知らせる（WebGPU は描き先を読む draw で pass ごと誤りにする）。
    /// 面の pipeline と group 0・1 を積むのは drawSurface（group 0 は戻す）。group 1 の控えはここが持つので、描いた後は pipeline と絵の控えを捨て、
    /// 次の行が自分の絵（読まない行は空の絵）を積み直す。
    def drawSurfaceRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], reads: Array[Int32, Global], geom: Array[Int32, Global],
                       setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO,
                       setValues: (RenderPass, Int32) -> Unit \ IO,
                       drawSurface: SurfaceDrawer,
                       skip: String -> Unit \ IO, row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let ref = surfaceStencilAt(rows, row);
        if (hasTextureIn(reads, surfaceFirstReadAt(rows, row), surfaceReadCountAt(rows, row), Array.get(7, geom))) skip("描き先と同じ絵を読む行")
        else {
            if (ref > 0) {
                bindStencilRef(pass, geom, ref);
                bindStencilPipeline(pass, geom, setPipeline, shapePoly(), 0, stencilWrite());
                discard bindVertices(pass, geom, setVertices, vertexSourcePoly(), 0);
                bindValues(pass, geom, setValues, 0);
                applyScissor(pass, geom);
                pass.draw(surfaceMaskCountAt(rows, row), 1, Array.get(21, geom) + surfaceMaskFirstAt(rows, row), 0);
                Array.put(1, 25, geom)
            } else ();
            applyScissor(pass, geom);
            drawSurface(pass, rows, row, reads, if (ref > 0) stencilEqual() else Array.get(24, geom), Array.get(22, geom) + 4 * valuesAt(rows, row));
            forgetBindings(geom)
        };
        countSingleDraw(st, drawCountCodeOf(ListRowKind.Surface), if (ref > 0) 2 else 1)
    }

    /// reads の [first, first + count) の絵に texId（0 でない）があるか。
    def hasTextureIn(reads: Array[Int32, Global], first: Int32, count: Int32, texId: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (count <= 0 or texId == 0) false
        else if (Array.get(first * readFields(), reads) == texId) true
        else hasTextureIn(reads, first + 1, count - 1, texId)
    }

    /// 3D の場面を貼る行: 2D の pass の前に描いておいた場面の texture を貼る（2D の draw call には数えない）。数えは GL と同じく、次の 2D の draw call を kind で切る。
    /// 貼る口が pipeline・group 1・scissor を替えるので、その 3 つの控えを捨てて次の行に積み直させる。
    // WhyNot: 2D の pass の途中で閉じて場面の pass を開かない — 2D の pass を閉じて開き直すと、viewport・積んだ pipeline と buffer の控え・黒帯の箱と
    //   stencil を張り直す道が要り、標本つきの描き先は閉じるたびに resolve する（plans/engine-webgpu.md の 5.4・12.25 で 2 つの形を比べた）。
    def drawSceneRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global], drawScene: SceneDrawer,
                     row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        drawScene(pass, sceneIndexAt(rows, row), Array.get(24, geom));
        forgetBindings(geom);
        Array.put(-1, 16, geom);
        countSceneRow(st)
    }

    /// 積んだ pipeline と group 1 の控えを捨てる（行の外の口がその 2 つを替えた後。次の行が自分の物を積み直す）。
    def forgetBindings(geom: Array[Int32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(-1, 8, geom);
        Array.put(-1, 9, geom)
    }

    /// stencil を全部 0 に戻す: design の全面の 6 頂点を、stencil へ値 0 を書く pipeline で描く。scissor は描き先の全面にし、行の scissor は次の applyScissor が戻す。
    // WhyNot: pass を閉じて stencil を clear して開き直さない — 開き直すと viewport・積んだ pipeline と buffer の控え・黒帯の箱を全部張り直す道が要り、
    //   標本つきの描き先は閉じるたびに resolve する。
    def resetStencil(pass: RenderPass, geom: Array[Int32, Global], setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO,
                     setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let rowScissor = (Array.get(10, geom), Array.get(11, geom), Array.get(12, geom), Array.get(13, geom));
        putScissor(geom, 0, 0, Array.get(0, geom), Array.get(1, geom));
        applyScissor(pass, geom);
        bindStencilRef(pass, geom, 0);
        bindStencilPipeline(pass, geom, setPipeline, shapePoly(), 0, stencilWrite());
        let count = bindVertices(pass, geom, setVertices, vertexSourceStencilQuad(), 0);
        bindValues(pass, geom, setValues, 0);
        pass.draw(count, 1, 0, 0);
        Array.put(0, 25, geom);
        let (x, y, w, h) = rowScissor;
        putScissor(geom, x, y, w, h)
    }

    /// 多角形の行: 送った頂点の run を draw 1 本（view は values の頭の identity の view）。
    def drawPolyRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                    setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO,
                    setValues: (RenderPass, Int32) -> Unit \ IO, row: Int32, visible: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let blendC = blendAt(rows, row);
        if (visible) {
            bindPipeline(pass, geom, setPipeline, shapePoly(), blendC);
            discard bindVertices(pass, geom, setVertices, vertexSourcePoly(), 0);
            bindValues(pass, geom, setValues, valuesAt(rows, row));
            applyScissor(pass, geom);
            pass.draw(countAt(rows, row), 1, Array.get(21, geom) + firstAt(rows, row), 0)
        } else ();
        countPolyDraw(st, clipFlagAt(rows, row), clipX0At(rows, row), clipY0At(rows, row), clipX1At(rows, row), clipY1At(rows, row), blendC)
    }

    /// 絵つきの多角形の行: 送った頂点の 1 頂点 2 枠の範囲を draw 1 本（view は values の頭の identity の view）。
    /// 頂点の番号は 2 枠を 1 つと数える（行の先頭も、送った位置も texVertexSlots() の倍数）。
    /// 描き先は上下逆に格納しない（targetUpsideDown）ので、Pass の絵を貼る時も v を返さない（RenderFrame.emitTexPoly が返すのは上下逆の描き先だけ）。
    def drawTexPolyRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                       setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                       setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO,
                       row: Int32, visible: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let count = countAt(rows, row);
        let maskTexId = bufferAt(rows, row);
        if (visible and count >= 3) {
            let shape = if (maskTexId != 0) shapeTexPolyMasked() else shapeTexPoly();
            bindPipeline(pass, geom, setPipeline, shape, blendAt(rows, row));
            discard bindVertices(pass, geom, setVertices, vertexSourcePoly(), 0);
            bindLinearTexture(pass, geom, setTexture, textureAt(rows, row));
            if (maskTexId != 0) { setTexture(pass, -maskTexId, true) } else ();
            bindValues(pass, geom, setValues, valuesAt(rows, row));
            applyScissor(pass, geom);
            pass.draw(count, 1, (Array.get(21, geom) + firstAt(rows, row)) / texVertexSlots(), 0)
        } else ();
        countSingleDraw(st, drawCountCodeOf(ListRowKind.TexPoly), if (count < 3) 0 else 1)
    }

    /// タイルの層の行: 表の instance の buffer を draw 1 本（6 頂点 × タイルの数）。blend はいつも Normal。
    /// タイルの数が buffer に入っている枚数より多ければ、入っている枚数で描く（buffer の外を読む draw は pass ごと誤りになり、コマ全体が消える）。
    def drawTileRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                    setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setTexture: (RenderPass, Int32, Bool) -> Unit \ IO,
                     setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO, setValues: (RenderPass, Int32) -> Unit \ IO,
                    warnLog: Ref[Set[String], Global], row: Int32, visible: Bool): Unit \ IO =
        let held = if (visible) bindVertices(pass, geom, setVertices, vertexSourceTile(), bufferAt(rows, row)) else 0;
        let count = Int32.min(countAt(rows, row), held);
        if (held > 0 and held < countAt(rows, row)) warnTilesOverBuffer(warnLog) else ();
        if (count > 0) {
            bindPipeline(pass, geom, setPipeline, shapeTile(), 0);
            bindTexture(pass, geom, setTexture, textureAt(rows, row));
            bindValues(pass, geom, setValues, valuesAt(rows, row));
            applyScissor(pass, geom);
            pass.draw(6, count, 0, 0)
        } else ();
        countSingleDraw(st, drawCountCodeOf(ListRowKind.Tile), 1)

    /// static layer の範囲の行: 表の頂点の buffer の範囲を draw 1 本（3 頂点未満は描かず数えない）。範囲が buffer の外へ出る分は描かない。
    def drawStaticRow(pass: RenderPass, st: Array[Int32, Global], rows: Array[Int32, Global], geom: Array[Int32, Global],
                      setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO, setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO,
                      setValues: (RenderPass, Int32) -> Unit \ IO, row: Int32, visible: Bool): Unit \ IO =
        let count = countAt(rows, row);
        let first = firstAt(rows, row);
        let held = if (visible and count >= 3) bindVertices(pass, geom, setVertices, vertexSourceStatic(), bufferAt(rows, row)) else 0;
        let drawn = Int32.min(count, held - first);
        if (drawn >= 3) {
            bindPipeline(pass, geom, setPipeline, shapePoly(), blendAt(rows, row));
            bindValues(pass, geom, setValues, valuesAt(rows, row));
            applyScissor(pass, geom);
            pass.draw(drawn, 1, first, 0)
        } else ();
        countSingleDraw(st, drawCountCodeOf(ListRowKind.StaticRange), if (count < 3) 0 else 1)

    /// タイルの数が buffer に入っている枚数より多かった事を、初めの 1 回だけ知らせる（毎コマ通る所なので、控えは texWarnLog に置く）。
    def warnTilesOverBuffer(warnLog: Ref[Set[String], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = "webgpu: tiles over buffer";
        if (Set.memberOf(key, Ref.get(warnLog))) ()
        else {
            Ref.put(Set.insert(key, Ref.get(warnLog)), warnLog);
            Log.fellBack("webgpu", "タイルの層", "buffer に入っている枚数", "TileMapRenderCmd の tileCount が buffer に入っている枚数より多い")
        }
    }

    /// 形と blend の番号の pipeline を、mask でない行の stencil の使い方で積む（前と同じなら積まない）。
    def bindPipeline(pass: RenderPass, geom: Array[Int32, Global], setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO,
                     shape: Int32, blendC: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        bindStencilPipeline(pass, geom, setPipeline, shape, blendC, Array.get(24, geom))
    }

    /// 形と blend の番号と stencil の使い方の pipeline を積む（前と同じなら積まない）。
    def bindStencilPipeline(pass: RenderPass, geom: Array[Int32, Global], setPipeline: (RenderPass, Int32, Int32, Int32) -> Unit \ IO,
                         shape: Int32, blendC: Int32, stencil: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = (shape * 4 + blendC) * 4 + stencil;
        if (Array.get(8, geom) == key) ()
        else {
            setPipeline(pass, shape, blendC, stencil);
            Array.put(key, 8, geom)
        }
    }

    /// pass の stencil の比べる値を ref にする（前と同じなら積まない）。
    def bindStencilRef(pass: RenderPass, geom: Array[Int32, Global], ref: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(26, geom) == ref) ()
        else {
            pass.setStencilReference(ref);
            Array.put(ref, 26, geom)
        }
    }

    /// 絵の番号 texId を group 1 に積む（前と同じ絵は積まない）。0 の絵（読まない行）は、group 1 が絵の group の時は積まず、
    /// 面の draw が group 1 を替えた後（控えが -1）だけ空の絵を積む。
    def bindTexture(pass: RenderPass, geom: Array[Int32, Global], setTexture: (RenderPass, Int32, Bool) -> Unit \ IO, texId: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(9, geom) == texId or (texId == 0 and Array.get(9, geom) != -1)) ()
        else {
            setTexture(pass, texId, false);
            Array.put(texId, 9, geom)
        }
    }

    /// 絵の番号 texId（0 でない）を、双線形・端の外は端の色で読む group として group 1 に積む（前と同じ物は積まない）。
    /// 控えは -1 − texId（絵が持つ sampler の group の控え texId と、まだ積んでいない -1 と、空の絵の 0 のどれとも重ならない）。
    def bindLinearTexture(pass: RenderPass, geom: Array[Int32, Global], setTexture: (RenderPass, Int32, Bool) -> Unit \ IO, texId: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = -1 - texId;
        if (Array.get(9, geom) == key) ()
        else {
            setTexture(pass, texId, true);
            Array.put(key, 9, geom)
        }
    }

    /// 頂点の buffer の 0 番を、積む物 source（vertexSource*）の buffer（番号 buffer）にする（前と同じなら積まない）。返すのは入っている要素の数（表に無い番号なら 0）。
    def bindVertices(pass: RenderPass, geom: Array[Int32, Global], setVertices: (RenderPass, Int32, Int32) -> Int32 \ IO,
                     source: Int32, buffer: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(18, geom) == source and Array.get(19, geom) == buffer) Array.get(23, geom)
        else {
            let held = setVertices(pass, source, buffer);
            if (held > 0) {
                Array.put(source, 18, geom);
                Array.put(buffer, 19, geom);
                Array.put(held, 23, geom)
            } else ();
            held
        }
    }

    /// 頂点の buffer の 1 番を、行の values の先頭（float の番号）の位置にする（前と同じなら積まない）。
    def bindValues(pass: RenderPass, geom: Array[Int32, Global], setValues: (RenderPass, Int32) -> Unit \ IO, at: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bytes = Array.get(22, geom) + 4 * at;
        if (Array.get(20, geom) == bytes) ()
        else {
            setValues(pass, bytes);
            Array.put(bytes, 20, geom)
        }
    }

    /// 行 row の draw の firstInstance。base = 行の instance を送った位置の instance の番号。
    def firstInstanceAt(rows: Array[Int32, Global], row: Int32, base: Int32): Int32 \ IO = base + firstAt(rows, row)

    /// 行の clip 矩形（viewport の左上が原点の px）を、描き先の左上が原点の scissor (x, y, 幅, 高さ) にして geom の 10〜13 へ置く。
    /// viewport と交わし、描き先の外へ出た分を切る（WebGPU は描き先の外へ出た scissor で pass ごと誤りになる）。clip が無ければ描き先の全面。
    def scissorInto(geom: Array[Int32, Global], clipFlag: Int32, x0: Int32, y0: Int32, x1: Int32, y1: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let fbW = Array.get(0, geom);
        let fbH = Array.get(1, geom);
        if (clipFlag == 0) putScissor(geom, 0, 0, fbW, fbH)
        else {
            let vpX = Array.get(2, geom);
            let vpY = Array.get(3, geom);
            let vpW = Array.get(4, geom);
            let vpH = Array.get(5, geom);
            let cx0 = Int32.max(0, x0);
            let cx1 = Int32.min(vpW, x1);
            let cy0 = Int32.max(0, y0);
            let cy1 = Int32.min(vpH, y1);
            let left = vpX + cx0;
            let top = viewportTop(fbH, vpY, vpH) + cy0;
            let x = within(fbW, left);
            let y = within(fbH, top);
            let right = within(fbW, left + Int32.max(0, cx1 - cx0));
            let bottom = within(fbH, top + Int32.max(0, cy1 - cy0));
            putScissor(geom, x, y, Int32.max(0, right - x), Int32.max(0, bottom - y))
        }
    }

    /// geom の 10〜13 の scissor を pass に積む（前に積んだ物と同じなら積まない）。
    def applyScissor(pass: RenderPass, geom: Array[Int32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (isSameScissor(geom)) ()
        else {
            pass.setScissorRect(Array.get(10, geom), Array.get(11, geom), Array.get(12, geom), Array.get(13, geom));
            noteScissor(geom)
        }
    }

    /// geom の 10〜13 の scissor が、前に積んだ物（14〜17）と同じか。
    def isSameScissor(geom: Array[Int32, Global]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(10, geom) == Array.get(14, geom) and Array.get(11, geom) == Array.get(15, geom)
            and Array.get(12, geom) == Array.get(16, geom) and Array.get(13, geom) == Array.get(17, geom)
    }

    /// geom の 10〜13 の scissor を、積んだ物として 14〜17 へ写す。
    def noteScissor(geom: Array[Int32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(Array.get(10, geom), 14, geom);
        Array.put(Array.get(11, geom), 15, geom);
        Array.put(Array.get(12, geom), 16, geom);
        Array.put(Array.get(13, geom), 17, geom)
    }

    def putScissor(geom: Array[Int32, Global], x: Int32, y: Int32, w: Int32, h: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(x, 10, geom);
        Array.put(y, 11, geom);
        Array.put(w, 12, geom);
        Array.put(h, 13, geom)
    }

    /// v を [0, limit] に収める。
    def within(limit: Int32, v: Int32): Int32 = Int32.max(0, Int32.min(limit, v))

    /// viewport の上の端（描き先の左上が原点）。calcViewport の vpY は GL の左下が原点。
    def viewportTop(fbH: Int32, vpY: Int32, vpH: Int32): Int32 = fbH - vpY - vpH

    /// 黒帯のある画面で design の矩形を塗る箱（Normal・alpha 1 なので結果は色そのもの）。置くのは (0, 0)・大きさは design。
    def clearBox(color: Color): RenderType.Drawable =
        DrawCmd.make({
            texture = "", position = { x = 0.0, y = 0.0 }, scale = { x = 1.0, y = 1.0 },
            rotation = 0.0, color = color, alpha = 1.0, centered = false,
            uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
            zIndex = 0, style = None, clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0 })
}
