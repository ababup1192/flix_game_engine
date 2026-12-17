pub mod GltfMorph {
    use Util.Json.Json
    import java.lang.Float

    /// 頂点順の xyz 差分。法線を持たないターゲットの normals は全要素ゼロ。
    pub type alias Target = { positions = Vector[Float64], normals = Vector[Float64] }

    /// ロード時に一度だけ作る名前付き差分。描画時は再構築せず名前で引く。
    pub type alias Targets = Map[String, Target]

    type alias Obj = Map[String, Json]
    type alias Source = { bytes = Vector[Int8], start = Int32, length = Int32, views = Vector[Obj], accessors = Vector[Obj] }
    type alias Span = { at = Int32, count = Int32, zero = Bool }

    /// Model3d.decode と同じ GLB から、primitive 順に名前付きのローカル差分を読む。
    /// 1 ノードに付いたスキン付きメッシュ 1 個。extras.targetNames は全 primitive 共通。
    /// 差分は連続した FLOAT VEC3 の POSITION と任意の NORMAL。sparse と TANGENT は非対応。
    /// 表情の重みは呼び出し側で指定する。min/max がともにゼロで法線差分もないものは省略。
    pub def decode(bytes: Vector[Int8]): Result[String, Vector[Targets]] =
        chunks(bytes) |> Result.flatMap(pair -> {
            let (root, start) = pair;
            forM (
                buffers <- objects("buffers", root);
                buffer <- only("buffers", buffers);
                length <- number("byteLength", buffer);
                _ <- check(not Map.memberOf("uri", buffer) and length <= Vector.length(bytes) - start and
                           Vector.length(bytes) - start - length <= 3, "内蔵された 1 個の BIN バッファが必要です");
                meshes <- objects("meshes", root);
                mesh <- only("meshes", meshes);
                nodes <- objects("nodes", root);
                node <- only("mesh nodes", Vector.filter(n -> Map.memberOf("mesh", n), nodes));
                index <- number("mesh", node);
                _ <- check(index == 0 and Map.memberOf("skin", node), "スキン付きメッシュが必要です");
                names <- targetNames(mesh);
                prims <- objects("primitives", mesh);
                _ <- check(Vector.length(prims) > 0, "primitives が空です");
                views <- objects("bufferViews", root);
                accessors <- objects("accessors", root);
                src <- Ok({ bytes = bytes, start = start, length = length, views = views, accessors = accessors });
                parts <- Vector.toList(prims) |> Result.traverse(primitive(src, names))
            ) yield List.toVector(parts)
        }) |> Result.mapErr(why -> "GltfMorph: ${why}")

    def check(ok: Bool, why: String): Result[String, Unit] = if (ok) Ok(()) else Err(why)

    def u16(bytes: Vector[Int8], at: Int32): Int32 =
        Int32.bitwiseAnd(Int8.toInt32(Vector.get(at, bytes)), 255) +
        256 * Int32.bitwiseAnd(Int8.toInt32(Vector.get(at + 1, bytes)), 255)

    def bits(bytes: Vector[Int8], at: Int32): Int32 =
        Int32.bitwiseOr(u16(bytes, at), Int32.leftShift(u16(bytes, at + 2), 16))

    def chunks(bytes: Vector[Int8]): Result[String, (Obj, Int32)] =
        let n = Vector.length(bytes);
        if (n < 28 or bits(bytes, 0) != 0x46546C67 or bits(bytes, 4) != 2 or bits(bytes, 8) != n)
            Err("GLB 2 のヘッダーまたは全長が不正です")
        else {
            let size = bits(bytes, 12);
            if (size <= 0 or size > n - 28 or Int32.remainder(size, 4) != 0 or bits(bytes, 16) != 0x4E4F534A)
                Err("JSON チャンクが不正です")
            else if (bits(bytes, 20 + size) != n - 28 - size or bits(bytes, 24 + size) != 0x004E4942 or Int32.remainder(n, 4) != 0)
                Err("JSON の直後に BIN チャンクが必要です")
            else {
                // Vector.slice は画像を含む GLB 全体をコピーするため、JSON の範囲だけを読む。
                let text = Vector.range(20, 20 + size) |> Vector.map(i -> Vector.get(i, bytes)) |> String.fromBytes |> String.trim;
                forM (
                    json <- Util.Json.parse(text) |> Result.mapErr(e -> "JSON: ${e}");
                    root <- JsonCodec.expectObject(json) |> Option.toOk("JSON のルートがオブジェクトではありません")
                ) yield (root, 28 + size)
            }
        }

    def objects(key: String, obj: Obj): Result[String, Vector[Obj]] =
        Map.get(key, obj) |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectObject))
            |> Option.map(List.toVector) |> Option.toOk("${key} はオブジェクトの配列が必要です")

    def only(key: String, items: Vector[Obj]): Result[String, Obj] =
        if (Vector.length(items) == 1) Ok(Vector.get(0, items)) else Err("${key} は 1 件のみ対応します")

    def object(key: String, obj: Obj): Result[String, Obj] =
        Map.get(key, obj) |> Option.flatMap(JsonCodec.expectObject) |> Option.toOk("${key} がありません")

    def number(key: String, obj: Obj): Result[String, Int32] =
        match Map.get(key, obj) |> Option.flatMap(JsonCodec.expectFloat) {
            case Some(x) if x >= 0.0 and x <= 2147483647.0 and Float64.floor(x) == x => Ok(Float64.truncateToInt32(x))
            case _ => Err("${key} に 0 以上の整数が必要です")
        }

    def optionalNumber(key: String, fallback: Int32, obj: Obj): Result[String, Int32] =
        if (Map.memberOf(key, obj)) number(key, obj) else Ok(fallback)

    def targetNames(mesh: Obj): Result[String, List[String]] =
        forM (
            extras <- object("extras", mesh);
            names <- Map.get("targetNames", extras) |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectString))
                     |> Option.toOk("extras.targetNames に名前の配列が必要です");
            _ <- check(not List.isEmpty(names) and not List.exists(s -> String.trim(s) == "", names) and
                       List.length(names) == Set.size(List.toSet(names)), "targetNames が空か重複しています")
        ) yield names

    def primitive(src: Source, names: List[String], prim: Obj): Result[String, Targets] =
        forM (
            attrs <- object("attributes", prim);
            base <- accessor(src, "POSITION", attrs);
            count <- number("count", base);
            _ <- check(count > 0 and Map.memberOf("NORMAL", attrs), "元メッシュの頂点と法線が必要です");
            targets <- objects("targets", prim);
            _ <- check(Vector.length(targets) == List.length(names), "targets と targetNames の個数が違います");
            entries <- List.zip(names, Vector.toList(targets)) |> Result.traverse(pair -> {
                let (name, target) = pair;
                readTarget(src, count, target)
                    |> Result.mapErr(why -> "${name}: ${why}")
                    |> Result.map(Option.map(t -> (name, t)))
            })
        ) yield (List.filterMap(identity, entries) |> List.toMap)

    def accessor(src: Source, key: String, obj: Obj): Result[String, Obj] =
        number(key, obj) |> Result.flatMap(i -> Vector.nth(i, src#accessors) |> Option.toOk("accessors[${i}] がありません"))

    def allZero(key: String, acc: Obj): Bool =
        match Map.get(key, acc) |> Option.flatMap(JsonCodec.decodeList(JsonCodec.expectFloat)) {
            case Some(a :: b :: c :: Nil) => a == 0.0 and b == 0.0 and c == 0.0
            case _ => false
        }

    def span(src: Source, count: Int32, key: String, obj: Obj): Result[String, Span] =
        forM (
            acc <- accessor(src, key, obj);
            n <- number("count", acc);
            component <- number("componentType", acc);
            _ <- check(n == count and component == 5126 and JsonCodec.stringOr("type", "", acc) == "VEC3"
                       and not Map.memberOf("sparse", acc) and not JsonCodec.boolOr("normalized", false, acc),
                       "${key} は元の頂点数と同じ連続 FLOAT VEC3 が必要です");
            i <- number("bufferView", acc);
            view <- Vector.nth(i, src#views) |> Option.toOk("bufferViews[${i}] がありません");
            buffer <- number("buffer", view);
            stride <- optionalNumber("byteStride", 12, view);
            _ <- check(buffer == 0 and stride == 12, "未対応のバッファまたはストライドです");
            offset <- optionalNumber("byteOffset", 0, view);
            length <- number("byteLength", view);
            inner <- optionalNumber("byteOffset", 0, acc);
            _ <- check(offset <= src#length and length <= src#length - offset and inner <= length and
                       n <= (length - inner) / 12 and Int32.remainder(inner, 4) == 0 and Int32.remainder(offset, 4) == 0,
                       "${key} のバイト範囲またはアライメントが不正です")
        ) yield { at = src#start + offset + inner, count = n, zero = allZero("min", acc) and allZero("max", acc) }

    def values(src: Source, span3: Span): Result[String, Vector[Float64]] =
        let xyz = Vector.range(0, span3#count * 3) |> Vector.map(k -> {
            let x = Float32.toFloat64(Float.intBitsToFloat(bits(src#bytes, span3#at + 4 * k)));
            if (Int32.remainder(k, 3) == 0) 0.0 - x else x
        });
        if (Vector.exists(x -> Float64.isInfinite(x) or Float64.isNan(x), xyz)) Err("差分に有限でない値があります")
        else Ok(xyz)

    def readTarget(src: Source, count: Int32, obj: Obj): Result[String, Option[Target]] =
        let hasNormal = Map.memberOf("NORMAL", obj);
        if (Map.size(obj) != (if (hasNormal) 2 else 1)) Err("POSITION と NORMAL のみ対応します")
        else span(src, count, "POSITION", obj) |> Result.flatMap(pos -> {
            if (pos#zero and not hasNormal) Ok(None)
            else forM (
                positions <- values(src, pos);
                normals <- if (hasNormal) span(src, count, "NORMAL", obj) |> Result.flatMap(values(src))
                           else Ok(Vector.repeat(3 * count, 0.0))
            ) yield Some({ positions = positions, normals = normals })
        })
}
