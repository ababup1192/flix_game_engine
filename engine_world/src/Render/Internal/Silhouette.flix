// Render.Internal.Silhouette — Render.silhouette の中身（光る Pass に描く黒い影絵）。ゲームからは Render.silhouette を呼ぶ。
pub mod Render.Internal.Silhouette {

    // WhyNot: wildcard の腕を使わない — Item に case を足した時、型検査がここを止める。
    pub def of(item: Render.Item): Option[Render.Item] =
        match item {
            case Render.Item.Sprite(s)  => ifNormal(s#blend, Render.Item.Sprite({ tint = black() | s }))
            case Render.Item.Text(x)    => Some(Render.Item.Text({ tint = black() | x }))
            case Render.Item.Styled(s)  =>
                let Render.StyledShape.TextShape(t) = s#shape;
                Some(Render.Item.Styled({ style = LayerStyle.mapColors(_ -> black(), s#style),
                                          shape = Render.StyledShape.TextShape({ tint = black() | t }) | s }))
            case Render.Item.Box(b)     => ifNormal(b#blend, Render.Item.Box({ color = black(), style = Option.map(DrawCmd.mapColors(_ -> black()), b#style) | b }))
            case Render.Item.Poly(p)    => ifNormal(p#blend, Render.Item.Poly({ color = black(), grad = Option.map(List.map(blackVertex), p#grad) | p }))
            case Render.Item.Shader(_)  => None
            case Render.Item.Scene3d(_) => None
            case Render.Item.MultiMesh2d(g) => ifNormal(g#blend, Render.Item.MultiMesh2d({ tint = Some(black()) | g }))
            case Render.Item.Clipped(c) => of(c#inner) |> Option.map(inner -> Render.Item.Clipped({ inner = inner | c }))
        }

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }

    def ifNormal(blend: DrawCmd.BlendMode, item: Render.Item): Option[Render.Item] = match blend {
        case DrawCmd.BlendMode.Normal   => Some(item)
        case DrawCmd.BlendMode.Add      => None
        case DrawCmd.BlendMode.Multiply => None
    }

    def blackVertex(v: DrawCmd.VertexTint): DrawCmd.VertexTint = { color = black() | v }
}
