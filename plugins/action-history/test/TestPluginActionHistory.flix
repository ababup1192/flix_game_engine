mod TestPluginActionHistory {
    use Plugin.ActionHistory
    @Test
    def keepOnlyOlderSnapshots(): Unit \ Assert =
        let history = ActionHistory.push(3, 4, List#{3, 2, 1});
        Assert.assertEq(expected = Some((3, List#{2})), ActionHistory.undo(1, history))

    @Test
    def invalidIndex(): Unit \ Assert =
        Assert.assertEq(expected = None, ActionHistory.undo(-1, List#{1}))
}
