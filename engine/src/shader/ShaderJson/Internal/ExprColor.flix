// ShaderJson.Internal.ExprColor — 色の式（定数・mix・rgb・gradient・cosine・色 × 数）を shade の JSON へ下ろす。
// 開いてよい形は計画の「色（Shade）の規則」のとおり。

pub mod ShaderJson.Internal.ExprColor {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JString}
    use ShaderJson.Internal.ExprParser.{Expr, ExprError}
    use ShaderJson.Internal.ExprLower.{Ctx, Val, CVal}
    use ShaderJson.Internal.ExprLower.{obj, lower, constNum, fieldArg, jnum, constField, numValue}

    type alias Named = List[(String, Expr, Int32)]

    def fail(e: Expr, msg: String): Result[ExprError, a] =
        Err({ pos = ShaderJson.Internal.ExprParser.posOf(e), msg = msg })

    def failAt(pos: Int32, msg: String): Result[ExprError, a] = Err({ pos = pos, msg = msg })

    def noNamed(f: String, ns: Named): Result[ExprError, Unit] = match ns {
        case Nil            => Ok()
        case (k, _, q) :: _ => failAt(q, "${f} に ${k} という引数は無い")
    }

    def bin(op: String, a: Json, b: Json): Json = obj("math2", ("op", JString(op)) :: ("a", a) :: ("b", b) :: Nil)

    /// rgb(r, g, b): 3 本の場をそのまま色に（数がみな定数なら、色の定数を取る欄でも使える）。
    pub def lowerRgb(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case r :: g :: b :: Nil =>
            forM (
                _  <- noNamed("rgb", ns);
                jr <- fieldArg(ctx, r);
                jg <- fieldArg(ctx, g);
                jb <- fieldArg(ctx, b)
            ) yield Val.VColor(CVal.CChan(jr, jg, jb))
        case _ => failAt(p, "rgb は 3 つの値を取る（rgb(r, g, b)）")
    }

    /// gradient(t, [位置: 色, ..])。
    pub def lowerGradient(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case t :: Expr.Stops(stops, _) :: Nil =>
            forM (
                _  <- noNamed("gradient", ns);
                jt <- fieldArg(ctx, t);
                js <- stopsJson(ctx, stops, Nil)
            ) yield Val.VColor(CVal.CShade(obj("gradient", ("stops", JArray(List.toVector(js))) :: ("field", jt) :: Nil)))
        case _ => failAt(p, "gradient は場と区切りの列を取る（gradient(t, [0.0: #102030, 1.0: #f0e0c0])）")
    }

    def stopsJson(ctx: Ctx, stops: List[(Expr, Expr)], acc: List[Json]): Result[ExprError, List[Json]] = match stops {
        case Nil => Ok(List.reverse(acc))
        case (at, c) :: rest =>
            forM (
                jat <- constNum(ctx, "gradient の区切りの位置", at);
                jc  <- colorConst(ctx, "gradient の区切りの色", c);
                out <- stopsJson(ctx, rest, JArray(Vector#{ fst(jat), jc }) :: acc)
            ) yield out
    }

    /// cosine(t, a, b, c, d)。
    pub def lowerCosine(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case t :: a :: b :: c :: d :: Nil =>
            forM (
                _  <- noNamed("cosine", ns);
                jt <- fieldArg(ctx, t);
                ja <- colorConst(ctx, "cosine の a", a);
                jb <- colorConst(ctx, "cosine の b", b);
                jc <- colorConst(ctx, "cosine の c", c);
                jd <- colorConst(ctx, "cosine の d", d)
            ) yield Val.VColor(CVal.CShade(obj("cosine", ("a", ja) :: ("b", jb) :: ("c", jc) :: ("d", jd) :: ("field", jt) :: Nil)))
        case _ => failAt(p, "cosine は 5 つの値を取る（cosine(t, a, b, c, d)）")
    }

    /// 色の定数を取る欄の値（#rrggbb・@名前・色の properties・数がみな定数の rgb(..)）。
    pub def colorConst(ctx: Ctx, what: String, e: Expr): Result[ExprError, Json] =
        lower(ctx, e) |> Result.flatMap(v ->
            constColorOf(v) |> Option.toOk({ pos = ShaderJson.Internal.ExprParser.posOf(e), msg = "${what} は色の定数（#rrggbb・@名前・rgb(数, 数, 数)）" }))

    def constColorOf(v: Val): Option[Json] = match v {
        case Val.VColor(CVal.CConst(j))      => Some(j)
        case Val.VColor(CVal.CChan(r, g, b)) => constChannels(r, g, b)
        case _                               => None
    }

    /// 3 本がみな定数の場なら {r,g,b}。
    def constChannels(r: Json, g: Json, b: Json): Option[Json] =
        forM (
            jr <- constValue(r);
            jg <- constValue(g);
            jb <- constValue(b)
        ) yield JObject(Map#{ "r" => jr, "g" => jg, "b" => jb })

    def constValue(j: Json): Option[Json] = match j {
        case JObject(m) if Map.get("kind", m) == Some(JString("const")) => Map.get("value", m)
        case _                                                         => None
    }

    /// mix(色, 色, t): 2 つとも定数なら Ramp・それ以外は cycleRate 0 の時だけ Rgb の 3 本の Blend に開く。
    pub def mixColors(ctx: Ctx, e: Expr, a: CVal, b: CVal, t: Json): Result[ExprError, Val] = match (a, b) {
        case (CVal.CConst(lo), CVal.CConst(hi)) =>
            Ok(Val.VColor(CVal.CShade(obj("ramp", ("lo", lo) :: ("hi", hi) :: ("field", t) :: Nil))))
        case _ =>
            forM (
                ca <- channels(ctx, e, a);
                cb <- channels(ctx, e, b)
            ) yield {
                let blend = (x, y) -> obj("blend", ("a", x) :: ("b", y) :: ("by", t) :: Nil);
                let (ar, ag, ab) = ca;
                let (br, bg, bb) = cb;
                Val.VColor(CVal.CChan(blend(ar, br), blend(ag, bg), blend(ab, bb)))
            }
    }

    /// 色 × 色（定数どうしは畳む・それ以外は 3 本ずつ掛ける）。
    pub def mulColors(ctx: Ctx, e: Expr, a: CVal, b: CVal): Result[ExprError, Val] = match (a, b) {
        case (CVal.CConst(x), CVal.CConst(y)) =>
            forM (cx <- constRgb(ctx, e, x); cy <- constRgb(ctx, e, y))
                yield constColor(fst3(cx) * fst3(cy), snd3(cx) * snd3(cy), thd3(cx) * thd3(cy))
        case _ =>
            forM (ca <- channels(ctx, e, a); cb <- channels(ctx, e, b))
                yield Val.VColor(CVal.CChan(bin("mul", fst3(ca), fst3(cb)), bin("mul", snd3(ca), snd3(cb)), bin("mul", thd3(ca), thd3(cb))))
    }

    /// 色 × 数（定数どうしは畳む・場は 3 本に掛ける）。
    pub def mulColorNum(ctx: Ctx, e: Expr, c: CVal, j: Json, k: Option[Float64]): Result[ExprError, Val] = match (c, k) {
        case (CVal.CConst(x), Some(kv)) =>
            constRgb(ctx, e, x) |> Result.map(rgb -> constColor(fst3(rgb) * kv, snd3(rgb) * kv, thd3(rgb) * kv))
        case _ =>
            channels(ctx, e, c) |> Result.map(ch ->
                Val.VColor(CVal.CChan(bin("mul", fst3(ch), j), bin("mul", snd3(ch), j), bin("mul", thd3(ch), j))))
    }

    def constColor(r: Float64, g: Float64, b: Float64): Val =
        Val.VColor(CVal.CConst(JObject(Map#{ "r" => jnum(r), "g" => jnum(g), "b" => jnum(b) })))

    def fst3(t: (a, a, a)): a = let (x, _, _) = t; x
    def snd3(t: (a, a, a)): a = let (_, y, _) = t; y
    def thd3(t: (a, a, a)): a = let (_, _, z) = t; z

    /// 色を r・g・b の 3 本の場へ開く。定数の色を開くのは cycleRate が 0 の時だけ。
    def channels(ctx: Ctx, e: Expr, c: CVal): Result[ExprError, (Json, Json, Json)] = match c {
        case CVal.CChan(r, g, b) => Ok((r, g, b))
        case CVal.CConst(j)      =>
            if (ctx#cycleRate != 0.0) fail(e, "色を場で開くのは cycleRate が 0 の時だけ（Rgb には cycleRate が掛からない）")
            else constRgb(ctx, e, j) |> Result.map(rgb -> (constField(fst3(rgb)), constField(snd3(rgb)), constField(thd3(rgb))))
        case CVal.CShade(_)      => fail(e, "gradient・cosine・mix(色, 色, t) の色はほかの色や数と組めない（最後に置く）")
    }

    def constRgb(ctx: Ctx, e: Expr, j: Json): Result[ExprError, (Float64, Float64, Float64)] =
        match ShaderJson.parseColorWith(ctx#palette, j) {
            case Ok(c)  => Ok((c#r, c#g, c#b))
            case Err(_) => fail(e, "色 ${Util.Json.toCompactString(j)} が読めない（色票に無い名前か、#rrggbb でない）")
        }

}
