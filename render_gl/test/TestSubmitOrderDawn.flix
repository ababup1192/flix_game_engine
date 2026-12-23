// GPU への送り方（present の前のスケジュール待ち・書き込みの量の上限）を PC の Dawn で固定する。ウィンドウは開かない。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（`[submit-order-dawn] SKIP:` の行を出す）。
mod TestSubmitOrderDawn {
    import fge.webgpu.BufferUsage
    import fge.webgpu.dawn.DawnWebGpu
    import java.lang.Throwable
    import java.nio.ByteBuffer

    def mebibytes(n: Int32): Int32 = n * 1024 * 1024

    def isSkippable(why: String): Bool =
        String.contains({ substr = "WebGPU のネイティブはまだ配っていない" }, why) or
        String.contains({ substr = "adapter が無い" }, why) or String.contains({ substr = "No supported adapters" }, why)

    def openDawn(): Result[String, DawnWebGpu] \ IO =
        try {
            let gpu = DawnWebGpu.open("");
            Ok(gpu)
        } catch {
            case e: Throwable => Err(e.toString())
        }

    /// Dawn の device で f を流し、終わったら捨てる（開けなければ SKIP の行を出して通す）。
    def withDawn(f: DawnWebGpu -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match openDawn() {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[submit-order-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok(gpu) =>
                f(gpu);
                gpu.destroy()
        }

    /// 4 MiB の書き込みを times 回送り、GPU の完了を待った回数と、最後に書いた値の読み戻しを返す。
    def uploadRepeatedly(gpu: DawnWebGpu, times: Int32): (Int32, Int32) \ IO =
        let size = mebibytes(4);
        let target = gpu.createBuffer("test uploads", Int32.toInt64(size), Int32.bitwiseOr(BufferUsage.COPY_SRC, BufferUsage.COPY_DST));
        let data = ByteBuffer.allocateDirect(size);
        List.range(1, times + 1) |> List.forEach(i -> {
            discard data.putInt(0, i);
            gpu.writeBuffer(target, 0i64, data, 0, size)
        });
        let staging = gpu.createBuffer("test uploads read", 16i64, Int32.bitwiseOr(BufferUsage.COPY_DST, BufferUsage.MAP_READ));
        let encoder = gpu.createCommandEncoder("test uploads read");
        encoder.copyBufferToBuffer(target, 0i64, staging, 0i64, 16i64);
        gpu.submit(encoder.finish());
        let out = ByteBuffer.allocateDirect(16);
        gpu.readBuffer(staging, 0i64, 16, out);
        staging.destroy();
        target.destroy();
        (gpu.uploadWaitCount(), out.getInt(0))

    @Test
    def testNativeHasScheduledWait(): Unit \ {Assert, IO} =
        withDawn(_ -> Assert.assertEq(expected = true, DawnWebGpu.canWaitUntilScheduled()))

    @Test
    def testScheduledWaitReturnsAfterSubmitWithoutErrors(): Unit \ {Assert, IO} =
        withDawn(gpu -> {
            let encoder = gpu.createCommandEncoder("test scheduled");
            let buffer = gpu.createBuffer("test scheduled", 16i64, BufferUsage.COPY_DST);
            encoder.clearBuffer(buffer, 0i64, 16i64);
            gpu.submit(encoder.finish());
            gpu.waitUntilScheduled();
            Assert.assertEq(expected = 0, gpu.errorCount())
        })

    @Test
    def testUploadsBelowLimitDoNotWait(): Unit \ {Assert, IO} =
        withDawn(gpu -> Assert.assertEq(expected = (0, 15), uploadRepeatedly(gpu, 15)))

    @Test
    def testUploadsWaitEachTimeLimitIsReached(): Unit \ {Assert, IO} =
        withDawn(gpu -> Assert.assertEq(expected = (2, 33), uploadRepeatedly(gpu, 33)))
}
