mod TestPluginRoguelikeKit {
    @Test
    def partialDraw(): Unit \ Assert =
        let ids = Plugin.RoguelikeKit.draw(3, 5, (_, n) -> n - 1);
        Assert.assertEq(expected=List#{4, 0, 1}, Vector.toList(ids))

    @Test
    def exhaustedPool(): Unit \ Assert =
        let ids = Plugin.RoguelikeKit.draw(4, 2, (_, _) -> -1);
        Assert.assertEq(expected=List#{1, 0}, Vector.toList(ids))

    @Test
    def emptyPool(): Unit \ Assert =
        Assert.assertEq(expected=0, Vector.length(Plugin.RoguelikeKit.draw(2, 0, (_, _) -> 0)))

    @Test
    def reflectedBoundary(): Unit \ Assert =
        let room = {shape=3, centerX=5, centerY=4, radiusX=2, radiusY=1, flipX=true, flipY=true};
        let inside = (x, y) -> Plugin.RoguelikeKit.contains((id, dx, dy) -> id == 3 and dx < 0 and dy > 0, room, x, y);
        Assert.assertEq(expected=(true, false, false, false), (inside(7, 3), inside(8, 3), inside(3, 3), inside(7, 5)))
}
