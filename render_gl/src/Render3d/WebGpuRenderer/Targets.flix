// Render3d.WebGpuRenderer.Targets — WebGPU の 3D の描き手の、場面 1 つの描き先（色・標本・深度の texture と、場面の値の buffer と bind group）を作る・捨てる所。
// WebGpuRenderer の中身（ゲームは呼ばない）。
pub mod Render3d.WebGpuRenderer.Targets {
    import fge.webgpu.TextureFormat
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BufferUsage
    import fge.webgpu.TextureUsage
    use Render3d.WebGpuSceneValues
    use Render3d.WebGpuRenderer.{Renderer, RendererData, SceneTarget}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf}
    use RenderPaint.Internal.WebGpuPipelines

    pub def createTarget(r: Renderer, shape: Render3d.SceneTargets.Shape): SceneTarget \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {blankDepth = blankDepth, blankImage = blankImage, environmentSampler = environmentSampler, floatPasteLayout = floatPasteLayout, pasteLayout = pasteLayout, sceneLayout = sceneLayout | _} = bindingsOf(r);
        let format = WebGpuPipelines.textureFormatOf(shape#format);
        let color = gpu.createTexture("fge scene3d color", shape#width, shape#height, format,
                                      Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING), 1, 1);
        let msaa = if (shape#samples > 1) Some(gpu.createTexture("fge scene3d msaa", shape#width, shape#height, format, TextureUsage.RENDER_ATTACHMENT, 1, shape#samples))
                   else None;
        let depth = gpu.createTexture("fge scene3d depth", shape#width, shape#height, sceneDepthFormat(),
                                      Int32.bitwiseOr(TextureUsage.RENDER_ATTACHMENT, TextureUsage.TEXTURE_BINDING), 1, shape#samples);
        let uniformUsage = Int32.bitwiseOr(BufferUsage.UNIFORM, BufferUsage.COPY_DST);
        let sceneValues = gpu.createBuffer("fge scene3d values", Int32.toInt64(WebGpuSceneValues.sceneValueBytes()), uniformUsage);
        let camera = gpu.createBuffer("fge scene3d camera", Int32.toInt64(Render3dWgsl.cameraBytes()), uniformUsage);
        let paste = gpu.createBuffer("fge scene3d paste", 16i64, uniformUsage);
        let lightValues = gpu.createBuffer("fge scene3d light", Int32.toInt64(Render3dWgsl.lightValueBytes()), uniformUsage);
        let aoValues = gpu.createBuffer("fge scene3d ao", Int32.toInt64(Render3dWgsl.aoValueBytes()), uniformUsage);
        let sceneDesc = new BindGroupDesc("fge scene3d", sceneLayout);
        discard sceneDesc.buffer(0, sceneValues, 0i64, Int32.toInt64(WebGpuSceneValues.sceneValueBytes()));
        discard sceneDesc.textureView(1, blankDepth.defaultView()).textureView(2, blankDepth.defaultView());
        discard sceneDesc.textureView(3, blankImage.defaultView()).sampler(4, environmentSampler).buffer(5, camera, 0i64, Int32.toInt64(Render3dWgsl.cameraBytes()));
        let pasteDesc = new BindGroupDesc("fge scene3d paste", if (shape#format == RenderTarget.Format.R32Float) floatPasteLayout else pasteLayout);
        discard pasteDesc.textureView(0, color.defaultView()).buffer(1, paste, 0i64, 16i64);
        { width = shape#width, height = shape#height, format = shape#format, samples = shape#samples, color = color, msaa = msaa, depth = depth,
          sceneValues = sceneValues, camera = camera, sceneGroup = gpu.createBindGroup(sceneDesc),
          paste = paste, pasteGroup = gpu.createBindGroup(pasteDesc), lightValues = lightValues, aoValues = aoValues, copy = Ref.fresh(Static, None) }
    }

    pub def destroyTarget(t: SceneTarget): Unit \ IO =
        t#sceneGroup.release();
        t#pasteGroup.release();
        t#color.destroy();
        Option.forEach(m -> m.destroy(), t#msaa);
        t#depth.destroy();
        t#sceneValues.destroy();
        t#camera.destroy();
        t#paste.destroy();
        t#lightValues.destroy();
        t#aoValues.destroy();
        Render3d.WebGpuScreenPasses.destroyCopy(t#copy)

    /// 場面の描き先の深度の形式（描き先・pipeline・持ち越した集まりの bundle で同じ物）。
    pub def sceneDepthFormat(): TextureFormat = TextureFormat.DEPTH24_PLUS

    pub def targetAllocator(r: Renderer): Render3d.SceneTargets.Allocator[SceneTarget] = { create = Render3d.WebGpuRenderer.Targets.createTarget(r), destroy = Render3d.WebGpuRenderer.Targets.destroyTarget }
}
