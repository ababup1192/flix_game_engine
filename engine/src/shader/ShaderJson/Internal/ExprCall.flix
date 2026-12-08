// ShaderJson.Internal.ExprCall — 関数の呼び出しを kind の JSON へ下ろす（類ごとに def を分ける）。
// WhyNot: 全部の関数を 1 つの match に並べない — 1 つの def に case ごとの forM が集まると型推論の予算を超える（ShaderJson.parseFieldOfKind と同じ割り方）。

pub mod ShaderJson.Internal.ExprCall {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString}
    use ShaderJson.Internal.ExprParser.{Expr, ExprError}
    use ShaderJson.Internal.ExprParser.show
    use ShaderJson.Internal.ExprLower.{Ctx, Val, CVal}
    use ShaderJson.Internal.ExprLower.{obj, lower, lowerCoord, readParams, constNum, fieldArg, asField, jnum, constField, nearSuffix, isConstOf}
    use ShaderJson.Internal.ExprVocab.{paramsOf, leafKindOf, unaryOpOf, isChainXform, isComponentWise}

    type alias Named = List[(String, Expr, Int32)]

    pub def lowerCall(ctx: Ctx, e: Expr, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        if (ShaderJson.Internal.ExprSdf.isSdf(f)) ShaderJson.Internal.ExprSdf.lowerSdf(ctx, f, ps, ns, p) else
        match unaryOpOf(f) {
            case Some(op) => lowerUnary(ctx, e, f, op, ps, ns, p)
            case None     => lowerMath(ctx, e, f, ps, ns, p)
        }

    def failAt(pos: Int32, msg: String): Result[ExprError, a] = Err({ pos = pos, msg = msg })

    def fail(e: Expr, msg: String): Result[ExprError, a] =
        Err({ pos = ShaderJson.Internal.ExprParser.posOf(e), msg = msg })

    def num(j: Json): Val = Val.VNum(j, None)

    def noNamed(f: String, ns: Named): Result[ExprError, Unit] = match ns {
        case Nil            => Ok()
        case (k, _, q) :: _ => failAt(q, "${f} に ${k} という引数は無い")
    }

    def lowerUnary(ctx: Ctx, e: Expr, f: String, op: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        match ps {
            case x :: Nil =>
                noNamed(f, ns) |> Result.flatMap(_ -> lower(ctx, x)) |> Result.flatMap(v -> unaryOf(e, f, op, x, v))
            case _ => failAt(p, "${f} は 1 つの値を取る（${f}(x)）")
        }

    /// 数なら math1・vec2 は成分ごとに当てられる関数だけ vec2 のまま・それ以外は型の誤り。
    def unaryOf(e: Expr, f: String, op: String, x: Expr, v: Val): Result[ExprError, Val] = match v {
        case Val.VNum(j, _)                    => Ok(num(obj("math1", ("op", JString(op)) :: ("of", j) :: Nil)))
        case Val.VVec(_) if isComponentWise(f) => Ok(Val.VVec(e))
        case _                                 => asField(x, v) |> Result.map(j -> num(j))
    }

    def lowerMath(ctx: Ctx, e: Expr, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match f {
        case "min"        => lowerBinary(ctx, f, "min", ps, ns, p)
        case "max"        => lowerBinary(ctx, f, "max", ps, ns, p)
        case "step"       => lowerBinary(ctx, f, "step", ps, ns, p)
        case "pow"        => lowerPow(ctx, ps, ns, p)
        case "smoothstep" => lowerSmoothstep(ctx, ps, ns, p)
        case "mix"        => lowerMix(ctx, e, ps, ns, p)
        case "blend"      => lowerBlend(ctx, ps, ns, p)
        case "clamp"      => lowerClamp(ctx, ps, ns, p)
        case "quantize"   => lowerWrap(ctx, "quantize", "quantize", ps, ns, p)
        case "vec2"       => lowerVec2(ctx, e, ps, ns, p)
        case _            => lowerNoise(ctx, e, f, ps, ns, p)
    }

    def lowerBinary(ctx: Ctx, f: String, op: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        match ps {
            case a :: b :: Nil =>
                forM (
                    _  <- noNamed(f, ns);
                    ja <- fieldArg(ctx, a);
                    jb <- fieldArg(ctx, b)
                ) yield num(obj("math2", ("op", JString(op)) :: ("a", ja) :: ("b", jb) :: Nil))
            case _ => failAt(p, "${f} は 2 つの値を取る（${f}(a, b)）")
        }

    def lowerPow(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case x :: k :: Nil =>
            forM (
                _  <- noNamed("pow", ns);
                jx <- fieldArg(ctx, x);
                jk <- constNum(ctx, "pow の指数", k)
            ) yield num(obj("pow", ("of", jx) :: ("p", fst(jk)) :: Nil))
        case _ => failAt(p, "pow は 2 つの値を取る（pow(x, 2.0)）")
    }

    def lowerSmoothstep(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case lo :: hi :: x :: Nil =>
            forM (
                _   <- noNamed("smoothstep", ns);
                jlo <- constNum(ctx, "smoothstep の lo", lo);
                jhi <- constNum(ctx, "smoothstep の hi", hi);
                jx  <- fieldArg(ctx, x)
            ) yield num(obj("smoothstep", ("lo", fst(jlo)) :: ("hi", fst(jhi)) :: ("of", jx) :: Nil))
        case _ => failAt(p, "smoothstep は 3 つの値を取る（smoothstep(lo, hi, x)）")
    }

    def lowerMix(ctx: Ctx, e: Expr, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case a :: b :: t :: Nil =>
            forM (
                _  <- noNamed("mix", ns);
                va <- lower(ctx, a);
                vb <- lower(ctx, b);
                vt <- lower(ctx, t);
                jt <- asField(t, vt);
                v  <- mixOf(ctx, e, va, vb, vt, jt)
            ) yield v
        case _ => failAt(p, "mix は 3 つの値を取る（mix(a, b, t)）")
    }

    def mixOf(ctx: Ctx, e: Expr, va: Val, vb: Val, vt: Val, jt: Json): Result[ExprError, Val] = match (va, vb, vt) {
        case (Val.VNum(ja, _), Val.VNum(jb, _), Val.VNum(tj, Some(tx))) =>
            Ok(num(obj("mix", ("a", ja) :: ("b", jb) :: ("t", tNum(tj, tx)) :: Nil)))
        case (Val.VNum(ja, _), Val.VNum(jb, _), _) =>
            Ok(num(obj("blend", ("a", ja) :: ("b", jb) :: ("by", jt) :: Nil)))
        case (Val.VColor(ca), Val.VColor(cb), _) => ShaderJson.Internal.ExprColor.mixColors(ctx, e, ca, cb, jt)
        case _ => fail(e, "mix の a と b は数どうしか色どうし")
    }

    def tNum(tj: Json, tx: Float64): Json = match tj {
        case JObject(m) if Map.get("kind", m) == Some(JString("const")) => Map.get("value", m) |> Option.getWithDefault(jnum(tx))
        case _ => jnum(tx)
    }

    def lowerBlend(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case a :: b :: by :: Nil =>
            forM (
                _   <- noNamed("blend", ns);
                ja  <- fieldArg(ctx, a);
                jb  <- fieldArg(ctx, b);
                jby <- fieldArg(ctx, by)
            ) yield num(obj("blend", ("a", ja) :: ("b", jb) :: ("by", jby) :: Nil))
        case _ => failAt(p, "blend は 3 つの値を取る（blend(a, b, by)）")
    }

    def lowerClamp(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case x :: lo :: hi :: Nil =>
            forM (
                _   <- noNamed("clamp", ns);
                jx  <- fieldArg(ctx, x);
                jlo <- fieldArg(ctx, lo);
                jhi <- fieldArg(ctx, hi)
            ) yield {
                if (isConstOf(jlo, 0.0) and isConstOf(jhi, 1.0)) num(obj("math1", ("op", JString("sat")) :: ("of", jx) :: Nil))
                else num(obj("math2", ("op", JString("max")) :: ("a", obj("math2", ("op", JString("min")) :: ("a", jx) :: ("b", jhi) :: Nil)) :: ("b", jlo) :: Nil))
            }
        case _ => failAt(p, "clamp は 3 つの値を取る（clamp(x, lo, hi)）")
    }

    def lowerVec2(ctx: Ctx, e: Expr, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case a :: b :: Nil =>
            forM (
                _ <- noNamed("vec2", ns);
                _ <- fieldArg(ctx, a);
                _ <- fieldArg(ctx, b)
            ) yield Val.VVec(e)
        case _ => failAt(p, "vec2 は 2 つの数を取る（vec2(a, b)）")
    }

    /// 包む形（第 1 引数が数）: kind の of に第 1 引数を入れる。
    def lowerWrap(ctx: Ctx, f: String, kind: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case x :: Nil =>
            forM (
                jx     <- fieldArg(ctx, x);
                params <- readParams(ctx, f, paramsOf(kind), ns, p)
            ) yield num(obj(kind, ("of", jx) :: params))
        case _ => failAt(p, "${f} は包む場を 1 つ取る（${f}(x, ..)）")
    }

    // ── 座標を読む葉 ────────────────────────────────────────

    def lowerNoise(ctx: Ctx, e: Expr, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        match leafKindOf(f) {
            case Some(kind) => lowerLeaf(ctx, f, kind, ps, ns, p)
            case None       => lowerXform(ctx, e, f, ps, ns, p)
        }

    def lowerLeaf(ctx: Ctx, f: String, kind: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case q :: Nil =>
            forM (
                _      <- ShaderJson.Internal.ExprMember.coordOf(ctx, f, q);
                params <- readParams(ctx, f, paramsOf(kind), ns, p);
                j      <- lowerCoord(ctx, q, obj(kind, params))
            ) yield num(j)
        case _ => failAt(p, "${f} は 1 つ目に座標を取る（${f}(uv, ..)）")
    }

    // ── 座標を変える ────────────────────────────────────────

    def lowerXform(ctx: Ctx, e: Expr, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match f {
        case _ if isChainXform(f) => lowerChainXform(ctx, e, f, ps, ns, p)
        case "scaled"    => lowerWrap(ctx, f, "scaled", ps, ns, p)
        case "tiling"    => lowerWrap(ctx, f, "tile", ps, ns, p)
        case "shift"     => lowerWrap(ctx, f, "shift", ps, ns, p)
        case "at"        => lowerWrap(ctx, f, "at", ps, ns, p)
        case "triplanar" => lowerWrap(ctx, f, "triplanar", ps, ns, p)
        case "nearest"   => lowerSampler(ctx, f, ps, ns, p)
        case "linear"    => lowerSampler(ctx, f, ps, ns, p)
        case "time"      => lowerTime(ctx, ps, ns, p)
        case _           => lowerMore(ctx, f, ps, ns, p)
    }

    /// warp・rotate・swirl・snap: 第 1 引数が vec2 なら座標の形（下ろすのは使う所）・数なら包む形。
    def lowerChainXform(ctx: Ctx, e: Expr, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case x :: Nil =>
            forM (
                vx     <- lower(ctx, x);
                params <- readParams(ctx, f, paramsOf(f), ns, p);
                v      <- chainXformOf(e, f, x, vx, params)
            ) yield v
        case _ => failAt(p, "${f} は 1 つ目に座標か場を取る（${f}(uv, ..)）")
    }

    def chainXformOf(e: Expr, f: String, x: Expr, vx: Val, params: List[(String, Json)]): Result[ExprError, Val] = match vx {
        case Val.VVec(_)    => Ok(Val.VVec(e))
        case Val.VNum(j, _) => Ok(num(obj(f, ("of", j) :: params)))
        case Val.VColor(_)  => fail(x, "${f} の 1 つ目は座標（vec2）か場（数）")
    }

    def lowerSampler(ctx: Ctx, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match ps {
        case x :: Nil =>
            forM (
                _  <- noNamed(f, ns);
                jx <- fieldArg(ctx, x)
            ) yield num(obj("sampler", ("filter", JString(f)) :: ("of", jx) :: Nil))
        case _ => failAt(p, "${f} は場を 1 つ取る（${f}(tex('名前').r)）")
    }

    def lowerTime(ctx: Ctx, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        if (not List.isEmpty(ps)) failAt(p, "time は名前つきの引数だけ（time(scale: 2.0, offset: 0.5)）")
        else readParams(ctx, "time", paramsOf("time"), ns, p) |> Result.map(params -> num(obj("time", params)))

    // ── 成分の要る呼び出し・3D・色 ─────────────────────────────

    def lowerMore(ctx: Ctx, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] = match f {
        case "tex"                  => failAt(p, "tex(..) には .r・.rgb のように成分を付ける")
        case "blur"                 => failAt(p, "blur(..) には .r のように成分を付ける")
        case "sceneColor"           => failAt(p, "sceneColor(..) には .r のように成分を付ける")
        case "hash2"                => failAt(p, "hash2(..) には .x か .y を付ける")
        case "texSize"              => failAt(p, "texSize(..) には .x か .y を付ける")
        case "sceneDepthDifference" =>
            if (not List.isEmpty(ps)) failAt(p, "sceneDepthDifference は名前つきの引数だけ（vertical: true）")
            else readParams(ctx, f, paramsOf(f), ns, p) |> Result.map(params -> num(obj(f, params)))
        case "rgb"                  => ShaderJson.Internal.ExprColor.lowerRgb(ctx, ps, ns, p)
        case "gradient"             => ShaderJson.Internal.ExprColor.lowerGradient(ctx, ps, ns, p)
        case "cosine"               => ShaderJson.Internal.ExprColor.lowerCosine(ctx, ps, ns, p)
        case _                      => failAt(p, nearSuffix("${f} という関数は無い",
                                          ShaderJson.Internal.ExprVocab.nearNames(f, ShaderJson.Internal.ExprVocab.knownFunctions())))
    }

}
