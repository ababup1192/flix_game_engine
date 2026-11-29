// Render3d.WebGpuRenderer.Preloader — WebGPU の 3D の描き手の、先に上げる物（withPreload3d）の宣言の形・絵・材質の program と pipeline を上げ、集まりを先に作る所。
// WebGpuRenderer の中身（ゲームは呼ばない）。
pub mod Render3d.WebGpuRenderer.Preloader {
    use Render3d.Counts.noteMaterialBuild
    use Render3d.MeshTable
    use Render3d.ProgramKey.ShaderVariant
    use Render3d.ScenePlan.{ScenePassSpec, isSkinned}
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuMaterials.BoundPipeline
    use Render3d.WebGpuRows.MeshBuffers
    use Render3d.WebGpuStatic
    use Render3d.WebGpuRenderer.{Host, Preloaded, Renderer, RendererData, bindingsOf, countingAllocator, layoutCodeOf, registeredOf, sceneLayoutOf, staticBuilderOf, storesOf}

    /// 宣言の集まりを場面ごとに持ち越しの行で先に作り（描かない・このコマの予算まで）、進み具合を返す。
    pub def prepareGroups(r: Renderer, host: Host): Scene3d.PreloadProgress \ IO =
        let {preloaded = preloaded, statics = statics | _} = storesOf(r);
        let held = Ref.get(preloaded);
        if (Vector.isEmpty(held#pairs)) Scene3d.noPreload()
        else {
            let builder = staticBuilderOf(r, host);
            let (progress, settled, meshes) = Render3d.Preload.stepGroups(held#pairs, held#settled, (g, scene) -> WebGpuStatic.prepareAhead(statics, builder, scene, g));
            Ref.put({ settled = settled, meshes = Set.union(held#meshes, meshes) | held }, preloaded);
            progress
        }

    /// cmd の置いた物を、既定の版と cmd#variants の版ごとに候補に分け、候補ごとに形と、材質の program と絵か頂点の色の pipeline を上げて、上げた物の控えを返す。
    /// 材質の pipeline は変種の group 0 の layout で作る（場面を描く時と同じ layout の物が控えに残る）。
    pub def preloadCmd(r: Renderer, host: Host, gen: Int64, cmd: Scene3d.PreloadCmd): Preloaded \ IO =
        let RendererData.RendererData({counts = counts, materials = materials, planner = planner | _}) = r;
        let {poseLayout = poseLayout, sceneLayout = sceneLayout | _} = bindingsOf(r);
        let {meshes = meshes, meshStore = meshStore | _} = storesOf(r);
        let instances = (cmd#instances)();
        let groups = (Render3d.ProgramKey.defaultShaderVariant() :: Render3d.Preload.extraVariantsOf(cmd))
            |> List.flatMap(v -> Render3d.ScenePlan.groupInstances(planner, v, _ -> true, _ -> true, false, instances) |> fst |> List.map(g -> (v, g)));
        let source = { textureOf = host#textureOf, own = (cmd#textures)() |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap };
        let allocator = countingAllocator(r);
        let mp = { base = 0, values = WebGpuMaterials.valuesBufferOf(materials), programs = Vector.empty(), format = RenderTarget.Format.Rgba8Unorm, samples = 1,
                   sceneLayout = sceneLayout, poseLayout = poseLayout, hasPoses = false, bound = Ref.fresh(Static, BoundPipeline.Unbound), groupRow = Array#{-1} @ Static,
                   groups = WebGpuMaterials.frameGroupsOf(materials), cacheable = false };
        let noteBuild = name -> noteMaterialBuild(counts, name, FrameDiagnostics.BuildReason.First);
        let missing = name -> Render3d.ScenePlan.warnOnce(planner, "preload:" + name, Render3d.Preload.missingTextureLine(name));
        let textures = groups |> List.flatMap(vg -> {
            let (v, g) = vg;
            let head = g#batch#head;
            let mesh = Map.get(MeshTable.ensure(meshes, allocator, gen, head#fields#mesh), Ref.get(meshStore));
            match g#surface {
                case Some(request) => WebGpuMaterials.preloadMaterial(materials, noteBuild, missing, { sceneLayout = sceneLayoutOf(r, layoutCodeOf(v)) | mp }, source,
                                                                      registeredOf(r, host), gen, request, head, mesh)
                case None =>
                    mesh |> Option.forEach(b -> preloadShape(r, b, isSkinned(head), v));
                    Nil
            }
        });
        { builtKey = Some(cmd#key), rebuilds = Nil, meshes = groups |> List.map(vg -> Mesh3d.contentHash(snd(vg)#batch#head#fields#mesh)) |> List.toSet,
          textures = List.toSet(textures), pairs = Render3d.Preload.groupPairsOf(planner, cmd), settled = Set.empty() }

    /// 形 mesh の頂点の色の pipeline（画面の形式・標本 1・色の pass）を作る。骨つきの物は形にジョイントがある時だけ。
    def preloadShape(r: Renderer, mesh: MeshBuffers, skinned: Bool, variant: ShaderVariant): Unit \ IO =
        if (skinned and Option.isEmpty(mesh#skinAt)) ()
        else discard Render3d.WebGpuRenderer.LitPipelines.pipelineOf(r, RenderTarget.Format.Rgba8Unorm, 1, ScenePassSpec.Color, mesh#stride, if (skinned) mesh#skinAt else None, variant)
}
