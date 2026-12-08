// Plugin.Backlog・Plugin.SaveSlots をこのゲームの World・コマンドへ繋いだ形のテスト（履歴・オート・クイック・ロードで舞台が戻る事）。
mod TestSaves {

    use fge::Clock
    use Plugin.Backlog
    use Plugin.Conversation
    use Plugin.SaveSlots

    def res(): Res.Res \ Fs.FileRead = Controls.loadDocs()

    def run1(f: Res.Res -> a): a \ IO = run { f(res()) } with Fs.FileRead.runWithIO

    def lineOf(w: World.World): String = Conversation.view(w)#line

    def started(r: Res.Res): World.World = World.begin(r, World.initial()) |> World.settle(r)

    @Test
    def testEnteringTheFirstNodeAutosaves(): Unit \ Assert + IO =
        let w = run1(r -> started(r));
        Assert.assertEq(expected = true, Option.nonEmpty(SaveSlots.entryAt(SaveSlots.autoSlot(), w)))

    @Test
    def testAutosaveHoldsTheFirstLineOfTheNode(): Unit \ Assert + IO =
        let w = run1(r -> World.readOnN(r, 1, started(r)));
        Assert.assertEq(expected = Some("おお、旅の人か。この村へよく来なさった。"),
                        SaveSlots.entryAt(SaveSlots.autoSlot(), w) |> Option.map(e -> e#excerpt))

    @Test
    def testQuickLoadReturnsToTheSavedLineAndStage(): Unit \ Assert + IO =
        let (before, after) = run1(r -> {
            let w0 = World.readOnN(r, 1, started(r));
            let saved = World.quickSave(w0);
            let w1 = World.readOnN(r, 4, saved);
            (w0, World.loadFrom(r, SaveSlots.quickSlot(), w1))
        });
        Assert.assertEq(expected = (lineOf(before), before#fx#bg, before#cast), (lineOf(after), after#fx#bg, after#cast))

    @Test
    def testLoadingRestartsTheBacklogAtTheLoadedLine(): Unit \ Assert + IO =
        let w = run1(r -> {
            let saved = World.quickSave(World.readOnN(r, 1, started(r)));
            World.loadFrom(r, SaveSlots.quickSlot(), World.readOnN(r, 3, saved))
        });
        Assert.assertEq(expected = lineOf(w) :: Nil, List.map(i -> i#text, Backlog.view(w)))

    @Test
    def testTheBacklogKeepsTheChosenOption(): Unit \ Assert + IO =
        let w = run1(r -> World.pickOption(r, 0, World.readOnN(r, 2, started(r))));
        Assert.assertEq(expected = true, List.exists(i -> i#text == "引き受ける", Backlog.view(w)))

    @Test
    def testLoadingAnEmptySlotChangesNothing(): Unit \ Assert + IO =
        let (before, after) = run1(r -> { let w0 = started(r); (w0, World.loadFrom(r, 3, w0)) });
        Assert.assertEq(expected = lineOf(before), lineOf(after))

    @Test
    def testALineBecomesATapeMarkerAtItsTime(): Unit \ Assert =
        let line = { speaker = "村長", text = "ようこそ", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } };
        let m = Conversation.lineMarker(1.5, line);
        Assert.assertEq(expected = (1.5, "ようこそ", "speaker:村長"), (m#at, m#label, m#ref))

    @Test
    def testAChosenOptionMarkerHasNoSpeakerRef(): Unit \ Assert =
        let line = { speaker = "", text = "x", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } };
        let m = Conversation.choiceMarker(2.0, line);
        Assert.assertEq(expected = ("", "t.yarn:3"), (m#ref, m#id))

    @Test
    def testShownOptionsBecomeTapeMarkers(): Unit \ Assert + IO =
        let w = run1(r -> World.readOnN(r, 2, started(r)));
        Assert.assertEq(expected = true, List.exists(m -> m#label == "引き受ける", Conversation.optionMarkers(3.0, w)))

    @Test
    def testMarkersFormOneTapeTrack(): Unit \ Assert =
        let line = { speaker = "p", text = "x", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } };
        let t = Conversation.track(Conversation.lineMarker(0.0, line) :: Nil);
        Assert.assertEq(expected = ("conversation", 1), (t#name, List.length(t#markers)))

    @Test
    def testASavedMarkSurvivesItsJson(): Unit \ Assert + IO =
        let w = run1(r -> World.readOnN(r, 1, started(r)));
        let back = Conversation.markOf(w) |> Option.flatMap(m -> Conversation.markFromJson(Conversation.markToJson(m)));
        Assert.assertEq(expected = true, Option.nonEmpty(back))
}
