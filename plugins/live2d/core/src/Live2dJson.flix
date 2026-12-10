// Live2dJson — ゼロ依存の軽量 JSON パーサと値取り出しヘルパ（Desktop / Web Wasm 共通・正規表現不使用）。

pub mod Live2dJson {

    pub enum Val {
        case JObj(Map[String, Val])
        case JArr(List[Val])
        case JStr(String)
        case JNum(Float64)
        case JBool(Bool)
        case JNull
    }

    pub def parseObject(text: String): Result[String, Map[String, Val]] =
        match parse(text) {
            case Ok(Val.JObj(m)) => Ok(m)
            case Ok(_)           => Err("JSON のルートがオブジェクトではありません")
            case Err(e)          => Err(e)
        }

    pub def parse(text: String): Result[String, Val] =
        let n = String.length(text);
        let p0 = skipWs(text, 0, n);
        match parseVal(text, p0, n) {
            case Ok((v, _)) => Ok(v)
            case Err(e)     => Err(e)
        }

    def skipWs(s: String, i: Int32, n: Int32): Int32 =
        if (i >= n) i
        else {
            let c = String.charAt(i, s);
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r') skipWs(s, i + 1, n)
            else i
        }

    def parseVal(s: String, i: Int32, n: Int32): Result[String, (Val, Int32)] =
        let p = skipWs(s, i, n);
        if (p >= n) Err("JSON の途中で終端に達しました")
        else {
            let c = String.charAt(p, s);
            if (c == '{') parseObj(s, p + 1, n, Map.empty())
            else if (c == '[') parseArr(s, p + 1, n, Nil)
            else if (c == '"')
                match parseStr(s, p + 1, n, Nil) {
                    case Ok((str, next)) => Ok((Val.JStr(str), next))
                    case Err(e)          => Err(e)
                }
            else if (c == 't' and p + 4 <= n and String.slice(start = p, end = p + 4, s) == "true")
                Ok((Val.JBool(true), p + 4))
            else if (c == 'f' and p + 5 <= n and String.slice(start = p, end = p + 5, s) == "false")
                Ok((Val.JBool(false), p + 5))
            else if (c == 'n' and p + 4 <= n and String.slice(start = p, end = p + 4, s) == "null")
                Ok((Val.JNull, p + 4))
            else parseNum(s, p, n)
        }

    def parseObj(s: String, i: Int32, n: Int32, acc: Map[String, Val]): Result[String, (Val, Int32)] =
        let p = skipWs(s, i, n);
        if (p >= n) Err("オブジェクトが閉じていません")
        else if (String.charAt(p, s) == '}') Ok((Val.JObj(acc), p + 1))
        else if (String.charAt(p, s) != '"') Err("キーが文字列ではありません")
        else match parseStr(s, p + 1, n, Nil) {
            case Err(e) => Err(e)
            case Ok((key, p1)) =>
                let p2 = skipWs(s, p1, n);
                if (p2 >= n or String.charAt(p2, s) != ':') Err("':' がありません")
                else match parseVal(s, p2 + 1, n) {
                    case Err(e) => Err(e)
                    case Ok((v, p3)) =>
                        let acc2 = Map.insert(key, v, acc);
                        let p4 = skipWs(s, p3, n);
                        if (p4 < n and String.charAt(p4, s) == ',') parseObj(s, p4 + 1, n, acc2)
                        else if (p4 < n and String.charAt(p4, s) == '}') Ok((Val.JObj(acc2), p4 + 1))
                        else Err("',' または '}' がありません")
                }
        }

    def parseArr(s: String, i: Int32, n: Int32, accRev: List[Val]): Result[String, (Val, Int32)] =
        let p = skipWs(s, i, n);
        if (p >= n) Err("配列が閉じていません")
        else if (String.charAt(p, s) == ']') Ok((Val.JArr(List.reverse(accRev)), p + 1))
        else match parseVal(s, p, n) {
            case Err(e) => Err(e)
            case Ok((v, p1)) =>
                let acc2 = v :: accRev;
                let p2 = skipWs(s, p1, n);
                if (p2 < n and String.charAt(p2, s) == ',') parseArr(s, p2 + 1, n, acc2)
                else if (p2 < n and String.charAt(p2, s) == ']') Ok((Val.JArr(List.reverse(acc2)), p2 + 1))
                else Err("',' または ']' がありません")
        }

