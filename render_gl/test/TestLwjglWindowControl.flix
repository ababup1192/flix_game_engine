mod TestLwjglWindowControl {
    use LwjglLayer.Internal.WindowControl
    import java.lang.RuntimeException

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
