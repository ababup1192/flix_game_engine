// Render3d.WebGpuShadows — 3D の影の地図の WebGPU の backend（GL の Render3d.Shadow と対）。鍵 → 描き先（深度の texture と光の目の値）を持ち、影の地図の pass を積む。
// どの描き先へ何を描くかと描き先の寿命は前半の Render3d.ShadowMaps が決める。行は Render3d.WebGpuRows.drawRows で流し、頂点シェーダーは頂点の色の物と同じ（Render3dWgsl.litVertexSource）。
// bind group: 0 = 光の目と射影（R3dCamera と同じ並び・binding 5）・1 = 空（骨つきの版で group 2 の前を埋める）・2 = 姿勢（色の pass と同じ group）。
// WhyNot: 光の目の値を場面の値の buffer に混ぜない — writeBuffer は encoder の pass より先に効き、1 つの encoder の中の影の pass と色の pass が最後に書いた値を読む。描き先ごとに持つ。
mod Render3d.WebGpuShadows {
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.Buffer
    import fge.webgpu.BufferBindingType
    import fge.webgpu.BufferUsage
    import fge.webgpu.CommandEncoder
    import fge.webgpu.CompareFunction
    import fge.webgpu.CullMode
    import fge.webgpu.FrontFace
    import fge.webgpu.PrimitiveTopology
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPass
    import fge.webgpu.RenderPassDesc
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.ShaderModule
    import fge.webgpu.ShaderStage
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureUsage
    import fge.webgpu.TextureView
    import fge.webgpu.VertexFormat
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.{matrixArray}
    use Render3d.SceneList.{SceneList}
    use Render3d.ShadowMaps.{Key, ShadowPass}
    use Render3d.WebGpuRows.{MeshBuffers, MeshStore, drawRows}

    /// 影の地図の描き先 1 枚。depth = 深度の texture（色の pass が texture_depth_2d で読む。点光源の atlas は texture_depth_2d_array）・width と height = 画素（layer 1 枚の大きさ）・
    /// camera = 光の目と単位行列の射影とビルボードの板の横と縦（Render3dWgsl.cameraBytes() の並び・uFacing は読まない）・group = group 0・
    /// layers = 点光源の影の atlas の面ごとの描き先（layer の番号 → 初めて描く時に作る）。
    // WhyNot: atlas の面どうしで光の目の buffer を 1 つにしない — writeBuffer は encoder の全部の pass より先に効き、どの面も最後に書いた面の目で描く。
    type alias ShadowTarget = { depth = Texture, width = Int32, height = Int32, camera = Buffer, group = BindGroup, layers = Ref[Map[Int32, LayerTarget], Global] }

    /// atlas の面 1 つ（2d-array の layer 1 枚）の描き先。view = その layer だけの 2d の view・camera と group = 面ごとの光の目と group 0。
    type alias LayerTarget = { view = TextureView, camera = Buffer, group = BindGroup }

    /// 影の地図の backend の状態。table = 前半の寿命の表・targets = 鍵 → 描き先・layout = group 0 の layout・pipelines = (頂点のバイト数, ジョイントの番号の位置) → pipeline・
    /// written = 今の encoder（submit まで）で描いた描き先の鍵・cpuCamera = 光の目の値を詰める入れ物・cache = 動かない物だけの深度の控え・
    /// boards = 太陽の地図の控えに入れる動かない板（Render3d.WebGpuShadowBoards）。
    pub type alias Shadows = {
        gpu = WebGpu, table = Render3d.ShadowMaps.Table, targets = Ref[Map[Key, ShadowTarget], Global], layout = BindGroupLayout,
        pipelines = Ref[Map[(Int32, Option[Int32]), RenderPipeline], Global], written = Ref[Set[Key], Global], cpuCamera = ByteBuffer,
        cache = Render3d.WebGpuShadowCache.Cache, boards = Render3d.WebGpuShadowBoards.Boards,
        visibility = Render3d.WebGpuRenderer.Internal.Visibility.State
    }

    /// 影の地図の pass を積む材料（どれも 3D の描き手 Render3d.WebGpuRenderer の持ち物）。encoder と notePass = 2D の描き手から借りる encoder と、pass を積んだ知らせ・
    /// meshStore = 形の置き場・instances = 1 体ごとの値の buffer・instanceBase = この場面の 1 体ごとの値を送った位置（体の番号）・poseGroup = 姿勢の group 2・
    /// vertexModule と skinnedModule = 頂点の色の頂点シェーダー（骨の無い版と骨つきの版）・emptyLayout と emptyGroup = 空の group 1・poseLayout = group 2 の layout・
    /// created = 描き先を作った知らせ（診断の数）・unbound = 付けられずに飛ばした行の物の数の知らせ・
    /// carried = 場面の持ち越した集まりの影の地図の行を流す関数（pass, 地図の鍵の字, 地図の group 0, 行を積む関数 (積み先, 行, 1 体ごとの値の buffer)）（Render3d.WebGpuStatic.shadowRunnerOf）。
    /// stamp = 開く pass の GPU の時間を区間として測る関数（Render3d.WebGpuRenderer.Host#stamp）。
    /// noteCache = 動かない物の控えを使い回したか（偽）描き直したか（真）の数え・noteShift = 太陽の地図の控えをずらして使ったコマの数え。
    /// boardsKey = 太陽の地図の控えに入れる動かない板の集まりの鍵（入れなければ空の字・Render3d.WebGpuShadowBoards.keyOf）・
    /// boards = その板を控えへ描く関数（pass, 積み先, 光の目の group 0, bundle の鍵。太陽の地図の pass でなければ何もしない・Render3d.WebGpuShadowBoards.drawHeld）。
    pub type alias ShadowDraw = {
        encoder = CommandEncoder, notePass = Unit -> Unit \ IO, stamp = (RenderPassDesc, String) -> Unit \ IO, meshStore = MeshStore, instances = Buffer, instanceBase = Int32, poseGroup = Option[BindGroup],
        firstMulti = Int32, cpuInstances = ByteBuffer,
        vertexModule = ShaderModule, skinnedModule = ShaderModule, emptyLayout = BindGroupLayout, emptyGroup = BindGroup, poseLayout = BindGroupLayout,
        created = Unit -> Unit \ IO, unbound = Int32 -> Unit \ IO,
        carried = List[(RenderPass, String, BindGroup, (RenderCommands, SceneList, Buffer) -> Unit \ IO) -> Unit \ IO], carriedKey = String,
        noteCache = Bool -> Unit \ IO, noteShift = Unit -> Unit \ IO, noteShadow = Bool -> Unit \ IO,
        billboard = (RenderCommands, SceneList, Int32, Int32, Bool) -> Bool \ IO,
        boardsKey = String, boards = (ShadowPass, RenderPass, BindGroup, String) -> Unit \ IO
    }

