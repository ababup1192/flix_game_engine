// DevHooks — 開発の道具を App へ繋ぐ。attach は Game.app（始まりの登録簿・描き出しの場面・flow の語彙・指紋・1 行の要点）、
// attachWindow は Main（窓でだけ動く注釈・デバッグの印）。
// 遊びを直す時は読まない。場面や語彙を足す時は Starts・Shots・E2e の方を直す。
mod DevHooks {
    use fge::{App, Resources}

    pub def attach(app: App.App[Resources.With[Res.Res, World.World], {}]): App.App[Resources.With[Res.Res, World.World], {}] =
        app
            // 好きな場面から起動する・テストと flow が場面を名前で組む（START=… で起動）。
            |> App.withStarts(Starts.all() |> List.map(Resources.liftStart))
            // 描き出しの場面を実機でも開く（START=shot:main。描き出しと同じ World から始まる）。
            |> App.withShots(Resources.shotsOf(Shots.names(), Shots.worldOf))
            // e2e/<名前>.flow の語彙（役・問い）と、記録の再生が比べる指紋。
            |> App.withFlow(E2e.table())
            |> App.withFingerprint(Resources.read(E2e.fingerprint))
            // 1 行の要点（flow の失敗・リモートの /step が最後の World として見せる）。
            |> App.withStatusLine(Resources.read(E2e.fingerprint))

    /// 窓で動かす時だけの開発の道具（注釈・デバッグの印）。Main だけが繋ぐ。
    // WhyNot: POST /render（App.onRenderRequest）はここへ寄せない — 開発の道具の口は Main・E2e でだけ繋ぐ決まり（lint-forbid の dev-request-outside-main）。
    pub def attachWindow(app: App.App[Resources.With[Res.Res, World.World], {}]): App.App[Resources.With[Res.Res, World.World], {}] \ IO =
        app
            |> App.withAnnotationContext(Resources.read((res, w) ->
                { facts = ("状態", E2e.fingerprint(res, w)) :: Nil,
                  layers = ZOrder.layers(), hudLayers = (Nil: List[ZOrder.Layer]) }))
            |> App.withDebug(App.debugFromEnv())
}
