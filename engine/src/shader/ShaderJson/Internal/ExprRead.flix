// ShaderJson.Internal.ExprRead — ShaderDoc の JSON の前段: 式の字と場の欄の数を kind の JSON へ開き、properties を外し、同じ部分式を括り出す。
// 出した JSON は ShaderJson の木の読みがそのまま読む（既定値・Ref の前方参照・色票の検査は木の読みに任せる）。
// 式も properties も無い文書（木の形だけの文書）は 1 字も変えずに返す。

pub mod ShaderJson.Internal.ExprRead {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString}
    use Util.Json.JsonError
    use ShaderJson.Internal.ExprLower.{Ctx, Prop}
    use ShaderJson.Internal.ExprVocab.fieldKeysOf

    /// 前段: 木の JSON へ開く。誤りは「場所の何字目: 文」の 1 行。
    pub def expand(palette: Map[String, Color], json: Json): Result[JsonError, Json] = match json {
        case JObject(top) =>
            forM (
                _   <- checkReservedShared(top);
                out <- (if (usesExpr(top)) expandTop(palette, top) else Ok(json))
            ) yield out
        case other => Ok(other)
    }

    def err(msg: String): JsonError = ShaderJson.err(msg)

    /// `_s数字` で始まる名前は括り出しが使うので、利用者の shared に使わせない。
    pub def isReservedName(name: String): Bool =
        String.length(name) > 2 and String.startsWith({ prefix = "_s" }, name) and Char.isAsciiDigit(String.charAt(2, name))

    def checkReservedShared(top: Map[String, Json]): Result[JsonError, Unit] =
        match List.find(isReservedName, sharedNames(top)) {
            case Some(n) => Err(err("shared \"${n}\": _s と数字で始まる名前は使えない（同じ部分式を括り出す名前に取ってある）"))
            case None    => Ok()
        }

    def sharedNames(top: Map[String, Json]): List[String] = match Map.get("shared", top) {
        case Some(JArray(items)) => Vector.toList(items) |> List.filterMap(item -> match item {
            case JArray(v) if Vector.length(v) == 2 => match Vector.get(0, v) {
                case JString(n) => Some(n)
                case _          => None
            }
            case _ => None
        })
        case _ => Nil
    }

    // ── 式を使っているか ────────────────────────────────────

    def usesExpr(top: Map[String, Json]): Bool =
        Map.memberOf("properties", top) or sharedUsesExpr(top) or outUsesExpr(Map.get("out", top))

    def sharedUsesExpr(top: Map[String, Json]): Bool = match Map.get("shared", top) {
        case Some(JArray(items)) => Vector.exists(item -> match item {
            case JArray(v) if Vector.length(v) == 2 => fieldUsesExpr(Vector.get(1, v))
            case _                                  => false
        }, items)
        case _ => false
    }

    def outUsesExpr(out: Option[Json]): Bool = match out {
        case Some(JObject(m)) => shadeUsesExpr(Map.get("shade", m)) or (Map.get("alpha", m) |> Option.exists(fieldUsesExpr))
        case _                => false
    }

    def shadeUsesExpr(shade: Option[Json]): Bool = match shade {
        case Some(JString(_)) => true
        case Some(JObject(m)) => List.exists(k -> Map.get(k, m) |> Option.exists(fieldUsesExpr), shadeFieldKeys(m))
        case _                => false
    }

    def shadeFieldKeys(m: Map[String, Json]): List[String] = match Map.get("kind", m) {
        case Some(JString("rgb")) => "r" :: "g" :: "b" :: Nil
        case _                    => "field" :: Nil
    }

    def fieldUsesExpr(j: Json): Bool = match j {
        case JString(_) => true
        case JNumber(_) => true
        case JObject(m) => List.foldLeft((b, k) -> b or (Map.get(k, m) |> Option.exists(fieldUsesExpr)), false, fieldKeysOf(kindName(m)))
        case _          => false
    }

    def kindName(m: Map[String, Json]): String = match Map.get("kind", m) {
        case Some(JString(k)) => k
        case _                => ""
    }

    // ── 開く ──────────────────────────────────────────────

    def expandTop(palette: Map[String, Color], top: Map[String, Json]): Result[JsonError, Json] =
        forM (
            props    <- readProps(top);
            _        <- checkSharedNames(props, top);
            cycle    <- cycleRateOf(top);
            body     <- expandBody({ props = props, shared = Set.empty(), palette = palette, cycleRate = cycle }, top)
        ) yield body

    def expandBody(ctx0: Ctx, top: Map[String, Json]): Result[JsonError, Json] =
        forM (
            sharedJ  <- expandShared(ctx0, Map.get("shared", top));
            outJ     <- expandOut({ shared = List.toSet(sharedNames(top)) | ctx0 }, Map.get("out", top))
        ) yield {
            let top1 = top |> Map.remove("properties");
            let top2 = match sharedJ { case Some(s) => Map.insert("shared", s, top1) case None => top1 };
            let top3 = match outJ { case Some(o) => Map.insert("out", o, top2) case None => top2 };
            ShaderJson.Internal.ExprCanon.hoistDoc(JObject(top3))
        }

    def cycleRateOf(top: Map[String, Json]): Result[JsonError, Float64] = match Map.get("cycleRate", top) {
        case Some(JNumber(bd)) => Ok(BigDecimal.tryToFloat64(bd) |> Option.getWithDefault(0.0))
        case _                 => Ok(0.0)
    }

    /// 組み込みの名前・関数の名前とぶつかる名前か。
    def takenNames(): Set[String] =
        List.toSet(List.append(ShaderJson.Internal.ExprVocab.builtinNames(), ShaderJson.Internal.ExprVocab.knownFunctions()))

    def isTakenName(n: String): Bool = Set.memberOf(n, takenNames())

    def readProps(top: Map[String, Json]): Result[JsonError, Map[String, Prop]] = match Map.get("properties", top) {
        case None             => Ok(Map.empty())
        case Some(JObject(m)) => Map.foldLeftWithKey((acc, k, v) -> Result.flatMap(ps -> readProp(k, v) |> Result.map(p -> Map.insert(k, p, ps)), acc), Ok(Map.empty()), m)
        case Some(_)          => Err(err("properties は {\"名前\": 値, ..} の形で書く"))
    }

    def readProp(name: String, v: Json): Result[JsonError, Prop] =
        if (not ShaderDoc.paramNameOk(name)) Err(err("properties \"${name}\": 名前は英数字と _"))
        else if (isReservedName(name)) Err(err("properties \"${name}\": _s と数字で始まる名前は使えない（同じ部分式を括り出す名前に取ってある）"))
        else if (isTakenName(name)) Err(err("properties \"${name}\": 組み込みの名前・関数の名前とぶつかる"))
        else propValue(name, v)

    def propValue(name: String, v: Json): Result[JsonError, Prop] = match v {
        case JNumber(bd) => match BigDecimal.tryToFloat64(bd) {
            case Some(x) => Ok(Prop.PNum(v, x))
            case None    => Err(err("properties \"${name}\": 数が大きすぎる"))
        }
        case JString(s) if String.startsWith({ prefix = "@" }, s) or String.startsWith({ prefix = "#" }, s) => Ok(Prop.PColor(s))
        case JArray(xy) if Vector.length(xy) == 2 => match (Vector.get(0, xy), Vector.get(1, xy)) {
            case (JNumber(x), JNumber(y)) => Ok(Prop.PVec(JNumber(x), JNumber(y),
                                                BigDecimal.tryToFloat64(x) |> Option.getWithDefault(0.0),
                                                BigDecimal.tryToFloat64(y) |> Option.getWithDefault(0.0)))
            case _                        => Err(err("properties \"${name}\": vec2 は [数, 数]"))
        }
        case _ => Err(err("properties \"${name}\": 値は数・色（\"#rrggbb\"・\"@名前\"）・[x, y] のどれか"))
    }

    /// 式で引く shared の名前は、properties・組み込み・関数の名前とぶつけない。
    def checkSharedNames(props: Map[String, Prop], top: Map[String, Json]): Result[JsonError, Unit] =
        let taken = takenNames();
        match List.find(n -> Map.memberOf(n, props) or Set.memberOf(n, taken), sharedNames(top)) {
            case Some(n) => Err(err("shared \"${n}\": properties・組み込みの名前・関数の名前とぶつかる"))
            case None    => Ok()
        }

    def expandShared(ctx: Ctx, shared: Option[Json]): Result[JsonError, Option[Json]] = match shared {
        case Some(JArray(items)) => expandBindings(ctx, Vector.toList(items), Nil) |> Result.map(xs -> Some(JArray(List.toVector(xs))))
        case _                   => Ok(None)
    }

    def expandBindings(ctx: Ctx, items: List[Json], acc: List[Json]): Result[JsonError, List[Json]] = match items {
        case Nil => Ok(List.reverse(acc))
        case item :: rest => match item {
            case JArray(v) if Vector.length(v) == 2 => match Vector.get(0, v) {
                case JString(n) =>
                    expandField(ctx, "shared \"${n}\"", Vector.get(1, v)) |> Result.flatMap(f ->
                        expandBindings({ shared = Set.insert(n, ctx#shared) | ctx }, rest, JArray(Vector#{ JString(n), f }) :: acc))
                case _ => expandBindings(ctx, rest, item :: acc)
            }
            case _ => expandBindings(ctx, rest, item :: acc)
        }
    }

    def expandOut(ctx: Ctx, out: Option[Json]): Result[JsonError, Option[Json]] = match out {
        case Some(JObject(m)) =>
            forM (
                shade <- optExpand(Map.get("shade", m), j -> expandShade(ctx, "out.shade", j));
                alpha <- optExpand(Map.get("alpha", m), j -> expandField(ctx, "out.alpha", j))
            ) yield {
                let m1 = match shade { case Some(s) => Map.insert("shade", s, m) case None => m };
                Some(JObject(match alpha { case Some(a) => Map.insert("alpha", a, m1) case None => m1 }))
            }
        case other => Ok(other)
    }

    def optExpand(j: Option[Json], f: Json -> Result[JsonError, Json]): Result[JsonError, Option[Json]] = match j {
        case Some(x) => f(x) |> Result.map(Some)
        case None    => Ok(None)
    }

    /// 場を置く欄: 字は式・数は const・kind の物は場の欄だけ開く。
    pub def expandField(ctx: Ctx, place: String, j: Json): Result[JsonError, Json] = match j {
        case JString(src) =>
            ShaderJson.Internal.ExprLower.lowerFieldSrc(ctx, src)
                |> Result.mapErr(e -> err(ShaderJson.Internal.ExprParser.message(place, src, e)))
        case JNumber(_) => Ok(JObject(Map#{ "kind" => JString("const"), "value" => j }))
        case JObject(m) => expandKeys(ctx, place, m, fieldKeysOf(kindName(m)), expandField) |> Result.map(JObject)
        case other      => Ok(other)
    }

    /// 色を置く欄: 字は色の式・kind の物は場の欄だけ開く。
    def expandShade(ctx: Ctx, place: String, j: Json): Result[JsonError, Json] = match j {
        case JString(src) =>
            ShaderJson.Internal.ExprLower.lowerShadeSrc(ctx, src)
                |> Result.mapErr(e -> err(ShaderJson.Internal.ExprParser.message(place, src, e)))
        case JObject(m) => expandKeys(ctx, place, m, shadeFieldKeys(m), expandField) |> Result.map(JObject)
        case other      => Ok(other)
    }

    def expandKeys(ctx: Ctx, place: String, m: Map[String, Json], keys: List[String],
                   f: (Ctx, String, Json) -> Result[JsonError, Json]): Result[JsonError, Map[String, Json]] =
        List.foldLeft((acc, k) -> Result.flatMap(mm -> match Map.get(k, mm) {
            case Some(child) => f(ctx, "${place}.${k}", child) |> Result.map(c -> Map.insert(k, c, mm))
            case None        => Ok(mm)
        }, acc), Ok(m), keys)

}
