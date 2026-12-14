mod Game {
    use fge::{App, Resources}

    pub def app(loaded: Res.Res): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(loaded, World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withHudView(Resources.view(View.hud))
            |> App.withPostStack(Resources.read((res, _) -> res#post))
            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
            |> App.withAudio(ws -> Sound.cueNames({ before = ws#before#world, after = ws#after#world }))
            |> App.withSustained(Resources.read((_, w) -> Sound.sustainOf(w)))
            |> App.withMouseCapture(Resources.read((_, w) -> World.wantsMouseCapture(w)))
            |> DevHooks.attach
}
