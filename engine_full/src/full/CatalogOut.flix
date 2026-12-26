// CatalogOut — ゲームの一覧（GameCatalog）を画面なしで build/catalog.json に書き、素材（glb の node）の見本の絵を描く入口。
// 読むのは bin/fge catalog（check・find・build）。ゲームに置く入口の書き方は docs/game-catalog.md。
pub mod CatalogOut {
    use CatalogOut.ModelShot
    import java.io.File
    import java.lang.Throwable
    import javax.imageio.ImageIO

    /// 書き先。bin/fge catalog と同じ字。
    pub def path(): String = "build/catalog.json"

    /// 素材の見本の絵の置き場。0.png から、JSON の modelNodes の順。
    pub def modelShotsDir(): String = "build/catalog-models"

    /// 一覧と見本の絵を書く入口。groups は view が描く物と同じ、名前つきの列（まだ名前を付けていないゲームは (_, _) -> Nil）。
    /// 登録していない場面を指す画面があれば、書かずに終了コード 1 で終える。
    pub def write(book: GameCatalog.Book, groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]): Unit \ IO =
        App.Headless.exitWith(writeCode(book, groups, app))

    def writeCode(book: GameCatalog.Book, groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]): Int32 \ IO =
        let mode = GpuShot.modeOf(ProcessEnv.snapshot());
        GpuShot.connect(mode);
        match measureAll(book, groups, app) |> Result.flatMap(measured -> GameCatalog.toJson(book, App.shotNames(app), measured)) {
            case Err(problems) =>
                problems |> List.forEach(println);
                1
            case Ok(json) =>
                renderModels(mode, GameCatalog.modelNodesOf(book));
                let ok = run { Flow.Cli.writeText(path(), Util.Json.toPrettyString(2, json) + "\n") } with Fs.FileWrite.runWithIO;
                println(if (ok) "[catalog] 一覧を書いた: ${path()}" else "[catalog] 一覧を書けない: ${path()}（フォルダが無い?）");
                if (ok) 0 else 1
        }

    /// 画面の場面を描き出しと同じ World で組み、名前つきの描画物の範囲を測る。
    // WhyNot: World をゲームから受け取らない — bin/fge render の絵と別の場面で測ると、枠が絵とずれる。
    def measureAll(book: GameCatalog.Book, groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]):
            Result[List[String], List[GameCatalog.Measured]] \ IO =
        match (run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO) {
            case Err(why)   => Err("[catalog] project.json を読めない: ${why}" :: Nil)
            case Ok(loaded) =>
                let config = loaded#config;
                match ShotOut.fontPathOf(config#fontManifest) {
                    case None      => Err("[catalog] project.json の fonts が空" :: Nil)
                    case Some(ttf) =>
                        let design = { x = Int32.toFloat64(config#designWidth), y = Int32.toFloat64(config#designHeight) };
                        let ctx = App.viewCtxOf(HeadlessFont.buildUiAtlas(ttf, ttf), design);
                        let sizeOf = HeadlessRender.imageTextureInfo(imageSizes(ShotOut.texturePathsOf(config#textureManifest)));
                        measureShots(book, groups, app, design, ctx, sizeOf)
                }
        }

    /// measureAll の、project.json と字のファイルを読んだ後。組めない場面が 1 つでもあれば、その全部の理由を返す。
    pub def measureShots(book: GameCatalog.Book, groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}],
                         design: Vec2.Vec2, ctx: App.ViewCtx, sizeOf: String -> Option[GameEngine.TextureInfo]): Result[List[String], List[GameCatalog.Measured]] \ IO =
        let shots = App.shotNames(app);
        let rows = book#screens |> List.map(s -> s#shot) |> List.distinct |> List.filter(shot -> List.memberOf(shot, shots)) |> List.map(shot ->
            match (run { App.buildStart(app, design, App.shotStartName(shot), Map.empty()) } with Fs.FileRead.runWithIO) {
                case Err(why) => Err("[catalog] 場面 ${shot} を組めない: ${why}")
                case Ok(w)    =>
                    let named = groups(ctx, w);
                    let drawn = App.buildSceneItems(app, design, ctx, w, ShotOut.viewOf(app));
                    Ok({ shot = shot, parts = NamedItems.boundsOf(sizeOf, named), unnamed = NamedItems.unnamedCountsOf(named),
                         outside = Int32.max(0, countOf2d(drawn) - countOf2d(NamedItems.itemsOf(named))),
                         misplaced = NamedItems.misplacedIn(drawn, sizeOf, named) })
            });
        match rows |> List.filterMap(row -> match row {
            case Err(why) => Some(why)
            case Ok(_)    => None
        }) {
            case Nil      => Ok(rows |> List.filterMap(Result.toOption))
            case problems => Err(problems)
        }

    /// 3D の世界を除いた描画物の数。世界の中の物には、描画物ではなく素材として名前を付ける。
    def countOf2d(items: List[Render.PlacedItem]): Int32 = items |> List.count(p -> match p#item {
        case Render.Item.Scene3d(_)       => false
        case Render.Item.Clipped(_)       => true
        case Render.Item.Sprite(_)        => true
        case Render.Item.Text(_)          => true
        case Render.Item.Box(_)           => true
        case Render.Item.Poly(_)          => true
        case Render.Item.Shader(_)        => true
        case Render.Item.MultiMesh2d(_)   => true
    })

    def imageSizes(paths: Map[String, String]): List[{ name = String, width = Int32, height = Int32 }] \ IO =
        Map.toList(paths) |> List.filterMap(match (name, file) -> try {
            let image = ImageIO.read(new File(file));
            Some({ name = name, width = image.getWidth(), height = image.getHeight() })
        } catch {
            case _: Throwable => None
        })

    /// glb ごとに 1 回だけ読み、node を 1 枚ずつ描く。描けない時は理由を言って、絵なしで続ける。
    def renderModels(mode: GpuShot.Mode, nodes: List[(String, String)]): Unit \ IO =
        let dir = new File(modelShotsDir());
        discard dir.mkdirs();
        // WhyNot: 前の絵に上書きするだけにしない — 絵の名前は並びの番号なので、描けなかった番号に前の別の素材の絵が残る。
        nodes |> List.zipWithIndex |> List.forEach(match (i, _) -> discard (new File(dir, "${i}.png")).delete());
        let models = nodes |> List.map(fst) |> List.distinct |> List.filterMap(file ->
            match (run { HeadlessLoad.handle(() -> Model3d.load(Model3d.loader(), file)) } with Fs.FileRead.runWithIO) {
                case Ok(m)    => Some((file, m))
                case Err(why) => println("[catalog] ${why}"); None
            }) |> List.toMap;
        let shots = nodes |> List.zipWithIndex |> List.filterMap(match (i, (file, node)) ->
            Map.get(file, models) |> Option.flatMap(ModelShot.sceneOf(node)) |> Option.map(scene -> (scene, "${modelShotsDir()}/${i}.png")));
        if (List.isEmpty(shots)) ()
        else {
            let size = { width = ModelShot.size(), height = ModelShot.size() };
            let app = App.make(Scene3d.scene(ModelShot.farCamera(), Vec2.zero()))
                |> App.withView((_, scene) -> { at = Vec2.zero(), item = Render.Item.Scene3d(scene) } :: Nil);
            match GpuShot.renderShotsWith(size, mode, 1, app, shots) {
                case Some(paths) => println("[catalog] 素材の見本の絵 ${List.length(paths)} 枚: ${modelShotsDir()}")
                case None        => println("[catalog] 素材の見本の絵は描けなかった（一覧は絵なしで続ける）")
            }
        }
}
