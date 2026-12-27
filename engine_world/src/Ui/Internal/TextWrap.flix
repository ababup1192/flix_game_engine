// 折り返しと省略。並べる所がここで行に分け、描く所は分けた行をそのまま読む。
// 幅は measure（字の列と始まり・終わり → 幅）で受ける。送りは字ごとに足せる値であること。
// WhyNot: 切り出した字を測らない — 単位ごとの切り出しが並べ直しの割り当てを増やす。

pub mod Ui.Internal.TextWrap {

    /// 改行で分けた段落。
    // WhyNot: いつも字の列へ分けて組み直さない — 改行の無い字が大半で、並べ直しの割り当てが増える。
    pub def paragraphsOf(text: String): List[String] =
        if (not String.contains({substr = "\n"}, text)) text :: Nil
        else TextLayout.splitLines(text) |> List.map(cs -> List.join("", List.map(Char.toString, cs)))

    def codeAt(text: String, i: Int32): Int32 = Char.toBmpCodePoint(String.charAt(i, text))

    def isLatin(code: Int32): Bool = code > 32 and code < 0x2E80

    def isHighSurrogate(code: Int32): Bool = code >= 0xD800 and code <= 0xDBFF

    def isLowSurrogate(code: Int32): Bool = code >= 0xDC00 and code <= 0xDFFF

    /// 行の頭に置かない字。
    // WhyNot: 字の列の中を探さない — 1 字ごとに切り出しの割り当てが出て、並べ直しの大半を占める。
    def isNoStart(c: Char): Bool = match c {
        case '、' => true case '。' => true case '，' => true case '．' => true case '・' => true case '：' => true case '；' => true case '」' => true
        case '』' => true case '）' => true case '】' => true case '〕' => true case '〉' => true case '》' => true case '｝' => true case '］' => true
        case '！' => true case '？' => true case 'ー' => true case '…' => true case '‥' => true case '々' => true case 'ぁ' => true case 'ぃ' => true
        case 'ぅ' => true case 'ぇ' => true case 'ぉ' => true case 'っ' => true case 'ゃ' => true case 'ゅ' => true case 'ょ' => true case 'ゎ' => true
        case 'ァ' => true case 'ィ' => true case 'ゥ' => true case 'ェ' => true case 'ォ' => true case 'ッ' => true case 'ャ' => true case 'ュ' => true
        case 'ョ' => true case 'ヮ' => true case ',' => true case '.' => true case ':' => true case ';' => true case '!' => true case '?' => true
        case ')' => true case ']' => true case '}' => true case '%' => true
        case _ => false
    }

    /// 行の終わりに置かない字。
    def isNoEnd(c: Char): Bool = match c {
        case '「' => true case '『' => true case '（' => true case '【' => true case '〔' => true case '〈' => true case '《' => true case '｛' => true
        case '［' => true case '(' => true case '[' => true case '{' => true
        case _ => false
    }

    // ── 数の連なり ──
    // 中では省略の切り目も改行も置かない。数が途中で切れると、別の正しい値に見える。

    /// 連なりを組み立てる時の字の区切り。Word は半角の続き。
    // WhyNot: 字全体を区切りの列にしてから調べない — 数の無い所まで毎コマ割り当てて、長い段落の並べ直しが 2 倍になる。
    enum Token {
        case End
        case Space
        case Word(Bool, Bool, Bool)
        case Digit
        case Scale
        case Symbol
        case Joiner
        case Wide
        case Break
    }

    def isDigitCode(c: Int32): Bool = (c >= 0x30 and c <= 0x39) or (c >= 0xFF10 and c <= 0xFF19)

    /// 万・億・兆・千・百。
    def isScaleCode(c: Int32): Bool = c == 0x4E07 or c == 0x5104 or c == 0x5146 or c == 0x5343 or c == 0x767E

    /// 全角の記号。
    def isSymbolCode(c: Int32): Bool =
        (c >= 0xFF01 and c <= 0xFF0F) or (c >= 0xFF1A and c <= 0xFF20) or (c >= 0xFF3B and c <= 0xFF40) or
        (c >= 0xFF5B and c <= 0xFF65) or (c >= 0xFFE0 and c <= 0xFFE6)

    def isAsciiLetter(c: Int32): Bool = (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A)

