// FlowVideo — e2e/<名前>.flow を流して、全コマ・音・tape.json を FLOW_OUT へ書く（make tape FLOW=e2e/tape.flow。mp4 に束ねるのは mk/tape.mk の ffmpeg）。
// FLOW_VIEW は見ない: このゲームの画面は横の 1 つだけで、phone を渡されても同じ絵を撮る。
mod FlowVideo {
    use fge::{App, FontAtlas, HeadlessFont, Render, Resources, Tape, VideoOut}

    pub def play(): Unit \ IO = App.Headless.exitWith(playJob(App.Headless.requestFromProcess()))

    /// 常駐（App.Headless.serveJobs）が /run で流す入口の束。
    pub def jobs(): List[App.Headless.Job] = App.Headless.videoJob("FlowVideo", "play", req -> playJob(req)) :: Nil

    /// 終了コード: 0 = 撮れた・1 = flow が途中で止まった（そこまでは書く）・2 = flow を読めない・tape.json を作れない。
    def playJob(req: App.Headless.Request): Int32 \ IO =
        let env = App.Headless.envOf(req);
        // WhyNot: 設定を字の用意より後に作らない — GPU で塗る回は AWT より先に GL へ繋ぐ必要がある（VideoOut.settingsOf）。
        let settings = VideoOut.settingsOf(env);
        let docs = run { Controls.loadDocs() } with Fs.FileRead.runWithIO;
        let atlas = HeadlessFont.buildUiAtlas(SceneRender.ttf(), SceneRender.ttf());
        let res = Res.build(docs);
        let generated = App.generatedOfAtlases(Res.atlases(res));
        let out = Map.getWithDefault("FLOW_OUT", "debug/video/tape", env);
        let cfg = { generated = generated | SceneRender.cfgOf(out, atlas, ThemeDoc.rec(res#theme)#bg) };
        let video = { outDir = out, fps = 30, soft = cfg, softFonts = _ -> atlas, extraFonts = Map.empty(), images = Nil,
                      scene = fonts -> h -> sceneOf(fonts, h), wanted = _ -> true, bakeSurfaces = false, encoders = Nil };
        let probes = E2e.table()#probes;
        let table = { title = GameDoc.rec(docs#game)#title, probes = probes |> List.map(row -> row#name), probeRows = probes | Tape.emptyTable() };
        match VideoOut.writeTape(settings, video, Game.app(docs), table, Map.getWithDefault("FLOW", "", env)) {
            case Ok(None)      => println("rendered: ${out}"); 0
            case Ok(Some(why)) => println("FAIL ${why}"); 1
            case Err(why)      => println("FAIL ${why}"); 2
        }

    /// 1 コマの絵（SceneRender.shoot と同じ合流: 実機が別に敷く静的な層 View.frameBorder も足す）。
    def sceneOf(fonts: String -> FontAtlas, h: Resources.With[Res.Res, World.World]): List[Render.PlacedItem] =
        let ctx = App.viewCtxOfFonts(fonts(""), fonts, SceneRender.design());
        List.append(Resources.view(View.frame, ctx, h), View.frameBorder(h#resources#theme))
}
