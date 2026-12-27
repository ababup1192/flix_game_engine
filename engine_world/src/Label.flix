// Label — 文字を出す口。役割と文と置く場所だけを書けば、書体・大きさ・色はテーマが決め、枠の内側へ収める。
// 利用例: let kit = Label.kit(ctx, theme, fonts);
//         Label.of(Ui.Role.Button, "出す")
//             |> Label.inRect(kit, { rect = button, on = Label.On.Surface(Ui.Surface.Button), z = 41 })

pub mod Label {

    use Ui.{Overflow, Role, Surface, TextAlign, Variant}
    use Ui.Internal.Look
    use Ui.Internal.Typeset
    use Ui.Internal.Typeset.{Ground, LabelValue, Sides, Spec}
    use UiCheck.UiIssue

    /// リッチな見た目を使うか。書かなければ下地と役割で決まる。
    pub enum Rich with Eq, ToString {
        case On
        case Off
    }

    /// 字の下地。Surface と Frame の rect は面の外側で、枠の太さは口が引く。Frame の ground は字の色を選ぶためだけに使う。
    pub enum On {
        case Background
        case Surface(Surface)
        case Frame({ border = Ui.Insets, ground = Color })
    }

    pub type alias Place = { rect = Rect2.Rect2, on = On, z = Int32 }

    /// 字の指定。Ui.label に渡すか、手で置く。
    pub type alias Label = Ui.Internal.Typeset.LabelValue

    type alias KitParts = {
        visible = Rect2.Rect2, fontOf = String -> FontAtlas, warnOnce = WarnSink.WarnSink, theme = Look.ThemeParts, fonts = UiFonts.Fonts, measures = Typeset.Measures
    }

    enum KitValue { case KitValue(KitParts) }

    pub type alias Kit = KitValue

    /// 置き先。Rect は枠の中・Point は点のまわり。
    enum Area {
        case InRect(Place)
        case AtPoint(Vec2.Vec2, Int32)
    }

    // ── 指定 ──

