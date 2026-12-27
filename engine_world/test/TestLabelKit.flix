// Label の試験が共有する部品: PixelMplus10 の表と、絵のある四角の測り直し。

mod TestLabelKit {

    use Ui.Role

    pub def path(): String = "../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf"

    pub def fonts(): UiFonts.Fonts \ IO =
        match (run { UiFonts.load(("t", path()) :: Nil) } with Fs.FileRead.runWithIO) {
            case Ok(f) => f
            case Err(e) => bug!(e)
        }

    /// 数字の幅が字ごとに違う書体。
    pub def unevenPath(): String = "../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf"

    pub def unevenFonts(): UiFonts.Fonts \ IO =
        match (run { UiFonts.load(("t", unevenPath()) :: Nil) } with Fs.FileRead.runWithIO) {
            case Ok(f) => f
            case Err(e) => bug!(e)
        }

    pub def unevenMetrics(): FontMetrics.FontMetrics \ IO =
        match (run { FontMetrics.load(unevenPath()) } with Fs.FileRead.runWithIO) {
            case Ok(m) => m
            case Err(e) => bug!(e)
        }

    pub def metrics(): FontMetrics.FontMetrics \ IO =
        match (run { FontMetrics.load(path()) } with Fs.FileRead.runWithIO) {
            case Ok(m) => m
            case Err(e) => bug!(e)
        }

    /// 本文 20 px。damage は 3px の縁を持つ。
    pub def theme(bodySize: Float64): UiTheme.Theme =
        let style = { font = "t", size = bodySize, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        TestUiKit.flat()
            |> UiTheme.withText(Role.Body, style)
            |> UiTheme.withText(Role.Numeric, style)
            |> UiTheme.withText(Role.Custom("damage"), { font = "t", size = 30.0, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink })
            |> UiTheme.withTextLayers(Role.Custom("damage"), LayerStyle.outlined(Color.rgb8(0, 0, 0), 3.0))

    pub def atlas(): FontAtlas =
        { textureName = "t", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0,
          effectRange = 0.3, glyphs = Map.empty() }

    pub def ctx(): App.ViewCtx =
        {warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas(), { x = 1280.0, y = 720.0 })}

    pub def kit(f: UiFonts.Fonts): Label.Kit = Label.kit(ctx(), theme(20.0), f)

    pub def rect(x: Float64, y: Float64, w: Float64, h: Float64): Rect2.Rect2 = TestUiKit.rect(x, y, w, h)

    pub def onFrame(border: Float64): Label.On =
        Label.On.Frame({ border = { left = border, top = border, right = border, bottom = border },
                         ground = Color.rgb8(20, 20, 20) })

    pub def shrunk(by: Float64, r: Rect2.Rect2): Rect2.Rect2 = Rect2.grow(-by, r)

    pub def grown(by: Float64, r: Rect2.Rect2): Rect2.Rect2 = Rect2.grow(by, r)

    pub def isInside(ink: Rect2.Rect2, limit: Rect2.Rect2): Bool =
        ink#position#x >= limit#position#x - 0.6 and ink#position#y >= limit#position#y - 0.6 and
        ink#position#x + ink#size#x <= limit#position#x + limit#size#x + 0.6 and
        ink#position#y + ink#size#y <= limit#position#y + limit#size#y + 0.6

    pub def isUnderlay(s: LayerStyle.LayerStyle): Bool =
        not List.exists(p -> Vector.get(0, p#row) == LayerStyle.kindFill(), LayerStyle.passesOf(s))

    def textOf(i: Render.PlacedItem): Option[(String, Float64)] =
        match i#item {
            case Render.Item.Text(t) => Some((t#text, t#fontSize))
            case Render.Item.Styled(s) => match s#shape {
                // 影と縁だけを先に敷く分は、同じ字を 2 度数えない。
                case Render.StyledShape.TextShape(t) => if (isUnderlay(s#style)) None else Some((t#text, t#fontSize))
            }
            case _ => None
        }

    /// 描く字の切れ端と、置き場所からの横の位置。
    def piecesOf(i: Render.PlacedItem, whole: String): List[{ text = String, x = Float64 }] =
        let one = { text = whole, x = 0.0 } :: Nil;
        match i#item {
            case Render.Item.Styled(s) => match s#shape {
                case Render.StyledShape.TextShape(t) => if (List.isEmpty(t#pieces)) one else t#pieces
            }
            case _ => one
        }

    /// 描いた字をつないだ物。
    pub def drawnText(items: List[Render.PlacedItem]): String =
        List.join("", List.filterMap(i -> textOf(i) |> Option.map(found -> { let (text, _) = found; text }), items))

    /// inkOf に、層が外へ出る幅を足した四角。
    pub def layeredInkOf(items: List[Render.PlacedItem], face: FontMetrics.FontMetrics): Option[Rect2.Rect2] =
        let outs = List.foldLeft((acc, i) -> match i#item {
            case Render.Item.Styled(s) =>
                let o = LayerStyle.outsetsOf(s#style);
                { left = Float64.max(acc#left, o#left), top = Float64.max(acc#top, o#top),
                  right = Float64.max(acc#right, o#right), bottom = Float64.max(acc#bottom, o#bottom) }
            case _ => acc
        }, { left = 0.0, top = 0.0, right = 0.0, bottom = 0.0 }, items);
        inkOf(items, face) |> Option.map(r ->
            TestUiKit.rect(r#position#x - outs#left, r#position#y - outs#top,
                           r#size#x + outs#left + outs#right, r#size#y + outs#top + outs#bottom))

    /// 描く物の全部の字の絵（層が外へ出る幅を含まない）を囲む四角。atlas の ascent は字の大きさの 12/16。
    pub def inkOf(items: List[Render.PlacedItem], face: FontMetrics.FontMetrics): Option[Rect2.Rect2] =
        let boxes = List.flatMap(i -> match textOf(i) {
            case None => Nil
            case Some((text, size)) => List.filterMap(piece ->
                FontMetrics.inkRectOf(piece#text, size, face) |> Option.map(r -> {
                    let x = i#at#x + piece#x + r#position#x;
                    let y = i#at#y + size * 12.0 / 16.0 + r#position#y;
                    (x, y, x + r#size#x, y + r#size#y)
                }), piecesOf(i, text))
        }, items);
        match boxes {
            case Nil => None
            case first :: rest =>
                let (l, t, r, b) = List.foldLeft((acc, box) -> {
                    let (l, t, r, b) = acc;
                    let (l2, t2, r2, b2) = box;
                    (Float64.min(l, l2), Float64.min(t, t2), Float64.max(r, r2), Float64.max(b, b2))
                }, first, rest);
                Some(TestUiKit.rect(l, t, r - l, b - t))
        }
}
