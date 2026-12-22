// WebGPU の 3D の描き手の点光源の影（+ps）と Physical の光（+pu）の変種: 面の viewport の y と、変種の場面を PC の Dawn で描いて device の誤りが 0 件か（画素は読まない）。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（TestWgslDawn と同じ。`[scene3d-dawn] SKIP:` の行を出す）。
// WhyNot: mod TestWebGpuPointShadowsDawn にしない — Render3d.WebGpuRenderer の Host と prepare を、2D の描き手を通さずに呼ぶ。
mod Render3d.WebGpuRenderer.TestWebGpuPointShadowsDawn {
    import fge.webgpu.BufferUsage
    import fge.webgpu.AddressMode
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.BindGroupLayout
    import fge.webgpu.FilterMode
    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureUsage
    import fge.webgpu.BindGroupLayoutDesc
    import fge.webgpu.BufferBindingType
    import fge.webgpu.SamplerBindingType
    import fge.webgpu.ShaderStage
    import fge.webgpu.TextureSampleType
    import fge.webgpu.WebGpu
    use Render3d.WebGpuRenderer.{Dest, Host, prepare}

    // ── 変種の場面を Dawn で描く ──

    def dest(): Dest =
        { key = 0, format = RenderTarget.Format.Rgba8Unorm, samples = 1, height = 64,
          viewport = { x = 0, y = 0, width = 64, height = 64, scaleX = 1.0, scaleY = 1.0 } }

    def isSkippable(why: String): Bool =
        String.contains({ substr = "WebGPU のネイティブはまだ配っていない" }, why) or
        String.contains({ substr = "adapter が無い" }, why) or String.contains({ substr = "No supported adapters" }, why)

