// Scene3d.Internal.Baked — ベイクした影（Scene3d.BakedShadows）の中身と、JSON・置いた物へ当てる所・コマごとの灯りの枠の表。
// 動かない点光源の影を前もって texel にベイクしておき、ベイクした物は影の地図を読まずに受ける。ベイクする側は engine_tools の ShadowmaskBake。並べ方は Scene3d.Internal.BakedLayout。

pub mod Scene3d.Internal.Baked {
    import java.math.{BigDecimal => JBigDecimal}
    import java.lang.Object
    use Scene3d.{Instance3d, InstanceData, InstanceFields, Scene3dCmd, StaticGroup, StaticGroupData, instanceFieldsOf, staticGroupFieldsOf}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JString, JNumber}

    /// 灯り 1 本。channel = 絵の中の位置（0〜 = 絵 (channel / 3) 枚目の r・g・b のどれか・−1 = ベイクしていない）。
    pub type alias Light = { position = Vec3.Vec3, channel = Int32 }

    /// ベイクした置いた物 1 つの控え。x・y・width・height = 絵の中の塊の矩形（画素）・hash = 形の中身の鍵（Mesh3d.contentHash）・
    /// world = 置いた時の world の行列（Mat4.asRows）・vertices = 頂点の数。この 3 つが今の置いた物と合わなければ、ベイクした物としては使わない。
    pub type alias BakedObject = { x = Int32, y = Int32, width = Int32, height = Int32, hash = String, world = Vector[Float64], vertices = Int32 }

    /// ベイクした時の点光源の影の地図の設定（settingsOf）。tileSize と pcfRadius は縮めた後の値・bias と normalBias は PointShadowMap の値（0 未満は 0）。
    // WhyNot: strength を入れない — ベイクした値は濃さ 1 で求め、描く時に灯りの枠の strength を掛けるので、濃さを変えてもベイクし直さなくてよい。
    pub type alias Settings = { tileSize = Int32, pcfRadius = Int32, bias = Float64, normalBias = Float64 }

    /// ベイクした影の全部。uid = 中身の鍵・texelSize = texel 1 つの world の長さ・margin = 面の矩形の余白の texel・atlasWidth と atlasHeight = 絵の画素・
    /// settings = ベイクした時の影の地図の設定・lights = 灯りと channel・objects = 置いた物の名前 → 控え・images = 絵のファイルの名前（JSON と同じフォルダ・先頭から）・
    /// textures = 絵（RGB が灯り 3 本分の「照らされる割合」・α は 1）・cache = 置いた物の形と集まりの参照 → 2 本目の uv をつけた物（毎コマ引き直さない）・
    /// frames = 集まりの参照 → その集まりの動く物と地図を読む物（frameOf が毎コマ引き直さない）。
    pub type alias Data = { uid = String, texelSize = Float64, margin = Int32, atlasWidth = Int32, atlasHeight = Int32, settings = Settings, lights = List[Light],
                            objects = Map[String, BakedObject], images = List[String], textures = List[Texture3d.Texture3d],
                            cache = IdentityCache.IdentityCache, frames = IdentityCache.IdentityCache }

    /// 絵 1 枚が持つ channel の数（RGB。α は前乗算で値が変わる読み込みの道があるので使わない）。
    pub def channelsPerTexture(): Int32 = 3

    /// ベイクした物が使える絵の枚数の上限（場面の group 0 の絵の数）。
    pub def maxTextures(): Int32 = 2

    /// JSON の版（版の違う JSON は読まない — ベイクし直す）。
    def version(): Int32 = 2

    /// 点光源の影の設定 m で描く地図の、ベイクした影と比べる値。
    pub def settingsOf(m: Scene3d.PointShadowMap): Settings =
        let tile = Scene3d.Internal.PointLights.shadowTileOf(m);
        { tileSize = tile#size, pcfRadius = tile#pcf, bias = Float64.max(0.0, m#bias), normalBias = Float64.max(0.0, m#normalBias) }

    /// 場面 scene の点光源の影の地図が、d をベイクした時と同じ設定か（点光源の影の無い場面は偽）。
    pub def isSameSettings(d: Data, scene: Scene3dCmd): Bool = match scene#pointShadows {
        case None    => false
        case Some(m) =>
            let now = settingsOf(m);
            let was = d#settings;
            now#tileSize == was#tileSize and now#pcfRadius == was#pcfRadius and Float64.abs(now#bias - was#bias) < 1.0e-9 and Float64.abs(now#normalBias - was#normalBias) < 1.0e-9
    }

    // ── JSON ──

    def number(v: Float64): Json = JNumber(JBigDecimal.valueOf(v))

    def integer(v: Int32): Json = JNumber(JBigDecimal.valueOf(Int32.toInt64(v)))

    /// d の JSON（絵と控えは含めない。絵は images の名前の PNG で別に持つ）。
    pub def toJson(d: Data): String =
        let lights = d#lights |> List.map(l -> JObject(Map#{ "x" => number(l#position#x), "y" => number(l#position#y), "z" => number(l#position#z), "channel" => integer(l#channel) })) |> List.toVector;
        let objects = d#objects |> Map.mapWithKey((_, o) -> JObject(Map#{ "x" => integer(o#x), "y" => integer(o#y), "width" => integer(o#width), "height" => integer(o#height),
                                                                         "hash" => JString(o#hash), "vertices" => integer(o#vertices),
                                                                         "world" => JArray(o#world |> Vector.map(number)) }));
        let st = d#settings;
        let settings = JObject(Map#{ "tileSize" => integer(st#tileSize), "pcfRadius" => integer(st#pcfRadius), "bias" => number(st#bias), "normalBias" => number(st#normalBias) });
        let obj = JObject(Map#{ "version" => integer(version()), "texelSize" => number(d#texelSize), "margin" => integer(d#margin),
                                "atlasWidth" => integer(d#atlasWidth), "atlasHeight" => integer(d#atlasHeight), "settings" => settings,
                                "images" => JArray(d#images |> List.map(JString) |> List.toVector),
                                "lights" => JArray(lights), "objects" => JObject(objects) });
        Util.Json.toPrettyString(2, obj) + "\n"

    def numberOf(key: String, m: Map[String, Json]): Option[Float64] = match Map.get(key, m) {
        case Some(JNumber(n)) => BigDecimal.tryToFloat64(n)
        case _                => None
    }

    def intOf(key: String, m: Map[String, Json]): Option[Int32] = numberOf(key, m) |> Option.flatMap(x -> Float64.tryToInt32(Float64.round(x)))

    def lightOf(j: Json): Option[Light] = match j {
        case JObject(m) => forM (x <- numberOf("x", m); y <- numberOf("y", m); z <- numberOf("z", m); c <- intOf("channel", m)) yield { position = Vec3.v3(x, y, z), channel = c }
        case _          => None
    }

    def worldOf(j: Json): Option[Vector[Float64]] = match j {
        case JArray(xs) => if (Vector.length(xs) == 16) Vector.toList(xs) |> List.traverse(x -> match x { case JNumber(n) => BigDecimal.tryToFloat64(n) case _ => None }) |> Option.map(List.toVector) else None
        case _          => None
    }

    def objectOf(j: Json): Option[BakedObject] = match j {
        case JObject(m) =>
            forM (x <- intOf("x", m); y <- intOf("y", m); w <- intOf("width", m); h <- intOf("height", m); n <- intOf("vertices", m);
                  hash <- (match Map.get("hash", m) { case Some(JString(s)) => Some(s) case _ => None });
                  world <- Map.get("world", m) |> Option.flatMap(worldOf))
            yield { x = x, y = y, width = w, height = h, hash = hash, world = world, vertices = n }
        case _ => None
    }

    def settingsOfJson(j: Option[Json]): Option[Settings] = match j {
        case Some(JObject(m)) =>
            forM (size <- intOf("tileSize", m); pcf <- intOf("pcfRadius", m); bias <- numberOf("bias", m); normalBias <- numberOf("normalBias", m))
            yield { tileSize = size, pcfRadius = pcf, bias = bias, normalBias = normalBias }
        case _ => None
    }

    def namesOf(j: Option[Json]): List[String] = match j {
        case Some(JArray(xs)) => Vector.toList(xs) |> List.filterMap(x -> match x { case JString(s) => Some(s) case _ => None })
        case _                => Nil
    }

    /// toJson の字 text の絵のファイルの名前（JSON と同じフォルダ・先頭から。読めない字は Nil）。
    pub def imagesOf(text: String): List[String] = match Util.Json.parse(text) {
        case Ok(JObject(m)) => namesOf(Map.get("images", m))
        case _              => Nil
    }

    /// toJson の字 text と絵 textures（images の順）からベイクした影を読む。形が合わない・絵の数が足りない・版が違えば Err。
    pub def parse(text: String, textures: List[Texture3d.Texture3d]): Result[String, Data] \ IO = match Util.Json.parse(text) {
        case Ok(JObject(m)) =>
            let lights = match Map.get("lights", m) { case Some(JArray(xs)) => Vector.toList(xs) |> List.filterMap(lightOf) case _ => Nil };
            let objects = match Map.get("objects", m) {
                case Some(JObject(os)) => os |> Map.toList |> List.filterMap(kv -> objectOf(snd(kv)) |> Option.map(o -> (fst(kv), o))) |> List.toMap
                case _                 => Map.empty()
            };
            let uid = ContentHash.toHex(ContentHash.mixString(text, ContentHash.start()));
            let header = forM (v <- intOf("version", m); texel <- numberOf("texelSize", m); margin <- intOf("margin", m); aw <- intOf("atlasWidth", m); ah <- intOf("atlasHeight", m);
                               st <- settingsOfJson(Map.get("settings", m))) yield (v, texel, margin, aw, ah, st);
            match header {
                case None => Err("ベイクした影の JSON に version・texelSize・margin・atlasWidth・atlasHeight・settings が無い（ベイクし直す）")
                case Some((v, texel, margin, aw, ah, st)) =>
                    let needed = List.maximum(lights |> List.map(l -> l#channel)) |> Option.filter(c -> c >= 0) |> Option.map(c -> c / channelsPerTexture() + 1) |> Option.getWithDefault(0);
                    if (v != version()) Err("ベイクした影の JSON の版 ${v} は読めない（${version()} の版でベイクし直す）")
                    else if (List.length(textures) < needed) Err("ベイクした影の絵が足りない（灯りの channel は ${needed} 枚を要るが ${List.length(textures)} 枚）")
                    else Ok({ uid = uid, texelSize = texel, margin = margin, atlasWidth = aw, atlasHeight = ah, settings = st, lights = lights, objects = objects,
                              images = namesOf(Map.get("images", m)), textures = textures, cache = IdentityCache.fresh(), frames = IdentityCache.fresh() })
            }
        case Ok(_)  => Err("ベイクした影の JSON の頭がオブジェクトでない")
        case Err(e) => Err("ベイクした影の JSON が読めない（${e}）")
    }

    // ── 灯り ──

    /// 位置 position の灯りの channel（ベイクした灯りでなければ −1）。
    pub def channelOf(d: Data, position: Vec3.Vec3): Int32 =
        d#lights |> List.find(l -> Vec3.distanceSquared(l#position, position) < 1.0e-6) |> Option.map(l -> l#channel) |> Option.getWithDefault(-1)

    // ── 置いた物 ──

    /// ベイクできる置いた物か（名前・材質があり、骨と lightmap と自分の 2 本目の uv を持たない）。ベイクする道具も同じ物だけをベイクする。
    // WhyNot: 材質の無い物をベイクしない — 頂点の色のプログラムは 2 本目の uv を読まず、ベイクした値で受けられない（影の地図で受ける）。
    pub def isBakeable(f: InstanceFields): Bool =
        not String.isEmpty(f#name) and Option.nonEmpty(f#material) and Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap) and Option.isEmpty(Mesh3d.uvs2(f#mesh))

    /// 置いた物 f の形が、d のベイクした物の控えと合うか（名前・頂点の数・形の中身・world）。
    def objectFor(d: Data, f: InstanceFields): Option[BakedObject] =
        if (not isBakeable(f)) None
        else Map.get(f#name, d#objects) |> Option.filter(o -> o#vertices == Mesh3d.vertexCount(f#mesh) and o#hash == Mesh3d.contentHash(f#mesh) and o#world == Mat4.asRows(f#world))

    /// 置いた物 f の形に 2 本目の uv（ベイクした絵の中の位置）とベイクした影の目印をつけた形（ベイクした物でない・並べ方が控えと合わない時は None）。
    pub def bakedMeshOf(d: Data, f: InstanceFields): Option[Mesh3d.Mesh3d] =
        objectFor(d, f) |> Option.flatMap(o -> {
            let key = unchecked_cast(f#mesh as Object);
            let cached = unsafe IO { IdentityCache.lookup(d#cache, key) };
            match cached |> Option.map(c -> unchecked_cast(c as (String, Option[Mesh3d.Mesh3d]))) |> Option.filter(c -> fst(c) == f#name) {
                case Some((_, m)) => m
                case None         =>
                    let made = layoutMesh(d, o, f);
                    // WhyNot: put を値の捨てられる文にしない — 純粋と見える unsafe の文は消され、控えへ入らず毎コマ並べ直す。控えた値を返す。
                    unsafe IO { IdentityCache.put(d#cache, key, unchecked_cast((f#name, made) as Object)); made }
            }
        })

    def layoutMesh(d: Data, o: BakedObject, f: InstanceFields): Option[Mesh3d.Mesh3d] =
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        match Scene3d.Internal.BakedLayout.islandsOf(d#texelSize, positions, normals, Mesh3d.indices(f#mesh)) {
            case Err(_)      => None
            case Ok(islands) =>
                let (placements, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, o#width, d#margin);
                if (height != o#height) None
                else {
                    let uvs = Scene3d.Internal.BakedLayout.uv2Of(Mesh3d.vertexCount(f#mesh), positions, islands, placements, (o#x, o#y), (d#atlasWidth, d#atlasHeight), d#texelSize, d#margin);
                    Mesh3d.Internal.withShadowmaskUvs(d#uid, uvs, f#mesh) |> Result.toOption
                }
        }

    def applyToInstance(d: Data, i: Instance3d): Instance3d =
        let f = instanceFieldsOf(i);
        match bakedMeshOf(d, f) {
            case Some(m) => InstanceData.InstanceData({ mesh = m | f })
            case None    => i
        }

    /// 集まりの中のベイクできる物が 1 つでもベイクした影の目印をまだ持たないか。
    def needsBaking(d: Data, g: StaticGroup): Bool =
        staticGroupFieldsOf(g)#items |> List.exists(kv -> Option.nonEmpty(objectFor(d, instanceFieldsOf(snd(kv)))))

    // WhyNot: 集まりを毎コマ作り直さない — 集まりの値が毎コマ替わると、描き手が持ち越した行と影の面の鍵が外れ、毎コマ作り直して影の面も描き直す。元の集まりの参照で引いて同じ値を返す。
    def applyToGroup(d: Data, g: StaticGroup): StaticGroup =
        let key = unchecked_cast(g as Object);
        match unsafe IO { IdentityCache.lookup(d#cache, key) } {
            case Some(found) => unchecked_cast(found as StaticGroup)
            case None =>
                let made = if (not needsBaking(d, g)) g
                           else {
                               let r = staticGroupFieldsOf(g);
                               StaticGroupData.StaticGroupData({ items = r#items |> List.map(kv -> (fst(kv), applyToInstance(d, snd(kv)))) | r })
                           };
                unsafe IO { IdentityCache.put(d#cache, key, unchecked_cast(made as Object)); made }
        }

    /// 場面 scene の置いた物（instances と集まりの中）のうちベイクした物の形へ 2 本目の uv と目印を付け、ベイクした影の絵を場面の textures に足し、場面にベイクした影を付ける。
    /// 影の地図の設定がベイクした時と違う場面は、どの物にも付けない（全部の物が影の地図で受ける。warningsOf が 1 回知らせる）。
    pub def applyTo(d: Data, scene: Scene3dCmd): Scene3dCmd =
        let have = scene#textures |> List.map(Texture3d.name) |> List.toSet;
        let extra = d#textures |> List.filter(t -> not Set.memberOf(Texture3d.name(t), have));
        let marked = { textures = List.append(scene#textures, extra), bakedShadows = Some(d) | scene };
        if (not isSameSettings(d, scene)) marked
        else { instances = scene#instances |> List.map(i -> applyToInstance(d, i)), groups = scene#groups |> List.map(g -> applyToGroup(d, g)) | marked }

    /// 置いた物がベイクした物として描かれるか（ベイクした影の目印を持ち、材質があり、lightmap と骨を持たない）。
    pub def isBakedFields(f: InstanceFields): Bool =
        Option.nonEmpty(Mesh3d.Internal.shadowmaskOf(f#mesh)) and Option.nonEmpty(f#material) and Option.isEmpty(f#lightmap) and Option.isEmpty(f#pose)

    // ── コマごとの灯りの枠 ──

    /// 場面のベイクしていない物。movers = 点光源の影の地図に描かれ、ベイクした物でない物（名前と world の箱。影を落とすビルボードと MultiMesh を含む）・
    /// readers = 影の地図を読むがベイクした物でも影を落とす物でもない物の箱（影を落とさない置いた物とビルボード）・stale = 名前は控えにあるのに形か world が合わない物の名前・
    /// fits = 影の地図の設定がベイクした時と同じか。
    pub type alias Frame = { movers = List[(String, Mesh3d.Bounds)], readers = List[Mesh3d.Bounds], stale = List[String], fits = Bool }

    /// 灯りの枠 1 つ（点光源の番号 pointIndex の物）。channel = ベイクした絵の channel（−1 はベイクしていない）・moving = 灯りの範囲に動く物があるか
    /// （ベイクした物も地図を読んで暗い方を使う）・readsMap = だれかがこの灯りの地図を読むか（偽なら地図に何も描かない）・movers = 範囲に入った動く物の名前。
    pub type alias Slot = { channel = Int32, moving = Bool, readsMap = Bool, movers = List[String] }

    /// ベイクした影を読まない枠。
    pub def unbakedSlot(): Slot = { channel = -1, moving = false, readsMap = true, movers = Nil }

    /// 場面 scene（applyTo の後）のベイクしていない物（集まりの分は集まりの参照で控える）。
    // WhyNot: Scene3d.instancesOf で集まりと MultiMesh を毎コマ並べない — 集まりの物を全部並べ直し、MultiMesh を 1 体ずつの置いた物に作り直す。
    pub def frameOf(d: Data, scene: Scene3dCmd): Frame =
        let fits = isSameSettings(d, scene);
        let loose = scene#instances |> List.map(i -> partOf(d, fits, instanceFieldsOf(i)));
        let grouped = scene#groups |> List.map(groupPartOf(d, fits));
        let multis = scene#multiMeshes |> List.filterMap(mm -> MultiMesh3d.fieldsOf(mm)#bounds |> Option.map(b -> ("multiMesh", b)));
        let boards = scene#billboards |> List.map(Scene3d.billboardFieldsOf) |> List.map(boardPartOf);
        let parts = List.flatten(loose :: grouped :: boards :: Nil);
        { movers = List.append(parts |> List.flatMap(p -> p#movers), multis), readers = parts |> List.flatMap(p -> p#readers),
          stale = parts |> List.flatMap(p -> p#stale), fits = fits }

    type alias Part = { movers = List[(String, Mesh3d.Bounds)], readers = List[Mesh3d.Bounds], stale = List[String] }

    def noPart(): Part = { movers = Nil, readers = Nil, stale = Nil }

    def partOf(d: Data, fits: Bool, f: InstanceFields): Part =
        if (isBakedFields(f)) noPart()
        else {
            let box = Scene3d.Internal.Instances.worldBoundsOfFields(f) |> Option.getWithDefault(everything());
            let stale = if (fits and isBakeable(f) and Map.memberOf(f#name, d#objects)) f#name :: Nil else Nil;
            let label = if (String.isEmpty(f#name)) "（名前の無い物）" else f#name;
            if (Scene3d.Internal.Instances.castsShadowFields(f)) { movers = (label, box) :: Nil, readers = Nil, stale = stale }
            else { movers = Nil, readers = box :: Nil, stale = stale }
        }

    def groupPartOf(d: Data, fits: Bool, g: StaticGroup): Part =
        let key = unchecked_cast(g as Object);
        match unsafe IO { IdentityCache.lookup(d#frames, key) } {
            case Some(found) => unchecked_cast(found as (Bool, Part)) |> (c -> if (fst(c) == fits) snd(c) else groupPartFresh(d, fits, key, g))
            case None        => groupPartFresh(d, fits, key, g)
        }

    def groupPartFresh(d: Data, fits: Bool, key: Object, g: StaticGroup): Part =
        let parts = staticGroupFieldsOf(g)#items |> List.map(kv -> partOf(d, fits, instanceFieldsOf(snd(kv))));
        let made = { movers = parts |> List.flatMap(p -> p#movers), readers = parts |> List.flatMap(p -> p#readers), stale = parts |> List.flatMap(p -> p#stale) };
        unsafe IO { IdentityCache.put(d#frames, key, unchecked_cast((fits, made) as Object)); made }

    /// ビルボード f（影を落とす物は動く物・ほかは地図を読む物）。箱は Scene3d.PointShadows.castingBillboardsOf が灯りの範囲と比べる円を覆う物。
    def boardPartOf(f: Scene3d.BillboardFields): Part =
        let c = Scene3d.shadowCasterFieldsOf(f);
        let r = Float64.abs(c#size#x) + Float64.abs(c#size#y);
        let box = { min = Vec3.sub(f#position, Vec3.v3(r, r, r)), max = Vec3.add(f#position, Vec3.v3(r, r, r)) };
        if (f#castShadows and f#shadowCasterScale#x > 0.0 and f#shadowCasterScale#y > 0.0) { movers = ("billboard:${f#texture}", box) :: Nil, readers = Nil, stale = Nil }
        else { movers = Nil, readers = box :: Nil, stale = Nil }

    def everything(): Mesh3d.Bounds = { min = Vec3.v3(-1.0e30, -1.0e30, -1.0e30), max = Vec3.v3(1.0e30, 1.0e30, 1.0e30) }

    /// 影を落とす灯り lights（atlasOf の lights）の枠の表（点光源の番号の順・Scene3d.maxPointLights() 個。影を落とさない灯りの枠は unbakedSlot）。
    // WhyNot: 枠を灯りの重み（pickPointLights の明るさ）で決めない — channel は灯りの位置だけで決まり、重みで灯りの枠が替わってもベイクした値は同じ。
    pub def slotsOf(d: Data, frame: Frame, lights: List[Scene3d.PointShadows.ShadowedPointLight]): Vector[Slot] =
        let byIndex = lights |> List.map(l -> (l#pointIndex, slotOf(d, frame, l))) |> List.toMap;
        Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i -> Map.getWithDefault(i, unbakedSlot(), byIndex))

    def slotOf(d: Data, frame: Frame, l: Scene3d.PointShadows.ShadowedPointLight): Slot =
        let channel = if (frame#fits) channelOf(d, l#position) else -1;
        let near = frame#movers |> List.filter(m -> isNear(snd(m), l#position, l#range));
        let moving = not List.isEmpty(near);
        { channel = channel, moving = moving, movers = near |> List.map(fst) |> List.distinct,
          readsMap = channel < 0 or moving or List.exists(b -> isNear(b, l#position, l#range), frame#readers) }

    /// 場面 scene のベイクした影について描き手が 1 回ずつ知らせる (鍵, 行)。影の地図の設定が違う・形か world の合わない物がある・ベイクした時に無かった灯りがある。
    pub def warningsOf(d: Data, frame: Frame, scene: Scene3dCmd): List[(String, String)] =
        let settings = if (frame#fits) Nil
            else ("@baked-settings", "scene3d: ベイクした影の地図の設定（一辺・pcfRadius・bias・normalBias）が今の pointShadows と違う — ベイクし直すまで、どの物も影の地図で受ける") :: Nil;
        let names = frame#stale |> List.distinct;
        let stale = if (List.isEmpty(names)) Nil
            else ("@baked-stale", "scene3d: ベイクした置いた物 ${List.length(names)} 個の形か world がベイクした時と違う（${String.intercalate(",", List.take(8, names))}）"
                + " — ベイクし直すまで影の地図で受け、動く物として数える") :: Nil;
        let missing = if (not frame#fits) 0 else scene#pointLights |> List.count(l -> not List.exists(b -> Vec3.distanceSquared(b#position, l#position) < 1.0e-6, d#lights));
        let lights = if (missing == 0) Nil
            else ("@baked-lights", "scene3d: 灯り ${missing} 本の位置がベイクした時の灯りと合わない — その灯りは影の地図で描く（灯りを動かしたならベイクし直す）") :: Nil;
        List.flatten(settings :: stale :: lights :: Nil)

    /// 箱 box が、位置 center・半径 radius の球に重なるか。
    pub def isNear(box: Mesh3d.Bounds, center: Vec3.Vec3, radius: Float64): Bool =
        let clamp = (v: Float64, lo: Float64, hi: Float64) -> Float64.max(lo, Float64.min(hi, v));
        let dx = center#x - clamp(center#x, box#min#x, box#max#x);
        let dy = center#y - clamp(center#y, box#min#y, box#max#y);
        let dz = center#z - clamp(center#z, box#min#z, box#max#z);
        dx * dx + dy * dy + dz * dz < radius * radius
}
