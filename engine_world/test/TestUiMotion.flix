// presence・animated・Ui.clock の動き。時刻を渡して 1 コマずつ進め、部品の見えている矩形と濃さを見る。

mod TestUiMotion {

    use Ui.{Node, Role}
    use Ui.Internal.Motion

    type alias Seen = { state = Motion.State[Unit], plan = Motion.Plan[Unit] }

    def arrangedOf(root: Node[Unit]): Ui.Internal.Arrange.Arranged =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let cfg = Ui.config(theme, fonts, { size = { x = 1280.0, y = 720.0 }, sizeClass = Display.SizeClass.Large });
        let (cached, _) = Ui.Internal.Reuse.laidFor(Ui.Internal.Reuse.inputsOf(cfg, Map.empty()), fonts, root, None);
        cached#arranged

    /// (時刻, 木) の順に進めた最後の状態。
    def play(frames: List[(Float64, Node[Unit])]): Option[Seen] =
        List.foldLeft((seen, frame) -> {
            let (now, root) = frame;
            let (state, plan) = Motion.step(Option.map(s -> s#state, seen), now, 0, root, arrangedOf(root));
            Some({ state = state, plan = plan })
        }, None, frames)

    /// from から to まで 1/60 秒ずつ同じ木。
    def hold(start: Float64, end: Float64, root: Node[Unit]): List[(Float64, Node[Unit])] =
        let count = Float64.tryToInt32(Float64.round((end - start) * 60.0)) |> Option.getWithDefault(0);
        List.range(1, count + 1) |> List.map(i -> (start + Int32.toFloat64(i) / 60.0, root))

    def realAt(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    def key(name: String): Ui.Key = Ui.Key.Name(name)

    def box(name: String): Node[Unit] =
        Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, name))
            |> Ui.width(Ui.Size.Px(100.0)) |> Ui.height(Ui.Size.Px(40.0)) |> Ui.key(key(name))

    def top(n: Node[Unit]): Node[Unit] = Ui.anchor(Ui.Align.Start, Ui.Align.Start, n)

    def screen(n: Node[Unit]): Node[Unit] = Ui.stack(n :: Nil) |> Ui.fill

    def opacityOf(name: String, seen: Option[Seen]): Float64 =
        Option.flatMap(s -> Motion.shownOf(key(name), s#state), seen) |> Option.map(v -> v#opacity) |> Option.getWithDefault(-1.0)

    def leftOf(name: String, seen: Option[Seen]): Float64 =
        Option.flatMap(s -> Motion.shownOf(key(name), s#state), seen) |> Option.map(v -> v#rect#position#x) |> Option.getWithDefault(-1.0)

    def topOf(name: String, seen: Option[Seen]): Float64 =
        Option.flatMap(s -> Motion.shownOf(key(name), s#state), seen) |> Option.map(v -> v#rect#position#y) |> Option.getWithDefault(-1.0)

    def ghostOpacity(name: String, seen: Option[Seen]): Float64 =
        Option.flatMap(s -> Motion.leavingOf(key(name), s#state), seen) |> Option.map(v -> v#opacity) |> Option.getWithDefault(-1.0)

    def slow(): Ui.Motion = Ui.Motion.ease(1.0, Curve.Ease.Linear)

    def fade(): Ui.Presence = Ui.Presence.of(slow())

    def near(expected: Float64, actual: Float64): Unit \ Assert =
        Assert.assertTrue(Float64.abs(expected - actual) < 0.001)

    def three(p: Ui.Presence): Node[Unit] =
        screen(top(Ui.column(box("a") :: Ui.none() :: box("b") :: box("c") :: Nil) |> Ui.presence(p)))

    @Test
    def testStaggerHoldsTheSecondChild(): Unit \ Assert =
        let root = three(fade() |> Ui.Presence.withDelay(0.2) |> Ui.Presence.withStagger(0.1));
        near(0.0, opacityOf("b", play((0.0, root) :: hold(0.0, 0.3, root))))

    @Test
    def testStaggerStartsTheSecondChildAfterItsStep(): Unit \ Assert =
        let root = three(fade() |> Ui.Presence.withDelay(0.2) |> Ui.Presence.withStagger(0.1));
        near(0.2, opacityOf("b", play((0.0, root) :: hold(0.0, 0.5, root))))

    @Test
    def testStaggerFromLastStartsTheLastChildFirst(): Unit \ Assert =
        let root = three(fade() |> Ui.Presence.withStagger(0.1) |> Ui.Presence.withStaggerFromLast);
        near(0.5, opacityOf("c", play((0.0, root) :: hold(0.0, 0.5, root))))

    @Test
    def testNestedDelaysAdd(): Unit \ Assert =
        let inner = box("a") |> Ui.presence(fade() |> Ui.Presence.withDelay(0.3));
        let root = screen(top(Ui.column(inner :: Nil) |> Ui.presence(fade() |> Ui.Presence.withDelay(0.2))));
        near(0.1, opacityOf("a", play((0.0, root) :: hold(0.0, 0.6, root))))

    @Test
    def testReorderDoesNotReplay(): Unit \ Assert =
        let row = names -> screen(top(Ui.column(List.map(box, names)) |> Ui.presence(fade() |> Ui.Presence.withStagger(0.1))));
        let first = row("a" :: "b" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.1, row("b" :: "a" :: Nil))));
        near(1.0, opacityOf("b", seen))

    @Test
    def testRemovedSiblingClosesAtOnce(): Unit \ Assert =
        let row = names -> screen(top(Ui.column(List.map(n -> box(n) |> Ui.presence(fade()), names)) |> Ui.gap(Ui.Gap.Px(0.0))));
        let first = row("a" :: "b" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.1, row("b" :: Nil))));
        near(0.0, topOf("b", seen))

    @Test
    def testRemovedChildFadesOut(): Unit \ Assert =
        let first = screen(top(box("a") |> Ui.presence(fade())));
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.5, screen(Ui.none()))));
        near(1.0 - 29.0 / 60.0, ghostOpacity("a", seen))

    @Test
    def testRemovedChildrenLeaveInReverseOrder(): Unit \ Assert =
        let first = three(fade() |> Ui.Presence.withStagger(0.2));
        let gone = screen(Ui.none());
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.2, gone)));
        Assert.assertTrue(ghostOpacity("a", seen) == 1.0 and ghostOpacity("c", seen) < 1.0)

    @Test
    def testReturnWhileLeavingContinuesFromTheCurrentOpacity(): Unit \ Assert =
        let first = screen(top(box("a") |> Ui.presence(fade())));
        let away = hold(2.0, 2.5, screen(Ui.none()));
        let seen = play(List.flatten(((0.0, first) :: hold(0.0, 2.0, first)) :: away :: hold(2.5, 2.5 + 1.0 / 60.0, first) :: Nil));
        Assert.assertTrue(Float64.abs(opacityOf("a", seen) - (1.0 - 29.0 / 60.0)) < 0.02)

    @Test
    def testRevealCutsFromTheTop(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(fade() |> Ui.Presence.withReveal)));
        let seen = play((0.0, root) :: hold(0.0, 0.5, root));
        let height = Option.flatMap(s -> Motion.effectsOf(s#plan) |> List.map(snd) |> List.filterMap(e -> e#reveal) |> List.head |> Option.map(r -> r#size#y), seen);
        Assert.assertEq(expected = Some(20.0), height)

    def moving(m: Ui.Motion, left: Float64, node: Node[Unit]): Node[Unit] =
        let spacer = Ui.panel(Ui.Surface.Item, Ui.none()) |> Ui.width(Ui.Size.Px(left)) |> Ui.height(Ui.Size.Px(1.0));
        screen(top(Ui.row(spacer :: Ui.animated(m, node) :: Nil) |> Ui.gap(Ui.Gap.Px(0.0))))

    /// 左右の行のどちらに居るかで置き場所が替わる。
    def sides(isRight: Bool, node: Node[Unit]): Node[Unit] =
        let slot = name -> here -> Ui.row(here) |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(40.0)) |> Ui.key(key(name));
        screen(top(Ui.row(slot("l", if (isRight) Nil else node :: Nil) :: slot("r", if (isRight) node :: Nil else Nil) :: Nil)
            |> Ui.gap(Ui.Gap.Px(0.0))))

    def afterMove(m: Ui.Motion, seconds: Float64): Option[Seen] =
        let a = sides(false, box("a") |> Ui.animated(m));
        let b = sides(true, box("a") |> Ui.animated(m));
        play(List.append((0.0, a) :: hold(0.0, 1.0, a), hold(1.0, 1.0 + seconds, b)))

    @Test
    def testAnimatedStartsFromThePreviousRect(): Unit \ Assert =
        near(0.0, leftOf("a", afterMove(slow(), 1.0 / 60.0)))

    @Test
    def testAnimatedIsHalfwayAtHalfTime(): Unit \ Assert =
        near(100.0, leftOf("a", afterMove(slow(), 31.0 / 60.0)))

    @Test
    def testAnimatedArcRaisesTheMiddle(): Unit \ Assert =
        near(-60.0, topOf("a", afterMove(slow() |> Ui.Motion.withArc(60.0), 31.0 / 60.0)))

    @Test
    def testAnimatedDoesNotLagBehindEveryFrameMoves(): Unit \ Assert =
        let at = x -> moving(slow(), x, box("a"));
        let seen = play((0.0, at(0.0)) :: (0.016, at(10.0)) :: (0.032, at(20.0)) :: Nil);
        near(20.0, leftOf("a", seen))

    @Test
    def testKeyframesWithOpenEndsAreFixedAndReported(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(Ui.Presence.of(Ui.Motion.keyframes(1.0, (0.5, 0.2) :: Nil)))));
        let seen = play((0.0, root) :: Nil);
        Assert.assertTrue(Option.exists(s -> not List.isEmpty(s#plan#warnings), seen))

    @Test
    def testSwapAtDrawsTheNewPictureAfterIt(): Unit \ Assert =
        let seen = afterMove(slow() |> Ui.Motion.withSwapAt(0.5), 45.0 / 60.0);
        Assert.assertTrue(Option.exists(s -> List.isEmpty(Motion.swapsOf(s#plan)), seen))

    @Test
    def testTargetSwitchMovesAtTheSamePlace(): Unit \ Assert =
        let at = (target, x) -> moving(slow() |> Ui.Motion.withTarget(target), x, box("a"));
        let first = at(1, 0.0);
        let seen = play(List.append((0.0, first) :: hold(0.0, 1.0, first), hold(1.0, 1.0 + 1.0 / 60.0, at(2, 100.0))));
        near(0.0, leftOf("a", seen))

    def art(name: String): Node[Unit] = Ui.canvas(key(name), { x = 50.0, y = 50.0 })

    @Test
    def testCanvasKeyAloneMoves(): Unit \ Assert =
        let a = sides(false, art("globe") |> Ui.animated(slow()));
        let b = sides(true, art("globe") |> Ui.animated(slow()));
        let seen = play(List.append((0.0, a) :: hold(0.0, 1.0, a), hold(1.0, 1.0 + 1.0 / 60.0, b)));
        near(0.0, leftOf("globe", seen))

    @Test
    def testTwoCanvasesOfOneArtAreNotTreatedAsKeys(): Unit \ Assert =
        let root = screen(top(Ui.row(art("globe") :: art("globe") :: Nil) |> Ui.presence(fade() |> Ui.Presence.withStagger(0.1))));
        let seen = play((0.0, root) :: Nil);
        Assert.assertTrue(Option.exists(s -> List.forAll(w -> String.contains(substr = "MissingKey", snd(w)), s#plan#warnings), seen))

    /// 列が後から出る間も、前の場所から引き継いだ部品は見えたまま。
    @Test
    def testCarriedPartStaysVisibleWhileItsNewColumnFadesIn(): Unit \ Assert =
        let name = box("name") |> Ui.animated(slow());
        let before = screen(top(Ui.column(name :: Nil) |> Ui.key(key("old"))));
        let after = screen(top(Ui.column(name :: Nil) |> Ui.key(key("new"))
            |> Ui.presence(fade() |> Ui.Presence.withDelay(0.5))));
        let seen = play(List.append((0.0, before) :: hold(0.0, 1.0, before), hold(1.0, 1.2, after)));
        near(1.0, opacityOf("name", seen))

    @Test
    def testStoppedClockStopsMidway(): Unit \ Assert =
        let root = t -> screen(top(box("a") |> Ui.presence(fade()) |> Ui.clock(realAt(t))));
        let seen = play((0.0, root(0.0)) :: (0.2, root(0.2)) :: (0.4, root(0.2)) :: (0.6, root(0.2)) :: Nil);
        near(0.2, opacityOf("a", seen))

    @Test
    def testNewPartOnAStoppedClockIsFinished(): Unit \ Assert =
        let root = names -> screen(top(Ui.column(List.map(n -> box(n) |> Ui.presence(fade()), names))
            |> Ui.clock(realAt(3.0))));
        let seen = play((0.0, root("a" :: Nil)) :: (0.016, root("a" :: "b" :: Nil)) :: Nil);
        near(1.0, opacityOf("b", seen))

    @Test
    def testRewoundClockShowsTheFinishedShape(): Unit \ Assert =
        let root = t -> screen(top(box("a") |> Ui.presence(fade()) |> Ui.clock(realAt(t))));
        let seen = play((0.0, root(5.0)) :: (0.016, root(5.1)) :: (0.032, root(1.0)) :: Nil);
        near(1.0, opacityOf("a", seen))

    @Test
    def testGapInDrawingShowsTheFinishedShape(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(fade())));
        near(1.0, opacityOf("a", play((0.0, root) :: (0.1, root) :: (1.0, root) :: Nil)))

    @Test
    def testPartAddedWhileDrawingPlays(): Unit \ Assert =
        let root = names -> screen(top(Ui.column(List.map(n -> box(n) |> Ui.presence(fade()), names))));
        let first = root("a" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.2, root("a" :: "b" :: Nil))));
        Assert.assertTrue(opacityOf("b", seen) < 1.0)

    @Test
    def testSameTimeTwiceGivesTheSamePlan(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(fade())));
        near(0.1, opacityOf("a", play((0.0, root) :: (0.1, root) :: (0.1, root) :: Nil)))

    @Test
    def testRecordsDoNotGrowAfterManySwaps(): Unit \ Assert =
        let root = i -> screen(top(box("a${i}") |> Ui.presence(Ui.Presence.of(Ui.Motion.ease(0.01, Curve.Ease.Linear)))));
        let frames = List.range(0, 1000) |> List.map(i -> (Int32.toFloat64(i) * 0.05, root(i)));
        let size = play(frames) |> Option.map(s -> Motion.sizeOf(s#state));
        Assert.assertTrue(Option.exists(n -> n <= 2, size))

    // ── App を通す ──

    def app(root: Int32 -> Node[Unit]): App.App[Int32, IO] =
        App.make(0)
            |> App.withUi({ view = w -> checked_ecast(root(w)), update = (_: Unit, w) -> checked_ecast(w + 1) })
            |> App.addSystem((_, w) -> checked_ecast(w))

    /// 出る前の濃さ 0 の部品も、最後の矩形で押せる。
    @Test
    def testPressDuringMotionHitsTheFinalRect(): Unit \ {Assert, IO} =
        let root = _ -> screen(top(Ui.panel(Ui.Surface.Button, Ui.text(Role.Button, "go"))
            |> Ui.width(Ui.Size.Px(100.0)) |> Ui.height(Ui.Size.Px(40.0)) |> Ui.onPress(())
            |> Ui.presence(fade() |> Ui.Presence.withSlide({ x = 300.0, y = 0.0 }) |> Ui.Presence.withDelay(1.0))));
        let click = { cursor = { x = 50.0, y = 20.0 }, mouseMoved = true, mouseDown = true, mouseClicked = true,
                      viewport = TestUiApp.size(), dt = 0.016 | App.emptyFrame() };
        let world = App.trace(app(root), click :: Nil, 0) |> List.foldLeft((_, s) -> s#after, 0);
        Assert.assertEq(expected = 1, world)

    def sliding(): App.App[Int32, IO] =
        app(_ -> screen(top(box("a") |> Ui.presence(fade() |> Ui.Presence.withSlide({ x = 100.0, y = 0.0 })))))

    def drawnAt(game: App.App[Int32, IO], session: UiHost.UiSession): List[(Float64, Float64)] \ IO =
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        let layers = App.Internal.Paint.sceneLayers(game, TestUiApp.size(), ctx, session, 0, (_, _) -> Nil);
        List.map(p -> (p#at#x, p#at#y), layers#hud)

    /// count コマ進めた時の、コマごとの UI の持ち物。
    def sessionsOf(game: App.App[Int32, IO], count: Int32): List[UiHost.UiSession] \ IO =
        let frame = { dt = 0.1, viewport = TestUiApp.size() | App.emptyFrame() };
        let (_, newest) = List.foldLeft((acc, _) -> {
            let (state, out) = acc;
            let (_, next) = App.advanceFrame(game, frame, state, 0);
            (next, next#ui :: out)
        }, (App.freshStepState(), Nil), List.range(0, count));
        List.reverse(newest)

    /// 画面を続けて描いていない描き出しは、終わった形（ずれの無い場所）。
    @Test
    def testStillPictureIsTheFinishedShape(): Unit \ {Assert, IO} =
        let plain = app(_ -> screen(top(box("a"))));
        let still = App.freshStepState()#ui;
        Assert.assertTrue("${drawnAt(sliding(), still)}" == "${drawnAt(plain, still)}")

    /// 先に順に控えれば、描く順が逆でも同じ絵。
    @Test
    def testRecordedFramesDoNotDependOnTheDrawingOrder(): Unit \ {Assert, IO} =
        let inOrder = sliding();
        let expected = sessionsOf(inOrder, 5) |> List.map(s -> drawnAt(inOrder, s));
        let recorded = sliding();
        let sessions = sessionsOf(recorded, 5);
        let numbered = sessions |> List.zipWithIndex |> List.map(p -> { frame = Some(fst(p)) | snd(p) });
        App.Internal.Paint.recordUiMotion(recorded, TestUiApp.size(), List.map(s -> (0, s, true), numbered));
        let reversed = List.reverse(numbered) |> List.map(s -> drawnAt(recorded, s));
        let still = drawnAt(recorded, App.freshStepState()#ui);
        Assert.assertTrue("${List.reverse(reversed)}" == "${expected}" and "${expected}" != "${List.map(_ -> still, sessions)}")

    /// 時計の値と動きの指定は、並べ直しの理由にならない。
    @Test
    def testMovingDoesNotRelayout(): Unit \ Assert =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let cfg = Ui.config(theme, fonts, { size = TestUiApp.size(), sizeClass = Display.SizeClass.Large });
        let root = t -> screen(top(box("a") |> Ui.presence(fade()) |> Ui.animated(slow()) |> Ui.clock(realAt(t))));
        let (first, _) = Ui.Internal.Reuse.cachedFor(cfg, root(0.0), None);
        let (_, outcome) = Ui.Internal.Reuse.cachedFor(cfg, root(1.0), Some(first));
        Assert.assertEq(expected = Ui.Internal.Reuse.Outcome.Reused, outcome)

    /// 兄弟が消えて寄る時は、順が変わらない先頭の子も前の場所から動く。
    @Test
    def testRemainingFirstSiblingSlidesWhenANeighbourLeaves(): Unit \ Assert =
        let row = names -> screen(Ui.anchor(Ui.Align.Center, Ui.Align.Start,
            Ui.row(List.map(n -> box(n) |> Ui.animated(slow()), names)) |> Ui.gap(Ui.Gap.Px(0.0))));
        let first = row("a" :: "b" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 1.0, first), hold(1.0, 1.0 + 1.0 / 60.0, row("a" :: Nil))));
        near(540.0, leftOf("a", seen))

    /// 続けて描く最初のコマは、出る途中の形。
    @Test
    def testFirstContinuousFrameIsMoving(): Unit \ {Assert, IO} =
        let game = sliding();
        let first = sessionsOf(game, 1);
        let still = drawnAt(game, App.freshStepState()#ui);
        Assert.assertTrue("${List.map(s -> drawnAt(game, s), first)}" != "${still :: Nil}")

    // ── 消える物と行 ──

    def ghostCount(seen: Option[Seen]): Int32 =
        Option.map(s -> List.length(Motion.ghostsOf(s#plan)), seen) |> Option.getWithDefault(-1)

    /// root を 2 秒出してから next にして 1 コマ。
    def switched(root: Node[Unit], next: Node[Unit]): Option[Seen] =
        play(List.append((0.0, root) :: hold(0.0, 2.0, root), hold(2.0, 2.0 + 1.0 / 60.0, next)))

    @Test
    def testPanelLeavingThroughAColumnIsDrawnOnce(): Unit \ Assert =
        let inner = Ui.column(box("a") |> Ui.presence(fade()) :: Nil);
        let first = screen(top(Ui.panel(Ui.Surface.Window, inner) |> Ui.key(key("p")) |> Ui.presence(fade())));
        Assert.assertEq(expected = 1, ghostCount(switched(first, screen(Ui.none()))))

    def rows(): Node[Unit] =
        screen(top(Ui.list("l", 40, i -> box("r${i}") |> Ui.animated(slow()) |> Ui.presence(fade()))
            |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(200.0))))

    def scrolledTo(offset: Float64, root: Node[Unit]): Ui.Internal.Arrange.Arranged =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let cfg = Ui.config(theme, fonts, { size = { x = 1280.0, y = 720.0 }, sizeClass = Display.SizeClass.Large });
        let (cached, _) = Ui.Internal.Reuse.laidFor(Ui.Internal.Reuse.inputsOf(cfg, Map#{key("l") => offset}), fonts, root, None);
        cached#arranged

    /// (行の動き, 消える絵) の数。
    def scrollPlan(): (Int32, Int32) =
        let root = rows();
        let (first, _) = Motion.step(None, 5.0, 1, root, scrolledTo(0.0, root));
        let (_, plan) = Motion.step(Some(first), 5.016, 1, root, scrolledTo(300.0, root));
        (List.length(Motion.effectsOf(plan)), List.length(Motion.ghostsOf(plan)))

    @Test
    def testScrolledRowsNeitherMoveNorAppearNorLeave(): Unit \ Assert =
        Assert.assertEq(expected = (0, 0), scrollPlan())

    // ── 止まった時計・読み込み ──

    @Test
    def testBranchAppearingOnAStoppedClockIsFinished(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(fade()) |> Ui.clock(realAt(3.0))));
        near(1.0, opacityOf("a", play((0.0, screen(Ui.none())) :: (0.016, root) :: (0.032, root) :: Nil)))

    // ── withStagger ──

    def staggeredList(names: List[String]): Node[Unit] =
        screen(top(Ui.column(List.map(box, names)) |> Ui.presence(fade() |> Ui.Presence.withStagger(0.5))))

    @Test
    def testChildAddedToAStaggeredColumnDoesNotWait(): Unit \ Assert =
        let first = staggeredList("a" :: "b" :: Nil);
        let next = staggeredList("a" :: "b" :: "c" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.2, next)));
        Assert.assertTrue(opacityOf("c", seen) > 0.0)

    @Test
    def testOneChildRemovedFromARemainingColumnDoesNotWait(): Unit \ Assert =
        let first = staggeredList("a" :: "b" :: "c" :: Nil);
        let next = staggeredList("b" :: "c" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.2, next)));
        Assert.assertTrue(ghostOpacity("a", seen) < 1.0)

    // ── 鍵の無い部品 ──

    def plain(text: String): Node[Unit] =
        Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, text)) |> Ui.width(Ui.Size.Px(100.0)) |> Ui.height(Ui.Size.Px(40.0))

    def unkeyed(texts: List[String]): Node[Unit] =
        screen(top(Ui.column(List.map(t -> plain(t) |> Ui.presence(fade()), texts)) |> Ui.key(key("col"))))

    /// (知らせが MissingKey だけか, 消える絵の数)。
    def missing(seen: Option[Seen]): (Bool, Int32) =
        (Option.exists(s -> List.exists(w -> String.contains(substr = "MissingKey", snd(w)), s#plan#warnings), seen),
         ghostCount(seen))

    @Test
    def testKeylessPresenceInAChangedListReportsAndStays(): Unit \ Assert =
        Assert.assertEq(expected = (true, 0), missing(switched(unkeyed("a" :: "b" :: Nil), unkeyed("b" :: Nil))))

    @Test
    def testKeylessAnimatedUnderAKeyedParentDoesNotMove(): Unit \ Assert =
        let a = sides(false, plain("a") |> Ui.animated(slow()));
        let b = sides(true, plain("a") |> Ui.animated(slow()));
        let seen = switched(a, b);
        let isReported = Option.exists(s -> not List.isEmpty(s#plan#warnings), seen);
        Assert.assertTrue(isReported and Option.exists(s -> List.isEmpty(Motion.effectsOf(s#plan)), seen))

    // ── 出直し ──

    def lefts(offset: Float64): Node[Unit] =
        let spacer = Ui.panel(Ui.Surface.Item, Ui.none()) |> Ui.width(Ui.Size.Px(offset)) |> Ui.height(Ui.Size.Px(1.0));
        screen(top(Ui.row(spacer :: (box("a") |> Ui.presence(fade())) :: Nil) |> Ui.gap(Ui.Gap.Px(0.0))))

    @Test
    def testReturnAtAnotherPlaceStartsWhereItIsSeen(): Unit \ Assert =
        let first = lefts(0.0);
        let away = hold(2.0, 2.5, screen(Ui.none()));
        let seen = play(List.flatten(((0.0, first) :: hold(0.0, 2.0, first)) :: away :: hold(2.5, 2.5 + 1.0 / 60.0, lefts(300.0)) :: Nil));
        near(0.0, leftOf("a", seen))

    // ── 描いた物 ──

    def itemsAt(seen: Option[Seen], root: Node[Unit]): String =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        let plan = Option.map(s -> s#plan, seen) |> Option.getWithDefault(Motion.still());
        let items = Ui.Internal.Paint.itemsOf(ctx, { theme = theme, fonts = fonts }, arrangedOf(root), root, (_, _) -> Nil, None, plan);
        "${List.sort(List.map(p -> "${p#at#x},${p#at#y} ${describe(p#item)}", items))}"

    def describe(item: Render.Item): String = match item {
        case Render.Item.Clipped(c) => "clip ${c#rect#position#x},${c#rect#position#y},${c#rect#size#x} ${describe(c#inner)}"
        case Render.Item.Box(b) => "box ${b#size#x} ${b#alpha} ${b#color#r} ${b#color#g}"
        case Render.Item.Text(t) => "text ${t#text} ${t#alpha} ${t#tint#r} ${t#tint#g}"
        case _ => "other"
    }

    /// 消えはじめのコマは、直前と同じ物が同じ色と切り抜きで出る（親の状態を受け継ぐ）。
    @Test
    def testGhostUnderADisabledParentLooksAsBefore(): Unit \ Assert =
        let col = names -> screen(top(Ui.column(List.map(n -> box(n) |> Ui.presence(fade()), names)) |> Ui.key(key("col"))
            |> Ui.enabled(false)));
        let before = col("a" :: Nil);
        let after = col(Nil);
        let last = play((0.0, before) :: hold(0.0, 2.0, before));
        let first = play(List.append((0.0, before) :: hold(0.0, 2.0, before), hold(2.0, 2.0 + 1.0 / 60.0, after)));
        Assert.assertEq(expected = itemsAt(last, before), itemsAt(first, after))

    /// 動き始めのコマの差し替え前の絵も、同じ。
    @Test
    def testSwappedPictureUnderADisabledParentLooksAsBefore(): Unit \ Assert =
        let m = slow() |> Ui.Motion.withSwapAt(0.5);
        let a = sides(false, box("a") |> Ui.animated(m)) |> Ui.enabled(false);
        let b = sides(true, box("a") |> Ui.animated(m)) |> Ui.enabled(false);
        let last = play((0.0, a) :: hold(0.0, 1.0, a));
        let first = play(List.append((0.0, a) :: hold(0.0, 1.0, a), hold(1.0, 1.0 + 1.0 / 60.0, b)));
        Assert.assertEq(expected = itemsAt(last, a), itemsAt(first, b))

    /// 途中から撮る動画: 前のコマも順に進めてから、撮るコマだけ控える。初めのコマで出直さない。
    @Test
    def testRecordingFromTheMiddleDoesNotReplay(): Unit \ {Assert, IO} =
        let inOrder = sliding();
        let expected = sessionsOf(inOrder, 5) |> List.map(s -> drawnAt(inOrder, s)) |> List.drop(3);
        let recorded = sliding();
        let numbered = sessionsOf(recorded, 5) |> List.zipWithIndex |> List.map(p -> { frame = Some(fst(p)) | snd(p) });
        App.Internal.Paint.recordUiMotion(recorded, TestUiApp.size(), List.map(s -> (0, s, s#frame == Some(3) or s#frame == Some(4)), numbered));
        Assert.assertEq(expected = expected, numbered |> List.drop(3) |> List.map(s -> drawnAt(recorded, s)))

    /// 読み込みと巻き戻しで番号が替わったコマは、終わった形。
    @Test
    def testChangedCutShowsTheFinishedShape(): Unit \ Assert =
        let root = screen(top(box("a") |> Ui.presence(fade())));
        let (first, _) = Motion.step(None, 5.0, 0, root, arrangedOf(root));
        let (second, _) = Motion.step(Some(first), 5.016, 1, root, arrangedOf(root));
        near(1.0, opacityOf("a", Some({ state = second, plan = Motion.still() })))

    // ── 後から開く窓・作りの入れ替わり ──

    /// 3 コマ目から窓が出る画面。World はコマの番号。
    def lateWindow(): App.App[Int32, IO] =
        App.make(0)
            |> App.withUi({ view = w -> checked_ecast(screen(top(
                   if (w < 3) Ui.none() else box("a") |> Ui.presence(fade() |> Ui.Presence.withSlide({ x = 100.0, y = 0.0 }))))),
                   update = (_: Unit, w) -> checked_ecast(w) })
            |> App.addSystem((_, w) -> checked_ecast(w + 1))

    def worldsAndSessions(game: App.App[Int32, IO], start: App.StepState, count: Int32): List[(Int32, UiHost.UiSession)] \ IO =
        let frame = { dt = 0.1, viewport = TestUiApp.size() | App.emptyFrame() };
        let (_, _, newest) = List.foldLeft((acc, _) -> {
            let (world, state, out) = acc;
            let (after, next) = App.advanceFrame(game, frame, state, world);
            (after, next, (after, next#ui) :: out)
        }, (0, start, Nil), List.range(0, count));
        List.reverse(newest)

    def pictureOf(game: App.App[Int32, IO], shot: (Int32, UiHost.UiSession)): String \ IO =
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        let layers = App.Internal.Paint.sceneLayers(game, TestUiApp.size(), ctx, snd(shot), fst(shot), (_, _) -> Nil);
        "${List.map(p -> (p#at#x, p#at#y), layers#hud)}"

    /// World を読み込んだ後（cut が 0 でない）でも、控えてから描く絵は順に描く絵と同じ。
    @Test
    def testRecordedWindowThatOpensLaterAfterACutStillMoves(): Unit \ {Assert, IO} =
        let start = App.Internal.Physics.cutAfter(App.freshStepState(), App.freshStepState());
        let inOrder = lateWindow();
        let expected = worldsAndSessions(inOrder, start, 5) |> List.map(s -> pictureOf(inOrder, s));
        let recorded = lateWindow();
        let shots = worldsAndSessions(recorded, start, 5)
            |> List.zipWithIndex |> List.map(p -> { let (i, shot) = p; (fst(shot), { frame = Some(i) | snd(shot) }) });
        App.Internal.Paint.recordUiMotion(recorded, TestUiApp.size(), List.map(p -> (fst(p), snd(p), true), shots));
        Assert.assertTrue("${List.map(s -> pictureOf(recorded, s), shots)}" == "${expected}")

    @Test
    def testCanvasReplacedByAnotherKindIsNotTheSameShape(): Unit \ Assert =
        let first = screen(top(art("x") |> Ui.presence(fade())));
        let second = screen(top(Ui.text(Role.Body, "y") |> Ui.presence(fade())));
        let seen = play((0.0, first) :: List.append(hold(0.0, 2.0, first), (2.1, second) :: (2.2, second) :: Nil));
        near(0.9, ghostOpacity("x", seen))

    @Test
    def testAppearInsideAnUnkeyedPanelThatShiftsIsReported(): Unit \ Assert =
        let card = name -> Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, name) |> Ui.presence(fade()));
        let first = screen(top(Ui.column(card("a") :: card("b") :: Nil)));
        let second = screen(top(Ui.column(card("b") :: Nil)));
        let seen = play((0.0, first) :: List.append(hold(0.0, 2.0, first), (2.1, second) :: Nil));
        Assert.assertTrue(Option.exists(s -> not List.isEmpty(s#plan#warnings), seen))

    // ── 世代の番号 ──

    def cutOf(r: Flow.Internal.Rest.RestOf): Int32 = Flow.Internal.Rest.stateIn(r)#ui#cut

    def advanced(): App.StepState \ IO =
        let frame = { dt = 0.1, viewport = TestUiApp.size() | App.emptyFrame() };
        snd(App.advanceFrame(sliding(), frame, App.freshStepState(), 0))

    @Test
    def testStartBeforeTheFirstFrameKeepsTheCut(): Unit \ Assert =
        let rest = Flow.Internal.Rest.restFrom(App.freshStepState());
        Assert.assertEq(expected = 0, cutOf(Flow.Internal.Rest.restarted(rest, "a")))

    @Test
    def testStartJumpAndReloadChangeTheCut(): Unit \ {Assert, IO} =
        let rest = Flow.Internal.Rest.restFrom(advanced());
        let cuts = cutOf(Flow.Internal.Rest.restarted(rest, "a")) :: cutOf(Flow.Internal.Rest.jumped(rest))
            :: cutOf(Flow.Internal.Rest.reloaded(rest)) :: Nil;
        Assert.assertEq(expected = 1 :: 1 :: 1 :: Nil, cuts)

    @Test
    def testCutAfterCountsFromTheStateBefore(): Unit \ Assert =
        let fresh = App.freshStepState();
        let once = App.Internal.Physics.cutAfter(fresh, fresh);
        Assert.assertEq(expected = 2, App.Internal.Physics.cutAfter(once, fresh)#ui#cut)

    @Test
    def testMissingKeyNoticeComesOutThroughTheApp(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let game = app(_ -> screen(top(Ui.column(Ui.animated(slow(), Ui.text(Role.Body, "no key")) :: Nil))));
        let buffer = Ref.fresh(Global, Nil);
        let ctx = { warnOnce = WarnSink.collecting(buffer) | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        sessionsOf(game, 2) |> List.forEach(session ->
            discard App.Internal.Paint.sceneLayers(game, TestUiApp.size(), ctx, session, 0, (_, _) -> Nil));
        Assert.assertTrue(List.exists(line -> String.contains(substr = "MissingKey", line), WarnSink.collected(buffer)))
    }

    // ── 送りで入る行 ──

    def listOf(row: Int32 -> Node[Unit], idAt: Int32 -> Int32): Node[Unit] =
        screen(top(Ui.list("l", 40, row) |> Ui.itemIds(idAt)
            |> Ui.width(Ui.Size.Px(200.0)) |> Ui.height(Ui.Size.Px(200.0))))

    /// 動きの無いコマの後に、出方を持つ行が送りで入った時の (初めから見せた時の動きの数, 送りで入った時の動きの数)。
    @Test
    def testRowsScrolledInAfterStillFramesDoNotAppear(): Unit \ Assert =
        let row = i -> if (i < 15) box("r${i}") else box("r${i}") |> Ui.presence(fade());
        let root = listOf(row, i -> i);
        let (first, _) = Motion.step(None, 5.0, 0, root, scrolledTo(0.0, root));
        let (_, scrolled) = Motion.step(Some(first), 5.016, 0, root, scrolledTo(100000.0, root));
        let (_, fresh) = Motion.step(None, 5.0, 0, root, scrolledTo(100000.0, root));
        Assert.assertEq(expected = (true, 0), (List.length(Motion.effectsOf(fresh)) > 0, List.length(Motion.effectsOf(scrolled))))

    /// 見えていない行の品の番号が、止まっているコマの間に替わっても、送りで入った行は「現れた」にしない。
    @Test
    def testRowRenamedOffScreenIsStillScrolledIn(): Unit \ Assert =
        let row = i -> box("r${i}") |> Ui.presence(fade());
        let before = listOf(row, i -> i);
        let after = listOf(row, i -> if (i >= 30) i + 100 else i);
        let (first, _) = Motion.step(None, 5.0, 1, before, scrolledTo(0.0, before));
        let (second, _) = Motion.step(Some(first), 5.016, 1, after, scrolledTo(0.0, after));
        let (_, plan) = Motion.step(Some(second), 5.032, 1, after, scrolledTo(100000.0, after));
        Assert.assertEq(expected = 0, List.length(Motion.effectsOf(plan)))

    // ── 動いている間の選びの枠 ──

    /// 選びの枠（塗らずに線だけの箱）の (角の半径, 幅)。
    def frameBoxes(items: List[Render.PlacedItem]): List[(Float64, Float64)] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Box(b) if b#alpha == 0.0 =>
                Some((Option.map(s -> DrawCmd.styleToSpec(s)#cornerRadius, b#style) |> Option.getWithDefault(0.0), b#size#x))
            case _ => None
        })

    @Test
    def testFocusFrameKeepsItsCornerWhileShrunk(): Unit \ Assert =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        let root = screen(top(box("a") |> Ui.presence(fade() |> Ui.Presence.withScale(0.5))));
        let seen = play((0.0, root) :: (0.2, root) :: Nil);
        let plan = Option.map(s -> s#plan, seen) |> Option.getWithDefault(Motion.still());
        let (index, scale) = match Motion.effectsOf(plan) {
            case (i, e) :: _ => (i, e#scale)
            case Nil => (-1, 0.0)
        };
        let drawn = p -> frameBoxes(Ui.Internal.Paint.itemsOf(ctx, { theme = theme, fonts = fonts }, arrangedOf(root), root,
                                                              (_, _) -> Nil, Some(index), p));
        let shrunk = List.map(f -> (fst(f) * scale, snd(f) * scale), drawn(Motion.still()));
        let isRound = List.exists(f -> fst(f) > 0.0, shrunk);
        Assert.assertTrue(isRound and scale < 1.0 and "${drawn(plan)}" == "${shrunk}")

    // ── 途中で切り替わる ──

    @Test
    def testCloseWhileAppearingFadesFromTheCurrentOpacity(): Unit \ Assert =
        let shown = screen(top(box("a") |> Ui.presence(fade())));
        let frames = List.append((0.0, shown) :: hold(0.0, 0.5, shown), (0.5 + 1.0 / 60.0, screen(Ui.none())) :: Nil);
        near(0.5, ghostOpacity("a", play(frames)))

    /// 並びの順 names の列。
    def ordered(names: List[String]): Node[Unit] =
        screen(top(Ui.column(List.map(n -> box(n) |> Ui.animated(slow()), names))))

    /// 動いている途中で次の場所へ送っても、今見えている高さから続く。
    @Test
    def testSecondMoveStartsWhereItIsSeen(): Unit \ Assert =
        let first = ordered("a" :: "b" :: "c" :: Nil);
        let second = ordered("b" :: "a" :: "c" :: Nil);
        let third = ordered("b" :: "c" :: "a" :: Nil);
        let midway = List.append((0.0, first) :: hold(0.0, 2.0, first), hold(2.0, 2.5, second));
        let seenY = topOf("a", play(midway));
        let nextY = topOf("a", play(List.append(midway, (2.5 + 1.0 / 60.0, third) :: Nil)));
        Assert.assertTrue(seenY > 0.0 and seenY < 40.0 and Float64.abs(nextY - seenY) < 0.001)

    // ── 重なり・消える絵の置き場 ──

    def pictureItems(seen: Option[Seen], root: Node[Unit]): List[Render.PlacedItem] =
        let theme = UiTheme.development();
        let fonts = UiFonts.fixedEm(UiFonts.names(theme :: Nil));
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(TestUiApp.atlas(), TestUiApp.size()) };
        let plan = Option.map(x -> x#plan, seen) |> Option.getWithDefault(Motion.still());
        Ui.Internal.Paint.itemsOf(ctx, { theme = theme, fonts = fonts }, arrangedOf(root), root, (_, _) -> Nil, None, plan)

    def textsIn(items: List[Render.PlacedItem]): List[String] =
        items |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) => Some(t#text)
            case _ => None
        })

    def timesDrawn(text: String, items: List[Render.PlacedItem]): Int32 = List.count(t -> t == text, textsIn(items))

    /// 描く順で text より後ろにある物。
    def after(text: String, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.dropWhile(i -> match i#item {
            case Render.Item.Text(t) => t#text != text
            case _ => true
        }) |> List.drop(1)

    def isWideBox(width: Float64, item: Render.Item): Bool = match item {
        case Render.Item.Box(b) => b#size#x == width
        case _ => false
    }

    /// すれ違う行は、後の行の面が前の行の字より上。
    @Test
    def testCrossingRowsDoNotMixTheirText(): Unit \ Assert =
        let col = names -> screen(top(Ui.column(List.map(n -> box(n) |> Ui.animated(slow()), names))));
        let first = col("a" :: "b" :: Nil);
        let second = col("b" :: "a" :: Nil);
        let seen = play(List.append((0.0, first) :: hold(0.0, 1.0, first), hold(1.0, 1.5, second)));
        let items = pictureItems(seen, second);
        Assert.assertTrue(List.exists(i -> isWideBox(100.0, i#item), after("b", items)))

    @Test
    def testPartMovedOutOfAClosingPanelIsDrawnOnce(): Unit \ Assert =
        let part = box("k") |> Ui.animated(slow());
        let dest = xs -> Ui.column(xs) |> Ui.width(Ui.Size.Px(120.0)) |> Ui.height(Ui.Size.Px(60.0)) |> Ui.key(key("dest"));
        let first = screen(top(Ui.row(
            (Ui.panel(Ui.Surface.Window, part) |> Ui.key(key("p")) |> Ui.presence(fade())) :: dest(Nil) :: Nil)));
        let second = screen(top(Ui.row(Ui.none() :: dest(part :: Nil) :: Nil)));
        let seen = switched(first, second);
        Assert.assertEq(expected = 1, timesDrawn("k", pictureItems(seen, second)))

    @Test
    def testDroppingThePresenceOfAStayingPartLeavesNoGhost(): Unit \ Assert =
        let root = box("a") |> Ui.presence(fade());
        Assert.assertEq(expected = 0, ghostCount(switched(screen(top(root)), screen(top(box("a"))))))

    def ask(): Node[Unit] = Ui.confirm({ question = "q", yes = ("y", ()), no = ("n", ()) })

    def over(modal: Node[Unit]): Node[Unit] =
        Ui.Internal.Press.framed(screen(top(Ui.column(plain("bg") :: modal :: Nil))))

    /// 暗い面（画面いっぱいの黒）。
    def isDim(i: Render.PlacedItem): Bool = isWideBox(1280.0, i#item) and match i#item {
        case Render.Item.Box(b) => b#color#r == 0.0 and b#color#g == 0.0 and b#color#b == 0.0
        case _ => false
    }

    def confirmPresence(): Node[Unit] = ask() |> Ui.presence(fade() |> Ui.Presence.withScale(0.5))

    def modalAppear(): Node[Unit] = Ui.modal(box("q") |> Ui.key(key("card")) |> Ui.appear)

    /// 閉じた窓を開いて 0.1 秒後。
    def opening(modal: Node[Unit]): (Option[Seen], Node[Unit]) =
        let closed = over(Ui.none());
        let open = over(modal);
        (play(List.append((0.0, closed) :: hold(0.0, 1.0, closed), hold(1.0, 1.1, open))), open)

    /// 開き切った窓を閉じて少し後。
    def closing(modal: Node[Unit]): (Option[Seen], Node[Unit]) =
        let closed = over(Ui.none());
        let open = over(modal);
        (play(List.append((0.0, open) :: hold(0.0, 1.0, open), hold(1.0, 1.0 + 3.0 / 60.0, closed))), closed)

    @Test
    def testDimOfAnAppearingConfirmCoversTheScreen(): Unit \ Assert =
        let (seen, root) = opening(confirmPresence());
        Assert.assertEq(expected = 1, List.count(isDim, pictureItems(seen, root)))

    @Test
    def testClosingConfirmStaysAboveWithAFullDim(): Unit \ Assert =
        let (seen, root) = closing(confirmPresence());
        let items = pictureItems(seen, root);
        Assert.assertTrue(List.count(isDim, items) == 1 and List.memberOf("q", textsIn(after("bg", items))))

    @Test
    def testAppearingPanelInAModalGrowsIn(): Unit \ Assert =
        let (seen, root) = opening(modalAppear());
        Assert.assertTrue(opacityOf("card", seen) < 1.0 and timesDrawn("q", pictureItems(seen, root)) == 1)

    @Test
    def testClosingAModalShowsItsPanelLeaving(): Unit \ Assert =
        let (seen, root) = closing(modalAppear());
        Assert.assertTrue(List.memberOf("q", textsIn(after("bg", pictureItems(seen, root)))))

    // ── 鍵の無い出方・modal の裏 ──

    @Test
    def testKeylessPresenceIsReportedFromTheStart(): Unit \ Assert =
        let root = screen(top(Ui.column(Ui.text(Role.Body, "a") :: Nil) |> Ui.appearEach));
        let seen = play((0.0, root) :: Nil);
        Assert.assertTrue(Option.exists(s -> List.exists(w -> String.contains(substr = "MissingKey", snd(w)), s#plan#warnings), seen))

    /// modal が開いても、裏の鍵の無い部品の出方は続く。
    @Test
    def testOpeningAModalKeepsKeylessMotionBehind(): Unit \ Assert =
        let root = modal -> Ui.Internal.Press.framed(screen(top(Ui.column(
            Ui.column(plain("bg") |> Ui.presence(fade()) :: Nil) :: modal :: Nil))));
        let closed = root(Ui.none());
        let open = root(ask());
        let seen = play(List.append((0.0, closed) :: hold(0.0, 0.5, closed), hold(0.5, 0.5 + 1.0 / 60.0, open)));
        let alphas = pictureItems(seen, open) |> List.filterMap(i -> match i#item {
            case Render.Item.Text(t) if t#text == "bg" => Some(t#alpha)
            case _ => None
        });
        Assert.assertTrue(List.exists(a -> a < 0.9, alphas))

    // ── 差し替えの絵 ──

    def labeled(text: String): Node[Unit] =
        Ui.panel(Ui.Surface.Card, Ui.text(Role.Body, text))
            |> Ui.width(Ui.Size.Px(100.0)) |> Ui.height(Ui.Size.Px(40.0)) |> Ui.key(key("a"))
            |> Ui.animated(slow() |> Ui.Motion.withSwapAt(0.5))

    /// (前の絵が指す箱の (左端, 幅) の列, 描いた字の列)。左の "o" が右の "w" に替わって seconds 後。
    def swapped(seconds: Float64): (List[(Float64, Float64)], List[String]) =
        let first = sides(false, labeled("o"));
        let second = sides(true, labeled("w"));
        let seen = play(List.append((0.0, first) :: hold(0.0, 1.0, first), hold(1.0, 1.0 + seconds, second)));
        let swaps = Option.map(s -> Motion.swapsOf(s#plan), seen) |> Option.getWithDefault(Nil);
        let olds = List.map(p -> Vector.get(fst(snd(p))#index, fst(snd(p))#arranged#boxes)#rect, swaps)
            |> List.map(r -> (r#position#x, r#size#x));
        (olds, textsIn(pictureItems(seen, second)) |> List.filter(t -> t == "o" or t == "w"))

    @Test
    def testOldPictureIsDrawnBeforeTheSwap(): Unit \ Assert =
        Assert.assertEq(expected = ((0.0, 100.0) :: Nil, "o" :: Nil), swapped(0.2))

    @Test
    def testNewPictureIsDrawnAfterTheSwap(): Unit \ Assert =
        Assert.assertEq(expected = (Nil, "w" :: Nil), swapped(0.8))

    // ── anchor で場所を替える ──

    /// 動画の道（先に控えてから描く）で 10 コマ描いた時の、絵の種類の数。4 コマ目で Start から End へ移る。
    def cursorPictures(motionAt: Int32 -> Ui.Motion): Int32 \ IO =
        picturesOf(w -> box("sel")
            |> Ui.anchor(if (w < 3) Ui.Align.Start else Ui.Align.End, Ui.Align.Start)
            |> Ui.animated(motionAt(w)))

    def picturesOf(node: Int32 -> Ui.Node[Unit]): Int32 \ IO =
        let view = w -> screen(node(w));
        let game = App.make(0)
            |> App.withUi({ view = w -> checked_ecast(view(w)), update = (_: Unit, w) -> checked_ecast(w) })
            |> App.addSystem((_, w) -> checked_ecast(w + 1));
        let frame = { dt = 1.0 / 60.0, viewport = TestUiApp.size() | App.emptyFrame() };
        let (_, _, newest) = List.foldLeft((acc, _) -> {
            let (world, state, out) = acc;
            let (after, next) = App.advanceFrame(game, frame, state, world);
            (after, next, (after, next#ui) :: out)
        }, (0, App.freshStepState(), Nil), List.range(0, 10));
        let shots = List.reverse(newest) |> List.zipWithIndex
            |> List.map(p -> (fst(snd(p)), { frame = Some(fst(p)) | snd(snd(p)) }));
        App.Internal.Paint.recordUiMotion(game, TestUiApp.size(), List.map(p -> (fst(p), snd(p), true), shots));
        List.length(List.distinct(List.map(p -> pictureOf(game, p), shots)))

    def quick(): Ui.Motion = Ui.Motion.ease(4.0 / 60.0, Curve.Ease.OutQuad)

    @Test
    def testAnchorChangeAloneJumpsInOneFrame(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, cursorPictures(_ -> quick()))

    /// 並べ終わった後にずらす物は、withTarget を付けても間を描かない（案内に書いた決まり）。
    @Test
    def testTransformOffsetJumpsEvenWithTarget(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, picturesOf(w -> box("sel")
            |> Ui.transform({ offset = { x = if (w < 3) 0.0 else 40.0, y = 0.0 }, rotate = 0.0, scale = 1.0, opacity = 1.0 })
            |> Ui.animated(quick() |> Ui.Motion.withTarget(if (w < 3) 0 else 1))))

    /// 途中の 3 コマが出て、始めと終わりと合わせて 5 種類。
    @Test
    def testAnchorChangeWithTargetMovesInTheVideoPath(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 5, cursorPictures(w -> quick() |> Ui.Motion.withTarget(if (w < 3) 0 else 1)))
}