    pub def kit(ctx: { visible = Rect2.Rect2, fontOf = String -> FontAtlas, warnOnce = WarnSink.WarnSink | r }, theme: UiTheme.Theme, fonts: UiFonts.Fonts): Kit =
        let parts = Look.partsOf(theme);
        KitValue.KitValue({ visible = ctx#visible, fontOf = ctx#fontOf, warnOnce = ctx#warnOnce, theme = parts, fonts = fonts, measures = Typeset.measuresOf(parts) })

    pub def of(role: Role, text: String): Label =
        LabelValue.LabelValue({ role = role, text = text, opts = None })

    /// 1 行の中で色や太さが変わる字。ルビはまだ出せず、渡すと知らせる。
    pub def spans(role: Role, spans: List[RichText.Span], rubies: List[RichText.Ruby]): Label =
        map(s -> Typeset.withOpts(o -> {spans = spans, rubies = rubies | o}, s), of(role, RichText.plainText(spans)))

    def map(f: Spec -> Spec, label: Label): Label =
        let LabelValue.LabelValue(s) = label;
        LabelValue.LabelValue(f(s))

    pub def rich(v: Rich, label: Label): Label = map(s -> Typeset.withOpts(o -> {rich = Some(v) | o}, s), label)

    pub def variant(v: Variant, label: Label): Label = map(s -> Typeset.withOpts(o -> {variant = Some(v) | o}, s), label)

    pub def align(v: TextAlign, label: Label): Label = map(s -> Typeset.withOpts(o -> {align = Some(v) | o}, s), label)

    pub def enabled(v: Bool, label: Label): Label = map(s -> Typeset.withOpts(o -> {enabled = Some(v) | o}, s), label)

    pub def selected(v: Bool, label: Label): Label = map(s -> Typeset.withOpts(o -> {selected = Some(v) | o}, s), label)

    pub def overflow(v: Overflow, label: Label): Label = map(s -> Typeset.withOpts(o -> {overflow = v | o}, s), label)

    pub def maxLines(v: Int32, label: Label): Label = map(s -> Typeset.withOpts(o -> {maxLines = Some(Int32.max(1, v)) | o}, s), label)

    /// 省略の前に、ここまで縮めてよい（役割の大きさに対する割合）。
    pub def minScale(v: Float64, label: Label): Label = map(s -> Typeset.withOpts(o -> {minScale = Some(v) | o}, s), label)

    /// このコマの弾みの倍率。見える字の中央を軸に掛け、overflow が Contained と Visible の時は入る所で止める。
    pub def motionScale(v: Float64, label: Label): Label = map(s -> Typeset.withOpts(o -> {motion = v | o}, s), label)

    /// 一番長くなる文と弾む最大の倍率で場所を取る。部品の大きさは文が変わっても動かない。
    pub def reserve(v: { text = String, scale = Float64 }, label: Label): Label = map(s -> Typeset.withOpts(o -> {reserve = Some(v) | o}, s), label)

    /// 文字送り。全部の文で並べて、先頭から count 字だけ出す。
    pub def visible(count: Int32, label: Label): Label = map(s -> Typeset.withOpts(o -> {visible = Some(count) | o}, s), label)

    // ── 出す・測る ──

    /// 枠の中へ置く。縮めた・省いた・収まらないは ctx の warnOnce で知らせる。
    pub def inRect(kit: Kit, place: Place, label: Label): List[Render.PlacedItem] =
        emit(kit, Area.InRect(place), label)

    /// 点のまわりに置く。下地は背景。align が Start なら点が左端、End なら右端、書かなければ中央。縦はいつも中央。
    pub def atPoint(kit: Kit, point: Vec2.Vec2, z: Int32, label: Label): List[Render.PlacedItem] =
        emit(kit, Area.AtPoint(point, z), label)

    /// on の下地へ縮めも折り返しもせず置くのに要る、外側の大きさ（枠・余白を含む。枠の線のある面では影と縁の分も）。
    pub def sizeOf(kit: Kit, on: On, label: Label): Vec2.Vec2 =
        let KitValue.KitValue(k) = kit;
        let LabelValue.LabelValue(given) = label;
        let s = Typeset.prepared(k#measures, given);
        let (width, _) = Typeset.widthsFor(k#measures, k#fonts, s);
        let extent = Typeset.extentFor(k#measures, k#fonts, s, Typeset.sidesOf(k#visible), width);
        let (border, pad) = insetsOf(k, on, s);
        { x = width + border#left + border#right + pad#left + pad#right,
          y = extent#height + border#top + border#bottom + pad#top + pad#bottom }

    /// inRect で置いた時に起きる事の列。無ければ Nil。
    pub def issuesOf(kit: Kit, place: Place, label: Label): List[UiIssue] =
        let KitValue.KitValue(k) = kit;
        let (_, layout) = layoutOf(k, Area.InRect(place), label);
        layout#issues

    /// 確かめ用の線。枠の内側（白）・絵が越えてはいけない所（黄）・字の絵のある所（赤）を 1px で描く。
    pub def guidesOf(kit: Kit, place: Place, label: Label): List[Render.PlacedItem] =
        let KitValue.KitValue(k) = kit;
        let LabelValue.LabelValue(given) = label;
        let (_, layout) = layoutOf(k, Area.InRect(place), label);
        let z = place#z + 1;
        let (border, pad) = insetsOf(k, place#on, Typeset.prepared(k#measures, given));
        let room = Typeset.roomOf(place#rect, border, pad, Typeset.overflowOf(given), Typeset.sidesOf(k#visible));
        let rooms = List.append(framed(room#inner, Color.rgb8(255, 255, 255), z), framed(room#limit, Color.rgb8(255, 220, 0), z));
        match Typeset.inkOfPuts(layout#puts, layout#out) {
            case None => rooms
            case Some(ink) => List.append(rooms, framed(ink, Color.rgb8(255, 48, 48), z))
        }

    def framed(s: Sides, color: Color, z: Int32): List[Render.PlacedItem] =
        let w = Float64.max(0.0, s#right - s#left);
        let h = Float64.max(0.0, s#bottom - s#top);
        let bar = (x, y, bw, bh) -> { at = { x = x, y = y }, item = RawDraw.box({ x = bw, y = bh }, color, z) };
        bar(s#left, s#top, w, 1.0) :: bar(s#left, s#bottom - 1.0, w, 1.0) ::
        bar(s#left, s#top, 1.0, h) :: bar(s#right - 1.0, s#top, 1.0, h) :: Nil

    def emit(kit: Kit, area: Area, label: Label): List[Render.PlacedItem] =
        let KitValue.KitValue(k) = kit;
        let (s, layout) = layoutOf(k, area, label);
        let (ground, z) = match area {
            case Area.InRect(place) => (groundOf(place#on), place#z)
            case Area.AtPoint(_, pointZ) => (Ground.Bare, pointZ)
        };
        let style = Look.textStyleOf(s#role, k#measures#metrics);
        let items = Typeset.draw(k#fontOf(style#font), k#fonts, k#measures, s, inkColor(k, s, area),
                                 Typeset.decorOf(k#theme, s, ground), z, layout);
        // 知らせは役割と置き先ごとに 1 回。本文や倍率が毎コマ変わっても行は増えない。
        let at = match area {
            case Area.InRect(place) =>
                let r = place#rect;
                " size=${r#size#x},${r#size#y}"
            case Area.AtPoint(_, _) => ""
        };
        let warnings = layout#issues |> List.filterMap(issue -> kindOfIssue(issue) |> Option.map(kind -> {
            let key = "Label: ${kind} role=${s#role}${at}";
            (key, "${key} ${issue}")
        }));
        WarnSink.warnKeyedAllThen(k#warnOnce, warnings, items)

    /// 知らせる種類の名前。UnusedOverflow は確かめる道具だけが読む。
    def kindOfIssue(issue: UiIssue): Option[String] = match issue {
        case UiIssue.UnusedOverflow(_) => None
        case UiIssue.TouchesFrame(_) => Some("TouchesFrame")
        case UiIssue.Truncated(_) => Some("Truncated")
        case UiIssue.Shrunk(_, _) => Some("Shrunk")
        case UiIssue.FontWithoutGlyphBoxes(font) => Some("FontWithoutGlyphBoxes(${font})")
        case UiIssue.UnknownRole(name) => Some("UnknownRole(${name})")
        case UiIssue.UndeclaredFrame(surface) => Some("UndeclaredFrame(${surface})")
        case UiIssue.Ignored(what) => Some("Ignored(${what})")
        case other => Some("${other}")
    }

    // ── 並べる ──

    def groundOf(on: On): Ground = match on {
        case On.Background => Ground.Bare
        case On.Surface(surface) => Ground.Panel(surface)
        case On.Frame(_) => Ground.Panel(Surface.Card)
    }

    /// 下地の枠の太さと、その内側に空ける幅。枠の線がある辺は、字の影と縁が線に乗らない幅を下限にする。
    def insetsOf(k: KitParts, on: On, spec: Spec): (Sides, Sides) =
        let clearance = Typeset.clearanceOf(k#measures#baseHeight);
        let (border, pad) = match on {
            case On.Background => (Typeset.evenSides(0.0), Typeset.evenSides(0.0))
            case On.Surface(surface) =>
                let side = Float64.max(clearance, k#measures#metrics#small);
                (Map.getWithDefault(surface, Typeset.evenSides(0.0), k#measures#frames),
                 { left = side, top = clearance, right = side, bottom = clearance })
            case On.Frame(f) => (f#border, Typeset.evenSides(clearance))
        };
        let reach = Typeset.reachOfText(k#measures, spec, groundOf(on));
        let least = (line, side, spread) -> if (line > 0.0) Float64.max(side, clearance + spread) else side;
        (border, { left = least(border#left, pad#left, reach#left), top = least(border#top, pad#top, reach#top),
                   right = least(border#right, pad#right, reach#right),
                   bottom = least(border#bottom, pad#bottom, reach#bottom) })

    def layoutOf(k: KitParts, area: Area, label: Label): (Spec, Typeset.Layout) =
        let LabelValue.LabelValue(given) = label;
        let s = Typeset.prepared(k#measures, given);
        let seen = Typeset.sidesOf(k#visible);
        let (place, ground) = match area {
            case Area.InRect(p) =>
                let (border, pad) = insetsOf(k, p#on, s);
                (Typeset.Place.InRoom(Typeset.roomOf(p#rect, border, pad, Typeset.overflowOf(s), seen), Typeset.Anchor.Center), groundOf(p#on))
            case Area.AtPoint(point, _) => (Typeset.Place.AtPoint(point, seen), Ground.Bare)
        };
        let layout = Typeset.fit(k#measures, k#fonts, s, place, ground);
        (s, {issues = List.append(layout#issues, askedIssues(k, s, area)) | layout})

    /// 指定そのものから分かる事: テーマに無い役割と面・点のまわりでは効かない指定。
    def askedIssues(k: KitParts, s: Spec, area: Area): List[UiIssue] =
        let placed = match area {
            case Area.InRect(place) => match place#on {
                case On.Surface(surface) =>
                    if (Map.memberOf(surface, k#measures#frames)) Nil else UiIssue.UndeclaredFrame("${surface}") :: Nil
                case _ => Nil
            }
            case Area.AtPoint(_, _) =>
                let overflowed = match Typeset.overflowOf(s) {
                    case Overflow.Contained => Nil
                    case _ => UiIssue.Ignored("overflow") :: Nil
                };
                let lined = if (Option.isEmpty(Typeset.maxLinesOf(s))) Nil else UiIssue.Ignored("maxLines") :: Nil;
                let scaled = if (Option.isEmpty(Typeset.minScaleOf(s))) Nil else UiIssue.Ignored("minScale") :: Nil;
                List.flatten(overflowed :: lined :: scaled :: Nil)
        };
        List.append(Typeset.roleIssues(k#measures, s), placed)

    // ── 描く ──

    def inkColor(k: KitParts, s: Spec, area: Area): Color =
        let p = k#theme;
        let variant = Option.getWithDefault(Variant.Normal, Typeset.variantOf(s));
        let flags = { focused = false, pressed = false, selected = Option.getWithDefault(false, Typeset.selectedOf(s)),
                      disabled = not Option.getWithDefault(true, Typeset.enabledOf(s)), progress = 0.0 };
        let faceFor = (surface, rect) ->
            { surface = surface, rect = rect, flags = flags, variant = variant, palette = p#palette };
        let input = under -> { role = s#role, flags = flags, variant = variant, under = under, palette = p#palette };
        match area {
            case Area.AtPoint(_, _) => Look.inkOf(p, input(None))
            case Area.InRect(place) => match place#on {
                case On.Background => Look.inkOf(p, input(None))
                case On.Surface(surface) => Look.inkOf(p, input(Some(faceFor(surface, place#rect))))
                case On.Frame(f) =>
                    Look.inkOf({ground = _ -> f#ground | p}, input(Some(faceFor(Surface.Card, place#rect))))
            }
        }
}
