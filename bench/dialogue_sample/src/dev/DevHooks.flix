mod DevHooks {
    use fge::{App, Resources}

    pub def attach(app: App.App[Resources.With[Res.Res, World.World], {}]): App.App[Resources.With[Res.Res, World.World], {}] =
        app
            |> App.withStarts(Starts.all() |> List.map(Resources.liftStart))
            |> App.withShots(Resources.shotsOf(Shots.names(), Shots.worldOf))
            |> App.withFlow(E2e.table())
            |> App.withFingerprint(Resources.read(E2e.fingerprint))
            |> App.withStatusLine(Resources.read(E2e.fingerprint))

    // WhyNot: POST /render（App.onRenderRequest）はここへ寄せない — 開発の道具の口は Main・E2e でだけ繋ぐ決まり（lint-forbid の dev-request-outside-main）。
    pub def attachWindow(app: App.App[Resources.With[Res.Res, World.World], {}]): App.App[Resources.With[Res.Res, World.World], {}] \ IO =
        app
            |> App.withAnnotationContext(Resources.read((res, w) ->
                { facts = ("状態", E2e.fingerprint(res, w)) :: Nil,
                  layers = ZOrder.layers(), hudLayers = (Nil: List[ZOrder.Layer]) }))
            |> App.withDebug(App.debugFromEnv())
}
