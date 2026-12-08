// Plugin.SaveSlots の規則のテスト（ゲームの Mod と .yarn を引かない。木の JSON を手で書く・ディスクは Fs の handler で差し替える）。
mod TestPluginSaveSlots {

    use fge::{Clock, Yarn}
    use Plugin.Conversation
    use Plugin.Save
    use Plugin.SaveSlots
    use Util.Json.Json

    pub enum Story

    type alias W = { conversation = Conversation.State[Story], slots = SaveSlots.State }

    type alias Disk = Map[String, String]

    def treeText(): String =
        "{'version': 2, 'files': ['t.yarn'], 'variables': [], 'nodes': ["
        + "{'title': 'A', 'file': 't.yarn', 'line': 1, 'headers': [], 'body': ["
        + "{'kind': 'line', 'line': 3, 'speaker': 'p', 'text': 'one'},"
        + "{'kind': 'line', 'line': 5, 'speaker': 'p', 'text': 'two'},"
        + "{'kind': 'jump', 'line': 6, 'node': 'B'}]},"
        + "{'title': 'B', 'file': 't.yarn', 'line': 20, 'headers': [], 'body': ["
        + "{'kind': 'line', 'line': 22, 'speaker': 'p', 'text': 'late'}]}]}"

    def program(): Yarn.Program =
        Yarn.fromJson(String.replace(src = "'", dst = "\"", treeText())) |> Option.getWithDefault(Yarn.empty())

    def meta(stamp: String): SaveSlots.Meta = { stamp = stamp, place = "hall", extra = Json.JNull }

    /// onLine を hooks#line に繋ぐ（日時は固定の字）。
    def hooks(): Conversation.Hooks[W] =
        { command = (_, _, w) -> (w, Conversation.Wants.Nothing),
          line = (r, l, w) -> SaveSlots.onLine(_ -> meta("auto"), r, l, w),
          chose = (_, _, w) -> w,
          snapshot = _ -> Json.JNull,
          reset = (_, w) -> w }

    def world(slots: SaveSlots.State): W = { conversation = Conversation.empty(), slots = slots }

    def opened(): W = Conversation.open(program(), "A", Clock.zero(), hooks(), world(SaveSlots.empty(5, 2)))

    def next(w: W): W = Conversation.advance(program(), Clock.zero(), hooks(), Conversation.revealAll(w))

