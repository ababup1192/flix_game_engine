mod TestPluginGridRay {
    use fge::Dir4
    use Plugin.GridRay

    @Test
    def testOpaqueBoundary(): Unit \ Assert =
        let r = GridRay.trace({x=0,y=0}, Dir4.Right, 10, p ->
            if (p#x == 3) GridRay.Step.Block else GridRay.Step.Pass);
        Assert.assertEq(expected = (List#{1,2},2), (List.map(p -> p#x,r#cells),r#last#x))

    @Test
    def testFirstStop(): Unit \ Assert =
        let r = GridRay.trace({x=0,y=0}, Dir4.Up, 10, p ->
            if (p#y == -2 or p#y == -4) GridRay.Step.Stop else GridRay.Step.Pass);
        Assert.assertEq(expected = (List#{-1,-2},-2), (List.map(p -> p#y,r#cells),r#last#y))

    @Test
    def testOriginExcluded(): Unit \ Assert =
        let castRay = n -> GridRay.trace({x=10,y=0}, Dir4.Left, n, _ -> GridRay.Step.Stop);
        Assert.assertEq(expected = (10,10,9), ((castRay(-1))#last#x,(castRay(0))#last#x,(castRay(1))#last#x))
}
