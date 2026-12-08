mod Game {
    use fge::{App, Resources}

    pub def app(loaded: Res.Res): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(loaded, World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
            |> DevHooks.attach
}