    def wordEnd(text: String, i: Int32): Int32 =
        if (i < String.length(text) and isLatin(codeAt(text, i))) wordEnd(text, i + 1) else i

    def wordStart(text: String, i: Int32, floor: Int32): Int32 =
        if (i > floor and isLatin(codeAt(text, i - 1))) wordStart(text, i - 1, floor) else i

    def symbolStart(text: String, i: Int32, floor: Int32): Int32 =
        if (i > floor and isSymbolCode(codeAt(text, i - 1))) symbolStart(text, i - 1, floor) else i

    def hasDigitIn(text: String, i: Int32, end: Int32): Bool =
        i < end and (isDigitCode(codeAt(text, i)) or hasDigitIn(text, i + 1, end))

    def tokenEnd(text: String, i: Int32): Int32 =
        if (i >= String.length(text)) i
        else {
            let c = codeAt(text, i);
            if (isLatin(c)) wordEnd(text, i)
            else if (isHighSurrogate(c) and i + 1 < String.length(text)) i + 2
            else i + 1
        }

    /// 時間・週間 のように 2 字で 1 つの単位。
    def isPairUnit(text: String, i: Int32): Bool =
        if (i + 1 >= String.length(text)) false
        else {
            let first = codeAt(text, i);
            let second = codeAt(text, i + 1);
            (first == 0x6642 and second == 0x9593) or
            ((first == 0x304B or first == 0x30F6 or first == 0x30AB or first == 0x30F5) and second == 0x6708) or
            ((first == 0x9031 or first == 0x5E74 or first == 0x5206 or first == 0x79D2) and second == 0x9593)
        }

    /// 半角の語の、最初の数の字より前にある英字の数。
    def lettersBeforeDigit(text: String, i: Int32, end: Int32, count: Int32): Int32 =
        if (i >= end or isDigitCode(codeAt(text, i))) count
        else lettersBeforeDigit(text, i + 1, end, if (isAsciiLetter(codeAt(text, i))) count + 1 else count)

    /// 数を書いた語か（中身が数の字になりうる語）。
    // WhyNot: 数の字があれば全部そうしない — DragonSlayer99 やメールアドレスが省略されず、縮み続ける。
    def isNumberWord(text: String, i: Int32, end: Int32): Bool =
        hasDigitIn(text, i, end) and lettersBeforeDigit(text, i, end, 0) < 4

    /// Word の欄は (数を書いた語か, 英字などの単位で終わるか, つなぎの字か)。
    def tokenAt(text: String, i: Int32): Token =
        if (i >= String.length(text)) Token.End
        else {
            let c = codeAt(text, i);
            // 〜 と ～ は範囲の印。
            if (c == 0x301C or c == 0xFF5E or c == 0xFF0F or c == 0xFF1A) Token.Joiner
            else if (isLatin(c)) {
                let end = wordEnd(text, i);
                let last = codeAt(text, end - 1);
                Token.Word(isNumberWord(text, i, end), isAsciiLetter(last) or last == 0x25,
                           end == i + 1 and (c == 0x2F or c == 0x3A or c == 0x2D or c == 0x7E))
            }
            else if (c == 32 or c == 0x3000) Token.Space
            else if (c < 32) Token.Break
            else if (isDigitCode(c)) Token.Digit
            else if (isScaleCode(c)) Token.Scale
            else if (isSymbolCode(c)) Token.Symbol
            else Token.Wide
        }

    def spacesSkipped(text: String, i: Int32): Int32 =
        match tokenAt(text, i) {
            case Token.Space => spacesSkipped(text, i + 1)
            case _ => i
        }

    /// 数の後ろ（i から）を足した (終わり, 単位の無い数で終わったか)。hasUnit = 数の字が英字などの単位で終わっている。
    def numberTail(text: String, i: Int32, hasUnit: Bool): (Int32, Bool) =
        match tokenAt(text, i) {
            case Token.Digit => numberTail(text, i + 1, false)
            case Token.Scale => numberTail(text, i + 1, false)
            case Token.Word(true, unit, _) => numberTail(text, tokenEnd(text, i), unit)
            case Token.Symbol => match tokenAt(text, i + 1) {
                case Token.Digit => numberTail(text, i + 2, false)
                case _ => unitTail(text, i, hasUnit)
            }
            case _ => joinedTail(text, i, hasUnit)
        }

