// 並びに効く値の写し。持つのは数・字・enum だけで、関数も msg も持たない
// （持つと State が前の World をつかみ続ける）。ゲームからは使わない。

pub mod Ui.Internal.Shape {

    use Ui.{Key, Kind, Role, RowFlow, Style, Surface, Track}
    use Ui.NodeValue
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Arranged, Box, Inputs, Sizing}
    use Ui.Internal.Arrange.Columns
    use Ui.Internal.Typeset
    use UiCheck.UiIssue

    pub enum Shape {
        case Shape(ShapeKind, Style, List[Shape])
    }

    enum ShapeKind {
        case Row(RowFlow)
        case Column
        case Stack
        case Grid(List[Track], List[Track])
        case Screen
        case Spacer
        case Divider
        case Nothing
        case Text(Typeset.Spec)
        case Panel(Surface)
        case Progress
        case Canvas(Key, Float64, Float64)
        case Image(String, Float64, Float64)
        /// name・件数・行の高さ・列・見える行の始まり・見える行の品の番号
        case ListView(String, Int32, Option[Float64], List[Track], Int32, List[Int32])
    }

    /// 並べた直後の木の写し。boxes は list の見える範囲を引くのに使う。rows は並べる時に rowAt が返した行（呼んだ順）。
    // WhyNot: ここで rowAt を呼び直さない — 行の部品を組み直す分が並べ直しの割り当てに乗る。
    pub def shapeOf(root: Ui.Node[msg], boxes: Vector[Box], rows: List[Ui.Node[msg]]): Shape =
        let (shape, _, _) = capture(root, boxes, 0, rows);
        shape

    def capture(n: Ui.Node[msg], boxes: Vector[Box], index: Int32, rows: List[Ui.Node[msg]]): (Shape, Int32, List[Ui.Node[msg]]) =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let keep = k -> {
            let (cs, next, rest) = captureAll(children, boxes, index + 1, rows, Nil);
            (Shape.Shape(k, style, cs), next, rest)
        };
        match kind {
            case Kind.Row(flow) => keep(ShapeKind.Row(flow))
            case Kind.Column => keep(ShapeKind.Column)
            case Kind.Stack => keep(ShapeKind.Stack)
            case Kind.Grid(across, down) => keep(ShapeKind.Grid(across, down))
            case Kind.Screen => keep(ShapeKind.Screen)
            case Kind.Spacer => keep(ShapeKind.Spacer)
            case Kind.Divider => keep(ShapeKind.Divider)
            case Kind.Nothing => keep(ShapeKind.Nothing)
            case Kind.Text(spec) => keep(ShapeKind.Text(spec))
            case Kind.Panel(surface) => keep(ShapeKind.Panel(surface))
            case Kind.Progress(_) => keep(ShapeKind.Progress)
            case Kind.Canvas(art, size) => keep(ShapeKind.Canvas(art, size#x, size#y))
            case Kind.Image(sprite, size) => keep(ShapeKind.Image(sprite, size#x, size#y))
            case Kind.ListView(spec) =>
                let box = Vector.get(index, boxes);
                let range = List.range(box#first, box#last);
                let (cs, next, rest) = captureRows(box#last - box#first, boxes, index + 1, rows, Nil);
                let k = ShapeKind.ListView(spec#name, spec#count, spec#rowHeight, spec#columns, box#first, List.map(spec#idAt, range));
                (Shape.Shape(k, style, cs), next, rest)
        }

    def captureAll(children: List[Ui.Node[msg]], boxes: Vector[Box], index: Int32, rows: List[Ui.Node[msg]],
                   acc: List[Shape]): (List[Shape], Int32, List[Ui.Node[msg]]) =
        match children {
            case Nil => (List.reverse(acc), index, rows)
            case c :: rest =>
                let (shape, next, left) = capture(c, boxes, index, rows);
                captureAll(rest, boxes, next, left, shape :: acc)
        }

    /// 行は rows の先頭から取る（行の中の list の行は、その行のすぐ後ろに並んでいる）。
    def captureRows(count: Int32, boxes: Vector[Box], index: Int32, rows: List[Ui.Node[msg]],
                    acc: List[Shape]): (List[Shape], Int32, List[Ui.Node[msg]]) =
        match rows {
            case row :: rest if count > 0 =>
                let (shape, next, left) = capture(row, boxes, index, rest);
                captureRows(count - 1, boxes, next, left, shape :: acc)
            case _ => (List.reverse(acc), index, rows)
        }

    /// 前に並べた箱を直す指示。番号は前の箱の番号で、指示は番号の小さい順。
    pub enum Patch {
        /// 字の置き方だけを差し替える（矩形は変わらない）。
        case Text(Int32, Typeset.Layout)
        /// 番号・前の箱の数・並べ直した下の並び。
        case Splice(Int32, Int32, Arranged)
    }

    /// Same = 並びは同じ・Patched = 一部を直せば済む・Changed = 根から並べ直す。
    pub enum Diff {
        case Same
        case Patched(Shape, List[Patch])
        case Changed
    }

    enum Step {
        case Keep
        case Replace(Shape)
        case Climb
    }

    type alias Env = { inputs = Inputs, fonts = UiFonts.Fonts, boxes = Vector[Box], isScreen = Bool, isClean = Bool }

    /// 前の写しと node を比べる（msg・色・選択・進み具合は比べない）。変わった部品は測り直し、望む大きさが同じなら
    /// そこで終わる。違えば、大きさが中身で変わらない親まで上がってその下だけ並べ直す。
    pub def diff(inputs: Inputs, fonts: UiFonts.Fonts, root: Ui.Node[msg], shape: Shape, arranged: Arranged): Diff =
        let NodeValue.NodeValue(kind, _, _, _) = root;
        let isScreen = match kind {
            case Kind.Screen => true
            case _ => false
        };
        // 一部の並べ直しは、前の知らせをそのまま残す。WhyNot: どの部品の知らせかを持たない — 下の変化で
        // 消える知らせが分からないので、残ってよい物だけの時に限る。
        let isClean = List.forAll(issue -> match issue {
            case UiIssue.EmptyArea(_) => true
            case UiIssue.MissingFont(_) => true
            case _ => isTextFit(issue)
        }, arranged#issues);
        let env = { inputs = inputs, fonts = fonts, boxes = arranged#boxes, isScreen = isScreen, isClean = isClean };
        let (_, step, patches) = walk(env, root, shape, 0, Nil);
        match step {
            case Step.Keep => Diff.Same
            case Step.Replace(next) => Diff.Patched(next, List.reverse(patches))
            case Step.Climb => Diff.Changed
        }

    /// 返すのは (次の箱の番号, 結果, 逆順の指示)。Climb の番号は使わない。
    def walk(env: Env, n: Ui.Node[msg], shape: Shape, index: Int32, acc: List[Patch]): (Int32, Step, List[Patch]) =
        let NodeValue.NodeValue(kind, style, _, children) = n;
        let Shape.Shape(old, oldStyle, oldChildren) = shape;
        let same = (index + 1, Step.Keep, acc);
        let inside = () -> walkChildren(env, n, shape, children, oldChildren, index, acc);
        if (not isSameStyle(style, oldStyle)) (index, Step.Climb, acc)
        else match (kind, old) {
            case (Kind.Row(a), ShapeKind.Row(b)) if a == b => inside()
            case (Kind.Column, ShapeKind.Column) => inside()
            case (Kind.Stack, ShapeKind.Stack) => inside()
            case (Kind.Screen, ShapeKind.Screen) => inside()
            case (Kind.Grid(a, b), ShapeKind.Grid(c, d)) if a == c and b == d => inside()
            case (Kind.Panel(s1), ShapeKind.Panel(s2))
                    if s1 == s2 and Arrange.boxOf(style, env#inputs#measures) == Arrange.boxOf(oldStyle, env#inputs#measures) => inside()
            case (Kind.Spacer, ShapeKind.Spacer) => same
            case (Kind.Divider, ShapeKind.Divider) => same
            case (Kind.Nothing, ShapeKind.Nothing) => same
            case (Kind.Progress(_), ShapeKind.Progress) => same
            case (Kind.Image(sprite, size), ShapeKind.Image(oldSprite, w, h)) if size#x == w and size#y == h =>
                if (sprite == oldSprite) same
                else (index + 1, Step.Replace(Shape.Shape(ShapeKind.Image(sprite, w, h), style, Nil)), acc)
            case (Kind.Canvas(art, size), ShapeKind.Canvas(oldArt, w, h)) if size#x == w and size#y == h =>
                if (art == oldArt) same
                else (index + 1, Step.Replace(Shape.Shape(ShapeKind.Canvas(art, w, h), style, Nil)), acc)
            case (Kind.Text(now), ShapeKind.Text(before)) if now#role == before#role =>
                if (Typeset.isSameLayout(now, before)) same
                // 比のある字は、親が渡した幅と置いた幅が違うので字だけを差し替えられない。
                else if (Option.nonEmpty(Arrange.aspectOf(style))) splice(env, n, shape, index, acc)
                else retext(env, n, shape, before, Typeset.alignedBy(Vector.get(index, env#boxes)#spot#textAlign, now),
                            Shape.Shape(ShapeKind.Text(now), style, Nil), index, acc)
            case (Kind.ListView(spec), ShapeKind.ListView(name, count, rowHeight, tracks, first, ids))
                    if spec#name == name and spec#count == count and spec#rowHeight == rowHeight and spec#columns == tracks =>
                walkRows(env, n, shape, spec, first, ids, oldChildren, index + 1, index, acc, acc, Nil, false)
            case _ => splice(env, n, shape, index, acc)
        }

    def retext(env: Env, n: Ui.Node[msg], shape: Shape, before: Typeset.Spec, after: Typeset.Spec, next: Shape, index: Int32,
               acc: List[Patch]): (Int32, Step, List[Patch]) =
        let box = Vector.get(index, env#boxes);
        let now = Arrange.measured(env#inputs, env#fonts, n, box#spot);
        if (now#pref == box#spot#pref and now#least == box#spot#least and now#natural == box#spot#natural and
                (not box#spot#isFramed or Typeset.isSameSides(now#reach, box#spot#reach)) and
                List.length(now#lines) == List.length(box#lines) and hasOnlyTextFit(box#text) and
                Arrange.isDrawable(env#inputs, env#fonts, before#role, before#text) and
                Arrange.isDrawable(env#inputs, env#fonts, after#role, after#text)) {
            let layout = Columns.setText(env#inputs, env#fonts, after, now#pad, box#spot#ground, box#spot#seen, box#rect, fst(now#natural));
            if (List.forAll(isTextFit, layout#issues)) (index + 1, Step.Replace(next), Patch.Text(index, layout) :: acc)
            else splice(env, n, shape, index, acc)
        } else splice(env, n, shape, index, acc)

    def hasOnlyTextFit(text: Option[Typeset.Layout]): Bool =
        Option.forAll(layout -> List.forAll(isTextFit, layout#issues), text)

    /// 字を縮めた・省いた知らせ。その部品の中で片付くので、並べ直す範囲を広げない。
    // WhyNot: ほかの知らせと同じに扱わない — 狭い箱の字が 1 つあるだけで、字の変わるコマが全部根から並べ直しになる。
    pub def isTextFit(issue: UiIssue): Bool =
        match issue {
            case UiIssue.Shrunk(_, _) => true
            case UiIssue.Truncated(_) => true
            case _ => false
        }

    /// この部品の下を並べ直す。できなければ親へ任せる。
    def splice(env: Env, n: Ui.Node[msg], shape: Shape, index: Int32, acc: List[Patch]): (Int32, Step, List[Patch]) =
        let box = Vector.get(index, env#boxes);
        let NodeValue.NodeValue(kind, _, _, _) = n;
        if (box#spot#sizing != Sizing.Fixed or not env#isClean or (env#isScreen and not Arrange.isContent(kind)))
            (index, Step.Climb, acc)
        else {
            let (laid, rows) = Arrange.arrangeAt(env#inputs, env#fonts, n, box#spot);
            // 影と縁のまだ収まっていない幅が変わると、親の枠の余白も変わる。
            let isSameReach = not box#spot#isFramed or Typeset.isSameSides(Vector.get(0, laid#boxes)#spot#reach, box#spot#reach);
            if (not List.forAll(isTextFit, laid#issues) or not isSameReach) (index, Step.Climb, acc)
            else {
                let count = countOf(shape);
                (index + count, Step.Replace(shapeOf(n, laid#boxes, rows)), Patch.Splice(index, count, laid) :: acc)
            }
        }

    def countOf(shape: Shape): Int32 =
        let Shape.Shape(_, _, children) = shape;
        List.foldLeft((a, c) -> a + countOf(c), 1, children)

    def walkChildren(env: Env, n: Ui.Node[msg], shape: Shape, children: List[Ui.Node[msg]], olds: List[Shape], index: Int32,
                     acc: List[Patch]): (Int32, Step, List[Patch]) =
        walkNext(env, n, shape, children, olds, index + 1, index, acc, acc, Nil, false)

    /// (at = 親の番号, before = 親に入る前の指示, done = 子の写しの逆順, replaced = 写しが変わった子があるか)。
    def walkNext(env: Env, n: Ui.Node[msg], shape: Shape, children: List[Ui.Node[msg]], olds: List[Shape], index: Int32,
                 at: Int32, before: List[Patch], acc: List[Patch], done: List[Shape], replaced: Bool): (Int32, Step, List[Patch]) =
        match (children, olds) {
            case (Nil, Nil) => (index, parentStep(shape, done, replaced), acc)
            case (c :: cs, s :: ss) =>
                let (next, step, patches) = walk(env, c, s, index, acc);
                match step {
                    case Step.Keep => walkNext(env, n, shape, cs, ss, next, at, before, patches, s :: done, replaced)
                    case Step.Replace(made) => walkNext(env, n, shape, cs, ss, next, at, before, patches, made :: done, true)
                    case Step.Climb => splice(env, n, shape, at, before)
                }
            case _ => splice(env, n, shape, at, before)
        }

    def walkRows(env: Env, n: Ui.Node[msg], shape: Shape, spec: Ui.ListSpec[msg], i: Int32, ids: List[Int32], olds: List[Shape],
                 index: Int32, at: Int32, before: List[Patch], acc: List[Patch], done: List[Shape],
                 replaced: Bool): (Int32, Step, List[Patch]) =
        match (ids, olds) {
            case (Nil, Nil) => (index, parentStep(shape, done, replaced), acc)
            case (id :: moreIds, s :: ss) if spec#idAt(i) == id =>
                let (next, step, patches) = walk(env, spec#rowAt(i), s, index, acc);
                match step {
                    case Step.Keep => walkRows(env, n, shape, spec, i + 1, moreIds, ss, next, at, before, patches, s :: done, replaced)
                    case Step.Replace(made) =>
                        walkRows(env, n, shape, spec, i + 1, moreIds, ss, next, at, before, patches, made :: done, true)
                    case Step.Climb => splice(env, n, shape, at, before)
                }
            case _ => splice(env, n, shape, at, before)
        }

    def parentStep(shape: Shape, done: List[Shape], replaced: Bool): Step =
        if (not replaced) Step.Keep
        else {
            let Shape.Shape(kind, style, _) = shape;
            Step.Replace(Shape.Shape(kind, style, List.reverse(done)))
        }

    def isSameStyle(a: Style, b: Style): Bool =
        a#width == b#width and a#height == b#height and a#minW == b#minW and a#maxW == b#maxW and
        a#minH == b#minH and a#maxH == b#maxH and a#padding == b#padding and a#gap == b#gap and
        a#align == b#align and a#justify == b#justify and a#anchor == b#anchor and a#key == b#key and a#tracks == b#tracks and
        a#span == b#span and isSameExtra(a, b)

    def isSameGaps(a: Option[{ left = Ui.Gap, top = Ui.Gap, right = Ui.Gap, bottom = Ui.Gap }],
                   b: Option[{ left = Ui.Gap, top = Ui.Gap, right = Ui.Gap, bottom = Ui.Gap }]): Bool =
        match (a, b) {
            case (Some(x), Some(y)) =>
                x#left == y#left and x#top == y#top and x#right == y#right and x#bottom == y#bottom
            case (None, None) => true
            case _ => false
        }

    /// WhyNot: (a#extra, b#extra) の組で分けない — 部品ごとに組を 1 つ作る。
    def isSameExtra(a: Style, b: Style): Bool =
        if (Option.isEmpty(a#extra) and Option.isEmpty(b#extra)) true
        else {
            let x = Arrange.extraOf(a);
            let y = Arrange.extraOf(b);
            x#lineGap == y#lineGap and x#alignSelf == y#alignSelf and x#textAlign == y#textAlign and x#isCard == y#isCard and x#aspect == y#aspect and isSameGaps(x#sides, y#sides) and
            Option.isEmpty(x#fan) == Option.isEmpty(y#fan)
        }
}
