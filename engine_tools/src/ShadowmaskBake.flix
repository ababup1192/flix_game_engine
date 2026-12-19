// ShadowmaskBake — 動かない点光源の影を CPU でベイクする（PC だけ）。場面の名前のついた置いた物の面ごとに texel を切り、CPU の描き手（SoftRaster3d）が引く点光源の影と同じ式
// （SoftRaster3d.PointShadows の地図と pointShadowLitAt。影の濃さは 1）で、灯りごとの「照らされる割合」を texel の中心で求めて絵の channel に置く。
// 遊ぶ側は Scene3d.BakedShadows.load で読み、Scene3d.withBakedShadows が同じ形から同じ並べ方（Scene3d.Internal.BakedLayout）で 2 本目の uv を作って読む。
// WhyNot: ブラウザの中でベイクしない — wasm の SoftRaster では地図を作るだけで数十秒かかる。
pub mod ShadowmaskBake {
    import java.awt.image.BufferedImage
    import java.io.File
    import java.io.FileOutputStream
    import java.io.FileWriter
    import java.lang.Exception
    import java.util.Objects
    import javax.imageio.ImageIO
    use Scene3d.Internal.BakedLayout.{Island, Placement}
    use Scene3d.{InstanceFields}

    /// ベイクの設定。texelSize = texel 1 つの world の長さ（小さいほど細かく、絵が大きい）・path = 書く JSON の道（絵はその横に「名前_番号.png」で書く）・
    /// maxChannels = 使ってよい channel の数（絵 1 枚で 3 つ・6 で 2 枚まで。足りない灯りはベイクせず、影の地図で描く）。
    pub type alias Config = { texelSize = Float64, path = String, maxChannels = Int32 }

    /// ベイクの答え。json = 書いた JSON の道・images = 書いた絵の道・report = 数の報告（1 行ずつ。ベイクしなかった物と灯りの数を含む）。
    pub type alias BakeOutput = { json = String, images = List[String], report = List[String] }

    /// 面の矩形の余白の texel。
    // WhyNot: 計画の 2 texel にしない — 読むのは mip のレベル 0 だけで、Linear で読む隣は 1 texel まで。塗り分けも隣の texel までは見ていない（灯りの channel の重なりは texel の中心で数える）。
    def margin(): Int32 = 1

    /// 絵の幅（画素）。
    def atlasWidth(): Int32 = 2048

    /// 灯りが texel に届く（同じ channel へ入れない）と見る明るさの下限。
    def influenceFloor(): Float64 = 0.02

    /// 灯りの揺らぎが一番大きい時の倍率（届くかを見る明るさに掛ける）。
    def flickerPeak(): Float64 = 1.2

    /// ベイクした絵 1 枚（RGB。1 画素は 0xRRGGBB）。
    type alias Image = { width = Int32, height = Int32, rgb = Array[Int32, Global] }

    type alias Lamp = { x = Float64, y = Float64, z = Float64, range = Float64, peak = Float64 }

    /// ベイクする置いた物 1 つ（面の並べ方まで決めた物）。
    type alias Prepared = { name = String, hash = String, world = Vector[Float64], vertices = Int32, islands = List[Island], placements = List[Placement],
                            width = Int32, height = Int32 }

    /// 面 1 つの絵の中の矩形の左上（余白を含む）。
    type alias Face = { island = Island, x = Int32, y = Int32 }

