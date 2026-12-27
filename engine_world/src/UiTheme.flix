// UiTheme — Ui の画風。色・字・間隔・面の絵をまとめて持ち、テーマを替えると画面が丸ごと替わる。
// 利用例: let p = UiTheme.palette({ ground = g, surface = s, ink = i, accent = a });
//         let theme = UiTheme.custom("gothic", 20.0, p) |> UiTheme.withFont(Ui.Role.Heading, "brush")
//         テストで Assert.assertEq(expected = Nil, UiTheme.check(theme))

pub mod UiTheme {

    use Ui.{Flags, Gap, Role, Surface, Variant}
    use Ui.Internal.Look
    use Ui.Internal.Look.ThemeValue

    /// 役割の字が入らない時の縮め方。Cut = 1 行で下限まで縮め、入らなければ「…」。
    /// Wrap = 下限まで縮め、指定の行数まで折る。Whole = 入るまで縮めて全部出す。
    pub enum Fit with Eq, ToString {
        case Cut(Float64)
        case Wrap(Float64, Int32)
        case Whole
    }

    /// 色の置き場。
    pub enum Slot with Eq, Order, ToString {
        case Window
        case Card
        case Item
        case Button
        case Track
        case Fill
        case Ink
        case QuietInk
        case Accent
        case Danger
    }

    enum PaletteValue {
        case PaletteValue({ ground = Color, surface = Color, slots = Map[Slot, Color] })
    }

    pub type alias Palette = PaletteValue

    /// font = フォントの名前（太さは、太い書体を別の名前で登録して選ぶ）・size = 字の大きさ・
    /// lineHeight = 行の高さ（size に対する倍率）・spacing = 字と字の間に足す幅（size に対する割合）・
    /// isUppercase = 欧字を大文字で出す・ink = 字の色の置き場（withInk を書いたテーマは withInk が勝つ）。
    pub type alias TextStyle = {
        font = String, size = Float64, lineHeight = Float64, spacing = Float64, isUppercase = Bool, ink = Slot
    }

    /// 並びに効く値。6 つの役割と Custom の字と、間隔の 3 段、一覧の行の間隔、行の高さの下限（SmallTarget）。
    pub type alias Metrics = {
        display = TextStyle, heading = TextStyle, body = TextStyle, caption = TextStyle, button = TextStyle, numeric = TextStyle,
        custom = Map[String, TextStyle],
        small = Float64, medium = Float64, large = Float64, listGap = Float64, minTarget = Float64, barWidth = Float64
    }

    /// 面と選択の印を描く関数が受け取る値。
    pub type alias FaceInput = { surface = Surface, rect = Rect2.Rect2, flags = Flags, variant = Variant, palette = Palette }

    /// 字の色を決める関数が受け取る値。under は字の下の面を描いた時の入力（面の上でなければ None）。
    pub type alias InkInput = { role = Role, flags = Flags, variant = Variant, under = Option[FaceInput], palette = Palette }

    pub type alias Theme = ThemeValue

