mod TestPluginInfluenceMap {
    use Plugin.InfluenceMap
    @Test
    def layers():Unit \ Assert =
        let m=InfluenceMap.build(List#{"a","b"},List#{"a","a"},(u,p) -> if(u==p) 1.0 else 0.0);
        Assert.assertEq(expected=1.0,InfluenceMap.combine(List#{(1.0,m),(-0.5,m)},"a"))
}
