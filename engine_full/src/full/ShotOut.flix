// ShotOut — ゲームの場面を画面なしで PNG に書く 1 つの口（make render SHOT= の見る 1 枚・make render-all の比べる全場面）。
// 場面の名前・World・指紋・view・後がけは App が持つ物（withShots・withFingerprint・view・withPostStackParams）を読む。
// ゲームが渡すのは App の組み方（loadApp）・倍率・RenderConfig の上書きだけ。
//
//   見る 1 枚（oneMain） : GPU（FGE_GPU。既定は GPU を試し、使えなければ CPU）で実機と同じ道で塗る。debug/<場面>.png
//   全場面（allMain・writeAll） : GPU 優先（FGE_GPU=off か GPU 不可のとき CPU）で build/shots/<場面>.png へ書く。
//
// ゲームに置く形（src/dev/render/SceneRender.flix）:
//   pub def one(): Unit \ IO = ShotOut.oneMain(spec())
//   pub def all(): Unit \ IO = ShotOut.allMain(spec())
pub mod ShotOut {
    import java.io.File

    /// loadApp = App の組み立て（Doc を読むので FileRead）・scale = 描き出しの倍率（窓の大きさ = design × 倍率）・
    /// cfg = CPU の描き出しの RenderConfig への上書き（ドット絵の画面の `shapeAntialias = false` など）。
    pub type alias Spec[w: Type] = {
        loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO,
        scale = Int32,
        cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig
    }

    /// App と、project.json から読む物（design の大きさ・既定の字・地の色・テクスチャ一覧）。
    type alias Loaded[w: Type] = { app = App.App[w, {}], designW = Int32, designH = Int32, ttf = String, clear = Color, textures = Map[String, String],
                                   fonts = List[GameEngine.FontEntry] }

