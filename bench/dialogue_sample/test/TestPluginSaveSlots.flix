// Plugin.SaveSlots の規則のテスト（ゲームの Mod と .yarn を引かない。木の JSON を手で書く・ディスクは Fs の handler で差し替える）。
mod TestPluginSaveSlots {

    use Plugin.Save
    use Plugin.SaveSlots
    use Util.Json.Json

    type alias W = { slots = SaveSlots.State }

    type alias Disk = Map[String, String]

    def meta(stamp: String): SaveSlots.Meta = { stamp = stamp, place = "hall", excerpt = "one", payload = Json.JString(stamp) }

    def world(slots: SaveSlots.State): W = { slots = slots }

    def opened(): W = world(SaveSlots.empty(5, 2))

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
        let w = SaveSlots.quicksave({ excerpt = "two" | meta("q2") }, SaveSlots.quicksave(meta("q1"), opened()));
        Assert.assertEq(expected = ("q2", "two"), (stampAt(SaveSlots.quickSlot(), w), excerptAt(SaveSlots.quickSlot(), w)))

    @Test
    def testAutosaveWritesTheAutoSlotOncePerKey(): Unit \ Assert =
        let w = SaveSlots.autosave("A", { excerpt = "again" | meta("a2") }, SaveSlots.autosave("A", meta("a1"), opened()));
        Assert.assertEq(expected = ("a1", "one"), (stampAt(SaveSlots.autoSlot(), w), excerptAt(SaveSlots.autoSlot(), w)))

    @Test
    def testAutosaveWritesAgainForANewKey(): Unit \ Assert =
        let w = SaveSlots.autosave("B", meta("a2"), SaveSlots.autosave("A", meta("a1"), opened()));
        Assert.assertEq(expected = "a2", stampAt(SaveSlots.autoSlot(), w))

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
        let back = Save.parse(SaveSlots.codec(), text) |> Result.map(e -> (e#stamp, e#excerpt, e#payload)) |> Result.getWithDefault(("", "", Json.JNull));
        Assert.assertEq(expected = ("m1", "one", Json.JString("m1")), back)

    def oldText(): String = "{\"format\": \"save-slot\", \"version\": 1, \"data\": {\"stamp\": \"old\", \"bookmark\": {}}}"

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

    @Test
    def testAVersionOneSlotIsNotReadAsAnEntry(): Unit \ Assert =
        let w = world(loadOn(Map#{"saves/slot4.json" => oldText()}));
        Assert.assertEq(expected = "-", stampAt(4, w))
}
