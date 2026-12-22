// 塗りのコア（WebGpuPaint）が場面を貼る時に、その描き先を 3D の描き手へ「使い中」と知らせる配線を、PC の Dawn で device を開いて固定する（画素は読まない）。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（TestWgslDawn と同じ。`[scenes-dawn] SKIP:` の行を出す）。
// WhyNot: WebGpuPaint の外の mod にしない — prepare と貼る間に submit を挟むのに、WebGpuPaint の pass を開く所と submit する所を直に呼ぶ。
mod RenderPaint.Internal.WebGpuPaint.Scenes.TestScenesDawn {
    import fge.webgpu.Texture
    import fge.webgpu.WebGpu
    use RenderFrame.Internal.RenderList
    use RenderFrame.Internal.RenderList.{DepthStencil, PassSpec}
    use RenderPaint.Internal.WebGpuPaint.{Paint, flushPending, frameStateOf, openPass}
    use RenderPaint.Internal.WebGpuPaint.Scenes.{paste, prepare}

    import fge.webgpu.TextureFormat
    import fge.webgpu.TextureUsage

    def camera(): Camera3d.Camera3d = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    /// 目の前（z = 10）に四角 1 枚を置いた 64 × 64 の場面。
    def scene(): Scene3d.RenderCmd =
        let quad = { points = Vec3.v3(-2.0, -2.0, 10.0) :: Vec3.v3(-2.0, 2.0, 10.0) :: Vec3.v3(2.0, 2.0, 10.0) :: Vec3.v3(2.0, -2.0, 10.0) :: Nil,
                     color = Color.rgb(0.8, 0.4, 0.2) };
        let cmd = { instances = Scene3d.meshInstance(Mesh3d.fromPolygons(quad :: Nil), Mat4.identity()) :: Nil | Scene3d.scene(camera(), { x = 64.0, y = 64.0 }) };
        { at = Vec2.zero(), clip = None, scene = cmd }

    def screen(): PassSpec = RenderList.screenPass((64, 64), (64.0, 64.0), Color.rgb(0.0, 0.0, 0.0), DepthStencil.NoDepthStencil)

    def target(): (RenderTarget.Format, Int32) = (RenderTarget.Format.Rgba8Unorm, 1)

    /// 同じ色の深度を全面へ直接出せる。位置がずれる時や別の場面がある時は貼り付けに戻る。
    @Test
    def testFullDepthOnly(): Unit \ {Assert, IO} =
        checkDepth(RenderTarget.Format.R32Float, TextureFormat.R32_FLOAT)

    @Test
    def testFullHdrDepthOnly(): Unit \ {Assert, IO} =
        checkDepth(RenderTarget.Format.Rgba16Float, TextureFormat.RGBA16_FLOAT)

    def checkDepth(format: RenderTarget.Format, gpuFormat: TextureFormat): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) => Assert.assertTrue(isSkippable(why))
            case Ok(gpu) =>
                let paint = RenderPaint.Internal.WebGpuPaint.create(gpu, { designWidth = 64, designHeight = 64, clearColor = Color.rgb(0.0, 0.0, 0.0), width = 64, height = 64,
                    scene3d = Render3d.WebGpuRenderer.makeScenes });
                let texture = gpu.createTexture("depth output", 64, 64, gpuFormat, TextureUsage.RENDER_ATTACHMENT, 1, 1);
                let color = scene();
                let depth = { scene = { output = Scene3d.Output.Depth({ near = 1.0, range = 99.0 }) | color#scene } | color };
                let draw = cmds -> RenderPaint.Internal.WebGpuPaint.Scenes.directDepth(paint, 1, screen(), format, texture, { scenes = cmds | RenderPaint.emptyFrame() });
                // 色より先に描けるのは等倍の R32 出力だけ。縮小・移動や他の描画との合成には使わない。
                let firstDepth = draw(depth :: Nil);
                let repeated = draw(depth :: Nil);
                let design = draw({ scene = { resolution = Scene3d.Resolution.Design | depth#scene } | depth } :: Nil);
                let partial = draw({ scene = { size = Vec2.v2(32.0, 32.0) | depth#scene } | depth } :: Nil);
                let displaced = draw({ at = Vec2.v2(1.0, 0.0) | depth } :: Nil);
                let firstColor = draw(color :: Nil);
                discard prepare(paint, 0, target(), screen(), color :: Nil);
                let shifted = draw({ at = Vec2.v2(1.0, 0.0) | depth } :: Nil);
                let mixed = draw(depth :: color :: Nil);
                let full = draw(depth :: Nil);
                let again = draw(depth :: Nil);
                flushPending(paint);
                RenderPaint.Internal.WebGpuPaint.release(paint);
                texture.destroy();
                let errors = gpu.errorCount();
                gpu.destroy();
                Assert.assertEq(expected = (format == RenderTarget.Format.R32Float), firstDepth);
                Assert.assertEq(expected = firstDepth, repeated);
                Assert.assertEq(expected = (false, false, false, false), (design, partial, displaced, firstColor));
                Assert.assertEq(expected = (false, false, true, true, 0), (shifted, mixed, full, again, errors))
        }

    def isSkippable(why: String): Bool =
        String.contains({ substr = "WebGPU のネイティブはまだ配っていない" }, why) or
        String.contains({ substr = "adapter が無い" }, why) or String.contains({ substr = "No supported adapters" }, why)

    /// 場面を描く → submit → 2D の pass に Scenes.paste で貼る → 同じ描き先の場面をもう一度描く、の順で、2 回目が先に submit を 1 回頼む
    /// （貼った描き先を使い中と知らせていなければ、まだ submit していない貼る pass の値を先回りして書き換え、submit は増えない）。
    @Test
    def testPasteMarksTargetInUse(): Unit \ {Assert, IO} =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[scenes-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                let submits = submitsAroundPaste(gpu);
                gpu.destroy();
                Assert.assertEq(expected = 1, submits)
        }

    def submitsAroundPaste(gpu: WebGpu): Int32 \ IO =
        let paint = RenderPaint.Internal.WebGpuPaint.create(gpu, { designWidth = 64, designHeight = 64, clearColor = Color.rgb(0.0, 0.0, 0.0), width = 64, height = 64,
                                                                    scene3d = Render3d.WebGpuRenderer.makeScenes });
        let first = prepare(paint, 0, target(), screen(), scene() :: Nil);
        flushPending(paint);
        let before = submitsOf(paint);
        let pass = openPass(paint, frameTextureOf(paint), None, 0, screen());
        paste(paint, target(), Vector.get(0, first), pass, 0);
        pass.end();
        discard prepare(paint, 0, target(), screen(), scene() :: Nil);
        let counted = submitsOf(paint) - before;
        flushPending(paint);
        RenderPaint.Internal.WebGpuPaint.release(paint);
        counted

    /// このコマの submit の数。
    def submitsOf(paint: Paint): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(1, frameStateOf(paint)#frameCounters)
    }

    def frameTextureOf(paint: Paint): Texture \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(0, frameStateOf(paint)#frameTexture)
    }
}
