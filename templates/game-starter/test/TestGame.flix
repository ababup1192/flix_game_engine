// Game.app の配線（実機・描き出しの GPU の道・flow が同じ App を使う）。
mod TestGame {
    use fge::{App, Resources}

    /// 描き出しの GPU の道が塗る Game.app の 1 コマに、Res のドット絵のアトラスが載る。
    @Test
    def testGameAppUploadsTheSpriteAtlas(): Unit \ Assert + Fs.FileRead =
        let docs = Controls.loadDocs();
        let design = { x = World.width(), y = World.height() };
        let frame = App.buildFrame(Game.app(docs), design, App.pickCtx(design), Resources.of(Res.build(docs), World.initial()), (_, _) -> Nil);
        Assert.assertEq(expected = Some(Res.atlasName()), List.head(frame#generated) |> Option.map(t -> t#name))

}
