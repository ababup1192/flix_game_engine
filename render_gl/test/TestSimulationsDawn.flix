// WebGPU の 3D の描き手が見た目の仕事（MultiMesh3d.Internal.withSimulation）を描く道を、PC の Dawn で固定する。
// 組まずに通すのは、WebGPU で開けない機械だけ（`[simulations-dawn] SKIP:` の行を出す）。
// WhyNot: 影の面の持ち越しの 1 本だけ Host と prepare を直に呼ぶ — 描き手の数（shadowPassesSkipped）は GpuOffscreen の session から読めない。
mod GpuOffscreen.TestSimulationsDawn {
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.BufferBindingType
    import fge.webgpu.SamplerBindingType
    import fge.webgpu.ShaderStage
    import fge.webgpu.TextureSampleType
    import fge.webgpu.WebGpu

    def camera(): Camera3d.Camera3d = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.5, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    /// 前を +z に向けた細い三角（鳥の代わり）。
    def bird(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-0.15, 0.0, -0.2) :: Vec3.v3(0.15, 0.0, -0.2) :: Vec3.v3(0.0, 0.0, 0.3) :: Nil, color = Color.rgb(0.9, 0.8, 0.3) } ::
                            { points = Vec3.v3(0.0, -0.1, -0.2) :: Vec3.v3(0.0, 0.1, -0.2) :: Vec3.v3(0.0, 0.0, 0.3) :: Nil, color = Color.rgb(0.3, 0.6, 0.9) } :: Nil)

    /// 目の前（z = 10 の周り）の箱に count 羽の群れ。prewarm 0 なので時刻 time の刻みの数だけ初めの状態から進めた物。
    def flock(count: Int32, time: Float64): Simulation3d.Simulation3d[Simulation3d.Elements] =
        Simulation3d.Internal.make("birds", Simulation3d.Internal.flockPreset(Simulation3d.Internal.defaultFlockRules()), count,
                                   { min = Vec3.v3(-3.0, -3.0, 7.0), max = Vec3.v3(3.0, 3.0, 13.0) }, time)
            |> Simulation3d.Internal.mapFields(f -> { prewarmSteps = 0, fallbackCount = count | f })

    def isSkippable(why: String): Bool =
        String.contains({ substr = "WebGPU のネイティブはまだ配っていない" }, why) or
        String.contains({ substr = "adapter が無い" }, why) or String.contains({ substr = "No supported adapters" }, why)

    def withDawn(f: WebGpu -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[simulations-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                f(gpu);
                gpu.destroy()
        }

    // ── 点光源の影の面 ──

    def dest(): Render3d.WebGpuRenderer.Dest =
        { key = 0, format = RenderTarget.Format.Rgba8Unorm, samples = 1, height = 64,
          viewport = { x = 0, y = 0, width = 64, height = 64, scaleX = 1.0, scaleY = 1.0 } }

    def pasteLayout(gpu: WebGpu): BindGroupLayout \ IO =
        let layoutDesc = new BindGroupLayoutDesc("test paste");
        discard layoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).buffer(1, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        gpu.createBindGroupLayout(layoutDesc)

    def imageLayout(gpu: WebGpu): BindGroupLayout \ IO =
        let layoutDesc = new BindGroupLayoutDesc("test image");
        discard layoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(1, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING);
        gpu.createBindGroupLayout(layoutDesc)

    /// 目の前の群れを点光源 1 本（範囲 40）の影の面で描く場面。
    def shadowScene(mm: MultiMesh3d.MultiMesh3d): Scene3d.RenderCmd =
        let lamp = { position = Vec3.zero(), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 40.0 };
        let base = { pointLights = lamp :: Nil, multiMeshes = mm :: Nil | Scene3d.scene(camera(), { x = 64.0, y = 64.0 }) };
        { at = Vec2.zero(), clip = None, scene = Scene3d.withPointShadows({ maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() }, base) }

    /// mms を 1 コマずつ順に描き、2 コマ目以降に描き直しを省いた影の面の数を足した物。
    def skippedAfterFirst(gpu: WebGpu, mms: List[MultiMesh3d.MultiMesh3d]): Int32 \ IO =
        let renderer = Render3d.WebGpuRenderer.create(gpu, pasteLayout(gpu), imageLayout(gpu));
        let skipped = Ref.fresh(Static, 0);
        mms |> List.mapWithIndex((k, mm) -> {
            let encoder = gpu.createCommandEncoder("test");
            let host: Render3d.WebGpuRenderer.Host = { encoder = () -> checked_ecast(encoder), notePass = () -> checked_ecast(()), flush = () -> checked_ecast(()),
                       skip = (_, _) -> checked_ecast(()), textureOf = _ -> checked_ecast(None), textureById = _ -> checked_ecast(None),
                       groupById = _ -> checked_ecast(None), stamp = (_, _) -> checked_ecast(()) };
            discard Render3d.WebGpuRenderer.prepare(renderer, host, dest(), shadowScene(mm) :: Nil);
            gpu.submit(encoder.finish());
            let counts = Render3d.WebGpuRenderer.takeCounts(renderer);
            if (k > 0) Ref.put(Ref.get(skipped) + counts#shadowPassesSkipped, skipped) else ();
            Render3d.WebGpuRenderer.afterSubmit(renderer);
            Render3d.WebGpuRenderer.endFrame(renderer)
        }) |> List.forEach(_ -> ());
        Render3d.WebGpuRenderer.release(renderer);
        Ref.get(skipped)

    /// 動く群れの影の面は、時刻が進んだコマで描き直す（形も数も同じ動かない群れは、同じ面を省く）。
    @Test
    def testMovingFlockRedrawsItsShadowFaces(): Unit \ {Assert, IO} =
        withDawn(gpu -> {
            let still = MultiMesh3d.build(bird(), 64, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i) * 0.1 - 3.0, 0.0, 10.0)));
            let moving = (t: Float64) -> MultiMesh3d.Internal.withSimulation(bird(), flock(64, t));
            let skippedStill = skippedAfterFirst(gpu, still :: still :: Nil);
            let skippedMoving = skippedAfterFirst(gpu, moving(0.0) :: moving(0.5) :: Nil);
            Assert.assertEq(expected = true, skippedStill > 0 and skippedMoving < skippedStill)
        })
}
