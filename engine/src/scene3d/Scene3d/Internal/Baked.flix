// Scene3d.Internal.Baked — ベイクした影（Scene3d.BakedShadows）の中身と、JSON・置いた物へ当てる所・コマごとの灯りの枠の表。
// 動かない点光源の影を前もって texel にベイクしておき、ベイクした物は影の地図を読まずに受ける。ベイクする側は engine_tools の ShadowmaskBake。並べ方は Scene3d.Internal.BakedLayout。

pub mod Scene3d.Internal.Baked {
    import java.math.{BigDecimal => JBigDecimal}
    import java.lang.Object
    import java.lang.ref.WeakReference
    use Scene3d.{Instance3d, InstanceData, InstanceFields, Scene3dCmd, StaticGroup, StaticGroupData, instanceFieldsOf, staticGroupFieldsOf}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JString, JNumber}

    /// 灯り 1 本。range = ベイクした時の灯りの届く長さ・channel = 絵の中の位置（0〜 = 絵 (channel / 3) 枚目の r・g・b のどれか・−1 = ベイクしていない）。
    pub type alias Light = { position = Vec3.Vec3, range = Float64, channel = Int32 }

    /// ベイクした置いた物 1 つの控え。x・y・width・height = 絵の中の塊の矩形（画素）・hash = 形の中身の鍵（Mesh3d.contentHash）・
    /// world = 置いた時の world の行列（Mat4.asRows）・vertices = 頂点の数。この 3 つが今の置いた物と合わなければ、ベイクした物としては使わない。
    pub type alias BakedObject = { x = Int32, y = Int32, width = Int32, height = Int32, hash = String, world = Vector[Float64], vertices = Int32 }

    /// ベイクした時の点光源の影の地図の設定（settingsOf）。tileSize と pcfRadius は縮めた後の値・bias と normalBias は PointShadowMap の値（0 未満は 0）。
    // WhyNot: strength を入れない — ベイクした値は濃さ 1 で求め、描く時に灯りの枠の strength を掛けるので、濃さを変えてもベイクし直さなくてよい。
    pub type alias Settings = { tileSize = Int32, pcfRadius = Int32, bias = Float64, normalBias = Float64 }

    /// JSON に書く表（ShadowmaskBake が組んで toJson へ渡す）。texelSize = texel 1 つの world の長さ・margin = 面の矩形の余白の texel・
    /// atlasWidth と atlasHeight = 絵の画素・settings = ベイクした時の影の地図の設定・lights = 灯りと channel・objects = 置いた物の名前 → 控え・
    /// images = 絵のファイルの名前（JSON と同じフォルダ・先頭から）。
    pub type alias Table = { texelSize = Float64, margin = Int32, atlasWidth = Int32, atlasHeight = Int32, settings = Settings, lights = List[Light],
                             objects = Map[String, BakedObject], images = List[String] }

    /// 読んだベイクした影。uid = 中身の鍵・textures = 絵（RGB が灯り 3 本分の「照らされる割合」・α は 1）・
    /// applied = 置いた物に当てた場面か（偽 = 点光源の影の無い場面に付けた物。描き手は使わない）・
    /// meshes = 集まりの外の置いた物の形の参照 → 名前 → 2 本目の uv をつけた形・groups = 集まりの参照 → 当てた集まり・
    /// frames = 集まりの参照 → その集まりの動く物と地図を読む物（frameOf が毎コマ引き直さない）・
    /// missing = 前に missing を求めた場面の (集まりの弱い参照, 集まりの外の物の名前, 答え)（missingOf が同じ場面で求め直さない）。
    // WhyNot: 形と集まりを 1 つの控えに入れない — 控えは世代ごとに 2,048 組までで、置いた物が多いと集まりの鍵が押し出され、集まりを毎コマ作り直す。
    type alias Data = { uid = String, table = Table, textures = List[Texture3d.Texture3d], applied = Bool,
                        meshes = IdentityCache.IdentityCache, groups = IdentityCache.IdentityCache, frames = IdentityCache.IdentityCache,
                        missing = Ref[Option[(List[WeakReference[Object]], List[String], List[String])], Static] }

    // WhyNot: 開いたレコードにしない — 控えと uid は読んだ JSON の中身から決まる値で、欄を 1 つ書き替えると、控えた形と uid が別の表を指す。
    enum BakedData { case BakedData(Data) }

    /// ベイクした影（parse で作り、ほかの関数へ渡すだけ）。
    pub type alias Baked = BakedData

    def dataOf(b: Baked): Data = match b { case BakedData.BakedData(d) => d }

    /// 絵 1 枚が持つ channel の数（RGB。α は前乗算で値が変わる読み込みの道があるので使わない）。
    pub def channelsPerTexture(): Int32 = 3

    /// ベイクした物が使える絵の枚数の上限（場面の group 0 の絵の数）。
    pub def maxTextures(): Int32 = 2

    /// JSON の版（版の違う JSON は読まない — ベイクし直す）。
    def version(): Int32 = 3

    /// b の中身の鍵（同じ JSON なら同じ字）。
    pub def uidOf(b: Baked): String = dataOf(b)#uid

    /// b の絵（JSON の images の順）。
    pub def texturesOf(b: Baked): List[Texture3d.Texture3d] = dataOf(b)#textures

    /// b が置いた物に当てた場面の物か（Scene3d.withBakedShadows を withPointShadows より前に呼ぶと偽）。
    pub def isApplied(b: Baked): Bool = dataOf(b)#applied

    /// 置いた物に当てずに場面へ付ける b（点光源の影の無い場面。描き手は使わず、後から点光源の影を付けた時だけ知らせる）。
    pub def unappliedOf(b: Baked): Baked = BakedData.BakedData({ applied = false | dataOf(b) })

    /// 点光源の影の設定 m で描く地図の、ベイクした影と比べる値。
    pub def settingsOf(m: Scene3d.PointShadowMap): Settings =
        let tile = Scene3d.Internal.PointLights.shadowTileOf(m);
        { tileSize = tile#size, pcfRadius = tile#pcf, bias = Float64.max(0.0, m#bias), normalBias = Float64.max(0.0, m#normalBias) }

    /// 場面 scene の点光源の影の地図が、d をベイクした時と同じ設定か（点光源の影の無い場面は偽）。
    def isSameSettings(d: Data, scene: Scene3dCmd): Bool = match scene#pointShadows {
        case None    => false
        case Some(m) =>
            let now = settingsOf(m);
            let was = d#table#settings;
            now#tileSize == was#tileSize and now#pcfRadius == was#pcfRadius and Float64.abs(now#bias - was#bias) < 1.0e-9 and Float64.abs(now#normalBias - was#normalBias) < 1.0e-9
    }

    /// d の絵が全部、場面 scene の textures に名前で入っているか（applyTo が足す。後から textures を差し替えると外れる）。
    def hasTexturesIn(d: Data, scene: Scene3dCmd): Bool =
        let have = scene#textures |> List.map(Texture3d.name) |> List.toSet;
        List.forAll(t -> Set.memberOf(Texture3d.name(t), have), d#textures)

    // ── JSON ──

    def number(v: Float64): Json = JNumber(JBigDecimal.valueOf(v))

    def integer(v: Int32): Json = JNumber(JBigDecimal.valueOf(Int32.toInt64(v)))

    /// 表 t の JSON。
    pub def toJson(t: Table): String =
        let lights = t#lights |> List.map(l -> JObject(Map#{ "x" => number(l#position#x), "y" => number(l#position#y), "z" => number(l#position#z),
                                                             "range" => number(l#range), "channel" => integer(l#channel) })) |> List.toVector;
        let objects = t#objects |> Map.mapWithKey((_, o) -> JObject(Map#{ "x" => integer(o#x), "y" => integer(o#y), "width" => integer(o#width), "height" => integer(o#height),
                                                                         "hash" => JString(o#hash), "vertices" => integer(o#vertices),
                                                                         "world" => JArray(o#world |> Vector.map(number)) }));
        let st = t#settings;
        let settings = JObject(Map#{ "tileSize" => integer(st#tileSize), "pcfRadius" => integer(st#pcfRadius), "bias" => number(st#bias), "normalBias" => number(st#normalBias) });
        let obj = JObject(Map#{ "version" => integer(version()), "texelSize" => number(t#texelSize), "margin" => integer(t#margin),
                                "atlasWidth" => integer(t#atlasWidth), "atlasHeight" => integer(t#atlasHeight), "settings" => settings,
                                "images" => JArray(t#images |> List.map(JString) |> List.toVector),
                                "lights" => JArray(lights), "objects" => JObject(objects) });
        Util.Json.toPrettyString(2, obj) + "\n"

    def numberOf(key: String, m: Map[String, Json]): Option[Float64] = Map.get(key, m) |> Option.flatMap(JsonCodec.expectFloat)

    def intOf(key: String, m: Map[String, Json]): Option[Int32] = numberOf(key, m) |> Option.flatMap(x -> Float64.tryToInt32(Float64.round(x)))

    def lightOf(j: Json): Option[Light] = match j {
        case JObject(m) => forM (x <- numberOf("x", m); y <- numberOf("y", m); z <- numberOf("z", m); r <- numberOf("range", m); c <- intOf("channel", m))
                           yield { position = Vec3.v3(x, y, z), range = r, channel = c }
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

    /// toJson の字 text の表（版・欄の形・値の範囲を確かめる。絵は見ない）。
    def tableOf(text: String): Result[String, Table] = match Util.Json.parse(text) {
        case Ok(JObject(m)) =>
            let lights = match Map.get("lights", m) { case Some(JArray(xs)) => Vector.toList(xs) |> List.map(lightOf) case _ => Nil };
            let objects = match Map.get("objects", m) { case Some(JObject(os)) => os |> Map.toList |> List.map(kv -> (fst(kv), objectOf(snd(kv)))) case _ => Nil };
            let header = forM (v <- intOf("version", m); texel <- numberOf("texelSize", m); margin <- intOf("margin", m); aw <- intOf("atlasWidth", m); ah <- intOf("atlasHeight", m);
                               st <- settingsOfJson(Map.get("settings", m))) yield (v, texel, margin, aw, ah, st);
            let channels = channelsPerTexture() * maxTextures();
            match header {
                case None => Err("ベイクした影の JSON に version・texelSize・margin・atlasWidth・atlasHeight・settings が無い（ベイクし直す）")
                case Some((v, texel, margin, aw, ah, st)) =>
                    if (v != version()) Err("ベイクした影の JSON の版 ${v} は読めない（${version()} の版でベイクし直す）")
                    else if (not (texel > 0.0) or margin < 0 or aw <= 0 or ah <= 0) Err("ベイクした影の JSON の texelSize・atlasWidth・atlasHeight が 0 以下か margin が負（ベイクし直す）")
                    else if (List.exists(Option.isEmpty, lights)) Err("ベイクした影の JSON の lights に x・y・z・range・channel の欠けた灯りがある（ベイクし直す）")
                    else if (List.exists(kv -> Option.isEmpty(snd(kv)), objects)) Err("ベイクした影の JSON の objects に欄の欠けた物がある（ベイクし直す）")
                    else {
                        let ls = List.filterMap(x -> x, lights);
                        if (List.exists(l -> l#channel >= channels or l#channel < -1, ls)) Err("ベイクした影の JSON の灯りの channel が −1〜${channels - 1} の外（ベイクし直す）")
                        else Ok({ texelSize = texel, margin = margin, atlasWidth = aw, atlasHeight = ah, settings = st, lights = ls,
                                  objects = objects |> List.filterMap(kv -> snd(kv) |> Option.map(o -> (fst(kv), o))) |> List.toMap,
                                  images = namesOf(Map.get("images", m)) })
                    }
            }
        case Ok(_)  => Err("ベイクした影の JSON の頭がオブジェクトでない")
        case Err(e) => Err("ベイクした影の JSON が読めない（${e}）")
    }

    /// toJson の字 text と絵 textures（images の順）からベイクした影を読む。形が合わない・値が範囲の外・絵の数か大きさが足りない・版が違えば Err。
    pub def parse(text: String, textures: List[Texture3d.Texture3d]): Result[String, Baked] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        tableOf(text) |> Result.flatMap(t -> {
            let needed = List.maximum(t#lights |> List.map(l -> l#channel)) |> Option.filter(c -> c >= 0) |> Option.map(c -> c / channelsPerTexture() + 1) |> Option.getWithDefault(0);
            let sized = List.take(needed, textures) |> List.forAll(tex -> Texture3d.width(tex) == t#atlasWidth and Texture3d.height(tex) == t#atlasHeight);
            if (List.length(textures) < needed) Err("ベイクした影の絵が足りない（灯りの channel は ${needed} 枚を要るが ${List.length(textures)} 枚）")
            else if (not sized) Err("ベイクした影の絵の大きさが JSON の ${t#atlasWidth} × ${t#atlasHeight} と違う（絵と JSON を同じベイクの物にそろえる）")
            else Ok(BakedData.BakedData({ uid = ContentHash.toHex(ContentHash.combineString(text, ContentHash.start())), table = t, textures = textures, applied = true,
                                          meshes = IdentityCache.fresh(), groups = IdentityCache.fresh(), frames = IdentityCache.fresh(),
                                          missing = Ref.fresh(Static, None) }))
        })
    }

    // ── 灯り ──

    /// 位置 position・届く長さ range の灯りの channel（ベイクした灯りでなければ −1）。
    def channelOf(d: Data, position: Vec3.Vec3, range: Float64): Int32 =
        d#table#lights |> List.find(l -> isSameLight(l, position, range)) |> Option.map(l -> l#channel) |> Option.getWithDefault(-1)

    def isSameLight(l: Light, position: Vec3.Vec3, range: Float64): Bool =
        Vec3.distanceSquared(l#position, position) < 1.0e-6 and Float64.abs(l#range - range) < 1.0e-6

    // ── 置いた物 ──

    /// ベイクできる置いた物か（名前・材質があり、骨と lightmap と自分の 2 本目の uv を持たない）。ベイクする道具も同じ物だけをベイクする。
    // WhyNot: 材質の無い物をベイクしない — 頂点の色のプログラムは 2 本目の uv を読まず、ベイクした値で受けられない（影の地図で受ける）。
    pub def isBakeable(f: InstanceFields): Bool =
        not String.isEmpty(f#name) and Option.nonEmpty(f#material) and Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap) and Option.isEmpty(Mesh3d.uvs2(f#mesh))

    /// 置いた物 f の形が、d のベイクした物の控えと合うか（名前・頂点の数・形の中身・world）。
    def objectFor(d: Data, f: InstanceFields): Option[BakedObject] =
        if (not isBakeable(f)) None
        else Map.get(f#name, d#table#objects) |> Option.filter(o -> o#vertices == Mesh3d.vertexCount(f#mesh) and o#hash == Mesh3d.contentHash(f#mesh) and o#world == Mat4.asRows(f#world))

    /// 集まりの外の置いた物 f の形に 2 本目の uv（ベイクした絵の中の位置）とベイクした影の目印をつけた形（ベイクした物でない・並べ方が控えと合わない時は None）。
    /// 同じ形を名前の違う物（並べた灯籠）が分け合うので、形の参照と名前の組で控える。
    def bakedMeshOf(d: Data, f: InstanceFields): Option[Mesh3d.Mesh3d] =
        objectFor(d, f) |> Option.flatMap(o -> {
            let key = unchecked_cast(f#mesh as Object);
            let byName: Map[String, Option[Mesh3d.Mesh3d]] = unsafe IO { IdentityCache.lookup(d#meshes, key) }
                |> Option.map(c -> unchecked_cast(c as Map[String, Option[Mesh3d.Mesh3d]])) |> Option.getWithDefault(Map.empty());
            match Map.get(f#name, byName) {
                case Some(m) => m
                case None    =>
                    let made = layoutMesh(d, o, f);
                    // WhyNot: put を値の捨てられる文にしない — 純粋と見える unsafe の文は消され、控えへ入らず毎コマ並べ直す。控えた値を返す。
                    unsafe IO { IdentityCache.put(d#meshes, key, unchecked_cast(Map.insert(f#name, made, byName) as Object)); made }
            }
        })

    def layoutMesh(d: Data, o: BakedObject, f: InstanceFields): Option[Mesh3d.Mesh3d] =
        let t = d#table;
        let positions = Scene3d.Internal.BakedLayout.worldPositionsOf(Mat4.asRows(f#world), Mesh3d.positions(f#mesh));
        let normals = Scene3d.Internal.BakedLayout.worldNormalsOf(Mat4.asRows(Mat4.normalMatrix(f#world)), Mesh3d.normals(f#mesh));
        match Scene3d.Internal.BakedLayout.islandsOf(t#texelSize, positions, normals, Mesh3d.indices(f#mesh)) {
            case Err(_)      => None
            case Ok(islands) =>
                let (placements, height) = Scene3d.Internal.BakedLayout.layoutOf(islands, o#width, t#margin);
                if (height != o#height) None
                else {
                    let uvs = Scene3d.Internal.BakedLayout.uv2Of(Mesh3d.vertexCount(f#mesh), positions, islands, placements, (o#x, o#y), (t#atlasWidth, t#atlasHeight), t#texelSize, t#margin);
                    Mesh3d.Internal.withShadowmaskUvs(d#uid, uvs, f#mesh) |> Result.toOption
                }
        }

    def withMesh(i: Instance3d, found: Option[Mesh3d.Mesh3d]): Instance3d = match found {
        case Some(m) => InstanceData.InstanceData({ mesh = m | instanceFieldsOf(i) })
        case None    => i
    }

    /// 集まりの中の置いた物（集まりを控えるので、形は控えない）。
    def applyToGroupItem(d: Data, i: Instance3d): Instance3d =
        let f = instanceFieldsOf(i);
        withMesh(i, objectFor(d, f) |> Option.flatMap(o -> layoutMesh(d, o, f)))

    /// 集まりの中のベイクできる物が 1 つでもベイクした影の目印をまだ持たないか。
    def needsBaking(d: Data, g: StaticGroup): Bool =
        staticGroupFieldsOf(g)#items |> List.exists(kv -> Option.nonEmpty(objectFor(d, instanceFieldsOf(snd(kv)))))

    // WhyNot: 集まりを毎コマ作り直さない — 集まりの値が毎コマ替わると、描き手が持ち越した行と影の面の鍵が外れ、毎コマ作り直して影の面も描き直す。元の集まりの参照で引いて同じ値を返す。
    def applyToGroup(d: Data, g: StaticGroup): StaticGroup =
        let key = unchecked_cast(g as Object);
        match unsafe IO { IdentityCache.lookup(d#groups, key) } {
            case Some(found) => unchecked_cast(found as StaticGroup)
            case None =>
                let made = if (not needsBaking(d, g)) g
                           else {
                               let r = staticGroupFieldsOf(g);
                               StaticGroupData.StaticGroupData({ items = r#items |> List.map(kv -> (fst(kv), applyToGroupItem(d, snd(kv)))) | r })
                           };
                unsafe IO { IdentityCache.put(d#groups, key, unchecked_cast(made as Object)); made }
        }

    /// 場面 scene の置いた物（instances と集まりの中）のうちベイクした物の形へ 2 本目の uv と目印を付け、ベイクした影の絵を場面の textures に足し、場面にベイクした影を付ける。
    /// 影の地図の設定がベイクした時と違う場面は、どの物にも付けない（全部の物が影の地図で受ける。warningsOf が 1 回知らせる）。
    pub def applyTo(b: Baked, scene: Scene3dCmd): Scene3dCmd =
        let d = dataOf(b);
        let have = scene#textures |> List.map(Texture3d.name) |> List.toSet;
        let extra = d#textures |> List.filter(t -> not Set.memberOf(Texture3d.name(t), have));
        let marked = { textures = List.append(scene#textures, extra), bakedShadows = Some(BakedData.BakedData({ applied = true | d })) | scene };
        if (not isSameSettings(d, scene)) marked
        else { instances = scene#instances |> List.map(i -> withMesh(i, bakedMeshOf(d, instanceFieldsOf(i)))), groups = scene#groups |> List.map(g -> applyToGroup(d, g)) | marked }

    /// 置いた物がベイクした物として描かれるか（ベイクした影の目印を持ち、材質があり、lightmap と骨を持たない）。
    pub def isBakedFields(f: InstanceFields): Bool =
        Option.nonEmpty(Mesh3d.Internal.shadowmaskOf(f#mesh)) and Option.nonEmpty(f#material) and Option.isEmpty(f#lightmap) and Option.isEmpty(f#pose)

    // ── コマごとの灯りの枠 ──

    /// 場面のベイクしていない物。dynamicCasters = 点光源の影の地図に描かれ、ベイクした物でない物（名前と world の箱。影を落とすビルボードと MultiMesh と、
    /// ベイクしない静物（軸にそろわない・材質の無い・名前の無い物）を含む）・readers = 影の地図を読むがベイクした物でも影を落とす物でもない物の箱（影を落とさない置いた物とビルボード）・
    /// stale = 名前は控えにあるのに形か world が合わない物の名前・missing = 控えにあるのに場面に無い名前・fits = 影の地図の設定がベイクした時と同じか・
    /// textured = ベイクした絵が全部場面の textures にあるか。
    pub type alias Frame = { dynamicCasters = List[(String, Mesh3d.Bounds)], readers = List[Mesh3d.Bounds], stale = List[String], missing = List[String],
                             fits = Bool, textured = Bool }

    /// 灯りの枠 1 つ（点光源の番号 pointIndex の物）。channel = ベイクした絵の channel（−1 はベイクしていない）・moving = 灯りの範囲に動く物があるか
    /// （ベイクした物も地図を読んで暗い方を使う）・readsMap = だれかがこの灯りの地図を読むか（偽なら地図の面は動く物を描かない。持ち越した集まりは描く）・
    /// dynamicCasters = 範囲に入った動く物の名前。
    pub type alias Slot = { channel = Int32, moving = Bool, readsMap = Bool, dynamicCasters = List[String] }

    /// ベイクした影を読まない枠。
    pub def unbakedSlot(): Slot = { channel = -1, moving = false, readsMap = true, dynamicCasters = Nil }

    /// 場面 scene（applyTo の後）のベイクしていない物（集まりの分は集まりの参照で控える）。
    // WhyNot: Scene3d.instancesOf で集まりと MultiMesh を毎コマ並べない — 集まりの物を全部並べ直し、MultiMesh を 1 体ずつの置いた物に作り直す。
    pub def frameOf(b: Baked, scene: Scene3dCmd): Frame =
        let d = dataOf(b);
        let fits = isSameSettings(d, scene);
        let loose = scene#instances |> List.map(i -> partOf(d, fits, instanceFieldsOf(i)));
        let grouped = scene#groups |> List.map(groupPartOf(d, fits));
        let multis = scene#multiMeshes |> List.filterMap(mm -> MultiMesh3d.Backend.blocksOf(mm)#bounds |> Option.map(box -> ("multiMesh", box)));
        let boards = scene#billboards |> List.map(Scene3d.billboardFieldsOf) |> List.map(boardPartOf);
        let parts = List.flatten(loose :: grouped :: boards :: Nil);
        let missing = missingOf(d, scene, parts);
        { dynamicCasters = List.append(parts |> List.flatMap(p -> p#dynamicCasters), multis), readers = parts |> List.flatMap(p -> p#readers),
          stale = parts |> List.flatMap(p -> p#stale), missing = missing, fits = fits, textured = hasTexturesIn(d, scene) }

    /// 控えにあるのに場面に無い名前（parts = 場面の置いた物の分け）。
    // WhyNot: 場面の名前の Set を毎コマ作らない — 集まりの参照と集まりの外の物の名前が前に求めた時と同じなら、答えも同じ。
    // WhyNot: 控えに名前のある物の数を足して足りるかで決めない — 同じ名前の物が 2 つあると、欠けた物があっても数が足りて見落とす。
    // WhyNot: 集まりの参照を強い参照で控えない — 場面から外した集まりが Baked の生きている間ずっと残る。
    def missingOf(d: Data, scene: Scene3dCmd, parts: List[Part]): List[String] =
        let names = scene#instances |> List.map(i -> instanceFieldsOf(i)#name);
        match unsafe Read[Global] { Ref.get(d#missing) } {
            case Some((was, wasNames, found)) if wasNames == names and isSameRefs(was, scene#groups) => found
            case _ =>
                let present = parts |> List.flatMap(p -> p#names) |> List.toSet;
                let found = Map.keysOf(d#table#objects) |> Set.toList |> List.filter(n -> not Set.memberOf(n, present));
                let refs = scene#groups |> List.map(g -> unsafe IO { new WeakReference(unchecked_cast(g as Object)) });
                unsafe Write[Global] { Ref.put(Some((refs, names, found)), d#missing); found }
        }

    def isSameRefs(was: List[WeakReference[Object]], groups: List[StaticGroup]): Bool = match (was, groups) {
        case (x :: xs, g :: gs) => unsafe IO { x.refersTo(unchecked_cast(g as Object)) } and isSameRefs(xs, gs)
        case (Nil, Nil)         => true
        case _                  => false
    }

    /// 置いた物の分け。names = 控えに名前のある物の名前。
    type alias Part = { dynamicCasters = List[(String, Mesh3d.Bounds)], readers = List[Mesh3d.Bounds], stale = List[String], names = List[String] }

    def noPart(): Part = { dynamicCasters = Nil, readers = Nil, stale = Nil, names = Nil }

    def partOf(d: Data, fits: Bool, f: InstanceFields): Part =
        let named = if (Map.memberOf(f#name, d#table#objects)) f#name :: Nil else Nil;
        if (isBakedFields(f)) { names = named | noPart() }
        else {
            let box = Scene3d.Internal.Instances.worldBoundsOfFields(f) |> Option.getWithDefault(everything());
            let stale = if (fits and isBakeable(f) and not List.isEmpty(named)) f#name :: Nil else Nil;
            let base = { names = named, stale = stale | noPart() };
            if (Scene3d.Internal.Instances.castsShadowFields(f)) { dynamicCasters = (labelOf(d, f), box) :: Nil | base }
            else { readers = box :: Nil | base }
        }

    /// 動く物の知らせの名前（ベイクしない静物はなぜベイクしないかを添える）。
    def labelOf(d: Data, f: InstanceFields): String =
        if (String.isEmpty(f#name)) "（名前の無い物）"
        else if (Option.isEmpty(f#material)) "${f#name}（材質なし）"
        else if (Option.nonEmpty(f#pose)) "${f#name}（骨つき）"
        else if (not Map.memberOf(f#name, d#table#objects)) "${f#name}（ベイクしていない）"
        else f#name

    def groupPartOf(d: Data, fits: Bool, g: StaticGroup): Part =
        let key = unchecked_cast(g as Object);
        match unsafe IO { IdentityCache.lookup(d#frames, key) } {
            case Some(found) => unchecked_cast(found as (Bool, Part)) |> (c -> if (fst(c) == fits) snd(c) else groupPartFresh(d, fits, key, g))
            case None        => groupPartFresh(d, fits, key, g)
        }

    def groupPartFresh(d: Data, fits: Bool, key: Object, g: StaticGroup): Part =
        let parts = staticGroupFieldsOf(g)#items |> List.map(kv -> partOf(d, fits, instanceFieldsOf(snd(kv))));
        let made = { dynamicCasters = parts |> List.flatMap(p -> p#dynamicCasters), readers = parts |> List.flatMap(p -> p#readers),
                     stale = parts |> List.flatMap(p -> p#stale), names = parts |> List.flatMap(p -> p#names) };
        unsafe IO { IdentityCache.put(d#frames, key, unchecked_cast((fits, made) as Object)); made }

    /// ビルボード f（影を落とす物は動く物・ほかは地図を読む物）。箱は Scene3d.PointShadows.castingBillboardsOf が灯りの範囲と比べる円を覆う物。
    def boardPartOf(f: Scene3d.BillboardFields): Part =
        let c = Scene3d.Backend.shadowCasterFieldsOf(f);
        let r = Float64.abs(c#size#x) + Float64.abs(c#size#y);
        let box = { min = Vec3.sub(f#position, Vec3.v3(r, r, r)), max = Vec3.add(f#position, Vec3.v3(r, r, r)) };
        if (f#castShadows and f#shadowCasterScale#x > 0.0 and f#shadowCasterScale#y > 0.0) { dynamicCasters = ("billboard:${f#texture}", box) :: Nil | noPart() }
        else { readers = box :: Nil | noPart() }

    def everything(): Mesh3d.Bounds = { min = Vec3.v3(-1.0e30, -1.0e30, -1.0e30), max = Vec3.v3(1.0e30, 1.0e30, 1.0e30) }

    /// 影を落とす灯り lights（atlasOf の lights）の枠の表（点光源の番号の順・Scene3d.maxPointLights() 個。影を落とさない灯りの枠は unbakedSlot）。
    /// 影の地図の設定が違う場面と、ベイクした絵が場面の textures に無い場面は、どの枠も channel −1（影の地図で受ける）。
    // WhyNot: 枠を灯りの重み（pickPointLights の明るさ）で決めない — channel は灯りの位置と届く長さだけで決まり、重みで灯りの枠が替わってもベイクした値は同じ。
    pub def slotsOf(b: Baked, frame: Frame, lights: List[Scene3d.PointShadows.ShadowedPointLight]): Vector[Slot] =
        let d = dataOf(b);
        let byIndex = lights |> List.map(l -> (l#pointIndex, slotOf(d, frame, l))) |> List.toMap;
        Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i -> Map.getWithDefault(i, unbakedSlot(), byIndex))

    def slotOf(d: Data, frame: Frame, l: Scene3d.PointShadows.ShadowedPointLight): Slot =
        let channel = if (frame#fits and frame#textured) channelOf(d, l#position, l#range) else -1;
        let near = frame#dynamicCasters |> List.filter(m -> isNear(snd(m), l#position, l#range));
        let moving = not List.isEmpty(near);
        { channel = channel, moving = moving, dynamicCasters = near |> List.map(fst) |> List.distinct,
          readsMap = channel < 0 or moving or List.exists(box -> isNear(box, l#position, l#range), frame#readers) }

    /// 場面 scene のベイクした影について描き手が 1 回ずつ知らせる (鍵, 行)。影の地図の設定が違う・絵が場面の textures に無い・形か world の合わない物がある・
    /// 控えの物が場面に無い・ベイクした時に無かった灯りがある。
    pub def warningsOf(b: Baked, frame: Frame, scene: Scene3dCmd): List[(String, String)] =
        let d = dataOf(b);
        let settings = if (frame#fits) Nil
            else ("@baked-settings", "scene3d: ベイクした影の地図の設定（一辺・pcfRadius・bias・normalBias）が今の pointShadows と違う — ベイクし直すまで、どの物も影の地図で受ける") :: Nil;
        let images = if (frame#textured) Nil
            else ("@baked-images", "scene3d: ベイクした影の絵（${String.intercalate(",", d#textures |> List.map(Texture3d.name))}）が場面の textures に無い"
                + " — どの物も影の地図で受ける（withBakedShadows の後に textures を差し替えない）") :: Nil;
        let names = frame#stale |> List.distinct;
        let stale = if (List.isEmpty(names)) Nil
            else ("@baked-stale", "scene3d: ベイクした置いた物 ${List.length(names)} 個の形か world がベイクした時と違う（${String.intercalate(",", List.take(8, names))}）"
                + " — その物は影の地図で受けて動く物に数えるが、ベイクした絵には前の位置の影が残る（動かしたならベイクし直す）") :: Nil;
        let missing = if (List.isEmpty(frame#missing)) Nil
            else ("@baked-missing", "scene3d: ベイクした置いた物 ${List.length(frame#missing)} 個が場面に無い（${String.intercalate(",", List.take(8, frame#missing))}）"
                + " — 消した物が落としていた影はベイクした絵に残る（消したならベイクし直す）") :: Nil;
        let unknown = if (not frame#fits) 0 else scene#pointLights |> List.count(l -> not List.exists(x -> isSameLight(x, l#position, l#range), d#table#lights));
        let lights = if (unknown == 0) Nil
            else ("@baked-lights", "scene3d: 灯り ${unknown} 本の位置か届く長さがベイクした時の灯りと合わない — その灯りは影の地図で描く（灯りを動かした・range を変えたならベイクし直す）") :: Nil;
        List.flatten(settings :: images :: stale :: missing :: lights :: Nil)

    /// 場面 scene が、点光源の影より前に付けたベイクした影を持つ時の知らせ (鍵, 行)（Scene3d.withBakedShadows は点光源の影の無い場面の置いた物に当てない）。
    pub def orderWarningOf(scene: Scene3dCmd): Option[(String, String)] =
        if (Option.isEmpty(scene#pointShadows)) None
        else scene#bakedShadows |> Option.filter(b -> not isApplied(b)) |> Option.map(_ ->
            ("@baked-order", "scene3d: Scene3d.withBakedShadows を withPointShadows より前に呼んだ — ベイクした影は使わず、どの物も影の地図で受ける（withPointShadows の後に呼ぶ）"))

    /// 箱 box が、位置 center・半径 radius の球に重なるか。
    def isNear(box: Mesh3d.Bounds, center: Vec3.Vec3, radius: Float64): Bool =
        let clamp = (v: Float64, lo: Float64, hi: Float64) -> Float64.max(lo, Float64.min(hi, v));
        let dx = center#x - clamp(center#x, box#min#x, box#max#x);
        let dy = center#y - clamp(center#y, box#min#y, box#max#y);
        let dz = center#z - clamp(center#z, box#min#z, box#max#z);
        dx * dx + dy * dy + dz * dz < radius * radius
}
