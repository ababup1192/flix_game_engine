// Render3d.WebGpuShadowCache — 影の地図に動かない物（staticGroup の持ち越した行）だけを描いた深度の控え（WebGPU の backend。GL は Render3d.GlShadowCache）。
// 控えは地図 1 枚（太陽・スポット）か atlas の面 1 つ（点光源）の大きさの深度の texture で、鍵（Render3d.ShadowMaps.cacheKeyOf）が同じなら描き直さない。
// 毎コマ、影の地図の pass の頭で控えを写し（copy）、その上に動く物だけを描く。深度は小さい方が残るので、全部を 1 回で描いた地図と同じ値になる。
// 写すのは「控えを読んで frag_depth を書く三角形 1 枚」（深度の比べは always）。
// 太陽の地図はカメラについて箱の中心が動き、光の行列は平行移動だけ替わる。その控え（ずらす控え）は平行移動を抜いた鍵で 1 つを持ち続け、
// x・y が画素の整数倍動いたら中身は動かさず、地図の画素から控えの画素への「ずれ」（輪のように端でつながる）を替え、出てきた帯だけ動かない物を描く。
// 地図へ写す三角形がずれを足して（一辺で割った余りで）読む。z の動きは控えに描き込まず、全部を描き直した時の z のまま持ち、
// 地図へ写す時に差を奥行きに足す（Render3d.WebGpuShadows.shiftedCacheOf）。
// WhyNot: ずらす時に前の中身を別の texture へずらして写さない — 写しは一辺 4096 の全部の画素に frag_depth を書き、Apple の GPU で描き直し（0.8 ms）より遅かった（1.4 ms）。
// WhyNot: copyTextureToTexture で写さない — 深度の写しは subresource まるごとしか写せず atlas の面へ写せない。WebGpu の interface に足すと GL の層の jar とブラウザの実装も動く。
// WhyNot: 控えを色の pass に直に読ませない — 影の地図を含む group 0 が替わり、持ち越した bundle（Render3d.WebGpuStatic）を積み直す。
mod Render3d.WebGpuShadowCache {
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.Buffer
    import fge.webgpu.BufferBindingType
    import fge.webgpu.BufferUsage
    import fge.webgpu.CompareFunction
    import fge.webgpu.CullMode
    import fge.webgpu.FrontFace
    import fge.webgpu.PrimitiveTopology
    import fge.webgpu.RenderPass
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.ShaderModule
    import fge.webgpu.ShaderStage
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureSampleType
    import fge.webgpu.TextureUsage
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.ShadowCacheTable

    /// 控え 1 つ。depth = 動かない物だけの深度・size = 一辺の画素・origin = 写す時のずれと足す奥行きを書く buffer・group = 写す三角形の group 0・
    /// cameras = ずらす控えが動かない物を描く光の目の buffer と group 0 の 4 つ（帯が控えの右の端と下の端を越えて回り込むかの組 kx + 2 × ky ごと。ずらす控えだけ）・
    /// placed = ずらす控えの中身を描いた光の行列の平行移動（clip の x・y・z。z は全部を描き直した時の値のまま）・
    /// offset = 地図の画素 (u, v) が控えの画素 ((u + x) mod size, (v + y) mod size) にある時の (x, y)（ずらす控えだけが 0 でない）・
    /// boards = ずらす控えを全部描き直した時の動かない板の集まりの鍵（Render3d.WebGpuShadowBoards.keyOf・板を控えに入れていなければ空の字）。
    pub type alias Entry = {
        depth = Texture, size = Int32, origin = Buffer, group = BindGroup, cameras = Vector[(Buffer, BindGroup)],
        placed = Ref[Option[(Float32, Float32, Float32)], Global], offset = Ref[(Int32, Int32), Global], boards = Ref[String, Global]
    }

