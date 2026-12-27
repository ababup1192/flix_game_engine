// Ui — 画面を座標でなく部品の木で書く。App.withUi へ view と update を渡すと、描き・当たり・選びはエンジンが持つ。
// 使う場面: 設定・店・ポーズ・HUD のように、字と面と一覧でできた画面。自由な絵は canvas の中だけで描く。
// 利用例:
//   enum Msg { case Start }
//   def view(n: Int32): Ui.Node[Msg] = Ui.column(Ui.text(Ui.Role.Heading, "押した回数 ${n}") :: Ui.button("始める", Msg.Start) :: Nil)
//   def app(): App[Int32, {}] = App.make(0) |> App.withUi({ view = view, update = (_, n) -> n + 1 })
// 並びだけを State に覚える。msg と色は、いつも今の木とテーマから引く。

pub mod Ui {

    /// 部品を指す鍵。Item は一覧の行（一覧の名前と品の番号。list が付ける）。
    pub enum Key with Eq, Order, ToString {
        case Name(String)
        case Item(String, Int32)
    }

    /// Fit = 中身の大きさ・Grow(重み) = 残りを分ける・Px = 固定・Percent(0〜1) = 親の内側に対する割合。
    pub enum Size with Eq, ToString {
        case Fit
        case Grow(Float64)
        case Px(Float64)
        case Percent(Float64)
    }

    /// 間隔と内側の余白の段。Small・Medium・Large の値はテーマが決める。
    pub enum Gap with Eq, ToString {
        case None
        case Small
        case Medium
        case Large
        case Px(Float64)
    }

    /// 交差軸のそろえ。
    pub enum Align with Eq, ToString {
        case Start
        case Center
        case End
        case Stretch
        case Baseline
    }

    /// 主軸のそろえ。
    pub enum Justify with Eq, ToString {
        case Start
        case Center
        case End
        case SpaceBetween
    }

    /// 字の行のそろえ。
    pub enum TextAlign with Eq, ToString {
        case Start
        case Center
        case End
    }

    /// 字の役割。大きさとフォントはテーマが決める。Custom はテーマに宣言した名前だけ。
    pub enum Role with Eq, Order, ToString {
        case Display
        case Heading
        case Body
        case Caption
        case Button
        case Numeric
        case Custom(String)
    }

    /// 字の部品の高さ。Line = 行の高さ × 行数・Visible = 1 行目の上と最後の行の下を字の種類の高さで切る。
    pub enum TextBox with Eq, ToString {
        case Line
        case Visible
    }

    /// 枠の内側をはみ出してよいか。WhileMoving = 弾む・揺れる間だけ・Visible = 書いた px だけその向きへ。
    pub enum Overflow {
        case Contained
        case WhileMoving
        case Visible({ left = Float64, top = Float64, right = Float64, bottom = Float64 })
    }

    /// 面の役割。絵はテーマが決める。
    pub enum Surface with Eq, Order, ToString {
        case Window
        case Card
        case Item
        case Button
        case Track
        case Fill
        case KeyCap
    }

    /// 同じ役割の中の種類。
    pub enum Variant with Eq, ToString {
        case Normal
        case Primary
        case Danger
        case Quiet
        case Custom(String)
    }

    /// マス目の列の幅と行の高さ・list の列の幅。Grow(重み) = 残りを分ける・Digits(桁) = 数字がその桁だけ入る幅・
    /// Fit = 中身の大きさ・MinMax(下限, 上限, t) = t を下限と上限の間に収める（CSS の minmax）。
    pub enum Track with Eq, ToString {
        case Px(Float64)
        case Grow(Float64)
        case Digits(Int32)
        case Fit
        case MinMax(Float64, Float64, Track)
    }

    /// 部品の状態（同時に起きる）。テーマの面と字の色の関数が読む。
    pub type alias Flags = { focused = Bool, pressed = Bool, selected = Bool, disabled = Bool, progress = Float64 }

    /// 画面の端の避ける幅（安全領域）。screen の内側だけに効く。
    pub type alias Insets = { left = Float64, top = Float64, right = Float64, bottom = Float64 }

    /// row の並べ方。Line = 1 行・Wrap = 入らない子を次の行へ・Overlap = 入らなければ重ねる。
    enum RowFlow with Eq {
        case Line
        case Wrap
        case Overlap
    }

