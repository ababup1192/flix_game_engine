// SceneRender — ゲーム画面を画面なしで PNG に描き出す（見る 1 枚・比べる全場面）。
// 実行: make render SHOT=main → debug/main.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/main.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
// 描くのは実機と同じ View.frame（3D の場面）に後がけ（res#post）を掛け、View.hud（字・確認の窓）を重ねた物。
mod SceneRender {
    use fge::{App, Color, GpuShot, HeadlessFont, HeadlessLoad, HeadlessRender, PostStack, Render, Resources, Vec2}

    import java.io.File

    pub def design(): Vec2.Vec2 = { x = World.width(), y = World.height() }

    pub def ttf(): String = "assets/PixelMplus10-Regular.ttf"

    /// 描き出しの倍率（窓の大きさ = design × 倍率）。
    pub def scale(): Int32 = 2

    /// 描く元（実機の起動と同じ Controls.loadDocs から組む）。
    def loadRes(): Res.Res \ IO = Res.build(loadDocs())

    def loadDocs(): Res.Docs \ IO = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO

    // ── 決定的な場面（スナップショット） ──

    pub def all(): Unit \ IO = App.Headless.exitWith(allJob(App.Headless.requestFromProcess()))

    /// SceneRender.all の中身（常駐の /run からも呼ぶ）。戻り値は終了コード。
    def allJob(_req: App.Headless.Request): Int32 \ IO =
        discard allShots();
        0

    /// 常駐（App.Headless.serveJobs）が /run で流す入口の束。
    pub def jobs(): List[App.Headless.Job] =
        App.Headless.gpuJob("SceneRender", "one", req -> oneJob(req)) ::
        App.Headless.job("SceneRender", "all", req -> allJob(req)) :: Nil

    /// SceneRender.all の中身。生成した PNG のパス列を返す — 走行中のゲームへの POST /render
    /// （Main の App.onRenderRequest）もこれを呼ぶ。プレイ状態には触れず Docs から組み立てる。
    pub def allShots(): List[String] \ IO =
        shotsInto(HeadlessRender.shotsDir(), _ -> true)

    /// SHOT で指した場面だけを debug/ へ生成する（スナップショットを汚さない）。
    /// 実行: make render SHOT=main
    pub def one(): Unit \ IO = App.Headless.exitWith(oneJob(App.Headless.requestFromProcess()))

    /// SceneRender.one の中身（常駐の /run からも呼ぶ）。env は要求の表（App.Headless.envOf）だけを読む。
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
            let docs = loadDocs();
            let res = Res.build(docs);
            discard (new File("debug")).mkdirs();
            let shots = Shots.names() |> List.filter(n -> Set.memberOf(n, picked))
                |> List.filterMap(name -> Shots.worldOf(name, res) |> Option.map(w -> (name, w)));
            let painted = GpuShot.renderShots(mode, scale(), Game.app(docs),
                shots |> List.map(nw -> { let (name, w) = nw; (Resources.of(res, w), "debug/${name}.png") }));
            match painted {
                case Some(paths) =>
                    shots |> List.forEach(nw -> { let (name, w) = nw; App.Headless.writeShotRecord("debug", name, Some(E2e.fingerprint(res, w))) });
                    paths |> List.forEach(path -> println("rendered: ${path}"))
                case None => discard shotsWith(res, "debug", n -> Set.memberOf(n, picked))
            };
            0
        }

    /// keep が真を返す場面だけを outDir へ生成し、そのファイルパス列を返す。
    def shotsInto(outDir: String, keep: String -> Bool): List[String] \ IO = shotsWith(loadRes(), outDir, keep)

    def shotsWith(res: Res.Res, outDir: String, keep: String -> Bool): List[String] \ IO =
        discard (new File(outDir)).mkdirs();
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let cfg = { design = design(), scale = scale(), background = Color.rgb(0.0, 0.0, 0.0), fontTtf = ttf(), fontAtlas = atlas,
                    outDir = outDir, frameW = World.designWidth() * scale(), frameH = World.designHeight() * scale() | HeadlessRender.defaults() };
        let ctx = App.viewCtxOf(atlas, design());
        Shots.names() |> List.filter(keep) |> List.filterMap(name ->
            Shots.worldOf(name, res) |> Option.map(w -> {
                HeadlessRender.renderPngFull(cfg, sceneOf(ctx, res, w), name);
                App.Headless.writeShotRecord(outDir, name, Some(E2e.fingerprint(res, w)));
                let path = "${outDir}/${name}.png";
                println("rendered: ${path}");
                path
            }))

    /// 1 枚の中身: View.frame に後がけ（res#post）を掛け、View.hud を重ねる（実機の App.withPostStackParams と HUD と同じ）。
    /// HUD は App.composeScene で z を持ち上げる — 実機と同じ。持ち上げないと z=0 の帯が同順位の 3D の面に隠れる。
    /// HUD は App.composeScene で z を持ち上げる（実機と同じ）。持ち上げないと z=0 の帯が同順位の 3D の面に隠れる。
    /// WhyNot: 毎回 Stack を組まない — 実機と同じ res#post から組めば、後がけを替えた時に描き出しの PNG と実機の絵が食い違わない。
    def sceneOf(ctx: App.ViewCtx, res: Res.Res, w: World.World): HeadlessRender.Scene =
        let built = PostStack.buildReusing(None, ctx#display#sizeClass, { size = design(), clear = Color.rgb(0.0, 0.0, 0.0), world = View.frame(ctx, res, w) },
                                           res#post, PostStack.noParams());
        let specs = Render.passSpecsOf(_ -> None, built#plan)#specs
            |> List.map(s -> { name = s#name, clear = s#clear, drawables = s#drawables, polygons = s#polygons, surfaces = s#surfaces, scenes = s#scenes, target = s#target });
        let soft = Render.softSceneOf(_ -> None, App.composeScene(None, 1.0, design(), { world = built#present :: Nil, hud = View.hud(ctx, res, w) }));
        { passes = specs, drawables = soft#drawables, polygons = soft#polygons, surfaces = soft#surfaces,
          scenes = soft#scenes, multiMeshCounts = soft#multiMeshCounts, fonts = Map.empty(), fontAntialias = Map.empty() }
}