    def imageLayout(gpu: WebGpu): BindGroupLayout \ IO =
        let layoutDesc = new BindGroupLayoutDesc("test image");
        discard layoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).sampler(1, ShaderStage.FRAGMENT, SamplerBindingType.FILTERING);
        gpu.createBindGroupLayout(layoutDesc)

    def pasteLayout(gpu: WebGpu): BindGroupLayout \ IO =
        let layoutDesc = new BindGroupLayoutDesc("test paste");
        discard layoutDesc.texture(0, ShaderStage.FRAGMENT, TextureSampleType.FLOAT).buffer(1, ShaderStage.FRAGMENT, BufferBindingType.UNIFORM);
        gpu.createBindGroupLayout(layoutDesc)

    def lamp(): Scene3d.PointLight = { position = Vec3.v3(0.0, 1.0, 0.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 10.0 }

    /// 骨つきの三角・骨の無い三角・絵と metallic と roughness の材質の三角を、点光源 1 本と空で照らす場面。
    def lampScene(pointShadows: Bool, units: Scene3d.LightUnits): Scene3d.RenderCmd =
        let tex = match Texture3d.fromArgb(4, 4, Vector.range(0, 16) |> Vector.map(i -> if (Int32.remainder(i, 2) == 0) -1 else -16777216)) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        };
        let glossy = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Linear) |> Scene3d.withMetallicRoughness(0.5, 0.4);
        let textured = Scene3d.meshInstance(Mesh3d.withBoxUvs(1.0, Render3d.FakeGl.plainTriangle()), Mat4.translate(Vec3.v3(0.5, 0.0, 0.0)))
            |> Scene3d.withMaterial(glossy);
        let skinned = Scene3d.meshInstance(Render3d.FakeGl.skinnedTriangle(), Mat4.identity()) |> Scene3d.withPose(Render3d.FakeGl.poseAt(0.5));
        let plain = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.translate(Vec3.v3(-1.0, 0.0, 0.0)));
        let base = { lightUnits = units, pointLights = lamp() :: Nil, textures = tex :: Nil,
                     sky = Some(Scene3d.gradientSky(Color.rgb(0.2, 0.3, 0.6), Color.rgb(0.7, 0.7, 0.8), Color.rgb(0.3, 0.2, 0.1))) |
                     Render3d.FakeGl.sceneOf(skinned :: plain :: textured :: Nil) };
        let scene = if (pointShadows) { pointShadows = Some({ maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() }) | base } else base;
        Render3d.FakeGl.cmdOf(scene)

    /// 場面 cmd を 1 回の prepare で描いた時の (積んだ pass の数, device の誤りの数)。
    def passesAndErrors(gpu: WebGpu, cmd: Scene3d.RenderCmd): (Int32, Int32) \ IO = passesAndErrorsWith(gpu, _ -> None, cmd)

    /// passesAndErrors の、ビルボードの絵の名前 → 登録した絵 textureOf を渡す版。
    def passesAndErrorsWith(gpu: WebGpu, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture], cmd: Scene3d.RenderCmd): (Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let layout = pasteLayout(gpu);
        let image = imageLayout(gpu);
        let renderer = Render3d.WebGpuRenderer.create(gpu, layout, image);
        let encoder = gpu.createCommandEncoder("test");
        let passes = Ref.fresh(Global, 0);
        let host: Host = { encoder = () -> checked_ecast(encoder), notePass = () -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(passes) + 1, passes) }, flush = () -> checked_ecast(()),
                           skip = (_, _) -> checked_ecast(()), textureOf = name -> checked_ecast(textureOf(name)), textureById = _ -> checked_ecast(None), groupById = _ -> checked_ecast(None), stamp = (_, _) -> checked_ecast(()) };
        discard prepare(renderer, host, dest(), cmd :: Nil);
        gpu.submit(encoder.finish());
        let errors = gpu.errorCount();
        Render3d.WebGpuRenderer.release(renderer);
        image.release();
        layout.release();
        (Ref.get(passes), errors)
    }

    /// 影を落とす灯り 1 本の場面は、atlas の面 6 つの pass と場面の pass 1 つを積み、+ps・+pu・+ps+pu のどの変種でも device の誤りが無い。
    @Test
    def testVariantScenesDrawWithoutDeviceErrors(): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[scene3d-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                let shadowed = passesAndErrors(gpu, lampScene(true, Scene3d.LightUnits.Legacy));
                let physical = passesAndErrors(gpu, lampScene(false, Scene3d.LightUnits.Physical));
                let both = passesAndErrors(gpu, lampScene(true, Scene3d.LightUnits.Physical));
                gpu.destroy();
                Assert.assertEq(expected = ((7, 0), (1, 0), (7, 0)), (shadowed, physical, both))
        }

    /// 影を落とす灯り 4 本と、影を落とすビルボード 300 枚の場面（面ごとの行の値の合計が値の buffer の始めの 64 KB を超える）。
    def crowdScene(): Scene3d.RenderCmd =
        let lampAt = (x: Float64, z: Float64) -> { position = Vec3.v3(x, 1.0, z), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 10.0 };
        let boards = List.range(0, 300) |> List.map(i -> {
            let x = Int32.toFloat64(Int32.remainder(i, 20)) * 0.2 - 2.0;
            let z = Int32.toFloat64(i / 20) * 0.2 - 1.5;
            Scene3d.billboard("chars", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 24.0 } }, Vec3.v3(x, 0.0, z), { x = 0.1, y = 0.2 })
                |> Scene3d.withCastShadows(true)
        });
        let base = { pointLights = lampAt(-1.0, -1.0) :: lampAt(1.0, -1.0) :: lampAt(-1.0, 1.0) :: lampAt(1.0, 1.0) :: Nil, billboards = boards
                   | Render3d.FakeGl.sceneOf(Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity()) :: Nil) };
        Render3d.FakeGl.cmdOf({ pointShadows = Some({ maxShadowedLights = 4, mapSize = 32 | Scene3d.pointShadowMap() }) | base })

    /// 面ごとの行の値の合計が値の buffer より大きい場面でも、値の buffer を先に場面の分だけ取るので device の誤り（書く範囲が buffer に入らない）が無い。
    @Test
    def testManyShadowFacesFitTheValueBuffer(): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[scene3d-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                let registered = (_: String) -> Some({ texId = 1, width = 16.0, height = 24.0, renderTarget = false, flipped = false, version = "1" });
                let (_, errors) = passesAndErrorsWith(gpu, registered, crowdScene());
                gpu.destroy();
                Assert.assertEq(expected = 0, errors)
        }

    // ── 影の面の持ち越しと板（絵の版・描けなかった板）──

    /// 灯り 1 本と、影を落とす板 3 枚の場面。
    def boardScene(): Scene3d.RenderCmd =
        let boards = List.range(0, 3) |> List.map(i ->
            Scene3d.billboard("chars", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 24.0 } }, Vec3.v3(Int32.toFloat64(i) * 0.3, 0.0, 0.5), { x = 0.1, y = 0.2 })
                |> Scene3d.withCastShadows(true));
        let base = { pointLights = lamp() :: Nil, billboards = boards
                   | Render3d.FakeGl.sceneOf(Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity()) :: Nil) };
        Render3d.FakeGl.cmdOf({ pointShadows = Some({ maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() }) | base })

    /// 場面 cmd を同じ描き手で 2 コマ描いた時の、2 コマ目に pass を省いた面の数。versions = コマごとの板の絵の版・renderTarget = 絵がレンダーターゲットか・
    /// withGroup = 板の絵の group を持つか（持たなければ板の行は描けない）。
    def secondFrameSkipped(gpu: WebGpu, cmd: Scene3d.RenderCmd, versions: List[String], renderTarget: Bool, withGroup: Bool): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let layout = pasteLayout(gpu);
        let image = imageLayout(gpu);
        let renderer = Render3d.WebGpuRenderer.create(gpu, layout, image);
        let blank = gpu.createTexture("test board", 1, 1, TextureFormat.RGBA8_UNORM, TextureUsage.TEXTURE_BINDING, 1, 1);
        let sampler = gpu.createSampler("test board", FilterMode.NEAREST, FilterMode.NEAREST, AddressMode.CLAMP_TO_EDGE);
        let desc = new BindGroupDesc("test board", image);
        discard desc.textureView(0, blank.defaultView()).sampler(1, sampler);
        let group = gpu.createBindGroup(desc);
        let skipped = Ref.fresh(Global, 0);
        versions |> List.forEach(version -> {
            let encoder = gpu.createCommandEncoder("test");
            let registered = (_: String) -> Some({ texId = 1, width = 16.0, height = 24.0, renderTarget = renderTarget, flipped = false, version = version });
            let host: Host = { encoder = () -> checked_ecast(encoder), notePass = () -> checked_ecast(()), flush = () -> checked_ecast(()),
                               skip = (_, _) -> checked_ecast(()), textureOf = name -> checked_ecast(registered(name)), textureById = _ -> checked_ecast(None),
                               groupById = _ -> checked_ecast(if (withGroup) Some(group) else None), stamp = (_, _) -> checked_ecast(()) };
            discard prepare(renderer, host, dest(), cmd :: Nil);
            gpu.submit(encoder.finish());
            Ref.put(Render3d.WebGpuRenderer.takeCounts(renderer)#shadowPassesSkipped, skipped);
            Render3d.WebGpuRenderer.afterSubmit(renderer)
        });
        Render3d.WebGpuRenderer.release(renderer);
        Ref.get(skipped)
    }

    def withDawn(f: WebGpu -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[scene3d-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                f(gpu);
                gpu.destroy()
        }

    /// 板の絵の版が同じなら、板が入らない面は 2 コマ目に省かれる（全面省ける場面ではないので 6 未満・板の無い面は 1 つ以上ある）。
    @Test
    def testSameBoardVersionKeepsSkippingUnrelatedFaces(): Unit \ {Assert, IO} = withDawn(gpu -> {
        let same = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, false, true);
        Assert.assertTrue(same >= 1)
    })

    /// 板の絵の版が替わったコマは、板が入る面を描き直す（同じ版より省く面が減る）。
    @Test
    def testChangedBoardVersionRedrawsBoardFaces(): Unit \ {Assert, IO} = withDawn(gpu -> {
        let same = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, false, true);
        let changed = secondFrameSkipped(gpu, boardScene(), "1" :: "2" :: Nil, false, true);
        Assert.assertTrue(changed < same)
    })

    /// レンダーターゲットの絵の板が入る面は鍵を作らず、毎コマ描く。
    @Test
    def testRenderTargetBoardFacesAreAlwaysDrawn(): Unit \ {Assert, IO} = withDawn(gpu -> {
        let same = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, false, true);
        let target = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, true, true);
        Assert.assertTrue(target < same)
    })

    /// 板の絵の group が無くて板を描けなかった面は、次のコマに省かない（描けた時の面だけ省く）。
    @Test
    def testBoardsThatCouldNotBeDrawnAreNotCarried(): Unit \ {Assert, IO} = withDawn(gpu -> {
        let drawn = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, false, true);
        let missing = secondFrameSkipped(gpu, boardScene(), "1" :: "1" :: Nil, false, false);
        Assert.assertTrue(missing < drawn)
    })

    /// カメラに映るのは原点側の 768 体、スポットの中は画面外の 256 体だけ。影の間接描画は後者を読む。
    @Test
    def testShadowIndirectUsesLightFrustum(): Unit \ {Assert, IO} = withDawn(gpu -> {
        let mesh = Mesh3d.fromPolygons(List.range(0, 1000) |> List.map(i -> {
            let y = Int32.toFloat64(i) * 0.0001;
            { points = Vec3.v3(0.0, y, 0.0) :: Vec3.v3(0.1, y, 0.0) :: Vec3.v3(0.0, y, 0.1) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) }
        }));
        let crowd = MultiMesh3d.build(mesh, 1024, i -> Mat4.translate(Vec3.v3(if (i < 256) 12.0 else 0.0, 0.0, 0.0)));
        let light = { position = Vec3.v3(12.0, 5.0, 0.0), target = Vec3.v3(12.0, 0.0, 0.0) | Render3d.FakeGl.shadowSpot() };
        let cmd = Render3d.FakeGl.cmdOf({ multiMeshes = crowd :: Nil, spotLights = light :: Nil | Render3d.FakeGl.sceneOf(Nil) });
        let layout = pasteLayout(gpu);
        let image = imageLayout(gpu);
        let renderer = Render3d.WebGpuRenderer.create(gpu, layout, image);
        let encoder = gpu.createCommandEncoder("test light culling");
        let host: Host = { encoder = () -> checked_ecast(encoder), notePass = () -> checked_ecast(()), flush = () -> checked_ecast(()),
                           skip = (_, _) -> checked_ecast(()), textureOf = _ -> checked_ecast(None), textureById = _ -> checked_ecast(None),
                           groupById = _ -> checked_ecast(None), stamp = (_, _) -> checked_ecast(()) };
        discard prepare(renderer, host, dest(), cmd :: Nil);
        let staging = gpu.createBuffer("test shadow count", 4i64, Int32.bitwiseOr(BufferUsage.COPY_DST, BufferUsage.MAP_READ));
        let slot = unsafe { Read[Global], Write[Global] } as IO { Array.get(0, Render3d.WebGpuRenderer.Internal.State.storesOf(renderer)#shadows#visibility#slots) };
        Option.forEach(s -> encoder.copyBufferToBuffer(s#args, 4i64, staging, 0i64, 4i64), slot);
        gpu.submit(encoder.finish());
        let count = Render3d.WebGpuRenderer.Internal.Buffers.directBytes(4);
        gpu.readBuffer(staging, 0i64, 4, count);
        staging.destroy();
        Render3d.WebGpuRenderer.release(renderer);
        image.release();
        layout.release();
        Assert.assertEq(expected = (256, 0), (count.getInt(0), gpu.errorCount()))
    })
}
