/// 画面の UI の見た目（色・書体・字の大きさ・余白）。画風に合わせて差し替える所はここだけ。
mod MenuTheme {

    use fge::{Color, Ui, UiTheme}

    // WhyNot: 字の大きさを書体の元の大きさ（10）の整数倍から外さない。ドット絵の字がにじむ。
    pub def build(): UiTheme.Theme =
        UiTheme.customPixel("default", 10.0, UiTheme.palette({
            ground = Color.rgb(0.05, 0.11, 0.10), surface = Color.rgb(0.10, 0.22, 0.19),
            ink = Color.rgb(0.88, 0.97, 0.82), accent = Color.rgb(0.55, 0.80, 0.45) }))
            |> UiTheme.withText(Ui.Role.Display, { font = "default", size = 30.0, lineHeight = 1.2, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink })
            |> UiTheme.withGaps({ small = 5.0, medium = 9.0, large = 16.0 })
            // WhyNot: 字の見える高さで詰めない。p や g の下の出っぱりで、並んだキーの高さが不ぞろいになる。
            |> UiTheme.withTextBox(Ui.Role.Caption, Ui.TextBox.Line)
}
