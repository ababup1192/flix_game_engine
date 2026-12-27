// TestGameCatalog — 一覧の JSON: all の順に全部の項目が出る・値の出どころが種類ごとに残る・日本語と引用符と改行が読み戻せる・
// 絵の種類と見出しと、描く物のファイルの名前が残る・つながりは相手の ID になる・全体の説明は 5 つとも出る・画面に測った範囲が付く・登録に無い場面を指す画面は、近い名前を添えて断る。
mod TestGameCatalog {
    use Util.Json.Json

    pub enum Move with Eq, ToString { case Dash, case Spring }

    instance GameCatalog.Entry[Move] {
        pub def section(_: Move): String = "動き"
        pub def all(): List[Move] = Move.Spring :: Move.Dash :: Nil
        pub def label(k: Move): GameCatalog.Label = match k {
            case Move.Dash   => { name = "「ダッシュ」\n\"速い\"", group = "空中の動き" }
            case Move.Spring => { name = "ジャンプ台", group = "空中の動き" }
        }
    }

    def detail(k: Move): GameCatalog.Detail = match k {
        case Move.Dash => { facts =
            GameCatalog.docFact("assets/move.json", "dash.speed") :: GameCatalog.codeFact("Court.dashTicks", "長さ", "10 コマ") ::
            GameCatalog.computedFact("届く幅", "5 マス") :: GameCatalog.fileTextFact("作る所", "tools/a.py", "shoe") :: Nil,
            links = GameCatalog.link(Move.Spring) :: GameCatalog.screenLink("main") :: Nil | GameCatalog.detail(GameCatalog.clip("dash"), "まっすぐ進む。")
            |> GameCatalog.withPictures(("靴", GameCatalog.glbNode("assets/a.glb", "shoe")) :: ("絵", GameCatalog.imageFile("assets/a.png")) :: Nil) }
        case Move.Spring => GameCatalog.detail(GameCatalog.shot("main"), "高く跳ねる。")
    }

    def overview(): GameCatalog.Overview =
        { pitch = "跳ぶゲーム", camera = GameCatalog.detail(GameCatalog.shot("main"), "横から"), pacing = GameCatalog.detail(GameCatalog.shot("main"), "リアルタイム"), controls = GameCatalog.detail(GameCatalog.shot("main"), "走る"),
          winCondition = GameCatalog.detail(GameCatalog.shot("main"), "着く"), loseCondition = GameCatalog.detail(GameCatalog.shot("main"), "落ちる") }

    def bookWith(shot: String): GameCatalog.Book[Int32] =
        { title = "見本", overview = overview(), sections = GameCatalog.section(detail) :: Nil,
          screens = { name = "戦闘画面", howToOpen = "始めると出る", shot = shot } :: Nil,
          clips = GameCatalog.stepClip({ name = "dash", seconds = 1.0, first = () -> 0, next = (_, w) -> w + 1 }) :: Nil }

    def measured(): List[GameCatalog.Measured] =
        { shot = "main", unnamed = ("幕", 3) :: Nil, outside = 2, misplaced = Nil, parts = { id = GameCatalog.idOf(Move.Dash), rects = { position = { x = 1.0, y = 2.0 }, size = { x = 3.0, y = 4.5 } } :: Nil } :: Nil } :: Nil

    /// 書いた字を読み戻した JSON。
    def written(): Json = match GameCatalog.toJson(bookWith("main"), "main" :: Nil, measured()) {
        case Ok(json) => Util.Json.toPrettyString(2, json) |> DocJson.parse |> Option.getWithDefault(Json.JNull)
        case Err(_)   => Json.JNull
    }

    def field(key: String, json: Json): Json = match json {
        case Json.JObject(m) => Map.getWithDefault(key, Json.JNull, m)
        case _               => Json.JNull
    }

    def rows(json: Json): List[Json] = match json {
        case Json.JArray(xs) => Vector.toList(xs)
        case _               => Nil
    }

    def text(key: String, json: Json): String = match field(key, json) {
        case Json.JString(s) => s
        case _               => "（無い）"
    }

    def items(): List[Json] = written() |> field("sections") |> rows |> List.flatMap(s -> rows(field("items", s)))

    @Test
    def testEveryEntryIsWrittenInTheOrderOfAll(): Unit \ Assert =
        Assert.assertEq(expected = "動き/Spring" :: "動き/Dash" :: Nil, List.map(text("id"), items()))

    @Test
    def testNameWithQuotesAndNewlineSurvivesTheFile(): Unit \ Assert =
        Assert.assertEq(expected = "ジャンプ台" :: "「ダッシュ」\n\"速い\"" :: Nil, List.map(text("name"), items()))

    @Test
    def testEachFactKeepsWhereItCameFrom(): Unit \ Assert =
        let sources = items() |> List.flatMap(i -> rows(field("facts", i))) |> List.map(text("from"));
        Assert.assertEq(expected = "doc" :: "code" :: "computed" :: "fileText" :: Nil, sources)

    @Test
    def testScreenIsWrittenWithItsShot(): Unit \ Assert =
        Assert.assertEq(expected = "main" :: Nil, written() |> field("screens") |> rows |> List.map(text("shot")))

    @Test
    def testScreenWithUnknownShotIsRefusedWithANearName(): Unit \ Assert =
        let lines = match GameCatalog.toJson(bookWith("mian"), "main" :: Nil, Nil) {
            case Ok(_)   => Nil
            case Err(xs) => xs
        };
        Assert.assertTrue(List.length(lines) == 1 and List.forAll(String.contains(substr = "main"), lines))

    @Test
    def testLinksAreWrittenAsTheIdOfTheOtherSide(): Unit \ Assert =
        let targets = items() |> List.flatMap(i -> rows(field("links", i))) |> List.map(Util.Json.toCompactString);
        Assert.assertEq(expected = "\"動き/Spring\"" :: "\"画面/main\"" :: Nil, targets)