    /// 場面 scene（点光源の影つき）の動かない物をベイクし、config#path に JSON を、その横に絵を書く。
    /// scene は遊ぶ時に動く物（人・車・扉・骨つきの物・MultiMesh・影を落とすビルボード）を外した場面を渡す — 渡した物の影は全部ベイクした絵に入り、動かしても絵に残る。
    /// ベイクする物は Scene3d.Internal.Baked.isBakeable な物（名前・材質があり、骨・lightmap・自分の 2 本目の uv の無い物）。軸にそろっていない・平らでない・頂点を分け合う面の物はベイクせず報告に数える。
    /// ベイクしない静物（その物と、材質の無い物・名前の無い物）は遊ぶ時に影の地図で受け、灯りの範囲にあると動く物に数える（その灯りはベイクした物も地図を読む）ので、報告に数を出す。
    /// texelSize か maxChannels が 0 以下・名前が重なる・集まり（staticGroup）の中の材質のある物に名前が無い・灯りが 30 本を超える・絵が 4096 画素に入らない・書けない時は Err。
    pub def bake(config: Config, scene: Scene3d.Scene3dCmd): Result.Result[String, BakeOutput] \ IO =
        if (not (config#texelSize > 0.0) or config#maxChannels <= 0) Err("ShadowmaskBake: texelSize（${config#texelSize}）と maxChannels（${config#maxChannels}）は 0 より大きくする")
        else match SoftRaster3d.Internal.Shadowmask.mapsOf(scene) {
            case None                => Err("ShadowmaskBake: 場面に点光源の影（Scene3d.withPointShadows）か置いた物が無い")
            case Some((atlas, maps)) =>
                if (List.length(scene#pointLights) > 30) Err("ShadowmaskBake: 灯りが 30 本を超える（${List.length(scene#pointLights)}）")
                else match (prepareAll(config, scene), scene#pointShadows) {
                    case (Err(e), _)                    => Err(e)
                    case (Ok(_), None)                  => Err("ShadowmaskBake: 場面に点光源の影（Scene3d.withPointShadows）が無い")
                    case (Ok((prepared, skipped)), Some(m)) => bakeWith(config, scene, Scene3d.Internal.Baked.settingsOf(m), atlas, List.toVector(maps), prepared, skipped, unbakeableReportOf(scene))
                }
        }

    /// 影を落とすがベイクしない静物（材質の無い物・名前の無い物・骨つきの物）の数の報告（無ければ Nil）。
    def unbakeableReportOf(scene: Scene3d.Scene3dCmd): List[String] =
        let casting = Scene3d.instancesOf(scene) |> List.map(Scene3d.instanceFieldsOf) |> List.filter(f -> f#castShadows and not Scene3d.Internal.Baked.isBakeable(f));
        let plain = casting |> List.count(f -> Option.isEmpty(f#material));
        let unnamed = casting |> List.count(f -> Option.nonEmpty(f#material) and String.isEmpty(f#name));
        let posed = casting |> List.count(f -> Option.nonEmpty(f#material) and not String.isEmpty(f#name) and Option.nonEmpty(f#pose));
        if (plain + unnamed + posed == 0) Nil
        else ("影を落とすがベイクしない物: 材質なし ${plain}・名前なし ${unnamed}・骨つき ${posed}（遊ぶ時は動く物に数え、範囲の灯りはベイクした物も影の地図を読む）") :: Nil

    /// ベイクする物の並べ方と、面が並べられずにベイクしない物の名前。
    def prepareAll(config: Config, scene: Scene3d.Scene3dCmd): Result.Result[String, (List[Prepared], List[String])] =
        let unnamed = scene#groups |> List.flatMap(g -> Scene3d.staticGroupFieldsOf(g)#items) |> List.map(kv -> Scene3d.instanceFieldsOf(snd(kv)))
            |> List.count(f -> String.isEmpty(f#name) and Option.nonEmpty(f#material));
        let named = Scene3d.instancesOf(scene) |> List.map(Scene3d.instanceFieldsOf) |> List.filter(Scene3d.Internal.Baked.isBakeable);
        let names = named |> List.map(f -> f#name);
        if (unnamed > 0) Err("ShadowmaskBake: 集まり（staticGroup）の中の材質のある物 ${unnamed} 個に名前が無い（Scene3d.withName で場面の中で一意の名前を付ける）")
        else if (Set.size(List.toSet(names)) != List.length(names)) Err("ShadowmaskBake: 置いた物の名前が重なっている（ベイクする物の名前は 1 つの場面で一意にする）")
        else named |> List.foldLeft((acc, f) -> match acc {
            case Err(e)              => Err(e)
            case Ok((done, skipped)) => match prepare(config, f) {
                case Err(e)      => Err(e)
                case Ok(Some(q)) => Ok((q :: done, skipped))
                case Ok(None)    => Ok((done, f#name :: skipped))
            }
        }, Ok((Nil, Nil))) |> Result.map(pair -> (List.reverse(fst(pair)), List.reverse(snd(pair))))

    /// f の面の並べ方（軸にそろっていない・平らでない・頂点を分け合う面の物は None）。面の矩形が絵の幅に入らない時は Err。
    def prepare(config: Config, f: InstanceFields): Result.Result[String, Option[Prepared]] =
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        match Scene3d.Internal.BakedLayout.islandsOf(config#texelSize, positions, normals, Mesh3d.indices(f#mesh)) {
            case Err(_)      => Ok(None)
            case Ok(islands) => match Scene3d.Internal.BakedLayout.blockWidthOf(islands, margin(), atlasWidth()) {
                case Err(e)    => Err("${f#name}: ${e}")
                case Ok(width) =>
                    let (placements, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, width, margin());
                    Ok(Some({ name = f#name, hash = Mesh3d.contentHash(f#mesh), world = Mat4.asRows(f#world), vertices = Mesh3d.vertexCount(f#mesh), islands = islands,
                              placements = placements, width = width, height = height }))
            }
        }

    /// 塊を高い順に絵の幅へ段で詰めた左上（Prepared と同じ並びでなく、名前 → 左上）と、絵の高さ。
    def packBlocks(prepared: List[Prepared]): (Map[String, (Int32, Int32)], Int32) =
        let order = prepared |> Sort.sortStableBy(p -> (0 - p#height, p#name));
        let (_, rowY, rowHeight, placed) = order |> List.foldLeft((acc, p) -> {
            let (x0, y0, rowHeight0, out) = acc;
            let wrap = x0 > 0 and x0 + p#width > atlasWidth();
            let x1 = if (wrap) 0 else x0;
            let y1 = if (wrap) y0 + rowHeight0 else y0;
            let rowHeight1 = if (wrap) 0 else rowHeight0;
            (x1 + p#width, y1, Int32.max(rowHeight1, p#height), Map.insert(p#name, (x1, y1), out))
        }, (0, 0, 0, Map.empty()));
        (placed, rowY + rowHeight)

    def bakeWith(config: Config, scene: Scene3d.Scene3dCmd, settings: Scene3d.Internal.Baked.Settings, atlas: Scene3d.PointShadows.Atlas,
                 maps: Vector[SoftRaster3d.Internal.Shadowmask.LightMaps], prepared: List[Prepared], skipped: List[String], unbakeable: List[String]): Result.Result[String, BakeOutput] \ IO =
        let (origins, atlasHeight) = packBlocks(prepared);
        if (atlasHeight > 4096) Err("ShadowmaskBake: 絵の高さ ${atlasHeight} が 4096 画素に入らない — texelSize を粗くする")
        else {
            let faces = prepared |> List.flatMap(p -> {
                let (bx, by) = Map.getWithDefault(p#name, (0, 0), origins);
                List.zip(p#islands, p#placements) |> List.map(e -> { let (island, pl) = e; { island = island, x = bx + pl#x, y = by + pl#y } })
            });
            let lamps = scene#pointLights |> List.map(l -> { let c = Texture3d.srgbToLinearColor(l#color);
                { x = l#position#x, y = l#position#y, z = l#position#z, range = l#range,
                  peak = l#intensity * Float64.max(c#r, Float64.max(c#g, c#b)) * flickerPeak() }
            }) |> List.toVector;
            let masks = collectMasks(config, lamps, faces);
            let (channels, needed) = colorLights(Vector.length(lamps), masks, Int32.min(config#maxChannels, Scene3d.Internal.Baked.channelsPerTexture() * Scene3d.Internal.Baked.maxTextures()));
            let images = paint(config, atlas, maps, lamps, channels, atlasHeight, faces);
            let lights = scene#pointLights |> List.zipWithIndex |> List.map(e -> { let (k, l) = e; { position = l#position, range = l#range, channel = Vector.get(k, channels) } });
            let objects = prepared |> List.map(p -> {
                let (bx, by) = Map.getWithDefault(p#name, (0, 0), origins);
                (p#name, { x = bx, y = by, width = p#width, height = p#height, hash = p#hash, world = p#world, vertices = p#vertices })
            }) |> List.toMap;
            let (folder, base) = splitPath(config#path);
            let names = images |> List.mapWithIndex((i, _) -> "${base}_${i}.png");
            let table = { texelSize = config#texelSize, margin = margin(), atlasWidth = atlasWidth(), atlasHeight = atlasHeight, settings = settings,
                          lights = lights, objects = objects, images = names };
            let paths = names |> List.map(n -> folder + n);
            let texels = faces |> List.foldLeft((acc, f) -> acc + f#island#w * f#island#h, 0);
            let unbaked = lights |> List.filter(l -> l#channel < 0) |> List.length;
            let report = ("置いた物 ${List.length(prepared)}・面 ${List.length(faces)}・texel ${texels}（余白を含む画素 ${List.sumWith(f -> (f#island#w + 2 * margin()) * (f#island#h + 2 * margin()), faces)}）") ::
                         ("絵 ${atlasWidth()} × ${atlasHeight} を ${List.length(images)} 枚・灯り ${List.length(lights)} 本・塗り分けに要る channel ${needed}（使える ${config#maxChannels}）・ベイクしない灯り ${unbaked} 本") ::
                         (if (List.isEmpty(skipped)) Nil
                          else ("軸にそろっていない・平らでない・頂点を分け合う面でベイクしない物 ${List.length(skipped)} 個（影の地図で受け、遊ぶ時は動く物に数え、範囲の灯りはベイクした物も影の地図を読む）: ${String.intercalate(",", List.take(8, skipped))}") :: Nil) :::
                         unbakeable;
            // WhyNot: 絵と JSON を元の名前へ直に書かない — 書く途中で落ちると、新しい JSON が古い絵（大きさ・channel の違う物）を指すか、絵の片方だけが新しくなる。
            //   全部を一時の名前へ書き終えてから、絵、JSON の順に付け替える。
            let written = List.zip(paths, images) |> List.traverse(e -> writePng(partOf(fst(e)), snd(e)))
                |> Result.flatMap(_ -> writeText(partOf(config#path), Scene3d.Internal.Baked.toJson(table)))
                |> Result.flatMap(_ -> List.traverse(moveIntoPlace, List.append(paths, config#path :: Nil)));
            written |> Result.map(_ -> { json = config#path, images = paths, report = report })
        }

    /// path へ付け替える前に書く一時の名前。
    def partOf(path: String): String = path + ".part"

    /// partOf(path) を path へ付け替える（前の path は置き換える）。
    def moveIntoPlace(path: String): Result.Result[String, Unit] \ IO =
        if (new File(partOf(path)).renameTo(new File(path))) Ok(()) else Err("ShadowmaskBake: ${partOf(path)} を ${path} へ付け替えられない")

    /// 道 path の (フォルダ（末尾の / まで）, 拡張子を外したファイルの名前)。
    def splitPath(path: String): (String, String) =
        let (folder, file) = match String.indexOfRight(substr = "/", path) {
            case Some(i) => (String.takeLeft(i + 1, path), String.dropLeft(i + 1, path))
            case None    => ("", path)
        };
        let base = match String.indexOfRight(substr = ".", file) {
            case Some(i) if i > 0 => String.takeLeft(i, file)
            case _                => file
        };
        (folder, base)

    // ── 灯りの届き方と channel の塗り分け ──

    /// 面の全部の texel の中心で、届く灯り（明るさが influenceFloor 以上）の集まり（灯りの番号を bit にした数）の、重ならない一覧。
    def collectMasks(config: Config, lamps: Vector[Lamp], faces: List[Face]): Set[Int32] \ IO = region rc {
        let seen: MutSet[Int32, rc] = MutSet.empty(rc);
        faces |> List.forEach(face -> forEachTexel(config, face, (p, n) -> MutSet.add(maskAt(lamps, p, n, influenceFloor(), 0, 0, 0), seen)));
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
    def paint(config: Config, atlas: Scene3d.PointShadows.Atlas, maps: Vector[SoftRaster3d.Internal.Shadowmask.LightMaps],
              lamps: Vector[Lamp], channels: Vector[Int32], height: Int32, faces: List[Face]): List[Image] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let pages = 1 + (Vector.maximum(channels) |> Option.getWithDefault(0)) / Scene3d.Internal.Baked.channelsPerTexture();
        let images = List.range(0, pages) |> List.map(_ -> { width = atlasWidth(), height = height, rgb = Array.repeat(Global, atlasWidth() * height, 0xFFFFFF) });
        let bakedBits = Vector.range(0, Vector.length(channels)) |> Vector.foldLeft((acc, k) -> if (Vector.get(k, channels) >= 0) Int32.bitwiseOr(acc, Int32.leftShift(1, k)) else acc, 0);
        faces |> List.forEach(face -> {
            forEachTexelAt(config, face, (i, j, p, n) -> {
                let mask = Int32.bitwiseAnd(maskAt(lamps, p, n, influenceFloor(), 0, 0, 0), bakedBits);
                if (mask == 0) () else {
                    let (px, py, pz) = p;
                    let (nx, ny, nz) = n;
                    List.range(0, Vector.length(lamps)) |> List.forEach(k ->
                        if (Int32.bitwiseAnd(mask, Int32.leftShift(1, k)) == 0) ()
                        else {
                            let lit = SoftRaster3d.Internal.Shadowmask.litAt(atlas, Vector.get(k, maps), Vec3.v3(px, py, pz), Vec3.v3(nx, ny, nz), Vec3.v3(nx, ny, nz));
                            putChannel(images, Vector.get(k, channels), atlasWidth(), face#x + margin() + i, face#y + margin() + j, lit)
                        })
                }
            });
            fillMargin(images, face)
        });
        images
    }

    def forEachTexelAt(config: Config, face: Face, body: (Int32, Int32, (Float64, Float64, Float64), (Float64, Float64, Float64)) -> Unit \ ef): Unit \ ef =
        let n = Scene3d.Internal.BakedLayout.normalOf(face#island);
        List.range(0, face#island#h) |> List.forEach(j ->
            List.range(0, face#island#w) |> List.forEach(i ->
                body(i, j, Scene3d.Internal.BakedLayout.texelPointOf(config#texelSize, face#island, i, j), n)))

    /// 画素 (x, y) の channel の値 v（0..1）を置く。
    def putChannel(images: List[Image], channel: Int32, width: Int32, x: Int32, y: Int32, v: Float64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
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
    }

    /// 面の矩形の余白の画素を、縁の texel の値で埋める。
    def fillMargin(images: List[Image], face: Face): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let m = margin();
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
    }

    /// 絵を PNG（アルファなし）で path へ書く（書けなければ Err）。
    // WhyNot: ImageIO.write に File を渡さない — 開けない道では ImageIO が stderr に stack trace を出してから false を返す。
    def writePng(path: String, image: Image): Result.Result[String, Unit] \ IO =
        let img = new BufferedImage(image#width, image#height, 1i32);
        img.setRGB(0i32, 0i32, image#width, image#height, image#rgb, 0i32, image#width);
        let file = fileIn(path);
        let written = try {
            let out = new FileOutputStream(file);
            pngInto(img, out, path)
        } catch {
            case e: Exception => Err("ShadowmaskBake: ${path} を書けない（${e.getMessage()}）")
        };
        // WhyNot: 書けなかったファイルを残さない — 0 バイトか途中までの PNG が、次の読み込みで壊れた絵として読まれる。
        if (Result.isErr(written)) discard file.delete() else ();
        written

    /// img を PNG で out へ書き、例外の時も out を閉じる。
    def pngInto(img: BufferedImage, out: FileOutputStream, path: String): Result.Result[String, Unit] \ IO =
        let written = try {
            if (ImageIO.write(img, "png", out)) Ok(()) else Err("ShadowmaskBake: ${path} に PNG を書けない")
        } catch {
            case e: Exception => Err("ShadowmaskBake: ${path} を書けない（${e.getMessage()}）")
        };
        let closed = try { out.close(); Ok(()) } catch {
            case e: Exception => Err("ShadowmaskBake: ${path} を閉じられない（${e.getMessage()}）")
        };
        Result.flatMap(_ -> closed, written)

    /// 字 text を path へ書く（書けなければ Err）。
    def writeText(path: String, text: String): Result.Result[String, Unit] \ IO =
        try {
            let out = new FileWriter(fileIn(path));
            out.write(text);
            out.close();
            Ok(())
        } catch {
            case e: Exception => Err("ShadowmaskBake: ${path} を書けない（${e.getMessage()}）")
        }

    /// path の File（フォルダが無ければ作る）。
    def fileIn(path: String): File \ IO =
        let file = new File(path);
        let parent = file.getParentFile();
        if (not Objects.isNull(parent)) discard parent.mkdirs() else ();
        file
}
