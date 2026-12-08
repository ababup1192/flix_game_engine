// WhyNot: FLOW_VIEW を見ない。このゲームの画面は 1 つだけで、phone を渡されても同じ絵を撮る。
mod FlowVideo {
    use fge::{Color, HeadlessLoad, Resources, VideoOut}

    pub def play(): Unit \ IO =
        run { VideoOut.tapeMain(spec()) } with Fs.FileRead.runWithIO

    def spec(): VideoOut.TapeSpec[Resources.With[Res.Res, World.World]] \ Fs.FileRead + IO =
        { loadApp = () -> Game.app(HeadlessLoad.handle(Controls.loadDocs)), scale = 2,
          title = GameDoc.rec(HeadlessLoad.handle(Controls.loadDocs)#game)#title,
          cfg = c -> { background = Color.rgb(0.0, 0.0, 0.0) | c }, scene = None }
}