    /// 空白の後ろの数と、`/` `:` `〜` `-` の後ろの数は、そこまで 1 つの数。
    def joinedTail(text: String, i: Int32, hasUnit: Bool): (Int32, Bool) = {
        let at = spacesSkipped(text, i);
        match tokenAt(text, at) {
            case Token.Digit => numberTail(text, at + 1, false)
            case Token.Word(true, unit, _) => numberTail(text, tokenEnd(text, at), unit)
            case Token.Joiner => rangeTail(text, i, at, hasUnit)
            case Token.Word(_, _, true) => rangeTail(text, i, at, hasUnit)
            case _ => unitTail(text, i, hasUnit)
        }
    }

    def rangeTail(text: String, i: Int32, joiner: Int32, hasUnit: Bool): (Int32, Bool) = {
        let next = spacesSkipped(text, tokenEnd(text, joiner));
        match tokenAt(text, next) {
            case Token.Digit => numberTail(text, next + 1, false)
            case Token.Word(true, unit, _) => numberTail(text, tokenEnd(text, next), unit)
            case _ => unitTail(text, i, hasUnit)
        }
    }

    /// 単位を 1 つだけ足す（空白 1 つまで離れてよい）。単位の後ろは切ってよい。
    def unitTail(text: String, i: Int32, hasUnit: Bool): (Int32, Bool) =
        if (hasUnit) (i, false)
        else {
            let near = match tokenAt(text, i) {
                case Token.Space => i + 1
                case _ => i
            };
            let bare = (i, isDigitCode(codeAt(text, i - 1)));
            if (isPairUnit(text, near)) (near + 2, false)
            else match tokenAt(text, near) {
                case Token.Symbol => (tokenEnd(text, near), false)
                case Token.Wide => (tokenEnd(text, near), false)
                case Token.Word(false, _, false) => (tokenEnd(text, near), false)
                case _ => bare
            }
        }

    def nextDigit(text: String, i: Int32): Int32 =
        if (i < String.length(text) and not isDigitCode(codeAt(text, i))) nextDigit(text, i + 1) else i

    /// offset から後ろの最初の連なりの (始まり, 終わり, 単位の無い数で終わったか)。
    def nextRun(text: String, offset: Int32): Option[(Int32, Int32, Bool)] = {
        let digit = nextDigit(text, offset);
        if (digit >= String.length(text)) None
        else if (isLatin(codeAt(text, digit))) {
            let number = wordStart(text, digit, offset);
            let after = wordEnd(text, digit);
            let last = codeAt(text, after - 1);
            let (end, isBare) = numberTail(text, after, isAsciiLetter(last) or last == 0x25);
            // 名前に続く数は、数の字から後ろを守る（名前は切ってよい）。
            let start = if (isNumberWord(text, number, after)) symbolStart(text, number, offset) else digit;
            Some((start, end, isBare))
        } else {
            let (end, isBare) = numberTail(text, digit + 1, false);
            Some((symbolStart(text, digit, offset), end, isBare))
        }
    }

    def runsFrom(text: String, offset: Int32, done: List[(Int32, Int32)]): List[(Int32, Int32)] =
        match nextRun(text, offset) {
            case None => List.reverse(done)
            case Some((start, end, isBare)) =>
                // 単位の無い数は、終わりの位置でも切れない（1 字ぶん連なりを伸ばす）。
                let kept = if (isBare and end < String.length(text)) end + 1 else end;
                runsFrom(text, end, (start, kept) :: done)
        }

    /// 数の連なりの (始まり, 終わり)。前から順。
    pub def numberRunsOf(text: String): List[(Int32, Int32)] = runsFrom(text, 0, Nil)

    /// 全部が 1 つの数の連なりか（切れる所が 1 つも無い字）。
    pub def isNumberOnly(text: String): Bool =
        let first = spacesSkipped(text, 0);
        // 数でも記号でも括弧でもない字で始まる文は、後ろを読まずに決まる。
        let canStart = match tokenAt(text, first) {
            case Token.Digit => true
            case Token.Symbol => true
            case Token.Word(isNumber, _, _) => isNumber
            case _ => isOpening(codeAt(text, Int32.min(first, Int32.max(0, String.length(text) - 1))))
        };
        String.length(text) > 0 and canStart and (match nextRun(text, 0) {
            case Some((start, end, _)) => isLead(text, 0, start) and isBlank(text, end, String.length(text))
            case None => false
        })

