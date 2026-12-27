// テーマとフォントの中身。外へは UiTheme.Theme と UiFonts.Fonts の名前だけを出し、
// 並べる所と描く所がここから読む。ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Look {

    pub type alias ThemeParts = {
        metrics = UiTheme.Metrics, palette = UiTheme.Palette, baseHeight = Float64, nativeSize = Option[Float64], isDevelopment = Bool,
        ground = UiTheme.FaceInput -> Color, face = UiTheme.FaceInput -> List[Render.PlacedItem],
        mark = UiTheme.FaceInput -> List[Render.PlacedItem],
        // 選択の印の角の丸さ。既定の面の丸さに合わせ、差し替えた面では 0。
        corner = UiTheme.FaceInput -> Float64, ink = Option[UiTheme.InkInput -> Color],
        fallbackInk = (UiTheme.FaceInput -> Color) -> (UiTheme.Slot -> (UiTheme.InkInput -> Color)),
        frames = Map[Ui.Surface, Ui.Insets], textLayers = Map[Ui.Role, LayerStyle.LayerStyle],
        // textLayers の外へ出る幅。毎コマ測らないよう、層を足す時に一緒に作る。
        textOutsets = Map[Ui.Role, { left = Float64, top = Float64, right = Float64, bottom = Float64 }],
        textBoxes = Map[Ui.Role, Ui.TextBox], fits = Map[Ui.Role, UiTheme.Fit], panelBoxes = Map[String, (Ui.Gap, Ui.Gap)], sounds = Option[UiTheme.Sounds]
    }

    pub enum ThemeValue {
        case ThemeValue(ThemeParts)
    }

    pub enum FontsValue {
        case FontsValue(Map[String, FontMetrics.FontMetrics], Int64)
    }

    pub def partsOf(theme: UiTheme.Theme): ThemeParts =
        let ThemeValue.ThemeValue(p) = theme;
        p

    /// 字の色。ink を差し替えていないテーマは、そのテーマの面の代表の色に対して読める色を選ぶ。
    pub def inkOf(p: ThemeParts, input: UiTheme.InkInput): Color =
        match p#ink {
            case Some(f) => f(input)
            case None => p#fallbackInk(p#ground, textStyleOf(input#role, p#metrics)#ink, input)
        }

    /// name の送りの表。無い名前は全ての字が 1 em の仮の表。
    pub def faceOf(name: String, fonts: UiFonts.Fonts): FontMetrics.FontMetrics =
        let FontsValue.FontsValue(table, _) = fonts;
        match Map.get(name, table) {
            case Some(f) => f
            case None => FontMetrics.fixedEm()
        }

    pub def hasFont(name: String, fonts: UiFonts.Fonts): Bool =
        let FontsValue.FontsValue(table, _) = fonts;
        Map.memberOf(name, table)

    pub def fingerprintOf(fonts: UiFonts.Fonts): Int64 =
        let FontsValue.FontsValue(_, h) = fonts;
        h

    pub def textStyleOf(role: Ui.Role, m: UiTheme.Metrics): UiTheme.TextStyle = match role {
        case Ui.Role.Display => m#display
        case Ui.Role.Heading => m#heading
        case Ui.Role.Body => m#body
        case Ui.Role.Caption => m#caption
        case Ui.Role.Button => m#button
        case Ui.Role.Numeric => m#numeric
        case Ui.Role.Custom(name) => Map.getWithDefault(name, m#body, m#custom)
    }

    /// 役割の字の幅を測る関数（字の列の start から end の手前まで）。Numeric は数字を同じ幅で数え、字間を足す。
    pub def measureOf(role: Ui.Role, style: UiTheme.TextStyle, fonts: UiFonts.Fonts): (String, Int32, Int32) -> Float64 =
        measureOn(role, style, faceOf(style#font, fonts))

    pub def measureOn(role: Ui.Role, style: UiTheme.TextStyle,
                      face: FontMetrics.FontMetrics): (String, Int32, Int32) -> Float64 =
        let plain = match role {
            case Ui.Role.Numeric => (s, a, b) -> FontMetrics.tabularWidthOfRange(s, a, b, style#size, face)
            case _ => (s, a, b) -> FontMetrics.widthOfRange(s, a, b, style#size, face)
        };
        let gap = style#spacing * style#size;
        if (gap == 0.0) plain
        else (s, a, b) -> plain(s, a, b) + gap * Int32.toFloat64(Int32.max(0, charsBetween(s, a, b) - 1))

    /// 行の基準の線から、字を描く口へ渡す上端まで。仮の表と大きさの無い atlas は None。
    pub def dropOf(face: FontMetrics.FontMetrics, atlas: FontAtlas, size: Float64): Option[Float64] =
        if (FontMetrics.isFixedEm(face) or atlas#fontSize <= 0.0) None
        else Some(atlas#ascent * size / atlas#fontSize)

    /// 大文字で出す役割は大文字にする。並べる前に掛ける（幅が変わる）。
    pub def casedOf(style: UiTheme.TextStyle, text: String): String =
        if (style#isUppercase) String.toUpperCase(text) else text

    /// text を描く時の、字の切れ端と行の左端からの位置。1 回の描画で描ける列はそのまま 1 つ。
    pub def piecesOf(role: Ui.Role, style: UiTheme.TextStyle, face: FontMetrics.FontMetrics,
                     text: String): List[{ text = String, x = Float64 }] =
        let gap = style#spacing * style#size;
        let isUneven = match role {
            case Ui.Role.Numeric =>
                Float64.abs(FontMetrics.tabularWidthOf(text, style#size, face) -
                            FontMetrics.widthOf(text, style#size, face)) > 0.001
            case _ => false
        };
        if (gap != 0.0) spacedFrom(role, style, face, text, 0, 0.0, Nil)
        else if (isUneven) List.map(p -> { text = p#text, x = p#x }, FontMetrics.tabularPlacementsOf(text, style#size, face))
        else { text = text, x = 0.0 } :: Nil

    def spacedFrom(role: Ui.Role, style: UiTheme.TextStyle, face: FontMetrics.FontMetrics, text: String,
                   i: Int32, pen: Float64, done: List[{ text = String, x = Float64 }]): List[{ text = String, x = Float64 }] =
        if (i >= String.length(text)) List.reverse(done)
        else {
            let next = if (isLowSurrogateAt(text, i + 1)) i + 2 else i + 1;
            let char = String.slice(start = i, end = next, text);
            let own = FontMetrics.widthOf(char, style#size, face);
            let cell = match role {
                case Ui.Role.Numeric => FontMetrics.tabularWidthOf(char, style#size, face)
                case _ => own
            };
            spacedFrom(role, style, face, text, next, pen + cell + style#spacing * style#size,
                       { text = char, x = pen + (cell - own) / 2.0 } :: done)
        }

    def isLowSurrogateAt(text: String, i: Int32): Bool =
        if (i >= String.length(text)) false
        else {
            let c = Char.toBmpCodePoint(String.charAt(i, text));
            c >= 0xdc00 and c <= 0xdfff
        }

    pub def charsBetween(text: String, a: Int32, b: Int32): Int32 =
        List.foldLeft((n, i) -> if (isLowSurrogateAt(text, i)) n else n + 1, 0, List.range(a, b))

    /// 1 行の高さと、行の上端から字の上端まで・ベースラインまで。
    pub def lineOf(style: UiTheme.TextStyle, fonts: UiFonts.Fonts): { height = Float64, lead = Float64, baseline = Float64 } =
        let v = FontMetrics.verticalOf(style#size, faceOf(style#font, fonts));
        let glyphs = v#ascent - v#descent;
        let height = Float64.max(style#lineHeight * style#size, glyphs + v#lineGap);
        let lead = (height - glyphs) / 2.0;
        { height = height, lead = lead, baseline = lead + v#ascent }
}
