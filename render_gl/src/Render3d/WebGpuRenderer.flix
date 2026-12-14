// Render3d.WebGpuRenderer — 3D の場面を WebGPU で描く所（WebGPU の backend の 3D の分）。2D の描き手（RenderPaint.Internal.WebGpuPaint）が 1 つ持つ。
// 1 回の renderCommands で、2D の pass を開く前に prepare が場面ごとに自分の texture（色と深度。標本つきなら resolve まで）へ描き、
// 2D の並びの z の位置で 2D の描き手がその texture を貼る（plans/engine-webgpu.md の 5.4）。計画（Render3d.ScenePlan）と行（Render3d.SceneList）は GL と同じ物を使い、
// 行を流すのは Render3d.WebGpuRows・材質の program と絵と値は Render3d.WebGpuMaterials。式は GL と同じ WGSL（Render3dWgsl と ShaderGen.Wgsl.compile3d）。
// 描くのは不透明の頂点の色の物と、材質の物（Render3d.WebGpuMaterials.isDrawable の版。半透明の物は計画が並べた行の順に、深度を書かずに α で重ねる）と、
// そのどちらも骨つきの物（姿勢は group 2 の storage）と
// 光（点光源・スポット・太陽・環境光・hemisphere・かすみ）と、スポットと太陽の影（Render3d.WebGpuShadows）と、lightmap（材質の group 1）と、空（Render3d.WebGpuSky）と、
// ビルボード（Render3d.WebGpuBillboards・行の順で不透明の行と半透明の行の間）と、
// 奥行きの書き出し（Output.Depth の場面の形の灰色）と、環境マップ（metallic と roughness を持つ材質の映り込みと、景色を背景に描く場面の空。場面の group 0 の binding 3）。
// alpha to coverage の材質は描かずに回数を host へ数えさせる（GL が「使えない」と答えた材質と同じく頂点の色か形で描く）。3D の診断の数（Render3d.Counts）も GL と同じ欄で数える。
// 場面は、影の地図の pass（Render3d.ShadowMaps.ShadowPass）を先に積み、計画の pass（Render3d.ScenePlan.ScenePassSpec）ごとの行の列（Render3d.SceneList.ScenePasses）で描き、pass の種類で frag を替える。
// WhyNot: 兄弟（Render3d.GlRows など）と同じく pub を外さない — 呼び手の RenderPaint.Internal.WebGpuPaint は Render3d の子孫でなく、pub でない子の mod には届かない
//   （親の Render3d が pub でないので、別のパッケージのゲームからは見えない）。
pub mod Render3d.WebGpuRenderer {
    use Render3d.WebGpuRenderer.Internal.Lifecycle.{createFrom, releaseBindings, releaseParts, releasePrograms, releaseStores}
    use Render3d.WebGpuRenderer.Internal.SceneGroup.{clearOf, sceneGroupOf}
    use Render3d.WebGpuRenderer.Internal.Encode.{drawShadowBillboardRow, drawShadowBillboardRowFrom, encodeScene}
    use Render3d.WebGpuRenderer.Internal.Upload.{isWrittenNow, numberInstances, packPoses, sendInstances, sendPoses}
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.CommandEncoder
    import fge.webgpu.RenderPassDesc
    import fge.webgpu.RenderPipeline
    import fge.webgpu.Sampler
    import fge.webgpu.ShaderModule
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureView
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.lang.Object
    use Render3d.{MeshDraw, PixelBox, TextureSlot, TextureSource, clipBox, sceneRect}
    use Render3d.ProgramKey.{Group0Binding, ShaderVariant, passVariantOf}
    use Render3d.Batch.{SpanBatch}
    use Render3d.ScenePlan.{Group, GroupedScene, MaterialRequest, PlanCaps, Planner, ScenePassSpec, ScenePlan, groupScenesWith, planScenes}
    use Render3d.SceneList.{SceneList, ScenePasses, sourceOf}
    use Render3d.Counts.{Phase, countInstances, noteMaterialBuild, timed}
    use Render3d.MeshTable
    use Render3d.SceneList.{firstBillboardRowOf, firstBlendedRowOf, missingBillboardTexturesOf}
    use Render3d.WebGpuBillboards
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuMaterials.{ValuesBinding}
    use Render3d.WebGpuRows.{MeshStore, countRowsOf, meshAllocator, uploadRows}
    use Render3d.StaticRows
    use Render3d.WebGpuStatic
    use Render3d.WebGpuStatic.{Carried}
    use Render3d.ShadowMaps.{ShadowMapUse, ShadowPass}
    use Render3d.WebGpuShadows
    use Render3d.WebGpuSky
    use Render3d.WebGpuRenderer.Preloader
    use Render3d.WebGpuRenderer.Uniforms

    /// 場面 1 つの描き先と、その場面の値の buffer と bind group（2D の描き手の描き先の鍵とそのコマの場面の番号ごとに 1 つ・大きさか形式か標本が変われば作り直す）。
    /// color = 貼る時に読む 1 標本の texture・msaa = 標本つきの描き先（標本 1 なら None）・depth = 深度（DEPTH24_PLUS）・
    /// sceneValues = Render3dWgsl の R3dScene・camera = R3dCamera・sceneGroup = group 0・paste = 貼る矩形（WebGpuShader.sceneWgsl の Paste）・pasteGroup = 貼る形の group 1・
    /// lightValues = 変種の場面の R3dLight（Render3dWgsl.variantDeclarations。既定の場面は読まない）・copy = 不透明の写しの作業の絵（写しを読む材質のある場面が初めて写す時に作る）。
    type alias SceneTarget = {
        width = Int32, height = Int32, format = RenderTarget.Format, samples = Int32,
        color = Texture, msaa = Option[Texture], depth = Texture,
        sceneValues = Buffer, camera = Buffer, sceneGroup = BindGroup, paste = Buffer, pasteGroup = BindGroup, lightValues = Buffer, aoValues = Buffer,
        copy = Ref[Option[Render3d.WebGpuScreenPasses.OpaqueCopyTargets], Static]
    }

    /// 2D の描き手から借りる物。encoder = 今のコマの encoder・notePass = encoder に pass を 1 つ積んだと知らせる・
    /// flush = 積んだ pass があれば submit する（submit したら afterSubmit が呼ばれる）・skip(種類, 回数) = 描かずに飛ばした物を種類ごとに数える・
    /// textureOf = 2D の絵の登録（材質が名前で読む全体の登録の絵）・textureById = 登録の絵の番号 → 2D の描き手の texture・
    /// groupById = 登録の絵の番号 → 2D の描き手がその絵を読む group（絵と sampler・ビルボードが group 1 に借りる）・stamp(desc, 名前) = 開く pass の GPU の時間を区間として測る。
    pub type alias Host = {
        encoder = Unit -> CommandEncoder \ IO, notePass = Unit -> Unit \ IO, flush = Unit -> Unit \ IO, skip = (String, Int32) -> Unit \ IO,
        textureOf = String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, textureById = Int32 -> Option[Texture] \ IO,
        groupById = Int32 -> Option[BindGroup] \ IO, stamp = (RenderPassDesc, String) -> Unit \ IO
    }

    /// 場面を描く描き先。key = 2D の描き手の描き先の鍵（画面は 0）・format・samples = 2D の pass の形式と標本（WebGPU の描き先の標本は 1 か 4）・
    /// viewport = 描き先の中の design 領域（GL の左下が原点）と倍率・height = 描き先の高さ（画素）。
    pub type alias Dest = { key = Int32, format = RenderTarget.Format, samples = Int32, viewport = Scene3dRenderer.Viewport, height = Int32 }

    /// 場面 1 つを貼る物。group = 貼る形の group 1・scissor = 貼る矩形 ∩ clip ∩ design 領域（描き先の左上が原点の x・y・幅・高さ）・
    /// key = 描き先の鍵（貼った時に notePasted へ渡す）。
    pub type alias Paste = { group = BindGroup, scissor = (Int32, Int32, Int32, Int32), key = (Int32, Int32) }

    /// prepare の答え（i 番目 = 番号 i の場面を貼る物。描く物の無い場面は None）。
    pub type alias Prepared = Vector[Option[Paste]]

    /// 2D の描き手（RenderPaint.Internal.WebGpuPaint）が持つ 3D の描き手（関数の組）。場面を描かない物は none。
    /// 欄はこの mod の同じ名前の関数と同じ役（prepare・preload・notePasted・afterSubmit・endFrame・takeCounts・release）。
    // WhyNot: 2D の描き手に Renderer を直に持たせない — 3D を描かないゲームのブラウザ版の wasm にも、この mod と計画（Render3d.ScenePlan）と式の組み立てが全部入る。
    pub type alias Scenes = {
        directDepth = (Host, Dest, Scene3d.RenderCmd, Texture) -> Bool \ IO,
        prepare = (Host, Dest, List[Scene3d.RenderCmd]) -> Prepared \ IO,
        preload = (Host, Scene3d.PreloadCmd) -> Scene3d.PreloadProgress \ IO,
        preloadWithin = (Host, Scene3d.PreloadCmd, Int32) -> Scene3d.PreloadProgress \ IO,
        notePasted = Paste -> Unit \ IO,
        afterSubmit = Unit -> Unit \ IO,
        endFrame = Unit -> Unit \ IO,
        takeCounts = Unit -> FrameDiagnostics.Scene3dCounts \ IO,
        setDiagnostics = Bool -> Unit \ IO,
        release = Unit -> Unit \ IO
    }

    /// 3D の場面の描き手を device の上に作る（create の答えを Scenes に包む）。
    pub def makeScenes(gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout): Scenes \ IO =
        scenesOf(create(gpu, pasteLayout, imageLayout))

    /// makeScenes の、project.json の絵の置き場の上限（scene3dTextureBudgetMB・Count。GL の Render3d.makeRendererWith と同じ値）を使う版。
    pub def makeScenesFor(config: GameEngine.EngineConfig, gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout): Scenes \ IO =
        scenesOf(createFrom(gpu, pasteLayout, imageLayout, ValuesBinding.Uniform, Render3d.ShaderLibrary.recordingFromEnv(Render3dShaders.makeRuntimeProvider()),
                            textureBudgetOf(config), Some(Render3d.Internal.SimulationHooks.webGpu(gpu))))

