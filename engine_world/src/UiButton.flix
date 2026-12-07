// UiButton — 即時描画の押せるボタン（GUI.Button・Button ノードの形）。枠・地・字・押す範囲を 1 回の呼びで出す。
// 宣言 UI（ui.json の UiDoc）は layoutRects / hitTestUi で同じことをする。こちらは .ui.json を書かず
// View の中で矩形 1 枚だけ欲しい時の口で、並べ方は呼び手が rect で決める（レイアウト機構は持たない）。

pub mod UiButton {

    /// 見た目。borderWidth が 0 以下なら枠は描かない。hoverFill は cursor が rect の中にある間の地の色。
    pub type alias Style = { fill = Color, hoverFill = Color, border = Color, borderWidth = Float64,
                             textColor = Color, fontSize = Float64, z = Int32 }

    /// このフレームの押しの入力（cursor は design 座標・clicked は左ボタンが新しく押された拍）。
    /// { cursor = frame#cursor, clicked = frame#mouseClicked } で作る。
    pub type alias Press = { cursor = Vec2.Vec2, clicked = Bool }

    /// 描く物と、押されたか。
    pub type alias Button = { items = List[Render.PlacedItem], clicked = Bool }

    /// 枠と地だけの板（字なし・押し判定なし）。HUD のパネルに使う。枠は z、地は z+1。
    pub def panel(rect: Rect2.Rect2, style: Style): List[Render.PlacedItem] =
        panelWith(rect, style#fill, style)

    def panelWith(rect: Rect2.Rect2, fill: Color, style: Style): List[Render.PlacedItem] =
        let bw = Float64.max(0.0, style#borderWidth);
        let inner = Rect2.grow(-bw, rect);
        let borderItem = { at = rect#position, item = RawDraw.box(rect#size, style#border, style#z) };
        let fillItem = { at = inner#position, item = RawDraw.box(inner#size, fill, style#z + 1) };
        if (bw <= 0.0) fillItem :: Nil else borderItem :: fillItem :: Nil

    /// rect の中に cursor があるか（枠の外側の線まで含む）。
    pub def isHovered(press: Press, rect: Rect2.Rect2): Bool =
        Rect2.hasPoint(press#cursor, rect)

    /// ボタン 1 つ。地・枠・中央寄せの字（z+2）を描く物にし、press が rect の中の左クリックなら clicked = true。
    pub def make(atlas: FontAtlas, press: Press, rect: Rect2.Rect2, label: String, style: Style): Button =
        let hovered = isHovered(press, rect);
        let fill = if (hovered) style#hoverFill else style#fill;
        let text = TextDraw.centeredAt({ text = label, atlas = atlas, size = style#fontSize,
                                         color = style#textColor, z = style#z + 2,
                                         center = Rect2.center(rect) });
        { items = List.append(panelWith(rect, fill, style), text :: Nil),
          clicked = hovered and press#clicked }
}
