mod TestPluginHitStop {
    @Test
    def boundaries():Unit \ Assert =
        let seq={first=3,spacing=5,hold=2};
        let times=List.map(t -> Plugin.HitStop.frame(seq,2,t),List#{2,3,4,5,6,10,11,12,13,22});
        Assert.assertEq(expected=(10,List#{2,3,3,3,4,8,8,8,9,18}),(Plugin.HitStop.impact(seq,1),times))

    @Test
    def uninterrupted():Unit \ Assert =
        let seq={first=1,spacing=4,hold=0};
        Assert.assertEq(expected=(20,20),(Plugin.HitStop.frame(seq,8,20),Plugin.HitStop.frame({hold=4 | seq},0,20)))
}
