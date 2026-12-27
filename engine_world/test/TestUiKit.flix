// Ui のテストが共有する部品: 全ての字が 1 em の仮のフォントと、数を読みやすくしたテーマ。

mod TestUiKit {

    use Ui.{TextBox, Key, Gap, Role}

    pub def palette(): UiTheme.Palette =
        UiTheme.palette({ ground = Color.rgb8(20, 22, 26), surface = Color.rgb8(34, 36, 42),
                          ink = Color.rgb8(238, 238, 240), accent = Color.rgb8(255, 196, 64) })

    /// 描いた字の (文, atlas)。層を重ねた字も数える。
    pub def glyphsOf(item: Render.Item): Option[(String, String)] = match item {
        case Render.Item.Text(t) => Some((t#text, t#fontAtlas#textureName))
        case Render.Item.Styled(s) => match s#shape {
            case Render.StyledShape.TextShape(t) => Some((t#text, t#fontAtlas#textureName))
        }
        case _ => None
    }

    /// 並べ方の試験が字の影と高さの取り方に左右されないようにする。
    pub def plainText(theme: UiTheme.Theme): UiTheme.Theme =
        let plain = LayerStyle.of(LayerStyle.Layer.Fill(LayerStyle.Paint.Inherit) :: Nil);
        let roles = Role.Display :: Role.Heading :: Role.Body :: Role.Caption :: Role.Button :: Role.Numeric :: Nil;
        List.foldLeft((t, role) -> t |> UiTheme.withTextLayers(role, plain) |> UiTheme.withTextBox(role, TextBox.Line),
                      theme, roles)

    /// 本文 20・行の高さ 1 倍（1 行 = 字の大きさ）・間隔の段はすべて 0。
    pub def flat(): UiTheme.Theme =
        let style = size -> { font = "t", size = size, lineHeight = 1.0, spacing = 0.0, isUppercase = false, ink = UiTheme.Slot.Ink };
        UiTheme.custom("t", 20.0, palette())
            |> UiTheme.withText(Role.Display, style(40.0))
            |> UiTheme.withText(Role.Heading, style(40.0))
            |> UiTheme.withText(Role.Body, style(20.0))
            |> UiTheme.withText(Role.Caption, style(10.0))
            |> UiTheme.withText(Role.Button, style(20.0))
            |> UiTheme.withText(Role.Numeric, style(20.0))
            |> UiTheme.withGaps({ small = 0.0, medium = 0.0, large = 0.0 })
            |> UiTheme.withListGap(0.0)
            |> plainText

    pub def fonts(): UiFonts.Fonts = UiFonts.fixedEm("t" :: Nil)

    pub def configOf(theme: UiTheme.Theme, w: Float64, h: Float64): Ui.Config =
        Ui.config(theme, fonts(), { size = { x = w, y = h }, sizeClass = Display.SizeClass.Large })

    /// 鍵の付いた大きさ固定の箱。
    pub def box(k: String, w: Float64, h: Float64): Ui.Node[msg] =
        Ui.canvas(Key.Name("art"), { x = w, y = h }) |> Ui.key(Key.Name(k))

    pub def stepped(cfg: Ui.Config, root: Ui.Node[String]): Ui.State =
        Ui.arrange(cfg, root, Ui.initial())

    pub def rect(x: Float64, y: Float64, w: Float64, h: Float64): Rect2.Rect2 =
        { position = { x = x, y = y }, size = { x = w, y = h } }

    pub def text(r: Rect2.Rect2): String =
        "${r#position#x},${r#position#y} ${r#size#x}x${r#size#y}"
}
