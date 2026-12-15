pub mod Render3d.WebGpuRenderer.Internal.SceneResources {
    use Render3d.WebGpuRenderer.{Renderer, RendererData, Host}
    use Render3d.WebGpuRenderer.Internal.State.{storesOf}
    use Render3d.MeshTable
    use Render3d.WebGpuStatic
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuRows.meshAllocator
    use Render3d.Counts.noteMaterialBuild
    use Render3d.SceneList.sourceOf

    /// 持ち越す集まりの行を作る材料（Render3d.WebGpuStatic）。
    pub def staticBuilderOf(r: Renderer, host: Host): WebGpuStatic.Builder \ IO =
        let RendererData.RendererData({counts = counts, gpu = gpu, materials = materials, planner = planner | _}) = r;
        { gpu = gpu, planner = planner, materials = materials, allocator = countingAllocator(r),
          noteBuild = name -> noteMaterialBuild(counts, name, FrameDiagnostics.BuildReason.First),
          tables = tablesOf(r, host), sourceOf = scene -> sourceOf(host#textureOf, scene), registered = registeredOf(r, host) }

    /// 前半の行の番号を振る表（今のコマの世代）。
    pub def tablesOf(r: Renderer, host: Host): Render3d.SceneList.Tables \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = gen, materials = materials | _}) = r;
        let {layouts = layouts, meshes = meshes | _} = storesOf(r);
        { meshes = meshes, textures = WebGpuMaterials.texturesOf(materials), layouts = layouts, gen = Array.get(0, gen), gpuMip = false,
          textureOf = host#textureOf, flipsTargetV = false }
    }

    /// 形を作るたびに MeshUploads を数える、形の表へ渡す関数の組。
    pub def countingAllocator(r: Renderer): MeshTable.MeshAllocator =
        let RendererData.RendererData({counts = counts, gpu = gpu | _}) = r;
        let {meshStore = meshStore | _} = storesOf(r);
        let inner = meshAllocator(gpu, meshStore);
        { create = (handle, mesh) -> { Render3d.Counts.count(counts, Render3d.Counts.Counter.MeshUploads, 1); inner#create(handle, mesh) }, destroy = inner#destroy, ensureTangents = inner#ensureTangents }

    /// 材質が全体の登録の絵を読む道（2D の描き手の絵と、その段つきの写しを作る pass を積む encoder）。
    pub def registeredOf(r: Renderer, host: Host): WebGpuMaterials.Registered =
        let RendererData.RendererData({counts = counts | _}) = r;
        let {encoder = encoder, notePass = notePass, textureById = textureById | _} = host;
        { textureById = textureById, encoding = { encoder = encoder, notePass = notePass },
          noteCopy = () -> Render3d.Counts.count(counts, Render3d.Counts.Counter.MipCopies, 1) }
}