    type alias TransformSpec = { offset = Vec2.Vec2, rotate = Float64, scale = Float64, opacity = Float64 }

    /// 進みの曲がり方。Keys は (時刻の割合, 進み)。
    enum Timing with Eq {
        case Eased(Curve.Ease)
        case Keys(List[(Float64, Float64)])
    }

    type alias MotionSpec = { seconds = Float64, timing = Timing, arc = Float64, swapAt = Float64, isScaled = Bool,
                              target = Int32, isFixed = Bool }

    type alias PresenceSpec = { motion = MotionSpec, slide = Vec2.Vec2, scaleFrom = Float64, isReveal = Bool,
                                delay = Float64, stagger = Option[Float64], isFromLast = Bool }

    enum MotionValue { case MotionValue(MotionSpec) }

    enum PresenceValue { case PresenceValue(PresenceSpec) }

    /// 動きの長さと曲がり方。Ui.Motion の関数で組む。
    pub type alias Motion = MotionValue

    /// 出る・消える時の動き。Ui.Presence の関数で組む。
    pub type alias Presence = PresenceValue

    type alias FanSpec = { index = Int32, count = Int32, arc = Float64, tilt = Float64, lift = Float64 }

    /// たまにしか指定しない欄。Style へ直に足さない — Flix の record は欄の数だけ引くのが遅くなり、全部品の比べと並べに効く。
    type alias Extra = { lineGap = Option[Gap], alignSelf = Option[Align], aspect = Option[Float64], zIndex = Int32,
                         transform = Option[TransformSpec], fan = Option[FanSpec],
                         sides = Option[{ left = Gap, top = Gap, right = Gap, bottom = Gap }],
                         textAlign = Option[TextAlign], isCard = Bool,
                         presence = Option[PresenceSpec], motion = Option[MotionSpec], clock = Option[Float64] }

    type alias Style = {
        width = Size, height = Size, minW = Float64, maxW = Float64, minH = Float64, maxH = Float64,
        padding = Option[Gap], gap = Option[Gap], align = Option[Align], justify = Option[Justify],
        anchor = Option[(Align, Align)], key = Option[Key], variant = Variant, selected = Bool, enabled = Bool, tracks = List[Track],
        isInitial = Bool, isModal = Bool, isPointerBlocked = Bool, span = (Int32, Int32), extra = Option[Extra]
    }

    type alias ListSpec[msg] = {
        name = String, count = Int32, rowHeight = Option[Float64], rowAt = Int32 -> Node[msg],
        idAt = Int32 -> Int32, columns = List[Track]
    }

    enum Kind[msg] {
        case Row(RowFlow)
        case Column
        case Stack
        case Grid(List[Track], List[Track])
        case Screen
        case Spacer
        case Divider
        case Nothing
        case Text(Ui.Internal.Typeset.Spec)
        case Panel(Surface)
        case Progress(Float64)
        case Canvas(Key, Vec2.Vec2)
        case Image(String, Vec2.Vec2)
        case ListView(ListSpec[msg])
    }

    enum NodeValue[msg] {
        case NodeValue(Kind[msg], Style, Option[msg], List[NodeValue[msg]])
    }

    enum ConfigValue {
        case ConfigValue({ theme = UiTheme.Theme, fonts = UiFonts.Fonts, size = Vec2.Vec2, sizeClass = Display.SizeClass, insets = Insets })
    }

    enum StateValue {
        case StateValue(Option[Ui.Internal.Reuse.Cached])
    }

    /// 部品の木。
    pub type alias Node[msg] = NodeValue[msg]

    /// テーマ・フォント・画面の大きさ。arrange と render に同じ物を渡す。
    pub type alias Config = ConfigValue

    /// 画面をまたいで残る値（並べた結果）。World に 1 つ持つ。セーブしない。
    pub type alias State = StateValue

    def mapExtra(f: Extra -> Extra, n: Node[msg]): Node[msg] =
        mapStyle(s -> {extra = Some(f(Ui.Internal.Arrange.extraOf(s))) | s}, n)

