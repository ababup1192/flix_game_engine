/// 画面の UI の見た目（色・書体・字の大きさ・余白）。画風に合わせて差し替える所はここだけ。
mod MenuTheme {

    use fge::{Color, Ui, UiTheme}

    // WhyNot: ドット絵の書体では、字の大きさを元の大きさの整数倍から外さない。字がにじむ。
    pub def build(): UiTheme.Theme =
        let palette = UiTheme.palette({
            ground = Color.rgb(0.05, 0.11, 0.10), surface = Color.rgb(0.10, 0.22, 0.19),
            ink = Color.rgb(0.88, 0.97, 0.82), accent = Color.rgb(0.55, 0.80, 0.45) });
        // fge font display: 下の 1 行は題名の書体と大きさ。fge font add が書き替える
        let display = { font = "default", size = 30.0 };
        // fge font: 下の 1 行は fge font add が書き替える
        UiTheme.customPixel("default", 10.0, palette)
            |> UiTheme.withText(Ui.Role.Display, { font = display#font, size = display#size, lineHeight = 1.2, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink })
            |> UiTheme.withGaps({ small = 5.0, medium = 9.0, large = 16.0 })
            // WhyNot: 字の見える高さで詰めない。p や g の下の出っぱりで、並んだキーの高さが不ぞろいになる。
            |> UiTheme.withTextBox(Ui.Role.Caption, Ui.TextBox.Line)
}
