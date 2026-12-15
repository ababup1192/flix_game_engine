mod TestFramePipeline {
    import java.lang.{RuntimeException, Thread}
    import java.util.concurrent.atomic.AtomicInteger

    /// 飛び飛びのフレームも入力順で一度だけ。保存中に次の更新を始めない。
    @Test
    def testOrderAndBarrier(): Unit \ {Assert, IO} =
        let caller = Thread.currentThread();
        let updated = new AtomicInteger(0);
        let built = new AtomicInteger(0);
        let drawn = new AtomicInteger(0);
        let valid = new AtomicInteger(1);
        let frames = List#{4, 7, 9, 16, 24};
        LwjglLayer.Internal.renderFrames(frames, i -> i == 9, i -> (i, updated.incrementAndGet()),
            (i, snapshot) -> {
                let (j, n) = snapshot;
                if (i != j or built.incrementAndGet() != n) valid.set(0) else ();
                (j, n)
            }, (i, _, scene) -> {
                let (j, n) = scene;
                if (not caller.equals(Thread.currentThread()) or i != j or drawn.incrementAndGet() != n or
                    updated.get() > n + 2 or (i == 9 and updated.get() != n)) valid.set(0) else ()
            });
        Assert.assertEq(expected = 1, valid.get());
        Assert.assertEq(expected = 5, drawn.get());
        Assert.assertEq(expected = 5, updated.get())

    @Test
    def testDrawFailureLeavesTaskHandler(): Unit \ {Assert, IO} =
        let seen = try {
            LwjglLayer.handleTasks(() -> {
                Platform.Tasks.startTask(() -> throw new RuntimeException("step"));
                (throw new RuntimeException("paint"): String)
            })
        } catch {
            case e: RuntimeException => e.getMessage()
        };
        Assert.assertEq(expected = "paint", seen)

    @Test
    def testFailureReachesCaller(): Unit \ {Assert, IO} =
        List.forEach(stage -> {
            let seen = try {
                LwjglLayer.Internal.renderFrames(List.range(0, 9), _ -> false,
                    i -> if (stage == 0 and i == 3) throw new RuntimeException("update") else i,
                    (_, i) -> if (stage == 1 and i == 3) throw new RuntimeException("build") else i,
                    (_, _, i) -> if (stage == 2 and i == 3) throw new RuntimeException("draw") else ());
                ""
            } catch {
                case e: RuntimeException => e.getMessage()
            };
            Assert.assertEq(expected = if (stage == 0) "update" else if (stage == 1) "build" else "draw", seen)
        }, List#{0, 1, 2})
}
