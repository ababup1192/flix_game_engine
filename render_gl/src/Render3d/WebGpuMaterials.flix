// Render3d.WebGpuMaterials — WebGPU の 3D の材質の分（材質の program・材質の絵の置き場・draw ごとの値の buffer・材質の pipeline と group 1）。
// Render3d.WebGpuRenderer が 1 つ持つ。材質は計画の問い合わせ（Render3d.ScenePlan.MaterialRequest）ごとに resolve で答え、行の values と reads
// （並びは Render3d.MaterialValues の頭）を、値の buffer の区画と絵の表（Render3d.TextureTable3d）の番号で group 1 に付ける。
// 描く材質: alpha to coverage でない材質（半透明・骨つき・uv・法線マップ・lightmap・両面・cutout・metallic と roughness を含む）。
// 描かない版は順の番号 0 で答え、計画は頂点の色の道へ回す（知らせるのは Render3d.WebGpuRenderer.skipsOf）。
// WhyNot: alpha to coverage の版を描かない — render_gl/java の RenderPipelineDesc に alphaToCoverage の口が無い（足すと GL の層の jar のハッシュが動く）。
//   計画には描き先の能力として「alpha to one が無い」と答え、cutout は discard で抜く（ブラウザの GL と同じ）。
// WhyNot: pub を外さない — 値の binding の形（ValuesBinding）を bench/webgpu_v2 の比べが選ぶ（親の Render3d が pub でないので、別のパッケージのゲームからは見えない）。
pub mod Render3d.WebGpuMaterials {
    import fge.webgpu.ComputeGrid2D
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
    import fge.webgpu.CompareFunction
    import fge.webgpu.CullMode
    import fge.webgpu.FilterMode
    import fge.webgpu.FrontFace
    import fge.webgpu.PrimitiveTopology
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.Sampler
    import fge.webgpu.SamplerBindingType
    import fge.webgpu.ShaderModule
    import fge.webgpu.ShaderStage
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureSampleType
    import fge.webgpu.TextureUsage
    import fge.webgpu.TextureView
    import fge.webgpu.VertexFormat
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.lang.StringBuilder
    import java.lang.Object
    import java.util.HashMap
    import java.util.HashSet
    import java.util.Iterator
    import java.util.Objects
    use Render3d.{MeshDraw, TextureSlot, TextureSource}
    use Render3d.ProgramKey.{ProgramKind, materialKey}
    use Render3d.MaterialValues
    use Render3d.ScenePlan.{MaterialRequest}
    use Render3d.SceneList.{SceneList, SceneRowKind, flagLightmap, flagNormalMap, flagSameBinding, hasFlag, headAt, kindAt, materialAt, materialHandleAt, readAt, readCountAt, rowCountOf, valuesAt}
    use Render3d.TextureTable3d
    use Render3d.TextureTable3d.{TextureHit}
    use Render3d.WebGpuRows.{MeshBuffers}
    use RenderPaint.Internal.WebGpuPipelines

    /// 材質の値（sg と r3dDraw）の binding の形。Uniform = uniform の buffer の 256 バイトの区画・Storage = 読むだけの storage の buffer の同じ区画（比べ用・12.28）。
    // WhyNot: Storage の版を消さない — 行ごとに group を作らず group 1 つで区画を引く形（storage が効く形）を P9・P10 の前に測る時の比べ相手にする。
    //   ShaderGen の宣言の字を置き換える形は比べにだけ使い、本番は Uniform。
    pub enum ValuesBinding with Eq {
        case Uniform
        case Storage
    }

    /// 組んだ材質の program 1 つ。id = 順の番号（計画へ返す・0 でない）・fragment = 材質の frag・layout = group 1 の layout・
    /// slotCount = sg の欄の数（ShaderGen.Wgsl.compile3d の slots）・texCount = 材質の絵の数・vertexSource = 材質の頂点シェーダーの字・
    /// redraws = 写し 1 の前に環境マップ版で描いた物を描き直すか（Render3d.ScenePlan.ReflectorPrepass.isReflector）。
    pub type alias Program = { id = Int32, kind = ProgramKind, fragment = ShaderModule, layout = BindGroupLayout, slotCount = Int32, texCount = Int32,
                               vertexSource = String, redraws = Bool }

    /// GPU に置いた材質の絵 1 枚（場面の絵と、全体の登録の絵の mip つきの写し）。serial = 作った時に振る通し番号（1 から・group 1 の控えの鍵）。
    // WhyNot: 控えの鍵を絵の表の番号にしない — 番号は捨てた後に使い回し、全体の登録の絵は同じ番号のまま作り直すので、番号だけでは前の絵の group に当たる。
    type alias GpuTexture = { borrowed = Bool, grid = Option[ComputeGrid2D], texture = Texture, levels = Int32, serial = Int64 }

    /// 控えた group 1 と、最後に使った画面のコマの番号。
    // WhyNot: 控えを Flix の MutMap（木）に置かない — 鍵の字の比べが木の深さぶん要り、K3 の 1,700 行で group を作るより重くなった。
    type alias CachedGroup = { group = BindGroup, lastUsed = Array[Int64, Global] }

    /// 全体の登録の絵の読み方。textureById = 登録の絵の番号 → 2D の描き手の texture・encoding = mip つきの写しを作る pass を積む encoder・
    /// noteCopy = 写しを 1 枚作ったと数える（診断の mipCopies）。
    pub type alias Registered = { textureById = Int32 -> Option[Texture] \ IO, encoding = Render3d.WebGpuMipmaps.Encoding, noteCopy = Unit -> Unit \ IO }

    /// 機種の側に持つ絵（Texture3d.Source.PlatformImage の key）を GPU へ写す口。
    /// has(key, 幅, 高さ) = その大きさの絵を今写せるか・copy(key, texture) = texture のレベル 0 の左上へ写す（写せたら真）。
    /// texture は RGBA8・usage に COPY_DST と RENDER_ATTACHMENT を持ち、絵と同じ大きさ。写した値は色の変換も α の前乗算もせず、行 0 が絵の上。
    pub type alias PlatformImages = { has = (String, Int32, Int32) -> Bool \ IO, copy = (String, Texture) -> Bool \ IO }

    /// 状態。programs = materialKey → 組んだ program（組めなければ None）と組んだ時の材質の木（鍵の同じ木の違う材質は鍵に "#番号" を足した所）・current = 今の prepare の問い合わせの順の program（行の欄 1 が引く）・
    /// vertexModules = 頂点シェーダーのソース → モジュール・pipelines = MaterialPipelineKey → pipeline・
    /// textures = 絵の表・store = 絵の表の番号 → 絵・samplers = [Repeat Nearest, Repeat Linear, Clamp Nearest, Clamp Linear]・blank = 無い絵の代わり（1 × 1 の透明な黒）・
    /// values = 値の buffer（要素 1 つ・足りなければ作り直す）・valuesUsed = 今の encoder で使ったバイト数・groups = 今の encoder の group 1（submit の後に手放す）・
    /// bound = 今の pass で最後に付けた (pipeline の鍵の番号, 行の値の位置)・warned = 知らせ済みの材質の名前・
    /// remade = 前に引き取ってから、組んだ材質と同じ木を知らない参照の木で引いた数（要素 1 つ・takeRemadeCount）。
    enum MaterialsData {
        case MaterialsData({
            gpu = WebGpu,
            binding = ValuesBinding,
            programs = Ref[Map[String, ProgramSlot], Global],
            nextId = Array[Int32, Global],
            current = Ref[Vector[Option[Program]], Global],
            vertexModules = Ref[Map[String, ShaderModule], Global],
            pipelines = Ref[Map[MaterialPipelineSlot, RenderPipeline], Global],
            textures = TextureTable3d.Table,
            store = Ref[Map[Int32, GpuTexture], Global],
            samplers = Array[Sampler, Global],
            blank = Texture,
            emptyCopy = Texture,
            emptyFrame = Buffer, emptyHistory = Buffer,
            values = Array[Buffer, Global],
            valuesUsed = Array[Int32, Global],
            groups = Ref[List[BindGroup], Global],
            warned = Ref[Set[String], Global],
            textureEpoch = Array[Int64, Global],
            mipmaps = Render3d.WebGpuMipmaps.Mipmaps,
            platformImages = Ref[Option[PlatformImages], Global],
            shaders = Render3d.ShaderLibrary.ShaderSources,
            textureSerial = Array[Int64, Global],
            groupCache = HashMap[String, Object],
            valuesSerial = Array[Int64, Global],
            frame = Array[Int64, Global],
            groupStats = Array[Int64, Global],
            remade = Array[Int32, Global]
        })
    }

    pub type alias Materials = MaterialsData

    /// 材質の鍵 1 つの答え。program = 組んだ program（組めなければ None）・built = 組んだ時の材質の木（Render3d.MaterialCacheCheck）。
    type alias ProgramSlot = { program = Option[Program], built = Render3d.MaterialCacheCheck.Built }

    /// 値の buffer の始めの大きさ（バイト）。
    def initialValueBytes(): Int32 = 65536

    /// 値の区画のそろえ（バイト。core の minUniformBufferOffsetAlignment と minStorageBufferOffsetAlignment の上限）。
    def valueAlignBytes(): Int32 = 4 * MaterialValues.valueAlign()

