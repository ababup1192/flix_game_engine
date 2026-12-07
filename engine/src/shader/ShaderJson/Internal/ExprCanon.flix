// ShaderJson.Internal.ExprCanon — 木の JSON の正規形（既定と同じ欄を落とす・色の字をそろえる）と、同じ部分式の括り出し（_s数字）。
// 往復の約束 read(write(t)) == canon(t) の canon。括り出しは 2 回当てても変わらない（先に _s数字 を埋め戻してから括り出す）。

pub mod ShaderJson.Internal.ExprCanon {
    import java.math.{BigDecimal => JBigDecimal}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString}
    use ShaderJson.Internal.ExprVocab.{PKind, paramsOf, fieldKeysOf, shadeFieldKeysOf, isGeneratedName}
    use ShaderJson.Internal.ExprJson.{kindOf, mapObject, mapArray, mapSecond, adjustKeys, namedPairOf, allSome, pairJson, stringAt}

    /// 正規形へ寄せてから括り出す。
    pub def canon(doc: Json): Json = hoistDoc(normalizeDoc(doc))

    // ── 正規形 ────────────────────────────────────────────

    /// shared と out の木を正規形へ（トップの name・cycleRate・note などはそのまま）。
    pub def normalizeDoc(doc: Json): Json =
        mapObject(top -> top |> Map.adjust(mapArray(normalizeBinding), "shared") |> Map.adjust(normalizeOut, "out"), doc)

    def normalizeBinding(item: Json): Json = mapSecond(normalizeField, item)

    def normalizeOut(out: Json): Json =
        mapObject(m -> m |> Map.adjust(normalizeShade, "shade") |> Map.adjust(normalizeField, "alpha"), out)

    def normalizeShade(shade: Json): Json = mapObject(normalizeShadeKeys, shade)

    def normalizeShadeKeys(m: Map[String, Json]): Map[String, Json] =
        let kind = kindOf(m);
        let colorKeys = if (kind == "rgb") Nil else "color" :: "lo" :: "hi" :: "a" :: "b" :: "c" :: "d" :: Nil;
        m |> adjustKeys(normalizeColor, colorKeys)
          |> adjustKeys(normalizeField, shadeFieldKeysOf(kind))
          |> Map.adjust(mapArray(normalizeStop), "stops")

    def normalizeStop(stop: Json): Json = mapSecond(normalizeColor, stop)

    /// {r,g,b} が 8 bit に丸まる値なら "#rrggbb" へ・# の無い 16 進の字には # を付ける。
    pub def normalizeColor(c: Json): Json = match c {
        case JString(s) if not String.startsWith({ prefix = "#" }, s) and not String.startsWith({ prefix = "@" }, s) => JString("#${s}")
        case JObject(m) => hexOf(m) |> Option.getWithDefault(c)
        case other      => other
    }

    def hexOf(m: Map[String, Json]): Option[Json] =
        forM (
            r <- byteAt("r", m);
            g <- byteAt("g", m);
            b <- byteAt("b", m)
        ) yield JString("#${hex2(r)}${hex2(g)}${hex2(b)}")

    def byteAt(key: String, m: Map[String, Json]): Option[Int32] =
        Map.get(key, m) |> Option.flatMap(JsonCodec.expectFloat) |> Option.flatMap(byteOfValue)

    /// 0..1 の値が n/255 ちょうどなら n。
    def byteOfValue(x: Float64): Option[Int32] =
        if (x < 0.0 or x > 1.0) None
        else Float64.tryToInt32(Float64.round(x * 255.0)) |> Option.filter(i -> Int32.toFloat64(i) / 255.0 == x)

    def hex2(n: Int32): String =
        let digits = "0123456789abcdef";
        "${String.charAt(n / 16, digits)}${String.charAt(Int32.remainder(n, 16), digits)}"

    /// 場の木を正規形へ: 表（ExprVocab.paramsOf）で省ける欄が既定と同じなら落とす・chan の省略は "r" と書く。
    pub def normalizeField(field: Json): Json = mapObject(normalizeFieldKeys, field)

    def normalizeFieldKeys(m: Map[String, Json]): Map[String, Json] =
        let kind = kindOf(m);
        let children = adjustKeys(normalizeField, fieldKeysOf(kind), m);
        let pruned = List.foldLeft((acc, kp) -> dropDefault(acc, fst(kp), snd(kp)), children, paramsOf(kind));
        withChan(kind, pruned)

    def withChan(kind: String, m: Map[String, Json]): Map[String, Json] =
        let takesChan = kind == "tex" or kind == "blur" or kind == "sceneColor" or kind == "vertexColor";
        if (takesChan and not Map.memberOf("chan", m)) Map.insert("chan", JString("r"), m) else m

    def dropDefault(m: Map[String, Json], key: String, pk: PKind): Map[String, Json] =
        match Map.get(key, m) {
            case Some(v) if isDefaultValue(pk, v) => Map.remove(key, m)
            case _                                => m
        }

    def isDefaultValue(pk: PKind, v: Json): Bool = match pk {
        case PKind.OptNum(d)    => JsonCodec.expectFloat(v) == Some(d)
        case PKind.OptInt(d)    => JsonCodec.expectFloat(v) == Some(d)
        case PKind.OptVec(x, y) => ShaderJson.Internal.ExprLower.vecEquals(v, x, y)
        case PKind.OptField(d)  => ShaderJson.Internal.ExprLower.isConstOf(v, d)
        case _                  => false
    }

    // ── 比べる形 ──────────────────────────────────────────

    /// 往復を比べる時の形: version・note・title を外し、数を値で比べられる字にそろえる（4.0 と 4.00 を同じに）。
    pub def forCompare(doc: Json): Json =
        sameNumbers(mapObject(top -> top |> Map.remove("version") |> Map.remove("note") |> Map.remove("title"), doc))

    def sameNumbers(j: Json): Json = match j {
        case JNumber(_) => JsonCodec.expectFloat(j) |> Option.map(x -> JNumber(JBigDecimal.valueOf(x))) |> Option.getWithDefault(j)
        case JObject(m) => JObject(Map.map(sameNumbers, m))
        case JArray(v)  => JArray(Vector.map(sameNumbers, v))
        case other      => other
    }

    // ── 括り出しの埋め戻し ──────────────────────────────────

    /// shared の [名前, 場] を読む（形が崩れていれば None）。
    pub def bindingsOf(top: Map[String, Json]): Option[List[(String, Json)]] = match Map.get("shared", top) {
        case None         => Some(Nil)
        case Some(shared) => JsonCodec.expectArray(shared) |> Option.flatMap(items -> allSome(namedPairOf, Vector.toList(items)))
    }

    def bindingsJson(bs: List[(String, Json)]): Json =
        JArray(List.toVector(List.map(nb -> pairJson(JString(fst(nb)), snd(nb)), bs)))

    /// _s数字 の shared を使う所へ埋め戻して外す。
    pub def inlineGenerated(doc: Json): Json = match doc {
        case JObject(top) =>
            bindingsOf(top)
                |> Option.filter(bs -> List.exists(nb -> isGeneratedName(fst(nb)), bs))
                |> Option.map(bs -> inlineInto(top, bs))
                |> Option.getWithDefault(doc)
        case other => other
    }

    def inlineInto(top: Map[String, Json], bs: List[(String, Json)]): Json =
        let (kept, env) = List.foldLeft((acc, nb) -> {
            let (ks, e) = acc;
            let (n, body) = nb;
            let body1 = substitute(e, body);
            if (isGeneratedName(n)) (ks, Map.insert(n, body1, e)) else ((n, body1) :: ks, e)
        }, (Nil, Map.empty()), bs);
        let top1 = Map.insert("shared", bindingsJson(List.reverse(kept)), top);
        JObject(Map.adjust(out -> substituteOut(env, out), "out", top1))

    def substituteOut(env: Map[String, Json], out: Json): Json =
        mapObject(m -> m |> Map.adjust(s -> substituteShade(env, s), "shade") |> Map.adjust(f -> substitute(env, f), "alpha"), out)

    def substituteShade(env: Map[String, Json], shade: Json): Json =
        mapObject(m -> adjustKeys(f -> substitute(env, f), shadeFieldKeysOf(kindOf(m)), m), shade)

    def substitute(env: Map[String, Json], field: Json): Json =
        if (Map.isEmpty(env)) field
        else mapObjectOr(m -> substituteIn(env, m, field), field)

    /// 物なら f の答え、物でなければそのまま。
    def mapObjectOr(f: Map[String, Json] -> Json, j: Json): Json =
        JsonCodec.expectObject(j) |> Option.map(f) |> Option.getWithDefault(j)

    def substituteIn(env: Map[String, Json], m: Map[String, Json], field: Json): Json =
        if (kindOf(m) == "use")
            stringAt("name", m) |> Option.flatMap(n -> Map.get(n, env)) |> Option.getWithDefault(field)
        else JObject(adjustKeys(f -> substitute(env, f), fieldKeysOf(kindOf(m)), m))

    // ── 括り出し ──────────────────────────────────────────

    /// 同じ部分式を _s数字 の shared へ括り出す（先に埋め戻すので何回当てても同じ）。
    pub def hoistDoc(doc: Json): Json =
        mapObjectOr(top -> bindingsOf(top) |> Option.map(bs -> ShaderJson.Internal.ExprHoist.hoistTop(top, bs))
                                           |> Option.getWithDefault(JObject(top)),
                    inlineGenerated(doc))

    pub def bindingsToJson(bs: List[(String, Json)]): Json = bindingsJson(bs)

}
