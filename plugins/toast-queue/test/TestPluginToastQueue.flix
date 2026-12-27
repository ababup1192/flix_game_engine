mod TestPluginToastQueue {
    use Plugin.ToastQueue
    use fge::{App, Clock, GameEngine}

    pub enum Tag

    def at(seconds: Float64): Clock.Time[Tag] = Clock.after(seconds, Clock.zero())

    def got(key: String): ToastQueue.Toast[String] = ToastQueue.toast(key, key)

    def shown(now: Float64, q: ToastQueue.Queue[String, Tag]): List[(Int32, String, Int32)] =
        ToastQueue.entries(at(now), q) |> List.map(e -> (e#id, e#key, e#count))

    @Test
    def theSameKeyStacksAndRestartsItsLife(): Unit \ Assert =
        let q = ToastQueue.empty("loot")
            |> ToastQueue.push(at(0.0), got("a"))
            |> ToastQueue.push(at(2.0), got("a"));
        Assert.assertEq(expected = ((0, "a", 2) :: Nil, Nil), (shown(4.0, q), shown(5.0, q)))

    @Test
    def overTheLimitTheOldestLeavesButStickyStays(): Unit \ Assert =
        let q = ToastQueue.empty("loot") |> ToastQueue.withVisible(2)
            |> ToastQueue.push(at(0.0), got("a") |> ToastQueue.withSticky)
            |> ToastQueue.push(at(0.0), got("b"))
            |> ToastQueue.push(at(0.0), got("c"));
        let full = ToastQueue.empty("loot") |> ToastQueue.withVisible(1)
            |> ToastQueue.push(at(0.0), got("a") |> ToastQueue.withSticky)
            |> ToastQueue.push(at(0.0), got("b") |> ToastQueue.withSticky);
        Assert.assertEq(expected = ((0, "a", 1) :: (2, "c", 1) :: Nil, (0, "a", 1) :: (1, "b", 1) :: Nil),
            (shown(1.0, q), shown(1.0, full)))

    def advanced(mode: Clock.Run[Unit], dt: Float64, clock: Clock.Clock[Tag]): Clock.Clock[Tag] =
        Clock.advance(Clock.paceOf(mode), dt, clock)

    @Test
    def aStoppedClockKeepsTheToast(): Unit \ Assert =
        let pushed = Clock.start();
        let q = ToastQueue.empty("loot") |> ToastQueue.withSeconds(1.0) |> ToastQueue.push(Clock.nowOf(pushed), got("a"));
        let running = advanced(Clock.Run.Running, 0.5, pushed);
        let paused = advanced(Clock.Run.Paused(()), 10.0, running);
        let left = c -> ToastQueue.entries(Clock.nowOf(c), q) |> List.map(e -> e#remaining);
        Assert.assertEq(expected = (0.5 :: Nil, 0.5 :: Nil), (left(running), left(paused)))

    @Test
    def aClockThatWentBackHidesTheToast(): Unit \ Assert =
        let q = ToastQueue.empty("loot") |> ToastQueue.push(at(5.0), got("a"));
        Assert.assertEq(expected = Nil, shown(1.0, q))

    @Test
    def idsAreNotReusedAfterClear(): Unit \ Assert =
        let q = ToastQueue.empty("loot")
            |> ToastQueue.push(at(0.0), got("a"))
            |> ToastQueue.clear
            |> ToastQueue.push(at(0.0), got("a"));
        Assert.assertEq(expected = (1, "a", 1) :: Nil, shown(0.0, q))

    @Test
    def dismissRemovesOnlyThatToast(): Unit \ Assert =
        let q = ToastQueue.empty("loot")
            |> ToastQueue.push(at(0.0), got("a"))
            |> ToastQueue.push(at(0.0), got("b"))
            |> ToastQueue.dismiss(0);
        Assert.assertEq(expected = (1, "b", 1) :: Nil, shown(0.0, q))

    @Test
    def soundsRingForNewAndBumpedToasts(): Unit \ Assert =
        let ring = got("a") |> ToastQueue.withSound("se");
        let none = ToastQueue.empty("loot");
        let one = ToastQueue.push(at(0.0), ring, none);
        let two = ToastQueue.push(at(1.0), ring, one);
        let again = ToastQueue.push(at(9.0), ring, two);
        let cues = (before, after) -> ToastQueue.cuesOf({ before = before, after = after });
        // 2 種類を出した後の列から ×2 の列へ戻る = 巻き戻し。
        let ahead = ToastQueue.push(at(0.0), got("b"), one);
        Assert.assertEq(expected = ("se" :: Nil, "se" :: Nil, "se" :: Nil, Nil, Nil),
            (cues(none, one), cues(one, two), cues(two, again), cues(two, two), cues(ahead, two)))

    type alias World = { clock = Clock.Clock[Tag], toasts = ToastQueue.Queue[String, Tag] }

    def game(): App.App[World, {}] =
        let push = (key, w) -> { toasts = ToastQueue.push(Clock.nowOf(w#clock), got(key), w#toasts) | w };
        App.make({ clock = Clock.start(), toasts = ToastQueue.empty("loot") })
            |> App.addClock({ clockOf = w -> w#clock, withClock = (c, w) -> { clock = c | w },
                              paceOf = _ -> Clock.paceOf(Clock.Run.Running) })
            |> App.addSystem((frame, w) ->
                if (Set.memberOf(GameEngine.Key.Enter, frame#justPressed)) push("a", w)
                else if (Set.memberOf(GameEngine.Key.Right, frame#justPressed)) push("b", w)
                else w)

    def pressed(key: GameEngine.Key): App.Frame = { justPressed = Set#{key}, dt = 0.5 | App.emptyFrame() }

    def idle(): App.Frame = { dt = 0.5 | App.emptyFrame() }

    def play(frames: List[App.Frame], w: World): World =
        App.trace(game(), frames, w) |> List.foldLeft((_, step) -> step#after, w)

    def seen(w: World): List[(Int32, String, Int32, Float64)] =
        ToastQueue.entries(Clock.nowOf(w#clock), w#toasts) |> List.map(e -> (e#id, e#key, e#count, e#age))

    @Test
    def replayingTheRecordGivesTheSameToasts(): Unit \ Assert =
        let record = pressed(GameEngine.Key.Enter) :: idle() :: pressed(GameEngine.Key.Enter) ::
            pressed(GameEngine.Key.Right) :: idle() :: Nil;
        let start = { clock = Clock.start(), toasts = ToastQueue.empty("loot") };
        let halfway = play(List.take(3, record), start);
        let expected = (0, "a", 2, 2.0) :: (1, "b", 1, 0.5) :: Nil;
        Assert.assertEq(expected = (expected, expected),
            (seen(play(record, start)), seen(play(List.drop(3, record), halfway))))
}
