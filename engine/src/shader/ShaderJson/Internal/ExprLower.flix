// ShaderJson.Internal.ExprLower — 式の木（Expr）に型（数・vec2・色）を付け、kind の JSON（今の木の形）へ下ろす。
// 下ろした JSON は ShaderJson の木の読み（parseTreeWith）がそのまま読む。

pub mod ShaderJson.Internal.ExprLower {
    import java.math.{BigDecimal => JBigDecimal}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString, JBool}
    use ShaderJson.Internal.ExprParser.{Expr, ExprError}
    use ShaderJson.Internal.ExprParser.show
    use ShaderJson.Internal.ExprVocab.PKind

    /// properties の値（数・色の字・vec2）。
    pub enum Prop {
        case PNum(Json, Float64)
        case PColor(String)
        case PVec(Json, Json, Float64, Float64)
    }

    /// 下ろす時に見える名前と、色を開くかを決める値。shared は自分より前に定義された名前。
    pub type alias Ctx = {
        props = Map[String, Prop],
        shared = Set[String],
        palette = Map[String, Color],
        cycleRate = Float64
    }

    /// 式の部分の値。数は場の JSON と（定数に畳めるなら）その値・vec2 は座標として後で下ろす式・色は CVal。
    pub enum Val {
        case VNum(Json, Option[Float64])
        case VVec(Expr)
        case VColor(CVal)
    }

    /// 色の値。CConst は色の定数の JSON（"#rrggbb"・"@名前"・{r,g,b}）・CChan は r・g・b の場・CShade は ramp・gradient・cosine。
    pub enum CVal {
        case CConst(Json)
        case CChan(Json, Json, Json)
        case CShade(Json)
    }

    // ── 入口 ──────────────────────────────────────────────

    /// 場を置く欄の式の字を kind の JSON へ。
    pub def lowerFieldSrc(ctx: Ctx, src: String): Result[ExprError, Json] =
        ShaderJson.Internal.ExprParser.parse(src) |> Result.flatMap(e ->
            lower(ctx, e) |> Result.flatMap(v -> asField(e, v)))

    /// 色を置く欄（out.shade）の式の字を shade の JSON へ。
    pub def lowerShadeSrc(ctx: Ctx, src: String): Result[ExprError, Json] =
        ShaderJson.Internal.ExprParser.parse(src) |> Result.flatMap(e ->
            lower(ctx, e) |> Result.flatMap(v -> asShade(e, v)))

    def asShade(e: Expr, v: Val): Result[ExprError, Json] = match v {
        case Val.VColor(CVal.CConst(c))       => Ok(obj("solid", ("color", c) :: Nil))
        case Val.VColor(CVal.CChan(r, g, b))  => Ok(obj("rgb", ("r", r) :: ("g", g) :: ("b", b) :: Nil))
        case Val.VColor(CVal.CShade(j))       => Ok(j)
        case Val.VNum(_, _)                   => fail(e, "${show(e)} は数。色の欄には rgb(x, x, x) か mix(#.., #.., x) で色にして置く")
        case Val.VVec(_)                      => fail(e, "${show(e)} は vec2。色の欄には色を置く")
    }

    /// 値が数（場）であることを確かめて JSON を返す。
    pub def asField(e: Expr, v: Val): Result[ExprError, Json] = match v {
        case Val.VNum(j, _) => Ok(j)
        case Val.VVec(_)    => fail(e, "${show(e)} は vec2。${pickHint(e)} のように 1 成分を選ぶ")
        case Val.VColor(_)  => fail(e, "${show(e)} は色。ここは数が要る")
    }

    def pickHint(e: Expr): String = match e {
        case Expr.Member(base, m, _) => "${show(base)}.${String.slice({ start = 0 }, { end = 1 }, m)}"
        case Expr.Name(n, _)         => "${n}.x"
        case _                       => "(${show(e)}).x"
    }

    def fail(e: Expr, msg: String): Result[ExprError, a] =
        Err({ pos = ShaderJson.Internal.ExprParser.posOf(e), msg = msg })

    def failAt(pos: Int32, msg: String): Result[ExprError, a] =
        Err({ pos = pos, msg = msg })

    // ── JSON の小物 ──────────────────────────────────────────

    pub def obj(kind: String, pairs: List[(String, Json)]): Json =
        JObject(List.foldLeft((m, kv) -> Map.insert(fst(kv), snd(kv), m), Map#{ "kind" => JString(kind) }, pairs))

    pub def jnum(x: Float64): Json = JNumber(JBigDecimal.valueOf(x))

    pub def constField(x: Float64): Json = obj("const", ("value", jnum(x)) :: Nil)

    def constOfNum(n: Json): Json = obj("const", ("value", n) :: Nil)

    /// 定数の場の JSON なら値の JSON（書いた字のまま）を、そうでなければ x を返す。
    def numJson(j: Json, x: Float64): Json = match j {
        case JObject(m) if Map.get("kind", m) == Some(JString("const")) => Map.get("value", m) |> Option.getWithDefault(jnum(x))
        case _                                                         => jnum(x)
    }

    def uvField(axis: Int32): Json = obj("uv", ("axis", JString(if (axis == 0) "u" else "v")) :: Nil)

    def bin(op: String, a: Json, b: Json): Json = obj("math2", ("op", JString(op)) :: ("a", a) :: ("b", b) :: Nil)

    def un(op: String, a: Json): Json = obj("math1", ("op", JString(op)) :: ("of", a) :: Nil)

    def timeDefault(): Json = obj("time", ("scale", jnum(1.0)) :: ("offset", constField(0.0)) :: Nil)

    def vecJson(x: Json, y: Json): Json = JObject(Map#{ "x" => x, "y" => y })

    // ── 下ろす（型を付ける） ───────────────────────────────────

    /// 式に型を付け、数と色は JSON へ下ろす（vec2 は座標として使う所で lowerCoord が下ろす）。
    pub def lower(ctx: Ctx, e: Expr): Result[ExprError, Val] = match e {
        case Expr.Num(s, _)              => lowerNum(e, s)
        case Expr.Neg(x, _)              => lower(ctx, x) |> Result.flatMap(v -> negate(e, v))
        case Expr.Name(n, _)             => lowerName(ctx, e, n)
        case Expr.Member(base, m, _)     => ShaderJson.Internal.ExprMember.lowerMember(ctx, e, base, m)
        case Expr.Call(f, ps, ns, p)     => ShaderJson.Internal.ExprCall.lowerCall(ctx, e, f, ps, ns, p)
        case Expr.Op(c, a, b, _)         => lowerOp(ctx, e, c, a, b)
        case Expr.ColorLit(s, _)         => lowerColorLit(e, s)
        case Expr.Str(_, _)              => fail(e, "文字列（'..'）は tex・blur・texSize の名前と worley の out: にだけ置ける")
        case Expr.Stops(_, _)            => fail(e, "[..] は gradient の 2 つ目にだけ置ける")
    }

    def lowerNum(e: Expr, s: String): Result[ExprError, Val] =
        BigDecimal.fromString(s)
            |> Option.toOk(errAt(e, "${s} は数として読めない"))
            |> Result.flatMap(bd -> BigDecimal.tryToFloat64(bd)
                |> Option.map(x -> Val.VNum(constOfNum(JNumber(bd)), Some(x)))
                |> Option.toOk(errAt(e, "${s} は数として大きすぎる")))

    def errAt(e: Expr, msg: String): ExprError =
        { pos = ShaderJson.Internal.ExprParser.posOf(e), msg = msg }

    def negate(e: Expr, v: Val): Result[ExprError, Val] = match v {
        case Val.VNum(j, c) => Ok(Val.VNum(un("neg", j), Option.map(x -> -x, c)))
        case Val.VVec(_)    => Ok(Val.VVec(e))
        case Val.VColor(_)  => fail(e, "色に - は付けられない")
    }

    def lowerColorLit(e: Expr, s: String): Result[ExprError, Val] =
        if (String.startsWith({ prefix = "@" }, s))
            (if (String.length(s) > 1) Ok(Val.VColor(CVal.CConst(JString(s)))) else fail(e, "@ の後に色票の名前が要る"))
        else if (String.length(s) == 7 and String.forAll(c -> c == '#' or Char.isHexDigit(c), String.drop(1, s)))
            Ok(Val.VColor(CVal.CConst(JString(s))))
        else fail(e, "${s} は色として読めない（#rrggbb の 6 桁で書く）")

    def lowerName(ctx: Ctx, e: Expr, n: String): Result[ExprError, Val] = match n {
        case "uv"             => Ok(Val.VVec(e))
        case "time"           => Ok(Val.VNum(timeDefault(), None))
        case "world"          => fail(e, "world は world.x・world.xz のように成分を付ける")
        case "normal"         => fail(e, "normal は normal.y のように成分を付ける")
        case "positionOffset" => fail(e, "positionOffset は positionOffset.y のように成分を付ける")
        case "vertexColor"    => fail(e, "vertexColor は vertexColor.r のように成分を付ける")
        case "rectSize"       => fail(e, "rectSize は rectSize.x のように成分を付ける")
        case "param"          => fail(e, "param は param.名前 のように名前を付ける")
        case _                => lowerUserName(ctx, e, n)
    }

    def lowerUserName(ctx: Ctx, e: Expr, n: String): Result[ExprError, Val] =
        if (Set.memberOf(n, ctx#shared)) Ok(Val.VNum(obj("use", ("name", JString(n)) :: Nil), None))
        else match Map.get(n, ctx#props) {
            case Some(Prop.PNum(j, x))      => Ok(Val.VNum(constOfNum(j), Some(x)))
            case Some(Prop.PColor(s))       => Ok(Val.VColor(CVal.CConst(JString(s))))
            case Some(Prop.PVec(_, _, _, _)) => Ok(Val.VVec(e))
            case None                       => fail(e, unknownNameMsg(ctx, n))
        }

    def unknownNameMsg(ctx: Ctx, n: String): String =
        let candidates = List.append(ShaderJson.Internal.ExprVocab.builtinNames(),
                                     List.append(Set.toList(ctx#shared), Map.keysOf(ctx#props) |> Set.toList));
        nearSuffix("${n} という名前は無い", ShaderJson.Internal.ExprVocab.nearNames(n, candidates))

    pub def nearSuffix(msg: String, near: List[String]): String = match near {
        case Nil => msg
        case _   => "${msg}（近い名前: ${String.intercalate("・", near)}）"
    }

    // ── 四則 ─────────────────────────────────────────────

    def lowerOp(ctx: Ctx, e: Expr, c: Char, a: Expr, b: Expr): Result[ExprError, Val] =
        forM (
            va <- lower(ctx, a);
            vb <- lower(ctx, b);
            v  <- combine(ctx, e, c, a, b, va, vb)
        ) yield v

    def combine(ctx: Ctx, e: Expr, c: Char, a: Expr, b: Expr, va: Val, vb: Val): Result[ExprError, Val] = match (va, vb) {
        case (Val.VNum(ja, ca), Val.VNum(jb, cb)) => Ok(Val.VNum(bin(opName(c), ja, jb), foldConst(c, ca, cb)))
        case (Val.VVec(_), Val.VVec(_))           => Ok(Val.VVec(e))
        case (Val.VVec(_), Val.VNum(_, _))        =>
            if (c == '*' or c == '/') Ok(Val.VVec(e)) else fail(e, "vec2 と数は ${c} でつなげない（vec2(x, x) にそろえる）")
        case (Val.VNum(_, _), Val.VVec(_))        =>
            if (c == '*') Ok(Val.VVec(e)) else fail(e, "数と vec2 は ${c} でつなげない（vec2(x, x) にそろえる）")
        case (Val.VColor(x), Val.VColor(y))       =>
            if (c == '*') ShaderJson.Internal.ExprColor.mulColors(ctx, e, x, y) else fail(a, "${show(a)} は色。色どうしは * だけ")
        case (Val.VColor(x), Val.VNum(j, k))      =>
            if (c == '*') ShaderJson.Internal.ExprColor.mulColorNum(ctx, e, x, j, k) else fail(a, "${show(a)} は色。ここは数が要る（色に掛けるのは * だけ）")
        case (Val.VNum(j, k), Val.VColor(x))      =>
            if (c == '*') ShaderJson.Internal.ExprColor.mulColorNum(ctx, e, x, j, k) else fail(b, "${show(b)} は色。ここは数が要る（色に掛けるのは * だけ）")
        case _                                    => fail(e, "${show(e)} は数・vec2・色が混ざっていて計算できない")
    }

    pub def opName(c: Char): String = match c {
        case '+' => "add"
        case '-' => "sub"
        case '*' => "mul"
        case _   => "div"
    }

    def foldConst(c: Char, ca: Option[Float64], cb: Option[Float64]): Option[Float64] = 
        Option.flatMap(x -> Option.map(y -> applyOp(c, x, y), cb), ca)

    /// 定数どうしの四則（0 で割ると 0。場の div と同じ）。
    def applyOp(c: Char, x: Float64, y: Float64): Float64 = match c {
        case '+' => x + y
        case '-' => x - y
        case '*' => x * y
        case _   => if (y == 0.0) 0.0 else x / y
    }

    // ── 引数の取り出し ──────────────────────────────────────

    /// 数しか取らない欄の値（定数に畳めない物は止める）。値の JSON と値を返す。
    pub def constNum(ctx: Ctx, what: String, e: Expr): Result[ExprError, (Json, Float64)] =
        lower(ctx, e) |> Result.flatMap(v -> match v {
            case Val.VNum(j, Some(x)) => Ok((numJson(j, x), x))
            case Val.VNum(_, None)    => fail(e, "${what} に場は置けない（数か、数に畳める properties だけ）")
            case Val.VVec(_)          => fail(e, "${what} に vec2 は置けない（数が要る）")
            case Val.VColor(_)        => fail(e, "${what} に色は置けない（数が要る）")
        })

    pub def constInt(ctx: Ctx, what: String, e: Expr): Result[ExprError, Json] =
        constNum(ctx, what, e) |> Result.flatMap(jx ->
            if (isInteger(snd(jx))) Ok(fst(jx)) else fail(e, "${what} は整数を書く（丸めない）"))

    def isInteger(x: Float64): Bool =
        Float64.tryToInt32(x) |> Option.exists(i -> Int32.toFloat64(i) == x)

    /// 定数の vec2（vec2(数, 数) か vec2 の properties）。
    pub def constVec(ctx: Ctx, e: Expr): Option[(Json, Json)] = match e {
        case Expr.Call("vec2", a :: b :: Nil, Nil, _) => constPair(ctx, a, b)
        case Expr.Name(n, _)                          => propVec(ctx, n)
        case _                                        => None
    }

    def constPair(ctx: Ctx, a: Expr, b: Expr): Option[(Json, Json)] =
        Result.toOption(constNum(ctx, "vec2", a)) |> Option.flatMap(x ->
            Result.toOption(constNum(ctx, "vec2", b)) |> Option.map(y -> (fst(x), fst(y))))

    def propVec(ctx: Ctx, n: String): Option[(Json, Json)] = match Map.get(n, ctx#props) {
        case Some(Prop.PVec(x, y, _, _)) => Some((x, y))
        case _                           => None
    }

    pub def constVecArg(ctx: Ctx, what: String, e: Expr): Result[ExprError, Json] =
        match constVec(ctx, e) {
            case Some((x, y)) => Ok(vecJson(x, y))
            case None         => fail(e, "${what} は vec2(数, 数) か vec2 の properties を書く")
        }

    pub def fieldArg(ctx: Ctx, e: Expr): Result[ExprError, Json] =
        lower(ctx, e) |> Result.flatMap(v -> asField(e, v))

    pub def isVec(ctx: Ctx, e: Expr): Bool = match lower(ctx, e) {
        case Ok(Val.VVec(_)) => true
        case _               => false
    }

    /// 名前つき引数を表（ExprVocab.paramsOf）のとおりに読み、JSON の欄の列にする。
    pub def readParams(ctx: Ctx, fname: String, specs: List[(String, PKind)],
                       named: List[(String, Expr, Int32)], callPos: Int32): Result[ExprError, List[(String, Json)]] =
        namedMap(fname, List.map(fst, specs), named, Map.empty()) |> Result.flatMap(m ->
            readEach(ctx, fname, specs, m, callPos, Nil))

    def namedMap(fname: String, allowed: List[String], named: List[(String, Expr, Int32)],
                 acc: Map[String, Expr]): Result[ExprError, Map[String, Expr]] = match named {
        case Nil => Ok(acc)
        case (k, v, p) :: rest =>
            if (Map.memberOf(k, acc)) failAt(p, "${fname} に ${k}: が 2 回ある")
            else if (List.memberOf(k, allowed)) namedMap(fname, allowed, rest, Map.insert(k, v, acc))
            else failAt(p, nearSuffix("${fname} に ${k} という引数は無い", ShaderJson.Internal.ExprVocab.nearNames(k, allowed)))
    }

    def readEach(ctx: Ctx, fname: String, specs: List[(String, PKind)], m: Map[String, Expr],
                 callPos: Int32, acc: List[(String, Json)]): Result[ExprError, List[(String, Json)]] = match specs {
        case Nil => Ok(List.reverse(acc))
        case (k, pk) :: rest =>
            readOne(ctx, fname, k, pk, Map.get(k, m), callPos) |> Result.flatMap(o ->
                readEach(ctx, fname, rest, m, callPos, Option.map(j -> (k, j) :: acc, o) |> Option.getWithDefault(acc)))
    }

    def readOne(ctx: Ctx, fname: String, key: String, pk: PKind, arg: Option[Expr], callPos: Int32): Result[ExprError, Option[Json]] =
        let what = "${fname} の ${key}";
        match (pk, arg) {
            case (_, Some(e))            => readGiven(ctx, what, pk, e)
            case (PKind.AlwaysNum(d), _) => Ok(Some(jnum(d)))
            case (PKind.AlwaysVec(x, y), _) => Ok(Some(vecJson(jnum(x), jnum(y))))
            case (PKind.AlwaysField(d), _) => Ok(Some(constField(d)))
            case (PKind.AlwaysBool(b), _)  => Ok(Some(JBool(b)))
            case (PKind.ReqNum, _)       => missing(fname, key, callPos)
            case (PKind.ReqInt, _)       => missing(fname, key, callPos)
            case (PKind.ReqVec, _)       => missing(fname, key, callPos)
            case (PKind.ReqField, _)     => missing(fname, key, callPos)
            case (PKind.ReqChoice(_), _) => missing(fname, key, callPos)
            case _                       => Ok(None)
        }

    def missing(fname: String, key: String, callPos: Int32): Result[ExprError, Option[Json]] =
        failAt(callPos, "${fname} に ${key}: が要る")

    def readGiven(ctx: Ctx, what: String, pk: PKind, e: Expr): Result[ExprError, Option[Json]] = match pk {
        case PKind.ReqNum          => constNum(ctx, what, e) |> Result.map(jx -> Some(fst(jx)))
        case PKind.AlwaysNum(_)    => constNum(ctx, what, e) |> Result.map(jx -> Some(fst(jx)))
        case PKind.OptNum(d)       => constNum(ctx, what, e) |> Result.map(jx -> if (snd(jx) == d) None else Some(fst(jx)))
        case PKind.ReqInt          => constInt(ctx, what, e) |> Result.map(Some)
        case PKind.OptInt(d)       => constNum(ctx, what, e) |> Result.flatMap(jx ->
                                        constInt(ctx, what, e) |> Result.map(j -> if (snd(jx) == d) None else Some(j)))
        case PKind.ReqVec          => constVecArg(ctx, what, e) |> Result.map(Some)
        case PKind.AlwaysVec(_, _) => constVecArg(ctx, what, e) |> Result.map(Some)
        case PKind.OptVec(dx, dy)  => constVecArg(ctx, what, e) |> Result.map(j -> if (vecEquals(j, dx, dy)) None else Some(j))
        case PKind.OptField(d)     => fieldArg(ctx, e) |> Result.map(j -> if (isConstOf(j, d)) None else Some(j))
        case PKind.ReqChoice(cs)   => readChoice(what, cs, e) |> Result.map(Some)
        case PKind.AlwaysBool(_)   => readBool(what, e) |> Result.map(Some)
        case _                     => fieldArg(ctx, e) |> Result.map(Some)
    }

    def readChoice(what: String, choices: List[String], e: Expr): Result[ExprError, Json] = match e {
        case Expr.Str(s, _) if List.memberOf(s, choices) => Ok(JString(s))
        case _ => fail(e, "${what} は ${String.intercalate("・", List.map(c -> "'${c}'", choices))} のどれか")
    }

    def readBool(what: String, e: Expr): Result[ExprError, Json] = match e {
        case Expr.Name("true", _)  => Ok(JBool(true))
        case Expr.Name("false", _) => Ok(JBool(false))
        case _                     => fail(e, "${what} は true か false")
    }

    pub def numValue(j: Json): Option[Float64] = match j {
        case JNumber(bd) => BigDecimal.tryToFloat64(bd)
        case _           => None
    }

    pub def vecEquals(j: Json, dx: Float64, dy: Float64): Bool = match j {
        case JObject(m) => Option.flatMap(numValue, Map.get("x", m)) == Some(dx) and Option.flatMap(numValue, Map.get("y", m)) == Some(dy)
        case _          => false
    }

    pub def isConstOf(j: Json, d: Float64): Bool = match j {
        case JObject(m) => Map.get("kind", m) == Some(JString("const")) and Option.flatMap(numValue, Map.get("value", m)) == Some(d)
        case _          => false
    }

    // ── 座標の下ろし方 ──────────────────────────────────────

    /// 座標 p（vec2 の式）で leaf を読む木を作る。p の一番外側の形から 1 段ずつ当てる（計画の「座標の扱い」の表）。
    pub def lowerCoord(ctx: Ctx, p: Expr, leaf: Json): Result[ExprError, Json] = match p {
        case Expr.Name("uv", _)              => Ok(leaf)
        case Expr.Op('+', a, b, _)           => coordPlus(ctx, p, a, b, leaf)
        case Expr.Op('*', a, b, _)           => coordTimes(ctx, p, a, b, leaf)
        case Expr.Call("fract", x :: Nil, Nil, _) => coordFract(ctx, p, x, leaf)
        case Expr.Call(f, q :: Nil, ns, pos) if ShaderJson.Internal.ExprVocab.isChainXform(f) and isVec(ctx, q) =>
            readParams(ctx, f, ShaderJson.Internal.ExprVocab.paramsOf(f), ns, pos) |> Result.flatMap(params ->
                lowerCoord(ctx, q, obj(f, ("of", leaf) :: params)))
        case _                               => coordAt(ctx, p, leaf)
    }

    def scaledOf(k: Json, sx: Json, sy: Json, leaf: Json): Json =
        obj("scaled", ("factor", k) :: ("scroll", vecJson(sx, sy)) :: ("of", leaf) :: Nil)

    def coordTimes(ctx: Ctx, p: Expr, a: Expr, b: Expr, leaf: Json): Result[ExprError, Json] =
        match (constFactor(ctx, b), constFactor(ctx, a)) {
            case (Some(k), _) if isVec(ctx, a) => lowerCoord(ctx, a, scaledOf(k, jnum(0.0), jnum(0.0), leaf))
            case (_, Some(k)) if isVec(ctx, b) => lowerCoord(ctx, b, scaledOf(k, jnum(0.0), jnum(0.0), leaf))
            case _                             => coordAt(ctx, p, leaf)
        }

    def constFactor(ctx: Ctx, e: Expr): Option[Json] = match lower(ctx, e) {
        case Ok(Val.VNum(j, Some(x))) => Some(numJson(j, x))
        case _                        => None
    }

    def coordPlus(ctx: Ctx, p: Expr, a: Expr, b: Expr, leaf: Json): Result[ExprError, Json] =
        match (timeScroll(ctx, b), constVec(ctx, b)) {
            case (Some((sx, sy)), _) => scrollOf(ctx, p, a, sx, sy, leaf)
            case (_, Some((dx, dy))) if isVec(ctx, a) =>
                lowerCoord(ctx, a, obj("shift", ("dx", constOfNum(dx)) :: ("dy", constOfNum(dy)) :: ("of", leaf) :: Nil))
            case _ => coordAt(ctx, p, leaf)
        }

    def scrollOf(ctx: Ctx, p: Expr, a: Expr, sx: Json, sy: Json, leaf: Json): Result[ExprError, Json] =
        match a {
            case Expr.Op('*', q, k, _) if isVec(ctx, q) and not Option.isEmpty(constFactor(ctx, k)) =>
                lowerCoord(ctx, q, scaledOf(constFactor(ctx, k) |> Option.getWithDefault(jnum(1.0)), sx, sy, leaf))
            case _ if isVec(ctx, a) => lowerCoord(ctx, a, scaledOf(jnum(1.0), sx, sy, leaf))
            case _                  => coordAt(ctx, p, leaf)
        }

    /// `time * vec2(a, b)`（か `vec2(a, b) * time`）の a・b。
    def timeScroll(ctx: Ctx, e: Expr): Option[(Json, Json)] = match e {
        case Expr.Op('*', Expr.Name("time", _), v, _) => constVec(ctx, v)
        case Expr.Op('*', v, Expr.Name("time", _), _) => constVec(ctx, v)
        case _                                        => None
    }

    def coordFract(ctx: Ctx, p: Expr, x: Expr, leaf: Json): Result[ExprError, Json] = match x {
        case Expr.Op('*', q, t, _) if isVec(ctx, q) and not Option.isEmpty(constVec(ctx, t)) =>
            let (tx, ty) = constVec(ctx, t) |> Option.getWithDefault((jnum(1.0), jnum(1.0)));
            lowerCoord(ctx, q, obj("tile", ("tiles", vecJson(tx, ty)) :: ("of", leaf) :: Nil))
        case _ => coordAt(ctx, p, leaf)
    }

    /// どの行にも当たらない座標は At 1 つで下ろす（u と v は今の uv で評価する場）。
    def coordAt(ctx: Ctx, p: Expr, leaf: Json): Result[ExprError, Json] =
        forM (
            u <- comp(ctx, p, 0);
            v <- comp(ctx, p, 1)
        ) yield obj("at", ("u", u) :: ("v", v) :: ("of", leaf) :: Nil)

    /// vec2 の式 p の 1 成分（axis 0 = x・1 = y）を場として作る。変換を通った座標は変換で包んだ Uv。
    pub def comp(ctx: Ctx, p: Expr, axis: Int32): Result[ExprError, Json] = match p {
        case Expr.Name("uv", _)                       => Ok(uvField(axis))
        case Expr.Name(n, _)                          => compProp(ctx, p, n, axis)
        case Expr.Member(base, sw, _)                 => ShaderJson.Internal.ExprMember.compSwizzle(ctx, p, base, sw, axis)
        case Expr.Call("vec2", a :: b :: Nil, Nil, _) => fieldArg(ctx, if (axis == 0) a else b)
        case Expr.Op(c, a, b, _)                      => compOp(ctx, p, c, a, b, axis)
        case Expr.Neg(x, _)                           => comp(ctx, x, axis) |> Result.map(j -> un("neg", j))
        case Expr.Call(f, x :: Nil, Nil, _) if ShaderJson.Internal.ExprVocab.isComponentWise(f) and not isTiling(ctx, p) =>
            comp(ctx, x, axis) |> Result.map(j -> un(ShaderJson.Internal.ExprVocab.unaryOpOf(f) |> Option.getWithDefault(f), j))
        case Expr.Call(_, _, _, _)                    => lowerCoord(ctx, p, uvField(axis))
        case _                                        => fail(p, "${show(p)} は vec2 として読めない")
    }

    def isTiling(ctx: Ctx, p: Expr): Bool = match p {
        case Expr.Call("fract", Expr.Op('*', q, t, _) :: Nil, Nil, _) => isVec(ctx, q) and not Option.isEmpty(constVec(ctx, t))
        case _ => false
    }

    def compProp(ctx: Ctx, p: Expr, n: String, axis: Int32): Result[ExprError, Json] =
        match Map.get(n, ctx#props) {
            case Some(Prop.PVec(x, y, _, _)) => Ok(constOfNum(if (axis == 0) x else y))
            case _                           => fail(p, "${n} は vec2 でない")
        }

    def compOp(ctx: Ctx, p: Expr, c: Char, a: Expr, b: Expr, axis: Int32): Result[ExprError, Json] =
        match (isVec(ctx, a), isVec(ctx, b)) {
            case (true, true)  => forM (x <- comp(ctx, a, axis); y <- comp(ctx, b, axis)) yield bin(opName(c), x, y)
            case (true, false) => forM (x <- comp(ctx, a, axis); y <- fieldArg(ctx, b)) yield bin(opName(c), x, y)
            case (false, true) => forM (x <- fieldArg(ctx, a); y <- comp(ctx, b, axis)) yield bin(opName(c), x, y)
            case _             => fail(p, "${show(p)} は vec2 として読めない")
        }

}
