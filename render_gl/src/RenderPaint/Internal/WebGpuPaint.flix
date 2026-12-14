// RenderPaint.Internal.WebGpuPaint — 塗りのコア（RenderPaint と RenderPaintHandlers）の WebGPU の分。2D のスプライト・字・箱（mask つきを含む）・多角形・タイルの層・面・
// static layer と、絵とフォントのアトラスを上げる・Pass を 1 つ挟む・中間の texture から画面へ写す、だけを持つ。
// コマは中間の texture（RGBA8・描き先の画素の大きさ）へ描き、present で画面の texture へ 1 回写す。encoder はコマに 1 つで、submit はコマの終わり。
// ただし、そのコマに積んだ pass があるうちに絵や頂点の buffer を作る・書き替える・捨てる・Pass の texture を作り直す・instance などの buffer を伸ばす時は、
// 先に submit する（そのままだと、前に積んだ pass が新しい絵で描かれ、捨てた物を指したまま submit することになる）。
// 面（ShaderDoc）の program と pipeline と draw は WebGpuSurfaces。3D の場面は Render3d.WebGpuRenderer が 2D の pass の前に自分の texture へ描き、2D の並びの z の位置で貼る（呼ぶ所は WebGpuPaint.Scenes）。
// まだ描かない物（起動の後に足せなかった字など）は描かずに飛ばし、種類ごとの回数を数える（RenderPaint.Internal.SkippedDraws）。
//
// 使い方（device を開いた糸で、create から順に）:
//   let paint = WebGpuPaint.create(gpu, { designWidth, designHeight, clearColor, width, height });
//   WebGpuPaint.putTexture(name, WebGpuPaint.uploadRgba(paint, w, h, rgba), paint);
//   handleTarget(paint, () -> handleDiagnostics(paint, () -> handleDraw3d(true, paint, () ->
//       handleDraw2d(paint, onScreen, () -> handleGpuResources(paint, fonts, f)))));
//   コマの終わりに WebGpuPaint.present(paint, 画面の texture か None)
pub mod RenderPaint.Internal.WebGpuPaint {
    import fge.webgpu.AddressMode
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.BlendFactor
    import fge.webgpu.BlendOperation
    import fge.webgpu.Buffer
    import fge.webgpu.BufferBindingType
    import fge.webgpu.BufferUsage
    import fge.webgpu.CommandEncoder
    import fge.webgpu.CompareFunction
    import fge.webgpu.FilterMode
    import fge.webgpu.RenderPass
    import fge.webgpu.RenderPassDesc
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.Sampler
    import fge.webgpu.SamplerBindingType
    import fge.webgpu.ShaderModule
    import fge.webgpu.ShaderStage
    import fge.webgpu.StencilOperation
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureSampleType
    import fge.webgpu.TextureUsage
    import fge.webgpu.VertexFormat
    import fge.webgpu.WebGpu
    import java.lang.System
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.nio.FloatBuffer
    use RenderFrame.Internal.RenderList
    use RenderFrame.Internal.RenderList.{DepthStencil, PassHistory, PassSpec}
    use RenderFrame.Internal.WebGpuRows
    use RenderPaint.Internal.DiagnosticsCollector
    use RenderPaint.Internal.SkippedDraws
    use RenderPaint.Internal.TargetTable
    use RenderPaint.Internal.TextureTable
    use RenderPaint.Internal.TileTable
    use RenderPaint.Internal.WebGpuPaint.Scenes
    use RenderPaint.Internal.WebGpuPaint.Targets
    use RenderPaint.Internal.WebGpuPaint.VertexBuffers
    use RenderPaint.Internal.WebGpuPipelines
    use RenderPaint.Internal.WebGpuShader
    use RenderPaint.Internal.WebGpuSurfaces
    use RenderPaint.Internal.WebGpuTimer

    /// 絵の表の 1 枚（番号 → texture と、それを読む bind group）。
    type alias TextureSlot = { texture = Texture, group = BindGroup, width = Int32, height = Int32 }

    /// GPU へ毎コマ送る float の Stream 1 本: CPU の入れ物（LITTLE_ENDIAN の bytes と、その float の見方）と、送り先の GPU の buffer（usage = その使い道）。
    /// sizes: 0 = GPU の buffer の bytes・1 = 今の encoder（submit まで）に使った bytes。
    type alias Stream = {
        label = String,
        usage = Int32,
        cpuBytes = Array[ByteBuffer, Static],
        cpuFloats = Array[FloatBuffer, Static],
        gpuBuffer = Array[Buffer, Static],
        sizes = Array[Int32, Static]
    }

    /// 塗りのコアの状態。作るのは create だけ。役目ごとの欄の束（BindingFields・TextureFields・BufferFields・FrameStateFields・DiagnosticFields）と、どの def も読む欄。
    // WhyNot: 約 55 欄を平らに並べない — PaintData を開く def のどれもが 55 欄の record の型を組み直し、render_gl のテストのコンパイルで Typer が重くなる。束を enum で包むと 13 欄になる。
    enum PaintData {
        case PaintData({
            gpu = WebGpu,
            designW = Float64,
            designH = Float64,
            clearColor = Color,
            // 形・blend・形式・標本・stencil の使い方ごとの pipeline と、mask の stencil の表。
            pipes = WebGpuPipelines.Pipelines,
            // 3D の場面を描く所（2D の pass の前に場面を自分の texture へ描き、貼る行で貼る）。
            scenes3d = Render3d.WebGpuRenderer.Scenes,
            // Pass の history に前のコマの絵を写すか（偽なら毎回透明。GL の RenderPaint の keepHistory と同じ）。
            keepHistory = Bool,
            // pass ごとの GPU の時間を測る物（作る時は測らない物・ウィンドウの層が withGpuTimer で入れる）。
            gpuTimer = WebGpuTimer.Timer,
            bindings = BindingsOf,
            textures = TexturesOf,
            buffers = BuffersOf,
            frameState = FrameStateOf,
            diagnostics = DiagnosticsOf
        })
    }

    /// shader module・layout・bind group・sampler と、作り直す pipeline。
    type alias BindingFields = {
        presentModule = ShaderModule,
        frameLayout = BindGroupLayout,
        imageLayout = BindGroupLayout,
        floatImageLayout = BindGroupLayout,
        presentLayout = BindGroupLayout,
        uniform = Buffer,
        frameGroup = BindGroup,
        // history へ写す pipeline（形式の番号 → pipeline。present と同じ WGSL で、1 画素ずつ写す）。
        copyPipelines = Ref[Map[Int32, RenderPipeline], Static],
        // 画面の形式と、中間の texture を写す pipeline。
        presentPipeline = Ref[Option[(TextureFormat, RenderPipeline)], Static],
        // 中間の texture を読む bind group（中間の texture を作り直したら作り直す）。
        presentGroup = Ref[Option[BindGroup], Static],
        nearestRepeat = Sampler,
        linearRepeat = Sampler,
        nearestClamp = Sampler,
        linearClamp = Sampler
    }

    enum BindingsOf(BindingFields)

    /// 絵の表とレンダーターゲットの表。
    type alias TextureFields = {
        // 1 × 1 の透明な黒（pass の頭で group 1 に付けておく）。
        blank = TextureSlot,
        slots = Ref[Map[Int32, TextureSlot], Static],
        nextSlot = Array[Int32, Static],
        registryRef = Ref[RenderAsset.TextureRegistry, Static],
        textureKeyRef = Ref[Map[String, String], Static],
        // レンダーターゲットと開いているターゲットの表（ターゲットの texture は slots の番号で引く）。
        targets = TargetTable.Table,
        // 標本を持つターゲットの描き先（slots の番号 → 標本つきの texture と標本の数。pass の終わりに slots の texture へ resolve する）。
        msaaTargets = Ref[Map[Int32, (Texture, Int32)], Static],
        // history へ写す元の bind group（写す元の描き先の slots の番号 → bind group。描き先を捨てる時に手放す）。
        copyGroups = Ref[Map[Int32, BindGroup], Static],
        // 窓いっぱいに広げて貼る絵（App.withLetterboxView の Pass）を、2 つの画素の間をなめらかにつないで読む bind group（slots の番号 → bind group。dropSlot が手放す）。
        linearGroups = Ref[Map[Int32, BindGroup], Static]
    }

    enum TexturesOf(TextureFields)

    /// 頂点と値の buffer の表。
    type alias BufferFields = {
        // 面の program と pipeline の表。
        surfaces = WebGpuSurfaces.Surfaces,
        // スプライトの instance・多角形の頂点・draw ごとの値（RenderList の values）の Stream。
        instances = Stream,
        vertices = Stream,
        values = Stream,
        // 頂点の buffer の表: タイルの層の instance（番号 → buffer と、入る枚数）・static layer の頂点（番号 → buffer と、頂点の数）。番号は nextBuffer から振る。
        tiles = TileTable.Table,
        tileBuffers = Ref[Map[Int32, (Buffer, Int32)], Static],
        staticBuffers = Ref[Map[Int32, (Buffer, Int32)], Static],
        staticCache = RenderStatic.Cache,
        nextBuffer = Array[Int32, Static]
    }

    enum BuffersOf(BufferFields)

    /// 中間の texture とコマの間の控え。
    type alias FrameStateFields = {
        // 中間の texture と、その画素の大きさ（幅・高さ）。
        frameTexture = Array[Texture, Static],
        frameSize = Array[Int32, Static],
        encoder = Array[Option[CommandEncoder], Static],
        // 0 = 今の encoder に積んだ pass の数・1 = このコマの submit の数・2 = 前のコマの submit の数・
        // 3〜5 = takeSubmitCounts の後のコマの数・そのうち submit が 2 回以上のコマの数・1 コマの submit の一番多い回数。
        frameCounters = Array[Int32, Static],
        lastFrame = Array[RenderPaint.Frame, Static],
        // このコマ（か Pass）に溜まった 3D の場面と面（drawScene3d と drawSurface が積み、submitFrame が取り出す。新しい順）。
        pendingScenes = Array[List[Scene3d.RenderCmd], Static],
        pendingSurfaces = Array[List[DrawCmd.SurfaceRenderCmd], Static],
        // このコマ（か Pass）に溜まった MultiMesh2d の群れ（drawMultiMesh2d が積み、submitFrame が取り出す。新しい順）。
        pendingMultiMeshes = Array[List[DrawCmd.MultiMesh2dRenderCmd], Static],
        // 次の画面のコマで design の外へ広げる絵の名前（fillLetterbox が置き、submitFrame が取り出す）。
        pendingLetterbox = Array[Option[String], Static]
    }

