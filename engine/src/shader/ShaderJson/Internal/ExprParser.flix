// ShaderJson.Internal.ExprParser — ShaderDoc の式の字（GLSL 風）を字の区切り（Token）に分け、式の木（Expr）へ組む。
// 型と kind の JSON への下ろしは ExprLower。ここは字の形だけを見る。

pub mod ShaderJson.Internal.ExprParser {

    /// 誤りの位置（式の字の 0 から数えた添字）と文。
    pub type alias ExprError = { pos = Int32, msg = String }

    /// 字の区切り。Int32 は式の字の中の位置。
    pub enum Token {
        case Num(String, Int32)
        case Ident(String, Int32)
        case Str(String, Int32)
        case ColorLit(String, Int32)
        case Sym(Char, Int32)
        case End(Int32)
    }

    /// 式の木。Int32 は式の字の中の位置（誤りの文に出す）。
    /// Num の字は書いたまま（`-0.008` は負の数の 1 語・`-(0.008)` は Neg）。
    pub enum Expr {
        case Num(String, Int32)
        case Neg(Expr, Int32)
        case Name(String, Int32)
        case Member(Expr, String, Int32)
        case Call(String, List[Expr], List[(String, Expr, Int32)], Int32)
        case Op(Char, Expr, Expr, Int32)
        case ColorLit(String, Int32)
        case Str(String, Int32)
        case Stops(List[(Expr, Expr)], Int32)
    }

    pub def posOf(e: Expr): Int32 = match e {
        case Expr.Num(_, p)           => p
        case Expr.Neg(_, p)           => p
        case Expr.Name(_, p)          => p
        case Expr.Member(_, _, p)     => p
        case Expr.Call(_, _, _, p)    => p
        case Expr.Op(_, _, _, p)      => p
        case Expr.ColorLit(_, p)      => p
        case Expr.Str(_, p)           => p
        case Expr.Stops(_, p)         => p
    }

    /// 式の字を Expr へ組む。
    pub def parse(src: String): Result[ExprError, Expr] =
        forM (
            toks <- tokenize(src);
            res  <- parseAdditive(toks, 0);
            _    <- expectEnd(toks, snd(res))
        ) yield fst(res)

    // ── 字の区切り ─────────────────────────────────────────────

    pub def tokenize(src: String): Result[ExprError, Vector[Token]] =
        lexFrom(src, String.length(src), 0, Nil) |> Result.map(rev -> List.toVector(List.reverse(rev)))

    def lexFrom(src: String, n: Int32, i: Int32, acc: List[Token]): Result[ExprError, List[Token]] =
        if (i >= n) Ok(Token.End(i) :: acc)
        else {
            let c = String.charAt(i, src);
            if (c == ' ' or c == '\n' or c == '\t' or c == '\r') lexFrom(src, n, i + 1, acc)
            else if (Char.isAsciiDigit(c)) {
                let j = scanNumber(src, n, i);
                lexFrom(src, n, j, Token.Num(String.slice({ start = i }, { end = j }, src), i) :: acc)
            }
            else if (isIdentStart(c)) {
                let j = scanWhile(isIdentPart, src, n, i + 1);
                lexFrom(src, n, j, Token.Ident(String.slice({ start = i }, { end = j }, src), i) :: acc)
            }
            else if (c == '#' or c == '@') {
                let j = scanWhile(isIdentPart, src, n, i + 1);
                lexFrom(src, n, j, Token.ColorLit(String.slice({ start = i }, { end = j }, src), i) :: acc)
            }
            else if (c == '"' or c == '\'') lexString(src, n, i, c, acc)
            else if (isSymbol(c)) lexFrom(src, n, i + 1, Token.Sym(c, i) :: acc)
            else Err({ pos = i, msg = "'${c}' は式に使えない字" })
        }

    def lexString(src: String, n: Int32, i: Int32, quote: Char, acc: List[Token]): Result[ExprError, List[Token]] =
        let j = scanWhile(ch -> ch != quote, src, n, i + 1);
        if (j >= n) Err({ pos = i, msg = "文字列が閉じていない（${quote} で閉じる）" })
        else lexFrom(src, n, j + 1, Token.Str(String.slice({ start = i + 1 }, { end = j }, src), i) :: acc)

