// 並べた結果から押せる部品を集める所。ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Press {

    use Ui.{Align, Justify, Key, Kind, NodeValue, RowFlow}
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Arranged, Box, Pose}

    /// 一覧の何行目か。端の行で矢印を押した時に一覧を 1 行ぶん送るのと、行が消えた後の選び直しに使う。
    pub type alias Row = { list = String, at = Int32, count = Int32, isFirstShown = Bool, isLastShown = Bool, pitch = Float64 }

    /// index は並べた箱の番号。order は根からの (zIndex, 兄弟の中の順) で、大きい方が手前。
    /// poses は自分と親の動き（外の物が先）。
    pub type alias Target[msg] = {
        key = Key, rect = Rect2.Rect2, index = Int32, press = msg, isEnabled = Bool, isInitial = Bool, row = Option[Row],
        order = List[(Int32, Int32)], poses = List[Pose]
    }

    /// 指が当たると分かる部品。keys は自分の鍵（無ければ空）。blocks = 奥へ通さない（押せる部品・blockPointer・modal）。
    pub type alias Hit = { keys = List[Key], blocks = Bool, rect = Rect2.Rect2, order = List[(Int32, Int32)], poses = List[Pose] }

    /// targets は描く順で、modal があれば一番手前の modal の中の物だけ。cancel と layer は一番手前の modal の取り消しと鍵。
    pub type alias Found[msg] = { targets = List[Target[msg]], cancel = Option[msg], layer = Option[Key], hits = List[Hit] }

    /// order と poses は内側が先頭。
    type alias Scope = {
        clip = Option[Rect2.Rect2], isEnabled = Bool, base = String, steps = List[Int32], key = Option[Key], row = Option[Row],
        at = Int32, order = List[(Int32, Int32)], poses = List[Pose], isInOverlap = Bool
    }

    type alias Env = { boxes = Vector[Box], metrics = UiTheme.Metrics }

    /// modal を木のどこに書いても画面全体の一番手前に置く。screen でない根は、画面の中央に中身の大きさで置く。
    // WhyNot: modal が無い時は重ねを省く、としない — 道の鍵が modal の出入りで変わり、閉じた後に元の選びへ戻れない。
    // WhyNot: list の行の中の modal は持ち上げない — 行は見える分だけ作るので、ここでは中が見えない。
    pub def framed(root: Ui.Node[msg]): Ui.Node[msg] =
        let (body, modals) = lifted(root);
        let NodeValue.NodeValue(kind, _, _, _) = body;
        let base = match kind {
            case Kind.Screen => Ui.fill(body)
            case _ => Ui.column(body :: Nil) |> Ui.align(Align.Center) |> Ui.justify(Justify.Center) |> Ui.fill
        };
        Ui.stack(base :: modals) |> Ui.fill

    /// (modal を抜いた木, 抜いた modal を書いた順で。外の modal が中の modal より先)。
    def lifted(n: Ui.Node[msg]): (Ui.Node[msg], List[Ui.Node[msg]]) =
        let NodeValue.NodeValue(kind, style, press, children) = n;
        let (kept, modals) = liftedAll(children);
        let node = NodeValue.NodeValue(kind, style, press, kept);
        if (style#isModal) (Ui.none(), node :: modals) else (node, modals)

    def liftedAll(children: List[Ui.Node[msg]]): (List[Ui.Node[msg]], List[Ui.Node[msg]]) =
        match children {
            case Nil => (Nil, Nil)
            case c :: rest =>
                let (node, modals) = lifted(c);
                let (nodes, others) = liftedAll(rest);
                (node :: nodes, List.append(modals, others))
        }

    /// 点の下にある部品の中で一番手前の物。動かした部品は、元の場所と動かした場所の両方で当たる。
    // WhyNot: 動かした場所だけにしない — 浮いたカードの下の隙間で hover が切れて、上下を繰り返す。
    pub def hitOf(point: Vec2.Vec2, targets: List[Target[msg]]): Option[Target[msg]] =
        List.foldLeft((found, t) ->
            if (not isUnder(point, t)) found
            else match found {
                case Some(f) if Order.compare(f#order, t#order) == Comparison.GreaterThan => found
                case _ => Some(t)
            }, None, targets)

    /// point の下の鍵を手前から奥へ（奥へ通さない部品で切り、その部品の鍵は入れる）。isBlocked = そういう部品があった。
    pub def pointedAt(point: Vec2.Vec2, hits: List[Hit]): { keys = List[Key], isBlocked = Bool } =
        let under = List.filter(h -> isUnder(point, h), hits)
            |> Sort.sortStableWith((a, b) -> Order.compare(b#order, a#order));
        frontToBlocker(Nil, under)

    def frontToBlocker(found: List[Key], hits: List[Hit]): { keys = List[Key], isBlocked = Bool } =
        match hits {
            case Nil => { keys = List.distinct(List.reverse(found)), isBlocked = false }
            case h :: rest =>
                let now = List.foldLeft((acc, k) -> k :: acc, found, h#keys);
                if (h#blocks) { keys = List.distinct(List.reverse(now)), isBlocked = true }
                else frontToBlocker(now, rest)
        }

    def isUnder(point: Vec2.Vec2, t: { rect = Rect2.Rect2, poses = List[Pose] | r }): Bool =
        Rect2.hasPoint(point, t#rect) or
            (not List.isEmpty(t#poses) and Option.exists(p -> Rect2.hasPoint(p, t#rect), unposed(point, t#poses)))

    /// 動かした後の点を、並べた時の点へ戻す。大きさ 0 の部品には当たらない。
    def unposed(point: Vec2.Vec2, poses: List[Pose]): Option[Vec2.Vec2] = match poses {
        case Nil => Some(point)
        case pose :: rest =>
            if (pose#scale == 0.0) None
            else {
                let c = pose#center;
                let back = Arrange.turnedPoint(-pose#turns, c, Vec2.sub(point, pose#offset));
                unposed(Vec2.add(c, Vec2.mul(Vec2.sub(back, c), 1.0 / pose#scale)), rest)
            }
    }

    pub def collect(root: Ui.Node[msg], arranged: Arranged, metrics: UiTheme.Metrics): Found[msg] =
        let env = { boxes = arranged#boxes, metrics = metrics };
        let start = { clip = None, isEnabled = true, base = "#", steps = Nil, key = None, row = None,
                      at = 0, order = Nil, poses = Nil, isInOverlap = false };
        let (_, found) = walk(env, start, root, 0, { targets = Nil, cancel = None, layer = None, hits = Nil });
        { targets = List.reverse(found#targets) | found }

    def childScope(scope: Scope, kind: Ui.Kind[msg], isEnabled: Bool, order: List[(Int32, Int32)], poses: List[Pose]): Scope =
        { isEnabled = isEnabled, key = None, order = order, poses = poses,
          isInOverlap = match kind { case Kind.Row(RowFlow.Overlap) => true case _ => false } | scope }

    /// 押せる部品と modal の鍵。鍵の無い物は道の字。
    // WhyNot: 道の字を全部の部品で作らない — ボタンを押している間は毎コマここを通る。
    def keyOf(scope: Scope, style: Ui.Style): Key =
        match (scope#key, style#key) {
            case (Some(k), _) => k
            case (None, Some(k)) => k
            case (None, None) => Key.Name(pathOf(scope))
        }

    /// 根（一覧の行は行）からの子の番号を並べた字。
    def pathOf(scope: Scope): String =
        String.intercalate("/", scope#base :: (scope#steps |> List.reverse |> List.map(step -> "${step}")))

    def walk(env: Env, scope: Scope, n: Ui.Node[msg], index: Int32, found: Found[msg]): (Int32, Found[msg]) =
        let NodeValue.NodeValue(kind, style, press, children) = n;
        let box = Vector.get(index, env#boxes);
        let isEnabled = scope#isEnabled and style#enabled;
        let order = (Arrange.zIndexOf(style), scope#at) :: scope#order;
        let poses = match Arrange.poseOf(style, box#rect, scope#isInOverlap) {
            case Some(p) => p :: scope#poses
            case None => scope#poses
        };
        let under =
            if (style#isModal) { targets = Nil, cancel = press, layer = Some(keyOf(scope, style)), hits = Nil }
            else found;
        let isBlocking = style#isModal or style#isPointerBlocked or Option.nonEmpty(press);
        // scope#key は一覧の行の根だけが持つ（行は行の鍵で当たる）。
        let here =
            if (not isBlocking and Option.isEmpty(scope#key) and Option.isEmpty(style#key)) under
            else {
                let rect = match scope#clip {
                    case Some(c) => Rect2.intersect(c, box#rect)
                    case None => box#rect
                };
                if (rect#size#x <= 0.0 or rect#size#y <= 0.0) under
                else {
                    let own = Option.toList(match scope#key { case Some(k) => Some(k) case None => style#key });
                    let hit = { keys = own, blocks = isBlocking, rect = rect,
                                order = List.reverse(order), poses = List.reverse(poses) };
                    let hits = hit :: under#hits;
                    match press {
                        case Some(msg) if not style#isModal =>
                            { targets = { key = keyOf(scope, style), rect = rect, index = index, press = msg, isEnabled = isEnabled,
                                          isInitial = style#isInitial, row = scope#row,
                                          order = hit#order, poses = hit#poses } :: under#targets,
                              hits = hits | under }
                        case _ => { hits = hits | under }
                    }
                }
            };
        match kind {
            // WhyNot: 子の無い部品で下の Scope を作らない — 部品の多くは葉で、record の写しが部品ごとに 1 つ増える。
            case Kind.ListView(spec) =>
                let view = Option.map(v -> v#clip, box#view);
                let clip = match (scope#clip, view) {
                    case (Some(a), Some(b)) => Some(Rect2.intersect(a, b))
                    case (None, b) => b
                    case (a, None) => a
                };
                let pitch = Arrange.rowHeightOf(spec, env#metrics) +
                    (match style#gap { case Some(g) => Arrange.gapOf(g, env#metrics) case None => env#metrics#listGap });
                walkRows(env, { clip = clip | childScope(scope, kind, isEnabled, order, poses) }, spec, pitch, box#first, box#last, box#first, index + 1, here)
            case _ if List.isEmpty(children) => (index + 1, here)
            case _ => walkAll(env, childScope(scope, kind, isEnabled, order, poses), children, 0, index + 1, here)
        }

    def walkAll(env: Env, scope: Scope, children: List[Ui.Node[msg]], at: Int32, index: Int32,
                found: Found[msg]): (Int32, Found[msg]) =
        match children {
            case Nil => (index, found)
            case c :: rest =>
                let (next, after) = walk(env, { steps = at :: scope#steps, at = at | scope }, c, index, found);
                walkAll(env, scope, rest, at + 1, next, after)
        }

    def walkRows(env: Env, scope: Scope, spec: Ui.ListSpec[msg], pitch: Float64, first: Int32, last: Int32, i: Int32,
                 index: Int32, found: Found[msg]): (Int32, Found[msg]) =
        if (i >= last) (index, found)
        else {
            let row = { list = spec#name, at = i, count = spec#count, isFirstShown = i == first, isLastShown = i == last - 1,
                        pitch = pitch };
            let inner = { key = Some(Key.Item(spec#name, spec#idAt(i))), base = "${spec#name}:${spec#idAt(i)}", steps = Nil, row = Some(row),
                          at = i | scope };
            let (next, after) = walk(env, inner, spec#rowAt(i), index, found);
            walkRows(env, scope, spec, pitch, first, last, i + 1, next, after)
        }
}
