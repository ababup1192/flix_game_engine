// app() をそのまま起動するか、ゲームの App へ足す。State を World の欄 result に持つ形（base はゲームのテーマ）:
//   let look = base;
//   app |> App.withUi({ view = w -> PresentationKitExample.view(w#result),
//                       update = (m, w) -> { result = PresentationKitExample.update(m, w#result) | w } })
//       |> App.withUiTheme(_ -> look)
// rows を経験値や報酬に置き換え、毎フレーム tick、決定で Msg.Next を渡す。score はヒットストップ中に数も止める形。
pub mod PresentationKitExample {
    use Plugin.PresentationKit
    use fge::{App, Color, PxSpriteAtlas, Ui}

    pub enum Msg with Eq {
        case Next
    }

    pub type alias Row = { name = String, picture = String, start = Int64, goal = Int64, max = Int64 }

    pub type alias State = { rows = List[Row], elapsed = Float64, hold = Int32, isOpen = Bool }

    pub def initial(): State =
        { elapsed = 0.0, hold = 0, isOpen = true, rows =
            { name = "経験値 Lv.1", picture = "result_star", start = 60i64, goal = 100i64, max = 100i64 } ::
            { name = "経験値 Lv.2", picture = "result_star", start = 0i64, goal = 45i64, max = 150i64 } ::
            { name = "コイン", picture = "result_coin", start = 120i64, goal = 200i64, max = 0i64 } :: Nil }

    pub def app(): App.App[State, {}] =
        let art = pictures();
        App.make(initial())
            |> App.withUi({ view = view, update = update })
            |> App.addSystem((f, s) -> tick(f#dt, s))
            |> App.withGeneratedTextures(_ -> art)

    /// 1 行が増える秒数。
    def perRow(): Float64 = 1.0

    def countsOf(rows: List[Row]): List[PresentationKit.CountUp] =
        List.map(r -> { start = r#start, goal = r#goal }, rows)

    /// 今の行の終わり。決定されるまで時間はここで止まる。
    def stopOf(s: State): Float64 = perRow() * Int32.toFloat64(s#hold + 1)

    pub def tick(dt: Float64, s: State): State = { elapsed = Float64.min(s#elapsed + dt, stopOf(s)) | s }

    pub def update(msg: Msg, s: State): State = match msg {
        case Msg.Next =>
            if (not s#isOpen) initial()
            else if (s#elapsed >= PresentationKit.countUpEnd(countsOf(s#rows), perRow())) { isOpen = false | s }
            else if (s#elapsed >= stopOf(s)) { hold = s#hold + 1 | s }
            else { elapsed = Float64.min(PresentationKit.countUpSkip(perRow(), s#elapsed), stopOf(s)) | s }
    }

    pub def view(s: State): Ui.Node[Msg] =
        let next = label -> Ui.button(label, Msg.Next) |> Ui.key(Ui.Key.Name("next")) |> Ui.initialFocus;
        if (not s#isOpen) next("結果")
        else {
            let counts = countsOf(s#rows);
            let values = PresentationKit.countUpValues(counts, perRow(), s#elapsed);
            let current = PresentationKit.countUpRowAt(counts, perRow(), s#elapsed);
            let lines = List.zip(s#rows, values) |> List.zipWithIndex |> List.map(p -> {
                let (i, (row, value)) = p;
                line(i == current, i <= current, row, value)
            });
            let isDone = s#elapsed >= PresentationKit.countUpEnd(counts, perRow());
            let foot = Ui.row(next(if (isDone) "閉じる" else "次へ") :: Nil) |> Ui.justify(Ui.Justify.End);
            Ui.panel(Ui.Surface.Window, Ui.column(
                Ui.text(Ui.Role.Heading, "結果") :: List.append(lines, foot :: Nil)))
                |> Ui.width(Ui.Size.Px(640.0))
        }

    def line(isCurrent: Bool, isStarted: Bool, row: Row, value: Int64): Ui.Node[Msg] =
        let head = Ui.row(
            Ui.image(row#picture, { x = 32.0, y = 32.0 }) ::
            (Ui.text(Ui.Role.Body, row#name) |> Ui.width(Ui.Size.Grow(1.0))) ::
            Ui.text(Ui.Role.Caption, "+${value - row#start}") ::
            (Ui.text(Ui.Role.Numeric, "${value}") |> Ui.textAlign(Ui.TextAlign.End) |> Ui.width(Ui.Size.Px(72.0))) :: Nil);
        let bar =
            if (row#max > 0i64) Ui.progressBar(Int64.toFloat64(value) / Int64.toFloat64(row#max))
            else Ui.none();
        Ui.panel(Ui.Surface.Item, Ui.column(head :: bar :: Nil))
            |> Ui.selected(isCurrent)
            |> Ui.enabled(isStarted)

    /// HitStop で止めたコマ数を elapsed に渡すと、止めている間は数も止まる。
    pub def score(elapsed: Int32): Int64 =
        let frame = Plugin.HitStop.frame({first=10, spacing=10, hold=3}, 2, elapsed);
        PresentationKit.countUpValues({ start = 30i64, goal = 90i64 } :: Nil, 30.0, Int32.toFloat64(frame))
            |> List.head
            |> Option.getWithDefault(90i64)

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("result_star",
            "......k....." ::
            ".....kyk...." ::
            ".....kyk...." ::
            "....kyyyk..." ::
            "kkkkkyyykkkk" ::
            "kyyyyyyyyyyk" ::
            ".kyyyyyyyyk." ::
            "..kyyyyyyk.." ::
            "..kyyyyyyk.." ::
            ".kyyykkyyyk." ::
            ".kyk....kyk." ::
            ".kk......kk." :: Nil) ::
        picture("result_coin",
            "....kkkk...." ::
            "..kkyyyykk.." ::
            ".kyywwyyyyk." ::
            ".kywyyyyyyk." ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            ".kyyyyyyysk." ::
            ".kyyyyyysyk." ::
            "..kkyyyykk.." ::
            "....kkkk...." :: Nil) :: Nil

    /// 1 文字 = 1 画素の小さな絵。同じ名前で Ui.image から引く。
    def picture(name: String, rows: List[String]): App.GeneratedTexture =
        let width = List.head(rows) |> Option.map(String.length) |> Option.getWithDefault(0);
        let argb = rows |> List.flatMap(String.toList) |> List.map(ink) |> List.toVector;
        { name = name, key = name, image = { width = width, height = List.length(rows), argb = argb } }

    def ink(c: Char): Int32 =
        let of = (r, g, b) -> PxSpriteAtlas.argbOf(Color.rgb8(r, g, b));
        match c {
            case 'k' => of(30, 24, 32)
            case 'w' => of(244, 240, 232)
            case 'y' => of(236, 190, 80)
            case 's' => of(196, 140, 86)
            case _ => 0
        }
}
