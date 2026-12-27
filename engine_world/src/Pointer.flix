// Pointer — マウスや 1 本指の押下を、叩く・長押し・引く・払う・取り消しの列にする。
// World に State を置き、毎コマ step を 1 回呼ぶ。

pub mod Pointer {

    /// 押下の追跡の状態。World に置く。
    pub type alias State = StateValue

    enum StateValue {
        case StateValue({ lastAt = Option[Clock.Time[Clock.Real]], track = Option[Track] })
    }

    type alias Track = {
        press = Press,
        phase = Phase,
        // WhyNot: 位置と時刻で持たない — 速さは「終わったコマの動き ÷ その秒」で、コマの切れ目のまま足す。
        samples = List[Sample]
    }

    type alias Sample = { delta = Vec2.Vec2, dt = Float64 }

    enum Phase {
        case Waiting
        case LongPressed
        case Dragging
    }

    /// 押し 1 回ぶんの今の値。座標は design px。
    /// button = 押したボタン / start = 押した点 / at = 今の点 /
    /// delta = このコマの動き（DragStart のコマは押した点からの全部） /
    /// velocity = 直近 0.1 秒の速さ（px/秒。上限は画面の高さ 8 個分/秒） / seconds = 押してからの秒 /
    /// swipe = 払った向き（DragEnd の時だけ Some になりうる） /
    /// startKey = 押したコマに指の下の一番手前だった部品（離すまで変わらない） /
    /// overKey = 今の指の下の部品（startKey の部品は含まない）
    pub type alias Press = {
        button = GameEngine.MouseButton,
        start = Vec2.Vec2,
        at = Vec2.Vec2,
        delta = Vec2.Vec2,
        velocity = Vec2.Vec2,
        seconds = Float64,
        swipe = Option[Dir4.Dir4],
        startKey = Option[Ui.Key],
        overKey = Option[Ui.Key]
    }

    /// step が出す出来事。
    pub enum Gesture {
        case Down(Press)
        case Tap(Press)
        case LongPress(Press)
        case DragStart(Press)
        case Drag(Press)
        case DragEnd(Press)
        case Cancel(Press)
    }

    /// buttons = 追うボタン / dragDistance = 引き始める距離（画面の高さに対する割合） /
    /// longPressSeconds = 長押しになる秒 / swipeSpeed = 払いになる離した速さ（画面の高さに対する割合 / 秒）
    pub type alias Settings = {
        buttons = Set[GameEngine.MouseButton],
        dragDistance = Float64,
        longPressSeconds = Float64,
        swipeSpeed = Float64
    }

    /// 何も押していない状態。押したままここへ戻すと、次に押し直すまで何も始まらない。
    pub def empty(): State = StateValue.StateValue({ lastAt = None, track = None })

    /// 左ボタンだけ・引き始め 0.014・長押し 0.5 秒・払い 0.8。
    pub def defaults(): Settings = {
        buttons = Set#{GameEngine.MouseButton.Left},
        dragDistance = 0.014,
        longPressSeconds = 0.5,
        swipeSpeed = 0.8
    }

    /// 1 コマ進めて、次の状態とこのコマの出来事（起きた順）を返す。
    pub def step(cfg: Settings, f: App.Frame, s: State): (State, List[Gesture]) =
        Pointer.Internal.advance(cfg, {
            cursor = f#cursor, viewport = f#viewport, down = f#mouseButtons, clicked = f#mouseClickedButtons,
            focused = f#windowFocused, dt = f#dt, now = f#realNow, under = f#uiUnderCursor
        }, s)

    /// 押している間の今の値。押していなければ None。
    pub def pressOf(s: State): Option[Press] =
        let StateValue.StateValue(state) = s;
        Option.map(t -> t#press, state#track)
}
