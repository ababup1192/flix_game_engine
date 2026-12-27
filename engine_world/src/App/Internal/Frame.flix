// App.Internal.Frame — 1 フレームの入力（Frame）を組む純粋な部品: カーソルの位置と動いた量・固定刻みの回数・押した瞬間の持ち越し。
// ゲームからは呼ばない（App の中身。ゲームの src・test で App.Internal. を書くと lint が止める）。
pub mod App.Internal.Frame {
    /// Frame#cursor に置く位置: キャプチャしている間（applied = Some(true)）は前の位置 prev のまま止め、ほかは読んだ位置 raw。
    /// キャプチャ中の GLFW の位置は窓の外へ流れていく仮の値なので、UI のホバーと mouseMoved に渡さない。
    pub def heldCursor(applied: Option[Bool], prev: Option[Vec2.Vec2], raw: Vec2.Vec2): Vec2.Vec2 =
        if (applied == Some(true)) Option.getWithDefault(raw, prev) else raw

    /// 前の位置 prev から今の位置 cursor へ動いた量（前の位置が無ければ 0）。
    pub def cursorDelta(prev: Option[Vec2.Vec2], cursor: Vec2.Vec2): Vec2.Vec2 =
        prev |> Option.map(p -> Vec2.sub(cursor, p)) |> Option.getWithDefault(Vec2.zero())

    /// withFixedStep の accumulator。持ち越し carry と実フレームの経過秒 realDt を足し、
    /// fixedDt の倍数だけサブステップ回数を出し、端数を次フレームへの持ち越しとして返す。
    /// 回数は 5 を上限にクランプする（暴走防止）。上限に達したフレームは処理落ちの貯金を
    /// 素通しさせず切り捨てる（carry を 0 にする）— そうしないと処理落ちが翌フレーム以降に
    /// 尾を引き、追いつこうとしてさらに重くなる悪循環になる。
    pub def fixedSteps(carry: Float64, realDt: Float64, fixedDt: Float64): (Int32, Float64) =
        let total = carry + realDt;
        let rawSteps = Float64.floor(total / fixedDt);
        if (rawSteps > 5.0)
            (5, 0.0)
        else
            (Float64.tryToInt32(rawSteps) |> Option.getWithDefault(0), total - rawSteps * fixedDt)

    /// withFixedStep の 2 サブステップ目以降に渡す Frame: エッジ 6 種（justPressed /
    /// mouseClicked / mouseClickedButtons / mouseMoved / wheel / mouseDelta）だけを「今フレームでは既に消費済み」に潰す。
    /// down / mouseDown のような押しっぱなし状態はそのまま残すので、複数サブステップに
    /// またがっても連続入力（移動など）は各回とも効く。
    pub def suppressEdges(frame: App.Frame): App.Frame =
        withEdges(noPending(), frame)

    /// 未消費エッジなし。
    pub def noPending(): App.PendingEdges =
        { justPressed = Set.empty(), mouseClicked = false, mouseClickedButtons = Set.empty(), mouseMoved = false, wheel = 0.0, mouseDelta = Vec2.zero() }

    /// バッファしたエッジを今フレームの Frame へ合流させる: justPressed は和集合・
    /// クリックと移動は「どちらかで起きた」・wheel と mouseDelta は量なので加算。
    /// held 系（down / mouseDown / cursor / dt）は今フレームの値をそのまま使う。
    pub def mergeEdges(pending: App.PendingEdges, frame: App.Frame): App.Frame =
        withEdges(addEdges(pending, pendingOf(frame)), frame)

