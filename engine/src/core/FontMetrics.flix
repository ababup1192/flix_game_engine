// FontMetrics — 字の送り・上下の高さ・字ごとの四角（絵は持たない）。更新・描画・再生・テストが同じ値で字の幅を数える。
pub mod FontMetrics {
    /// units は BMP の符号位置ごとの送り（字が無い所は -1）。everyGlyph は、表に無い字も在ることにする印。
    /// boxes は 256 字ごとのページで、字 1 つが 2 語（xMin と yMin・xMax と yMax を 16 bit ずつ）。
    /// 全部 0 の字は見える絵が無い。四角を持つ字が無いページは空で、boxes 自体が空なら四角を読めないフォント。
    type alias Table = {
        unitsPerEm = Int32, ascent = Int32, descent = Int32, lineGap = Int32,
        units = Vector[Int32], supplementary = Map[Int32, Int32], digitUnits = Int32,
        boxes = Vector[Vector[Int32]], supplementaryBoxes = Map[Int32, (Int32, Int32)],
        capSpan = Option[(Int32, Int32)], digitSpan = Option[(Int32, Int32)],
        cjkSpan = Option[(Int32, Int32)],
        // 0〜9 を等幅の枠に置いた時の、枠の左右の端から絵までの空きの一番小さい値。
        digitMargins = (Int32, Int32),
        everyGlyph = Bool, fingerprint = Int64
    }

    /// 字の四角の表（Table の boxes と supplementaryBoxes）。
    type alias Boxes = { boxes = Vector[Vector[Int32]], supplementaryBoxes = Map[Int32, (Int32, Int32)] }

    /// TTF の glyf を引くのに要る表の場所。
    type alias Outlines = { loca = Int32, glyf = Int32, isLong = Bool }

    /// 字の種類の高さの区分。Cap は大文字・Digit は数字・Cjk は漢字。
    pub enum SpanKind with Eq {
        case Cap,
        case Digit,
        case Cjk
    }

    enum FontMetricsValue { case FontMetricsValue(Table) }

    pub type alias FontMetrics = FontMetricsValue

    /// 全ての字が 1 em の仮の表（フォントを読まないテストと、読めなかった時の代わり）。
    pub def fixedEm(): FontMetrics =
        makeValue({ unitsPerEm = 1, ascent = 1, descent = 0, lineGap = 0 }, Vector.empty(), Map.empty(), noBoxes(), true)

    /// TTF / OTF の head・hhea・hmtx・cmap（format 4 と 12）を読む。字の四角は loca と glyf があるフォントだけ読む。
    pub def parse(bytes: Vector[Int8]): Result[String, FontMetrics] =
        let length = Vector.length(bytes);
        if (length < 12 or 12 + 16 * u16(bytes, 4) > length) Err("フォントが短すぎる（表の一覧が切れている）")
        else {
            let tableCount = u16(bytes, 4);
            let head = findTable(bytes, 0x68656164, 54, 0, tableCount);
            let hhea = findTable(bytes, 0x68686561, 36, 0, tableCount);
            let hmtx = findTable(bytes, 0x686d7478, 4, 0, tableCount);
            let cmap = findTable(bytes, 0x636d6170, 4, 0, tableCount);
            match (head, hhea, hmtx, cmap) {
                case (Some(headAt), Some(hheaAt), Some(hmtxAt), Some(cmapAt)) =>
                    let unitsPerEm = u16(bytes, headAt + 18);
                    let metricCount = u16(bytes, hheaAt + 34);
                    let subtableCount = u16(bytes, cmapAt + 2);
                    if (unitsPerEm == 0 or metricCount == 0 or hmtxAt + 4 * metricCount > length or cmapAt + 4 + 8 * subtableCount > length)
                        Err("フォントの head・hhea・hmtx・cmap の中身が壊れている")
                    else {
                        let advanceOfGlyph = glyph -> u16(bytes, hmtxAt + 4 * Int32.min(glyph, metricCount - 1));
                        let vertical = { unitsPerEm = unitsPerEm, ascent = s16(bytes, hheaAt + 4),
                                         descent = s16(bytes, hheaAt + 6), lineGap = s16(bytes, hheaAt + 8) };
                        match pickSubtable(bytes, cmapAt, 0, subtableCount, None) {
                            case None => Err("cmap に format 4 も 12 も無い")
                            case Some((format, at)) =>
                                let read = if (format == 4) readFormat4(bytes, at) else readFormat12(bytes, at);
                                match read {
                                    case None => Err("cmap の format ${format} が壊れている")
                                    case Some((glyphs, supplementaryGlyphs)) =>
                                        let units = Vector.map(g -> if (g < 0) -1 else advanceOfGlyph(g), glyphs);
                                        let supplementary = Map.map(advanceOfGlyph, supplementaryGlyphs);
                                        let boxes = match outlinesOf(bytes, headAt, tableCount) {
                                            case None => noBoxes()
                                            case Some(outlines) => readBoxes(bytes, outlines, glyphs, supplementaryGlyphs)
                                        };
                                        Ok(makeValue(vertical, units, supplementary, boxes, false))
                                }
                        }
                    }
                case _ => Err("head・hhea・hmtx・cmap のどれかが無い")
            }
        }