    /// 影の地図の pass 1 つと、その行の values を送った位置（バイト。ビルボードの行の無い pass は -1）。
    pub type alias StagedShadow = { pass = ShadowPass, valuesBase = Int32 }

    /// 描き先の深度の形式（色の pass の group 0 の binding 1・2 で読む）。
    // WhyNot: DEPTH24_PLUS にしない — 機種ごとに中身の形式が決まらず、比べる値（ndc.z × 0.5 + 0.5 − bias）との丸めが機種で変わる。GL の 24 bit との違いは比べの最後の bit だけ。
    pub def depthFormat(): TextureFormat = TextureFormat.DEPTH32_FLOAT

    pub def create(gpu: WebGpu): Shadows \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let layoutDesc = new BindGroupLayoutDesc("fge scene3d shadow camera");
        discard layoutDesc.buffer(5, ShaderStage.VERTEX, BufferBindingType.UNIFORM);
        { gpu = gpu, table = Render3d.ShadowMaps.fresh(), targets = Ref.fresh(Global, Map.empty()), layout = gpu.createBindGroupLayout(layoutDesc),
          pipelines = Ref.fresh(Global, Map.empty()), written = Ref.fresh(Global, Set.empty()),
          cpuCamera = ByteBuffer.allocateDirect(Render3dWgsl.cameraBytes()).order(ByteOrder.LITTLE_ENDIAN),
          visibility = Render3d.WebGpuRenderer.Internal.Visibility.create(gpu),
          cache = Render3d.WebGpuShadowCache.create(gpu), boards = Render3d.WebGpuShadowBoards.fresh(gpu, depthFormat()) }
    }

    /// device の上に作った物を全部手放す。この後 sh は使えない。
    pub def release(sh: Shadows): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Render3d.ShadowMaps.release(sh#table, allocatorOf(sh, () -> checked_ecast(())));
        Map.forEach((_, p) -> p.release(), Ref.get(sh#pipelines));
        Ref.put(Map.empty(), sh#pipelines);
        Render3d.WebGpuShadowCache.release(sh#cache);
        Render3d.WebGpuShadowBoards.release(sh#boards);
        Render3d.WebGpuRenderer.Internal.Visibility.release(sh#visibility);
        sh#layout.release()
    }

    /// group 0（光の目）の layout（ビルボードの影の地図の pipeline も同じ layout で作る）。
    pub def layoutOf(sh: Shadows): BindGroupLayout = sh#layout

    /// encoder を submit した後に呼ぶ（どの描き先の光の目の値も書き直せる）。
    pub def afterSubmit(sh: Shadows): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Render3d.WebGpuRenderer.Internal.Visibility.afterSubmit(sh#visibility);
        Ref.put(Set.empty(), sh#written);
        Render3d.WebGpuShadowCache.afterSubmit(sh#cache)
    }

    /// passes のどれかの描き先を今の encoder で描いてあるか（描き直す前に submit が要る）。
    // WhyNot: 同じ encoder の 2 回目の prepare の地図を、前の地図を読む色の pass の後に積んで済ませない — 地図の中身は pass の順に描き替わるが、
    //   光の目の値（writeBuffer）は encoder の全部の pass より先に効き、前の prepare の影の pass が後の prepare の目で描く。
    pub def needsFlush(sh: Shadows, passes: List[ShadowPass]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let written = Ref.get(sh#written);
        List.exists(p -> Set.memberOf(p#map#key, written), passes)
    }

    /// 使わなくなった描き先を捨て、捨てた数を返す（画面のコマを submit した後に 1 回）。
    pub def endFrame(sh: Shadows, gen: Int64): Int32 \ IO =
        Render3d.WebGpuShadowCache.endFrame(sh#cache);
        Render3d.WebGpuShadowBoards.endFrame(sh#boards, gen);
        Render3d.ShadowMaps.sweep(sh#table, allocatorOf(sh, () -> checked_ecast(())), gen)

    /// 鍵 key の描き先の深度の view（作っていなければ None）。
    pub def viewOf(sh: Shadows, key: Key): Option[TextureView] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.get(key, Ref.get(sh#targets)) |> Option.map(t -> t#depth.defaultView())
    }

    def allocatorOf(sh: Shadows, created: Unit -> Unit \ IO): Render3d.ShadowMaps.Allocator =
        { create = key -> unsafe { Read[Global], Write[Global] } as IO {
              created();
              Ref.put(Map.insert(key, createTarget(sh, key), Ref.get(sh#targets)), sh#targets)
          },
          destroy = key -> unsafe { Read[Global], Write[Global] } as IO {
              Map.get(key, Ref.get(sh#targets)) |> Option.forEach(destroyTarget);
              Ref.put(Map.remove(key, Ref.get(sh#targets)), sh#targets)
          } }

    def createTarget(sh: Shadows, key: Key): ShadowTarget \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (width, height) = Render3d.ShadowMaps.extentOf(key);
        let layers = Render3d.ShadowMaps.layerCountOf(key);
        let usage = Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING);
        let depth = if (layers > 0) sh#gpu.createTextureArray("fge scene3d shadow map", width, height, layers, depthFormat(), usage)
                    else sh#gpu.createTexture("fge scene3d shadow map", width, height, depthFormat(), usage, 1, 1);
        let (camera, group) = createCamera(sh);
        { depth = depth, width = width, height = height, camera = camera, group = group, layers = Ref.fresh(Global, Map.empty()) }
    }

    /// 光の目の buffer と、それを付けた group 0。
    def createCamera(sh: Shadows): (Buffer, BindGroup) \ IO =
        let camera = sh#gpu.createBuffer("fge scene3d shadow camera", Int32.toInt64(Render3dWgsl.cameraBytes()), Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST));
        let desc = new BindGroupDesc("fge scene3d shadow camera", sh#layout);
        discard desc.buffer(5, camera, 0i64, Int32.toInt64(Render3dWgsl.cameraBytes()));
        (camera, sh#gpu.createBindGroup(desc))

    /// target の面 t の layer の描き先（無ければ作る）。
    def layerOf(sh: Shadows, target: ShadowTarget, t: Render3d.ShadowMaps.Tile): LayerTarget \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(t#layer, Ref.get(target#layers)) {
            case Some(found) => found
            case None =>
                let (camera, group) = createCamera(sh);
                let made = { view = target#depth.createLayerView(t#layer), camera = camera, group = group };
                Ref.put(Map.insert(t#layer, made, Ref.get(target#layers)), target#layers);
                made
        }
    }

    def destroyTarget(t: ShadowTarget): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        t#group.release();
        t#camera.destroy();
        Map.forEach((_, l) -> { l#view.release(); l#group.release(); l#camera.destroy() }, Ref.get(t#layers));
        t#depth.destroy()
    }

    /// 点光源の影の面（pass#map#tile が Some）は、その layer に最後に描いた中身の鍵と同じなら pass を積まない（Render3d.ShadowMaps.withLayerCarry）。
    /// 影の地図の pass 1 つを積む: 描き先を（無ければ作って）光の目の値を書き、深度を 1 で消して行を形だけで描く。呼ぶ前に needsFlush で submit を済ませておく。
    /// 点光源の影の atlas の面（pass#map#tile が Some）は、その layer の view を描き先にして消してから描く（viewport は layer の全体）。
    /// 骨つきの行は姿勢の group 2 がある時だけ描く。裏の面も描く（GL の Render3d.Shadow と同じ）。ビルボードの行は draw#billboard が描く（values は staged#valuesBase から）。
    pub def encode(sh: Shadows, gen: Int64, draw: ShadowDraw, staged: StagedShadow): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let pass = staged#pass;
        let key = pass#map#key;
        discard Render3d.ShadowMaps.ensure(sh#table, allocatorOf(sh, draw#created), gen, key);
        Map.get(key, Ref.get(sh#targets)) |> Option.forEach(target ->
            Render3d.ShadowMaps.withLayerCarry(sh#table, pass, draw#carriedKey, draw#noteShadow, () -> Render3d.ShadowCacheTable.noteUsed(sh#cache#table),
                () -> encodeInto(sh, gen, draw, staged, target)))
    }

    // WhyNot: 色の可視リストは流用しない。画面外の物も影を落とす。点光源の面が色の描画枠を使い切らないよう出力も分ける。
    def prepareShadows(sh: Shadows, draw: ShadowDraw, pass: ShadowPass, camera: Buffer): Map[Int32, Render3d.WebGpuRenderer.Internal.Visibility.Slot] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let limits = sh#gpu.limits();
        if (draw#instances.size() > limits.maxStorageBufferBindingSize() or limits.maxStorageBuffersPerShaderStage() < 4) Map.empty()
        else {
            let list = pass#list;
            let meshes = Ref.get(draw#meshStore);
            let frustum = Frustum.ofClipMatrix(pass#map#view);
            Render3d.WebGpuRenderer.Internal.Visibility.collect(sh#visibility, 0, Render3d.SceneList.firstBillboardRowOf(list), Map.empty(), row -> {
                let n = Render3d.SceneList.countAt(list, row);
                let first = Render3d.SceneList.firstInstanceAt(list, row);
                if (first < draw#firstMulti or not Render3d.WebGpuRenderer.Internal.Visibility.supportsCount(n)) None
                else match Map.get(Render3d.SceneList.meshAt(list, row), meshes) {
                    case Some(mesh) if mesh#indexCount > 0 and Int32.toInt64(n) * Int32.toInt64(mesh#vertexCount) >= 3000000i64 =>
                        if (Render3d.WebGpuRenderer.Internal.Visibility.worthCompacting(draw#cpuInstances, frustum, first, n, 0, 0))
                            Some(Render3d.WebGpuRenderer.Internal.Visibility.compact(sh#visibility, draw#encoder, camera, draw#instances, draw#instanceBase + first, n, mesh#indexCount))
                        else None
                    case _ => None
                }
            })
        }
    }

    /// 影の地図の pass を積む。全部の行を描けたら真（絵の group が無い板・draw を積まない旗で描けなかった行があれば偽。Render3d.ShadowMaps.withLayerCarry は偽の面の鍵を控えない）。
    def encodeInto(sh: Shadows, gen: Int64, draw: ShadowDraw, staged: StagedShadow, target: ShadowTarget): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let pass = staged#pass;
        let key = pass#map#key;
        let missed = Array#{0} @ Global;
        {
            let (view, camera, group) = match pass#map#tile {
                case None    => (target#depth.defaultView(), target#camera, target#group)
                case Some(t) => { let l = layerOf(sh, target, t); (l#view, l#camera, l#group) }
            };
            writeCamera(sh, camera, pass);
            Ref.put(Set.insert(key, Ref.get(sh#written)), sh#written);
            let skipped = Render3d.GpuSpans.skipsShadowDraws();
            let drawCarried = (commands: RenderCommands, list: SceneList, instances: Buffer) -> {
                commands.setVertexBuffer(1, instances, 0i64, instances.size());
                drawRows(commands, draw#meshStore, drawerOf(sh, draw, missed, -1, false), list, 0)
            };
            let bundleKey = ToString.toString(key) + (pass#map#tile |> Option.map(t -> ":${t#layer}") |> Option.getWithDefault(""));
            let staticsWith = (rp: RenderPass, g: BindGroup, k: String) -> { draw#carried |> List.forEach(runCarried -> runCarried(rp, k, g, drawCarried)); draw#boards(pass, rp, g, k) };
            let statics = (rp: RenderPass) -> staticsWith(rp, group, bundleKey);
            let cached = if (skipped) None else cacheOf(sh, gen, draw, pass, statics, (rp, g, i) -> staticsWith(rp, g, bundleKey + ":shift${i}"));
            let jobs = if (skipped or draw#firstMulti == Int32.maxValue()) Map.empty() else prepareShadows(sh, draw, pass, camera);
            let desc = new RenderPassDesc("fge scene3d shadow map");
            discard desc.clearDepth(view, 1.0);
            draw#stamp(desc, Render3d.GpuSpans.shadowSpanOf(pass#map#sampling));
            let rp = draw#encoder.beginRenderPass(desc);
            draw#notePass();
            rp.setViewport(0.0, 0.0, Int32.toFloat64(target#width), Int32.toFloat64(target#height), 0.0, 1.0);
            rp.setScissorRect(0, 0, target#width, target#height);
            cached |> Option.forEach(match (entry, z) -> Render3d.WebGpuShadowCache.copyInto(sh#cache, entry, rp, z, depthFormat()));
            rp.setBindGroup(0, group);
            Option.forEach(g -> rp.setBindGroup(2, g), draw#poseGroup);
            rp.setVertexBuffer(1, draw#instances, 0i64, draw#instances.size());
            if (skipped) () else {
                let indirect = if (Map.isEmpty(jobs)) None else Some(Render3d.WebGpuRenderer.Internal.Visibility.draw(rp, draw#instances, jobs));
                Render3d.WebGpuRows.drawRowsSpan(checked_cast(rp), draw#meshStore, drawerOf(sh, draw, missed, staged#valuesBase, pass#rightPerBillboard),
                                                pass#list, draw#instanceBase, 0, Render3d.SceneList.rowCountOf(pass#list), indirect)
            };
            if (skipped or Option.nonEmpty(cached)) () else statics(rp);
            rp.end();
            not skipped and Array.get(0, missed) == 0
        }
    }

    /// 場面に持ち越した集まりがあれば、pass の地図（atlas は面）の動かない物だけの控え（中身は描き終えてある）と、地図へ写す時に奥行きに足す量。
    /// 集まりが無い場面と、試しの旗 FLIX_GE_SHADOW_CACHE=off の時は None（毎コマ集まりも描く）。
    /// statics = 地図の光の目で動かない物を描く関数・shiftedStatics = ずらす控えの光の目の group 0 で描く関数。
    /// 太陽の地図はずらす控え（shiftedCacheOf）を使う。使えなければ（試しの旗 FLIX_GE_SHADOW_SHIFT=off・同じ encoder で別の平行移動に使った）光の行列ごとの控え。
    // WhyNot: encodeInto に畳み込ませない — ずらす控えの道まで入ると encodeInto が 8,000 バイトを超え、JIT されない（docs/performance.md の 13 節）。
    @DontInline
    def cacheOf(sh: Shadows, gen: Int64, draw: ShadowDraw, pass: ShadowPass, statics: RenderPass -> Unit \ IO,
                shiftedStatics: (RenderPass, BindGroup, Int32) -> Unit \ IO): Option[(Render3d.WebGpuShadowCache.Entry, Float32)] \ IO =
        if (List.isEmpty(draw#carried) or Render3d.ShadowMaps.isShadowCacheOff()) None
        else {
            let size = Render3d.ShadowMaps.cacheSizeOf(pass);
            let shifted = if (isShiftable(pass)) shiftedCacheOf(sh, gen, draw, pass, size, shiftedStatics) else None;
            match shifted {
                case Some(found) => Some(found)
                case None        =>
                    // WhyNot: この道（光の行列ごとの控え・ずらしが使えない時）で板の集まりの鍵を控えに持たせて描き直さない — 鍵ごとの控えは光の行列が替わるたびに
                    //   新しく作る道で、描き直す控えが無い。そのため動かない板の集まりが替わるたびに一辺 4096 の深度（64 MB）の控えが 1 枚増え、古い控えは
                    //   Render3d.ShadowCacheTable の残す数（下限 16）まで手放されない。集まりが替わるのは入れる時と外す時だけ（入れ直しは demotions で延ばす）で、
                    //   太陽の地図がこの道へ回るのは試しの旗 FLIX_GE_SHADOW_SHIFT=off と、同じ encoder で別の平行移動に使った 2 つ目の場面だけなので、今はこのままにする。
                    let boards = if (isSunMap(pass)) draw#boardsKey else "";
                    let (entry, made) = Render3d.WebGpuShadowCache.ensure(sh#cache, gen, Render3d.ShadowMaps.cacheKeyOf(size, pass, draw#carriedKey + boards), size, depthFormat());
                    draw#noteCache(made);
                    if (made) drawStatics(draw, entry, statics) else ();
                    Some((entry, 0.0f32))
            }
        }

    /// pass の控えをずらす控えにするか（太陽の地図で、試しの旗 FLIX_GE_SHADOW_SHIFT=off でない）。
    // WhyNot: スポットと点光源の面をずらさない — 光の目が灯りの位置から透視で見るので、灯りが動くと中身はずれではなく形ごと替わる。
    def isShiftable(pass: ShadowPass): Bool \ IO = isSunMap(pass) and not Render3d.GpuSpans.isShadowShiftOff()

    /// pass が太陽の地図（面でない）か。動かない板を控えに入れるのはこの地図だけ（Render3d.WebGpuShadowBoards）。
    def isSunMap(pass: ShadowPass): Bool = match (pass#map#tile, pass#map#sampling) {
        case (None, Render3d.ShadowMaps.ShadowSampling.Sun(_)) => true
        case _                                                 => false
    }

    /// 太陽の地図のずらす控え（平行移動を抜いた鍵の控え 1 つ）を今の光の行列に合わせ、控えと、地図へ写す時に奥行きに足す量を返す。
    /// 平行移動が前と同じなら写すだけ・x と y が画素の整数倍動いたら出てきた帯だけ描く（shiftStatics）・ほかは全部を描き直す（Render3d.ShadowMaps.shiftStepOf）。
    /// 控えは全部を描き直した時の z のまま持つ（帯も z はその値で描く）ので、足す量は (今の z − 控えの z) / 2（clip の z を 0..1 の奥行きへ移した差）。
    /// 同じ encoder で別の平行移動に使ってあれば None（呼ぶ側は光の行列ごとの控えへ）。statics = 光の目の group 0 と回り込みの組の番号で動かない物を描く関数。
    // WhyNot: z の動きを控えに描き込まない — 奥行きは歩くたびに画素の刻みでなく動き、描き込むと帯ごとに z が違う控えになる。描き直した時の z に留め、写す時に 1 回足す。
    // WhyNot: z が動くたびには描き直さない — 太陽の箱の奥行きの中心は丸めずにカメラについて動き（Scene3d.Internal.SunShadow.setupOf の snapCells = 0）、歩くコマのほとんどで替わる。
    //   足して合わないのは、奥行きの近い面・遠い面の前後で切られる動かない物だけ（控えは一番手前の値しか持たない）。そのずれが大きくならないよう、
    //   控えの z からの差が Render3d.ShadowMaps.maxShiftDrift を超えたら全部を描き直す（withDriftLimitOf）。
    // WhyNot: 鍵ごとの控えを 2 枚以上持たない — 同じ鍵（同じ carriedKey）の太陽を 1 コマに 2 つのカメラで描く場面（分割画面など）では、控えが 1 枚なので
    //   2 つの平行移動の間を行き来し、ずらしに収まらず毎回全部の描き直しになる（同じ encoder の中なら 2 つ目は claim で光の行列ごとの控えへ回るが、
    //   submit を挟むと claim が消えて同じ控えを取り合う）。光の行列ごとに控えを持つ前の道より遅くなることがある。今そういう場面は無いので 1 枚にしておく。
    // WhyNot: 動かない板の集まりの鍵（draw#boardsKey）をずらす控えの鍵に入れない — 集まりが替わるたびに一辺 4096 の深度（64 MB）の控えを新しく作り、
    //   古い控えは残す数（Render3d.ShadowCacheTable の下限 16）まで手放されない。鍵は控えに持たせ（Entry#boards）、違えば同じ控えを描き直す。
    //   同じ carriedKey の 2 つの場面（板の見分けは場面ごと・Render3d.WebGpuShadowBoards.idOf）が板の集まりの違うまま 1 コマに描くと、この控えを
    //   取り合って毎回全部を描き直す（中身は場面ごとに正しい）。上の「2 枚以上持たない」と同じ理由で、今は 1 枚にしておく。
    def shiftedCacheOf(sh: Shadows, gen: Int64, draw: ShadowDraw, pass: ShadowPass, size: Int32,
                       statics: (RenderPass, BindGroup, Int32) -> Unit \ IO): Option[(Render3d.WebGpuShadowCache.Entry, Float32)] \ IO =
        let key = Render3d.ShadowMaps.shiftKeyOf(size, pass, draw#carriedKey);
        let now = Render3d.ShadowMaps.translationOf(pass);
        if (not Render3d.WebGpuShadowCache.claim(sh#cache, key, now)) None
        else {
            let (entry, _) = Render3d.WebGpuShadowCache.ensureShifting(sh#cache, gen, key, size, depthFormat(), () -> createCamera(sh));
            let (x, y, z) = now;
            let placed = Render3d.WebGpuShadowCache.placedOf(entry);
            let baseZ = placed |> Option.map(match (_, _, pz) -> pz) |> Option.getWithDefault(z);
            let moved = Render3d.ShadowMaps.withDriftLimitOf(Render3d.ShadowMaps.shiftStepOf(size, placed |> Option.map(match (px, py, _) -> (px, py)), (x, y)), baseZ, z);
            // 控えの中の動かない板の集まりが今の物と違えば、帯だけでなく全部を描き直す（消えた板の影が控えに残る・増えた板の影が帯の外で欠ける）。
            let step = if (Render3d.WebGpuShadowCache.boardsOf(entry) == draw#boardsKey) moved else Render3d.ShadowMaps.ShiftStep.Redraw;
            let heldZ = match step {
                case Render3d.ShadowMaps.ShiftStep.Reuse         => { draw#noteCache(false); baseZ }
                case Render3d.ShadowMaps.ShiftStep.Redraw        => { redrawShifting(sh, draw, entry, pass, z, statics); z }
                case Render3d.ShadowMaps.ShiftStep.Shift(dx, dy) => { draw#noteShift(); shiftStatics(sh, draw, entry, pass, (dx, dy, baseZ), statics); baseZ }
            };
            Render3d.WebGpuShadowCache.place(entry, (x, y, heldZ));
            Some((entry, RenderUtil.f32((Float32.toFloat64(z) - Float32.toFloat64(heldZ)) * 0.5)))
        }

    /// ずらす控え entry を今の光の行列（z も今の値）で全部描き直し、ずれを 0 に戻す。
    def redrawShifting(sh: Shadows, draw: ShadowDraw, entry: Render3d.WebGpuShadowCache.Entry, pass: ShadowPass, z: Float32,
                       statics: (RenderPass, BindGroup, Int32) -> Unit \ IO): Unit \ IO =
        Render3d.WebGpuShadowCache.setOffset(entry, (0, 0));
        Render3d.WebGpuShadowCache.setBoards(entry, draw#boardsKey);
        Render3d.WebGpuShadowCache.cameraAt(entry, 0) |> Option.forEach(match (camera, group) -> {
            writeCameraAt(sh, camera, pass, z, 0.0, 0.0);
            Render3d.WebGpuShadowCache.noteRedrawn(sh#cache);
            draw#noteCache(true);
            drawStatics(draw, entry, rp -> statics(rp, group, 0))
        })

    /// ずらす控え entry の中身は動かさず、地図の中身が dx・dy 画素ずれた分だけずれ（offset）を動かし、出てきた帯（Render3d.ShadowMaps.exposedRectsOf）を
    /// 控えの画素へ移した所（端で回り込む所は分ける・Render3d.ShadowMaps.wrapRectsOf）だけを 1 で塗って動かない物を描く pass を積む（前の中身は読み込んで残す）。
    /// 帯の光の目は、光の行列の x・y の平行移動に、地図の画素から控えの画素への移し（ずれから、回り込んだ分の一辺を引いた画素）を足し、z は控えの z（shift の 3 つ目）にした物。
    // WhyNot: 毎コマ描き直した絵とバイトまで揃えない — 帯は前のコマの中身と別の平行移動で描くので、頂点の x・y が f32 で別の値に丸まり、
    //   影のふちの画素で塗る・塗らないが入れ替わる（hd2d-starter を歩く 63 コマで、1 コマ 921,600 画素のうち 26〜159 画素・差は ±2〜±26）。
    //   影のふちの数画素なので受け入れる。揃えるなら、地図のシェーダの頂点の移しを平行移動に対して不変にする（画素の整数倍の移しを、
    //   丸めの後に足す）。毎コマ描き直す絵も替わり、基準の絵を撮り直すことになるので別の仕事にする。
    def shiftStatics(sh: Shadows, draw: ShadowDraw, entry: Render3d.WebGpuShadowCache.Entry, pass: ShadowPass, shift: (Int32, Int32, Float32),
                     statics: (RenderPass, BindGroup, Int32) -> Unit \ IO): Unit \ IO =
        let (dx, dy, z) = shift;
        let size = entry#size;
        let (ox, oy) = Render3d.ShadowMaps.shiftedOffsetOf(size, Render3d.WebGpuShadowCache.offsetOf(entry), dx, dy);
        Render3d.WebGpuShadowCache.setOffset(entry, (ox, oy));
        let pieces = Render3d.ShadowMaps.exposedRectsOf(size, dx, dy) |> List.flatMap(r -> Render3d.ShadowMaps.wrapRectsOf(size, r, ox, oy));
        let toClip = (texels: Int32) -> 2.0 * Int32.toFloat64(texels) / Int32.toFloat64(size);
        pieces |> List.map(match (_, kx, ky) -> (kx, ky)) |> List.distinct |> List.forEach(match (kx, ky) ->
            Render3d.WebGpuShadowCache.cameraAt(entry, kx + 2 * ky) |> Option.forEach(match (camera, _) ->
                writeCameraAt(sh, camera, pass, z, toClip(ox - kx * size), 0.0 - toClip(oy - ky * size))));
        let desc = new RenderPassDesc("fge scene3d shadow cache shift");
        discard desc.loadDepthStencil(entry#depth.defaultView(), false);
        draw#stamp(desc, "shadow:cache");
        let rp = draw#encoder.beginRenderPass(desc);
        draw#notePass();
        rp.setViewport(0.0, 0.0, Int32.toFloat64(size), Int32.toFloat64(size), 0.0, 1.0);
        pieces |> List.forEach(match (r, kx, ky) -> {
            rp.setScissorRect(r#x, r#y, r#width, r#height);
            Render3d.WebGpuShadowCache.fillFar(sh#cache, rp, depthFormat());
            Render3d.WebGpuShadowCache.cameraAt(entry, kx + 2 * ky) |> Option.forEach(match (_, group) -> statics(rp, group, kx + 2 * ky))
        });
        rp.end()

    /// 控え entry へ動かない物だけを描く pass を積む（深度を 1 で消し、控えの全体を viewport にする。光の目の group 0 は statics の bundle が付ける）。
    def drawStatics(draw: ShadowDraw, entry: Render3d.WebGpuShadowCache.Entry, statics: RenderPass -> Unit \ IO): Unit \ IO =
        let depth = Render3d.WebGpuShadowCache.depthOf(entry);
        let size = depth.width();
        let desc = new RenderPassDesc("fge scene3d shadow cache");
        discard desc.clearDepth(depth.defaultView(), 1.0);
        draw#stamp(desc, "shadow:cache");
        let rp = draw#encoder.beginRenderPass(desc);
        draw#notePass();
        rp.setViewport(0.0, 0.0, Int32.toFloat64(size), Int32.toFloat64(size), 0.0, 1.0);
        rp.setScissorRect(0, 0, size, size);
        statics(rp);
        rp.end()

    /// 変種の場面の R3dLight の値（Render3d.UniformLayout.lightFields の並び）を buf へ詰める: samplings の点光源の影の atlas の値（無ければ全部の slot が −1）と
    /// 場面の 1 / unitsPerMeter²・PS1 風の値・景色の拡散の光（GL の Render3d.GlShadow.putPointShadow と Render3d.GlLight.putLights が渡す値と同じ）。
    /// o = R3dLight の欄の位置（Render3d.UniformLayout.lightOffsets を renderer を作る時に 1 回求めた物）。
    pub def packLightValues(buf: ByteBuffer, o: Map[Render3d.UniformLayout.LightField, Int32], scene: Scene3d.Scene3dCmd,
                            samplings: List[Render3d.ShadowMaps.ShadowSampling]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let values = samplings |> List.findMap(pointAtlasOf) |> Option.map(found -> Render3d.Shadow.pointShadowUseOf(0, fst(found), snd(found)));
        let at = f -> Render3d.UniformLayout.offsetOf(o, f);
        let shadowsAt = at(Render3d.UniformLayout.LightField.PointShadow);
        let none = Vector.repeat(Scene3d.maxPointLights(), (-1.0f32, 0.0f32, 0.0f32, 0.0f32));
        values |> Option.map(v -> v#lights) |> Option.getWithDefault(none) |> Vector.forEachWithIndex((i, c) -> {
            let (slot, a, b, strength) = c;
            let base = shadowsAt + 16 * i;
            discard buf.putFloat(base, slot).putFloat(base + 4, a).putFloat(base + 8, b).putFloat(base + 12, strength)
        });
        let atlasAt = at(Render3d.UniformLayout.LightField.PointShadowAtlas);
        let (size, columns, scale, pcf) = values |> Option.map(v -> v#atlas) |> Option.getWithDefault((1.0f32, 1.0f32, 1.0f32, 0.0f32));
        discard buf.putFloat(atlasAt, size).putFloat(atlasAt + 4, columns).putFloat(atlasAt + 8, scale).putFloat(atlasAt + 12, pcf);
        let biasAt = at(Render3d.UniformLayout.LightField.PointShadowBias);
        let (bias, normalBias) = values |> Option.map(v -> v#bias) |> Option.getWithDefault((0.0f32, 0.0f32));
        discard buf.putFloat(biasAt, bias).putFloat(biasAt + 4, normalBias);
        let sunSoftness = samplings |> List.findMap(sunSoftnessOf) |> Option.getWithDefault(0.0);
        discard buf.putFloat(at(Render3d.UniformLayout.LightField.InverseUnitsPerMeterSquared), RenderUtil.f32(Render3d.Light.inverseUnitsPerMeterSquaredOf(scene)));
        discard buf.putFloat(at(Render3d.UniformLayout.LightField.SunSoftness), RenderUtil.f32(sunSoftness));
        let psx = Render3d.Light.psxValuesOf(scene);
        let psxAt = at(Render3d.UniformLayout.LightField.Psx);
        discard buf.putFloat(psxAt, Array.get(0, psx)).putFloat(psxAt + 4, Array.get(1, psx)).putFloat(psxAt + 8, Array.get(2, psx)).putFloat(psxAt + 12, Array.get(3, psx));
        let (skyContribution, sh) = Scene3d.Internal.SkyIrradiance.valuesOf(scene);
        let shAt = at(Render3d.UniformLayout.LightField.Sh);
        sh |> Vector.forEachWithIndex((i, c) -> discard buf.putFloat(shAt + 16 * (i / 3) + 4 * Int32.remainder(i, 3), RenderUtil.f32(c)));
        discard buf.putFloat(at(Render3d.UniformLayout.LightField.SkyContribution), RenderUtil.f32(skyContribution));
        packBakedValues(buf, at(Render3d.UniformLayout.LightField.Baked), values |> Option.map(v -> v#baked) |> Option.getWithDefault(Vector.empty()))
    }

    /// 点光源の番号 i ごとの (ベイクした絵の channel（−1 はベイクしていない）, 灯りの範囲に動く物があるか, 0, 0) を uBaked へ詰める（slots が空なら全部の枠が −1）。
    def packBakedValues(buf: ByteBuffer, at: Int32, slots: Vector[Scene3d.Internal.Baked.Slot]): Unit \ IO =
        List.range(0, Scene3d.maxPointLights()) |> List.forEach(i -> {
            let (channel, moving) = Render3d.Shadow.bakedValuesAt(slots, i);
            let base = at + 16 * i;
            discard buf.putFloat(base, channel).putFloat(base + 4, moving).putFloat(base + 8, 0.0f32).putFloat(base + 12, 0.0f32)
        })

    def pointAtlasOf(s: Render3d.ShadowMaps.ShadowSampling): Option[(Scene3d.PointShadows.Atlas, Vector[Scene3d.Internal.Baked.Slot])] = match s {
        case Render3d.ShadowMaps.ShadowSampling.Point(a, slots) => Some((a, slots))
        case Render3d.ShadowMaps.ShadowSampling.Spot(_)  => None
        case Render3d.ShadowMaps.ShadowSampling.Sun(_)   => None
    }

    def sunSoftnessOf(s: Render3d.ShadowMaps.ShadowSampling): Option[Float64] = match s {
        case Render3d.ShadowMaps.ShadowSampling.Sun(sun) => Some(sun#softnessScale)
        case _                                           => None
    }

    /// 影の地図の行を形だけで描く時に pipeline を付ける関数の組（付けた pipeline の控えは組ごと・bundle は付けた物を持たずに始まる）。
    /// valuesBase = 行の values を送った位置（ビルボードの行の無い列は -1）。ビルボードの行は draw#billboard が付けて描き、次の形の行が pipeline を付け直す。
    /// rightPerBillboard = 板ごとの横の向きを行の値から読むか（Render3d.ShadowMaps.ShadowPass の欄）。
    def drawerOf(sh: Shadows, draw: ShadowDraw, missed: Array[Int32, Global], valuesBase: Int32, rightPerBillboard: Bool): Render3d.WebGpuRows.RowDrawer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bound = Ref.fresh(Global, (-1, (None: Option[Int32])));
        let bindShape = (p: RenderCommands, mesh: MeshBuffers, skin: Option[Int32]) -> unsafe { Read[Global], Write[Global] } as IO {
            let k = (mesh#stride, skin);
            if (Ref.get(bound) == k) () else {
                p.setPipeline(pipelineOf(sh, draw, mesh#stride, skin));
                if (Option.nonEmpty(skin)) p.setBindGroup(1, draw#emptyGroup) else ();
                Ref.put(k, bound)
            };
            true
        };
        { shape = (p, mesh) -> bindShape(p, mesh, None),
          skinned = (p, mesh) -> Option.nonEmpty(draw#poseGroup) and Option.nonEmpty(mesh#skinAt) and bindShape(p, mesh, mesh#skinAt),
          material = (_, _, _, _) -> checked_ecast(false),
          billboard = (p, list, row) -> unsafe { Read[Global], Write[Global] } as IO {
              Ref.put((-1, None), bound);
              valuesBase >= 0 and (draw#billboard)(p, list, row, valuesBase, rightPerBillboard)
          },
          unbound = n -> unsafe { Read[Global], Write[Global] } as IO { Array.put(Array.get(0, missed) + 1, 0, missed); draw#unbound(n) } }
    }

    /// 光の目（world → 光の clip）と単位行列の射影と、ビルボードの板の横（pass#billboardRight）と縦（world の上）を、R3dCamera の並び（uView・uProj・uRight・uUp）で
    /// camera の buffer へ書く（uFacing は読まない）。
    def writeCamera(sh: Shadows, camera: Buffer, pass: ShadowPass): Unit \ IO = writeCameraMatrix(sh, camera, pass, matrixArray(pass#map#view))

    /// writeCamera の、光の行列の x・y の平行移動（列優先の 12・13 番）に clip の sx・sy を足し、z の平行移動（14 番）を z にした版（ずらす控えの光の目）。
    def writeCameraAt(sh: Shadows, camera: Buffer, pass: ShadowPass, z: Float32, sx: Float64, sy: Float64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let m = matrixArray(pass#map#view);
        Array.put(RenderUtil.f32(Float32.toFloat64(Array.get(12, m)) + sx), 12, m);
        Array.put(RenderUtil.f32(Float32.toFloat64(Array.get(13, m)) + sy), 13, m);
        Array.put(z, 14, m);
        writeCameraMatrix(sh, camera, pass, m)
    }

    def writeCameraMatrix(sh: Shadows, camera: Buffer, pass: ShadowPass, m: Array[Float32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let floats = sh#cpuCamera.asFloatBuffer();
        let r = pass#billboardRight;
        discard floats.put(m);
        discard floats.put(matrixArray(Mat4.identity()));
        discard floats.put(Array#{RenderUtil.f32(r#x), RenderUtil.f32(r#y), RenderUtil.f32(r#z), 0.0f32, 0.0f32, 1.0f32, 0.0f32, 0.0f32,
                                  0.0f32, 0.0f32, 0.0f32, 0.0f32} @ Global);
        sh#gpu.writeBuffer(camera, 0i64, sh#cpuCamera, 0, Render3dWgsl.cameraBytes())
    }

    /// 頂点のバイト数 stride（Render3d.WebGpuRows の形の版）・ジョイントの番号の位置 skin の、深度だけを書く pipeline（無ければ作る）。
    // WhyNot: frag を付けない — 描き先は深度だけで、色を書く段は捨てられる（GL は色の描き先の無い FBO で同じ事をする）。
    def pipelineOf(sh: Shadows, draw: ShadowDraw, stride: Int32, skin: Option[Int32]): RenderPipeline \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = (stride, skin);
        match Map.get(key, Ref.get(sh#pipelines)) {
            case Some(p) => p
            case None =>
                let desc = new RenderPipelineDesc("fge scene3d shadow map");
                let module = if (Option.nonEmpty(skin)) draw#skinnedModule else draw#vertexModule;
                discard desc.bindGroupLayout(sh#layout).vertex(module, "vs_main");
                if (Option.nonEmpty(skin)) discard desc.bindGroupLayout(draw#emptyLayout).bindGroupLayout(draw#poseLayout) else ();
                discard desc.vertexBuffer(stride, false).attribute(VertexFormat.FLOAT32X3, 0, 0).attribute(VertexFormat.FLOAT32X3, 12, 1).attribute(VertexFormat.FLOAT32X3, 24, 2);
                skin |> Option.forEach(at -> discard desc.attribute(VertexFormat.FLOAT32X4, at, 14).attribute(VertexFormat.FLOAT32X4, at + 16, 15));
                discard desc.vertexBuffer(Render3dWgsl.instanceBytes(), true);
                discard desc.attribute(VertexFormat.FLOAT32X4, 0, 3).attribute(VertexFormat.FLOAT32X4, 16, 4);
                discard desc.attribute(VertexFormat.FLOAT32X4, 32, 5).attribute(VertexFormat.FLOAT32X4, 48, 6);
                discard desc.attribute(VertexFormat.FLOAT32X4, 64, 7).attribute(VertexFormat.FLOAT32X4, 80, 8);
                discard desc.attribute(VertexFormat.FLOAT32X4, 96, 9).attribute(VertexFormat.FLOAT32X4, 112, 10);
                // WhyNot: 裏の面を間引かない — 厚みの無い板を裏から照らすと面が全部捨てられ、影が抜ける（GL の Render3d.Shadow と同じ）。
                discard desc.primitive(PrimitiveTopology.TRIANGLE_LIST, FrontFace.CW, CullMode.NONE);
                discard desc.depthStencil(depthFormat(), true, CompareFunction.LESS).multisample(1);
                let made = sh#gpu.createRenderPipeline(desc);
                Ref.put(Map.insert(key, made, Ref.get(sh#pipelines)), sh#pipelines);
                made
        }
    }
}