    /// 場面を全部 build/shots/ へ書き（既定は GPU 優先、使えなければ / FGE_GPU=off なら CPU）、書いた PNG のパス列を返す。走行中のゲームへの POST /render（App.onRenderRequest）もこれを呼ぶ。
    pub def writeAll(defaults: Spec[w]): List[String] \ IO =
        let env = App.Headless.envOf(App.Headless.requestFromProcess());
        let mode = GpuShot.modeOf(env);
        GpuShot.connect(mode);
        let outDir = HeadlessRender.shotsDir();
        match load(defaults) {
            case Err(why) =>
                println("[render] ${why}");
                Nil
            case Ok(loaded) =>
                let spec = { scale = CaptureSize.scale(Flow.Cli.getEnvOr(env, "FGE_CAPTURE_SCALE", ""), loaded#designW, loaded#designH, defaults#scale) | defaults };
                render(mode, spec, loaded, outDir, App.shotNames(loaded#app))
        }

    /// SHOT で指した場面だけを debug/ へ書く入口（スナップショットを汚さない）。終了コードで終わる。
    pub def oneMain(spec: Spec[w]): Unit \ IO =
        App.Headless.exitWith(oneCode(spec, App.Headless.envOf(App.Headless.requestFromProcess())))

    /// 場面を全部 build/shots/ へ書く入口。
    pub def allMain(spec: Spec[w]): Unit \ IO =
        discard writeAll(spec);
        App.Headless.exitWith(0)

    def oneCode(defaults: Spec[w], env: Map[String, String]): Int32 \ IO =
        let mode = GpuShot.modeOf(env);
        GpuShot.connect(mode);
        match load(defaults) {
            case Err(why) =>
                println("[render] ${why}");
                1
            case Ok(loaded) =>
                let spec = { scale = CaptureSize.scale(Flow.Cli.getEnvOr(env, "FGE_CAPTURE_SCALE", ""), loaded#designW, loaded#designH, defaults#scale) | defaults };
                let names = App.shotNames(loaded#app);
                let wanted = Map.getWithDefault("SHOT", "", env) |> String.splitOn(substr = " ")
                    |> List.map(String.trim) |> List.filter(n -> not String.isEmpty(n));
                let known = List.toSet(names);
                let unknown = wanted |> List.filter(n -> not Set.memberOf(n, known));
                if (List.isEmpty(wanted) or not List.isEmpty(unknown)) {
                    println("[render] 描けない名前です: ${List.join(" ", unknown)}");
                    println("[render] SHOT=<場面> に使えるのは: ${List.join(" ", names)}");
                    1
                } else {
                    let picked = List.toSet(wanted);
                    discard render(mode, spec, loaded, "debug", names |> List.filter(n -> Set.memberOf(n, picked)));
                    0
                }
        }

    /// names の場面を outDir へ書き、書いた PNG のパスを返す。GPU で塗れなければ CPU で描き直す。
    /// 場面を組む途中の例外は、描き直さずに場面の名前を付けて投げる。
    def render(mode: GpuShot.Mode, spec: Spec[w], loaded: Loaded[w], outDir: String, names: List[String]): List[String] \ IO =
        discard (new File(outDir)).mkdirs();
        let groups = ShotOut.Internal.groupsOf(names);
        let painted = GpuShot.renderShotGroups(mode, spec#scale, loaded#app,
            groups |> List.map(group -> () -> worldsOf(loaded, group)
                |> Result.map(List.map(shot -> { world = shot#world, path = "${outDir}/${shot#name}.png", record = { name = shot#name, fingerprint = shot#fingerprint } }))));
        match painted {
            case Some(Ok(done))     =>
                done |> List.forEach(match (path, record) -> {
                    App.Headless.writeShotRecord(outDir, record#name, record#fingerprint);
                    println("rendered: ${path}")
                });
                List.map(fst, done)
            case Some(Err(failure)) => ShotOut.Internal.raise(failure)
            case None               =>
                let atlas = HeadlessFont.buildUiAtlas(loaded#ttf, loaded#ttf);
                groups |> List.flatMap(group -> softShots(spec, loaded, atlas, outDir, group))
        }

    /// 1 組の場面を CPU で塗って書く。
    def softShots(spec: Spec[w], loaded: Loaded[w], atlas: FontAtlas, outDir: String, group: List[String]): List[String] \ IO =
        match worldsOf(loaded, group) {
            case Err(failure) => ShotOut.Internal.raise(failure)
            case Ok(shots)    => shots |> List.map(shot -> {
                let path = shoot(spec, loaded, atlas, outDir, shot#name, shot#world);
                App.Headless.writeShotRecord(outDir, shot#name, shot#fingerprint);
                path
            })
        }

    /// 1 場面を PNG に書き、書いたパスを返す。実機の毎コマと同じ App.buildFrame（view・視差・HUD・後がけ）に、
    /// 実機が別に敷く静的な層を足して塗る。
    def shoot(spec: Spec[w], loaded: Loaded[w], atlas: FontAtlas, outDir: String, name: String, world: w): String \ IO =
        let design = designOf(loaded);
        let extra = uiFontsOf(loaded#app, loaded#fonts, world);
        let fontOf = (fontName: String) -> Map.get("font_${fontName}", extra) |> Option.map(e -> e#atlas) |> Option.getWithDefault(atlas);
        let frame = App.buildFrame(loaded#app, design, App.viewCtxOfFonts(atlas, fontOf, design), world, viewOf(loaded#app));
        let items = List.append(frame#items, App.Internal.Paint.staticPausedItems(loaded#app, design, world));
        let base = { design = design, scale = spec#scale, background = loaded#clear, texturePath = loaded#textures,
                     fontTtf = loaded#ttf, fontAtlas = atlas,
                     outDir = outDir, frameW = loaded#designW * spec#scale, frameH = loaded#designH * spec#scale | HeadlessRender.defaults() };
        let cfg = { generated = frame#generated | spec#cfg(base) };
        let texInfo = HeadlessRender.generatedTextureInfo(frame#generated);
        let passes = Render.passSpecsOf(texInfo, frame#plan)#specs
            |> List.map(s -> { name = s#name, clear = s#clear, drawables = s#drawables, polygons = s#polygons, surfaces = s#surfaces, scenes = s#scenes, target = s#target });
        let soft = Render.softSceneOf(texInfo, items);
        HeadlessRender.renderPngFull(cfg, { passes = passes, drawables = soft#drawables, polygons = soft#polygons, surfaces = soft#surfaces,
                                            scenes = soft#scenes, multiMeshCounts = soft#multiMeshCounts, fonts = extra, fontAntialias = fontAntialiasOf(loaded#fonts) }, name);
        let path = "${outDir}/${name}.png";
        println("rendered: ${path}");
        path

    /// withUi の画面がある App の、実機と同じ名前で描く書体（textureName → 本）。画面の無い App は空（今までの絵を変えない）。
    pub def uiFontsOf(app: App.App[w, {}], manifest: List[GameEngine.FontEntry],
                      world: w): Map[String, SoftRaster.FontEntry] \ IO =
        App.Internal.Paint.uiFontNamesOf(app, world) |> List.foldLeft((acc, name) ->
            match List.find(f -> f#name == name, manifest) {
                case None => acc
                case Some(f) =>
                    let ttf = if (String.startsWith(prefix = "./", f#path)) String.drop(2, f#path) else f#path;
                    let atlas = HeadlessFont.buildAtlas(name, ttf);
                    Map.insert(atlas#textureName, { ttf = ttf, atlas = atlas }, acc)
            }, Map.empty())

    /// App の view（無ければ何も描かない）。
    pub def viewOf(app: App.App[w, {}]): (App.ViewCtx, w) -> List[Render.PlacedItem] =
        App.Internal.Paint.viewOf(App.rec(app)) |> Option.getWithDefault((_, _) -> Nil)

    /// 組んだ 1 場面。fingerprint = ゲームの withFingerprint が返した字（build/shots/<場面>.json に書く。無ければ None）。
    type alias BuiltShot[w] = { name = String, world = w, fingerprint = Option[String] }

    /// 名前の場面を App の withShots から同時に作る。組めない場面は理由を 1 行言って飛ばす。
    // WhyNot: 指紋を塗った後に作らない — そこで例外が起きると「GPU で塗れない」と取り違え、CPU で全部をやり直す。
    def worldsOf(loaded: Loaded[w], names: List[String]): Result[ShotOut.Internal.Failure, List[BuiltShot[w]]] \ IO =
        let fingerprintOf = App.Internal.RecFields.toolsOf(App.rec(loaded#app))#fingerprint;
        let build = name -> (run { App.buildStart(loaded#app, designOf(loaded), App.shotStartName(name), Map.empty()) } with Fs.FileRead.runWithIO)
            |> Result.map(w -> { name = name, world = w, fingerprint = fingerprintOf |> Option.map(f -> f(w)) });
        ShotOut.Internal.buildTogether(build, names) |> Result.map(List.filterMap(match (name, built) -> match built {
            case Ok(shot) => Some(shot)
            case Err(why) => println("[render] 場面 ${name} を組めない: ${why}"); None
        }))

    def designOf(loaded: Loaded[w]): Vec2.Vec2 =
        { x = Int32.toFloat64(loaded#designW), y = Int32.toFloat64(loaded#designH) }

    /// project.json の fonts の "default"（無ければ先頭）。
    def defaultFontOf(fonts: List[GameEngine.FontEntry]): Option[GameEngine.FontEntry] =
        match List.find(f -> f#name == "default", fonts) {
            case Some(f) => Some(f)
            case None    => List.head(fonts)
        }

    /// defaultFontOf の字のパス。rootDir の "./" は落とす（ゲームが書く "assets/…" と同じ字にする）。
    pub def fontPathOf(fonts: List[GameEngine.FontEntry]): Option[String] =
        defaultFontOf(fonts) |> Option.map(f -> if (String.startsWith(prefix = "./", f#path)) String.drop(2, f#path) else f#path)

    /// project.json で antialias = false の書体を、CPU の描き出しの本ごとの表にする。font_ui は既定の字（fontPathOf の 1 本）。
    pub def fontAntialiasOf(fonts: List[GameEngine.FontEntry]): SoftRaster.FontAntialias =
        let hard = fonts |> List.foldLeft((acc, f) -> if (f#antialias) acc else Map.insert("font_${f#name}", false, acc), Map.empty());
        if (Option.exists(f -> not f#antialias, defaultFontOf(fonts))) Map.insert("font_ui", false, hard) else hard

    /// project.json の textures から CPU 描き出し用の texturePath マップを組む（先頭の "./" は落とす）。
    pub def texturePathsOf(textures: List[{ name = String, path = String, hasAlpha = Bool }]): Map[String, String] =
        List.foldLeft((acc, t) -> {
            let p = if (String.startsWith(prefix = "./", t#path)) String.drop(2, t#path) else t#path;
            Map.insert(t#name, p, acc)
        }, Map.empty(), textures)

    def load(spec: Spec[w]): Result[String, Loaded[w]] \ IO =
        run {
            match ProjectLoader.loadProject(".") {
                case Err(why)   => Err("project.json を読めない: ${why}")
                case Ok(loaded) =>
                    let fonts = loaded#config#fontManifest;
                    match fontPathOf(fonts) {
                        case None    => Err("project.json の fonts が空")
                        case Some(ttf) => Ok({ app = spec#loadApp(), designW = loaded#config#designWidth, designH = loaded#config#designHeight,
                                             ttf = ttf, clear = loaded#config#clearColor,
                                             textures = texturePathsOf(loaded#config#textureManifest), fonts = fonts })
                    }
            }
        } with Fs.FileRead.runWithIO
}

mod CaptureSize {
    // WhyNot: headless から直接倍率を指定しても確保する画素数が CLI の上限を超えないようにする。
    pub def scale(raw: String, w: Int32, h: Int32, fallback: Int32): Int32 =
        match Int32.fromString(raw) {
            case Some(n) if w > 0 and h > 0 and n > 0 and n <= 8192 / Int32.max(w, h) => n
            case _ => fallback
        }
}