    def parseStr(s: String, i: Int32, n: Int32, charsRev: List[Char]): Result[String, (String, Int32)] =
        if (i >= n) Err("文字列が閉じていません")
        else {
            let c = String.charAt(i, s);
            if (c == '"') Ok((charsToString(List.reverse(charsRev)), i + 1))
            else if (c == '\\' and i + 1 < n) {
                let esc = String.charAt(i + 1, s);
                let ch = match esc {
                    case 'n'  => '\n'
                    case 'r'  => '\r'
                    case 't'  => '\t'
                    case '"'  => '"'
                    case '\\' => '\\'
                    case '/'  => '/'
                    case _    => esc
                };
                parseStr(s, i + 2, n, ch :: charsRev)
            } else {
                parseStr(s, i + 1, n, c :: charsRev)
            }
        }

    def charsToString(cs: List[Char]): String =
        region rc {
            let sb = StringBuilder.empty(rc);
            List.forEach(c -> StringBuilder.append(c, sb), cs);
            StringBuilder.toString(sb)
        }

    def parseNum(s: String, start: Int32, n: Int32): Result[String, (Val, Int32)] =
        let endIdx = scanNumEnd(s, start, n);
        if (endIdx <= start) Err("数値を解釈できません")
        else {
            let slice = String.slice(start = start, end = endIdx, s);
            match Float64.fromString(slice) {
                case Some(v) => Ok((Val.JNum(v), endIdx))
                case None    => Err("数値の変換に失敗: ${slice}")
            }
        }

    def scanNumEnd(s: String, i: Int32, n: Int32): Int32 =
        if (i >= n) i
        else {
            let c = String.charAt(i, s);
            if ((c >= '0' and c <= '9') or c == '-' or c == '+' or c == '.' or c == 'e' or c == 'E')
                scanNumEnd(s, i + 1, n)
            else i
        }

    pub def asObject(el: Val): Option[Map[String, Val]] =
        match el { case Val.JObj(m) => Some(m), case _ => None }

    pub def asArray(el: Val): Option[List[Val]] =
        match el { case Val.JArr(xs) => Some(xs), case _ => None }

    pub def asString(el: Val): Option[String] =
        match el { case Val.JStr(s) => Some(s), case _ => None }

    pub def asFloat(el: Val): Option[Float64] =
        match el { case Val.JNum(x) => Some(x), case _ => None }

    pub def asInt(el: Val): Option[Int32] =
        asFloat(el) |> Option.flatMap(Float64.tryToInt32)

    pub def getObject(key: String, m: Map[String, Val]): Option[Map[String, Val]] =
        Map.get(key, m) |> Option.flatMap(asObject)

    pub def getArray(key: String, m: Map[String, Val]): List[Val] =
        Map.get(key, m) |> Option.flatMap(asArray) |> Option.getWithDefault(Nil)

    pub def getString(key: String, fallback: String, m: Map[String, Val]): String =
        Map.get(key, m) |> Option.flatMap(asString) |> Option.getWithDefault(fallback)

    pub def getFloat(key: String, fallback: Float64, m: Map[String, Val]): Float64 =
        Map.get(key, m) |> Option.flatMap(asFloat) |> Option.getWithDefault(fallback)

    pub def getInt(key: String, fallback: Int32, m: Map[String, Val]): Int32 =
        Map.get(key, m) |> Option.flatMap(asInt) |> Option.getWithDefault(fallback)

    pub def getBool(key: String, fallback: Bool, m: Map[String, Val]): Bool =
        match Map.get(key, m) {
            case Some(Val.JBool(b)) => b
            case _                  => fallback
        }
}
