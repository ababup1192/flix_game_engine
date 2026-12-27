// 出る・消える・場所が替わる動きを、前のコマの記録と今の並びから 1 コマぶん決める。
// 並べた矩形は変えず、描く時に掛ける拡大・ずれ・濃さだけを返す。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Motion {

    use Ui.{Key, Kind, MotionSpec, PresenceSpec, Style, Timing}
    use Ui.NodeValue
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Arranged, Box}
    use Ui.Internal.IdTable
    use Ui.Internal.IdTable.Table

    /// 点 p は p * scale + offset に出る。reveal は切り開いた矩形・isFree = 祖先の動きを受けない。
    pub type alias Effect = { scale = Float64, offset = Vec2.Vec2, opacity = Float64, reveal = Option[Rect2.Rect2], isFree = Bool }

    /// 前のコマの部品（消える枝と、差し替える前の絵）。
    /// hidden = 中の部品のうち、今の木にも居る物の番号（二重に描かない）。
    pub type alias Old[msg] = { node = Ui.Node[msg], arranged = Arranged, index = Int32, hidden = List[Int32] }

    /// 箱の番号で引く 1 個ぶん。ghosts = この部品の下で消える途中の物。
    pub type alias Slot[msg] = { effect = Option[Effect], swap = Option[(Old[msg], Effect)], ghosts = List[Ghost[msg]] }

    /// parent = 今の並びの親の番号（親ごと消えた物は None で、画面の下に描く）。
    pub type alias Ghost[msg] = { old = Old[msg], effect = Effect, parent = Option[Int32] }

    /// slots は箱の番号の順（何も無いコマは空）。below = 残る祖先の無い物で、画面の下に描く。
    pub type alias Plan[msg] = { slots = Vector[Slot[msg]], below = List[Ghost[msg]], warnings = List[(String, String)] }

    type alias Born = { start = Float64, delay = Float64 }

    /// old = withSwapAt が描く前の絵。
    type alias Move[msg] = { start = Float64, origin = Rect2.Rect2, motion = MotionSpec, old = Option[Old[msg]] }

    /// 置き場所。(親, 兄弟の中の順, 兄弟の数, withTarget の番号)。兄弟の数も入れる: 隣が消えると順の変わらない子も寄る。
    type alias Placement = { parent = String, slot = Int32, siblings = Int32, target = Int32 }

    /// 一覧の行の中の部品が、どの一覧のどの行に居るか。
    type alias Row = { list = String, item = Int32, at = Int32 }

    /// 一覧の見えている行の範囲。list = Layout#rowIds の何番目か。
    type alias Seen = { first = Int32, last = Int32, count = Int32, list = Int32 }

    /// 部品 1 個（鍵の無い物も全部）。parent = 親の見分け（根は空）・count = 子の数・list = 一覧の時の行の範囲。
    /// entry = Layout#entries の番号（動きに関わらない部品は -1）。
    type alias Part = { index = Int32, count = Int32, parent = String, list = Option[Seen], entry = Int32 }

    /// 前のコマの木の 1 個。id = 鍵の見分け・end = 中の箱を飛ばした次の番号。
    type alias Drawn[msg] = { node = Ui.Node[msg], id = Option[String], end = Int32 }

    /// 動きに関わる部品（出方・animated・withStagger を持つ物）の、木の作りが変わらない間は同じ値。
    /// up = 一番近い関わる祖先の番号（無ければ -1）・clock = Ui.clock の番号（実時間は -1）。
    type alias Entry = {
        id = String, index = Int32, up = Int32, isKeyed = Bool, placement = Placement, clock = Int32, row = Option[Row],
        spec = Option[PresenceSpec], motion = Option[MotionSpec], isCarrier = Bool, ownDelay = Float64,
        stagger = Float64, exitDelay = Float64
    }

    /// rect = 今見えている矩形・rest = 自分の出る動きを掛ける前の矩形・shown = 出た割合（0..1）。
    /// k・d・childBase・presenting・isBornNow は子へ渡す物。
    type alias Rec[msg] = {
        rect = Rect2.Rect2, rest = Rect2.Rect2, opacity = Float64, shown = Float64, born = Option[Born],
        move = Option[Move[msg]], childBase = Float64, isBornNow = Bool, k = Float64, d = Vec2.Vec2,
        presenting = Option[Float64]
    }

    type alias Leaving[msg] = {
        ancestors = List[String], isKeyed = Bool, keyed = List[(Int32, String)], old = Old[msg], rest = Rect2.Rect2,
        spec = PresenceSpec, start = Float64, delay = Float64, full = Float64, rect = Rect2.Rect2, opacity = Float64
    }

    /// 木の作りから決まる物。作りが同じコマは作り直さない。
    type alias Layout = {
        entries = Vector[Entry], clockIds = List[String], parts = Table[Part],
        // WhyNot: Seen に idAt を持たせない — 作りが同じコマは Layout を使い回すので、毎コマ今の木の物へ差し替える。
        rowIds = Vector[Int32 -> Int32]
    }

    /// 前のコマと作りが同じ時に、今の木から拾う値（木の順の逆順）。
    type alias Current = { clocks = List[Float64], rowIds = List[Int32 -> Int32] }

    pub type alias State[msg] = {
        time = Float64, cut = Int32, root = Ui.Node[msg], arranged = Arranged, layout = Layout, recs = Vector[Rec[msg]],
        clocks = Vector[Float64], leaving = Table[Leaving[msg]], isSettled = Bool
    }

    pub type alias Shown = { rect = Rect2.Rect2, opacity = Float64 }

    pub def still(): Plan[msg] = { slots = Vector.empty(), below = Nil, warnings = Nil }

    /// (箱の番号, 掛ける形) の列。
    pub def effectsOf(plan: Plan[msg]): List[(Int32, Effect)] =
        Vector.toList(plan#slots) |> List.zipWithIndex |> List.filterMap(p -> Option.map(e -> (fst(p), e), snd(p)#effect))

    pub def swapsOf(plan: Plan[msg]): List[(Int32, (Old[msg], Effect))] =
        Vector.toList(plan#slots) |> List.zipWithIndex |> List.filterMap(p -> Option.map(e -> (fst(p), e), snd(p)#swap))

    pub def ghostsOf(plan: Plan[msg]): List[Ghost[msg]] =
        List.append(plan#below, Vector.toList(plan#slots) |> List.flatMap(x -> x#ghosts))

    /// 1 コマで時計がこれより進んだら、途中を描かず終わった形にする。
    def longestStep(): Float64 = 0.25

    pub def idOf(key: Key): String = match key {
        case Key.Name(name) => "kn" + name
        case Key.Item(name, number) => "ki" + name + "#" + Int32.toString(number)
    }

    /// 鍵の部品の、今見えている矩形と濃さ。
    pub def shownOf(key: Key, s: State[msg]): Option[Shown] =
        let id = idOf(key);
        Vector.zip(s#layout#entries, s#recs) |> Vector.find(pair -> fst(pair)#id == id)
            |> Option.map(pair -> { rect = snd(pair)#rect, opacity = snd(pair)#opacity })

    /// 消える途中の鍵の部品の矩形と濃さ。
    pub def leavingOf(key: Key, s: State[msg]): Option[Shown] =
        IdTable.findIn(idOf(key), s#leaving) |> Option.map(r -> { rect = r#rect, opacity = r#opacity })

    /// 控えている部品と消える途中の物の数。
    pub def sizeOf(s: State[msg]): Int32 = Vector.length(s#recs) + Vector.length(s#leaving)

    /// now は実時間の秒・cut は World を読み込んだり巻き戻したりするたびに替わる番号（替わったコマは終わった形）。
    /// prev が None で cut が 0 なら起動の画面で、部品は出る動きをする。
    pub def step(prev: Option[State[msg]], now: Float64, cut: Int32, root: Ui.Node[msg], arranged: Arranged): (State[msg], Plan[msg]) =
        match prev {
            case Some(p) if isUsed(p) =>
                match currentIfSame(p#root, p#arranged, root, arranged) {
                    case None => evaluate(prev, now, cut, root, arranged, None)
                    case Some(current) =>
                        let layout = { rowIds = List.toVector(List.reverse(current#rowIds)) | p#layout };
                        let clocks = List.toVector(List.reverse(current#clocks));
                        if (p#isSettled and p#cut == cut and isSameRects(p#arranged, arranged))
                            // 何も動いておらず、何も替わっていない: 記録はそのまま使える。
                            ({ time = now, root = root, arranged = arranged, layout = layout, clocks = clocks | p }, still())
                        else evaluate(Some({ layout = layout | p }), now, cut, root, arranged, Some(clocks))
                }
            case _ =>
                if (usesMotion(root, arranged))
                    evaluate(Option.map(withRows, prev), now, cut, root, arranged, None)
                else ({ time = now, cut = cut, root = root, arranged = arranged, layout = emptyLayout(), recs = Vector.empty(),
                        clocks = Vector.empty(), leaving = Vector.empty(), isSettled = true }, still())
        }

    /// 動きの無かったコマの一覧の範囲。送りで入った行を「現れた」に数えないために要る。
    // WhyNot: 動きの無いコマで毎回読まない — 動きを使わない画面が毎コマ部品の見分けを作ることになる。
    def withRows(p: State[msg]): State[msg] =
        let (found, _) = read(p#root, p#arranged);
        // WhyNot: entry の番号を残さない — p の entries と recs は差し替えないので、指す先が無い。
        let parts = Vector.map(pair -> (fst(pair), { entry = -1 | snd(pair) }), found#parts);
        { layout = { parts = parts, rowIds = found#rowIds | p#layout } | p }

    def isUsed(p: State[msg]): Bool =
        not Vector.isEmpty(p#layout#entries) or not Vector.isEmpty(p#leaving)

    def hasMotion(style: Style): Bool = match style#extra {
        case Some(x) => Option.nonEmpty(x#presence) or Option.nonEmpty(x#motion)
        case None => false
    }

    def usesMotion(root: Ui.Node[msg], arranged: Arranged): Bool =
        def go(n: Ui.Node[msg], index: Int32): (Int32, Bool) = {
            let NodeValue.NodeValue(kind, style, _, children) = n;
            if (hasMotion(style)) (index, true)
            else match kind {
                case Kind.ListView(spec) =>
                    let box = Vector.get(index, arranged#boxes);
                    List.foldLeft((done, i) -> if (snd(done)) done else go(spec#rowAt(i), fst(done)), (index + 1, false),
                                  List.range(box#first, box#last))
                case _ => List.foldLeft((done, c) -> if (snd(done)) done else go(c, fst(done)), (index + 1, false), children)
            }
        };
        snd(go(root, 0))

    def emptyLayout(): Layout =
        { entries = Vector.empty(), clockIds = Nil, parts = Vector.empty(), rowIds = Vector.empty() }

    // ── 作りが同じか ──

    def isSameRects(a: Arranged, b: Arranged): Bool =
        Vector.length(a#boxes) == Vector.length(b#boxes) and
        Vector.forAll(pair -> isSameRect(fst(pair)#rect, snd(pair)#rect), Vector.zip(a#boxes, b#boxes))

    def isSameRect(a: Rect2.Rect2, b: Rect2.Rect2): Bool =
        a#position#x == b#position#x and a#position#y == b#position#y and a#size#x == b#size#x and a#size#y == b#size#y

    /// 動きに関わる作り（子の数・鍵・絵の名前・一覧の行・出方と animated の指定）が同じなら、今の Ui.clock の値と一覧の行の番号の口を返す。
    def currentIfSame(a: Ui.Node[msg], aArranged: Arranged, b: Ui.Node[msg], bArranged: Arranged): Option[Current] =
        if (Vector.length(aArranged#boxes) != Vector.length(bArranged#boxes)) None
        else sameNode(a, aArranged, b, bArranged, 0, { clocks = Nil, rowIds = Nil }) |> Option.map(snd)

    def sameNode(a: Ui.Node[msg], aArranged: Arranged, b: Ui.Node[msg], bArranged: Arranged, index: Int32,
                 current: Current): Option[(Int32, Current)] =
        let NodeValue.NodeValue(kindA, styleA, _, childrenA) = a;
        let NodeValue.NodeValue(kindB, styleB, _, childrenB) = b;
        if (styleA#key != styleB#key) None
        else match matchingClocks(styleA, styleB, current#clocks) {
            case None => None
            case Some(clocks) =>
            let found = { clocks = clocks | current };
            match (kindA, kindB) {
                case (Kind.ListView(x), Kind.ListView(y)) =>
                    let boxA = Vector.get(index, aArranged#boxes);
                    let boxB = Vector.get(index, bArranged#boxes);
                    if (x#name != y#name or x#count != y#count or boxA#first != boxB#first or boxA#last != boxB#last) None
                    else List.foldLeft((done, i) -> Option.flatMap(pair ->
                        if (x#idAt(i) != y#idAt(i)) None
                        else sameNode(x#rowAt(i), aArranged, y#rowAt(i), bArranged, fst(pair), snd(pair)), done),
                        Some((index + 1, { rowIds = y#idAt :: found#rowIds | found })), List.range(boxB#first, boxB#last))
                case (Kind.ListView(_), _) => None
                case (_, Kind.ListView(_)) => None
                case (Kind.Canvas(artA, _), Kind.Canvas(artB, _)) =>
                    if (artA == artB) Some((index + 1, found)) else None
                case (Kind.Canvas(_, _), _) => None
                case (_, Kind.Canvas(_, _)) => None
                case _ =>
                    if (isNothing(a) != isNothing(b)) None
                    else sameChildren(childrenA, aArranged, childrenB, bArranged, index + 1, found)
            }
        }

    def sameChildren(a: List[Ui.Node[msg]], aArranged: Arranged, b: List[Ui.Node[msg]], bArranged: Arranged, index: Int32,
                     current: Current): Option[(Int32, Current)] =
        match (a, b) {
            case (Nil, Nil) => Some((index, current))
            case (x :: xs, y :: ys) => match sameNode(x, aArranged, y, bArranged, index, current) {
                case Some((next, found)) => sameChildren(xs, aArranged, ys, bArranged, next, found)
                case None => None
            }
            case _ => None
        }

    def matchingClocks(a: Style, b: Style, clocks: List[Float64]): Option[List[Float64]] =
        match (a#extra, b#extra) {
            case (None, None) => Some(clocks)
            case _ =>
                let x = Arrange.extraOf(a);
                let y = Arrange.extraOf(b);
                if (not isSameSpec(isSamePresence, x#presence, y#presence) or not isSameSpec(isSameTiming, x#motion, y#motion)) None
                else match (x#clock, y#clock) {
                    case (None, None) => Some(clocks)
                    case (Some(_), Some(t)) => Some(t :: clocks)
                    case _ => None
                }
        }

    // WhyNot: record どうしを != で比べない — record には Eq が無い。
    def isSameSpec(same: (a, a) -> Bool, x: Option[a], y: Option[a]): Bool = match (x, y) {
        case (None, None) => true
        case (Some(p), Some(q)) => same(p, q)
        case _ => false
    }

    def isSameTiming(a: MotionSpec, b: MotionSpec): Bool =
        a#seconds == b#seconds and a#timing == b#timing and a#arc == b#arc and a#swapAt == b#swapAt and
        a#isScaled == b#isScaled and a#target == b#target and a#isFixed == b#isFixed

    def isSamePresence(a: PresenceSpec, b: PresenceSpec): Bool =
        isSameTiming(a#motion, b#motion) and a#slide#x == b#slide#x and a#slide#y == b#slide#y and
        a#scaleFrom == b#scaleFrom and a#isReveal == b#isReveal and a#delay == b#delay and a#stagger == b#stagger and
        a#isFromLast == b#isFromLast

    def isNothing(n: Ui.Node[msg]): Bool =
        let NodeValue.NodeValue(kind, _, _, _) = n;
        match kind {
            case Kind.Nothing => true
            case _ => false
        }

    // ── 作りを読む ──

    /// 親から受け継ぐ物。place = 子の並びの中の順（none も数える。鍵の無い部品の見分け）・slot と siblings = none を除いた順と数・
    /// given = 親の withStagger が配った出方。
    type alias Branch = {
        parent = String, place = Int32, slot = Int32, siblings = Int32, up = Int32, clock = Int32, row = Option[Row],
        given = Option[PresenceSpec], stagger = Float64, exitDelay = Float64
    }

    type alias Found = {
        entries = List[Entry], count = Int32, clockIds = List[String], clocks = List[Float64], clockCount = Int32,
        parts = List[(String, Part)], owners = Table[Int32], rowIds = List[Int32 -> Int32], listCount = Int32
    }

    def read(root: Ui.Node[msg], arranged: Arranged): (Layout, Vector[Float64]) =
        let top = { parent = "", place = 0, slot = 0, siblings = 1, up = -1, clock = -1, row = None, given = None,
                    stagger = 0.0, exitDelay = 0.0 };
        let empty = { entries = Nil, count = 0, clockIds = Nil, clocks = Nil, clockCount = 0,
                      parts = Nil, owners = ownersOf(root, arranged), rowIds = Nil, listCount = 0 };
        let (_, found) = readNode(arranged, top, None, root, 0, empty);
        ({ entries = List.toVector(List.reverse(found#entries)), clockIds = List.reverse(found#clockIds),
           parts = IdTable.tableOf(found#parts),
           rowIds = List.toVector(List.reverse(found#rowIds)) },
         List.toVector(List.reverse(found#clocks)))

    /// 鍵（か 1 枚だけの絵の名前）で見分ける部品のうち、各見分けを最初に使う箱の番号。
    def ownersOf(root: Ui.Node[msg], arranged: Arranged): Table[Int32] =
        let (_, found) = claimsUnder(arranged, None, root, 0, { keyed = Nil, arts = Nil, canvases = Nil });
        let canvases = IdTable.sortedOf(found#canvases);
        let arts = List.filter(pair -> IdTable.isSingle(fst(pair), canvases), found#arts);
        // 同じ見分けは番号の小さい方を残すので、番号の順に並べてから表にする。
        IdTable.tableOf(Sort.sortStableWith((a, b) -> Order.compare(snd(a), snd(b)), List.append(found#keyed, arts)))

    /// canvases = 全部の絵の名前・arts = そのうち鍵の無い物（どれも (見分け, 箱の番号)）。
    type alias Claims = { keyed = List[(String, Int32)], arts = List[(String, Int32)], canvases = List[(String, Int32)] }

    def claimsUnder(arranged: Arranged, forced: Option[String], n: Ui.Node[msg], index: Int32,
                    found: Claims): (Int32, Claims) =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let id = match forced {
            case Some(_) => forced
            case None => Option.map(idOf, style#key)
        };
        let here = match id {
            case Some(x) => { keyed = (x, index) :: found#keyed | found }
            case None => found
        };
        match kind {
            case Kind.Canvas(art, _) =>
                let name = idOf(art);
                let counted = { canvases = (name, index) :: here#canvases | here };
                (index + 1, if (Option.isEmpty(id)) { arts = (name, index) :: counted#arts | counted } else counted)
            case Kind.ListView(spec) =>
                let box = Vector.get(index, arranged#boxes);
                List.foldLeft((done, i) ->
                    claimsUnder(arranged, Some(idOf(Ui.Key.Item(spec#name, spec#idAt(i)))), spec#rowAt(i), fst(done), snd(done)),
                    (index + 1, here), List.range(box#first, box#last))
            case _ => List.foldLeft((done, c) -> claimsUnder(arranged, None, c, fst(done), snd(done)), (index + 1, here), children)
        }

    def readNode(arranged: Arranged, branch: Branch, forced: Option[String], n: Ui.Node[msg], index: Int32,
                 found: Found): (Int32, Found) =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let (id, isKeyed) = match forced {
            case Some(rowId) => (rowId, true)
            case None => idFor(found#owners, branch, kind, style, index)
        };
        let extra = style#extra;
        let own = Option.flatMap(x -> x#presence, extra);
        let motion = Option.flatMap(x -> x#motion, extra);
        let spec = match own {
            case Some(s) => Some(s)
            case None => branch#given
        };
        let stagger = Option.flatMap(s -> s#stagger, own);
        // 動かすのは withStagger を持たない出方の部品。持つ部品は子へ配るだけ。
        let moving = if (Option.nonEmpty(stagger)) None else spec;
        // 配る側も記録に入れる（入れないと毎コマ「今出た」になり、後から足した子まで待つ）。
        let isEntry = Option.nonEmpty(moving) or Option.nonEmpty(motion) or Option.nonEmpty(stagger);
        let (clock, clocked) = match Option.flatMap(x -> x#clock, extra) {
            case Some(t) => (found#clockCount, { clockIds = id :: found#clockIds, clocks = t :: found#clocks,
                                                 clockCount = found#clockCount + 1 | found })
            case None => (branch#clock, found)
        };
        let listed =
            if (not isEntry) clocked
            else {
                let target = match motion {
                    case Some(m) => m#target
                    case None => 0
                };
                let entry = {
                    id = id, index = index, up = branch#up, isKeyed = isKeyed,
                    placement = { parent = branch#parent, slot = branch#slot, siblings = branch#siblings, target = target },
                    clock = clock, row = branch#row, spec = moving, motion = motion, isCarrier = Option.nonEmpty(stagger),
                    ownDelay = match spec {
                        case Some(s) => s#delay
                        case None => 0.0
                    },
                    stagger = branch#stagger, exitDelay = branch#exitDelay
                };
                { entries = entry :: clocked#entries, count = clocked#count + 1 | clocked }
            };
        let part = { index = index, count = 0, parent = branch#parent, list = None,
                     entry = if (isEntry) clocked#count else -1 };
        let under = {
            parent = id, up = if (isEntry) clocked#count else branch#up, clock = clock, given = None, stagger = 0.0,
            exitDelay = 0.0 | branch
        };
        match kind {
            case Kind.ListView(list) =>
                let box = Vector.get(index, arranged#boxes);
                let count = box#last - box#first;
                let seen = { first = box#first, last = box#last, count = list#count, list = listed#listCount };
                let withList = {
                    parts = (id, { count = list#count, list = Some(seen) | part }) :: listed#parts,
                    rowIds = list#idAt :: listed#rowIds, listCount = listed#listCount + 1 | listed
                };
                List.foldLeft((done, i) -> {
                    let (at, more) = done;
                    let child = list#rowAt(i);
                    let item = list#idAt(i);
                    let base = {
                        place = i, slot = i, siblings = list#count, row = Some({ list = id, item = item, at = i }) | under
                    };
                    readNode(arranged, staggered(child, own, i - box#first, count, base),
                             Some(idOf(Ui.Key.Item(list#name, item))), child, at, more)
                }, (index + 1, withList), List.range(box#first, box#last))
            case _ =>
                let count = List.count(c -> not isNothing(c), children);
                let counted = { parts = (id, { count = List.length(children) | part }) :: listed#parts | listed };
                let (at, _, _, done) = List.foldLeft((acc, c) -> {
                    let (i, place, slot, more) = acc;
                    let base = { place = place, slot = slot, siblings = count | under };
                    let (after, next) = readNode(arranged, staggered(c, own, slot, count, base), None, c, i, more);
                    (after, place + 1, if (isNothing(c)) slot else slot + 1, next)
                }, (index + 1, 0, 0, counted), children);
                (at, done)
        }

    /// 親の withStagger があれば、slot 番目の子へ出方と遅れを配る。
    def staggered(child: Ui.Node[msg], own: Option[PresenceSpec], slot: Int32, count: Int32, under: Branch): Branch =
        match own {
            case Some(spec) => match spec#stagger {
                case Some(seconds) if not isNothing(child) =>
                    let order = if (spec#isFromLast) count - 1 - slot else slot;
                    let given = { stagger = None, delay = 0.0 | spec };
                    { given = Some(given), stagger = seconds * Int32.toFloat64(order),
                      exitDelay = seconds * Int32.toFloat64(count - 1 - order) | under }
                case _ => under
            }
            case None => under
        }

    /// (部品の見分け, 鍵で見分けたか)。
    def idFor(owners: Table[Int32], branch: Branch, kind: Ui.Kind[msg], style: Style, index: Int32): (String, Bool) =
        let keyed = match style#key {
            case Some(k) => Some(idOf(k))
            case None => match kind {
                case Kind.Canvas(art, _) => Some(idOf(art))
                case _ => None
            }
        };
        match keyed {
            case Some(id) if IdTable.findIn(id, owners) == Some(index) => (id, true)
            case _ => (branch#parent + "/" + Int32.toString(branch#place), false)
        }

    /// 木の全部を 1 回だけ歩いて、箱の番号で引ける列にする。
    def drawnNodes(root: Ui.Node[msg], arranged: Arranged): Vector[Drawn[msg]] = region rc {
        let done = Array.repeat(rc, Vector.length(arranged#boxes), { node = root, id = None, end = 0 });
        discard drawnUnder(done, arranged, None, root, 0);
        Array.toVector(done)
    }

    def drawnUnder(done: Array[Drawn[msg], r], arranged: Arranged, forced: Option[String], n: Ui.Node[msg],
                   index: Int32): Int32 \ Read[r] + Write[r] =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let id = match forced {
            case Some(_) => forced
            case None => Option.map(idOf, style#key)
        };
        let end = match kind {
            case Kind.ListView(spec) =>
                let box = Vector.get(index, arranged#boxes);
                List.foldLeft((at, i) -> drawnUnder(done, arranged, Some(idOf(Ui.Key.Item(spec#name, spec#idAt(i)))),
                                                    spec#rowAt(i), at), index + 1, List.range(box#first, box#last))
            case _ => List.foldLeft((at, c) -> drawnUnder(done, arranged, None, c, at), index + 1, children)
        };
        Array.put({ node = n, id = id, end = end }, index, done);
        end

    def oldAt(olds: Vector[Drawn[msg]], arranged: Arranged, index: Int32): Old[msg] =
        { node = Vector.get(index, olds)#node, arranged = arranged, index = index, hidden = Nil }

    /// index の部品の中にある、鍵の付いた物の (番号, 見分け)。
    def keyedUnder(olds: Vector[Drawn[msg]], index: Int32): List[(Int32, String)] =
        List.range(index + 1, Vector.get(index, olds)#end)
            |> List.filterMap(i -> Option.map(id -> (i, id), Vector.get(i, olds)#id))

    /// 近い方から順の祖先の見分け。
    def ancestorsOf(parts: Table[Part], id: String): List[String] =
        match IdTable.findIn(id, parts) {
            case Some(part) if part#parent != "" => part#parent :: ancestorsOf(parts, part#parent)
            case _ => Nil
        }

    // ── 1 コマ進める ──

    /// 前と今の、全部の部品の表。
    type alias Parts = { before = Table[Part], now = Table[Part] }

    type alias Env[msg] = {
        now = Float64, prev = Option[State[msg]], isLate = Bool, arranged = Arranged, entries = Vector[Entry],
        clocks = Vector[Float64], clocksBefore = Vector[Option[Float64]],
        // 子の数が替わった部品。その下の鍵の無い部品は、どれがどれか分からないので動かさない。
        unstable = Option[Parts],
        // 作りが替わったコマ（前のコマの記録は番号でなく見分けで引く）。
        isRebuilt = Bool,
        // 前のコマの木。差し替える絵か消える絵が要る時にだけ歩く。
        olds = Option[Lazy[Vector[Drawn[msg]]]]
    }

    def evaluate(prev: Option[State[msg]], now: Float64, cut: Int32, root: Ui.Node[msg], arranged: Arranged,
                 sameClocks: Option[Vector[Float64]]): (State[msg], Plan[msg]) =
        let isLate = match prev {
            case Some(p) => p#cut != cut or now < p#time or now - p#time > longestStep()
            case None => cut != 0
        };
        let (layout, clocks) = match (prev, sameClocks) {
            case (Some(p), Some(found)) => (p#layout, found)
            case _ => read(root, arranged)
        };
        let isSame = Option.nonEmpty(sameClocks);
        let clocksBefore = match prev {
            case None => Vector.map(_ -> None, clocks)
            case Some(p) =>
                if (isSame) Vector.map(t -> Some(t), p#clocks)
                else {
                    let had = IdTable.tableOf(List.reverse(List.zip(p#layout#clockIds, Vector.toList(p#clocks))));
                    layout#clockIds |> List.map(id -> IdTable.findIn(id, had)) |> List.toVector
                }
        };
        let unstable = match prev {
            case Some(p) if not isSame and not Vector.isEmpty(p#layout#entries) =>
                Some({ before = p#layout#parts, now = layout#parts })
            case _ => None
        };
        let env = { now = now, prev = prev, isLate = isLate, arranged = arranged, entries = layout#entries, clocks = clocks,
                    clocksBefore = clocksBefore, unstable = unstable, isRebuilt = not isSame,
                    olds = Option.map(p -> lazy drawnNodes(p#root, p#arranged), prev) };
        let (recs, effects, swaps, warnings) = evaluateAll(env);
        let (leaving, unnamed) = match prev {
            case Some(p) if not isLate => leavingFor(p, env, layout, isSame)
            case _ => (Vector.empty(), Nil)
        };
        let ghosts = Vector.toList(leaving) |> List.map(pair -> { let l = snd(pair); {
            old = { hidden = hiddenIn(layout#parts, l#keyed) | l#old },
            effect = ghostEffect(l, now),
            parent = List.findMap(id -> IdTable.findIn(id, layout#parts) |> Option.map(x -> x#index), l#ancestors)
        }});
        let isSettled = List.isEmpty(effects) and List.isEmpty(swaps) and Vector.isEmpty(leaving) and
                        Vector.forAll(r -> Option.isEmpty(r#born) and Option.isEmpty(r#move), recs);
        let (below, placed) = List.partition(g -> Option.isEmpty(g#parent), ghosts);
        let slots =
            if (List.isEmpty(effects) and List.isEmpty(swaps) and List.isEmpty(placed)) Vector.empty()
            else slotsOf(Vector.length(arranged#boxes), effects, swaps, placed);
        ({ time = now, cut = cut, root = root, arranged = arranged, layout = layout, recs = recs, clocks = clocks,
           leaving = leaving, isSettled = isSettled },
         { slots = slots, below = below, warnings = List.append(warnings, unnamed) })

    def hiddenIn(parts: Table[Part], keyed: List[(Int32, String)]): List[Int32] =
        List.filterMap(p -> if (IdTable.has(snd(p), parts)) Some(fst(p)) else None, keyed)

    def slotsOf(count: Int32, effects: List[(Int32, Effect)], swaps: List[(Int32, (Old[msg], Effect))],
                ghosts: List[Ghost[msg]]): Vector[Slot[msg]] = region rc {
        let slots = Array.repeat(rc, count, { effect = None, swap = None, ghosts = Nil });
        let change = (i, f) -> Array.put(f(Array.get(i, slots)), i, slots);
        List.forEach(p -> change(fst(p), x -> { effect = Some(snd(p)) | x }), effects);
        List.forEach(p -> change(fst(p), x -> { swap = Some(snd(p)) | x }), swaps);
        List.forEach(g -> change(Option.getWithDefault(0, g#parent), x -> { ghosts = g :: x#ghosts | x }),
                     List.reverse(ghosts));
        Array.toVector(slots)
    }

    /// 祖先が先に並ぶので、順に決めれば子は親の答えを引ける。
    def evaluateAll(env: Env[msg]):
            (Vector[Rec[msg]], List[(Int32, Effect)], List[(Int32, (Old[msg], Effect))], List[(String, String)]) = region rc {
        let done = MutList.empty(rc);
        let (effects, swaps, warnings) = Vector.foldLeft((acc, at) -> {
            let (effects, swaps, warnings) = acc;
            let entry = Vector.get(at, env#entries);
            let parent = if (entry#up < 0) None else Some(MutList.get(entry#up, done));
            let one = recOf(env, at, entry, parent);
            MutList.push(one#rec, done);
            let shapedNow = match one#effect {
                case Some(effect) => (entry#index, effect) :: effects
                case None => effects
            };
            let swapped = match one#swap {
                case Some(pair) => (entry#index, pair) :: swaps
                case None => swaps
            };
            (shapedNow, swapped, List.append(one#warnings, warnings))
        }, (Nil, Nil, Nil), Vector.range(0, Vector.length(env#entries)));
        (MutList.toVector(done), effects, swaps, warnings)
    }

    type alias One[msg] = {
        rec = Rec[msg], effect = Option[Effect], swap = Option[(Old[msg], Effect)], warnings = List[(String, String)]
    }

    def positionOf(idAt: Int32 -> Int32, item: Int32, at: Int32, count: Int32): Option[Int32] =
        if (at >= count) None
        else if (idAt(at) == item) Some(at)
        else positionOf(idAt, item, at + 1, count)

    /// 一覧に居るが、見えている行の範囲の外。
    def isScrolledAway(layout: Layout, row: Option[Row]): Bool =
        match row {
            case None => false
            case Some(r) => match IdTable.findIn(r#list, layout#parts) |> Option.flatMap(x -> x#list) {
                case None => false
                case Some(seen) =>
                    let idAt = Vector.get(seen#list, layout#rowIds);
                    // 並びが替わっていなければ、前と同じ位置を見るだけで済む。
                    let now = if (r#at < seen#count and idAt(r#at) == r#item) Some(r#at)
                              else positionOf(idAt, r#item, 0, seen#count);
                    Option.exists(at -> at < seen#first or at >= seen#last, now)
            }
        }

    /// id の部品か、その鍵の無い祖先の並びが替わったか。
    def isShifted(unstable: Option[Parts], id: String): Bool =
        isResized(unstable, id) or Option.exists(above -> isShifted(unstable, above), unkeyedParentOf(id))

    /// 子の数が替わった。
    // WhyNot: 根の重ね "/0" は数えない — modal の開け閉めで子の数が替わる（Press.framed）。画面の中身の並びではない。
    def isResized(unstable: Option[Parts], id: String): Bool =
        id != "/0" and Option.exists(parts -> match (IdTable.findIn(id, parts#before), IdTable.findIn(id, parts#now)) {
            case (Some(a), Some(b)) => a#count != b#count
            case _ => false
        }, unstable)

    /// 鍵の無い部品の見分けは「親/番号」。
    def unkeyedParentOf(id: String): Option[String] =
        String.indexOfRight(substr = "/", id) |> Option.flatMap(at ->
            if (Option.isEmpty(Int32.fromString(String.dropLeft(at + 1, id)))) None
            else Some(String.takeLeft(at, id)))

    /// id が動きに関わる部品なら、Layout#entries の番号。
    def entryOf(layout: Layout, id: String): Option[Int32] =
        IdTable.findIn(id, layout#parts) |> Option.flatMap(part -> if (part#entry < 0) None else Some(part#entry))

    def recOf(env: Env[msg], at: Int32, entry: Entry, parent: Option[Rec[msg]]): One[msg] =
        let rect = Vector.get(entry#index, env#arranged#boxes)#rect;
        let (time, isStopped, isClockJumped) =
            if (entry#clock < 0) (env#now, false, false)
            else {
                let t = Vector.get(entry#clock, env#clocks);
                let before = Vector.get(entry#clock, env#clocksBefore);
                (t, before == Some(t), Option.exists(b -> t < b or t - b > longestStep(), before))
            };
        // 並びが替わった所の鍵の無い部品は、どれが残ったのか分からない。
        let isLost = not entry#isKeyed and isShifted(env#unstable, entry#placement#parent);
        let before = match env#prev {
            case Some(p) if env#isRebuilt => entryOf(p#layout, entry#id) |> Option.map(e -> {
                let old = Vector.get(e, p#layout#entries);
                (old#placement, old#index, Vector.get(e, p#recs))
            })
            case found => Option.map(p -> (entry#placement, entry#index, Vector.get(at, p#recs)), found)
        };
        let isNew = Option.isEmpty(before);
        let returning = if (isNew) Option.flatMap(p -> IdTable.findIn(entry#id, p#leaving), env#prev) else None;
        let isJumped = env#isLate or isClockJumped or isLost;
        // 送りで範囲の外から来た行は「現れた」に数えない。
        let isScrolledIn = isNew and Option.exists(p -> isScrolledAway(p#layout, entry#row), env#prev);
        let givenDelay = if (Option.exists(r -> r#isBornNow, parent)) entry#stagger else 0.0;
        let inherited = match parent {
            case Some(r) => r#childBase
            case None => 0.0
        };
        let delay = inherited + givenDelay + entry#ownDelay;
        let born0 = match entry#spec {
            case None => None
            case Some(s) =>
                if (isJumped or isScrolledIn) None
                else match before {
                    case Some((_, _, r)) => r#born
                    case None => match returning {
                        case Some(l) =>
                            Some({ start = time - delay - leftOver(l, env#now) * s#motion#seconds, delay = delay })
                        case None => if (isStopped) None else Some({ start = time, delay = delay })
                    }
                }
        };
        // 止まった時計の枝に出た部品が、濃さ 0 のまま残らないようにする。
        let born = if (isStopped and Option.exists(b -> b#start == time, born0)) None else born0;
        let q = match (entry#spec, born) {
            case (Some(s), Some(b)) => progressOf(s#motion, b, time)
            case _ => 1.0
        };
        let running = if (q < 1.0) born else None;
        let move0 =
            if (isJumped or not entry#isKeyed) None
            else match before {
                case Some((placement, index, r)) => match entry#motion {
                    case Some(m) if not isSamePlacement(placement, entry#placement) =>
                        let old =
                            if (m#swapAt > 0.0)
                                Option.map(p -> oldAt(force Option.getWithDefault(lazy Vector.empty(), env#olds), p#arranged, index), env#prev)
                            else None;
                        Some({ start = time, origin = r#rect, motion = m, old = old })
                    case _ => r#move
                }
                // 消える途中で別の場所に戻った物は、見えていた場所から寄る。
                case None => match (returning, entry#spec) {
                    case (Some(l), Some(s)) if not isSameRect(l#rest, rect) =>
                        Some({ start = time, origin = l#rest, motion = s#motion, old = None })
                    case _ => None
                }
            };
        let move = if (isStopped and Option.exists(m -> m#start == time, move0)) None else move0;
        let progress = match move {
            case Some(mv) => progressOf(mv#motion, { start = mv#start, delay = 0.0 }, time)
            case None => 1.0
        };
        let running2 = if (progress < 1.0) move else None;
        let presentingAbove = Option.flatMap(r -> r#presenting, parent);
        // 引き継いだ部品は、後から始まった祖先の出方を受けない。
        let isFree = match (running2, presentingAbove) {
            case (Some(mv), Some(since)) => since >= mv#start
            case _ => false
        };
        let (pk, pd) = match parent {
            case Some(r) if not isFree => (r#k, r#d)
            case _ => (1.0, { x = 0.0, y = 0.0 })
        };
        let (moveK, moveD, swap) = match running2 {
            case Some(mv) => movedShape(mv, progress, rect, pk, pd, isFree)
            case None => (1.0, { x = 0.0, y = 0.0 }, None)
        };
        let appearing = match (entry#spec, running) {
            case (Some(s), Some(_)) => Some(presenceEffect(s, q, rect))
            case _ => None
        };
        // 自分の形 = 出方を掛けてから移動。
        let (ek, ed, opacity, reveal) = match appearing {
            case Some(a) =>
                (moveK * a#scale,
                 { x = moveK * a#offset#x + moveD#x, y = moveK * a#offset#y + moveD#y },
                 a#opacity, Option.map(r -> moved(moveK, moveD, r), a#reveal))
            case None => (moveK, moveD, 1.0, None)
        };
        let effect =
            if (Option.nonEmpty(appearing) or Option.nonEmpty(running2))
                Some({ scale = ek, offset = ed, opacity = opacity, reveal = reveal, isFree = isFree })
            else None;
        let (tk, td) = (pk * ek, { x = pk * ed#x + pd#x, y = pk * ed#y + pd#y });
        let (rk, rd) = (pk * moveK, { x = pk * moveD#x + pd#x, y = pk * moveD#y + pd#y });
        // 子の遅れは、一緒に出る祖先の始まりから数える。
        let isBornNow = isNew and not env#isLate and not isStopped and not isScrolledIn;
        let childBase =
            if (entry#isCarrier or Option.nonEmpty(entry#spec)) (if (isBornNow) delay else 0.0)
            else inherited;
        let presenting = match born {
            case Some(b) if Option.nonEmpty(running) => Some(b#start)
            case _ => presentingAbove
        };
        { rec = { rect = moved(tk, td, rect), rest = moved(rk, rd, rect), opacity = opacity, shown = q, born = running,
                  move = running2, childBase = childBase, isBornNow = isBornNow, k = tk, d = td, presenting = presenting },
          effect = effect, swap = swap, warnings = warningsOf(entry) }

    def warningsOf(entry: Entry): List[(String, String)] =
        let unnamed =
            if (not entry#isKeyed and Option.nonEmpty(entry#motion))
                ("ui animated ${entry#id}", "ui: Ui.animated の部品に Ui.key が無い（MissingKey。動かさず置く）") :: Nil
            else if (not entry#isKeyed and Option.nonEmpty(entry#spec))
                missingKey(entry#placement#parent) :: Nil
            else Nil;
        if (Option.exists(m -> m#isFixed, entry#motion) or Option.exists(s -> s#motion#isFixed, entry#spec))
            ("ui keyframes", "ui: Ui.Motion.keyframes の端を (0, 0) と (1, 1) に直した") :: unnamed
        else unnamed

    def missingKey(parent: String): (String, String) =
        ("ui presence ${parent}", "ui: Ui.presence の部品に Ui.key が無い（MissingKey。並びが変わると動かさず置く）")

    /// (拡大, ずれ, 差し替え前の絵)。祖先の拡大 pk とずれ pd を戻した、この部品の座標で返す。
    def movedShape(mv: Move[msg], progress: Float64, rect: Rect2.Rect2, pk: Float64, pd: Vec2.Vec2,
                   isFree: Bool): (Float64, Vec2.Vec2, Option[(Old[msg], Effect)]) =
        let m = mv#motion;
        let dest = moved(pk, pd, rect);
        let e = curveAt(m#timing, progress);
        let a = centerOf(mv#origin);
        let b = centerOf(dest);
        let up = m#arc * 4.0 * e * (1.0 - e);
        let center = { x = a#x + (b#x - a#x) * e, y = a#y + (b#y - a#y) * e - up };
        let small = if (m#isScaled and dest#size#x > 0.0 and dest#size#y > 0.0)
                        Float64.min(mv#origin#size#x / dest#size#x, mv#origin#size#y / dest#size#y)
                    else 1.0;
        let s = small + (1.0 - small) * e;
        let visual = { position = { x = center#x - dest#size#x * s * 0.5, y = center#y - dest#size#y * s * 0.5 },
                       size = { x = dest#size#x * s, y = dest#size#y * s } };
        let local = moved(1.0 / pk, { x = -pd#x / pk, y = -pd#y / pk }, visual);
        let (k, d) = mapping(rect, local);
        let swap =
            if (e >= m#swapAt) None
            else Option.map(old -> {
                let oldRect = Vector.get(old#index, old#arranged#boxes)#rect;
                let (ok, od) = mapping(oldRect, local);
                (old, { scale = ok, offset = od, opacity = 1.0, reveal = None, isFree = isFree })
            }, mv#old);
        (k, d, swap)

    def isSamePlacement(a: Placement, b: Placement): Bool =
        a#slot == b#slot and a#siblings == b#siblings and a#target == b#target and a#parent == b#parent

    // ── 消える物 ──

    /// (消える途中の物, 鍵が無くて動かせなかった知らせ)。
    def leavingFor(p: State[msg], env: Env[msg], layout: Layout, isSame: Bool):
            (Table[Leaving[msg]], List[(String, String)]) =
        // 鍵の部品は出方を外しただけなら残っている（全部の部品の表で見る）。
        let stays = (id, isKeyed) ->
            if (isKeyed) IdTable.has(id, layout#parts) else Option.nonEmpty(entryOf(layout, id));
        let isGone = e -> not isSame and not stays(e#id, e#isKeyed);
        // 祖先が自分の絵ごと消えるなら、子はその絵の中にある。
        let isInside = up -> isInsideGhost(p#layout#entries, isGone, up);
        let (added, unnamed) = if (isSame) (Nil, Nil) else Vector.foldLeft((acc, pair) -> {
            let (found, warnings) = acc;
            let (e, r) = pair;
            match e#spec {
                case Some(spec) if isGone(e) and r#shown > 0.0 and not isInside(e#up) and not isScrolledAway(layout, e#row) =>
                    if (not e#isKeyed and isShifted(env#unstable, e#placement#parent))
                        (found, missingKey(e#placement#parent) :: warnings)
                    else match env#olds {
                        case Some(walked) =>
                            let olds = force walked;
                            let old = oldAt(olds, p#arranged, e#index);
                            // 残る並びから 1 つだけ抜ける時は待たない。逆順の遅れは、配った側ごと消える時だけ。
                            let isAllGone = e#up >= 0 and isGone(Vector.get(e#up, p#layout#entries));
                            let leaving = {
                                ancestors = ancestorsOf(p#layout#parts, e#id), isKeyed = e#isKeyed,
                                keyed = keyedUnder(olds, e#index), old = old, rest = r#rest, spec = spec, start = env#now,
                                delay = if (isAllGone) e#exitDelay else 0.0, full = r#shown, rect = r#rect,
                                opacity = r#opacity
                            };
                            ((e#id, leaving) :: found, warnings)
                        case None => (found, warnings)
                    }
                case _ => (found, warnings)
            }
        }, (Nil, Nil), Vector.zip(p#layout#entries, p#recs));
        // 同じ見分けは新しく消える方を残すので、前からの物は後ろに足す。
        let all = if (List.isEmpty(added)) p#leaving
                  else IdTable.tableOf(List.append(added, Vector.toList(p#leaving)));
        let kept = all |> Vector.filterMap(pair -> {
            let (id, l) = pair;
            if ((not isSame and stays(id, l#isKeyed)) or leftOver(l, env#now) <= 0.0) None
            else {
                let effect = ghostEffect(l, env#now);
                let box = Vector.get(l#old#index, l#old#arranged#boxes)#rect;
                Some((id, { rect = moved(effect#scale, effect#offset, box), opacity = effect#opacity | l }))
            }
        });
        // 作りが同じコマは、いま居る部品が消える列に残っていない。
        (kept, unnamed)

    def isInsideGhost(entries: Vector[Entry], isGone: Entry -> Bool, up: Int32): Bool =
        if (up < 0) false
        else {
            let e = Vector.get(up, entries);
            (isGone(e) and Option.nonEmpty(e#spec)) or isInsideGhost(entries, isGone, e#up)
        }

    def curveAt(timing: Timing, p: Float64): Float64 = match timing {
        case Timing.Eased(e) => Curve.ease(e, p)
        case Timing.Keys(points) => Curve.piecewiseLinear(points, p)
    }

    def progressOf(spec: MotionSpec, born: Born, time: Float64): Float64 =
        let gone = time - born#start - born#delay;
        if (spec#seconds <= 0.0) (if (gone >= 0.0) 1.0 else 0.0)
        else Num.clamp01(gone / spec#seconds)

    def moved(scale: Float64, offset: Vec2.Vec2, r: Rect2.Rect2): Rect2.Rect2 =
        { position = { x = r#position#x * scale + offset#x, y = r#position#y * scale + offset#y },
          size = { x = r#size#x * scale, y = r#size#y * scale } }

    def centerOf(r: Rect2.Rect2): Vec2.Vec2 =
        { x = r#position#x + r#size#x * 0.5, y = r#position#y + r#size#y * 0.5 }

    /// rect の中心で s 倍して shift ずらす。
    def about(rect: Rect2.Rect2, s: Float64, shift: Vec2.Vec2): (Float64, Vec2.Vec2) =
        let c = centerOf(rect);
        (s, { x = c#x * (1.0 - s) + shift#x, y = c#y * (1.0 - s) + shift#y })

    /// 出た割合 q の時の形。rect の座標で返す。
    def presenceEffect(spec: PresenceSpec, q: Float64, rect: Rect2.Rect2): Effect =
        let e = curveAt(spec#motion#timing, q);
        let left = 1.0 - e;
        let s = spec#scaleFrom + (1.0 - spec#scaleFrom) * e;
        let (scale, offset) = about(rect, s, { x = spec#slide#x * left, y = spec#slide#y * left });
        let reveal =
            if (spec#isReveal and q < 1.0)
                Some(moved(scale, offset, { size = { x = rect#size#x, y = rect#size#y * Num.clamp01(e) } | rect }))
            else None;
        { scale = scale, offset = offset, opacity = Num.clamp01(e), reveal = reveal, isFree = false }

    /// from の矩形を to の矩形へ写す拡大とずれ（拡大は一様）。
    def mapping(source: Rect2.Rect2, dest: Rect2.Rect2): (Float64, Vec2.Vec2) =
        let s = if (source#size#x > 0.0 and source#size#y > 0.0)
                    Float64.min(dest#size#x / source#size#x, dest#size#y / source#size#y)
                else 1.0;
        let a = centerOf(source);
        let b = centerOf(dest);
        (s, { x = b#x - a#x * s, y = b#y - a#y * s })

    def ghostEffect(l: Leaving[msg], now: Float64): Effect =
        let box = Vector.get(l#old#index, l#old#arranged#boxes)#rect;
        let (bk, bd) = mapping(box, l#rest);
        let q = leftOver(l, now);
        let own = presenceEffect(l#spec, q, l#rest);
        { scale = own#scale * bk,
          offset = { x = own#scale * bd#x + own#offset#x, y = own#scale * bd#y + own#offset#y },
          isFree = false | own }

    /// 消える物の残りの割合。
    def leftOver(l: Leaving[msg], now: Float64): Float64 =
        let gone = Float64.max(0.0, now - l#start - l#delay);
        let seconds = l#spec#motion#seconds;
        if (seconds <= 0.0) (if (now - l#start >= l#delay) 0.0 else l#full)
        else Num.clamp01(l#full - gone / seconds)

}
