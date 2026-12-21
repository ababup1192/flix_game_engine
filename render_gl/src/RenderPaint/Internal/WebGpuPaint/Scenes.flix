// RenderPaint.Internal.WebGpuPaint.Scenes — 塗りのコア（WebGpuPaint）の 3D の場面の分。2D の pass を開く前に場面を Render3d.WebGpuRenderer に描かせ、
// 2D の並びの z の位置でその texture を貼る。3D の描き手へ貸す encoder・submit・知らせ（Host）もここで組む。
// WhyNot: WebGpuPaint の兄弟の mod にしない — Host は WebGpuPaint の encoder と submit と数えを借りるので、子の mod でなければそれらを pub にすることになる。
pub mod RenderPaint.Internal.WebGpuPaint.Scenes {
    import fge.webgpu.RenderPass
    use RenderFrame.Internal.RenderList
    use RenderFrame.Internal.RenderList.{PassSpec}
    use RenderFrame.Internal.WebGpuRows
    use RenderPaint.Internal.WebGpuPaint.{Paint, PaintData, encoderOf, flushPending, frameStateOf, skipMany, texturesOf}
    use RenderPaint.Internal.WebGpuPipelines

    import fge.webgpu.Texture

    /// ほかの描き物が無い全面の深度を最終の texture に書けた時だけ真。
    pub def directDepth(paint: Paint, key: Int32, pass: PassSpec, format: RenderTarget.Format, texture: Texture, frame: RenderPaint.Frame): Bool \ IO =
        match frame#scenes {
            case cmd :: Nil if pass#samples == 1 and pass#viewport == (0, 0, pass#width, pass#height) and
                Option.isEmpty(cmd#clip) and Option.isEmpty(frame#letterbox) and List.isEmpty(frame#sprites) and
                List.isEmpty(frame#tileMaps) and List.isEmpty(frame#polygons) and List.isEmpty(frame#staticLayers) and
                List.isEmpty(frame#surfaces) and List.isEmpty(frame#multiMeshes) =>
                let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
                (scenes3d#directDepth)(hostOf(paint), { key = key, format = format,
                    samples = 1, viewport = viewportOf(paint, pass), height = pass#height }, cmd, texture)
            case _ => false
        }

    /// 1 回の renderCommands の場面 scenes を、2D の pass を開く前にそれぞれの texture へ描き、貼る物を返す。
    /// stencilKey = mask の stencil を引く描き先の番号・target = 2D の pass の形式と標本・pass = 2D の描き先の指定。
    pub def prepare(paint: Paint, stencilKey: Int32, target: (RenderTarget.Format, Int32), pass: PassSpec,
                    scenes: List[Scene3d.RenderCmd]): Render3d.WebGpuRenderer.Prepared \ IO =
        let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
        let (format, samples) = target;
        // WhyNot: 場面の無い描き物で Host を組まない — どの描き手も場面が 0 なら空の答えを返し、Host の閉包 8 つと Dest は毎 Pass の捨て物になる。
        if (List.isEmpty(scenes)) Vector.empty()
        else (scenes3d#prepare)(hostOf(paint),
                           { key = stencilKey, format = format, samples = samples, viewport = viewportOf(paint, pass), height = pass#height },
                           scenes)

    /// 先に上げる物の宣言 cmd（withPreload3d）の形と絵と材質を 3D の描き手に上げさせ（前と同じ key なら上げ直さない）、集まりの進み具合を返す。
    pub def preload(paint: Paint, cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress \ IO =
        let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
        (scenes3d#preload)(hostOf(paint), cmd)

    /// preload の、集まりを作る予算の締めを budgetMs で開け直す版（世代は進めない）。
    pub def preloadWithin(paint: Paint, cmd: Scene3d.PreloadCmd, budgetMs: Int32): Scene3d.PreloadProgress \ IO =
        let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
        (scenes3d#preloadWithin)(hostOf(paint), cmd, budgetMs)

    /// 先に描いた場面 1 つ（prepare の答え）を、場面の矩形の scissor で貼り、その描き先の値を今の encoder の中で使い中と控える
    /// （描く物の無い場面は何もしない）。
    pub def paste(paint: Paint, target: (RenderTarget.Format, Int32), scene: Option[Render3d.WebGpuRenderer.Paste],
                  pass: RenderPass, stencil: Int32): Unit \ IO =
        let PaintData.PaintData({pipes = pipes, scenes3d = scenes3d | _}) = paint;
        let (format, samples) = target;
        scene |> Option.forEach(found -> {
            (scenes3d#notePasted)(found);
            let (x, y, w, h) = found#scissor;
            pass.setPipeline(WebGpuPipelines.pipelineOf(pipes, WebGpuRows.shapeScene(), WebGpuRows.blendScene(), format, samples, stencil));
            pass.setBindGroup(1, found#group);
            pass.setScissorRect(x, y, w, h);
            pass.draw(3, 1, 0, 0)
        })

    /// 場面の矩形を描き先の画素へ写すための design 領域（GL の左下が原点）と倍率（GL の RenderPaint が Scene3dRenderer.Prepared#draw に渡す物と同じ）。
    def viewportOf(paint: Paint, pass: PassSpec): Scene3dRenderer.Viewport =
        let PaintData.PaintData({designH = designH, designW = designW | _}) = paint;
        let (x, y, w, h) = RenderList.glViewportOf(pass);
        { x = x, y = y, width = w, height = h, scaleX = Int32.toFloat64(w) / designW, scaleY = Int32.toFloat64(h) / designH }

    /// 3D の描き手へ貸す encoder・submit・知らせ。
    def hostOf(paint: Paint): Render3d.WebGpuRenderer.Host =
        let PaintData.PaintData({gpuTimer = gpuTimer | _}) = paint;
        let {registryRef = registryRef, slots = slots, targets = targets, textureKeyRef = textureKeyRef | _} = texturesOf(paint);
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        { encoder = () -> encoderOf(paint),
          notePass = () -> unsafe { Read[Global], Write[Global] } as IO { Array.put(Array.get(0, frameCounters) + 1, 0, frameCounters) },
          flush = () -> flushPending(paint),
          skip = (name, n) -> skipMany(paint, name, n),
          textureOf = name -> registeredIn(registryRef, targets, textureKeyRef, name),
          textureById = id -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(slots)) |> Option.map(slot -> slot#texture) },
          groupById = id -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(slots)) |> Option.map(slot -> slot#group) },
          stamp = (desc, name) -> RenderPaint.Internal.WebGpuTimer.stamp(gpuTimer, desc, name) }

    /// 3D の材質が名前で読む全体の登録の絵（GL の RenderPaint.GlPaint.registeredTexture と同じ欄。レンダーターゲットは上下逆に読む印）。
    /// 表の 3 欄（registryRef・targets・textureKeyRef）は hostOf が 1 回だけ開いて渡す。Ref の中身は呼ぶたびに読む（同じコマの中で絵が増えても今の値を見る）。
    // WhyNot: paint を受けて中で texturesOf を開かない — 3D の描き手は板 1 枚ごとに呼び（hd2d で 1 コマ約 600 回）、そのたびに開く分の割り当てを払う（plans の frame-alloc）。
    def registeredIn(registryRef: Ref[RenderAsset.TextureRegistry, Global], targets: RenderPaint.Internal.TargetTable.Table, textureKeyRef: Ref[Map[String, String], Global],
                     name: String): Option[Scene3dRenderer.RegisteredTexture] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        // WebGPU の描画先は上が行 0。水面用に先に描いた pass だけを直接参照する。
        let target = RenderPaint.Internal.TargetTable.isTarget(targets, name);
        let direct = target and String.startsWith(prefix = "water3d_", name);
        Map.get(name, Ref.get(registryRef)) |> Option.map(info ->
            ({ texId = GpuHandle.textureIdInt(info#id), width = info#width, height = info#height,
               flipped = target and not direct,
               version = if (direct) "water3d:target" else Map.getWithDefault(name, "", Ref.get(textureKeyRef)) }: Scene3dRenderer.RegisteredTexture))
    }
}