    def defaultStyle(): Style =
        { width = Size.Fit, height = Size.Fit, minW = 0.0, maxW = 1000000.0, minH = 0.0, maxH = 1000000.0,
          padding = Option.None, gap = Option.None, align = Option.None, justify = Option.None,
          anchor = Option.None, key = Option.None, variant = Variant.Normal, selected = false, enabled = true, tracks = Nil,
          isInitial = false, isModal = false, isPointerBlocked = false, span = (1, 1), extra = Option.None }

    def node(kind: Kind[msg], children: List[Node[msg]]): Node[msg] = NodeValue.NodeValue(kind, defaultStyle(), Option.None, children)

    def mapStyle(f: Style -> Style, n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(k, s, m, c) = n;
        NodeValue.NodeValue(k, f(s), m, c)

    /// 画面の骨組み。端から 5% 空け、body が残りを全部使う。要らない帯には none を渡す。
    pub def screen(parts: { header = Node[msg], body = Node[msg], footer = Node[msg] }): Node[msg] =
        node(Kind.Screen, parts#header :: height(Size.Grow(1.0), parts#body) :: parts#footer :: Nil) |> fill

    /// 横に並べる。字が 1 つでもあればベースラインで、無ければ縦の中央でそろえる。
    pub def row(children: List[Node[msg]]): Node[msg] = node(Kind.Row(RowFlow.Line), children)

    /// 横に並べ、入らない子は次の行へ送る（CSS の flex-wrap）。justify と Grow は行ごと。SpaceBetween の最後の行は左へ寄せる。
    pub def wrapRow(children: List[Node[msg]]): Node[msg] = node(Kind.Row(RowFlow.Wrap), children)

    /// 横に並べ、入らなければ子の大きさを変えずに等間隔で重ねる（手札）。後の子ほど手前。
    pub def overlapRow(children: List[Node[msg]]): Node[msg] = node(Kind.Row(RowFlow.Overlap), children)

    /// 縦に並べる。
    pub def column(children: List[Node[msg]]): Node[msg] = node(Kind.Column, children)

    /// 重ねる。後の子ほど手前。
    pub def stack(children: List[Node[msg]]): Node[msg] = node(Kind.Stack, children)

    /// マス目に並べる。columns は列の幅（同じ幅の n 列は equal(n)）。子は左上から右へ置き、行の高さは中の一番高い物。
    pub def grid(columns: List[Track], children: List[Node[msg]]): Node[msg] = node(Kind.Grid(columns, Nil), children)

    /// 同じ幅の n 列。
    pub def equal(n: Int32): List[Track] = List.repeat(Int32.max(1, n), Track.Grow(1.0))

    /// grid の行の高さ（上から当てる。足りない行は Fit）。grid 以外は変えない。
    pub def rows(tracks: List[Track], n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(kind, st, m, cs) = n;
        match kind {
            case Kind.Grid(columns, _) => NodeValue.NodeValue(Kind.Grid(columns, tracks), st, m, cs)
            case _ => n
        }

    /// grid の子が横に columns マス・縦に rows マスを取る（CSS の span）。
    pub def span(columns: Int32, rows: Int32, n: Node[msg]): Node[msg] = mapStyle(s -> {span = (columns, rows) | s}, n)

    /// 行や列の余りを取る空き。
    pub def spacer(): Node[msg] = mapStyle(s -> {width = Size.Grow(1.0), height = Size.Grow(1.0) | s}, node(Kind.Spacer, Nil))

    /// 区切りの線。row では縦・column では横になる。
    pub def divider(): Node[msg] = node(Kind.Divider, Nil)

    /// 何も出さない（大きさ 0・前後の間隔も取らない）。
    pub def none(): Node[msg] = node(Kind.Nothing, Nil)

    /// 字。幅に入らなければ折り返す。
    pub def text(role: Role, s: String): Node[msg] = label(Label.of(role, s))

    /// 1 行の字。入らなければ「…」。
    pub def oneLine(role: Role, s: String): Node[msg] = label(Label.of(role, s) |> Label.maxLines(1))

    /// 指定つきの字。text と oneLine はこれの短い書き方。
    pub def label(v: Label.Label): Node[msg] =
        let Ui.Internal.Typeset.LabelValue.LabelValue(spec) = v;
        node(Kind.Text(spec), Nil)

    /// 面の上に child を置く。Item と Button の中身は縦の中央、ほかは上。
    pub def panel(surface: Surface, child: Node[msg]): Node[msg] = node(Kind.Panel(surface), child :: Nil)

    /// 0〜1 の量を示す棒。row の中で幅を指定しなければ残りいっぱい。
    pub def progressBar(value: Float64): Node[msg] = node(Kind.Progress(value), Nil)

    /// ゲームが自分で描く場所。中の絵は render の canvasOf が art を見て返す。
    pub def canvas(art: Key, size: Vec2.Vec2): Node[msg] = node(Kind.Canvas(art, size), Nil)

    /// 絵 1 枚。size の場所を取り、その中へ縦横の比を保って中央に収める。sprite は textures の名前。
    /// width を広げても絵は size のまま。ドット絵は size を絵の整数倍にする。
    pub def image(sprite: String, size: Vec2.Vec2): Node[msg] = node(Kind.Image(sprite, size), Nil)

    /// 高さが同じ行の一覧。見える行だけ rowAt を呼ぶ。行の鍵は Item(name, 品の番号)（rowAt の根の key は上書きする）。
    /// 行の高さはテーマの値（rowHeight で替える）。行の間隔はテーマの listGap（gap で替える）。
    /// 行は途中で切らず、入りきらない時は右にスクロールの印を出す。
    /// 限界: 見える行しか作らないので、外の枠の線のある面が字の影と縁のために空ける余白は先頭の行の字で決まる。
    /// 余白 None の枠線のある面で、先頭の行に層が無く 2 行目から縁があると、縁が枠線に乗る（余白を付ける）。
    pub def list(name: String, count: Int32, rowAt: Int32 -> Node[msg]): Node[msg] =
        node(Kind.ListView({ name = name, count = Int32.max(0, count), rowHeight = Option.None,
                             rowAt = rowAt, idAt = i -> i, columns = Nil }), Nil) |> key(Key.Name(name)) |> fill

    /// list の行の高さを替える。list 以外は変えない。
    pub def rowHeight(px: Float64, n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(kind, st, m, cs) = n;
        match kind {
            case Kind.ListView(spec) =>
                NodeValue.NodeValue(Kind.ListView({ rowHeight = Some(Float64.max(1.0, px)) | spec }), st, m, cs)
            case _ => n
        }

    /// 押すと msg を update へ渡す（どの部品にも付けられる）。
    pub def onPress(msg: msg, n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(kind, st, _, cs) = n;
        NodeValue.NodeValue(kind, st, Some(msg), cs)

    /// 部品の木の msg を f で包み替える。画面ごとの Msg を 1 つの App にまとめる時に使う。
    pub def map(f: a -> b, n: Node[a]): Node[b] =
        let NodeValue.NodeValue(kind, style, press, children) = n;
        NodeValue.NodeValue(mappedKind(f, kind), style, Option.map(f, press), List.map(c -> map(f, c), children))

    def mappedKind(f: a -> b, kind: Kind[a]): Kind[b] = match kind {
        case Kind.Row(flow) => Kind.Row(flow)
        case Kind.Column => Kind.Column
        case Kind.Stack => Kind.Stack
        case Kind.Grid(columns, rows) => Kind.Grid(columns, rows)
        case Kind.Screen => Kind.Screen
        case Kind.Spacer => Kind.Spacer
        case Kind.Divider => Kind.Divider
        case Kind.Nothing => Kind.Nothing
        case Kind.Text(spec) => Kind.Text(spec)
        case Kind.Panel(surface) => Kind.Panel(surface)
        case Kind.Progress(value) => Kind.Progress(value)
        case Kind.Canvas(art, size) => Kind.Canvas(art, size)
        case Kind.Image(sprite, size) => Kind.Image(sprite, size)
        case Kind.ListView(spec) =>
            Kind.ListView({ name = spec#name, count = spec#count, rowHeight = spec#rowHeight,
                            rowAt = i -> map(f, spec#rowAt(i)), idAt = spec#idAt, columns = spec#columns })
    }

    /// 押せる部品。押すと msg を update へ渡す。
    pub def button(label: String, msg: msg): Node[msg] =
        panel(Surface.Button, text(Role.Button, label)) |> onPress(msg)

    /// 画面が開いた時に選ばれている部品にする。
    pub def initialFocus(n: Node[msg]): Node[msg] = mapStyle(s -> {isInitial = true | s}, n)

    /// ポインターを奥へ通さない部品にする。この上の左右のクリックはゲームの frame から抜き、
    /// Frame#uiUnderCursor はここで切る（Godot の MOUSE_FILTER_STOP）。onPress の部品と modal は初めから通さない。
    pub def blockPointer(n: Node[msg]): Node[msg] = mapStyle(s -> {isPointerBlocked = true | s}, n)

    /// 後ろを暗くして child を画面の中央に出す。木のどこに書いても画面全体を覆い、開いている間は後ろの部品を押せない。
    pub def modal(child: Node[msg]): Node[msg] =
        column(child :: Nil) |> align(Align.Center) |> justify(Justify.Center) |> fill |> mapStyle(s -> {isModal = true | s})

    /// はい・いいえの確認の窓。初めの選びはいいえで、取り消しもいいえと同じ。
    // WhyNot: 鍵を道に任せない — 別の問いの窓が同じ所に続けて出ると、前の窓で選んだ「はい」が残る。
    pub def confirm(v: { question = String, yes = (String, msg), no = (String, msg) }): Node[msg] =
        let (yesLabel, yesMsg) = v#yes;
        let (noLabel, noMsg) = v#no;
        let buttons = row(button(yesLabel, yesMsg) :: initialFocus(button(noLabel, noMsg)) :: Nil) |> justify(Justify.Center);
        let id = Key.Name("confirm ${v#question} ${yesLabel} ${noLabel}");
        panel(Surface.Window, column(text(Role.Body, v#question) :: buttons :: Nil)) |> modal |> onPress(noMsg) |> key(id)

    /// 操作の案内の帯。(キー, 操作の名前) を左から並べる。
    pub def keyHints(hints: List[(String, String)]): Node[msg] =
        row(List.map(hint -> {
            let (name, action) = hint;
            row(panel(Surface.KeyCap, text(Role.Caption, name)) :: text(Role.Caption, action) :: Nil) |> gap(Gap.Small)
        }, hints))

    /// list の行や column のすぐ下の row の列をそろえる（row の子へ左から当てる。面で包んだ row にも当たる）。
    /// ほかの部品は変えない。
    pub def columns(tracks: List[Track], n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(kind, st, m, cs) = n;
        match kind {
            case Kind.ListView(spec) => NodeValue.NodeValue(Kind.ListView({ columns = tracks | spec }), st, m, cs)
            case Kind.Column => NodeValue.NodeValue(kind, {tracks = tracks | st}, m, cs)
            case _ => n
        }

    /// list の行の品の番号（並べ替えても品に付いていく番号）。list 以外は変えない。
    pub def itemIds(idAt: Int32 -> Int32, n: Node[msg]): Node[msg] =
        let NodeValue.NodeValue(kind, st, m, cs) = n;
        match kind {
            case Kind.ListView(spec) => NodeValue.NodeValue(Kind.ListView({ idAt = idAt | spec }), st, m, cs)
            case _ => n
        }

    /// rectOf で引く鍵を付ける。
    pub def key(v: Key, n: Node[msg]): Node[msg] = mapStyle(s -> {key = Some(v) | s}, n)
    pub def width(v: Size, n: Node[msg]): Node[msg] = mapStyle(s -> {width = v | s}, n)
    pub def height(v: Size, n: Node[msg]): Node[msg] = mapStyle(s -> {height = v | s}, n)
    pub def minWidth(v: Float64, n: Node[msg]): Node[msg] = mapStyle(s -> {minW = v | s}, n)
    pub def maxWidth(v: Float64, n: Node[msg]): Node[msg] = mapStyle(s -> {maxW = v | s}, n)
    pub def minHeight(v: Float64, n: Node[msg]): Node[msg] = mapStyle(s -> {minH = v | s}, n)
    pub def maxHeight(v: Float64, n: Node[msg]): Node[msg] = mapStyle(s -> {maxH = v | s}, n)
    pub def padding(v: Gap, n: Node[msg]): Node[msg] = mapStyle(s -> {padding = Some(v) | s}, n)
    /// 内側の余白を辺ごとに。padding より後の指定として勝つ。
    pub def paddingSides(v: { left = Gap, top = Gap, right = Gap, bottom = Gap }, n: Node[msg]): Node[msg] =
        mapExtra(x -> {sides = Some(v) | x}, n)
    pub def gap(v: Gap, n: Node[msg]): Node[msg] = mapStyle(s -> {gap = Some(v) | s}, n)
    pub def align(v: Align, n: Node[msg]): Node[msg] = mapStyle(s -> {align = Some(v) | s}, n)
    pub def justify(v: Justify, n: Node[msg]): Node[msg] = mapStyle(s -> {justify = Some(v) | s}, n)
    /// stack の子・grid のマスの中で置く所（横・縦）。Stretch はその軸いっぱい。
    pub def anchor(h: Align, v: Align, n: Node[msg]): Node[msg] = mapStyle(s -> {anchor = Some((h, v)) | s}, n)
    /// row・wrapRow の子は行の高さの中の上下、column・panel・screen の子は内側の幅の中の左右（CSS の align-self）。
    pub def alignSelf(v: Align, n: Node[msg]): Node[msg] = mapExtra(x -> {alignSelf = Some(v) | x}, n)
    /// wrapRow の行の間。無指定は gap と同じ。
    pub def lineGap(v: Gap, n: Node[msg]): Node[msg] = mapExtra(x -> {lineGap = Some(v) | x}, n)
    /// 幅 ÷ 高さを保つ。幅と高さの両方が決まる時は、内側に収まる最大を anchor（無指定は中央）に置く。
    pub def aspectRatio(widthPerHeight: Float64, n: Node[msg]): Node[msg] =
        mapExtra(x -> {aspect = Some(widthPerHeight) | x}, n)
    /// 兄弟の中の前後（大きいほど手前・同じ値は後の子が手前）。並びは変えない。
    pub def zIndex(z: Int32, n: Node[msg]): Node[msg] = mapExtra(x -> {zIndex = z | x}, n)
    /// 並べ終わった後に、絵と押せる範囲だけを部品の中心で動かす。rotate は回転数（正で時計回り）・opacity は掛け算。
    /// 重ねて付けると後の 1 つだけが効く。2 つの動きは 1 つの値にまとめて渡す。
    pub def transform(v: { offset = Vec2.Vec2, rotate = Float64, scale = Float64, opacity = Float64 }, n: Node[msg]): Node[msg] =
        mapExtra(x -> {transform = Some(v) | x}, n)
    /// 出る時と消える時の動き。押せる範囲は最後の矩形のまま。
    /// 動くのは App.withUi の画面だけ（Ui.render で自分で描く形では、終わった形になる）。
    pub def presence(p: Presence, n: Node[msg]): Node[msg] =
        let PresenceValue.PresenceValue(spec) = p;
        mapExtra(x -> {presence = Some(spec) | x}, n)
    /// 置き場所（親・兄弟の中の順・withTarget の番号）が替わった時に、前の場所から動かす。key が要る。
    /// 動くのは App.withUi の画面だけ（Ui.render で自分で描く形では動かない）。
    /// anchor・前の空き・親の余白で場所が替わる時は Ui.Motion.withTarget(選んだ番号) を付ける（無いと 1 コマで移る）。
    /// Ui.transform の offset を替えた時は、付けても動かない（並べた場所が同じため）。
    /// 例: `cursor |> Ui.key(Ui.Key.Name("cursor")) |> Ui.animated(Ui.Motion.standard() |> Ui.Motion.withTarget(selected))`
    pub def animated(m: Motion, n: Node[msg]): Node[msg] =
        let MotionValue.MotionValue(spec) = m;
        mapExtra(x -> {motion = Some(spec) | x}, n)
    /// presence(Ui.Presence.standard()) の短い書き方。
    pub def appear(n: Node[msg]): Node[msg] = presence(Ui.Presence.standard(), n)
    /// 直下の子を順に出す。
    pub def appearEach(n: Node[msg]): Node[msg] =
        presence(Ui.Presence.standard() |> Ui.Presence.withStagger(0.035), n)
    /// 中の動きを now の時計で測る（内側が勝つ）。書かなければ実時間。
    pub def clock(now: Clock.Time[c], n: Node[msg]): Node[msg] =
        mapExtra(x -> {clock = Some(Clock.secondsOf(now)) | x}, n)
    /// overlapRow の子の弧（端が下がる px）・傾き（端の角度、度）・持ち上げ（px・子の高さまで）。
    pub def fan(v: { index = Int32, count = Int32, arc = Float64, tilt = Float64, lift = Float64 }, n: Node[msg]): Node[msg] =
        mapExtra(x -> {fan = Some(v) | x}, n)
    pub def variant(v: Variant, n: Node[msg]): Node[msg] = mapStyle(s -> {variant = v | s}, n)
    /// 中の字すべての左右のそろえ。内側の指定が勝ち、字に書いた Label.align が一番勝つ。
    /// 幅が字ぴったりの row の中では字は動かない。
    pub def textAlign(v: TextAlign, n: Node[msg]): Node[msg] = mapExtra(x -> {textAlign = Some(v) | x}, n)
    /// 名前つきのカード（Surface.Card の面で Variant.Custom(name)）。余白と中の空きは UiTheme.withBox(name) が持つ。
    /// 名前は withBox に必ず書く。後から variant を付けると名前が消える。
    pub def card(name: String, child: Node[msg]): Node[msg] =
        mapExtra(x -> {isCard = true | x}, variant(Variant.Custom(name), panel(Surface.Card, child)))
    /// 選択の見た目にする。
    pub def selected(v: Bool, n: Node[msg]): Node[msg] = mapStyle(s -> {selected = v | s}, n)
    /// false で使えない見た目にする。
    pub def enabled(v: Bool, n: Node[msg]): Node[msg] = mapStyle(s -> {enabled = v | s}, n)
    /// 幅と高さを親いっぱいにする。
    pub def fill(n: Node[msg]): Node[msg] =
        mapStyle(s -> {width = Size.Grow(1.0), height = Size.Grow(1.0) | s}, n)

    /// theme と fonts と画面の大きさから Config を作る。
    pub def config(theme: UiTheme.Theme, fonts: UiFonts.Fonts, screen: { size = Vec2.Vec2, sizeClass = Display.SizeClass }): Config =
        ConfigValue.ConfigValue({ theme = theme, fonts = fonts, size = screen#size, sizeClass = screen#sizeClass,
                                  insets = { left = 0.0, top = 0.0, right = 0.0, bottom = 0.0 } })

    /// 安全領域を足す（既定は 0）。
    pub def withInsets(v: Insets, c: Config): Config =
        let ConfigValue.ConfigValue(r) = c;
        ConfigValue.ConfigValue({ insets = v | r })

    pub def initial(): State = StateValue.StateValue(Option.None)

    /// root を並べて覚える（押す操作の無い描き出し・テストの下ごしらえ）。前と同じ木なら並べ直さない。
    pub def arrange(cfg: Config, root: Node[msg], s: State): State =
        let StateValue.StateValue(prev) = s;
        let (cached, _) = Ui.Internal.Reuse.cachedFor(cfg, root, prev);
        StateValue.StateValue(Some(cached))

    /// 画面の絵。z は 0 から詰めてあるので ZStack.leaf へそのまま入る。canvasOf が返す z は 0..31。
    /// 間違い（はみ出し・鍵の重なりなど）は ctx#warnOnce で知らせる。
    pub def render(ctx: { atlas = FontAtlas, fontOf = String -> FontAtlas, warnOnce = WarnSink.WarnSink | r }, cfg: Config, root: Node[msg], s: State, canvasOf: (Key, Rect2.Rect2) -> List[Render.PlacedItem]): List[Render.PlacedItem] =
        let StateValue.StateValue(prev) = s;
        let (cached, _) = Ui.Internal.Reuse.cachedFor(cfg, root, prev);
        let ConfigValue.ConfigValue(r) = cfg;
        let items = Ui.Internal.Paint.itemsOf(ctx, { theme = r#theme, fonts = r#fonts }, cached#arranged, root, canvasOf, None,
                                               Ui.Internal.Motion.still());
        WarnSink.warnAllThen(ctx#warnOnce, List.map(i -> "ui layout: ${i}", cached#arranged#issues), items)

    /// 鍵の部品を最後の arrange で置いた矩形（飛ぶ硬貨の行き先など）。
    pub def rectOf(key: Key, s: State): Option[Rect2.Rect2] =
        let StateValue.StateValue(prev) = s;
        Option.flatMap(c -> Map.get(key, c#arranged#rects), prev)
}
