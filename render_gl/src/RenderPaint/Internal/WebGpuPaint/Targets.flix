// RenderPaint.Internal.WebGpuPaint.Targets — 塗りのコア（WebGpuPaint）の Pass（レンダーターゲット）の分。Pass の texture を作る・捨てる・開く・閉じると、
// pass を開く前の history の始末（前のコマの絵を写すか透明にする）と、開いている Pass へ描く所。
// WhyNot: WebGpuPaint の兄弟の mod にしない — 絵の表と encoder と submit を借りるので、子の mod でなければそれらを pub にすることになる。
pub mod RenderPaint.Internal.WebGpuPaint.Targets {
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.RenderPassDesc
    import fge.webgpu.RenderPipeline
    import fge.webgpu.RenderPipelineDesc
    import fge.webgpu.Texture
    import fge.webgpu.TextureUsage
    use RenderFrame.Internal.RenderList
    use RenderFrame.Internal.RenderList.{DepthStencil, PassHistory}
    use RenderPaint.Internal.TargetTable
    use RenderPaint.Internal.WebGpuPaint.{Paint, PaintData, addSlot, bindingsOf, diagnosticsOf, dropSlot, encoderOf, ensureRadialBuiltins, flushPending,
                                          frameStateOf, isHistoryReadIn, paintInto, textureTables, texturesOf}
    use RenderPaint.Internal.WebGpuPipelines

