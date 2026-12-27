/// 画面の UI の見た目（色・書体・字の大きさ・余白）。画風に合わせて差し替える所はここだけ。
mod MenuTheme {

    use fge::{Color, RawDraw, Render, Ui, UiTheme, Vec2}

    // WhyNot: 字の大きさを書体の元の大きさ（10）の整数倍から外さない。ドット絵の字がにじむ。
    pub def build(theme: ThemeDoc.Doc): UiTheme.Theme =
        let c = ThemeDoc.rec(theme);
        let edge = w -> { left = w, top = w, right = w, bottom = w };
        UiTheme.customPixel("default", 10.0, UiTheme.palette({ ground = c#bg, surface = c#bg, ink = c#accentLight, accent = c#accent }))
            |> UiTheme.withText(Ui.Role.Display, { font = "default", size = 30.0, lineHeight = 1.2, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink })
            |> UiTheme.withGaps({ small = 5.0, medium = 9.0, large = 16.0 })
            // WhyNot: 字の見える高さで詰めない。p や g の下の出っぱりで、並んだキーの高さが不ぞろいになる。
            |> UiTheme.withTextBox(Ui.Role.Caption, Ui.TextBox.Line)
            |> UiTheme.withFrame(Ui.Surface.Window, edge(3.0), f -> framed(f, 3.0, c#accent, c#bg))
            |> UiTheme.withFrame(Ui.Surface.Button, edge(2.0), f -> framed(f, 2.0, c#accentDark, if (f#flags#focused) c#accentDark else c#bg))

    // WhyNot: 角を丸めない。ドット絵の画面に、なめらかな曲線が混ざる。
    def framed(f: UiTheme.FaceInput, width: Float64, line: Color, inside: Color): List[Render.PlacedItem] =
        let at = f#rect#position;
        let size = f#rect#size;
        { at = at, item = RawDraw.box(size, line, 0) }
            :: { at = Vec2.add(at, { x = width, y = width }), item = RawDraw.box(Vec2.sub(size, { x = width * 2.0, y = width * 2.0 }), inside, 0) } :: Nil
}
