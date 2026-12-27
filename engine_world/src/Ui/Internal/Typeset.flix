// 字の組版。Ui の部品の字と Label の手で置く字は、どちらもここで大きさ・行・置き場所を決めて描く。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Typeset {

    use Ui.{Overflow, Role, Surface, TextAlign, TextBox, Variant}
    use Label.Rich
    use Ui.Internal.Look
    use Ui.Internal.TextWrap
    use UiCheck.UiIssue

    /// 字の指定。None の欄は置いた部品から受け継ぐ。opts は字の他を何も指定していなければ None。
    // WhyNot: 全部の欄を Spec に平らに並べない — 字の部品は毎コマ作り直すので、record の欄の数だけ割り当てと引く時間が増える。
    pub type alias Spec = { role = Role, text = String, opts = Option[Opts] }

    pub type alias Opts = {
        spans = List[RichText.Span],
        rich = Option[Rich],
        variant = Option[Variant],
        align = Option[TextAlign],
        enabled = Option[Bool],
        selected = Option[Bool],
        overflow = Overflow,
        maxLines = Option[Int32],
        minScale = Option[Float64],
        motion = Float64,
        rubies = List[RichText.Ruby],
        reserve = Option[{ text = String, scale = Float64 }],
        visible = Option[Int32]
    }

    pub def spansOf(s: Spec): List[RichText.Span] = match s#opts { case Some(o) => o#spans case None => Nil }
    pub def richOf(s: Spec): Option[Rich] = match s#opts { case Some(o) => o#rich case None => None }
    pub def variantOf(s: Spec): Option[Variant] = match s#opts { case Some(o) => o#variant case None => None }
    pub def textAlignOf(s: Spec): Option[TextAlign] = match s#opts { case Some(o) => o#align case None => None }
    pub def enabledOf(s: Spec): Option[Bool] = match s#opts { case Some(o) => o#enabled case None => None }
    pub def selectedOf(s: Spec): Option[Bool] = match s#opts { case Some(o) => o#selected case None => None }
    pub def overflowOf(s: Spec): Overflow = match s#opts { case Some(o) => o#overflow case None => Overflow.Contained }
    pub def maxLinesOf(s: Spec): Option[Int32] = match s#opts { case Some(o) => o#maxLines case None => None }
    pub def minScaleOf(s: Spec): Option[Float64] = match s#opts { case Some(o) => o#minScale case None => None }
    pub def motionOf(s: Spec): Float64 = match s#opts { case Some(o) => o#motion case None => 1.0 }
    pub def rubiesOf(s: Spec): List[RichText.Ruby] = match s#opts { case Some(o) => o#rubies case None => Nil }
    pub def reserveOf(s: Spec): Option[{ text = String, scale = Float64 }] = match s#opts { case Some(o) => o#reserve case None => None }
    pub def visibleOf(s: Spec): Option[Int32] = match s#opts { case Some(o) => o#visible case None => None }

    pub def withOpts(f: Opts -> Opts, spec: Spec): Spec =
        { opts = Some(f(Option.getWithDefault(defaultOpts(), spec#opts))) | spec }

    def defaultOpts(): Opts =
        { spans = Nil, rich = None, variant = None, align = None, enabled = None, selected = None, overflow = Overflow.Contained, maxLines = None, minScale = None, motion = 1.0, rubies = Nil, reserve = None, visible = None }

    pub enum LabelValue { case LabelValue(Spec) }

    /// 字の下が面か、そうでないか（背景・絵）。
    pub enum Ground with Eq {
        case Bare
        case Panel(Surface)
    }

    pub type alias Sides = { left = Float64, top = Float64, right = Float64, bottom = Float64 }

    /// 組版に効くテーマの値の全部。これが同じなら同じ字は同じ所に出る。
    pub type alias Measures = {
        metrics = UiTheme.Metrics, frames = Map[Surface, Ui.Insets], outsets = Map[Role, Sides], shadow = Sides, listSpread = Float64, panelBoxes = Map[String, (Ui.Gap, Ui.Gap)],
        boxes = Map[Role, TextBox], nativeSize = Option[Float64], baseHeight = Float64, fits = Map[Role, UiTheme.Fit]
    }

    type alias Span = { top = Float64, bottom = Float64 }

    /// 1 行の測り。left・width はそろえる端（行の左端の原点から）、top・bottom は絵の上下（基準の線から）。
    pub type alias Line = { text = String, left = Float64, width = Float64, top = Float64, bottom = Float64 }

    /// 大きさを決めた後の字の塊。span は種類の高さ・step は行の送り。
    pub type alias Block = {
        lines = List[Line], size = Float64, spanTop = Float64, spanBottom = Float64, step = Float64,
        width = Float64, over = Float64
    }

    /// pieces は置いた後の大きさでの、行の字の切れ端（描くたびに幅を測らないために持つ）。
    pub type alias Put = { line = Line, x = Float64, baseline = Float64, pieces = List[{ text = String, x = Float64 }] }

    /// contained = 枠の内側・limit = はみ出しの指定を足した、絵が越えてはいけない所。
    pub type alias Room = { inner = Sides, contained = Sides, limit = Sides }

    /// 枠の中の縦の寄せ方。Top は、部品が字より高い時も 1 行目の基準の線を動かさない（row の基準の線そろえに使う）。
    pub enum Anchor with Eq {
        case Center
        case Top(Float64)
    }

    /// 置き先。InRoom は枠の中・AtPoint は点のまわり（seen は画面の見えている範囲）。
    pub enum Place {
        case InRoom(Room, Anchor)
        case AtPoint(Vec2.Vec2, Sides)
    }

    /// 置き終えた字。out は影と縁が字の形の外へ出る幅。
    /// measureRole は字の幅を測った役割（中身が数なら Numeric）。
    pub type alias Layout = { puts = List[Put], size = Float64, out = Sides, issues = List[UiIssue], measureRole = Role }

    /// 部品が欲しがる大きさ。floor は 1 行だけ残す時の高さ・baseline は上端から 1 行目の基準の線まで。
    pub type alias Extent = { height = Float64, floor = Float64, baseline = Float64, lines = List[String] }

    /// 数を縮める下限。これより小さくしても枠には収めるが、知らせる。
    pub def numberFloor(): Float64 = 0.7

    /// 高さに限りが無い時の値。
    def unbounded(): Float64 = 1000000.0

    pub def evenSides(v: Float64): Sides = { left = v, top = v, right = v, bottom = v }

    pub def sidesOf(r: Rect2.Rect2): Sides =
        { left = r#position#x, top = r#position#y, right = r#position#x + r#size#x, bottom = r#position#y + r#size#y }

    pub def measuresOf(p: Look.ThemeParts): Measures =
        { metrics = p#metrics, frames = p#frames, outsets = p#textOutsets,
          shadow = LayerStyle.outsetsOf(LayerStyle.shadowed()),
          listSpread = listSpreadOf(p#textLayers), panelBoxes = p#panelBoxes, boxes = p#textBoxes, nativeSize = p#nativeSize,
          baseHeight = p#baseHeight, fits = p#fits }

    /// list の切り抜きを行の外へ広げる幅。どの行にどの役割が来るか分からないので、既定の影と一番広い層の、ぼかしの裾まで。
    def listSpreadOf(layered: Map[Role, LayerStyle.LayerStyle]): Float64 =
        List.foldLeft((widest, v) -> Float64.max(widest, LayerStyle.outsetOf(v)),
                      LayerStyle.outsetOf(LayerStyle.shadowed()), Map.valuesOf(layered))

    /// 字と面の線の間に空ける幅。
    pub def clearanceOf(baseHeight: Float64): Float64 = 2.0 * baseHeight / 720.0

    // ── 飾り ──

    /// 何も書かない時は、層を持つ役割と Display と背景にじかの字を飾る。ほかの面の上の字は飾り無し。
    def usesRoleStyle(spec: Spec, ground: Ground, layered: Map[Role, a]): Bool =
        match richOf(spec) {
            case Some(Rich.On) => true
            case Some(Rich.Off) => false
            case None => spec#role == Role.Display or ground == Ground.Bare or Map.memberOf(spec#role, layered)
        }

    pub def outsOf(m: Measures, spec: Spec, ground: Ground): Sides =
        if (usesRoleStyle(spec, ground, m#outsets)) Map.getWithDefault(spec#role, m#shadow, m#outsets)
        else evenSides(0.0)

    /// 枠の線のある面が、字と線の間に余分に空ける幅。はみ出しを指定した字は空けない。
    pub def reachOfText(m: Measures, spec: Spec, ground: Ground): Sides =
        match overflowOf(spec) {
            case Overflow.Visible(_) => evenSides(0.0)
            case _ => outsOf(m, spec, ground)
        }

    pub def decorOf(p: Look.ThemeParts, spec: Spec, ground: Ground): Option[LayerStyle.LayerStyle] =
        if (not usesRoleStyle(spec, ground, p#textLayers)) None
        else match Map.get(spec#role, p#textLayers) {
            case Some(style) => Some(style)
            case None => Some(LayerStyle.shadowed())
        }

    // ── 指定をそろえる ──

    pub def isSameSides(a: Sides, b: Sides): Bool =
        a#left == b#left and a#top == b#top and a#right == b#right and a#bottom == b#bottom

    def isSameOverflow(a: Overflow, b: Overflow): Bool =
        match (a, b) {
            case (Overflow.Contained, Overflow.Contained) => true
            case (Overflow.WhileMoving, Overflow.WhileMoving) => true
            case (Overflow.Visible(x), Overflow.Visible(y)) => isSameSides(x, y)
            case _ => false
        }

    def isSameReserve(a: Option[{ text = String, scale = Float64 }], b: Option[{ text = String, scale = Float64 }]): Bool =
        match (a, b) {
            case (Some(x), Some(y)) => x#text == y#text and x#scale == y#scale
            case (None, None) => true
            case _ => false
        }

    /// 置き場所に効く欄が同じか。色だけの欄は、描く時に今の指定を読むので比べない。
    pub def isSameLayout(a: Spec, b: Spec): Bool =
        a#role == b#role and a#text == b#text and isSameShaping(a, b)

    def isSameShaping(a: Spec, b: Spec): Bool = match a#opts {
        case None if Option.isEmpty(b#opts) => true
        case _ =>
            maxLinesOf(a) == maxLinesOf(b) and textAlignOf(a) == textAlignOf(b) and
            motionOf(a) == motionOf(b) and visibleOf(a) == visibleOf(b) and minScaleOf(a) == minScaleOf(b) and richOf(a) == richOf(b) and
            isSameOverflow(overflowOf(a), overflowOf(b)) and isSameReserve(reserveOf(a), reserveOf(b)) and
            List.length(rubiesOf(a)) == List.length(rubiesOf(b)) and List.length(spansOf(a)) == List.length(spansOf(b)) and
            List.zip(spansOf(a), spansOf(b)) |> List.forAll(p -> {
                let (x, y) = p;
                x#text == y#text and x#bold == y#bold
            })
    }

    /// そろえを書いていない字へ、外の部品のそろえを当てた指定。
    pub def alignedBy(align: Option[TextAlign], spec: Spec): Spec =
        match align {
            case Some(v) if Option.isEmpty(textAlignOf(spec)) => withOpts(o -> {align = Some(v) | o}, spec)
            case _ => spec
        }

    /// 役割の縮め方を、字に書いていない欄へ足した指定。
    def withRoleFit(m: Measures, spec: Spec): Spec =
        let filled = (floor, lines) -> withOpts(o -> {
            minScale = Some(Option.getWithDefault(floor, o#minScale)),
            maxLines = Some(Option.getWithDefault(lines, o#maxLines)) | o }, spec);
        match Map.get(spec#role, m#fits) {
            case Some(UiTheme.Fit.Cut(floor)) => filled(floor, 1)
            case Some(UiTheme.Fit.Wrap(floor, lines)) => filled(floor, Int32.max(1, lines))
            case _ => spec
        }

    /// 大文字の役割・役割の縮め方・minScale の範囲を当てた指定。
    pub def prepared(m: Measures, given: Spec): Spec =
        let spec = withRoleFit(m, given);
        let style = Look.textStyleOf(spec#role, m#metrics);
        let cased = s -> Look.casedOf(style, s);
        { text = cased(spec#text),
          opts = Option.map(o -> {
              spans = List.map(span -> {text = cased(span#text) | span}, o#spans),
              reserve = Option.map(r -> {text = cased(r#text) | r}, o#reserve),
              minScale = Option.map(v -> Float64.min(1.0, Float64.max(0.1, v)), o#minScale) | o }, spec#opts) | spec }

    /// テーマに無い役割。
    pub def roleIssues(m: Measures, spec: Spec): List[UiIssue] =
        match spec#role {
            case Role.Custom(name) =>
                if (Map.memberOf(name, m#metrics#custom)) Nil else UiIssue.UnknownRole(name) :: Nil
            case _ => Nil
        }

    pub def isNumber(spec: Spec): Bool = spec#role == Role.Numeric

    /// 中身が数の字。役割を問わず、桁をそろえ、切らない・折らない。
    def isNumberText(spec: Spec): Bool = isNumber(spec) or TextWrap.isNumberOnly(spec#text)

    /// 幅を測る時と字を置く時の役割。中身が数なら、数の役割と同じ等幅の数字。
    def digitRoleOf(spec: Spec): Role = if (isNumberText(spec)) Role.Numeric else spec#role

    def isWhole(m: Measures, spec: Spec): Bool =
        Option.isEmpty(minScaleOf(spec)) and (match Map.get(spec#role, m#fits) {
            case Some(UiTheme.Fit.Whole) => true
            case _ => false
        })

    /// 「…」の字が無い書体は、点 3 つ。
    pub def ellipsisOf(face: FontMetrics.FontMetrics): String =
        if (FontMetrics.hasGlyph(0x2026, face)) "…" else "..."

    // ── 並べる ──

    /// outer の面の中の、枠の太さ border と内側の余白 pad を引いた場所。
    pub def roomOf(outer: Rect2.Rect2, border: Sides, pad: Sides, overflow: Overflow, seen: Sides): Room =
        let inner = shrunkSides(border, sidesOf(outer));
        let contained = shrunkSides(pad, inner);
        let limit = match overflow {
            case Overflow.Visible(px) =>
                { left = Float64.max(seen#left, contained#left - px#left), top = Float64.max(seen#top, contained#top - px#top),
                  right = Float64.min(seen#right, contained#right + px#right),
                  bottom = Float64.min(seen#bottom, contained#bottom + px#bottom) }
            case _ => contained
        };
        { inner = inner, contained = contained, limit = limit }

    def shrunkSides(by: Sides, s: Sides): Sides =
        { left = s#left + by#left, top = s#top + by#top, right = s#right - by#right, bottom = s#bottom - by#bottom }

    /// 高さを決める字の種類。かなは字ごとに高さが違うので、入っている字そのものの四角で決める。
    type alias Classes = { isCap = Bool, isDigit = Bool, isCjk = Bool, kana = List[String] }

    def classesFrom(text: String, i: Int32, found: Classes): Classes =
        if (i >= String.length(text)) found
        else {
            let c = Char.toBmpCodePoint(String.charAt(i, text));
            let next =
                if (c >= 0x30 and c <= 0x39) {isDigit = true | found}
                else if (isCapCode(c)) {isCap = true | found}
                else if (isKanaCode(c)) {kana = String.slice(start = i, end = i + 1, text) :: found#kana | found}
                else if (isUncountedCode(c)) found
                else {isCjk = true | found};
            classesFrom(text, i + 1, next)
        }

    def isCapCode(c: Int32): Bool =
        (c >= 0x41 and c <= 0x5a) or (c >= 0x61 and c <= 0x7a) or (c >= 0xc0 and c <= 0x24f and c != 0xd7 and c != 0xf7)

    def isKanaCode(c: Int32): Bool = (c >= 0x3041 and c <= 0x30ff) or (c >= 0xff66 and c <= 0xff9f)

    /// 約物と記号は高さを決めない。
    def isUncountedCode(c: Int32): Bool =
        c < 0x2e80 or (c >= 0x3000 and c <= 0x303f) or (c >= 0xff00 and c <= 0xff0f) or (c >= 0xff1a and c <= 0xff20)

    def isWide(text: String, i: Int32): Bool =
        if (i >= String.length(text)) false
        else Char.toBmpCodePoint(String.charAt(i, text)) >= 0x2E80 or isWide(text, i + 1)

    /// 行に入っている種類の高さを合わせた上下。数の役割は、値が変わっても基準の線が動かないよう数字の高さ。
    def spanOfLine(spec: Spec, face: FontMetrics.FontMetrics, size: Float64, text: String): Span =
        if (isNumber(spec)) FontMetrics.spanOf(FontMetrics.SpanKind.Digit, size, face)
        else {
            let found = classesFrom(text, 0, { isCap = false, isDigit = false, isCjk = false, kana = Nil });
            let spanIf = (isThere, kind) -> if (isThere) Some(FontMetrics.spanOf(kind, size, face)) else None;
            let kana =
                if (List.isEmpty(found#kana)) None
                else if (not FontMetrics.hasGlyphBoxes(face)) Some(FontMetrics.spanOf(FontMetrics.SpanKind.Cjk, size, face))
                else FontMetrics.inkRectOf(List.join("", List.reverse(found#kana)), size, face)
                    |> Option.map(r -> { top = r#position#y, bottom = r#position#y + r#size#y });
            let all = widen(widen(widen(kana, spanIf(found#isCap, FontMetrics.SpanKind.Cap)),
                                  spanIf(found#isDigit, FontMetrics.SpanKind.Digit)),
                            spanIf(found#isCjk, FontMetrics.SpanKind.Cjk));
            match all {
                case Some(span) => span
                case None => FontMetrics.spanOf(
                    if (isWide(text, 0)) FontMetrics.SpanKind.Cjk else FontMetrics.SpanKind.Cap, size, face)
            }
        }

    def widen(a: Option[Span], b: Option[Span]): Option[Span] =
        match (a, b) {
            case (Some(x), Some(y)) => Some({ top = Float64.min(x#top, y#top), bottom = Float64.max(x#bottom, y#bottom) })
            case (None, _) => b
            case _ => a
        }

    def isDigitAt(text: String, i: Int32): Bool =
        let c = Char.toBmpCodePoint(String.charAt(i, text));
        c >= 0x30 and c <= 0x39

    def trackingOf(style: UiTheme.TextStyle, text: String): Float64 =
        if (text == "" or style#spacing == 0.0) 0.0
        else style#spacing * style#size * Int32.toFloat64(Look.charsBetween(text, 0, String.length(text)) - 1)

    /// 数は、端が数字の側だけ 0〜9 に共通の空きを使う。数が変わっても端が動かない。
    def lineOf(isTabular: Bool, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle, text: String): Line =
        let size = style#size;
        let none = { text = text, left = 0.0, width = 0.0, top = 0.0, bottom = 0.0 };
        if (not isTabular)
            match FontMetrics.inkRectOf(text, size, face) {
                case None => none
                case Some(r) => { text = text, left = r#position#x, width = r#size#x + trackingOf(style, text),
                                  top = r#position#y, bottom = r#position#y + r#size#y }
            }
        else match FontMetrics.tabularInkRectOf(text, size, face) {
            case None => none
            case Some(r) =>
                let margins = FontMetrics.digitMarginsOf(size, face);
                let left = if (isDigitAt(text, 0)) margins#left else r#position#x;
                let right =
                    if (isDigitAt(text, String.length(text) - 1)) FontMetrics.tabularWidthOf(text, size, face) - margins#right
                    else r#position#x + r#size#x;
                { text = text, left = left, width = right - left + trackingOf(style, text),
                  top = r#position#y, bottom = r#position#y + r#size#y }
        }

    /// 塊の上端は最初の行の字の種類・下端は最後の行の字の種類で決まる。
    def blockOf(spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle, size: Float64,
                texts: List[String]): Block =
        let sized = {size = size | style};
        let isTabular = isNumberText(spec);
        let lines = List.map(t -> lineOf(isTabular, face, sized, t), texts);
        let firstSpan = spanOfLine(spec, face, size, Option.getWithDefault("", List.head(texts)));
        let lastSpan = spanOfLine(spec, face, size, Option.getWithDefault("", List.last(texts)));
        let v = FontMetrics.verticalOf(size, face);
        let step = Float64.max(style#lineHeight * size, v#ascent - v#descent + v#lineGap);
        let above = match List.head(lines) {
            case Some(line) => if (line#width <= 0.0) 0.0 else firstSpan#top - line#top
            case None => 0.0
        };
        let below = match List.last(lines) {
            case Some(line) => if (line#width <= 0.0) 0.0 else line#bottom - lastSpan#bottom
            case None => 0.0
        };
        let width = List.foldLeft((w, line) -> Float64.max(w, line#width), 0.0, lines);
        { lines = lines, size = size, spanTop = firstSpan#top, spanBottom = lastSpan#bottom, step = step, width = width,
          over = Float64.max(0.0, Float64.max(above, below)) }

    /// 種類の高さで切った塊の高さ。
    def heightOf(b: Block): Float64 =
        b#spanBottom - b#spanTop + b#step * Int32.toFloat64(Int32.max(0, List.length(b#lines) - 1))

    /// 上下の出る量（大きい方）を両方に足した高さ。上下の中央がずれないようにする。
    pub def neededHeightOf(b: Block): Float64 = heightOf(b) + 2.0 * b#over

    /// 塊を limit へ収める倍率（1 以下）。
    def ratioOf(b: Block, wide: Float64, tall: Float64): Float64 =
        let byWidth = if (b#width <= wide or b#width <= 0.0) 1.0 else wide / b#width;
        let needed = neededHeightOf(b);
        let byHeight = if (needed <= tall or needed <= 0.0) 1.0 else tall / needed;
        Float64.max(0.0, Float64.min(byWidth, byHeight))

    def fitsIn(b: Block, wide: Float64, tall: Float64): Bool =
        b#width <= wide + 0.001 and neededHeightOf(b) <= tall + 0.001

    /// ドット絵のテーマは、縮めた大きさを元の大きさの整数倍にする（1 倍にも足りない時はそのまま）。
    def snappedSize(m: Measures, size: Float64): Float64 =
        match m#nativeSize {
            case Some(native) =>
                let whole = Float64.floor(size / native) * native;
                if (whole > 0.0) whole else size
            case None => size
        }

    /// 数と Whole 以外の字は、ドット絵の書体では元の大きさより小さくせず、省く。
    def heldSize(m: Measures, spec: Spec, style: UiTheme.TextStyle, size: Float64): Float64 =
        let snapped = snappedSize(m, size);
        match m#nativeSize {
            case Some(native) if not (isNumberText(spec) or isWhole(m, spec)) =>
                Float64.max(snapped, Float64.min(native, style#size))
            case _ => snapped
        }

    /// 数を切らないために元の大きさより小さくする時は held を通さない。
    def keptSize(m: Measures, spec: Spec, style: UiTheme.TextStyle, texts: List[String], size: Float64): Float64 =
        if (List.exists(t -> not List.isEmpty(TextWrap.numberRunsOf(t)), texts)) snappedSize(m, size)
        else heldSize(m, spec, style, size)

    /// これより下へ縮めた数は知らせる。役割の下限がもっと小さければそちら。
    def reportedFloor(spec: Spec): Float64 =
        Float64.min(numberFloor(), Option.getWithDefault(numberFloor(), minScaleOf(spec)))

    /// 1 行に折らずに収める字か。空白で並ぶ数は、行を折れる置き方なら折る。
    def isOneLine(spec: Spec): Bool =
        maxLinesOf(spec) == Some(1) or isNumber(spec) or
        (isNumberText(spec) and not TextWrap.hasSpacedNumbers(spec#text))

    /// これより小さい字（画面の px）は読めない。
    def readableSize(): Float64 = 8.0

    /// 縮めた大きさの知らせ。Whole は縮めてよいと書いた物なので、読めない大きさだけ知らせる。
    def shrunkFrom(m: Measures, spec: Spec, style: UiTheme.TextStyle, size: Float64, floor: Float64): List[UiIssue] =
        let isSmall =
            if (isWhole(m, spec)) size < readableSize() else size < style#size * floor - 0.001;
        if (isSmall) UiIssue.Shrunk(spec#text, size / style#size) :: Nil else Nil

    /// 1 行の字（数と、maxLines が 1 の字）を収める。
    def fitLine(m: Measures, spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle,
                wide: Float64, tall: Float64): (Block, List[UiIssue]) =
        let isNumberLike = isNumberText(spec);
        let isOneRun = isNumberLike and not String.contains({substr = "\n"}, spec#text);
        let text = if (isOneRun) spec#text else List.join("", TextWrap.paragraphsOf(spec#text));
        let at = size -> t -> blockOf(spec, face, style, size, t :: Nil);
        let full = at(style#size, text);
        if (fitsIn(full, wide, tall)) (full, Nil)
        else {
            let ratio = ratioOf(full, wide, tall);
            let shrunk = size -> shrunkFrom(m, spec, style, size, reportedFloor(spec));
            if (isNumberLike or isWhole(m, spec)) {
                let size = snappedSize(m, style#size * ratio);
                (at(size, text), shrunk(size))
            } else {
                let floor = Option.getWithDefault(1.0, minScaleOf(spec));
                if (ratio >= floor) (at(heldSize(m, spec, style, style#size * ratio), text), Nil)
                else {
                    let size = heldSize(m, spec, style, style#size * floor);
                    let measure = Look.measureOn(spec#role, {size = size | style}, face);
                    let short = TextWrap.ellipsized(text, wide, ellipsisOf(face), measure);
                    if (short == text) {
                        let small = keptSize(m, spec, style, text :: Nil, style#size * ratio);
                        (at(small, text), shrunk(small))
                    } else {
                        let cut = at(size, short);
                        let rest = ratioOf(cut, wide, tall);
                        if (rest >= 1.0) (cut, UiIssue.Truncated(spec#text) :: Nil)
                        else {
                            let small = keptSize(m, spec, style, short :: Nil, size * rest);
                            // 省いた上でまだ入らない分は、数を守る縮め方ではないので下限を置かない。
                            (at(small, short), UiIssue.Truncated(spec#text) :: shrunkFrom(m, spec, style, small, 1.0))
                        }
                    }
                }
            }
        }

    /// wide に折り返した塊。字の絵が送りの幅より外へ出る行がある時は、出た分だけ狭く折り直す。
    def wrappedBlock(spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle, size: Float64,
                     wide: Float64): Block =
        let measure = Look.measureOn(digitRoleOf(spec), {size = size | style}, face);
        let first = blockOf(spec, face, style, size, TextWrap.linesOf(spec#text, wide, measure));
        if (first#width <= wide + 0.001) first
        else blockOf(spec, face, style, size, TextWrap.linesOf(spec#text, wide - (first#width - wide), measure))

    def isAllowed(spec: Spec, b: Block, wide: Float64, tall: Float64): Bool =
        let inLines = match maxLinesOf(spec) {
            case Some(n) => List.length(b#lines) <= n
            case None => true
        };
        inLines and fitsIn(b, wide, tall)

    /// lo は入る倍率・hi は入らない倍率。
    def largestScale(spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle, wide: Float64, tall: Float64,
                     lo: Float64, hi: Float64, rounds: Int32): Float64 =
        if (rounds <= 0) lo
        else {
            let mid = (lo + hi) / 2.0;
            if (isAllowed(spec, wrappedBlock(spec, face, style, style#size * mid, wide), wide, tall))
                largestScale(spec, face, style, wide, tall, mid, hi, rounds - 1)
            else largestScale(spec, face, style, wide, tall, lo, mid, rounds - 1)
        }

    /// 折り返す字を収める。入らなければ minScale まで縮め、それでも入らなければ入る行数で省略する。
    def fitWrapped(m: Measures, spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle,
                   wide: Float64, tall: Float64): (Block, List[UiIssue]) =
        let full = wrappedBlock(spec, face, style, style#size, wide);
        if (isAllowed(spec, full, wide, tall)) (full, Nil)
        else {
            let floor = if (isWhole(m, spec)) 0.0 else Option.getWithDefault(1.0, minScaleOf(spec));
            if (floor >= 1.0) cutBlock(m, spec, face, style, full, wide, tall)
            else {
                let atFloor = wrappedBlock(spec, face, style, heldSize(m, spec, style, style#size * floor), wide);
                if (isAllowed(spec, atFloor, wide, tall)) {
                    let scale = largestScale(spec, face, style, wide, tall, floor, 1.0, 8);
                    let size = heldSize(m, spec, style, style#size * scale);
                    let issues = if (isWhole(m, spec)) shrunkFrom(m, spec, style, size, 1.0) else Nil;
                    (wrappedBlock(spec, face, style, size, wide), issues)
                } else cutBlock(m, spec, face, style, atFloor, wide, tall)
            }
        }

    /// 入る行だけ残す。落とした行がある時だけ最後の行に「…」を付け、高さや幅だけが足りなければ縮める。
    def cutBlock(m: Measures, spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle, wrapped: Block,
                 wide: Float64, tall: Float64): (Block, List[UiIssue]) =
        let size = wrapped#size;
        let oneLine = wrapped#spanBottom - wrapped#spanTop + 2.0 * wrapped#over;
        let byHeight = if (tall <= oneLine) 1 else 1 + truncated((tall - oneLine) / wrapped#step);
        let count = Int32.min(byHeight, Option.getWithDefault(byHeight, maxLinesOf(spec)));
        let texts = List.map(line -> line#text, wrapped#lines);
        let isDropped = count < List.length(texts);
        let measure = Look.measureOn(digitRoleOf(spec), {size = size | style}, face);
        let shortened =
            if (not isDropped) texts
            else {
                let last = List.join("", List.take(1, List.drop(count - 1, texts)));
                List.append(List.take(count - 1, texts), TextWrap.marked(last, ellipsisOf(face)) :: Nil)
            };
        // 折り返せないほど長い語は、縮めずに省く。
        let kept = List.map(t -> TextWrap.ellipsized(t, wide, ellipsisOf(face), measure), shortened);
        let isCut = isDropped or kept != texts;
        let block = if (isCut) blockOf(spec, face, style, size, kept) else wrapped;
        let ratio = ratioOf(block, wide, tall);
        // WhyNot: 数があれば一律に小さくしない — 幅が足りないのが数の行の時だけ、数を切らないために下げる。
        let small =
            if (ratio >= 1.0) size
            else if (isKeptWide(kept, wide, measure)) snappedSize(m, size * ratio)
            else heldSize(m, spec, style, size * ratio);
        let shown = if (ratio >= 1.0) block else blockOf(spec, face, style, small, kept);
        let cut = if (isCut) UiIssue.Truncated(spec#text) :: Nil else Nil;
        // 数を守って幅が余った行だけは、数の下限まで知らせない。
        let shrunk =
            if (ratio >= 1.0) Nil
            else shrunkFrom(m, spec, style, small, if (isKeptWide(kept, wide, measure)) reportedFloor(spec) else 1.0);
        (shown, List.append(cut, shrunk))

    /// 幅からはみ出した、数のある行があるか。
    def isKeptWide(lines: List[String], wide: Float64, measure: (String, Int32, Int32) -> Float64): Bool =
        List.exists(t -> measure(t, 0, String.length(t)) > wide + 0.001 and
                         not List.isEmpty(TextWrap.numberRunsOf(t)), lines)

    def truncated(v: Float64): Int32 =
        Option.getWithDefault(0, Float64.tryToInt32(Float64.floor(v + 0.001)))

    def blockFor(m: Measures, spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle,
                 wide: Float64, tall: Float64): (Block, List[UiIssue]) =
        if (isOneLine(spec)) fitLine(m, spec, face, style, wide, tall)
        else fitWrapped(m, spec, face, style, wide, tall)

    // ── 大きさ ──

    /// 場所取りの文。無ければ None。
    def reserved(spec: Spec): Option[Spec] =
        Option.map(r -> {text = r#text | withOpts(o -> {spans = Nil, reserve = None | o}, spec)}, reserveOf(spec))

    def reserveScale(spec: Spec): Float64 =
        match reserveOf(spec) {
            case Some(r) => Float64.max(1.0, r#scale)
            case None => 1.0
        }

    /// 折り返さない時の幅（字の絵と送りの広い方）。
    def naturalOf(spec: Spec, face: FontMetrics.FontMetrics, style: UiTheme.TextStyle,
                  measure: (String, Int32, Int32) -> Float64): Float64 =
        let isTabular = isNumberText(spec);
        TextWrap.paragraphsOf(spec#text) |> List.foldLeft((widest, p) ->
            Float64.max(widest, Float64.max(measure(p, 0, String.length(p)), lineOf(isTabular, face, style, p)#width)), 0.0)

    /// 欲しい幅と、これより狭いと読めなくなる幅。
    pub def widthsFor(m: Measures, fonts: UiFonts.Fonts, spec: Spec): (Float64, Float64) =
        let style = Look.textStyleOf(spec#role, m#metrics);
        let face = Look.faceOf(style#font, fonts);
        let measure = Look.measureOn(digitRoleOf(spec), style, face);
        let own = naturalOf(spec, face, style, measure);
        let full = match reserved(spec) {
            case Some(r) => Float64.max(own, naturalOf(r, face, style, measure) * reserveScale(spec))
            case None => own
        };
        let narrow =
            if ((isNumberText(spec) and isOneLine(spec)) or (isWhole(m, spec) and maxLinesOf(spec) == Some(1))) full * Option.getWithDefault(numberFloor(), minScaleOf(spec))
            else if (maxLinesOf(spec) == Some(1)) {
                let mark = ellipsisOf(face);
                Float64.min(full, measure(mark, 0, String.length(mark)))
            }
            else TextWrap.longestUnitOf(spec#text, measure);
        (Float64.ceil(full), Float64.ceil(narrow))

    /// 幅 width の部品に置く時の高さと行。
    /// seen は字がはみ出してよい範囲。置く時に切られる分まで広げて高さを決めない。
    pub def extentFor(m: Measures, fonts: UiFonts.Fonts, spec: Spec, seen: Sides, width: Float64): Extent =
        let style = Look.textStyleOf(spec#role, m#metrics);
        let face = Look.faceOf(style#font, fonts);
        let spill = match overflowOf(spec) {
            case Overflow.Visible(px) => Float64.min(px#left + px#right, Float64.max(0.0, seen#right - seen#left - width))
            case _ => 0.0
        };
        let wide = width + spill;
        let blockAt = s -> if (wide <= 0.0) blockOf(s, face, style, style#size, "" :: Nil)
                           else fst(blockFor(m, s, face, style, wide, unbounded()));
        let block = blockAt(spec);
        let needed = match reserved(spec) {
            case Some(r) => Float64.max(neededHeightOf(block), neededHeightOf(blockAt(r)) * reserveScale(spec))
            case None => neededHeightOf(block)
        };
        let lined = match Map.get(spec#role, m#boxes) {
            case Some(TextBox.Line) =>
                let line = Look.lineOf(style, fonts)#height;
                line * Int32.toFloat64(Int32.max(1, List.length(block#lines)))
            case _ => 0.0
        };
        let height = Float64.ceil(Float64.max(needed, lined));
        let oneLine = block#spanBottom - block#spanTop + 2.0 * block#over;
        { height = height, floor = Float64.ceil(Float64.min(oneLine, height)),
          baseline = (height - neededHeightOf(block)) / 2.0 + block#over - block#spanTop,
          lines = List.map(line -> line#text, block#lines) }

    // ── 置く ──

    pub def alignOf(spec: Spec, place: Place, ground: Ground): TextAlign =
        match textAlignOf(spec) {
            case Some(a) => a
            case None => match place {
                case Place.AtPoint(_, _) => TextAlign.Center
                case Place.InRoom(_, _) =>
                    if (spec#role == Role.Button or ground == Ground.Panel(Surface.Button)) TextAlign.Center
                    else if (isNumber(spec)) TextAlign.End
                    else TextAlign.Start
            }
        }

    /// 絵の幅を low..high の中へずらす。入らない幅は真ん中に置く。
    def clampSpan(start: Float64, length: Float64, low: Float64, high: Float64): Float64 =
        if (length > high - low) (low + high - length) / 2.0
        else Float64.min(Float64.max(start, low), high - length)

    def putsOf(align: TextAlign, place: Place, block: Block, out: Sides): List[Put] =
        let total = heightOf(block);
        let top = match place {
            case Place.InRoom(r, anchor) =>
                let bottom = match anchor {
                    case Anchor.Center => r#inner#bottom
                    case Anchor.Top(natural) => Float64.min(r#inner#bottom, r#inner#top + natural)
                };
                let wanted = (r#inner#top + bottom - total) / 2.0;
                clampSpan(wanted - block#over - out#top, total + 2.0 * block#over + out#top + out#bottom,
                          r#limit#top, r#limit#bottom) + block#over + out#top
            case Place.AtPoint(point, _) => point#y - total / 2.0
        };
        let first = top - block#spanTop;
        let xOf = line -> {
            let wanted = match place {
                case Place.InRoom(r, _) =>
                    let start = match align {
                        case TextAlign.Start => r#contained#left + out#left
                        case TextAlign.Center => (r#inner#left + r#inner#right - line#width) / 2.0
                        case TextAlign.End => r#contained#right - out#right - line#width
                    };
                    clampSpan(start - out#left, line#width + out#left + out#right, r#limit#left, r#limit#right) + out#left
                case Place.AtPoint(point, _) => match align {
                    case TextAlign.Start => point#x
                    case TextAlign.Center => point#x - line#width / 2.0
                    case TextAlign.End => point#x - line#width
                }
            };
            wanted - line#left
        };
        let (_, puts) = List.foldLeft((acc, line) -> {
            let (baseline, done) = acc;
            (baseline + block#step, { line = line, x = xOf(line), baseline = baseline, pieces = Nil } :: done)
        }, (first, Nil), block#lines);
        List.reverse(puts)

    /// 全部の行の絵（影と縁を含む）を囲む四角。絵が無ければ None。
    pub def inkOfPuts(puts: List[Put], out: Sides): Option[Sides] =
        List.foldLeft((acc, put) -> {
            let line = put#line;
            if (line#width <= 0.0) acc
            else {
                let own = { left = put#x + line#left - out#left, top = put#baseline + line#top - out#top,
                            right = put#x + line#left + line#width + out#right, bottom = put#baseline + line#bottom + out#bottom };
                match acc {
                    case None => Some(own)
                    case Some(all) => Some({ left = Float64.min(all#left, own#left), top = Float64.min(all#top, own#top),
                                             right = Float64.max(all#right, own#right), bottom = Float64.max(all#bottom, own#bottom) })
                }
            }
        }, None, puts)

    /// 中心 c から ink の端が limit の端に届く倍率（影と縁は倍率を掛けないので両方から引く）。
    def reachOf(center: Float64, edge: Float64, limit: Float64, out: Float64): Float64 =
        let body = Float64.abs(edge - center) - out;
        if (body <= 0.001) unbounded() else (Float64.abs(limit - center) - out) / body

    def largestMotion(ink: Sides, limit: Sides, out: Sides): Float64 =
        let cx = (ink#left + ink#right) / 2.0;
        let cy = (ink#top + ink#bottom) / 2.0;
        let across = Float64.min(reachOf(cx, ink#left, limit#left, out#left), reachOf(cx, ink#right, limit#right, out#right));
        let down = Float64.min(reachOf(cy, ink#top, limit#top, out#top), reachOf(cy, ink#bottom, limit#bottom, out#bottom));
        Float64.min(across, down)

    /// 点のまわりの塊を、画面の見えている範囲へずらす。
    def keptOnScreen(puts: List[Put], out: Sides, seen: Sides): List[Put] =
        match inkOfPuts(puts, out) {
            case None => puts
            case Some(ink) =>
                let dx = clampSpan(ink#left, ink#right - ink#left, seen#left, seen#right) - ink#left;
                let dy = clampSpan(ink#top, ink#bottom - ink#top, seen#top, seen#bottom) - ink#top;
                if (dx == 0.0 and dy == 0.0) puts
                else List.map(p -> {x = p#x + dx, baseline = p#baseline + dy | p}, puts)
        }

    /// ink の中央を軸に factor 倍した置き方。
    def scaledPuts(factor: Float64, ink: Sides, puts: List[Put]): List[Put] =
        let cx = (ink#left + ink#right) / 2.0;
        let cy = (ink#top + ink#bottom) / 2.0;
        List.map(put -> {
            let line = put#line;
            { line = { left = line#left * factor, width = line#width * factor,
                       top = line#top * factor, bottom = line#bottom * factor | line },
              x = cx + (put#x - cx) * factor, baseline = cy + (put#baseline - cy) * factor | put }
        }, puts)

    def isOutside(ink: Sides, area: Sides): Bool =
        ink#left < area#left - 0.5 or ink#top < area#top - 0.5 or ink#right > area#right + 0.5 or ink#bottom > area#bottom + 0.5

    def wholePx(v: Float64): Float64 = Float64.floor(v + 0.5)

    /// 弾みを掛けた後の置き方・字の大きさ・要らないはみ出し指定の知らせ。
    def movedOf(spec: Spec, size: Float64, puts: List[Put], out: Sides, place: Place): (List[Put], Float64, List[UiIssue]) =
        let isStill = motionOf(spec) == 1.0 and (match overflowOf(spec) {
            case Overflow.Visible(_) => false
            case _ => true
        });
        if (isStill) (puts, size, Nil)
        else match (inkOfPuts(puts, out), place) {
            case (Some(ink), Place.InRoom(r, _)) =>
                let factor = match overflowOf(spec) {
                    case Overflow.WhileMoving => motionOf(spec)
                    case _ =>
                        if (motionOf(spec) <= 1.0) motionOf(spec)
                        else Float64.min(motionOf(spec), Float64.max(1.0, largestMotion(ink, r#limit, out)))
                };
                let moved = if (factor == 1.0) puts else scaledPuts(factor, ink, puts);
                let isUnused = match overflowOf(spec) {
                    case Overflow.Contained => false
                    case Overflow.WhileMoving =>
                        motionOf(spec) != 1.0 and not Option.exists(m -> isOutside(m, r#contained), inkOfPuts(moved, out))
                    case Overflow.Visible(_) =>
                        not Option.exists(m -> isOutside(m, r#contained), inkOfPuts(moved, out))
                };
                (moved, size * factor, if (isUnused) UiIssue.UnusedOverflow(spec#text) :: Nil else Nil)
            case (Some(ink), Place.AtPoint(_, _)) =>
                if (motionOf(spec) == 1.0) (puts, size, Nil) else (scaledPuts(motionOf(spec), ink, puts), size * motionOf(spec), Nil)
            case _ => (puts, size, Nil)
        }

    /// 見せる字数だけを残す。置き場所は全部の文で決めた物のまま。
    def revealed(count: Int32, puts: List[Put]): List[Put] =
        let (_, out) = List.foldLeft((acc, put) -> {
            let (rest, done) = acc;
            let text = put#line#text;
            let runs = TextWrap.numberRunsOf(text);
            let shown = prefixOf(text, runs, rest, 0);
            let line = { text = shown | put#line };
            (Int32.max(0, rest - stepsOf(text, runs)), {line = line | put} :: done)
        }, (Int32.max(0, count), Nil), puts);
        List.reverse(out)

    /// 文字送りで数える字数。数の連なりは 1 字（途中の値を見せない）。
    def stepsOf(text: String, runs: List[(Int32, Int32)]): Int32 =
        List.foldLeft((steps, part) -> {
            let (start, end) = part;
            steps - Look.charsBetween(text, start, end) + 1
        }, Look.charsBetween(text, 0, String.length(text)), runs)

    def prefixOf(text: String, runs: List[(Int32, Int32)], count: Int32, i: Int32): String =
        if (i >= String.length(text)) text
        else if (count <= 0) String.slice(start = 0, end = i, text)
        else match runs {
            case (start, end) :: rest if i >= start => prefixOf(text, rest, count - 1, end)
            case _ =>
                let high = Char.toBmpCodePoint(String.charAt(i, text));
                let step = if (high >= 0xd800 and high <= 0xdbff) 2 else 1;
                prefixOf(text, runs, count - 1, i + step)
        }

    /// spec（prepared 済み）を place へ収めて置く。
    pub def fit(m: Measures, fonts: UiFonts.Fonts, spec: Spec, place: Place, ground: Ground): Layout =
        let out = outsOf(m, spec, ground);
        let style = Look.textStyleOf(spec#role, m#metrics);
        let face = Look.faceOf(style#font, fonts);
        // 点に置く字だけは、縁が画面の外へ出ないように広がりを数える。
        let held = match place {
            case Place.InRoom(_, _) => evenSides(0.0)
            case Place.AtPoint(_, _) => out
        };
        let (wide, tall) = match place {
            case Place.InRoom(r, _) => (r#limit#right - r#limit#left, r#limit#bottom - r#limit#top)
            // 点のまわりに幅の限りは無いが、数は画面からはみ出すと端の桁が読めないので、画面の幅に収める。
            case Place.AtPoint(_, seen) =>
                (if (isNumberText(spec)) seen#right - seen#left - out#left - out#right else unbounded(), unbounded())
        };
        let isBlank = spec#text == "";
        if (wide <= 0.0 or tall <= 0.0)
            { puts = Nil, size = style#size, out = out, issues = if (isBlank) Nil else UiIssue.TouchesFrame(spec#text) :: Nil,
              measureRole = spec#role }
        else {
            let (block, issues) = blockFor(m, spec, face, style, wide, tall);
            let still = putsOf(alignOf(spec, place, ground), place, block, held);
            let (moved, size, unused) = movedOf(spec, block#size, still, held, place);
            let puts = match place {
                case Place.AtPoint(_, seen) => keptOnScreen(moved, out, seen)
                case Place.InRoom(_, _) => moved
            };
            let boxless =
                if (FontMetrics.hasGlyphBoxes(face) or FontMetrics.isFixedEm(face)) Nil
                else UiIssue.FontWithoutGlyphBoxes(style#font) :: Nil;
            // WhyNot: 弾んでいる間は丸めない — コマごとに 1px ずつ跳ねて震える。
            let rounded =
                if (motionOf(spec) == 1.0) List.map(p -> {x = wholePx(p#x), baseline = wholePx(p#baseline) | p}, puts)
                else puts;
            let shown = match visibleOf(spec) {
                case Some(count) => revealed(count, rounded)
                case None => rounded
            };
            let ruby = if (List.isEmpty(rubiesOf(spec))) Nil else UiIssue.Ignored("ruby") :: Nil;
            let sized = {size = size | style};
            let role = digitRoleOf(spec);
            let cut = List.map(p -> {pieces = Look.piecesOf(role, sized, face, p#line#text) | p}, shown);
            { puts = cut, size = size, out = out, issues = List.flatten(issues :: unused :: boxless :: ruby :: Nil), measureRole = role }
        }

    // ── 描く ──

    /// 色と太さが同じ字の続き。start は行の中の始まり。
    type alias Run = { start = Int32, end = Int32, tint = Option[Color], bold = Bool }

    /// 文の 1 字ずつの色と太さ。spans の文をつないだ順。
    def looksOf(spans: List[RichText.Span]): Vector[(Char, Option[Color], Bool)] =
        spans
            |> List.flatMap(span -> List.map(c -> (c, span#tint, span#bold), String.toList(span#text)))
            |> List.toVector

    def isSameTint(a: Option[Color], b: Option[Color]): Bool =
        match (a, b) {
            case (Some(x), Some(y)) => x#r == y#r and x#g == y#g and x#b == y#b
            case (None, None) => true
            case _ => false
        }

    /// 行の字を順に文の字へ当てる。折り返しで落ちた空白と改行は読み飛ばし、文に無い字（…）は前の色。
    def runsFrom(line: String, i: Int32, looks: Vector[(Char, Option[Color], Bool)], cursor: Int32,
                 done: List[Run]): (List[Run], Int32) =
        if (i >= String.length(line)) (List.reverse(done), cursor)
        else {
            let at = found(looks, cursor, String.charAt(i, line));
            let (tint, bold, next) = match at {
                case Some(j) =>
                    let (_, tint, bold) = Vector.get(j, looks);
                    (tint, bold, j + 1)
                case None => match done {
                    case piece :: _ => (piece#tint, piece#bold, cursor)
                    case Nil => (None, false, cursor)
                }
            };
            let grown = match done {
                case piece :: rest if isSameTint(piece#tint, tint) and piece#bold == bold => {end = i + 1 | piece} :: rest
                case _ => { start = i, end = i + 1, tint = tint, bold = bold } :: done
            };
            runsFrom(line, i + 1, looks, next, grown)
        }

    def found(looks: Vector[(Char, Option[Color], Bool)], at: Int32, c: Char): Option[Int32] =
        if (at >= Vector.length(looks)) None
        else {
            let (own, _, _) = Vector.get(at, looks);
            if (own == c) Some(at)
            else if (own == ' ' or own == '\n') found(looks, at + 1, c)
            else None
        }

    /// layout を描く。color は色を指定していない字の色。使えない字は spans の色も使わず color で出す。
    pub def draw(atlas: FontAtlas, fonts: UiFonts.Fonts, m: Measures, spec: Spec, color: Color,
                 decor: Option[LayerStyle.LayerStyle], z: Int32, layout: Layout): List[Render.PlacedItem] =
        let style = Look.textStyleOf(spec#role, m#metrics);
        let face = Look.faceOf(style#font, fonts);
        let size = layout#size;
        let sized = {size = size | style};
        // 基準の線から、字を描く口へ渡す上端まで。
        let drop = Option.getWithDefault(FontMetrics.verticalOf(size, face)#ascent, Look.dropOf(face, atlas, size));
        let looks = looksOf(spansOf(spec));
        let role = layout#measureRole;
        let measure = Look.measureOn(role, sized, face);
        let isDisabled = enabledOf(spec) == Some(false);
        let segment = (text, pieces, x, y, tint, isInkKept, done) ->
            { text = text, pieces = pieces, x = x, y = y, tint = tint, isInkKept = isInkKept } :: done;
        let (_, segments) = List.foldLeft((acc, put) -> {
            let (cursor, done) = acc;
            let text = put#line#text;
            // ドット絵の字は、atlas の ascent が端数でも上端を整数の座標に置く。
            let top = put#baseline - drop;
            let y = if (Option.nonEmpty(m#nativeSize) and motionOf(spec) == 1.0) wholePx(top) else top;
            if (text == "") (cursor, done)
            else if (Vector.length(looks) == 0) (cursor, segment(text, put#pieces, put#x, y, color, isDisabled, done))
            else {
                let (runs, next) = runsFrom(text, 0, looks, cursor, Nil);
                let gap = sized#spacing * sized#size;
                (next, List.foldLeft((all, piece) -> {
                    let part = String.slice(start = piece#start, end = piece#end, text);
                    let x = put#x + (if (piece#start == 0) 0.0 else measure(text, 0, piece#start) + gap);
                    let tint = if (isDisabled) color else Option.getWithDefault(color, piece#tint);
                    let isInkKept = isDisabled or Option.nonEmpty(piece#tint);
                    let pieces = Look.piecesOf(role, sized, face, part);
                    let drawn = segment(part, pieces, x, y, tint, isInkKept, all);
                    // 太字は同じ字を半 px ずらして重ねる。
                    if (piece#bold) segment(part, pieces, x + 0.5, y, tint, isInkKept, drawn) else drawn
                }, done, runs))
            }
        }, (0, Nil), layout#puts);
        itemsOf(atlas, size, z, decor, List.reverse(segments))

    /// 1 回で描く字の続き。isInkKept = この字の色は層の塗りより勝つ。
    type alias Segment = {
        text = String, pieces = List[{ text = String, x = Float64 }], x = Float64, y = Float64,
        tint = Color, isInkKept = Bool
    }

    /// segments を描く物にする。続きが 2 つ以上で影や縁があれば、全部の影と縁を先に、全部の塗りを後に並べる。
    def itemsOf(atlas: FontAtlas, size: Float64, z: Int32, decor: Option[LayerStyle.LayerStyle],
                segments: List[Segment]): List[Render.PlacedItem] =
        let one = (s: Segment, text, x) ->
            TextDraw.left({ text = text, atlas = atlas, size = size, color = s#tint, z = z, x = x, y = s#y });
        match decor {
            case None => List.flatMap(s -> List.map(p -> one(s, p#text, s#x + p#x), s#pieces), segments)
            case Some(whole) =>
                // WhyNot: 切れ端ごとに層を重ねた形を作らない — 隣の字の影と縁が、先に描いた字の塗りの上に乗る。
                let styled = (v, s: Segment) -> {
                    let item = Render.overItem(i -> Render.styled(v, i), one(s, s#text, s#x));
                    let spread = if (List.length(s#pieces) <= 1) Nil else s#pieces;
                    Render.overItem(Render.spreadOver(spread), item)
                };
                // 字の色を勝たせる字は、層の塗りだけを字の色に替えた形で描く。
                // WhyNot: 要らない時は替えた形を作らない — 作ると字 1 つごと・毎コマの手数が増える。
                let isAnyKept = List.exists(s -> s#isInkKept, segments);
                let kept = v -> if (isAnyKept) LayerStyle.withFill(LayerStyle.Paint.Inherit, v) else v;
                let asOne = () -> {
                    let keptWhole = kept(whole);
                    List.map(s -> styled(if (s#isInkKept) keptWhole else whole, s), segments)
                };
                match segments {
                    case _ :: _ :: _ =>
                        let { outer, fill } = LayerStyle.splitAtFill(whole);
                        if (List.isEmpty(LayerStyle.passesOf(outer)) or List.isEmpty(LayerStyle.passesOf(fill))) asOne()
                        else {
                            let keptFill = kept(fill);
                            List.append(List.map(s -> styled(outer, s), segments),
                                        List.map(s -> styled(if (s#isInkKept) keptFill else fill, s), segments))
                        }
                    case _ => asOne()
                }
        }
}
