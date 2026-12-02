/// 自作の skeleton のアニメを headless で描き出す。
///   ../../bin/flix run --entrypoint SpineRender.all      … 人形（assets/doll.*）の "wave"
///   ../../bin/flix run --entrypoint SpineRender.heroine  … 立ち絵（assets/heroine/*）の "idle"
///   ../../bin/flix run --entrypoint SpineRender.heroineWave … 同じ立ち絵の "wave"（手を振る）
/// 出る物: debug/<名前>.gif・debug/frames/<名前>/*.png
mod SpineRender {
    use fge::{Color, DrawCmd, FontAtlas, HeadlessFont, HeadlessRender, PortableMath, RawDraw, Render, Vec2}
    use SpineDoc.{Atlas, Skeleton}
    use SpinePose.{Part, Shape}

    /// 1 本の描き出しの設定。ground は skeleton の根を置く画面の位置・viewScale は skeleton の 1 単位の画面での大きさ。
    type alias Shot = {
        name = String,
        dir = String,
        skeleton = String,
        atlas = String,
        animation = String,
        design = Vec2.Vec2,
        ground = Vec2.Vec2,
        viewScale = Float64,
        frames = Int32,
        step = Float64,
        backdrop = (FontAtlas, Float64) -> List[Render.PlacedItem],
        showMesh = Bool
    }

    def scale(): Int32 = 2

    def ttfPath(): String = "assets/Xolonium-Regular.ttf"

    pub def all(): Unit \ IO + Fs.FileRead = render(dollShot())

    pub def heroine(): Unit \ IO + Fs.FileRead = render(heroineShot())

    /// 待機と同じ動きに、mesh の三角形の線を重ねた確認用。
    pub def heroineMesh(): Unit \ IO + Fs.FileRead = render({ name = "heroine_mesh", showMesh = true | heroineShot() })

    pub def heroineWave(): Unit \ IO + Fs.FileRead = render({ name = "heroine_wave", animation = "wave", frames = 150 | heroineShot() })

    def dollShot(): Shot = {
        name = "spine_wave", dir = "assets", skeleton = "doll.json", atlas = "doll.atlas", animation = "wave",
        design = { x = 240.0, y = 250.0 }, ground = { x = 120.0, y = 226.0 }, viewScale = 1.0,
        frames = 40, step = 0.05, backdrop = dollBackdrop, showMesh = false
    }

    def heroineShot(): Shot = {
        name = "heroine_idle", dir = "assets/heroine", skeleton = "heroine.json", atlas = "heroine.atlas", animation = "idle",
        design = { x = 450.0, y = 675.0 }, ground = { x = 225.0, y = 675.0 }, viewScale = 675.0 / 1536.0,
        frames = 120, step = 1.0 / 30.0, backdrop = heroineBackdrop, showMesh = false
    }

    def render(shot: Shot): Unit \ IO + Fs.FileRead =
        let skeletonText = Fs.FileRead.read("${shot#dir}/${shot#skeleton}") |> Result.getWithDefault("");
        let atlas = Fs.FileRead.read("${shot#dir}/${shot#atlas}") |> Result.getWithDefault("") |> SpineDoc.parseAtlas;
        match SpineDoc.parseSkeleton(skeletonText) {
            case Err(why)     => println("読めない: ${why}")
            case Ok(skeleton) => renderShot(shot, skeleton, atlas)
        }