    /// makeScenesFor の、窓なしの描き出し用（1 コマごとに太陽の影の向きの持ち越しを忘れる。描いた順に関わらず 1 場面ずつ描いた時と同じ画になる）。
    pub def makeScenesForOneShot(config: GameEngine.EngineConfig, gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout): Scenes \ IO =
        let r = createFrom(gpu, pasteLayout, imageLayout, ValuesBinding.Uniform, Render3d.ShaderLibrary.recordingFromEnv(Render3dShaders.makeRuntimeProvider()),
                           textureBudgetOf(config), Some(Render3d.Internal.SimulationHooks.webGpu(gpu)));
        let RendererData.RendererData({planner = planner | _}) = r;
        let scenes = scenesOf(r);
        { endFrame = () -> { scenes#endFrame(); Render3d.ScenePlan.forgetSunDirections(planner) } | scenes }

    /// config の 2 つのキーから場面の絵の置き場の上限を組む（GL の Render3d.fresh と同じく、どちらも 1 以上）。
    def textureBudgetOf(config: GameEngine.EngineConfig): Render3d.Material.Budget =
        let b = Render3d.textureBudgetOf(config);
        { count = Int32.max(1, b#count), size = Int32.toInt64(Int32.max(1, b#megabytes)) * 1048576i64 }

    /// project.json を読まない時（テスト）の絵の置き場の上限（GameEngine の既定）。
    def defaultTextureBudget(): Render3d.Material.Budget =
        { count = GameEngine.defaultScene3dTextureBudgetCount(), size = Int32.toInt64(GameEngine.defaultScene3dTextureBudgetMB()) * 1048576i64 }

    /// makeScenesFor の、機種の側に持つ絵（Texture3d.Source.PlatformImage）を copy で GPU へ写す版（ブラウザの頁）。
    /// シェーダーの字は provider（書き出しの時に作った表）から引き、記録しない。
    pub def makeScenesWithPlatformImages(config: GameEngine.EngineConfig, images: WebGpuMaterials.PlatformImages, provider: Render3d.ShaderSourceProvider,
                                         gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout): Scenes \ IO =
        let r = createFrom(gpu, pasteLayout, imageLayout, ValuesBinding.Uniform, Render3d.ShaderLibrary.withoutRecording(provider), textureBudgetOf(config), None);
        let RendererData.RendererData({materials = materials | _}) = r;
        WebGpuMaterials.setPlatformImages(images, materials);
        scenesOf(r)

    /// r を Scenes に包む。
    pub def scenesOf(r: Renderer): Scenes =
        { prepare = (host, dest, cmds) -> prepare(r, host, dest, cmds), preload = (host, cmd) -> preload(r, host, cmd),
          preloadWithin = (host, cmd, budgetMs) -> preloadWithin(r, host, cmd, budgetMs),
          directDepth = (host, dest, cmd, texture) -> Option.nonEmpty(depthFromColorAll(r, host, dest, cmd :: Nil, Some(texture))),
          notePasted = paste -> notePasted(r, paste),
          afterSubmit = () -> afterSubmit(r), endFrame = () -> endFrame(r), takeCounts = () -> takeCounts(r),
          setDiagnostics = on -> setDiagnostics(r, on), release = () -> release(r) }

    /// 場面を描かない描き手（どの場面も貼る物なし・数は 0）。
    pub def none(): Scenes =
        { prepare = (_, _, cmds) -> List.toVector(List.map(_ -> (None: Option[Paste]), cmds)), preload = (_, _) -> Scene3d.noPreload(),
          preloadWithin = (_, _, _) -> Scene3d.noPreload(),
          directDepth = (_, _, _, _) -> false,
          notePasted = _ -> (),
          afterSubmit = () -> (), endFrame = () -> (), takeCounts = () -> FrameDiagnostics.emptyScene3dCounts(),
          setDiagnostics = _ -> (), release = () -> () }

    /// 描き手の状態。役目ごとの欄の束（ProgramFields・BindingFields・FrameStateFields・StagingFields・StoreFields）と、どの def も読む欄。
    /// counts = 3D の診断の数・gen = 画面のコマの世代（endFrame で進む）・shaders = シェーダーの字の引き元・
    /// simulations = 見た目の仕事の受け口（Render3d.WebGpuRenderer.Simulations・無ければ群れを描かない）。
    // WhyNot: 約 50 欄を平らに並べない — RendererData を開く def のどれもが 50 欄の record の型を組み直し、render_gl のテストのコンパイルで Typer が重くなる。束を enum で包むと 11 欄になる。
    enum RendererData {
        case RendererData({
            gpu = WebGpu,
            textureBudget = Render3d.Material.Budget,
            planner = Planner,
            counts = Render3d.Counts.Holders,
            gen = Array[Int64, Static],
            materials = WebGpuMaterials.Materials,
            shaders = Render3d.ShaderLibrary.ShaderSources,
            simulations = Option[Render3d.WebGpuRenderer.Simulations.Slots],
            programs = ProgramsOf,
            bindings = BindingsOf,
            frameState = FrameStateOf,
            staging = StagingOf,
            stores = StoresOf
        })
    }

    /// shader module と pipeline。vertexModule と skinnedModule = 頂点の色の頂点シェーダー（骨の無い版と骨つきの版）・
    /// variantFragments = 変種の鍵（Render3d.ProgramKey.variantKeyOf）→ 頂点の色の frag・pipelines = LitPipelineKey → 頂点の色の pipeline・depthModule = 奥行きの書き出しの frag。
    type alias ProgramFields = {
        vertexModule = ShaderModule,
        skinnedModule = ShaderModule,
        psxVertexModules = Ref[Map[Bool, Option[ShaderModule]], Static],
        fragmentModule = ShaderModule,
        depthModule = ShaderModule,
        variantFragments = Ref[Map[String, Option[ShaderModule]], Static],
        pipelines = Ref[Map[LitPipelineSlot, RenderPipeline], Static]
    }

    enum ProgramsOf(ProgramFields)

    /// layout と、代わりに付ける物。poseLayout = group 2（姿勢）の layout・
    /// emptyLayout と emptyGroup = 骨つきの頂点の色の pipeline の group 1（材質を読まない版で、group 2 の前を埋める）・
    /// variantLayouts = 変種の場面の group 0 の layout（layoutCodeOf の番号 → sceneLayout に変種の binding を足した物。初めて要る時に作る）・
    /// blankDepth と blankDepthArray と blankImage = 影の地図（blankDepthArray は点光源の影の 2d-array）と環境マップの代わり（影は場面の値が切るので読まれない・環境マップは絵が見つからない時に透明な黒として読む）。
    type alias BindingFields = {
        sceneLayout = BindGroupLayout,
        variantLayouts = Ref[Map[Int32, BindGroupLayout], Static],
        pasteLayout = BindGroupLayout,
        floatPasteLayout = BindGroupLayout,
        poseLayout = BindGroupLayout,
        emptyLayout = BindGroupLayout,
        emptyGroup = BindGroup,
        blankDepth = Texture,
        blankDepthArray = Texture,
        blankImage = Texture,
        environmentSampler = Sampler
    }

    enum BindingsOf(BindingFields)

    /// 今の encoder（submit まで）の間の控え。written = 値を書いたか、貼る pass を積んだ描き先の鍵・instances = 1 体ごとの値の buffer（頂点の buffer の 1 番）・
    /// instanceUsed = 今の encoder で使ったそのバイト数・poses = 姿勢の storage の buffer・posesUsed = 今の encoder で使ったそのバイト数・
    /// poseGroups = 今の encoder の group 2（submit の後に手放す）・epoch = submit の数（姿勢をこの encoder で書いたかを見る）・
    /// sceneGroups = 影の地図か環境マップを読む場面の group 0 の控え（描き先と読む絵が同じなら使い回し、コマの間に使わなかった物を手放す）。
    type alias FrameStateFields = {
        written = Ref[Set[(Int32, Int32)], Static],
        instances = Array[Buffer, Static],
        visibility = Render3d.WebGpuRenderer.Internal.Visibility.State,
        instanceUsed = Array[Int32, Static],
        poses = Array[Buffer, Static],
        posesUsed = Array[Int32, Static],
        poseGroups = Ref[List[BindGroup], Static],
        epoch = Array[Int64, Static],
        sceneGroups = Ref[List[SceneGroup], Static]
    }

    enum FrameStateOf(FrameStateFields)

    /// 毎回作らずに使い回す CPU の入れ物（staging buffer）。cpuLight = R3dLight を詰める入れ物・sceneOffsets と lightOffsets = R3dScene・R3dLight の欄の位置・
    /// sceneBytes と lightBytes = その struct のバイト数（どれも欄の表だけで決まるので作る時に 1 回求める）・
    /// cpuInstances と cpuPoses は足りなければ倍に作り直す・multiCarry = 続けて描く MultiMesh の詰めた並びの控え（Render3d.InstanceValues.MultiCarry）。
    type alias StagingFields = {
        cpuLight = ByteBuffer,
        sceneOffsets = Map[Render3d.UniformLayout.SceneField, Int32],
        lightOffsets = Map[Render3d.UniformLayout.LightField, Int32],
        sceneBytes = Int32,
        lightBytes = Int32,
        cpuScene = ByteBuffer,
        cpuCamera = ByteBuffer,
        cpuPaste = ByteBuffer,
        cpuInstances = Array[ByteBuffer, Static],
        multiSpare = Array[ByteBuffer, Static], multiBytes = Array[Int32, Static],
        stream = Render3d.InstanceValues.Stream, synced = Array[Int64, Static],
        cpuPoses = Array[ByteBuffer, Static],
        scratch = Array[Float32, Static],
        multiCarry = Render3d.InstanceValues.MultiCarry
    }

    enum StagingOf(StagingFields)

    /// 形・描き先・部分の描き手の表。shadows = 影の地図の描き先と pass・preloaded = 先に上げた物の控え・statics = 持ち越す集まりの控え。
    type alias StoreFields = {
        meshes = MeshTable.Table,
        meshStore = MeshStore,
        layouts = Render3d.MaterialValues.Layouts,
        targets = Render3d.SceneTargets.Table[(Int32, Int32), SceneTarget],
        screen = Render3d.WebGpuScreenPasses.ScreenPasses,
        shadows = WebGpuShadows.Shadows,
        sky = WebGpuSky.Sky,
        billboards = WebGpuBillboards.Billboards,
        preloaded = Ref[Preloaded, Static],
        statics = WebGpuStatic.StaticCache
    }

    enum StoresOf(StoreFields)

    def programsOf(r: Renderer): ProgramFields = match r { case RendererData.RendererData({programs = ProgramsOf.ProgramsOf(x) | _}) => x }

    def bindingsOf(r: Renderer): BindingFields = match r { case RendererData.RendererData({bindings = BindingsOf.BindingsOf(x) | _}) => x }

    def frameStateOf(r: Renderer): FrameStateFields = match r { case RendererData.RendererData({frameState = FrameStateOf.FrameStateOf(x) | _}) => x }

    def stagingOf(r: Renderer): StagingFields = match r { case RendererData.RendererData({staging = StagingOf.StagingOf(x) | _}) => x }

    def storesOf(r: Renderer): StoreFields = match r { case RendererData.RendererData({stores = StoresOf.StoresOf(x) | _}) => x }

    pub type alias Renderer = RendererData

    /// 1 体ごとの値の buffer の始めの大きさ（体の数）。
    def initialInstances(): Int32 = 1024

    /// 姿勢の buffer の始めの大きさ（バイト）。
    def initialPoseBytes(): Int32 = 65536

    /// 1 回の prepare の姿勢の行の数の上限（計画へ渡す）。姿勢の予算（poseBudgetBytes）を、ジョイントが一番多い行（Skin3d.maxJoints() 本の mat4）で割った数。
    // WhyNot: device の maxStorageBufferBindingSize から求めない — 予算の 64 MiB はスマホ（12.24 の S24 Ultra の 128 MiB）の内で、core の最低保証（128 MiB）の内でもある。
    def poseRowLimit(): Int32 = poseBudgetBytes() / (Skin3d.maxJoints() * 64)

    /// 1 回の prepare の姿勢に使ってよいバイト数。
    def poseBudgetBytes(): Int32 = 64 * 1048576

    /// storage の binding の位置のそろえ（core の minStorageBufferOffsetAlignment の上限）。
    def storageAlignBytes(): Int32 = 256

    /// device の上に shader module・layout・代わりの絵・1 体ごとの値の buffer を作る。pasteLayout = 貼る形の group 1（WebGpuPipelines の持ち物）・
    /// imageLayout = 2D の描き手の絵の group の layout（ビルボードの group 1・2D の描き手の持ち物）。材質の値は uniform の区画で読む（12.28）。
    pub def create(gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout): Renderer \ IO = createWith(gpu, pasteLayout, imageLayout, ValuesBinding.Uniform)

    /// create の、材質の値の binding の形を選ぶ版（uniform と storage の比べ・bench/webgpu_v2）。シェーダーの字はその場で木から作る
    /// （環境変数 FLIX_GE_SHADER_VARIANTS があれば使った鍵を記録する）。
    pub def createWith(gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout, binding: ValuesBinding): Renderer \ IO =
        createFrom(gpu, pasteLayout, imageLayout, binding, Render3d.ShaderLibrary.recordingFromEnv(Render3dShaders.makeRuntimeProvider()),
                   defaultTextureBudget(), Some(Render3d.Internal.SimulationHooks.webGpu(gpu)))

    def emptyPreloaded(): Preloaded =
        { builtKey = None, meshes = Set.empty(), textures = Set.empty(), rebuilds = Nil, pairs = Vector.empty(), settled = Set.empty(), kept = Vector.empty() }

    /// 変種 v の場面の group 0 の形の番号（足す binding の bit の和。0 = 既定。ビルボード・空も同じ場面の pass ではこの layout で作る）。
    pub def layoutCodeOf(v: ShaderVariant): Int32 =
        Render3d.ProgramKey.group0Of(v) |> Set.foldLeft((acc, b) -> acc + Render3d.WebGpuRenderer.Group0.group0Bit(b), 0)

    /// 形の番号 code の group 0 の layout（変種の物は初めて要る時に作って控える）。
    def sceneLayoutOf(r: Renderer, code: Int32): BindGroupLayout \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {sceneLayout = sceneLayout, variantLayouts = variantLayouts | _} = bindingsOf(r);
        if (code == 0) sceneLayout
        else match Map.get(code, Ref.get(variantLayouts)) {
            case Some(layout) => layout
            case None =>
                let bindings = (Group0Binding.LightBuffer :: Group0Binding.PointShadowAtlas :: Group0Binding.AoMask :: Group0Binding.BakedAtlas :: Nil)
                    |> List.filter(b -> Int32.bitwiseAnd(code, Render3d.WebGpuRenderer.Group0.group0Bit(b)) != 0) |> List.toSet;
                let layout = gpu.createBindGroupLayout(Render3d.WebGpuRenderer.Group0.sceneLayoutDesc("fge scene3d variant " + Int32.toString(code), bindings));
                Ref.put(Map.insert(code, layout, Ref.get(variantLayouts)), variantLayouts);
                layout
        }
    }

    /// 場面の描き先の深度の形式（描き先・pipeline・持ち越した集まりの bundle で同じ物）。
    def sceneDepthFormat(): TextureFormat = TextureFormat.DEPTH24_PLUS

    def directBytes(bytes: Int32): ByteBuffer \ IO = ByteBuffer.allocateDirect(Int32.max(4, bytes)).order(ByteOrder.LITTLE_ENDIAN)

    def createInstanceBuffer(gpu: WebGpu, bytes: Int32): Buffer \ IO =
        gpu.createBuffer("fge scene3d instances", Int32.toInt64(bytes), Int32.bitwiseOr(BufferUsage.STORAGE, Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)))

    def createPoseBuffer(gpu: WebGpu, bytes: Int32): Buffer \ IO =
        gpu.createBuffer("fge scene3d poses", Int32.toInt64(bytes), Int32.bitwiseOr(BufferUsage.STORAGE, BufferUsage.COPY_DST))

    /// device の上に作った物を全部手放す（pasteLayout は持ち主が手放す）。この後 r は使えない。
    pub def release(r: Renderer): Unit \ IO =
        Render3d.WebGpuRenderer.Simulations.release(r);
        releaseStores(r);
        afterSubmit(r);
        releaseParts(r);
        releasePrograms(r);
        releaseBindings(r)

    /// 場面のどれかのビルボードが、名前が isName に当たる絵を貼るか（GL の Render3d.readsTexture と同じ。2D の描き手が Pass の history の要否を決める）。
    // WhyNot: WebGpuPaint から Render3d.readsTexture を直に呼ばない — 親の Render3d は pub でない mod で、Render3d の子孫でない WebGpuPaint からは届かない（この mod の頭）。
    pub def readsTexture(isName: String -> Bool, scenes: List[Scene3d.RenderCmd]): Bool = Render3d.readsTexture(isName, scenes)

    /// 2D の描き手が encoder を submit した後に呼ぶ（1 体ごとの値の buffer と場面の値を頭から書き直せる）。
    pub def afterSubmit(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({materials = materials | _}) = r;
        let {epoch = epoch, instanceUsed = instanceUsed, poseGroups = poseGroups, posesUsed = posesUsed, written = written | _} = frameStateOf(r);
        let {screen = screen, shadows = shadows | _} = storesOf(r);
        Render3d.WebGpuRenderer.Internal.Visibility.afterSubmit(frameStateOf(r)#visibility);
        Array.put(0, 0, instanceUsed);
        Array.put(0, 0, posesUsed);
        Array.put(Array.get(0, epoch) + 1i64, 0, epoch);
        Ref.get(poseGroups) |> List.forEach(g -> g.release());
        Ref.put(Nil, poseGroups);
        WebGpuShadows.afterSubmit(shadows);
        WebGpuMaterials.afterSubmit(materials);
        Render3d.WebGpuScreenPasses.afterSubmit(screen);
        Ref.put(Set.empty(), written)
    }

    /// 前に呼んでからの 3D の数（FrameDiagnostics.Scene3dCounts）を返して 0 に戻す。
    pub def takeCounts(r: Renderer): FrameDiagnostics.Scene3dCounts \ IO =
        let RendererData.RendererData({counts = counts, planner = planner | _}) = r;
        Render3d.ScenePlan.withRemadeCounts(planner, Render3d.Counts.takeCounts(counts))

    /// 診断を集めているかを渡す（偽の間は looseBatchable など、診断を読む人のためだけの集計を止める）。
    pub def setDiagnostics(r: Renderer, on: Bool): Unit \ IO =
        let RendererData.RendererData({counts = counts | _}) = r;
        Render3d.Counts.setEnabled(counts, on)

    /// 2D の pass に paste を貼った時に呼ぶ（その描き先の値を、今の encoder の中で使い中と控える）。
    // WhyNot: prepare で書いた時の控えだけで済ませない — prepare から 2D の pass を積むまでの間に submit が入る（1 体ごとの値の buffer があふれる・
    //   2D の Stream を伸ばす）と控えが消え、同じ encoder で同じ描き先がもう一度来た時に、まだ submit していない pass の貼る矩形と場面の値を先回りして書き換える。
    //   貼るのは pass の中で、pass を閉じるまで submit は入らない。
    pub def notePasted(r: Renderer, paste: Paste): Unit \ IO = noteWritten(r, paste#key)

    /// 画面のコマを締めて submit した後に 1 回呼ぶ。頂点の上限を超えた形と、置き場の上限を超えた材質の絵（先に上げた物は後へ回す）と、
    /// しばらく描かなかった場面の描き先を捨てて、世代を進める。
    pub def endFrame(r: Renderer): Unit \ IO =
        let RendererData.RendererData({textureBudget = textureBudget | _}) = r;
        endFrameWithin(r, { vertices = Render3d.vertexBudget(), textures = textureBudget })

    /// endFrame の、形の頂点の上限 vertices と材質の絵の置き場の上限 textures を受ける版。
    def endFrameWithin(r: Renderer, limits: { vertices = Int32, textures = Render3d.Material.Budget }): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, gen = genHolder, gpu = gpu, materials = materials, planner = planner | _}) = r;
        let {sceneGroups = sceneGroups | _} = frameStateOf(r);
        let {meshes = meshes, meshStore = meshStore, preloaded = preloadedRef, shadows = shadows, statics = statics, targets = targets | _} = storesOf(r);
        let gen = Array.get(0, genHolder);
        Array.put(gen + 1i64, 0, genHolder);
        Render3d.WebGpuRenderer.Simulations.endFrame(r, gen);
        discard Render3d.SceneTargets.sweep(targets, targetAllocator(r), gen);
        let preloaded = Ref.get(preloadedRef);
        let droppedTextures = WebGpuMaterials.endFrame(materials, gen, limits#textures, preloaded#textures);
        Render3d.warnDroppedTextures(planner, droppedTextures, preloaded#textures);
        Render3d.ScenePlan.noteRemadeMaterials(planner, WebGpuMaterials.takeRemadeCount(materials)); Render3d.ScenePlan.endPlannerFrame(planner);
        discard WebGpuShadows.endFrame(shadows, gen);
        let (usedGroups, idleGroups) = List.partition(e -> Array.get(0, e#lastUsed) >= gen, Ref.get(sceneGroups));
        List.forEach(e -> e#group.release(), idleGroups);
        Ref.put(usedGroups, sceneGroups);
        let victims = MeshTable.trim(meshes, meshAllocator(gpu, meshStore), gen, limits#vertices, preloaded#meshes);
        Render3d.warnDroppedMeshes(planner, victims, preloaded#meshes);
        WebGpuStatic.endFrame(statics, gen, { meshes = MeshTable.takeDropped(meshes), textures = Render3d.TextureTable3d.takeDropped(WebGpuMaterials.texturesOf(materials)) });
        let dropped = List.length(victims);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.MeshEvictions, dropped);
        // WhyNot: 捨てる物が無いコマで知らせない — 今のコマで使う形だけで上限を超えていると、毎コマ同じ知らせが出る（GL の Render3d.Internal.Eviction.trimToBudget と同じ）。
        if (dropped == 0) ()
        else Log.warn("scene3d: メッシュの置き場が頂点 ${limits#vertices} を超えたので、古い形を ${dropped} 個捨てた")
    }

    // ── 先に上げる物（withPreload3d）──

    /// 先に上げた物の控え（GL の Render3d.PreloadState の WebGPU の分。材質の program は捨てないので控えない）。builtKey = 最後に上げた宣言の key・
    /// meshes = 上げた形の鍵（Mesh3d.contentHash）・textures = 上げた絵の置き場の鍵・rebuilds = 組み直した世代（Render3d.Preload.noteRebuild）。
    /// pairs = 先に作る集まりと場面の組・settled = 作り終えた組の番号（その組の形を meshes に足した物）・kept = 作り終えた組の控え・形・絵の lastUsed。
    type alias Preloaded = { builtKey = Option[DrawCmd.StaticKey], meshes = Set[String], textures = Set[TextureSlot], rebuilds = List[Int64],
                             pairs = Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)], settled = Set[Int32], kept = Vector[Array[Int64, Static]] }

    /// 宣言 cmd の形と絵と材質の program と pipeline を上げ、宣言の集まりをこのコマの予算まで先に作って進み具合を返す（中身は Preloader.preload）。
    pub def preload(r: Renderer, host: Host, cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress \ IO = Preloader.preload(r, host, cmd)

    /// preload の、集まりを作る予算の締めを今から budgetMs ミリ秒後に開け直してから進める版（世代は進めない・中身は Preloader.preloadWithin）。
    pub def preloadWithin(r: Renderer, host: Host, cmd: Scene3d.PreloadCmd, budgetMs: Int32): Scene3d.PreloadProgress \ IO = Preloader.preloadWithin(r, host, cmd, budgetMs)

    // ── 1 回の renderCommands ──

    /// 積んだ順の場面 cmds を、それぞれの texture へ描いて貼る物を返す（2D の pass を開く前に呼ぶ）。
    pub def prepare(r: Renderer, host: Host, dest: Dest, cmds: List[Scene3d.RenderCmd]): Prepared \ IO =
        let RendererData.RendererData({counts = counts | _}) = r;
        if (List.isEmpty(cmds)) Vector.empty()
        else match depthFromColorAll(r, host, dest, cmds, None) {
            case Some(prepared) => prepared
            case None =>
                // WhyNot: compute を影の地図の pass の後に積まない — 影の pass も群れの 1 体ごとの値を読むので、splitScenes より前に積んで宣言を印へ置き換える。
                let split = timed(counts, Phase.Split, () -> splitScenes(r, host, dest, Render3d.WebGpuRenderer.Simulations.prepareSimulations(r, host, cmds)));
                timed(counts, Phase.Draw, () -> drawScenes(r, host, dest, split, cmds))
        }

    // ── 奥行きの書き出しの場面を、このコマに描いた同じ色の場面の深度から作る ──
    //
    // PostStack のぼかし（DoF）の奥行きの場面は、色の場面と同じ instances・groups・billboards・camera で Output.Depth だけを変えた場面。
    // いつもの道では prepare（計画・姿勢・影の並び・ビルボードの詰め）を丸ごともう 1 回走らせるので、同じコマに同じ物を描いた
    // 色の場面があれば、その深度の絵から目からの距離の灰色を 1 枚の pass で作る（WebGpuScreenPasses.encodeDepthFromBuffer）。
    //
    // 絵はいつもの道とビット単位では一致しない（物の縁の画素だけが違う）:
    //   - 奥行きの場面は半分の解像度などで描かれ、いつもの道はその解像度で形をラスタライズするが、こちらは色の場面の全解像度の深度を最も近い画素で読む
    //   - 色の場面が標本つき（MSAA）なら深度は標本 0 だけを読む
    //   - 距離を深度の絵（depth24 など）の値から戻すので、frag で world から測る距離と精度が違う
    // 射影のレンズシフト（Camera3d.lensShift・行列の [2][0]・[2][1]）は距離を戻す式に入れる（OpaqueCopyPass.shiftedDistanceOf）。
    //
    // WhyNot: pub の口（「この場面の奥行きは主の場面から」の宣言）を足さない — 同じ場面かを参照と世代で推し量り、外れたら
    //   いつもの道で描くだけで、絵も速さも前と同じに戻る。推し量りが外れる場面:
    //   - ゲームが instances・groups・billboards・multiMeshes・camera の列や値を、色の場面と奥行きの場面で別々に作る（毎コマ作り直すのは
    //     両方へ同じ値を渡すなら当たる。PostStack.Internal.Passes.depthItemOf は同じ値を渡す）
    //   - 色の場面を描かないコマ・色の場面が奥行きの場面より後に描かれる（SSAO の奥行きは色の場面の前に描くので、いつもの道）
    //   - 場面の縦横比が違う・奥行きの場面が Native でない解像度・形を変える PS1 風の値（頂点の丸め・uv のゆがみ）が違う
    //   - 描き先が標本つき・GL の描き手（WebGPU だけの道）
    // WhyNot: 速い道では奥行きの場面の行や物を数えない（countRows・countInstances・skip の数） — 数は計画を立てて
    //   pass の並びを作った時の物で、それを作らないのがこの道。数える pass は 1 枚（host#notePass）で、行も物も描いていない。

    /// cmds が全部、このコマに描いた色の場面と同じ物の奥行きの書き出し（Output.Depth・Native の解像度の指定・同じ縦横比）なら、計画を立てずに
    /// 色の場面の深度から灰色を作って貼る物を返す。1 つでも当たらなければ None（いつもの道で全部描く）。
    @DontInline
    def depthFromColorAll(r: Renderer, host: Host, dest: Dest, cmds: List[Scene3d.RenderCmd], direct: Option[Texture]): Option[Prepared] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (depthFromColorOff()) None
        else {
            let RendererData.RendererData({gen = genHolder | _}) = r;
            let {screen = screen | _} = storesOf(r);
            let gen = Array.get(0, genHolder);
            let vp = dest#viewport;
            let found = cmds |> List.map(cmd -> match cmd#scene#output {
                case Scene3d.Output.Color => None
                case Scene3d.Output.Depth(d) =>
                    let rect = sceneRect(vp, cmd);
                    let scissor = clipBox(vp, rect, cmd#clip);
                    let visible = rect#width > 0 and rect#height > 0 and scissor#width > 0 and scissor#height > 0
                                  and cmd#scene#size#x > 0.0 and cmd#scene#size#y > 0.0;
                    if (not visible or not isNative(cmd#scene#resolution) or dest#samples > 1) None
                    else Render3d.WebGpuScreenPasses.drawnColorFor(screen, gen, cmd#scene, rect#width, rect#height,
                                                                   RenderPaint.Internal.WebGpuPipelines.textureFormatOf(dest#format))
                        |> Option.map(drawn -> (rect, scissor, d#near, d#range, drawn))
            });
            match (direct, found) {
            case (Some(texture), Some((rect, scissor, near, range, drawn)) :: Nil) =>
                // WhyNot: 部分描画を直結すると、矩形の外まで clear してしまう。
                let full = (0, 0, vp#width, dest#height);
                if (topLeftOf(dest#height, rect) != full or topLeftOf(dest#height, scissor) != full) None
                else {
                    let key = (dest#key, 0);
                    // WhyNot: 中間の絵を省いても同じ鍵の深度 uniform は submit 前に上書きできない。
                    if (Set.memberOf(key, Ref.get(frameStateOf(r)#written))) flushHost(r, host) else ();
                    if (Render3d.WebGpuScreenPasses.encodeDepthFromBuffer(screen, host, key, drawn, near, range, texture.defaultView(),
                            RenderPaint.Internal.WebGpuPipelines.textureFormatOf(dest#format), (rect#width, rect#height))) {
                        noteWritten(r, key);
                        Some(Vector.empty())
                    } else None
                }
            case (Some(_), _) => None
            case _ if List.exists(Option.isEmpty, found) => None
            case _ => Some(found |> List.filterMap(identity) |> List.mapWithIndex((index, found1) -> {
                let (rect, scissor, near, range, drawn) = found1;
                let key = (dest#key, index);
                let target = targetOf(r, host, key, { width = rect#width, height = rect#height, format = dest#format, samples = dest#samples });
                discard Render3d.WebGpuScreenPasses.encodeDepthFromBuffer(screen, host, key, drawn, near, range, target#color.defaultView(),
                                                                         RenderPaint.Internal.WebGpuPipelines.textureFormatOf(target#format), (rect#width, rect#height));
                Uniforms.writePaste(r, target, topLeftOf(dest#height, rect));
                noteWritten(r, key);
                Some({ group = target#pasteGroup, scissor = topLeftOf(dest#height, scissor), key = key })
            }) |> List.toVector)
            }
        }
    }

    def isNative(res: Scene3d.Resolution): Bool = match res {
        case Scene3d.Resolution.Native => true
        case _                         => false
    }

    /// 色の場面の深度から作る道を止める切り替え（いつもの道と比べる時だけ真にして書き出す。頁の旗は無い）。
    def depthFromColorOff(): Bool = false

    /// prepare の前半（場面を分けて計画を立て、姿勢を詰めた物）。plans = 場面ごとの (計画と影の地図の描き先, 持ち越した集まり)。
    type alias SplitScenes = { plans = List[((ScenePlan[SpanBatch], List[ShadowMapUse]), List[Carried])], inputs = PrepareInputs }

    /// 場面 cmds の持ち越した集まりを引き、置いた物を分けて材質を解き、計画を立てて姿勢を詰める。
    def splitScenes(r: Renderer, host: Host, dest: Dest, original: List[Scene3d.RenderCmd]): SplitScenes \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({planner = planner, gen = gen | _}) = r;
        let ready = (scene, g) -> WebGpuStatic.prepareAhead(storesOf(r)#statics, staticBuilderOf(r, host), scene, g);
        let cmds = if (planner#drawMode != Render3d.DrawMode.Instanced) original else
            List.map(Render3d.ScenePlan.StaticPlacement.prepare(planner#placement, Array.get(0,gen), ready), original);
        // WhyNot: alpha to one を持つと答えない — 答えると計画が cutout を alpha to coverage の版にし、その版は描けない（Render3d.WebGpuMaterials の頭）。
        let caps: PlanCaps = { alphaToOne = false, poseRowLimit = poseRowLimit() };
        let carried: List[List[Carried]] = carriedOfCmds(r, host, cmds);
        let grouped: Render3d.ScenePlan.Grouped = groupScenesWith(planner, caps, dest#samples, perFrameOfCmds(cmds, carried));
        let orders: Vector[Int32] = resolveOrders(r, grouped);
        noteAllSkips(host, grouped);
        planSplit(r, planner, caps, orders, grouped, carried)
    }

    // WhyNot: splitScenes の本文に並べない — RendererData の大きな record と lambda の型が 1 つの本文に集まり、splitScenes の Typer が重い（下の 4 つも同じ）。
    @DontInline
    def carriedOfCmds(r: Renderer, host: Host, cmds: List[Scene3d.RenderCmd]): List[List[Carried]] \ IO =
        let {statics = statics | _} = storesOf(r);
        let builder: WebGpuStatic.Builder = staticBuilderOf(r, host);
        List.map((cmd: Scene3d.RenderCmd) -> WebGpuStatic.carriedOf(statics, builder, cmd#scene), cmds)

    @DontInline
    def perFrameOfCmds(cmds: List[Scene3d.RenderCmd], carried: List[List[Carried]]): List[(Scene3d.RenderCmd, List[Scene3d.Instance3d])] = List.zipWith((cmd: Scene3d.RenderCmd, cs: List[Carried]) -> (cmd, StaticRows.perFrameOf(cmd#scene, List.map((c: Carried) -> c#rows, cs))), cmds, carried)

    @DontInline
    def resolveOrders(r: Renderer, grouped: Render3d.ScenePlan.Grouped): Vector[Int32] \ IO =
        let RendererData.RendererData({counts = counts, materials = materials | _}) = r;
        WebGpuMaterials.resolve(materials, name -> noteMaterialBuild(counts, name, FrameDiagnostics.BuildReason.First), grouped#requests)

    @DontInline
    def noteAllSkips(host: Host, grouped: Render3d.ScenePlan.Grouped): Unit \ IO = List.forEach((scene: GroupedScene) -> noteSkips(host, skipsOf(grouped#members, scene)), grouped#scenes)

    @DontInline
    def planSplit(r: Renderer, planner: Render3d.ScenePlan.Planner, caps: PlanCaps, orders: Vector[Int32],
                  grouped: Render3d.ScenePlan.Grouped, carried: List[List[Carried]]): SplitScenes \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (planned, rows) = planScenes(planner, caps, orders, grouped);
        let RendererData.RendererData({gen = genHolder | _}) = r;
        let {shadows = shadows | _} = storesOf(r);
        let shadowUses: List[List[ShadowMapUse]] = Render3d.ShadowMaps.assign(planner, shadows#table, Array.get(0, genHolder), List.map((plan: ScenePlan[SpanBatch]) -> plan#shadowPlans, planned));
        { plans = List.zip(List.zip(planned, shadowUses), carried), inputs = { members = grouped#members, poses = packPoses(r, rows) } }
    }

    def drawScenes(r: Renderer, host: Host, dest: Dest, split: SplitScenes, original: List[Scene3d.RenderCmd]): Prepared \ IO =
        List.zip(split#plans,original) |> List.mapWithIndex((i, pair) -> prepareScene(r, host, dest, split#inputs, i, fst(pair), snd(pair)#scene)) |> List.toVector

    /// 持ち越す集まりの行を作る材料（Render3d.WebGpuStatic）。
    def staticBuilderOf(r: Renderer, host: Host): WebGpuStatic.Builder \ IO =
        let RendererData.RendererData({counts = counts, gpu = gpu, materials = materials, planner = planner | _}) = r;
        { gpu = gpu, planner = planner, materials = materials, allocator = countingAllocator(r),
          noteBuild = name -> noteMaterialBuild(counts, name, FrameDiagnostics.BuildReason.First),
          tables = tablesOf(r, host), sourceOf = scene -> sourceOf(host#textureOf, scene), registered = registeredOf(r, host) }

    /// 前半の行の番号を振る表（今のコマの世代）。
    def tablesOf(r: Renderer, host: Host): Render3d.SceneList.Tables \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = gen, materials = materials | _}) = r;
        let {layouts = layouts, meshes = meshes | _} = storesOf(r);
        { meshes = meshes, textures = WebGpuMaterials.texturesOf(materials), layouts = layouts, gen = Array.get(0, gen), gpuMip = false,
          textureOf = host#textureOf, flipsTargetV = false }
    }

    /// 1 回の prepare の場面をまたいで変わらない物。members = batch の描く物（Render3d.ScenePlan.Grouped#members）・poses = その prepare の姿勢（無ければ None）。
    type alias PrepareInputs = { members = MutList[MeshDraw, Static], poses = Option[Poses] }

    /// 1 回の prepare の姿勢。data = 詰めた値（頭の Render3dWgsl.poseHeaderBytes() に 1 行のジョイントの数）・bytes = その長さ・
    /// written = 今の encoder で送った時の (epoch, group 2)（送っていないか、送った後に submit したら書き直す）。
    type alias Poses = { data = ByteBuffer, bytes = Int32, written = Ref[Option[(Int64, BindGroup)], Static] }

    /// 場面 1 つを描いて貼る物を返す（描かない場面・場面の矩形か scissor が空なら None）。pc = (場面の計画と、その影の地図の描き先（Render3d.ShadowMaps.assign の答え）, 場面の持ち越した集まり)。
    def prepareScene(r: Renderer, host: Host, dest: Dest, inputs: PrepareInputs, index: Int32,
                     pc: ((ScenePlan[SpanBatch], List[ShadowMapUse]), List[Carried]), source: Scene3d.Scene3dCmd): Option[Paste] \ IO =
        let ((plan, uses), carried) = pc;
        let cmd = plan#cmd;
        let vp = dest#viewport;
        let rect = sceneRect(vp, cmd);
        let scissor = clipBox(vp, rect, cmd#clip);
        let visible = rect#width > 0 and rect#height > 0 and scissor#width > 0 and scissor#height > 0
                      and cmd#scene#size#x > 0.0 and cmd#scene#size#y > 0.0;
        if (not visible) None
        else {
            let (width, height, samples) = match cmd#scene#resolution {
                case Scene3d.Resolution.Native => (rect#width, rect#height, dest#samples)
                // WhyNot: Design の解像度の描き先に標本を持たせない — GL の Render3d.renderDesign と同じ（ドット絵と画素をそろえる場面にふちのならしは要らない）。
                case Scene3d.Resolution.Design => (Int32.max(1, Num.floorInt(cmd#scene#size#x + 0.5)), Int32.max(1, Num.floorInt(cmd#scene#size#y + 0.5)), 1)
            };
            let target = targetOf(r, host, (dest#key, index), { width = width, height = height, format = dest#format, samples = samples });
            drawInto(r, host, target, inputs, plan, uses, carried, { key = (dest#key, index), rect = rect, source = source });
            Uniforms.writePaste(r, target, topLeftOf(dest#height, rect));
            noteWritten(r, (dest#key, index));
            Some({ group = target#pasteGroup, scissor = topLeftOf(dest#height, scissor), key = (dest#key, index) })
        }

    /// 場面 1 つのまだ描けない物の種類と回数（0 回の種類も並べる。数えるのは host#skip）。
    /// 物は計画が間引かなかった物（culled でない物・骨つきの物は Scene3d.isOutsideFrustum が間引かない）を 1 体 1 回だけ数える（影の地図・空・ビルボード・環境マップは描く）。
    /// 奥行きの書き出しの場面は、形だけで書く物のうち材質の道で書くはずの物（cutout と両面と風。計画が半透明の物と、cutout でも両面でも風でもない材質を外してある）だけを数える
    /// （空は一番奥の白で塗り、影と環境マップは読まない）。
    def skipsOf(members: MutList[MeshDraw, Static], scene: GroupedScene): List[(String, Int32)] \ IO =
        let undrawable = List.foldLeft((acc, g) -> tallyGroup(members, g, g#batch#start, g#batch#start + g#batch#count, acc), 0, scene#groups);
        match scene#mainPass {
            case ScenePassSpec.DepthOut(_) =>
                ("3D の奥行きの書き出しの材質の物（描けない版を形で書く）", undrawable) :: Nil
            case ScenePassSpec.Color =>
                ("3D の alpha to coverage の材質の物（頂点の色で描く）", undrawable) :: Nil
        }

    /// group の batch の members の i から end の前までの、描けない版の材質の物の数を acc に足して返す。
    def tallyGroup(members: MutList[MeshDraw, Static], g: Group, i: Int32, end: Int32, acc: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= end) acc
        else tallyGroup(members, g, i + 1, end, acc + undrawableCountOf(g#surface, MutList.get(i, members)))
    }

    /// 物 d が描けない版の材質の物なら 1（視錐台の外の物は数えない）。surface = d の group の材質（骨つきの物も同じ。描けない版の材質の骨つきの物は骨つきの頂点の色で描く）。
    def undrawableCountOf(surface: Option[MaterialRequest], d: MeshDraw): Int32 =
        if (d#culled) 0
        else match surface {
            case Some((_, kind)) if not WebGpuMaterials.isDrawable(kind) => 1
            case _ => 0
        }

    def noteSkips(host: Host, skips: List[(String, Int32)]): Unit \ IO =
        List.forEach(match (kind, n) -> host#skip(kind, n), skips)

    /// GL の左下が原点の画素の矩形を、描き先の左上が原点の (x, y, 幅, 高さ) にする。
    def topLeftOf(height: Int32, box: PixelBox): (Int32, Int32, Int32, Int32) =
        (box#x, height - box#y - box#height, box#width, box#height)

    /// 場面を target へ描く: 影の地図の pass を積んでから、計画の pass ごとに、地の色（clearOf）と深度を消して行を描く pass を積む。uses = 場面の影の地図の描き先。
    // WhyNot: 列の頭の pass だけ消して残りを前の中身から描く形（GL は場面の頭で 1 回だけ消す）にしない — 場面の描き先へ書く pass は今は場面 1 つに 1 つ（影の地図は描き先が違い、列の外）。
    /// placed = 描き先の鍵（持ち越した集まりの bundle と SSAO の mask を描き先ごとに分ける）と、場面の矩形（GL の左下が原点・奥行きの Pass の中の同じ場所）。
    def drawInto(r: Renderer, host: Host, target: SceneTarget, inputs: PrepareInputs, plan: ScenePlan[SpanBatch], uses: List[ShadowMapUse],
                 carried: List[Carried], placed: { key = (Int32, Int32), rect = PixelBox, source = Scene3d.Scene3dCmd }): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({planner = planner | _}) = r;
        let {screen = screen | _} = storesOf(r);
        let (keyA, keyB) = placed#key;
        let boardsId = Render3d.WebGpuShadowBoards.idOf(WebGpuStatic.keyOfCarried(carried), placed#key);
        let visible = Render3d.ScenePlan.StaticPlacement.visible(planner#placement, plan#cmd#scene, carried);
        let staged = stageScene(r, host, target, inputs, plan, uses, carried, visible, boardsId);
        let {instances = instances | _} = frameStateOf(r);
        Render3d.WebGpuRenderer.Simulations.encodeCopies(r, host#encoder(), Array.get(0, instances), staged#instanceBase, staged#reserved);
        encodeShadows(r, host, staged, carried, boardsId);
        let scene = plan#cmd#scene;
        let variant = passVariantOf(scene);
        let aoView = if (variant#ambientOcclusion) Some(Render3d.WebGpuRenderer.Group0.encodeScreenMask(r, host, target, { key = placed#key, rect = placed#rect }, scene)) else None;
        let sceneGroup = sceneGroupOf(r, target, List.map(st -> st#pass, staged#shadows), staged#environment, variant, aoView, staged#baked);
        Scene3d.Backend.skyWarning(scene) |> Option.forEach(line -> Render3d.ScenePlan.warnOnce(planner, "@sky+background", line));
        Scene3d.Internal.SkyIrradiance.warningsOf(scene) |> List.forEach(kl -> Render3d.ScenePlan.warnOnce(planner, fst(kl), snd(kl)));
        let {key = placedKey, rect = rect | _} = placed;
        if (Option.nonEmpty(aoView) and Render3d.ScreenPasses.isShown(scene))
            Render3d.WebGpuScreenPasses.encodeShow(screen, host, placedKey, (rect#x, rect#y, rect#width, rect#height), (target#width, target#height),
                                          target#color.defaultView(), target#format, scene)
        else {
            encodePasses(r, host, target, staged, { carried = visible, targetKey = "${keyA}:${keyB}", scene = scene, frustum = plan#frustum, variant = variant, sceneGroup = sceneGroup });
            noteDrawnColor(r, "${keyA}:${keyB}", target, placed#source)
        }
    }

    /// 色の場面 scene を target へ描いたと控える（同じコマの奥行きの書き出しが深度を読む・depthFromColorAll）。
    /// proj はレンズシフトの [2][0]・[2][1] も持つ（距離を戻す式がシフトを入れないと、手前が暗く奥が明るい灰色になる）。
    def noteDrawnColor(r: Renderer, slot: String, target: SceneTarget, scene: Scene3d.Scene3dCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match scene#output {
            case Scene3d.Output.Depth(_) => ()
            case Scene3d.Output.Color =>
                let RendererData.RendererData({gen = genHolder | _}) = r;
                let {screen = screen | _} = storesOf(r);
                let m = Render3d.matrixArray(Camera3d.projectionMatrix(scene#camera, Scene3d.aspectOf(scene)));
                let proj = (Array.get(0, m), Array.get(5, m), Array.get(10, m), Array.get(14, m), Array.get(8, m), Array.get(9, m));
                Render3d.WebGpuScreenPasses.noteDrawnColor(screen, { gen = Array.get(0, genHolder), slot = slot, keys = Render3d.WebGpuScreenPasses.sceneKeysOf(scene),
                    width = target#width, height = target#height, color = target#color, depth = target#depth, multisampled = target#samples > 1, proj = proj,
                    shape = Render3d.WebGpuScreenPasses.psxShapeOf(scene) })
        }
    }

    /// staged の影の地図の pass を積む（場面の描き先へ描く前）。carried = 場面の持ち越した集まり（影の地図の pass ごとに影の行を流す）。
    /// boardsId = 動かない板を見分ける場面の識別（Render3d.WebGpuShadowBoards.idOf。見分けない場面は空の字）。
    def encodeShadows(r: Renderer, host: Host, staged: Staged, carried: List[Carried], boardsOf: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, gen = gen, gpu = gpu | _}) = r;
        let {skinnedModule = skinnedModule, vertexModule = vertexModule | _} = programsOf(r);
        let {emptyGroup = emptyGroup, emptyLayout = emptyLayout, poseLayout = poseLayout | _} = bindingsOf(r);
        let {instances = instancesHolder | _} = frameStateOf(r);
        let {billboards = billboards, meshStore = meshStore, shadows = shadows, statics = statics | _} = storesOf(r);
        let {encoder = encoderOf, notePass = notePass, skip = skip, stamp = stamp | _} = host;
        let carriedKey = WebGpuStatic.keyOfCarried(carried);
        let shadowDraw: WebGpuShadows.ShadowDraw =
            { encoder = encoderOf(), notePass = notePass, stamp = stamp, meshStore = meshStore, instances = Array.get(0, instancesHolder), instanceBase = staged#instanceBase,
              firstMulti = staged#firstMulti, cpuInstances = Array.get(0, stagingOf(r)#cpuInstances),
              poseGroup = staged#poseGroup, vertexModule = vertexModule, skinnedModule = skinnedModule, emptyLayout = emptyLayout,
              emptyGroup = emptyGroup, poseLayout = poseLayout,
              created = () -> Render3d.Counts.count(counts, Render3d.Counts.Counter.TargetRebuilds, 1),
              unbound = n -> skip("3D の付けられなかった行の物（pipeline か group が無い・飛ばす）", n),
              carried = List.map(c -> WebGpuStatic.shadowRunnerOf(statics, gpu, Array.get(0, gen), c, WebGpuShadows.depthFormat()), carried), carriedKey = carriedKey, noteCache = Render3d.Counts.noteShadowCache(counts),
              noteShift = () -> Render3d.Counts.noteShadowShift(counts), noteShadow = skipped -> Render3d.Counts.noteShadowPass(counts, skipped),
              billboard = drawShadowBillboardRow(r, host), boardsKey = Render3d.WebGpuShadowBoards.keyOf(shadows#boards, boardsOf),
              boards = Render3d.WebGpuShadowBoards.drawHeld(shadows#boards, boardsOf, host#groupById,
                  () -> checked_cast(WebGpuBillboards.shadowPipelineOf(billboards, WebGpuShadows.layoutOf(shadows), WebGpuShadows.depthFormat(), false)), (p, list, row, values) -> drawShadowBillboardRowFrom(r, host, p, list, row, values, 0, false)) };
        staged#shadows |> List.forEach(WebGpuShadows.encode(shadows, Array.get(0, gen), shadowDraw))
    }

    /// encodePasses が場面の pass ごとに渡す物。targetKey = 描き先の鍵の字・sceneGroup = 場面の group 0（sceneGroupOf）。
    type alias ScenePassInputs = { frustum = Frustum.Frustum, carried = List[Carried], targetKey = String, scene = Scene3d.Scene3dCmd, variant = ShaderVariant, sceneGroup = BindGroup }

    /// staged の計画の pass ごとに、target の全面へ地の色と深度を消して行を描く pass を積む。
    def encodePasses(r: Renderer, host: Host, target: SceneTarget, staged: Staged, p: ScenePassInputs): Unit \ IO =
        let {color = color, depth = depth, height = height, msaa = msaa, width = width | _} = target;
        let drawn = msaa |> Option.getWithDefault(color);
        let full = (0, 0, width, height);
        let {carried = carried, frustum = frustum, scene = scene, sceneGroup = sceneGroup, targetKey = targetKey, variant = variant} = p;
        staged#passes |> List.forEach(match (spec, list, valuesBase) ->
            encodeScene(r, host, target, { spec = spec, list = list, instanceBase = staged#instanceBase, firstMulti = staged#firstMulti, valuesBase = valuesBase, poseGroup = staged#poseGroup,
                                           sceneGroup = sceneGroup, sky = WebGpuSky.isDrawn(scene), carried = carried, targetKey = targetKey, variant = variant, scene = scene, frustum = frustum },
                        { color = drawn.defaultView(), resolve = msaa |> Option.map(_ -> color.defaultView()),
                          clear = Some(clearOf(spec, scene)), depth = depth.defaultView(), viewport = full, scissor = full }))

    /// 影の地図か環境マップを読む場面の group 0 の控え 1 つ。parts = 付けた物（描き先の値と目の buffer・スポットと太陽の影の地図の view・環境マップの view。参照で比べる）・
    /// lastUsed = 最後に使ったコマの世代（要素 1 つ）。
    // WhyNot: 鍵を影の地図の鍵（Render3d.ShadowMaps.Key）にしない — 地図の鍵は prepare ごとに場面の並びで決まり、同じ描き先が次のコマで別の地図を読む。付けた view そのもので比べる。
    type alias SceneGroup = { parts = Vector[Object], group = BindGroup, lastUsed = Array[Int64, Static] }

    /// 場面 1 つを描く前の仕事を済ませる: 1 体ごとの値と姿勢を送り、影の地図の pass と計画の pass ごとの行の形を上げ、場面の値を target の buffer へ書く。
    /// 返すのは影の地図の pass と、pass ごとの行と形と、1 体ごとの値の位置と姿勢の group。uses = 場面の影の地図の描き先。
    def stageScene(r: Renderer, host: Host, target: SceneTarget, inputs: PrepareInputs, plan: ScenePlan[SpanBatch], uses: List[ShadowMapUse],
                   carried: List[Carried], visible: List[Carried], boardsId: String): Staged \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = genHolder, materials = materials, planner = planner | _}) = r;
        let {shadows = shadowTable | _} = storesOf(r);
        let scene = plan#cmd#scene;
        let source = sourceOf(host#textureOf, scene);
        let (passes, shadows, instances) = numberInstances(r, host, source, inputs#members, plan, uses, carried |> List.map(c -> c#rows#list), boardsId);
        let gen = Array.get(0, genHolder);
        uploadScene(r, host, source, scene, { passes = passes, shadows = shadows, carried = carried });
        let valueBytes = valueBytesOf(passes, shadows);
        let poseBytes = inputs#poses |> Option.filter(p -> not isWrittenNow(r, p)) |> Option.map(p -> p#bytes + storageAlignBytes()) |> Option.getWithDefault(0);
        // WhyNot: 1 体ごとの値・姿勢・材質の値を別々に「入らなければ submit」で送らない — 後に送る方が submit すると、先に送った方を次の場面が頭から上書きする。
        // WhyNot: 影の地図の描き先を描き直す submit を送った後に回さない — 送った姿勢の group 2 と 1 体ごとの値の位置を、submit の後の影の描き込みが使う。
        if (needsFlush(r, instances#bytes, valueBytes, poseBytes) or WebGpuShadows.needsFlush(shadowTable, shadows)) flushHost(r, host) else ();
        WebGpuMaterials.reserveValues(materials, valueBytes);
        let instanceBase = sendInstances(r, host, instances);
        let poseGroup = inputs#poses |> Option.map(sendPoses(r));
        let staged = passes |> List.map(match (spec, list) -> (spec, list, WebGpuMaterials.sendValues(materials, list)));
        let stagedShadows = shadows |> List.map(p -> { pass = p, valuesBase = if (hasBillboardRows(p#list)) WebGpuMaterials.sendValues(materials, p#list) else -1 });
        passes |> List.forEach(pl -> missingBillboardTexturesOf(snd(pl)) |> List.forEach(name ->
            Render3d.ScenePlan.warnOnce(planner, "@billboard:" + name, Render3d.missingBillboardTextureLine(name))));
        countRows(r, plan, passes, shadows, carried, visible);
        let environment = ensureEnvironment(r, host, source, gen, scene);
        let baked = ensureBakedAtlases(r, host, source, gen, scene);
        Uniforms.writeSceneValues(r, target, plan, shadows, environment);
        // MultiMesh は通常の色と影の番号の後にまとめて詰める。compute の予約には CPU の座標がない。
        let firstMulti = if (not List.isEmpty(instances#reserved)) Int32.maxValue()
                         else if (List.isEmpty(plan#multis)) {
                             let n = instances#bytes / Render3dWgsl.instanceBytes();
                             if (n < 1024) Int32.maxValue() else n
                         }
                         else Render3d.InstanceValues.countOf({ multis = Nil | plan });
        { shadows = stagedShadows, passes = staged, instanceBase = instanceBase, firstMulti = firstMulti, poseGroup = poseGroup, environment = environment, baked = baked, reserved = instances#reserved }
    }

    /// 場面の pass と影の地図の pass と持ち越した集まりの行の形と絵を上げる。
    def uploadScene(r: Renderer, host: Host, source: TextureSource, scene: Scene3d.Scene3dCmd,
                    rows: { passes = ScenePasses, shadows = List[ShadowPass], carried = List[Carried] }): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = genHolder, gpu = gpu, materials = materials | _}) = r;
        let {meshes = meshes | _} = storesOf(r);
        let gen = Array.get(0, genHolder);
        let allocator = countingAllocator(r);
        rows#passes |> List.forEach(match (_, list) -> {
            uploadRows(meshes, allocator, gen, list);
            WebGpuMaterials.uploadTextures(materials, source, registeredOf(r, host), gen, list)
        });
        rows#shadows |> List.forEach(p -> uploadRows(meshes, allocator, gen, p#list));
        rows#carried |> List.forEach(WebGpuStatic.stage(gpu, materials, source, registeredOf(r, host), gen, scene#time))
    }

    /// 場面の pass の行と、ビルボードのある影の地図の pass の行の材質の値のバイト数（そろえの余りを含む）。
    def valueBytesOf(passes: ScenePasses, shadows: List[ShadowPass]): Int32 =
        let shadowValueBytes = List.sumWith(p -> if (hasBillboardRows(p#list)) 4 * Array.length(p#list#values) + 4 * Render3d.MaterialValues.valueAlign() else 0, shadows);
        List.sumWith(pl -> 4 * Array.length(snd(pl)#values) + 4 * Render3d.MaterialValues.valueAlign(), passes) + shadowValueBytes

    /// 影の地図の行の列 list にビルボードの行があるか。
    def hasBillboardRows(list: SceneList): Bool = firstBillboardRowOf(list) < firstBlendedRowOf(list)

    /// 場面の環境マップの絵と mip のレベルの数（環境マップの無い場面は None）。絵が見つからなければ代わりの絵（透明な黒・mip 無し）で読み、名前ごとに 1 回知らせる
    /// （GL の Render3d.Material.bindEnvironmentMap と同じ）。
    def ensureEnvironment(r: Renderer, host: Host, source: TextureSource, gen: Int64, scene: Scene3d.Scene3dCmd): Option[(Texture, Int32)] \ IO =
        let RendererData.RendererData({materials = materials, planner = planner | _}) = r;
        let {blankImage = blankImage | _} = bindingsOf(r);
        Scene3d.Backend.environmentTextureNamesOf(scene) |> List.head |> Option.map(name ->
            match WebGpuMaterials.ensureEnvironmentTexture(materials, source, registeredOf(r, host), gen, name) {
                case Some(found) => found
                case None =>
                    Render3d.ScenePlan.warnOnce(planner, "missing:" + name, "scene3d: 環境マップの絵 '${name}' が見つからない — 0（黒・透明）で読む"
                        + "（tex3d: の名前は場面の textures に、ほかは project.json の textures に同名の宣言があるか確認）");
                    (blankImage, 1)
            })

    /// 場面のベイクした影の絵 2 枚（足りない 2 枚目は透明な黒の代わりの絵。+smask でない場面は None）。
    /// 絵が場面の textures に無い場面は、灯りの枠の表（Scene3d.Internal.Baked.slotsOf）がどの枠も channel −1 にして地図で受けるので、代わりの絵は読まれない（GL の bindBakedAtlases と同じ）。
    // WhyNot: mip を作らない上げ方を足さない — 材質の絵と同じ置き場と鍵（TextureTable3d）で上げる。読むのはレベル 0 だけで、mip の分 GPU の中の大きさが 1/3 増える。
    def ensureBakedAtlases(r: Renderer, host: Host, source: TextureSource, gen: Int64, scene: Scene3d.Scene3dCmd): Option[(Texture, Texture)] \ IO =
        let RendererData.RendererData({materials = materials, planner = planner | _}) = r;
        let {blankImage = blankImage | _} = bindingsOf(r);
        let atlasOf = (name: String) -> match WebGpuMaterials.ensureEnvironmentTexture(materials, source, registeredOf(r, host), gen, name) {
            case Some(found) => fst(found)
            case None =>
                Render3d.ScenePlan.warnOnce(planner, "missing:" + name, "scene3d: ベイクした影の絵 '${name}' が見つからない — 影の地図で受ける（場面の textures にベイクした影の絵を入れる）");
                blankImage
        };
        scene#bakedShadows |> Option.filter(_ -> passVariantOf(scene)#bakedShadows) |> Option.map(b -> {
            let names = Scene3d.Internal.Baked.texturesOf(b) |> List.map(Texture3d.name);
            let first = names |> List.head |> Option.map(atlasOf) |> Option.getWithDefault(blankImage);
            let second = names |> List.nth(1) |> Option.map(atlasOf) |> Option.getWithDefault(blankImage);
            (first, second)
        })

    /// 形を作るたびに MeshUploads を数える、形の表へ渡す関数の組。
    def countingAllocator(r: Renderer): MeshTable.MeshAllocator =
        let RendererData.RendererData({counts = counts, gpu = gpu | _}) = r;
        let {meshStore = meshStore | _} = storesOf(r);
        let inner = meshAllocator(gpu, meshStore);
        { create = (handle, mesh) -> { Render3d.Counts.count(counts, Render3d.Counts.Counter.MeshUploads, 1); inner#create(handle, mesh) }, destroy = inner#destroy, ensureTangents = inner#ensureTangents }

    /// 1 体ごとの値 instanceBytes・材質の値 valueBytes・姿勢 poseBytes（そろえの余りを含む）の、どれかが今の encoder の空きに入らないか。
    def needsFlush(r: Renderer, instanceBytes: Int32, valueBytes: Int32, poseBytes: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({materials = materials | _}) = r;
        let {instanceUsed = instanceUsed, instances = instances, poses = poses, posesUsed = posesUsed | _} = frameStateOf(r);
        let capacity = sizeOf(Array.get(0, instances));
        Array.get(0, instanceUsed) + instanceBytes > capacity or not WebGpuMaterials.hasRoom(materials, valueBytes)
            or (poseBytes > 0 and Array.get(0, posesUsed) + poseBytes > sizeOf(Array.get(0, poses)))
    }

    def sizeOf(b: Buffer): Int32 \ IO =Int64.tryToInt32(b.size()) |> Option.getWithDefault(Int32.maxValue())

    /// 場面の置いた物と描く物の数と、行ごとの draw call と分かれた理由を数える（GL の Render3d.GlRows.uploadRows と drawMeshRange と Render3d.drawBillboards と同じ欄）。
    /// 描く行は描く物のある頂点の色の行・骨つきの行と、値のある材質の行とビルボードの行（ビルボードは描く物の数に入れない）。
    /// 数えるのは描く前（GL は描いた時）なので、描く時に pipeline か group が付かずに飛ばした行も数に残る（その行は host#skip にも出る）。
    /// 影の地図の pass の行は draw call と分かれた理由だけを数える（描く物の数は GL と同じく場面の pass の分）。
    /// 持ち越した集まり carried の行は、色の pass の行と、影の地図の pass ごとの影の行を数える。
    def countRows(r: Renderer, plan: ScenePlan[SpanBatch], passes: ScenePasses, shadows: List[ShadowPass], carried: List[Carried], visible: List[Carried]): Unit \ IO =
        let RendererData.RendererData({counts = counts, planner = planner | _}) = r;
        let scene = plan#cmd#scene;
        shadows |> List.forEach(p -> discard countRowsOf(counts, p#list));
        shadows |> List.forEach(_ -> carried |> List.forEach(c -> WebGpuStatic.addRowCounts(counts, c#shadowCounts)));
        let (callsBefore, meshBefore) = Render3d.Counts.drawCallsSoFar(counts);
        visible |> List.forEach(c -> WebGpuStatic.addRowCounts(counts, c#litCounts));
        let drawn = passes |> List.sumWith(match (_, list) -> countRowsOf(counts, list)) + List.sumWith(c -> c#litCounts#drawn + c#rows#combinedAway, visible);
        let placed = StaticRows.placedCountOf(scene, List.map(c -> c#rows, carried));
        countInstances(counts, placed + StaticRows.multiMeshCountOf(scene), drawn);
        StaticRows.countKinds(counts, scene);
        passes |> List.forEach(pl -> Render3d.Counts.countBillboardRuns(counts, snd(pl)));
        let (callsAfter, meshAfter) = Render3d.Counts.drawCallsSoFar(counts);
        Render3d.ScenePlan.noteDrawCallHint(planner, callsAfter - callsBefore, meshAfter - meshBefore);
        Render3d.ScenePlan.noteStaticGroupHint(planner, placed, scene);
        Render3d.Counts.countDroppedLights(counts, scene)

    /// stageScene の答え。shadows = 影の地図の pass（行の形は上げてある）・passes = 計画の pass ごとの (pass, 行, 行の values を送った位置（バイト）)（行の形と絵は上げてある）・
    /// poseGroup = 姿勢の group 2（姿勢の無い prepare は None）・environment = 環境マップの絵と mip のレベルの数（ensureEnvironment）・
    /// reserved = 見た目の仕事の出口から写す 1 体ごとの値の場所（Render3d.WebGpuRenderer.Simulations）。
    type alias Staged = { shadows = List[WebGpuShadows.StagedShadow], passes = List[(ScenePassSpec, SceneList, Int32)], instanceBase = Int32, firstMulti = Int32, poseGroup = Option[BindGroup],
                          environment = Option[(Texture, Int32)], baked = Option[(Texture, Texture)], reserved = List[Render3d.WebGpuRenderer.Simulations.Reserved] }

    /// encodeScene が描く pass 1 つ。valuesBase = 行の values を送った位置（バイト）・poseGroup = 姿勢の group 2・sceneGroup = 場面の group 0（sceneGroupOf）・
    /// sky = 色の pass の頭で空を描くか（WebGpuSky.isDrawn）・carried = 場面の持ち越した集まり（空の後・行の前に描く）・targetKey = 描き先の鍵の字・
    /// variant = 場面の pass の変種（passVariantOf。pass の pipeline の group 0 の layout と frag を決める）・scene = 場面（写しの pass が射影の行列を読む）。
    type alias StagedPass = { frustum = Frustum.Frustum, firstMulti = Int32, spec = ScenePassSpec, list = SceneList, instanceBase = Int32, valuesBase = Int32, poseGroup = Option[BindGroup], sceneGroup = BindGroup,
                              sky = Bool, carried = List[Carried], targetKey = String, variant = ShaderVariant, scene = Scene3d.Scene3dCmd }

    /// 場面を描く pass の描き先。color = 描く view・resolve = 標本つきの描き先なら resolve する先・clear = 消す色（None なら前の中身に描き足す）・
    /// depth = 深度の view（いつも 1 で消す）・viewport と scissor = 描き先の左上が原点の (x, y, 幅, 高さ)。
    type alias PassTarget = {
        color = TextureView, resolve = Option[TextureView], clear = Option[(Float64, Float64, Float64, Float64)],
        depth = TextureView, viewport = (Int32, Int32, Int32, Int32), scissor = (Int32, Int32, Int32, Int32)
    }

    /// 積んだ pass を submit し、1 体ごとの値と場面の値を頭から書けるようにする（積んだ pass が無く submit しなかった時も、書いた物を読む pass が無いので頭から書いてよい）。
    def flushHost(r: Renderer, host: Host): Unit \ IO =
        host#flush();
        afterSubmit(r)

    /// 材質が全体の登録の絵を読む道（2D の描き手の絵と、その段つきの写しを作る pass を積む encoder）。
    def registeredOf(r: Renderer, host: Host): WebGpuMaterials.Registered =
        let RendererData.RendererData({counts = counts | _}) = r;
        let {encoder = encoder, notePass = notePass, textureById = textureById | _} = host;
        { textureById = textureById, encoding = { encoder = encoder, notePass = notePass },
          noteCopy = () -> Render3d.Counts.count(counts, Render3d.Counts.Counter.MipCopies, 1) }

    // ── 描き先と pipeline ──

    /// 鍵 key の描き先の値（場面の値（空の向きの材料を含む）・目・貼る矩形）を今の encoder で書いたと控える。
    // WhyNot: targetOf の頭で控えない — 値を書く途中で 1 体ごとの値の buffer があふれて submit すると控えが消え、
    //   同じ encoder で同じ鍵を 2 回目に書く時に、まだ submit していない 2D の pass の貼る矩形を上書きする。
    def noteWritten(r: Renderer, key: (Int32, Int32)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {written = written | _} = frameStateOf(r);
        Ref.put(Set.insert(key, Ref.get(written)), written)
    }

    /// 鍵 key の描き先（今の encoder で既に値を書いた鍵なら先に submit する）。寿命の表 Render3d.SceneTargets が、大きさ・形式・標本が違えば作り直し、
    /// 最後に使った世代を今の世代にする。値を書き終えたら noteWritten で控える。
    // WhyNot: 作り直しを TargetRebuilds に数えない — GL は Native の場面を描き先なしで描くので、WebGPU の場面ごとの描き先を数えると GL と数がそろわない
    //   （Design の場面だけを数えても、WebGPU は描き先の番号ごと・GL は形式ごとに鍵を作るので、同じ場面で数が分かれる）。
    def targetOf(r: Renderer, host: Host, key: (Int32, Int32), shape: Render3d.SceneTargets.Shape): SceneTarget \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = gen | _}) = r;
        let {written = written | _} = frameStateOf(r);
        let {targets = targets | _} = storesOf(r);
        if (Set.memberOf(key, Ref.get(written))) flushHost(r, host) else ();
        fst(Render3d.SceneTargets.ensure(targets, targetAllocator(r), Array.get(0, gen), key, shape))
    }

    def targetAllocator(r: Renderer): Render3d.SceneTargets.Allocator[SceneTarget] = { create = Render3d.WebGpuRenderer.Targets.createTarget(r), destroy = Render3d.WebGpuRenderer.Targets.destroyTarget }

    /// 頂点の色の pipeline の鍵（format = formatCode・pass = LitPipelines.passCodeOf・stride = 頂点のバイト数・skinned = 骨つきか・variant = variantKeyOf）。
    type alias LitPipelineKey = { format = Int32, samples = Int32, pass = Int32, stride = Int32, skinned = Bool, variant = String }
    // WhyNot: レコードを Map の鍵に直に使わない — レコードは Order を持てない。並べ方は litPipelineSlotOf の 1 か所だけにして、呼ぶ側は欄の名前で書く。
    enum LitPipelineSlot with Eq, Order { case LitPipelineSlot(Int32, Int32, Int32, Int32, Bool, String) }
    def litPipelineSlotOf(k: LitPipelineKey): LitPipelineSlot = LitPipelineSlot.LitPipelineSlot(k#format, k#samples, k#pass, k#stride, k#skinned, k#variant)
}
