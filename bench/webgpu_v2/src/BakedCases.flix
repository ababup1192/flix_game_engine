// ベイクした影（Shadowmask）の場面: 8 m の床に柱と梁の箱を並べ、点光源 3 本で照らした場面を ShadowmaskBake でベイクし、読み戻して GL と WebGPU で比べる。
// 柱は staticGroup に入れる（GL の描き手は同じ材質の柱を 1 つの形に繋ぐので、繋いだ形の 2 本目の uv を通す）。床と梁は instances。
// bakedMoving は名前の無い箱（ベイクしていない動く物）を灯り 1 本の範囲に足し、ベイクした値と影の地図の暗い方を使う道を通す。
// CPU の描き手（SoftRaster）の絵も debug/cpu に書く（GL との差は docs/backend-parity.md の物差しで手で比べる・門ではない）。
mod V2Baked {
    import java.awt.image.BufferedImage
    import java.io.File
    import java.nio.file.Files
    import javax.imageio.ImageIO

    def okOf(r: Result[String, a]): a = match r {
        case Ok(v)  => v
        case Err(e) => bug!("V2Baked: ${e}")
    }

    def solid(name: String, c: Color): Scene3d.Material3d =
        Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c), alpha = ShaderDoc.Field.Const(1.0) }) })

    /// 軸 axis（0 = x・1 = y・2 = z）の向き sign（±1）を外へ向く、箱 lo..hi の面 1 枚。
    def faceOf(lo: Vec3.Vec3, hi: Vec3.Vec3, axis: Int32, sign: Float64, c: Color): Mesh3d.Polygon =
        let at = (u: Float64, v: Float64) -> {
            let w = if (sign > 0.0) (if (axis == 0) hi#x else if (axis == 1) hi#y else hi#z) else (if (axis == 0) lo#x else if (axis == 1) lo#y else lo#z);
            if (axis == 0) Vec3.v3(w, v, u) else if (axis == 1) Vec3.v3(u, w, v) else Vec3.v3(u, v, w)
        };
        let (u0, u1) = if (axis == 0) (lo#z, hi#z) else (lo#x, hi#x);
        let (v0, v1) = if (axis == 1) (lo#z, hi#z) else (lo#y, hi#y);
        let points = at(u0, v0) :: at(u0, v1) :: at(u1, v1) :: at(u1, v0) :: Nil;
        let n = Vec3.cross(Vec3.sub(at(u0, v1), at(u0, v0)), Vec3.sub(at(u1, v1), at(u0, v0)));
        let along = if (axis == 0) n#x else if (axis == 1) n#y else n#z;
        { points = if (along * sign > 0.0) points else List.reverse(points), color = c }

    def boxMesh(lo: Vec3.Vec3, hi: Vec3.Vec3): Mesh3d.Mesh3d =
        let white = Color.rgb(1.0, 1.0, 1.0);
        Mesh3d.fromPolygons(List.flatMap(axis -> faceOf(lo, hi, axis, 1.0, white) :: faceOf(lo, hi, axis, -1.0, white) :: Nil, 0 :: 1 :: 2 :: Nil))

    def boxAt(name: String, lo: Vec3.Vec3, hi: Vec3.Vec3, m: Scene3d.Material3d): Scene3d.Instance3d =
        Scene3d.meshInstance(boxMesh(lo, hi), Mat4.identity()) |> Scene3d.withMaterial(m) |> Scene3d.withName(name)

    def floor(): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(faceOf(Vec3.v3(0.0, -0.1, 0.0), Vec3.v3(8.0, 0.0, 8.0), 1, 1.0, Color.rgb(1.0, 1.0, 1.0)) :: Nil), Mat4.identity())
            |> Scene3d.withMaterial(solid("floor", Color.rgb(0.75, 0.7, 0.62))) |> Scene3d.withName("floor")

    def pillars(): Scene3d.StaticGroup =
        let stone = solid("pillar", Color.rgb(0.55, 0.58, 0.62));
        let spots = (1.5, 1.5) :: (4.0, 1.2) :: (6.5, 1.8) :: (1.8, 5.0) :: (4.2, 4.6) :: (6.2, 6.3) :: Nil;
        Scene3d.staticGroup("pillars", spots |> List.mapWithIndex((i, xz) -> {
            let (x, z) = xz;
            ("p${i}", boxAt("pillar:${i}", Vec3.v3(x - 0.3, 0.0, z - 0.3), Vec3.v3(x + 0.3, 2.2, z + 0.3), stone))
        }))

    def beam(): Scene3d.Instance3d = boxAt("beam", Vec3.v3(1.2, 2.2, 1.2), Vec3.v3(6.8, 2.5, 1.8), solid("beam", Color.rgb(0.45, 0.32, 0.22)))

    def lamps(): List[Scene3d.PointLight] =
        { position = Vec3.v3(2.8, 1.6, 3.0), color = Color.rgb(1.0, 0.8, 0.55), intensity = 1.6, range = 6.0 } ::
        { position = Vec3.v3(5.4, 1.4, 3.4), color = Color.rgb(1.0, 0.85, 0.6), intensity = 1.4, range = 5.5 } ::
        { position = Vec3.v3(3.6, 1.8, 6.6), color = Color.rgb(0.9, 0.85, 1.0), intensity = 1.2, range = 5.0 } :: Nil

    def camera(): Camera3d.Camera3d =
        { near = 0.1, far = 60.0 | Camera3d.camera(Vec3.v3(4.0, 6.5, -3.2), 0.0, 0.78, 1.0) }

    /// ベイクする元の場面（影の地図だけで描く物）。
    pub def scene(): Scene3d.Scene3dCmd =
        let base = Scene3d.scene(camera(), Vec2.v2(320.0, 180.0));
        { instances = floor() :: beam() :: Nil, groups = pillars() :: Nil, pointLights = lamps(),
          environment = { ambient = Color.rgb(0.12, 0.12, 0.16) | base#environment } | base }
            |> s -> { pointShadows = Some({ maxShadowedLights = 4 | Scene3d.pointShadowMap() }) | s }

    /// 灯り 1 本の範囲に置く、名前の無い（ベイクしていない）箱。
    def mover(): Scene3d.Instance3d =
        Scene3d.meshInstance(boxMesh(Vec3.v3(3.2, 0.0, 2.2), Vec3.v3(3.7, 0.9, 2.7)), Mat4.identity()) |> Scene3d.withMaterial(solid("mover", Color.rgb(0.8, 0.3, 0.25)))

    /// scene() をベイクして build/baked に書き、読み戻したベイクした影。
    def bakeAndLoad(): Scene3d.BakedShadows \ IO =
        let result = okOf(ShadowmaskBake.bake({ texelSize = 0.125, path = "build/baked/lamps.json", maxChannels = 6 }, scene()));
        result#report |> List.forEach(line -> println("[webgpu-v2] bakedLamps のベイク: ${line}"));
        let textures = result#images |> List.map(path -> {
            let img = ImageIO.read(new File(path));
            let (w, h) = (img.getWidth(), img.getHeight());
            unsafe { Read[Global], Write[Global] } as IO {
                let argb = Array.empty(Global, w * h);
                discard img.getRGB(0, 0, w, h, argb, 0, w);
                okOf(Texture3d.fromArgb(w, h, Array.toVector(argb)))
            }
        });
        okOf(Scene3d.Internal.Baked.parse(Files.readString(new File(result#json).toPath()), textures))

    /// 比べる場面（名前・場面）: ベイクした影で受ける場面・動く物を足した場面と、比べ相手の影の地図だけの場面。
    pub def scenes(): List[(String, Scene3d.Scene3dCmd)] \ IO =
        let b = bakeAndLoad();
        let withMover = { instances = mover() :: scene()#instances | scene() };
        ("bakedLampsMap", scene()) :: ("bakedMovingMap", withMover) ::
        ("bakedLamps", Scene3d.withBakedShadows(b, scene())) :: ("bakedMoving", Scene3d.withBakedShadows(b, withMover)) :: Nil

    /// 場面を CPU の描き手で 960 × 540 に描いて path へ書く。
    pub def writeCpu(scene: Scene3d.Scene3dCmd, path: String): Unit \ IO =
        let req: SoftRaster.RasterReq =
            { drawables = Nil, polygons = Nil, design = Vec2.v2(320.0, 180.0), scale = 3, background = Color.rgb(0.0, 0.0, 0.0), texturePath = Map.empty(),
              fontTtf = "../common/assets/Xolonium-Regular.ttf",
              fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
              outPath = "", shapeAntialias = true, textAntialias = true, scenes = { at = Vec2.zero(), clip = None, scene = scene } :: Nil, generated = Nil };
        let img: BufferedImage = SoftRaster.renderToImage(req, SoftRaster.noExtras());
        let file = new File(path);
        discard file.getParentFile().mkdirs();
        discard ImageIO.write(img, "png", file)
}
