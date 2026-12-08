// ShaderJson.Internal.ExprSdf — 形の距離の関数（Inigo Quilez の sd* の名前）を、既にある数の演算へ展開して下ろす。
// WhyNot: 新しい kind を足さない — 展開した先は math1 / math2 だけなので、CPU（ShaderEval）・GLSL・WGSL が同じ値になる。
// 座標は vec2 でなく 2 つの数（x, y）で渡す。符号は IQ と同じで、内側が負・外側が正。

pub mod ShaderJson.Internal.ExprSdf {
    use ShaderJson.Internal.ExprParser.{Expr, ExprError}
    use ShaderJson.Internal.ExprLower.{Ctx, Val}

    type alias Named = List[(String, Expr, Int32)]

    pub def isSdf(f: String): Bool = match f {
        case "sdEllipse"       => true
        case "sdConvexPoly"    => true
        case "sdBezier"        => true
        case "sdPolygon"       => true
        case "smin"            => true
        case _                 => false
    }

    pub def names(): List[String] =
        "sdEllipse" :: "sdConvexPoly" :: "sdPolygon" :: "sdBezier" :: "smin" :: Nil

    pub def lowerSdf(ctx: Ctx, f: String, ps: List[Expr], ns: Named, p: Int32): Result[ExprError, Val] =
        match ns {
            case (k, _, q) :: _ => Err({ pos = q, msg = "${f} に ${k} という引数は無い" })
            case Nil =>
                let args = List.map(a -> "(${text(a)})", ps);
                match expand(f, args) {
                    case Err(msg) => Err({ pos = p, msg = msg })
                    case Ok(src)  =>
                        ShaderJson.Internal.ExprParser.parse(src)
                            |> Result.mapErr(e -> { pos = p, msg = "${f} の展開: ${e#msg}" })
                            |> Result.flatMap(ex -> ShaderJson.Internal.ExprLower.lower(ctx, ex))
                }
        }

    /// 式の字へ戻す。左の項も括る（ExprParser.show は誤りの文用で、左の Op を括らない）。
    def text(e: Expr): String = match e {
        case Expr.Op(c, a, b, _)     => "(${text(a)}) ${c} (${text(b)})"
        case Expr.Neg(x, _)          => "-(${text(x)})"
        case Expr.Member(x, m, _)    => "(${text(x)}).${m}"
        case Expr.Call(f, ps, ns, _) =>
            let args = List.append(List.map(text, ps), List.map(n -> { let (k, v, _) = n; "${k}: ${text(v)}" }, ns));
            "${f}(${String.intercalate(", ", args)})"
        case _                       => ShaderJson.Internal.ExprParser.show(e)
    }

    def arity(f: String, usage: String): Result[String, String] = Err("${f} の引数は ${usage}")

    def expand(f: String, args: List[String]): Result[String, String] = match (f, args) {
        case ("sdEllipse", x :: y :: cx :: cy :: rx :: ry :: ang :: Nil) => Ok(ellipse(x, y, cx, cy, rx, ry, ang))
        case ("sdEllipse", _)  => arity(f, "(x, y, cx, cy, rx, ry, angle)")
        case ("sdBezier", x :: y :: ax :: ay :: bx :: by :: cx :: cy :: ra :: rb :: Nil) => Ok(bezier(x, y, ax, ay, bx, by, cx, cy, ra, rb))
        case ("sdBezier", _)   => arity(f, "(x, y, ax, ay, bx, by, cx, cy, ra, rb)")
        case ("smin", a :: b :: k :: Nil) => Ok(smoothMin(a, b, k))
        case ("smin", _)       => arity(f, "(a, b, k)")
        case ("sdConvexPoly", x :: y :: vs) => convexPoly(x, y, vs)
        case ("sdPolygon", x :: y :: vs)    => polygon(x, y, vs)
        case _                 => Err("${f} という関数は無い")
    }

    /// 回した楕円。縦横の長い方を基準にした近似の距離（境の外では本物より少し遠く出る）。
    def ellipse(x: String, y: String, cx: String, cy: String, rx: String, ry: String, ang: String): String =
        let dx = "(${x} - ${cx})";
        let dy = "(${y} - ${cy})";
        let u = "((${dx} * cos${ang} + ${dy} * sin${ang}) / ${rx})";
        let v = "((${dy} * cos${ang} - ${dx} * sin${ang}) / ${ry})";
        "((sqrt(${u} * ${u} + ${v} * ${v}) - 1.0) * min(${rx}, ${ry}))"

    /// sdBezier の 1 区間: 両端の半径が違う線分（半径は端から端へ直線で変わる）。
    def capsule(x: String, y: String, ax: String, ay: String, bx: String, by: String, ra: String, rb: String): String =
        let ex = "(${bx} - ${ax})";
        let ey = "(${by} - ${ay})";
        let t = "clamp(((${x} - ${ax}) * ${ex} + (${y} - ${ay}) * ${ey}) / (${ex} * ${ex} + ${ey} * ${ey}), 0.0, 1.0)";
        let qx = "(${x} - ${ax} - ${t} * ${ex})";
        let qy = "(${y} - ${ay} - ${t} * ${ey})";
        "(sqrt(${qx} * ${qx} + ${qy} * ${qy}) - (${ra} + (${rb} - ${ra}) * ${t}))"

