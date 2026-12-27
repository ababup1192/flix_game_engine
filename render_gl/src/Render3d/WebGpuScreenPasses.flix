// Render3d.WebGpuScreenPasses — WebGPU の 3D の描き手の中の、画面の上の pass（Render3d.ScreenPasses の表）を描く。影の地図の pass の後・色の pass の前に、
// 奥行きの Pass（Scene3d.ScreenInputsFields#depth）から R8 の絵 2 枚へ mask → 横 → 縦を全部の画面の三角形で描く render pass を積む。
// mask の絵は描き先の鍵ごとに持ち、大きさが変わった時だけ作り直す（場面の group 0 が mask の view を持つので、毎コマ作り直すと staticGroup の bundle を毎コマ積み直す）。
pub mod Render3d.WebGpuScreenPasses {
    import fge.webgpu.BlendFactor
    import fge.webgpu.BlendOperation
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.Buffer
    import fge.webgpu.BufferBindingType
    import fge.webgpu.BufferUsage
    import fge.webgpu.RenderPassDesc
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.ShaderModule
    import fge.webgpu.ShaderStage
    import fge.webgpu.Texture
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureSampleType
    import fge.webgpu.TextureUsage
    import fge.webgpu.TextureView
    import fge.webgpu.WebGpu
    import java.lang.Object
    import java.lang.ref.WeakReference
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.ScreenPasses.{ScreenPass, ScreenPassKind}

    /// 描き先 1 つの mask の絵 2 枚と大きさ（a が仕上がり）。values = SsaoValues の buffer（pass ごとに 1 つ・dir と target が違う）。
    pub type alias Masks = { width = Int32, height = Int32, a = Texture, b = Texture, values = Vector[Buffer] }

    /// 描き手が持つ物。layout = group 0（SsaoValues・奥行きの絵・mask）・copyLayout = 写しの pass の group 0（CopyValues・場面の色・場面の深度）・copyLayoutMs = その標本つきの深度の版・modules = 種類ごとの shader module（ぼかしは 1 つ・字が無ければ None で、その pass は白で消すだけ）・
    /// pipelines = (種類, 描き先の形式の番号) → pipeline・masks = 描き先の鍵 → mask の絵・cpu = SsaoValues を詰める入れ物・
    /// blankMask = mask を読まない pass の代わりの絵。
    pub type alias ScreenPasses = {
        volumeCpu = ByteBuffer, volumeUsed = Ref[List[Buffer],Global], volumeFree = Ref[List[Buffer],Global],
        volumeLayout = BindGroupLayout, volumeLayoutMs = BindGroupLayout,
        volumeSerial = Ref[Int32,Global], volumePipelines = Ref[List[((String,String,Int32,Bool),VolumePipeline)],Global],
        volumeTargets = Ref[Map[(Int32,Int32),Texture],Global], volumeSizes = Ref[Set[(Int32,Int32)],Global],
        gpu = WebGpu, layout = BindGroupLayout, copyLayout = BindGroupLayout, copyLayoutMs = BindGroupLayout, downsampleLayout = BindGroupLayout, vertexModule = ShaderModule, modules = Ref[Map[String, Option[ShaderModule]], Global],
        shaders = Render3d.ShaderLibrary.ShaderSources,
        pipelines = Ref[Map[String, RenderPipeline], Global], masks = Ref[Map[(Int32, Int32), Masks], Global], cpu = ByteBuffer, blankMask = Texture,
        groups = Ref[List[BindGroup], Global],
        drawnColor = Ref[List[DrawnColor], Global],
        depthValues = Ref[Map[(Int32, Int32), Buffer], Global]
    }

    /// このコマに描いた色の場面 1 つの控え（同じ場面の奥行きの書き出しを、その深度から作る・Render3d.WebGpuRenderer.depthFromColorAll）。
    /// gen = 描いたコマの世代・keys = 場面の instances・groups・billboards・multiMeshes・camera の値（参照で比べる）・
    /// color と depth = 描き先の 1 標本の色と深度（標本つきなら深度は標本つき）・proj = 射影の行列の [0][0]・[1][1]・[2][2]・[3][2]・[2][0]・[2][1]（列優先の 0・5・10・14・8・9。後の 2 つはレンズシフト）・
    /// shape = 形を変える PS1 風の値（psxShapeOf。頂点の丸めと uv のゆがみ。cutout の抜け方も変わる）・slot = 描き先の鍵（同じ鍵の後の場面が控えを替える）。
    pub type alias DrawnColor = { gen = Int64, slot = String, keys = Vector[Object], width = Int32, height = Int32, color = Texture, depth = Texture,
                                  multisampled = Bool, proj = (Float32, Float32, Float32, Float32, Float32, Float32), shape = (Float64, Float64) }