    /// 開き括弧。
    def isOpening(c: Int32): Bool =
        c == 0x28 or c == 0x5B or c == 0x7B or c == 0xAB or c == 0x300C or c == 0x300E or c == 0x3010 or
        c == 0x3008 or c == 0x300A or c == 0x3014 or c == 0xFF08 or c == 0xFF3B or c == 0xFF5B

    def isSpaceCode(c: Int32): Bool = c == 32 or c == 0x3000

    /// i から end の手前までが空白か開き括弧だけか。
    def isLead(text: String, i: Int32, end: Int32): Bool =
        i >= end or ((isSpaceCode(codeAt(text, i)) or isOpening(codeAt(text, i))) and isLead(text, i + 1, end))

    def isBlank(text: String, i: Int32, end: Int32): Bool =
        i >= end or (isSpaceCode(codeAt(text, i)) and isBlank(text, i + 1, end))

    /// i の手前で切ると runs の中で切れるか。runs の先頭だけを見る。
    def isInside(runs: List[(Int32, Int32)], i: Int32): Bool =
        match runs {
            case (start, end) :: _ => i > start and i < end
            case Nil => false
        }

    /// 後ろから進む時に、i より後ろで始まる連なりを捨てる。runs は後ろから順。
    def before(runs: List[(Int32, Int32)], i: Int32): List[(Int32, Int32)] =
        match runs {
            case (start, _) :: rest if start >= i => before(rest, i)
            case _ => runs
        }

    /// 前から進む時に、i より前で終わる連なりを捨てる。runs は前から順。
    def after(runs: List[(Int32, Int32)], i: Int32): List[(Int32, Int32)] =
        match runs {
            case (_, end) :: rest if end <= i => after(rest, i)
            case _ => runs
        }

    def isJoinedByRule(text: String, i: Int32): Bool =
        let prev = codeAt(text, i - 1);
        let next = codeAt(text, i);
        isHighSurrogate(prev) or isLowSurrogate(next) or (isLatin(prev) and isLatin(next)) or
        isNoStart(String.charAt(i, text)) or isNoEnd(String.charAt(i - 1, text))

    /// 範囲の印など、前後の数をつなぐ字。
    def isJoinerCode(c: Int32): Bool =
        c == 0x2F or c == 0x3A or c == 0x2D or c == 0x7E or c == 0xFF0F or c == 0xFF1A or c == 0x301C or c == 0xFF5E

    /// i が、空白で並ぶ 2 つの数の後ろの方の頭か。
    def isSpacedNumberAt(text: String, i: Int32): Bool =
        i > 0 and isSpaceCode(codeAt(text, i - 1)) and isDigitCode(codeAt(text, i)) and {
            let prev = blankTrimmed(text, i);
            prev > 0 and not isJoinerCode(codeAt(text, prev - 1))
        }

    /// 折り返しで i の手前を切れないか。
    // WhyNot: 空白で並ぶ数も省略と同じに守らない — 1 行に収まるまで縮み続ける。
    def isHeld(text: String, runs: List[(Int32, Int32)], i: Int32): Bool =
        isInside(runs, i) and not isSpacedNumberAt(text, i)

    /// 空白で並ぶ数があるか。
    pub def hasSpacedNumbers(text: String): Bool = hasSpacedNumbersFrom(text, 1)

    def hasSpacedNumbersFrom(text: String, i: Int32): Bool =
        i < String.length(text) and (isSpacedNumberAt(text, i) or hasSpacedNumbersFrom(text, i + 1))

    /// 折り返せない単位の (始まり, 終わり)。
    def unitsOf(text: String): List[(Int32, Int32)] =
        unitsFrom(text, List.reverse(numberRunsOf(text)), String.length(text), String.length(text) - 1, String.length(text), Nil)

    def unitsFrom(text: String, runs: List[(Int32, Int32)], n: Int32, i: Int32, end: Int32,
                  acc: List[(Int32, Int32)]): List[(Int32, Int32)] =
        if (n == 0) Nil
        else if (i <= 0) (0, end) :: acc
        else {
            let near = before(runs, i);
            if (isHeld(text, near, i) or isJoinedByRule(text, i)) unitsFrom(text, near, n, i - 1, end, acc)
            else unitsFrom(text, near, n, i - 1, i, (i, end) :: acc)
        }

