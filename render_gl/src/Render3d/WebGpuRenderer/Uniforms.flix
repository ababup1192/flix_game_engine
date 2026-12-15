// Render3d.WebGpuRenderer.Uniforms — WebGPU の 3D の描き手の、場面の描き先ごとの uniform の buffer（場面の値・目・光・貼る矩形）を書く所。
// WebGpuRenderer の中身（ゲームは呼ばない）。
pub mod Render3d.WebGpuRenderer.Uniforms {
    import fge.webgpu.Texture
    use Render3d.{matrixArray}
    use Render3d.Batch.SpanBatch
    use Render3d.Light.{lightDataOf}
    use Render3d.ProgramKey.{passVariantOf}
    use Render3d.ScenePlan.{ScenePlan}
    use Render3d.ShadowMaps.{ShadowPass}
    use Render3d.WebGpuSceneValues
    use Render3d.WebGpuShadows
    use Render3d.WebGpuSky
    use Render3d.WebGpuRenderer.{Renderer, RendererData, SceneTarget}
    use Render3d.WebGpuRenderer.Group0.{layoutCodeOf}
    use Render3d.WebGpuRenderer.Internal.State.{stagingOf}

    /// 場面の値（光・かすみ・目・環境マップ・奥行きの書き出し・影の地図 shadows を引く値・空の向きの材料）と目と射影の行列とカメラの向き（Render3dWgsl.cameraDeclarations）を
    /// target の buffer へ書く。environment = 環境マップの絵と mip のレベルの数（ensureEnvironment。lightmap は物ごとの値・Render3d.MaterialValues）。
    pub def writeSceneValues(r: Renderer, target: SceneTarget, plan: ScenePlan[SpanBatch], shadows: List[ShadowPass], environment: Option[(Texture, Int32)]): Unit \ IO =
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {cpuCamera = cpuCamera, cpuScene = cpuScene, sceneOffsets = sceneOffsets, sceneBytes = sceneBytes | _} = stagingOf(r);
        let scene = plan#cmd#scene;
        let cam = scene#camera;
        let {camera = cameraValues, height = height, sceneValues = sceneValues, width = width | _} = target;
        let picked = Scene3d.Backend.pickLights(scene);
        let values = cpuScene;
        WebGpuSceneValues.packSceneValues(values, sceneOffsets, lightDataOf(picked, environment |> Option.map(snd) |> Option.getWithDefault(0)));
        WebGpuSceneValues.packShadowValues(values, sceneOffsets, List.map(p -> p#map#sampling, shadows));
        writeLightValues(r, target, scene, shadows);
        // WhyNot: pass ごとに場面の値を書き分けない — 場面の値の buffer は描き先ごとに 1 つで、writeBuffer は encoder の pass より先に効くので、
        //   1 つの encoder の中で pass ごとに書き替えると、どの pass も最後に書いた値で描く。pass が場面の置いた物の 1 つの間は mainPass で足りる。
        WebGpuSceneValues.packPassValues(values, sceneOffsets, plan#mainPass);
        WebGpuSky.packValues(values, sceneOffsets, scene, width, height);
        gpu.writeBuffer(sceneValues, 0i64, values, 0, sceneBytes);
        let camera = cpuCamera;
        let floats = camera.asFloatBuffer();
        discard floats.put(matrixArray(Camera3d.viewMatrix(cam)));
        discard floats.put(matrixArray(Camera3d.projectionMatrix(cam, Scene3d.aspectOf(scene))));
        WebGpuSceneValues.putVec3(camera, 128, cameraVec(Camera3d.right(cam)), 0);
        WebGpuSceneValues.putVec3(camera, 144, cameraVec(Camera3d.up(cam)), 0);
        WebGpuSceneValues.putVec3(camera, 160, cameraVec(Vec3.mul(Camera3d.forward(cam), -1.0)), 0);
        let snapAt = Render3dWgsl.cameraSnapAt();
        let snap = if (passVariantOf(scene)#psx) Scene3d.Psx.vertexSnapOf(scene#psx) else 0.0;
        discard camera.putFloat(snapAt, Int32.toFloat32(width)).putFloat(snapAt + 4, Int32.toFloat32(height));
        discard camera.putFloat(snapAt + 8, RenderUtil.f32(snap)).putFloat(snapAt + 12, 0.0f32);
        gpu.writeBuffer(cameraValues, 0i64, camera, 0, Render3dWgsl.cameraBytes())

    /// 変種の場面の R3dLight（点光源の影の値と 1 / unitsPerMeter²。GL の Render3d.GlShadow.putPointShadow と Render3d.GlLight.putLights が渡す値と同じ）を target#lightValues へ書く。
    /// 既定の変種の場面は書かない。影を落とす灯りの無い場面は全部の slot が −1。
    def writeLightValues(r: Renderer, target: SceneTarget, scene: Scene3d.Scene3dCmd, shadows: List[ShadowPass]): Unit \ IO =
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {cpuLight = cpuLight, lightOffsets = lightOffsets, lightBytes = lightBytes | _} = stagingOf(r);
        if (layoutCodeOf(passVariantOf(scene)) == 0) ()
        else {
            let samplings = List.map(p -> p#map#sampling, shadows);
            WebGpuShadows.packLightValues(cpuLight, lightOffsets, scene, samplings);
            let RendererData.RendererData({counts = counts | _}) = r;
            let (baked, moving) = Render3d.Shadow.bakedCountsOf(Render3d.Shadow.bakedSlotsOf(samplings));
            Render3d.Counts.count(counts, Render3d.Counts.Counter.BakedSlots, baked);
            Render3d.Counts.count(counts, Render3d.Counts.Counter.BakedMovingSlots, moving);
            gpu.writeBuffer(target#lightValues, 0i64, cpuLight, 0, lightBytes)
        }

    /// v を 3 個の float にする（GL の Render3d.GlState.putVec3 と同じく 1 つずつ f32 へ）。
    def cameraVec(v: Vec3.Vec3): Array[Float32, Static] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array#{RenderUtil.f32(v#x), RenderUtil.f32(v#y), RenderUtil.f32(v#z)} @ Static
    }

    /// 貼る矩形 rect（描き先の左上が原点）を target の Paste へ書く: 左上と大きさ。
    pub def writePaste(r: Renderer, target: SceneTarget, rect: (Int32, Int32, Int32, Int32)): Unit \ IO =
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {cpuPaste = cpuPaste | _} = stagingOf(r);
        let (x, y, w, h) = rect;
        let data = cpuPaste;
        discard data.putFloat(0, Int32.toFloat32(x)).putFloat(4, Int32.toFloat32(y));
        discard data.putFloat(8, Int32.toFloat32(Int32.max(1, w))).putFloat(12, Int32.toFloat32(Int32.max(1, h)));
        gpu.writeBuffer(target#paste, 0i64, data, 0, 16)
}
