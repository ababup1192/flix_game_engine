// FlowVideo — e2e/<名前>.flow を流して、全コマ・音・tape.json を FLOW_OUT へ書く（make tape FLOW=e2e/tape.flow。mp4 に束ねるのは mk/tape.mk の ffmpeg）。
// FLOW_VIEW は見ない: このゲームの画面は 1 つだけで、phone を渡されても同じ絵を撮る。
// WhyNot: 後がけ（PostStack）の Pass を通さない — VideoOut.writeTape は Pass の計画を受ける口を持たない。撮る絵は View.frame と View.hud の合流で、色の掛け目・ブルームは載らない。
mod FlowVideo {
    use fge::{App, Color, FontAtlas, HeadlessFont, HeadlessLoad, HeadlessRender, Render, Resources, Tape, VideoOut}

    pub def play(): Unit \ IO = App.Headless.exitWith(playJob(App.Headless.requestFromProcess()))

    /// 常駐（App.Headless.serveJobs）が /run で流す入口の束。
    pub def jobs(): List[App.Headless.Job] = App.Headless.videoJob("FlowVideo", "play", req -> playJob(req)) :: Nil

    /// 終了コード: 0 = 撮れた・1 = flow が途中で止まった（そこまでは書く）・2 = flow を読めない・tape.json を作れない。
    def playJob(req: App.Headless.Request): Int32 \ IO =
        let env = App.Headless.envOf(req);
        // WhyNot: 設定を字の用意より後に作らない — GPU で塗る回は AWT より先に GL へ繋ぐ必要がある（VideoOut.settingsOf）。
        let settings = VideoOut.settingsOf(env);
        let docs = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        let atlas = HeadlessFont.buildUiAtlas(SceneRender.ttf(), SceneRender.ttf());
        let out = Map.getWithDefault("FLOW_OUT", "debug/video/tape", env);
        let cfg = { design = SceneRender.design(), scale = SceneRender.scale(), background = Color.rgb(0.0, 0.0, 0.0), fontTtf = SceneRender.ttf(), fontAtlas = atlas,
                    outDir = out, frameW = World.designWidth() * SceneRender.scale(), frameH = World.designHeight() * SceneRender.scale() | HeadlessRender.defaults() };
        let video = { outDir = out, fps = 30, soft = cfg, softFonts = _ -> atlas, extraFonts = Map.empty(), images = Nil,
                      scene = fonts -> h -> sceneOf(fonts, h), wanted = _ -> true, bakeSurfaces = false, encoders = Nil };
        let probes = E2e.table()#probes;
        let table = { title = GameDoc.rec(docs#game)#title, probes = probes |> List.map(row -> row#name), probeRows = probes | Tape.emptyTable() };
        match VideoOut.writeTape(settings, video, Game.app(docs), table, Map.getWithDefault("FLOW", "", env)) {
            case Ok(None)      => println("rendered: ${out}"); 0
            case Ok(Some(why)) => println("FAIL ${why}"); 1
            case Err(why)      => println("FAIL ${why}"); 2
        }

    /// 1 コマの絵（3D の場面の上に HUD）。
    def sceneOf(fonts: String -> FontAtlas, h: Resources.With[Res.Res, World.World]): List[Render.PlacedItem] =
        let ctx = App.viewCtxOfFonts(fonts(""), fonts, SceneRender.design());
        List.append(Resources.view(View.frame, ctx, h), Resources.view(View.hud, ctx, h))
}
