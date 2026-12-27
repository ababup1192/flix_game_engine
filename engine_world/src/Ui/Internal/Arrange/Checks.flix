// Ui.Internal.Arrange.Checks — 並べながら見つける知らせ（はみ出し・字の欠け・指定の食い違い）。
pub mod Ui.Internal.Arrange.Checks {
    use Ui.{Kind, Key, RowFlow, Style}
    use Ui.Internal.Look
    use Ui.Internal.Arrange.{Box, Env, Info, Placing, Sized, isContent, alignSelfOf, aspectOf, fanOf, keyOf, trackedCount}
    use UiCheck.{Axis, UiIssue}

    pub def warn(issue: UiIssue, a: Placing[msg]): Placing[msg] = { issues = issue :: a#issues | a }

    pub def checkRoom(info: Info[msg], overX: Float64, overY: Float64, a: Placing[msg]): Placing[msg] =
        if (overX <= 0.5 and overY <= 0.5) a
        else {
            let next =
                if (overX > 0.5) warn(UiIssue.Overflow(keyOf(info), Axis.Horizontal, Float64.floor(overX + 0.5)), a) else a;
            if (overY > 0.5) warn(UiIssue.Overflow(keyOf(info), Axis.Vertical, Float64.floor(overY + 0.5)), next) else next
        }

    pub def checkText(env: Env, info: Info[msg], a: Placing[msg]): Placing[msg] = match info#kind {
        case Kind.Text(spec) =>
            let role = spec#role;
            let s = spec#text;
            let name = Look.textStyleOf(role, env#inputs#metrics)#font;
            if (Look.hasFont(name, env#fonts)) missingFrom(name, Look.faceOf(name, env#fonts), s, 0, a)
            else if (Set.memberOf(name, a#missing)) a
            else warn(UiIssue.MissingFont(name), { missing = Set.insert(name, a#missing) | a })
        case _ => a
    }

    pub def missingFrom(font: String, face: FontMetrics.FontMetrics, s: String, i: Int32, a: Placing[msg]): Placing[msg] =
        if (i >= String.length(s)) a
        else {
            let high = Char.toBmpCodePoint(String.charAt(i, s));
            let isPair = high >= 0xD800 and high <= 0xDBFF and i + 1 < String.length(s);
            let code =
                if (isPair) 0x10000 + (high - 0xD800) * 1024 + (Char.toBmpCodePoint(String.charAt(i + 1, s)) - 0xDC00)
                else high;
            let width = if (isPair) 2 else 1;
            let next =
                if (code < 32 or FontMetrics.hasGlyph(code, face)) a
                else {
                    let glyph = String.slice(start = i, end = i + width, s);
                    let mark = "${font}\n${glyph}";
                    if (Set.memberOf(mark, a#missing)) a
                    else warn(UiIssue.MissingGlyph(font, glyph), { missing = Set.insert(mark, a#missing) | a })
                };
            missingFrom(font, face, s, i + width, next)
        }

    pub def checkCardName(env: Env, style: Style, a: Placing[msg]): Placing[msg] =
        match (style#extra, style#variant) {
            case (Some(x), Ui.Variant.Custom(name)) if x#isCard and not Map.memberOf(name, env#inputs#measures#panelBoxes) =>
                warn(UiIssue.UnknownBox(name), a)
            case _ => a
        }

    /// column の列は、すぐ下の row の子の数と合っていること。
    pub def checkColumns(info: Info[msg], cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        if (List.isEmpty(info#style#tracks)) a
        else {
            let count = List.length(info#style#tracks);
            let name = match keyOf(info) {
                case Key.Name(s) => s
                case Key.Item(s, i) => "${s} ${i}"
            };
            fst(List.foldLeft((acc, c) -> {
                let (done, i) = acc;
                let next = match trackedCount(c) {
                    case Some(n) if n != count => warn(UiIssue.ColumnMismatch(name, i), done)
                    case _ => done
                };
                (next, i + 1)
            }, (a, 0), cs))
        }

    /// 字を直に載せた面は、内側の余白が Small より狭いと字が縁に付く。
    pub def checkTight(env: Env, info: Info[msg], cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let pad = info#pad;
        let narrowest = Float64.min(pad#left, Float64.min(pad#top, Float64.min(pad#right, pad#bottom)));
        let holdsText = cs |> List.exists(c -> {
            let Sized.Sized(i, _, _) = c;
            match i#kind {
                case Kind.Text(_) => true
                case _ => false
            }
        });
        if (holdsText and narrowest < env#inputs#metrics#small - 0.001) warn(UiIssue.TightText(keyOf(info)), a)
        else a

    /// 親に合わない寄せの指定は、黙って捨てずに知らせる。
    pub def checkPlacement(parent: Kind[msg], c: Sized[msg], a: Placing[msg]): Placing[msg] =
        let Sized.Sized(info, _, _) = c;
        let style = info#style;
        let isCell = match parent {
            case Kind.Stack => true
            case Kind.Grid(_, _) => true
            case _ => false
        };
        // 比のある部品は、どの親でも anchor で内側の置き場所を言える。
        let isWrong =
            if (isCell) Option.nonEmpty(alignSelfOf(style))
            else Option.nonEmpty(style#anchor) and Option.isEmpty(aspectOf(style));
        let placed = if (isWrong) warn(UiIssue.IgnoredPlacement(keyOf(info)), a) else a;
        match parent {
            case Kind.Row(RowFlow.Overlap) => placed
            case _ =>
                if (Option.isEmpty(fanOf(style))) placed
                else warn(UiIssue.Ignored("fan は overlapRow の子にだけ効く"), placed)
        }

    pub def kindOfIssue(issue: UiIssue): String = match issue {
        case UiIssue.Overflow(_, axis, _) => "overflow ${axis}"
        case UiIssue.DuplicateKey(_) => "key"
        case UiIssue.MissingKey(_) => "noKey"
        case UiIssue.UnboundedList(_) => "unbounded"
        case UiIssue.MissingGlyph(font, glyph) => "glyph ${font} ${glyph}"
        case UiIssue.ColumnMismatch(_, _) => "columns"
        case UiIssue.EmptyArea(_) => "empty"
        case UiIssue.SmallTarget(_) => "target"
        case UiIssue.TightText(_) => "tight"
        case UiIssue.MissingFont(font) => "font ${font}"
        case UiIssue.TouchesFrame(_) => "frame"
        case UiIssue.Truncated(_) => "truncated"
        case UiIssue.Shrunk(_, _) => "shrunk"
        case UiIssue.FontWithoutGlyphBoxes(font) => "boxes ${font}"
        case UiIssue.UnusedOverflow(_) => "unusedOverflow"
        case UiIssue.UnknownRole(name) => "role ${name}"
        case UiIssue.UnknownBox(name) => "box ${name}"
        case UiIssue.UndeclaredFrame(surface) => "frame ${surface}"
        case UiIssue.Ignored(what) => "ignored ${what}"
        case UiIssue.SpanOutOfColumns(_, _, _) => "span"
        case UiIssue.AspectConflict(_) => "aspect"
        case UiIssue.IgnoredPlacement(_) => "placement"
    }

    pub def bottomOf(r: Rect2.Rect2): Float64 = r#position#y + r#size#y

    pub def emit(info: Info[msg], box: Box, a: Placing[msg]): Placing[msg] =
        let lowest = if (isContent(info#kind)) Float64.max(a#lowest, bottomOf(box#rect)) else a#lowest;
        let next = { boxes = box :: a#boxes, lowest = lowest | a };
        match info#style#key {
            case None => next
            case Some(k) =>
                if (Map.memberOf(k, next#rects)) warn(UiIssue.DuplicateKey(k), next)
                else { rects = Map.insert(k, box#rect, next#rects) | next }
        }
}
