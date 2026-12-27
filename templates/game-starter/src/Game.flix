mod Game {
    use fge::{App, Resources}

    pub def app(loaded: Res.Res): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(loaded, World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withUi({ view = Resources.read((res, w) -> MenuView.view(res, View.inputOf(w))),
                            update = (press, h) -> Resources.mapWorld((_, w) -> World.press(press, w), h) })
            |> App.withUiTheme(Resources.read((res, _) -> res#menuTheme))
            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
            |> App.withAudio(ws -> Sound.cueNames({ before = ws#before#world, after = ws#after#world }))
            |> App.withSustained(Resources.read((_, w) -> Sound.sustainOf(w)))
            |> DevHooks.attach
            // WhyNot: Main で足さない — 描き出しの GPU の道（ShotOut.oneMain の GpuShot.renderShots）も Game.app で塗るので、
            // Main だけに繋ぐと描き出しで絵が黙って欠ける。テスト・flow では使われないだけで害は無い。
            |> App.withSpriteAtlases(Resources.read((res, _) -> Res.atlases(res)))
            |> App.withStaticLayer(Resources.read((res, _) -> View.staticKey(res#theme)),
                                   Resources.read((res, _) -> View.frameBorder(res#theme)))
}
