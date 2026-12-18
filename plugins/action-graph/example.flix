// ActionGraphExample.dash(ready) は開始と1 tick の例。ゲームでは Active を保存し、同じ状態から次の tick を進めます。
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