    /// end の手前の空白を除いた終わり。
    def trimmedEnd(text: String, start: Int32, end: Int32): Int32 =
        if (end > start and String.charAt(end - 1, text) == ' ') trimmedEnd(text, start, end - 1) else end

    def whole(text: String, measure: (String, Int32, Int32) -> Float64): Float64 =
        measure(text, 0, String.length(text))

    /// 折り返せない単位の中で一番広い幅（これより狭い箱には入らない）。
    pub def longestUnitOf(text: String, measure: (String, Int32, Int32) -> Float64): Float64 =
        paragraphsOf(text) |> List.foldLeft((best, p) -> longestFrom(p, numberRunsOf(p), measure, 0, 1, best), 0.0)

    def longestFrom(p: String, runs: List[(Int32, Int32)], measure: (String, Int32, Int32) -> Float64, start: Int32,
                    i: Int32, best: Float64): Float64 =
        let n = String.length(p);
        let near = after(runs, i);
        if (n == 0) best
        else if (i < n and (isHeld(p, near, i) or isJoinedByRule(p, i))) longestFrom(p, near, measure, start, i + 1, best)
        else {
            let next = Float64.max(best, measure(p, start, trimmedEnd(p, start, i)));
            if (i >= n) next else longestFrom(p, near, measure, i, i + 1, next)
        }

    /// 1 単位の (始まり, 終わり, 幅, 行末の空白を除いた幅)。
    type alias Piece = { start = Int32, end = Int32, advance = Float64, solid = Float64, isSpace = Bool }

    def piecesOf(text: String, measure: (String, Int32, Int32) -> Float64): List[Piece] =
        unitsOf(text) |> List.map(u -> {
            let (start, end) = u;
            let advance = measure(text, start, end);
            let trimmed = trimmedEnd(text, start, end);
            { start = start, end = end, advance = advance,
              solid = if (trimmed == end) advance else measure(text, start, trimmed),
              isSpace = trimmed == start }
        })

