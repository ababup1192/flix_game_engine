mod TestPluginAssemblyKit {
    use Plugin.AssemblyKit

    @Test
    def filterBySlot(): Unit \ Assert =
        let selected = AssemblyKit.selectSlot(3, AssemblyKit.initial());
        let inside = { view = AssemblyKit.View.Inside | selected };
        Assert.assertEq(expected = (true, false, false, true),
            (AssemblyKit.visible(selected, 3, true), AssemblyKit.visible(selected, 2, false),
             AssemblyKit.visible(inside, 3, true), AssemblyKit.visible(inside, 2, false)))

    @Test
    def halfOpenRows(): Unit \ Assert =
        let row = y -> AssemblyKit.rowAt({ x = 10.0, y = y }, { x = 8.0, y = 20.0, width = 90.0, height = 60.0 }, 3);
        Assert.assertEq(expected = (Some(0), Some(1), None), (row(20.0), row(40.0), row(80.0)))

    @Test
    def boundsClampBeforeComparison(): Unit \ Assert =
        let bars = AssemblyKit.gauge({ x = 1.0, y = 8.0, width = 40.0, height = 3.0 },
            { value = 55.0, baseline = 50.0, lower = 0.0, upper = 40.0, preferLow = false }, AssemblyKit.style(), 1);
        Assert.assertEq(expected = 3, List.length(bars))

    @Test
    def detailedLayout(): Unit \ Assert =
        let compact = AssemblyKit.initial();
        let size = { x = 480.0, y = 300.0 };
        let a = AssemblyKit.layout(size, compact);
        let b = AssemblyKit.layout(size, AssemblyKit.toggleDetails(compact));
        Assert.assertTrue(a#preview#width > b#preview#width and b#preview#x + b#preview#width < b#stats#x)
}
