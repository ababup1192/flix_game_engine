mod TestPluginTacticalRpgKit {
    use Plugin.TacticalRpgKit

    @Test
    def lethalMiss():Unit \ Assert =
        let f=TacticalRpgKit.forecast(5,5,80,3);
        Assert.assertEq(expected=(true,0,3),(f#lethal,f#onHit,f#onMiss))

    @Test
    def shieldAndReach():Unit \ Assert =
        Assert.assertEq(expected=(2,0,0),(TacticalRpgKit.counterDamage(1,1,1,1,() -> 5,2),
            TacticalRpgKit.counterDamage(1,1,2,1,() -> 5,2),TacticalRpgKit.counterDamage(0,1,1,1,() -> 5,2)))

    @Test
    def cutoff():Unit \ Assert =
        Assert.assertEq(expected=(true,false,16807),(TacticalRpgKit.connects(80,8599),
            TacticalRpgKit.connects(80,8600),TacticalRpgKit.randomStep(1)))

    @Test
    def order():Unit \ Assert =
        let rules={cost=10,id=u -> u#id,rate=u -> u#rate,charge=u -> u#charge,update=(u,c) -> {charge=c | u}};
        let party=List#{{id=1,rate=3,charge=0},{id=2,rate=5,charge=0}};
        let hits=TacticalRpgKit.preview(rules,2,party,u -> TacticalRpgKit.forecast(10,u#id,100,1));
        Assert.assertEq(expected=List#{2,1}, List.map(f -> f#damage,hits))
}
