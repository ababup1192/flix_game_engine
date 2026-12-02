// ShadowmaskBake — 動かない点光源の影を CPU でベイクする（PC だけ）。場面の名前のついた置いた物の面ごとに texel を切り、CPU の描き手（SoftRaster3d）が引く点光源の影と同じ式
// （SoftRaster3d.PointShadows の地図と pointShadowLitAt。影の濃さは 1）で、灯りごとの「照らされる割合」を texel の中心で求めて絵の channel に置く。
// 遊ぶ側は Scene3d.withBakedShadows が、同じ形から同じ並べ方（Scene3d.Internal.BakedLayout）で 2 本目の uv を作って読む。
// WhyNot: ブラウザの中でベイクしない — wasm の SoftRaster では地図を作るだけで数十秒かかる。
pub mod ShadowmaskBake {
    import java.awt.image.BufferedImage
    import java.io.File
    import java.util.Objects
    import javax.imageio.ImageIO
    use Scene3d.Internal.BakedLayout.{Island, Placement}
    use Scene3d.{InstanceFields}

    /// texelSize = texel 1 つの world の長さ・margin = 面の矩形の余白の texel・atlasWidth = 絵の幅（画素）・maxChannels = 使ってよい channel の数（絵 1 枚で 3 つ）・
    /// influenceFloor と flickerPeak = 灯りが texel に届く（同じ channel へ入れない）と見る明るさの下限と、揺らぎが一番大きい時の倍率。
    pub type alias Config = { texelSize = Float64, margin = Int32, atlasWidth = Int32, maxChannels = Int32, influenceFloor = Float64, flickerPeak = Float64 }

    pub def defaultConfig(): Config = { texelSize = 0.25, margin = 1, atlasWidth = 2048, maxChannels = 6, influenceFloor = 0.02, flickerPeak = 1.2 }

    /// ベイクした絵 1 枚（RGB。1 画素は 0xRRGGBB）。
    pub type alias Image = { width = Int32, height = Int32, rgb = Array[Int32, Static] }

    /// baked = ベイクした影（絵は textures に入れていない。toJson の字と images の PNG を素材に置く）・images = 絵・report = 数の報告（1 行ずつ）。
    pub type alias BakeResult = { baked = Scene3d.Internal.Baked.Data, images = List[Image], report = List[String] }

    type alias Lamp = { x = Float64, y = Float64, z = Float64, range = Float64, peak = Float64 }

    /// ベイクする置いた物 1 つ（面の並べ方まで決めた物）。
    type alias Prepared = { name = String, hash = String, world = Vector[Float64], vertices = Int32, islands = List[Island], placements = List[Placement],
                            width = Int32, height = Int32 }

    /// 面 1 つの絵の中の矩形の左上（余白を含む）。
    type alias Face = { island = Island, x = Int32, y = Int32 }

