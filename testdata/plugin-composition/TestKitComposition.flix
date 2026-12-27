mod TestKitComposition {
    use Plugin.{NovelStage, SceneFocus, TacticalRpgKit, ActionHistory}
    use fge::{Clock, Yarn}

    @Test
    def menuCapturesInputWithoutReplacingDialogueCamera(): Unit \ Assert =
        let tree = "{'version':2,'files':['talk.yarn'],'variables':[],'nodes':["
            + "{'title':'Start','file':'talk.yarn','line':1,'headers':[],'body':["
            + "{'kind':'line','line':2,'speaker':'Guide','text':'Stop!'}]}]}";
        let program = Yarn.fromJson(String.replace(src = "'", dst = "\"", tree)) |> Option.getWithDefault(Yarn.empty());
        let now: Clock.Time[Unit] = Clock.zero();
        let stage = NovelStageExample.start(program, "Start", now, 2);
        let (input, camera) = SceneFocusExample.modes(true, NovelStage.isActive(stage), false);
        let paused = match input { case SceneFocusExample.Mode.Menu => true case _ => false };
        let portrait = match camera { case SceneFocusExample.Mode.Talk => true case _ => false };
        let game: Clock.Clock[Unit] = Clock.start();
        let ui: Clock.Clock[Unit] = Clock.start();
        let gameDt = Clock.dtOf(Clock.advance(SceneFocus.pace(paused), 0.25, game));
        let uiDt = Clock.dtOf(Clock.advance(SceneFocus.pace(false), 0.25, ui));
        Assert.assertEq(expected = (true, 0.0, 0.25), (portrait, gameDt, uiDt))

    @Test
    def encounterRunsOnceAfterUnlock(): Unit \ Assert =
        let room = Vector.get(0, RoguelikeKitExample.rooms((_, _) -> 0));
        let inside = RoguelikeKitExample.isFloor(room, room#centerX, room#centerY);
        let attack = TacticalRpgKit.forecast(5, 5, 80, 3);
        let act = (busy, hp) -> match SceneFocusExample.modes(false, false, busy) {
            case (SceneFocusExample.Mode.Play, _) if inside => hp - attack#damage
            case _ => hp
        };
        let frozen = act(true, 5);
        let after = act(false, frozen);
        let rewind = ActionHistory.undo(0, ActionHistory.push(2, frozen, Nil));
        Assert.assertEq(expected = (5, 0, Some((5, Nil))), (frozen, after, rewind))

    @Test
    def puzzleCanUndoWithoutACombatUnit(): Unit \ Assert =
        let board = List#{1, 0, 2};
        Assert.assertEq(expected = Some((board, Nil)), ActionHistory.undo(0, ActionHistoryExample.record(board, Nil)))

    @Test
    def earnedScoreFreezesButProgressResumes(): Unit \ Assert =
        let gained = StatGrowthExample.improvements(_ -> 40);
        let during = PresentationKitExample.score(11);
        let atImpact = PresentationKitExample.score(10);
        let done = PresentationKitExample.score(36);
        Assert.assertEq(expected = (List#{0, 1}, 50i64, 50i64, 90i64), (gained, atImpact, during, done))
}
