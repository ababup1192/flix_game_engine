// 前に並べた結果を使い回すか、並べ直すかを決める。覚えるのは並びだけで、描く物は覚えない。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Reuse {

    use Ui.{ConfigValue, Key}
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Arranged, Inputs}
    use Ui.Internal.Look
    use Ui.Internal.Shape
    use Ui.Internal.Shape.{Diff, Patch}
    use Ui.Internal.Typeset

    pub type alias Cached = { inputs = Inputs, shape = Shape.Shape, arranged = Arranged }

    pub def inputsOf(cfg: Ui.Config, scroll: Map[Key, Float64]): Inputs =
        let ConfigValue.ConfigValue(r) = cfg;
        { viewport = r#size, insets = r#insets, sizeClass = r#sizeClass, metrics = Look.partsOf(r#theme)#metrics,
          fonts = Look.fingerprintOf(r#fonts), scroll = scroll, measures = Typeset.measuresOf(Look.partsOf(r#theme)) }

    def fontsOf(cfg: Ui.Config): UiFonts.Fonts =
        let ConfigValue.ConfigValue(r) = cfg;
        r#fonts

    /// Reused = 前の並びのまま・Retexted = 字の行だけ差し替えた・Partial = 一部の下だけ並べ直した・Whole = 根から並べた。
    pub enum Outcome with Eq, ToString {
        case Reused
        case Retexted
        case Partial
        case Whole
    }

    /// cfg と前の結果から今の木の並びを返す。2 つ目はどこまで並べ直したか。
    pub def cachedFor(cfg: Ui.Config, root: Ui.Node[msg], prev: Option[Cached]): (Cached, Outcome) =
        let scroll = match prev {
            case Some(c) => c#inputs#scroll
            case None => Map.empty()
        };
        laidFor(inputsOf(cfg, scroll), fontsOf(cfg), root, prev)

    pub def laidFor(inputs: Inputs, fonts: UiFonts.Fonts, root: Ui.Node[msg], prev: Option[Cached]): (Cached, Outcome) =
        let whole = () -> {
            let (arranged, rows) = Arrange.arrange(inputs, fonts, root);
            ({ inputs = inputs, shape = Shape.shapeOf(root, arranged#boxes, rows), arranged = arranged }, Outcome.Whole)
        };
        match prev {
            case Some(c) if isSameInputs(inputs, c#inputs) =>
                match Shape.diff(inputs, fonts, root, c#shape, c#arranged) {
                    case Diff.Same => (c, Outcome.Reused)
                    case Diff.Patched(shape, patches) =>
                        match patched(c#arranged, patches) {
                            case Some(arranged) => ({ shape = shape, arranged = arranged | c }, outcomeOf(patches))
                            case None => whole()
                        }
                    case Diff.Changed => whole()
                }
            case _ => whole()
        }

    def outcomeOf(patches: List[Patch]): Outcome =
        let isSpliced = List.exists(p -> match p {
            case Patch.Splice(_, _, _) => true
            case Patch.Text(_, _) => false
        }, patches);
        if (isSpliced) Outcome.Partial
        else if (List.isEmpty(patches)) Outcome.Reused
        else Outcome.Retexted

    /// 指示を当てた並び。並べ直した下の鍵が外の鍵と重なる時は None（根から並べて知らせる）。
    def patched(arranged: Arranged, patches: List[Patch]): Option[Arranged] =
        if (List.isEmpty(patches)) Some(arranged)
        else region rc {
            let old = arranged#boxes;
            let out = MutList.empty(rc);
            let copy = (start, end) -> List.forEach(i -> MutList.push(Vector.get(i, old), out), List.range(start, end));
            let done = List.foldLeft((i, patch) -> match patch {
                case Patch.Text(at, layout) =>
                    copy(i, at);
                    let lines = List.map(put -> put#line#text, layout#puts);
                    MutList.push({ lines = lines, text = Some(layout) | Vector.get(at, old) }, out);
                    at + 1
                case Patch.Splice(at, count, laid) =>
                    copy(i, at);
                    Vector.forEach(box -> MutList.push(box, out), laid#boxes);
                    at + count
            }, 0, patches);
            copy(done, Vector.length(old));
            let issues = issuesWith(arranged#issues, patches);
            Option.map(rects -> { boxes = MutList.toVector(out), rects = rects, issues = issues | arranged },
                       rectsWith(arranged, patches))
        }

    /// 前の知らせに、差し替えた所で初めて出た「字を縮めた」「字を省いた」を足す。
    // WhyNot: 差し替えるたびに全部足さない — 字が毎コマ変わる画面で知らせの列が伸び続ける。
    def issuesWith(before: List[UiCheck.UiIssue], patches: List[Patch]): List[UiCheck.UiIssue] =
        let added = List.flatMap(patch -> match patch {
            case Patch.Text(_, layout) => layout#issues
            case Patch.Splice(_, _, laid) => laid#issues
        }, patches);
        let firstNew = isKind -> if (List.exists(isKind, before)) None else List.find(isKind, added);
        match List.flatten(Option.toList(firstNew(isShrunk)) :: Option.toList(firstNew(isTruncated)) :: Nil) {
            case Nil => before
            case more => List.append(before, more)
        }

    def isShrunk(issue: UiCheck.UiIssue): Bool =
        match issue {
            case UiCheck.UiIssue.Shrunk(_, _) => true
            case _ => false
        }

    def isTruncated(issue: UiCheck.UiIssue): Bool =
        match issue {
            case UiCheck.UiIssue.Truncated(_) => true
            case _ => false
        }

    /// 前の下の鍵を全部外してから、新しい下の鍵を足す。
    def rectsWith(arranged: Arranged, patches: List[Patch]): Option[Map[Key, Rect2.Rect2]] =
        let removed = List.foldLeft((rects, patch) -> match patch {
            case Patch.Text(_, _) => rects
            case Patch.Splice(at, count, _) =>
                List.foldLeft((m, i) -> match Vector.get(i, arranged#boxes)#spot#key {
                    case Some(k) => Map.remove(k, m)
                    case None => m
                }, rects, List.range(at, at + count))
        }, arranged#rects, patches);
        List.foldLeft((acc, patch) -> match patch {
            case Patch.Text(_, _) => acc
            case Patch.Splice(_, _, laid) =>
                Map.foldLeftWithKey((now, k, v) -> Option.flatMap(m ->
                    if (Map.memberOf(k, m)) None else Some(Map.insert(k, v, m)), now), acc, laid#rects)
        }, Some(removed), patches)

    def isSameText(a: UiTheme.TextStyle, b: UiTheme.TextStyle): Bool =
        a#size == b#size and a#lineHeight == b#lineHeight and a#font == b#font and
        a#spacing == b#spacing and a#isUppercase == b#isUppercase

    def isSameCustom(a: List[(String, UiTheme.TextStyle)], b: List[(String, UiTheme.TextStyle)]): Bool =
        match (a, b) {
            case (Nil, Nil) => true
            case ((nameA, textA) :: restA, (nameB, textB) :: restB) =>
                nameA == nameB and isSameText(textA, textB) and isSameCustom(restA, restB)
            case _ => false
        }

    pub def isSameMetrics(a: UiTheme.Metrics, b: UiTheme.Metrics): Bool =
        isSameText(a#display, b#display) and isSameText(a#heading, b#heading) and isSameText(a#body, b#body) and
        isSameText(a#caption, b#caption) and isSameText(a#button, b#button) and isSameText(a#numeric, b#numeric) and
        isSameCustom(Map.toList(a#custom), Map.toList(b#custom)) and
        a#small == b#small and a#medium == b#medium and a#large == b#large and
        a#listGap == b#listGap and a#minTarget == b#minTarget and a#barWidth == b#barWidth

    pub def isSameInputs(a: Inputs, b: Inputs): Bool =
        a#viewport#x == b#viewport#x and a#viewport#y == b#viewport#y and
        a#insets#left == b#insets#left and a#insets#top == b#insets#top and
        a#insets#right == b#insets#right and a#insets#bottom == b#insets#bottom and
        a#sizeClass == b#sizeClass and a#fonts == b#fonts and a#scroll == b#scroll and isSameMetrics(a#metrics, b#metrics) and
        isSameMeasures(a#measures, b#measures)

    /// 字の置き方に効くテーマの値（metrics の他）。
    def isSameMeasures(a: Typeset.Measures, b: Typeset.Measures): Bool =
        isSameInsets(Map.toList(a#frames), Map.toList(b#frames)) and
        isSameInsets(Map.toList(a#outsets), Map.toList(b#outsets)) and
        Typeset.isSameSides(a#shadow, b#shadow) and a#listSpread == b#listSpread and Map.toList(a#panelBoxes) == Map.toList(b#panelBoxes) and Map.toList(a#boxes) == Map.toList(b#boxes) and
        a#nativeSize == b#nativeSize and a#baseHeight == b#baseHeight and Map.toList(a#fits) == Map.toList(b#fits)

    def isSameInsets(a: List[(k, Typeset.Sides)], b: List[(k, Typeset.Sides)]): Bool with Eq[k] =
        List.length(a) == List.length(b) and List.zip(a, b) |> List.forAll(p -> {
            let ((ka, x), (kb, y)) = p;
            ka == kb and Typeset.isSameSides(x, y)
        })
}
