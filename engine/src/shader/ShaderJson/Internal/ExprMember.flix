// ShaderJson.Internal.ExprMember — `.x`・`.xz`・`.r`・`.rgb` の成分の選び方を下ろす。

pub mod ShaderJson.Internal.ExprMember {
    use Util.Json.Json
    use Util.Json.Json.JString
    use ShaderJson.Internal.ExprParser.{Expr, ExprError}
    use ShaderJson.Internal.ExprParser.show
    use ShaderJson.Internal.ExprLower.{Ctx, Val, CVal}
    use ShaderJson.Internal.ExprLower.{obj, lower, lowerCoord, comp, readParams}

    pub def lowerMember(ctx: Ctx, e: Expr, base: Expr, m: String): Result[ExprError, Val] = match base {
        case Expr.Name("uv", _)             => vecMember(ctx, e, base, m)
        case Expr.Name("world", _)          => axis3Member(e, "world", m)
        case Expr.Name("normal", _)         => axis3Member(e, "normal", m)
        case Expr.Name("positionOffset", _) => axis3Member(e, "positionOffset", m)
        case Expr.Name("vertexColor", _)    => chanOf(e, m) |> Result.map(c -> num(obj("vertexColor", ("chan", JString(c)) :: Nil)))
        case Expr.Name("rectSize", _)       => uvAxisOf(e, m) |> Result.map(a -> num(obj("rectSize", ("axis", JString(a)) :: Nil)))
        case Expr.Name("param", _)          =>
            if (ShaderDoc.paramNameOk(m)) Ok(num(obj("param", ("name", JString(m)) :: Nil)))
            else fail(e, "param の名前は英数字と _（${m}）")
        case Expr.Call(f, ps, ns, p)        => callMember(ctx, e, base, f, ps, ns, p, m)
        case _                              => otherMember(ctx, e, base, m)
    }

    def num(j: Json): Val = Val.VNum(j, None)

    def fail(e: Expr, msg: String): Result[ExprError, a] =
        Err({ pos = ShaderJson.Internal.ExprParser.posOf(e), msg = msg })

    def failAt(pos: Int32, msg: String): Result[ExprError, a] = Err({ pos = pos, msg = msg })

    def chanOf(e: Expr, m: String): Result[ExprError, String] = match m {
        case "r" => Ok("r")
        case "g" => Ok("g")
        case "b" => Ok("b")
        case "a" => Ok("a")
        case _   => fail(e, ".${m} は無い（.r・.g・.b・.a）")
    }

    def uvAxisOf(e: Expr, m: String): Result[ExprError, String] = match m {
        case "x" => Ok("u")
        case "y" => Ok("v")
        case _   => fail(e, ".${m} は無い（.x・.y）")
    }

    def isSwizzle(letters: String, m: String): Bool =
        String.length(m) == 2 and String.forAll(c -> String.contains({ substr = Char.toString(c) }, letters), m)

    def vecMember(ctx: Ctx, e: Expr, base: Expr, m: String): Result[ExprError, Val] =
        if (m == "x" or m == "y") lowerCoord(ctx, base, uvLeaf(if (m == "x") 0 else 1)) |> Result.map(num)
        else if (isSwizzle("xy", m)) Ok(Val.VVec(e))
        else fail(e, "${show(base)} は vec2。.${m} は無い（.x・.y・.yx）")

    def uvLeaf(axis: Int32): Json = obj("uv", ("axis", JString(if (axis == 0) "u" else "v")) :: Nil)

    def axis3Member(e: Expr, kind: String, m: String): Result[ExprError, Val] =
        if (m == "x" or m == "y" or m == "z") Ok(num(obj(kind, ("axis", JString(m)) :: Nil)))
        else if (isSwizzle("xyz", m)) Ok(Val.VVec(e))
        else fail(e, "${kind} に .${m} は無い（.x・.y・.z か .xz のような 2 成分）")

    def otherMember(ctx: Ctx, e: Expr, base: Expr, m: String): Result[ExprError, Val] =
        lower(ctx, base) |> Result.flatMap(v -> match v {
            case Val.VVec(_) => vecMember(ctx, e, base, m)
            case _           => fail(e, "${show(base)} に .${m} は付けられない")
        })

    /// tex(..)・blur(..)・sceneColor(..)・hash2(..)・texSize(..) の後ろの成分。
    def callMember(ctx: Ctx, e: Expr, base: Expr, f: String, ps: List[Expr], ns: List[(String, Expr, Int32)],
                   p: Int32, m: String): Result[ExprError, Val] = match f {
        case "tex"        => texMember(ctx, e, ps, ns, p, m)
        case "blur"       => blurMember(ctx, e, ps, ns, p, m)
        case "sceneColor" => sceneColorMember(ctx, e, ps, ns, p, m)
        case "hash2"      => hash2Member(ctx, e, ps, ns, p, m)
        case "texSize"    => texSizeMember(e, ps, ns, p, m)
        case _            => otherMember(ctx, e, base, m)
    }

    def nameArg(f: String, ps: List[Expr], p: Int32): Result[ExprError, (String, List[Expr])] = match ps {
        case Expr.Str(s, _) :: rest => Ok((s, rest))
        case _                      => failAt(p, "${f} の 1 つ目は絵の名前（'名前'）")
    }

    def noNamed(f: String, ns: List[(String, Expr, Int32)]): Result[ExprError, Unit] = match ns {
        case Nil            => Ok()
        case (k, _, q) :: _ => failAt(q, "${f} に ${k} という引数は無い")
    }

