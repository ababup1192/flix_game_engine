// 縦の並びの高さの分け方と、字の部品の置き直し。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Arrange.Columns {

    use Ui.{Kind, RowFlow, Size, Style}
    use Ui.Internal.Arrange
    use Ui.Internal.Arrange.{Env, Info, Inputs, Pad, Sized}
    use Ui.Internal.Typeset
    use Ui.Internal.Typeset.Ground

    /// 字を 1 行ずつまで削った時の高さ。指定の高さがある部品は削らない。
    pub def floorOf(env: Env, info: Info[msg], style: Style, inner: Float64, insetY: Float64, pref: Float64,
                hs: List[Sized[msg]]): Float64 =
        let summed = () -> Arrange.sumOf(Arrange.floorH, hs) + Arrange.gapsOf(info#gap, Arrange.isLaidH, hs) + insetY;
        match (style#height, info#kind) {
            case (Size.Px(_), _) => pref
            case (_, Kind.Text(spec)) =>
                let s = Typeset.prepared(env#inputs#measures, spec);
                let extent = Typeset.extentFor(env#inputs#measures, env#fonts, s, env#seen, inner);
                Float64.max(style#minH, extent#floor + insetY)
            case (_, Kind.Column) => summed()
            case (_, Kind.Screen) => summed()
            case (_, Kind.Panel(_)) => summed()
            case (_, Kind.Row(RowFlow.Line)) => Arrange.maxOf(Arrange.floorH, hs) + insetY
            case (_, Kind.Row(RowFlow.Overlap)) => Arrange.maxOf(Arrange.floorH, hs) + insetY
            case (_, Kind.Stack) => Arrange.maxOf(Arrange.floorH, hs) + insetY
            case _ => pref
        }

    pub def columnHeights(gap: Float64, inner: Float64, definite: Bool, cs: List[Sized[msg]]): List[(Float64, Bool)] =
        let room = Float64.max(0.0, inner - Arrange.gapsOf(gap, Arrange.isLaidH, cs));
        let isGrow = c -> match Arrange.styleH(c)#height {
            case Size.Grow(_) => definite and Arrange.isLaidH(c)
            case _ => false
        };
        let fixedOne = c -> match Arrange.styleH(c)#height {
            case Size.Percent(p) => if (definite) Arrange.clamp(room * p, Arrange.styleH(c)#minH, Arrange.styleH(c)#maxH) else Arrange.prefH(c)
            case _ => Arrange.prefH(c)
        };
        let used = List.foldLeft((a, c) -> if (isGrow(c)) a else a + fixedOne(c), 0.0, cs);
        let grows = cs |> List.filter(isGrow) |> List.map(c -> {
            let weight = match Arrange.styleH(c)#height { case Size.Grow(g) => g case _ => 0.0 };
            { weight = weight, lo = Float64.max(Arrange.styleH(c)#minH, Arrange.leastH(c)), hi = Arrange.styleH(c)#maxH }
        });
        let shares = if (List.isEmpty(grows)) Nil else Arrange.distribute(Float64.max(0.0, room - used), grows);
        let definiteOf = c -> match Arrange.styleH(c)#height {
            case Size.Px(_) => true
            case Size.Percent(_) => definite
            case _ => false
        };
        let (_, out) = List.foldLeft((acc, c) -> {
            let (rest, done) = acc;
            if (isGrow(c)) match rest {
                case s :: more => (more, (s, true) :: done)
                case Nil => (Nil, (fixedOne(c), true) :: done)
            }
            else (rest, (fixedOne(c), definiteOf(c)) :: done)
        }, (shares, Nil), cs);
        let sizes = List.reverse(out);
        if (definite and Arrange.sumOf(fst, sizes) > room + 0.5) shrunkHeights(room, sizes, cs) else sizes

    /// 入りきらない縦の並びは、字を持つ子を 1 行ずつまで削り、それでも足りなければさらに削る（字の方が縮む）。
    def shrunkHeights(room: Float64, sizes: List[(Float64, Bool)], cs: List[Sized[msg]]): List[(Float64, Bool)] =
        let pairs = List.zip(sizes, cs);
        let isShrinkable = c -> Arrange.holdsTextH(c) and (match Arrange.styleH(c)#height {
            case Size.Px(_) => false
            case _ => true
        });
        let fixedSum = List.foldLeft((a, p) -> if (isShrinkable(snd(p))) a else a + fst(fst(p)), 0.0, pairs);
        let shrinking = List.filter(p -> isShrinkable(snd(p)), pairs);
        let lowest = c -> Float64.max(Arrange.styleH(c)#minH, Arrange.floorH(c));
        let left = Float64.max(0.0, room - fixedSum);
        let isTight = List.foldLeft((a, p) -> a + Float64.min(fst(fst(p)), lowest(snd(p))), 0.0, shrinking) > left;
        let items = List.map(p -> {
            let (h, _) = fst(p);
            // 1 行の半分より低くはしない。そこから先は、はみ出して知らせる。
            { weight = h, lo = Float64.min(h, if (isTight) lowest(snd(p)) / 2.0 else lowest(snd(p))), hi = h }
        }, shrinking);
        let (_, out) = List.foldLeft((acc, p) -> {
            let (rest, done) = acc;
            if (not isShrinkable(snd(p))) (rest, fst(p) :: done)
            else match rest {
                case h :: more => (more, (Float64.floor(h), true) :: done)
                case Nil => (Nil, fst(p) :: done)
            }
        }, (Arrange.distribute(left, items), Nil), pairs);
        List.reverse(out)

    /// 字の部品の矩形（の内側の余白の中）へ字を置く。
    pub def setText(inputs: Inputs, fonts: UiFonts.Fonts, spec: Typeset.Spec, pad: Pad, ground: Ground,
                    seen: Typeset.Sides, rect: Rect2.Rect2, natural: Float64): Typeset.Layout =
        let s = Typeset.prepared(inputs#measures, spec);
        let room = Typeset.roomOf(rect, pad, Typeset.evenSides(0.0), Typeset.overflowOf(s), seen);
        let anchor = Typeset.Anchor.Top(natural - pad#top - pad#bottom);
        let layout = Typeset.fit(inputs#measures, fonts, s, Typeset.Place.InRoom(room, anchor), ground);
        {issues = List.append(layout#issues, Typeset.roleIssues(inputs#measures, s)) | layout}
}
