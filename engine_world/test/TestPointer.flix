mod TestPointer {

    ///////////////////////////////////////////////////////////////////////////////
    // コマの作り方（画面は 1280×720: 引き始め 10.08px・払い 576px/秒・上限 5760px/秒）
    ///////////////////////////////////////////////////////////////////////////////

    type alias Tick = {
        x = Float64, y = Float64,
        down = Set[GameEngine.MouseButton],
        clicked = Set[GameEngine.MouseButton],
        dt = Float64,
        gap = Float64,
        focused = Bool,
        under = List[Ui.Key]
    }

    def tick(x: Float64, y: Float64): Tick =
        { x = x, y = y, down = Set#{}, clicked = Set#{}, dt = 1.0 / 60.0, gap = 0.0, focused = true, under = Nil }

    def press(x: Float64, y: Float64): Tick =
        { down = Set#{GameEngine.MouseButton.Left}, clicked = Set#{GameEngine.MouseButton.Left} | tick(x, y) }

    def hold(x: Float64, y: Float64): Tick = { down = Set#{GameEngine.MouseButton.Left} | tick(x, y) }

    def up(x: Float64, y: Float64): Tick = tick(x, y)

    type alias Session = { state = Pointer.State, now = Float64, gestures = List[Pointer.Gesture] }

    def start(): Session = { state = Pointer.empty(), now = 0.0, gestures = Nil }

    def advanceTick(cfg: Pointer.Settings, session: Session, t: Tick): Session =
        let now = session#now + t#dt + t#gap;
        let (state, gestures) = Pointer.Internal.advance(cfg, {
            cursor = Vec2.v2(t#x, t#y), viewport = Vec2.v2(1280.0, 720.0), down = t#down, clicked = t#clicked,
            focused = t#focused, dt = t#dt, now = Clock.after(now, Clock.zero()), under = t#under
        }, session#state);
        { state = state, now = now, gestures = List.append(session#gestures, gestures) }

    def play(ticks: List[Tick]): List[Pointer.Gesture] = playWith(Pointer.defaults(), ticks)

    def playWith(cfg: Pointer.Settings, ticks: List[Tick]): List[Pointer.Gesture] =
        List.foldLeft((session, t) -> advanceTick(cfg, session, t), start(), ticks)#gestures

    def nameOf(g: Pointer.Gesture): String = match g {
        case Pointer.Gesture.Down(_) => "Down"
        case Pointer.Gesture.Tap(_) => "Tap"
        case Pointer.Gesture.LongPress(_) => "LongPress"
        case Pointer.Gesture.DragStart(_) => "DragStart"
        case Pointer.Gesture.Drag(_) => "Drag"
        case Pointer.Gesture.DragEnd(_) => "DragEnd"
        case Pointer.Gesture.Cancel(_) => "Cancel"
    }

    def xy(v: Vec2.Vec2): (Float64, Float64) = (v#x, v#y)

    def valuesOf(g: Pointer.Gesture): (String, (Float64, Float64), (Float64, Float64)) = match g {
        case Pointer.Gesture.Down(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.Tap(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.LongPress(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.DragStart(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.Drag(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.DragEnd(p) => (nameOf(g), xy(p#at), xy(p#velocity))
        case Pointer.Gesture.Cancel(p) => (nameOf(g), xy(p#at), xy(p#velocity))
    }

    def names(gestures: List[Pointer.Gesture]): List[String] = List.map(nameOf, gestures)

    def endOf(gestures: List[Pointer.Gesture]): Pointer.Press =
        match List.last(gestures) {
            case Some(Pointer.Gesture.DragEnd(p)) => p
            case _ => bug!("DragEnd で終わっていない")
        }

    /// 右へ 600px/秒で count コマ引いて、最後の点で離す。
    def slide(fps: Float64, count: Int32): List[Tick] =
        let step = 600.0 / fps;
        let at = i -> { dt = 1.0 / fps | hold(step * Int32.toFloat64(i), 0.0) };
        let last = step * Int32.toFloat64(count);
        press(0.0, 0.0) :: List.append(List.range(1, count + 1) |> List.map(at), { dt = 1.0 / fps | up(last, 0.0) } :: Nil)

    ///////////////////////////////////////////////////////////////////////////////
    // 叩く・長押し・引き始め
    ///////////////////////////////////////////////////////////////////////////////

    /// 引き始めの距離より手前で離すと叩く。
    @Test
    def testShortReleaseIsTap(): Unit \ Assert =
        Assert.assertEq(expected = "Down" :: "Tap" :: Nil,
            names(play(press(100.0, 100.0) :: hold(105.0, 100.0) :: up(105.0, 100.0) :: Nil)))

    /// 0.5 秒で長押し。押し続けても 1 回だけ。
    @Test
    def testLongPressFiresOnce(): Unit \ Assert =
        let wait = { dt = 0.5 | hold(100.0, 100.0) };
        Assert.assertEq(expected = "Down" :: "LongPress" :: Nil, names(play(press(100.0, 100.0) :: wait :: wait :: Nil)))

    /// 長押しの後に離しても叩くは出ない。
    @Test
    def testReleaseAfterLongPressIsNotTap(): Unit \ Assert =
        let wait = { dt = 0.5 | hold(100.0, 100.0) };
        Assert.assertEq(expected = "Down" :: "LongPress" :: Nil,
            names(play(press(100.0, 100.0) :: wait :: up(100.0, 100.0) :: Nil)))

    /// 1/60 秒のコマを 30 回で長押しになる（足し算の誤差で 31 コマにならない）。
    @Test
    def testLongPressFiresOnThirtiethFrameAt60Fps(): Unit \ Assert =
        let waits = List.repeat(30, hold(0.0, 0.0));
        Assert.assertEq(expected = "Down" :: "LongPress" :: Nil, names(play(press(0.0, 0.0) :: waits)))

    /// 引き始めのコマは DragStart と Drag の両方。量はどちらも押した点から。
    @Test
    def testDragStartsWithWholeDeltaFromPressPoint(): Unit \ Assert =
        let gestures = play(press(100.0, 100.0) :: hold(108.0, 100.0) :: hold(120.0, 100.0) :: Nil);
        let deltaOf = g -> match g {
            case Pointer.Gesture.DragStart(p) => ("DragStart", p#delta#x)
            case Pointer.Gesture.Drag(p) => ("Drag", p#delta#x)
            case other => (nameOf(other), 0.0)
        };
        Assert.assertEq(expected = ("Down", 0.0) :: ("DragStart", 20.0) :: ("Drag", 20.0) :: Nil,
            List.map(deltaOf, gestures))

    /// 引いている間に動いて離したコマは、Drag の後に DragEnd。
    @Test
    def testMovingReleaseEmitsDragThenDragEnd(): Unit \ Assert =
        Assert.assertEq(expected = "Down" :: "DragStart" :: "Drag" :: "Drag" :: "DragEnd" :: Nil,
            names(play(press(0.0, 0.0) :: hold(20.0, 0.0) :: up(30.0, 0.0) :: Nil)))

    /// 1 コマで押して離したら、同じコマに Down と Tap。
    @Test
    def testPressAndReleaseInOneFrame(): Unit \ Assert =
        let once = { down = Set#{} | press(10.0, 10.0) };
        Assert.assertEq(expected = "Down" :: "Tap" :: Nil, names(play(once :: Nil)))

    ///////////////////////////////////////////////////////////////////////////////
    // 速さと払い
    ///////////////////////////////////////////////////////////////////////////////

    /// 600px/秒で 0.2 秒引いて離した速さは、30・60・120fps で同じ。
    @Test
    def testReleaseVelocityDoesNotDependOnFrameRate(): Unit \ Assert =
        let speedOf = ticks -> Float64.round(endOf(play(ticks))#velocity#x);
        Assert.assertEq(expected = (600.0, 600.0, 600.0),
            (speedOf(slide(30.0, 6)), speedOf(slide(60.0, 12)), speedOf(slide(120.0, 24))))

    /// 離す前に 0.1 秒（60fps で 6 コマ）止めたら速さは 0。
    @Test
    def testVelocityIsZeroAfterPausingBeforeRelease(): Unit \ Assert =
        let ticks = List.append(press(0.0, 0.0) :: hold(100.0, 0.0) :: List.repeat(6, hold(100.0, 0.0)),
                                up(100.0, 0.0) :: Nil);
        Assert.assertEq(expected = (0.0, 0.0), xy(endOf(play(ticks))#velocity))

    /// 速さの上限は画面の高さ 8 個分/秒（720 × 8）。
    @Test
    def testVelocityIsCapped(): Unit \ Assert =
        let ticks = press(0.0, 0.0) :: hold(1000.0, 0.0) :: up(1000.0, 0.0) :: Nil;
        Assert.assertEq(expected = 5760.0, Float64.round(endOf(play(ticks))#velocity#x))

    /// 速く離すと、大きい方の軸の向きが swipe に入る（画面の y は下が正）。
    @Test
    def testSwipeDirections(): Unit \ Assert =
        let flick = (x, y) -> endOf(play(press(0.0, 0.0) :: hold(x, y) :: up(x, y) :: Nil))#swipe;
        Assert.assertEq(
            expected = (Some(Dir4.Dir4.Left), Some(Dir4.Dir4.Right), Some(Dir4.Dir4.Up), Some(Dir4.Dir4.Down)),
            (flick(-30.0, 5.0), flick(30.0, 5.0), flick(5.0, -30.0), flick(5.0, 30.0)))

    /// 576px/秒より遅く離すと swipe は None（20px を 0.1 秒 = 200px/秒）。
    @Test
    def testSlowReleaseIsNotSwipe(): Unit \ Assert =
        let slow = { dt = 0.1 | hold(20.0, 0.0) };
        Assert.assertEq(expected = None, endOf(play(press(0.0, 0.0) :: slow :: up(20.0, 0.0) :: Nil))#swipe)

    ///////////////////////////////////////////////////////////////////////////////
    // 取り消し・押し直し
    ///////////////////////////////////////////////////////////////////////////////

    /// 窓のフォーカスが外れたコマは Cancel だけ（DragEnd は出ない）。
    @Test
    def testLosingFocusCancels(): Unit \ Assert =
        let away = { focused = false | up(20.0, 0.0) };
        Assert.assertEq(expected = "Down" :: "DragStart" :: "Drag" :: "Cancel" :: Nil,
            names(play(press(0.0, 0.0) :: hold(20.0, 0.0) :: away :: Nil)))

    /// step が 0.25 秒より長く呼ばれなかったら、離れた場所で DragEnd を出さずに Cancel。
    @Test
    def testGapBetweenStepsCancels(): Unit \ Assert =
        let late = { gap = 0.3 | up(20.0, 0.0) };
        Assert.assertEq(expected = "Down" :: "DragStart" :: "Drag" :: "Cancel" :: Nil,
            names(play(press(0.0, 0.0) :: hold(20.0, 0.0) :: late :: Nil)))

    /// 1 コマが 0.5 秒かかっただけでは取り消さない。
    @Test
    def testHeavyFrameDoesNotCancel(): Unit \ Assert =
        let heavy = { dt = 0.5 | up(0.0, 0.0) };
        Assert.assertEq(expected = "Down" :: "Tap" :: Nil, names(play(press(0.0, 0.0) :: heavy :: Nil)))

    /// 押している記録があるのに押した拍が来たら、前の押しを閉じてから新しい Down。
    @Test
    def testRepressClosesThePreviousPressFirst(): Unit \ Assert =
        Assert.assertEq(expected = "Down" :: "Tap" :: "Down" :: Nil,
            names(play(press(0.0, 0.0) :: press(300.0, 0.0) :: Nil)))

    /// 閉じた押しの位置は、押し直した場所でなく最後に見た場所。
    @Test
    def testRepressClosesAtTheLastSeenPoint(): Unit \ Assert =
        let gestures = play(press(0.0, 0.0) :: hold(20.0, 0.0) :: press(300.0, 0.0) :: Nil);
        let atOf = g -> match g {
            case Pointer.Gesture.DragEnd(p) => Some(p#at#x)
            case _ => None
        };
        Assert.assertEq(expected = 20.0 :: Nil, List.filterMap(atOf, gestures))

    /// empty() へ戻した後は、押したままでは何も始まらない。
    @Test
    def testHeldButtonAfterEmptyStartsNothing(): Unit \ Assert =
        let held = advanceTick(Pointer.defaults(), start(), press(0.0, 0.0));
        let reset = { state = Pointer.empty(), gestures = Nil | held };
        let after = List.foldLeft((session, t) -> advanceTick(Pointer.defaults(), session, t), reset,
                                  hold(50.0, 0.0) :: up(50.0, 0.0) :: Nil);
        Assert.assertEq(expected = Nil, names(after#gestures))

    ///////////////////////////////////////////////////////////////////////////////
    // ボタン
    ///////////////////////////////////////////////////////////////////////////////

    def rightOnly(): Pointer.Settings = { buttons = Set#{GameEngine.MouseButton.Right} | Pointer.defaults() }

    /// 右だけを追う設定は、左の押下を見ない。
    @Test
    def testRightOnlyIgnoresLeft(): Unit \ Assert =
        Assert.assertEq(expected = Nil, names(playWith(rightOnly(), press(0.0, 0.0) :: up(0.0, 0.0) :: Nil)))

    /// 左と右を別の State で同時に追える（右を押しても左は取り消されない）。
    @Test
    def testLeftAndRightAreTrackedSeparately(): Unit \ Assert =
        let both = Set#{GameEngine.MouseButton.Left, GameEngine.MouseButton.Right};
        let ticks = press(0.0, 0.0)
            :: { down = both, clicked = Set#{GameEngine.MouseButton.Right} | tick(0.0, 0.0) }
            :: { down = Set#{GameEngine.MouseButton.Left} | tick(0.0, 0.0) }
            :: up(0.0, 0.0) :: Nil;
        Assert.assertEq(expected = ("Down" :: "Tap" :: Nil, "Down" :: "Tap" :: Nil),
            (names(play(ticks)), names(playWith(rightOnly(), ticks))))

    ///////////////////////////////////////////////////////////////////////////////
    // 指の下の部品
    ///////////////////////////////////////////////////////////////////////////////

    def card(): Ui.Key = Ui.Key.Name("card")

    def slot(): Ui.Key = Ui.Key.Name("slot")

    /// overKey は押し始めた部品を飛ばして、その奥の部品になる。startKey は離すまで変わらない。
    @Test
    def testOverKeySkipsTheDraggedPart(): Unit \ Assert =
        let ticks = { under = card() :: Nil | press(0.0, 0.0) }
            :: { under = card() :: slot() :: Nil | hold(20.0, 0.0) }
            :: { under = card() :: slot() :: Nil | up(20.0, 0.0) } :: Nil;
        let ended = endOf(play(ticks));
        Assert.assertEq(expected = (Some(card()), Some(slot())), (ended#startKey, ended#overKey))

    ///////////////////////////////////////////////////////////////////////////////
    // 再現と地図の減速
    ///////////////////////////////////////////////////////////////////////////////

    /// 同じコマの列は、2 回流しても同じ出来事の列。
    @Test
    def testSameTicksGiveSameGestures(): Unit \ Assert =
        Assert.assertEq(expected = List.map(valuesOf, play(slide(60.0, 12))), List.map(valuesOf, play(slide(60.0, 12))))

    /// 減速だけのばね（stiffness 0）は、速さ ÷ damping だけ進む（1000 ÷ 4）。
    @Test
    def testReleasedMapSlidesSpeedOverDamping(): Unit \ Assert =
        let cam = { value = Vec2.zero(), velocity = Vec2.v2(1000.0, 0.0) };
        let settled = Spring.step2({ stiffness = 0.0, damping = 4.0 }, 10.0, Vec2.zero(), cam);
        Assert.assertEq(expected = 250.0, Float64.round(settled#value#x))

    ///////////////////////////////////////////////////////////////////////////////
    // 使い方の 4 例が動く
    ///////////////////////////////////////////////////////////////////////////////

    /// 持ち物: 引いた品が指に付き、落とした先の部品へ入る。
    @Test
    def testInventoryDropMovesItemToTheSlot(): Unit \ Assert =
        let ticks = { under = card() :: Nil | press(0.0, 0.0) }
            :: { under = card() :: slot() :: Nil | hold(20.0, 0.0) }
            :: { under = card() :: slot() :: Nil | up(20.0, 0.0) } :: Nil;
        let world = List.foldLeft(PointerExampleBag.onGesture, PointerExampleBag.newWorld(card()), play(ticks));
        Assert.assertEq(expected = (None, Some(slot())), (world#held, PointerExampleBag.slotOf(card(), world)))

    /// 持ち物: 引いている間、品は指へ寄る。
    @Test
    def testInventoryHeldItemFollowsTheCursor(): Unit \ Assert =
        let session = List.foldLeft((acc, t) -> advanceTick(Pointer.defaults(), acc, t), start(),
            { under = card() :: Nil | press(0.0, 0.0) } :: hold(200.0, 0.0) :: Nil);
        let world = List.foldLeft(PointerExampleBag.onGesture,
            { ptr = session#state | PointerExampleBag.newWorld(card()) }, session#gestures);
        let moved = PointerExampleBag.move(10.0, world);
        Assert.assertEq(expected = 200.0 :: Nil, List.map(it -> Float64.round(it#pos#value#x), moved#items))

    /// 地図: 指を右へ引くと、カメラは左へ同じだけ動く。
    @Test
    def testMapDragMovesCameraOpposite(): Unit \ Assert =
        let gestures = play(press(100.0, 0.0) :: hold(120.0, 0.0) :: hold(150.0, 0.0) :: Nil);
        let world = List.foldLeft(PointerExampleMap.onGesture, PointerExampleMap.newWorld(Vec2.v2(500.0, 500.0)), gestures);
        Assert.assertEq(expected = (450.0, 500.0), (world#cam#value#x, world#cam#value#y))

    /// 引いて飛ばす: 引いた向きの逆へ、引きの長さ × 強さ（下へ 50px 引く・強さ 10）。
    @Test
    def testSlingLaunchesOppositeToThePull(): Unit \ Assert =
        let ticks = press(300.0, 300.0) :: hold(300.0, 350.0) :: up(300.0, 350.0) :: Nil;
        let world = List.foldLeft(PointerExampleSling.onGesture, PointerExampleSling.newWorld(Vec2.v2(300.0, 300.0)), play(ticks));
        Assert.assertEq(expected = (0.0, -500.0), (world#shot#x, world#shot#y))

    /// カード: 叩くと選ぶ。
    @Test
    def testCardTapSelects(): Unit \ Assert =
        let ticks = { under = card() :: Nil | press(0.0, 0.0) } :: { under = card() :: Nil | up(0.0, 0.0) } :: Nil;
        let world = List.foldLeft(PointerExampleCards.onGesture, PointerExampleCards.newWorld(), play(ticks));
        Assert.assertEq(expected = Some(card()), world#selected)

    /// カード: 場の上で離すと出る。
    @Test
    def testCardDroppedOnFieldIsPlayed(): Unit \ Assert =
        let over = card() :: Ui.Key.Name("field") :: Nil;
        let ticks = { under = card() :: Nil | press(0.0, 0.0) }
            :: { under = over | hold(0.0, -200.0) } :: { under = over | up(0.0, -200.0) } :: Nil;
        let world = List.foldLeft(PointerExampleCards.onGesture, PointerExampleCards.newWorld(), play(ticks));
        Assert.assertEq(expected = card() :: Nil, world#played)

    /// カード: 右へ速く引いている間は右へ傾く。
    @Test
    def testCardTiltsWhileMoving(): Unit \ Assert =
        let session = List.foldLeft((acc, t) -> advanceTick(Pointer.defaults(), acc, t), start(),
            press(0.0, 0.0) :: hold(20.0, 0.0) :: Nil);
        let world = PointerExampleCards.move(0.1, { ptr = session#state | PointerExampleCards.newWorld() });
        Assert.assertTrue(world#tilt#value > 0.0)
}

// 持ち物
mod PointerExampleBag {

    pub type alias Item = { key = Ui.Key, slot = Option[Ui.Key], pos = Spring.State2 }

    pub type alias World = { ptr = Pointer.State, held = Option[Ui.Key], items = List[Item] }

    pub def newWorld(key: Ui.Key): World =
        { ptr = Pointer.empty(), held = None,
          items = { key = key, slot = None, pos = { value = Vec2.zero(), velocity = Vec2.zero() } } :: Nil }

    pub def slotOf(key: Ui.Key, w: World): Option[Ui.Key] =
        List.find(it -> it#key == key, w#items) |> Option.flatMap(it -> it#slot)

    pub def onGesture(w: World, g: Pointer.Gesture): World = match g {
        case Pointer.Gesture.DragStart(p) => { held = p#startKey | w }
        case Pointer.Gesture.DragEnd(p) => drop(p#overKey, w)
        case Pointer.Gesture.Cancel(_) => { held = None | w }
        case _ => w
    }

    // WhyNot: 先に held を消してから落とさない — どの品を落としたかが分からなくなる。
    def drop(over: Option[Ui.Key], w: World): World =
        let items = List.map(it -> if (w#held == Some(it#key)) { slot = over | it } else it, w#items);
        { held = None, items = items | w }

    pub def move(dt: Float64, w: World): World =
        let goal = it -> match (w#held == Some(it#key), Pointer.pressOf(w#ptr)) {
            case (true, Some(p)) => p#at
            case _ => Vec2.zero()
        };
        { items = w#items |> List.map(it -> { pos = Spring.step2(Spring.critical(0.05), dt, goal(it), it#pos) | it }) | w }
}

// 地図
mod PointerExampleMap {

    pub type alias World = { ptr = Pointer.State, cam = Spring.State2 }

    pub def newWorld(at: Vec2.Vec2): World = { ptr = Pointer.empty(), cam = { value = at, velocity = Vec2.zero() } }

    pub def onGesture(w: World, g: Pointer.Gesture): World = match g {
        case Pointer.Gesture.Drag(p) => { cam = { value = Vec2.sub(w#cam#value, p#delta), velocity = Vec2.zero() } | w }
        case Pointer.Gesture.DragEnd(p) => { cam = { velocity = Vec2.mul(p#velocity, -1.0) | w#cam } | w }
        case _ => w
    }

    pub def move(dt: Float64, w: World): World =
        if (Option.nonEmpty(Pointer.pressOf(w#ptr))) w else {
            let goal = Vec2.clamp(w#cam#value, Vec2.zero(), Vec2.v2(2000.0, 2000.0));
            let cfg = if (Vec2.isZeroApprox(Vec2.sub(goal, w#cam#value))) { stiffness = 0.0, damping = 4.0 } else Spring.critical(0.12);
            { cam = Spring.step2(cfg, dt, goal, w#cam) | w }
        }
}

// 引いて飛ばす
mod PointerExampleSling {

    pub type alias World = { ptr = Pointer.State, anchor = Vec2.Vec2, shot = Vec2.Vec2 }

    pub def newWorld(anchor: Vec2.Vec2): World = { ptr = Pointer.empty(), anchor = anchor, shot = Vec2.zero() }

    pub def onGesture(w: World, g: Pointer.Gesture): World = match g {
        case Pointer.Gesture.DragEnd(p) => { shot = Vec2.mul(Vec2.sub(w#anchor, pullBack(w#anchor, p#at)), 10.0) | w }
        case _ => w
    }

    pub def pullBack(anchor: Vec2.Vec2, at: Vec2.Vec2): Vec2.Vec2 =
        Vec2.add(anchor, Vec2.limitLength(Vec2.sub(at, anchor), 120.0))
}

// カード
mod PointerExampleCards {

    pub type alias World = {
        ptr = Pointer.State, selected = Option[Ui.Key], held = Option[Ui.Key], played = List[Ui.Key], tilt = Spring.State
    }

    pub def newWorld(): World =
        { ptr = Pointer.empty(), selected = None, held = None, played = Nil, tilt = { value = 0.0, velocity = 0.0 } }

    pub def onGesture(w: World, g: Pointer.Gesture): World = match g {
        case Pointer.Gesture.Tap(p) => { selected = p#startKey | w }
        case Pointer.Gesture.DragStart(p) => { held = p#startKey | w }
        case Pointer.Gesture.DragEnd(p) =>
            if (p#overKey == Some(Ui.Key.Name("field"))) play(w) else { held = None | w }
        case Pointer.Gesture.Cancel(_) => { held = None | w }
        case _ => w
    }

    def play(w: World): World = { held = None, played = List.append(Option.toList(w#held), w#played) | w }

    pub def move(dt: Float64, w: World): World =
        let speed = Option.map(p -> p#velocity#x, Pointer.pressOf(w#ptr)) |> Option.getWithDefault(0.0);
        // 4000.0 はゲームの値（傾きの強さ）
        { tilt = Spring.step(Spring.critical(0.05), dt, speed / 4000.0, w#tilt) | w }
}
