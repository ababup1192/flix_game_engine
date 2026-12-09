// status 行の語（YarnStorage.statusWordOf・YarnRunner.statusWordsOf）と POST /vars の handler（YarnStorage.varsHandler）のテスト。
// 期待の字はエディタの live.test.ts のテストが使う字と同じ。
mod TestYarnStatus {

    def program(): Yarn.Program = TestYarnLines.program()

    def at(seconds: Float64): Clock.Time[Clock.Real] = Clock.after(seconds, Clock.zero())

    def storageWith(name: String, value: Yarn.Value): YarnStorage.Storage = YarnStorage.set(name, value, YarnStorage.empty())

    // ── vars= ──

    @Test
    def testVarsWordShowsNameAndValue(): Unit \ Assert =
        Assert.assertEq(expected = "vars=$own_pace:True", YarnStorage.statusWordOf(Some(storageWith("$own_pace", Yarn.Value.Bool(true)))))

    @Test
    def testVarsWordEscapesSpaceCommaColonAndPercent(): Unit \ Assert =
        Assert.assertEq(expected = "vars=$name:a%20b%2Cc%3Ad%25", YarnStorage.statusWordOf(Some(storageWith("$name", Yarn.Value.Text("a b,c:d%")))))

    @Test
    def testVarsWordEscapesNewlineAndTab(): Unit \ Assert =
        Assert.assertEq(expected = "vars=$t:a%0Ab%09c", YarnStorage.statusWordOf(Some(storageWith("$t", Yarn.Value.Text("a\nb\tc")))))

    @Test
    def testVarsWordJoinsVariablesWithComma(): Unit \ Assert =
        let storage = storageWith("$b", Yarn.Value.Number(2.0)) |> YarnStorage.set("$a", Yarn.Value.Number(1.0));
        Assert.assertEq(expected = "vars=$a:1,$b:2", YarnStorage.statusWordOf(Some(storage)))

    @Test
    def testVarsWordOfAnEmptyStorageIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = "vars=", YarnStorage.statusWordOf(Some(YarnStorage.empty())))

    @Test
    def testVarsWordWhenNotReadingIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = "vars=", YarnStorage.statusWordOf(None))

    // ── talk= line= ──

    @Test
    def testTalkWordsShowNodeAndShownLine(): Unit \ Assert =
        let runner = fst(YarnRunner.start(program(), "Station", at(0.0)));
        Assert.assertEq(expected = "talk=Station line=t.yarn:10", YarnRunner.statusWordsOf(Some(runner), Some({ file = "t.yarn", line = 10 })))

    @Test
    def testTalkWordsKeepAPathWithDirectories(): Unit \ Assert =
        let runner = fst(YarnRunner.start(program(), "Station", at(0.0)));
        Assert.assertEq(expected = "talk=Station line=assets/talk/x.yarn:8", YarnRunner.statusWordsOf(Some(runner), Some({ file = "assets/talk/x.yarn", line = 8 })))

    @Test
    def testTalkWordsWhenNotReadingAreEmpty(): Unit \ Assert =
        let closed: Option[YarnRunner.Runner[Clock.Real]] = None;
        Assert.assertEq(expected = "talk= line=", YarnRunner.statusWordsOf(closed, None))

    // ── POST /vars ──

    type alias Reading = { program = Yarn.Program, storage = Option[YarnStorage.Storage] }

    def access(): YarnStorage.VarsAccess[Reading] = {
        programOf = w -> w#program,
        storageOf = w -> w#storage,
        withStorage = (storage, w) -> { storage = Some(storage) | w }
    }

    def reading(): Reading = { program = program(), storage = Some(YarnStorage.empty()) }

    def varsWord(result: Result[String, Reading]): String =
        YarnStorage.statusWordOf(result |> Result.toOption |> Option.flatMap(w -> w#storage))

    @Test
    def testVarsHandlerWritesAVariableByItsDeclaredType(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = "vars=$own_pace:True", varsWord(YarnStorage.varsHandler(access())(Map#{"$own_pace" => "true"}, reading())))

    @Test
    def testVarsHandlerWritesANumber(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = "vars=$trust:3", varsWord(YarnStorage.varsHandler(access())(Map#{"$trust" => "3"}, reading())))

    @Test
    def testVarsHandlerRefusesAnUndeclaredName(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertTrue(Result.isErr(YarnStorage.varsHandler(access())(Map#{"$trsut" => "3"}, reading())))

    @Test
    def testVarsHandlerSuggestsTheNearName(): Unit \ {Assert, Fs.FileRead} =
        let why = match YarnStorage.varsHandler(access())(Map#{"$trsut" => "3"}, reading()) {
            case Err(m) => m
            case Ok(_)  => ""
        };
        Assert.assertTrue(String.contains({substr = "$trust"}, why))

    @Test
    def testVarsHandlerRefusesWhenNotReading(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertTrue(Result.isErr(YarnStorage.varsHandler(access())(Map#{"$trust" => "3"}, { storage = None | reading() })))

    @Test
    def testVarsHandlerRefusesAValueOfTheWrongType(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertTrue(Result.isErr(YarnStorage.varsHandler(access())(Map#{"$trust" => "abc"}, reading())))

    @Test
    def testVarsHandlerIgnoresKeysWithoutDollar(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = "vars=", varsWord(YarnStorage.varsHandler(access())(Map#{"talk" => "Station"}, reading())))
}
