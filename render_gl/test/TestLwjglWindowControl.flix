mod TestLwjglWindowControl {
    use LwjglLayer.Internal.WindowControl
    import java.io.File
    import java.lang.{RuntimeException, System, Thread}
    import sun.misc.Signal

    /// 起動前からある要求も最初の確認で拾う。ディレクトリが消えても閉じ続ける。
    @Test
    def testPendingStop(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let pending = Ref.fresh(Global, true);
        let read = () -> unsafe { Read[Global] } as IO { Ref.get(pending) };
        let poll = WindowControl.poll(() -> 0i64, read);
        let first = poll();
        Ref.put(false, pending);
        Assert.assertEq(expected = (true, true), (first, poll()))
    }

    /// 50ms の直前にファイルを見に行かず、境界では新しい終了要求を読む。
    @Test
    def testStopInterval(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let time = Ref.fresh(Global, 0i64);
        let now = () -> unsafe { Read[Global] } as IO { Ref.get(time) };
        let poll = WindowControl.poll(now, () -> now() > 0i64);
        let first = poll();
        Ref.put(49999999i64, time);
        let before = poll();
        Ref.put(50000000i64, time);
        Assert.assertEq(expected = (false, false, true), (first, before, poll()))
    }

    /// 終了の信号を受けてもプロセスは終わらず、終了要求として見える。
    // WhyNot: 印のプロパティを残さない — 同じ JVM のほかのテストが、終了を求められたと読む。
    @Test
    def testSignalBecomesStopRequest(): Unit \ {Assert, IO} =
        let restore = WindowControl.handleSignals();
        let before = WindowControl.isSignaled();
        Signal.raise(new Signal("TERM"));
        waitForSignal(200);
        let after = WindowControl.stopRequested()();
        restore();
        discard System.clearProperty("fge.window.signaled");
        Assert.assertEq(expected = (false, true), (before, after))

    def waitForSignal(tries: Int32): Unit \ IO =
        if (tries <= 0 or WindowControl.isSignaled()) () else { Thread.sleep(10i64); waitForSignal(tries - 1) }

    /// 同じプロセスで 2 回目に開いても落ちず、前の完了の印は消える。
    @Test
    def testSecondWindowClearsDone(): Unit \ {Assert, IO} =
        let folder = new File(System.getProperty("java.io.tmpdir"), "fge-window-test-${System.nanoTime()}");
        discard folder.mkdirs();
        let control = Some(folder.getAbsolutePath());
        WindowControl.markStarted(control);
        WindowControl.mark(control, "done");
        WindowControl.markStarted(control);
        let left = (new File(folder, "started").isFile(), new File(folder, "done").isFile());
        discard (new File(folder, "started")).delete();
        discard folder.delete();
        discard System.clearProperty("fge.window.started");
        Assert.assertEq(expected = (true, false), left)

    /// ゲーム側と解放側の両方が失敗しても最後まで解放し、先に起きた例外を残す。
    @Test
    def testCleanupAfterFailure(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let stages = Ref.fresh(Global, "");
        let note = (name: String) -> unsafe { Read[Global], Write[Global] } as IO {
            Ref.put(Ref.get(stages) + name, stages)
        };
        let steps = ("wait", () -> { note("wait"); throw new RuntimeException("timeout") }) ::
                    ("release", () -> note(" release")) :: Nil;
        let message = try {
            WindowControl.withCleanup(() -> throw new RuntimeException("game"), steps);
            "success"
        } catch { case e: RuntimeException => e.getMessage() };
        Assert.assertEq(expected = ("game", "wait release"), (message, Ref.get(stages)))
    }

    /// 解放だけが失敗した場合も正常終了を返さない。
    @Test
    def testCleanupFailure(): Unit \ {Assert, IO} =
        let message = try {
            WindowControl.withCleanup(() -> "success", ("device", () -> throw new RuntimeException("device")) :: Nil)
        } catch { case e: RuntimeException => e.getMessage() };
        Assert.assertEq(expected = "device", message)
}