    /// 開いている Pass の texture へ描く（表に無い名前なら何もしない）。描く物（スプライト・面・3D の場面のビルボード）が自分の history を読むなら、pass を開く前に前のコマの絵を写す。
    pub def paintTarget(paint: Paint, spec: RenderTarget.TargetSpec, frame: RenderPaint.Frame): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        ensureRadialBuiltins(paint, frame);
        let PaintData.PaintData({designH = designH, designW = designW, keepHistory = keepHistory | _}) = paint;
        let {msaaTargets = msaaTargets, slots = slots, targets = targets | _} = texturesOf(paint);
        let history = TargetTable.historyFor(webGpuTargetAllocator(paint), textureTables(paint), targets, (designW, designH), spec,
                                             isHistoryReadIn(spec#name, frame), keepHistory);
        TargetTable.rowByName(targets, spec#name)
            |> Option.flatMap(row -> Map.get(row#texture, Ref.get(slots)) |> Option.map(slot -> (row, slot)))
            |> Option.forEach(match (row, slot) -> {
                   let msaa = Map.get(row#texture, Ref.get(msaaTargets));
                   let samples = msaa |> Option.map(snd) |> Option.getWithDefault(1);
                   let pass = RenderList.targetPass((row#width, row#height), { texture = row#texture, format = row#format, load = spec#clear },
                                                    DepthStencil.NoDepthStencil, samples, history);
                   applyHistory(paint, row#texture, slot#texture, row#format, pass#history);
                   paintInto(paint, slot#texture, msaa, row#texture, pass, frame)
               })
    }

    /// pass を開く前の history の始末（TargetTable.historyFor の答え）を、同じ encoder へ積む。
    /// sourceId・source = 開いている描き先の slots の番号と texture（resolve 済みの 1 標本）。
    def applyHistory(paint: Paint, sourceId: Int32, source: Texture, format: RenderTarget.Format, history: PassHistory): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {slots = slots | _} = texturesOf(paint);
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        match history {
            case PassHistory.NoHistory           => ()
            case PassHistory.CopyTo(n)           => Map.get(n, Ref.get(slots)) |> Option.forEach(h -> copyInto(paint, sourceId, source, h#texture, format))
            case PassHistory.ClearTransparent(n) =>
                Map.get(n, Ref.get(slots)) |> Option.forEach(h -> {
                    let pass = encoderOf(paint).beginRenderPass(new RenderPassDesc("fge history").clearColor(h#texture.defaultView(), 0.0, 0.0, 0.0, 0.0));
                    pass.end();
                    Array.put(Array.get(0, frameCounters) + 1, 0, frameCounters)
                })
        }
    }

    /// source の画素を同じ大きさの dest へ 1 画素ずつ写す pass を積む（present と同じ WGSL・blend なし）。
    // WhyNot: encoder の copyTextureToTexture で写さない — render_gl/java の WebGpu の口に足す事になり、GL の層の jar のハッシュとブラウザの実装が動く。
    def copyInto(paint: Paint, sourceId: Int32, source: Texture, dest: Texture, format: RenderTarget.Format): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {frameCounters = frameCounters | _} = frameStateOf(paint);
        let group = copyGroupOf(paint, sourceId, source);
        let pass = encoderOf(paint).beginRenderPass(new RenderPassDesc("fge history copy").clearColor(dest.defaultView(), 0.0, 0.0, 0.0, 0.0));
        pass.setPipeline(copyPipelineOf(paint, format));
        pass.setBindGroup(0, group);
        pass.draw(3, 1, 0, 0);
        pass.end();
        Array.put(Array.get(0, frameCounters) + 1, 0, frameCounters)
    }

    /// 描き先 sourceId を写す元として読む bind group（無ければ作って控える）。
    def copyGroupOf(paint: Paint, sourceId: Int32, source: Texture): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {presentLayout = presentLayout | _} = bindingsOf(paint);
        let {copyGroups = copyGroups | _} = texturesOf(paint);
        match Map.get(sourceId, Ref.get(copyGroups)) {
            case Some(group) => group
            case None =>
                let group = gpu.createBindGroup(new BindGroupDesc("fge history copy", presentLayout).textureView(0, source.defaultView()));
                Ref.put(Map.insert(sourceId, group, Ref.get(copyGroups)), copyGroups);
                group
        }
    }

    /// 形式 format の history へ写す pipeline（無ければ作る）。
    def copyPipelineOf(paint: Paint, format: RenderTarget.Format): RenderPipeline \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {copyPipelines = copyPipelines, presentLayout = presentLayout, presentModule = presentModule | _} = bindingsOf(paint);
        let key = WebGpuPipelines.formatCode(format);
        match Map.get(key, Ref.get(copyPipelines)) {
            case Some(pipeline) => pipeline
            case None =>
                let desc = new RenderPipelineDesc("fge history copy");
                discard desc.bindGroupLayout(presentLayout).vertex(presentModule, "vs_present").fragment(presentModule, "fs_present");
                discard desc.colorTarget(WebGpuPipelines.textureFormatOf(format));
                let pipeline = gpu.createRenderPipeline(desc);
                Ref.put(Map.insert(key, pipeline, Ref.get(copyPipelines)), copyPipelines);
                pipeline
        }
    }

    /// RenderTarget.Target.beginTarget の中身。作り直すか・registry への載せ方は TargetTable が決める（標本の数が変われば作り直す）。
    pub def beginTarget(paint: Paint, spec: RenderTarget.TargetSpec): Unit \ IO =
        let PaintData.PaintData({designH = designH, designW = designW | _}) = paint;
        let {targets = targets | _} = texturesOf(paint);
        discard TargetTable.begin(webGpuTargetAllocator(paint), textureTables(paint), targets, (designW, designH), spec)

    pub def endTarget(paint: Paint): Unit \ IO =
        let {targets = targets | _} = texturesOf(paint);
        discard TargetTable.end(targets)

    /// WebGPU でレンダーターゲットを作る・捨てる関数の組。表の番号は絵の表（slots）の番号（積んだ pass があれば先に submit する）。
    def webGpuTargetAllocator(paint: Paint): TargetTable.TargetAllocator =
        { create = spec -> createTargetSlot(paint, spec), destroy = id -> dropTargetSlot(paint, id) }

    /// spec の 1 標本の texture（読む側が引く・history を写す元）を作り、標本が 2 以上なら標本つきの描き先も作って msaaTargets へ置く。
    /// 標本の数は 1 か 4（RenderList.drawSamplesOf）。頼まれた数と違う時（標本 2 を 4 で描く）は名前ごとに 1 回知らせる。
    def createTargetSlot(paint: Paint, spec: RenderTarget.TargetSpec): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {nearestClamp = nearestClamp | _} = bindingsOf(paint);
        let {msaaTargets = msaaTargets | _} = texturesOf(paint);
        flushPending(paint);
        let format = WebGpuPipelines.textureFormatOf(spec#format);
        let texture = gpu.createTexture("fge pass ${spec#name}", spec#width, spec#height, format,
            Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_SRC)), 1, 1);
        let id = addSlot(paint, texture, nearestClamp, spec#width, spec#height);
        let samples = RenderList.drawSamplesOf(spec#samples, 1 :: 4 :: Nil);
        if (samples > 1) {
            let msaa = gpu.createTexture("fge pass ${spec#name} msaa", spec#width, spec#height, format, TextureUsage.RENDER_ATTACHMENT, 1, samples);
            Ref.put(Map.insert(id, (msaa, samples), Ref.get(msaaTargets)), msaaTargets)
        } else ();
        if (samples > spec#samples and spec#samples > 1) warnMsaaRounded(paint, spec#name, spec#samples, samples) else ();
        id
    }

    /// ターゲットの texture と、あれば標本を持つ描き先を捨てる（積んだ pass があれば先に submit する）。
    def dropTargetSlot(paint: Paint, id: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({pipes = pipes | _}) = paint;
        let {copyGroups = copyGroups, msaaTargets = msaaTargets | _} = texturesOf(paint);
        dropSlot(paint, id);
        WebGpuPipelines.dropStencil(pipes, () -> flushPending(paint), id);
        Map.get(id, Ref.get(msaaTargets)) |> Option.forEach(msaa -> {
            fst(msaa).destroy();
            Ref.put(Map.remove(id, Ref.get(msaaTargets)), msaaTargets)
        });
        Map.get(id, Ref.get(copyGroups)) |> Option.forEach(group -> {
            group.release();
            Ref.put(Map.remove(id, Ref.get(copyGroups)), copyGroups)
        })
    }

    def warnMsaaRounded(paint: Paint, name: String, requested: Int32, drawn: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {msaaWarned = msaaWarned | _} = diagnosticsOf(paint);
        let key = "MSAA ${name}";
        if (Set.memberOf(key, Ref.get(msaaWarned))) ()
        else {
            Ref.put(Set.insert(key, Ref.get(msaaWarned)), msaaWarned);
            Log.fellBack("render-target", name, "標本 ${Int32.toString(drawn)}",
                         "WebGPU の描き先の標本は 1 か 4（標本 ${Int32.toString(requested)} は ${Int32.toString(drawn)} で描く）")
        }
    }

    /// 描き先 fbW × fbH へ design を収めた時の倍率（黒帯の分は入れない）。
    pub def pixelScaleOf(paint: Paint): Float64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let PaintData.PaintData({designH = designH, designW = designW | _}) = paint;
        let {frameSize = frameSize | _} = frameStateOf(paint);
        let (_, _, vpW, _) = RenderFrame.calcViewport(Array.get(0, frameSize), Array.get(1, frameSize), designW, designH);
        Int32.toFloat64(vpW) / Float64.max(1.0, designW)
    }
}
