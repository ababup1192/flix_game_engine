/// Spine の書き出し（skeleton の JSON 4.x と atlas のテキスト）を読む。
/// 公開された形式の説明だけを元に書いた読み手で、Spine Runtimes のコードは使っていない。
/// 読めるのは bones・slots・default skin の region と mesh（骨の重みつきの頂点も）・animations の bones（rotate / translate / scale）と
/// slots の attachment と透明度。deform・IK・shear・skin の切り替えは読まずに捨てる。
mod SpineDoc {
    use fge::{Color, DocJson, JsonCodec, Rect2, TextSplit}
    use Util.Json.Json
    use Util.Json.Json.{JArray, JString}

    /// 骨の setup pose。parent は bones の並びの中の位置（親は必ず子より前）。
    pub type alias Bone = {
        name = String,
        parent = Option[Int32],
        x = Float64,
        y = Float64,
        rotation = Float64,
        scaleX = Float64,
        scaleY = Float64
    }

    /// 描く順の 1 枠。bone は bones の位置・attachment は setup pose で付いている絵の名前。
    pub type alias Slot = {
        name = String,
        bone = Int32,
        color = Color,
        alpha = Float64,
        attachment = Option[String]
    }

    /// 骨に付いた 1 枚の絵。x・y・rotation は骨の座標での絵の中心と向き。path は atlas の region 名。
    pub type alias RegionAttachment = {
        path = String,
        x = Float64,
        y = Float64,
        rotation = Float64,
        scaleX = Float64,
        scaleY = Float64,
        width = Float64,
        height = Float64
    }

    /// 骨 1 本ぶんの頂点の重み。x・y はその骨の座標での頂点の位置。
    pub type alias BoneWeight = { bone = Int32, x = Float64, y = Float64, weight = Float64 }

    /// mesh の頂点の置き方。Plain は slot の骨の座標の位置、Weighted は頂点ごとに骨の重みの列（重みで位置を混ぜる）。
    pub enum MeshVertices {
        case Plain(List[{ x = Float64, y = Float64 }])
        case Weighted(List[List[BoneWeight]])
    }

    /// 絵を三角形で貼る attachment。uvs は region の左上 (0, 0)・右下 (1, 1) での位置（頂点と同じ数・同じ順）。
    pub type alias MeshAttachment = { path = String, uvs = List[{ x = Float64, y = Float64 }], triangles = Vector[Int32], vertices = MeshVertices }

    pub enum Attachment {
        case Region(RegionAttachment)
        case Mesh(MeshAttachment)
    }

    /// キーの間のつなぎ方。Bezier の 4 つは時刻と値の単位そのまま（0..1 に揃えていない）。
    pub enum Curve {
        case Linear
        case Stepped
        case Bezier({ cx1 = Float64, cy1 = Float64, cx2 = Float64, cy2 = Float64 })
    }

    /// 値 1 つのキー（rotate）。
    pub type alias Key1 = { time = Float64, value = Float64, curve = Curve }

    /// 値 2 つのキー（translate・scale）。x と y は別々のつなぎ方を持つ。
    pub type alias Key2 = { time = Float64, x = Float64, y = Float64, curveX = Curve, curveY = Curve }

    pub enum BoneTimeline {
        case Rotate(Int32, List[Key1])
        case Translate(Int32, List[Key2])
        case Scale(Int32, List[Key2])
    }

    /// slot の絵の差し替え。name が None なら絵を外す。
    pub type alias AttachmentKey = { time = Float64, name = Option[String] }

    pub type alias Animation = {
        name = String,
        duration = Float64,
        bones = List[BoneTimeline],
        attachments = List[(Int32, List[AttachmentKey])],
        alphas = List[(Int32, List[Key1])]
    }

    pub type alias Skeleton = {
        bones = List[Bone],
        slots = List[Slot],
        attachments = Map[(String, String), Attachment],
        animations = Map[String, Animation]
    }

    /// atlas の 1 枚の絵。width・height は画素（size: が無ければ 0）。
    pub type alias AtlasPage = { name = String, width = Float64, height = Float64 }

    /// region が載っているページの名前と、その絵の中の矩形（左上が原点の画素）。
    pub type alias AtlasRegion = { page = String, rect = Rect2.Rect2 }

    pub type alias Atlas = { pages = List[AtlasPage], regions = Map[String, AtlasRegion] }

