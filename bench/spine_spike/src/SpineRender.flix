/// 自作の skeleton（assets/doll.json + doll.atlas + doll.png）の "wave" を headless で描き出す。
///   ../../bin/flix run --entrypoint SpineRender.all
/// 出る物: debug/spine_wave.gif・debug/frames/spine_wave/*.png
mod SpineRender {
    use fge::{Color, DrawCmd, FontAtlas, HeadlessFont, HeadlessRender, Rect2, Render, Vec2}
    use SpineDoc.{Atlas, Skeleton}
    use SpinePose.Part

    def design(): Vec2.Vec2 = { x = 240.0, y = 250.0 }

    def scale(): Int32 = 3

    def ttfPath(): String = "assets/Xolonium-Regular.ttf"

    def textureName(): String = "doll"

    /// skeleton の根（足元）を置く画面の位置。
    def ground(): Vec2.Vec2 = { x = 120.0, y = 226.0 }

    pub def all(): Unit \ IO + Fs.FileRead =
        let skeletonText = Fs.FileRead.read("assets/doll.json") |> Result.getWithDefault("");
        let atlas = Fs.FileRead.read("assets/doll.atlas") |> Result.getWithDefault("") |> SpineDoc.parseAtlas;
        match SpineDoc.parseSkeleton(skeletonText) {
            case Err(why)     => println("読めない: ${why}")
            case Ok(skeleton) => renderWave(skeleton, atlas)
        }

    def renderWave(skeleton: Skeleton, atlas: Atlas): Unit \ IO =
        let font = HeadlessFont.buildAtlas("ui", ttfPath());
        let pagePath = "assets/${atlas#page}";
        let cfg = { design = design(), scale = scale(), background = Color.rgb8(24, 26, 44),
                    texturePath = Map#{ textureName() => pagePath }, fontTtf = ttfPath(), fontAtlas = font,
                    outDir = "debug", frameW = 240 * scale(), frameH = 250 * scale(),
                    gifDelayMs = 50, gifFps = 20 | HeadlessRender.defaults() };
        let textureInfoOf = HeadlessRender.imageTextureInfo({ name = textureName(), width = 128, height = 128 } :: Nil);
        let animation = Map.get("wave", skeleton#animations);
        let times = List.range(0, 40) |> List.map(i -> Int32.toFloat64(i) * 0.05);
        let toCmds = t -> Render.drawWith(textureInfoOf, sceneAt(font, skeleton, atlas, animation, t));
        discard HeadlessRender.renderGif(cfg, times, 1, toCmds, "spine_wave");
        println("描き出しました: debug/spine_wave.gif・debug/frames/spine_wave/")

    def sceneAt(font: FontAtlas, skeleton: Skeleton, atlas: Atlas, animation: Option[SpineDoc.Animation], t: Float64): List[Render.PlacedItem] =
        let backdrop = Render.vgrad(design(), { top = Color.rgb8(38, 44, 78), bottom = Color.rgb8(82, 70, 104) }, 0) |> Render.at({ x = 0.0, y = 0.0 });
        let floor = Render.vgrad({ x = 240.0, y = 30.0 }, { top = Color.rgb8(70, 58, 64), bottom = Color.rgb8(40, 32, 40) }, 1) |> Render.at({ x = 0.0, y = 220.0 });
        let shadow = Render.darkAt({ at = { x = ground()#x, y = ground()#y - 2.0 }, radius = 30.0, strength = 0.55, z = 2 });
        let label = Render.textTinted("spine json  t=${Float64.round(t * 100.0) / 100.0}", font, 9.0, Color.rgb8(200, 196, 220), 30)
            |> Render.at({ x = 8.0, y = 8.0 });
        let parts = SpinePose.partsAt(skeleton, animation, t) |> List.filterMap(spriteOf(atlas));
        backdrop :: floor :: shadow :: label :: parts

    /// Spine の y が上・反時計回りの角度を、画面の y が下へ写す。atlas に無い region は描かない。
    def spriteOf(atlas: Atlas, part: Part): Option[Render.PlacedItem] =
        Map.get(part#path, atlas#regions) |> Option.map(rect -> {
            at = { x = ground()#x + part#center#x, y = ground()#y - part#center#y },
            item = Render.Item.Sprite({
                texture = textureName(), tint = part#color, alpha = 1.0,
                scale = { x = part#scaleX * part#width / rect#size#x, y = part#scaleY * part#height / rect#size#y },
                rotation = 0.0 - part#rotation / 360.0, centered = true,
                flipH = false, flipV = false, sourceRect = Some(rect), zIndex = 3 + part#order,
                blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0
            })
        })
}