    enum FrameStateOf(FrameStateFields)

    /// 知らせた名前と、診断の数。
    type alias DiagnosticFields = {
        texWarnLog = Ref[Set[String], Static],
        // 標本の数を丸めたと知らせ終えた描き先の名前（"MSAA " + 名前）。
        msaaWarned = Ref[Set[String], Static],
        // まだ描けずに飛ばした物の種類ごとの回数。
        skips = SkippedDraws.Counts,
        diagnosticsRef = DiagnosticsCollector.Collector,
        drawCounts = RenderDrawCounts.Holder
    }

    enum DiagnosticsOf(DiagnosticFields)

    def bindingsOf(paint: Paint): BindingFields = match paint { case PaintData.PaintData({bindings = BindingsOf.BindingsOf(x) | _}) => x }

    def texturesOf(paint: Paint): TextureFields = match paint { case PaintData.PaintData({textures = TexturesOf.TexturesOf(x) | _}) => x }

    def buffersOf(paint: Paint): BufferFields = match paint { case PaintData.PaintData({buffers = BuffersOf.BuffersOf(x) | _}) => x }

    def frameStateOf(paint: Paint): FrameStateFields = match paint { case PaintData.PaintData({frameState = FrameStateOf.FrameStateOf(x) | _}) => x }

    def diagnosticsOf(paint: Paint): DiagnosticFields = match paint { case PaintData.PaintData({diagnostics = DiagnosticsOf.DiagnosticsOf(x) | _}) => x }

    pub type alias Paint = PaintData

    /// Pass の history を毎回透明にした paint（窓なしの 1 枚撮り。GL の GlOffscreen と同じく、続けて撮った前の 1 枚や
    /// 字の欠けで描き直す前の試しを history として読まない）。
    pub def withoutHistory(paint: Paint): Paint =
        let PaintData.PaintData(p) = paint;
        PaintData.PaintData({ keepHistory = false | p })

    /// pass ごとの GPU の時間を timestamp-query で測る paint（device が持つ時だけ。診断を集めている間だけ測る）。
    pub def withGpuTimer(paint: Paint): Paint \ IO =
        let PaintData.PaintData(p) = paint;
        PaintData.PaintData({ gpuTimer = WebGpuTimer.create(p#gpu) | p })

    /// 前に呼んでから読めた GPU の時間（古い順。FrameStats の行が中央値を出す）。
    pub def takeGpuSamples(paint: Paint): List[GpuTimer.FrameTime] \ IO =
        let PaintData.PaintData({gpuTimer = gpuTimer | _}) = paint;
        WebGpuTimer.takeSamples(gpuTimer)

    /// instance の 1 体のバイト数（RenderFrame.writeInstAt の float の並び）。
    def instanceBytes(): Int32 = 4 * RenderList.instanceFloats()

    /// device の上に pipeline・buffer・中間の texture・組み込みの絵（起動画面の字とロゴ・Render.lightAt と darkAt の絵）を作る。
    /// design = 射影の寸・clearColor = design の中の地の色・width × height = 中間の texture の画素の大きさ・
    /// scene3d = 3D の場面の描き手の作り方（Render3d.WebGpuRenderer.makeScenes・3D を描かないなら (_, _, _) -> checked_ecast(Render3d.WebGpuRenderer.none())）。
    pub def create(gpu: WebGpu, cfg: { designWidth = Int32, designHeight = Int32, clearColor = Color, width = Int32, height = Int32,
                                       scene3d = (WebGpu, BindGroupLayout, BindGroupLayout) -> Render3d.WebGpuRenderer.Scenes \ IO }): Paint \ IO =
        let designW = Int32.toFloat64(cfg#designWidth);
        let designH = Int32.toFloat64(cfg#designHeight);
        let bindings = createBindings(gpu, designW, designH);
        let pipes = WebGpuPipelines.fresh(gpu, bindings#frameLayout, bindings#imageLayout, (designW, designH));
        WebGpuPipelines.buildStartupPipelines(pipes);
        let paint = PaintData.PaintData({
            gpu = gpu, designW = designW, designH = designH, clearColor = cfg#clearColor, pipes = pipes,
            scenes3d = (cfg#scene3d)(gpu, pipes#sceneLayout, bindings#imageLayout), keepHistory = true, gpuTimer = WebGpuTimer.off(),
            bindings = BindingsOf.BindingsOf(bindings), textures = TexturesOf.TexturesOf(createTextures(gpu, bindings)),
            buffers = BuffersOf.BuffersOf(createBuffers(gpu, bindings)), frameState = FrameStateOf.FrameStateOf(createFrameState(gpu, cfg#width, cfg#height)),
            diagnostics = DiagnosticsOf.DiagnosticsOf(createDiagnostics())
        });
        installBuiltins(paint);
        paint

    def createBindings(gpu: WebGpu, designW: Float64, designH: Float64): BindingFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let frameLayout = gpu.createBindGroupLayout(new BindGroupLayoutDesc("fge frame").buffer(0, ShaderStage.VERTEX, BufferBindingType.UNIFORM));
        let imageLayoutDesc = new BindGroupLayoutDesc("fge image");
        discard imageLayoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(1, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING);
        let floatImageLayoutDesc = new BindGroupLayoutDesc("fge image r32float");
        discard floatImageLayoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.UNFILTERABLE_FLOAT).sampler(1, ShaderStage.FRAGMENT, SamplerBindingType.NON_FILTERING);
        let uniform = gpu.createBuffer("fge projection", 64i64, Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST));
        gpu.writeBuffer(uniform, 0i64, projectionBytes(designW, designH), 0, 64);
        { presentModule = gpu.createShaderModule("fge present", WebGpuShader.presentWgsl()),
          frameLayout = frameLayout, imageLayout = gpu.createBindGroupLayout(imageLayoutDesc),
          floatImageLayout = gpu.createBindGroupLayout(floatImageLayoutDesc),
          presentLayout = gpu.createBindGroupLayout(new BindGroupLayoutDesc("fge present").texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT)),
          uniform = uniform, frameGroup = gpu.createBindGroup(new BindGroupDesc("fge frame", frameLayout).buffer(0, uniform, 0i64, 64i64)),
          copyPipelines = Ref.fresh(Static, Map.empty()), presentPipeline = Ref.fresh(Static, None), presentGroup = Ref.fresh(Static, None),
          nearestRepeat = gpu.createSampler("fge nearest repeat", FilterMode.NEAREST, FilterMode.NEAREST, AddressMode.REPEAT),
          linearRepeat = gpu.createSampler("fge linear repeat", FilterMode.LINEAR, FilterMode.NEAREST, AddressMode.REPEAT),
          nearestClamp = gpu.createSampler("fge nearest clamp", FilterMode.NEAREST, FilterMode.NEAREST, AddressMode.CLAMP_TO_EDGE),
          linearClamp = gpu.createSampler("fge linear clamp", FilterMode.LINEAR, FilterMode.NEAREST, AddressMode.CLAMP_TO_EDGE) }
    }

    def createTextures(gpu: WebGpu, bindings: BindingFields): TextureFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let blankTexture = gpu.createTexture("fge blank", 1, 1, TextureFormat.RGBA8_UNORM,
                                             Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), 1, 1);
        gpu.writeTexture(blankTexture, 0, 0, 0, 1, 1, ByteBuffer.allocateDirect(4), 0, 4);
        let blankDesc = new BindGroupDesc("fge blank", bindings#imageLayout);
        discard blankDesc.textureView(0, blankTexture.defaultView()).sampler(1, bindings#nearestRepeat);
        { blank = { texture = blankTexture, width = 1, height = 1, group = gpu.createBindGroup(blankDesc) },
          slots = Ref.fresh(Static, Map.empty()), nextSlot = Array#{1} @ Static,
          registryRef = Ref.fresh(Static, Map.empty()), textureKeyRef = Ref.fresh(Static, Map.empty()),
          targets = TargetTable.fresh(), msaaTargets = Ref.fresh(Static, Map.empty()), copyGroups = Ref.fresh(Static, Map.empty()),
          linearGroups = Ref.fresh(Static, Map.empty()) }
    }

    def createBuffers(gpu: WebGpu, bindings: BindingFields): BufferFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { surfaces = WebGpuSurfaces.fresh(gpu, { layout = bindings#frameLayout, group = bindings#frameGroup }, { nearest = bindings#nearestClamp, linear = bindings#linearClamp }),
          instances = freshStream(gpu, "fge instances", vertexUsage(), 4096 * instanceBytes()),
          vertices = freshStream(gpu, "fge vertices", vertexUsage(), 4096 * 4 * RenderList.vertexFloats()),
          // 面の値も読むので uniform の buffer としても bind する。
          values = freshStream(gpu, "fge values", Int32.bitwiseOr(vertexUsage(), BufferUsage.UNIFORM), 4096 * 4),
          tiles = TileTable.fresh(), tileBuffers = Ref.fresh(Static, Map.empty()), staticBuffers = Ref.fresh(Static, Map.empty()),
          staticCache = RenderStatic.freshCache(), nextBuffer = Array#{1} @ Static }
    }

    def createFrameState(gpu: WebGpu, width: Int32, height: Int32): FrameStateFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { frameTexture = Array#{createFrameTexture(gpu, width, height)} @ Static,
          frameSize = Array#{width, height} @ Static,
          encoder = Array#{(None: Option[CommandEncoder])} @ Static,
          frameCounters = Array#{0, 0, 0, 0, 0, 0} @ Static,
          lastFrame = Array#{RenderPaint.emptyFrame()} @ Static,
          pendingScenes = Array#{(Nil: List[Scene3d.RenderCmd])} @ Static,
          pendingSurfaces = Array#{(Nil: List[DrawCmd.SurfaceRenderCmd])} @ Static,
          pendingMultiMeshes = Array#{(Nil: List[DrawCmd.MultiMesh2dRenderCmd])} @ Static,
          pendingLetterbox = Array#{(None: Option[String])} @ Static }
    }

    def createDiagnostics(): DiagnosticFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { texWarnLog = Ref.fresh(Static, Set.empty()), msaaWarned = Ref.fresh(Static, Set.empty()), skips = SkippedDraws.fresh(),
          diagnosticsRef = DiagnosticsCollector.fresh(), drawCounts = RenderDrawCounts.fresh() }
    }

    /// 起動画面の字とロゴを上げて名前で引けるようにする（GL の RenderSplash.install の分）。Render.lightAt と darkAt の組み込みの絵は、
    /// 描く物が引いた時に ensureRadialBuiltins が上げる。
    def installBuiltins(paint: Paint): Unit \ IO =
        let side = BootFontData.side();
        putTexture(BootFont.textureName(), uploadBgra(paint, side, side, BootFont.pixelsArgb()), paint);
        let logoSide = BootFont.logoSide();
        putTexture(BootFont.logoTextureName(), uploadBgra(paint, logoSide, logoSide, BootFont.logoArgb()), paint)

    /// これから描く frame（スプライト・面・3D の場面のビルボード・広げる絵）が組み込みの放射の絵を引くなら、まだ上げていなければ上げる。
    // WhyNot: 3D の材質の Tex は見ない — 組み込みの名前は `__` で始まる予約の綴りで、ゲームが材質に書く名前ではない。
    def ensureRadialBuiltins(paint: Paint, frame: RenderPaint.Frame): Unit \ IO =
        let {letterbox = letterbox, scenes = scenes | _} = frame;
        TextureTable.ensureRadialBuiltins(webGpuUploads(paint), textureTables(paint), () ->
            TextureTable.anyTextureName(TextureTable.isRadialBuiltinName, TextureTable.drawnOf(frame))
                or Render3d.WebGpuRenderer.readsTexture(TextureTable.isRadialBuiltinName, scenes)
                or Option.exists(TextureTable.isRadialBuiltinName, letterbox))

    /// GL の RenderShader.setProjectionMatrix と同じ行列（列の順・64 バイト）。
    def projectionBytes(width: Float64, height: Float64): ByteBuffer \ IO =
        let buf = ByteBuffer.allocateDirect(64).order(ByteOrder.LITTLE_ENDIAN);
        let values = RenderUtil.f32(2.0 / width) :: 0.0f32 :: 0.0f32 :: 0.0f32 ::
                     0.0f32 :: RenderUtil.f32(-2.0 / height) :: 0.0f32 :: 0.0f32 ::
                     0.0f32 :: 0.0f32 :: -1.0f32 :: 0.0f32 ::
                     -1.0f32 :: 1.0f32 :: 0.0f32 :: 1.0f32 :: Nil;
        List.forEach(v -> discard buf.putFloat(v), values);
        discard buf.flip();
        buf

    /// 頂点の buffer として読み、queue から書く buffer の使い道。
    def vertexUsage(): Int32 = Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)

    /// bytes の GPU の buffer（使い道 usage）。
    def createStreamBuffer(gpu: WebGpu, label: String, usage: Int32, bytes: Int32): Buffer \ IO =
        gpu.createBuffer(label, Int32.toInt64(bytes), usage)

    def freshStream(gpu: WebGpu, label: String, usage: Int32, bytes: Int32): Stream \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cpu = ByteBuffer.allocateDirect(bytes).order(ByteOrder.LITTLE_ENDIAN);
        { label = label, usage = usage, cpuBytes = Array#{cpu} @ Static, cpuFloats = Array#{cpu.asFloatBuffer()} @ Static,
          gpuBuffer = Array#{createStreamBuffer(gpu, label, usage, bytes)} @ Static, sizes = Array#{bytes, 0} @ Static }
    }

    def createFrameTexture(gpu: WebGpu, width: Int32, height: Int32): Texture \ IO =
        gpu.createTexture("fge frame", Int32.max(1, width), Int32.max(1, height), TextureFormat.RGBA8_UNORM,
                          Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_SRC)), 1, 1)

    // ── pipeline ──

    /// 画面の形式 format へ中間の texture を写す pipeline（形式が変われば作り直す）。
    def presentPipelineOf(paint: Paint, format: TextureFormat): RenderPipeline \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {presentLayout = presentLayout, presentModule = presentModule, presentPipeline = presentPipeline | _} = bindingsOf(paint);
        let current = Ref.get(presentPipeline);
        let kept = current |> Option.filter(fp -> fst(fp).ordinal() == format.ordinal());
        match kept {
            case Some((_, pipeline)) => pipeline
            case None =>
                Option.forEach(fp -> snd(fp).release(), current);
                let desc = new RenderPipelineDesc("fge present");
                discard desc.bindGroupLayout(presentLayout).vertex(presentModule, "vs_present").fragment(presentModule, "fs_present");
                discard desc.colorTarget(format);
                let pipeline = gpu.createRenderPipeline(desc);
                Ref.put(Some((format, pipeline)), presentPipeline);
                pipeline
        }
    }

    def presentGroupOf(paint: Paint): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {presentGroup = presentGroup, presentLayout = presentLayout | _} = bindingsOf(paint);
        let {frameTexture = frameTexture | _} = frameStateOf(paint);
        match Ref.get(presentGroup) {
            case Some(group) => group
            case None =>
                let desc = new BindGroupDesc("fge present", presentLayout);
                discard desc.textureView(0, Array.get(0, frameTexture).defaultView());
                let group = gpu.createBindGroup(desc);
                Ref.put(Some(group), presentGroup);
                group
        }
    }

    // ── 絵の表 ──

    /// 絵を表に足して番号を返す。
    // WhyNot: R32_FLOAT の絵の group を imageLayout で作らない — unfilterable-float の絵は filterable の layout に入らず、group を作る所で誤りになる。
    //   スプライトがその group を読む pipeline は無い（R32Float の Pass は面の Spec と 3D の描き手だけが読む）。
    def addSlot(paint: Paint, texture: Texture, sampler: Sampler, width: Int32, height: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {floatImageLayout = floatImageLayout, imageLayout = imageLayout | _} = bindingsOf(paint);
        let {nextSlot = nextSlot, slots = slots | _} = texturesOf(paint);
        let id = Array.get(0, nextSlot);
        Array.put(id + 1, 0, nextSlot);
        let layout = if (WebGpuPipelines.isR32Float(texture)) floatImageLayout else imageLayout;
        let desc = new BindGroupDesc("fge image", layout);
        discard desc.textureView(0, texture.defaultView()).sampler(1, sampler);
        let group = gpu.createBindGroup(desc);
        Ref.put(Map.insert(id, { texture = texture, group = group, width = width, height = height }, Ref.get(slots)), slots);
        id
    }

    /// 番号 id の絵を捨てる（積んだ pass があれば先に submit する）。
    def dropSlot(paint: Paint, id: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {linearGroups = linearGroups, slots = slots | _} = texturesOf(paint);
        match Map.get(id, Ref.get(slots)) {
            case None => ()
            case Some(slot) =>
                flushPending(paint);
                slot#group.release();
                Map.get(id, Ref.get(linearGroups)) |> Option.forEach(g -> g.release());
                Ref.put(Map.remove(id, Ref.get(linearGroups)), linearGroups);
                slot#texture.destroy();
                Ref.put(Map.remove(id, Ref.get(slots)), slots)
        }
    }

    def infoOf(id: Int32, width: Int32, height: Int32): RenderAsset.TextureInfo =
        { id = GpuHandle.wrapTextureId(id), width = Int32.toFloat64(width), height = Int32.toFloat64(height) }

    def imageUsage(): Int32 = Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST)

