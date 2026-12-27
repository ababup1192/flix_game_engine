// 並べた矩形とテーマから描く物の列を作る。描く物は覚えず、毎回いまの木とテーマから組む。
// 前後は段（面 → 中身 → 字 → 選択の印）で決め、段ごとの葉にして z を 0 から詰める。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

/// 段を積む SortingLayer の層（Ui の中だけで使う 1 つの層）。
enum UiPaintLayer with ToString {
    case Content
}

instance SortingLayer[UiPaintLayer] {
    pub def zRange(_: UiPaintLayer): (Int32, Int32) = (0, 99999999)
}

pub mod Ui.Internal.Paint {

    use Ui.{Flags, Key, Kind, RowFlow, Style, Surface}
    use Ui.NodeValue
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Arranged, Box}
    use Ui.Internal.Look
    use Ui.Internal.Motion
    use Ui.Internal.Typeset
    use Ui.Internal.Typeset.Ground

    pub type alias Skin = { theme = UiTheme.Theme, fonts = UiFonts.Fonts }

    type alias Env[msg] = {
        atlas = FontAtlas, fontOf = String -> FontAtlas, parts = Look.ThemeParts, fonts = UiFonts.Fonts, measures = Typeset.Measures,
        boxes = Vector[Box], canvasOf = (Key, Rect2.Rect2) -> List[Render.PlacedItem], focused = Option[Int32],
        slots = Vector[Motion.Slot[msg]],
        // 消える絵を描く間だけ: 今の木にも居て描かない部品（箱の番号で引く。無ければ空）。
        hidden = Vector[Bool]
    }

    /// 親から受け継ぐ状態。isInOverlap は親が overlapRow（扇が効く）。
    type alias Scope = {
        selected = Bool, disabled = Bool, focused = Bool, under = Option[UiTheme.FaceInput], clip = Option[Rect2.Rect2],
        isInOverlap = Bool
    }

    /// groups = (段, その段へ足した描く物)。後に足した物が先頭。marks = まだ段に置いていない選択の印（逆順）。
    /// free = 祖先の動きを掛けない段の組（animated で引き継いだ部品）。
    type alias Out = {
        groups = List[(Int32, List[Render.PlacedItem])], marks = List[Render.PlacedItem],
        free = List[(Int32, List[Render.PlacedItem])]
    }

    /// 既定の選択の印の太さの上限。面の余白はこの分を空ける。
    pub def markLimit(): Float64 = 4.0

    /// 選択の印の既定の枠（矩形の内側）。
    pub def frameOf(rect: Rect2.Rect2, color: Color, corner: Float64): List[Render.PlacedItem] =
        let x = rect#position#x;
        let y = rect#position#y;
        let w = rect#size#x;
        let h = rect#size#y;
        let t = Float64.min(markLimit(), Float64.max(2.0, Float64.floor(Float64.min(w, h) / 16.0)));
        let bar = (bx, by, bw, bh) -> { at = { x = bx, y = by }, item = RawDraw.box({ x = bw, y = bh }, color, 0) };
        if (corner > 0.0)
            { at = { x = x, y = y }, item = RawDraw.box({ x = w, y = h }, color, 0) |> Render.fade(0.0)
                |> Render.rounded(corner) |> Render.outline(color, t) } :: Nil
        else bar(x, y, w, t) :: bar(x, y + h - t, w, t) :: bar(x, y, t, h) :: bar(x + w - t, y, t, h) :: Nil

    /// 絵の列。z は 0 から詰めてある。
    pub def itemsOf(ctx: { atlas = FontAtlas, fontOf = String -> FontAtlas, warnOnce = WarnSink.WarnSink | r }, skin: Skin, arranged: Arranged, root: Ui.Node[msg],
                    canvasOf: (Key, Rect2.Rect2) -> List[Render.PlacedItem], focused: Option[Int32],
                    plan: Motion.Plan[msg]): List[Render.PlacedItem] =
        let parts = Look.partsOf(skin#theme);
        let env = { atlas = ctx#atlas, fontOf = ctx#fontOf, parts = parts, fonts = skin#fonts, measures = Typeset.measuresOf(parts),
                    boxes = arranged#boxes, canvasOf = canvasOf, focused = focused, slots = plan#slots, hidden = Vector.empty() };
        let start = { selected = false, disabled = false, focused = false, under = None, clip = None, isInOverlap = false };
        // 残る祖先の無い物は、今の画面の下の段に描く。
        let (under, below) = paintGhosts(env, start, plan#below, 0, { groups = Nil, marks = Nil, free = Nil });
        let (_, top, out) = paint(env, start, root, 0, under, below);
        let (top2, marked) = flushMarks(top, out);
        let finished = if (env#parts#isDevelopment) developmentMark(env, top2, marked) else marked;
        // 開発用の印は top2 の段を使うので + 1。
        let leaves = levelsOf(top2 + 1, List.append(finished#free, finished#groups)) |> List.map(ZStack.leaf);
        SortingLayer.stack(ctx, UiPaintLayer.Content, ZStack.of(leaves))

    def developmentMark(env: Env[msg], level: Int32, out: Out): Out =
        let mark = TextDraw.left({ text = "DEV", atlas = env#atlas, size = 16.0, color = Color.rgb8(255, 0, 255),
                                   z = 0, x = 4.0, y = 4.0 });
        add(level, None, mark :: Nil, out)

    def clipped(clip: Option[Rect2.Rect2], items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        match clip {
            case Some(r) => Render.clippedAll(r, items)
            case None => items
        }

    /// 中で先に描いた free の組へ、親の切り抜きを掛ける。
    def freeWithin(scope: Scope, free: List[(Int32, List[Render.PlacedItem])]): List[(Int32, List[Render.PlacedItem])] =
        List.map(g -> { let (level, items) = g; (level, clipped(scope#clip, items)) }, free)

    def add(level: Int32, clip: Option[Rect2.Rect2], items: List[Render.PlacedItem], out: Out): Out =
        if (List.isEmpty(items)) out
        else { groups = (level, clipped(clip, items)) :: out#groups | out }

    /// 段ごとの列（足した順）。空の段は出さない。
    def levelsOf(count: Int32, groups: List[(Int32, List[Render.PlacedItem])]): List[List[Render.PlacedItem]] = region rc {
        let levels = Array.repeat(rc, count, Nil);
        groups |> List.forEach(g -> {
            let (level, items) = g;
            Array.put(List.append(items, Array.get(level, levels)), level, levels)
        });
        Array.toList(levels) |> List.filter(xs -> not List.isEmpty(xs))
    }

    def dimOf(rect: Rect2.Rect2): List[Render.PlacedItem] =
        { at = rect#position, item = RawDraw.box(rect#size, Color.rgb8(0, 0, 0), 0) |> Render.fade(0.55) } :: Nil

    /// 溜めた印を top の段に置く。返り値は次に使える段。
    def flushMarks(top: Int32, out: Out): (Int32, Out) =
        if (List.isEmpty(out#marks)) (top, out)
        else (top + 1, add(top, None, List.reverse(out#marks), { marks = Nil | out }))

    /// ghosts（消える途中の物）を base の段から描く。返り値は使った段の次。
    def paintGhosts(env: Env[msg], scope: Scope, ghosts: List[Motion.Ghost[msg]], base: Int32, out: Out): (Int32, Out) =
        List.foldLeft((acc, g) -> {
            let (top, done) = acc;
            paintOld(env, scope, g#old, g#effect, top, done)
        }, (base, out), ghosts)

    /// 前のコマの部品を effect の形で描く。scope = 今の親が子へ渡す状態（切り抜き・使えない・選択中・面）。親の切り抜きは動かさない。
    def paintOld(env: Env[msg], scope: Scope, old: Motion.Old[msg], effect: Motion.Effect, base: Int32, out: Out): (Int32, Out) =
        let then = { boxes = old#arranged#boxes, focused = None, slots = Vector.empty(), hidden = maskOf(Vector.length(old#arranged#boxes), old#hidden) | env };
        let (isModal, body) = undimmed(old#node);
        let bodyBase = if (isModal) base + 1 else base;
        let (_, used, part) = paint(then, {clip = None | scope}, body, old#index, bodyBase, { groups = Nil, marks = Nil, free = Nil });
        let (top, flushed) = flushMarks(used, part);
        let merged = List.foldRight((group, acc) -> {
            let (level, items) = group;
            add(level, scope#clip, shaped(effect, items), acc)
        }, out, flushed#groups);
        (top, if (isModal) dimmed(scope, base, Vector.get(old#index, old#arranged#boxes)#rect, effect#opacity, merged) else merged)

    def maskOf(count: Int32, marked: List[Int32]): Vector[Bool] =
        if (List.isEmpty(marked)) Vector.empty()
        else region rc {
            let mask = Array.repeat(rc, count, false);
            List.forEach(i -> Array.put(true, i, mask), marked);
            Array.toVector(mask)
        }

    // WhyNot: modal の暗い面に縮みとずれを掛けない — 画面の端に暗くならない帯ができる。濃さだけを掛ける。
    def undimmed(n: Ui.Node[msg]): (Bool, Ui.Node[msg]) =
        let NodeValue.NodeValue(kind, style, press, children) = n;
        if (style#isModal) (true, NodeValue.NodeValue(kind, { isModal = false | style }, press, children))
        else (false, n)

    def dimmed(scope: Scope, level: Int32, rect: Rect2.Rect2, opacity: Float64, out: Out): Out =
        add(level, scope#clip, Render.fadeBy(opacity, dimOf(rect)), out)

    def shaped(effect: Motion.Effect, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        posed({ center = { x = 0.0, y = 0.0 }, offset = effect#offset, turns = 0.0, scale = effect#scale,
                opacity = effect#opacity }, items)

    /// n を base の段から描く。返り値は（次の箱の番号, 使った段の次, 出した物）。
    def paint(env: Env[msg], scope: Scope, n: Ui.Node[msg], index: Int32, base: Int32, out: Out): (Int32, Int32, Out) =
        if (not Vector.isEmpty(env#hidden) and Vector.get(index, env#hidden)) (boxesAfter(env, n, index), base, out)
        else if (Vector.isEmpty(env#slots)) paintPosed(env, scope, n, index, base, out)
        else {
            let slot = Vector.get(index, env#slots);
            let (next, used, drawn) = match slot#effect {
                case None => paintPosed(env, scope, n, index, base, out)
                case Some(effect) =>
                    let empty = { groups = Nil, marks = Nil, free = Nil };
                    let (isModal, body) = undimmed(n);
                    let bodyBase = if (isModal) base + 1 else base;
                    let (after, top, part) = match slot#swap {
                        case None => paintPosed(env, {clip = None | scope}, body, index, bodyBase, empty)
                        case Some((old, was)) =>
                            let (top, part) = paintOld(env, {clip = None | scope}, old, was, base, empty);
                            (boxesAfter(env, n, index), top, part)
                    };
                    let (level2, flushed) = flushMarks(top, part);
                    let isSwapped = Option.nonEmpty(slot#swap);
                    let merged = List.foldRight((group, acc) -> {
                        let (level, items) = group;
                        let cut = clipped(effect#reveal, if (isSwapped) items else shaped(effect, items));
                        if (effect#isFree) { free = (level, clipped(scope#clip, cut)) :: acc#free | acc }
                        else add(level, scope#clip, cut, acc)
                    }, {free = List.append(freeWithin(scope, flushed#free), out#free) | out}, flushed#groups);
                    let shaded =
                        if (isModal and not isSwapped)
                            dimmed(scope, base, Vector.get(index, env#boxes)#rect, effect#opacity, merged)
                        else merged;
                    (after, level2, shaded)
            };
            let (top, ghosted) =
                if (List.isEmpty(slot#ghosts)) (used, drawn)
                else paintGhosts(env, childScopeOf(env, scope, n, index), slot#ghosts, used, drawn);
            (next, top, ghosted)
        }

    def paintPosed(env: Env[msg], scope: Scope, n: Ui.Node[msg], index: Int32, base: Int32, out: Out): (Int32, Int32, Out) =
        let NodeValue.NodeValue(_, style, _, _) = n;
        match Arrange.poseOf(style, Vector.get(index, env#boxes)#rect, scope#isInOverlap) {
            case None => paintPart(env, scope, n, index, base, out)
            case Some(pose) =>
                // 部品の中だけを先に描いてから動かす。親の切り抜きは動かさないので、後で掛ける。
                let (next, used, part) = paintPart(env, {clip = None | scope}, n, index, base, { groups = Nil, marks = Nil, free = Nil });
                let (top, flushed) = flushMarks(used, part);
                let merged = List.foldRight((group, acc) -> {
                    let (level, items) = group;
                    add(level, scope#clip, posed(pose, items), acc)
                }, {free = List.append(freeWithin(scope, flushed#free), out#free) | out}, flushed#groups);
                (next, top, merged)
        }

    /// 部品の中心で拡大して回し、ずらして薄くする。
    def posed(pose: Arrange.Pose, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        let c = pose#center;
        let k = pose#scale;
        let grown = p -> Vec2.add(c, Vec2.mul(Vec2.sub(p, c), k));
        let moved = items |> List.map(placed -> {
            let scaled =
                if (k == 1.0) placed
                else { at = grown(placed#at), item = Render.scaled(k, placed#item) };
            let turned = if (pose#turns == 0.0) scaled else turnedOne(pose#turns, c, scaled);
            let clipMoved = clipsMoved(r -> {
                position = Vec2.add(grown(r#position), pose#offset), size = Vec2.mul(r#size, k)
            }, turned#item);
            { at = Vec2.add(turned#at, pose#offset), item = clipMoved }
        });
        Render.fadeBy(pose#opacity, moved)

    def turnedOne(turns: Float64, pivot: Vec2.Vec2, placed: Render.PlacedItem): Render.PlacedItem =
        match shaderSizeOf(placed#item) {
            // 面（Shader）は傾かないので、中心だけを回して置き場所を合わせる。
            case Some(size) =>
                let half = Vec2.mul(size, 0.5);
                let center = Arrange.turnedPoint(turns, pivot, Vec2.add(placed#at, half));
                { at = Vec2.sub(center, half) | placed }
            case None =>
                Render.turnedAll(turns, pivot, placed :: Nil) |> List.head |> Option.getWithDefault(placed)
        }

    def shaderSizeOf(item: Render.Item): Option[Vec2.Vec2] = match item {
        case Render.Item.Clipped(c) => shaderSizeOf(c#inner)
        case Render.Item.Shader(s) => Some(s#rect#size)
        case Render.Item.Sprite(_) => None
        case Render.Item.Text(_) => None
        case Render.Item.Styled(_) => None
        case Render.Item.Box(_) => None
        case Render.Item.Poly(_) => None
        case Render.Item.Scene3d(_) => None
        case Render.Item.MultiMesh2d(_) => None
    }

    def clipsMoved(f: Rect2.Rect2 -> Rect2.Rect2, item: Render.Item): Render.Item = match item {
        case Render.Item.Clipped(c) => Render.clipped(f(c#rect), clipsMoved(f, c#inner))
        case Render.Item.Sprite(_) => item
        case Render.Item.Text(_) => item
        case Render.Item.Styled(_) => item
        case Render.Item.Box(_) => item
        case Render.Item.Poly(_) => item
        case Render.Item.Shader(_) => item
        case Render.Item.Scene3d(_) => item
        case Render.Item.MultiMesh2d(_) => item
    }

    /// 部品の中へ渡す状態（面と切り抜き以外）。
    def stateOf(scope: Scope, kind: Kind[msg], style: Style, isFocus: Bool): Scope =
        { selected = scope#selected or style#selected, disabled = scope#disabled or not style#enabled,
          focused = scope#focused or isFocus, under = scope#under, clip = scope#clip,
          isInOverlap = match kind { case Kind.Row(RowFlow.Overlap) => true case _ => false } }

    /// paintPart が子へ渡すのと同じ状態。親の下で消える物を描くのに使う。
    def childScopeOf(env: Env[msg], scope: Scope, n: Ui.Node[msg], index: Int32): Scope =
        let NodeValue.NodeValue(kind, style, _, _) = n;
        let inner = stateOf(scope, kind, style, env#focused == Some(index));
        let box = Vector.get(index, env#boxes);
        match kind {
            case Kind.Panel(surface) =>
                let flags = { focused = inner#focused, pressed = false, selected = inner#selected, disabled = inner#disabled,
                              progress = 0.0 };
                { under = Some(inputOf(env, surface, style, box#rect, flags)) | inner }
            case Kind.ListView(_) =>
                let view = Option.getWithDefault({ clip = box#rect, drawClip = box#rect, bar = None }, box#view);
                { clip = Some(clipInside(scope#clip, view#drawClip)) | inner }
            case _ => inner
        }

    def clipInside(outer: Option[Rect2.Rect2], inner: Rect2.Rect2): Rect2.Rect2 =
        match outer {
            case Some(c) => Rect2.intersect(c, inner)
            case None => inner
        }

    def paintPart(env: Env[msg], scope: Scope, n: Ui.Node[msg], index: Int32, base: Int32, out: Out): (Int32, Int32, Out) =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let box = Vector.get(index, env#boxes);
        let isFocus = env#focused == Some(index);
        let inner = stateOf(scope, kind, style, isFocus);
        let flags = { focused = inner#focused, pressed = false, selected = inner#selected, disabled = inner#disabled, progress = 0.0 };
        // 後ろを暗くする面は、この部品より前の段の物を全部覆う段に置く。
        let dimmedOut = if (style#isModal) add(base, scope#clip, dimOf(box#rect), out) else out;
        let base1 = if (style#isModal) base + 1 else base;
        // 今の選びは枠（印）・selected は面の色。同じ印にすると、2 行が同じ見た目になってどれを押すのか分からない。
        let focusMarked =
            if (isFocus) { marks = List.foldLeft((acc, i) -> i :: acc, dimmedOut#marks, markOf(env, scope, kind, style, box, flags)) | dimmedOut }
            else dimmedOut;
        // 面は自分の絵の上に面と同じ形の色を重ねるので、面の後で足す。
        let marked = match kind {
            case Kind.Panel(_) => focusMarked
            case _ if style#selected => add(base1, scope#clip, tintBox(env, box#rect) :: Nil, focusMarked)
            case _ => focusMarked
        };
        let next = index + 1;
        match kind {
            case Kind.Nothing => (next, base1, marked)
            case Kind.Spacer => (next, base1, marked)
            case Kind.Text(spec) =>
                (next, base1 + 2, add(base1 + 1, scope#clip, textOf(env, inner, spec, style, box, flags), marked))
            case Kind.Canvas(art, _) =>
                let drawn = env#canvasOf(art, box#rect);
                let shown = if (inner#disabled) Render.fadeBy(disabledOpacity(), drawn) else drawn;
                (next, base1 + 1, add(base1, scope#clip, shown, marked))
            case Kind.Image(sprite, size) =>
                // 余白は size の外に取るので、箱は余白を引いた矩形と size の小さい方。
                let rect = box#rect;
                let pad = Arrange.sidesOf(style, Ui.Gap.None, env#measures#metrics);
                let inside = { x = Float64.max(0.0, rect#size#x - pad#left - pad#right),
                               y = Float64.max(0.0, rect#size#y - pad#top - pad#bottom) };
                let room = { x = Float64.min(size#x, inside#x), y = Float64.min(size#y, inside#y) };
                let center = { x = rect#position#x + pad#left + inside#x * 0.5, y = rect#position#y + pad#top + inside#y * 0.5 };
                let drawn = { at = center, item = Render.fitted(room, Render.sprite(sprite, 0)) } :: Nil;
                let shown = if (inner#disabled) Render.fadeBy(disabledOpacity(), drawn) else drawn;
                (next, base1 + 1, add(base1, scope#clip, shown, marked))
            case Kind.Divider => (next, base1 + 1, add(base1, scope#clip, faceOf(env, Surface.Track, style, box#rect, flags), marked))
            case Kind.Progress(value) =>
                let rect = box#rect;
                let size = rect#size;
                let filled = { size = { x = size#x * Arrange.clamp(value, 0.0, 1.0), y = size#y } | rect };
                let track = add(base1, scope#clip, faceOf(env, Surface.Track, style, rect, flags), marked);
                (next, base1 + 2, add(base1 + 1, scope#clip, faceOf(env, Surface.Fill, style, filled, flags), track))
            case Kind.Panel(surface) =>
                let input = inputOf(env, surface, style, box#rect, flags);
                let face = env#parts#face(input);
                let tint = if (style#selected) selectedTint(env, box#rect, face) else Nil;
                let faced = add(base1, scope#clip, tint, add(base1, scope#clip, face, marked));
                paintChildren(env, {under = Some(input) | inner}, children, next, base1 + 1, faced)
            case Kind.Row(flow) => match flow {
                case RowFlow.Line => paintChildren(env, inner, children, next, base1, marked)
                case RowFlow.Wrap => paintChildren(env, inner, children, next, base1, marked)
                case RowFlow.Overlap => paintOver(env, inner, children, next, base1, marked)
            }
            case Kind.Column => paintChildren(env, inner, children, next, base1, marked)
            case Kind.Grid(_, _) => paintChildren(env, inner, children, next, base1, marked)
            case Kind.Screen => paintChildren(env, inner, children, next, base1, marked)
            case Kind.Stack => paintOver(env, inner, children, next, base1, marked)
            case Kind.ListView(spec) =>
                let rows = List.map(spec#rowAt, List.range(box#first, box#last));
                let view = Option.getWithDefault({ clip = box#rect, drawClip = box#rect, bar = None }, box#view);
                let clip = clipInside(scope#clip, view#drawClip);
                let (after, top, painted) = paintChildren(env, {clip = Some(clip) | inner}, rows, next, base1, marked);
                match view#bar {
                    case None => (after, top, painted)
                    case Some((track, thumb)) =>
                        let grooved = add(base1, scope#clip, faceOf(env, Surface.Track, style, track, flags), painted);
                        let barred = add(base1 + 1, scope#clip, faceOf(env, Surface.Fill, style, thumb, flags), grooved);
                        (after, Int32.max(top, base1 + 2), barred)
                }
        }

    def disabledOpacity(): Float64 = 0.4

    /// 重ならない並びの子。zIndex か動きのある子がいれば、重ねて描く。
    def paintChildren(env: Env[msg], scope: Scope, children: List[Ui.Node[msg]], index: Int32, base: Int32,
                      out: Out): (Int32, Int32, Out) =
        // WhyNot: 動いている子がいる時に同じ段へ描かない — すれ違う行の面が相手の字の下に入り、字が混ざる。
        if (List.exists(isLifted, children) or isMoving(env, children, index)) paintOver(env, scope, children, index, base, out)
        else paintShared(env, scope, children, index, base, base, out)

    /// 子かその下に、このコマで形を変える部品があるか。
    def isMoving(env: Env[msg], children: List[Ui.Node[msg]], index: Int32): Bool =
        if (Vector.isEmpty(env#slots)) false
        else movedBetween(env#slots, index, List.foldLeft((at, c) -> boxesAfter(env, c, at), index, children))

    def movedBetween(slots: Vector[Motion.Slot[msg]], at: Int32, end: Int32): Bool =
        if (at >= end) false
        else Option.nonEmpty(Vector.get(at, slots)#effect) or movedBetween(slots, at + 1, end)

    def isLifted(n: Ui.Node[msg]): Bool =
        let NodeValue.NodeValue(_, style, _, _) = n;
        match style#extra {
            case Some(x) => x#zIndex != 0 or Option.nonEmpty(x#transform) or Option.nonEmpty(x#fan)
            case None => false
        }

    def zOf(n: Ui.Node[msg]): Int32 =
        let NodeValue.NodeValue(_, style, _, _) = n;
        Arrange.zIndexOf(style)

    /// 重なる子。(zIndex, 順) の小さい方から描く。
    def paintOver(env: Env[msg], scope: Scope, children: List[Ui.Node[msg]], index: Int32, base: Int32,
                  out: Out): (Int32, Int32, Out) =
        if (List.forAll(c -> zOf(c) == 0, children)) paintStacked(env, scope, children, index, base, out)
        else {
            let (starts, after) = List.foldLeft((acc, c) -> {
                let (done, at) = acc;
                ((c, at) :: done, boxesAfter(env, c, at))
            }, (Nil, index), children);
            let ordered = starts |> List.map(p -> ((zOf(fst(p)), snd(p)), p)) |> Sort.sortStableBy(fst) |> List.map(snd);
            let (top, painted) = List.foldLeft((acc, p) -> {
                let (level, done) = acc;
                let (c, at) = p;
                let (_, used, one) = paint(env, scope, c, at, level, { marks = Nil | done });
                let (next, flushed) = flushMarks(used, one);
                (next, { marks = done#marks | flushed })
            }, (base, out), ordered);
            (after, top, painted)
        }

    /// n の下の箱を飛ばした次の番号。
    def boxesAfter(env: Env[msg], n: Ui.Node[msg], index: Int32): Int32 =
        let NodeValue.NodeValue(kind, _, _, children) = n;
        match kind {
            case Kind.ListView(spec) =>
                let box = Vector.get(index, env#boxes);
                List.foldLeft((at, i) -> boxesAfter(env, spec#rowAt(i), at), index + 1, List.range(box#first, box#last))
            case _ => List.foldLeft((at, c) -> boxesAfter(env, c, at), index + 1, children)
        }

    /// 重ならない子。どの子も同じ段から描く。
    def paintShared(env: Env[msg], scope: Scope, children: List[Ui.Node[msg]], index: Int32, base: Int32, top: Int32,
                    out: Out): (Int32, Int32, Out) =
        match children {
            case Nil => (index, top, out)
            case c :: rest =>
                let (next, used, painted) = paint(env, scope, c, index, base, out);
                paintShared(env, scope, rest, next, base, Int32.max(top, used), painted)
        }

    /// 重ねる子。子ごとに前の子の上の段から描き、子の中の選択の印もその子の上に置く。
    def paintStacked(env: Env[msg], scope: Scope, children: List[Ui.Node[msg]], index: Int32, base: Int32,
                     out: Out): (Int32, Int32, Out) =
        match children {
            case Nil => (index, base, out)
            case c :: rest =>
                let (next, used, painted) = paint(env, scope, c, index, base, { marks = Nil | out });
                let (top, flushed) = flushMarks(used, painted);
                paintStacked(env, scope, rest, next, top, { marks = out#marks | flushed })
        }

    def inputOf(env: Env[msg], surface: Surface, style: Style, rect: Rect2.Rect2, flags: Flags): UiTheme.FaceInput =
        { surface = surface, rect = rect, flags = flags, variant = style#variant, palette = env#parts#palette }

    def faceOf(env: Env[msg], surface: Surface, style: Style, rect: Rect2.Rect2, flags: Flags): List[Render.PlacedItem] =
        env#parts#face(inputOf(env, surface, style, rect, flags))

    def tintColor(env: Env[msg]): Color = UiTheme.colorOf(UiTheme.Slot.Accent, env#parts#palette)

    def tintOpacity(): Float64 = 0.3

    def tintBox(env: Env[msg], rect: Rect2.Rect2): Render.PlacedItem =
        let box = RawDraw.box(rect#size, tintColor(env), 0);
        { at = rect#position, item = Render.fade(tintOpacity(), box) }

    /// 面の一番広い箱か多角形の形をなぞって選択の色を重ねる。形を持たない面は絵を選択の色にして重ね、絵も無ければ矩形。
    // WhyNot: 面の全部の層へ重ねない — 影と枠の分だけ色が濃くなる。
    def selectedTint(env: Env[msg], rect: Rect2.Rect2, face: List[Render.PlacedItem]): List[Render.PlacedItem] =
        let color = tintColor(env);
        let widest = List.foldLeft((best, placed) -> match shapeTint(color, placed#item) {
            case Some((area, item)) =>
                if (Option.exists(b -> fst(b) >= area, best)) best else Some((area, { item = item | placed }))
            case None => best
        }, None, face);
        match widest {
            case Some((_, tint)) => tint :: Nil
            case None =>
                let pictures = face |> List.filter(placed -> isSprite(placed#item))
                    |> List.map(Render.overItem(Render.tinted(color)));
                if (List.isEmpty(pictures)) tintBox(env, rect) :: Nil
                else Render.fadeBy(tintOpacity(), pictures)
        }

    def isSprite(item: Render.Item): Bool = match item {
        case Render.Item.Sprite(_) => true
        case Render.Item.Clipped(c) => isSprite(c#inner)
        case Render.Item.Text(_) => false
        case Render.Item.Styled(_) => false
        case Render.Item.Box(_) => false
        case Render.Item.Poly(_) => false
        case Render.Item.Shader(_) => false
        case Render.Item.Scene3d(_) => false
        case Render.Item.MultiMesh2d(_) => false
    }

    /// 形を持つ描き物の (面積, 同じ形の選択の色)。見えない物は数えない。
    def shapeTint(color: Color, item: Render.Item): Option[(Float64, Render.Item)] = match item {
        case Render.Item.Box(b) if b#alpha > 0.0 =>
            let radius = Option.map(st -> DrawCmd.styleToSpec(st)#cornerRadius, b#style) |> Option.getWithDefault(0.0);
            let plain = RawDraw.box(b#size, color, 0) |> Render.rounded(radius) |> Render.fade(tintOpacity());
            let turned = match plain {
                case Render.Item.Box(made) => Render.Item.Box({ rotation = b#rotation | made })
                case Render.Item.Sprite(_) => plain
                case Render.Item.Text(_) => plain
                case Render.Item.Styled(_) => plain
                case Render.Item.Poly(_) => plain
                case Render.Item.Clipped(_) => plain
                case Render.Item.Shader(_) => plain
                case Render.Item.Scene3d(_) => plain
                case Render.Item.MultiMesh2d(_) => plain
            };
            Some((b#size#x * b#size#y, turned))
        case Render.Item.Poly(p) if p#alpha > 0.0 =>
            let tint = Render.Item.Poly({ color = color, alpha = tintOpacity(), grad = None, texture = None,
                                          blend = DrawCmd.BlendMode.Normal | p });
            Some((areaOf(p#vertices), tint))
        case Render.Item.Clipped(c) =>
            shapeTint(color, c#inner) |> Option.map(t -> (fst(t), Render.clipped(c#rect, snd(t))))
        case Render.Item.Sprite(_) => None
        case Render.Item.Text(_) => None
        case Render.Item.Styled(_) => None
        case Render.Item.Box(_) => None
        case Render.Item.Poly(_) => None
        case Render.Item.Shader(_) => None
        case Render.Item.Scene3d(_) => None
        case Render.Item.MultiMesh2d(_) => None
    }

    def areaOf(vertices: List[Vec2.Vec2]): Float64 =
        let xs = List.map(v -> v#x, vertices);
        let ys = List.map(v -> v#y, vertices);
        let span = vs -> match vs {
            case first :: rest => List.foldLeft(Float64.max, first, rest) - List.foldLeft(Float64.min, first, rest)
            case Nil => 0.0
        };
        span(xs) * span(ys)

    /// 今の選びの印。テーマが何も描かなければ部品の枠を出す。
    def markOf(env: Env[msg], scope: Scope, kind: Kind[msg], style: Style, box: Box, flags: Flags): List[Render.PlacedItem] =
        let surface = match kind {
            case Kind.Panel(s) => s
            case _ => Option.map(f -> f#surface, scope#under) |> Option.getWithDefault(Surface.Item)
        };
        let input = { surface = surface, rect = box#rect, flags = flags, variant = style#variant, palette = env#parts#palette };
        let drawn = env#parts#mark(input);
        let items =
            if (List.isEmpty(drawn)) frameOf(box#rect, UiTheme.colorOf(UiTheme.Slot.Accent, env#parts#palette), env#parts#corner(input))
            else drawn;
        clipped(scope#clip, items)

    /// 並べた時の置き方を描く。選び・使えない・variant は、字の指定に書いてあればそちらが勝つ。
    def textOf(env: Env[msg], scope: Scope, spec: Typeset.Spec, style: Style, box: Box, flags: Flags): List[Render.PlacedItem] =
        match box#text {
            case None => Nil
            case Some(layout) =>
                let s = Typeset.prepared(env#measures, spec);
                let own = { disabled = flags#disabled or Typeset.enabledOf(s) == Some(false),
                            selected = Option.getWithDefault(flags#selected, Typeset.selectedOf(s)) | flags };
                let color = Look.inkOf(env#parts, { role = s#role, flags = own,
                    variant = Option.getWithDefault(style#variant, Typeset.variantOf(s)), under = scope#under,
                    palette = env#parts#palette });
                let ground = match scope#under {
                    case Some(face) => Ground.Panel(face#surface)
                    case None => Ground.Bare
                };
                let font = Look.textStyleOf(s#role, env#measures#metrics)#font;
                // 親が使えない時も、字の指定に写して描く口へ渡す。
                let shown = if (own#disabled) Typeset.withOpts(o -> {enabled = Some(false) | o}, s) else s;
                Typeset.draw(env#fontOf(font), env#fonts, env#measures, shown, color,
                             Typeset.decorOf(env#parts, s, ground), 0, layout)
        }
}