    def excerptAt(slot: Int32, w: W): String = SaveSlots.entryAt(slot, w) |> Option.map(e -> e#excerpt) |> Option.getWithDefault("-")

    def stampAt(slot: Int32, w: W): String = SaveSlots.entryAt(slot, w) |> Option.map(e -> e#stamp) |> Option.getWithDefault("-")

    @Test
    def testSavingToAnEmptySlotWritesIt(): Unit \ Assert =
        let (w, outcome) = SaveSlots.save(2, meta("m1"), opened());
        Assert.assertEq(expected = (SaveSlots.Outcome.Saved, "one"), (outcome, excerptAt(2, w)))

    @Test
    def testSavingToAFilledSlotAsksFirstAndKeepsTheOldOne(): Unit \ Assert =
        let (w1, _) = SaveSlots.save(2, meta("m1"), opened());
        let (w2, outcome) = SaveSlots.save(2, meta("m2"), w1);
        Assert.assertEq(expected = (SaveSlots.Outcome.Confirm, Some(2), "m1"), (outcome, SaveSlots.asking(w2), stampAt(2, w2)))

    @Test
    def testConfirmOverwritesTheFilledSlot(): Unit \ Assert =
        let (w1, _) = SaveSlots.save(2, meta("m1"), opened());
        let (w2, _) = SaveSlots.save(2, meta("m2"), w1);
        let w3 = SaveSlots.confirm(w2);
        Assert.assertEq(expected = ("m2", None), (stampAt(2, w3), SaveSlots.asking(w3)))

    @Test
    def testCancelKeepsTheFilledSlot(): Unit \ Assert =
        let (w1, _) = SaveSlots.save(2, meta("m1"), opened());
        let (w2, _) = SaveSlots.save(2, meta("m2"), w1);
        let w3 = SaveSlots.cancel(w2);
        Assert.assertEq(expected = ("m1", None), (stampAt(2, w3), SaveSlots.asking(w3)))

    @Test
    def testQuicksaveOverwritesWithoutAsking(): Unit \ Assert =
        let w = SaveSlots.quicksave(meta("q2"), next(SaveSlots.quicksave(meta("q1"), opened())));
        Assert.assertEq(expected = ("q2", "two"), (stampAt(SaveSlots.quickSlot(), w), excerptAt(SaveSlots.quickSlot(), w)))

    @Test
    def testEnteringANodeAutosavesOnce(): Unit \ Assert =
        Assert.assertEq(expected = ("auto", "one"), (stampAt(SaveSlots.autoSlot(), opened()), excerptAt(SaveSlots.autoSlot(), next(opened()))))

    @Test
    def testEnteringTheNextNodeAutosavesAgain(): Unit \ Assert =
        Assert.assertEq(expected = "late", excerptAt(SaveSlots.autoSlot(), next(next(opened()))))

    @Test
    def testReplayingSilentlyDoesNotAutosave(): Unit \ Assert =
        let w = SaveSlots.onLine(_ -> meta("auto"), Conversation.Replay.Silent,
                                 { speaker = "p", text = "x", parts = Nil, tags = Nil, source = { file = "t.yarn", line = 3 } },
                                 world(SaveSlots.empty(5, 2)));
        Assert.assertEq(expected = None, SaveSlots.entryAt(SaveSlots.autoSlot(), w) |> Option.map(e -> e#stamp))

    @Test
    def testPagesHoldPageSizeManualSlotsEach(): Unit \ Assert =
        let w = SaveSlots.nextPage(world(SaveSlots.empty(5, 2)));
        Assert.assertEq(expected = (3, 1, 4 :: 5 :: Nil), (SaveSlots.view(w)#pages, SaveSlots.view(w)#page, List.map(c -> c#slot, SaveSlots.view(w)#cells)))

    @Test
    def testTheLastPageHoldsTheRemainder(): Unit \ Assert =
        let w = SaveSlots.nextPage(SaveSlots.nextPage(world(SaveSlots.empty(5, 2))));
        Assert.assertEq(expected = 6 :: Nil, List.map(c -> c#slot, SaveSlots.view(w)#cells))

    @Test
    def testPagingWrapsAround(): Unit \ Assert =
        Assert.assertEq(expected = 2, SaveSlots.view(SaveSlots.prevPage(world(SaveSlots.empty(5, 2))))#page)

    @Test
    def testViewMarksFilledAndEmptyCells(): Unit \ Assert =
        let (w, _) = SaveSlots.save(2, meta("m1"), opened());
        Assert.assertEq(expected = true :: false :: Nil, List.map(c -> c#filled, SaveSlots.view(w)#cells))

    @Test
    def testAnEntrySurvivesItsJsonText(): Unit \ Assert =
        let (w, _) = SaveSlots.save(2, meta("m1"), opened());
        let text = SaveSlots.entryAt(2, w) |> Option.map(e -> Save.textOf(SaveSlots.codec(), e)) |> Option.getWithDefault("");
        let back = Save.parse(SaveSlots.codec(), text) |> Result.map(e -> (e#stamp, e#excerpt, e#mark#serial)) |> Result.getWithDefault(("", "", -1));
        Assert.assertEq(expected = ("m1", "one", Conversation.view(w)#serial), back)

    def futureText(): String = "{\"format\": \"save-slot\", \"version\": 9, \"data\": {}}"

    /// 起動の loadAll を、道 → 字の表の上で流す。
    def loadOn(disk: Disk): SaveSlots.State =
        let found = path -> Map.get(path, disk) |> Option.toOk(IoError.IoError(IoError.ErrorKind.NotFound, path));
        run SaveSlots.loadAll(SaveSlots.codec(), 5, 2) with handler Fs.FileRead {
            def read(path, k)      = k(found(path))
            def readLines(path, k) = k(found(path) |> Result.map(String.lines))
            def readBytes(path, k) = k(found(path) |> Result.map(String.toBytes))
        }

    def savedText(): String =
        let (w, _) = SaveSlots.save(3, meta("disk"), opened());
        SaveSlots.entryAt(3, w) |> Option.map(e -> Save.textOf(SaveSlots.codec(), e)) |> Option.getWithDefault("")

    @Test
    def testLoadAllReadsTheSlotsThatExist(): Unit \ Assert =
        let w = world(loadOn(Map#{"saves/slot3.json" => savedText()}));
        Assert.assertEq(expected = ("disk", "-"), (stampAt(3, w), stampAt(2, w)))

    @Test
    def testALaterVersionSlotIsNotWritten(): Unit \ Assert =
        let slots = loadOn(Map#{"saves/slot4.json" => futureText()});
        let (_, outcome) = SaveSlots.save(4, meta("m1"), { slots = slots | opened() });
        Assert.assertEq(expected = SaveSlots.Outcome.Blocked, outcome)
}