    /// 場面 scene（点光源の影つき）の、名前のついた置いた物をベイクする。軸にそろっていない面・名前の重なり・灯りが 30 本を超える・絵が 4096 画素に入らない時は Err。
    pub def bake(config: Config, scene: Scene3d.Scene3dCmd): Result[String, BakeResult] \ IO =
        match SoftRaster3d.PointShadows.bakeMapsOf(scene) {
            case None                => Err("ShadowmaskBake: 場面に点光源の影（Scene3d.withPointShadows）か置いた物が無い")
            case Some((atlas, maps)) =>
                if (List.length(scene#pointLights) > 30) Err("ShadowmaskBake: 灯りが 30 本を超える（${List.length(scene#pointLights)}）")
                else match prepareAll(config, scene) {
                    case Err(e)       => Err(e)
                    case Ok(prepared) => bakeWith(config, scene, atlas, List.toVector(maps), prepared)
                }
        }

    def prepareAll(config: Config, scene: Scene3d.Scene3dCmd): Result[String, List[Prepared]] =
        let named = Scene3d.instancesOf(scene) |> List.map(Scene3d.instanceFieldsOf)
            |> List.filter(f -> not String.isEmpty(f#name) and Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap));
        let names = named |> List.map(f -> f#name);
        if (Set.size(List.toSet(names)) != List.length(names)) Err("ShadowmaskBake: 置いた物の名前が重なっている（ベイクする物の名前は 1 つの場面で一意にする）")
        else named |> List.foldLeft((acc, f) -> match acc {
            case Err(e)   => Err(e)
            case Ok(done) => prepare(config, f) |> Result.map(p -> p :: done)
        }, Ok(Nil)) |> Result.map(List.reverse)

    def prepare(config: Config, f: InstanceFields): Result[String, Prepared] =
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        match Scene3d.Internal.BakedLayout.islandsOf(config#texelSize, positions, normals, Mesh3d.indices(f#mesh)) {
            case Err(e)      => Err("${f#name}: ${e}")
            case Ok(islands) => match Scene3d.Internal.BakedLayout.blockWidthOf(islands, config#margin, config#atlasWidth) {
                case Err(e)    => Err("${f#name}: ${e}")
                case Ok(width) =>
                    let (placements, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, width, config#margin);
                    Ok({ name = f#name, hash = Mesh3d.contentHash(f#mesh), world = Mat4.asRows(f#world), vertices = Mesh3d.vertexCount(f#mesh), islands = islands,
                         placements = placements, width = width, height = height })
            }
        }

    /// 塊を高い順に絵の幅へ段で詰めた左上（Prepared と同じ並びでなく、名前 → 左上）と、絵の高さ。
    def packBlocks(config: Config, prepared: List[Prepared]): (Map[String, (Int32, Int32)], Int32) =
        let order = prepared |> Sort.sortStableBy(p -> (0 - p#height, p#name));
        let (_, rowY, rowHeight, placed) = order |> List.foldLeft((acc, p) -> {
            let (x0, y0, rowHeight0, out) = acc;
            let wrap = x0 > 0 and x0 + p#width > config#atlasWidth;
            let x1 = if (wrap) 0 else x0;
            let y1 = if (wrap) y0 + rowHeight0 else y0;
            let rowHeight1 = if (wrap) 0 else rowHeight0;
            (x1 + p#width, y1, Int32.max(rowHeight1, p#height), Map.insert(p#name, (x1, y1), out))
        }, (0, 0, 0, Map.empty()));
        (placed, rowY + rowHeight)

    def bakeWith(config: Config, scene: Scene3d.Scene3dCmd, atlas: Scene3d.PointShadows.Atlas,
                 maps: Vector[(Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])], prepared: List[Prepared]): Result[String, BakeResult] \ IO =
        let (origins, atlasHeight) = packBlocks(config, prepared);
        if (atlasHeight > 4096) Err("ShadowmaskBake: 絵の高さ ${atlasHeight} が 4096 画素に入らない — texelSize を粗くする")
        else {
            let faces = prepared |> List.flatMap(p -> {
                let (bx, by) = Map.getWithDefault(p#name, (0, 0), origins);
                List.zip(p#islands, p#placements) |> List.map(e -> { let (island, pl) = e; { island = island, x = bx + pl#x, y = by + pl#y } })
            });
            let lamps = scene#pointLights |> List.map(l -> { let c = Texture3d.srgbToLinearColor(l#color);
                { x = l#position#x, y = l#position#y, z = l#position#z, range = l#range,
                  peak = l#intensity * Float64.max(c#r, Float64.max(c#g, c#b)) * config#flickerPeak }
            }) |> List.toVector;
            let masks = collectMasks(config, lamps, faces);
            let (channels, needed) = colorLights(Vector.length(lamps), masks, config#maxChannels);
            let images = paint(config, atlas, maps, lamps, channels, atlasHeight, faces);
            let lights = scene#pointLights |> List.zipWithIndex |> List.map(e -> { let (k, l) = e; { position = l#position, channel = Vector.get(k, channels) } });
            let objects = prepared |> List.map(p -> {
                let (bx, by) = Map.getWithDefault(p#name, (0, 0), origins);
                (p#name, { x = bx, y = by, width = p#width, height = p#height, hash = p#hash, world = p#world, vertices = p#vertices })
            }) |> List.toMap;
            let baked = { uid = "", texelSize = config#texelSize, margin = config#margin, atlasWidth = config#atlasWidth, atlasHeight = atlasHeight, lights = lights, objects = objects,
                          textures = Nil, cache = unsafe IO { IdentityCache.fresh() } };
            let texels = faces |> List.foldLeft((acc, f) -> acc + f#island#w * f#island#h, 0);
            let unbaked = lights |> List.filter(l -> l#channel < 0) |> List.length;
            let report = ("置いた物 ${List.length(prepared)}・面 ${List.length(faces)}・texel ${texels}（余白を含む画素 ${List.sumWith(f -> (f#island#w + 2 * config#margin) * (f#island#h + 2 * config#margin), faces)}）") ::
                         ("絵 ${config#atlasWidth} × ${atlasHeight} を ${List.length(images)} 枚・灯り ${List.length(lights)} 本・塗り分けに要る channel ${needed}（使える ${config#maxChannels}）・ベイクしない灯り ${unbaked} 本") :: Nil;
            Ok({ baked = baked, images = images, report = report })
        }

    // ── 灯りの届き方と channel の塗り分け ──

    /// 面の全部の texel の中心で、届く灯り（明るさが influenceFloor 以上）の集まり（灯りの番号を bit にした数）の、重ならない一覧。
    def collectMasks(config: Config, lamps: Vector[Lamp], faces: List[Face]): Set[Int32] \ IO = region rc {
        let seen: MutSet[Int32, rc] = MutSet.empty(rc);
        faces |> List.forEach(face -> forEachTexel(config, face, (p, n) -> MutSet.add(maskAt(lamps, p, n, config#influenceFloor, 0, 0, 0), seen)));
        MutSet.toList(seen) |> List.toSet
    }

    /// 面 face の texel の中心の点 p と法線 n ごとに body を呼ぶ。
    def forEachTexel(config: Config, face: Face, body: ((Float64, Float64, Float64), (Float64, Float64, Float64)) -> Unit \ ef): Unit \ ef =
        let n = Scene3d.Internal.BakedLayout.normalOf(face#island);
        List.range(0, face#island#h) |> List.forEach(j ->
            List.range(0, face#island#w) |> List.forEach(i ->
                body(Scene3d.Internal.BakedLayout.texelPointOf(config#texelSize, face#island, i, j), n)))

    /// 点 p・法線 n に届く灯り（明るさ = 落ち方 × 向き × 一番明るい時の強さ が eps 以上）の bit の集まり。k 番目から数える。
    def maskAt(lamps: Vector[Lamp], p: (Float64, Float64, Float64), n: (Float64, Float64, Float64), eps: Float64, k: Int32, acc: Int32, unused: Int32): Int32 =
        if (k >= Vector.length(lamps)) acc
        else {
            let (px, py, pz) = p;
            let (nx, ny, nz) = n;
            let l = Vector.get(k, lamps);
            let (tx, ty, tz) = (l#x - px, l#y - py, l#z - pz);
            let d2 = tx * tx + ty * ty + tz * tz;
            let facing = nx * tx + ny * ty + nz * tz;
            let reach = d2 < l#range * l#range and facing > 0.0;
            let falloff = 1.0 - d2 / (l#range * l#range);
            let bright = falloff * falloff * (facing / Float64.max(Num.sqrt(d2), 1.0e-9)) * l#peak;
            maskAt(lamps, p, n, eps, k + 1, if (reach and bright >= eps) Int32.bitwiseOr(acc, Int32.leftShift(1, k)) else acc, unused)
        }

    def bitCount(x: Int32, acc: Int32): Int32 = if (x == 0) acc else bitCount(Int32.rightShift(x, 1), acc + Int32.bitwiseAnd(x, 1))

    /// 同じ texel に届く灯りの組を別の channel にする、貪欲な塗り分け（隣の多い灯りから）。返すのは灯りごとの channel（届かない灯り・channel が足りない灯りは −1）と、足りなくても数えた必要な channel の数。
    def colorLights(count: Int32, masks: Set[Int32], limit: Int32): (Vector[Int32], Int32) =
        let reached = masks |> Set.foldLeft((acc, m) -> Int32.bitwiseOr(acc, m), 0);
        let neighbors = (k: Int32) -> masks |> Set.foldLeft((acc, m) ->
            if (Int32.bitwiseAnd(m, Int32.leftShift(1, k)) != 0) Int32.bitwiseOr(acc, Int32.bitwiseAnd(m, Int32.bitwiseNot(Int32.leftShift(1, k)))) else acc, 0);
        let adjacency = Vector.range(0, count) |> Vector.map(neighbors);
        let order = List.range(0, count) |> List.filter(k -> Int32.bitwiseAnd(reached, Int32.leftShift(1, k)) != 0)
            |> Sort.sortStableBy(k -> (0 - bitCount(Vector.get(k, adjacency), 0), k));
        let assigned: Map[Int32, Int32] = order |> List.foldLeft((acc, k) -> {
            let taken = List.range(0, count) |> List.filter(o -> Int32.bitwiseAnd(Vector.get(k, adjacency), Int32.leftShift(1, o)) != 0)
                |> List.filterMap(o -> Map.get(o, acc));
            Map.insert(k, firstFree(taken, 0), acc)
        }, Map.empty());
        let needed = (Map.valuesOf(assigned) |> List.maximum |> Option.getWithDefault(-1)) + 1;
        (Vector.range(0, count) |> Vector.map(k -> match Map.get(k, assigned) { case Some(c) => if (c < limit) c else -1 case None => -1 }), needed)

    def firstFree(taken: List[Int32], c: Int32): Int32 = if (List.memberOf(c, taken)) firstFree(taken, c + 1) else c

    // ── 絵に置く ──

    /// 絵に値を置く。channel c の値は、その texel に届く灯りのうち channel が c の灯りの影の割合（どれも届かなければ 1）。
    def paint(config: Config, atlas: Scene3d.PointShadows.Atlas, maps: Vector[(Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])],
              lamps: Vector[Lamp], channels: Vector[Int32], height: Int32, faces: List[Face]): List[Image] \ IO =
        let pages = 1 + (Vector.maximum(channels) |> Option.getWithDefault(0)) / Scene3d.Internal.Baked.channelsPerTexture();
        let images = List.range(0, pages) |> List.map(_ -> { width = config#atlasWidth, height = height, rgb = Array.repeat(Static, config#atlasWidth * height, 0xFFFFFF) });
        let bakedBits = Vector.range(0, Vector.length(channels)) |> Vector.foldLeft((acc, k) -> if (Vector.get(k, channels) >= 0) Int32.bitwiseOr(acc, Int32.leftShift(1, k)) else acc, 0);
        faces |> List.forEach(face -> {
            forEachTexelAt(config, face, (i, j, p, n) -> {
                let mask = Int32.bitwiseAnd(maskAt(lamps, p, n, config#influenceFloor, 0, 0, 0), bakedBits);
                if (mask == 0) () else {
                    let (px, py, pz) = p;
                    let (nx, ny, nz) = n;
                    List.range(0, Vector.length(lamps)) |> List.forEach(k ->
                        if (Int32.bitwiseAnd(mask, Int32.leftShift(1, k)) == 0) ()
                        else {
                            let lit = SoftRaster3d.PointShadows.bakedLitAt(atlas, Vector.get(k, maps), Vec3.v3(px, py, pz), Vec3.v3(nx, ny, nz), Vec3.v3(nx, ny, nz));
                            putChannel(images, Vector.get(k, channels), config#atlasWidth, face#x + config#margin + i, face#y + config#margin + j, lit)
                        })
                }
            });
            fillMargin(config, images, face)
        });
        images

    def forEachTexelAt(config: Config, face: Face, body: (Int32, Int32, (Float64, Float64, Float64), (Float64, Float64, Float64)) -> Unit \ ef): Unit \ ef =
        let n = Scene3d.Internal.BakedLayout.normalOf(face#island);
        List.range(0, face#island#h) |> List.forEach(j ->
            List.range(0, face#island#w) |> List.forEach(i ->
                body(i, j, Scene3d.Internal.BakedLayout.texelPointOf(config#texelSize, face#island, i, j), n)))

    /// 画素 (x, y) の channel の値 v（0..1）を置く。
    def putChannel(images: List[Image], channel: Int32, width: Int32, x: Int32, y: Int32, v: Float64): Unit \ IO =
        let per = Scene3d.Internal.Baked.channelsPerTexture();
        match List.nth(channel / per, images) {
            case None        => ()
            case Some(image) =>
                let at = y * width + x;
                let byte = Int32.max(0, Int32.min(255, Float64.truncateToInt32(Float64.round(v * 255.0))));
                let shift = 8 * (2 - Int32.remainder(channel, per));
                let old = Array.get(at, image#rgb);
                Array.put(Int32.bitwiseOr(Int32.bitwiseAnd(old, Int32.bitwiseNot(Int32.leftShift(255, shift))), Int32.leftShift(byte, shift)), at, image#rgb)
        }

    /// 面の矩形の余白の画素を、縁の texel の値で埋める。
    def fillMargin(config: Config, images: List[Image], face: Face): Unit \ IO =
        let m = config#margin;
        let w = face#island#w;
        let h = face#island#h;
        List.range(0, h + 2 * m) |> List.forEach(ry ->
            List.range(0, w + 2 * m) |> List.forEach(rx -> {
                let inside = rx >= m and rx < m + w and ry >= m and ry < m + h;
                if (inside) () else {
                    let cx = Int32.max(m, Int32.min(m + w - 1, rx));
                    let cy = Int32.max(m, Int32.min(m + h - 1, ry));
                    images |> List.forEach(image -> Array.put(Array.get((face#y + cy) * image#width + face#x + cx, image#rgb), (face#y + ry) * image#width + face#x + rx, image#rgb))
                }
            }))

    /// 絵を PNG（アルファなし）で path へ書く。
    pub def writePng(path: String, image: Image): Unit \ IO =
        let img = new BufferedImage(image#width, image#height, 1i32);
        img.setRGB(0i32, 0i32, image#width, image#height, image#rgb, 0i32, image#width);
        let file = new File(path);
        let parent = file.getParentFile();
        if (not Objects.isNull(parent)) discard parent.mkdirs() else ();
        discard ImageIO.write(img, "png", file)
}
