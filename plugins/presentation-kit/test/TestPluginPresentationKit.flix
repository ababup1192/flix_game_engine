mod TestPluginPresentationKit {
    use Plugin.PresentationKit
    @Test
    def holdForReply(): Unit \ Assert =
        let t = {progress=1.0, arrived=true, elapsed=2.0, hold=1.0, finish=3.0, locked=true};
        Assert.assertEq(expected = (Some((1.0, 0.0)), Some((0.5, 0.5))),
            (PresentationKit.zoom(x -> x, t), PresentationKit.zoom(x -> x, {locked=false | t})))

    @Test
    def stopAtThreshold(): Unit \ Assert =
        Assert.assertEq(expected = 95, PresentationKit.gauge(5, 15, 100, true, 10, 20))

    @Test
    def waitForFreshPress(): Unit \ Assert =
        Assert.assertEq(expected = (3, 3, 0), (PresentationKit.waitForConfirm(4, 3, true),
            PresentationKit.waitForConfirm(3, 3, false), PresentationKit.waitForConfirm(3, 3, true)))
}