    def texMember(ctx: Ctx, e: Expr, ps: List[Expr], ns: List[(String, Expr, Int32)], p: Int32, m: String): Result[ExprError, Val] =
        forM (
            nr   <- nameArg("tex", ps, p);
            _    <- noNamed("tex", ns);
            v    <- texRead(ctx, e, fst(nr), snd(nr), p, m)
        ) yield v

    def texRead(ctx: Ctx, e: Expr, name: String, rest: List[Expr], p: Int32, m: String): Result[ExprError, Val] =
        if (m == "rgb")
            forM (
                r <- texChannel(ctx, name, rest, p, "r");
                g <- texChannel(ctx, name, rest, p, "g");
                b <- texChannel(ctx, name, rest, p, "b")
            ) yield Val.VColor(CVal.CChan(r, g, b))
        else chanOf(e, m) |> Result.flatMap(c -> texChannel(ctx, name, rest, p, c)) |> Result.map(num)

    def texChannel(ctx: Ctx, name: String, rest: List[Expr], p: Int32, c: String): Result[ExprError, Json] =
        let leaf = obj("tex", ("name", JString(name)) :: ("chan", JString(c)) :: Nil);
        match rest {
            case Nil       => Ok(leaf)
            case q :: Nil  => coordOf(ctx, "tex", q) |> Result.flatMap(_ -> lowerCoord(ctx, q, leaf))
            case _         => failAt(p, "tex は名前と座標の 2 つまで（tex('名前', uv).r）")
        }

    /// 座標の引数が vec2 であることを確かめる。
    pub def coordOf(ctx: Ctx, f: String, q: Expr): Result[ExprError, Unit] =
        lower(ctx, q) |> Result.flatMap(v -> match v {
            case Val.VVec(_) => Ok()
            case _           => fail(q, "${f} の座標は vec2（uv・world.xz・vec2(a, b) など）")
        })

    def blurMember(ctx: Ctx, e: Expr, ps: List[Expr], ns: List[(String, Expr, Int32)], p: Int32, m: String): Result[ExprError, Val] =
        forM (
            nr     <- nameArg("blur", ps, p);
            _      <- (if (List.isEmpty(snd(nr))) Ok() else failAt(p, "blur は名前だけを位置で取る（ほかは radius: のように名前つき）"));
            c      <- chanOf(e, m);
            params <- readParams(ctx, "blur", ShaderJson.Internal.ExprVocab.paramsOf("blur"), ns, p)
        ) yield num(obj("blur", ("name", JString(fst(nr))) :: ("chan", JString(c)) :: params))

    def sceneColorMember(ctx: Ctx, e: Expr, ps: List[Expr], ns: List[(String, Expr, Int32)], p: Int32, m: String): Result[ExprError, Val] =
        forM (
            _      <- (if (List.isEmpty(ps)) Ok() else failAt(p, "sceneColor は名前つきの引数だけ（refraction:・dx:・dy:）"));
            c      <- chanOf(e, m);
            params <- readParams(ctx, "sceneColor", ShaderJson.Internal.ExprVocab.paramsOf("sceneColor"), ns, p)
        ) yield num(obj("sceneColor", ("chan", JString(c)) :: params))

    def hash2Member(ctx: Ctx, e: Expr, ps: List[Expr], ns: List[(String, Expr, Int32)], p: Int32, m: String): Result[ExprError, Val] =
        match ps {
            case q :: Nil =>
                forM (
                    a      <- uvAxisOf(e, m);
                    _      <- coordOf(ctx, "hash2", q);
                    params <- readParams(ctx, "hash2", ShaderJson.Internal.ExprVocab.paramsOf("hash2"), ns, p);
                    j      <- lowerCoord(ctx, q, obj("hash2", ("comp", JString(a)) :: params))
                ) yield num(j)
            case _ => failAt(p, "hash2 は座標を 1 つ取る（hash2(uv, scale: 8.0).x）")
        }

    def texSizeMember(e: Expr, ps: List[Expr], ns: List[(String, Expr, Int32)], p: Int32, m: String): Result[ExprError, Val] =
        forM (
            nr <- nameArg("texSize", ps, p);
            _  <- noNamed("texSize", ns);
            _  <- (if (List.isEmpty(snd(nr))) Ok() else failAt(p, "texSize は名前だけを取る"));
            a  <- uvAxisOf(e, m)
        ) yield num(obj("texSize", ("name", JString(fst(nr))) :: ("axis", JString(a)) :: Nil))

    /// vec2 の式 base の 2 成分の選び（`.xz`・`.yx`）の axis 番目を場として作る。
    pub def compSwizzle(ctx: Ctx, p: Expr, base: Expr, sw: String, axis: Int32): Result[ExprError, Json] =
        if (String.length(sw) != 2) fail(p, "${show(p)} は vec2 でない")
        else {
            let letter = String.charAt(axis, sw);
            match base {
                case Expr.Name("world", _)          => Ok(obj("world", ("axis", JString(Char.toString(letter))) :: Nil))
                case Expr.Name("normal", _)         => Ok(obj("normal", ("axis", JString(Char.toString(letter))) :: Nil))
                case Expr.Name("positionOffset", _) => Ok(obj("positionOffset", ("axis", JString(Char.toString(letter))) :: Nil))
                case _                              => comp(ctx, base, if (letter == 'x') 0 else 1)
            }
        }

}
