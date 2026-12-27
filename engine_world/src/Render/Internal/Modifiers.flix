// Render.Internal.Modifiers — Render の 修飾（rounded・fade・tinted・outline など）と、*All 版・置き場の決め方（Render の中身・ゲームからは Render の pub 越しに呼ぶ。型と doc は Render に置く）。
// lint-view: 対象外 — 描画物の色・濃さ・大きさを替える関数で、絵を並べる View ではない。
pub mod Render.Internal.Modifiers {

    pub def rounded(radius: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                Render.Item.Box({ style = Some(DrawCmd.withCornerRadius(radius, Render.styleOf(b#style))) | b })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.rounded: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def fade(alpha: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ alpha = alpha | s })
            case Render.Item.Box(b)    => Render.Item.Box({ alpha = alpha | b })
            case Render.Item.Poly(p)   => Render.Item.Poly({ alpha = alpha | p })
            case Render.Item.Text(t)   => Render.Item.Text({ alpha = alpha | t })
            case Render.Item.Styled(s) => Render.Item.Styled({ alpha = alpha | s })
            case Render.Item.Shader(s) => Render.Item.Shader({ alpha = alpha | s })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ alpha = alpha | g })
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.fade: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def fadeAll(alpha: Float64, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.map(placed -> Render.overItem(fade(alpha), placed))

    pub def fadeBy(alpha: Float64, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        if (alpha >= 1.0) items
        else if (alpha <= 0.003) Nil
        else items |> List.map(placed -> Render.overItem(dimmedBy(alpha), placed))

    def dimmedBy(k: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ alpha = s#alpha * k | s })
            case Render.Item.Box(b)    => Render.Item.Box({ alpha = b#alpha * k | b })
            case Render.Item.Poly(p)   => Render.Item.Poly({ alpha = p#alpha * k | p })
            case Render.Item.Text(t)   => Render.Item.Text({ alpha = t#alpha * k | t })
            case Render.Item.Styled(s) => Render.Item.Styled({ alpha = s#alpha * k | s })
            case Render.Item.Shader(s) => Render.Item.Shader({ alpha = s#alpha * k | s })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ alpha = g#alpha * k | g })
            // 3D の場面は濃さを持たない。
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.fadeBy: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def blended(mode: DrawCmd.BlendMode, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ blend = mode | s })
            case Render.Item.Box(b)    => Render.Item.Box({ blend = mode | b })
            case Render.Item.Poly(p)   => Render.Item.Poly({ blend = mode | p })
            case Render.Item.Shader(s) => Render.Item.Shader({ blend = mode | s })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ blend = mode | g })
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.blended: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def snapped(step: Float64, item: Render.Item): Render.Item =
        if (not Float64.isFinite(step) or step <= 0.0) item
        else Render.onLeaf(leaf -> match leaf {
            case Render.Item.Poly(p) => Render.Item.Poly({ vertices = List.map(Render.snapVec(step), p#vertices) | p })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d(Render.Internal.MultiMeshItem.snapped(step, Vec2.zero(), Vec2.zero(), g))
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Box(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.snapped: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def snappedAll(step: Float64, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        if (not Float64.isFinite(step) or step <= 0.0) items
        else items |> List.map(p -> snapPlaced(step, p))

    def snapPlaced(step: Float64, p: Render.PlacedItem): Render.PlacedItem =
        let (at, item) = snapItemAt(step, p#at, p#item);
        { at = at, item = item }

    /// 置き場所 at の item を升目へ載せた (置き場所, item)。Clipped は芯へ届けて clip 矩形は丸めない。
    def snapItemAt(step: Float64, at: Vec2.Vec2, item: Render.Item): (Vec2.Vec2, Render.Item) =
        match item {
            case Render.Item.Clipped(c)     =>
                let (movedAt, inner) = snapItemAt(step, at, c#inner);
                (movedAt, Render.Item.Clipped({ inner = inner | c }))
            case Render.Item.MultiMesh2d(g) =>
                let newAt = Render.snapVec(step, at);
                (newAt, Render.Item.MultiMesh2d(Render.Internal.MultiMeshItem.snapped(step, at, newAt, g)))
            case Render.Item.Sprite(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Text(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Styled(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Box(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Poly(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Shader(_) => (Render.snapVec(step, at), snapped(step, item))
            case Render.Item.Scene3d(_) => (Render.snapVec(step, at), snapped(step, item))
        }

    pub def tinted(color: Color, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(sp) => Render.Item.Sprite({ tint = color | sp })
            case Render.Item.Poly(p) if not Option.isEmpty(p#texture) => Render.Item.Poly({ color = color | p })
            case Render.Item.Poly(_) => leaf
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ tint = Some(color) | g })
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Box(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.tinted: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def tintedAll(color: Color, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.map(p -> { item = tinted(color, p#item) | p })

    pub def masked(polys: List[List[Vec2.Vec2]], item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ maskPolys = polys | s })
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Box(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.masked: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def squashedY(k: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ squashY = k | s })
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Box(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.squashedY: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def boxAsPoly(item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                if (Float64.abs(b#rotation) > 0.000001 or not plainStyle(b#style)) leaf
                else Render.Item.Poly({ vertices = { x = 0.0, y = 0.0 } :: { x = b#size#x, y = 0.0 }
                                     :: { x = b#size#x, y = b#size#y } :: { x = 0.0, y = b#size#y } :: Nil,
                                 color = b#color, alpha = b#alpha, zIndex = b#zIndex,
                                 blend = b#blend, grad = None, triangles = None, texture = None })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.boxAsPoly: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    /// その箱が「ただの単色の矩形」か（角丸・枠線・縞・市松がどれも無い）。
    def plainStyle(style: Option[GameEngine.BoxStyle]): Bool =
        match style {
            case None    => true
            case Some(s) =>
                let DrawCmd.BoxStyle.BoxStyle(rad, bw, _br, _bg, _bb, ba,
                                              _sr, _sg, _sb, sa, _sw, _sp, _sd,
                                              _kr, _kg, _kb, ka, _kc) = s;
                Float64.abs(rad) < 0.000001
                    and Float64.abs(bw) < 0.000001
                    and ba == 0.0
                    and sa == 0.0
                    and ka == 0.0
        }

    pub def turned(t: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) => Render.Item.Sprite({ rotation = s#rotation + t | s })
            case Render.Item.Box(b)    => Render.Item.Box({ rotation = b#rotation + t | b })
            case Render.Item.Text(x)   => Render.Item.Text({ rotation = x#rotation + t | x })
            case Render.Item.Styled(s) => Render.Item.Styled({ rotation = s#rotation + t | s })
            case Render.Item.Poly(p)   => Render.Item.Poly({ vertices = Render.rotated(t, p#vertices) | p })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ rotation = g#rotation + t | g })
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.turned: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def turnedAll(t: Float64, pivot: Vec2.Vec2, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.map(placed -> {
            let anchor = anchorOf(placed);
            let shift = Vec2.sub(Render.rotAbout(t, pivot, anchor), anchor);
            { at = Vec2.add(placed#at, shift), item = turned(t, placed#item) }
        })

    pub def rotatedAroundAll(t: Float64, pivot: Vec2.Vec2, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.map(placed -> match Render.leafOf(placed#item) {
            case Render.Item.Shader(_)  => placed
            case Render.Item.Scene3d(_) => placed
            case Render.Item.Sprite(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.Text(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.Styled(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.Box(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.Poly(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.MultiMesh2d(_) => { at = Render.rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case Render.Item.Clipped(_) => bug!("Render.rotatedAroundAll: leafOf が Clipped を剥がすのでここには届かない")
        })

    /// その item が「自分の軸で回るときの中心」（画面座標）。turnedAll はこの点を pivot の
    /// まわりに動かすことで、部品の自転と公転を噛み合わせる。
    def anchorOf(placed: Render.PlacedItem): Vec2.Vec2 =
        match Render.leafOf(placed#item) {
            case Render.Item.Box(b) => Vec2.add(placed#at, Vec2.div(b#size, 2.0))
            case Render.Item.Sprite(_) => placed#at
            case Render.Item.Text(_) => placed#at
            case Render.Item.Styled(_) => placed#at
            case Render.Item.Poly(_) => placed#at
            case Render.Item.Shader(_) => placed#at
            case Render.Item.Scene3d(_) => placed#at
            case Render.Item.MultiMesh2d(_) => placed#at
            case Render.Item.Clipped(_) => bug!("Render.anchorOf: leafOf が Clipped を剥がすのでここには届かない")
        }

    pub def outline(color: Color, width: Float64, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                Render.Item.Box({ style = Some(DrawCmd.withBorder(color, width, 1.0, Render.styleOf(b#style))) | b })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.outline: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def outlineA(border: { color = Color, alpha = Float64, width = Float64 }, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                Render.Item.Box({ style = Some(DrawCmd.withBorder(border#color, border#width, border#alpha,
                                                           Render.styleOf(b#style))) | b })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.outlineA: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def striped(stripe: { color = Color, alpha = Float64, width = Float64, period = Float64, dir = Int32 },
                    item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                Render.Item.Box({ style = Some(DrawCmd.withStripe(stripe#color, stripe#alpha, stripe#width,
                                                           stripe#period, stripe#dir,
                                                           Render.styleOf(b#style))) | b })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.striped: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def checker(c: { color = Color, alpha = Float64, cell = Float64 }, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Box(b) =>
                Render.Item.Box({ style = Some(DrawCmd.withChecker(c#color, c#alpha, c#cell,
                                                            Render.styleOf(b#style))) | b })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Text(_) => leaf
            case Render.Item.Styled(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.checker: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    pub def scaled(factor: Float64, item: Render.Item): Render.Item =
        // 等倍は恒等 — zoom 1.0 の camera 経路で全 item を作り直さない。
        if (factor == 1.0) item else
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Sprite(s) =>
                // maskPolys はクアッドのローカル px なので、クアッドと一緒に伸縮しないと
                // 型抜きの形だけ置き去りになる（Shader の mask と同じ扱い）。
                Render.Item.Sprite({ scale = { x = s#scale#x * factor, y = s#scale#y * factor },
                              maskPolys = s#maskPolys |> List.map(poly ->
                                  poly |> List.map(v -> Vec2.mul(v, factor))) | s })
            case Render.Item.Text(t)   => Render.Item.Text({ fontSize = t#fontSize * factor,
                                               wrapWidth = Option.map(w -> w * factor, t#wrapWidth) | t })
            case Render.Item.Styled(s) =>
                let Render.StyledShape.TextShape(t) = s#shape;
                Render.Item.Styled({ style = LayerStyle.scaledFor(factor, s#style),
                                     shape = Render.StyledShape.TextShape({ fontSize = t#fontSize * factor,
                                         wrapWidth = Option.map(w -> w * factor, t#wrapWidth),
                                         pieces = List.map(p -> { x = p#x * factor | p }, t#pieces) | t }) | s })
            case Render.Item.Box(b)    =>
                let style1 = b#style |> Option.map(s -> DrawCmd.scalePx(factor, s));
                Render.Item.Box({ size = { x = b#size#x * factor, y = b#size#y * factor }, style = style1 | b })
            case Render.Item.Poly(p)   => Render.Item.Poly({ vertices = List.map(v -> Vec2.mul(v, factor), p#vertices) | p })
            case Render.Item.Shader(s) =>
                Render.Item.Shader({ rect = { position = Vec2.mul(s#rect#position, factor),
                                       size = Vec2.mul(s#rect#size, factor) },
                              mask = s#mask |> List.map(poly ->
                                  poly |> List.map(v -> Vec2.mul(v, factor))) | s })
            // カメラの画角はそのまま — 場面の矩形が伸びれば中の絵も同じ割合で伸びる。
            case Render.Item.Scene3d(s) => Render.Item.Scene3d({ size = Vec2.mul(s#size, factor) | s })
            // 群れごと at を軸に広がる（間隔も）。1 匹ずつ大きくするのは MultiMesh2d.withScales。
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d({ scale = g#scale * factor | g })
            case Render.Item.Clipped(_) => bug!("Render.scaled: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    // WhyNot: 字でない物に掛けた時に止めない・知らせない — ほかの修飾（rounded・outline など）と同じく、効かない種類は素通しにそろえる。
    pub def styled(style: LayerStyle.LayerStyle, item: Render.Item): Render.Item =
        Render.onLeaf(leaf -> match leaf {
            case Render.Item.Text(t) =>
                Render.Item.Styled({ style = style, alpha = t#alpha, rotation = t#rotation, zIndex = t#zIndex,
                                     shape = Render.StyledShape.TextShape({ text = t#text, fontAtlas = t#fontAtlas, fontSize = t#fontSize,
                                                                            tint = t#tint, wrapWidth = t#wrapWidth, pieces = Nil }) })
            case Render.Item.Styled(s) => Render.Item.Styled({ style = style | s })
            case Render.Item.Sprite(_) => leaf
            case Render.Item.Box(_) => leaf
            case Render.Item.Poly(_) => leaf
            case Render.Item.Shader(_) => leaf
            case Render.Item.Scene3d(_) => leaf
            case Render.Item.MultiMesh2d(_) => leaf
            case Render.Item.Clipped(_) => bug!("Render.styled: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)
}