    def scanWhile(ok: Char -> Bool, src: String, n: Int32, i: Int32): Int32 =
        if (i < n and ok(String.charAt(i, src))) scanWhile(ok, src, n, i + 1) else i

    /// 数の字の終わり（`12`・`0.5`・`1e-3`）。
    def scanNumber(src: String, n: Int32, i: Int32): Int32 =
        let intEnd = scanWhile(Char.isAsciiDigit, src, n, i);
        let fracEnd =
            if (intEnd + 1 < n and String.charAt(intEnd, src) == '.' and Char.isAsciiDigit(String.charAt(intEnd + 1, src)))
                scanWhile(Char.isAsciiDigit, src, n, intEnd + 1)
            else intEnd;
        scanExponent(src, n, fracEnd)

    def scanExponent(src: String, n: Int32, i: Int32): Int32 =
        let hasE = i < n and (String.charAt(i, src) == 'e' or String.charAt(i, src) == 'E');
        let signAt = if (hasE and i + 1 < n and (String.charAt(i + 1, src) == '-' or String.charAt(i + 1, src) == '+')) i + 2 else i + 1;
        if (hasE and signAt < n and Char.isAsciiDigit(String.charAt(signAt, src))) scanWhile(Char.isAsciiDigit, src, n, signAt)
        else i

    def isIdentStart(c: Char): Bool = Char.isLetter(c) or c == '_'

    def isIdentPart(c: Char): Bool = Char.isLetterOrDigit(c) or c == '_'

    def isSymbol(c: Char): Bool = match c {
        case '(' => true
        case ')' => true
        case ',' => true
        case '.' => true
        case '+' => true
        case '-' => true
        case '*' => true
        case '/' => true
        case '[' => true
        case ']' => true
        case ':' => true
        case _   => false
    }

    // ── 組み立て（下降型） ─────────────────────────────────────

    def tokAt(toks: Vector[Token], i: Int32): Token =
        let last = Vector.length(toks) - 1;
        Vector.get(if (i > last) last else i, toks)

    def tokPos(t: Token): Int32 = match t {
        case Token.Num(_, p)      => p
        case Token.Ident(_, p)    => p
        case Token.Str(_, p)      => p
        case Token.ColorLit(_, p) => p
        case Token.Sym(_, p)      => p
        case Token.End(p)         => p
    }

    def isSym(c: Char, t: Token): Bool = match t {
        case Token.Sym(s, _) => s == c
        case _               => false
    }

    def describe(t: Token): String = match t {
        case Token.Num(s, _)      => s
        case Token.Ident(s, _)    => s
        case Token.Str(s, _)      => "\"${s}\""
        case Token.ColorLit(s, _) => s
        case Token.Sym(c, _)      => "${c}"
        case Token.End(_)         => "式の終わり"
    }

    def expectSym(c: Char, toks: Vector[Token], i: Int32): Result[ExprError, Int32] =
        let t = tokAt(toks, i);
        if (isSym(c, t)) Ok(i + 1)
        else Err({ pos = tokPos(t), msg = "'${c}' が要る所に ${describe(t)} がある" })

    def expectEnd(toks: Vector[Token], i: Int32): Result[ExprError, Unit] =
        match tokAt(toks, i) {
            case Token.End(_) => Ok()
            case t            => Err({ pos = tokPos(t), msg = "${describe(t)} から先が式として読めない" })
        }

    def parseAdditive(toks: Vector[Token], i: Int32): Result[ExprError, (Expr, Int32)] =
        parseMultiplicative(toks, i) |> Result.flatMap(res -> additiveRest(toks, res))

    def additiveRest(toks: Vector[Token], acc: (Expr, Int32)): Result[ExprError, (Expr, Int32)] =
        let (lhs, i) = acc;
        match tokAt(toks, i) {
            case Token.Sym(c, p) if c == '+' or c == '-' =>
                parseMultiplicative(toks, i + 1) |> Result.flatMap(rhs ->
                    additiveRest(toks, (Expr.Op(c, lhs, fst(rhs), p), snd(rhs))))
            case _ => Ok(acc)
        }