    /// 解いた画像（1 画素 4 バイトの RGBA・上の行から）を RGBA8_UNORM の絵にする。NEAREST・REPEAT。名前で引くには putTexture。
    pub def uploadRgba(paint: Paint, width: Int32, height: Int32, rgba: ByteBuffer): RenderAsset.TextureInfo \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {nearestRepeat = nearestRepeat | _} = bindingsOf(paint);
        flushPending(paint);
        let texture = gpu.createTexture("fge image", width, height, TextureFormat.RGBA8_UNORM, imageUsage(), 1, 1);
        gpu.writeTexture(texture, 0, 0, 0, width, height, rgba, 0, width * 4);
        infoOf(addSlot(paint, texture, nearestRepeat, width, height), width, height)

    /// ARGB の int の列（行優先・上の行から）を BGRA8_UNORM の絵にする（little-endian に並べたバイトが B・G・R・A）。NEAREST・REPEAT。
    pub def uploadBgra(paint: Paint, width: Int32, height: Int32, argb: Vector[Int32]): RenderAsset.TextureInfo \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {nearestRepeat = nearestRepeat | _} = bindingsOf(paint);
        flushPending(paint);
        let texture = gpu.createTexture("fge image", width, height, TextureFormat.BGRA8_UNORM, imageUsage(), 1, 1);
        gpu.writeTexture(texture, 0, 0, 0, width, height, argbBytes(argb), 0, width * 4);
        infoOf(addSlot(paint, texture, nearestRepeat, width, height), width, height)

    /// 字の距離場（1 画素 1 バイト・上の行から）を R8_UNORM の絵にする。LINEAR・REPEAT（シェーダーは .r を読む）。
    pub def uploadR8(paint: Paint, width: Int32, height: Int32, pixels: ByteBuffer): RenderAsset.TextureInfo \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {linearRepeat = linearRepeat | _} = bindingsOf(paint);
        flushPending(paint);
        discard pixels.position(0);
        let texture = gpu.createTexture("fge font", width, height, TextureFormat.R8_UNORM, imageUsage(), 1, 1);
        gpu.writeTexture(texture, 0, 0, 0, width, height, pixels, 0, width);
        infoOf(addSlot(paint, texture, linearRepeat, width, height), width, height)