    /// r3dDraw の binding の大きさ（Render3dWgsl の R3dDraw: f32 が 6 つ・16 バイトにそろえた vec4f が 1 つ。風の版は 80・流れる法線マップの版は 112・クリアコートの版は 128）。
    pub def drawValueBytesOf(kind: Render3d.ProgramKey.ProgramKind): Int64 = if (Render3d.ProgramKey.clearcoatOfKind(kind)) 128i64 else if (Render3d.ProgramKey.normalLayersOfKind(kind)) 112i64 else if (Render3d.ProgramKey.windOfKind(kind)) 80i64 else 48i64

    /// shaders = 材質の frag と頂点シェーダーの字を引く API。
    pub def create(gpu: WebGpu, binding: ValuesBinding, shaders: Render3d.ShaderLibrary.ShaderSources): Materials \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let blank = gpu.createTexture("fge material blank", 1, 1, TextureFormat.RGBA8_UNORM, Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), 1, 1);
        gpu.writeTexture(blank, 0, 0, 0, 1, 1, ByteBuffer.allocateDirect(4), 0, 4);
        let emptyCopy = gpu.createTexture("fge material empty copy", 1, 1, TextureFormat.RGBA16_FLOAT, Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), 1, 1);
        gpu.writeTexture(emptyCopy, 0, 0, 0, 1, 1, emptyCopyBytes(), 0, 8);
        let sampler = (label, filter, address) -> gpu.createSampler(label, filter, FilterMode.LINEAR, address);
        MaterialsData.MaterialsData({
            gpu = gpu, binding = binding, programs = Ref.fresh(Global, Map.empty()), nextId = Array#{1} @ Global,
            current = Ref.fresh(Global, Vector.empty()), vertexModules = Ref.fresh(Global, Map.empty()), pipelines = Ref.fresh(Global, Map.empty()),
            textures = TextureTable3d.fresh(), store = Ref.fresh(Global, Map.empty()),
            samplers = Array#{sampler("fge material repeat nearest", FilterMode.NEAREST, AddressMode.REPEAT),
                              sampler("fge material repeat linear", FilterMode.LINEAR, AddressMode.REPEAT),
                              sampler("fge material clamp nearest", FilterMode.NEAREST, AddressMode.CLAMP_TO_EDGE),
                              sampler("fge material clamp linear", FilterMode.LINEAR, AddressMode.CLAMP_TO_EDGE)} @ Global,
            blank = blank, emptyCopy = emptyCopy, emptyHistory = gpu.createBuffer("empty SSR history",96i64,BufferUsage.STORAGE), emptyFrame = gpu.createBuffer("fge material empty copy frame", 16i64, Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST)),
            values = Array#{createValueBuffer(gpu, initialValueBytes())} @ Global, valuesUsed = Array#{0} @ Global,
            groups = Ref.fresh(Global, Nil), warned = Ref.fresh(Global, Set.empty()), textureEpoch = Array#{0i64} @ Global,
            mipmaps = Render3d.WebGpuMipmaps.create(gpu, shaders),
            platformImages = Ref.fresh(Global, None),
            shaders = shaders,
            textureSerial = Array#{0i64} @ Global, groupCache = new HashMap(), valuesSerial = Array#{0i64} @ Global,
            frame = Array#{0i64} @ Global, groupStats = Array#{0i64, 0i64} @ Global, remade = Array#{0} @ Global
        })
    }

    /// 何も無い写しの 1 画素（rgb = 0・距離 = half の最大 65504 = 0x7BFF。GL の Render3d.GlOpaqueCopy.emptyCopyOf と同じ）。
    def emptyCopyBytes(): ByteBuffer \ IO =
        let bytes = ByteBuffer.allocateDirect(8).order(ByteOrder.LITTLE_ENDIAN);
        discard bytes.putShort(6, 31743i16);
        bytes

    /// 機種の側に持つ絵を写す口を images にする（作った時は口が無く、その絵は上げない）。
    // WhyNot: create の引数にしない — create を呼ぶ所（bench と Dawn の門）は機種の側の絵を持たず、全部に「口が無い」を書き足すことになる。
    pub def setPlatformImages(images: PlatformImages, m: Materials): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Ref.put(Some(images), s#platformImages)
    }

    /// 値の buffer（uniform と storage と、ビルボードの値を読む頂点の buffer として bind する）。
    def createValueBuffer(gpu: WebGpu, bytes: Int32): Buffer \ IO =
        gpu.createBuffer("fge material values", Int32.toInt64(bytes), Int32.bitwiseOr(Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.STORAGE), Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)))

    /// values を頭から書いた、値の buffer と同じ使い方の buffer（持ち越した行の値・Render3d.WebGpuStatic。手放すのは呼ぶ側）。
    pub def createValuesOf(m: Materials, label: String, values: Array[Float32, Global]): Buffer \ IO =
        let MaterialsData.MaterialsData(s) = m;
        let bytes = 4 * Array.length(values);
        let buffer = s#gpu.createBuffer(label, Int32.toInt64(Int32.max(valueAlignBytes(), bytes)),
                                        Int32.bitwiseOr(Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.STORAGE), Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)));
        let data = ByteBuffer.allocateDirect(Int32.max(4, bytes)).order(ByteOrder.LITTLE_ENDIAN);
        discard data.asFloatBuffer().put(values);
        s#gpu.writeBuffer(buffer, 0i64, data, 0, bytes);
        buffer

    /// 今の値の buffer（sendValues が書いた位置はこの buffer の中。sendValues が作り直すので、描く時に引く）。
    pub def valuesBufferOf(m: Materials): Buffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Array.get(0, s#values)
    }

    /// 絵の表（行の reads の番号を振る表）。
    pub def texturesOf(m: Materials): TextureTable3d.Table =
        let MaterialsData.MaterialsData(s) = m;
        s#textures

    /// device の上に作った物を全部手放す。
    pub def release(m: Materials): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        retireCachedGroups(m);
        afterSubmit(m);
        Map.forEach((_, p) -> p.release(), Ref.get(s#pipelines));
        Map.forEach((_, slot) -> Option.forEach(releaseProgram, slot#program), Ref.get(s#programs));
        Map.forEach((_, v) -> v.release(), Ref.get(s#vertexModules));
        TextureTable3d.release(s#textures, destroyTexture(s#store));
        Array.forEach(x -> x.release(), s#samplers);
        s#blank.destroy();
        s#emptyCopy.destroy();
        s#emptyFrame.destroy(); s#emptyHistory.destroy();
        Array.get(0, s#values).destroy();
        Render3d.WebGpuMipmaps.release(s#mipmaps)
    }

    /// 同じ時刻の影や反射のパスでは計算を再実行しない。
    pub def advanceGrids(m: Materials, host: Render3d.WebGpuRenderer.Host, gen: Int64, scene: Scene3d.Scene3dCmd): Unit \ IO = unsafe { Read[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        scene#textures |> List.forEach(t -> match Texture3d.computeGridOf(t) {
            case None => ()
            case Some(_) =>
                TextureTable3d.readOfHit(s#textures, gen, false, Texture3d.name(t), Texture3d.TextureUse.MaterialTexture, TextureHit.Own(t))
                |> Option.forEach(match (slot, _) -> {
                    let handle = TextureTable3d.numberOf(s#textures, gen, slot);
                    Map.get(handle, Ref.get(s#store)) |> Option.forEach(g -> g#grid |> Option.forEach(grid -> {
                        // キャッシュ内の絵は作成時の入力を持つため、現在の場面から値を渡す。
                        if (not grid.needsUpdate(scene#time)) () else {
                            let inputs = unchecked_cast(Texture3d.gridInputsOf(t) as Array[Float64, Global]);
                            host#stamp(grid.stepTimer(), "grid:step");
                            host#stamp(grid.resolveTimer(), "grid:resolve");
                            if (grid.encode(host#encoder(), scene#time, inputs)) host#notePass() else ()
                        }
                    }))
                })
        })
    }

    /// 2D の描き手が encoder を submit した後に呼ぶ（group 1 を手放し、値の buffer を頭から書き直せる）。
    pub def afterSubmit(m: Materials): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Ref.get(s#groups) |> List.forEach(g -> g.release());
        Ref.put(Nil, s#groups);
        Array.put(0, 0, s#valuesUsed);
        Map.valuesOf(Ref.get(s#store)) |> List.forEach(g -> g#grid |> Option.forEach(grid -> grid.afterSubmit()));
        Render3d.WebGpuMipmaps.afterSubmit(s#mipmaps)
    }

    /// 画面のコマの終わりに、材質の絵を置き場の上限 budget で捨て、捨てた鍵を返す。先に上げた絵 preloaded は捨てる順を後へ回す。
    pub def endFrame(m: Materials, gen: Int64, budget: Render3d.Internal.CacheBudget.Budget, preloaded: Set[TextureSlot]): List[TextureSlot] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        sweepCachedGroups(m, gen);
        Array.put(gen + 1i64, 0, s#frame);
        fst(TextureTable3d.sweep(s#textures, destroyTexture(s#store), gen, budget, preloaded))
    }

    /// 前に呼んでから、組んだ材質と同じ木を知らない参照の木で引いた数（Render3d.MaterialCacheCheck.Verdict.SameTree）を返して 0 に戻す。
    pub def takeRemadeCount(m: Materials): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let n = Array.get(0, s#remade);
        Array.put(0, 0, s#remade);
        n
    }

    /// group 1 の控えの上限（超えたら控えを全部、今の encoder の submit の後に手放す物へ回す）。
    pub def groupCacheLimit(): Int32 = 4096

    /// 画面のコマ gen の終わりに、gen − 1 より前から使っていない控えを手放す。
    // WhyNot: 今のコマで使わなかった物まで手放さない — Pass の場面は 1 つ前のコマの世代で描かれることがあり、1 コマは残す（TextureTable3d.sweep と同じ考え）。
    // WhyNot: submit の後に回さない — endFrame は画面のコマの submit の後に呼ばれるので、ここで手放しても使っている encoder は無い（group 0 の控えと同じ）。
    def sweepCachedGroups(m: Materials, gen: Int64): Unit \ IO =
        let MaterialsData.MaterialsData(s) = m;
        sweepFrom(s#groupCache.values().iterator(), gen)

    def sweepFrom(it: Iterator[Object], gen: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (not it.hasNext()) ()
        else {
            let c = cachedOf(it.next());
            if (Array.get(0, c#lastUsed) < gen - 1i64) { c#group.release(); it.remove() } else ();
            sweepFrom(it, gen)
        }
    }

    def cachedOf(o: Object): CachedGroup = unchecked_cast(o as CachedGroup)

    /// 控えを全部、今の encoder の group 1 の置き場（submit の後に手放す）へ移す。
    def retireCachedGroups(m: Materials): Unit \ IO =
        let MaterialsData.MaterialsData(s) = m;
        retireFrom(s#groupCache.values().iterator(), s#groups);
        s#groupCache.clear()

    def retireFrom(it: Iterator[Object], groups: Ref[List[BindGroup], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (not it.hasNext()) ()
        else {
            Ref.put(cachedOf(it.next())#group :: Ref.get(groups), groups);
            retireFrom(it, groups)
        }
    }

    /// 値の buffer を作り直した時に呼ぶ（前の buffer を指す控えは二度と当たらないので手放す物へ回す）。
    def renewValuesBuffer(m: Materials, bytes: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Array.get(0, s#values).destroy();
        Array.put(createValueBuffer(s#gpu, bytes), 0, s#values);
        Array.put(Array.get(0, s#valuesSerial) + 1i64, 0, s#valuesSerial);
        retireCachedGroups(m)
    }

    def storeTexture(m: Materials, handle: Int32, texture: GpuTexture): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Ref.put(Map.insert(handle, texture, Ref.get(s#store)), s#store)
    }

    /// 次の絵の通し番号。
    def nextTextureSerial(m: Materials): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let n = Array.get(0, s#textureSerial) + 1i64;
        Array.put(n, 0, s#textureSerial);
        n
    }

    // ── 材質の program ──

    /// 版 kind の材質をこの描き手が描けるか。
    pub def isDrawable(kind: ProgramKind): Bool = not Render3d.ProgramKey.coverageOfKind(kind)

    /// 問い合わせ requests に順の番号で答える（描けない版と組めない材質は 0）。答えた表は current に控え、行の欄 1（問い合わせの番号）で引く。
    /// 初めての材質はここで組み、noteBuild(名前) を呼ぶ。
    pub def resolve(m: Materials, noteBuild: String -> Unit \ IO, requests: Vector[MaterialRequest]): Vector[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let programs = programsFor(m, noteBuild, requests);
        Ref.put(programs, s#current);
        ordersOf(programs)
    }

    /// 問い合わせ requests の program の並び（描けない版と組めない材質は None。current には控えない — 持ち越した行が自分の並びを持つ・Render3d.StaticRows）。
    pub def programsFor(m: Materials, noteBuild: String -> Unit \ IO, requests: Vector[MaterialRequest]): Vector[Option[Program]] \ IO =
        requests |> Vector.map(match (fields, kind) -> if (isDrawable(kind)) programOf(m, noteBuild, fields, kind) else None)

    /// program の並びの順の番号（無ければ 0）。
    pub def ordersOf(programs: Vector[Option[Program]]): Vector[Int32] =
        Vector.map(p -> p |> Option.map(x -> x#id) |> Option.getWithDefault(0), programs)

    /// 今の prepare の問い合わせの順の program（resolve が控えた物）。
    pub def currentPrograms(m: Materials): Vector[Option[Program]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Ref.get(s#current)
    }

    /// 材質 fields の program を引く。無ければ組む。同じ鍵で中身（木）が違えば、鍵に "#番号" を足した次の鍵を引く（Render3d.MaterialCacheCheck.verifyHit）。
    // WhyNot: 同じ鍵で中身の違う材質を、その鍵の 1 つの置き場で組み直さない — 2 つが同じコマに来ると毎コマ組み直し、持ち越した行が前の program を指したまま残る。
    def programOf(m: Materials, noteBuild: String -> Unit \ IO, fields: Scene3d.MaterialFields, kind: ProgramKind): Option[Program] \ IO =
        let key = materialKey(fields, kind);
        programAt(m, noteBuild, fields, kind, key, key, 1)

    def programAt(m: Materials, noteBuild: String -> Unit \ IO, fields: Scene3d.MaterialFields, kind: ProgramKind, base: String, key: String, next: Int32): Option[Program] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        match Map.get(key, Ref.get(s#programs)) {
            case Some(found) => match Render3d.MaterialCacheCheck.verify(found#built, fields) {
                case Render3d.MaterialCacheCheck.Verdict.Known(built) =>
                    Ref.put(Map.insert(key, { built = built | found }, Ref.get(s#programs)), s#programs);
                    found#program
                case Render3d.MaterialCacheCheck.Verdict.SameTree(built) =>
                    Array.put(Array.get(0, s#remade) + 1, 0, s#remade);
                    Ref.put(Map.insert(key, { built = built | found }, Ref.get(s#programs)), s#programs);
                    found#program
                case Render3d.MaterialCacheCheck.Verdict.Differs => programAt(m, noteBuild, fields, kind, base, "${base}#${Int32.toString(next)}", next + 1)
            }
            case None =>
                let slot = buildSlot(m, noteBuild, key, fields, kind);
                Ref.put(Map.insert(key, slot, Ref.get(s#programs)), s#programs);
                slot#program
        }
    }

    def buildSlot(m: Materials, noteBuild: String -> Unit \ IO, key: String, fields: Scene3d.MaterialFields, kind: ProgramKind): ProgramSlot \ IO =
        noteBuild("scene3d:material:wgsl:" + key);
        { program = compileProgram(m, fields, kind), built = Render3d.MaterialCacheCheck.makeBuilt(fields) }

    def releaseProgram(p: Program): Unit \ IO =
        p#fragment.release();
        p#layout.release()

    /// 材質の frag を組む（読む絵の組は GL と同じく上限で切る）。組めなければ名前ごとに 1 回知らせて None。字が無い形（ブラウザの表に無い）も None。
    def compileProgram(m: Materials, fields: Scene3d.MaterialFields, kind: ProgramKind): Option[Program] \ IO =
        let MaterialsData.MaterialsData(s) = m;
        let (spec, emission, metallicRoughness) = ShaderDoc.limitMaterialTexReads(Scene3d.Backend.maxMaterialTextures(), fields#spec, fields#emission, fields#metallicRoughnessShade);
        let wgsl = ShaderGen.Wgsl.compile3dWithBump(spec, emission, metallicRoughness, fields#bumpField, Render3d.ProgramKey.materialOcclusionOfKind(kind), 1, Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.screenReflectionsOfKind(kind));
        let fragment = Render3d.ShaderLibrary.materialWgsl(s#shaders, kind, fields#cutout, wgsl);
        let vertex = Render3d.ShaderLibrary.optionalWgsl(s#shaders, vertexKeyOf(Render3d.ProgramKey.uvOfKind(kind), Render3d.ProgramKey.readsUv2(kind), Render3d.ProgramKey.skinnedOfKind(kind), Render3d.ProgramKey.variantOfKind(kind)#psx, Render3d.ProgramKey.windOfKind(kind), Render3d.ProgramKey.vertexTintOfKind(kind)));
        match (fragment, vertex) {
            case (Some(f), Some(vs)) => compileModule(m, spec#name, kind, Render3d.ScenePlan.ReflectorPrepass.isReflector(kind, fields), wgsl, valuesDeclared(s#binding, f),
                valuesDeclared(s#binding, Render3d.ShaderLibrary.withMotion(true,fields,Render3dWgsl.withWaveGrid(spec,vs))))
            case _                  => None
        }

    def compileModule(m: Materials, name: String, kind: ProgramKind, redraws: Bool, wgsl: ShaderGen.Wgsl.MaterialWgsl, source: String, vertexSource: String): Option[Program] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let module = s#gpu.createShaderModule("fge material ${name}", source);
        let errors = TextSplit.lines(s#gpu.getCompilationInfo(module)) |> List.filter(l -> String.startsWith({ prefix = "Error" }, l));
        match errors {
            case first :: _ =>
                module.release();
                warnOnce(m, name, () -> Log.fellBack("scene3d", name, "頂点の色", "材質の WGSL を組めない（${first}）"));
                None
            case Nil =>
                let id = Array.get(0, s#nextId);
                Array.put(id + 1, 0, s#nextId);
                let texCount = List.length(wgsl#texReads);
                Some({ id = id, kind = kind, fragment = module, layout = createLayout(m, texCount, Render3d.ProgramKey.uvOfKind(kind) and Render3d.ProgramKey.normalMapOfKind(kind), Render3d.ProgramKey.lightmapOfKind(kind), Render3d.ProgramKey.windOfKind(kind), Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.temporalSsr(kind)),
                       slotCount = List.length(wgsl#slots), texCount = texCount, vertexSource = vertexSource, redraws = redraws })
        }
    }

    def warnOnce(m: Materials, name: String, say: Unit -> Unit \ ef): Unit \ ef + IO =
        let MaterialsData.MaterialsData(s) = m;
        let unseen = unsafe { Read[Global], Write[Global] } as IO {
            if (Set.memberOf(name, Ref.get(s#warned))) false
            else { Ref.put(Set.insert(name, Ref.get(s#warned)), s#warned); true }
        };
        if (unseen) say() else ()

    /// 値の宣言を binding の形に合わせる（Storage の時だけ uniform を読むだけの storage に替える）。
    def valuesDeclared(binding: ValuesBinding, wgsl: String): String = match binding {
        case ValuesBinding.Uniform => wgsl
        case ValuesBinding.Storage =>
            wgsl |> String.replace(src = "var<uniform> sg:", dst = "var<storage, read> sg:")
                 |> String.replace(src = "var<uniform> r3dDraw:", dst = "var<storage, read> r3dDraw:")
    }

    /// group 1 の layout（sg と r3dDraw は dynamic offset で行の値の位置を渡す）: 0 = sg・1 + 2k と 2 + 2k = 材質の絵と sampler・Render3dWgsl.drawBinding() = r3dDraw・その次の 2 つ = 法線マップと sampler・
    /// その次の 2 つ = lightmap と sampler（Render3dWgsl.drawDeclarations と同じ番号）。wind の版は sg と r3dDraw をvertex ステージにも見せる（Render3dWgsl.MeshVertex の風の宣言）。
    // WhyNot: 全部の版で sg と r3dDraw をvertex ステージに見せない — 風を使わない材質の layout まで変わる。
    def createLayout(m: Materials, texCount: Int32, normalMapped: Bool, lightmapped: Bool, wind: Bool, opaqueCopy: Bool, temporal: Bool): BindGroupLayout \ IO =
        let MaterialsData.MaterialsData(s) = m;
        let kind = match s#binding {
            case ValuesBinding.Uniform => BufferBindingType.UNIFORM
            case ValuesBinding.Storage => BufferBindingType.READ_ONLY_STORAGE
        };
        let desc = new BindGroupLayoutDesc("fge material");
        let draw = Render3dWgsl.drawBinding();
        let valueStages = if (wind) Int32.bitwiseOr(ShaderStage.VERTEX, ShaderStage.FRAGMENT) else ShaderStage.FRAGMENT;
        discard desc.dynamicBuffer(0, valueStages, kind).dynamicBuffer(draw, valueStages, kind);
        List.range(0, texCount) |> List.forEach(k ->
            discard desc.texture(1 + 2 * k, if (k == 0) valueStages else ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(2 + 2 * k, if (k == 0) valueStages else ShaderStage.FRAGMENT, SamplerBindingType.FILTERING));
        if (normalMapped) discard desc.texture(draw + 1, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(draw + 2, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING) else ();
        if (lightmapped) discard desc.texture(draw + 3, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(draw + 4, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING) else ();
        // 写しは textureLoad（距離・補間なし）と textureSampleLevel（色・Linear）の両方で読む。矩形は行ごとに変わらないので dynamic offset を持たない。
        if (opaqueCopy) {
            let at = ShaderGen.Wgsl.copyBinding();
            discard desc.texture(at, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(at + 1, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING).buffer(at + 2, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
            if(temporal) discard desc.buffer(at+8, ShaderStage.FRAGMENT, BufferBindingType.STORAGE) else ()
        } else ();
        s#gpu.createBindGroupLayout(desc)

    // ── 材質の絵 ──

    /// 行 list の材質の行が読む絵を作る（無ければ）。source = 場面の textures と全体の登録・textureById = 登録の絵の番号 → 2D の描き手の texture・
    /// gen = 今の世代。描き始める前に呼ぶ。
    pub def uploadTextures(m: Materials, source: TextureSource, registered: Registered, gen: Int64, list: SceneList): Unit \ IO =
        uploadTexturesFrom(m, uploadsOf(source, registered, gen), list, 0, rowCountOf(list))

    def uploadTexturesFrom(m: Materials, up: TextureUploads, list: SceneList, row: Int32, n: Int32): Unit \ IO =
        if (row >= n) ()
        else {
            if (kindAt(list, row) == SceneRowKind.Material and valuesAt(list, row) >= 0) materialAt(list, row) |> Option.forEach(f -> uploadRowTextures(m, up, list, row, f))
            else ();
            uploadTexturesFrom(m, up, list, row + 1, n)
        }

    /// uploadTextures の、行 rows の材質の絵だけを作る形（持ち越した行のうち、値を分け合わない行・Render3d.StaticRows）。
    pub def uploadTexturesAt(m: Materials, source: TextureSource, registered: Registered, gen: Int64, list: SceneList, rows: Vector[Int32]): Unit \ IO =
        let up = uploadsOf(source, registered, gen);
        rows |> Vector.forEach(row -> materialAt(list, row) |> Option.forEach(f -> uploadRowTextures(m, up, list, row, f)))

    /// uploadTextures の 1 回で行をまたいで変わらない物。srgbSeen・linearSeen = この 1 回で作り終えた絵の名前（mip のレベルを平均する色空間ごと。
    /// 同じ名前で同じ色空間なら表の鍵も同じ）。
    // WhyNot: 作り終えた名前を回をまたいで控えない — source（場面の textures）は回ごとに違い、別の場面では同じ名前が見つからない事がある。
    // WhyNot: 控えを Flix の Set にしない — 鍵の比べと木の道で、引くたびに割り当てる。名前の String は材質の値が持つ物で、HashSet は引くだけなら割り当てない。
    type alias TextureUploads = { source = TextureSource, registered = Registered, gen = Int64, srgbSeen = HashSet[String], linearSeen = HashSet[String] }

    def uploadsOf(source: TextureSource, registered: Registered, gen: Int64): TextureUploads \ IO =
        { source = source, registered = registered, gen = gen, srgbSeen = new HashSet(), linearSeen = new HashSet() }

    /// 行 row の reads と同じ並び（材質の絵 → 法線マップ → lightmap）で絵を作る。
    def uploadRowTextures(m: Materials, up: TextureUploads, list: SceneList, row: Int32, f: Scene3d.MaterialFields): Unit \ IO =
        rowTextureReadsOf(list, row, f) |> List.forEach(match (name, textureUse) -> ensureTexture(m, up, name, textureUse))

    /// 材質 f の行 row の絵の (名前, 使い方)（行の reads と同じ並び）。材質の絵の枚数は reads の数から法線マップと lightmap を引いた数。
    def rowTextureReadsOf(list: SceneList, row: Int32, f: Scene3d.MaterialFields): List[(String, Texture3d.TextureUse)] \ IO =
        let head = headAt(list, row);
        let normalMapped = hasFlag(list, row, flagNormalMap()) and Option.nonEmpty(f#normalMap);
        let lightmapped = hasFlag(list, row, flagLightmap()) and Option.nonEmpty(Scene3d.Backend.lightmapOfFields(head#fields));
        let colorCount = readCountAt(list, row) - (if (normalMapped) 1 else 0) - (if (lightmapped) 1 else 0);
        textureReadsOf(f, colorCount, normalMapped, lightmapped, head)

    /// 行 rows の材質の絵の (名前, 使い方) を uploadTexturesAt が作る順に並べ、同じ名前と色空間の 2 回目を除いた物。
    pub def textureReadsAt(list: SceneList, rows: Vector[Int32]): Vector[(String, Texture3d.TextureUse)] \ IO =
        let srgbSeen: HashSet[String] = new HashSet();
        let linearSeen: HashSet[String] = new HashSet();
        rows |> Vector.flatMap(row -> materialAt(list, row) |> Option.toList |> List.flatMap(f -> rowTextureReadsOf(list, row, f)) |> List.toVector)
             |> Vector.filter(match (name, textureUse) ->
                    (if (Texture3d.mipSpaceOf(textureUse) == Texture3d.ColorSpace.Srgb) srgbSeen else linearSeen).add(name))

    /// uploadTexturesAt の、textureReadsAt で先に集めた絵 reads を作る形（行ごとに材質を読み直さない）。
    pub def uploadReads(m: Materials, source: TextureSource, registered: Registered, gen: Int64, reads: Vector[(String, Texture3d.TextureUse)]): Unit \ IO =
        let up = uploadsOf(source, registered, gen);
        reads |> Vector.forEach(match (name, textureUse) -> ensureTexture(m, up, name, textureUse))

    /// 材質 f で頭の物 head を描く時に読む絵の (名前, 使い方)（並びは材質の絵 colorCount 枚 → 法線マップ → lightmap。行の reads と同じ）。
    def textureReadsOf(f: Scene3d.MaterialFields, colorCount: Int32, normalMapped: Bool, lightmapped: Bool, head: MeshDraw): List[(String, Texture3d.TextureUse)] =
        let normal = if (normalMapped) f#normalMap |> Option.map(n -> (n#texture, Texture3d.TextureUse.NormalMap)) |> Option.toList else Nil;
        let baked = if (lightmapped)
                        Scene3d.Backend.lightmapOfFields(head#fields) |> Option.map(lm -> (lm#texture, Texture3d.TextureUse.Lightmap(lm#colorSpace))) |> Option.toList
                    else Nil;
        let colors = Scene3d.Backend.materialTexReadsOf(f) |> List.take(colorCount) |> List.map(nf -> (fst(nf), Texture3d.TextureUse.MaterialTexture));
        List.flatten(colors :: normal :: baked :: Nil)

    /// 先に上げる材質 request（頭の物 head・形の buffer mesh）の program を組み、mp の描き先の pipeline を作り、読む絵を作って、絵の置き場の鍵を返す
    /// （描けない版と組めない材質は何もせず Nil・pipeline は形に要る頂点の属性（2 本目の uv・ジョイント）がある時だけ）。
    /// source・registered・gen は uploadTextures と同じ。初めての材質は noteBuild(名前) を呼び、source に無い "tex3d:" の絵は missing(名前) を呼ぶ。
    pub def preloadMaterial(m: Materials, noteBuild: String -> Unit \ IO, missing: String -> Unit \ IO, mp: MaterialPass, source: TextureSource, registered: Registered, gen: Int64,
                            request: MaterialRequest, head: MeshDraw, mesh: Option[MeshBuffers]): List[TextureSlot] \ IO =
        let (fields, kind) = request;
        let program = if (isDrawable(kind)) programOf(m, noteBuild, fields, kind) else None;
        program |> Option.toList |> List.flatMap(p -> {
            mesh |> Option.filter(b -> (not Render3d.ProgramKey.skinnedOfKind(p#kind) or Option.nonEmpty(b#skinAt)) and (not Render3d.ProgramKey.readsUv2(p#kind) or Option.nonEmpty(b#uv2At)))
                 |> Option.forEach(b -> discard pipelineOf(m, mp, p, b));
            let reads = textureReadsOf(fields, p#texCount, Render3d.ProgramKey.normalMapOfKind(p#kind), Render3d.ProgramKey.lightmapOfKind(p#kind), head);
            let up = uploadsOf(source, registered, gen);
            reads |> List.forEach(match (name, textureUse) -> ensureTexture(m, up, name, textureUse));
            let MaterialsData.MaterialsData(s) = m;
            let found = reads |> List.map(match (name, textureUse) -> (name, TextureTable3d.readOf(s#textures, gen, false, source, name, textureUse) |> Option.map(fst)));
            found |> List.forEach(match (name, slot) -> if (Option.isEmpty(slot) and String.startsWith(prefix = Texture3d.namePrefix(), name)) missing(name) else ());
            found |> List.filterMap(snd)
        })

    /// 絵 name を表の番号で作る。場面の絵は CPU で mip のレベルを作って上げ、全体の登録の絵は 2D の描き手の texture から mip つきの写しを GPU で作る（元の絵が作り直されたら作り直す。レンダーターゲットは写さずに借りる）。
    /// up の 1 回で同じ名前と色空間を作り終えていれば何もしない。
    def ensureTexture(m: Materials, up: TextureUploads, name: String, textureUse: Texture3d.TextureUse): Unit \ IO =
        let space = Texture3d.mipSpaceOf(textureUse);
        let seen = if (space == Texture3d.ColorSpace.Srgb) up#srgbSeen else up#linearSeen;
        if (seen.add(name)) ensureTextureNow(m, up, name, textureUse) else ()

    def ensureTextureNow(m: Materials, up: TextureUploads, name: String, textureUse: Texture3d.TextureUse): Unit \ IO =
        let MaterialsData.MaterialsData(s) = m;
        let average = Texture3d.mipAverageOf(Texture3d.mipSpaceOf(textureUse));
        let hit = TextureTable3d.findTexture(up#source, name);
        match (hit |> Option.flatMap(TextureTable3d.readOfHit(s#textures, up#gen, false, name, textureUse)), hit) {
            case (Some((slot, _)), Some(TextureHit.Own(t))) =>
                discard TextureTable3d.ensure(s#textures, destroyTexture(s#store), up#gen, slot, "", handle -> { noteTextureMade(m); uploadTexture3d(m, up, handle, average, t) })
            case (Some((slot, _)), Some(TextureHit.Registered(t))) =>
                discard TextureTable3d.ensure(s#textures, destroyTexture(s#store), up#gen, slot, "${t#texId}:${t#version}", handle -> { noteTextureMade(m); mipCopyTexture(m, up, name, handle, average, t) })
            case _ => ()
        }

    def noteTextureMade(m: Materials): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Array.put(Array.get(0, s#textureEpoch) + 1i64, 0, s#textureEpoch)
    }

    /// 材質の絵を作った（作り直した）回数。group 1 を持ち越す所（Render3d.WebGpuStatic の bundle）が、作り直した絵を読み続けないために見る。
    pub def textureEpochOf(m: Materials): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Array.get(0, s#textureEpoch)
    }

    /// 今の encoder の group 1 の置き場（submit の後に手放す）。
    pub def frameGroupsOf(m: Materials): Ref[List[BindGroup], Global] =
        let MaterialsData.MaterialsData(s) = m;
        s#groups

    /// 場面の環境マップの絵 name を、材質の絵と同じ置き場と mip の作り方で作り（無ければ）、その絵と mip のレベルの数を返す。
    /// 場面の textures に無い・作れない絵は None。
    // WhyNot: 上下を返して読む全体の登録の絵（レンダーターゲット）を借りて貼る道を持たない — 環境マップの絵の名前は Scene3d.environmentMap が Texture3d から作る "tex3d:" の名前だけで、全体の登録の絵は来ない。
    pub def ensureEnvironmentTexture(m: Materials, source: TextureSource, registered: Registered, gen: Int64, name: String): Option[(Texture, Int32)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        ensureTexture(m, uploadsOf(source, registered, gen), name, Texture3d.TextureUse.MaterialTexture);
        TextureTable3d.readOf(s#textures, gen, false, source, name, Texture3d.TextureUse.MaterialTexture)
            |> Option.flatMap(read -> Map.get(TextureTable3d.numberOf(s#textures, gen, fst(read)), Ref.get(s#store)))
            |> Option.map(g -> (g#texture, g#levels))
    }

    /// 2D の描き手の絵 t（名前 name）の mip つきの写し（平均の仕方 average）を GPU で作り、番号 handle で控える（レンダーターゲットは写さず、その texture を借りて控える。2D の描き手が絵を持っていないか、R32Float のレンダーターゲットなら None）。
    // WhyNot: レンダーターゲットの mip つきの写しを毎コマ作らない — 絵の大きさの分だけ GPU の手間が増え、レベル 0 だけを読む GL と絵が変わる。
    // WhyNot: レンダーターゲットでない絵を mip のレベル 1 つのまま借りて貼らない — 遠くの面がレベルを選べず、mip つきの写しを読む GL より細かくちらつく。
    def mipCopyTexture(m: Materials, up: TextureUploads, name: String, handle: Int32, average: Mip.Average, t: Scene3dRenderer.RegisteredTexture): Option[{ levels = Int32, bytes = Int64 }] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        (up#registered#textureById)(t#texId) |> Option.filter(source -> {
            // WhyNot: R32Float のレンダーターゲットを貼らない — 補間できない形式は材質の絵の枠（Linear も選べる）に入らず、group の誤りでそのコマの絵が全部消える。
            let isUnreadable = t#renderTarget and RenderPaint.Internal.WebGpuPipelines.isR32Float(source);
            if (isUnreadable) warnOnce(m, "@r32-target:${name}", () -> Log.warn("scene3d: WebGPU の材質は R32Float の Pass '${name}' を読めない — 0（黒・透明）で読む（RenderTarget.withHdr の Rgba16Float にする）")) else ();
            not isUnreadable
        }) |> Option.map(source -> {
            if (t#renderTarget) {
                // 所有者は TargetTable。毎フレーム同じ view の内容だけが更新される。
                storeTexture(m, handle, { texture = source, levels = 1, borrowed = true, grid = None, serial = nextTextureSerial(m) });
                { levels = 1, bytes = 0i64 }
            } else {
                (up#registered#noteCopy)();
                let copy = Render3d.WebGpuMipmaps.copyOf(s#mipmaps, up#registered#encoding, "fge material mip copy ${t#texId}", source, average);
                storeTexture(m, handle, { texture = copy#texture, levels = copy#levels, borrowed = false, grid = None, serial = nextTextureSerial(m) });
                { levels = copy#levels, bytes = copy#bytes }
            }
        })
    }

    /// 場面の絵 t を上げて番号 handle で控える。ARGB の絵は CPU で段を作って上げ、機種の側の絵はレベル 0 へ写して上の段を GPU で作る
    /// （写せなければ None）。
    // WhyNot: ARGB の絵の段を GPU に作らせない — WebGPU に generateMipmap は無く、CPU の描き出しと同じ Mip.build の段にそろえる（GL の CPU の段と同じ鍵）。
    def uploadTexture3d(m: Materials, up: TextureUploads, handle: Int32, average: Mip.Average, t: Texture3d.Texture3d): Option[{ levels = Int32, bytes = Int64 }] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        match Texture3d.computeGridOf(t) {
            case Some(cfg) =>
                let w = Texture3d.width(t);
                let h = Texture3d.height(t);
                let (grid, stride) = match Texture3d.sourceOf(t) {
                    case Texture3d.Source.Argb(pixels) =>
                        (new ComputeGrid2D(s#gpu,w,h,cfg#hz,cfg#step,cfg#resolve,cfg#a,cfg#b,cfg#c,RenderTexture.argbBytes(pixels)),28i64)
                    case _ => (new ComputeGrid2D(s#gpu,w,h,cfg#hz,cfg#step,cfg#resolve,cfg#a,cfg#b,cfg#c),24i64)
                };
                storeTexture(m, handle, { texture = grid.output(), levels = 1, borrowed = false, grid = Some(grid), serial = nextTextureSerial(m) });
                Some({ levels = 1, bytes = Int32.toInt64(w * h) * stride })
            case None =>
                match Texture3d.sourceOf(t) {
                    case Texture3d.Source.PlatformImage(key) => uploadPlatformImage(m, up, handle, average, key, t)
                    case Texture3d.Source.Argb(pixels) =>
                        let chain = Mip.build(average, { width = Texture3d.width(t), height = Texture3d.height(t), pixels = pixels });
                        let levels = List.length(chain);
                        let texture = s#gpu.createTexture("fge material ${Texture3d.name(t)}", Texture3d.width(t), Texture3d.height(t), TextureFormat.BGRA8_UNORM,
                                                          Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), levels, 1);
                        chain |> List.forEachWithIndex((level, td) -> s#gpu.writeTexture(texture, level, 0, 0, td#width, td#height, RenderTexture.argbBytes(td#pixels), 0, td#width * 4));
                        storeTexture(m, handle, { texture = texture, levels = levels, borrowed = false, grid = None, serial = nextTextureSerial(m) });
                        Some({ levels = levels, bytes = List.foldLeft((acc, td) -> acc + Int32.toInt64(td#width * td#height * 4), 0i64, chain) })
                    case Texture3d.Source.Rgba16Float(halves) =>
                        let chain = Mip.buildRgba16Float(Texture3d.width(t), Texture3d.height(t), halves);
                        let levels = List.length(chain);
                        let texture = s#gpu.createTexture("fge material ${Texture3d.name(t)}", Texture3d.width(t), Texture3d.height(t), TextureFormat.RGBA16_FLOAT,
                                                          Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), levels, 1);
                        chain |> List.forEachWithIndex((level, entry) -> {
                            let (w, h, bits) = entry;
                            s#gpu.writeTexture(texture, level, 0, 0, w, h, halfBytes(bits), 0, w * 8)
                        });
                        storeTexture(m, handle, { texture = texture, levels = levels, borrowed = false, grid = None, serial = nextTextureSerial(m) });
                        Some({ levels = levels, bytes = List.foldLeft((acc, entry) -> { let (w, h, _) = entry; acc + Int32.toInt64(w * h * 8) }, 0i64, chain) })
                }
        }
    }

    /// half の bit の列を little-endian のバイトにする（rgba16float の 1 画素 8 バイト）。
    def halfBytes(bits: Vector[Int16]): ByteBuffer \ IO =
        let arr = unchecked_cast(bits as Array[Int16, Global]);
        let bytes = ByteBuffer.allocateDirect(Int32.max(8, Vector.length(bits) * 2)).order(ByteOrder.LITTLE_ENDIAN);
        discard bytes.asShortBuffer().put(arr);
        bytes

    /// 機種の側の絵 key（大きさは t の物）を段つきの texture のレベル 0 へ写し、上の段を作る pass を up の encoder へ積んで、番号 handle で控える（写せなければ texture を捨てて None）。
    // WhyNot: GL のように段を素の値のまま平均しない — 同じ置き場の ARGB の絵と全体の登録の絵の写しは average（Mip.build と同じ決まり）で作っていて、絵の出どころで遠くの面の色がずれる。
    // WhyNot: 写した後に頁の ImageBitmap を手放さない — 2 つの部屋が同じ絵を貼ると後の部屋が同じ key でまた写す（GL の texImagePlatform も手放さない）。
    // WhyNot: 口が無い（デスクトップ）時に知らせない — デスクトップの ImageDecoder は機種の側の絵を作らず、来るのは bench が手で作った時だけ。
    def uploadPlatformImage(m: Materials, up: TextureUploads, handle: Int32, average: Mip.Average, key: String, t: Texture3d.Texture3d): Option[{ levels = Int32, bytes = Int64 }] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Ref.get(s#platformImages) |> Option.flatMap(images -> uploadPlatformImageWith(m, images, up, handle, average, key, t))
    }

    /// uploadPlatformImage の、写す口 images がある時。今写せない絵は texture を作らずに None（作り直しを待つ間のコマごとに段つきの texture を作って捨てない）。
    // WhyNot: usage から COPY_SRC を外さない — Dawn の門が段を読み戻して Mip.build と比べる（全体の登録の絵の写しも同じ usage）。
    def uploadPlatformImageWith(m: Materials, images: PlatformImages, up: TextureUploads, handle: Int32, average: Mip.Average, key: String, t: Texture3d.Texture3d): Option[{ levels = Int32, bytes = Int64 }] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let (width, height) = (Texture3d.width(t), Texture3d.height(t));
        if (not images#has(key, width, height)) {
            warnPlatformImageOnce(m, key, "頁に ${Int32.toString(width)} × ${Int32.toString(height)} の ImageBitmap が無い");
            None
        } else {
            let levels = TextureTable3d.levelsOf(width, height);
            let usage = Int32.bitwiseOr(Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST),
                                        Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.COPY_SRC));
            let texture = s#gpu.createTexture("fge material ${Texture3d.name(t)}", width, height, TextureFormat.RGBA8_UNORM, usage, levels, 1);
            if (images#copy(key, texture)) {
                let bytes = Render3d.WebGpuMipmaps.buildMipLevels(s#mipmaps, up#registered#encoding, texture, levels, average);
                storeTexture(m, handle, { texture = texture, levels = levels, borrowed = false, grid = None, serial = nextTextureSerial(m) });
                Some({ levels = levels, bytes = bytes })
            } else {
                texture.destroy();
                warnPlatformImageOnce(m, key, "copyExternalImageToTexture で写せない");
                None
            }
        }
    }

    /// 機種の側の絵 key を上げられなかった事を、key ごとに初回 1 回だけ知らせる。
    def warnPlatformImageOnce(m: Materials, key: String, reason: String): Unit \ IO =
        warnOnce(m, "@platform:${key}", () -> Log.fellBack("scene3d", "機種の側の絵 ${key}", "絵なし（黒）", reason))

    def destroyTexture(store: Ref[Map[Int32, GpuTexture], Global]): Int32 -> Unit \ IO =
        handle -> unsafe { Read[Global], Write[Global] } as IO {
            Map.get(handle, Ref.get(store)) |> Option.forEach(g -> match g#grid {
                case Some(grid) => grid.close()
                case None => if (g#borrowed) () else g#texture.destroy()
            });
            Ref.put(Map.remove(handle, Ref.get(store)), store)
        }

    // ── 値 ──

    /// 値 bytes（区画のそろえの余りを含めて呼ぶ側が見積もる）が今の encoder の値の buffer の空きに入るか。
    pub def hasRoom(m: Materials, bytes: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        roundUp(Array.get(0, s#valuesUsed), valueAlignBytes()) + bytes <= capacityOf(m)
    }

    def capacityOf(m: Materials): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Int64.tryToInt32(Array.get(0, s#values).size()) |> Option.getWithDefault(Int32.maxValue())
    }

    /// 行 list の values を値の buffer の空きへ書き、書いた位置（バイト）を返す。呼ぶ前に hasRoom で確かめ、入らなければ submit しておく。
    /// それでも入らない（buffer を使っていない時に 1 つの場面で足りない）なら、buffer を要る大きさか倍の大きい方へ作り直す。
    // WhyNot: ここで submit しない — 同じ場面の 1 体ごとの値を先に送ってあり、submit すると次の場面がそれを頭から上書きする（Render3d.WebGpuRenderer.stageScene）。
    pub def sendValues(m: Materials, list: SceneList): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let floats = Array.length(list#values);
        let bytes = 4 * floats;
        let capacity = capacityOf(m);
        if (Array.get(0, s#valuesUsed) == 0 and bytes > capacity) renewValuesBuffer(m, Int32.max(bytes, 2 * capacity)) else ();
        let at = roundUp(Array.get(0, s#valuesUsed), valueAlignBytes());
        if (at + bytes > capacityOf(m)) {
            warnValuesOnce(m, "scene3d: 材質の値（${Int32.toString(at + bytes)} バイト）が値の buffer（${Int32.toString(capacityOf(m))} バイト）に入らない — この行の材質は書かずに描く（呼ぶ側が reserveValues で場面の分を先に取る）");
            at
        } else {
            let data = ByteBuffer.allocateDirect(Int32.max(4, bytes)).order(ByteOrder.LITTLE_ENDIAN);
            discard data.asFloatBuffer().put(list#values);
            s#gpu.writeBuffer(Array.get(0, s#values), Int32.toInt64(at), data, 0, bytes);
            Array.put(at + bytes, 0, s#valuesUsed);
            at
        }
    }

    /// 場面 1 つの材質の値 bytes（そろえの余りを含めて呼ぶ側が見積もる）を、空の値の buffer に入るようにする（入らなければ要る大きさか倍の大きい方へ作り直す）。
    /// 呼ぶ前に hasRoom が偽なら submit しておく（buffer を使っていない時だけ作り直す）。
    // WhyNot: 行ごとの sendValues の作り直しだけに任せない — 作り直せるのは buffer が空の時だけで、点光源の影の面ごとの行が続くと 2 本目から先は空でなく、
    //   場面の合計が buffer を超えた所から書けずに材質が黒くなる。場面の合計で先に取る。
    pub def reserveValues(m: Materials, bytes: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let capacity = capacityOf(m);
        if (Array.get(0, s#valuesUsed) == 0 and bytes > capacity) renewValuesBuffer(m, Int32.max(bytes, 2 * capacity)) else ()
    }

    /// 値の buffer の知らせを 1 回だけ出す。
    def warnValuesOnce(m: Materials, line: String): Unit \ IO = warnOnce(m, "@values", () -> Log.warn(line))

    def roundUp(n: Int32, step: Int32): Int32 = ((n + step - 1) / step) * step

    // ── 描く ──

    /// pass の中で今付けている pipeline（同じ物を付け直さないための鍵）。Shape(pass の番号, 頂点のバイト数, 骨つきか) = 頂点の色の pipeline・
    /// Material(program の順の番号, 頂点のバイト数) = 材質の pipeline・Billboard = ビルボードの pipeline（group 1 は 2D の描き手の絵の group）。
    pub enum BoundPipeline with Eq {
        case Unbound
        case Shape(Int32, Int32, Bool)
        case Material(Int32, Int32)
        case Billboard
    }

    /// 材質の行を描く pass の付け方の材料。base = 行の values を送った位置（バイト）・values = その buffer・programs = 行の欄 1 が引く program の並び・
    /// format・samples = 描き先・sceneLayout = group 0 の layout・sceneLayoutCode = その layout の番号（WebGpuRenderer.layoutCodeOf）・poseLayout = group 2（姿勢）の layout・hasPoses = pass の頭で group 2 を付けたか・
    /// bound = 今の pipeline・groupRow = 最後に group 1 を付けた行（要素 1 つ・-1 = 付けていないか、付けた物が材質の group でない）・
    /// groups = 作った group 1 の置き場（今の encoder の物は frameGroupsOf・bundle に積む物は bundle の持ち主の置き場）・
    /// cacheable = 値が Materials の値の buffer（valuesBufferOf）にあり、group 1 をコマをまたいで控えてよいか（持ち越した集まりの bundle は自分の buffer を持つので偽）・
    /// copy = 写しを読む材質が束ねる写し（None は何も無い写し）。
    pub type alias MaterialPass = {
        base = Int32, values = Buffer, programs = Vector[Option[Program]], format = RenderTarget.Format, samples = Int32, sceneLayout = BindGroupLayout, sceneLayoutCode = Int32,
        poseLayout = BindGroupLayout, hasPoses = Bool, bound = Ref[BoundPipeline, Global], groupRow = Array[Int32, Global], groups = Ref[List[BindGroup], Global],
        cacheable = Bool, copy = Option[CopyBinding]
    }

    /// 写しを読む材質の group 1 へ束ねる写し。view = RGBA16F の写しの絵・frame = 場面の矩形の vec4f（x・上からの y・映り込みを辿る歩数・mip の一番小さい段）の buffer。
    /// 場面が写しを作れない時（作らないコマ・標本つきの描き先）は None で、Materials が持つ何も無い写しを束ねる。
    pub type alias CopyBinding = { view = TextureView, frame = Buffer, history = Buffer, bytes = Int64 }

    /// 行 row の材質の pipeline と group 1 を pass に付ける（描けない行は偽。骨つきの材質は pass に姿勢の group が無いか、形にジョイントが無ければ偽・
    /// lightmap の材質は形に 2 本目の uv が無ければ偽）。前の材質の行と同じ付け方（flagSameBinding）の行は group を付け直さない。
    pub def bindRow(m: Materials, mp: MaterialPass, pass: RenderCommands, list: SceneList, row: Int32, mesh: MeshBuffers): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let handle = materialHandleAt(list, row);
        let current = mp#programs;
        let program = if (handle >= 0 and handle < Vector.length(current)) Vector.get(handle, current) else None;
        let valuesOk = valuesAt(list, row) >= 0;
        match program {
            case Some(p) if valuesOk and (not Render3d.ProgramKey.skinnedOfKind(p#kind) or (mp#hasPoses and Option.nonEmpty(mesh#skinAt))) and (not Render3d.ProgramKey.readsUv2(p#kind) or Option.nonEmpty(mesh#uv2At)) =>
                let key = BoundPipeline.Material(p#id, mesh#stride);
                if (Ref.get(mp#bound) == key) () else {
                    pass.setPipeline(pipelineOf(m, mp, p, mesh));
                    Ref.put(key, mp#bound);
                    Array.put(-1, 0, mp#groupRow)
                };
                let reuse = hasFlag(list, row, flagSameBinding()) and Array.get(0, mp#groupRow) >= 0;
                if (reuse) () else {
                    // WhyNot: sg の offset を at + valueAlignBytes() にしない — sg の区画の頭のずれは makeGroup が group の binding の offset に入れてあり、2 つとも行の頭の at を足す。
                    let at = mp#base + 4 * valuesAt(list, row);
                    pass.setBindGroup(1, buildGroup(m, mp, p, list, row), Array#{at, at} @ Global);
                    Array.put(row, 0, mp#groupRow)
                };
                true
            case _ => false
        }
    }

    /// 行 row の group 1（値の buffer と、reads の絵と sampler。並びは材質の絵 → 法線マップ → lightmap。行の値の位置は付ける時の dynamic offset）。
    /// cacheable な pass は、同じ鍵（program・値の buffer の世代・絵ごとの通し番号と sampler）の group を前のコマから引く。
    /// 控えに入れない group は submit の後に手放す。
    def buildGroup(m: Materials, mp: MaterialPass, p: Program, list: SceneList, row: Int32): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        // WhyNot: 写しを読む材質の group を控えない — 写しの絵は場面の描き先ごと・コマごとに変わり、控えの鍵に入らない。
        if (not mp#cacheable or Render3d.ProgramKey.opaqueCopyOfKind(p#kind)) {
            let group = makeGroup(m, mp, p, list, row);
            Ref.put(group :: Ref.get(mp#groups), mp#groups);
            group
        } else {
            let key = groupKeyOf(m, p, list, row);
            let found = s#groupCache.get(key);
            if (not Objects.isNull(found)) {
                let c = cachedOf(found);
                Array.put(Array.get(0, s#frame), 0, c#lastUsed);
                Array.put(Array.get(1, s#groupStats) + 1i64, 1, s#groupStats);
                c#group
            } else {
                if (s#groupCache.size() >= groupCacheLimit()) retireCachedGroups(m) else ();
                let group = makeGroup(m, mp, p, list, row);
                let made: CachedGroup = { group = group, lastUsed = Array#{Array.get(0, s#frame)} @ Global };
                discard s#groupCache.put(key, unchecked_cast(made as Object));
                group
            }
        }
    }

    /// group 1 の控えの鍵: program の番号・値の buffer の世代・読む絵ごとの (通し番号, sampler の番号)。
    /// 値の区画の大きさは program で決まり、layout も program が持つので鍵に入れない。
    // WhyNot: 行の値の位置を鍵に入れない — 位置は付けるたびに dynamic offset で渡すので、入れると物が視錐台を出入りして行がずれるたびに外れる。
    def groupKeyOf(m: Materials, p: Program, list: SceneList, row: Int32): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let store = Ref.get(s#store);
        let sb = new StringBuilder();
        discard sb.append(p#id).append(':').append(Array.get(0, s#valuesSerial));
        let put = (k: Int32) -> {
            let serial = Map.get(readAt(list, row, k, 0), store) |> Option.map(g -> g#serial) |> Option.getWithDefault(0i64);
            discard sb.append('|').append(serial).append(',').append(2 * readAt(list, row, k, 2) + readAt(list, row, k, 1))
        };
        let normalMapped = Render3d.ProgramKey.uvOfKind(p#kind) and Render3d.ProgramKey.normalMapOfKind(p#kind);
        List.range(0, p#texCount) |> List.forEach(put);
        if (normalMapped) put(p#texCount) else ();
        if (Render3d.ProgramKey.lightmapOfKind(p#kind)) put(MaterialValues.lightmapReadAt(p#texCount, normalMapped)) else ();
        sb.toString()
    }

    /// 行 row の group 1 を作る（数を数える）。値の区画は buffer の頭から数え、行の値の位置は bindRow の dynamic offset が足す。
    def makeGroup(m: Materials, mp: MaterialPass, p: Program, list: SceneList, row: Int32): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        Array.put(Array.get(0, s#groupStats) + 1i64, 0, s#groupStats);
        let buffer = mp#values;
        let desc = new BindGroupDesc("fge material", p#layout);
        discard desc.buffer(Render3dWgsl.drawBinding(), buffer, 0i64, drawValueBytesOf(p#kind));
        discard desc.buffer(0, buffer, Int32.toInt64(valueAlignBytes()), Int32.toInt64(roundUp(4 * p#slotCount, 16)));
        let store = Ref.get(s#store);
        let textureAt = (k: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Map.get(readAt(list, row, k, 0), store) |> Option.map(g -> g#texture) |> Option.getWithDefault(s#blank) };
        let samplerAt = (k: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Array.get(2 * readAt(list, row, k, 2) + readAt(list, row, k, 1), s#samplers) };
        putTexturesFrom(desc, textureAt, samplerAt, 0, p#texCount);
        let normalMapped = Render3d.ProgramKey.uvOfKind(p#kind) and Render3d.ProgramKey.normalMapOfKind(p#kind);
        let draw = Render3dWgsl.drawBinding();
        if (normalMapped) discard desc.textureView(draw + 1, textureAt(p#texCount).defaultView()).sampler(draw + 2, samplerAt(p#texCount)) else ();
        if (Render3d.ProgramKey.lightmapOfKind(p#kind)) {
            let k = MaterialValues.lightmapReadAt(p#texCount, normalMapped);
            discard desc.textureView(draw + 3, textureAt(k).defaultView()).sampler(draw + 4, samplerAt(k))
        } else ();
        if (Render3d.ProgramKey.opaqueCopyOfKind(p#kind)) {
            let at = ShaderGen.Wgsl.copyBinding();
            let (view, frame) = match mp#copy {
                case Some(c) => (c#view, c#frame)
                case None    => (s#emptyCopy.defaultView(), s#emptyFrame)
            };
            discard desc.textureView(at, view).sampler(at + 1, Array.get(3, s#samplers)).buffer(at + 2, frame, 0i64, 16i64);
            if(Render3d.ProgramKey.temporalSsr(p#kind)) match mp#copy {
                case Some(c) => discard desc.buffer(at+8,c#history,0i64,c#bytes)
                case None => discard desc.buffer(at+8,s#emptyHistory,0i64,96i64)
            } else ()
        } else ();
        s#gpu.createBindGroup(desc)
    }

    /// 材質の絵の k 番目から n の前までを desc の 1 + 2k（絵）と 2 + 2k（sampler）へ。
    def putTexturesFrom(desc: BindGroupDesc, textureAt: Int32 -> Texture \ IO, samplerAt: Int32 -> Sampler \ IO, k: Int32, n: Int32): Unit \ IO =
        if (k >= n) ()
        else {
            discard desc.textureView(1 + 2 * k, textureAt(k).defaultView()).sampler(2 + 2 * k, samplerAt(k));
            putTexturesFrom(desc, textureAt, samplerAt, k + 1, n)
        }

    /// 材質の pipeline の鍵。program = program の番号・format = 描き先の形式の番号・samples = 標本の数・stride = 頂点のバイト数。
    type alias MaterialPipelineKey = { program = Int32, format = Int32, samples = Int32, stride = Int32, sceneLayout = Int32 }

    // WhyNot: レコードを Map の鍵に直に使わない — レコードは Order を持てない。並べ方は materialPipelineSlotOf の 1 か所だけにして、呼ぶ側は欄の名前で書く。
    enum MaterialPipelineSlot with Eq, Order {
        case MaterialPipelineSlot(Int32, Int32, Int32, Int32, Int32)
    }

    def materialPipelineSlotOf(k: MaterialPipelineKey): MaterialPipelineSlot =
        MaterialPipelineSlot.MaterialPipelineSlot(k#program, k#format, k#samples, k#stride, k#sceneLayout)

    /// program p で形 mesh を mp の描き先へ描く pipeline（無ければ作る）。表の面は時計回りで、両面の材質だけ裏を間引かない。深度は LESS で書く（描き直す program は、環境マップ版が書いた同じ深度を通す LESS_EQUAL）。
    /// 半透明の版は深度を読むが書かず、GL の Render3d.GlRows.drawBlendedSpan と同じ混ぜ方（色は SRC_ALPHA・ONE_MINUS_SRC_ALPHA、α は ONE・ONE_MINUS_SRC_ALPHA）で重ねる。
    /// 骨つきの版は group 2（姿勢）と、形の版のジョイントの番号と重み（location 14・15）を読む（呼ぶ側が mesh#skinAt のある形だけを渡す）。
    /// lightmap の版は 2 本目の uv（location 13）を読む（呼ぶ側が mesh#uv2At のある形だけを渡す）。
    def pipelineOf(m: Materials, mp: MaterialPass, p: Program, mesh: MeshBuffers): RenderPipeline \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        // WhyNot: pipeline を program だけで控えない — ベイクした影の場面（+smask）では、ベイクしていない物が +smask でない program で描かれるのに group 0 の layout は場面の変種の物で、
        //   別の layout の場面で同じ program を引くと layout の合わない pipeline で描くことになる（WebGPU は draw を捨てる）。
        let key = materialPipelineSlotOf({ program = p#id, format = WebGpuPipelines.formatCode(mp#format), samples = mp#samples, stride = mesh#stride, sceneLayout = mp#sceneLayoutCode });
        match Map.get(key, Ref.get(s#pipelines)) {
            case Some(found) => found
            case None =>
                let desc = new RenderPipelineDesc("fge material");
                let skinned = Render3d.ProgramKey.skinnedOfKind(p#kind);
                discard desc.bindGroupLayout(mp#sceneLayout).bindGroupLayout(p#layout).vertex(vertexModuleOf(m, p), "vs_main").fragment(p#fragment, "fs_main");
                if (skinned) discard desc.bindGroupLayout(mp#poseLayout) else ();
                discard desc.vertexBuffer(mesh#stride, false).attribute(VertexFormat.FLOAT32X3, 0, 0).attribute(VertexFormat.FLOAT32X3, 12, 1).attribute(VertexFormat.FLOAT32X3, 24, 2);
                if (Render3d.ProgramKey.uvOfKind(p#kind)) discard desc.attribute(VertexFormat.FLOAT32X2, 36, 11).attribute(VertexFormat.FLOAT32X4, 44, 12) else ();
                if (Render3d.ProgramKey.readsUv2(p#kind) and not skinned) mesh#uv2At |> Option.forEach(at -> discard desc.attribute(VertexFormat.FLOAT32X2, at, 13)) else ();
                if (skinned) mesh#skinAt |> Option.forEach(at -> discard desc.attribute(VertexFormat.FLOAT32X4, at, 14).attribute(VertexFormat.FLOAT32X4, at + 16, 15)) else ();
                discard desc.vertexBuffer(Render3dWgsl.instanceBytes(), true);
                discard desc.attribute(VertexFormat.FLOAT32X4, 0, 3).attribute(VertexFormat.FLOAT32X4, 16, 4);
                discard desc.attribute(VertexFormat.FLOAT32X4, 32, 5).attribute(VertexFormat.FLOAT32X4, 48, 6);
                discard desc.attribute(VertexFormat.FLOAT32X4, 64, 7).attribute(VertexFormat.FLOAT32X4, 80, 8);
                discard desc.attribute(VertexFormat.FLOAT32X4, 96, 9).attribute(VertexFormat.FLOAT32X4, 112, 10);
                discard desc.colorTarget(WebGpuPipelines.textureFormatOf(mp#format));
                if (Render3d.ProgramKey.blendOfKind(p#kind) and mp#format != RenderTarget.Format.R32Float)
                    discard desc.blend(BlendFactor.SRC_ALPHA, BlendFactor.ONE_MINUS_SRC_ALPHA, BlendOperation.ADD, BlendFactor.ONE, BlendFactor.ONE_MINUS_SRC_ALPHA, BlendOperation.ADD)
                else ();
                discard desc.primitive(PrimitiveTopology.TRIANGLE_LIST, FrontFace.CW, if (Render3d.ProgramKey.doubleSidedOfKind(p#kind)) CullMode.NONE else CullMode.BACK);
                discard desc.depthStencil(TextureFormat.DEPTH24_PLUS, not Render3d.ProgramKey.blendOfKind(p#kind), if (p#redraws) CompareFunction.LESS_EQUAL else CompareFunction.LESS).multisample(mp#samples);
                let made = s#gpu.createRenderPipeline(desc);
                Ref.put(Map.insert(key, made, Ref.get(s#pipelines)), s#pipelines);
                made
        }
    }

    /// program p の材質の頂点シェーダー。頂点の入力が同じでも移動の式が違えばモジュールを分ける。
    def vertexModuleOf(m: Materials, p: Program): ShaderModule \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let MaterialsData.MaterialsData(s) = m;
        let key = p#vertexSource;
        match Map.get(key, Ref.get(s#vertexModules)) {
            case Some(found) => found
            case None =>
                let made = s#gpu.createShaderModule("fge material vs", p#vertexSource);
                Ref.put(Map.insert(key, made, Ref.get(s#vertexModules)), s#vertexModules);
                made
        }
    }

    /// 材質の頂点シェーダーの鍵（lightmap は骨つきでない時だけ読む）。tint = 頂点ごとの tint の版（WGSL の字は無いので、来たら字の無い鍵として知らせる）。
    // WhyNot: tint を決め打ちの false にしない — 頂点の tint を持つ形が来た時に、黙って白の tint で描く。
    def vertexKeyOf(uv: Bool, lightmap: Bool, skinned: Bool, psx: Bool, wind: Bool, tint: Bool): Render3d.ShaderSourceKey =
        Render3d.ShaderSourceKey.MaterialVertex({ skinned = skinned, uv = uv, lightmap = lightmap and not skinned, psx = psx, wind = wind, tint = tint })
}

