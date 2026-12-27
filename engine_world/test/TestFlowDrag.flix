// flow の drag・move・名前の点（ui:名前・表の点）を、Pointer の出来事を残すだけのゲームで固定する。
// fps 10（1 コマ 0.1 秒）・画面 1280×720。

mod TestFlowDrag {

    use Ui.{Node, Role}

    type alias Seen = {
        pointer = Pointer.State,
        log = List[(String, GameEngine.MouseButton, Option[Ui.Key], Option[Ui.Key])],
        isLeftSeen = Bool
    }

    def fresh(): Seen = { pointer = Pointer.empty(), log = Nil, isLeftSeen = false }

    def entryOf(g: Pointer.Gesture): (String, GameEngine.MouseButton, Option[Ui.Key], Option[Ui.Key]) =
        let of = (name, p) -> (name, p#button, p#startKey, p#overKey);
        match g {
            case Pointer.Gesture.Down(p) => of("Down", p)
            case Pointer.Gesture.Tap(p) => of("Tap", p)
            case Pointer.Gesture.LongPress(p) => of("LongPress", p)
            case Pointer.Gesture.DragStart(p) => of("DragStart", p)
            case Pointer.Gesture.Drag(p) => of("Drag", p)
            case Pointer.Gesture.DragEnd(p) => of("DragEnd", p)
            case Pointer.Gesture.Cancel(p) => of("Cancel", p)
        }

    def see(frame: App.Frame, w: Seen): Seen =
        let cfg = { buttons = Set#{GameEngine.MouseButton.Left, GameEngine.MouseButton.Right} | Pointer.defaults() };
        let (pointer, gestures) = Pointer.step(cfg, frame, w#pointer);
        { pointer = pointer, log = List.append(w#log, List.map(entryOf, gestures)),
          isLeftSeen = w#isLeftSeen or frame#mouseDown }

    def card(key: String): Node[Unit] =
        Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, key))
            |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(200.0)) |> Ui.key(Ui.Key.Name(key))

    def table(): Flow.Table[Seen] =
        { points = ("home", _ -> Some({ x = 100.0, y = 100.0 })) :: Nil | Flow.emptyTable() }

    def app(): App.App[Seen, {}] =
        App.make(fresh())
            |> App.withUi({ view = _ -> Ui.row(card("slot") :: card("trash") :: Nil), update = (_: Unit, w) -> w })
            |> App.addSystem(see)
            |> App.withFlow(table())

    def design(): Vec2.Vec2 = { x = 1280.0, y = 720.0 }

    def played(text: String): Result[String, Flow.Outcome[Seen]] \ Fs.FileRead =
        let body = "fps 10\n" + text;
        match Flow.Parse.parseText(Flow.vocabOf(app(), fresh()), "body", body) {
            case Err(problems) => Err(Flow.Parse.problemsText(problems))
            case Ok(script) => Flow.play(app(), { design = design(), limit = 1000 }, script,
                                         { world = fresh(), state = App.freshStepState() })
                                   |> Result.mapErr(failure -> failure#why)
        }

    def namesOf(text: String): Result[String, List[String]] \ Fs.FileRead =
        played(text) |> Result.map(o -> List.map(match (name, _, _, _) -> name, o#last#log))

    def endKeysOf(text: String): Result[String, Option[(Option[Ui.Key], Option[Ui.Key])]] \ Fs.FileRead =
        played(text) |> Result.map(o ->
            List.find(match (name, _, _, _) -> name == "DragEnd", o#last#log)
                |> Option.map(match (_, _, start, over) -> (start, over)))

    def slotToTrash(): Option[(Option[Ui.Key], Option[Ui.Key])] =
        Some((Some(Ui.Key.Name("slot")), Some(Ui.Key.Name("trash"))))

    /// drag の 1 行は、押す・引き始め・引く・離して終わる、の列になる。
    @Test
    def testDragLineIsOneDragGesture(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok("Down" :: "DragStart" :: "Drag" :: "Drag" :: "Drag" :: "DragEnd" :: Nil),
            namesOf("drag 100,500 to 400,500 over 0.3"))

    /// ui:名前 の端は部品の中心を指し、持ち上げた部品と落とした先の鍵が取れる。
    @Test
    def testDragBetweenWidgets(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(slotToTrash()), endKeysOf("drag ui:slot to ui:trash"))

    /// hold・move・release でも同じ所へ落とせる。
    @Test
    def testHoldMoveReleaseIsADrag(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(slotToTrash()),
            endKeysOf("hold ui:slot\nmove ui:trash over 0.3\nwait 1f\nrelease ui:slot"))

    /// mouse=right の drag は右だけを押す。
    @Test
    def testRightDragPressesOnlyRight(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok((false, List.repeat(4, GameEngine.MouseButton.Right))),
            played("drag 100,500 to 400,500 over 0.1 mouse=right")
                |> Result.map(o -> (o#last#isLeftSeen, List.map(match (_, button, _, _) -> button, o#last#log))))

    /// 名前の点のタップは、mouse=right なら右だけを押す。
    @Test
    def testRightTapOnAWidgetPressesOnlyRight(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(false),
            played("tap ui:slot mouse=right\nwait 1f") |> Result.map(o -> o#last#isLeftSeen))

    /// 表の点は名前で指せる。
    @Test
    def testTablePointIsAnEndpoint(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok((100.0, 100.0)),
            played("tap home") |> Result.map(o -> match List.head(o#frames) {
                case Some(first) => (first#step#frame#cursor#x, first#step#frame#cursor#y)
                case None => (0.0, 0.0)
            }))

    /// 同じ台本を 2 回流すと、同じ（空でない）出来事の列になる。
    @Test
    def testSameScriptSameWorld(): Unit \ Assert + Fs.FileRead =
        let text = "drag ui:slot to ui:trash\nmove home over 0.2\ndrag home to ui:slot speed 1000";
        let logOf = () -> played(text) |> Result.map(o -> o#last#log);
        let first = logOf();
        Assert.assertEq(expected = (true, first),
            (match first { case Ok(log) => not List.isEmpty(log) case Err(_) => false }, logOf()))

    /// drag のコマの列は、PropertyTest の Press・Drag・Up を並べた列と同じ。
    @Test
    def testDragMatchesPropertyTestFrames(): Unit \ Assert + Fs.FileRead =
        let at = x -> { x = x, y = 500.0 };
        let setup = { keyOf = (_: Unit, _) -> GameEngine.Key.Z, viewport = design(), dt = 0.1 };
        let inputs = PropertyTest.Input.Press(at(100.0)) :: PropertyTest.Input.Drag(at(200.0)) ::
                     PropertyTest.Input.Drag(at(300.0)) :: PropertyTest.Input.Drag(at(400.0)) :: PropertyTest.Input.Up :: Nil;
        let shape = f -> (f#cursor#x, f#cursor#y, f#mouseDown, f#mouseClicked, f#mouseMoved);
        let expected = PropertyTest.traceOf(app(), setup, inputs, fresh()) |> List.map(step -> shape(step#frame));
        Assert.assertEq(expected = Ok(expected),
            played("drag 100,500 to 400,500 over 0.3") |> Result.map(o -> List.map(p -> shape(p#step#frame), o#frames)))

    /// 画面に無い部品を指した行で止まる。
    @Test
    def testMissingWidgetStops(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Err("ui:nowhere が今の画面に無い（使える名前: ui:slot ui:trash）"),
            namesOf("drag ui:slot to ui:nowhere"))

    /// drag の端にキーは書けない。
    @Test
    def testKeyIsNotAnEndpoint(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Err("body:2: 点 'Z' は無い（x,y・ui:名前・表の点）（使える名前: home）\n    drag Z to 1,1"),
            namesOf("drag Z to 1,1"))

    /// speed は端の距離を px/秒で割った長さになる（300px を 600px/秒 → 5 コマ。押しと離しで 7 コマ）。
    @Test
    def testSpeedSetsTheLength(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(7),
            played("drag 100,500 to 400,500 speed 600") |> Result.map(o -> List.length(o#frames)))

    /// speed は正の数だけ。
    @Test
    def testZeroSpeedIsRejected(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Err("body:2: speed は正の数（px/秒）\n    drag 1,1 to 2,2 speed 0"),
            namesOf("drag 1,1 to 2,2 speed 0"))

    /// release はマウスを動かさない。
    @Test
    def testReleaseKeepsTheCursor(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(Some((100.0, 600.0, false))),
            played("hold ui:slot\nmove 100,600 over 0.1\nrelease ui:slot")
                |> Result.map(o -> List.last(o#frames) |> Option.map(p ->
                    (p#step#frame#cursor#x, p#step#frame#cursor#y, p#step#frame#mouseDown))))

    /// ui:名前/番号 は一覧の行を指す。
    @Test
    def testSlashNumberIsAListRow(): Unit \ Assert =
        let target = match Flow.Parse.parseText(Flow.vocabOf(app(), fresh()), "body", "tap ui:items/3") {
            case Ok(script) => match List.head(script#lines) {
                case Some(line) => match line#step {
                    case Flow.Step.Tap(found, _) => Some(found)
                    case _ => None
                }
                case None => None
            }
            case Err(_) => None
        };
        Assert.assertEq(expected = Some(Flow.Target.Widget(Ui.Key.Item("items", 3))), target)

    /// 画面（App.withUi）の無いゲームで部品を指すと、そう言う。
    @Test
    def testWidgetWithoutUiSaysSo(): Unit \ Assert + Fs.FileRead =
        let bare = App.make(fresh()) |> App.addSystem(see);
        let why = match Flow.Parse.parseText(Flow.vocabOf(bare, fresh()), "body", "tap ui:slot") {
            case Ok(script) => match Flow.play(bare, { design = design(), limit = 10 }, script,
                                               { world = fresh(), state = App.freshStepState() }) {
                case Ok(_) => ""
                case Err(failure) => failure#why
            }
            case Err(_) => ""
        };
        Assert.assertEq(expected = "ui:slot は指せない（このゲームには App.withUi の画面が無い）", why)

    def listApp(): App.App[Seen, {}] =
        let row = i -> Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, "${i}")) |> Ui.width(Ui.Size.Px(200.0));
        App.make(fresh())
            |> App.withUi({ view = _ -> Ui.column(
                   (Ui.list("items", 5, row) |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(400.0))) :: Nil),
                   update = (_: Unit, w) -> w })
            |> App.addSystem(see)

    /// ui:名前/番号 のタップは、その行を押す。
    @Test
    def testTapPressesTheListRow(): Unit \ Assert + Fs.FileRead =
        let pressed = match Flow.Parse.parseText(Flow.vocabOf(listApp(), fresh()), "body", "tap ui:items/2\nwait 1f") {
            case Ok(script) => match Flow.play(listApp(), { design = design(), limit = 10 }, script,
                                               { world = fresh(), state = App.freshStepState() }) {
                case Ok(o) => List.head(o#last#log) |> Option.map(match (name, _, start, _) -> (name, start))
                case Err(_) => None
            }
            case Err(_) => None
        };
        Assert.assertEq(expected = Some(("Down", Some(Ui.Key.Item("items", 2)))), pressed)

    /// over と speed は一緒に書けない。
    @Test
    def testOverAndSpeedTogetherAreRejected(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Err("body:2: over と speed はどちらか一方\n    drag 1,1 to 2,2 over 1 speed 2"),
            namesOf("drag 1,1 to 2,2 over 1 speed 2"))

    def notesOf(text: String): Result[String, List[String]] \ Fs.FileRead =
        played(text) |> Result.map(o -> o#notes)

    /// hold と違う対象の release は、離した上で知らせる。
    @Test
    def testReleaseOfAnotherTargetIsNoted(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok("body:3: release ui:slto は直前の hold（ui:slot）と違う" :: Nil),
            notesOf("hold ui:slot\nrelease ui:slto"))

    /// hold と同じ対象の release は、部品が消えていても黙って離す。
    @Test
    def testReleaseOfTheHeldTargetIsSilent(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Ok(Nil), notesOf("hold ui:slot\nrelease ui:slot"))
}