    def parseMultiplicative(toks: Vector[Token], i: Int32): Result[ExprError, (Expr, Int32)] =
        parseUnary(toks, i) |> Result.flatMap(res -> multiplicativeRest(toks, res))

    def multiplicativeRest(toks: Vector[Token], acc: (Expr, Int32)): Result[ExprError, (Expr, Int32)] =
        let (lhs, i) = acc;
        match tokAt(toks, i) {
            case Token.Sym(c, p) if c == '*' or c == '/' =>
                parseUnary(toks, i + 1) |> Result.flatMap(rhs ->
                    multiplicativeRest(toks, (Expr.Op(c, lhs, fst(rhs), p), snd(rhs))))
            case _ => Ok(acc)
        }

    def parseUnary(toks: Vector[Token], i: Int32): Result[ExprError, (Expr, Int32)] =
        match (tokAt(toks, i), tokAt(toks, i + 1)) {
            case (Token.Sym('-', p), Token.Num(s, _)) => postfixRest(toks, (Expr.Num("-${s}", p), i + 2))
            case (Token.Sym('-', p), _)               =>
                parseUnary(toks, i + 1) |> Result.map(res -> (Expr.Neg(fst(res), p), snd(res)))
            case _ => parsePrimary(toks, i) |> Result.flatMap(res -> postfixRest(toks, res))
        }

    def postfixRest(toks: Vector[Token], acc: (Expr, Int32)): Result[ExprError, (Expr, Int32)] =
        let (e, i) = acc;
        match (tokAt(toks, i), tokAt(toks, i + 1)) {
            case (Token.Sym('.', _), Token.Ident(m, _)) => postfixRest(toks, (Expr.Member(e, m, posOf(e)), i + 2))
            case (Token.Sym('.', _), t)                 => Err({ pos = tokPos(t), msg = "'.' の後に成分の名前（x・y・r など）が要る" })
            case _                                      => Ok(acc)
        }

    def parsePrimary(toks: Vector[Token], i: Int32): Result[ExprError, (Expr, Int32)] =
        match tokAt(toks, i) {
            case Token.Num(s, p)      => Ok((Expr.Num(s, p), i + 1))
            case Token.Str(s, p)      => Ok((Expr.Str(s, p), i + 1))
            case Token.ColorLit(s, p) => Ok((Expr.ColorLit(s, p), i + 1))
            case Token.Ident(s, p)    =>
                if (isSym('(', tokAt(toks, i + 1))) parseCall(s, p, toks, i + 2)
                else Ok((Expr.Name(s, p), i + 1))
            case Token.Sym('(', _)    =>
                parseAdditive(toks, i + 1) |> Result.flatMap(res ->
                    expectSym(')', toks, snd(res)) |> Result.map(j -> (fst(res), j)))
            case Token.Sym('[', p)    => parseStops(toks, i + 1, p)
            case t                    => Err({ pos = tokPos(t), msg = "${describe(t)} の所に値が要る" })
        }

    def parseCall(name: String, p: Int32, toks: Vector[Token], i: Int32): Result[ExprError, (Expr, Int32)] =
        if (isSym(')', tokAt(toks, i))) Ok((Expr.Call(name, Nil, Nil, p), i + 1))
        else callArgs(name, p, toks, i, Nil, Nil)

    def callArgs(name: String, p: Int32, toks: Vector[Token], i: Int32,
                 pos: List[Expr], named: List[(String, Expr, Int32)]): Result[ExprError, (Expr, Int32)] =
        parseArg(toks, i) |> Result.flatMap(res -> {
            let (arg, j) = res;
            let (pos1, named1) = addArg(arg, pos, named);
            match tokAt(toks, j) {
                case Token.Sym(',', _) => callArgs(name, p, toks, j + 1, pos1, named1)
                case Token.Sym(')', _) => Ok((Expr.Call(name, List.reverse(pos1), List.reverse(named1), p), j + 1))
                case t                 => Err({ pos = tokPos(t), msg = "${name}( の引数の後に ',' か ')' が要る" })
            }
        })

    enum Arg {
        case Positional(Expr)
        case Named((String, Expr, Int32))
    }