    /// 4 色から全部の色を作る。
    pub def palette(base: { ground = Color, surface = Color, ink = Color, accent = Color }): Palette =
        let surface = base#surface;
        let ink = base#ink;
        let slots = Map#{
            Slot.Window => surface,
            Slot.Card => Color.mix(surface, ink, 0.05),
            Slot.Item => Color.mix(surface, ink, 0.09),
            Slot.Button => Color.mix(surface, ink, 0.14),
            Slot.Track => Color.mix(surface, ink, 0.24),
            Slot.Fill => base#accent,
            Slot.Ink => ink,
            Slot.QuietInk => Color.mix(ink, surface, 0.22),
            Slot.Accent => base#accent,
            Slot.Danger => Color.rgb8(196, 62, 48)
        };
        PaletteValue.PaletteValue({ ground = base#ground, surface = surface, slots = slots })

    pub def withColor(slot: Slot, c: Color, p: Palette): Palette =
        let PaletteValue.PaletteValue(r) = p;
        PaletteValue.PaletteValue({ slots = Map.insert(slot, c, r#slots) | r })

    pub def colorOf(slot: Slot, p: Palette): Color =
        let PaletteValue.PaletteValue(r) = p;
        Map.getWithDefault(slot, r#surface, r#slots)

    /// 既定の面は枠の絵が無いので、太さ 0 と宣言しておく（素のテーマで UndeclaredFrame を出さない）。
    def plainFrames(): Map[Surface, Ui.Insets] =
        let none = { left = 0.0, top = 0.0, right = 0.0, bottom = 0.0 };
        List.foldLeft((acc, s) -> Map.insert(s, none, acc), Map.empty(),
            Surface.Window :: Surface.Card :: Surface.Item :: Surface.Button :: Surface.Track :: Surface.Fill :: Surface.KeyCap :: Nil)

    /// 全部の役割が font のテーマ。bodySize は本文の字の大きさ。
    pub def custom(font: String, bodySize: Float64, palette: Palette): Theme =
        let style = (scale, lineHeight) ->
            { font = font, size = bodySize * scale, lineHeight = lineHeight, spacing = 0.0, isUppercase = false, ink = Slot.Ink };
        ThemeValue.ThemeValue({
            metrics = { display = style(2.0, 1.2), heading = style(1.4, 1.3), body = style(1.0, 1.5),
                        caption = {ink = Slot.QuietInk | style(0.8, 1.4)}, button = style(1.0, 1.2), numeric = style(1.0, 1.2), custom = Map.empty(),
                        small = bodySize * 0.4, medium = bodySize * 0.8, large = bodySize * 1.6,
                        listGap = bodySize * 0.2, minTarget = 24.0, barWidth = bodySize * 8.0 },
            palette = palette, baseHeight = 720.0, nativeSize = None, isDevelopment = false,
            ground = defaultGround, face = defaultFace, mark = _ -> Nil, corner = defaultCorner, ink = None, fallbackInk = defaultInk,
            frames = plainFrames(), textLayers = Map.empty(), textOutsets = Map.empty(), textBoxes = Map#{Role.Button => Ui.TextBox.Line}, fits = Map.empty(), panelBoxes = Map.empty(), sounds = None
        })

    /// ドット絵向けのテーマ。nativeSize は書体の元の大きさ。Display だけ 2 倍・ほかは等倍で、間隔と行の高さは整数。
    // WhyNot: custom の倍率を使わない — 整数倍でない大きさはドット絵の字がにじむ。
    pub def customPixel(font: String, nativeSize: Float64, palette: Palette): Theme =
        let style = (scale, lineHeight) -> {
            let size = nativeSize * scale;
            { font = font, size = size, lineHeight = whole(size * lineHeight) / size, spacing = 0.0, isUppercase = false,
              ink = Slot.Ink }
        };
        let gap = k -> whole(nativeSize * k);
        let metrics = { display = style(2.0, 1.2), heading = style(1.0, 1.3), body = style(1.0, 1.5),
                        caption = {ink = Slot.QuietInk | style(1.0, 1.4)}, button = style(1.0, 1.2), numeric = style(1.0, 1.2), custom = Map.empty(),
                        small = gap(0.4), medium = gap(0.8), large = gap(1.6), listGap = Float64.max(1.0, gap(0.2)),
                        minTarget = nativeSize * 2.0, barWidth = gap(8.0) };
        mapParts(p -> {metrics = metrics, nativeSize = Some(nativeSize) | p}, custom(font, nativeSize, palette))

    def whole(v: Float64): Float64 = Float64.floor(v + 0.5)

    /// list の行に使う高さ（本文の 1 行と、面の上下の余白）。
    /// list の行の高さの既定（本文 1 行と上下の余白）。
    pub def rowHeightOf(theme: Theme): Float64 =
        let m = Look.partsOf(theme)#metrics;
        m#body#size * m#body#lineHeight + m#medium * 2.0

    /// App.withUi の画面の音（project.json の音の名前）。move = 選びが移った・press = 押した・cancel = 取り消した・
    /// blocked = 使えない部品を押した。
    pub type alias Sounds = { move = String, press = String, cancel = String, blocked = String }

    pub def withSounds(sounds: Sounds, t: Theme): Theme =
        mapParts(p -> {sounds = Some(sounds) | p}, t)

    /// 画風を決める前の仮のテーマ。画面に開発用の印が出る。
    pub def development(): Theme =
        let p = palette({ ground = Color.rgb8(24, 26, 30), surface = Color.rgb8(40, 43, 50),
                          ink = Color.rgb8(236, 238, 242), accent = Color.rgb8(255, 196, 64) });
        mapParts(t -> {isDevelopment = true | t}, custom("default", 20.0, p))

    def mapParts(f: Look.ThemeParts -> Look.ThemeParts, t: Theme): Theme =
        ThemeValue.ThemeValue(f(Look.partsOf(t)))

    def mapMetrics(f: Metrics -> Metrics, t: Theme): Theme =
        mapParts(p -> {metrics = f(p#metrics) | p}, t)

    def mapText(f: TextStyle -> TextStyle, role: Role, m: Metrics): Metrics = match role {
        case Role.Display => {display = f(m#display) | m}
        case Role.Heading => {heading = f(m#heading) | m}
        case Role.Body => {body = f(m#body) | m}
        case Role.Caption => {caption = f(m#caption) | m}
        case Role.Button => {button = f(m#button) | m}
        case Role.Numeric => {numeric = f(m#numeric) | m}
        case Role.Custom(name) => {custom = Map.insert(name, f(Map.getWithDefault(name, m#body, m#custom)), m#custom) | m}
    }

    /// role の字だけ別のフォントにする。
    pub def withFont(role: Role, font: String, t: Theme): Theme =
        mapMetrics(m -> mapText(s -> {font = font | s}, role, m), t)

    pub def withText(role: Role, style: TextStyle, t: Theme): Theme =
        mapMetrics(m -> mapText(_ -> style, role, m), t)

    pub def withGaps(g: { small = Float64, medium = Float64, large = Float64 }, t: Theme): Theme =
        mapMetrics(m -> {small = g#small, medium = g#medium, large = g#large | m}, t)

    /// list の行と行の間隔（画面ごとには Ui.gap で替える）。
    pub def withListGap(v: Float64, t: Theme): Theme =
        mapMetrics(m -> {listGap = v | m}, t)

    /// 面の絵を差し替える。ground はその面の代表の色（check の明るさの比に使う）。
    /// 枠の太さの宣言は消える（差し替えた絵の枠は withFrame で言う）。
    pub def withFace(ground: FaceInput -> Color, face: FaceInput -> List[Render.PlacedItem], t: Theme): Theme =
        mapParts(p -> {ground = ground, face = face, corner = _ -> 0.0, frames = Map.empty() | p}, t)

    /// 選択の印を差し替える。何も描かなくても部品が枠を出す。
    /// 渡された矩形の内側に描く（外に出た分は一覧で切れ、隣の部品に重なる）。
    pub def withMark(mark: FaceInput -> List[Render.PlacedItem], t: Theme): Theme =
        mapParts(p -> {mark = mark | p}, t)

    /// surface の面の絵と、その枠の太さ（面の外の端から内側の線の終わりまで）。手で置く字は枠の内側へ収まる。
    // WhyNot: 絵と太さを別の口にしない — 片方だけ差し替えると、字が絵の枠に被る。
    pub def withFrame(surface: Surface, border: Ui.Insets, art: FaceInput -> List[Render.PlacedItem], t: Theme): Theme =
        mapParts(p -> {
            frames = Map.insert(surface, border, p#frames),
            corner = f -> if (f#surface == surface) 0.0 else (p#corner)(f),
            face = f -> if (f#surface == surface) art(f) else (p#face)(f) | p
        }, t)

    /// role の字のリッチな見た目（影・縁・塗りの層）。
    pub def withTextLayers(role: Role, style: LayerStyle.LayerStyle, t: Theme): Theme =
        mapParts(p -> {textLayers = Map.insert(role, style, p#textLayers),
                       textOutsets = Map.insert(role, LayerStyle.outsetsOf(style), p#textOutsets) | p}, t)

    /// 名前つきの面の余白と、直下の並びの空き。
    pub type alias BoxStyle = { padding = Gap, gap = Gap }

    /// 面の既定の余白と空き（変えたい欄だけ書き換える）。
    pub def box(): BoxStyle = { padding = Gap.Medium, gap = Gap.Small }

    /// Variant.Custom(name) の面（Ui.card など）の余白と、直下の並びの空き。部品に直に書いた padding と gap が勝つ。
    /// list の行間には効かない（card に Ui.gap を書けば効く）。
    pub def withBox(name: String, box: BoxStyle, t: Theme): Theme =
        mapParts(p -> {panelBoxes = Map.insert(name, (box#padding, box#gap), p#panelBoxes) | p}, t)

    /// role の字の部品の高さの取り方（書かなければ Button は Line・ほかは Visible）。
    pub def withTextBox(role: Role, box: Ui.TextBox, t: Theme): Theme =
        mapParts(p -> {textBoxes = Map.insert(role, box, p#textBoxes) | p}, t)

    /// role の字が入らない時の縮め方（書かなければ縮めずに省く）。Label.minScale・maxLines を書いた字はそちらが勝つ。
    /// 数の字はどれを選んでも切らない。
    pub def withFit(role: Role, fit: Fit, t: Theme): Theme =
        mapParts(p -> {fits = Map.insert(role, fit, p#fits) | p}, t)

    pub def withInk(ink: InkInput -> Color, t: Theme): Theme =
        mapParts(p -> {ink = Some(ink) | p}, t)

    def resized(fontScale: Float64, gapScale: Float64, m: Metrics): Metrics =
        let grow = s -> {size = s#size * fontScale | s};
        { display = grow(m#display), heading = grow(m#heading), body = grow(m#body), caption = grow(m#caption),
          button = grow(m#button), numeric = grow(m#numeric), custom = Map.map(grow, m#custom),
          small = m#small * gapScale, medium = m#medium * gapScale, large = m#large * gapScale,
          listGap = m#listGap * gapScale, minTarget = m#minTarget, barWidth = m#barWidth * gapScale }

    /// 720 より高い設計の画面向けに、基準の高さからの倍率で字と間隔を広げる。
    // WhyNot: ドット絵の低い画面には使わない — 字が読めない大きさに縮む。custom の bodySize に書体の元の大きさを渡す。
    pub def scaledTo(height: Float64, theme: Theme): Theme =
        let p = Look.partsOf(theme);
        let k = height / p#baseHeight;
        mapParts(q -> {metrics = resized(k, k, q#metrics), baseHeight = height | q}, theme)

    /// 小さい画面では字と間隔を広げる。
    pub def forSizeClass(c: Display.SizeClass, theme: Theme): Theme = match c {
        case Display.SizeClass.Small => mapMetrics(m -> resized(1.2, 1.2, m), theme)
        case Display.SizeClass.Medium => mapMetrics(m -> resized(1.1, 1.1, m), theme)
        case Display.SizeClass.Large => theme
    }

    def slotOf(s: Surface): Slot = match s {
        case Surface.Window => Slot.Window
        case Surface.Card => Slot.Card
        case Surface.Item => Slot.Item
        case Surface.Button => Slot.Button
        case Surface.Track => Slot.Track
        case Surface.Fill => Slot.Fill
        case Surface.KeyCap => Slot.Button
    }

    def defaultGround(f: FaceInput): Color =
        let p = f#palette;
        let plain = colorOf(slotOf(f#surface), p);
        let kind = match f#variant {
            case Variant.Primary => Color.mix(plain, colorOf(Slot.Accent, p), 0.6)
            case Variant.Danger => Color.mix(plain, colorOf(Slot.Danger, p), 0.6)
            case Variant.Normal => plain
            case Variant.Quiet => plain
            case Variant.Custom(_) => plain
        };
        if (f#flags#disabled) Color.mix(kind, colorOf(Slot.Window, p), 0.5)
        else if (f#flags#selected or f#flags#focused or f#flags#pressed) Color.mix(kind, colorOf(Slot.Accent, p), 0.18)
        else kind

    def defaultFace(f: FaceInput): List[Render.PlacedItem] =
        let size = f#rect#size;
        { at = f#rect#position, item = RawDraw.box(size, defaultGround(f), 0) |> Render.rounded(defaultCorner(f)) } :: Nil

    def defaultCorner(f: FaceInput): Float64 =
        let size = f#rect#size;
        Float64.min(12.0, Float64.min(size#x, size#y) / 4.0)

    /// ink を差し替えていない時の字の色。
    // WhyNot: テーマを作る時に閉じ込めない — 後から withFace で替えた面の色を見ないまま字の色を選ぶ。
    def defaultInk(ground: FaceInput -> Color, slot: Slot, i: InkInput): Color =
        let p = i#palette;
        let PaletteValue.PaletteValue(r) = p;
        let under = match i#under {
            case Some(face) => ground(face)
            case None => r#ground
        };
        let own = colorOf(slot, p);
        // 字の色の置き場を選んで指定した役割は、その色のまま出す（明るさの比は check が言う）。
        let isPlain = slot == Slot.Ink or slot == Slot.QuietInk;
        let wanted = if (i#flags#disabled) colorOf(Slot.QuietInk, p) else own;
        let needed = if (i#flags#disabled) 3.0 else 4.5;
        let readable =
            if (contrastOf(wanted, under) >= needed or (not isPlain and not i#flags#disabled)) wanted
            else {
                let candidates = colorOf(Slot.Ink, p) :: r#ground :: r#surface :: Color.rgb8(0, 0, 0) :: Color.rgb8(255, 255, 255) :: Nil;
                List.foldLeft((best, c) -> if (contrastOf(c, under) > contrastOf(best, under)) c else best, wanted, candidates)
            };
        if (i#flags#disabled) faded(readable, under, 0.0, 1.0, 12) else readable

    /// 使えない字の色: 下の面へ、明るさの比が 3 を切らない所まで寄せる（通常の字とはっきり違う弱さにする）。
    def faded(ink: Color, under: Color, lo: Float64, hi: Float64, rounds: Int32): Color =
        if (rounds <= 0) Color.mix(ink, under, lo)
        else {
            let mid = (lo + hi) / 2.0;
            if (contrastOf(Color.mix(ink, under, mid), under) >= 3.05) faded(ink, under, mid, hi, rounds - 1)
            else faded(ink, under, lo, mid, rounds - 1)
        }

    def linear(v: Float64): Float64 =
        if (v <= 0.03928) v / 12.92 else Float64.pow({base = (v + 0.055) / 1.055}, 2.4)

    def luminanceOf(c: Color): Float64 = 0.2126 * linear(c#r) + 0.7152 * linear(c#g) + 0.0722 * linear(c#b)

    /// 2 色の明るさの比（1〜21）。
    def contrastOf(a: Color, b: Color): Float64 =
        let x = luminanceOf(a);
        let y = luminanceOf(b);
        (Float64.max(x, y) + 0.05) / (Float64.min(x, y) + 0.05)

    /// 読みにくくなる所の列（docs/ui-design.md の V1〜V4）。空なら合格。
    pub def check(theme: Theme): List[String] =
        let p = Look.partsOf(theme);
        List.flatten(sizeProblems(p) :: contrastProblems(p) :: markProblems(p) :: accentProblems(p) :: customProblems(p) ::
                     fillProblems(p) :: Nil)

    def roles(p: Look.ThemeParts): List[Role] =
        List.append(Role.Display :: Role.Heading :: Role.Body :: Role.Caption :: Role.Button :: Role.Numeric :: Nil,
                    List.map(Role.Custom, List.map(fst, Map.toList(p#metrics#custom))))

    // WhyNot: 名前の数で数えない — 同じ大きさで色だけ違う役割は、画面の字の段を増やさない。
    def customProblems(p: Look.ThemeParts): List[String] =
        let sizes = Map.valuesOf(p#metrics#custom) |> List.map(style -> style#size) |> Sort.sortStable;
        let (count, _) = List.foldLeft((acc, size) -> {
            let (steps, smallest) = acc;
            if (steps > 0 and size <= smallest * 1.1 + 0.001) acc else (steps + 1, size)
        }, (0, 0.0), sizes);
        if (count > 6) "V4 Custom の役割の大きさが ${count} 段ある（6 段まで）" :: Nil else Nil

    def fillProblems(p: Look.ThemeParts): List[String] =
        Map.toList(p#textLayers) |> List.filterMap(pair -> {
            let (role, style) = pair;
            if (not hasSolidFill(style)) None
            else Some("V3 ${role} の層の Fill(Solid) は Variant・選択の色を消す（塗りは Fill(Inherit)、色は withInk）")
        })

    def hasSolidFill(style: LayerStyle.LayerStyle): Bool =
        List.exists(pass -> Vector.get(0, pass#row) == LayerStyle.kindFill() and (match pass#ink {
            case LayerStyle.Ink.Flat(_) => true
            case _ => false
        }), LayerStyle.passesOf(style))

    def sizeProblems(p: Look.ThemeParts): List[String] =
        roles(p) |> List.filterMap(role -> {
            let size = Look.textStyleOf(role, p#metrics)#size;
            let isSmall = match p#nativeSize {
                case Some(native) => size < native
                case None => size * 720.0 / p#baseHeight < 12.0
            };
            if (isSmall) Some("V4 ${role} の字が小さい（高さ ${p#baseHeight} に ${size}）")
            else None
        })

    def flagsFor(selected: Bool, focused: Bool, disabled: Bool): Flags =
        { focused = focused, pressed = false, selected = selected, disabled = disabled, progress = 0.0 }

    def contrastProblems(p: Look.ThemeParts): List[String] =
        let surfaces = Surface.Window :: Surface.Card :: Surface.Item :: Surface.Button :: Surface.Track :: Surface.Fill :: Surface.KeyCap :: Nil;
        let states = flagsFor(false, false, false) :: flagsFor(true, false, false) :: flagsFor(false, true, false) ::
            flagsFor(false, false, true) :: flagsFor(true, false, true) :: Nil;
        let variants = Variant.Normal :: Variant.Primary :: Variant.Danger :: Variant.Quiet :: Nil;
        let rect = { position = { x = 0.0, y = 0.0 }, size = { x = 200.0, y = 40.0 } };
        roles(p) |> List.flatMap(role -> {
            let size = Look.textStyleOf(role, p#metrics)#size;
            let big = match p#nativeSize {
                case Some(native) => size >= native * 2.0
                case None => size * 720.0 / p#baseHeight >= 24.0
            };
            surfaces |> List.filterMap(surface -> {
                let bad = states |> List.exists(flags -> variants |> List.exists(variant -> {
                    let face = { surface = surface, rect = rect, flags = flags, variant = variant, palette = p#palette };
                    let ink = Look.inkOf(p, { role = role, flags = flags, variant = Variant.Normal, under = Some(face), palette = p#palette });
                    // 使えない字は層の塗りより字の色が勝つ。
                    let painted = match Map.get(role, p#textLayers) {
                        case Some(style) if not flags#disabled => LayerStyle.fillColorOf(ink, style)
                        case _ => ink
                    };
                    contrastOf(painted, p#ground(face)) < (if (big or flags#disabled) 3.0 else 4.5)
                }));
                if (bad) Some("V3 ${surface} の上の ${role} の明るさの比が足りない") else None
            })
        })

    def other(i: Render.PlacedItem): String = "other ${i#at#x} ${i#at#y}"

    def shapesOf(items: List[Render.PlacedItem]): Set[String] =
        items |> List.map(i -> match i#item {
            case Render.Item.Box(b) => "box ${i#at#x} ${i#at#y} ${b#size#x} ${b#size#y}"
            case Render.Item.Poly(q) => "poly ${i#at#x} ${i#at#y} ${List.map(v -> "${v#x},${v#y}", q#vertices)}"
            case Render.Item.Sprite(_) => other(i)
            case Render.Item.Text(_) => other(i)
            case Render.Item.Styled(_) => other(i)
            case Render.Item.Clipped(_) => other(i)
            case Render.Item.Shader(_) => other(i)
            case Render.Item.Scene3d(_) => other(i)
            case Render.Item.MultiMesh2d(_) => other(i)
        }) |> List.toSet

    def markProblems(p: Look.ThemeParts): List[String] =
        let input = { surface = Surface.Item, rect = { position = { x = 0.0, y = 0.0 }, size = { x = 200.0, y = 40.0 } },
                      flags = flagsFor(true, false, false), variant = Variant.Normal, palette = p#palette };
        let mark = shapesOf(p#mark(input));
        let face = shapesOf(p#face({ flags = flagsFor(false, false, false) | input }));
        if (not Set.isEmpty(mark) and Set.isSubsetOf(mark, face)) "V2 選択の印が面と同じ形で、色だけの違いになる" :: Nil
        else Nil

    def hueOf(c: Color): Option[Int32] =
        let hi = Float64.max(c#r, Float64.max(c#g, c#b));
        let lo = Float64.min(c#r, Float64.min(c#g, c#b));
        if (hi < 0.5 or hi - lo < hi * 0.55) None
        else {
            let d = hi - lo;
            let raw =
                if (hi == c#r) (c#g - c#b) / d
                else if (hi == c#g) 2.0 + (c#b - c#r) / d
                else 4.0 + (c#r - c#g) / d;
            let turns = if (raw < 0.0) raw + 6.0 else raw;
            Some(Float64.truncateToInt32(Float64.floor(turns + 0.5)) `Int32.modulo` 6)
        }

    def accentProblems(p: Look.ThemeParts): List[String] =
        let slots = Slot.Window :: Slot.Card :: Slot.Item :: Slot.Button :: Slot.Track :: Slot.Fill :: Slot.Ink ::
            Slot.QuietInk :: Slot.Accent :: Slot.Danger :: Nil;
        let hues = slots |> List.filterMap(s -> hueOf(colorOf(s, p#palette))) |> List.toSet;
        if (Set.size(hues) > 2) "V1 目立つ色が ${Set.size(hues)} 色ある（2 色まで）" :: Nil
        else Nil
}