    /// uploadR8 で作った番号 id の絵の (x, y) から width × height を、字の距離場（1 画素 1 バイト・上の行から）で書き替える。
    // WhyNot: 積んだ pass を先に submit しない（rewriteSlot と違う）— 書くのは字を置いていない所だけで、前に置いた字の画素は変わらない。
    pub def writeR8Region(paint: Paint, id: Int32, x: Int32, y: Int32, width: Int32, height: Int32, pixels: ByteBuffer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {slots = slots | _} = texturesOf(paint);
        match Map.get(id, Ref.get(slots)) {
            case None       => ()
            case Some(slot) => gpu.writeTexture(slot#texture, 0, x, y, width, height, pixels, 0, width)
        }
    }

    /// ARGB の int の列を little-endian のバイトにする。
    // WhyNot: 1 要素ずつ put しない — Flix の Vector は JVM の int[] のままで、1 回で写せる（RenderTexture.withArgbBuffer と同じ）。
    def argbBytes(argb: Vector[Int32]): ByteBuffer \ IO =
        let arr = unchecked_cast(argb as Array[Int32, Static]);
        let bytes = ByteBuffer.allocateDirect(Int32.max(4, Vector.length(argb) * 4)).order(ByteOrder.LITTLE_ENDIAN);
        discard bytes.asIntBuffer().put(arr);
        bytes

    /// 解いた画像（alpha が真なら RGBA、偽なら RGB の 3 バイト・上の行から）を RGBA8_UNORM の絵にする。RGB は alpha を 255 にして 4 バイトへ広げる
    /// （GL が RGB8 で上げて alpha を 1 で読むのと同じ）。
    // WhyNot: GPU の側で広げない — WebGPU に 3 バイトの形式が無く、広げるのは読み込みの時だけなので CPU で足りる。
    def uploadImage(paint: Paint, width: Int32, height: Int32, bytes: ByteBuffer, alpha: Bool): RenderAsset.TextureInfo \ IO =
        if (alpha) uploadRgba(paint, width, height, bytes)
        else uploadRgba(paint, width, height, TextureTable.opaqueRgbaOf(bytes, width * height))

    /// RGBA（1 画素 4 バイト）の頭 count 画素の alpha を 255 で埋める（hasAlpha が偽の絵。GL が RGB8 で上げて alpha を 1 で読むのと同じ）。
    pub def makeOpaque(rgba: ByteBuffer, count: Int32): Unit \ IO = fillAlphaFrom(rgba, count, 0)

    def fillAlphaFrom(rgba: ByteBuffer, count: Int32, i: Int32): Unit \ IO =
        if (i >= count) ()
        else {
            discard rgba.put(i * 4 + 3, -1i8);
            fillAlphaFrom(rgba, count, i + 1)
        }

    /// device の上に作った物（pipeline・sampler・layout・bind group・texture・buffer・shader module）を全部手放す。device は呼ぶ側が捨てる。
    /// この後 paint は使えない。
    pub def release(paint: Paint): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpuTimer = gpuTimer, pipes = pipes, scenes3d = scenes3d | _}) = paint;
        let {copyPipelines = copyPipelines, floatImageLayout = floatImageLayout, frameGroup = frameGroup, frameLayout = frameLayout, imageLayout = imageLayout, linearClamp = linearClamp, linearRepeat = linearRepeat, nearestClamp = nearestClamp, nearestRepeat = nearestRepeat, presentGroup = presentGroup, presentLayout = presentLayout, presentModule = presentModule, presentPipeline = presentPipeline, uniform = uniform | _} = bindingsOf(paint);
        let {blank = blank, copyGroups = copyGroups, msaaTargets = msaaTargets, slots = slots, targets = targets | _} = texturesOf(paint);
        let {instances = instances, staticBuffers = staticBuffers, staticCache = staticCache, surfaces = surfaces, tileBuffers = tileBuffers, values = values, vertices = vertices | _} = buffersOf(paint);
        let {encoder = encoder, frameTexture = frameTexture | _} = frameStateOf(paint);
        let {skips = skips | _} = diagnosticsOf(paint);
        warnTable(SkippedDraws.tableOf(skips, "終わり"));
        Array.put(None, 0, encoder);
        Map.forEach((_, slot) -> { slot#group.release(); slot#texture.destroy() }, Ref.get(slots));
        Ref.put(Map.empty(), slots);
        Map.forEach((_, msaa) -> fst(msaa).destroy(), Ref.get(msaaTargets));
        Ref.put(Map.empty(), msaaTargets);
        Map.forEach((_, group) -> group.release(), Ref.get(copyGroups));
        Ref.put(Map.empty(), copyGroups);
        TargetTable.clear(targets);
        WebGpuTimer.release(gpuTimer);
        blank#group.release();
        blank#texture.destroy();
        Option.forEach(g -> g.release(), Ref.get(presentGroup));
        Ref.put(None, presentGroup);
        Option.forEach(fp -> snd(fp).release(), Ref.get(presentPipeline));
        Ref.put(None, presentPipeline);
        WebGpuPipelines.release(pipes);
        WebGpuSurfaces.release(surfaces);
        (scenes3d#release)();
        Map.forEach((_, pipeline) -> pipeline.release(), Ref.get(copyPipelines));
        Ref.put(Map.empty(), copyPipelines);
        Array.get(0, frameTexture).destroy();
        RenderStatic.release(VertexBuffers.webGpuStaticAllocator(paint), staticCache);
        Map.forEach((_, b) -> fst(b).destroy(), Ref.get(tileBuffers));
        Map.forEach((_, b) -> fst(b).destroy(), Ref.get(staticBuffers));
        Ref.put(Map.empty(), staticBuffers);
        Ref.put(Map.empty(), tileBuffers);
        List.forEach(stream -> Array.get(0, stream#gpuBuffer).destroy(), instances :: vertices :: values :: Nil);
        frameGroup.release();
        uniform.destroy();
        nearestRepeat.release();
        linearRepeat.release();
        nearestClamp.release();
        linearClamp.release();
        frameLayout.release();
        imageLayout.release();
        floatImageLayout.release();
        presentLayout.release();
        presentModule.release()
    }

    /// 1 枚を名前で置く（同じ名前は置き換える）。
    pub def putTexture(name: String, info: RenderAsset.TextureInfo, paint: Paint): Unit \ IO =
        TextureTable.putTexture(textureTables(paint), name, info)

    /// 絵の CPU の側の表。
    def textureTables(paint: Paint): TextureTable.Tables =
        let {registryRef = registryRef, textureKeyRef = textureKeyRef | _} = texturesOf(paint);
        { registryRef = registryRef, textureKeyRef = textureKeyRef }

    /// WebGPU で絵を上げる関数の組（どれも、そのコマに積んだ pass があれば先に submit する）。
    pub def webGpuUploads(paint: Paint): TextureTable.Uploads =
        { createArgb = (width, height, argb) -> uploadBgra(paint, width, height, argb),
          createImage = (width, height, bytes, alpha) -> uploadImage(paint, width, height, bytes, alpha),
          writeArgb = (info, width, height, argb) -> rewriteSlot(paint, GpuHandle.textureIdInt(info#id), width, height, argb),
          drop = info -> dropSlot(paint, GpuHandle.textureIdInt(info#id)) }

    /// 番号 id の絵の画素を差し替える（積んだ pass があれば先に submit する）。
    def rewriteSlot(paint: Paint, id: Int32, width: Int32, height: Int32, argb: Vector[Int32]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {slots = slots | _} = texturesOf(paint);
        match Map.get(id, Ref.get(slots)) {
            case None => ()
            case Some(slot) =>
                flushPending(paint);
                gpu.writeTexture(slot#texture, 0, 0, 0, width, height, argbBytes(argb), 0, width * 4)
        }
    }

    // ── encoder と submit ──

    def encoderOf(paint: Paint): CommandEncoder \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {encoder = encoder | _} = frameStateOf(paint);
        match Array.get(0, encoder) {
            case Some(e) => e
            case None =>
                let e = gpu.createCommandEncoder("fge frame");
                Array.put(Some(e), 0, encoder);
                e
        }
    }

    /// 今の encoder を submit する（無ければ何もしない）。流れの buffer は頭から使い直せる（queue の書き込みは submit の順に並ぶ）。
    def submitEncoder(paint: Paint): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu, scenes3d = scenes3d | _}) = paint;
        let {instances = instances, surfaces = surfaces, values = values, vertices = vertices | _} = buffersOf(paint);
        let {encoder = encoder, frameCounters = frameCounters | _} = frameStateOf(paint);
        match Array.get(0, encoder) {
            case None => ()
            case Some(e) =>
                gpu.submit(e.finish());
                Array.put(None, 0, encoder);
                Array.put(0, 0, frameCounters);
                Array.put(Array.get(1, frameCounters) + 1, 1, frameCounters);
                List.forEach(stream -> Array.put(0, 1, stream#sizes), instances :: vertices :: values :: Nil);
                WebGpuSurfaces.afterSubmit(surfaces);
                (scenes3d#afterSubmit)()
        }
    }

    /// このコマに積んだ pass があれば submit する（絵や buffer を作る・書く・捨てる前に呼ぶ）。
    def flushPending(paint: Paint): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        if (Array.get(0, frameCounters) > 0) submitEncoder(paint) else ()
    }

    // ── 1 回の renderCommands ──

    /// n 個の float を書ける stream の CPU の入れ物。足りなければ倍に作り直す。
    def floatsFor(stream: Stream, n: Int32): FloatBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bytes = Array.get(0, stream#cpuBytes);
        if (bytes.capacity() >= 4 * n) Array.get(0, stream#cpuFloats)
        else {
            let raw = ByteBuffer.allocateDirect(Int32.max(4 * n, 2 * bytes.capacity()));
            let grown = raw.order(ByteOrder.LITTLE_ENDIAN);
            let floats = grown.asFloatBuffer();
            Array.put(grown, 0, stream#cpuBytes);
            Array.put(floats, 0, stream#cpuFloats);
            floats
        }
    }

    /// 1 つの pass の送り方を決める。3 本の Stream（instance・頂点・values）ごとに (GPU の buffer の bytes, 今の encoder に使った bytes, 送る bytes)。
    /// 返すのは (先に submit するか, 3 本それぞれの (送った後の GPU の buffer の bytes, 送る位置の bytes))。
    /// どれかが空きに入らなければ submit して 3 本とも頭から送る（1 本だけ submit の後へ送ると、前の本が今の encoder の外で後の書き込みに上書きされる）。
    /// 頭からでも入らない本は、要る大きさか倍の大きい方へ伸ばす。
    def planUpload(instances: (Int32, Int32, Int32), vertices: (Int32, Int32, Int32), values: (Int32, Int32, Int32)):
            (Bool, (Int32, Int32), (Int32, Int32), (Int32, Int32)) =
        let submit = overflows(instances) or overflows(vertices) or overflows(values);
        (submit, placeIn(submit, instances), placeIn(submit, vertices), placeIn(submit, values))

    def overflows(demand: (Int32, Int32, Int32)): Bool =
        let (capacity, used, need) = demand;
        used + need > capacity

    /// 1 本の (送った後の GPU の buffer の bytes, 送る位置)。submit したら頭から・頭からでも入らなければ要る大きさか倍の大きい方。
    def placeIn(submit: Bool, demand: (Int32, Int32, Int32)): (Int32, Int32) =
        let (capacity, used, need) = demand;
        let base = if (submit) 0 else used;
        (if (base + need <= capacity) capacity else Int32.max(base + need, 2 * capacity), base)

    /// stream の (GPU の buffer の bytes, 使った bytes を align の倍数へ切り上げた物, 送る bytes)。
    def demandOf(stream: Stream, align: Int32, bytes: Int32): (Int32, Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        (Array.get(0, stream#sizes), (Array.get(1, stream#sizes) + align - 1) / align * align, bytes)
    }

    /// planUpload の 1 本ぶんを行う: GPU の buffer を planned の大きさに作り直し（変わる時だけ）、CPU の入れ物の頭 bytes を送る位置へ書く。返すのは送る位置。
    def sendPlanned(gpu: WebGpu, stream: Stream, planned: (Int32, Int32), bytes: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (capacity, base) = planned;
        if (capacity == Array.get(0, stream#sizes)) ()
        else {
            Array.get(0, stream#gpuBuffer).destroy();
            Array.put(createStreamBuffer(gpu, stream#label, stream#usage, capacity), 0, stream#gpuBuffer);
            Array.put(capacity, 0, stream#sizes)
        };
        if (bytes > 0) gpu.writeBuffer(Array.get(0, stream#gpuBuffer), Int32.toInt64(base), Array.get(0, stream#cpuBytes), 0, bytes) else ();
        Array.put(base + bytes, 1, stream#sizes);
        base
    }

    /// 1 つの pass の instance（体数）・頂点（数）・values（values の頭 valueCount 個）を GPU へ送り、送った位置（instance の番号, 頂点の番号, values の bytes）を返す。
    /// 送り方は planUpload が決める（伸ばす時はいつも submit の後になる — 伸ばす本は頭からでも入らないので、空きにも入らない）。
    /// values は面の値を uniform として読む位置（RenderList.surfaceValueAlign の 4 倍のバイト）が buffer の中でもその倍数になるよう、送る位置をそろえる。
    /// 頂点は送る位置を絵つきの多角形の 1 頂点（RenderList.texVertexSlots 枠）の倍数にそろえる（WebGpuRows.drawTexPolyRow が 2 枠を 1 頂点と数える）。
    def upload(paint: Paint, instanceCount: Int32, vertexCount: Int32, values: Array[Float32, Static], valueCount: Int32): (Int32, Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {instances = instances, values = valueStream, vertices = vertices | _} = buffersOf(paint);
        let instanceSize = instanceCount * instanceBytes();
        let vertexSize = vertexCount * 4 * RenderList.vertexFloats();
        let valueSize = valueCount * 4;
        let (submit, instancePlan, vertexPlan, valuePlan) =
            planUpload(demandOf(instances, 4, instanceSize), demandOf(vertices, 4 * RenderList.vertexFloats() * RenderList.texVertexSlots(), vertexSize),
                       demandOf(valueStream, 4 * RenderList.surfaceValueAlign(), valueSize));
        if (submit) {
            flushPending(paint);
            List.forEach(stream -> Array.put(0, 1, stream#sizes), instances :: vertices :: valueStream :: Nil)
        } else ();
        discard floatsFor(valueStream, valueCount).put(0, values, 0, valueCount);
        let instanceBase = sendPlanned(gpu, instances, instancePlan, instanceSize) / instanceBytes();
        let vertexBase = sendPlanned(gpu, vertices, vertexPlan, vertexSize) / (4 * RenderList.vertexFloats());
        (instanceBase, vertexBase, sendPlanned(gpu, valueStream, valuePlan, valueSize))
    }

    /// texture の render pass を spec の色の始末（RenderList.loadOpOf）で開き、group 0・空の絵・instance buffer を付ける。
    /// msaa = 標本を持つ描き先と標本の数（Some なら描くのはそちらで、pass の終わりに texture へ resolve する）。
    /// spec の depthStencil が DepthAndStencil なら、stencilKey の stencil（描き先と同じ大きさと標本の数）を 0 で clear して付ける。
    def openPass(paint: Paint, texture: Texture, msaa: Option[(Texture, Int32)], stencilKey: Int32, spec: PassSpec): RenderPass \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpuTimer = gpuTimer, pipes = pipes | _}) = paint;
        let {frameGroup = frameGroup | _} = bindingsOf(paint);
        let {blank = blank, targets = targets | _} = texturesOf(paint);
        let {instances = instances | _} = buffersOf(paint);
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        let drawn = msaa |> Option.map(fst) |> Option.getWithDefault(texture);
        let view = drawn.defaultView();
        let desc = match RenderList.loadOpOf(spec) {
            case RenderTarget.LoadOp.Clear(c)         => new RenderPassDesc("fge pass").clearColor(view, c#r, c#g, c#b, 1.0)
            case RenderTarget.LoadOp.ClearTransparent => new RenderPassDesc("fge pass").clearColor(view, 0.0, 0.0, 0.0, 0.0)
            case RenderTarget.LoadOp.Keep             => new RenderPassDesc("fge pass").loadColor(view)
        };
        if (Option.isEmpty(msaa)) () else discard desc.resolveTo(texture.defaultView());
        WebGpuTimer.stamp(gpuTimer, desc, TargetTable.activeSpec(targets) |> Option.map(t -> t#name) |> Option.getWithDefault("screen"));
        match spec#depthStencil {
            case DepthStencil.DepthAndStencil =>
                let samples = msaa |> Option.map(snd) |> Option.getWithDefault(1);
                discard desc.clearDepthStencil(WebGpuPipelines.stencilOf(pipes, () -> flushPending(paint), stencilKey, drawn.width(), drawn.height(), samples).defaultView(), 1.0, 0)
            case _ => ()
        };
        let pass = encoderOf(paint).beginRenderPass(desc);
        Array.put(Array.get(0, frameCounters) + 1, 0, frameCounters);
        pass.setBindGroup(0, frameGroup);
        pass.setBindGroup(1, blank#group);
        bindWhole(pass, 0, Array.get(0, instances#gpuBuffer));
        pass
    }

    def bindWhole(pass: RenderPass, slot: Int32, buffer: Buffer): Unit \ IO = pass.setVertexBuffer(slot, buffer, 0i64, buffer.size())

    /// 頂点の buffer の 0 番を、積む物 source（WebGpuRows.vertexSource*）の buffer にする（WebGpuRows.renderFrame の setVertices）。返すのはその buffer に入っている要素の数
    /// （タイルは枚数・static は頂点の数・stencil を 0 に戻す矩形は 6・スプライトと多角形はこのコマに送った分なので上限を設けない）。表に無い番号は 0（その行は描かない）。
    def setVertices(paint: Paint, pass: RenderPass, source: Int32, buffer: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({pipes = pipes | _}) = paint;
        let {instances = instances, staticBuffers = staticBuffers, tileBuffers = tileBuffers, vertices = vertices | _} = buffersOf(paint);
        if (source == RenderFrame.Internal.WebGpuRows.vertexSourcePoly()) { bindWhole(pass, 0, Array.get(0, vertices#gpuBuffer)); Int32.maxValue() }
        else if (source == RenderFrame.Internal.WebGpuRows.vertexSourceStencilQuad()) { bindWhole(pass, 0, pipes#stencilResetQuad); 6 }
        else if (source == RenderFrame.Internal.WebGpuRows.vertexSourceTile()) bindCounted(pass, Map.get(buffer, Ref.get(tileBuffers)))
        else if (source == RenderFrame.Internal.WebGpuRows.vertexSourceStatic()) bindCounted(pass, Map.get(buffer, Ref.get(staticBuffers)))
        else { bindWhole(pass, 0, Array.get(0, instances#gpuBuffer)); Int32.maxValue() }
    }

    /// 表の (buffer, 要素の数) を頂点の buffer の 0 番に付けて要素の数を返す（表に無ければ 0）。
    def bindCounted(pass: RenderPass, entry: Option[(Buffer, Int32)]): Int32 \ IO = match entry {
        case Some((buffer, count)) =>
            bindWhole(pass, 0, buffer);
            count
        case None => 0
    }

    /// 頂点の buffer の 1 番を、values の buffer の bytes の位置からにする。
    def setValues(paint: Paint, pass: RenderPass, bytes: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {values = values | _} = buffersOf(paint);
        let buffer = Array.get(0, values#gpuBuffer);
        pass.setVertexBuffer(1, buffer, Int32.toInt64(bytes), buffer.size() - Int32.toInt64(bytes))
    }

    /// 1 回の renderCommands の描き物を texture へ描く。pass = 描き先の指定（画面は中間の texture・Pass はその texture）。
    /// msaa = 標本を持つ描き先と標本の数（Pass の pass の samples が 2 以上の時だけ Some）・stencilKey = mask の stencil を引く描き先の番号（中間の texture は 0）。
    def paintInto(paint: Paint, texture: Texture, msaa: Option[(Texture, Int32)], stencilKey: Int32, pass: PassSpec, frame: RenderPaint.Frame): Unit \ IO =
        paintIntoWith(paint, groupOf(paint), texture, msaa, stencilKey, pass, frame)

    /// paintInto の、行の絵の bind group を groupFor で引く形（広げて貼る絵は linearGroupOf で読む）。
    def paintIntoWith(paint: Paint, groupFor: Int32 -> BindGroup \ IO, texture: Texture, msaa: Option[(Texture, Int32)], stencilKey: Int32,
                      pass: PassSpec, frame: RenderPaint.Frame): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({designH = designH, designW = designW, pipes = pipes | _}) = paint;
        let {registryRef = registryRef, slots = slots | _} = texturesOf(paint);
        let {instances = instances, staticCache = staticCache, surfaces = surfaces, values = valueStream, vertices = vertices | _} = buffersOf(paint);
        let {drawCounts = drawCounts, texWarnLog = texWarnLog | _} = diagnosticsOf(paint);
        // WhyNot: 画面の形式を描き先に問わない — 画面は中間の texture（RGBA8）へ描き、present で画面の形式へ写す。
        let format = RenderList.targetFormatOf(pass) |> Option.getWithDefault(RenderTarget.Format.Rgba8Unorm);
        if (format == RenderTarget.Format.R32Float and Option.isEmpty(msaa) and Scenes.directDepth(paint, stencilKey, pass, texture, frame)) ()
        else
        let {polygons = polygons, scenes = sceneCmds, sprites = sprites, staticLayers = staticLayers, surfaces = surfaceCmds, multiMeshes = multiMeshCmds, tileMaps = tileMaps | _} = frame;
        let staticRanges = RenderStatic.resolve(VertexBuffers.webGpuStaticAllocator(paint), staticCache, staticLayers);
        let textureOf = id -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(slots)) |> Option.map(slot -> slot#texture) };
        let scenes = Scenes.prepare(paint, stencilKey, (format, pass#samples), pass, sceneCmds);
        WebGpuRows.renderFrame({
            sprites = sprites, tileMaps = tileMaps, polygons = polygons, staticRanges = staticRanges, surfaces = surfaceCmds,
            multiMeshes = multiMeshCmds, sceneZs = List.toVector(List.map(cmd -> cmd#scene#zIndex, sceneCmds)),
            registry = Ref.get(registryRef), designW = designW, designH = designH, pass = pass,
            texWarnLog = texWarnLog, drawCounts = drawCounts,
            instancesFor = n -> floatsFor(instances, n * RenderList.instanceFloats()),
            verticesFor = n -> floatsFor(vertices, n * RenderList.vertexFloats()),
            upload = (n, m, values, k) -> upload(paint, n, m, values, k),
            openPass = spec -> openPass(paint, texture, msaa, stencilKey, spec),
            setPipeline = (pass1, shape, blendC, stencil) -> pass1.setPipeline(WebGpuPipelines.pipelineOf(pipes, shape, blendC, format, pass#samples, stencil)),
            setTexture = (pass1, id, linear) ->
                if (id < 0) pass1.setBindGroup(2, linearGroupOf(paint, -id))
                else pass1.setBindGroup(1, if (linear) linearGroupOf(paint, id) else groupFor(id)),
            setVertices = (pass1, kind, buffer) -> setVertices(paint, pass1, kind, buffer),
            setValues = (pass1, bytes) -> setValues(paint, pass1, bytes),
            drawSurface = (pass1, rows, row, reads, stencil, bytes) -> unsafe { Read[Global], Write[Global] } as IO {
                WebGpuSurfaces.draw(surfaces, pass1, (format, pass#samples), stencil, Array.get(0, valueStream#gpuBuffer), bytes, textureOf, name -> skip(paint, name),
                                    rows, row, reads)
            },
            drawScene = (pass1, index, stencil) -> Scenes.paste(paint, (format, pass#samples), Vector.get(index, scenes), pass1, stencil),
            skip = name -> skip(paint, name)
        })
    }

    /// 番号 id の絵を、2 つの画素の間をなめらかにつないで読む bind group（無ければ作って控える。広げて貼る絵と絵つきの多角形）。表に無い番号は空の絵。
    /// R32_FLOAT の絵は addSlot の group（なめらかにつながない）。
    // WhyNot: Pass の slot の sampler を linear に替えない — Pass を読むほかの描き物（後がけ・合成）は画素を 1 つずつ読む前提で組んである。
    def linearGroupOf(paint: Paint, id: Int32): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {imageLayout = imageLayout, linearClamp = linearClamp | _} = bindingsOf(paint);
        let {blank = blank, linearGroups = linearGroups, slots = slots | _} = texturesOf(paint);
        match (Map.get(id, Ref.get(linearGroups)), Map.get(id, Ref.get(slots))) {
            case (Some(group), _) => group
            case (None, Some(slot)) => if (WebGpuPipelines.isR32Float(slot#texture)) slot#group else {
                let desc = new BindGroupDesc("fge image linear", imageLayout);
                discard desc.textureView(0, slot#texture.defaultView()).sampler(1, linearClamp);
                let group = gpu.createBindGroup(desc);
                Ref.put(Map.insert(id, group, Ref.get(linearGroups)), linearGroups);
                group
            }
            case (None, None) => blank#group
        }
    }

    def groupOf(paint: Paint, id: Int32): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {blank = blank, slots = slots | _} = texturesOf(paint);
        Map.get(id, Ref.get(slots)) |> Option.map(slot -> slot#group) |> Option.getWithDefault(blank#group)
    }

    def skip(paint: Paint, name: String): Unit \ IO = skipMany(paint, name, 1)

    /// まだ描かない物 name を n 回飛ばしたと数える（種類ごとの初めの 1 回だけ知らせる）。
    def skipMany(paint: Paint, name: String, n: Int32): Unit \ IO =
        let {skips = skips | _} = diagnosticsOf(paint);
        if (SkippedDraws.add(skips, name, n)) Log.warn("[webgpu] まだ描かない: ${name}") else ()

    /// 飛ばした物の表 table があれば 1 回知らせる。
    // WhyNot: 純粋な Unit のまま返さない — 呼ぶ側は文として `;` で捨てるので、純粋な呼び出しは消える（LwjglLayer.announceFixedDt と同じ）。
    def warnTable(table: Option[String]): Unit \ IO = match table {
        case Some(t) => checked_ecast(Log.warn(t))
        case None    => ()
    }

    /// Draw2d.renderCommands の中身。Pass が開いていればそこへ描いて false。開いていなければ中間の texture へ描き、控えを置いて true。
    def submitFrame(paint: Paint, sprites: List[RenderType.Drawable], tileMaps: List[RenderType.TileMapRenderCmd],
                    polygons: List[RenderType.PolygonCmd], staticLayers: List[GameEngine.StaticLayerCmd]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
        let {targets = targets | _} = texturesOf(paint);
        let {lastFrame = lastFrame, pendingLetterbox = pendingLetterbox, pendingMultiMeshes = pendingMultiMeshes, pendingScenes = pendingScenes,
             pendingSurfaces = pendingSurfaces | _} = frameStateOf(paint);
        let {diagnosticsRef = diagnosticsRef, drawCounts = drawCounts | _} = diagnosticsOf(paint);
        let scenes = List.reverse(Array.get(0, pendingScenes));
        Array.put(Nil, 0, pendingScenes);
        let surfaces = List.reverse(Array.get(0, pendingSurfaces));
        Array.put(Nil, 0, pendingSurfaces);
        let multiMeshes = List.reverse(Array.get(0, pendingMultiMeshes));
        Array.put(Nil, 0, pendingMultiMeshes);
        match TargetTable.activeSpec(targets) {
            case Some(spec) =>
                // タイルの層と static layer は画面のコマの物（GL の RenderPaint.paintTarget と同じく Pass には乗せない）。
                Targets.paintTarget(paint, spec, frameOf(sprites, Nil, polygons, Nil, surfaces, multiMeshes, scenes, None));
                false
            case None =>
                let screenFrame = frameOf(sprites, tileMaps, polygons, staticLayers, surfaces, multiMeshes, scenes, Array.get(0, pendingLetterbox));
                Array.put(None, 0, pendingLetterbox);
                Array.put(screenFrame, 0, lastFrame);
                paintScreen(paint, screenFrame);
                RenderDrawCounts.endScreenFrame(drawCounts);
                // WhyNot: 集めていない間の 3D の数を溜め続けない — 誰も引き取らない数が増え続ける（GL の RenderPaint.noteGpuTime と同じ）。
                if (Option.isEmpty(Ref.get(diagnosticsRef))) {
                    RenderDrawCounts.discardTotal(drawCounts);
                    discard (scenes3d#takeCounts)()
                } else ();
                true
        }
    }

    def frameOf(sprites: List[RenderType.Drawable], tileMaps: List[RenderType.TileMapRenderCmd], polygons: List[RenderType.PolygonCmd],
                staticLayers: List[GameEngine.StaticLayerCmd], surfaces: List[DrawCmd.SurfaceRenderCmd],
                multiMeshes: List[DrawCmd.MultiMesh2dRenderCmd], scenes: List[Scene3d.RenderCmd],
                letterbox: Option[String]): RenderPaint.Frame =
        { sprites = sprites, tileMaps = tileMaps, polygons = polygons, staticLayers = staticLayers, surfaces = surfaces, multiMeshes = multiMeshes, scenes = scenes,
          letterbox = letterbox }

    /// 描き先 name へ描く frame が name の history を読むか（GL の RenderPaint.paintTarget と同じく、スプライトと面と 3D の場面のビルボードを見る）。
    pub def isHistoryReadIn(name: String, frame: RenderPaint.Frame): Bool =
        let {scenes = scenes | _} = frame;
        TargetTable.isHistoryRead(name, TextureTable.drawnOf(frame)) or Render3d.WebGpuRenderer.readsTexture(texture -> texture == RenderTarget.historyName(name), scenes)

    def paintScreen(paint: Paint, frame: RenderPaint.Frame): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        ensureRadialBuiltins(paint, frame);
        let PaintData.PaintData({clearColor = clearColor, designH = designH, designW = designW | _}) = paint;
        let {frameSize = frameSize, frameTexture = frameTexture | _} = frameStateOf(paint);
        let size = (Array.get(0, frameSize), Array.get(1, frameSize));
        let screen = RenderList.screenPass(size, (designW, designH), clearColor, DepthStencil.NoDepthStencil);
        let pass = if (fillLetterbox(paint, size, screen, frame#letterbox)) RenderList.withLetterboxKept(screen) else screen;
        paintInto(paint, Array.get(0, frameTexture), None, 0, pass, frame)
    }

    /// 画面の pass に余りがあり、広げる絵 letterbox が登録簿にあれば、中間の texture の全面を viewport にした pass でその絵を窓いっぱいに広げて塗り、真を返す。
    /// 塗らなかった時は偽（本編の pass が余りを黒で塗る）。GL の RenderPaint.fillLetterbox と同じ。
    def fillLetterbox(paint: Paint, size: (Int32, Int32), screen: PassSpec, letterbox: Option[String]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({clearColor = clearColor, designH = designH, designW = designW | _}) = paint;
        let {registryRef = registryRef | _} = texturesOf(paint);
        let {frameTexture = frameTexture | _} = frameStateOf(paint);
        let texInfo = letterbox |> Option.filter(_ -> RenderList.hasLetterbox(screen))
                                |> Option.flatMap(name -> Map.get(name, Ref.get(registryRef)) |> Option.map(info -> (name, info)));
        match texInfo {
            case None => false
            case Some((name, info)) =>
                let fill = RenderFrame.letterboxFillOf(size, (designW, designH), name, (info#width, info#height));
                paintIntoWith(paint, linearGroupOf(paint), Array.get(0, frameTexture), None, 0,
                              RenderList.fullTargetPass(size, clearColor, DepthStencil.NoDepthStencil), { sprites = fill :: Nil | RenderPaint.emptyFrame() });
                true
        }
    }

    /// 最後に画面へ描いたコマを中間の texture へ描き直す（大きさが変わった時。控えも数も進めない）。続けて present を呼ぶ。
    pub def repaintLast(paint: Paint): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {lastFrame = lastFrame | _} = frameStateOf(paint);
        paintScreen(paint, Array.get(0, lastFrame))
    }

    // ── 画面へ出す・読む・大きさ ──

    /// コマを締める。screen があれば中間の texture をそこへ写す pass を積み、encoder を submit する（surface の present は呼ぶ側）。
    pub def present(paint: Paint, screen: Option[Texture]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu, gpuTimer = gpuTimer, scenes3d = scenes3d | _}) = paint;
        let {surfaces = surfaces | _} = buffersOf(paint);
        let {frameCounters = frameCounters, lastFrame = lastFrame | _} = frameStateOf(paint);
        let {diagnosticsRef = diagnosticsRef, skips = skips | _} = diagnosticsOf(paint);
        match screen {
            case None => ()
            case Some(target) =>
                let pass = encoderOf(paint).beginRenderPass(new RenderPassDesc("fge present").clearColor(target.defaultView(), 0.0, 0.0, 0.0, 1.0));
                pass.setPipeline(presentPipelineOf(paint, target.format()));
                pass.setBindGroup(0, presentGroupOf(paint));
                pass.draw(3, 1, 0, 0);
                pass.end();
                Array.put(Array.get(0, frameCounters) + 1, 0, frameCounters)
        };
        WebGpuTimer.beforeSubmit(gpuTimer, gpu, () -> encoderOf(paint));
        submitEncoder(paint);
        WebGpuTimer.afterSubmit(gpuTimer, gpu) |> Option.forEach(t -> DiagnosticsCollector.note(diagnosticsRef, withGpuTime(t#gpuNs, t#passes)));
        warnTable(SkippedDraws.endFrame(skips));
        (scenes3d#endFrame)();
        WebGpuSurfaces.endFrame(surfaces, surfacePrograms(Array.get(0, lastFrame)));
        let submits = Array.get(1, frameCounters);
        Array.put(submits, 2, frameCounters);
        Array.put(0, 1, frameCounters);
        noteFrameSubmits(submits, frameCounters)
    }

    /// frame の面の program の番号。
    def surfacePrograms(frame: RenderPaint.Frame): Set[Int32] =
        frame#surfaces |> List.map(cmd -> GpuHandle.shaderProgramInt(cmd#program)) |> List.toSet

    /// 診断の GPU の時間を gpuNs と pass ごとの時間 passes に置き換える関数。
    def withGpuTime(gpuNs: Int64, passes: List[(String, Int64)]): FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics =
        d -> { gpuNs = Some(gpuNs), gpuPasses = passes | d }

    /// 1 コマの submit の回数 submits を、counters（frameCounters の並び）の 3〜5 へ足す。
    def noteFrameSubmits(submits: Int32, counters: Array[Int32, Static]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(Array.get(3, counters) + 1, 3, counters);
        if (submits >= 2) Array.put(Array.get(4, counters) + 1, 4, counters) else ();
        Array.put(Int32.max(submits, Array.get(5, counters)), 5, counters)
    }

    /// 最後に画面へ描き終えたコマの 2D の draw call の数（GL の RenderPaint.lastDraw2dCounts と同じ物差し）。
    pub def lastDraw2dCounts(paint: Paint): FrameDiagnostics.Draw2dCounts \ IO =
        let {drawCounts = drawCounts | _} = diagnosticsOf(paint);
        RenderDrawCounts.lastScreenFrame(drawCounts)

    /// 前のコマ（present まで）の submit の数。
    pub def submitCount(paint: Paint): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        Array.get(2, frameCounters)
    }

    /// 前にこれを呼んだ後のコマ（present の数）の submit の回数を読んで数え直す。frames = コマの数・twoOrMore = submit が 2 回以上のコマの数・most = 1 コマの一番多い回数。
    /// 半分を超えるコマが 2 回以上なら、upload を staging buffer へ移す目安。
    pub def takeSubmitCounts(paint: Paint): { frames = Int32, twoOrMore = Int32, most = Int32 } \ IO =
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        takeSubmitCountsOf(frameCounters)

    /// counters（frameCounters の並び）の 3〜5 を読んで 0 に戻す。
    def takeSubmitCountsOf(counters: Array[Int32, Static]): { frames = Int32, twoOrMore = Int32, most = Int32 } \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let counts = { frames = Array.get(3, counters), twoOrMore = Array.get(4, counters), most = Array.get(5, counters) };
        Array.put(0, 3, counters);
        Array.put(0, 4, counters);
        Array.put(0, 5, counters);
        counts
    }

    /// 中間の texture を RGBA の生の画素で buf へ読む（幅 × 高さ × 4 バイト・GlOffscreen.readRgba と同じく下の行から）。present の後に呼ぶ。
    pub def readFrame(paint: Paint, buf: ByteBuffer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {frameSize = frameSize, frameTexture = frameTexture | _} = frameStateOf(paint);
        let width = Array.get(0, frameSize);
        let height = Array.get(1, frameSize);
        let bytesPerRow = (width * 4 + 255) / 256 * 256;
        let readback = gpu.createBuffer("fge frame read", Int32.toInt64(bytesPerRow * height), Int32.bitwiseOr(BufferUsage.COPY_DST, BufferUsage.MAP_READ));
        let encoder = gpu.createCommandEncoder("fge frame read");
        encoder.copyTextureToBuffer(Array.get(0, frameTexture), 0, 0, 0, width, height, readback, 0i64, bytesPerRow);
        gpu.submit(encoder.finish());
        let padded = ByteBuffer.allocateDirect(bytesPerRow * height);
        gpu.readBuffer(readback, 0i64, bytesPerRow * height, padded);
        readback.destroy();
        discard buf.clear();
        copyRowsFlipped(padded, bytesPerRow, buf, width * 4, height, 0)
    }

    // WhyNot: 上の行から写さない — GlOffscreen.readRgba が下の行から返し、比べと動画の書き出し（ffmpeg の vflip）がそれを前提にしている。
    def copyRowsFlipped(src: ByteBuffer, srcRowBytes: Int32, dst: ByteBuffer, rowBytesOut: Int32, height: Int32, row: Int32): Unit \ IO =
        if (row >= height) ()
        else {
            discard dst.put(row * rowBytesOut, src, (height - 1 - row) * srcRowBytes, rowBytesOut);
            copyRowsFlipped(src, srcRowBytes, dst, rowBytesOut, height, row + 1)
        }

    /// 中間の texture を width × height で作り直す（同じなら何もしない）。
    pub def resize(paint: Paint, width: Int32, height: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {presentGroup = presentGroup | _} = bindingsOf(paint);
        let {frameSize = frameSize, frameTexture = frameTexture | _} = frameStateOf(paint);
        if (Array.get(0, frameSize) == width and Array.get(1, frameSize) == height) ()
        else {
            flushPending(paint);
            Array.get(0, frameTexture).destroy();
            Option.forEach(g -> g.release(), Ref.get(presentGroup));
            Ref.put(None, presentGroup);
            Array.put(createFrameTexture(gpu, width, height), 0, frameTexture);
            Array.put(width, 0, frameSize);
            Array.put(height, 1, frameSize)
        }
    }

    // ── 診断 ──

    def noteDiagnostics(paint: Paint, f: FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics): Unit \ IO =
        let {diagnosticsRef = diagnosticsRef | _} = diagnosticsOf(paint);
        DiagnosticsCollector.note(diagnosticsRef, f)

    /// 画面へ出すのに掛かった時間（getCurrentTexture から present まで）を診断の swap に足す。
    /// WebGPU は GPU の終わりをここ（present の中の queue.submit と次の絵の待ち）で待つので、GL の swap と同じ意味になる。
    pub def noteSwap(paint: Paint, swapNs: Int64): Unit \ IO =
        noteDiagnostics(paint, addSwap(swapNs))

    def addSwap(swapNs: Int64): FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics =
        d -> { swapNs = d#swapNs + swapNs | d }

    def addGlyphs(n: Int32): FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics =
        d -> { glyphsAdded = d#glyphsAdded + n | d }

    def addTextureUpload(name: String): FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics =
        d -> { textureUploads = name :: d#textureUploads | d }

    def addSubmit(submitNs: Int64, drawItems: Int32): FrameDiagnostics.Diagnostics -> FrameDiagnostics.Diagnostics =
        d -> { submitNs = d#submitNs + submitNs, drawItems = d#drawItems + drawItems | d }

    // WhyNot: liveShaders を数えない — WebGPU の 2D は pipeline を作った数と消した数を持っていない。
    pub def consumeDiagnostics(paint: Paint): FrameDiagnostics.Diagnostics \ IO =
        let PaintData.PaintData({scenes3d = scenes3d | _}) = paint;
        let {diagnosticsRef = diagnosticsRef, drawCounts = drawCounts | _} = diagnosticsOf(paint);
        let draw2d = RenderDrawCounts.take(drawCounts);
        DiagnosticsCollector.take(diagnosticsRef, draw2d, (scenes3d#takeCounts)(), 0)

    // ── handler ──

    /// 起動の後に出た字を fonts#grow で足す（GL と同じ数え方で glyphsAdded）。足せずに残った字（ブラウザの書き出しのアトラス・
    /// フォントに無い字・アトラスが満杯）があれば、まだ描かない物として数える。
    def ensureGlyphsIn(paint: Paint, fonts: RenderPaint.Fonts, textureName: String, codepoints: Set[Int32]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Set.isEmpty(codepoints)) ()
        else {
            RenderPaint.ensureGlyphs(fonts, textureName, codepoints);
            noteDiagnostics(paint, addGlyphs(Set.size(codepoints)));
            let grown = Ref.get(fonts#atlases) |> Map.findLeft((_, a) -> a#textureName == textureName) |> Option.map(snd);
            let left = grown |> Option.map(a -> Set.filter(cp -> not Map.memberOf(cp, a#glyphs), codepoints)) |> Option.getWithDefault(codepoints);
            if (Set.isEmpty(left)) () else skip(paint, "起動の後に足せなかった字（${textureName}）")
        }
    }

    /// GPU の資源を paint の登録簿で受ける。fonts = 名前 → アトラス（getFontAtlas の元。起動の後に出た字は fonts#grow で足す）。
    pub def handleGpuResources(paint: Paint, fonts: RenderPaint.Fonts, f: Unit -> a \ ef): a \ (ef - Platform.GpuResources) + IO =
        let uploads = webGpuUploads(paint);
        let tables = textureTables(paint);
        run f() with handler Platform.GpuResources {
            def initTileBuffer(instances, k) = k(initTileBufferOf(paint, instances))
            def updateTileBuffer(vaoId, instances, k) = k(updateTileBufferOf(paint, vaoId, instances))
            def ensureTexture(name, key, width, height, argb, k) = {
                ensureTextureIn(paint, uploads, tables, name, key, width, height, argb);
                k(())
            }
            def dropTexture(name, k) = {
                TextureTable.dropTexture(uploads, tables, name);
                k(())
            }
            def ensureGlyphs(textureName, codepoints, k) = {
                ensureGlyphsIn(paint, fonts, textureName, codepoints);
                k(())
            }
            def getFontAtlas(name, k) = k(RenderPaint.fontAtlas(fonts, name))
            def getTextureInfo(name, k) = k(textureInfoOf(paint, name))
            def buildProgram(spec, k) = k(buildProgramOf(paint, spec))
        }

    // WhyNot: 次の 5 つを handler の中に書かない — handler の def は a と ef で多相で、Paint の大きなレコードの型を式ごとに作り直す。
    def initTileBufferOf(paint: Paint, instances: List[GameEngine.TileInstance]): (GpuHandle.TileVao, Int32) \ IO =
        let {tiles = tiles | _} = buffersOf(paint);
        TileTable.init(VertexBuffers.webGpuTileAllocator(paint), tiles, instances)

    def updateTileBufferOf(paint: Paint, vaoId: GpuHandle.TileVao, instances: List[GameEngine.TileInstance]): (GpuHandle.TileVao, Int32) \ IO =
        let {tiles = tiles | _} = buffersOf(paint);
        TileTable.update(VertexBuffers.webGpuTileAllocator(paint), tiles, vaoId, instances)

    def ensureTextureIn(paint: Paint, uploads: TextureTable.Uploads, tables: TextureTable.Tables, name: String, key: String,
                        width: Int32, height: Int32, argb: Vector[Int32]): Unit \ IO =
        TextureTable.ensureTexture(uploads, tables, () -> noteDiagnostics(paint, addTextureUpload(name)), name, key, width, height, argb)

    def textureInfoOf(paint: Paint, name: String): Option[RenderAsset.TextureInfo] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {registryRef = registryRef | _} = texturesOf(paint);
        TextureTable.ensureRadialBuiltins(webGpuUploads(paint), textureTables(paint), () -> TextureTable.isRadialBuiltinName(name));
        Map.get(name, Ref.get(registryRef))
    }

    def buildProgramOf(paint: Paint, spec: ShaderDoc.Spec): GpuHandle.ShaderProgram \ IO =
        let {surfaces = surfaces | _} = buffersOf(paint);
        GpuHandle.wrapShaderProgram(WebGpuSurfaces.buildProgram(surfaces, spec))

    /// 2D の描き物の列を paint で描く。onScreen = 画面（Pass の外）へ描いた時に、描き始めと描き終わりの時刻（System.nanoTime）と、
    /// そのコマの 2D の draw call の数を読む口（FrameStats が行を出す時だけ読む）を受け取る。
    pub def handleDraw2d(paint: Paint, onScreen: (Int64, Int64, Unit -> FrameDiagnostics.Draw2dCounts \ IO) -> Unit \ fx,
                         f: Unit -> a \ ef): a \ (ef - Platform.Draw2d) + fx + IO =
        run f() with handler Platform.Draw2d {
            def renderCommands(sprites, tileMaps, polygons, staticLayers, k) = {
                let (toScreen, paintFrom, paintTo) = timedSubmitFrame(paint, sprites, tileMaps, polygons, staticLayers);
                if (toScreen) onScreen(paintFrom, paintTo, () -> lastDraw2dCounts(paint)) else ();
                k(())
            }
            def drawSurface(cmd, k) = {
                queueSurface(paint, cmd);
                k(())
            }
            def drawMultiMesh2d(cmd, k) = {
                queueMultiMesh2d(paint, cmd);
                k(())
            }
            def fillLetterbox(texture, k) = {
                queueLetterbox(paint, texture);
                k(())
            }
        }

    /// submitFrame を時刻で挟み、診断の submit の時間と描き物の数に足す。返すのは (画面へ描いたか, 描き始め, 描き終わり)。
    // WhyNot: handler の中に書かない — handleDraw2d は a・ef・fx で多相で、Paint と Diagnostics の大きなレコードの型を式ごとに作り直す。
    def timedSubmitFrame(paint: Paint, sprites: List[RenderType.Drawable], tileMaps: List[RenderType.TileMapRenderCmd],
                         polygons: List[RenderType.PolygonCmd], staticLayers: List[GameEngine.StaticLayerCmd]): (Bool, Int64, Int64) \ IO =
        let groups = pendingMultiMeshCount(paint);
        let paintFrom = System.nanoTime();
        let toScreen = submitFrame(paint, sprites, tileMaps, polygons, staticLayers);
        let paintTo = System.nanoTime();
        noteDiagnostics(paint, addSubmit(paintTo - paintFrom, List.length(sprites) + groups));
        (toScreen, paintFrom, paintTo)

    def queueSurface(paint: Paint, cmd: DrawCmd.SurfaceRenderCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {pendingSurfaces = pendingSurfaces | _} = frameStateOf(paint);
        Array.put(cmd :: Array.get(0, pendingSurfaces), 0, pendingSurfaces)
    }

    def queueMultiMesh2d(paint: Paint, cmd: DrawCmd.MultiMesh2dRenderCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {pendingMultiMeshes = pendingMultiMeshes | _} = frameStateOf(paint);
        Array.put(cmd :: Array.get(0, pendingMultiMeshes), 0, pendingMultiMeshes)
    }

    /// 次の submitFrame が取り出す群れの数（noteFrame の drawItems。群れ 1 つは Sprite 1 個と同じ 1 と数える）。
    def pendingMultiMeshCount(paint: Paint): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {pendingMultiMeshes = pendingMultiMeshes | _} = frameStateOf(paint);
        List.length(Array.get(0, pendingMultiMeshes))
    }

    def queueLetterbox(paint: Paint, texture: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {pendingLetterbox = pendingLetterbox | _} = frameStateOf(paint);
        Array.put(Some(texture), 0, pendingLetterbox)
    }

    /// 3D の場面は溜めて、次の renderCommands で 2D の pass の前に描き、2D の並びに z の位置で貼る（Render3d.WebGpuRenderer・WebGpuRows）。
    /// 先に上げる物の宣言は、ahead なら その場で 3D の描き手に上げさせる（Scenes.preload）。偽なら何もせず済んだ進み具合を返す（撮る文脈で偽にする）。
    pub def handleDraw3d(ahead: Bool, paint: Paint, f: Unit -> a \ ef): a \ (ef - Platform.Draw3d) + IO =
        handleDraw3dWith(ahead, ahead, paint, f)

    /// handleDraw3d の、最初のコマの前の先作り（preload3dWithin）だけを aheadBeforeLoop で別に決める版（PaintHandlers.handleDraw3dWith と同じ）。
    pub def handleDraw3dWith(ahead: Bool, aheadBeforeLoop: Bool, paint: Paint, f: Unit -> a \ ef): a \ (ef - Platform.Draw3d) + IO =
        run f() with handler Platform.Draw3d {
            def drawScene3d(cmd, k) = {
                queueScene3d(paint, cmd);
                k(())
            }
            def preload3d(cmd, k) = if (ahead) k(Scenes.preload(paint, cmd)) else k(Scene3d.noPreload())
            def preload3dWithin(cmd, budgetMs, k) = if (aheadBeforeLoop) k(Scenes.preloadWithin(paint, cmd, budgetMs)) else k(Scene3d.noPreload())
        }

    def queueScene3d(paint: Paint, cmd: Scene3d.RenderCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {pendingScenes = pendingScenes | _} = frameStateOf(paint);
        Array.put(cmd :: Array.get(0, pendingScenes), 0, pendingScenes)
    }

    /// 1 コマごとの描く側の診断を paint で集める。
    pub def handleDiagnostics(paint: Paint, f: Unit -> a \ ef): a \ (ef - Platform.Diagnostics) + IO =
        run f() with handler Platform.Diagnostics {
            def setDiagnosticsEnabled(on, k) = {
                setDiagnosticsEnabled(paint, on);
                k(())
            }
            def consumeDiagnostics(k) = k(consumeDiagnostics(paint))
        }

    pub def setDiagnosticsEnabled(paint: Paint, on: Bool): Unit \ IO =
        let PaintData.PaintData({gpuTimer = gpuTimer, scenes3d = scenes3d | _}) = paint;
        let {diagnosticsRef = diagnosticsRef | _} = diagnosticsOf(paint);
        DiagnosticsCollector.setEnabled(diagnosticsRef, on);
        (scenes3d#setDiagnostics)(on);
        WebGpuTimer.setOn(gpuTimer, on)

    /// Pass の切り替えを paint で受ける。
    pub def handleTarget(paint: Paint, f: Unit -> a \ ef): a \ (ef - RenderTarget.Target) + IO =
        run f() with handler RenderTarget.Target {
            def beginTarget(spec, k) = {
                Targets.beginTarget(paint, spec);
                k(())
            }
            def endTarget(k) = {
                Targets.endTarget(paint);
                k(())
            }
            def pixelScale(k) = k(Targets.pixelScaleOf(paint))
        }
}