    /// 引数を位置の列か名前つきの列へ積む（どちらも逆順・閉じた所で戻す）。
    def addArg(arg: Arg, pos: List[Expr], named: List[(String, Expr, Int32)]): (List[Expr], List[(String, Expr, Int32)]) =
        match arg {
            case Arg.Positional(e) => (e :: pos, named)
            case Arg.Named(n)      => (pos, n :: named)
        }

    /// 引数 1 つ: `名前: 式`（名前つき）か `式`。
    def parseArg(toks: Vector[Token], i: Int32): Result[ExprError, (Arg, Int32)] =
        match (tokAt(toks, i), tokAt(toks, i + 1)) {
            case (Token.Ident(n, p), Token.Sym(':', _)) =>
                parseAdditive(toks, i + 2) |> Result.map(res -> (Arg.Named((n, fst(res), p)), snd(res)))
            case _ =>
                parseAdditive(toks, i) |> Result.map(res -> (Arg.Positional(fst(res)), snd(res)))
        }

    /// gradient の区切り `[0.0: #102030, 0.5: @sky]`。
    def parseStops(toks: Vector[Token], i: Int32, p: Int32): Result[ExprError, (Expr, Int32)] =
        stopsFrom(toks, i, p, Nil)

    def stopsFrom(toks: Vector[Token], i: Int32, p: Int32, acc: List[(Expr, Expr)]): Result[ExprError, (Expr, Int32)] =
        forM (
            at    <- parseAdditive(toks, i);
            j     <- expectSym(':', toks, snd(at));
            color <- parseAdditive(toks, j);
            next  <- stopsNext(toks, snd(color), p, (fst(at), fst(color)) :: acc)
        ) yield next

    def stopsNext(toks: Vector[Token], i: Int32, p: Int32, acc: List[(Expr, Expr)]): Result[ExprError, (Expr, Int32)] =
        match tokAt(toks, i) {
            case Token.Sym(',', _) => stopsFrom(toks, i + 1, p, acc)
            case Token.Sym(']', _) => Ok((Expr.Stops(List.reverse(acc), p), i + 1))
            case t                 => Err({ pos = tokPos(t), msg = "gradient の区切りの後に ',' か ']' が要る" })
        }

    // ── 誤りの文に出す字 ─────────────────────────────────────

    /// 誤りの文: `<place> の 14 字目: <文>`（式が複数行なら `<place> の 2 行 5 字目: <文>`）。字は 1 から数える。
    pub def message(place: String, src: String, e: ExprError): String =
        let before = String.slice({ start = 0 }, { end = Int32.min(e#pos, String.length(src)) }, src);
        let rows = TextSplit.lines(before ++ "x");
        let lineNo = Int32.max(1, List.length(rows));
        let col = String.length(List.last(rows) |> Option.getWithDefault("x"));
        if (lineNo == 1) "${place} の ${Int32.toString(col)} 字目: ${e#msg}"
        else "${place} の ${Int32.toString(lineNo)} 行 ${Int32.toString(col)} 字目: ${e#msg}"


    /// Expr を式の字へ戻す（誤りの文に出す・括弧は要る所だけ）。
    pub def show(e: Expr): String = match e {
        case Expr.Num(s, _)            => s
        case Expr.Neg(x, _)            => "-(${show(x)})"
        case Expr.Name(n, _)           => n
        case Expr.Member(x, m, _)      => "${showAtom(x)}.${m}"
        case Expr.Call(f, ps, ns, _)   =>
            let args = List.append(List.map(show, ps), List.map(n -> { let (k, v, _) = n; "${k}: ${show(v)}" }, ns));
            "${f}(${String.intercalate(", ", args)})"
        case Expr.Op(c, a, b, _)       => "${show(a)} ${c} ${showAtom(b)}"
        case Expr.ColorLit(s, _)       => s
        case Expr.Str(s, _)            => "'${s}'"
        case Expr.Stops(_, _)          => "[..]"
    }

    def showAtom(e: Expr): String = match e {
        case Expr.Op(_, _, _, _) => "(${show(e)})"
        case _                   => show(e)
    }

}
