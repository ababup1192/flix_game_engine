/// Spine の書き出し（skeleton の JSON 4.x と atlas のテキスト）を読む。
/// 公開された形式の説明だけを元に書いた読み手で、Spine Runtimes のコードは使っていない。
/// 読めるのは bones・slots・default skin の region・animations の bones（rotate / translate / scale）と
/// slots の attachment。mesh・deform・IK・shear・skin の切り替えは読まずに捨てる。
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
        attachments = List[(Int32, List[AttachmentKey])]
    }

    pub type alias Skeleton = {
        bones = List[Bone],
        slots = List[Slot],
        regions = Map[(String, String), RegionAttachment],
        animations = Map[String, Animation]
    }

    /// atlas の 1 ページ。regions は名前 → 絵の中の矩形（左上が原点の画素）。
    pub type alias Atlas = { page = String, regions = Map[String, Rect2.Rect2] }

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
                    regions = parseDefaultSkin(root),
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
        attachment = Map.get("attachment", m) |> Option.flatMap(JsonCodec.expectString)
    }

    /// RRGGBBAA の頭 6 桁。アルファは今は使わない（slot の色は掛ける色としてだけ使う）。
    def parseRgb(hex: String): Option[Color] =
        if (String.length(hex) < 6) None
        else Color.hex("#" + String.takeLeft(6, hex))

    /// 4.x の skins は配列で、"default" の物だけを読む。3.x の skins はオブジェクトなので、その default も読む。
    def parseDefaultSkin(root: Map[String, Json]): Map[(String, String), RegionAttachment] =
        let attachmentsOf = skin -> objAt("attachments", skin);
        let fromArray = arrayAt("skins", root) |> List.filterMap(JsonCodec.expectObject)
            |> List.find(s -> strOr("name", "", s) == "default") |> Option.map(attachmentsOf);
        let fromObject = objAt("skins", root) |> Map.get("default") |> Option.flatMap(JsonCodec.expectObject);
        let slotsMap = (match fromArray { case Some(s) => Some(s) case None => fromObject }) |> Option.getWithDefault(Map.empty());
        slotsMap |> Map.toList |> List.flatMap(match (slotName, perSlot) ->
            JsonCodec.expectObject(perSlot) |> Option.getWithDefault(Map.empty()) |> Map.toList
                |> List.filterMap(match (attName, a) ->
                    JsonCodec.expectObject(a) |> Option.flatMap(parseRegion(attName))
                        |> Option.map(r -> ((slotName, attName), r))))
            |> List.toMap

    /// type の無い attachment は region。region 以外（mesh・boundingbox など）は None。
    def parseRegion(attName: String, m: Map[String, Json]): Option[RegionAttachment] =
        if (strOr("type", "region", m) != "region") None
        else Some({
            path = Map.get("path", m) |> Option.flatMap(JsonCodec.expectString)
                |> Option.getWithDefault(strOr("name", attName, m)),
            x = numOr("x", 0.0, m),
            y = numOr("y", 0.0, m),
            rotation = numOr("rotation", 0.0, m),
            scaleX = numOr("scaleX", 1.0, m),
            scaleY = numOr("scaleY", 1.0, m),
            width = numOr("width", 32.0, m),
            height = numOr("height", 32.0, m)
        })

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
        let lastTime = bones |> List.flatMap(timesOf)
            |> List.append(attachments |> List.flatMap(match (_, ks) -> ks |> List.map(k -> k#time)))
            |> List.foldLeft(Float64.max, 0.0);
        { name = name, duration = lastTime, bones = bones, attachments = attachments }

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

    /// atlas のテキストを読む。最初のページだけ・rotate と offsets（余白を詰めた region）は読まない。
    /// 4.x の "bounds:" と、古い形の "xy:" + "size:" の両方を読む。
    pub def parseAtlas(text: String): Atlas =
        let lines = TextSplit.lines(text) |> List.map(String.trim) |> List.filter(l -> not String.isEmpty(l));
        let page = List.head(lines) |> Option.getWithDefault("");
        let step = (acc, line) -> match String.indexOf({ substr = ":" }, line) {
            case None    => { current = Some(line), regions = acc#regions }
            case Some(i) => match acc#current {
                case None       => acc
                case Some(name) =>
                    let key = String.takeLeft(i, line) |> String.trim;
                    let nums = String.dropLeft(i + 1, line) |> TextSplit.split(",")
                        |> List.filterMap(s -> Float64.fromString(String.trim(s)));
                    let old = Map.get(name, acc#regions)
                        |> Option.getWithDefault({ position = { x = 0.0, y = 0.0 }, size = { x = 0.0, y = 0.0 } });
                    { current = acc#current, regions = Map.insert(name, regionField(key, nums, old), acc#regions) }
            }
        };
        let folded = lines |> List.drop(1) |> List.foldLeft(step, { current = None, regions = Map.empty() });
        // ページの属性（size: filter: など）は region の名前の前に出るので current が None のまま捨てられる。
        { page = page, regions = folded#regions }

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
