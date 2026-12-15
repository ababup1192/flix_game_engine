pub mod Render3d.WebGpuRenderer.Internal.State {
    use Render3d.WebGpuRenderer.{Renderer, RendererData, Preloaded, ProgramFields, ProgramsOf, BindingFields, BindingsOf, FrameStateFields, FrameStateOf, StagingFields, StagingOf, StoreFields, StoresOf}

    pub def programsOf(r: Renderer): ProgramFields = match r { case RendererData.RendererData({programs = ProgramsOf.ProgramsOf(x) | _}) => x }

    pub def bindingsOf(r: Renderer): BindingFields = match r { case RendererData.RendererData({bindings = BindingsOf.BindingsOf(x) | _}) => x }

    pub def frameStateOf(r: Renderer): FrameStateFields = match r { case RendererData.RendererData({frameState = FrameStateOf.FrameStateOf(x) | _}) => x }

    pub def stagingOf(r: Renderer): StagingFields = match r { case RendererData.RendererData({staging = StagingOf.StagingOf(x) | _}) => x }

    pub def storesOf(r: Renderer): StoreFields = match r { case RendererData.RendererData({stores = StoresOf.StoresOf(x) | _}) => x }

    pub def emptyPreloaded(): Preloaded =
        { builtKey = None, meshes = Set.empty(), textures = Set.empty(), rebuilds = Nil, pairs = Vector.empty(), settled = Set.empty(), kept = Vector.empty() }
}
