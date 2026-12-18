mod ActionGraphExample {
    use Plugin.ActionGraph

    pub def dash(ready: Bool): ActionGraph.Active[Int32] =
        let rule = ActionGraph.define(1, "dash")
            |> ActionGraph.allowFrom(List#{0, 2})
            |> ActionGraph.require(ready)
            |> ActionGraph.duration(10, 0);
        let start = ActionGraph.idle(0);
        match ActionGraph.enter(start, List#{rule}) {
            case Some((next, _)) => ActionGraph.advance(false, next)
            case None => start
        }
}