    @Test
    def testOverviewIsWrittenAsFiveItems(): Unit \ Assert =
        Assert.assertEq(expected = "全体/camera" :: "全体/pacing" :: "全体/controls" :: "全体/winCondition" :: "全体/loseCondition" :: Nil,
            written() |> field("overview") |> rows |> List.map(text("id")))

    @Test
    def testScreenCarriesTheMeasuredRects(): Unit \ Assert =
        let rects = written() |> field("screens") |> rows |> List.flatMap(s -> rows(field("parts", s))) |> List.map(p -> Util.Json.toCompactString(field("rects", p)));
        Assert.assertEq(expected = "[[1,2,3,4.5]]" :: Nil, rects)

    @Test
    def testScreenSaysWhatIsUnnamed(): Unit \ Assert =
        let unnamed = written() |> field("screens") |> rows |> List.flatMap(s -> rows(field("unnamed", s)));
        Assert.assertEq(expected = ("幕", "3") :: Nil, unnamed |> List.map(u -> (text("what", u), Util.Json.toCompactString(field("count", u)))))

    @Test
    def testLaterLinksDoNotEraseEarlierOnes(): Unit \ Assert =
        let d = GameCatalog.detail(GameCatalog.shot("main"), "進む") |> GameCatalog.withLinks(GameCatalog.screenLink("a") :: Nil) |> GameCatalog.withLinks(GameCatalog.screenLink("b") :: Nil)
            |> GameCatalog.withFacts(GameCatalog.computedFact("幅", "1") :: Nil) |> GameCatalog.withFacts(GameCatalog.computedFact("高さ", "2") :: Nil);
        Assert.assertEq(expected = (2, 2), (List.length(d#links), List.length(d#facts)))

    def picturesOf(id: String): List[Json] = items() |> List.filter(i -> text("id", i) == id) |> List.flatMap(i -> rows(field("pictures", i)))

    @Test
    def testPicturesKeepTheirKindAndCaption(): Unit \ Assert =
        Assert.assertEq(expected = ("clip", "") :: ("glbNode", "靴") :: ("imageFile", "絵") :: Nil, picturesOf("動き/Dash") |> List.map(p -> (text("from", p), text("caption", p))))

    @Test
    def testPictureFilesInTheJsonAreTheOnesToPaint(): Unit \ Assert =
        let inJson = (rows(field("overview", written())) ::: items()) |> List.flatMap(i -> rows(field("pictures", i))) |> List.map(text("file")) |> List.filter(f -> f != "");
        Assert.assertEq(expected = GameCatalog.pictureFilesOf(bookWith("main")) |> List.map(f -> f#file), inJson)

    @Test
    def testPictureOfAnUnknownClipIsRefusedWithANearName(): Unit \ Assert =
        let book = { clips = GameCatalog.flowClip("dush", "e2e/a.flow") :: Nil | bookWith("main") };
        let lines = match GameCatalog.toJson(book, "main" :: Nil, Nil) {
            case Ok(_)   => Nil
            case Err(xs) => xs
        };
        Assert.assertTrue(List.length(lines) == 1 and List.forAll(l -> String.contains(substr = "動き/Dash", l) and String.contains(substr = "dush", l), lines))

    def problemsOf(book: GameCatalog.Book[Int32]): List[String] = match GameCatalog.toJson(book, "main" :: Nil, measured()) {
        case Ok(_)     => Nil
        case Err(rows) => rows
    }

    @Test
    def testTwoClipsOfTheSameNameAreRefused(): Unit \ Assert =
        let book = bookWith("main");
        Assert.assertEq(expected = 1, List.length(problemsOf({ clips = GameCatalog.flowClip("dash", "e2e/dash.flow") :: book#clips | book })))

    @Test
    def testPictureOfAMissingShotIsRefused(): Unit \ Assert =
        let book = bookWith("main");
        let camera = GameCatalog.detail(GameCatalog.shot("mian"), "横から");
        Assert.assertEq(expected = 1, List.length(problemsOf({ overview = { camera = camera | book#overview } | book })))

    @Test
    def testPictureTellsWhetherItIsTheWholeScreen(): Unit \ Assert =
        let part = GameCatalog.shotPart("main", { position = { x = 0.0, y = 0.0 }, size = { x = 10.0, y = 10.0 } });
        let camera = GameCatalog.detail(GameCatalog.shot("main"), "横から") |> GameCatalog.withPictures(("近く", part) :: Nil);
        let book = bookWith("main");
        let areas = match GameCatalog.toJson({ overview = { camera = camera | book#overview } | book }, "main" :: Nil, measured()) {
            case Ok(json) => json |> field("overview") |> rows |> List.filter(i -> text("id", i) == "全体/camera")
                |> List.flatMap(i -> rows(field("pictures", i))) |> List.map(text("area"))
            case Err(_)   => Nil
        };
        Assert.assertEq(expected = "whole" :: "part" :: Nil, areas)

    @Test
    def testClipMadeFromAFlowKeepsItsPath(): Unit \ Assert =
        let book = { clips = GameCatalog.flowClip("dash", "e2e/dash.flow") :: Nil | bookWith("main") };
        let paths = match GameCatalog.toJson(book, "main" :: Nil, measured()) {
            case Ok(json) => json |> field("sections") |> rows |> List.flatMap(s -> rows(field("items", s))) |> List.flatMap(i -> rows(field("pictures", i)))
                |> List.filter(p -> text("from", p) == "clip") |> List.map(text("path"))
            case Err(_)   => Nil
        };
        Assert.assertEq(expected = "e2e/dash.flow" :: Nil, paths)
}
