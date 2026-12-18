mod TestPluginTurnGauge {
    type alias UnitClock = {key=Int32, points=Int32, step=Int32}

    def rules():Plugin.TurnGauge.Rules[UnitClock] =
        {cost=10,id=u -> u#key,rate=u -> u#step,charge=u -> u#points,
         update=(u,n) -> {points=n | u}}

    @Test
    def tieAndOverrun():Unit \ Assert =
        let a={key=1,points=9,step=4};
        let b={key=2,points=8,step=3};
        let order=Plugin.TurnGauge.preview(rules(),4,List#{b,a});
        Assert.assertEq(expected=List#{(1,9),(2,11),(1,3),(2,7)},List.map(u -> (u#key,u#points),order))

    @Test
    def emptyQueue():Unit \ Assert =
        Assert.assertEq(expected=(true,true),(Option.isEmpty(Plugin.TurnGauge.next(rules(),Nil)),List.isEmpty(Plugin.TurnGauge.preview(rules(),5,Nil))))
}
