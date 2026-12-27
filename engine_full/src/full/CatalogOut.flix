// CatalogOut — ゲームの一覧（GameCatalog）を画面なしで build/catalog.json に書き、項目の絵と動く説明を描く入口。
// 読むのは bin/fge catalog（check・find・build）。ゲームに置く入口の書き方は docs/game-catalog.md。
pub mod CatalogOut {
    use CatalogOut.ModelShot
    import java.awt.RenderingHints
    import java.awt.image.BufferedImage
    import java.awt.image.ImageObserver
    import java.io.File
    import java.lang.Throwable
    import javax.imageio.ImageIO

    /// 書き先。bin/fge catalog と同じ字。
    pub def path(): String = "build/catalog.json"

    /// 項目の絵の置き場。名前は JSON の pictures の file。動く説明はフォルダに 000.png から並べる。
    /// 前の絵を消すのと、コマを GIF にするのは bin/fge catalog build。
    pub def picturesDir(): String = "build/catalog-pictures"

    /// 一覧と絵を書く入口。groups は view が描く物と同じ、名前つきの列（まだ名前を付けていないゲームは (_, _) -> Nil）。
    /// 登録していない場面を指す画面があれば、書かずに終了コード 1 で終える。
    pub def write(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]): Unit \ IO =
        App.Headless.exitWith(writeCode(book, groups, app))

    def writeCode(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]): Int32 \ IO =
        let mode = GpuShot.modeOf(ProcessEnv.snapshot());
        GpuShot.connect(mode);
        match measureAll(book, groups, app) |> Result.flatMap(measured -> GameCatalog.toJson(book, App.shotNames(app), measured)) {
            case Err(problems) =>
                problems |> List.forEach(println);
                1
            case Ok(json) =>
                let isDrawn = renderPictures(mode, book, app);
                if (not isDrawn) println("[catalog] 項目の絵を描き切れない（理由は上の行）。絵を描くには GPU が要る — FGE_GPU=off では作れない") else ();
                let ok = isDrawn and run { Flow.Cli.writeText(path(), Util.Json.toPrettyString(2, json) + "\n") } with Fs.FileWrite.runWithIO;
                println(if (ok) "[catalog] 一覧を書いた: ${path()}" else if (isDrawn) "[catalog] 一覧を書けない: ${path()}（フォルダが無い?）" else "[catalog] 一覧を書かずに止めた");
                if (ok) 0 else 1
        }

    /// 画面の場面を描き出しと同じ World で組み、名前つきの描画物の範囲を測る。
    // WhyNot: World をゲームから受け取らない — bin/fge render の絵と別の場面で測ると、枠が絵とずれる。
    def measureAll(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]):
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
    pub def measureShots(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}],
                         design: Vec2.Vec2, ctx: App.ViewCtx, sizeOf: String -> Option[GameEngine.TextureInfo]): Result[List[String], List[GameCatalog.Measured]] \ IO =
        let shots = App.shotNames(app);
        let ids = GameCatalog.idsOf(book);
        let rows = book#screens |> List.map(s -> s#shot) |> List.distinct |> List.filter(shot -> List.memberOf(shot, shots)) |> List.map(shot ->
            match (run { App.buildStart(app, design, App.shotStartName(shot), Map.empty()) } with Fs.FileRead.runWithIO) {
                case Err(why) => Err("[catalog] 場面 ${shot} を組めない: ${why}")
                case Ok(w)    =>
                    let named = groups(ctx, w);
                    let drawn = App.buildSceneItems(app, design, ctx, w, ShotOut.viewOf(app));
                    let ui = App.buildUiParts(app, design, ctx, w);
                    let uiNamed = ui#rects |> List.filterMap(match (key, rect) -> match key {
                        case Ui.Key.Name(id) if List.memberOf(id, ids) => Some({ id = id, rects = rect :: Nil })
                        case _ => None
                    });
                    // WhyNot: 名前の付いた UI が 1 つでもあれば、残りの UI の数は数えない — 並べる仕組みの中の描画物は、どの部品の物か分からない。
                    let uiCovered = if (List.isEmpty(uiNamed)) 0 else countOf2d(ui#items);
                    Ok({ shot = shot, parts = NamedItems.boundsOf(sizeOf, named) ::: uiNamed, unnamed = NamedItems.unnamedCountsOf(named),
                         outside = Int32.max(0, countOf2d(drawn) - countOf2d(NamedItems.itemsOf(named)) - uiCovered),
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
        case Render.Item.Styled(_)        => true
    })

    def imageSizes(paths: Map[String, String]): List[{ name = String, width = Int32, height = Int32 }] \ IO =
        Map.toList(paths) |> List.filterMap(match (name, file) -> try {
            let image = ImageIO.read(new File(file));
            Some({ name = name, width = image.getWidth(), height = image.getHeight() })
        } catch {
            case _: Throwable => None
        })

    /// 項目の絵の全部を描く。GPU で塗り切れなければ false（組めない絵は理由を言って飛ばし、bin/fge catalog check が止める）。
    // WhyNot: SoftRaster で代わりに塗らない — 影や後がけが画面と違う絵になり、項目の見本として正しくない。
    def renderPictures(mode: GpuShot.Mode, book: GameCatalog.Book[w], app: App.App[w, {}]): Bool \ IO =
        discard (new File(picturesDir())).mkdirs();
        // bin/fge catalog build <語> が渡す、描く絵の名前の一部。
        let only = Map.getWithDefault("FGE_CATALOG_ONLY", "", ProcessEnv.snapshot());
        let files = GameCatalog.pictureFilesOf(book) |> List.filter(f -> String.contains(substr = only, f#file));
        let areModelsDrawn = renderModels(mode, files);
        match (run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO) {
            case Err(why)   => println("[catalog] project.json を読めない: ${why}"); false
            case Ok(loaded) =>
                let design = { x = Int32.toFloat64(loaded#config#designWidth), y = Int32.toFloat64(loaded#config#designHeight) };
                let stills = GpuShot.renderJobs(mode, stillScale(), files |> List.filterMap(stillJob(design, app)));
                let clips = GpuShot.renderJobs(mode, 1, files |> List.filterMap(clipJob(design, book#clips, app)));
                areModelsDrawn and Option.nonEmpty(stills) and Option.nonEmpty(clips)
        }

    /// 絵の地の色。
    pub def backColor(): Color = Color.rgb(0.1, 0.12, 0.145)

    def stillScale(): Int32 = 2

    /// 場面の絵の幅の上限（px）。
    def stillWidth(): Int32 = 960

    /// 動く説明の幅の上限（px）。
    def clipWidth(): Int32 = 480

    /// ゲームの画面と UI を外し、draw だけを描く app。
    // WhyNot: withView で描かない — ゲームの後がけが掛かって、アイコンの色が画面と変わる。
    pub def drawingApp(size: Vec2.Vec2, draw: App.ViewCtx -> List[Render.PlacedItem], app: App.App[w, {}]): App.App[w, {}] =
        let back = { at = Vec2.zero(), item = RawDraw.box(size, backColor(), 0) };
        let withoutUi = App.App.App(App.Internal.RecFields.mapLook(g -> { ui = None | g }, App.rec(app)));
        withoutUi |> App.withView((_, _) -> Nil) |> App.withHudView((ctx, _) -> back :: draw(ctx))

    /// drawing と shot の絵。
    def stillJob(design: Vec2.Vec2, app: App.App[w, {}], f: GameCatalog.PictureFile): Option[GpuShot.Job[w]] \ IO =
        let write = area -> (_, image) -> discard GpuShot.writeFastPng(shrink(stillWidth(), cut(design, area, image)), "${picturesDir()}/${f#file}");
        match f#picture {
            case GameCatalog.PictureData.Drawing(size, _) if size#x > design#x or size#y > design#y =>
                println("[catalog] ${f#file} の drawing の大きさ ${size#x} x ${size#y} が、画面の設計 ${design#x} x ${design#y} より大きい");
                None
            case GameCatalog.PictureData.Drawing(size, draw) =>
                Some({ app = drawingApp(size, draw, app), worlds = (run { App.freshWorld(app, design) } with Fs.FileRead.runWithIO) :: Nil, write = write(Some({ position = Vec2.zero(), size = size })) })
            case GameCatalog.PictureData.Shot(name, area) =>
                match (run { App.buildStart(app, design, App.shotStartName(name), Map.empty()) } with Fs.FileRead.runWithIO) {
                    case Err(why)  => println("[catalog] 場面 ${name} を組めない: ${why}"); None
                    case Ok(world) => Some({ app = app, worlds = world :: Nil, write = write(area) })
                }
            case _ => None
        }

    def clipJob(design: Vec2.Vec2, clips: List[GameCatalog.Clip[w]], app: App.App[w, {}], f: GameCatalog.PictureFile): Option[GpuShot.Job[w]] \ IO = match f#picture {
        case GameCatalog.PictureData.Clip(name, area) =>
            let dir = "${picturesDir()}/${f#file}";
            let write = (i, image) -> discard GpuShot.writeFastPng(shrink(clipWidth(), cut(design, area, image)), "${dir}/${String.padLeft(3, '0', "${i}")}.png");
            match List.find(c -> GameCatalog.clipName(c) == name, clips) |> Option.map(framesOf(design, app)) {
                case Some(Ok(worlds)) =>
                    discard (new File(dir)).mkdirs();
                    Some({ app = app, worlds = worlds, write = write })
                case Some(Err(why))   => println("[catalog] 動く説明 ${name} を作れない: ${why}"); None
                case None             => None
            }
        case _ => None
    }

    /// 動く説明のコマの World。
    pub def framesOf(design: Vec2.Vec2, app: App.App[w, {}], clip: GameCatalog.Clip[w]): Result[String, List[w]] \ IO =
        let limit = Num.roundInt(GameCatalog.maxClipSeconds() * Int32.toFloat64(GameCatalog.clipFps()));
        let frames = match clip {
            case GameCatalog.ClipData.Steps(c) =>
                let every = 60 / GameCatalog.clipFps();
                let count = Num.roundInt(c#seconds * Int32.toFloat64(GameCatalog.clipFps()));
                if (count > limit) Err("長さ ${c#seconds} 秒")
                else Ok(List.range(1, count) |> List.scanLeft((w, i) -> List.range((i - 1) * every, i * every) |> List.foldLeft((v, tick) -> c#next(tick, v), w), c#first()))
            case GameCatalog.ClipData.FlowFile(_, path) => VideoOut.flowTake(app, design, path, GameCatalog.clipFps()) |> Result.map(take -> take#painted)
        };
        match frames {
            case Ok(worlds) if List.length(worlds) > limit => Err("コマが ${List.length(worlds)} 枚ある（上限は ${GameCatalog.maxClipSeconds()} 秒・${limit} 枚。1 つの事だけを見せる長さに切る）")
            case Err(why)                                  => Err(why)
            case Ok(worlds)                                => Ok(worlds)
        }

    /// 絵の、area（design の座標）の所だけ。
    def cut(design: Vec2.Vec2, area: Option[Rect2.Rect2], image: BufferedImage): BufferedImage \ IO = match area {
        case None    => image
        case Some(r) =>
            let (width, height) = (image.getWidth(), image.getHeight());
            let px = (v, whole, limit) -> Num.clampInt(0, limit, Num.roundInt(v / whole * Int32.toFloat64(limit)));
            let (left, right) = (px(r#position#x, design#x, width), px(r#position#x + r#size#x, design#x, width));
            let (top, bottom) = (px(r#position#y, design#y, height), px(r#position#y + r#size#y, design#y, height));
            image.getSubimage(Int32.min(left, width - 1), Int32.min(top, height - 1), Int32.max(1, right - left), Int32.max(1, bottom - top))
    }

    /// 幅が limit を超える絵を、limit まで縮める。
    // WhyNot: 1 回で縮めない — 半分より小さくする時に、間の画素を飛ばして細い線が切れる。
    def shrink(limit: Int32, image: BufferedImage): BufferedImage \ IO =
        if (image.getWidth() <= limit) image
        else {
            let width = Int32.max(limit, (image.getWidth() + 1) / 2);
            let height = Int32.max(1, Num.roundInt(Int32.toFloat64(image.getHeight()) * Int32.toFloat64(width) / Int32.toFloat64(image.getWidth())));
            // 1i32 = TYPE_INT_RGB。
            let small = new BufferedImage(width, height, 1i32);
            let g = small.createGraphics();
            g.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
            discard g.drawImage(image, 0i32, 0i32, width, height, unchecked_cast(null as ImageObserver));
            g.dispose();
            shrink(limit, small)
        }

    /// 立体の絵。glb は 1 回だけ読む。
    def renderModels(mode: GpuShot.Mode, files: List[GameCatalog.PictureFile]): Bool \ IO =
        let glbs = files |> List.filterMap(f -> match f#picture {
            case GameCatalog.PictureData.GlbNode(path, _) => Some(path)
            case _                                        => None
        }) |> List.distinct |> List.filterMap(file ->
            match (run { HeadlessLoad.handle(() -> Model3d.load(Model3d.loader(), file)) } with Fs.FileRead.runWithIO) {
                case Ok(m)    => Some((file, m))
                case Err(why) => println("[catalog] ${why}"); None
            }) |> List.toMap;
        let shots = files |> List.filterMap(f -> (match f#picture {
            case GameCatalog.PictureData.GlbNode(path, node) => Map.get(path, glbs) |> Option.flatMap(ModelShot.sceneOf(node))
            case GameCatalog.PictureData.Model(parts)        => ModelShot.sceneOfParts(parts)
            case _                                           => None
        }) |> Option.map(scene -> (scene, "${picturesDir()}/${f#file}")));
        if (List.isEmpty(shots)) true
        else {
            let size = { width = ModelShot.size(), height = ModelShot.size() };
            let app = App.make(Scene3d.scene(ModelShot.farCamera(), Vec2.zero()))
                |> App.withView((_, scene) -> { at = Vec2.zero(), item = Render.Item.Scene3d(scene) } :: Nil);
            Option.nonEmpty(GpuShot.renderShotsWith(size, mode, 1, app, shots))
        }
}
