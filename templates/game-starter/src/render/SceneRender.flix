// SceneRender — ゲーム画面を画面なしで PNG に描き出す（見る 1 枚・比べる全場面・アトリエ候補のプレビュー）。
// 実行: make render SHOT=main → debug/main.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/main.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
//       make atelier-preview → debug/atelier/*.png（スナップショットの外）
mod SceneRender {
    use fge::Sort
    use fge::{
        App, Color, FontAtlas, GameEngine, GpuShot, HeadlessFont, HeadlessRender, PxSprite, PxSpriteAtlas,
        PxSpriteDoc, Render, Resources, Vec2
    }

    import java.io.File

    def design(): Vec2.Vec2 = { x = World.width(), y = World.height() }

    def ttf(): String = "assets/Xolonium-Regular.ttf"

    def cfgOf(outDir: String, atlas: FontAtlas, bg: Color): HeadlessRender.RenderConfig =
        // 面の縁はならさない — 8×8 のドット絵を整数倍で置く画面なので、ならすと
        // sprite.json の legend に無い中間色が縁に湧く。字は読めないと困るので既定のまま残す。
        { design = design(), scale = 2, background = bg,
          fontTtf = ttf(), fontAtlas = atlas,
          outDir = outDir, frameW = __WW__, frameH = __WH__,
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
            let painted = GpuShot.renderShots(mode, 2, Game.app(docs),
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
    /// 宣言シェーダーの面は draw に渡さず（渡すと代表色のベタ塗りになる）、
    /// surfaces として別に取り出して画素ごとに評価させる。
    /// アトラスから貼るクアッドがあるので、素の Render.draw ではなく texInfo つきの
    /// drawWith を通す。
    def shoot(cfg: HeadlessRender.RenderConfig, texInfo: String -> Option[GameEngine.TextureInfo],
              ctx: App.ViewCtx, res: Res.Res, w: World.World, name: String): String \ IO =
        // 実機は静的な層（View.frameBorder）を別に敷くので、描き出しでは同じ物を足して並べる。
        let items = List.append(View.frame(ctx, res, w), View.frameBorder(res#theme));
        let surfaces = Render.shaderSurfaces(items);
        let (drawables, polygons) = Render.drawWith(texInfo, Render.withoutShaders(items));
        HeadlessRender.renderPngWith(cfg, drawables, polygons, surfaces, name);
        let path = "${cfg#outDir}/${name}.png";
        println("rendered: ${path}");
        path

    // ── アトリエ（候補スプライト・候補テーマのプレビュー。スナップショットの外） ──

    /// atelier/*.sprite.json（候補）と assets/*.sprite.json（現行 → <名前>.current）を
    /// 実機と同じ描画経路（PxSprite.draw + ThemeDoc.resolver）でコンタクトシートに生成する。
    /// atelier/*.theme.json（候補）は代表場面（初期の盤）で生成する。
    /// 前回生成した残り（古い候補の PNG）は先に消す。読めない・種類の違う JSON は黙って飛ばす（fail-open）。
    pub def atelier(): Unit \ IO =
        discard (new File("debug/atelier")).mkdirs();
        // 前回生成した残りを消す（候補を消したのに絵が残ると紛らわしい）。
        jsonsIn("debug/atelier", ".png") |> List.forEach(f ->
            discard (new File("debug/atelier/${f}")).delete());
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let theme = run { ThemeDoc.load(ThemeDoc.path()) } with Fs.FileRead.runWithIO;
        let cfg = cfgOf("debug/atelier", atlas, ThemeDoc.rec(theme)#bg);
        let ctx = App.viewCtxOf(atlas, design());
        // スプライト: 候補 + 現行。
        let jobs = List.append(
            jsonsIn("atelier", ".sprite.json") |> List.map(f -> ("atelier/${f}", stripJson(f))),
            jsonsIn("assets", ".sprite.json") |> List.map(f -> ("assets/${f}", "${stripJson(f)}.current")));
        jobs |> List.forEach(job -> {
            let (path, out) = job;
            let doc = run { PxSpriteDoc.load(path) } with Fs.FileRead.runWithIO;
            if (Map.isEmpty(doc#sprites)) ()
            else spriteSheet(cfg, doc, theme, out)
        });
        // テーマ: 候補を初期の盤で生成する（現行は SceneRender.all の main が兼ねる）。
        jsonsIn("atelier", ".theme.json") |> List.forEach(f -> {
            let text = run { Fs.ReadFile.read("atelier/${f}") } with Fs.ReadFile.runWithFileRead
                with Fs.FileRead.runWithIO;
            match (text |> Result.toOption |> Option.flatMap(ThemeDoc.fromJson)) {
                case None => ()
                case Some(cand) => {
                    let sprites = run { PxSpriteDoc.load(World.spritePath()) }
                        with Fs.FileRead.runWithIO;
                    // 候補テーマは配色ごと変わる = アトラスの画素も変わるので、候補ごとに作り直す。
                    let candRes = Res.withTheme(cand, sprites, loadRes());
                    let candGenerated = App.generatedOfAtlases(Res.atlases(candRes));
                    discard shoot({ generated = candGenerated, background = ThemeDoc.rec(cand)#bg | cfg },
                                  HeadlessRender.generatedTextureInfo(candGenerated), ctx, candRes, Shots.initialWorld(), stripJson(f))
                }
            }
        })

    /// 1 Doc の全スプライト×全コマを 1 枚に並べる。
    def spriteSheet(cfg: HeadlessRender.RenderConfig, doc: PxSpriteDoc.Doc, theme: ThemeDoc.Doc,
                    out: String): Unit \ IO =
        let s = 4;
        let cellW = 74.0;
        let cellH = 56.0;
        let items = Map.toList(doc#sprites) |> List.zipWithIndex |> List.flatMap(entry -> {
            let (rowIdx, sp) = entry;
            let (name, sprite) = sp;
            let y0 = 10.0 + Int32.toFloat64(rowIdx) * cellH;
            Map.toList(sprite#frames) |> List.zipWithIndex |> List.flatMap(frEntry -> {
                let (frameIdx, fr) = frEntry;
                let (frame, _) = fr;
                let x0 = 10.0 + Int32.toFloat64(frameIdx) * cellW;
                PxSprite.draw(doc, name, frame, { x = x0, y = y0 },
                    false, s, key -> ThemeDoc.resolver(theme, key), 10)
            })
        });
        let (drawables, polygons) = Render.draw(items);
        HeadlessRender.renderPng(cfg, drawables, polygons, out);
        println("rendered: ${cfg#outDir}/${out}.png")

    // ── 小物 ──

    def jsonsIn(dir: String, suffix: String): List[String] \ IO =
        let entries = (new File(dir)).list();
        if (Object.isNull(entries)) Nil
        else Array.toList(entries)
            |> List.filter(f -> String.endsWith(suffix = suffix, f))
            |> Sort.sortStable

    def stripJson(f: String): String =
        if (String.endsWith(suffix = ".json", f))
            String.dropRight(String.length(".json"), f)
        else f
}
