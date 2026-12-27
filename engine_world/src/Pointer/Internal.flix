// Pointer.step の本体。Frame を直接は読まない。

pub mod Pointer.Internal {

    /// step が Frame から読む欄。under = 指の下の部品の鍵（手前から奥）。
    pub type alias Input = {
        cursor = Vec2.Vec2,
        viewport = Vec2.Vec2,
        down = Set[GameEngine.MouseButton],
        clicked = Set[GameEngine.MouseButton],
        focused = Bool,
        dt = Float64,
        now = Clock.Time[Clock.Real],
        under = List[Ui.Key]
    }

    /// Pointer.step の本体。
    pub def advance(cfg: Pointer.Settings, input: Input, s: Pointer.State): (Pointer.State, List[Pointer.Gesture]) =
        let Pointer.StateValue.StateValue(prev) = s;
        let (kept, canceled) = cancelStep(input, prev#lastAt, prev#track);
        let (held, ended) = releaseStep(cfg, input, kept);
        let (track, started) = match held {
            case Some(t) =>
                let (next, moved) = holdStep(cfg, input, t);
                (Some(next), moved)
            case None => pressStep(cfg, input)
        };
        (Pointer.StateValue.StateValue({ lastAt = Some(input#now), track = track }),
         List.append(canceled, List.append(ended, started)))

    // WhyNot: コマの経過を引かずに空きを測らない — 重いコマ 1 つで押しが取り消される。
    def cancelStep(input: Input, lastAt: Option[Clock.Time[Clock.Real]], track: Option[Pointer.Track]):
            (Option[Pointer.Track], List[Pointer.Gesture]) =
        let isStale = Option.exists(at -> Clock.since(at, input#now) - input#dt > 0.25, lastAt);
        match track {
            case Some(t) if not input#focused or isStale => (None, Pointer.Gesture.Cancel(t#press) :: Nil)
            case _ => (track, Nil)
        }

    def releaseStep(cfg: Pointer.Settings, input: Input, track: Option[Pointer.Track]):
            (Option[Pointer.Track], List[Pointer.Gesture]) =
        match track {
            // WhyNot: 今のカーソルで閉じない — 押し直しのコマのカーソルは新しい押しの場所。
            case Some(t) if Set.memberOf(t#press#button, input#clicked) => (None, finish(cfg, input, t))
            case Some(t) if not Set.memberOf(t#press#button, input#down) => (None, release(cfg, input, t))
            case _ => (track, Nil)
        }

    def pressStep(cfg: Pointer.Settings, input: Input): (Option[Pointer.Track], List[Pointer.Gesture]) =
        // WhyNot: 押していないコマで交わりを作らない — 毎コマ空の Set を作るだけになる。
        let hit = if (Set.isEmpty(input#clicked)) None else List.head(Set.toList(Set.intersection(cfg#buttons, input#clicked)));
        match hit {
            case None => (None, Nil)
            case Some(button) =>
                let startKey = List.head(input#under);
                let press = {
                    button = button, start = input#cursor, at = input#cursor, delta = Vec2.zero(),
                    velocity = Vec2.zero(), seconds = 0.0, swipe = None, startKey = startKey,
                    overKey = overKeyOf(startKey, input#under)
                };
                let track = { press = press, phase = Pointer.Phase.Waiting, samples = Nil };
                let down = Pointer.Gesture.Down(press);
                if (Set.memberOf(button, input#down)) (Some(track), down :: Nil)
                else (None, down :: finish(cfg, input, track))
        }

    def holdStep(cfg: Pointer.Settings, input: Input, track: Pointer.Track): (Pointer.Track, List[Pointer.Gesture]) =
        let moved = sampled(input, Vec2.sub(input#cursor, track#press#at), track);
        let (next, drags) = dragStep(cfg, input, moved);
        match next#phase {
            // WhyNot: 秒をそのまま比べない — 1/60 を 30 回足すと 0.5 にわずかに届かない。
            case Pointer.Phase.Waiting if next#press#seconds >= cfg#longPressSeconds - 0.000001 =>
                ({ phase = Pointer.Phase.LongPressed | next }, Pointer.Gesture.LongPress(next#press) :: Nil)
            case _ => (next, drags)
        }

    def release(cfg: Pointer.Settings, input: Input, track: Pointer.Track): List[Pointer.Gesture] =
        let delta = Vec2.sub(input#cursor, track#press#at);
        // WhyNot: 動きの無い離しのコマを速さに数えない — 台本の drag は最後の点で離すので、コマの速さで離した速さが変わる。
        let moved =
            if (isZero(delta)) { press = { delta = delta, seconds = track#press#seconds + input#dt,
                                           overKey = overKeyOf(track#press#startKey, input#under) | track#press } | track }
            else sampled(input, delta, track);
        let (next, drags) = dragStep(cfg, input, moved);
        List.append(drags, finish(cfg, input, next))

    def finish(cfg: Pointer.Settings, input: Input, track: Pointer.Track): List[Pointer.Gesture] =
        match track#phase {
            case Pointer.Phase.Waiting => Pointer.Gesture.Tap(track#press) :: Nil
            case Pointer.Phase.LongPressed => Nil
            case Pointer.Phase.Dragging =>
                let swipe = swipeFrom(cfg#swipeSpeed * input#viewport#y, track#press#velocity);
                Pointer.Gesture.DragEnd({ swipe = swipe | track#press }) :: Nil
        }

    def sampled(input: Input, delta: Vec2.Vec2, track: Pointer.Track): Pointer.Track =
        let samples = recentFrom(0.0, { delta = delta, dt = input#dt } :: track#samples);
        let press = {
            at = input#cursor, delta = delta, velocity = velocityFrom(8.0 * input#viewport#y, samples),
            seconds = track#press#seconds + input#dt,
            overKey = overKeyOf(track#press#startKey, input#under)
            | track#press
        };
        { press = press, samples = samples | track }

    def dragStep(cfg: Pointer.Settings, input: Input, track: Pointer.Track): (Pointer.Track, List[Pointer.Gesture]) =
        let press = track#press;
        match track#phase {
            case Pointer.Phase.Dragging =>
                (track, if (isZero(press#delta)) Nil else Pointer.Gesture.Drag(press) :: Nil)
            case _ if Vec2.distanceTo(press#start, press#at) >= cfg#dragDistance * input#viewport#y =>
                let whole = { delta = Vec2.sub(press#at, press#start) | press };
                ({ press = whole, phase = Pointer.Phase.Dragging | track },
                 Pointer.Gesture.DragStart(whole) :: Pointer.Gesture.Drag(whole) :: Nil)
            case _ => (track, Nil)
        }

    def recentFrom(age: Float64, samples: List[Pointer.Sample]): List[Pointer.Sample] =
        match samples {
            // WhyNot: 0.1 ちょうどと比べない — 30fps の 3 コマぶんの和は 0.1 にわずかに届かず、1 コマ多く残る。
            case sample :: rest if age < 0.099999 => sample :: recentFrom(age + sample#dt, rest)
            case _ => Nil
        }

    def velocityFrom(maxSpeed: Float64, samples: List[Pointer.Sample]): Vec2.Vec2 =
        let (moved, seconds) = List.foldLeft(
            (sum, sample) -> (Vec2.add(fst(sum), sample#delta), snd(sum) + sample#dt), (Vec2.zero(), 0.0), samples);
        if (seconds > 0.0) Vec2.limitLength(Vec2.div(moved, seconds), maxSpeed) else Vec2.zero()

    def swipeFrom(minSpeed: Float64, velocity: Vec2.Vec2): Option[Dir4.Dir4] =
        if (Vec2.length(velocity) < minSpeed) None
        else if (Float64.abs(velocity#x) >= Float64.abs(velocity#y))
            Some(if (velocity#x < 0.0) Dir4.Dir4.Left else Dir4.Dir4.Right)
        else Some(if (velocity#y < 0.0) Dir4.Dir4.Up else Dir4.Dir4.Down)

    def overKeyOf(startKey: Option[Ui.Key], under: List[Ui.Key]): Option[Ui.Key] =
        List.find(key -> Some(key) != startKey, under)

    def isZero(v: Vec2.Vec2): Bool = v#x == 0.0 and v#y == 0.0
}