    /// 状態。table = 鍵 → 控えの表と描き直しの数え（Render3d.ShadowCacheTable）・retired = コマを締めた後に手放す控え・
    /// layout・pipeline = 写す三角形の物・far = 帯を 1 で塗る三角形の物（どちらも初めて使う時に作る）・cpuOrigin = ずれを詰める入れ物・
    /// touched = 今の encoder（submit まで）で使ったずらす控えの鍵 → 使った平行移動。
    pub type alias Cache = {
        gpu = WebGpu, table = ShadowCacheTable.Table[Entry], retired = Ref[List[Entry], Global],
        layout = BindGroupLayout, module = ShaderModule, pipeline = Ref[Option[RenderPipeline], Global], far = Ref[Option[RenderPipeline], Global],
        cpuOrigin = ByteBuffer, touched = Ref[Map[String, (Float32, Float32, Float32)], Global]
    }

    pub def create(gpu: WebGpu): Cache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let layoutDesc = new BindGroupLayoutDesc("fge scene3d shadow cache");
        discard layoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.DEPTH).buffer(1, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        { gpu = gpu, table = ShadowCacheTable.fresh(), retired = Ref.fresh(Global, Nil),
          layout = gpu.createBindGroupLayout(layoutDesc), module = gpu.createShaderModule("fge scene3d shadow cache", copyWgsl()),
          pipeline = Ref.fresh(Global, None), far = Ref.fresh(Global, None), cpuOrigin = ByteBuffer.allocateDirect(16).order(ByteOrder.LITTLE_ENDIAN),
          touched = Ref.fresh(Global, Map.empty()) }
    }

    /// 写す三角形と、帯を 1 で塗る三角形（vs_far・frag 無し）の WGSL。写す側は描き先の画素の位置にずれ（origin.at.xy・0 以上一辺未満）を足して一辺を超えたら引いた所の控えの深度に
    /// origin.at.z を足して frag_depth に書く。消したままの所（1）は 1 のまま・足して 1 を超えた所は 1（地図の奥の面より奥は何も無い）・0 より手前は 0。
    /// ずれと足す量が 0 なら控えの値そのまま。
    // WhyNot: 回り込みを % で求めない — 整数の割り算は GPU の命令に無く、一辺 4096 の全部の画素で割ると影の地図の pass が 1.3 ms から 3.1 ms に伸びた（Apple M 系）。
    def copyWgsl(): String =
        "struct Origin { at: vec4f };\n" +
        "@group(0) @binding(0) var cached: texture_depth_2d;\n" +
        "@group(0) @binding(1) var<uniform> origin: Origin;\n" +
        "@vertex fn vs_main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {\n" +
        "    var c = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));\n" +
        "    return vec4f(c[i], 0.0, 1.0);\n" +
        "}\n" +
        "@vertex fn vs_far(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {\n" +
        "    var c = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));\n" +
        "    return vec4f(c[i], 1.0, 1.0);\n" +
        "}\n" +
        "@fragment fn fs_main(@builtin(position) p: vec4f) -> @builtin(frag_depth) f32 {\n" +
        "    let size = vec2i(textureDimensions(cached));\n" +
        "    let q = vec2i(p.xy) + vec2i(origin.at.xy);\n" +
        "    let d = textureLoad(cached, select(q, q - size, q >= size), 0);\n" +
        "    return select(clamp(d + origin.at.z, 0.0, 1.0), 1.0, d >= 1.0);\n" +
        "}\n"

    /// 鍵 key・一辺 size の控え（無ければ作る）と、今作ったか。作った控えは中身が無いので、呼ぶ側が動かない物を描く。
    pub def ensure(c: Cache, gen: Int64, key: String, size: Int32, depthFormat: TextureFormat): (Entry, Bool) \ IO =
        ShadowCacheTable.ensure(c#table, gen, key, () -> createEntry(c, size, depthFormat, Vector.empty()))

    /// ずらす控え（Render3d.ShadowMaps.shiftKeyOf の鍵）を引く（無ければ camera() の光の目 4 つと一緒に作る）。答えは ensure と同じ。
    pub def ensureShifting(c: Cache, gen: Int64, key: String, size: Int32, depthFormat: TextureFormat, camera: Unit -> (Buffer, BindGroup) \ IO): (Entry, Bool) \ IO =
        ShadowCacheTable.ensure(c#table, gen, key, () -> createEntry(c, size, depthFormat, Vector.range(0, 4) |> Vector.map(_ -> camera())))

    /// 控え e の深度の texture（動かない物を描く pass の描き先）。
    pub def depthOf(e: Entry): Texture = e#depth

    /// ずらす控えの、回り込みの組 i（kx + 2 × ky）の光の目（ずらす控えでなければ None）。
    pub def cameraAt(e: Entry, i: Int32): Option[(Buffer, BindGroup)] = Vector.nth(i, e#cameras)

    /// ずらす控えの中身を描いた平行移動（まだ描いていなければ None）。
    pub def placedOf(e: Entry): Option[(Float32, Float32, Float32)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(e#placed)
    }

    /// ずらす控えの中身を描いた平行移動を控える。
    pub def place(e: Entry, t: (Float32, Float32, Float32)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Some(t), e#placed)
    }

    /// ずらす控えを全部描き直した時の動かない板の集まりの鍵（boards の欄）。
    pub def boardsOf(e: Entry): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(e#boards)
    }

    /// ずらす控えを全部描き直した時の動かない板の集まりの鍵を控える。
    pub def setBoards(e: Entry, key: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(key, e#boards)
    }

    /// 地図の画素から控えの画素へのずれ（offset の欄）。
    pub def offsetOf(e: Entry): (Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(e#offset)
    }

    /// ずれを替える。
    pub def setOffset(e: Entry, o: (Int32, Int32)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(o, e#offset)
    }

    /// 作らずに全部を描き直したずらす控えを、描き直しの数えに入れる（Render3d.ShadowCacheTable.noteRedrawn）。
    pub def noteRedrawn(c: Cache): Unit \ IO = ShadowCacheTable.noteRedrawn(c#table)

    /// 鍵 key のずらす控えを今の encoder で平行移動 t に使ってよいか（まだ使っていないか、同じ t で使った）。よければ使ったと控える。
    // WhyNot: 1 つの encoder で同じ控えを別の平行移動に 2 回使わない — ずれと光の目の値（writeBuffer）は encoder の全部の pass より先に効き、前の pass が後の値で写す・描く。
    pub def claim(c: Cache, key: String, t: (Float32, Float32, Float32)): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Ref.get(c#touched);
        match Map.get(key, held) {
            case Some(used) => used == t
            case None       => { Ref.put(Map.insert(key, t, held), c#touched); true }
        }
    }

    /// encoder を submit した後に呼ぶ（どの控えもまたずらせる）。
    pub def afterSubmit(c: Cache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Map.empty(), c#touched)
    }

    def createEntry(c: Cache, size: Int32, depthFormat: TextureFormat, cameras: Vector[(Buffer, BindGroup)]): Entry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let depth = c#gpu.createTexture("fge scene3d shadow cache", size, size, depthFormat, Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING), 1, 1);
        let origin = c#gpu.createBuffer("fge scene3d shadow cache origin", 16i64, Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST));
        let desc = new BindGroupDesc("fge scene3d shadow cache", c#layout);
        discard desc.textureView(0, depth.defaultView()).buffer(1, origin, 0i64, 16i64);
        { depth = depth, size = size, origin = origin, group = c#gpu.createBindGroup(desc), cameras = cameras,
          placed = Ref.fresh(Global, None), offset = Ref.fresh(Global, (0, 0)), boards = Ref.fresh(Global, "") }
    }

    /// 開いている影の地図の pass rp（viewport は控えと同じ一辺）へ控え e を、ずれを足して読み、奥行きに z を足して写す。pass の group 0 と pipeline は付け直す事。
    pub def copyInto(c: Cache, e: Entry, rp: RenderPass, z: Float32, depthFormat: TextureFormat): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (x, y) = Ref.get(e#offset);
        discard c#cpuOrigin.putFloat(0, Int32.toFloat32(x)).putFloat(4, Int32.toFloat32(y)).putFloat(8, z).putFloat(12, 0.0f32);
        c#gpu.writeBuffer(e#origin, 0i64, c#cpuOrigin, 0, 16);
        rp.setPipeline(pipelineOf(c, depthFormat));
        rp.setBindGroup(0, e#group);
        rp.draw(3, 1, 0, 0)
    }

    /// 開いている控えの pass rp の今の scissor の中を深度 1 で塗る（ずらして出てきた帯を消す。pipeline は付け直す事）。
    pub def fillFar(c: Cache, rp: RenderPass, depthFormat: TextureFormat): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let pipeline = match Ref.get(c#far) {
            case Some(p) => p
            case None    =>
                let desc = new RenderPipelineDesc("fge scene3d shadow cache far");
                // group は付けない（vs_far は何も読まない。控えの group を付けると、描き先の texture を読む物として付けた事になる）。
                discard desc.vertex(c#module, "vs_far");
                discard desc.primitive(PrimitiveTopology.TRIANGLE_LIST, FrontFace.CCW, CullMode.NONE);
                discard desc.depthStencil(depthFormat, true, CompareFunction.ALWAYS).multisample(1);
                let made = c#gpu.createRenderPipeline(desc);
                Ref.put(Some(made), c#far);
                made
        };
        rp.setPipeline(pipeline);
        rp.draw(3, 1, 0, 0)
    }

    def pipelineOf(c: Cache, depthFormat: TextureFormat): RenderPipeline \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Ref.get(c#pipeline) {
            case Some(p) => p
            case None =>
                let desc = new RenderPipelineDesc("fge scene3d shadow cache");
                discard desc.bindGroupLayout(c#layout).vertex(c#module, "vs_main").fragment(c#module, "fs_main");
                discard desc.primitive(PrimitiveTopology.TRIANGLE_LIST, FrontFace.CCW, CullMode.NONE);
                discard desc.depthStencil(depthFormat, true, CompareFunction.ALWAYS).multisample(1);
                let made = c#gpu.createRenderPipeline(desc);
                Ref.put(Some(made), c#pipeline);
                made
        }
    }

    /// 画面のコマを submit した後に 1 回: 前のコマで手放すと決めた控えを手放し、残す数（Render3d.ShadowCacheTable.endFrame）を超える控えを、古く使った物から手放す物に回す。
    // WhyNot: 超えた控えをその場で手放さない — 同じコマの後の場面の pass がまだ submit されずに読んでいる事がある（Render3d.WebGpuStatic と同じ）。
    pub def endFrame(c: Cache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(c#retired) |> List.forEach(destroyEntry);
        Ref.put(ShadowCacheTable.endFrame(c#table), c#retired)
    }

    def destroyEntry(e: Entry): Unit \ IO =
        e#group.release();
        e#origin.destroy();
        e#depth.destroy();
        e#cameras |> Vector.forEach(match (buffer, group) -> { group.release(); buffer.destroy() })

    /// 全部を手放す（描き手を手放す時。encoder は submit 済み）。
    pub def release(c: Cache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(c#retired) |> List.forEach(destroyEntry);
        Ref.put(Nil, c#retired);
        ShadowCacheTable.takeAll(c#table) |> List.forEach(destroyEntry);
        Ref.get(c#pipeline) |> Option.forEach(p -> p.release());
        Ref.get(c#far) |> Option.forEach(p -> p.release());
        c#module.release();
        c#layout.release()
    }
}