    def renderShot(shot: Shot, skeleton: Skeleton, atlas: Atlas): Unit \ IO =
        let font = HeadlessFont.buildAtlas("ui", ttfPath());
        let cfg = { design = shot#design, scale = scale(), background = Color.rgb8(24, 26, 44),
                    texturePath = atlas#pages |> List.map(p -> (p#name, "${shot#dir}/${p#name}")) |> List.toMap,
                    fontTtf = ttfPath(), fontAtlas = font,
                    outDir = "debug", frameW = toInt(shot#design#x) * scale(), frameH = toInt(shot#design#y) * scale(),
                    gifDelayMs = 33, gifFps = 30 | HeadlessRender.defaults() };
        let textureInfoOf = HeadlessRender.imageTextureInfo(atlas#pages |> List.map(p ->
            { name = p#name, width = toInt(p#width), height = toInt(p#height) }));
        let animation = Map.get(shot#animation, skeleton#animations);
        let times = List.range(0, shot#frames) |> List.map(i -> Int32.toFloat64(i) * shot#step);
        let toCmds = t -> Render.drawWith(textureInfoOf, sceneAt(shot, font, skeleton, atlas, animation, t));
        discard HeadlessRender.renderGif(cfg, times, 1, toCmds, shot#name);
        println("描き出しました: debug/${shot#name}.gif・debug/frames/${shot#name}/")

    def toInt(v: Float64): Int32 = Float64.round(v) |> Float64.tryToInt32 |> Option.getWithDefault(0)

    def sceneAt(shot: Shot, font: FontAtlas, skeleton: Skeleton, atlas: Atlas, animation: Option[SpineDoc.Animation], t: Float64): List[Render.PlacedItem] =
        let posed = SpinePose.partsAt(skeleton, animation, t) |> List.filter(p -> p#alpha > 0.002);
        let parts = posed |> List.filterMap(spriteOf(shot, atlas));
        let lines = if (shot#showMesh) posed |> List.flatMap(meshLines(shot)) else Nil;
        List.append((shot#backdrop)(font, t), List.append(parts, lines))

    /// mesh の三角形の辺を細い線で描く（どこが曲がっているかを見る確認用）。
    def meshLines(shot: Shot, part: Part): List[Render.PlacedItem] = match part#shape {
        case Shape.Quad(_) => Nil
        case Shape.Mesh(m) =>
            let points = m#points |> List.map(toScreenOf(shot)) |> List.toVector;
            let n = Vector.length(points);
            List.range(0, Vector.length(m#triangles) / 3) |> List.flatMap(t -> {
                let at = k -> Vector.get(Int32.min(n - 1, Vector.get(t * 3 + k, m#triangles)), points);
                (at(0), at(1)) :: (at(1), at(2)) :: (at(2), at(0)) :: Nil
            }) |> List.map(match (a, b) -> RawDraw.lineSeg(a, b, 0.6, Color.rgb8(120, 255, 220), 30))
    }

    def toScreenOf(shot: Shot): { x = Float64, y = Float64 } -> Vec2.Vec2 =
        p -> ({ x = shot#ground#x + p#x * shot#viewScale, y = shot#ground#y - p#y * shot#viewScale }: Vec2.Vec2)

    def dollBackdrop(font: FontAtlas, t: Float64): List[Render.PlacedItem] =
        let backdrop = Render.vgrad({ x = 240.0, y = 250.0 }, { top = Color.rgb8(38, 44, 78), bottom = Color.rgb8(82, 70, 104) }, 0) |> Render.at({ x = 0.0, y = 0.0 });
        let floor = Render.vgrad({ x = 240.0, y = 30.0 }, { top = Color.rgb8(70, 58, 64), bottom = Color.rgb8(40, 32, 40) }, 1) |> Render.at({ x = 0.0, y = 220.0 });
        let shadow = Render.darkAt({ at = { x = 120.0, y = 224.0 }, radius = 30.0, strength = 0.55, z = 2 });
        let label = Render.textTinted("spine json  t=${Float64.round(t * 100.0) / 100.0}", font, 9.0, Color.rgb8(200, 196, 220), 30)
            |> Render.at({ x = 8.0, y = 8.0 });
        backdrop :: floor :: shadow :: label :: Nil

    /// ノベルの立ち絵の後ろに敷く、夕方の室内の壁と窓の光（光は 4 秒で 1 周ゆっくり揺らぐ）。
    def heroineBackdrop(_font: FontAtlas, t: Float64): List[Render.PlacedItem] =
        let sway = PortableMath.sin(t * 2.0 * PortableMath.pi() / 4.0);
        let wall = Render.vgrad({ x = 450.0, y = 675.0 }, { top = Color.rgb8(92, 76, 104), bottom = Color.rgb8(196, 150, 128) }, 0) |> Render.at({ x = 0.0, y = 0.0 });
        let window = Render.lightAt({ at = { x = 330.0, y = 170.0 }, radius = 260.0, color = Color.rgb8(255, 214, 160), strength = 0.55 + 0.03 * sway, z = 1 });
        let floorShade = Render.darkAt({ at = { x = 225.0, y = 760.0 }, radius = 420.0, strength = 0.35, z = 2 });
        wall :: window :: floorShade :: Nil

    /// Spine の y が上・反時計回りの角度を、画面の y が下へ写す。atlas に無い region は描かない。
    def spriteOf(shot: Shot, atlas: Atlas, part: Part): Option[Render.PlacedItem] =
        let toScreen = toScreenOf(shot);
        Map.get(part#path, atlas#regions) |> Option.map(found -> match part#shape {
            case Shape.Quad(q) => quadItem(shot#viewScale, toScreen, found, part, q)
            case Shape.Mesh(m) => meshItem(toScreen, pageSizeOf(atlas, found#page), found, part, m)
        })

    def pageSizeOf(atlas: Atlas, page: String): Vec2.Vec2 =
        atlas#pages |> List.find(p -> p#name == page) |> Option.map(p -> ({ x = p#width, y = p#height }: Vec2.Vec2))
            |> Option.getWithDefault({ x = 1.0, y = 1.0 })

    def quadItem(k: Float64, toScreen: { x = Float64, y = Float64 } -> Vec2.Vec2, found: SpineDoc.AtlasRegion, part: Part,
                 q: { center = { x = Float64, y = Float64 }, rotation = Float64, scaleX = Float64, scaleY = Float64, width = Float64, height = Float64 }): Render.PlacedItem = {
        at = toScreen(q#center),
        item = Render.Item.Sprite({
            texture = found#page, tint = part#color, alpha = part#alpha,
            scale = { x = k * q#scaleX * q#width / found#rect#size#x, y = k * q#scaleY * q#height / found#rect#size#y },
            rotation = 0.0 - q#rotation / 360.0, centered = true,
            flipH = false, flipV = false, sourceRect = Some(found#rect), zIndex = 3 + part#order,
            blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0
        })
    }

    /// mesh の頂点を画面へ、uv を region の 0..1 からページの 0..1 へ写して、絵を貼った多角形にする。
    def meshItem(toScreen: { x = Float64, y = Float64 } -> Vec2.Vec2, page: Vec2.Vec2, found: SpineDoc.AtlasRegion, part: Part,
                 m: { points = List[{ x = Float64, y = Float64 }], uvs = List[{ x = Float64, y = Float64 }], triangles = Vector[Int32] }): Render.PlacedItem =
        let r = found#rect;
        let pageUv = (uv: { x = Float64, y = Float64 }) -> ({ x = (r#position#x + uv#x * r#size#x) / page#x, y = (r#position#y + uv#y * r#size#y) / page#y }: Vec2.Vec2);
        let vertices = List.zip(m#points, m#uvs) |> List.map(match (p, uv) -> { pos = toScreen(p), uv = pageUv(uv) });
        Render.texturedPolygon(found#page, vertices, m#triangles, 3 + part#order)
            |> Render.tinted(part#color) |> Render.fade(part#alpha) |> Render.at({ x = 0.0, y = 0.0 })
}