    // ---- skeleton の JSON ----

    /// skeleton の JSON のテキストを読む。崩れていれば理由を返す。
    pub def parseSkeleton(text: String): Result[String, Skeleton] =
        match DocJson.parse(text) |> Option.flatMap(JsonCodec.expectObject) {
            case None       => Err("skeleton の JSON が読めない")
            case Some(root) =>
                let bones = arrayAt("bones", root) |> List.filterMap(JsonCodec.expectObject);
                let boneNames = indexByName(bones |> List.map(b -> strOr("name", "", b)));
                let boneList = bones |> List.map(parseBone(boneNames));
                let slots = arrayAt("slots", root) |> List.filterMap(JsonCodec.expectObject)
                    |> List.map(parseSlot(boneNames));
                let slotNames = indexByName(slots |> List.map(s -> s#name));
                Ok({
                    bones = boneList,
                    slots = slots,
                    attachments = parseDefaultSkin(root),
                    animations = objAt("animations", root) |> Map.toList
                        |> List.filterMap(match (name, j) ->
                            JsonCodec.expectObject(j) |> Option.map(m -> (name, parseAnimation(name, boneNames, slotNames, m))))
                        |> List.toMap
                })
        }

    def parseBone(boneNames: Map[String, Int32], m: Map[String, Json]): Bone = {
        name = strOr("name", "", m),
        parent = Map.get("parent", m) |> Option.flatMap(JsonCodec.expectString)
            |> Option.flatMap(p -> Map.get(p, boneNames)),
        x = numOr("x", 0.0, m),
        y = numOr("y", 0.0, m),
        rotation = numOr("rotation", 0.0, m),
        scaleX = numOr("scaleX", 1.0, m),
        scaleY = numOr("scaleY", 1.0, m)
    }

    def parseSlot(boneNames: Map[String, Int32], m: Map[String, Json]): Slot = {
        name = strOr("name", "", m),
        bone = Map.get(strOr("bone", "", m), boneNames) |> Option.getWithDefault(0),
        color = Map.get("color", m) |> Option.flatMap(JsonCodec.expectString)
            |> Option.flatMap(parseRgb) |> Option.getWithDefault(Color.rgb(1.0, 1.0, 1.0)),
        alpha = Map.get("color", m) |> Option.flatMap(JsonCodec.expectString)
            |> Option.flatMap(alphaOfHex) |> Option.getWithDefault(1.0),
        attachment = Map.get("attachment", m) |> Option.flatMap(JsonCodec.expectString)
    }

    /// RRGGBBAA の末尾 2 桁を 0..1 に。6 桁なら None（不透明のまま）。
    def alphaOfHex(hex: String): Option[Float64] =
        if (String.length(hex) < 8) None
        else Int32.parse(16, String.dropLeft(6, hex) |> String.takeLeft(2)) |> Result.toOption
            |> Option.map(a -> Int32.toFloat64(a) / 255.0)

    /// RRGGBBAA の頭 6 桁。
    def parseRgb(hex: String): Option[Color] =
        if (String.length(hex) < 6) None
        else Color.hex("#" + String.takeLeft(6, hex))

    /// 4.x の skins は配列で、"default" の物だけを読む。3.x の skins はオブジェクトなので、その default も読む。
    def parseDefaultSkin(root: Map[String, Json]): Map[(String, String), Attachment] =
        let attachmentsOf = skin -> objAt("attachments", skin);
        let fromArray = arrayAt("skins", root) |> List.filterMap(JsonCodec.expectObject)
            |> List.find(s -> strOr("name", "", s) == "default") |> Option.map(attachmentsOf);
        let fromObject = objAt("skins", root) |> Map.get("default") |> Option.flatMap(JsonCodec.expectObject);
        let slotsMap = (match fromArray { case Some(s) => Some(s) case None => fromObject }) |> Option.getWithDefault(Map.empty());
        slotsMap |> Map.toList |> List.flatMap(match (slotName, perSlot) ->
            JsonCodec.expectObject(perSlot) |> Option.getWithDefault(Map.empty()) |> Map.toList
                |> List.filterMap(match (attName, a) ->
                    JsonCodec.expectObject(a) |> Option.flatMap(parseAttachment(attName))
                        |> Option.map(r -> ((slotName, attName), r))))
            |> List.toMap

    /// type の無い attachment は region。region と mesh 以外（boundingbox・path・clipping など）は None。
    def parseAttachment(attName: String, m: Map[String, Json]): Option[Attachment] =
        let path = Map.get("path", m) |> Option.flatMap(JsonCodec.expectString) |> Option.getWithDefault(strOr("name", attName, m));
        match strOr("type", "region", m) {
            case "region" => Some(Attachment.Region(parseRegion(path, m)))
            case "mesh"   => parseMesh(path, m) |> Option.map(Attachment.Mesh)
            case _        => None
        }

    /// mesh の頂点は、uvs の数の 2 倍なら重みなし（x, y の並び）、それより多ければ重みつき
    /// （頂点ごとに 骨の数・(骨の番号, x, y, 重み) × 骨の数 の並び）。uvs・triangles が無ければ None。
    def parseMesh(path: String, m: Map[String, Json]): Option[MeshAttachment] =
        let nums = key -> arrayAt(key, m) |> List.filterMap(JsonCodec.expectFloat);
        let uvs = pairsOf(nums("uvs"));
        let triangles = nums("triangles") |> List.map(t -> Float64.round(t) |> Float64.tryToInt32 |> Option.getWithDefault(0)) |> List.toVector;
        let raw = nums("vertices");
        if (List.isEmpty(uvs) or Vector.isEmpty(triangles)) None
        else if (List.length(raw) == List.length(uvs) * 2)
            Some({ path = path, uvs = uvs, triangles = triangles, vertices = MeshVertices.Plain(pairsOf(raw)) })
        else Some({ path = path, uvs = uvs, triangles = triangles, vertices = MeshVertices.Weighted(weightedOf(raw)) })

    def pairsOf(nums: List[Float64]): List[{ x = Float64, y = Float64 }] = match nums {
        case x :: y :: rest => { x = x, y = y } :: pairsOf(rest)
        case _              => Nil
    }

    /// 重みつきの頂点の並びを、頂点ごとの骨の重みの列にする（途中で切れた並びは、そこまでで止める）。
    def weightedOf(raw: List[Float64]): List[List[BoneWeight]] = match raw {
        case count :: rest =>
            let n = Float64.round(count) |> Float64.tryToInt32 |> Option.getWithDefault(0);
            let (weights, after) = takeWeights(n, rest);
            if (List.length(weights) < n) Nil else weights :: weightedOf(after)
        case Nil => Nil
    }

    def takeWeights(n: Int32, raw: List[Float64]): (List[BoneWeight], List[Float64]) = match (n, raw) {
        case (0, _)                        => (Nil, raw)
        case (_, b :: x :: y :: w :: rest) =>
            let (more, after) = takeWeights(n - 1, rest);
            ({ bone = Float64.round(b) |> Float64.tryToInt32 |> Option.getWithDefault(0), x = x, y = y, weight = w } :: more, after)
        case _                             => (Nil, Nil)
    }

    def parseRegion(path: String, m: Map[String, Json]): RegionAttachment = {
            path = path,
            x = numOr("x", 0.0, m),
            y = numOr("y", 0.0, m),
            rotation = numOr("rotation", 0.0, m),
            scaleX = numOr("scaleX", 1.0, m),
            scaleY = numOr("scaleY", 1.0, m),
            width = numOr("width", 32.0, m),
            height = numOr("height", 32.0, m)
        }

    def parseAnimation(name: String, boneNames: Map[String, Int32], slotNames: Map[String, Int32], m: Map[String, Json]): Animation =
        let bones = objAt("bones", m) |> Map.toList |> List.flatMap(match (boneName, j) ->
            Map.get(boneName, boneNames) |> Option.toList |> List.flatMap(i ->
                JsonCodec.expectObject(j) |> Option.getWithDefault(Map.empty()) |> Map.toList
                    |> List.filterMap(match (kind, keys) -> boneTimelineOf(i, kind, arrayOf(keys)))));
        let attachments = objAt("slots", m) |> Map.toList |> List.filterMap(match (slotName, j) ->
            Map.get(slotName, slotNames) |> Option.map(i ->
                (i, JsonCodec.expectObject(j) |> Option.getWithDefault(Map.empty()) |> Map.get("attachment")
                    |> Option.map(arrayOf) |> Option.getWithDefault(Nil)
                    |> List.filterMap(JsonCodec.expectObject)
                    |> List.map(k -> { time = numOr("time", 0.0, k),
                                       name = Map.get("name", k) |> Option.flatMap(JsonCodec.expectString) }))));
        let alphas = objAt("slots", m) |> Map.toList |> List.filterMap(match (slotName, j) ->
            Map.get(slotName, slotNames) |> Option.flatMap(i ->
                alphaKeysOf(JsonCodec.expectObject(j) |> Option.getWithDefault(Map.empty())) |> Option.map(ks -> (i, ks))));
        let lastTime = bones |> List.flatMap(timesOf)
            |> List.append(attachments |> List.flatMap(match (_, ks) -> ks |> List.map(k -> k#time)))
            |> List.append(alphas |> List.flatMap(match (_, ks) -> ks |> List.map(k -> k#time)))
            |> List.foldLeft(Float64.max, 0.0);
        { name = name, duration = lastTime, bones = bones, attachments = attachments, alphas = alphas }

    /// slot の透明度のキー。4.1 からの "alpha"（value）と、"rgba"（color の末尾 2 桁・curve は 4 番目の値の 4 つ）を読む。
    /// rgb の色の変化は読まない。
    def alphaKeysOf(slotTimelines: Map[String, Json]): Option[List[Key1]] =
        let fromAlpha = Map.get("alpha", slotTimelines) |> Option.map(j -> arrayOf(j) |> List.filterMap(JsonCodec.expectObject)
            |> List.map(k -> { time = numOr("time", 0.0, k), value = numOr("value", 1.0, k), curve = curveOf(0, k) }));
        let fromRgba = Map.get("rgba", slotTimelines) |> Option.map(j -> arrayOf(j) |> List.filterMap(JsonCodec.expectObject)
            |> List.map(k -> { time = numOr("time", 0.0, k),
                               value = Map.get("color", k) |> Option.flatMap(JsonCodec.expectString)
                                   |> Option.flatMap(alphaOfHex) |> Option.getWithDefault(1.0),
                               curve = curveOf(3, k) }));
        match fromAlpha {
            case Some(ks) => Some(ks)
            case None     => fromRgba
        }

    def timesOf(t: BoneTimeline): List[Float64] = match t {
        case BoneTimeline.Rotate(_, ks)    => ks |> List.map(k -> k#time)
        case BoneTimeline.Translate(_, ks) => ks |> List.map(k -> k#time)
        case BoneTimeline.Scale(_, ks)     => ks |> List.map(k -> k#time)
    }

    /// shear など読まない種類は None。
    def boneTimelineOf(bone: Int32, kind: String, keys: List[Json]): Option[BoneTimeline] =
        let objs = keys |> List.filterMap(JsonCodec.expectObject);
        match kind {
            case "rotate"    => Some(BoneTimeline.Rotate(bone, objs |> List.map(key1Of)))
            case "translate" => Some(BoneTimeline.Translate(bone, objs |> List.map(key2Of(0.0))))
            case "scale"     => Some(BoneTimeline.Scale(bone, objs |> List.map(key2Of(1.0))))
            case _           => None
        }

    /// 3.x の "angle" も読む（4.0 で "value" へ名前が変わった）。
    def key1Of(m: Map[String, Json]): Key1 = {
        time = numOr("time", 0.0, m),
        value = numOr("value", numOr("angle", 0.0, m), m),
        curve = curveOf(0, m)
    }

    def key2Of(default: Float64, m: Map[String, Json]): Key2 = {
        time = numOr("time", 0.0, m),
        x = numOr("x", default, m),
        y = numOr("y", default, m),
        curveX = curveOf(0, m),
        curveY = curveOf(1, m)
    }

    /// 4.x の curve は "stepped" か、値ごとに 4 つずつ並んだ数の配列。channel 番目の 4 つを取る。
    /// 3.x の数 1 つの curve（0..1 に揃えた形）は読まずに Linear にする。
    def curveOf(channel: Int32, m: Map[String, Json]): Curve = match Map.get("curve", m) {
        case Some(JString("stepped")) => Curve.Stepped
        case Some(JArray(v))          =>
            let nums = v |> Vector.toList |> List.filterMap(JsonCodec.expectFloat) |> List.drop(channel * 4);
            match nums {
                case cx1 :: cy1 :: cx2 :: cy2 :: _ => Curve.Bezier({ cx1 = cx1, cy1 = cy1, cx2 = cx2, cy2 = cy2 })
                case _                              => Curve.Linear
            }
        case _                        => Curve.Linear
    }

    // ---- atlas のテキスト ----

    /// atlas のテキストを読む。ページは空行で区切られ、ページ名の行・ページの属性（size:）・region の並びが続く。
    /// rotate と offsets（余白を詰めた region）は読まない。4.x の "bounds:" と、古い形の "xy:" + "size:" の両方を読む。
    pub def parseAtlas(text: String): Atlas =
        let start = { expectPage = true, page = None, currentRegion = None, pages = Nil, regions = Map.empty() };
        let folded = TextSplit.lines(text) |> List.map(String.trim) |> List.foldLeft(atlasLine, start);
        { pages = List.reverse(folded#pages), regions = folded#regions }

    type alias AtlasState = {
        expectPage = Bool,
        page = Option[String],
        currentRegion = Option[String],
        pages = List[AtlasPage],
        regions = Map[String, AtlasRegion]
    }

    def atlasLine(acc: AtlasState, line: String): AtlasState =
        if (String.isEmpty(line)) { expectPage = true, currentRegion = None | acc }
        else if (acc#expectPage)
            { expectPage = false, page = Some(line), currentRegion = None,
              pages = { name = line, width = 0.0, height = 0.0 } :: acc#pages | acc }
        else match String.indexOf({ substr = ":" }, line) {
            case None    => { currentRegion = Some(line) | acc }
            case Some(i) =>
                let key = String.takeLeft(i, line) |> String.trim;
                let nums = String.dropLeft(i + 1, line) |> TextSplit.split(",")
                    |> List.filterMap(s -> Float64.fromString(String.trim(s)));
                match (acc#currentRegion, acc#page) {
                    case (Some(name), Some(page)) =>
                        let old = Map.get(name, acc#regions) |> Option.map(r -> r#rect)
                            |> Option.getWithDefault({ position = { x = 0.0, y = 0.0 }, size = { x = 0.0, y = 0.0 } });
                        { regions = Map.insert(name, { page = page, rect = regionField(key, nums, old) }, acc#regions) | acc }
                    case (None, _) => { pages = pageField(key, nums, acc#pages) | acc }
                    case _         => acc
                }
        }

    /// 今のページ（列の頭）の size: だけを読む。format・filter・repeat・pma は描き手が決めるので捨てる。
    def pageField(key: String, nums: List[Float64], pages: List[AtlasPage]): List[AtlasPage] = match (key, nums, pages) {
        case ("size", w :: h :: _, p :: rest) => { width = w, height = h | p } :: rest
        case _                                => pages
    }

    def regionField(key: String, nums: List[Float64], r: Rect2.Rect2): Rect2.Rect2 = match (key, nums) {
        case ("bounds", x :: y :: w :: h :: _) => { position = { x = x, y = y }, size = { x = w, y = h } }
        case ("xy", x :: y :: _)               => { position = { x = x, y = y } | r }
        case ("size", w :: h :: _)             => { size = { x = w, y = h } | r }
        case _                                 => r
    }

    // ---- JSON の小道具 ----

    def indexByName(names: List[String]): Map[String, Int32] =
        names |> List.mapWithIndex((i, n) -> (n, i)) |> List.toMap

    def numOr(key: String, default: Float64, m: Map[String, Json]): Float64 =
        Map.get(key, m) |> Option.flatMap(JsonCodec.expectFloat) |> Option.getWithDefault(default)

    def strOr(key: String, default: String, m: Map[String, Json]): String =
        Map.get(key, m) |> Option.flatMap(JsonCodec.expectString) |> Option.getWithDefault(default)

    def arrayOf(j: Json): List[Json] = match j {
        case JArray(v) => Vector.toList(v)
        case _         => Nil
    }

    def arrayAt(key: String, m: Map[String, Json]): List[Json] =
        Map.get(key, m) |> Option.map(arrayOf) |> Option.getWithDefault(Nil)

    def objAt(key: String, m: Map[String, Json]): Map[String, Json] =
        Map.get(key, m) |> Option.flatMap(JsonCodec.expectObject) |> Option.getWithDefault(Map.empty())
}
