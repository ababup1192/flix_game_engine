// SceneRender — ゲーム画面を画面なしで PNG に描き出す（見る 1 枚・比べる全場面）。
// 実行: make render SHOT=main → debug/main.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/main.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
mod SceneRender {
    use fge::{App, Color, FontAtlas, GameEngine, GpuShot, HeadlessFont, HeadlessRender, Render, Resources, Vec2}

    import java.io.File

    pub def design(): Vec2.Vec2 = { x = World.width(), y = World.height() }

    pub def ttf(): String = "assets/PixelMplus10-Regular.ttf"

    /// 描き出しの倍率（窓の大きさ = design × 倍率）。
    def scale(): Int32 = 2

    pub def cfgOf(outDir: String, atlas: FontAtlas, bg: Color): HeadlessRender.RenderConfig =
        // 面の縁はならさない — 8×8 のドット絵を整数倍で置く画面なので、ならすと
        // sprite.json の legend に無い中間色が縁に湧く。字は読めないと困るので既定のまま残す。
        { design = design(), scale = scale(), background = bg,
          fontTtf = ttf(), fontAtlas = atlas,
          outDir = outDir, frameW = World.designWidth() * scale(), frameH = World.designHeight() * scale(),
          shapeAntialias = false | HeadlessRender.defaults() }

    /// 描く元（実機の起動と同じ Controls.loadDocs から組む）。
    def loadRes(): Res.Res \ IO = Res.build(loadDocs())

    def loadDocs(): Res.Docs \ IO = run { Controls.loadDocs() } with Fs.FileRead.runWithIO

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
        let generated = App.generatedOfAtlases(Res.atlases(res));
        let cfg = { generated = generated | cfgOf(outDir, atlas, ThemeDoc.rec(res#theme)#bg) };
        let texInfo = HeadlessRender.generatedTextureInfo(generated);
        let ctx = App.viewCtxOf(atlas, design());
        Shots.names() |> List.filter(keep) |> List.filterMap(name ->
            Shots.worldOf(name, res) |> Option.map(w -> {
                let path = shoot(cfg, texInfo, ctx, res, w, name);
                App.Headless.writeShotRecord(outDir, name, Some(E2e.fingerprint(res, w)));
                path
            }))

    /// 1 場面を PNG に生成し、生成したファイルパスを返す。
    /// softSceneOf が宣言シェーダーの面を別に取り出して画素ごとに評価させ、群れ（MultiMesh2d）は 1 個と数える。
    /// アトラスから貼るクアッドがあるので texInfo を渡す。
    def shoot(cfg: HeadlessRender.RenderConfig, texInfo: String -> Option[GameEngine.TextureInfo],
              ctx: App.ViewCtx, res: Res.Res, w: World.World, name: String): String \ IO =
        // 実機は静的な層（View.frameBorder）を別に敷くので、描き出しでは同じ物を足して並べる。
        let items = List.append(View.frame(ctx, res, w), View.frameBorder(res#theme));
        HeadlessRender.renderPngSoft(cfg, Render.softSceneOf(texInfo, items), name);
        let path = "${cfg#outDir}/${name}.png";
        println("rendered: ${path}");
        path
}
