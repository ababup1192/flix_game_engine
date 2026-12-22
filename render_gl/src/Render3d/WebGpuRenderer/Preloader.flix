// Render3d.WebGpuRenderer.Preloader — WebGPU の 3D の描き手の、先に上げる物（withPreload3d）の宣言の形・絵・材質の program と pipeline を上げ、集まりを先に作る所。
// WebGpuRenderer の中身（ゲームは呼ばない）。
pub mod Render3d.WebGpuRenderer.Preloader {
    use Render3d.Counts.{Phase, noteMaterialBuild, timed}
    use Render3d.MeshTable
    use Render3d.ProgramKey.ShaderVariant
    use Render3d.ScenePlan.{ScenePassSpec}
    use Render3d.Batch.{isSkinned}
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuMaterials.BoundPipeline
    use Render3d.WebGpuRows.MeshBuffers
    use Render3d.WebGpuStatic
    use Render3d.WebGpuRenderer.{Host, Preloaded, Renderer, RendererData}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf, storesOf}
    use Render3d.WebGpuRenderer.Internal.SceneResources.{countingAllocator, registeredOf, staticBuilderOf}
    use Render3d.WebGpuRenderer.Group0.{layoutCodeOf, sceneLayoutOf}

    /// 宣言 cmd の形と絵と材質の program と、画面の形式（RGBA8・標本 1）の pipeline を上げ（GL の Render3d.GlPreload.upload と同じ約束。
    /// 最後に上げた宣言と同じ key なら上げ直さず、cmd の中身も読まない）、宣言の集まりをこのコマの予算まで先に作って進み具合を返す。
    // WhyNot: 全形式の組を作らない — 先読みの時間を増やさず、PostStack が指定した HDR の版だけ描き先を替える。
    // WhyNot: instances を集まりと同じ 1 コマの予算で分けて上げない — GL の Render3d.GlPreload.upload と同じ（候補分けと program の組みを途中で止められない）。
    pub def preload(r: Renderer, host: Host, cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress \ IO =
        let RendererData.RendererData({counts = counts | _}) = r;
        preloadUpload(r, host, cmd);
        timed(counts, Phase.Preload, () -> prepareGroups(r, host))

    /// preload の、前と同じ key なら何もしない上げの所。
    def preloadUpload(r: Renderer, host: Host, cmd: Scene3d.PreloadCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, gen = genHolder, planner = planner | _}) = r;
        let {preloaded = preloaded | _} = storesOf(r);
        let held = Ref.get(preloaded);
        if (held#builtKey == Some(cmd#key)) ()
        else {
            let gen = Array.get(0, genHolder);
            let rebuilds = Render3d.Preload.noteRebuild(planner, gen, held#rebuilds);
            let uploaded = timed(counts, Phase.Preload, () -> preloadCmd(r, host, gen, cmd));
            Ref.put({ rebuilds = rebuilds | uploaded }, preloaded)
        }
    }

    /// preload の、集まりを作る予算の締めを今から budgetMs ミリ秒後に開け直してから進める版（世代は進めない）。
    pub def preloadWithin(r: Renderer, host: Host, cmd: Scene3d.PreloadCmd, budgetMs: Int32): Scene3d.PreloadProgress \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, gen = genHolder | _}) = r;
        let {statics = statics | _} = storesOf(r);
        preloadUpload(r, host, cmd);
        Render3d.StaticRows.reopenBudget(statics#cache, Array.get(0, genHolder), Int32.toInt64(budgetMs) * 1000000i64);
        let progress = timed(counts, Phase.Preload, () -> prepareGroups(r, host));
        Render3d.StaticRows.clearBudget(statics#cache);
        progress
    }

    /// 宣言の集まりを場面ごとに持ち越しの行で先に作り（描かない・このコマの予算まで）、進み具合を返す。
    pub def prepareGroups(r: Renderer, host: Host): Scene3d.PreloadProgress \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = genHolder | _}) = r;
        let {preloaded = preloaded, statics = statics | _} = storesOf(r);
        let held = Ref.get(preloaded);
        if (Vector.isEmpty(held#pairs)) Scene3d.noPreload()
        else {
            let builder = staticBuilderOf(r, host);
            let (progress, settled, meshes, kept) = Render3d.Preload.stepGroups(held#pairs, held#settled, held#kept, Array.get(0, genHolder),
                                                                                (g, scene) -> WebGpuStatic.prepareAhead(statics, builder, scene, g));
            Ref.put({ settled = settled, meshes = Set.union(held#meshes, meshes), kept = kept | held }, preloaded);
            progress
        }
    }

    /// 同じ変種でも Low は画面の映り込みを切った材質になる。色の場面にある組だけを作る。
    def targetFormats(scenes: List[Scene3d.Scene3dCmd], variant: ShaderVariant): List[(Bool, List[RenderTarget.Format])] =
        let key = Scene3d.Backend.preloadVariantKey(variant);
        let empty = { hdr = false, sdr = false, lowHdr = false, lowSdr = false };
        let targets = scenes |> List.foldLeft((acc, s) -> match s#output {
            case Scene3d.Output.Depth(_) => acc
            case Scene3d.Output.Color =>
                if (Scene3d.Backend.preloadVariantKey(Scene3d.preloadVariantOf(s)) != key) acc
                else {
                    let off = Option.exists(i -> not Scene3d.screenInputsFieldsOf(i)#reflections, s#screenInputs);
                    let hdr = Option.exists(Scene3d.isHdrTarget, s#screenInputs);
                    match (off, hdr) {
                        case (false, true)  => { hdr = true | acc }
                        case (false, false) => { sdr = true | acc }
                        case (true, true)   => { lowHdr = true | acc }
                        case (true, false)  => { lowSdr = true | acc }
                    }
                }
        }, empty);
        let targetsOf = (off, hdr, sdr) -> {
            let formats = if (sdr) RenderTarget.Format.Rgba8Unorm :: Nil else Nil;
            let both = if (hdr) RenderTarget.Format.Rgba16Float :: formats else formats;
            if (List.isEmpty(both)) Nil else (off, both) :: Nil
        };
        let found = targetsOf(false, targets#hdr, targets#sdr) ::: targetsOf(true, targets#lowHdr, targets#lowSdr);
        if (List.isEmpty(found)) (false, RenderTarget.Format.Rgba8Unorm :: Nil) :: Nil else found

    /// cmd の置いた物を、既定の版と cmd#variants の版ごとに候補に分け、候補ごとに形と、材質の program と絵か頂点の色の pipeline を上げて、上げた物の控えを返す。
    /// 材質の pipeline は変種の group 0 の layout で作る（場面を描く時と同じ layout の物が控えに残る）。
    pub def preloadCmd(r: Renderer, host: Host, gen: Int64, cmd: Scene3d.PreloadCmd): Preloaded \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, materials = materials, planner = planner | _}) = r;
        let {poseLayout = poseLayout, sceneLayout = sceneLayout | _} = bindingsOf(r);
        let {meshes = meshes, meshStore = meshStore | _} = storesOf(r);
        let instances = (cmd#instances)();
        let scenes = (cmd#scenes)();
        let groups = (Render3d.ProgramKey.defaultShaderVariant() :: Render3d.Preload.extraVariantsOf(cmd))
            |> List.flatMap(v -> targetFormats(scenes, v) |> List.flatMap(match (off, formats) -> {
                let grouping = Render3d.ScenePlan.grouping(planner, Render3d.ScenePlan.freshTables(), _ -> true, _ -> true, false, v, off);
                Render3d.ScenePlan.groupWith(grouping, instances) |> List.map(g -> ((v, formats), g))
            }));
        let source = { textureOf = host#textureOf, own = (cmd#textures)() |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap };
        let allocator = countingAllocator(r);
        let mp = { base = 0, values = WebGpuMaterials.valuesBufferOf(materials), programs = Vector.empty(), format = RenderTarget.Format.Rgba8Unorm, samples = 1,
                   sceneLayout = sceneLayout, sceneLayoutCode = 0, poseLayout = poseLayout, hasPoses = false, bound = Ref.fresh(Global, BoundPipeline.Unbound), groupRow = Array#{-1} @ Global,
                   groups = WebGpuMaterials.frameGroupsOf(materials), cacheable = false, copy = None };
        let noteBuild = name -> noteMaterialBuild(counts, name, FrameDiagnostics.BuildReason.First);
        let missing = name -> Render3d.ScenePlan.warnOnce(planner, "preload:" + name, Render3d.Preload.missingTextureLine(name));
        let textures = groups |> List.flatMap(vg -> {
            let ((v, formats), g) = vg;
            let head = g#batch#head;
            let mesh = Map.get(MeshTable.ensure(meshes, allocator, gen, head#fields#mesh), Ref.get(meshStore));
            match g#surface {
                case Some(request) => formats |> List.flatMap(format ->
                    WebGpuMaterials.preloadMaterial(materials, noteBuild, missing, { format = format, sceneLayout = sceneLayoutOf(r, layoutCodeOf(v)), sceneLayoutCode = layoutCodeOf(v) | mp }, source,
                                                    registeredOf(r, host), gen, request, head, mesh))
                case None =>
                    mesh |> Option.forEach(b -> formats |> List.forEach(format -> preloadShape(r, b, isSkinned(head), v, format)));
                    Nil
            }
        });
        { builtKey = Some(cmd#key), rebuilds = Nil, meshes = groups |> List.map(vg -> Mesh3d.contentHash(snd(vg)#batch#head#fields#mesh)) |> List.toSet,
          textures = List.toSet(textures), pairs = Render3d.Preload.groupPairsOf(planner, { scenes = () -> scenes | cmd }), settled = Set.empty(), kept = Vector.empty() }
    }

    /// 形 mesh の頂点の色の pipeline（画面の形式・標本 1・色の pass）を作る。骨つきの物は形にジョイントがある時だけ。
    def preloadShape(r: Renderer, mesh: MeshBuffers, skinned: Bool, variant: ShaderVariant, format: RenderTarget.Format): Unit \ IO =
        if (skinned and Option.isEmpty(mesh#skinAt)) ()
        else discard Render3d.WebGpuRenderer.LitPipelines.pipelineOf(r, format, 1, ScenePassSpec.Color, mesh#stride, if (skinned) mesh#skinAt else None, variant)
}
