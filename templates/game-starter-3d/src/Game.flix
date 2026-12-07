mod Game {
    use fge::{App, PostStack, Resources}

    pub def app(loaded: Res.Res): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(loaded, World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withHudView(Resources.view(View.hud))
            // WhyNot: App.withPostStack で毎コマ Stack を組まない — 毎コマ新しい Stack だと手順（Pass の並びと Spec）を毎コマ組み直す。
            //   Stack は Res が Doc を読んだ時に 1 回組み、毎コマ動かす数は無いので noParams を渡す。
            |> App.withPostStackParams(Resources.read((res, _) -> res#post), Resources.read((_, _) -> PostStack.noParams()))
            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
            |> App.withAudio(ws -> Sound.cueNames({ before = ws#before#world, after = ws#after#world }))
            |> App.withSustained(Resources.read((_, w) -> Sound.sustainOf(w)))
            |> App.withMouseCapture(Resources.read((_, w) -> World.wantsMouseCapture(w)))
            |> DevHooks.attach
}
