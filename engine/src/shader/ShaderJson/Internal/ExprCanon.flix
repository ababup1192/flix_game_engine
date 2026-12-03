// ShaderJson.Internal.ExprCanon — 木の JSON の正規形（既定と同じ欄を落とす・色の字をそろえる）と、同じ部分式の括り出し（_s数字）。
// 往復の約束 read(write(t)) == canon(t) の canon。括り出しは 2 回当てても変わらない（先に _s数字 を埋め戻してから括り出す）。

pub mod ShaderJson.Internal.ExprCanon {
    import java.math.{BigDecimal => JBigDecimal}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString}
    use ShaderJson.Internal.ExprVocab.{PKind, paramsOf, fieldKeysOf, hoistsInto, isGeneratedName}

    /// 正規形へ寄せてから括り出す。
    pub def canon(doc: Json): Json = hoistDoc(normalizeDoc(doc))

    // ── 正規形 ────────────────────────────────────────────

    /// shared と out の木を正規形へ（トップの name・cycleRate・note などはそのまま）。
    pub def normalizeDoc(doc: Json): Json = match doc {
        case JObject(top) =>
            let withShared = match Map.get("shared", top) {
                case Some(JArray(items)) => Map.insert("shared", JArray(Vector.map(normalizeBinding, items)), top)
                case _                   => top
            };
            JObject(Map.adjust(normalizeOut, "out", withShared))
        case other => other
    }

    def normalizeBinding(item: Json): Json = match item {
        case JArray(v) if Vector.length(v) == 2 => JArray(Vector#{ Vector.get(0, v), normalizeField(Vector.get(1, v)) })
        case other                              => other
    }

    def normalizeOut(out: Json): Json = match out {
        case JObject(m) => JObject(m |> Map.adjust(normalizeShade, "shade") |> Map.adjust(normalizeField, "alpha"))
        case other      => other
    }

    def normalizeShade(shade: Json): Json = match shade {
        case JObject(m) =>
            let colors = "color" :: "lo" :: "hi" :: "a" :: "b" :: "c" :: "d" :: Nil;
            let fields = match kindOf(m) {
                case "rgb" => "r" :: "g" :: "b" :: Nil
                case _     => "field" :: Nil
            };
            let m1 = if (kindOf(m) == "rgb") m else List.foldLeft((acc, k) -> Map.adjust(normalizeColor, k, acc), m, colors);
            let m2 = List.foldLeft((acc, k) -> Map.adjust(normalizeField, k, acc), m1, fields);
            JObject(Map.adjust(normalizeStops, "stops", m2))
        case other => other
    }

    def normalizeStops(stops: Json): Json = match stops {
        case JArray(v) => JArray(Vector.map(s -> match s {
            case JArray(pc) if Vector.length(pc) == 2 => JArray(Vector#{ Vector.get(0, pc), normalizeColor(Vector.get(1, pc)) })
            case other                                => other
        }, v))
        case other => other
    }

    /// {r,g,b} が 8 bit に丸まる値なら "#rrggbb" へ・# の無い 16 進の字には # を付ける。
    pub def normalizeColor(c: Json): Json = match c {
        case JString(s) if not String.startsWith({ prefix = "#" }, s) and not String.startsWith({ prefix = "@" }, s) => JString("#${s}")
        case JObject(m) => match (Option.flatMap(byteOf, Map.get("r", m)), Option.flatMap(byteOf, Map.get("g", m)), Option.flatMap(byteOf, Map.get("b", m))) {
            case (Some(r), Some(g), Some(b)) => JString("#${hex2(r)}${hex2(g)}${hex2(b)}")
            case _                           => c
        }
        case other => other
    }

    /// 0..1 の値が n/255 ちょうどなら n。
    pub def byteOf(j: Json): Option[Int32] = match j {
        case JNumber(bd) => match BigDecimal.tryToFloat64(bd) {
            case Some(x) if x >= 0.0 and x <= 1.0 =>
                let n = Float64.round(x * 255.0);
                match Float64.tryToInt32(n) {
                    case Some(i) if Int32.toFloat64(i) / 255.0 == x => Some(i)
                    case _                                         => None
                }
            case _ => None
        }
        case _ => None
    }

    def hex2(n: Int32): String =
        let digits = "0123456789abcdef";
        "${String.charAt(n / 16, digits)}${String.charAt(Int32.remainder(n, 16), digits)}"

    def kindOf(m: Map[String, Json]): String = match Map.get("kind", m) {
        case Some(JString(k)) => k
        case _                => ""
    }

    /// 場の木を正規形へ: 表（ExprVocab.paramsOf）で省ける欄が既定と同じなら落とす・chan の省略は "r" と書く。
    pub def normalizeField(field: Json): Json = match field {
        case JObject(m) =>
            let kind = kindOf(m);
            let children = List.foldLeft((acc, k) -> Map.adjust(normalizeField, k, acc), m, fieldKeysOf(kind));
            let pruned = List.foldLeft((acc, kp) -> dropDefault(acc, fst(kp), snd(kp)), children, paramsOf(kind));
            JObject(withChan(kind, pruned))
        case other => other
    }

    def withChan(kind: String, m: Map[String, Json]): Map[String, Json] =
        let takesChan = kind == "tex" or kind == "blur" or kind == "sceneColor" or kind == "vertexColor";
        if (takesChan and not Map.memberOf("chan", m)) Map.insert("chan", JString("r"), m) else m

    def dropDefault(m: Map[String, Json], key: String, pk: PKind): Map[String, Json] =
        match (Map.get(key, m), pk) {
            case (Some(v), PKind.OptNum(d))     => if (numValue(v) == Some(d)) Map.remove(key, m) else m
            case (Some(v), PKind.OptInt(d))     => if (numValue(v) == Some(d)) Map.remove(key, m) else m
            case (Some(v), PKind.OptVec(x, y))  => if (ShaderJson.Internal.ExprLower.vecEquals(v, x, y)) Map.remove(key, m) else m
            case (Some(v), PKind.OptField(d))   => if (ShaderJson.Internal.ExprLower.isConstOf(v, d)) Map.remove(key, m) else m
            case _                              => m
        }

    def numValue(j: Json): Option[Float64] = ShaderJson.Internal.ExprLower.numValue(j)

    // ── 比べる形 ──────────────────────────────────────────

    /// 往復を比べる時の形: version・note・title を外し、数を値で比べられる字にそろえる（4.0 と 4.00 を同じに）。
    pub def forCompare(doc: Json): Json = match doc {
        case JObject(top) => sameNumbers(JObject(top |> Map.remove("version") |> Map.remove("note") |> Map.remove("title")))
        case other        => sameNumbers(other)
    }

    def sameNumbers(j: Json): Json = match j {
        case JNumber(bd) => match BigDecimal.tryToFloat64(bd) {
            case Some(x) => JNumber(JBigDecimal.valueOf(x))
            case None    => j
        }
        case JObject(m) => JObject(Map.map(sameNumbers, m))
        case JArray(v)  => JArray(Vector.map(sameNumbers, v))
        case other      => other
    }

    // ── 括り出しの埋め戻し ──────────────────────────────────

    /// shared の [名前, 場] を読む（形が崩れていれば None）。
    pub def bindingsOf(top: Map[String, Json]): Option[List[(String, Json)]] = match Map.get("shared", top) {
        case None                => Some(Nil)
        case Some(JArray(items)) => Vector.foldRight((item, acc) -> Option.flatMap(rest -> match item {
            case JArray(v) if Vector.length(v) == 2 => match Vector.get(0, v) {
                case JString(n) => Some((n, Vector.get(1, v)) :: rest)
                case _          => None
            }
            case _ => None
        }, acc), Some(Nil), items)
        case Some(_) => None
    }

    def bindingsJson(bs: List[(String, Json)]): Json =
        JArray(List.toVector(List.map(nb -> JArray(Vector#{ JString(fst(nb)), snd(nb) }), bs)))

    /// _s数字 の shared を使う所へ埋め戻して外す。
    pub def inlineGenerated(doc: Json): Json = match doc {
        case JObject(top) => match bindingsOf(top) {
            case Some(bs) if List.exists(nb -> isGeneratedName(fst(nb)), bs) =>
                let (kept, env) = List.foldLeft((acc, nb) -> {
                    let (ks, e) = acc;
                    let (n, body) = nb;
                    let body1 = substitute(e, body);
                    if (isGeneratedName(n)) (ks, Map.insert(n, body1, e)) else ((n, body1) :: ks, e)
                }, (Nil, Map.empty()), bs);
                let top1 = Map.insert("shared", bindingsJson(List.reverse(kept)), top);
                JObject(Map.adjust(out -> substituteOut(env, out), "out", top1))
            case _ => doc
        }
        case other => other
    }

    def substituteOut(env: Map[String, Json], out: Json): Json = match out {
        case JObject(m) => JObject(m |> Map.adjust(s -> substituteShade(env, s), "shade") |> Map.adjust(f -> substitute(env, f), "alpha"))
        case other      => other
    }

    def substituteShade(env: Map[String, Json], shade: Json): Json = match shade {
        case JObject(m) => JObject(List.foldLeft((acc, k) -> Map.adjust(f -> substitute(env, f), k, acc), m, "field" :: shadeChannels(m)))
        case other      => other
    }

    def shadeChannels(m: Map[String, Json]): List[String] =
        if (kindOf(m) == "rgb") "r" :: "g" :: "b" :: Nil else Nil

    def substitute(env: Map[String, Json], field: Json): Json =
        if (Map.isEmpty(env)) field
        else match field {
            case JObject(m) => match (kindOf(m), Map.get("name", m)) {
                case ("use", Some(JString(n))) => Map.get(n, env) |> Option.getWithDefault(field)
                case (kind, _)                 => JObject(List.foldLeft((acc, k) -> Map.adjust(f -> substitute(env, f), k, acc), m, fieldKeysOf(kind)))
            }
            case other => other
        }

    // ── 括り出し ──────────────────────────────────────────

    /// 同じ部分式を _s数字 の shared へ括り出す（先に埋め戻すので何回当てても同じ）。
    pub def hoistDoc(doc: Json): Json = match inlineGenerated(doc) {
        case JObject(top) => match bindingsOf(top) {
            case Some(bs) => ShaderJson.Internal.ExprHoist.hoistTop(top, bs)
            case None     => JObject(top)
        }
        case other => other
    }

    pub def bindingsToJson(bs: List[(String, Json)]): Json = bindingsJson(bs)

}
