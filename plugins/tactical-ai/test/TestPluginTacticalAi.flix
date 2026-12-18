mod TestPluginTacticalAi {
    use Plugin.TacticalAi
    @Test
    def support():Unit \ Assert =
        let help=xs -> TacticalAi.followUp(x -> x==1,x -> x==2,xs);
        Assert.assertEq(expected=(0.0,0.5,0.25,List#{2}),
            (help(List#{1,2}),help(List#{3,2,1}),TacticalAi.remaining(List#{0.5,0.5}),
             TacticalAi.available(x -> x,Set#{1},List#{1,2})))
}