    /// 詰められるだけ詰めた行の (始まり, 終わり)。行の頭の空白は飛ばす。
    def fitted(pieces: List[Piece], width: Float64): List[(Int32, Int32)] =
        let (done, current, _) = List.foldLeft((acc, p) -> {
            let (lines, line, used) = acc;
            match line {
                case None =>
                    if (p#isSpace and not List.isEmpty(lines)) acc
                    else (lines, Some((p#start, p#end)), p#advance)
                case Some((a, _)) =>
                    if (p#isSpace or used + p#solid <= width + 0.001) (lines, Some((a, p#end)), used + p#advance)
                    else (Option.getWithDefault((0, 0), line) :: lines, Some((p#start, p#end)), p#advance)
            }
        }, (Nil, None, 0.0), pieces);
        List.reverse(match current {
            case Some(c) => c :: done
            case None => done
        })

    /// 最後の行が 2 字以下なら、行の数を変えない一番狭い幅で折り直す。
    def balanced(pieces: List[Piece], lines: List[(Int32, Int32)], width: Float64): List[(Int32, Int32)] =
        match List.last(lines) {
            case Some((a, b)) =>
                if (List.length(lines) < 2 or b - a > 2) lines
                else {
                    let count = List.length(lines);
                    let widest = List.foldLeft((w, p) -> Float64.max(w, p#solid), 0.0, pieces);
                    let narrowest = narrow(pieces, count, widest, width, 20);
                    fitted(pieces, narrowest)
                }
            case None => lines
        }

    /// fitted(pieces, width) の行の数（行の列は作らない）。
    def lineCount(pieces: List[Piece], width: Float64, used: Float64, count: Int32): Int32 =
        match pieces {
            case Nil => count
            case p :: rest =>
                if (count == 0) lineCount(rest, width, p#advance, 1)
                else if (p#isSpace or used + p#solid <= width + 0.001) lineCount(rest, width, used + p#advance, count)
                else lineCount(rest, width, p#advance, count + 1)
        }

    def narrow(pieces: List[Piece], count: Int32, lo: Float64, hi: Float64, rounds: Int32): Float64 =
        if (rounds <= 0 or hi - lo < 0.5) hi
        else {
            let mid = (lo + hi) / 2.0;
            if (lineCount(pieces, mid, 0.0, 0) > count) narrow(pieces, count, mid, hi, rounds - 1)
            else narrow(pieces, count, lo, mid, rounds - 1)
        }

    def wrapped(paragraph: String, width: Float64, measure: (String, Int32, Int32) -> Float64): List[String] =
        if (whole(paragraph, measure) <= width + 0.001) paragraph :: Nil
        else {
            let pieces = piecesOf(paragraph, measure);
            balanced(pieces, fitted(pieces, width), width) |> List.map(l -> {
                let (start, end) = l;
                String.slice(start = start, end = trimmedEnd(paragraph, start, end), paragraph)
            })
        }

    /// width に折り返した行（改行・禁則つき）。
    pub def linesOf(text: String, width: Float64, measure: (String, Int32, Int32) -> Float64): List[String] =
        paragraphsOf(text) |> List.flatMap(p -> wrapped(p, width, measure))

    /// 1 行に収めた字。入らなければ末尾を mark にする。改行は詰める。
    /// 数の連なりの中では切らず、残せる字が無ければ元の字のまま返す（縮めるのは呼ぶ側）。
    pub def ellipsized(text: String, width: Float64, mark: String, measure: (String, Int32, Int32) -> Float64): String =
        let line = List.join("", paragraphsOf(text));
        if (whole(line, measure) <= width + 0.001) line
        else longestPrefix(line, numberRunsOf(line), width, mark, measure, 0, String.length(line) - 1)

    /// 後ろの行を落とした時の、残す最後の行。末尾に mark を付ける。
    // WhyNot: そのまま後ろに付けない — 単位の無い数の直後の「…」は、途中で切れた数に読める。
    pub def marked(line: String, mark: String): String =
        let probe = line + "  x";
        let runs = numberRunsOf(probe);
        let end = keptEnd(probe, runs, String.length(line));
        if (isNumberLost(probe, runs, end)) line else String.slice(start = 0, end = end, probe) + mark

    /// n 以下で切れる一番後ろの位置。
    def allowedAt(runs: List[(Int32, Int32)], n: Int32): Int32 =
        match after(runs, n) {
            case (start, end) :: _ if n > start and n < end => start
            case _ => n
        }

    def blankTrimmed(line: String, end: Int32): Int32 =
        if (end > 0 and isSpaceCode(codeAt(line, end - 1))) blankTrimmed(line, end - 1) else end

    /// 先頭から n 字までに残せる終わり。数の手前の空白は残さない。
    def keptEnd(line: String, runs: List[(Int32, Int32)], n: Int32): Int32 =
        let free = allowedAt(runs, n);
        let safe = if (free > 0 and isHighSurrogate(codeAt(line, free - 1))) free - 1 else free;
        if (List.isEmpty(runs)) safe
        else {
            let trimmed = blankTrimmed(line, safe);
            if (trimmed == safe) safe else keptEnd(line, runs, trimmed)
        }

    /// end で切ると、最初の数が消えて空白か開き括弧しか残らないか。
    def isNumberLost(line: String, runs: List[(Int32, Int32)], end: Int32): Bool =
        match runs {
            case (start, _) :: _ => end <= start and isLead(line, 0, start)
            case Nil => false
        }

    def cutAt(line: String, runs: List[(Int32, Int32)], n: Int32, mark: String): String =
        let end = keptEnd(line, runs, n);
        if (isNumberLost(line, runs, end)) line else String.slice(start = 0, end = end, line) + mark

    def longestPrefix(line: String, runs: List[(Int32, Int32)], width: Float64, mark: String,
                      measure: (String, Int32, Int32) -> Float64, lo: Int32, hi: Int32): String =
        if (lo >= hi) cutAt(line, runs, lo, mark)
        else {
            let mid = (lo + hi + 1) / 2;
            // 最初の数が消える位置は、幅を見ずに後ろを探す。
            if (isNumberLost(line, runs, keptEnd(line, runs, mid)) or
                    whole(cutAt(line, runs, mid, mark), measure) <= width + 0.001)
                longestPrefix(line, runs, width, mark, measure, mid, hi)
            else longestPrefix(line, runs, width, mark, measure, lo, mid - 1)
        }
}
