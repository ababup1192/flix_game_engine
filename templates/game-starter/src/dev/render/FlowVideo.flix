// WhyNot: FLOW_VIEW を見ない。このゲームの画面は横の 1 つだけで、phone を渡されても同じ絵を撮る。
mod FlowVideo {
    use fge::{Resources, VideoOut}

    pub def play(): Unit \ IO =
        run { VideoOut.tapeMain(spec()) } with Fs.FileRead.runWithIO

    def spec(): VideoOut.TapeSpec[Resources.With[Res.Res, World.World]] \ Fs.FileRead =
        { loadApp = () -> Game.app(Controls.loadDocs()), scale = 2, title = GameDoc.rec(Controls.loadDocs()#game)#title,
          cfg = c -> { shapeAntialias = false | c }, scene = None }
}
