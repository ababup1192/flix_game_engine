// SceneRender — 場面を画面なしで PNG に描き出す。
// 実行: make render SHOT=village → debug/village.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/<場面>.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
mod SceneRender {
    use fge::{App, CameraRig, Color, FontAtlas, GpuShot, HeadlessFont, HeadlessRender, PxSpriteAtlas, Render, Resources, TileScene, Vec2}

    import java.io.File

    def design(): Vec2.Vec2 = WindowView.design()

    /// 字のフォント（project.json の font と同じファイル）。
    pub def ttf(): String = "assets/PixelMplus10-Regular.ttf"

    /// 描き出しの設定。ドット絵なので面の縁も字の縁もならさない
    /// （WhyNot: 字をならすと PixelMplus の点が 3 倍の拡大でにじみ、色票の外の中間色が湧く）。
    def cfgOf(outDir: String, atlas: FontAtlas, bg: Color): HeadlessRender.RenderConfig =
        { design = design(), scale = 3, background = bg,
          fontTtf = ttf(), fontAtlas = atlas,
          outDir = outDir, frameW = 768, frameH = 720,
          shapeAntialias = false, textAntialias = false | HeadlessRender.defaults() }

    // ── 入口 ──

    pub def all(): Unit \ IO = App.Headless.exitWith(allJob(App.Headless.requestFromProcess()))

    /// SceneRender.all の中身（常駐の /run からも呼ぶ）。戻り値は終了コード。
    def allJob(_req: App.Headless.Request): Int32 \ IO =
        discard allShots();
        0

    /// 常駐（App.Headless.serveJobs）が /run で流す入口の束。
    pub def jobs(): List[App.Headless.Job] =
        App.Headless.gpuJob("SceneRender", "one", req -> oneJob(req)) ::
        App.Headless.job("SceneRender", "all", req -> allJob(req)) :: Nil

    /// 実機と同じ絵: タイル層・world（カメラを掛ける）・HUD（動画の VideoRender も同じ物で描く）。
    pub def worldItems(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        let center = CameraRig.clampCenter(bounds = View.boundsOf(res, w), seen = design(), View.cameraOf(res, w));
        let seen = { visible = CameraRig.visibleRect(center, zoom = 1.0, design = design()) | ctx };
        let tiles = View.tileLayers(res, w) |> List.flatMap(TileScene.toItems);
        App.composeScene(Some(center), 1.0, design(),
            { world = List.append(tiles, View.frame(seen, res, w)), hud = View.hud(seen, res, w) })

    /// 全部の場面を比べる描き出しの置き場（HeadlessRender.shotsDir）へ。描いた PNG のパス列を返す。
    pub def allShots(): List[String] \ IO =
        shotsInto(HeadlessRender.shotsDir(), _ -> true)

    /// SHOT で指した場面だけを debug/ へ描き出す。
    pub def one(): Unit \ IO = App.Headless.exitWith(oneJob(App.Headless.requestFromProcess()))

    /// GPU（FGE_GPU。既定は GPU を試し、使えなければ CPU）で実機と同じ App の view を塗る。
    def oneJob(req: App.Headless.Request): Int32 \ IO =
        let env = App.Headless.envOf(req);
        let mode = GpuShot.modeOf(env);
        GpuShot.connect(mode);
        let wanted = Map.getWithDefault("SHOT", "", env) |> String.splitOn(substr = " ")
            |> List.map(String.trim) |> List.filter(n -> not String.isEmpty(n));
        let known = List.toSet(Shots.names());
        let unknown = wanted |> List.filter(n -> not Set.memberOf(n, known));
        if (List.isEmpty(wanted) or not List.isEmpty(unknown)) {
            println("[render] 描けない名前です: ${List.join(" ", unknown)}");
            println("[render] SHOT=<場面> に使えるのは: ${List.join(" ", Shots.names())}");
            1
        } else {
            let picked = List.toSet(wanted);
            let res = loadRes();
            discard (new File("debug")).mkdirs();
            let shots = Shots.names() |> List.filter(n -> Set.memberOf(n, picked))
                |> List.filterMap(name -> Shots.worldOf(name, res) |> Option.map(w -> (name, w)));
            let painted = GpuShot.renderShots(mode, 3, Game.appOf(res, None),
                shots |> List.map(nw -> { let (name, w) = nw; (Resources.of(res, w), "debug/${name}.png") }));
            match painted {
                case Some(paths) =>
                    shots |> List.forEach(nw -> { let (name, w) = nw; App.Headless.writeShotRecord("debug", name, Some(E2e.fingerprint(w))) });
                    paths |> List.forEach(path -> println("rendered: ${path}"))
                case None => discard shotsWith(res, "debug", n -> Set.memberOf(n, picked))
            };
            0
        }

    def loadRes(): Res.Res \ IO = run { Res.load() } with Fs.FileRead.runWithIO

    /// keep が真を返す場面だけを outDir へ描き出し、そのパス列を返す。
    def shotsInto(outDir: String, keep: String -> Bool): List[String] \ IO = shotsWith(loadRes(), outDir, keep)

    def shotsWith(res: Res.Res, outDir: String, keep: String -> Bool): List[String] \ IO =
        discard (new File(outDir)).mkdirs();
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let ctx = App.viewCtxOf(atlas, design());
        let generated = App.generatedOfAtlases(Res.atlases(res));
        let cfg = { generated = generated
                    | cfgOf(outDir, atlas, Palette.resolve(res#palette, "ink")) };
        let texInfo = HeadlessRender.generatedTextureInfo(generated);
        Shots.names() |> List.filter(keep) |> List.filterMap(name ->
            Shots.worldOf(name, res) |> Option.map(w -> {
                let (drawables, polygons) = Render.drawWith(texInfo, worldItems(ctx, res, w));
                HeadlessRender.renderPng(cfg, drawables, polygons, name);
                App.Headless.writeShotRecord(outDir, name, Some(E2e.fingerprint(w)));
                let path = "${outDir}/${name}.png";
                println("rendered: ${path}");
                path
            }))
}
