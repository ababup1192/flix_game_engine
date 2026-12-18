mod TestPluginUtilityAi {
    use Plugin.UtilityAi
    @Test
    def scale():Unit \ Assert =
        let decide=hp -> UtilityAi.chooseFrom(UtilityAi.Mode.Best,0.0,
            List#{UtilityAi.factor("gain",1.0,x -> UtilityAi.linear(0.0,hp,x*hp)),
                  UtilityAi.factor("cost",-0.2,x -> x)},List#{0.25,0.5});
        Assert.assertEq(expected=(Some(0.5),Some(0.5)),(decide(20.0),decide(20000.0)))

    @Test
    def draws():Unit \ Assert =
        let pick=m -> UtilityAi.pick(m,0.8,List#{("a",1.0),("b",3.0)});
        Assert.assertEq(expected=(Some("b"),Some("b"),Some("b"),true),
            (pick(UtilityAi.Mode.TopK(1)),pick(UtilityAi.Mode.Weighted),pick(UtilityAi.Mode.Softmax(0.1)),
             Option.isEmpty(UtilityAi.pick(UtilityAi.Mode.Best,0.0,List.take(0,List#{("x",1.0)})))))
}
