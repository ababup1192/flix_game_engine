// App.withUi の画面を、窓を開かずに入力を流して確かめる。

mod TestUiApp {

    use GameEngine.Key.{Down, Enter, Left}
    use Ui.{Node, Role}

    enum Msg with Eq {
        case Start
    }

    def counterView(n: Int32): Node[Msg] =
        Ui.column(Ui.text(Role.Heading, "押した回数 ${n}") :: Ui.button("始める", Msg.Start) :: Nil)

    def counter(): App[Int32, {}] =
        App.make(0) |> App.withUi({ view = counterView, update = (_, n) -> n + 1 })

    pub def size(): Vec2.Vec2 = { x = 1280.0, y = 720.0 }

    def press(key: GameEngine.Key): App.Frame =
        { down = Set#{key}, justPressed = Set#{key}, viewport = size(), dt = 0.016 | App.emptyFrame() }

    def click(at: Vec2.Vec2): App.Frame =
        { cursor = at, mouseDown = true, mouseClicked = true, mouseMoved = true, viewport = size(), dt = 0.016 | App.emptyFrame() }

    /// frames を順に流した後の World。
    def after(app: App[w, ef], frames: List[App.Frame], w0: w): w \ ef =
        App.trace(app, frames, w0) |> List.foldLeft((_, step) -> step#after, w0)

    /// 画面の中央に置いた根の中で、鍵の部品を置いた矩形の中央。
    def centerOf(key: String, root: Node[msg]): Vec2.Vec2 =
        let theme = UiTheme.development();
        let cfg = Ui.config(theme, UiFonts.fixedEm(UiFonts.names(theme :: Nil)), { size = size(), sizeClass = Display.SizeClass.Large });
        let state = Ui.arrange(cfg, Ui.Internal.Press.framed(root), Ui.initial());
        let rect = Option.getWithDefault(TestUiKit.rect(0.0, 0.0, 0.0, 0.0), Ui.rectOf(Ui.Key.Name(key), state));
        { x = rect#position#x + rect#size#x / 2.0, y = rect#position#y + rect#size#y / 2.0 }

    @Test
    def testKeyboardPressesTheButton(): Unit \ Assert =
        Assert.assertEq(expected = 1, after(counter(), press(Down) :: press(Enter) :: Nil, 0))

    @Test
    def testEnterWithoutFocusDoesNothing(): Unit \ Assert =
        Assert.assertEq(expected = 0, after(counter(), press(Enter) :: Nil, 0))

    @Test
    def testClickPressesTheButton(): Unit \ Assert =
        let view = n -> Ui.column(Ui.text(Role.Body, "${n}") :: (Ui.button("始める", Msg.Start) |> Ui.key(Ui.Key.Name("go"))) :: Nil);
        let app = App.make(0) |> App.withUi({ view = view, update = (_, n) -> n + 1 });
        Assert.assertEq(expected = 1, after(app, click(centerOf("go", view(0))) :: Nil, 0))

    // ---- 確認の窓 ----

    type alias Ask = { isAsking = Bool, quit = Bool }

    enum Answer {
        case Quit
        case Back
    }

    def askView(w: Ask): Node[Answer] =
        if (w#isAsking) Ui.confirm({ question = "やめますか", yes = ("やめる", Answer.Quit), no = ("もどる", Answer.Back) })
        else Ui.none()

    def answer(m: Answer, w: Ask): Ask = match m {
        case Answer.Quit => { quit = true | w }
        case Answer.Back => { isAsking = false | w }
    }

    def asking(): App[Ask, {}] =
        App.make({ isAsking = true, quit = false }) |> App.withUi({ view = askView, update = answer })

    def answered(frames: List[App.Frame]): (Bool, Bool) =
        let w = after(asking(), frames, { isAsking = true, quit = false });
        (w#isAsking, w#quit)

    @Test
    def testConfirmStartsOnNo(): Unit \ Assert =
        Assert.assertEq(expected = (false, false), answered(press(Enter) :: Nil))

    @Test
    def testConfirmYes(): Unit \ Assert =
        Assert.assertEq(expected = (true, true), answered(press(Left) :: press(Enter) :: Nil))

    @Test
    def testConfirmCancelIsNo(): Unit \ Assert =
        Assert.assertEq(expected = (false, false), answered(press(GameEngine.Key.X) :: Nil))

    @Test
    def testModalBlocksTheButtonBehind(): Unit \ Assert =
        let behind = Ui.button("奥", Msg.Start) |> Ui.key(Ui.Key.Name("behind")) |> Ui.anchor(Ui.Align.Start, Ui.Align.Start);
        let view = _ -> Ui.stack(behind :: Ui.modal(Ui.text(Role.Body, "手前")) :: Nil) |> Ui.fill;
        let app = App.make(0) |> App.withUi({ view = view, update = (_, n) -> n + 1 });
        let at = centerOf("behind", Ui.stack(behind :: Nil) |> Ui.fill);
        Assert.assertEq(expected = 0, after(app, click(at) :: Nil, 0))

    // ---- 一覧 ----

    type alias Shelf = { items = Vector[String], picked = Int32 }

    enum Pick {
        case Pick(Int32)
    }

    def shelfView(w: Shelf): Node[Pick] =
        Ui.list("items", Vector.length(w#items), i ->
            Ui.text(Role.Body, Vector.get(i, w#items)) |> Ui.onPress(Pick.Pick(i)) |> Ui.selected(i == w#picked))

    def shelfApp(): App[Shelf, {}] =
        App.make(shelf(3)) |> App.withUi({ view = shelfView, update = (m, w) -> match m { case Pick.Pick(i) => { picked = i | w } } })

    def shelf(count: Int32): Shelf =
        { items = Vector.range(0, count) |> Vector.map(i -> "品${i}"), picked = -1 }

    @Test
    def testListRowIsPressed(): Unit \ Assert =
        Assert.assertEq(expected = 1, after(shelfApp(), press(Down) :: press(Down) :: press(Enter) :: Nil, shelf(3))#picked)

    @Test
    def testListScrollsToRowsBelowTheScreen(): Unit \ Assert =
        let frames = List.append(List.repeat(30, press(Down)), press(Enter) :: Nil);
        Assert.assertEq(expected = 29, after(shelfApp(), frames, shelf(40))#picked)

    // ---- HUD と描き出し ----

    def hudView(w: { hp = Float64, score = Int32 }): Node[Msg] = Ui.screen({
        header = Ui.row(Ui.progressBar(w#hp) :: Ui.spacer() :: Ui.text(Role.Numeric, "${w#score}") :: Nil),
        body = Ui.none(),
        footer = Ui.keyHints(("Z", "はなす") :: Nil) })

    pub def atlas(): FontAtlas =
        { textureName = "a", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0,
          glyphs = Map.empty() }

    def drawn(app: App[w, {}], world: w): List[Render.PlacedItem] =
        let ctx = {warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas(), size())};
        App.buildSceneItems(app, size(), ctx, world, (_, _) -> Nil)

    def texts(items: List[Render.PlacedItem]): List[String] =
        items |> List.filterMap(i -> TestUiKit.glyphsOf(i#item) |> Option.map(fst))

    @Test
    def testHudIsDrawn(): Unit \ Assert =
        let world = { hp = 0.5, score = 120 };
        let app = App.make(world) |> App.withUi({ view = hudView, update = (_, w) -> w });
        Assert.assertEq(expected = Set#{"120", "Z", "はなす", "DEV"}, List.toSet(texts(drawn(app, world))))

    @Test
    def testInitialFocusShowsInADrawnScreen(): Unit \ Assert =
        let marked = view -> List.length(drawn(App.make(0) |> App.withUi({ view = view, update = (_, n) -> n }), 0));
        let plain = _ -> Ui.button("始める", Msg.Start);
        Assert.assertTrue(marked(n -> Ui.initialFocus(plain(n))) > marked(plain))

    // ---- 音 ----

    def noisy(): App[Int32, {}] =
        let sounds = { move = "move", press = "press", cancel = "cancel", blocked = "blocked" };
        counter() |> App.withUiTheme(_ -> UiTheme.development() |> UiTheme.withSounds(sounds))

    def played(frames: List[App.Frame]): List[String] =
        App.trace(noisy(), frames, 0) |> List.flatMap(step -> step#sounds)

    @Test
    def testPressPlaysTheThemeSound(): Unit \ Assert =
        Assert.assertEq(expected = "press" :: Nil, played(press(Down) :: press(Enter) :: Nil))
}
