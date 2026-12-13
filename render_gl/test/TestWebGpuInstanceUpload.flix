mod Render3d.WebGpuRenderer.Internal.Upload.TestWebGpuInstanceUpload {
    use Render3d.WebGpuRenderer.Internal.Upload.{rotateUpload, sendMulti}
    import java.nio.ByteBuffer

    def writes(data: ByteBuffer, bytes: Int32, old: ByteBuffer, valid: Int32): List[(Int32, Int32)] \ IO =
        let log = MutList.empty(Static);
        sendMulti(data, bytes, old, valid, (at, n) -> MutList.push((at, n), log));
        MutList.toList(log)

    /// 初回・再確保は全体。縮小後に増えた末尾は控えと一致していても送る。
    @Test
    def testLength(): Unit \ {Assert, IO} =
        let a = ByteBuffer.allocateDirect(16384);
        let b = ByteBuffer.allocateDirect(16384);
        Assert.assertEq(expected = (0, 16384) :: Nil, writes(a, 16384, b, 0));
        Assert.assertEq(expected = Nil, writes(a, 16384, b, 16384));
        Assert.assertEq(expected = Nil, writes(a, 8320, b, 16384));
        Assert.assertEq(expected = (8320, 8064) :: Nil, writes(a, 16384, b, 8320))

    /// 符号ビットだけの変化・ブロック境界・両端が変わる場合を区別し、読み出し位置を変えない。
    @Test
    def testRange(): Unit \ {Assert, IO} =
        let a = ByteBuffer.allocateDirect(16384);
        let b = ByteBuffer.allocateDirect(16384);
        discard a.putInt(4096, Int32.minValue());
        Assert.assertEq(expected = (4096, 4096) :: Nil, writes(a, 16384, b, 16384));
        discard a.putInt(0, 1);
        discard a.putInt(16380, 1);
        Assert.assertEq(expected = (0, 16384) :: Nil, writes(a, 16384, b, 16384));
        Assert.assertEq(expected = (0, 0, 16384, 16384), (a.position(), b.position(), a.limit(), b.limit()))

    /// 12,329 体の先頭 123 体だけを更新。終端側も 4 KiB の倍数とは限らない。
    @Test
    def testMovingPrefix(): Unit \ {Assert, IO} =
        let bytes = 12329 * 128;
        let a = ByteBuffer.allocateDirect(bytes);
        let b = ByteBuffer.allocateDirect(bytes);
        discard a.putInt(0, 1);
        discard a.putInt(123 * 128 - 4, 1);
        Assert.assertEq(expected = (0, 17536) :: Nil, writes(a, bytes, b, bytes))

    /// 前回の内容を保護し、転送が完了しなかった場合や通常の場面を挟んだ場合は引き継がない。
    @Test
    def testRotate(): Unit \ {Assert, IO} =
        let cpu = Array#{ByteBuffer.allocate(8192)} @ Static;
        let spare = Array#{ByteBuffer.allocate(8192)} @ Static;
        let valid = Array#{8192} @ Static;
        discard Array.get(0, cpu).putInt(0, 42);
        Assert.assertEq(expected = 8192, rotateUpload(cpu, spare, valid, true));
        discard Array.get(0, cpu).putInt(0, 3);
        Assert.assertEq(expected = 42, Array.get(0, spare).getInt(0));
        Assert.assertEq(expected = 0, rotateUpload(cpu, spare, valid, true));
        Array.put(8192, 0, valid);
        Assert.assertEq(expected = 0, rotateUpload(cpu, spare, valid, false));
        Assert.assertEq(expected = 0, rotateUpload(cpu, spare, valid, true))
}

mod LwjglLayer.Internal.WebGpuWindowLayer.TestSurfaceResize {
    use LwjglLayer.Internal.WebGpuWindowLayer.{needsResize, freshAcquisition, noteShown, beforeInput, takeScreen, resetAcquisition}

    /// 単発の停止や描画が途切れた後は入力を待たせない。
    @Test
    def testLateAfterPause(): Unit \ {Assert, IO} =
        let a = freshAcquisition();
        let acquire = () -> checked_ecast((Some(1), 10i64));
        noteShown(a, 90000000i64, 1i64);
        beforeInput(a, 2i64, acquire);
        Assert.assertTrue(Option.isEmpty(Ref.get(a#ready)));
        noteShown(a, 6000000i64, 3i64);
        beforeInput(a, 20000000i64, acquire);
        Assert.assertTrue(Option.isEmpty(Ref.get(a#ready)))

    /// 待ちが続く場合も、連続する poll と present で取得は合計 1 回。失敗も二重取得しない。
    @Test
    def testSingleAcquire(): Unit \ {Assert, IO} =
        let a = freshAcquisition();
        let calls = Ref.fresh(Static, 0);
        let acquire = () -> {
            Ref.put(Ref.get(calls) + 1, calls);
            ((None: Option[Int32]), 123i64)
        };
        noteShown(a, 6000000i64, 1i64);
        noteShown(a, 6000000i64, 2i64);
        beforeInput(a, 3i64, acquire);
        beforeInput(a, 4i64, acquire);
        Assert.assertEq(expected = 1, Ref.get(calls));
        Assert.assertEq(expected = (None, 123i64), takeScreen(a, acquire));
        Assert.assertEq(expected = 1, Ref.get(calls))

    /// リサイズで以前の描き先と待ちの履歴を捨てる。
    @Test
    def testResizeAfterAcquire(): Unit \ {Assert, IO} =
        let a = freshAcquisition();
        noteShown(a, 6000000i64, 1i64);
        noteShown(a, 6000000i64, 2i64);
        beforeInput(a, 3i64, () -> checked_ecast((Some(1), 10i64)));
        Assert.assertEq(expected = Some((Some(1), 10i64)), Ref.get(a#ready));
        resetAcquisition(a);
        Assert.assertEq(expected = (Some(2), 20i64), takeScreen(a, () -> checked_ecast((Some(2), 20i64))));
        Assert.assertEq(expected = 0i64, Ref.get(a#waitAvg))

    /// 重複通知は無視し、最小化からの復帰では元のサイズでも一度だけ描き直す。
    @Test
    def testRestore(): Unit \ {Assert, IO} =
        let minimized = Ref.fresh(Static, false);
        let size = (1920, 1080);
        Assert.assertEq(expected = false, needsResize(minimized, size, 1920, 1080));
        Assert.assertEq(expected = false, needsResize(minimized, size, 0, 1080));
        Assert.assertEq(expected = false, needsResize(minimized, size, 0, 0));
        Assert.assertEq(expected = true, needsResize(minimized, size, 1920, 1080));
        Assert.assertEq(expected = false, needsResize(minimized, size, 1920, 1080));
        Assert.assertEq(expected = true, needsResize(minimized, size, 1280, 720))
}
