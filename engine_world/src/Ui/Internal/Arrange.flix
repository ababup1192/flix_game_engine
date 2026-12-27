// 部品の木を矩形にする。幅を下から → 上から → 高さを下から → 上からの 4 回で、どれもノードの数に比例する。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Arrange {

    use Ui.{Align, Gap, Justify, Key, Kind, RowFlow, Size, Style, Surface, Track}
    use Ui.NodeValue
    use Ui.Internal.Arrange.Rows
    use Ui.Internal.Look
    use Ui.Internal.TextWrap
    use Ui.Internal.Tracks
    use Ui.Internal.Tracks.Cell
    use Ui.Internal.Arrange.Checks.{emit, checkCardName, checkColumns, checkPlacement, checkRoom, checkText, checkTight, kindOfIssue, missingFrom, warn}
    use Ui.Internal.Arrange.Columns
    use Ui.Internal.Typeset
    use Ui.Internal.Typeset.Ground
    use UiCheck.{Axis, UiIssue}

    /// 並びに効く値の全部。これが同じで木の並びも同じなら、並べ直さない。
    pub type alias Inputs = {
        viewport = Vec2.Vec2, insets = Ui.Insets, sizeClass = Display.SizeClass, metrics = UiTheme.Metrics,
        fonts = Int64, scroll = Map[Key, Float64], measures = Typeset.Measures
    }

    /// list の行を切り抜く矩形と、入りきらない時のスクロールの印（溝とつまみ）。
    pub type alias ListView = { clip = Rect2.Rect2, drawClip = Rect2.Rect2, bar = Option[(Rect2.Rect2, Rect2.Rect2)] }

    /// Fixed = 中身が何でも大きさが変わらないので、中の変化はこの下だけ並べ直せる。
    pub enum Sizing with Eq {
        case Fixed
        case ByContent
    }

    /// 親の面が直下の部品へくれた空き。written は面に書いた Ui.gap・boxed は withBox の空き。
    pub type alias Given = { written = Option[Gap], boxed = Option[Gap] }

    /// 置いた時の条件。部品 1 つだけを測り直す・下だけ並べ直す時に使う。pref・least は望む幅と最小の幅。
    /// natural は中身が望んだ高さと基準の線・ground は字の下が面か。
    pub type alias Spot = {
        x = Float64, y = Float64, height = Float64, width = Float64, definiteH = Bool, definite = Bool,
        tracks = List[Track], pref = Float64, least = Float64, key = Option[Key], sizing = Sizing,
        natural = (Float64, Float64), ground = Ground, seen = Typeset.Sides, reach = Typeset.Sides,
        given = Given, textAlign = Option[Ui.TextAlign], isFramed = Bool
    }

    /// lines = 字の部品の出す行・text = 字の置き方。first・last = list の見える行の範囲（last は含まない）。
    pub type alias Box = {
        rect = Rect2.Rect2, lines = List[String], text = Option[Typeset.Layout], first = Int32, last = Int32, view = Option[ListView], spot = Spot
    }

    /// boxes は木を手前から順にたどった順（子は親のすぐ後ろ。list の子は見える行）。
    pub type alias Arranged = { boxes = Vector[Box], rects = Map[Key, Rect2.Rect2], issues = List[UiIssue] }

    pub type alias Pad = { left = Float64, top = Float64, right = Float64, bottom = Float64 }

    type alias Slot = { x = Float64, y = Float64, width = Float64, height = Float64 }

    pub type alias Item = { weight = Float64, lo = Float64, hi = Float64 }

    /// 並べた後に掛ける動き。center は部品の矩形の中心・turns は回転数（正で時計回り）。
    pub type alias Pose = { center = Vec2.Vec2, offset = Vec2.Vec2, turns = Float64, scale = Float64, opacity = Float64 }

    /// wrapRow の 1 行・行の中の字と全体の高さ。baseline は行の上端から。
    type alias Line = { height = Float64, least = Float64, baseline = Float64 }

    /// seen は字がはみ出してよい範囲（画面。list の行の中は左右が list の切り抜き）。
    pub type alias Env = {
        inputs = Inputs, fonts = UiFonts.Fonts, ground = Ground, seen = Typeset.Sides,
        textAlign = Option[Ui.TextAlign], isFramed = Bool, given = Given
    }

    type alias Trail = List[(String, Int32)]

    pub type alias Info[msg] = {
        kind = Kind[msg], style = Style, pad = Pad, gap = Float64, align = Align, justify = Justify, trail = Trail,
        cells = List[Cell], ground = Ground, holdsText = Bool, textAlign = Option[Ui.TextAlign], isFramed = Bool, given = Given,
        reach = Typeset.Sides
    }

    enum Widths[msg] {
        /// 望む幅・最小の幅・これより狭いと字が入らない幅。
        case Widths(Info[msg], Float64, Float64, Float64, List[Widths[msg]])
    }

    type alias Heights = {
        width = Float64, needed = Float64, pref = Float64, least = Float64, baseline = Float64, lines = List[String],
        definite = Bool, tracks = List[Track], prefW = Float64, leastW = Float64, sizing = Sizing, floor = Float64
    }

    pub enum Sized[msg] {
        case Sized(Info[msg], Heights, List[Sized[msg]])
    }

    /// rows = list の rowAt が返した行（呼んだ順の逆）。
    pub type alias Placing[msg] = {
        boxes = List[Box], rects = Map[Key, Rect2.Rect2], issues = List[UiIssue],
        missing = Set[String], lowest = Float64, rows = List[Ui.Node[msg]]
    }

    // ---- 値の読み方 ----

    /// list の行の高さ。指定が無ければ本文 1 行に上下の余白を足した物。
    pub def rowHeightOf(spec: Ui.ListSpec[msg], m: UiTheme.Metrics): Float64 =
        Option.getWithDefault(m#body#size * m#body#lineHeight + m#medium * 2.0, spec#rowHeight)

    pub def gapOf(g: Gap, m: UiTheme.Metrics): Float64 = match g {
        case Gap.None => 0.0
        case Gap.Small => m#small
        case Gap.Medium => m#medium
        case Gap.Large => m#large
        case Gap.Px(v) => Float64.max(0.0, v)
    }

    def evenPad(v: Float64): Pad = { left = v, top = v, right = v, bottom = v }

    /// ノードの内側の余白。screen は端から 5% と安全領域の大きい方を足す。
    pub def padOf(kind: Kind[msg], style: Style, inputs: Inputs): Pad =
        let fallback = match kind {
            case Kind.Panel(_) => match boxOf(style, inputs#measures) {
                case Some((padding, _)) => padding
                case None => Gap.Medium
            }
            case _ => Gap.None
        };
        let base = sidesOf(style, fallback, inputs#metrics);
        match kind {
            case Kind.Screen =>
                let sx = inputs#viewport#x * 0.05;
                let sy = inputs#viewport#y * 0.05;
                let i = inputs#insets;
                { left = base#left + Float64.max(sx, i#left), top = base#top + Float64.max(sy, i#top),
                  right = base#right + Float64.max(sx, i#right), bottom = base#bottom + Float64.max(sy, i#bottom) }
            case _ => base
        }

    /// 部品に書いた余白。書いていなければ四辺とも fallback。
    pub def sidesOf(style: Style, fallback: Gap, m: UiTheme.Metrics): Pad =
        let px = g -> gapOf(g, m);
        match extraOf(style)#sides {
            case Some(s) => { left = px(s#left), top = px(s#top), right = px(s#right), bottom = px(s#bottom) }
            case None => evenPad(px(Option.getWithDefault(fallback, style#padding)))
        }

    /// 名前つきの面の (余白, 直下の空き)。
    pub def boxOf(style: Style, measures: Typeset.Measures): Option[(Gap, Gap)] =
        match style#variant {
            case Ui.Variant.Custom(name) => Map.get(name, measures#panelBoxes)
            case _ => None
        }

    def nothingGiven(): Given = { written = None, boxed = None }

    /// 面が直下の部品へくれる空き。カードでも withBox の面でもなければ何もくれない。
    def givenBy(style: Style, measures: Typeset.Measures): Given =
        let box = boxOf(style, measures);
        let isCard = match style#extra {
            case Some(x) => x#isCard
            case None => false
        };
        if (isCard or Option.nonEmpty(box)) { written = style#gap, boxed = Option.map(snd, box) }
        else nothingGiven()

    /// 空きを書いていない並びへ、外の面の空きを当てた部品。
    def spaced(given: Given, n: Ui.Node[msg]): Ui.Node[msg] =
        let NodeValue.NodeValue(kind, style, msg, children) = n;
        let either = match given#written {
            case None => given#boxed
            case Some(_) => given#written
        };
        let gap = match kind {
            case Kind.Row(_) => either
            case Kind.Column => either
            case Kind.Grid(_, _) => either
            // list の行の間は、面の箱でなくテーマの listGap が持つ。
            case Kind.ListView(_) => given#written
            case _ => None
        };
        if (Option.isEmpty(style#gap) and Option.nonEmpty(gap))
            NodeValue.NodeValue(kind, {gap = gap | style}, msg, children)
        else n

    /// 線が出る面（枠の線があるか、押せる）。
    def isLinedPanel(surface: Surface, isPressable: Bool, measures: Typeset.Measures): Bool =
        let f = Map.getWithDefault(surface, Typeset.evenSides(0.0), measures#frames);
        isPressable or f#left > 0.0 or f#top > 0.0 or f#right > 0.0 or f#bottom > 0.0

    /// 面の余白は、枠の太さの内側に指定の余白を取る。字を持つ面は、指定が狭くても字と線の間（押せる面は選択の印の太さも）を空ける。
    /// reach は中の字の影と縁がまだ余白に収まっていない幅。枠の線がある辺は、その分も空ける。
    def framedPad(surface: Surface, base: Pad, holdsText: Bool, isPressable: Bool, reach: Typeset.Sides,
                  measures: Typeset.Measures): Pad =
        let frame = Map.getWithDefault(surface, Typeset.evenSides(0.0), measures#frames);
        let mark = if (isPressable) Ui.Internal.Paint.markLimit() else 0.0;
        let clearance = Typeset.clearanceOf(measures#baseHeight) + mark;
        // 押せる面は枠の線が無くても、内側に選択の印の線が出る。
        let least = (line, spread) -> {
            let framed = if (line > 0.0 or isPressable) spread else 0.0;
            if (holdsText or framed > 0.0) clearance + framed else 0.0
        };
        { left = frame#left + Float64.max(base#left, least(frame#left, reach#left)),
          top = frame#top + Float64.max(base#top, least(frame#top, reach#top)),
          right = frame#right + Float64.max(base#right, least(frame#right, reach#right)),
          bottom = frame#bottom + Float64.max(base#bottom, least(frame#bottom, reach#bottom)) }

    /// 部品の外側でまだ空けたい幅。余白の分は減り、枠の線がある辺はその面が空け終えている。
    def reachBeyond(kind: Kind[msg], isPressable: Bool, pad: Pad, reach: Typeset.Sides,
                    measures: Typeset.Measures): Typeset.Sides =
        let frame = match kind {
            case Kind.Panel(surface) => Map.getWithDefault(surface, Typeset.evenSides(0.0), measures#frames)
            case _ => Typeset.evenSides(0.0)
        };
        let isLined = isPressable and (match kind { case Kind.Panel(_) => true case _ => false });
        let left = (line, spread, inside) -> if (line > 0.0 or isLined) 0.0 else Float64.max(0.0, spread - inside);
        { left = left(frame#left, reach#left, pad#left), top = left(frame#top, reach#top, pad#top),
          right = left(frame#right, reach#right, pad#right), bottom = left(frame#bottom, reach#bottom, pad#bottom) }

    def widest(a: Typeset.Sides, b: Typeset.Sides): Typeset.Sides =
        { left = Float64.max(a#left, b#left), top = Float64.max(a#top, b#top),
          right = Float64.max(a#right, b#right), bottom = Float64.max(a#bottom, b#bottom) }

    def spacingOf(kind: Kind[msg], style: Style, m: UiTheme.Metrics): Float64 =
        match style#gap {
            case Some(g) => gapOf(g, m)
            case None => match kind {
                case Kind.Row(_) => m#small
                case Kind.Column => m#small
                case Kind.Grid(_, _) => m#small
                case Kind.Screen => m#medium
                case Kind.ListView(_) => m#listGap
                case _ => 0.0
            }
        }

    def justifyOf(kind: Kind[msg], style: Style): Justify =
        match (style#justify, kind) {
            case (Some(j), _) => j
            case (None, Kind.Panel(Surface.Item)) => Justify.Center
            case (None, Kind.Panel(Surface.Button)) => Justify.Center
            case _ => Justify.Start
        }

    def isNothing(kind: Kind[msg]): Bool = match kind {
        case Kind.Nothing => true
        case _ => false
    }

    def isText(kind: Kind[msg]): Bool = match kind {
        case Kind.Text(_) => true
        case _ => false
    }

    def alignOf(kind: Kind[msg], style: Style, children: List[Ui.Node[msg]]): Align =
        match style#align {
            case Some(a) => a
            case None => match kind {
                case Kind.Column => Align.Stretch
                case Kind.Panel(_) => Align.Stretch
                case Kind.Grid(_, _) => Align.Stretch
                case Kind.Screen => Align.Stretch
                case Kind.Row(_) =>
                    let hasText = List.exists(n -> { let NodeValue.NodeValue(k, _, _, _) = n; isText(k) }, children);
                    if (hasText) Align.Baseline else Align.Center
                case _ => Align.Start
            }
        }

    def nameOf(kind: Kind[msg]): String = match kind {
        case Kind.Row(_) => "row"
        case Kind.Column => "column"
        case Kind.Stack => "stack"
        case Kind.Grid(_, _) => "grid"
        case Kind.Screen => "screen"
        case Kind.Spacer => "spacer"
        case Kind.Divider => "divider"
        case Kind.Nothing => "none"
        case Kind.Text(_) => "text"
        case Kind.Panel(_) => "panel"
        case Kind.Progress(_) => "progressBar"
        case Kind.Canvas(_, _) => "canvas"
        case Kind.Image(_, _) => "image"
        case Kind.ListView(_) => "list"
    }

    pub def keyOf(info: Info[msg]): Key = match info#style#key {
        case Some(k) => k
        case None =>
            if (List.isEmpty(info#trail)) Key.Name("画面の根")
            else Key.Name(info#trail |> List.reverse |> List.map(t -> "${fst(t)} の ${snd(t)} 番目") |> List.join(" / "))
    }

    pub def clamp(v: Float64, lo: Float64, hi: Float64): Float64 = Float64.max(lo, Float64.min(v, hi))

    // ---- 配り方 ----

    /// 合計が total になる u を選び、各項目を clamp(weight * u, lo, hi) にする（lo が hi に勝つ）。
    pub def distribute(total: Float64, items: List[Item]): List[Float64] =
        let at = u -> List.map(i -> clamp(i#weight * u, i#lo, i#hi), items);
        let sumAt = u -> List.foldLeft((a, i) -> a + clamp(i#weight * u, i#lo, i#hi), 0.0, items);
        let points = items |> List.flatMap(i ->
            if (i#weight <= 0.0) Nil else (i#lo / i#weight) :: (Float64.max(i#lo, i#hi) / i#weight) :: Nil) |> Sort.sortStable;
        at(unitFor(total, sumAt, List.toVector(points)))

    /// sumAt は折れ点の間で直線なので、二分探索で区間を決めて直線として解く。
    def unitFor(total: Float64, sumAt: Float64 -> Float64, ps: Vector[Float64]): Float64 =
        let n = Vector.length(ps);
        if (n == 0) 0.0
        else {
            let i = firstReaching(total, sumAt, ps, 0, n);
            if (i == 0) Vector.get(0, ps)
            else if (i == n) Vector.get(n - 1, ps)
            else {
                let a = Vector.get(i - 1, ps);
                let b = Vector.get(i, ps);
                let fa = sumAt(a);
                let fb = sumAt(b);
                if (fb == fa) b else a + (b - a) * (total - fa) / (fb - fa)
            }
        }

    def firstReaching(total: Float64, sumAt: Float64 -> Float64, ps: Vector[Float64], lo: Int32, hi: Int32): Int32 =
        if (lo >= hi) lo
        else {
            let mid = (lo + hi) / 2;
            if (sumAt(Vector.get(mid, ps)) >= total) firstReaching(total, sumAt, ps, lo, mid)
            else firstReaching(total, sumAt, ps, mid + 1, hi)
        }

    // ---- 1 回目: 幅を下から ----

    /// row の中の棒は、幅の指定が無ければテーマの棒の幅。
    def filledBar(barWidth: Float64, n: Ui.Node[msg]): Ui.Node[msg] =
        let NodeValue.NodeValue(kind, style, msg, children) = n;
        match (kind, style#width) {
            case (Kind.Progress(_), Size.Fit) => NodeValue.NodeValue(kind, {width = Size.Px(barWidth) | style}, msg, children)
            case _ => n
        }

    /// p を pivot の周りに turns だけ回した点。
    pub def turnedPoint(turns: Float64, pivot: Vec2.Vec2, p: Vec2.Vec2): Vec2.Vec2 =
        match Render.rotated(turns, Vec2.sub(p, pivot) :: Nil) {
            case q :: _ => Vec2.add(pivot, q)
            case Nil => p
        }

    pub def extraOf(style: Style): Ui.Extra = match style#extra {
        case Some(x) => x
        case None => { lineGap = None, alignSelf = None, aspect = None, zIndex = 0, transform = None, fan = None, sides = None, textAlign = None, isCard = false,
                  presence = None, motion = None, clock = None }
    }

    /// WhyNot: 欄 1 つを読むのに extraOf を使わない — 指定の無い部品でも毎回 record を作る。
    pub def aspectOf(style: Style): Option[Float64] = match style#extra {
        case Some(x) => x#aspect
        case None => None
    }

    pub def alignSelfOf(style: Style): Option[Ui.Align] = match style#extra {
        case Some(x) => x#alignSelf
        case None => None
    }

    pub def zIndexOf(style: Style): Int32 = match style#extra {
        case Some(x) => x#zIndex
        case None => 0
    }

    pub def fanOf(style: Style): Option[Ui.FanSpec] = match style#extra {
        case Some(x) => x#fan
        case None => None
    }

    /// transform と扇を合わせた動き。fan は overlapRow の子にだけ効く。
    pub def poseOf(style: Style, rect: Rect2.Rect2, isInOverlap: Bool): Option[Pose] =
        let transform = match style#extra {
            case Some(x) => x#transform
            case None => None
        };
        let fan = if (isInOverlap) fanOf(style) else None;
        if (Option.isEmpty(transform) and Option.isEmpty(fan)) None
        else {
            let base = match transform {
                case Some(t) => { offset = t#offset, turns = t#rotate, scale = t#scale, opacity = t#opacity }
                case None => { offset = { x = 0.0, y = 0.0 }, turns = 0.0, scale = 1.0, opacity = 1.0 }
            };
            let (dy, turns) = match fan {
                case None => (0.0, 0.0)
                case Some(f) =>
                    // 扇の中の位置。左端が -0.5・右端が 0.5。
                    let at =
                        if (f#count <= 1) 0.0
                        else Int32.toFloat64(f#index) / Int32.toFloat64(f#count - 1) - 0.5;
                    (f#arc * 4.0 * at * at - Float64.min(f#lift, rect#size#y), f#tilt * 2.0 * at / 360.0)
            };
            Some({ center = { x = rect#position#x + rect#size#x / 2.0, y = rect#position#y + rect#size#y / 2.0 },
                   offset = { x = base#offset#x, y = base#offset#y + dy },
                   turns = base#turns + turns, scale = base#scale, opacity = base#opacity })
        }

    def validRatio(style: Style): Option[Float64] = Option.filter(r -> r > 0.0, aspectOf(style))

    /// 固定の高さと比から幅が決まる（親の幅へは伸ばさない）。
    def isWidthFromHeight(style: Style): Bool = match (style#width, style#height) {
        case (Size.Fit, Size.Px(_)) => Option.nonEmpty(validRatio(style))
        case _ => false
    }

    /// 親の中の子の左右のそろえ。stack と grid は anchor、縦に並べる親は alignSelf。
    def hAlignOf(kind: Kind[msg], parent: Align, style: Style): Align = match kind {
        case Kind.Stack => anchorOr(parent, style, fst)
        case Kind.Grid(_, _) => anchorOr(parent, style, fst)
        case Kind.Column => Option.getWithDefault(parent, alignSelfOf(style))
        case Kind.Screen => Option.getWithDefault(parent, alignSelfOf(style))
        case Kind.Panel(_) => Option.getWithDefault(parent, alignSelfOf(style))
        case _ => parent
    }

    // WhyNot: 伸ばす親の中の比のある部品は、anchor で中身の大きさへ縮めない — anchor は内側に収めた後の置き場所。
    def anchorOr(parent: Align, style: Style, side: ((Align, Align)) -> Align): Align = match style#anchor {
        case Some(p) if Option.isEmpty(aspectOf(style)) or parent != Align.Stretch => side(p)
        case _ => parent
    }

    def widthsOf(env: Env, trail: Trail, n: Ui.Node[msg]): Widths[msg] =
        let NodeValue.NodeValue(kind, style, msg, children) = spaced(env#given, n);
        let m = env#inputs#metrics;
        let shaped = match kind {
            case Kind.Row(_) => List.map(filledBar(m#barWidth), children)
            case _ => children
        };
        let textAlign = match style#extra {
            case Some(x) if Option.nonEmpty(x#textAlign) => x#textAlign
            case _ => env#textAlign
        };
        let inner = match kind {
            case Kind.Panel(surface) =>
                {ground = Ground.Panel(surface), textAlign = textAlign, given = givenBy(style, env#inputs#measures),
                 isFramed = env#isFramed or isLinedPanel(surface, Option.nonEmpty(msg), env#inputs#measures) | env}
            case _ => {textAlign = textAlign, given = nothingGiven() | env}
        };
        let cs = widthsAll(inner, nameOf(kind), trail, 1, shaped, Nil);
        let holdsText = isText(kind) or List.exists(c -> { let Widths.Widths(i, _, _, _, _) = c; i#holdsText }, cs);
        let base = padOf(kind, style, env#inputs);
        let reach = match kind {
            case Kind.Text(spec) =>
                let s = Typeset.prepared(env#inputs#measures, spec);
                Typeset.reachOfText(env#inputs#measures, s, env#ground)
            // 行は見える分しか作らないので、先頭の行で代える。
            case Kind.ListView(spec) if spec#count > 0 =>
                let Widths.Widths(row, _, _, _, _) = widthsOf(inner, ("list", 1) :: trail, spec#rowAt(0));
                row#reach
            case _ => List.foldLeft((acc, c) -> {
                let Widths.Widths(i, _, _, _, _) = c;
                widest(acc, i#reach)
            }, Typeset.evenSides(0.0), cs)
        };
        let pad = match kind {
            case Kind.Panel(surface) =>
                framedPad(surface, base, holdsText, Option.nonEmpty(msg), reach, env#inputs#measures)
            case _ => base
        };
        let aligned = match kind {
            case Kind.Text(spec) => Kind.Text(Typeset.alignedBy(textAlign, spec))
            case _ => kind
        };
        let info = { kind = aligned, textAlign = textAlign, isFramed = env#isFramed, given = env#given, style = style, pad = pad, gap = spacingOf(kind, style, m),
                     align = alignOf(kind, style, children), justify = justifyOf(kind, style), trail = trail,
                     cells = cellsOf(kind, children), ground = env#ground, holdsText = holdsText,
                     reach = match kind {
                         case Kind.ListView(_) => reach
                         case _ => reachBeyond(kind, Option.nonEmpty(msg), pad, reach, env#inputs#measures)
                     } };
        let inset = pad#left + pad#right;
        let (pref, least) = match kind {
            case Kind.Nothing => (0.0, 0.0)
            case Kind.Text(spec) =>
                let s = Typeset.prepared(env#inputs#measures, spec);
                let (full, narrow) = Typeset.widthsFor(env#inputs#measures, env#fonts, s);
                (full + inset, narrow + inset)
            case Kind.Canvas(_, size) => (size#x + inset, size#x + inset)
            case Kind.Image(_, size) => (size#x + inset, size#x + inset)
            case Kind.ListView(_) => (0.0, 0.0)
            case Kind.Spacer => (0.0, 0.0)
            case Kind.Divider => (2.0, 2.0)
            case Kind.Progress(_) => let w = m#body#size * 6.0 + inset; (w, w)
            case Kind.Row(flow) =>
                let line = f -> sumOf(f, cs) + gapsOf(info#gap, isLaidW, cs) + inset;
                // 折り返す・重ねる並びは、一番広い子が入る幅まで縮められる。
                match flow {
                    case RowFlow.Line => (line(prefW), line(minW))
                    case RowFlow.Wrap => (line(prefW), maxOf(minW, cs) + inset)
                    case RowFlow.Overlap => (line(prefW), maxOf(minW, cs) + inset)
                }
            case Kind.Grid(columns, _) =>
                let tracks = columnTracks(columns);
                let digit = digitWidth(env);
                let wide = f -> naturalWidth(tracks, info#cells, List.map(f, cs), info#gap, digit);
                (wide(prefW) + inset, wide(minW) + inset)
            case Kind.Column => (maxOf(prefW, cs) + inset, maxOf(minW, cs) + inset)
            case Kind.Stack => (maxOf(prefW, cs) + inset, maxOf(minW, cs) + inset)
            case Kind.Screen => (maxOf(prefW, cs) + inset, maxOf(minW, cs) + inset)
            case Kind.Panel(_) => (maxOf(prefW, cs) + inset, maxOf(minW, cs) + inset)
        };
        let (p, least2) = match (kind, style#width) {
            case (Kind.Nothing, _) => (0.0, 0.0)
            case (_, Size.Px(v)) => let f = clamp(v, style#minW, style#maxW); (f, f)
            case _ => (clamp(pref, style#minW, style#maxW), clamp(least, style#minW, style#maxW))
        };
        match (validRatio(style), style#width, style#height) {
            case (Some(r), Size.Fit, Size.Px(h)) =>
                let w = clamp(clamp(h, style#minH, style#maxH) * r, style#minW, style#maxW);
                Widths.Widths(info, w, w, least, cs)
            case _ => Widths.Widths(info, p, least2, least, cs)
        }

    def cellsOf(kind: Kind[msg], children: List[Ui.Node[msg]]): List[Cell] = match kind {
        case Kind.Grid(columns, _) =>
            let spans = List.map(n -> {
                let NodeValue.NodeValue(k, style, _, _) = n;
                if (isNothing(k)) None else Some(style#span)
            }, children);
            Tracks.placed(Vector.length(columnTracks(columns)), spans)
        case _ => Nil
    }

    def columnTracks(columns: List[Track]): Vector[Track] =
        if (List.isEmpty(columns)) Vector#{Track.Grow(1.0)} else List.toVector(columns)

    /// rows で指定した本に、子が使う行の残りを Fit で足す。
    def rowTracks(rows: List[Track], cells: List[Cell]): Vector[Track] =
        let used = List.foldLeft((a, c) -> Int32.max(a, c#row + c#rows), 0, cells);
        let given = List.map(t -> match t {
            case Track.Digits(_) => Track.Fit
            case _ => t
        }, rows);
        List.toVector(List.append(given, List.repeat(Int32.max(0, used - List.length(rows)), Track.Fit)))

    def colWants(cells: List[Cell], sizes: List[Float64]): List[(Int32, Int32, Float64)] =
        List.zip(cells, sizes) |> List.filterMap(p -> {
            let (c, size) = p;
            if (c#cols == 0) None else Some((c#col, c#cols, size))
        })

    def rowWants(cells: List[Cell], sizes: List[Float64]): List[(Int32, Int32, Float64)] =
        List.zip(cells, sizes) |> List.filterMap(p -> {
            let (c, size) = p;
            if (c#cols == 0) None else Some((c#row, c#rows, size))
        })

    def naturalWidth(tracks: Vector[Track], cells: List[Cell], sizes: List[Float64], gap: Float64, digit: Float64): Float64 =
        let each = Tracks.natural(tracks, colWants(cells, sizes), gap, digit);
        Vector.foldLeft((a, x) -> a + x, 0.0, each) + gap * Int32.toFloat64(Int32.max(0, Vector.length(each) - 1))

    def digitWidth(env: Env): Float64 =
        Look.measureOf(Ui.Role.Numeric, env#inputs#metrics#numeric, env#fonts)("0", 0, 1)

    /// 列の幅。
    def solvedColumns(env: Env, info: Info[msg], columns: List[Track], inner: Float64, cs: List[Widths[msg]]): Vector[Float64] =
        let tracks = columnTracks(columns);
        let digit = digitWidth(env);
        let fit = Tracks.fitted(tracks, colWants(info#cells, List.map(prefW, cs)), info#gap, digit);
        Tracks.solved(tracks, fit, inner - info#gap * Int32.toFloat64(Vector.length(tracks) - 1), digit)

    /// start 本目から count 本ぶんの大きさ（間の gap を含む）。sums は Tracks.sumsOf。
    def cellSpan(sums: Vector[Float64], start: Int32, count: Int32, gap: Float64): Float64 =
        Float64.max(0.0, Tracks.between(sums, start, count) + gap * Int32.toFloat64(count - 1))

    def styleW(n: Widths[msg]): Style = let Widths.Widths(i, _, _, _, _) = n; i#style

    def widthsAll(env: Env, parent: String, trail: Trail, i: Int32, children: List[Ui.Node[msg]], acc: List[Widths[msg]]): List[Widths[msg]] =
        match children {
            case Nil => List.reverse(acc)
            case c :: rest =>
                widthsAll(env, parent, trail, i + 1, rest, widthsOf(env, (parent, i) :: trail, c) :: acc)
        }

    def prefW(n: Widths[msg]): Float64 = let Widths.Widths(_, p, _, _, _) = n; p
    def wantW(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#prefW
    def minW(n: Widths[msg]): Float64 = let Widths.Widths(_, _, m, _, _) = n; m
    def isLaidW(n: Widths[msg]): Bool = let Widths.Widths(i, _, _, _, _) = n; not isNothing(i#kind)
    pub def isLaidH(n: Sized[msg]): Bool = let Sized.Sized(i, _, _) = n; not isNothing(i#kind)
    pub def maxOf(f: a -> Float64, xs: List[a]): Float64 = List.foldLeft((acc, x) -> Float64.max(acc, f(x)), 0.0, xs)
    pub def sumOf(f: a -> Float64, xs: List[a]): Float64 = List.foldLeft((acc, x) -> acc + f(x), 0.0, xs)

    /// 並べる子（none を除く）の間の間隔の合計。
    pub def gapsOf(gap: Float64, isLaid: a -> Bool, cs: List[a]): Float64 =
        let n = List.count(isLaid, cs);
        if (n <= 1) 0.0 else gap * Int32.toFloat64(n - 1)

    // ---- 2・3 回目: 幅を上から配り、高さを下から ----

    /// width はこのノードに決まった幅。definite は幅が親か自分の指定で決まっていること。
    /// tracks は親の list・column がそろえる列（row の子へ当てる。面は素通し）。
    def sizedOf(env: Env, width: Float64, definite: Bool, tracks: List[Track], n: Widths[msg]): Sized[msg] =
        let Widths.Widths(info, wantW, minimumW, needed, cs) = n;
        let m = env#inputs#metrics;
        let style = info#style;
        let pad = info#pad;
        let inner = Float64.max(0.0, width - pad#left - pad#right);
        let passed = match info#kind {
            case Kind.Column => fittedTracks(style#tracks, cs)
            case Kind.Panel(_) => tracks
            case _ => Nil
        };
        let hs = match info#kind {
            case Kind.Row(_) =>
                let widths = match info#kind {
                    case Kind.Row(RowFlow.Wrap) => Rows.wrapWidths(info#gap, inner, definite, cs)
                    case Kind.Row(RowFlow.Overlap) => List.map(c -> Rows.ownWidth(inner, definite, c), cs)
                    case _ =>
                        if (not List.isEmpty(tracks) and List.count(isLaidW, cs) == List.length(tracks))
                            trackedWidths(trackWidths(env, tracks, inner - gapsOf(info#gap, isLaidW, cs)), cs, Nil)
                        else Rows.rowWidths(info#gap, inner, definite, cs)
                };
                List.zip(cs, widths) |> List.map(p -> { let (c, (w, d)) = p; sizedOf(env, w, d, Nil, c) })
            case Kind.Grid(columns, _) =>
                let sums = Tracks.sumsOf(solvedColumns(env, info, columns, inner, cs));
                List.zip(cs, info#cells) |> List.map(p -> {
                    let (c, cell) = p;
                    let room = if (cell#cols == 0) 0.0 else cellSpan(sums, cell#col, cell#cols, info#gap);
                    sizedOf(env, childWidth(hAlignOf(info#kind, info#align, styleW(c)), room, true, c), true, Nil, c)
                })
            case _ => List.map(c -> {
                let across = hAlignOf(info#kind, info#align, styleW(c));
                sizedOf(env, childWidth(across, inner, definite, c), isDefiniteChild(across, definite, c), passed, c)
            }, cs)
        };
        let insetY = pad#top + pad#bottom;
        let (content, contentLeast, baseline, lines) = match info#kind {
            case Kind.Nothing => (0.0, 0.0, 0.0, Nil)
            case Kind.Text(spec) =>
                let s = Typeset.prepared(env#inputs#measures, spec);
                let extent = Typeset.extentFor(env#inputs#measures, env#fonts, s, env#seen, inner);
                (extent#height, extent#height, pad#top + extent#baseline, extent#lines)
            case Kind.Canvas(_, size) => (size#y, size#y, pad#top + size#y, Nil)
            case Kind.Image(_, size) => (size#y, size#y, pad#top + size#y, Nil)
            case Kind.ListView(spec) =>
                (Float64.max(0.0, Int32.toFloat64(spec#count) * (rowHeightOf(spec, env#inputs#metrics) + info#gap) - info#gap), 0.0, 0.0, Nil)
            case Kind.Spacer => (0.0, 0.0, 0.0, Nil)
            case Kind.Divider => (2.0, 2.0, 2.0, Nil)
            case Kind.Progress(_) => let h = m#body#size * 0.5; (h, h, pad#top + h, Nil)
            case Kind.Row(flow) =>
                match flow {
                    case RowFlow.Line => Rows.rowExtent(info, pad, hs)
                    case RowFlow.Overlap => Rows.rowExtent(info, pad, hs)
                    case RowFlow.Wrap =>
                        let lines = Rows.linesOf(info, inner, definite, hs) |> List.map(line -> Rows.lineOf(info#align, line));
                        let spaces = Rows.lineGapOf(info, m) * Int32.toFloat64(Int32.max(0, List.length(lines) - 1));
                        let first = match lines { case l :: _ => l#baseline case Nil => 0.0 };
                        (sumOf(l -> l#height, lines) + spaces, sumOf(l -> l#least, lines) + spaces, pad#top + first, Nil)
                }
            case Kind.Stack => (maxOf(prefH, hs), maxOf(leastH, hs), pad#top + firstBaseline(hs), Nil)
            case Kind.Grid(_, rows) =>
                let bands = rowTracks(rows, info#cells);
                let digit = digitWidth(env);
                let tall = f -> {
                    let each = Tracks.natural(bands, rowWants(info#cells, List.map(f, hs)), info#gap, digit);
                    Vector.foldLeft((a, x) -> a + x, 0.0, each) + info#gap * Int32.toFloat64(Int32.max(0, Vector.length(each) - 1))
                };
                let h = tall(prefH);
                (h, h, pad#top + firstBaseline(hs), Nil)
            case Kind.Column => stacked(info, hs)
            case Kind.Screen => stacked(info, hs)
            case Kind.Panel(_) => stacked(info, hs)
        };
        let (pref, least) = match (info#kind, style#height, validRatio(style)) {
            case (Kind.Nothing, _, _) => (0.0, 0.0)
            case (_, Size.Px(v), _) => (clamp(v, style#minH, style#maxH), clamp(v, style#minH, style#maxH))
            case (_, _, Some(r)) => let h = clamp(width / r, style#minH, style#maxH); (h, h)
            case _ => (clamp(content + insetY, style#minH, style#maxH), clamp(contentLeast + insetY, style#minH, style#maxH))
        };
        let sizing = match (style#width, style#height) {
            case (Size.Px(_), Size.Px(_)) if List.isEmpty(tracks) => Sizing.Fixed
            case _ => Sizing.ByContent
        };
        let floor = if (not info#holdsText) pref else Float64.min(pref, Columns.floorOf(env, info, style, inner, insetY, pref, hs));
        Sized.Sized(info, { width = width, needed = needed, pref = pref, least = least, baseline = baseline, lines = lines,
                            definite = definite, tracks = tracks, prefW = wantW, leastW = minimumW, sizing = sizing,
                            floor = floor }, hs)

    def isTextSized(n: Sized[msg]): Bool = let Sized.Sized(i, _, _) = n; isText(i#kind)

    /// 字の子のベースラインより上と下の高さ。
    def textExtent(hs: List[Sized[msg]]): (Float64, Float64) =
        List.foldLeft((acc, c) ->
            if (not Rows.isBaselined(c)) acc
            else (Float64.max(fst(acc), baselineOfSized(c)), Float64.max(snd(acc), prefH(c) - baselineOfSized(c))),
            (0.0, 0.0), hs)

    def trackedWidths(widths: List[Float64], cs: List[Widths[msg]], acc: List[(Float64, Bool)]): List[(Float64, Bool)] =
        match cs {
            case Nil => List.reverse(acc)
            case c :: rest =>
                if (not isLaidW(c)) trackedWidths(widths, rest, (0.0, true) :: acc)
                else match widths {
                    case w :: more => trackedWidths(more, rest, (w, true) :: acc)
                    case Nil => trackedWidths(Nil, rest, (0.0, true) :: acc)
                }
        }

    /// 列を当てる row の子の数（面で包んだ row は中の row）。row でなければ None。
    pub def trackedCount(n: Sized[msg]): Option[Int32] =
        let Sized.Sized(info, _, cs) = n;
        match (info#kind, cs) {
            case (Kind.Row(RowFlow.Line), _) => Some(List.count(isLaidH, cs))
            case (Kind.Panel(_), c :: Nil) => trackedCount(c)
            case _ => None
        }

    def stacked(info: Info[msg], hs: List[Sized[msg]]): (Float64, Float64, Float64, List[String]) =
        let gaps = gapsOf(info#gap, isLaidH, hs);
        (sumOf(prefH, hs) + gaps, sumOf(leastH, hs) + gaps, info#pad#top + firstBaseline(hs), Nil)

    def firstBaseline(hs: List[Sized[msg]]): Float64 = match List.find(isLaidH, hs) {
        case Some(h) => baselineOfSized(h)
        case None => 0.0
    }

    pub def prefH(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#pref
    pub def leastH(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#least
    def widthH(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#width
    def baselineOfSized(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#baseline
    pub def floorH(n: Sized[msg]): Float64 = let Sized.Sized(_, h, _) = n; h#floor
    pub def holdsTextH(n: Sized[msg]): Bool = let Sized.Sized(i, _, _) = n; i#holdsText
    pub def styleH(n: Sized[msg]): Style = let Sized.Sized(i, _, _) = n; i#style

    def isDefiniteChild(across: Align, parentDefinite: Bool, c: Widths[msg]): Bool =
        let Widths.Widths(info, _, _, _, _) = c;
        match info#style#width {
            case Size.Px(_) => true
            case Size.Fit => across == Align.Stretch and not isWidthFromHeight(info#style)
            case _ => parentDefinite
        }

    /// 縦並び・重ね・マスの中の子の幅。
    def childWidth(across: Align, inner: Float64, definite: Bool, c: Widths[msg]): Float64 =
        let Widths.Widths(info, pref, least, _, _) = c;
        let style = info#style;
        match info#kind {
            case Kind.Nothing => 0.0
            case _ =>
                // 字を持つ部品は親より広くしない（字の方を縮める・省く）。
                let fitted =
                    if (definite and info#holdsText) Float64.min(inner, Float64.max(least, Float64.min(pref, inner)))
                    else Float64.max(least, Float64.min(pref, inner));
                let raw = match style#width {
                    case Size.Px(v) => v
                    case Size.Grow(_) => if (definite) inner else fitted
                    case Size.Percent(p) => if (definite) inner * p else fitted
                    case Size.Fit => match info#kind {
                        case Kind.Divider => inner
                        case _ =>
                            if (across == Align.Stretch and not isWidthFromHeight(style)) inner
                            else fitted
                    }
                };
                clamp(raw, style#minW, style#maxW)
        }

    // ---- 4 回目: 置く ----

    def heightIn(align: Align, inner: Float64, definite: Bool, c: Sized[msg]): Float64 =
        let style = styleH(c);
        if (not isLaidH(c)) 0.0
        else {
            let pref = prefH(c);
            let raw = match style#height {
                case Size.Px(v) => v
                case Size.Grow(_) => if (definite) inner else pref
                case Size.Percent(p) => if (definite) inner * p else pref
                case Size.Fit =>
                    if (align == Align.Stretch) inner
                    else if (definite and holdsTextH(c)) Float64.min(pref, inner)
                    else pref
            };
            clamp(raw, style#minH, style#maxH)
        }

    /// 端を丸めてから幅を出す（1 つずつ幅を丸めると隙間が出る）。
    def rounded(x: Float64, y: Float64, w: Float64, h: Float64): Rect2.Rect2 =
        let x0 = Float64.floor(x + 0.5);
        let y0 = Float64.floor(y + 0.5);
        { position = { x = x0, y = y0 }, size = { x = Float64.floor(x + w + 0.5) - x0, y = Float64.floor(y + h + 0.5) - y0 } }

    def offsetIn(align: Align, room: Float64, size: Float64): Float64 = match align {
        case Align.Center => (room - size) / 2.0
        case Align.End => room - size
        case Align.Start => 0.0
        case Align.Stretch => 0.0
        case Align.Baseline => 0.0
    }

    pub def isContent(kind: Kind[msg]): Bool = match kind {
        case Kind.Text(_) => true
        case Kind.Canvas(_, _) => true
        case Kind.Image(_, _) => true
        case Kind.Panel(_) => true
        case Kind.Progress(_) => true
        case Kind.Divider => true
        case _ => false
    }

    def place(env: Env, x: Float64, y: Float64, height: Float64, definiteH: Bool, n: Sized[msg], a0: Placing[msg]): Placing[msg] =
        let Sized.Sized(info, heights, cs) = n;
        let style = info#style;
        let a = checkCardName(env, style, a0);
        let slot = { x = x, y = y, width = heights#width, height = height };
        match validRatio(style) {
            case None =>
                let checked =
                    if (Option.isEmpty(aspectOf(style))) a
                    else warn(UiIssue.Ignored("aspectRatio は 0 より大きい値"), a);
                placeIn(env, slot, slot, definiteH, Sized.Sized(info, heights, cs), checked)
            case Some(r) =>
                let checked = match (style#width, style#height) {
                    case (Size.Px(w), Size.Px(h)) if Float64.abs(w - h * r) > 1.0 =>
                        warn(UiIssue.AspectConflict(keyOf(info)), a)
                    case _ => a
                };
                // 当たった下限と上限の辺を先に決めて、他方を出し直す。
                let wide = clamp(Float64.min(slot#width, height * r), style#minW, style#maxW);
                let tall = clamp(wide / r, style#minH, style#maxH);
                let width = if (tall == wide / r) wide else tall * r;
                if (Float64.abs(width - slot#width) < 0.5 and Float64.abs(tall - height) < 0.5)
                    placeIn(env, slot, slot, definiteH, n, checked)
                else {
                    let (ax, ay) = match style#anchor { case Some(p) => p case None => (Align.Center, Align.Center) };
                    let fitted = { x = x + offsetIn(ax, slot#width, width), y = y + offsetIn(ay, height, tall),
                                   width = width, height = tall };
                    let resized =
                        if (Float64.abs(width - slot#width) < 0.5) n
                        else {
                            let Sized.Sized(i, h, inner) = sizedOf(env, width, true, heights#tracks, widthsBack(n));
                            Sized.Sized(i, { sizing = heights#sizing | h }, inner)
                        };
                    placeIn(env, fitted, slot, true, resized, checked)
                }
        }

    /// 測り終えた形から、幅を出した後の形へ戻す。
    def widthsBack(n: Sized[msg]): Widths[msg] =
        let Sized.Sized(info, heights, cs) = n;
        Widths.Widths(info, heights#prefW, heights#leastW, heights#needed, List.map(widthsBack, cs))

    /// at へ置く。slot は親が渡した場所（一部だけ並べ直す時は、ここから置き直す）。
    def placeIn(env: Env, at: Slot, slot: Slot, definiteH: Bool, n: Sized[msg], a: Placing[msg]): Placing[msg] =
        let Sized.Sized(info, heights, cs) = n;
        let x = at#x;
        let y = at#y;
        let width = at#width;
        let height = at#height;
        let rect = rounded(x, y, width, height);
        let pad = info#pad;
        let innerW = Float64.max(0.0, width - pad#left - pad#right);
        let innerH = Float64.max(0.0, height - pad#top - pad#bottom);
        let ix = x + pad#left;
        let iy = y + pad#top;
        let spot = { x = slot#x, y = slot#y, height = slot#height, width = slot#width, definiteH = definiteH, definite = heights#definite,
                     tracks = heights#tracks, pref = heights#prefW, least = heights#leastW, key = info#style#key,
                     sizing = heights#sizing, natural = (heights#pref, heights#baseline), ground = info#ground, seen = env#seen, reach = info#reach, given = info#given, textAlign = info#textAlign, isFramed = info#isFramed };
        let box = { rect = rect, lines = heights#lines, text = None, first = 0, last = 0, view = None, spot = spot };
        match info#kind {
            case Kind.ListView(spec) => placeList(env, info, spec, box, ix, iy, innerW, innerH, definiteH, a)
            case Kind.Text(spec) =>
                let layout = Columns.setText(env#inputs, env#fonts, spec, pad, info#ground, env#seen, rect, heights#pref);
                let lines = List.map(put -> put#line#text, layout#puts);
                let placed = emit(info, { lines = lines, text = Some(layout) | box }, a);
                checkText(env, info, List.foldLeft((done, issue) -> warn(issue, done), placed, layout#issues))
            case Kind.Canvas(_, _) => emit(info, box, a)
            case Kind.Image(_, _) => emit(info, box, a)
            case Kind.Spacer => emit(info, box, a)
            case Kind.Divider => emit(info, box, a)
            case Kind.Nothing => emit(info, box, a)
            case Kind.Progress(_) => emit(info, box, a)
            case Kind.Row(flow) => Rows.placeRow(env, info, flow, ix, iy, innerW, innerH, definiteH, heights#definite, cs, emit(info, box, a))
            case Kind.Grid(columns, rows) => placeGrid(env, info, columns, rows, ix, iy, innerW, innerH, cs, emit(info, box, a))
            case Kind.Stack => placeStack(env, info, ix, iy, innerW, innerH, definiteH, cs, emit(info, box, a))
            case Kind.Column =>
                let checked = checkColumns(info, cs, emit(info, box, a));
                placeColumn(env, info, ix, iy, innerW, innerH, definiteH, cs, checked)
            case Kind.Panel(_) =>
                let checked = checkTight(env, info, cs, emit(info, box, a));
                placeColumn(env, info, ix, iy, innerW, innerH, definiteH, cs, checked)
            case Kind.Screen => placeColumn(env, info, ix, iy, innerW, innerH, definiteH, cs, emit(info, box, a))
        }

    /// 面の中の column が余りを使う指定（空き・Grow や Percent の子・justify）を持つなら、面の内側いっぱいにする。
    // WhyNot: 面の子をいつも伸ばさない — row まで伸びると、中身が面の上から中央へ動く。
    def asFilling(parent: Info[msg], c: Sized[msg]): Sized[msg] =
        let Sized.Sized(info, heights, cs) = c;
        let wantsHeight = Option.getWithDefault(Justify.Start, info#style#justify) != Justify.Start or
            List.exists(child -> match styleH(child)#height {
                case Size.Grow(_) => true
                case Size.Percent(_) => true
                case Size.Px(_) => false
                case Size.Fit => false
            }, cs);
        match (parent#kind, info#kind, info#style#height) {
            case (Kind.Panel(_), Kind.Column, Size.Fit) if parent#align == Align.Stretch and wantsHeight =>
                Sized.Sized({ style = {height = Size.Grow(1.0) | info#style} | info }, heights, cs)
            case _ => c
        }

    /// 縦の並びでない親の中で、子の高さが決まった物になるか。
    def isDefiniteHeight(align: Align, parentDefinite: Bool, style: Style): Bool = match style#height {
        case Size.Px(_) => true
        case Size.Fit => align == Align.Stretch
        case Size.Grow(_) => parentDefinite
        case Size.Percent(_) => parentDefinite
    }

    /// 字を持つ子が親の高さで切られたら、高さの決まった物として中の字を収め直す。
    pub def isCutByParent(parentDefinite: Bool, inner: Float64, c: Sized[msg]): Bool =
        parentDefinite and holdsTextH(c) and prefH(c) > inner

    def placeStack(env: Env, info: Info[msg], x: Float64, y: Float64, w: Float64, h: Float64, definiteH: Bool,
                   cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let vertical = c -> anchorOr(info#align, styleH(c), snd);
        let heightOf = c -> heightIn(vertical(c), h, definiteH, c);
        let checked = checkRoom(info, maxOf(widthH, cs) - w, maxOf(heightOf, cs) - h, a);
        List.foldLeft((acc, c) -> {
            let style = styleH(c);
            let ch = heightOf(c);
            place(env, x + offsetIn(hAlignOf(info#kind, info#align, style), w, widthH(c)), y + offsetIn(vertical(c), h, ch), ch,
                  isDefiniteHeight(vertical(c), definiteH, style) or isCutByParent(definiteH, h, c), c,
                  checkPlacement(info#kind, c, acc))
        }, checked, cs)

    /// 押す物の下限の大きさ。
    def targetOf(env: Env): Float64 =
        let small = env#inputs#sizeClass == Display.SizeClass.Small;
        env#inputs#metrics#minTarget * (if (small) 44.0 / 24.0 else 1.0)

    /// 主軸の余りの分け方: (先頭の空き, 子の間隔)。
    def justified(info: Info[msg], justify: Justify, spare: Float64, count: Int32): (Float64, Float64) =
        let room = Float64.max(0.0, spare);
        match justify {
            case Justify.Start => (0.0, info#gap)
            case Justify.Center => (room / 2.0, info#gap)
            case Justify.End => (room, info#gap)
            case Justify.SpaceBetween =>
                if (count < 2) (0.0, info#gap) else (0.0, info#gap + room / Int32.toFloat64(count - 1))
        }

    def placeColumn(env: Env, info: Info[msg], x: Float64, y: Float64, w: Float64, h: Float64, definiteH: Bool,
                    children: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let cs = List.map(c -> asFilling(info, c), children);
        let sizes = Columns.columnHeights(info#gap, h, definiteH, cs);
        let total = sumOf(fst, sizes) + gapsOf(info#gap, isLaidH, cs);
        let checked = checkRoom(info, maxOf(widthH, cs) - w, total - h, a);
        let (lead, gap) = justified(info, info#justify, h - total, List.count(isLaidH, cs));
        let isScreen = match info#kind { case Kind.Screen => true case _ => false };
        let (_, _, out) = List.foldLeft((state, p) -> {
            let (cy, i, acc) = state;
            let (c, (ch, definite)) = p;
            let cx = x + offsetIn(hAlignOf(info#kind, info#align, styleH(c)), w, widthH(c));
            let checkedChild = checkPlacement(info#kind, c, acc);
            let placed =
                if (isScreen and i == 1) placeBody(env, cx, cy, ch, definite, c, checkedChild)
                else place(env, cx, cy, ch, definite, c, checkedChild);
            (if (isLaidH(c)) cy + ch + gap else cy, i + 1, placed)
        }, (y + lead, 0, checked), List.zip(cs, sizes));
        out

    /// screen の body。下の 30% 以上に何も無ければ知らせる。
    def placeBody(env: Env, x: Float64, y: Float64, height: Float64, definite: Bool, c: Sized[msg], a: Placing[msg]): Placing[msg] =
        let top = Float64.floor(y + 0.5);
        let placed = place(env, x, y, height, definite, c, { lowest = top | a });
        if (height <= 0.0 or not isLaidH(c)) { lowest = a#lowest | placed }
        else {
            let empty = (top + height - placed#lowest) / height;
            let next = { lowest = a#lowest | placed };
            if (empty >= 0.3) warn(UiIssue.EmptyArea(Float64.floor(empty * 100.0 + 0.5) / 100.0), next)
            else next
        }

    def placeGrid(env: Env, info: Info[msg], columns: List[Track], rows: List[Track], x: Float64, y: Float64,
                  w: Float64, h: Float64, cs: List[Sized[msg]], a: Placing[msg]): Placing[msg] =
        let tracks = columnTracks(columns);
        let digit = digitWidth(env);
        let gap = info#gap;
        let gapsAlong = n -> gap * Int32.toFloat64(Int32.max(0, n - 1));
        // 列の幅は子の望む幅から解き直す。WhyNot: sizedOf の結果を持ち回らない — 持つ欄が全部の部品に増える。
        let fit = Tracks.fitted(tracks, colWants(info#cells, List.map(wantW, cs)), gap, digit);
        let cols = Tracks.solved(tracks, fit, w - gapsAlong(Vector.length(tracks)), digit);
        let lines = rowTracks(rows, info#cells);
        let tall = Tracks.fitted(lines, rowWants(info#cells, List.map(prefH, cs)), gap, digit);
        let heights = Tracks.solved(lines, tall, h - gapsAlong(Vector.length(lines)), digit);
        let colSums = Tracks.sumsOf(cols);
        let rowSums = Tracks.sumsOf(heights);
        let cells = List.zip(cs, info#cells);
        let over = (size, room) -> List.foldLeft((acc, p) -> {
            let (c, cell) = p;
            if (cell#cols == 0) acc else Float64.max(acc, size(c) - room(cell))
        }, 0.0, cells);
        let wide = cell -> cellSpan(colSums, cell#col, cell#cols, gap);
        let high = cell -> cellSpan(rowSums, cell#row, cell#rows, gap);
        let totalW = Tracks.between(colSums, 0, Vector.length(cols)) + gapsAlong(Vector.length(cols));
        let totalH = Tracks.between(rowSums, 0, Vector.length(heights)) + gapsAlong(Vector.length(heights));
        let overX = Float64.max(totalW - w, over(widthH, wide));
        let overY = List.foldLeft((acc, p) -> {
            let (c, cell) = p;
            if (cell#cols == 0) acc else Float64.max(acc, heightIn(anchorOr(info#align, styleH(c), snd), high(cell), true, c) - high(cell))
        }, totalH - h, cells);
        let checked = checkRoom(info, overX, overY, a);
        let ignored = if (List.exists(t -> match t { case Track.Digits(_) => true case _ => false }, rows))
            warn(UiIssue.Ignored("grid の行の高さの Digits は Fit として扱う"), checked) else checked;
        List.foldLeft((acc, p) -> {
            let (c, cell) = p;
            if (cell#cols == 0) place(env, x, y, 0.0, true, c, acc)
            else {
                let cw = wide(cell);
                let rh = high(cell);
                let ax = anchorOr(info#align, styleH(c), fst);
                let ay = anchorOr(info#align, styleH(c), snd);
                let ch = heightIn(ay, rh, true, c);
                let (asked, taken) = spanOf(c, Vector.length(tracks));
                let named = if (taken) warn(UiIssue.SpanOutOfColumns(keyOfSized(c), asked, Vector.length(tracks)), acc) else acc;
                let cx = x + Tracks.between(colSums, 0, cell#col) + gap * Int32.toFloat64(cell#col);
                let cy = y + Tracks.between(rowSums, 0, cell#row) + gap * Int32.toFloat64(cell#row);
                let isPinned = isPinnedCell(tracks, lines, cell);
                place(env, cx + offsetIn(ax, cw, widthH(c)), cy + offsetIn(ay, rh, ch), ch, true,
                      if (isPinned and ax == Align.Stretch and ay == Align.Stretch) asFixed(c) else c,
                      checkPlacement(info#kind, c, named))
            }
        }, ignored, cells)

    /// (指定したまたぎ, 丸めたか)。
    def spanOf(c: Sized[msg], cols: Int32): (Int32, Bool) =
        let (wide, tall) = styleH(c)#span;
        if (wide > cols or wide <= 0) (wide, true)
        else if (tall <= 0) (tall, true)
        else (wide, false)

    def keyOfSized(c: Sized[msg]): Key = let Sized.Sized(info, _, _) = c; keyOf(info)

    def asFixed(c: Sized[msg]): Sized[msg] =
        let Sized.Sized(info, heights, cs) = c;
        Sized.Sized(info, { sizing = Sizing.Fixed | heights }, cs)

    def isPinnedCell(columns: Vector[Track], rows: Vector[Track], cell: Cell): Bool =
        List.forAll(i -> Tracks.isFixed(Vector.get(i, columns)), List.range(cell#col, cell#col + cell#cols)) and
        List.forAll(i -> Tracks.isFixed(Vector.get(i, rows)), List.range(cell#row, cell#row + cell#rows))

    def placeList(env: Env, info: Info[msg], spec: Ui.ListSpec[msg], box: Box, x: Float64, y: Float64,
                  w: Float64, h: Float64, definiteH: Bool, a: Placing[msg]): Placing[msg] =
        let listKey = Key.Name(spec#name);
        let gap = info#gap;
        let pitch = rowHeightOf(spec, env#inputs#metrics) + gap;
        let content = Float64.max(0.0, Int32.toFloat64(spec#count) * pitch - gap);
        // 見える高さは行の整数倍にして、行を途中で切らない（1 行も入らない時だけ切る）。
        let fit = Float64.truncateToInt32((h + gap) / pitch + 0.000001);
        let visible = if (fit >= 1) Float64.min(h, Int32.toFloat64(fit) * pitch - gap) else h;
        let wanted = clamp(Map.getWithDefault(listKey, 0.0, env#inputs#scroll), 0.0, Float64.max(0.0, content - visible));
        let scroll = if (fit >= 1) Float64.floor(wanted / pitch + 0.000001) * pitch else wanted;
        let first = Int32.max(0, Float64.truncateToInt32(scroll / pitch + 0.000001));
        let last = Int32.max(first,
            Int32.min(spec#count, Float64.truncateToInt32(Float64.ceil((scroll + visible) / pitch - 0.000001))));
        let barWidth = Float64.max(2.0, Float64.floor(env#inputs#metrics#body#size * 0.2));
        let overflows = content > visible + 0.5 and visible > 0.0;
        let bar =
            if (not overflows) None
            else {
                let thumb = Float64.min(visible, Float64.max(barWidth * 2.0, visible * visible / content));
                let top = y + (visible - thumb) * scroll / (content - visible);
                Some((rounded(x + w - barWidth, y, barWidth, visible), rounded(x + w - barWidth, top, barWidth, thumb)))
            };
        let rowWidth = if (overflows) Float64.max(0.0, w - barWidth * 2.0) else w;
        // WhyNot: 行の途中まで送る list は上下へ広げない — 流れて外へ出た行が見える。
        let spread = env#inputs#measures#listSpread;
        let across = if (fit >= 1) spread else 0.0;
        let drawClip = rounded(x - spread, y - across, w + 2.0 * spread, visible + 2.0 * across);
        let view = { clip = rounded(x, y, w, visible), drawClip = drawClip, bar = bar };
        let target = targetOf(env);
        let checked = emit(info, { first = first, last = last, view = Some(view) | box }, a);
        let bounded = if (definiteH) checked else warn(UiIssue.UnboundedList(spec#name), checked);
        let targeted = if (rowHeightOf(spec, env#inputs#metrics) < target - 0.001) warn(UiIssue.SmallTarget(listKey), bounded) else bounded;
        // 見えない行を作らないので、列の中身の最大は分からない。
        let sized =
            if (List.exists(Tracks.isFit, spec#columns)) warn(UiIssue.Ignored("list の columns の Fit は Grow(1) として扱う"), targeted)
            else targeted;
        placeRows(env, info, spec, x, y - scroll, rowWidth, first, last, Nil, sized)

    /// seen は行で出た知らせの種類（同じ種類は最初の行の 1 件にまとめる）。
    def placeRows(env: Env, info: Info[msg], spec: Ui.ListSpec[msg], x: Float64, top: Float64, w: Float64,
                  i: Int32, last: Int32, seen: List[String], a: Placing[msg]): Placing[msg] =
        if (i >= last) a
        else {
            let made = spec#rowAt(i);
            let NodeValue.NodeValue(kind, style, msg, children) = made;
            let rowKey = Key.Item(spec#name, spec#idAt(i));
            let row = NodeValue.NodeValue(kind, {key = Some(rowKey) | style}, msg, children);
            // 行の字は list が左右を切り抜くので、はみ出してよいのは切り抜きの中まで。高さもこの範囲で決める。
            let clipped = {seen = {left = Float64.max(env#seen#left, x), right = Float64.min(env#seen#right, x + w) | env#seen},
                           textAlign = info#textAlign, isFramed = info#isFramed, given = nothingGiven() | env};
            let widths = widthsOf(clipped, ("list", i + 1) :: info#trail, row);
            let width = childWidth(Align.Stretch, w, true, widths);
            let sized = sizedOf(clipped, width, true, fitless(spec#columns), widths);
            let own = { issues = Nil, rows = made :: a#rows | a };
            let checked =
                if (List.isEmpty(spec#columns) or trackedCount(sized) == Some(List.length(spec#columns))) own
                else warn(UiIssue.ColumnMismatch(spec#name, i), own);
            let rowHeight = rowHeightOf(spec, env#inputs#metrics);
            let pitch = rowHeight + info#gap;
            // 行の根は行の鍵と高さを一覧が与えるので、行だけでは並べ直さない。
            let placed = place(clipped, x, top + Int32.toFloat64(i) * pitch, rowHeight, true, asByContent(sized), checked);
            let (issues, kinds) = List.foldRight((issue, acc) -> {
                let (kept, known) = acc;
                let found = kindOfIssue(issue);
                if (List.memberOf(found, known)) acc else (issue :: kept, found :: known)
            }, (a#issues, seen), placed#issues);
            placeRows(env, info, spec, x, top, w, i + 1, last, kinds, { issues = issues | placed })
        }

    def asByContent(c: Sized[msg]): Sized[msg] =
        let Sized.Sized(info, heights, cs) = c;
        Sized.Sized(info, { sizing = Sizing.ByContent | heights }, cs)

    def fitless(tracks: List[Track]): List[Track] =
        List.map(t -> if (Tracks.isFit(t)) Track.Grow(1.0) else t, tracks)

    /// column の列の Fit を、すぐ下の row の同じ列の子の望む幅の最大へ置き換える。
    def fittedTracks(tracks: List[Track], rows: List[Widths[msg]]): List[Track] =
        if (not List.exists(Tracks.isFit, tracks)) tracks
        else {
            let n = List.length(tracks);
            let largest = List.foldLeft((acc, row) -> match prefsOf(row) {
                case Some(prefs) if List.length(prefs) == n => List.zip(acc, prefs) |> List.map(p -> Float64.max(fst(p), snd(p)))
                case _ => acc
            }, List.repeat(n, 0.0), rows);
            List.zip(tracks, largest) |> List.map(p -> withFit(snd(p), fst(p)))
        }

    def withFit(fit: Float64, t: Track): Track = match t {
        case Track.Fit => Track.Px(fit)
        case Track.MinMax(lo, hi, inner) => Track.MinMax(lo, hi, withFit(fit, inner))
        case Track.Px(_) => t
        case Track.Grow(_) => t
        case Track.Digits(_) => t
    }

    /// row（面で包んだ row は中の row）の、並べる子の望む幅。
    def prefsOf(n: Widths[msg]): Option[List[Float64]] =
        let Widths.Widths(info, _, _, _, cs) = n;
        match (info#kind, cs) {
            case (Kind.Row(RowFlow.Line), _) => Some(cs |> List.filter(isLaidW) |> List.map(prefW))
            case (Kind.Panel(_), c :: Nil) => prefsOf(c)
            case _ => None
        }

    def trackWidths(env: Env, tracks: List[Track], room: Float64): List[Float64] =
        let columns = List.toVector(tracks);
        Vector.toList(Tracks.solved(columns, Vector.map(_ -> 0.0, columns), Float64.max(0.0, room), digitWidth(env)))

    // ---- 一部だけを測り直す・並べ直す ----

    /// 部品 1 つを、前に置いた時の条件で測り直した望む幅・最小の幅・望む高さと基準の線。
    pub def measured(inputs: Inputs, fonts: UiFonts.Fonts, n: Ui.Node[msg], spot: Spot): { pref = Float64, least = Float64, natural = (Float64, Float64), lines = List[String], pad = Pad, reach = Typeset.Sides } =
        let env = { inputs = inputs, fonts = fonts, ground = spot#ground, seen = spot#seen, textAlign = spot#textAlign,
                    isFramed = spot#isFramed, given = spot#given };
        let widths = widthsOf(env, Nil, n);
        let Sized.Sized(info, heights, _) = sizedOf(env, spot#width, spot#definite, spot#tracks, widths);
        { pref = heights#prefW, least = heights#leastW, natural = (heights#pref, heights#baseline), lines = heights#lines, pad = info#pad, reach = info#reach }

    /// s を role の書体で出しても知らせが無いか。
    pub def isDrawable(inputs: Inputs, fonts: UiFonts.Fonts, role: Ui.Role, s: String): Bool =
        let name = Look.textStyleOf(role, inputs#metrics)#font;
        Look.hasFont(name, fonts) and
        List.isEmpty(missingFrom(name, Look.faceOf(name, fonts), s, 0, emptyPlacing())#issues)

    /// n の下だけを前と同じ矩形へ並べ直す。箱は手前から順。
    pub def arrangeAt(inputs: Inputs, fonts: UiFonts.Fonts, n: Ui.Node[msg], spot: Spot): (Arranged, List[Ui.Node[msg]]) =
        let env = { inputs = inputs, fonts = fonts, ground = spot#ground, seen = spot#seen, textAlign = spot#textAlign,
                    isFramed = spot#isFramed, given = spot#given };
        let widths = widthsOf(env, Nil, n);
        let Sized.Sized(info, heights, cs) = sizedOf(env, spot#width, spot#definite, spot#tracks, widths);
        let sized = Sized.Sized(info, { sizing = spot#sizing | heights }, cs);
        arrangedOf(place(env, spot#x, spot#y, spot#height, spot#definiteH, sized, emptyPlacing()))

    def emptyPlacing(): Placing[msg] =
        { boxes = Nil, rects = Map.empty(), issues = Nil, missing = Set.empty(), lowest = 0.0, rows = Nil }

    def arrangedOf(a: Placing[msg]): (Arranged, List[Ui.Node[msg]]) =
        ({ boxes = List.toVector(List.reverse(a#boxes)), rects = a#rects, issues = List.reverse(a#issues) },
         List.reverse(a#rows))

    /// 根を viewport の大きさの中へ並べる。根の幅と高さは指定が無ければ viewport。
    /// 2 つ目は list の rowAt が返した行（呼んだ順）。
    pub def arrange(inputs: Inputs, fonts: UiFonts.Fonts, root: Ui.Node[msg]): (Arranged, List[Ui.Node[msg]]) =
        let screen = { left = 0.0, top = 0.0, right = inputs#viewport#x, bottom = inputs#viewport#y };
        let env = { inputs = inputs, fonts = fonts, ground = Ground.Bare, seen = screen, textAlign = None, isFramed = false, given = nothingGiven() };
        let widths = widthsOf(env, Nil, root);
        let Widths.Widths(info, _, _, _, _) = widths;
        let w = match info#style#width { case Size.Px(v) => v case _ => inputs#viewport#x };
        let h = match info#style#height { case Size.Px(v) => v case _ => inputs#viewport#y };
        let sized = sizedOf(env, w, true, Nil, widths);
        arrangedOf(place(env, 0.0, 0.0, h, true, sized, emptyPlacing()))
}
