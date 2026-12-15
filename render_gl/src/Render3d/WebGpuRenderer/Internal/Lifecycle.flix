// Render3d.WebGpuRenderer.Internal.Lifecycle — 描き手の部品（program・binding・frame の状態・staging・store）を作る所と、解く所。

pub mod Render3d.WebGpuRenderer.Internal.Lifecycle {

    use Render3d.ProgramKey.{defaultShaderVariant}
    use Render3d.ScenePlan.{ScenePassSpec, freshPlanner}
    use Render3d.{MeshTable, WebGpuBillboards, WebGpuMaterials, WebGpuSceneValues, WebGpuShadows, WebGpuSky, WebGpuStatic}
    use Render3d.WebGpuMaterials.{ValuesBinding}
    use Render3d.WebGpuRows.{freshStore, meshAllocator}
    use RenderPaint.Internal.{WebGpuPipelines}
    use Render3d.WebGpuRenderer.{BindingFields, BindingsOf, FrameStateFields, FrameStateOf, ProgramFields, ProgramsOf, Renderer, RendererData, StagingFields, StagingOf, StoreFields, StoresOf}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf, emptyPreloaded, frameStateOf, programsOf, storesOf}
    use Render3d.WebGpuRenderer.Internal.Buffers.{createInstanceBuffer, createPoseBuffer, directBytes, initialInstances, initialPoseBytes}
    use Render3d.WebGpuRenderer.Targets.{targetAllocator}
    import fge.webgpu.AddressMode
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.BufferBindingType
    import fge.webgpu.FilterMode
    import fge.webgpu.ShaderStage
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureUsage
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer

    // WhyNot: createWith に字を引く APIの引数を足して 1 本にしない — ブラウザの束から木で字を作る道（makeRuntimeProvider）へ届くと、wasm に木と printer が残る。
    pub def createFrom(gpu: WebGpu, pasteLayout: BindGroupLayout, imageLayout: BindGroupLayout, binding: ValuesBinding, shaders: Render3d.ShaderLibrary.ShaderSources,
                       textureBudget: Render3d.Internal.CacheBudget.Budget, simulations: Option[Render3d.Internal.SimulationHooks.SimulationHooks]): Renderer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bindings = createBindings(gpu, pasteLayout);
        let r = RendererData.RendererData({
            gpu = gpu, textureBudget = textureBudget, planner = freshPlanner(Render3d.DrawMode.Instanced), counts = Render3d.Counts.freshHolders(), gen = Array#{1i64} @ Static,
            materials = WebGpuMaterials.create(gpu, binding, shaders), shaders = shaders,
            simulations = Render3d.WebGpuRenderer.Simulations.freshSlots(simulations),
            programs = ProgramsOf.ProgramsOf(createPrograms(gpu, shaders)), bindings = BindingsOf.BindingsOf(bindings),
            frameState = FrameStateOf.FrameStateOf(createFrameState(gpu)), staging = StagingOf.StagingOf(createStaging()),
            stores = StoresOf.StoresOf(createStores(gpu, bindings#sceneLayout, imageLayout, shaders))
        });
        // WhyNot: 画面（RGBA8・標本 1）の pipeline を初めて場面が出たコマで作らない — Dawn は pipeline を作り終えるまで待つので、そのコマが詰まる（WebGpuPipelines.buildStartupPipelines と同じ）。
        discard Render3d.WebGpuRenderer.LitPipelines.pipelineOf(r, RenderTarget.Format.Rgba8Unorm, 1, ScenePassSpec.Color, 36, None, defaultShaderVariant());
        r
    }

    pub def createPrograms(gpu: WebGpu, shaders: Render3d.ShaderLibrary.ShaderSources): ProgramFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let wgsl = Render3d.ShaderLibrary.wgslOrBug(shaders);
        { vertexModule = gpu.createShaderModule("fge scene3d lit vs", wgsl(Render3d.ShaderSourceKey.LitVertex(false, false))),
          skinnedModule = gpu.createShaderModule("fge scene3d skinned vs", wgsl(Render3d.ShaderSourceKey.LitVertex(true, false))),
          psxVertexModules = Ref.fresh(Static, Map.empty()),
          fragmentModule = gpu.createShaderModule("fge scene3d lit fs", wgsl(Render3d.ShaderSourceKey.LitFragment(defaultShaderVariant()))),
          depthModule = gpu.createShaderModule("fge scene3d depth fs", wgsl(Render3d.ShaderSourceKey.DepthFragment)),
          variantFragments = Ref.fresh(Static, Map.empty()), pipelines = Ref.fresh(Static, Map.empty()) }
    }

    pub def createBindings(gpu: WebGpu, pasteLayout: BindGroupLayout): BindingFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let poseDesc = new BindGroupLayoutDesc("fge scene3d poses");
        discard poseDesc.buffer(0, ShaderStage.VERTEX, BufferBindingType.READ_ONLY_STORAGE);
        let emptyLayout = gpu.createBindGroupLayout(new BindGroupLayoutDesc("fge scene3d empty"));
        let blankImage = gpu.createTexture("fge scene3d blank", 1, 1, TextureFormat.RGBA8_UNORM,
                                           Int32.bitwiseOr(TextureUsage.TEXTURE_BINDING, TextureUsage.COPY_DST), 1, 1);
        gpu.writeTexture(blankImage, 0, 0, 0, 1, 1, ByteBuffer.allocateDirect(4), 0, 4);
        { sceneLayout = gpu.createBindGroupLayout(Render3d.WebGpuRenderer.Group0.sceneLayoutDesc("fge scene3d", Set.empty())),
          variantLayouts = Ref.fresh(Static, Map.empty()), pasteLayout = pasteLayout,
          floatPasteLayout = gpu.createBindGroupLayout(WebGpuPipelines.sceneLayoutDescOf(true)),
          poseLayout = gpu.createBindGroupLayout(poseDesc), emptyLayout = emptyLayout,
          emptyGroup = gpu.createBindGroup(new BindGroupDesc("fge scene3d empty", emptyLayout)),
          blankDepth = gpu.createTexture("fge scene3d blank depth", 1, 1, TextureFormat.DEPTH32_FLOAT, TextureUsage.TEXTURE_BINDING, 1, 1),
          // WhyNot: layer 1 枚で作らない — 1 枚の texture の既定の view は 2d で、2d-array の binding に付けられない。
          blankDepthArray = gpu.createTextureArray("fge scene3d blank depth array", 1, 1, 2, TextureFormat.DEPTH32_FLOAT, TextureUsage.TEXTURE_BINDING),
          blankImage = blankImage,
          environmentSampler = gpu.createSampler("fge scene3d environment", FilterMode.LINEAR, FilterMode.LINEAR, AddressMode.REPEAT) }
    }

    pub def createFrameState(gpu: WebGpu): FrameStateFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { written = Ref.fresh(Static, Set.empty()),
          visibility = Render3d.WebGpuRenderer.Internal.Visibility.create(gpu),
          instances = Array#{createInstanceBuffer(gpu, initialInstances() * Render3dWgsl.instanceBytes())} @ Static, instanceUsed = Array#{0} @ Static,
          poses = Array#{createPoseBuffer(gpu, initialPoseBytes())} @ Static, posesUsed = Array#{0} @ Static,
          poseGroups = Ref.fresh(Static, Nil), epoch = Array#{0i64} @ Static, sceneGroups = Ref.fresh(Static, Nil) }
    }

    pub def createStaging(): StagingFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { cpuLight = directBytes(Render3dWgsl.lightValueBytes()), sceneOffsets = Render3d.UniformLayout.sceneOffsets(),
          lightOffsets = Render3d.UniformLayout.lightOffsets(), sceneBytes = WebGpuSceneValues.sceneValueBytes(), lightBytes = Render3dWgsl.lightValueBytes(),
          cpuScene = directBytes(WebGpuSceneValues.sceneValueBytes()), cpuCamera = directBytes(Render3dWgsl.cameraBytes()), cpuPaste = directBytes(16),
          stream = Render3d.InstanceValues.freshStream(), synced = Array#{0i64} @ Static,
          cpuInstances = Array#{directBytes(initialInstances() * Render3dWgsl.instanceBytes())} @ Static,
          multiSpare = Array#{directBytes(4)} @ Static, multiBytes = Array#{0} @ Static,
          cpuPoses = Array#{directBytes(initialPoseBytes())} @ Static,
          scratch = Array.repeat(Static, Render3dWgsl.instanceBytes() / 4, 0.0f32),
          multiCarry = Render3d.InstanceValues.freshMultiCarry() }
    }

    pub def createStores(gpu: WebGpu, sceneLayout: BindGroupLayout, imageLayout: BindGroupLayout, shaders: Render3d.ShaderLibrary.ShaderSources): StoreFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { meshes = MeshTable.fresh(), meshStore = freshStore(), layouts = Render3d.MaterialValues.freshLayouts(),
          targets = Render3d.SceneTargets.fresh(), screen = Render3d.WebGpuScreenPasses.create(gpu, shaders), shadows = WebGpuShadows.create(gpu),
          sky = WebGpuSky.create(gpu, sceneLayout, shaders),
          billboards = WebGpuBillboards.create(gpu, sceneLayout, imageLayout, shaders),
          preloaded = Ref.fresh(Static, emptyPreloaded()), statics = WebGpuStatic.fresh() }
    }

    pub def releaseStores(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gpu = gpu, materials = materials | _}) = r;
        let {pipelines = pipelines | _} = programsOf(r);
        let {sceneGroups = sceneGroups | _} = frameStateOf(r);
        let {meshStore = meshStore, meshes = meshes, statics = statics, targets = targets | _} = storesOf(r);
        Render3d.SceneTargets.release(targets, targetAllocator(r));
        Map.forEach((_, p) -> p.release(), Ref.get(pipelines));
        Ref.put(Map.empty(), pipelines);
        MeshTable.release(meshes, meshAllocator(gpu, meshStore));
        WebGpuStatic.release(statics);
        Ref.get(sceneGroups) |> List.forEach(e -> e#group.release());
        Ref.put(Nil, sceneGroups);
        WebGpuMaterials.release(materials)
    }

    pub def releaseParts(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {instances = instances, poses = poses | _} = frameStateOf(r);
        let {billboards = billboards, screen = screen, shadows = shadows, sky = sky | _} = storesOf(r);
        WebGpuShadows.release(shadows);
        WebGpuSky.release(sky);
        Render3d.WebGpuScreenPasses.release(screen);
        WebGpuBillboards.release(billboards);
        Render3d.WebGpuRenderer.Internal.Visibility.release(frameStateOf(r)#visibility);
        Array.get(0, instances).destroy();
        Array.get(0, poses).destroy()
    }

    pub def releasePrograms(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {depthModule = depthModule, fragmentModule = fragmentModule, psxVertexModules = psxVertexModules, skinnedModule = skinnedModule,
             variantFragments = variantFragments, vertexModule = vertexModule | _} = programsOf(r);
        skinnedModule.release();
        Map.forEach((_, m) -> m |> Option.forEach(found -> found.release()), Ref.get(psxVertexModules));
        vertexModule.release();
        fragmentModule.release();
        depthModule.release();
        Map.forEach((_, m) -> m |> Option.forEach(found -> found.release()), Ref.get(variantFragments))
    }

    pub def releaseBindings(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {blankDepth = blankDepth, blankDepthArray = blankDepthArray, blankImage = blankImage, emptyGroup = emptyGroup, emptyLayout = emptyLayout, environmentSampler = environmentSampler,
             floatPasteLayout = floatPasteLayout, poseLayout = poseLayout, sceneLayout = sceneLayout, variantLayouts = variantLayouts | _} = bindingsOf(r);
        emptyGroup.release();
        emptyLayout.release();
        poseLayout.release();
        blankDepth.destroy();
        blankDepthArray.destroy();
        blankImage.destroy();
        environmentSampler.release();
        Map.forEach((_, layout) -> layout.release(), Ref.get(variantLayouts));
        floatPasteLayout.release();
        sceneLayout.release()
    }
}
