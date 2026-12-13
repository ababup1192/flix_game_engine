// 窓なしの GPU の session（GpuOffscreen）を WebGPU で開き、塗った箱を readImage で読み戻せる事を PC の Dawn で固定する。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（GL へ落ちた時。`[gpu-offscreen-dawn] SKIP:` の行を出す）。
// WhyNot: mod TestGpuOffscreenDawn にしない — どちらの描き手で開いたかを、GpuOffscreen の中の pub でない enum で見る。
mod GpuOffscreen.TestGpuOffscreenDawn {
    use GpuOffscreen.{SessionData, rgbImage}
    import java.nio.ByteBuffer
    import java.nio.ByteOrder

    /// 64 画素で行がちょうど埋まり、65 画素では余白が入る。透明な画素の RGB も残る。
    def pixelErrors(width: Int32): Int32 \ IO =
        let stride = if (width == 64) 256 else 512;
        let buf = ByteBuffer.allocateDirect(3 * stride).order(ByteOrder.LITTLE_ENDIAN);
        let indices = Vector.range(0, width * 3);
        Vector.forEach((i: Int32) -> {
            let y = i / width;
            let at = y * stride + Int32.modulo(i, width) * 4;
            let alpha = Int32.leftShift(y * 255 / 2, 24);
            discard buf.putInt(at, alpha + y * 90 * 65536 + i * 256 + (255 - i))
        }, indices);
        let image = rgbImage(buf, stride, width, 3);
        discard buf.put(0, 0i8);
        Vector.count((i: Int32) -> {
            let y = i / width;
            let expected = -16777216 + (255 - i) * 65536 + i * 256 + y * 90;
            image.getRGB(Int32.modulo(i, width), y) != expected
        }, indices)

    @Test
    def testRgbIgnoresPaddingAndAlphaAndOwnsItsPixels(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0, 0), (pixelErrors(64), pixelErrors(65)))

    /// 16 × 8 の design・絵もフォントも無い設定。
    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = 16, designHeight = 8, windowWidth = 16, windowHeight = 8, title = "gpu-offscreen",
          textureManifest = Nil, fontManifest = Nil, soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    /// 左上の赤い箱を次のコマで青く塗り直す。WebGPU で開けなければ None。
    def paintedBox(): Option[(Int32, Int32, Int32, (Int32, Int32))] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = 2 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                let draw = color -> {
                    let box = Rect.toDrawable(Rect.make({ x = 8.0, y = 4.0 }, color), Vec2.zero());
                    GpuOffscreen.handle(session, () -> Platform.Draw2d.renderCommands(box :: Nil, Nil, Nil, Nil));
                    GpuOffscreen.readImage(session)
                };
                let first = draw(Color.rgb(1.0, 0.0, 0.0));
                let second = draw(Color.rgb(0.0, 0.0, 1.0));
                let read = (first.getRGB(4, 4), second.getRGB(4, 4), second.getRGB(4, 12), GpuOffscreen.sizeOf(session));
                GpuOffscreen.close(session);
                Some(read)
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    @Test
    def testWebGpuSessionPaintsAndReadsBack(): Unit \ {Assert, IO} =
        match paintedBox() {
            case None =>
                println("[gpu-offscreen-dawn] SKIP: WebGPU で開かない（GL へ落ちたか、どちらも開かない）");
                Assert.assertEq(expected = 0, 0)
            case Some(read) =>
                Assert.assertEq(expected = (-65536, -16776961, -16777216, (32, 16)), read)
        }
}