    /// 2 次ベジエの帯。曲線を 8 本の線分にして、いちばん近い線分への距離を取る（折れ線の近似）。
    def bezier(x: String, y: String, ax: String, ay: String, bx: String, by: String, cx: String, cy: String, ra: String, rb: String): String =
        let n = 8;
        let pt = (o: String, m: String, e: String, t: Float64) ->
            "(${Float64.toString((1.0 - t) * (1.0 - t))} * ${o} + ${Float64.toString(2.0 * t * (1.0 - t))} * ${m} + ${Float64.toString(t * t)} * ${e})";
        let rad = (t: Float64) -> "(${ra} + (${rb} - ${ra}) * ${Float64.toString(t)})";
        let seg = (i: Int32) -> {
            let t0 = Int32.toFloat64(i) / Int32.toFloat64(n);
            let t1 = Int32.toFloat64(i + 1) / Int32.toFloat64(n);
            capsule(x, y, pt(ax, bx, cx, t0), pt(ay, by, cy, t0), pt(ax, bx, cx, t1), pt(ay, by, cy, t1), rad(t0), rad(t1))
        };
        List.foldLeft((acc, i) -> "min(${acc}, ${seg(i)})", seg(0), List.range(1, n))

    def smoothMin(a: String, b: String, k: String): String =
        let h = "(max(${k} - abs(${a} - ${b}), 0.0) / ${k})";
        "(min(${a}, ${b}) - ${h} * ${h} * ${k} * 0.25)"

    /// 凸多角形（頂点は x0, y0, x1, y1, … の順・画面で時計回り）。辺ごとの直線への符号つき距離の max。
    def convexPoly(x: String, y: String, vs: List[String]): Result[String, String] =
        let n = List.length(vs) / 2;
        if (Int32.remainder(List.length(vs), 2) != 0 or n < 3) Err("sdConvexPoly の引数は (x, y, x0, y0, x1, y1, x2, y2, …) で頂点は 3 つ以上")
        else {
            let pts = pairs(vs);
            let edges = List.zip(pts, List.append(List.drop(1, pts), List.take(1, pts)));
            match List.map(e -> edgeDist(x, y, fst(e), snd(e)), edges) {
                case d :: rest => Ok(List.foldLeft((acc, s) -> "max(${acc}, ${s})", d, rest))
                case Nil       => Err("sdConvexPoly の頂点が足りない")
            }
        }

    def pairs(vs: List[String]): List[(String, String)] = match vs {
        case a :: b :: rest => (a, b) :: pairs(rest)
        case _              => Nil
    }

    def edgeDist(x: String, y: String, p: (String, String), q: (String, String)): String =
        let (px, py) = p;
        let (qx, qy) = q;
        let ex = "(${qx} - ${px})";
        let ey = "(${qy} - ${py})";
        "((${ey} * (${x} - ${px}) - ${ex} * (${y} - ${py})) / sqrt(${ex} * ${ex} + ${ey} * ${ey}))"

    /// 凹みのある多角形（頂点は x0, y0, x1, y1, … の順・回る向きは問わない）。辺への距離の最小に、
    /// 点から右へ引いた線が辺と交わる数の偶奇（IQ の sdPolygon と同じ）で符号をつける。
    def polygon(x: String, y: String, vs: List[String]): Result[String, String] =
        let n = List.length(vs) / 2;
        if (Int32.remainder(List.length(vs), 2) != 0 or n < 3) Err("sdPolygon の引数は (x, y, x0, y0, x1, y1, x2, y2, …) で頂点は 3 つ以上")
        else {
            let pts = pairs(vs);
            let edges = List.zip(pts, List.append(List.drop(1, pts), List.take(1, pts)));
            let dists = List.map(e -> edgeSq(x, y, fst(e), snd(e)), edges);
            let flips = List.map(e -> edgeFlip(x, y, fst(e), snd(e)), edges);
            match (dists, flips) {
                case (d :: ds, f :: fs) =>
                    let dmin = List.foldLeft((acc, s) -> "min(${acc}, ${s})", d, ds);
                    let sgn = List.foldLeft((acc, s) -> "(${acc} * ${s})", f, fs);
                    Ok("(sqrt(${dmin}) * ${sgn})")
                case _ => Err("sdPolygon の頂点が足りない")
            }
        }

    /// 点から辺（線分）までの距離の 2 乗。
    def edgeSq(x: String, y: String, p: (String, String), q: (String, String)): String =
        let (px, py) = p;
        let (qx, qy) = q;
        let ex = "(${qx} - ${px})";
        let ey = "(${qy} - ${py})";
        let wx = "(${x} - ${px})";
        let wy = "(${y} - ${py})";
        let t = "clamp((${wx} * ${ex} + ${wy} * ${ey}) / (${ex} * ${ex} + ${ey} * ${ey}), 0.0, 1.0)";
        let dx = "(${wx} - ${ex} * ${t})";
        let dy = "(${wy} - ${ey} * ${t})";
        "(${dx} * ${dx} + ${dy} * ${dy})"

    /// 点から右への線が辺と交わるなら -1・交わらないなら 1。
    def edgeFlip(x: String, y: String, p: (String, String), q: (String, String)): String =
        let (px, py) = p;
        let (qx, qy) = q;
        let ex = "(${qx} - ${px})";
        let ey = "(${qy} - ${py})";
        let c1 = "step(${py}, ${y})";
        let c2 = "(1.0 - step(${qy}, ${y}))";
        let c3 = "step(${ey} * (${x} - ${px}), ${ex} * (${y} - ${py}))";
        "(1.0 - 2.0 * (${c1} * ${c2} * ${c3} + (1.0 - ${c1}) * (1.0 - ${c2}) * (1.0 - ${c3})))"
}
