// FlowVideo — e2e/<名前>.flow を流して、全コマ・音・tape.json を FLOW_OUT へ書く（make tape FLOW=e2e/tape.flow。mp4 に束ねるのは mk/tape.mk の ffmpeg）。
// FLOW_VIEW は見ない: このゲームの画面は横の 1 つだけで、phone を渡されても同じ絵を撮る。
mod FlowVideo {
    use fge::{Resources, VideoOut}

    pub def play(): Unit \ IO =
        run { VideoOut.tapeMain(spec()) } with Fs.FileRead.runWithIO

    def spec(): VideoOut.TapeSpec[Resources.With[Res.Res, World.World]] \ Fs.FileRead =
        { loadApp = () -> Game.app(Controls.loadDocs()), scale = 2, title = GameDoc.rec(Controls.loadDocs()#game)#title,
          cfg = c -> { shapeAntialias = false | c }, scene = None }
}
