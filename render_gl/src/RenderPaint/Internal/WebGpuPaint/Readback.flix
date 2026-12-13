pub mod RenderPaint.Internal.WebGpuPaint.Readback {
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    use RenderPaint.Internal.WebGpuPaint.{Paint, PaintData, frameStateOf}

    pub def release(cache: Ref[Option[(Buffer, ByteBuffer)], Static]): Unit \ IO =
        Option.forEach(pair -> fst(pair).destroy(), Ref.get(cache));
        Ref.put(None, cache)

    // WhyNot: 読み戻さないゲームに画面 2 枚分のメモリを確保しない。サイズが変わったら古い組は残さない。
    def readbackBuffers(gpu: WebGpu, cache: Ref[Option[(Buffer, ByteBuffer)], Static], size: Int32): (Buffer, ByteBuffer) \ IO =
        let cached = Ref.get(cache);
        let capacity = match cached {
            case None => 0
            case Some(pair) => snd(pair).capacity()
        };
        match cached {
            case Some(pair) if capacity == size => pair
            case _ =>
                release(cache);
                let bytes = ByteBuffer.allocateDirect(size);
                let buffer = gpu.createBuffer("fge frame read", Int32.toInt64(size), Int32.bitwiseOr(BufferUsage.COPY_DST, BufferUsage.MAP_READ));
                let pair = (buffer, bytes);
                Ref.put(Some(pair), cache);
                pair
        }

    /// 上から並ぶ RGBA、行のバイト数、幅、高さ。画素は次の読み戻しまで有効。
    pub def readFrameRows(paint: Paint): (ByteBuffer, Int32, Int32, Int32) \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        let {frameSize = frameSize, frameTexture = frameTexture, readback = cache | _} = frameStateOf(paint);
        let width = Array.get(0, frameSize);
        let height = Array.get(1, frameSize);
        let bytesPerRow = (width * 4 + 255) / 256 * 256;
        let (readback, padded) = readbackBuffers(gpu, cache, bytesPerRow * height);
        let encoder = gpu.createCommandEncoder("fge frame read");
        encoder.copyTextureToBuffer(Array.get(0, frameTexture), 0, 0, 0, width, height, readback, 0i64, bytesPerRow);
        gpu.submit(encoder.finish());
        discard padded.clear();
        gpu.readBuffer(readback, 0i64, bytesPerRow * height, padded);
        (padded.asReadOnlyBuffer(), bytesPerRow, width, height)
}
