// ShaderJson.Internal.ExprWriter — 木の JSON（kind の物）を式の字の文書（version 2）へ書く。
// 書いた字を ExprRead で読み戻すと canon（ExprCanon）の木になる（計画の「正規形と往復」の表）。
// 変換の鎖が座標を読む葉で終わる時だけ座標の形（fbm(uv * 5.0)）で書き、それ以外は包む形（scaled(x, factor: 5.0)）で書く。

pub mod ShaderJson.Internal.ExprWriter {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString, JBool}
    use ShaderJson.Internal.ExprVocab.{PKind, paramsOf, leafKindOf, funcOf, unaryFuncOf}
    use ShaderJson.Internal.ExprJson.{pairOf, pairJson, insertSome}

    /// 式の字と、その強さ（1 = + -・2 = * /・3 = 前置きの -・4 = それ以上分けない）。
    type alias Text = (String, Int32)

    /// 木の文書を式の文書へ。_s数字 の shared は使う所へ埋め戻して書く。
    pub def writeDoc(doc: Json): Result[String, Json] =
        JsonCodec.expectObject(ShaderJson.Internal.ExprCanon.inlineGenerated(doc))
            |> Option.toOk("ShaderDoc は JSON の物（{..}）")
            |> Result.flatMap(writeTop)

    def writeTop(top: Map[String, Json]): Result[String, Json] =
        forM (
            shared <- writeShared(Map.get("shared", top));
            out    <- writeOut(Map.get("out", top))
        ) yield {
            let version = Util.Json.parse("2") |> Result.getWithDefault(Util.Json.Json.JNull);
            JObject(top |> Map.insert("version", version) |> insertSome("shared", shared) |> Map.insert("out", out))
        }

    def writeShared(shared: Option[Json]): Result[String, Option[Json]] = match shared {
        case None => Ok(None)
        case Some(JArray(items)) => traverse(writeBinding, Vector.toList(items)) |> Result.map(xs -> Some(JArray(List.toVector(xs))))
        case Some(_) => Err("shared は [[名前, 場], ..]")
    }

    def writeBinding(item: Json): Result[String, Json] =
        pairOf(item) |> Option.toOk("shared の 1 つは [名前, 場]") |> Result.flatMap(p ->
            JsonCodec.expectString(fst(p)) |> Option.toOk("shared の名前は字") |> Result.flatMap(n ->
                forM (_ <- checkRefName(n); f <- fieldSlot(snd(p))) yield pairJson(JString(n), f)))

    def writeOut(out: Option[Json]): Result[String, Json] = match out {
        case Some(JObject(m)) =>
            forM (
                shadeJ <- (Map.get("shade", m) |> Option.toOk("out に shade が無い"));
                shade  <- writeShade(shadeJ);
                alphaJ <- (Map.get("alpha", m) |> Option.toOk("out に alpha が無い"));
                alpha  <- fieldSlot(alphaJ)
            ) yield JObject(m |> Map.insert("shade", JString(shade)) |> Map.insert("alpha", alpha))
        case _ => Err("out が無い")
    }

    /// 場の欄: 定数は JSON の数のまま・それ以外は式の字。
    def fieldSlot(field: Json): Result[String, Json] = match constOf(field) {
        case Some(n) => Ok(n)
        case None    => writeField(field) |> Result.map(t -> JString(fst(t)))
    }

    def traverse(f: a -> Result[String, b], xs: List[a]): Result[String, List[b]] =
        traverseFrom(f, xs, Nil)

    def traverseFrom(f: a -> Result[String, b], xs: List[a], acc: List[b]): Result[String, List[b]] = match xs {
        case Nil       => Ok(List.reverse(acc))
        case x :: rest => f(x) |> Result.flatMap(y -> traverseFrom(f, rest, y :: acc))
    }

    def checkRefName(n: String): Result[String, Unit] =
        let ident = not String.isEmpty(n) and (Char.isLetter(String.charAt(0, n)) or String.charAt(0, n) == '_') and ShaderDoc.paramNameOk(n);
        if (not ident) Err("shared の名前 '${n}' は式の名前として書けない（英字で始まる英数字と _）")
        else if (List.memberOf(n, ShaderJson.Internal.ExprVocab.builtinNames()) or List.memberOf(n, ShaderJson.Internal.ExprVocab.knownFunctions()))
            Err("shared の名前 '${n}' は組み込みの名前・関数の名前とぶつかる")
        else Ok()

    // ── JSON の小物 ──────────────────────────────────────────

    def kindOf(m: Map[String, Json]): String = match Map.get("kind", m) {
        case Some(JString(k)) => k
        case _                => ""
    }

    def strOf(key: String, m: Map[String, Json]): String = match Map.get(key, m) {
        case Some(JString(s)) => s
        case _                => ""
    }

    def constOf(field: Json): Option[Json] = match field {
        case JObject(m) if kindOf(m) == "const" => Map.get("value", m)
        case _                                  => None
    }

    def numText(j: Json): Result[String, String] = match j {
        case JNumber(bd) => Ok(BigDecimal.toPlainString(bd))
        case _           => Err("数の欄に数でない物 ${Util.Json.toCompactString(j)}")
    }

    def child(key: String, m: Map[String, Json]): Result[String, Json] =
        Map.get(key, m) |> Option.toOk("${kindOf(m)} に ${key} が無い")

    def atom(t: Text, need: Int32): String = if (snd(t) < need) "(${fst(t)})" else fst(t)

    def axisXy(m: Map[String, Json]): String = if (strOf("axis", m) == "v") "y" else "x"

    // ── 場 ───────────────────────────────────────────────

    pub def writeField(field: Json): Result[String, Text] = match field {
        case JObject(m) => writeKind(kindOf(m), m)
        case _          => Err("場は {\"kind\": ..} の物（${Util.Json.toCompactString(field)}）")
    }

    def writeKind(kind: String, m: Map[String, Json]): Result[String, Text] = match kind {
        case "const"  => child("value", m) |> Result.flatMap(numText) |> Result.map(s -> (s, 4))
        case "use"    => let n = strOf("name", m); checkRefName(n) |> Result.map(_ -> (n, 4))
        case "math2"  => writeMath2(m)
        case "math1"  => writeMath1(m)
        case "pow"    => forM (x <- child("of", m) |> Result.flatMap(writeField); p <- child("p", m) |> Result.flatMap(numText)) yield ("pow(${fst(x)}, ${p})", 4)
        case "smoothstep" =>
            forM (lo <- child("lo", m) |> Result.flatMap(numText); hi <- child("hi", m) |> Result.flatMap(numText);
                  x <- child("of", m) |> Result.flatMap(writeField)) yield ("smoothstep(${lo}, ${hi}, ${fst(x)})", 4)
        case "mix"    =>
            forM (a <- child("a", m) |> Result.flatMap(writeField); b <- child("b", m) |> Result.flatMap(writeField);
                  t <- child("t", m) |> Result.flatMap(numText)) yield ("mix(${fst(a)}, ${fst(b)}, ${t})", 4)
        case "blend"  =>
            forM (a <- child("a", m) |> Result.flatMap(writeField); b <- child("b", m) |> Result.flatMap(writeField);
                  by <- child("by", m) |> Result.flatMap(writeField)) yield ("blend(${fst(a)}, ${fst(b)}, ${fst(by)})", 4)
        case _        => writeMore(kind, m)
    }

    def writeMath2(m: Map[String, Json]): Result[String, Text] =
        forM (
            a <- child("a", m) |> Result.flatMap(writeField);
            b <- child("b", m) |> Result.flatMap(writeField)
        ) yield match strOf("op", m) {
            case "add" => ("${atom(a, 1)} + ${atom(b, 2)}", 1)
            case "sub" => ("${atom(a, 1)} - ${atom(b, 2)}", 1)
            case "mul" => ("${atom(a, 2)} * ${atom(b, 3)}", 2)
            case "div" => ("${atom(a, 2)} / ${atom(b, 3)}", 2)
            case op    => ("${op}(${fst(a)}, ${fst(b)})", 4)
        }

    def writeMath1(m: Map[String, Json]): Result[String, Text] =
        child("of", m) |> Result.flatMap(x -> {
            let op = strOf("op", m);
            if (op == "neg") writeNeg(x)
            else writeField(x) |> Result.map(t -> ("${unaryFuncOf(op)}(${fst(t)})", 4))
        })

    /// `-(0.008)` は Un{Neg, Const}（`-0.008` は負の数の Const として読まれる）。
    def writeNeg(x: Json): Result[String, Text] = match constOf(x) {
        case Some(n) => numText(n) |> Result.map(s -> ("-(${s})", 3))
        case None    => writeField(x) |> Result.map(t -> ("-${atom(t, 3)}", 3))
    }

    def writeMore(kind: String, m: Map[String, Json]): Result[String, Text] = match kind {
        case "world"                => Ok(("world.${strOf("axis", m)}", 4))
        case "normal"               => Ok(("normal.${strOf("axis", m)}", 4))
        case "positionOffset"       => Ok(("positionOffset.${strOf("axis", m)}", 4))
        case "vertexColor"          => Ok(("vertexColor.${chanOf(m)}", 4))
        case "rectSize"             => Ok(("rectSize.${axisXy(m)}", 4))
        case "param"                => Ok(("param.${strOf("name", m)}", 4))
        case "texSize"              => Ok(("texSize(${quote(strOf("name", m))}).${axisXy(m)}", 4))
        case "time"                 => writeTime(m)
        case "sceneDepthDifference" => params(kind, m) |> Result.map(ps -> ("sceneDepthDifference(${String.intercalate(", ", ps)})", 4))
        case "sceneColor"           => params(kind, m) |> Result.map(ps -> ("sceneColor(${String.intercalate(", ", ps)}).${chanOf(m)}", 4))
        case "blur"                 => params(kind, m) |> Result.map(ps -> ("blur(${String.intercalate(", ", quote(strOf("name", m)) :: ps)}).${chanOf(m)}", 4))
        case "sampler"              => child("of", m) |> Result.flatMap(writeField) |> Result.map(t -> ("${strOf("filter", m)}(${fst(t)})", 4))
        case "quantize"             => wrapping("quantize", kind, m)
        case "shift"                => wrapping("shift", kind, m)
        case "triplanar"            => wrapping("triplanar", kind, m)
        case _                      => writeChain(kind, m)
    }

    def chanOf(m: Map[String, Json]): String = match strOf("chan", m) {
        case "" => "r"
        case c  => c
    }

    def quote(s: String): String = "'${s}'"

    def writeTime(m: Map[String, Json]): Result[String, Text] =
        params("time", m) |> Result.map(timeText)

    def timeText(ps: List[String]): Text =
        if (List.isEmpty(ps)) ("time", 4) else ("time(${String.intercalate(", ", ps)})", 4)

    /// 包む形: `f(of, 名前: 値, ..)`。
    def wrapping(fname: String, kind: String, m: Map[String, Json]): Result[String, Text] =
        forM (
            x  <- child("of", m) |> Result.flatMap(writeField);
            ps <- params(kind, m)
        ) yield ("${fname}(${String.intercalate(", ", fst(x) :: ps)})", 4)

    /// 名前つき引数の字（表のとおり。省ける物は既定と同じなら出さない）。
    def params(kind: String, m: Map[String, Json]): Result[String, List[String]] =
        traverse(kp -> paramText(kind, fst(kp), snd(kp), Map.get(fst(kp), m)), paramsOf(kind)) |> Result.map(List.flatten)

    def paramText(kind: String, key: String, pk: PKind, v: Option[Json]): Result[String, List[String]] =
        if (isDefault(pk, v)) Ok(Nil)
        else match v {
            case None    => if (isRequired(pk)) Err("${kind} に ${key} が無い") else Ok(Nil)
            case Some(j) => valueText(pk, j) |> Result.map(s -> "${key}: ${s}" :: Nil)
        }

    def isRequired(pk: PKind): Bool = match pk {
        case PKind.ReqNum       => true
        case PKind.ReqInt       => true
        case PKind.ReqVec       => true
        case PKind.ReqField     => true
        case PKind.ReqChoice(_) => true
        case _                  => false
    }

    def isDefault(pk: PKind, v: Option[Json]): Bool = match (pk, v) {
        case (PKind.OptNum(d), Some(j))       => ShaderJson.Internal.ExprLower.numValue(j) == Some(d)
        case (PKind.AlwaysNum(d), Some(j))    => ShaderJson.Internal.ExprLower.numValue(j) == Some(d)
        case (PKind.OptInt(d), Some(j))       => ShaderJson.Internal.ExprLower.numValue(j) == Some(d)
        case (PKind.OptVec(x, y), Some(j))    => ShaderJson.Internal.ExprLower.vecEquals(j, x, y)
        case (PKind.AlwaysVec(x, y), Some(j)) => ShaderJson.Internal.ExprLower.vecEquals(j, x, y)
        case (PKind.OptField(d), Some(j))     => ShaderJson.Internal.ExprLower.isConstOf(j, d)
        case (PKind.AlwaysField(d), Some(j))  => ShaderJson.Internal.ExprLower.isConstOf(j, d)
        case (PKind.AlwaysBool(b), Some(JBool(x))) => b == x
        case (PKind.OptNum(_), None)          => true
        case (PKind.OptInt(_), None)          => true
        case (PKind.OptVec(_, _), None)       => true
        case (PKind.OptField(_), None)        => true
        case (PKind.MaybeField, None)         => true
        case _                                => false
    }

    def valueText(pk: PKind, j: Json): Result[String, String] = match pk {
        case PKind.ReqVec          => vecText(j)
        case PKind.OptVec(_, _)    => vecText(j)
        case PKind.AlwaysVec(_, _) => vecText(j)
        case PKind.ReqField        => writeField(j) |> Result.map(fst)
        case PKind.OptField(_)     => writeField(j) |> Result.map(fst)
        case PKind.MaybeField      => writeField(j) |> Result.map(fst)
        case PKind.AlwaysField(_)  => writeField(j) |> Result.map(fst)
        case PKind.ReqChoice(_)    => JsonCodec.expectString(j) |> Option.map(quote) |> Option.toOk("選ぶ欄に字でない物")
        case PKind.AlwaysBool(_)   => boolText(j)
        case _                     => numText(j)
    }

    def boolText(j: Json): Result[String, String] = match j {
        case JBool(b) => Ok(if (b) "true" else "false")
        case _        => Err("真偽の欄に真偽でない物")
    }

    def vecText(j: Json): Result[String, String] = match j {
        case JObject(m) => forM (x <- child("x", m) |> Result.flatMap(numText); y <- child("y", m) |> Result.flatMap(numText)) yield "vec2(${x}, ${y})"
        case _          => Err("vec2 の欄は {x, y}")
    }

    // ── 座標の鎖 ──────────────────────────────────────────

    /// 鎖に並べられる変換（at は一番外側だけ）。
    def isChainLink(kind: String): Bool = match kind {
        case "scaled" => true
        case "tile"   => true
        case "warp"   => true
        case "rotate" => true
        case "swirl"  => true
        case "snap"   => true
        case _        => false
    }

    def isCoordLeaf(kind: String): Bool =
        kind == "uv" or kind == "tex" or kind == "hash2" or Option.isEmpty(leafKindOf(funcOf(kind))) == false

    /// 変換の鎖を外から集め、座標を読む葉で終わるなら座標の形で書く。終わらないなら一番外の変換を包む形で書く。
    def writeChain(kind: String, m: Map[String, Json]): Result[String, Text] =
        let links = collectLinks(JObject(m), kind == "at", Nil);
        match links {
            case (Nil, leaf) => writeLeaf(leaf, ("uv", 4))
            case (ls, leaf) if isCoordLeafJson(leaf) => buildCoord(ls) |> Result.flatMap(p -> writeLeaf(leaf, p))
            case _ => wrapOuter(kind, m)
        }

    def isCoordLeafJson(j: Json): Bool = match j {
        case JObject(m) => isCoordLeaf(kindOf(m))
        case _          => false
    }

    /// 外から順に変換を集める（逆順に積んで最後に戻す）。返すのは (変換の列, 鎖の先)。
    def collectLinks(j: Json, atAllowed: Bool, acc: List[Map[String, Json]]): (List[Map[String, Json]], Json) = match j {
        case JObject(m) if isChainLink(kindOf(m)) or (atAllowed and kindOf(m) == "at") =>
            Map.get("of", m) |> Option.map(next -> collectLinks(next, false, m :: acc)) |> Option.getWithDefault((List.reverse(acc), j))
        case _ => (List.reverse(acc), j)
    }

    /// 鎖の変換を外側から座標の字に積む（外側の変換ほど uv に近い）。
    def buildCoord(links: List[Map[String, Json]]): Result[String, Text] =
        List.foldLeft((acc, link) -> Result.flatMap(p -> linkText(link, p), acc), Ok(("uv", 4)), links)

    def linkText(link: Map[String, Json], p: Text): Result[String, Text] = match kindOf(link) {
        case "at" =>
            forM (u <- child("u", link) |> Result.flatMap(writeField); v <- child("v", link) |> Result.flatMap(writeField))
                yield ("vec2(${fst(u)}, ${fst(v)})", 4)
        case "scaled" =>
            forM (k <- child("factor", link) |> Result.flatMap(numText); s <- child("scroll", link)) yield {
                let base = "${atom(p, 2)} * ${k}";
                if (ShaderJson.Internal.ExprLower.vecEquals(s, 0.0, 0.0)) (base, 2)
                else ("${base} + time * ${vecText(s) |> Result.getWithDefault("vec2(0, 0)")}", 1)
            }
        case "tile" => child("tiles", link) |> Result.flatMap(vecText) |> Result.map(t -> ("fract(${atom(p, 2)} * ${t})", 4))
        case kind   => params(kind, link) |> Result.map(ps -> ("${kind}(${String.intercalate(", ", fst(p) :: ps)})", 4))
    }

    def wrapOuter(kind: String, m: Map[String, Json]): Result[String, Text] = match kind {
        case "tile" => wrapping("tiling", "tile", m)
        case "at"   => wrapping("at", "at", m)
        case _      => wrapping(kind, kind, m)
    }

    /// 座標を読む葉を座標 p で書く。
    def writeLeaf(leaf: Json, p: Text): Result[String, Text] =
        JsonCodec.expectObject(leaf) |> Option.toOk("葉が JSON の物でない") |> Result.flatMap(m -> leafText(m, p))

    def leafText(m: Map[String, Json], p: Text): Result[String, Text] = match kindOf(m) {
        case "uv"    => Ok((if (fst(p) == "uv") "uv.${axisXy(m)}" else "${atom(p, 4)}.${axisXy(m)}", 4))
        case "tex"   =>
            let args = if (fst(p) == "uv") quote(strOf("name", m)) else "${quote(strOf("name", m))}, ${fst(p)}";
            Ok(("tex(${args}).${chanOf(m)}", 4))
        case "hash2" =>
            params("hash2", m) |> Result.map(ps -> ("hash2(${String.intercalate(", ", fst(p) :: ps)}).${if (strOf("comp", m) == "v") "y" else "x"}", 4))
        case kind if Option.isEmpty(leafKindOf(funcOf(kind))) => Err("kind '${kind}' は式で書けない")
        case kind    => params(kind, m) |> Result.map(ps -> ("${funcOf(kind)}(${String.intercalate(", ", fst(p) :: ps)})", 4))
    }

    // ── 色 ───────────────────────────────────────────────

    pub def writeShade(shade: Json): Result[String, String] =
        JsonCodec.expectObject(shade) |> Option.toOk("shade は {\"kind\": ..} の物") |> Result.flatMap(shadeText)

    def shadeText(m: Map[String, Json]): Result[String, String] = match kindOf(m) {
        case "solid"    => child("color", m) |> Result.flatMap(solidText)
        case "ramp"     =>
            forM (lo <- child("lo", m) |> Result.flatMap(colorText); hi <- child("hi", m) |> Result.flatMap(colorText);
                  f <- child("field", m) |> Result.flatMap(writeField)) yield "mix(${lo}, ${hi}, ${fst(f)})"
        case "gradient" =>
            forM (stops <- child("stops", m) |> Result.flatMap(stopsText); f <- child("field", m) |> Result.flatMap(writeField))
                yield "gradient(${fst(f)}, [${stops}])"
        case "cosine"   =>
            forM (a <- child("a", m) |> Result.flatMap(colorText); b <- child("b", m) |> Result.flatMap(colorText);
                  c <- child("c", m) |> Result.flatMap(colorText); d <- child("d", m) |> Result.flatMap(colorText);
                  f <- child("field", m) |> Result.flatMap(writeField)) yield "cosine(${fst(f)}, ${a}, ${b}, ${c}, ${d})"
        case "rgb"      =>
            forM (r <- child("r", m) |> Result.flatMap(writeField); g <- child("g", m) |> Result.flatMap(writeField);
                  b <- child("b", m) |> Result.flatMap(writeField)) yield "rgb(${fst(r)}, ${fst(g)}, ${fst(b)})"
        case other      => Err("shade の kind '${other}' は式で書けない")
    }

    def stopsText(j: Json): Result[String, String] =
        JsonCodec.expectArray(j) |> Option.toOk("gradient の stops は列") |> Result.flatMap(v ->
            traverse(stopText, Vector.toList(v)) |> Result.map(String.intercalate(", ")))

    def stopText(s: Json): Result[String, String] =
        pairOf(s) |> Option.toOk("gradient の区切りは [位置, 色]") |> Result.flatMap(pc ->
            forM (p <- numText(fst(pc)); c <- colorText(snd(pc))) yield "${p}: ${c}")

    /// 色の定数の字（"#rrggbb"・"@名前" のまま・{r,g,b} は 8 bit に丸まれば #rrggbb、丸まらなければ rgb(..)）。
    def colorText(c: Json): Result[String, String] = match ShaderJson.Internal.ExprCanon.normalizeColor(c) {
        case JString(s) => Ok(s)
        case JObject(m) =>
            forM (r <- child("r", m) |> Result.flatMap(numText); g <- child("g", m) |> Result.flatMap(numText);
                  b <- child("b", m) |> Result.flatMap(numText)) yield "rgb(${r}, ${g}, ${b})"
        case other => Err("色として読めない ${Util.Json.toCompactString(other)}")
    }

    /// solid の色。8 bit に丸まらない {r,g,b} は止める（rgb(..) と書くと Rgb に読まれ、代表色と cycleRate の扱いが Solid と違う）。
    def solidText(c: Json): Result[String, String] = match ShaderJson.Internal.ExprCanon.normalizeColor(c) {
        case JString(s) => Ok(s)
        case _          => Err("solid の色 ${Util.Json.toCompactString(c)} は #rrggbb に丸まらないので式で書けない")
    }

}
