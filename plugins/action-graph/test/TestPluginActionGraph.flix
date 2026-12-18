mod TestPluginActionGraph {
    use Plugin.ActionGraph

    @Test
    pub def priority(): Unit \ Assert =
        let edges = List#{ActionGraph.edge(1,2,0.0,true,4), ActionGraph.edge(0,1,0.0,false,3),
            ActionGraph.edge(0,2,0.0,true,2), ActionGraph.edge(0,3,0.0,true,1)};
        let result = ActionGraph.step(0.1,edges,ActionGraph.init(0));
        Assert.assertEq(expected = (2, Some(2)), (result#cursor#node, result#event))

    @Test
    pub def reenterAtDeadline(): Unit \ Assert =
        let edges = List#{ActionGraph.edge(0,0,0.5,true,1)};
        let a = ActionGraph.step(0.25,edges,ActionGraph.init(0));
        let b = ActionGraph.step(0.25,edges,a#cursor);
        Assert.assertEq(expected = (None,0.25,Some(1),0.0),(a#event,a#cursor#elapsed,b#event,b#cursor#elapsed))

    @Test
    pub def inclusiveTicks(): Unit \ Assert =
        let edges = List#{ActionGraph.window(2, 4, 0, 1, true, 7)};
        let actual = List.map(t -> ActionGraph.stepTicks(t, edges, 0), List#{1, 2, 4, 5});
        Assert.assertEq(expected = List#{None, Some((1, 7)), Some((1, 7)), None}, actual)

    @Test
    pub def diagnosticsMatchWinner(): Unit \ Assert =
        let edges = List#{ActionGraph.window(2, 1, 0, 1, true, 0),
            ActionGraph.window(0, 2, 1, 0, true, 1),
            ActionGraph.window(1, 2, 0, 1, false, 2),
            ActionGraph.window(2, 2, 0, 0, true, 3),
            ActionGraph.window(3, 5, 0, 1, true, 4),
            ActionGraph.window(0, 1, 0, 1, true, 5),
            ActionGraph.window(0, 4, 0, 1, true, 6)};
        let statuses = List#{ActionGraph.Decision.InvalidWindow, ActionGraph.Decision.WrongSource,
            ActionGraph.Decision.Disabled, ActionGraph.Decision.Selected, ActionGraph.Decision.TooEarly,
            ActionGraph.Decision.TooLate, ActionGraph.Decision.LowerPriority};
        Assert.assertEq(expected = (Some((0, 3)), statuses),
            (ActionGraph.stepTicks(2, edges, 0), ActionGraph.explainTicks(2, edges, 0)))

    @Test
    pub def builderPriority(): Unit \ Assert =
        let blocked=ActionGraph.define(1,11) |> ActionGraph.require(false) |> ActionGraph.require(true);
        let wrong=ActionGraph.define(2,22) |> ActionGraph.allowFrom(List#{2,3});
        let first=ActionGraph.define(3,33) |> ActionGraph.allowFrom(List#{0,1});
        let fallback=ActionGraph.define(4,44);
        let selected=ActionGraph.enter(ActionGraph.idle(0),List#{blocked,wrong,first,fallback});
        Assert.assertEq(expected=Some((3,33)),Option.map(p -> (fst(p)#phase,snd(p)),selected))

    @Test
    pub def builderTiming(): Unit \ Assert =
        let rule=ActionGraph.define(2,0) |> ActionGraph.during(1,1) |> ActionGraph.duration(2,3);
        let start=ActionGraph.idle(1);
        let step=a -> ActionGraph.advance(false,a);
        let pick=a -> ActionGraph.enter(a,List#{rule});
        let actual=match pick(step(start)) {
            case Some((a,_)) => Some((a#age,step(a)#phase,step(step(a))#phase,ActionGraph.advance(true,a)#phase))
            case None => None
        };
        Assert.assertEq(expected=(false,Some((0,2,3,3)),false),
            (Option.nonEmpty(pick(start)),actual,Option.nonEmpty(pick(step(step(start))))))

    @Test
    pub def builderInvalidRules(): Unit \ Assert =
        let base=ActionGraph.define(1,0);
        let rules=List#{base |> ActionGraph.allowFrom(Nil),base |> ActionGraph.duration(0,2),
            base |> ActionGraph.during(-1,1),base |> ActionGraph.during(2,1)};
        Assert.assertEq(expected=false,Option.nonEmpty(ActionGraph.enter(ActionGraph.idle(0),rules)))
}
