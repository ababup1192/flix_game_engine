// App.withUi の画面が Frame#uiUnderCursor へ置く鍵と、クリックの抜き方。

mod TestUiPointer {

    use Ui.{Node, Role}

    type alias Seen = { under = List[Ui.Key], isRightSeen = Bool }

    def fresh(): Seen = { under = Nil, isRightSeen = false }

    def see(frame: App.Frame, w: Seen): Seen =
        { under = frame#uiUnderCursor,
          isRightSeen = w#isRightSeen or Set.memberOf(GameEngine.MouseButton.Right, frame#mouseClickedButtons) }

    def seenWith(root: Node[Unit], frames: List[App.Frame]): Seen =
        let app = App.make(fresh())
            |> App.withUi({ view = _ -> root, update = (_: Unit, w) -> w })
            |> App.addSystem(see);
        App.trace(app, frames, fresh()) |> List.foldLeft((_, step) -> step#after, fresh())

    def pointAt(at: Vec2.Vec2): App.Frame =
        { cursor = at, mouseMoved = true, viewport = TestUiApp.size(), dt = 0.016 | App.emptyFrame() }

    def rightClick(at: Vec2.Vec2): App.Frame =
        { mouseButtons = Set#{GameEngine.MouseButton.Right},
          mouseClickedButtons = Set#{GameEngine.MouseButton.Right} | pointAt(at) }

    def still(at: Vec2.Vec2): App.Frame = { mouseMoved = false | pointAt(at) }

    def center(): Vec2.Vec2 = { x = 640.0, y = 360.0 }

    def slot(): Ui.Key = Ui.Key.Name("slot")

    def card(): Ui.Key = Ui.Key.Name("card")

    def filled(key: Ui.Key): Node[Unit] =
        Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, "a")) |> Ui.fill |> Ui.key(key)

    def cover(): Node[Unit] = Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, "b")) |> Ui.fill |> Ui.blockPointer

    def shelf(): Node[Unit] =
        Ui.column((Ui.list("items", 40, i -> Ui.text(Role.Body, "${i}")) |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(100.0))) :: Nil)

    /// 重なった部品の鍵は手前から奥へ並ぶ。
    @Test
    def testUnderListsFrontToBack(): Unit \ Assert =
        let root = Ui.stack(filled(slot()) :: filled(card()) :: Nil) |> Ui.fill;
        Assert.assertEq(expected = card() :: slot() :: Nil, seenWith(root, pointAt(center()) :: Nil)#under)

    /// 鍵の無い blockPointer の板の後ろの鍵は取れない。
    @Test
    def testBlockPointerHidesTheKeysBehind(): Unit \ Assert =
        let root = Ui.stack(filled(slot()) :: cover() :: Nil) |> Ui.fill;
        Assert.assertEq(expected = Nil, seenWith(root, pointAt(center()) :: Nil)#under)

    /// 動きも押下も無いコマは前の値のまま。
    @Test
    def testStillFrameKeepsTheLastKeys(): Unit \ Assert =
        let root = Ui.stack(filled(slot()) :: Nil) |> Ui.fill;
        Assert.assertEq(expected = slot() :: Nil,
            seenWith(root, pointAt(center()) :: still(center()) :: Nil)#under)

    /// 一覧の行は行の鍵で取れ、奥に一覧の鍵が続く。
    @Test
    def testListRowIsUnderTheCursor(): Unit \ Assert =
        let state = Ui.arrange(config(), Ui.Internal.Press.framed(shelf()), Ui.initial());
        let row = Option.getWithDefault(TestUiKit.rect(0.0, 0.0, 0.0, 0.0), Ui.rectOf(Ui.Key.Name("items"), state));
        let at = { x = row#position#x + 1.0, y = row#position#y + 1.0 };
        Assert.assertEq(expected = Ui.Key.Item("items", 0) :: Ui.Key.Name("items") :: Nil,
            seenWith(shelf(), pointAt(at) :: Nil)#under)

    /// 一覧の切り抜きの外の行は取れない。
    @Test
    def testClippedRowIsNotUnderTheCursor(): Unit \ Assert =
        Assert.assertEq(expected = Nil, seenWith(shelf(), pointAt({ x = 640.0, y = 700.0 }) :: Nil)#under)

    /// blockPointer の板の上の右クリックはゲームへ届かない。
    @Test
    def testRightClickOnBlockerIsConsumed(): Unit \ Assert =
        Assert.assertEq(expected = false, seenWith(cover(), rightClick(center()) :: Nil)#isRightSeen)

    /// 素通しの部品の上の右クリックはゲームへ届く。
    @Test
    def testRightClickPassesThroughPlainPart(): Unit \ Assert =
        Assert.assertEq(expected = true, seenWith(filled(slot()), rightClick(center()) :: Nil)#isRightSeen)

    def config(): Ui.Config =
        let theme = UiTheme.development();
        Ui.config(theme, UiFonts.fixedEm(UiFonts.names(theme :: Nil)),
                  { size = TestUiApp.size(), sizeClass = Display.SizeClass.Large })
}
