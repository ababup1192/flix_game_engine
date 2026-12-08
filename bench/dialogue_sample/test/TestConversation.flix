// Plugin.Conversation をこのゲームの World・コマンドへ繋いだ形のテスト（待ち 3 種・当て直し・入力の取り合い）。
mod TestConversation {

    use fge::{Clock, Yarn, YarnRunner}
    use Plugin.Conversation

    def res(): Res.Res \ Fs.FileRead = Controls.loadDocs()

    def run1(f: Res.Res -> a): a \ IO =run { f(res()) } with Fs.FileRead.runWithIO

    def lineOf(w: World.World): String = Conversation.view(w)#line

    def visibleOf(w: World.World): Int32 = Conversation.view(w)#visible

    def tickBy(res: Res.Res, sec: Float64, w: World.World): World.World =
        let now = Clock.after(sec, w#now);
        Conversation.tick(res#dialogue, 40.0, sec, now, World.hooks(), { now = now | w })

    def trustOf(w: World.World): Float64 =
        match YarnRunner.valueOf("$trust", w#conversation#runner) { case Some(Yarn.Value.Number(n)) => n case _ => -1.0 }

    def openNode(res: Res.Res, node: String): World.World =
        Conversation.open(res#dialogue, node, Clock.zero(), World.hooks(), World.initial())

    @Test
    def testBeatWaitHidesTheNextLineAndIgnoresTaps(): Unit \ Assert + IO =
        let w = run1(r -> { let w0 = openNode(r, "Shop"); Conversation.advance(r#dialogue, w0#now, World.hooks(), w0) });
        Assert.assertEq(expected = "", lineOf(w))

    @Test
    def testBeatWaitShowsTheLineWhenItExpires(): Unit \ Assert + IO =
        let w = run1(r -> tickBy(r, 0.6, openNode(r, "Shop")));
        Assert.assertEq(expected = "いらっしゃい。薬草が入ってますよ。", lineOf(w))

    @Test
    def testLineWaitShowsTheLineButDelaysTyping(): Unit \ Assert + IO =
        let w = run1(r -> tickBy(r, 0.2, openNode(r, "Gate")));
        Assert.assertEq(expected = (true, 0), (lineOf(w) != "", visibleOf(w)))

    @Test
    def testLineWaitStartsTypingAfterItsSeconds(): Unit \ Assert + IO =
        let w = run1(r -> tickBy(r, 0.5, tickBy(r, 0.6, openNode(r, "Gate"))));
        Assert.assertEq(expected = true, visibleOf(w) > 0)

    @Test
    def testTapEndsALineWait(): Unit \ Assert + IO =
        let w = run1(r -> { let w0 = openNode(r, "Gate"); let w1 = Conversation.advance(r#dialogue, w0#now, World.hooks(), w0); tickBy(r, 0.1, w1) });
        Assert.assertEq(expected = true, visibleOf(w) > 0)

    /// 選択肢を選んだ後、読み進めて hold（押すと明ける待ち）の手前まで進める。
    def toHold(r: Res.Res): World.World =
        let w0 = World.pickOption(r, 0, World.readOnN(r, 2, World.begin(r, World.initial())) |> World.settle(r));
        Conversation.advance(r#dialogue, w0#now, World.hooks(), World.settle(r, w0))

    @Test
    def testHoldHidesTheNextLineUntilTapped(): Unit \ Assert + IO =
        let w = run1(r -> toHold(r));
        Assert.assertEq(expected = "", lineOf(w))

    @Test
    def testTapEndsAHold(): Unit \ Assert + IO =
        let w = run1(r -> { let w0 = toHold(r); Conversation.advance(r#dialogue, w0#now, World.hooks(), w0) });
        Assert.assertEq(expected = "日が暮れてきたの。", lineOf(w))

    @Test
    def testRollbackOverAChoiceUndoesItsVariable(): Unit \ Assert + IO =
        let w = run1(r -> {
            let w0 = World.readOnN(r, 2, World.begin(r, World.initial())) |> World.settle(r);
            let w1 = World.readOnN(r, 1, World.pickOption(r, 0, w0));
            World.rollback(r, World.rollback(r, w1))
        });
        Assert.assertEq(expected = (0.0, "日が落ちる前に、井戸の水を汲んでおいてくれんか。"), (trustOf(w), lineOf(w)))

    @Test
    def testRollbackRestoresTheStageOfThatLine(): Unit \ Assert + IO =
        let w = run1(r -> {
            let w0 = World.readOnN(r, 2, World.begin(r, World.initial())) |> World.settle(r);
            let w1 = World.readOnN(r, 1, World.pickOption(r, 0, w0));
            World.rollback(r, w1)
        });
        Assert.assertEq(expected = ("meadow", "elder" :: Nil), (w#fx#bg, w#cast))

    @Test
    def testRollbackReplaysCommandsWithoutShaking(): Unit \ Assert + IO =
        let w = run1(r -> {
            let w0 = World.readOnN(r, 2, World.begin(r, World.initial())) |> World.settle(r);
            World.rollback(r, World.readOnN(r, 1, World.pickOption(r, 0, w0)))
        });
        Assert.assertEq(expected = 0.0, w#fx#trauma)

    @Test
    def testConfirmOnALineIsTaken(): Unit \ Assert + IO =
        let (_, consumed) = run1(r -> {
            let w0 = World.begin(r, World.initial());
            Conversation.interact(r#dialogue, w0#now, World.hooks(), { key = Conversation.Key.Confirm, pick = None, point = None }, w0)
        });
        Assert.assertEq(expected = Conversation.Consumed.Taken, consumed)
}