    /// .fontmetrics の形へ書く。続いた符号位置で送りが同じ所を（前との空き・字の数・送り）の 1 組にまとめる。
    pub def encode(m: FontMetrics): Vector[Int8] =
        let table = tableOf(m);
        let bmp = bmpRuns(table#units, 0, Nil);
        let runs = List.foldLeft((acc, entry) -> { let (cp, advance) = entry; extendRuns(cp, advance, acc) },
                                 bmp, Map.toList(table#supplementary));
        let (body, _) = List.foldLeft((acc, group) -> {
            let (out, previousEnd) = acc;
            let (first, count, advance) = group;
            (pushVarint(advance, pushVarint(count, pushVarint(first - previousEnd, out))), first + count)
        }, (Nil, 0), List.reverse(runs));
        let header = Nil
            |> pushByte(0x46) |> pushByte(0x47) |> pushByte(0x45) |> pushByte(0x4d)
            |> pushByte(if (Vector.length(table#boxes) == 0) 1 else 2)
            |> pushByte(if (table#everyGlyph) 1 else 0)
            |> pushU16(table#unitsPerEm)
            |> pushU16(table#ascent)
            |> pushU16(table#descent)
            |> pushU16(table#lineGap)
            |> pushVarint(List.length(runs));
        let boxed = if (Vector.length(table#boxes) == 0) Nil else encodeBoxes(table);
        List.toVector(List.reverse(List.append(boxed, List.append(body, header))))

    /// encode の逆。
    pub def decode(bytes: Vector[Int8]): Result[String, FontMetrics] =
        let broken = Err(".fontmetrics が壊れている");
        if (Vector.length(bytes) < 15 or u32(bytes, 0) != 0x4647454d or (u8(bytes, 4) != 1 and u8(bytes, 4) != 2)) broken
        else {
            let vertical = { unitsPerEm = u16(bytes, 6), ascent = s16(bytes, 8), descent = s16(bytes, 10), lineGap = s16(bytes, 12) };
            match readVarint(bytes, 14, 0, 0) {
                case Some((runCount, at)) if vertical#unitsPerEm > 0 =>
                    match readRuns(bytes, at, runCount) {
                        case None => broken
                        case Some((units, supplementary, next)) =>
                            let boxes = if (u8(bytes, 4) == 1) Some((noBoxes(), next)) else readEncodedBoxes(bytes, next);
                            match boxes {
                                case Some((read, end)) if end == Vector.length(bytes) =>
                                    Ok(makeValue(vertical, units, supplementary, read, u8(bytes, 5) == 1))
                                case _ => broken
                            }
                    }
                case _ => broken
            }
        }

    /// TTF / OTF を読む（デスクトップと画面なし）。
    pub def load(path: String): Result[String, FontMetrics] \ Fs.FileRead =
        loadWith(parse, path)

    /// 書き出した .fontmetrics を読む（TTF を持たないブラウザ版）。
    // WhyNot: load に「.fontmetrics があればそれ」を入れない — フォントを差し替えた後も古い表が残る。
    pub def loadBaked(path: String): Result[String, FontMetrics] \ Fs.FileRead =
        loadWith(decode, path)

    /// text を size で 1 行に描く時の幅。字が無い所は 1 em。
    pub def widthOf(text: String, size: Float64, m: FontMetrics): Float64 =
        let table = tableOf(m);
        scaled(Int32.toFloat64(sumUnits(table, false, text, 0, String.length(text), 0)), size, table)

    /// text の start から end の手前までの幅（切り出さずに測る）。
    pub def widthOfRange(text: String, start: Int32, end: Int32, size: Float64, m: FontMetrics): Float64 =
        let table = tableOf(m);
        scaled(Int32.toFloat64(sumUnits(table, false, text, start, end, 0)), size, table)

    /// 数字（0〜9）を一番広い数字の幅で数える widthOf。
    pub def tabularWidthOf(text: String, size: Float64, m: FontMetrics): Float64 =
        let table = tableOf(m);
        scaled(Int32.toFloat64(sumUnits(table, true, text, 0, String.length(text), 0)), size, table)

    /// tabularWidthOf と同じ数え方の widthOfRange。
    pub def tabularWidthOfRange(text: String, start: Int32, end: Int32, size: Float64, m: FontMetrics): Float64 =
        let table = tableOf(m);
        scaled(Int32.toFloat64(sumUnits(table, true, text, start, end, 0)), size, table)

    /// tabularWidthOf と同じ数え方で、1 字ずつの置く位置を返す。x は行の左端から字を描き始める所
    /// （細い数字は幅の中央へ寄せた後）、advance はその字が使う幅。
    pub def tabularPlacementsOf(text: String, size: Float64, m: FontMetrics): List[{ text = String, x = Float64, advance = Float64 }] =
        placements(tableOf(m), size, text, 0, 0, Nil)

    /// その字の絵が在るか（無い字も幅は 1 em 取る）。
    pub def hasGlyph(codePoint: Int32, m: FontMetrics): Bool =
        let table = tableOf(m);
        table#everyGlyph or Option.nonEmpty(findUnits(codePoint, table))

    /// size の時の上下の高さ。descent は下向きが負（TTF の hhea のまま）で、行の高さは ascent - descent + lineGap。
    pub def verticalOf(size: Float64, m: FontMetrics): { ascent = Float64, descent = Float64, lineGap = Float64 } =
        let table = tableOf(m);
        { ascent = scaled(Int32.toFloat64(table#ascent), size, table),
          descent = scaled(Int32.toFloat64(table#descent), size, table),
          lineGap = scaled(Int32.toFloat64(table#lineGap), size, table) }

    /// 字ごとの四角を持っているか（持たないフォントは inkRectOf と spanOf が行の箱で答える）。
    pub def hasGlyphBoxes(m: FontMetrics): Bool = Vector.length(tableOf(m)#boxes) > 0

    /// fixedEm の仮の表か（上下の高さが実物の書体の物でない）。
    pub def isFixedEm(m: FontMetrics): Bool = tableOf(m)#everyGlyph

    /// text を size で 1 行に描いた時に絵がある四角。原点は行の左端と基準の線で、y は下向き（基準の線より上は負）。
    /// 絵が 1 つも無い（空・空白だけ）なら None。
    pub def inkRectOf(text: String, size: Float64, m: FontMetrics): Option[Rect2.Rect2] =
        let table = tableOf(m);
        if (Vector.length(table#boxes) == 0) {
            let width = widthOf(text, size, m);
            let top = scaled(Int32.toFloat64(table#ascent), size, table);
            let bottom = scaled(Int32.toFloat64(table#descent), size, table);
            if (width <= 0.0) None else Some({ position = { x = 0.0, y = -top }, size = { x = width, y = top - bottom } })
        } else
            inkFrom(table, false, text, 0, 0, 2147483647, 2147483647, -2147483648, -2147483648) |> Option.map(rectOfUnits(table, size))

    /// tabularPlacementsOf の置き方（数字は一番広い数字の幅の中央）で描いた時の inkRectOf。
    pub def tabularInkRectOf(text: String, size: Float64, m: FontMetrics): Option[Rect2.Rect2] =
        let table = tableOf(m);
        if (Vector.length(table#boxes) == 0) {
            let width = tabularWidthOf(text, size, m);
            let top = scaled(Int32.toFloat64(table#ascent), size, table);
            let bottom = scaled(Int32.toFloat64(table#descent), size, table);
            if (width <= 0.0) None else Some({ position = { x = 0.0, y = -top }, size = { x = width, y = top - bottom } })
        } else
            inkFrom(table, true, text, 0, 0, 2147483647, 2147483647, -2147483648, -2147483648) |> Option.map(rectOfUnits(table, size))

    /// 等幅の数字の枠で、どの数字でも絵が入らない左右の空き。数が変わっても動かない端を作るのに使う。
    pub def digitMarginsOf(size: Float64, m: FontMetrics): { left = Float64, right = Float64 } =
        let table = tableOf(m);
        let (left, right) = table#digitMargins;
        { left = scaled(Int32.toFloat64(left), size, table), right = scaled(Int32.toFloat64(right), size, table) }

    def rectOfUnits(table: Table, size: Float64, box: (Int32, Int32, Int32, Int32)): Rect2.Rect2 =
        let (left, low, right, high) = box;
        { position = { x = scaled(Int32.toFloat64(left), size, table), y = -scaled(Int32.toFloat64(high), size, table) },
          size = { x = scaled(Int32.toFloat64(right - left), size, table), y = scaled(Int32.toFloat64(high - low), size, table) } }

    def marginsOfDigits(table: Table): (Int32, Int32) =
        let (left, right) = List.foldLeft((acc, cp) -> {
            let (l, r) = acc;
            match inkFrom(table, true, Int32.toString(cp - 0x30), 0, 0, 2147483647, 2147483647, -2147483648, -2147483648) {
                case None => acc
                case Some((x0, _, x1, _)) => (Int32.min(l, x0), Int32.min(r, table#digitUnits - x1))
            }
        }, (2147483647, 2147483647), List.range(0x30, 0x3a));
        if (left == 2147483647) (0, 0) else (left, right)

    /// 種類ごとの見える上端と下端（基準の線からの px・下向きが正）。見本の字が無い漢字と数字は Cap で、
    /// Cap の字も四角も無いフォントは行の箱で答える。
    pub def spanOf(kind: SpanKind, size: Float64, m: FontMetrics): { top = Float64, bottom = Float64 } =
        let table = tableOf(m);
        let found = match kind {
            case SpanKind.Cap => table#capSpan
            case SpanKind.Digit => table#digitSpan
            case SpanKind.Cjk => table#cjkSpan
        };
        match found {
            case Some((low, high)) =>
                { top = -scaled(Int32.toFloat64(high), size, table), bottom = -scaled(Int32.toFloat64(low), size, table) }
            case None =>
                { top = -scaled(Int32.toFloat64(table#ascent), size, table),
                  bottom = -scaled(Int32.toFloat64(table#descent), size, table) }
        }

    /// 表の中身の指紋（フォントが替わったかを比べる）。
    pub def fingerprintOf(m: FontMetrics): Int64 = tableOf(m)#fingerprint

    def tableOf(m: FontMetrics): Table = match m {
        case FontMetricsValue.FontMetricsValue(table) => table
    }

    def scaled(units: Float64, size: Float64, table: Table): Float64 =
        units * size / Int32.toFloat64(table#unitsPerEm)

    def loadWith(read: Vector[Int8] -> Result[String, FontMetrics], path: String): Result[String, FontMetrics] \ Fs.FileRead =
        match Fs.FileRead.readBytes(path) {
            case Err(e) => Err("${path} を読めない: ${e}")
            case Ok(bytes) => Result.mapErr(reason -> "${path}: ${reason}", read(bytes))
        }

    def makeValue(vertical: { unitsPerEm = Int32, ascent = Int32, descent = Int32, lineGap = Int32 },
                  units: Vector[Int32], supplementary: Map[Int32, Int32], glyphBoxes: Boxes,
                  everyGlyph: Bool): FontMetrics =
        let widest = List.foldLeft((acc, cp) -> {
            let advance = if (cp < Vector.length(units)) Vector.get(cp, units) else -1;
            Int32.max(acc, advance)
        }, -1, List.range(0x30, 0x3a));
        let header = Vector#{vertical#unitsPerEm, vertical#ascent, vertical#descent, vertical#lineGap, if (everyGlyph) 1 else 0};
        let hashed = ContentHash.start()
            |> ContentHash.combineInt32s(header)
            |> ContentHash.combineInt32s(units);
        let advanced = Map.foldLeftWithKey((h, cp, advance) -> ContentHash.combineInt32s(Vector#{cp, advance}, h), hashed, supplementary);
        let paged = Vector.foldLeft((h, page) -> ContentHash.combineInt32s(page, ContentHash.combineInt32s(Vector#{Vector.length(page)}, h)),
                                    advanced, glyphBoxes#boxes);
        let fingerprint = Map.foldLeftWithKey((h, cp, box) -> ContentHash.combineInt32s(Vector#{cp, fst(box), snd(box)}, h),
                                              paged, glyphBoxes#supplementaryBoxes)
            |> ContentHash.finalize;
        let table = {
            unitsPerEm = vertical#unitsPerEm, ascent = vertical#ascent, descent = vertical#descent, lineGap = vertical#lineGap,
            units = units, supplementary = supplementary,
            digitUnits = if (widest < 0) vertical#unitsPerEm else widest,
            boxes = glyphBoxes#boxes, supplementaryBoxes = glyphBoxes#supplementaryBoxes,
            capSpan = None, digitSpan = None, cjkSpan = None, digitMargins = (0, 0),
            everyGlyph = everyGlyph, fingerprint = fingerprint
        };
        // WhyNot: spanOf のたびに見本を測らない — 字の列を置くたびに呼ぶと、毎コマの並べの時間が倍になる。
        let capitals = verticalUnitsOf(table, "HIEFT");
        let digits = verticalUnitsOf(table, "0123456789");
        let cap = spanOr(digits, capitals);
        let digit = spanOr(cap, digits);
        let cjk = spanOr(cap, verticalUnitsOf(table, "国永亜書"));
        let margins = if (Vector.length(table#boxes) == 0) (0, 0) else marginsOfDigits(table);
        FontMetricsValue.FontMetricsValue({capSpan = cap, digitSpan = digit, cjkSpan = cjk,
                                            digitMargins = margins | table})

    def spanOr(other: Option[(Int32, Int32)], found: Option[(Int32, Int32)]): Option[(Int32, Int32)] =
        match found {
            case Some(span) => Some(span)
            case None => other
        }

    /// sample の字の四角の上下（字の単位・上が正）。四角が 1 つも無ければ None。
    def verticalUnitsOf(table: Table, sample: String): Option[(Int32, Int32)] =
        if (Vector.length(table#boxes) == 0) None
        else inkFrom(table, false, sample, 0, 0, 2147483647, 2147483647, -2147483648, -2147483648) |> Option.map(box -> {
            let (_, low, _, high) = box;
            (low, high)
        })

    def findUnits(cp: Int32, table: Table): Option[Int32] =
        if (cp >= 0 and cp < Vector.length(table#units)) {
            let units = Vector.get(cp, table#units);
            if (units < 0) None else Some(units)
        } else Map.get(cp, table#supplementary)

    // WhyNot: findUnits を通さない — 1 字ごとに Option の割り当てが出て、字の幅を測る所の大半を占める。
    def advanceUnits(cp: Int32, tabular: Bool, table: Table): Int32 =
        if (tabular and isDigit(cp)) table#digitUnits
        else if (cp >= 0 and cp < Vector.length(table#units)) {
            let units = Vector.get(cp, table#units);
            if (units < 0) table#unitsPerEm else units
        } else Map.getWithDefault(cp, table#unitsPerEm, table#supplementary)

    def isDigit(cp: Int32): Bool = cp >= 0x30 and cp <= 0x39

    /// text の i 番目から始まる 1 字の符号位置。サロゲートの 2 つ組は 1 字（0x10000 以上で、char 2 つ）。
    def codePointAt(text: String, i: Int32): Int32 =
        let high = Char.toBmpCodePoint(String.charAt(i, text));
        if (high < 0xd800 or high > 0xdbff or i + 1 >= String.length(text)) high
        else {
            let low = Char.toBmpCodePoint(String.charAt(i + 1, text));
            if (low < 0xdc00 or low > 0xdfff) high
            else 0x10000 + (high - 0xd800) * 0x400 + (low - 0xdc00)
        }

    def charsOf(cp: Int32): Int32 = if (cp >= 0x10000) 2 else 1

    def sumUnits(table: Table, tabular: Bool, text: String, i: Int32, end: Int32, acc: Int32): Int32 =
        if (i >= end) acc
        else {
            let cp = codePointAt(text, i);
            sumUnits(table, tabular, text, i + charsOf(cp), end, acc + advanceUnits(cp, tabular, table))
        }

    // WhyNot: 四角を record や Option で持ち回らない — 1 字ごとの割り当てが、毎コマ字が変わる画面に積もる。
    def inkFrom(table: Table, tabular: Bool, text: String, i: Int32, pen: Int32,
                left: Int32, low: Int32, right: Int32, high: Int32): Option[(Int32, Int32, Int32, Int32)] =
        if (i >= String.length(text))
            if (right < left) None else Some((left, low, right, high))
        else {
            let cp = codePointAt(text, i);
            let next = i + charsOf(cp);
            let cell = advanceUnits(cp, tabular, table);
            let advanced = pen + cell;
            let at = if (tabular) pen + (cell - advanceUnits(cp, false, table)) / 2 else pen;
            let lows = boxWord(table, cp, 0);
            let highs = boxWord(table, cp, 1);
            if (lows == 0 and highs == 0) inkFrom(table, tabular, text, next, advanced, left, low, right, high)
            else inkFrom(table, tabular, text, next, advanced,
                         Int32.min(left, at + upperHalf(lows)), Int32.min(low, lowerHalf(lows)),
                         Int32.max(right, at + upperHalf(highs)), Int32.max(high, lowerHalf(highs)))
        }

    /// その字の四角の half 番目の語（0 = xMin と yMin・1 = xMax と yMax）。四角の無い字は 0。
    def boxWord(table: Table, cp: Int32, half: Int32): Int32 =
        if (cp < 0x10000) {
            let page = Vector.get(cp / 256, table#boxes);
            if (Vector.length(page) == 0) 0 else Vector.get(2 * Int32.modulo(cp, 256) + half, page)
        } else match Map.get(cp, table#supplementaryBoxes) {
            case None => 0
            case Some((lows, highs)) => if (half == 0) lows else highs
        }

    def packHalves(upper: Int32, lower: Int32): Int32 =
        Int32.bitwiseOr(Int32.leftShift(upper, 16), Int32.bitwiseAnd(lower, 0xffff))

    def upperHalf(word: Int32): Int32 = Int32.rightShift(word, 16)

    def lowerHalf(word: Int32): Int32 =
        let v = Int32.bitwiseAnd(word, 0xffff);
        if (v >= 32768) v - 65536 else v

    def placements(table: Table, size: Float64, text: String, i: Int32, acc: Int32,
                   out: List[{ text = String, x = Float64, advance = Float64 }]): List[{ text = String, x = Float64, advance = Float64 }] =
        if (i >= String.length(text)) List.reverse(out)
        else {
            let cp = codePointAt(text, i);
            let chars = charsOf(cp);
            let cell = advanceUnits(cp, true, table);
            let own = advanceUnits(cp, false, table);
            let placed = {
                text = String.slice(start = i, end = i + chars, text),
                x = scaled(Int32.toFloat64(acc) + Int32.toFloat64(cell - own) / 2.0, size, table),
                advance = scaled(Int32.toFloat64(cell), size, table)
            };
            placements(table, size, text, i + chars, acc + cell, placed :: out)
        }

    // ── 読み取り ──

    def u8(b: Vector[Int8], i: Int32): Int32 =
        let v = Int8.toInt32(Vector.get(i, b));
        if (v < 0) v + 256 else v

    def u16(b: Vector[Int8], i: Int32): Int32 = u8(b, i) * 256 + u8(b, i + 1)

    def s16(b: Vector[Int8], i: Int32): Int32 =
        let v = u16(b, i);
        if (v >= 32768) v - 65536 else v

    def u32(b: Vector[Int8], i: Int32): Int32 = u16(b, i) * 65536 + u16(b, i + 2)

    /// 名前が name の表の始まり。need バイトがファイルに収まらない表は無いものとする。
    def findTable(b: Vector[Int8], name: Int32, need: Int32, i: Int32, count: Int32): Option[Int32] =
        if (i >= count) None
        else {
            let entry = 12 + 16 * i;
            if (u32(b, entry) != name) findTable(b, name, need, i + 1, count)
            else {
                let at = u32(b, entry + 8);
                if (at < 0 or at > Vector.length(b) - need) None else Some(at)
            }
        }

    def noBoxes(): Boxes = { boxes = Vector.empty(), supplementaryBoxes = Map.empty() }

    def outlinesOf(b: Vector[Int8], headAt: Int32, tableCount: Int32): Option[Outlines] =
        match (findTable(b, 0x6c6f6361, 4, 0, tableCount), findTable(b, 0x676c7966, 10, 0, tableCount)) {
            case (Some(loca), Some(glyf)) => Some({ loca = loca, glyf = glyf, isLong = u16(b, headAt + 50) == 1 })
            case _ => None
        }

    /// 字の番号の四角を 2 語にした物。絵の無い字と、表からはみ出す字は (0, 0)。
    def boxOfGlyph(b: Vector[Int8], outlines: Outlines, glyph: Int32): (Int32, Int32) =
        let length = Vector.length(b);
        let width = if (outlines#isLong) 4 else 2;
        if (glyph < 0 or outlines#loca + width * (glyph + 2) > length) (0, 0)
        else {
            let offsetAt = g -> if (outlines#isLong) u32(b, outlines#loca + 4 * g) else 2 * u16(b, outlines#loca + 2 * g);
            let start = offsetAt(glyph);
            let at = outlines#glyf + start;
            if (offsetAt(glyph + 1) <= start or start < 0 or at < 0 or at > length - 10) (0, 0)
            else (packHalves(s16(b, at + 2), s16(b, at + 4)), packHalves(s16(b, at + 6), s16(b, at + 8)))
        }

    def readBoxes(b: Vector[Int8], outlines: Outlines, glyphs: Vector[Int32], supplementaryGlyphs: Map[Int32, Int32]): Boxes =
        let pages = Vector.range(0, 256) |> Vector.map(page -> {
            let base = page * 256;
            if (base >= Vector.length(glyphs)) Vector.empty()
            else {
                let found = Vector.range(0, 256) |> Vector.map(i -> boxOfGlyph(b, outlines, Vector.get(base + i, glyphs)));
                if (Vector.forAll(box -> fst(box) == 0 and snd(box) == 0, found)) Vector.empty()
                else found |> Vector.flatMap(box -> Vector#{fst(box), snd(box)})
            }
        });
        { boxes = pages, supplementaryBoxes = Map.map(g -> boxOfGlyph(b, outlines, g), supplementaryGlyphs) }

    /// Unicode の部分表のうち format 12 を 4 より先に取る。
    def pickSubtable(b: Vector[Int8], cmapAt: Int32, i: Int32, count: Int32, best: Option[(Int32, Int32)]): Option[(Int32, Int32)] =
        if (i >= count) best
        else {
            let entry = cmapAt + 4 + 8 * i;
            let platform = u16(b, entry);
            let encoding = u16(b, entry + 2);
            let offset = u32(b, entry + 4);
            if (offset < 0 or offset > Vector.length(b) - cmapAt - 2) pickSubtable(b, cmapAt, i + 1, count, best)
            else {
                let at = cmapAt + offset;
                let format = u16(b, at);
                let isUnicode = platform == 0 or (platform == 3 and (encoding == 1 or encoding == 10));
                let isBetter = match best { case None => true case Some((f, _)) => format >= f };
                let next = if (isUnicode and (format == 4 or format == 12) and isBetter) Some((format, at)) else best;
                pickSubtable(b, cmapAt, i + 1, count, next)
            }
        }

    /// 返り値は符号位置ごとの字の番号（字が無い所は -1）。
    def readFormat4(b: Vector[Int8], at: Int32): Option[(Vector[Int32], Map[Int32, Int32])] = region rc {
        let length = Vector.length(b);
        if (at + 14 > length) None
        else {
            let segX2 = u16(b, at + 6);
            let ends = at + 14;
            let starts = ends + segX2 + 2;
            let deltas = starts + segX2;
            let ranges = deltas + segX2;
            if (ranges + segX2 > length) None
            else {
                let out = Array.repeat(rc, 65536, -1);
                def fill(s, cp, end, start) = {
                    if (cp >= end) true
                    else {
                        let delta = u16(b, deltas + 2 * s);
                        let rangeAt = ranges + 2 * s;
                        let rangeOffset = u16(b, rangeAt);
                        let glyphAt = rangeAt + rangeOffset + 2 * (cp - start);
                        if (rangeOffset != 0 and glyphAt + 2 > length) false
                        else {
                            let glyph =
                                if (rangeOffset == 0) Int32.modulo(cp + delta, 65536)
                                else {
                                    let g = u16(b, glyphAt);
                                    if (g == 0) 0 else Int32.modulo(g + delta, 65536)
                                };
                            if (glyph != 0) Array.put(glyph, cp, out) else ();
                            fill(s, cp + 1, end, start)
                        }
                    }
                };
                // WhyNot: 前の区間より手前から始まる区間を読まない — 壊れた表で 6 万字の区間が何千回も回る。
                def segments(s, previousEnd) = {
                    if (s >= segX2 / 2) true
                    else {
                        let start = u16(b, starts + 2 * s);
                        let end = Int32.min(u16(b, ends + 2 * s) + 1, 65535);
                        if (start < previousEnd and start < end) false
                        else if (fill(s, start, end, start)) segments(s + 1, Int32.max(previousEnd, end))
                        else false
                    }
                };
                if (segments(0, 0)) Some((Array.toVector(out), Map.empty())) else None
            }
        }
    }

    def readFormat12(b: Vector[Int8], at: Int32): Option[(Vector[Int32], Map[Int32, Int32])] = region rc {
        let length = Vector.length(b);
        if (at + 16 > length) None
        else {
            let groupCount = u32(b, at + 12);
            if (groupCount < 0 or groupCount > (length - at - 16) / 12) None
            else {
                let out = Array.repeat(rc, 65536, -1);
                let extra = Ref.fresh(rc, Map.empty());
                def fill(cp, end, first, start) = {
                    if (cp > end) ()
                    else {
                        let glyph = first + (cp - start);
                        if (glyph == 0) ()
                        else if (cp < 65536) Array.put(Int32.max(glyph, 0), cp, out)
                        else Ref.put(Map.insert(cp, Int32.max(glyph, 0), Ref.get(extra)), extra);
                        fill(cp + 1, end, first, start)
                    }
                };
                // WhyNot: 重なる・戻る区間を読まない — 壊れた表で回る数が字の数の上限を超える。
                def groups(g, previousEnd) = {
                    if (g >= groupCount) true
                    else {
                        let group = at + 16 + 12 * g;
                        let start = u32(b, group);
                        let end = u32(b, group + 4);
                        if (start <= previousEnd or end < start or end > 0x10ffff) false
                        else {
                            fill(start, end, u32(b, group + 8), start);
                            groups(g + 1, end)
                        }
                    }
                };
                if (groups(0, -1)) Some((Array.toVector(out), Ref.get(extra))) else None
            }
        }
    }

    // ── .fontmetrics ──

    /// runs は新しい順の（先頭の符号位置, 字の数, 送り）。
    def extendRuns(cp: Int32, advance: Int32, runs: List[(Int32, Int32, Int32)]): List[(Int32, Int32, Int32)] =
        match runs {
            case (first, count, previous) :: rest if first + count == cp and previous == advance =>
                (first, count + 1, previous) :: rest
            case _ => (cp, 1, advance) :: runs
        }

    def bmpRuns(units: Vector[Int32], cp: Int32, runs: List[(Int32, Int32, Int32)]): List[(Int32, Int32, Int32)] =
        if (cp >= Vector.length(units)) runs
        else {
            let advance = Vector.get(cp, units);
            bmpRuns(units, cp + 1, if (advance < 0) runs else extendRuns(cp, advance, runs))
        }

    /// out は逆順（先頭が最後のバイト）。
    def pushByte(value: Int32, out: List[Int8]): List[Int8] =
        let byte = Int32.modulo(value, 256);
        Option.getWithDefault(0i8, Int32.tryToInt8(if (byte > 127) byte - 256 else byte)) :: out

    def pushU16(value: Int32, out: List[Int8]): List[Int8] =
        let word = Int32.modulo(value, 65536);
        out |> pushByte(word / 256) |> pushByte(word)

    def pushVarint(value: Int32, out: List[Int8]): List[Int8] =
        if (value < 128) pushByte(value, out)
        else pushVarint(value / 128, pushByte(128 + Int32.modulo(value, 128), out))

    /// 7 bit ずつ下から並べた数の（値, 次の位置）。
    def readVarint(b: Vector[Int8], i: Int32, shift: Int32, acc: Int32): Option[(Int32, Int32)] =
        if (i >= Vector.length(b) or shift > 21) None
        else {
            let byte = u8(b, i);
            let value = acc + Int32.leftShift(Int32.modulo(byte, 128), shift);
            if (byte < 128) Some((value, i + 1)) else readVarint(b, i + 1, shift + 7, value)
        }

    /// 返り値は（BMP の送り, 0xFFFF を超える字の送り, 次の位置）。
    def readRuns(b: Vector[Int8], at: Int32, runCount: Int32): Option[(Vector[Int32], Map[Int32, Int32], Int32)] = region rc {
        let out = Array.repeat(rc, 65536, -1);
        let extra = Ref.fresh(rc, Map.empty());
        def fill(cp, end, advance) = {
            if (cp >= end) ()
            else {
                if (cp < 65536) Array.put(advance, cp, out)
                else Ref.put(Map.insert(cp, advance, Ref.get(extra)), extra);
                fill(cp + 1, end, advance)
            }
        };
        def runs(r, i, previousEnd, highest) = {
            if (r >= runCount) Some((highest, i))
            else
                match readVarint(b, i, 0, 0) {
                    case None => None
                    case Some((gap, countAt)) => match readVarint(b, countAt, 0, 0) {
                        case None => None
                        case Some((count, advanceAt)) => match readVarint(b, advanceAt, 0, 0) {
                            case None => None
                            case Some((advance, next)) =>
                                let first = previousEnd + gap;
                                if (first + count > 0x110000) None
                                else {
                                    fill(first, first + count, advance);
                                    runs(r + 1, next, first + count, Int32.max(highest, Int32.min(first + count, 65536)))
                                }
                        }
                    }
                }
        };
        match runs(0, at, 0, 0) {
            case None => None
            // fixedEm の表（字が 1 つも無い）は空のまま戻す。
            case Some((0, next)) => Some((Vector.empty(), Ref.get(extra), next))
            case Some((_, next)) => Some((Array.toVector(out), Ref.get(extra), next))
        }
    }

    // ── .fontmetrics の字の四角（前の字との空き・xMin・yMin・幅・高さを 1 字ずつ） ──

    /// out と同じく逆順で返す。
    def encodeBoxes(table: Table): List[Int8] =
        let inPages = Vector.foldLeft((acc, page) -> {
            let (found, base) = acc;
            let next = Vector.range(0, Vector.length(page) / 2) |> Vector.foldLeft((list, i) -> {
                let lows = Vector.get(2 * i, page);
                let highs = Vector.get(2 * i + 1, page);
                if (lows == 0 and highs == 0) list else (base + i, lows, highs) :: list
            }, found);
            (next, base + 256)
        }, (Nil, 0), table#boxes) |> fst;
        let all = Map.foldLeftWithKey((list, cp, box) ->
            if (fst(box) == 0 and snd(box) == 0) list else (cp, fst(box), snd(box)) :: list,
            inPages, table#supplementaryBoxes);
        let (body, _) = List.foldLeft((acc, entry) -> {
            let (out, previousEnd) = acc;
            let (cp, lows, highs) = entry;
            let xMin = upperHalf(lows);
            let yMin = lowerHalf(lows);
            let next = out
                |> pushVarint(cp - previousEnd)
                |> pushVarint(zigzag(xMin))
                |> pushVarint(zigzag(yMin))
                |> pushVarint(zigzag(upperHalf(highs) - xMin))
                |> pushVarint(zigzag(lowerHalf(highs) - yMin));
            (next, cp + 1)
        }, (Nil, 0), List.reverse(all));
        let count = pushVarint(List.length(all), Nil);
        List.append(body, count)

    def zigzag(value: Int32): Int32 = if (value >= 0) 2 * value else -2 * value - 1

    def unzigzag(value: Int32): Int32 =
        if (Int32.modulo(value, 2) == 0) value / 2 else -((value + 1) / 2)

    def readEncodedBoxes(b: Vector[Int8], at: Int32): Option[(Boxes, Int32)] = region rc {
        let pages = Array.repeat(rc, 256, None);
        let extra = Ref.fresh(rc, Map.empty());
        def put(cp, lows, highs) = {
            if (cp >= 0x10000) Ref.put(Map.insert(cp, (lows, highs), Ref.get(extra)), extra)
            else {
                let page = match Array.get(cp / 256, pages) {
                    case Some(p) => p
                    case None =>
                        let p = Array.repeat(rc, 512, 0);
                        Array.put(Some(p), cp / 256, pages);
                        p
                };
                Array.put(lows, 2 * Int32.modulo(cp, 256), page);
                Array.put(highs, 2 * Int32.modulo(cp, 256) + 1, page)
            }
        };
        def fields(i, left, acc) = {
            if (left == 0) Some((List.reverse(acc), i))
            else match readVarint(b, i, 0, 0) {
                case None => None
                case Some((value, next)) => fields(next, left - 1, value :: acc)
            }
        };
        def entries(remaining, i, previousEnd) = {
            if (remaining <= 0) Some(i)
            else match fields(i, 5, Nil) {
                case Some((gap :: x :: y :: w :: h :: Nil, next)) =>
                    let cp = previousEnd + gap;
                    if (cp < 0 or cp > 0x10ffff) None
                    else {
                        let xMin = unzigzag(x);
                        let yMin = unzigzag(y);
                        put(cp, packHalves(xMin, yMin), packHalves(xMin + unzigzag(w), yMin + unzigzag(h)));
                        entries(remaining - 1, next, cp + 1)
                    }
                case _ => None
            }
        };
        match readVarint(b, at, 0, 0) {
            case None => None
            case Some((count, start)) =>
                entries(count, start, 0) |> Option.map(end -> {
                    let boxes = Array.toVector(pages) |> Vector.map(p -> match p {
                        case Some(page) => Array.toVector(page)
                        case None => Vector.empty()
                    });
                    ({ boxes = boxes, supplementaryBoxes = Ref.get(extra) }, end)
                })
        }
    }
}
