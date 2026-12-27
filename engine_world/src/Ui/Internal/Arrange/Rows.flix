// 横に並べる 3 つの並べ方（1 行・折り返し・重ねる）の幅の分け方と置き方。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Arrange.Rows {

    use Ui.{Align, Justify, Kind, RowFlow, Size, Style}
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Env, Info, Line, Pad, Placing, Sized, Widths}
    use UiCheck.UiIssue

    /// 折り返す・重ねる並びで子が自分で望む幅。
    def wantedW(style: Style, pref: Float64, inner: Float64, definite: Bool): Float64 = match style#width {
        case Size.Percent(p) => if (definite) Arrange.clamp(inner * p, style#minW, style#maxW) else pref
        case _ => pref
    }

    /// overlapRow の子の幅（子の大きさは変えない）。
    pub def ownWidth(inner: Float64, definite: Bool, c: Widths[msg]): (Float64, Bool) =
        let isSized = match Arrange.styleW(c)#width {
            case Size.Px(_) => true
            case Size.Percent(_) => definite
            case _ => false
        };
        (if (Arrange.isLaidW(c)) wantedW(Arrange.styleW(c), Arrange.prefW(c), inner, definite) else 0.0, isSized)

    /// 行ごとの子の数。wants は (場所を取るか, 望む幅) で、入らない子から次の行へ送る。
    def lineCounts(gap: Float64, inner: Float64, wants: List[(Bool, Float64)]): List[Int32] =
        let (counts, _, count, _) = List.foldLeft((acc, want) -> {
            let (done, used, inLine, isFilled) = acc;
            let (isLaid, w) = want;
            let next = if (isFilled) used + gap + Float64.min(w, inner) else Float64.min(w, inner);
            if (not isLaid) (done, used, inLine + 1, isFilled)
            else if (isFilled and next > inner + 0.001) (inLine :: done, Float64.min(w, inner), 1, true)
            else (done, next, inLine + 1, true)
        }, (Nil, 0.0, 0, false), wants);
        List.reverse(if (count > 0) count :: counts else counts)

    def splitBy(counts: List[Int32], xs: List[a]): List[List[a]] =
        let (lines, _) = List.foldLeft((acc, n) -> {
            let (done, rest) = acc;
            (List.take(n, rest) :: done, List.drop(n, rest))
        }, (Nil, xs), counts);
        List.reverse(lines)

    pub def wrapWidths(gap: Float64, inner: Float64, definite: Bool, cs: List[Widths[msg]]): List[(Float64, Bool)] =
        let wants = List.map(c -> (Arrange.isLaidW(c), wantedW(Arrange.styleW(c), Arrange.prefW(c), inner, definite)), cs);
        splitBy(lineCounts(gap, inner, wants), cs)
            |> List.flatMap(line -> rowWidths(gap, inner, definite, line)
                |> List.map(p -> { let (w, d) = p; (Float64.min(w, inner), d) }))

    /// 測り終えた子を行へ分ける（幅を出した時と同じ値から数えるので、同じ所で折れる）。
    pub def linesOf(info: Info[msg], inner: Float64, definite: Bool, cs: List[Sized[msg]]): List[List[Sized[msg]]] =
        let wants = List.map(c -> (Arrange.isLaidH(c), wantedW(Arrange.styleH(c), Arrange.wantW(c), inner, definite)), cs);
        splitBy(lineCounts(info#gap, inner, wants), cs)

    pub def lineGapOf(info: Info[msg], m: UiTheme.Metrics): Float64 = match Arrange.extraOf(info#style)#lineGap {
        case Some(g) => Arrange.gapOf(g, m)
        case None => info#gap
    }

    /// 横に並ぶ 1 行の高さと基準の線。
    pub def lineOf(align: Align, hs: List[Sized[msg]]): Line =
        if (align == Align.Baseline) {
            let (above, below) = Arrange.textExtent(hs);
            let others = List.filter(c -> not isBaselined(c), hs);
            let h = Float64.max(above + below, Arrange.maxOf(Arrange.prefH, others));
            let least = Float64.max(above + below, Arrange.maxOf(Arrange.leastH, others));
            { height = h, least = least, baseline = (h - above - below) / 2.0 + above }
        } else { height = Arrange.maxOf(Arrange.prefH, hs), least = Arrange.maxOf(Arrange.leastH, hs), baseline = Arrange.firstBaseline(hs) }

    pub def rowExtent(info: Info[msg], pad: Pad, hs: List[Sized[msg]]): (Float64, Float64, Float64, List[String]) =
        let line = lineOf(info#align, hs);
        (line#height, line#least, pad#top + line#baseline, Nil)

    /// 基準の線でそろえる組に入る子（alignSelf を持つ子は外れる）。
    pub def isBaselined(n: Sized[msg]): Bool = Arrange.isTextSized(n) and Option.isEmpty(Arrange.alignSelfOf(Arrange.styleH(n)))

    /// 横並びの子の幅。固定の子を引き、残りを Grow へ配る。足りなければ縮められる子を縮める。
    pub def rowWidths(gap: Float64, inner: Float64, definite: Bool, cs: List[Widths[msg]]): List[(Float64, Bool)] =
        let room = Float64.max(0.0, inner - Arrange.gapsOf(gap, Arrange.isLaidW, cs));
        let styleW = c -> { let Widths.Widths(i, _, _, _, _) = c; i#style };
        let want = c -> match styleW(c)#width {
            case Size.Percent(p) => if (definite) Arrange.clamp(room * p, styleW(c)#minW, styleW(c)#maxW) else Arrange.prefW(c)
            case _ => Arrange.prefW(c)
        };
        let isGrow = c -> match styleW(c)#width {
            case Size.Grow(_) => definite and Arrange.isLaidW(c)
            case _ => false
        };
        let fixedSum = List.foldLeft((a, c) -> if (isGrow(c)) a else a + want(c), 0.0, cs);
        let growMin = List.foldLeft((a, c) -> if (isGrow(c)) a + Arrange.minW(c) else a, 0.0, cs);
        let fixedSizes =
            if (fixedSum + growMin - room <= 0.0) List.map(want, cs)
            else {
                let shrinkable = List.map(c -> {
                    let w = want(c);
                    if (isGrow(c)) { weight = 0.0, lo = 0.0, hi = 0.0 }
                    else { weight = 1.0, lo = Float64.min(w, Arrange.minW(c)), hi = w }
                }, cs);
                let kept = Arrange.distribute(Float64.max(0.0, room - growMin), shrinkable);
                // 最小の幅でも入らない行は、字を持つ子をさらに狭める（字の方が縮む）。
                if (Arrange.sumOf(x -> x, kept) <= Float64.max(0.0, room - growMin) + 0.5) kept
                else Arrange.distribute(Float64.max(0.0, room - growMin), List.zip(cs, shrinkable) |> List.map(p -> {
                    let (c, item) = p;
                    let Widths.Widths(info, _, _, _, _) = c;
                    if (info#holdsText and item#weight > 0.0) { weight = item#hi, lo = item#lo / 2.0 | item } else item
                }))
            };
        let used = List.zip(cs, fixedSizes) |> List.foldLeft((a, p) -> if (isGrow(fst(p))) a else a + snd(p), 0.0);
        let grows = cs |> List.filter(isGrow) |> List.map(c -> {
            let weight = match styleW(c)#width { case Size.Grow(g) => g case _ => 0.0 };
            { weight = weight, lo = Float64.max(styleW(c)#minW, Arrange.minW(c)), hi = styleW(c)#maxW }
        });
        let shares = if (List.isEmpty(grows)) Nil else Arrange.distribute(Float64.max(0.0, room - used), grows);
        let definiteOf = c -> match styleW(c)#width {
            case Size.Px(_) => true
            case Size.Percent(_) => definite
            case _ => false
        };
        let (_, out) = List.foldLeft((acc, p) -> {
            let (rest, done) = acc;
            let (c, f) = p;
            if (isGrow(c)) match rest {
                case s :: more => (more, (s, true) :: done)
                case Nil => (Nil, (f, true) :: done)
            }
            else (rest, (f, definiteOf(c)) :: done)
        }, (shares, Nil), List.zip(cs, fixedSizes));
        List.reverse(out)

    pub def placeRow(env: Env, info: Info[msg], flow: RowFlow, x: Float64, y: Float64, w: Float64, h: Float64,
                 definiteH: Bool, definiteW: Bool, cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] = match flow {
        case RowFlow.Line =>
            let total = Arrange.sumOf(Arrange.widthH, cs) + Arrange.gapsOf(info#gap, Arrange.isLaidH, cs);
            let checked = Arrange.Checks.checkRoom(info, total - w, Arrange.maxOf(c -> Arrange.heightIn(selfAlign(info, c), h, definiteH, c), cs) - h, a);
            let (lead, gap) = Arrange.justified(info, info#justify, w - total, List.count(Arrange.isLaidH, cs));
            placeLine(env, info, x + lead, y, h, definiteH, c -> Arrange.widthH(c) + gap, cs, checked)
        case RowFlow.Wrap => placeWrap(env, info, x, y, w, h, definiteW, cs, a)
        case RowFlow.Overlap => placeOverlap(env, info, x, y, w, h, definiteH, cs, a)
    }

    def selfAlign(info: Info[msg], c: Sized[msg]): Align = Option.getWithDefault(info#align, Arrange.alignSelfOf(Arrange.styleH(c)))

    /// 左から advance ずつ送って置く。
    def placeLine(env: Env, info: Info[msg], x: Float64, y: Float64, h: Float64, definiteH: Bool,
                  advance: Sized[msg] -> Float64, cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        // 字の組は、余った高さの中央に置いてベースラインでそろえる。字でない子は縦の中央。
        let (above, below) = Arrange.textExtent(cs);
        let base = Float64.max(0.0, (h - above - below) / 2.0) + above;
        let (_, out) = List.foldLeft((state, c) -> {
            let (cx, acc) = state;
            let style = Arrange.styleH(c);
            let align = selfAlign(info, c);
            let isLine = match c { case Sized.Sized(i, _, _) => match i#kind { case Kind.Divider => true case _ => false } };
            let ch = if (isLine) h else Arrange.heightIn(align, h, definiteH, c);
            let definite = Arrange.isDefiniteHeight(align, definiteH, style) or Arrange.isCutByParent(definiteH, h, c);
            let dy =
                if (align != Align.Baseline) Arrange.offsetIn(align, h, ch)
                else if (isBaselined(c)) base - Arrange.baselineOfSized(c)
                else Arrange.offsetIn(Align.Center, h, ch);
            let placed = Arrange.place(env, cx, y + dy, ch, definite, c, Arrange.Checks.checkPlacement(info#kind, c, acc));
            (if (Arrange.isLaidH(c)) cx + advance(c) else cx, placed)
        }, (x, a), cs);
        out

    def placeWrap(env: Env, info: Info[msg], x: Float64, y: Float64, w: Float64, h: Float64, definiteW: Bool,
                  cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let lines = linesOf(info, w, definiteW, cs) |> List.map(line -> (line, lineOf(info#align, line)#height));
        let spacing = lineGapOf(info, env#inputs#metrics);
        let count = List.length(lines);
        let total = Arrange.sumOf(snd, lines) + spacing * Int32.toFloat64(Int32.max(0, count - 1));
        let widest = Arrange.maxOf(Arrange.widthH, cs);
        let checked = Arrange.Checks.checkRoom(info, widest - w, total - h, a);
        let (_, _, out) = List.foldLeft((state, p) -> {
            let (cy, i, acc) = state;
            let (line, lineH) = p;
            let used = Arrange.sumOf(Arrange.widthH, line) + Arrange.gapsOf(info#gap, Arrange.isLaidH, line);
            // 最後の行を両端へ広げると、少ない子が左右に離れる。
            let justify =
                if (i == count - 1 and info#justify == Justify.SpaceBetween) Justify.Start else info#justify;
            let (lead, gap) = Arrange.justified(info, justify, w - used, List.count(Arrange.isLaidH, line));
            let placed = placeLine(env, info, x + lead, cy, lineH, true, c -> Arrange.widthH(c) + gap, line, acc);
            (cy + lineH + spacing, i + 1, placed)
        }, (y, 0, checked), lines);
        out

    def placeOverlap(env: Env, info: Info[msg], x: Float64, y: Float64, w: Float64, h: Float64, definiteH: Bool,
                     cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let total = Arrange.sumOf(Arrange.widthH, cs) + Arrange.gapsOf(info#gap, Arrange.isLaidH, cs);
        let count = List.count(Arrange.isLaidH, cs);
        let isSqueezed = total > w + 0.001 and count > 1;
        let last = List.foldLeft((acc, c) -> if (Arrange.isLaidH(c)) Arrange.widthH(c) else acc, 0.0, cs);
        let step = if (isSqueezed) Float64.max(0.0, (w - last) / Int32.toFloat64(count - 1)) else 0.0;
        let tallest = Arrange.maxOf(c -> Arrange.heightIn(selfAlign(info, c), h, definiteH, c), cs);
        let checked = Arrange.Checks.checkRoom(info, Arrange.maxOf(Arrange.widthH, cs) - w, tallest - h, a);
        let narrow =
            if (isSqueezed and step < Arrange.targetOf(env) - 0.001) Arrange.Checks.warn(UiIssue.SmallTarget(Arrange.keyOf(info)), checked)
            else checked;
        let (lead, gap) = Arrange.justified(info, info#justify, w - total, count);
        let advance = c -> if (isSqueezed) Float64.min(Arrange.widthH(c) + info#gap, step) else Arrange.widthH(c) + gap;
        placeLine(env, info, x + lead, y, h, definiteH, advance, cs, narrow)
}
