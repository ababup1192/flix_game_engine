// FlowVideo — e2e/<名前>.flow を流して、全コマ・音・tape.json を FLOW_OUT へ書く（make tape FLOW=e2e/tape.flow。mp4 に束ねるのは mk/tape.mk の ffmpeg）。
// FLOW_VIEW は見ない: このゲームの画面は 1 つだけで、phone を渡されても同じ絵を撮る。
// WhyNot: 後がけ（PostStack）の Pass を通さない — VideoOut.writeTape は Pass の計画を受ける口を持たない。撮る絵は View.frame と View.hud の合流で、色の掛け目・ブルームは載らない。
mod FlowVideo {
    use fge::{App, Color, FontAtlas, HeadlessLoad, Render, Resources, Vec2, VideoOut}

    pub def play(): Unit \ IO =
        run { VideoOut.tapeMain(spec()) } with Fs.FileRead.runWithIO

    def spec(): VideoOut.TapeSpec[Resources.With[Res.Res, World.World]] \ Fs.FileRead + IO =
        { loadApp = () -> Game.app(HeadlessLoad.handle(Controls.loadDocs)), scale = 2,
          title = GameDoc.rec(HeadlessLoad.handle(Controls.loadDocs)#game)#title,
          cfg = c -> { background = Color.rgb(0.0, 0.0, 0.0) | c }, scene = Some(sceneOf) }

    /// 1 コマの絵（3D の場面の上に HUD）。
    def sceneOf(fonts: String -> FontAtlas, h: Resources.With[Res.Res, World.World]): List[Render.PlacedItem] =
        let design: Vec2.Vec2 = { x = World.width(), y = World.height() };
        let ctx = App.viewCtxOfFonts(fonts(""), fonts, design);
        List.append(Resources.view(View.frame, ctx, h), Resources.view(View.hud, ctx, h))
}