    /// 2 つのエッジを 1 つに: 押した瞬間とクリックしたボタンは和集合・クリックと移動は「どちらかで起きた」・wheel と mouseDelta は量なので足す。
    def addEdges(a: App.PendingEdges, b: App.PendingEdges): App.PendingEdges =
        { justPressed = Set.union(a#justPressed, b#justPressed),
          mouseClicked = a#mouseClicked or b#mouseClicked,
          mouseClickedButtons = Set.union(a#mouseClickedButtons, b#mouseClickedButtons),
          mouseMoved = a#mouseMoved or b#mouseMoved,
          wheel = a#wheel + b#wheel,
          mouseDelta = Vec2.add(a#mouseDelta, b#mouseDelta) }

    /// frame のエッジの欄を edges で置き換える（held 系はそのまま）。エッジの種類は PendingEdges の欄と同じ並び。
    def withEdges(edges: App.PendingEdges, frame: App.Frame): App.Frame =
        { justPressed = edges#justPressed, mouseClicked = edges#mouseClicked,
          mouseClickedButtons = edges#mouseClickedButtons, mouseMoved = edges#mouseMoved,
          wheel = edges#wheel, mouseDelta = edges#mouseDelta | frame }

    /// Frame からエッジ 6 種を抜き出してバッファの形にする（0 ステップのフレームの持ち越し用）。
    pub def pendingOf(frame: App.Frame): App.PendingEdges =
        { justPressed = frame#justPressed, mouseClicked = frame#mouseClicked,
          mouseClickedButtons = frame#mouseClickedButtons,
          mouseMoved = frame#mouseMoved, wheel = frame#wheel, mouseDelta = frame#mouseDelta }

    /// システムの列を追加順（左から右）に World へ畳み込む。
    pub def applySystems(frame: App.Frame, systems: List[(App.Frame, w) -> w \ ef], world: w): w \ ef =
        List.foldLeft((acc, sys) -> sys(frame, acc), world, systems)

    /// App.advanceFrame の中身。
    // WhyNot: SimFields を record の形で開かない・系と Frame の列を List のまま畳まない — advance は w と ef に多相で、
    //   12 欄の SimFields と App.Frame の record の型の木が式ごとに Monomorph で作り直される。読むのも畳むのも下の小さな def に閉じる。
    pub def advance(app: App.App[w, ef], frame: App.Frame, state: App.StepState, world: w): (w, App.StepState) \ ef =
        let fixedStep = fixedStepOf(app);
        // 画面の UI は系より先に読む（押した結果を同じコマの系が見る）。固定刻みの回数に依らず実フレームに 1 回。
        let (touched, session, unused) = uiStep(app, frame, state, world);
        let (subFrames, stepped) = subFramesOf(fixedStep, unused, state);
        let next = withUiSession(timed(stepped, session), stepped);
        let ticked = App.tickClocks(app, dtOf(frame), touched);
        let advanced = runSystems(systemsOf(app), subFrames, ticked);
        match fixedStep {
            case None => (advanced, next)
            case Some(fixedDt) =>
                // 物理は系の後に、遊びの時計で貯めた別の貯めで回す（系が 0 回のコマでも物理は進みうる・ポーズの間は進まない）。
                let (physical, physicsCarry) = App.Internal.Physics.advance(app, fixedDt, physicsCarryOf(state), advanced);
                (physical, withPhysicsCarry(physicsCarry, next))
        }

    def uiStep(app: App.App[w, ef], frame: App.Frame, state: App.StepState, world: w):
            (w, UiHost.UiSession, App.Frame) \ ef =
        match uiTurn(app, frame, state, world) {
            case None => (world, sessionOf(state), frame)
            case Some((turn, filtered)) => ((turn#apply)(), turn#session, filtered)
        }

    def uiTurn(app: App.App[w, ef], frame: App.Frame, state: App.StepState, world: w): Option[(UiHost.Turn[w, ef], App.Frame)] \ ef =
        let look = App.Internal.RecFields.lookOf(App.rec(app));
        match look#ui {
            case None => None
            case Some(UiHost.Screen.Screen(screen)) =>
                let turn = (screen#input)(UiHost.themeOf(look#uiTheme, screen, world), uiInputOf(frame), sessionOf(state), world);
                Some((turn, consumed(turn#usedKeys, turn#isClickUsed, { uiUnderCursor = turn#under | frame })))
        }

    // WhyNot: uiTurn の中で record を組まない — w と ef に多相な def の中では record の型が特殊化ごとに作り直される。
    def uiInputOf(frame: App.Frame): UiHost.Input =
        { cursor = frame#cursor, down = frame#down, justPressed = frame#justPressed, mouseButtons = frame#mouseButtons,
          mouseClickedButtons = frame#mouseClickedButtons, mouseClicked = frame#mouseClicked, mouseMoved = frame#mouseMoved,
          viewport = frame#viewport, sizeClass = frame#sizeClass }

    /// UI が使ったキーの押下とクリックを抜いた frame（押しっぱなしの down は残す）。
    def consumed(keys: List[GameEngine.Key], isClickUsed: Bool, frame: App.Frame): App.Frame =
        if (List.isEmpty(keys) and not isClickUsed) frame
        else {
            let pressed = List.foldLeft((acc, k) -> Set.remove(k, acc), frame#justPressed, keys);
            if (not isClickUsed) { justPressed = pressed | frame }
            else { justPressed = pressed, mouseClicked = false,
                   mouseClickedButtons = frame#mouseClickedButtons
                       |> Set.remove(GameEngine.MouseButton.Left) |> Set.remove(GameEngine.MouseButton.Right) | frame }
        }

    /// World を進める前に、UI が取る入力を抜いた frame（終了の判定はこれを読む）。
    pub def uiFiltered(app: App.App[w, ef], frame: App.Frame, state: App.StepState, world: w): App.Frame \ ef =
        match uiTurn(app, frame, state, world) {
            case None => frame
            case Some((_, filtered)) => filtered
        }

    /// withUi の画面の、鍵の部品の中心（画面が無ければ None・部品が無ければ Some(Err(いま並んでいる鍵))）。
    pub def uiCenterOf(app: App.App[w, ef], design: Vec2.Vec2, key: Ui.Key, state: App.StepState, world: w): Option[Result[List[Ui.Key], Vec2.Vec2]] \ ef =
        let look = App.Internal.RecFields.lookOf(App.rec(app));
        match look#ui {
            case None => None
            case Some(UiHost.Screen.Screen(screen)) =>
                Some((screen#centerOf)(UiHost.themeOf(look#uiTheme, screen, world), design, sessionOf(state), world, key))
        }

    def sessionOf(state: App.StepState): UiHost.UiSession = state#ui

    def withUiSession(session: UiHost.UiSession, state: App.StepState): App.StepState = { ui = session | state }

    /// 続けて描くコマの時刻を置く（UI の動きはこの時刻で進む）。
    def timed(state: App.StepState, session: UiHost.UiSession): UiHost.UiSession =
        { time = Some(Clock.secondsOf(Clock.nowOf(state#real))) | session }

    def fixedStepOf(app: App.App[w, ef]): Option[Float64] = App.Internal.RecFields.simOf(App.rec(app))#fixedStep

    def systemsOf(app: App.App[w, ef]): App.Internal.RecFields.SystemsOf[w, ef] = App.Internal.RecFields.simOf(App.rec(app))#updateSystems

    /// 系の列を、サブステップの Frame ごとに順に World へ畳み込む。
    def runSystems(systems: App.Internal.RecFields.SystemsOf[w, ef], subFrames: SubFrames, world: w): w \ ef =
        let App.Internal.RecFields.SystemsOf.SystemsOf(list) = systems;
        let SubFrames.SubFrames(frames) = subFrames;
        List.foldLeft((acc, subFrame) -> applySystems(subFrame, list, acc), world, frames)

    def dtOf(frame: App.Frame): Float64 = frame#dt

    def physicsCarryOf(state: App.StepState): Int64 = state#physicsCarry

    def withPhysicsCarry(carry: Int64, state: App.StepState): App.StepState = { physicsCarry = carry | state }

    /// 系へ順に渡す Frame の列。
    enum SubFrames(List[App.Frame])

    /// advance の w に依らない所: 系へ順に渡す Frame の列（実時間を置いた物・固定刻みなら回数だけ）と、次の状態（physicsCarry は state のまま）。
    // WhyNot: advance の中で組まない — advance は w に多相で、App.Frame の record の式が w ごとに Monomorph で作り直される。
    def subFramesOf(fixedStep: Option[Float64], frame: App.Frame, state: App.StepState): (SubFrames, App.StepState) =
        let real = Clock.advance(Clock.paceOf(Clock.Run.Running), frame#dt, state#real);
        let stamped = { realNow = Clock.nowOf(real) | frame };
        match fixedStep {
            case None => (SubFrames.SubFrames(stamped :: Nil), { real = real | state })
            case Some(fixedDt) =>
                let (steps, nextCarry) = fixedSteps(state#carry, frame#dt, fixedDt);
                let merged = mergeEdges(state#pending, stamped);
                let firstFrame = { dt = fixedDt | merged };
                let laterFrame = suppressEdges(firstFrame);
                let subFrames = List.range(0, steps) |> List.map(i -> if (i == 0) firstFrame else laterFrame);
                let pending = if (steps == 0) pendingOf(merged) else noPending();
                (SubFrames.SubFrames(subFrames), { carry = nextCarry, pending = pending, real = real, physicsCarry = state#physicsCarry, ui = state#ui })
        }

    /// 左ボタンだけの集合（押していなければ空）。fromInput が mouseDown・mouseClicked から mouseButtons・mouseClickedButtons を組む。
    def leftOnly(on: Bool): Set[GameEngine.MouseButton] =
        if (on) Set#{GameEngine.MouseButton.Left} else Set.empty()

    /// App.frameOf の中身（読み方はそちら）。
    pub def fromInput(prev: {prev = Set[GameEngine.Key]},
                    current: {current = Set[GameEngine.Key]}, dt: Float64,
                    viewport: Vec2.Vec2,
                    cursor: {prevCursor = Option[Vec2.Vec2], cursor = Vec2.Vec2},
                    mouse: {prevDown = Bool, down = Bool, wheel = Float64}): App.Frame =
        { down = current#current,
          justPressed = Set.difference(current#current, prev#prev),
          dt = dt,
          viewport = viewport,
          cursor = cursor#cursor,
          mouseDown = mouse#down,
          mouseClicked = mouse#down and not mouse#prevDown,
          mouseButtons = leftOnly(mouse#down),
          mouseClickedButtons = leftOnly(mouse#down and not mouse#prevDown),
          mouseMoved = Option.exists(p -> p#x != cursor#cursor#x or p#y != cursor#cursor#y, cursor#prevCursor),
          uiUnderCursor = Nil,
          wheel = mouse#wheel,
          realNow = Clock.zero(),
          padTouched = false,
          padKind = GamepadMap.PadKind.Unknown,
          leftStick = Vec2.zero(),
          rightStick = Vec2.zero(),
          mouseDelta = cursorDelta(cursor#prevCursor, cursor#cursor),
          windowFocused = true,
          sizeClass = Display.SizeClass.Large,
          wallTimeMillis = 0i64,
          diagnostics = None }
}