    /// 場面の形を変える PS1 風の値（vertexSnap・affineTextureMapping）。
    // WhyNot: psx の値を参照で比べない — 奥行きの書き出しの場面は psx を持ち越さない時に既定の値を別に作るので、色の場面も既定でも参照が違う。
    //   色の数とディザは灰色に効かないので比べない。
    pub def psxShapeOf(scene: Scene3d.Scene3dCmd): (Float64, Float64) = (scene#psx#vertexSnap, scene#psx#affineTextureMapping)

    /// device の上に layout と vertex を作った空の表。
    pub def create(gpu: WebGpu, shaders: Render3d.ShaderLibrary.ShaderSources): ScreenPasses \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let desc = new BindGroupLayoutDesc("fge scene3d screen passes");
        discard desc.buffer(0, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        discard desc.texture(1, ShaderStage.FRAGMENT, TextureSampleType.UNFILTERABLE_FLOAT).texture(2, ShaderStage.FRAGMENT, TextureSampleType.FLOAT);
        let copyDesc = new BindGroupLayoutDesc("fge scene3d opaque copy");
        discard copyDesc.buffer(0, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        discard copyDesc.texture(1, ShaderStage.FRAGMENT, TextureSampleType.UNFILTERABLE_FLOAT).texture(2, ShaderStage.FRAGMENT, TextureSampleType.DEPTH);
        let copyDescMs = new BindGroupLayoutDesc("fge scene3d opaque copy ms");
        discard copyDescMs.buffer(0, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        discard copyDescMs.texture(1, ShaderStage.FRAGMENT, TextureSampleType.UNFILTERABLE_FLOAT).multisampledTexture(2, ShaderStage.FRAGMENT, TextureSampleType.DEPTH);
        let downsampleDesc = new BindGroupLayoutDesc("fge scene3d opaque copy downsample");
        discard downsampleDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.UNFILTERABLE_FLOAT);
        let blank = gpu.createTexture("fge scene3d screen blank", 1, 1, TextureFormat.R8_UNORM, Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), 1, 1);
        let white = ByteBuffer.allocateDirect(4);
        discard white.put(0, -1i8);
        // WhyNot: 代わりの絵を 0 のままにしない — mask を描けない場面の +ao の frag は代わりの絵を読み、0 だと環境の光が全部消える（GL・CPU は 1 で読む）。
        gpu.writeTexture(blank, 0, 0, 0, 1, 1, white, 0, 4);
        { volumeCpu = ByteBuffer.allocateDirect(240).order(ByteOrder.LITTLE_ENDIAN), volumeUsed = Ref.fresh(Global,Nil), volumeFree = Ref.fresh(Global,Nil),
          volumeTargets = Ref.fresh(Global,Map.empty()), volumeSizes = Ref.fresh(Global,Set.empty()), volumeSerial = Ref.fresh(Global,0), volumeLayout = volumeLayout(gpu,false), volumeLayoutMs = volumeLayout(gpu,true), volumePipelines = Ref.fresh(Global,Nil),
          gpu = gpu, layout = gpu.createBindGroupLayout(desc), copyLayout = gpu.createBindGroupLayout(copyDesc), copyLayoutMs = gpu.createBindGroupLayout(copyDescMs), downsampleLayout = gpu.createBindGroupLayout(downsampleDesc),
          vertexModule = gpu.createShaderModule("fge scene3d screen vs", Render3d.ShaderLibrary.wgslOrBug(shaders, Render3d.ShaderSourceKey.SkyVertex)), shaders = shaders,
          modules = Ref.fresh(Global, Map.empty()), pipelines = Ref.fresh(Global, Map.empty()), masks = Ref.fresh(Global, Map.empty()),
          cpu = ByteBuffer.allocateDirect(Render3d.ScreenPasses.valueBytes()).order(ByteOrder.LITTLE_ENDIAN), blankMask = blank,
          groups = Ref.fresh(Global, Nil), drawnColor = Ref.fresh(Global, Nil), depthValues = Ref.fresh(Global, Map.empty()) }
    }

    /// 描き先の鍵 key・場面の描き先の大きさ width × height の mask の絵（大きさが違えば作り直す）。
    def masksOf(sp: ScreenPasses, key: (Int32, Int32), width: Int32, height: Int32): Masks \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(key, Ref.get(sp#masks)) {
            case Some(m) if m#width == width and m#height == height => m
            case old =>
                old |> Option.forEach(destroyMasks);
                let usage = Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING);
                let made = { width = width, height = height,
                             a = sp#gpu.createTexture("fge scene3d ao a", width, height, targetFormatOf(Render3d.ScreenPasses.ScreenTargetFormat.R8), usage, 1, 1),
                             b = sp#gpu.createTexture("fge scene3d ao b", width, height, targetFormatOf(Render3d.ScreenPasses.ScreenTargetFormat.R8), usage, 1, 1),
                             values = Vector.range(0, 4) |> Vector.map(_ -> sp#gpu.createBuffer("fge scene3d ao values", Int32.toInt64(Render3d.ScreenPasses.valueBytes()),
                                                                                                 Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST))) };
                Ref.put(Map.insert(key, made, Ref.get(sp#masks)), sp#masks);
                made
        }
    }

    /// 内側の絵の形式の WebGPU の形式。
    def targetFormatOf(f: Render3d.ScreenPasses.ScreenTargetFormat): TextureFormat = match f {
        case Render3d.ScreenPasses.ScreenTargetFormat.R8 => TextureFormat.R8_UNORM
    }

    def destroyMasks(m: Masks): Unit \ IO =
        m#a.destroy();
        m#b.destroy();
        m#values |> Vector.forEach(b -> b.destroy())

    /// mask の仕上がりの絵の view（描き先の鍵 key の物が無ければ代わりの絵）。
    pub def maskViewOf(sp: ScreenPasses, key: (Int32, Int32)): TextureView \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.get(key, Ref.get(sp#masks)) |> Option.map(m -> m#a.defaultView()) |> Option.getWithDefault(sp#blankMask.defaultView())
    }

    /// 場面 scene の mask の pass を encoder に積む（技が無い・奥行きの Pass が無い場面は何もしない）。key = 描き先の鍵・rect = 場面の矩形（GL の左下が原点・奥行きの Pass の中）・
    /// size = 場面の描き先の大きさ・depth = 奥行きの Pass の texture。
    pub def encodeMask(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, key: (Int32, Int32), rect: (Int32, Int32, Int32, Int32), size: (Int32, Int32),
                       depth: Texture, scene: Scene3d.Scene3dCmd): Unit \ IO =
        match Render3d.ScreenPasses.ambientOcclusionOf(scene) {
            case None              => ()
            case Some((inputs, ao)) =>
                let (sw, sh) = size;
                let (mw, mh) = ScreenEffects3d.maskSizeOf(ao, sw, sh);
                let masks = masksOf(sp, key, mw, mh);
                let values = Render3d.ScreenPasses.valuesOf(scene, inputs, ao, rect);
                let target = (0.0f32, 0.0f32, Int32.toFloat32(mw), Int32.toFloat32(mh));
                let scaled = Render3d.ScreenPasses.passesOf(inputs) |> List.filter(p -> p#scaled);
                List.zipWithIndex(scaled) |> List.forEach(ip -> {
                    let (i, p) = ip;
                    let (drawTo, readFrom) = match p#kind {
                        case ScreenPassKind.AoBlurH => (masks#b, masks#a)
                        case ScreenPassKind.AoMask => (masks#a, masks#b)
                        case ScreenPassKind.AoBlurV => (masks#a, masks#b)
                        case ScreenPassKind.ShowAo => (masks#a, masks#b)
                        case ScreenPassKind.OpaqueCopy => (masks#a, masks#b)
                        case ScreenPassKind.OpaqueCopyMs => (masks#a, masks#b)
                        case ScreenPassKind.OpaqueCopyDownsample => (masks#a, masks#b)
                        case ScreenPassKind.DepthFromBuffer => (masks#a, masks#b)
                        case ScreenPassKind.DepthFromBufferMs => (masks#a, masks#b)
                    };
                    let mask = if (p#readsMask) readFrom.defaultView() else sp#blankMask.defaultView();
                    encodePass(sp, host, p, values, target, Vector.get(i, masks#values), depth.defaultView(), mask,
                               drawTo.defaultView(), targetFormatOf(p#format), (0, 0, mw, mh))
                })
        }

    /// DebugView.AmbientOcclusion: 場面の色の代わりに mask を灰色で onto（場面の描き先・format）へ描く pass を積む。
    pub def encodeShow(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, key: (Int32, Int32), rect: (Int32, Int32, Int32, Int32), size: (Int32, Int32),
                       onto: TextureView, format: RenderTarget.Format, scene: Scene3d.Scene3dCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match (Render3d.ScreenPasses.ambientOcclusionOf(scene), Map.get(key, Ref.get(sp#masks))) {
            case (Some((inputs, ao)), Some(masks)) =>
                let (sw, sh) = size;
                let values = Render3d.ScreenPasses.valuesOf(scene, inputs, ao, rect);
                let show = Render3d.ScreenPasses.showPass();
                encodePass(sp, host, show, values, (0.0f32, 0.0f32, Int32.toFloat32(sw), Int32.toFloat32(sh)), Vector.get(3, masks#values),
                           sp#blankMask.defaultView(), masks#a.defaultView(), onto, RenderPaint.Internal.WebGpuPipelines.textureFormatOf(format), (0, 0, sw, sh))
            case _ => ()
        }
    }

    /// pass p を onto（形式 format・viewport = 左上が原点の矩形）へ全部の画面の三角形で描く render pass を積む。buffer = この pass の SsaoValues。
    def encodePass(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, p: ScreenPass, values: Render3d.ScreenPasses.Values,
                   target: (Float32, Float32, Float32, Float32), buffer: Buffer, depth: TextureView, mask: TextureView, onto: TextureView,
                   format: TextureFormat, viewport: (Int32, Int32, Int32, Int32)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        writeValues(sp, buffer, values, target, p#dir);
        let desc = new BindGroupDesc("fge scene3d screen pass", sp#layout);
        discard desc.buffer(0, buffer, 0i64, Int32.toInt64(Render3d.ScreenPasses.valueBytes())).textureView(1, depth).textureView(2, mask);
        let group = sp#gpu.createBindGroup(desc);
        Ref.put(group :: Ref.get(sp#groups), sp#groups);
        let pass = new RenderPassDesc("fge scene3d screen pass");
        discard pass.clearColor(onto, 1.0, 1.0, 1.0, 1.0);
        host#stamp(pass, "scene3d:screen:" + ToString.toString(p#kind));
        let rp = host#encoder().beginRenderPass(pass);
        host#notePass();
        let (vx, vy, vw, vh) = viewport;
        rp.setViewport(Int32.toFloat64(vx), Int32.toFloat64(vy), Int32.toFloat64(vw), Int32.toFloat64(vh), 0.0, 1.0);
        rp.setScissorRect(vx, vy, vw, vh);
        pipelineOf(sp, p#kind, format) |> Option.forEach(pipeline -> {
            rp.setPipeline(pipeline);
            rp.setBindGroup(0, group);
            rp.draw(3, 1, 0, 0)
        });
        rp.end()
    }

    /// SsaoValues（Render3d.ScreenPasses の頭の並び）を buffer へ書く。
    def writeValues(sp: ScreenPasses, buffer: Buffer, values: Render3d.ScreenPasses.Values, target: (Float32, Float32, Float32, Float32),
                    dir: (Float32, Float32)): Unit \ IO =
        let data = sp#cpu;
        let (dx, dy) = dir;
        let rows = values#eye :: values#forward :: values#right :: values#up :: values#params :: values#rect :: target :: (dx, dy, 0.0f32, 0.0f32) :: Nil;
        List.zipWithIndex(rows) |> List.forEach(match (i, v) -> {
            let (a, b, c, d) = v;
            discard data.putFloat(i * 16, a).putFloat(i * 16 + 4, b).putFloat(i * 16 + 8, c).putFloat(i * 16 + 12, d)
        });
        sp#gpu.writeBuffer(buffer, 0i64, data, 0, Render3d.ScreenPasses.valueBytes())

    /// 種類 kind・描き先の形式 format の pipeline（無ければ作る。ぼかしの 2 つは同じ module。frag の字が無ければ None）。
    def pipelineOf(sp: ScreenPasses, kind: ScreenPassKind, format: TextureFormat): Option[RenderPipeline] \ IO =
        let shared = sharedKindOf(kind);
        fragmentPipelineOf(sp, ToString.toString(shared) + ":" + format.name(), "fge scene3d screen ", shared, sp#layout, format)

    /// ぼかしの縦は横と同じ frag（向きは uniform）。
    def sharedKindOf(kind: ScreenPassKind): ScreenPassKind = match kind {
        case ScreenPassKind.AoBlurV => ScreenPassKind.AoBlurH
        case ScreenPassKind.AoBlurH => ScreenPassKind.AoBlurH
        case ScreenPassKind.AoMask => ScreenPassKind.AoMask
        case ScreenPassKind.ShowAo => ScreenPassKind.ShowAo
        case ScreenPassKind.OpaqueCopy => ScreenPassKind.OpaqueCopy
        case ScreenPassKind.OpaqueCopyMs => ScreenPassKind.OpaqueCopyMs
        case ScreenPassKind.OpaqueCopyDownsample => ScreenPassKind.OpaqueCopyDownsample
        case ScreenPassKind.DepthFromBuffer => ScreenPassKind.DepthFromBuffer
        case ScreenPassKind.DepthFromBufferMs => ScreenPassKind.DepthFromBufferMs
    }

    def moduleOf(sp: ScreenPasses, kind: ScreenPassKind): Option[ShaderModule] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = ToString.toString(kind);
        match Map.get(key, Ref.get(sp#modules)) {
            case Some(m) => m
            case None =>
                let made = Render3d.ShaderLibrary.optionalWgsl(sp#shaders, Render3d.ShaderSourceKey.ScreenPassFragment(kind))
                    |> Option.map(source -> sp#gpu.createShaderModule("fge scene3d screen " + key, source));
                Ref.put(Map.insert(key, made, Ref.get(sp#modules)), sp#modules);
                made
        }
    }

    /// encoder を submit した後に呼ぶ: その encoder の pass の bind group を手放す。
    pub def afterSubmit(sp: ScreenPasses): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(sp#groups) |> List.forEach(g -> g.release());
        Ref.put(Nil, sp#groups);
        let buffers = List.append(Ref.get(sp#volumeUsed),Ref.get(sp#volumeFree));
        List.drop(64,buffers) |> List.forEach(b -> b.destroy());
        Ref.put(List.take(64,buffers),sp#volumeFree);
        Ref.put(Nil,sp#volumeUsed);
        let sizes = Ref.get(sp#volumeSizes);
        Map.forEach((key,tex) -> if (Set.memberOf(key,sizes)) () else {
            tex.destroy();
            Ref.put(Map.remove(key,Ref.get(sp#volumeTargets)),sp#volumeTargets)
        },Ref.get(sp#volumeTargets));
        Ref.put(Set.empty(),sp#volumeSizes)
    }

    /// 作った物を全部手放す。
    pub def release(sp: ScreenPasses): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        afterSubmit(sp);
        Map.forEach((_, m) -> destroyMasks(m), Ref.get(sp#masks));
        Map.forEach((_, b) -> b.destroy(), Ref.get(sp#depthValues));
        Ref.put(Nil, sp#drawnColor);
        Map.forEach((_, p) -> p.release(), Ref.get(sp#pipelines));
        Map.forEach((_, m) -> m |> Option.forEach(found -> found.release()), Ref.get(sp#modules));
        Ref.get(sp#volumeFree) |> List.forEach(b -> b.destroy());
        Ref.get(sp#volumePipelines) |> List.forEach(kv -> Option.forEach(p -> p.release(),snd(kv)#pipeline));
        Map.forEach((_,texture) -> texture.destroy(),Ref.get(sp#volumeTargets));
        sp#volumeLayout.release();
        sp#volumeLayoutMs.release();
        sp#vertexModule.release();
        sp#layout.release();
        sp#copyLayout.release();
        sp#copyLayoutMs.release();
        sp#downsampleLayout.release();
        sp#blankMask.destroy()
    }

    // ── 不透明の写し ──

    /// 場面の描き先 1 つの写しの作業の絵。texture = RGBA16F の写し（rgb = 色・a = 目からの直線の距離）・frame = 写しを読む材質の矩形（x・上からの y・映り込みを辿る歩数・mip の一番小さい段）の buffer・
    /// values = 写しの pass の CopyValues の buffer・group = 写しの pass の group 0（描き先の色と深度を読む。描き先と同じ寿命）。
    /// 写しの元になる描き先の大きさと色と深度。color = 1 標本の色（標本つきの描き先は resolve の先）・depth = 深度（multisampled なら標本つき）。
    pub type alias CopySource = { width = Int32, height = Int32, color = Texture, depth = Texture, multisampled = Bool }

    /// 写しの作業の絵。top = 段 0 だけの view（写しの pass が描く）・mips = 段 1 から先の (1 つ上の段を読む group, 描く段の view, 描く段の幅, 高さ)。
    pub type alias OpaqueCopyTargets = { texture = Texture, top = TextureView, above = List[TextureView], mips = List[(BindGroup, TextureView, Int32, Int32)], frame = Buffer, history = Buffer, bytes = Int64, seq = Ref[Int32,Global], projection = Ref[Option[Array[Float32,Global]],Global], previous = Ref[Array[Float32,Global],Global], header = ByteBuffer, values = Buffer, group = BindGroup }

    /// 場面の描き先の形式 format で不透明の写しを作れるか（奥行きの書き出しの R32Float の描き先は写さない）。標本つきの描き先は標本つきの奥行きを標本 0 で読む。
    pub def canCopy(format: RenderTarget.Format): Bool = format != RenderTarget.Format.R32Float

    def uniformUsage(): Int32 = Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST)

    /// target の写しの作業の絵（無ければ作る）。
    def copyTargetsOf(sp: ScreenPasses, holder: Ref[Option[OpaqueCopyTargets], Global], target: CopySource, temporal: Bool, topLevel: Int32): OpaqueCopyTargets \ IO = unsafe { Read[Global], Write[Global] } as IO {
        // WebGPU の storage binding の標準上限を超える時は通常の SSR に戻す。
        let requested = 80i64 + 16i64 * Int32.toInt64(target#width) * Int32.toInt64(target#height);
        let bytes = if (temporal and requested <= 134217728i64) requested else 96i64;
        match Ref.get(holder) {
            case Some(made) if (made#bytes == bytes or bytes == 96i64) and List.length(made#mips) >= topLevel => made
            case _ =>
                destroyCopy(holder);
                let texture = sp#gpu.createTexture("fge scene3d opaque copy", target#width, target#height, TextureFormat.RGBA16_FLOAT,
                                                   Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING), topLevel + 1, 1);
                let above = List.range(0, topLevel) |> List.map(level -> texture.createView(level, 1));
                let mips = List.zipWithIndex(List.zip(above, List.drop(1, Render3d.Material.mipSizesOf(target#width, target#height)))) |> List.map(match (level, (reads, (lw, lh))) -> {
                    let group = new BindGroupDesc("fge scene3d opaque copy downsample", sp#downsampleLayout);
                    discard group.textureView(0, reads);
                    (sp#gpu.createBindGroup(group), texture.createView(level + 1, 1), lw, lh)
                });
                let frame = sp#gpu.createBuffer("fge scene3d opaque copy frame", 16i64, uniformUsage());
                let values = sp#gpu.createBuffer("fge scene3d opaque copy values", Int32.toInt64(Render3d.OpaqueCopyPass.valueBytes()), uniformUsage());
                let desc = new BindGroupDesc("fge scene3d opaque copy", copyLayoutOf(sp, target#multisampled));
                discard desc.buffer(0, values, 0i64, Int32.toInt64(Render3d.OpaqueCopyPass.valueBytes())).textureView(1, target#color.defaultView()).textureView(2, target#depth.defaultView());
                let history = sp#gpu.createBuffer("fge SSR history", bytes, Int32.bitwiseOr(BufferUsage.STORAGE,BufferUsage.COPY_DST));
                let made = { texture = texture, top = texture.createView(0, 1), above = above, mips = mips, frame = frame, history = history, bytes = bytes, seq = Ref.fresh(Global,0), projection = Ref.fresh(Global,None), previous = Ref.fresh(Global,Array.repeat(Global,16,0.0f32)), header = ByteBuffer.allocateDirect(80).order(ByteOrder.LITTLE_ENDIAN), values = values, group = sp#gpu.createBindGroup(desc) };
                Ref.put(Some(made), holder);
                made
        }
    }

    def copyLayoutOf(sp: ScreenPasses, multisampled: Bool): BindGroupLayout = if (multisampled) sp#copyLayoutMs else sp#copyLayout

    /// 描き先の写しの作業の絵を手放す（描き先を捨てる時）。
    pub def destroyCopy(holder: Ref[Option[OpaqueCopyTargets], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(holder) |> Option.forEach(c -> {
            c#group.release();
            c#mips |> List.forEach(match (group, view, _, _) -> { group.release(); view.release() });
            c#above |> List.forEach(view -> view.release());
            c#top.release();
            c#texture.destroy();
            c#frame.destroy(); c#history.destroy();
            c#values.destroy()
        });
        Ref.put(None, holder)
    }

    /// 場面の描き先 target の色と深度から写し（RGBA16F・rgb = 色・a = 目からの直線の距離）を作る pass を積み、写しの束ね先を返す（frag の字が無ければ None）。
    /// steps = 映り込みを辿る歩数・traced = この写しを読む物に映り込みを辿る材質があるか（あれば mip も作る）・proj = 場面の射影の行列（列優先 16 個。[2][0]・[2][1] のレンズシフトも距離を戻す式に入れる）。標本つきの描き先は、呼ぶ前の pass が色を resolve の先へ書き終えている前提（Render3d.WebGpuRenderer.Internal.Encode）。写しの行は上が 0・矩形は描き先の全面。
    pub def encodeOpaqueCopy(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, holder: Ref[Option[OpaqueCopyTargets], Global], target: CopySource, proj: Array[Float32, Global], steps: Int32, traced: Bool, camera: Option[Camera3d.Camera3d], advance: Bool): Option[Render3d.WebGpuMaterials.CopyBinding] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        copyPipelineOf(sp, target#multisampled) |> Option.map(pipeline -> {
            // WhyNot: frag の字が無い時に段を作らない — 描かない段は黒のままで、粗い面の映り込みが黒くなる。
            let downsample = if (traced) downsamplePipelineOf(sp) else None;
            let topLevel = if (Option.isEmpty(downsample)) 0 else ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(target#width, target#height);
            let copy = copyTargetsOf(sp, holder, target, Option.nonEmpty(camera), topLevel);
            if (advance and copy#bytes > 96i64) match camera {
                case None => Ref.put(0,copy#seq)
                case Some(cam) =>
                let eyeMatrix = Render3d.matrixArray(Camera3d.viewMatrix(cam));
                let previous = Ref.get(copy#previous);
                let sameProjection = match Ref.get(copy#projection) {
                    case None => false
                    case Some(old) => not List.exists(i -> Array.get(i,old) != Array.get(i,proj), List.range(0,16))
                };
                let tick = if (sameProjection) Ref.get(copy#seq) + 1 else 1;
                Ref.put(Some(proj),copy#projection);
                List.range(0,16) |> List.forEach(i -> discard copy#header.putFloat(i*4,Array.get(i,previous)));
                discard copy#header.putInt(64,tick);
                sp#gpu.writeBuffer(copy#history,0i64,copy#header,0,80);
                Ref.put(eyeMatrix,copy#previous);
                Ref.put(tick,copy#seq)
            } else ();
            let data = sp#cpu;
            // WhyNot: mip を作らない写しで 4 つ目の値を 0 にしない — buffer への書き込みは submit の前にまとめて効き、同じコマの写し 1 を読む物にも 0 が渡る。
            discard data.putFloat(0, 0.0f32).putFloat(4, 0.0f32).putFloat(8, Int32.toFloat32(steps)).putFloat(12, Int32.toFloat32(ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(target#width, target#height)));
            sp#gpu.writeBuffer(copy#frame, 0i64, data, 0, 16);
            discard data.putFloat(0, Array.get(0, proj)).putFloat(4, Array.get(5, proj)).putFloat(8, Array.get(10, proj)).putFloat(12, Array.get(14, proj));
            discard data.putFloat(16, 0.0f32).putFloat(20, 0.0f32).putFloat(24, Int32.toFloat32(target#width)).putFloat(28, Int32.toFloat32(target#height));
            discard data.putFloat(32, Array.get(8, proj)).putFloat(36, Array.get(9, proj)).putFloat(40, 0.0f32).putFloat(44, 0.0f32);
            sp#gpu.writeBuffer(copy#values, 0i64, data, 0, Render3d.OpaqueCopyPass.valueBytes());
            let view = copy#texture.defaultView();
            let desc = new RenderPassDesc("fge scene3d opaque copy");
            discard desc.clearColor(copy#top, 0.0, 0.0, 0.0, 0.0);
            host#stamp(desc, "scene3d:copy");
            let rp = host#encoder().beginRenderPass(desc);
            host#notePass();
            rp.setViewport(0.0, 0.0, Int32.toFloat64(target#width), Int32.toFloat64(target#height), 0.0, 1.0);
            rp.setScissorRect(0, 0, target#width, target#height);
            rp.setPipeline(pipeline);
            rp.setBindGroup(0, copy#group);
            rp.draw(3, 1, 0, 0);
            rp.end();
            downsample |> Option.forEach(encodeDownsample(host, copy));
            { view = view, frame = copy#frame, history = copy#history, bytes = copy#bytes }
        })
    }

    /// 写しの絵の段 1 から先を、1 つ上の段から順に描く pass を積む。
    def encodeDownsample(host: Render3d.WebGpuRenderer.Host, copy: OpaqueCopyTargets, pipeline: RenderPipeline): Unit \ IO =
        copy#mips |> List.forEach(match (group, view, width, height) -> {
            let desc = new RenderPassDesc("fge scene3d opaque copy downsample");
            discard desc.clearColor(view, 0.0, 0.0, 0.0, 0.0);
            host#stamp(desc, "scene3d:copy");
            let rp = host#encoder().beginRenderPass(desc);
            host#notePass();
            rp.setViewport(0.0, 0.0, Int32.toFloat64(width), Int32.toFloat64(height), 0.0, 1.0);
            rp.setScissorRect(0, 0, width, height);
            rp.setPipeline(pipeline);
            rp.setBindGroup(0, group);
            rp.draw(3, 1, 0, 0);
            rp.end()
        })

    /// downsample の pass の pipeline（無ければ作る。frag の字が無ければ None）。
    def downsamplePipelineOf(sp: ScreenPasses): Option[RenderPipeline] \ IO =
        fragmentPipelineOf(sp, "opaque-copy-downsample", "fge scene3d ", ScreenPassKind.OpaqueCopyDownsample, sp#downsampleLayout, TextureFormat.RGBA16_FLOAT)

    /// 全画面の三角形で kind の frag を 1 枚の絵 format へ塗る pipeline（key ごとに 1 回作る。frag の字が無ければ None）。
    def fragmentPipelineOf(sp: ScreenPasses, key: String, label: String, kind: ScreenPassKind, layout: BindGroupLayout, format: TextureFormat): Option[RenderPipeline] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(key, Ref.get(sp#pipelines)) {
            case Some(p) => Some(p)
            case None => moduleOf(sp, kind) |> Option.map(fragment -> {
                let desc = new RenderPipelineDesc(label + key);
                discard desc.bindGroupLayout(layout);
                discard desc.vertex(sp#vertexModule, "vs_main").fragment(fragment, "fs_main");
                discard desc.colorTarget(format);
                let made = sp#gpu.createRenderPipeline(desc);
                Ref.put(Map.insert(key, made, Ref.get(sp#pipelines)), sp#pipelines);
                made
            })
        }
    }

    /// 写しの pass の pipeline（標本つきの奥行きを読む版か・無ければ作る。frag の字が無ければ None）。
    def copyPipelineOf(sp: ScreenPasses, multisampled: Bool): Option[RenderPipeline] \ IO =
        let key = if (multisampled) "opaque-copy-ms" else "opaque-copy";
        let kind = if (multisampled) ScreenPassKind.OpaqueCopyMs else ScreenPassKind.OpaqueCopy;
        fragmentPipelineOf(sp, key, "fge scene3d ", kind, copyLayoutOf(sp, multisampled), TextureFormat.RGBA16_FLOAT)

    // ── 色の場面の深度から奥行きの書き出し（Render3d.WebGpuRenderer.depthFromColorAll） ──

    /// 場面の keys（参照で比べる値の並び）。
    pub def sceneKeysOf(scene: Scene3d.Scene3dCmd): Vector[Object] =
        Vector#{unchecked_cast(scene#instances as Object), unchecked_cast(scene#groups as Object), unchecked_cast(scene#billboards as Object),
                unchecked_cast(scene#multiMeshes as Object), unchecked_cast(scene#camera as Object), unchecked_cast(scene#shaderParams as Object)}

    def sameKeys(a: Vector[Object], b: Vector[Object]): Bool \ IO =
        Vector.length(a) == Vector.length(b) and Vector.forAll(match (x, y) -> new WeakReference(x).refersTo(y), Vector.zip(a, b))

    /// 世代 gen の色の場面 d を控える（同じ世代の物だけ残す）。
    /// 同じ描き先の鍵か、同じ色・深度の絵を持つ前の控えは消す（同じコマで描き先を別の色の場面が使い直すと、
    /// 前の控えが残って当たり、上書きされた絵や作り直しで捨てた絵を bind してしまう）。
    pub def noteDrawnColor(sp: ScreenPasses, d: DrawnColor): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let kept = Ref.get(sp#drawnColor) |> List.filter(x -> x#gen == d#gen and x#slot != d#slot and not sameObject(x#color, d#color) and not sameObject(x#depth, d#depth));
        Ref.put(d :: kept, sp#drawnColor)
    }

    def sameObject(a: Texture, b: Texture): Bool \ IO =
        new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object))

    /// 世代 gen に描いた色の場面のうち、scene（奥行きの書き出し・描き先 width × height・形式 format）と同じ物を描いた物。
    /// 色の場面の描き先は同じ大きさか大きく、縦横比が同じ（丸めの 1 画素の差まで）。format の pipeline が作れない時（frag の字が無い）も None。
    pub def drawnColorFor(sp: ScreenPasses, gen: Int64, scene: Scene3d.Scene3dCmd, width: Int32, height: Int32, format: TextureFormat): Option[DrawnColor] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let keys = sceneKeysOf(scene);
        let all = Ref.get(sp#drawnColor);
        all |> List.find(d -> d#gen == gen and d#width >= width and d#height >= height and sameAspect(d#width, d#height, width, height) and d#shape == psxShapeOf(scene) and sameKeys(d#keys, keys))
            |> Option.filter(d -> Option.nonEmpty(depthPipelineOf(sp, if (d#multisampled) ScreenPassKind.DepthFromBufferMs else ScreenPassKind.DepthFromBuffer, d#multisampled, format)))
    }

    /// 大きい絵 bw × bh と小さい絵 w × h の縦横比が同じか（小さい絵を大きい絵へ拡げた時の差が 1 画素まで）。
    def sameAspect(bw: Int32, bh: Int32, w: Int32, h: Int32): Bool =
        Int64.abs(Int32.toInt64(bw) * Int32.toInt64(h) - Int32.toInt64(bh) * Int32.toInt64(w)) <= Int32.toInt64(Int32.max(bw, bh))

    /// d の深度から、奥行きの書き出しの灰色（near・range）を onto（形式 format・大きさ d と同じ）へ描く pass を積む（frag の字が無ければ偽）。
    pub def encodeDepthFromBuffer(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, key: (Int32, Int32), d: DrawnColor, near: Float64, range: Float64,
                                  onto: TextureView, format: TextureFormat, size: (Int32, Int32)): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (ow, oh) = size;
        let kind = if (d#multisampled) ScreenPassKind.DepthFromBufferMs else ScreenPassKind.DepthFromBuffer;
        match depthPipelineOf(sp, kind, d#multisampled, format) {
            case None => false
            case Some(pipeline) =>
                let bytes = Render3d.OpaqueCopyPass.depthValueBytes();
                let buffer = match Map.get(key, Ref.get(sp#depthValues)) {
                    case Some(b) => b
                    case None =>
                        let b = sp#gpu.createBuffer("fge scene3d depth from buffer", Int32.toInt64(bytes), uniformUsage());
                        Ref.put(Map.insert(key, b, Ref.get(sp#depthValues)), sp#depthValues);
                        b
                };
                let (p0, p5, p10, p14, p8, p9) = d#proj;
                let data = sp#cpu;
                discard data.putFloat(0, p0).putFloat(4, p5).putFloat(8, p10).putFloat(12, p14);
                discard data.putFloat(16, 0.0f32).putFloat(20, 0.0f32).putFloat(24, Int32.toFloat32(ow)).putFloat(28, Int32.toFloat32(oh));
                discard data.putFloat(32, RenderUtil.f32(near)).putFloat(36, RenderUtil.f32(range)).putFloat(40, Int32.toFloat32(d#width)).putFloat(44, Int32.toFloat32(d#height));
                discard data.putFloat(48, p8).putFloat(52, p9).putFloat(56, 0.0f32).putFloat(60, 0.0f32);
                sp#gpu.writeBuffer(buffer, 0i64, data, 0, bytes);
                let desc = new BindGroupDesc("fge scene3d depth from buffer", copyLayoutOf(sp, d#multisampled));
                discard desc.buffer(0, buffer, 0i64, Int32.toInt64(bytes)).textureView(1, d#color.defaultView()).textureView(2, d#depth.defaultView());
                let group = sp#gpu.createBindGroup(desc);
                Ref.put(group :: Ref.get(sp#groups), sp#groups);
                let pass = new RenderPassDesc("fge scene3d depth from buffer");
                discard pass.clearColor(onto, 1.0, 1.0, 1.0, 1.0);
                host#stamp(pass, "scene3d:depth-from-buffer");
                let rp = host#encoder().beginRenderPass(pass);
                host#notePass();
                rp.setViewport(0.0, 0.0, Int32.toFloat64(ow), Int32.toFloat64(oh), 0.0, 1.0);
                rp.setScissorRect(0, 0, ow, oh);
                rp.setPipeline(pipeline);
                rp.setBindGroup(0, group);
                rp.draw(3, 1, 0, 0);
                rp.end();
                true
        }
    }

    def depthPipelineOf(sp: ScreenPasses, kind: ScreenPassKind, multisampled: Bool, format: TextureFormat): Option[RenderPipeline] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = ToString.toString(kind) + ":" + format.name();
        match Map.get(key, Ref.get(sp#pipelines)) {
            case Some(p) => Some(p)
            case None => moduleOf(sp, kind) |> Option.map(fragment -> {
                let desc = new RenderPipelineDesc("fge scene3d " + key);
                discard desc.bindGroupLayout(copyLayoutOf(sp, multisampled));
                discard desc.vertex(sp#vertexModule, "vs_main").fragment(fragment, "fs_main");
                discard desc.colorTarget(format);
                let made = sp#gpu.createRenderPipeline(desc);
                Ref.put(Map.insert(key, made, Ref.get(sp#pipelines)), sp#pipelines);
                made
            })
        }
    }

    /// 半透明と深度を同時にアタッチすると、その深度を WGSL から読めない。
    pub def encodeVolumes(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host, target: {format = RenderTarget.Format, samples = Int32, depth = Texture},
                          onto: {color = TextureView, resolve = Option[TextureView], viewport = (Int32,Int32,Int32,Int32), scissor = (Int32,Int32,Int32,Int32)}, scene: Scene3d.Scene3dCmd,
                          volumes: List[Scene3d.RayVolume]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let passDesc = new RenderPassDesc("fge scene3d volumes");
        let (x,y,w,h) = onto#viewport;
        let divisor = Num.clampInt(1,8,scene#volumeDivisor);
        let lw = Int32.max(1,(w+divisor-1)/divisor);
        let lh = Int32.max(1,(h+divisor-1)/divisor);
        let low = if (divisor == 1) None else Some(volumeTarget(sp,lw,lh));
        let (vx,vy,vw,vh) = if (divisor == 1) onto#viewport else (0,0,lw,lh);
        let (sx,sy,sw,sh) = if (divisor == 1) onto#scissor else (0,0,lw,lh);
        let (samples,format,scale) = match low {
            case None =>
                discard passDesc.loadColor(onto#color);
                Option.forEach(view -> discard passDesc.resolveTo(view), onto#resolve);
                (target#samples,RenderPaint.Internal.WebGpuPipelines.textureFormatOf(target#format),(1.0f32,1.0f32,0.0f32,0.0f32))
            case Some(tex) =>
                discard passDesc.clearColor(tex.defaultView(),0.0,0.0,0.0,0.0);
                (1,TextureFormat.RGBA16_FLOAT,(Int32.toFloat32(w)/Int32.toFloat32(lw), Int32.toFloat32(h)/Int32.toFloat32(lh),Int32.toFloat32(x),Int32.toFloat32(y)))
        };
        host#stamp(passDesc, "scene3d:volumes");
        let pass = host#encoder().beginRenderPass(passDesc);
        host#notePass();
        pass.setViewport(Int32.toFloat64(vx), Int32.toFloat64(vy), Int32.toFloat64(vw), Int32.toFloat64(vh), 0.0, 1.0);
        pass.setScissorRect(sx,sy,sw,sh);
        let camera = scene#camera;
        let axis = Camera3d.forward(camera);
        let depth = v -> Vec3.dot(Vec3.sub(Mat4.apply(v#world, Vec3.mul(Vec3.add(v#low,v#high),0.5)), camera#eye), axis);
        let layout = if (target#samples > 1) sp#volumeLayoutMs else sp#volumeLayout;
        let {forward = ray, right = right, up = up} = Scene3d.Backend.skyBasisOf(scene);
        Sort.sortStableBy(v -> 0.0 - depth(v), volumes) |> List.forEach(v -> {
            Mat4.inverse(v#world) |> Option.forEach(inverse -> {
                let buffer = volumeBuffer(sp);
                writeVolumeValues(sp,buffer,v,camera,(ray,right,up),inverse,onto#viewport,scale);
                let desc = new BindGroupDesc("fge volume",layout);
                discard desc.buffer(0,buffer,0i64,240i64).textureView(1,target#depth.defaultView());
                let group = sp#gpu.createBindGroup(desc);
                Ref.put(group :: Ref.get(sp#groups),sp#groups);
                volumePipeline(sp,layout,format,samples,target#samples > 1,v) |> Option.forEach(pipeline -> {
                    pass.setPipeline(pipeline);
                    pass.setBindGroup(0,group);
                    pass.draw(3,1,0,0)
                })
            })
        });
        pass.end();
        low |> Option.forEach(texture -> compositeVolumes(sp,host,target,onto,scene#camera,texture))
    }

    def volumeTarget(sp: ScreenPasses, w: Int32, h: Int32): Texture \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = (w,h);
        Ref.put(Set.insert(key,Ref.get(sp#volumeSizes)),sp#volumeSizes);
        match Map.get(key,Ref.get(sp#volumeTargets)) {
            case Some(t) => t
            case None =>
                let texture = sp#gpu.createTexture("fge volume color",w,h,TextureFormat.RGBA16_FLOAT,Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT,TextureUsage.TEXTURE_BINDING),1,1);
                Ref.put(Map.insert(key,texture,Ref.get(sp#volumeTargets)),sp#volumeTargets);
                texture
        }
    }

    def volumeBuffer(sp: ScreenPasses): Buffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = match Ref.get(sp#volumeFree) {
            case b :: bs => Ref.put(bs,sp#volumeFree); b
            case Nil => sp#gpu.createBuffer("fge volume values",240i64,Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST))
        };
        Ref.put(buffer :: Ref.get(sp#volumeUsed),sp#volumeUsed);
        buffer
    }

    def writeVolumeValues(sp: ScreenPasses, buffer: Buffer, v: Scene3d.RayVolume, camera: Camera3d.Camera3d,
                          basis: (Vec3.Vec3,Vec3.Vec3,Vec3.Vec3), inverse: Mat4.Mat4,
                          viewport: (Int32,Int32,Int32,Int32), scale: (Float32,Float32,Float32,Float32)): Unit \ IO = unsafe Read[Global] as IO {
        let data = sp#volumeCpu;
        let matrix = Render3d.matrixArray(inverse);
        foreach (i <- List.range(0,16)) { discard data.putFloat(4*i,Array.get(i,matrix)) };
        let (ray,right,up) = basis;
        let rows = (camera#eye,camera#near) :: (ray,camera#far) :: (right,v#time) :: (up,v#emission) ::
                   (v#low,v#density) :: (v#high,Int32.toFloat64(Num.clampInt(1,192,v#steps))) :: Nil;
        List.zipWithIndex(rows) |> List.forEach(match (i,(p,k)) -> {
            let at = 64+16*i;
            discard data.putFloat(at,RenderUtil.f32(p#x)).putFloat(at+4,RenderUtil.f32(p#y)).putFloat(at+8,RenderUtil.f32(p#z)).putFloat(at+12,RenderUtil.f32(k))
        });
        discard data.putFloat(160,RenderUtil.f32(v#tint#r)).putFloat(164,RenderUtil.f32(v#tint#g)).putFloat(168,RenderUtil.f32(v#tint#b)).putInt(172,v#seed);
        let (x,y,w,h) = viewport;
        discard data.putFloat(176,Int32.toFloat32(x)).putFloat(180,Int32.toFloat32(y)).putFloat(184,Int32.toFloat32(w)).putFloat(188,Int32.toFloat32(h));
        foreach (i <- List.range(0,8)) {
            let value = if (i < Vector.length(v#parameters)) Vector.get(i,v#parameters) else 0.0;
            discard data.putFloat(192+i*4,RenderUtil.f32(value))
        };
        let (dx,dy,ox,oy) = scale;
        discard data.putFloat(224,dx).putFloat(228,dy).putFloat(232,ox).putFloat(236,oy);
        sp#gpu.writeBuffer(buffer,0i64,data,0,240)
    }

    type alias VolumePipeline = { label = String, pipeline = Option[RenderPipeline] }

    /// Device が無効な pipeline オブジェクトを返した場合にも、その素材で毎コマ draw を発行し続けない。
    def volumePipeline(sp: ScreenPasses, layout: BindGroupLayout, format: TextureFormat, samples: Int32, depthMs: Bool, volume: Scene3d.RayVolume): Option[RenderPipeline] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = (volume#source,format.name(),samples,depthMs);
        let entries = Ref.get(sp#volumePipelines);
        match List.find(kv -> fst(kv) == key,entries) {
            case Some(hit) =>
                let entry = snd(hit);
                let retained = if (Option.isEmpty(entry#pipeline) or not String.contains({substr = entry#label},sp#gpu.lastError())) entry
                               else {
                                   Option.forEach(p -> p.release(),entry#pipeline);
                                   {pipeline = None | entry}
                               };
                Ref.put((key,retained) :: List.filter(kv -> fst(kv) != key,entries),sp#volumePipelines);
                retained#pipeline
            case None =>
                let serial = Ref.get(sp#volumeSerial);
                Ref.put(serial+1,sp#volumeSerial);
                let label = "fge-volume[${serial}] " + volume#name;
                let module = sp#gpu.createShaderModule(label,Render3d.VolumeShaders.volumeWgsl(volume#source,depthMs));
                let desc = new RenderPipelineDesc(label);
                discard desc.bindGroupLayout(layout).vertex(sp#vertexModule,"vs_main").fragment(module,"fs_main");
                discard desc.colorTarget(format).blend(BlendFactor.ONE,BlendFactor.ONE_MINUS_SRC_ALPHA,BlendOperation.ADD,
                                                       BlendFactor.ONE,BlendFactor.ONE_MINUS_SRC_ALPHA,BlendOperation.ADD).multisample(samples);
                let pipeline = sp#gpu.createRenderPipeline(desc);
                module.release();
                let retained = if (String.contains({substr = label},sp#gpu.lastError())) {pipeline.release(); None} else Some(pipeline);
                List.drop(15,entries) |> List.forEach(kv -> Option.forEach(p -> p.release(),snd(kv)#pipeline));
                Ref.put((key,{label = label, pipeline = retained}) :: List.take(15,entries),sp#volumePipelines);
                retained
        }
    }

    def volumeLayout(gpu: WebGpu, msaa: Bool): BindGroupLayout \ IO =
        let desc = new BindGroupLayoutDesc("fge volume");
        discard desc.buffer(0,ShaderStage.FRAGMENT,BufferBindingType.UNIFORM);
        if (msaa) discard desc.multisampledTexture(1,ShaderStage.FRAGMENT,TextureSampleType.DEPTH)
        else discard desc.texture(1,ShaderStage.FRAGMENT,TextureSampleType.DEPTH);
        gpu.createBindGroupLayout(desc)


    def compositeVolumes(sp: ScreenPasses, host: Render3d.WebGpuRenderer.Host,
                         target: {format = RenderTarget.Format, samples = Int32, depth = Texture},
                         onto: {color = TextureView, resolve = Option[TextureView], viewport = (Int32,Int32,Int32,Int32), scissor = (Int32,Int32,Int32,Int32)},
                         camera: Camera3d.Camera3d, texture: Texture): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (x,y,w,h) = onto#viewport;
        let data = sp#volumeCpu;
        discard data.putFloat(0,Int32.toFloat32(x)).putFloat(4,Int32.toFloat32(y)).putFloat(8,Int32.toFloat32(w)).putFloat(12,Int32.toFloat32(h));
        discard data.putFloat(16,RenderUtil.f32(camera#near)).putFloat(20,RenderUtil.f32(camera#far));
        let buffer = volumeBuffer(sp);
        sp#gpu.writeBuffer(buffer,0i64,data,0,32);
        let ms = target#samples > 1;
        let layout = copyLayoutOf(sp,ms);
        let groupDesc = new BindGroupDesc("fge volume upsample",layout);
        discard groupDesc.buffer(0,buffer,0i64,32i64).textureView(1,texture.defaultView()).textureView(2,target#depth.defaultView());
        let group = sp#gpu.createBindGroup(groupDesc);
        Ref.put(group :: Ref.get(sp#groups),sp#groups);
        let format = RenderPaint.Internal.WebGpuPipelines.textureFormatOf(target#format);
        let key = "volume-upsample:" + format.name() + ":${target#samples}";
        let pipeline = match Map.get(key,Ref.get(sp#pipelines)) {
            case Some(found) => found
            case None =>
                let module = sp#gpu.createShaderModule("fge volume upsample",Render3d.VolumeShaders.upsampleWgsl(ms));
                let desc = new RenderPipelineDesc("fge volume upsample");
                discard desc.bindGroupLayout(layout).vertex(sp#vertexModule,"vs_main").fragment(module,"fs_main");
                discard desc.colorTarget(format).blend(BlendFactor.ONE,BlendFactor.ONE_MINUS_SRC_ALPHA,BlendOperation.ADD,
                                                      BlendFactor.ONE,BlendFactor.ONE_MINUS_SRC_ALPHA,BlendOperation.ADD).multisample(target#samples);
                let made = sp#gpu.createRenderPipeline(desc);
                module.release();
                Ref.put(Map.insert(key,made,Ref.get(sp#pipelines)),sp#pipelines);
                made
        };
        let desc = new RenderPassDesc("fge volume upsample");
        discard desc.loadColor(onto#color);
        Option.forEach(view -> discard desc.resolveTo(view),onto#resolve);
        host#stamp(desc,"scene3d:volume-upsample");
        let pass = host#encoder().beginRenderPass(desc);
        host#notePass();
        pass.setViewport(Int32.toFloat64(x),Int32.toFloat64(y),Int32.toFloat64(w),Int32.toFloat64(h),0.0,1.0);
        let (sx,sy,sw,sh) = onto#scissor;
        pass.setScissorRect(sx,sy,sw,sh);
        pass.setPipeline(pipeline);
        pass.setBindGroup(0,group);
        pass.draw(3,1,0,0);
        pass.end()
    }
}
