mod TestUiExamples {
    use fge::{App, Clock, Display, GameEngine, Ui, UiCheck, UiFonts, UiTheme, Vec2}
    use Plugin.ToastQueue

    def size(): Vec2.Vec2 = { x = 1280.0, y = 720.0 }

    def config(theme: UiTheme.Theme): Ui.Config =
        Ui.config(theme, UiFonts.fixedEm(UiFonts.names(theme :: Nil)), { size = size(), sizeClass = Display.SizeClass.Large })

    def issues(theme: UiTheme.Theme, root: Ui.Node[msg]): List[UiCheck.UiIssue] = UiCheck.issuesOf(config(theme), root)

    def press(key: GameEngine.Key): App.Frame =
        { down = Set#{key}, justPressed = Set#{key}, viewport = size(), dt = 0.016 | App.emptyFrame() }

    def after(app: App.App[w, {}], frames: List[App.Frame], w0: w): w =
        App.trace(app, frames, w0) |> List.foldLeft((_, s) -> s#after, w0)

    // ── trade ──

    def apples(s: TradeExample.State): Option[Int32] = List.head(s#goods) |> Option.map(g -> g#owned)

    @Test
    def buyAddsOneItem(): Unit \ Assert =
        let s = TradeExample.update(TradeExample.Msg.Buy, TradeExample.initial());
        Assert.assertEq(expected = (Some(1), 14), (apples(s), s#gold))

    @Test
    def shopScreenHasNoLayoutIssues(): Unit \ Assert =
        let theme = TradeExample.theme(UiTheme.development());
        Assert.assertEq(expected = Nil, issues(theme, TradeExample.view(TradeExample.initial())))

    // WhyNot: ボタンはクリックの座標で押さない — 幅が字で決まり、テストの仮の字幅と実の書体で位置がずれる。
    @Test
    def pressingBuyBuys(): Unit \ Assert =
        let frames = press(GameEngine.Key.Down) :: press(GameEngine.Key.Right) :: press(GameEngine.Key.Enter) :: Nil;
        Assert.assertEq(expected = Some(1), apples(after(TradeExample.app(), frames, TradeExample.initial())))

    def bought(chosen: Int32): (Int32, Option[Int32]) =
        let s = TradeExample.update(TradeExample.Msg.Buy, { chosen = chosen | TradeExample.initial() });
        (s#gold, TradeExample.chosenOf(s) |> Option.map(g -> g#owned))

    @Test
    def soldOutAndTooExpensiveGoodsStayOnTheShelf(): Unit \ Assert =
        Assert.assertEq(expected = ((20, Some(0)), (20, Some(0))), (bought(4), bought(3)))

    // ── save-slots ──

    def centerOf(theme: UiTheme.Theme, key: Ui.Key, root: Ui.Node[msg]): Vec2.Vec2 =
        let centered = Ui.column(root :: Nil) |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center) |> Ui.fill;
        match Ui.rectOf(key, Ui.arrange(config(theme), centered, Ui.initial())) {
            case Some(r) => { x = r#position#x + r#size#x / 2.0, y = r#position#y + r#size#y / 2.0 }
            case None => bug!("no rect for ${key}")
        }

    def click(at: Vec2.Vec2): App.Frame =
        { cursor = at, mouseDown = true, mouseClicked = true, mouseMoved = true, viewport = size(), dt = 0.016 | App.emptyFrame() }

    def saved(): SaveSlotsExample.State =
        let meta = { excerpt = "前" | SaveSlotsExample.sampleMeta() };
        SaveSlotsExample.update(meta, SaveSlotsExample.Msg.Pick(2), SaveSlotsExample.initial())

    def asking(): SaveSlotsExample.State =
        SaveSlotsExample.update(SaveSlotsExample.sampleMeta(), SaveSlotsExample.Msg.Pick(2), saved())

    def excerptAt(slot: Int32, s: SaveSlotsExample.State): String =
        Plugin.SaveSlots.entryAt(slot, s) |> Option.map(e -> e#excerpt) |> Option.getWithDefault("-")

    @Test
    def yesOverwritesTheSlot(): Unit \ Assert =
        let frames = press(GameEngine.Key.Left) :: press(GameEngine.Key.Enter) :: Nil;
        Assert.assertEq(expected = "第 1 章", excerptAt(2, after(SaveSlotsExample.app(), frames, asking())))

    @Test
    def noKeepsTheSlot(): Unit \ Assert =
        let s = after(SaveSlotsExample.app(), press(GameEngine.Key.Enter) :: Nil, asking());
        Assert.assertEq(expected = ("前", None), (excerptAt(2, s), Plugin.SaveSlots.asking(s)))

    @Test
    def savingByHandCannotPressTheAutoSlot(): Unit \ Assert =
        let theme = SaveSlotsExample.theme(UiTheme.development());
        let s = SaveSlotsExample.initial();
        let at = slot -> centerOf(theme, Ui.Key.Item("slot", slot), SaveSlotsExample.view(s));
        let pressed = slot -> excerptAt(slot, after(SaveSlotsExample.app(), click(at(slot)) :: Nil, s));
        Assert.assertEq(expected = ("-", "第 1 章"), (pressed(0), pressed(2)))

    @Test
    def saveScreenHasNoLayoutIssues(): Unit \ Assert =
        let theme = SaveSlotsExample.theme(UiTheme.development());
        Assert.assertEq(expected = (Nil, Nil),
            (issues(theme, SaveSlotsExample.view(saved())), issues(theme, SaveSlotsExample.view(asking()))))

    @Test
    def aBrokenSlotIsNotShownAsEmpty(): Unit \ Assert =
        let cell = { slot = 2, kind = Plugin.SaveSlots.Kind.Manual, filled = false, blocked = true,
                     stamp = "", place = "", excerpt = "", thumb = "" };
        Assert.assertEq(expected = ("読み込めません", "空き"),
            (SaveSlotsExample.placeholderOf(cell), SaveSlotsExample.placeholderOf({ blocked = false | cell })))

    @Test
    def switchingTabsClearsTheLoadedNote(): Unit \ Assert =
        let meta = SaveSlotsExample.sampleMeta();
        let loading = SaveSlotsExample.update(meta, SaveSlotsExample.Msg.Mode(false), saved());
        let loaded = SaveSlotsExample.update(meta, SaveSlotsExample.Msg.Pick(2), loading);
        let back = SaveSlotsExample.update(meta, SaveSlotsExample.Msg.Mode(true), loaded);
        Assert.assertEq(expected = (true, false), (Option.nonEmpty(loaded#loaded), Option.nonEmpty(back#loaded)))

    // ── backlog ──

    /// 選択肢の行を 1 つおきに置いた 12 行（古い順の 0 番は戻れる台詞）。
    def longHistory(): { conversation = Plugin.Conversation.State[BacklogExample.Story], backlog = Plugin.Backlog.State, isShown = Bool, picked = Int32 } =
        let base = BacklogExample.sample();
        let said = match List.find(r -> Option.nonEmpty(r#mark), base#backlog#rows) {
            case Some(r) => r
            case None => bug!("no returnable row")
        };
        let row = i ->
            if (Int32.modulo(i, 2) == 0) { text = "台詞 ${i}" | said }
            else { kind = Plugin.Backlog.Kind.Chose, text = "選択肢 ${i}", mark = None | said };
        { conversation = base#conversation, backlog = { rows = List.reverse(List.map(row, List.range(0, 12))) | base#backlog },
          isShown = true, picked = -1 }

    @Test
    def theListScrollsToTheEndPastChoiceRows(): Unit \ Assert =
        let app = App.make(longHistory()) |> App.withUi({ view = BacklogExample.view, update = (msg, w) -> match msg {
            case BacklogExample.Msg.Return(i) => { picked = i | w }
            case _ => w
        }});
        let frames = List.append(List.repeat(12, press(GameEngine.Key.Down)), press(GameEngine.Key.Enter) :: Nil);
        Assert.assertEq(expected = 0, after(app, frames, longHistory())#picked)

    @Test
    def returningDropsTheLaterRows(): Unit \ Assert =
        let w = BacklogExample.update(BacklogExample.program(), Clock.zero(), BacklogExample.hooks(),
            BacklogExample.Msg.Return(0), BacklogExample.sample());
        Assert.assertEq(expected = 1, List.length(Plugin.Backlog.view(w)))

    @Test
    def historyScreenHasNoLayoutIssues(): Unit \ Assert =
        Assert.assertEq(expected = (Nil, Nil), (
            issues(UiTheme.development(), BacklogExample.view(BacklogExample.sample())),
            issues(UiTheme.development(), BacklogExample.view(longHistory()))))

    // ── turn-gauge ──

    @Test
    def actingMovesTheOrderForward(): Unit \ Assert =
        let before = TurnGaugeExample.initial();
        let after1 = TurnGaugeExample.update(TurnGaugeExample.Msg.Act, before);
        let order = s -> TurnGaugeExample.previewIds(6, 6, s#actors);
        Assert.assertEq(expected = List.take(5, List.drop(1, order(before))), List.take(5, order(after1)))

    @Test
    def turnScreenHasNoLayoutIssues(): Unit \ Assert =
        let theme = TurnGaugeExample.theme(UiTheme.development());
        Assert.assertEq(expected = Nil, issues(theme, TurnGaugeExample.view(TurnGaugeExample.initial())))

    // ── physics-grab3d ──

    def holding(isNew: Bool): App.Frame =
        { cursor = { x = 640.0, y = 360.0 }, viewport = size(), dt = 0.1,
          mouseDown = true, mouseClicked = isNew, mouseButtons = Set#{GameEngine.MouseButton.Left},
          mouseClickedButtons = if (isNew) Set#{GameEngine.MouseButton.Left} else Set#{} | App.emptyFrame() }

    def pressed(): PhysicsGrab3dExample.State =
        PhysicsGrab3dExample.input(holding(true), PhysicsGrab3dExample.initial())

    @Test
    def pressingABodyGrabsTheHitPoint(): Unit \ Assert =
        // 画面の中央の先は上の箱（id 4）の手前の面。
        let grab = pressed()#grab |> Option.map(g -> (g#id, Float64.abs(g#anchor#z + 0.5) < 1.0e-9));
        Assert.assertEq(expected = Some((4, true)), grab)

    @Test
    def releasingAfterALongPressLetsGo(): Unit \ Assert =
        let held = List.foldLeft((s, _) -> PhysicsGrab3dExample.input(holding(false), s), pressed(), List.range(0, 8));
        let released = PhysicsGrab3dExample.input({ viewport = size(), dt = 0.1 | App.emptyFrame() }, held);
        Assert.assertEq(expected = (true, true), (Option.nonEmpty(held#grab), Option.isEmpty(released#grab)))

    @Test
    def pressingTheFloorGrabsNothing(): Unit \ Assert =
        let onFloor = { cursor = { x = 200.0, y = 660.0 } | holding(true) };
        let s = PhysicsGrab3dExample.input(onFloor, PhysicsGrab3dExample.initial());
        Assert.assertEq(expected = None, s#grab |> Option.map(g -> g#id))

    // ── presentation-kit ──

    @Test
    def nextSkipsThenWaitsThenCloses(): Unit \ Assert =
        let next = s -> PresentationKitExample.update(PresentationKitExample.Msg.Next, s);
        let skipped = next(PresentationKitExample.initial());
        let resumed = next(skipped);
        let finished = PresentationKitExample.tick(9.0, next(next(PresentationKitExample.tick(9.0, resumed))));
        Assert.assertEq(expected = ((1.0, 0), (1.0, 1), false), ((skipped#elapsed, skipped#hold), (resumed#elapsed, resumed#hold), next(finished)#isOpen))

    @Test
    def resultScreenHasNoLayoutIssues(): Unit \ Assert =
        Assert.assertEq(expected = Nil, issues(UiTheme.development(), PresentationKitExample.view(PresentationKitExample.initial())))

    // ── toast-queue ──

    @Test
    def newsScreenHasNoLayoutIssues(): Unit \ Assert =
        let pick = (name, s) -> ToastQueueExample.update(ToastQueueExample.Msg.Pick(name), s);
        let s = ToastQueueExample.initial() |> pick("りんご") |> pick("鍵");
        let theme = ToastQueueExample.theme(UiTheme.development());
        Assert.assertEq(expected = Nil, issues(theme, ToastQueueExample.view(s)))

    @Test
    def aPickedToastAppearsAndLeaves(): Unit \ Assert =
        let shown = s -> ToastQueue.entries(Clock.nowOf(s#clock), s#toasts) |> List.map(e -> e#key);
        let frames = press(GameEngine.Key.Down) :: press(GameEngine.Key.Enter) :: Nil;
        let picked = after(ToastQueueExample.app(), frames, ToastQueueExample.initial());
        let later = after(ToastQueueExample.app(), List.repeat(5, { dt = 1.0, viewport = size() | App.emptyFrame() }), picked);
        Assert.assertEq(expected = ("りんご" :: Nil, Nil), (shown(picked), shown(later)))

    // ── 狭い画面 ──

    def narrow(theme: UiTheme.Theme, root: Ui.Node[msg]): List[UiCheck.UiIssue] =
        let cfg = Ui.config(theme, UiFonts.fixedEm(UiFonts.names(theme :: Nil)),
            { size = { x = 720.0, y = 1280.0 }, sizeClass = Display.SizeClass.Large });
        UiCheck.issuesOf(cfg, root)

    @Test
    def windowsFitAPortraitScreen(): Unit \ Assert =
        Assert.assertEq(expected = (Nil, Nil, Nil), (
            narrow(TradeExample.theme(UiTheme.development()), TradeExample.view(TradeExample.initial())),
            narrow(SaveSlotsExample.theme(UiTheme.development()), SaveSlotsExample.view(saved())),
            narrow(UiTheme.development(), BacklogExample.view(BacklogExample.sample()))))

    @Test
    def turnOrderFitsAPortraitScreen(): Unit \ Assert =
        Assert.assertEq(expected = Nil,
            narrow(TurnGaugeExample.theme(UiTheme.development()), TurnGaugeExample.view(TurnGaugeExample.initial())))
}
