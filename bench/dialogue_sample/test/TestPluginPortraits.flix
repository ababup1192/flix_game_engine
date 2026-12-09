// Plugin.Portraits の規則のテスト（ゲームの Mod と Doc ファイルを引かない。人物と位置は下の Json の文字列から読む）。
mod TestPluginPortraits {

    use fge::{Clock, DocJson, Yarn, YarnCommands}
    use Plugin.Portraits
    use Util.Json.Json

    pub enum Story

    type alias St = Portraits.State[Story]

    def configText(narration: String): String =
        "{'fadeSeconds': 0.5,"
        + "'highlight': {'dim': 0.4, 'seconds': 0.5, 'voices': ['whale'], 'narration': '${narration}', 'listenerTint': '#204060'},"
        + "'slots': {'left': {'x': 0.25, 'bottom': 1.0, 'height': 0.9}, 'center': {'x': 0.5, 'bottom': 1.0, 'height': 0.9}, 'right': {'x': 0.75, 'bottom': 1.0, 'height': 0.9},"
        + "'item': {'x': 0.5, 'bottom': 0.62, 'height': 0.36}, 'desk': {'x': 0.5, 'bottom': 0.94, 'height': 0.4}},"
        + "'cast': {'a': {'label': 'A', 'aspect': 0.4, 'face': 'plain', 'slot': 'center', 'faces': ['plain', 'smile']},"
        + "'b': {'label': 'B', 'aspect': 0.5, 'scale': 1.2, 'face': 'plain', 'slot': 'left', 'faces': ['plain']}},"
        + "'props': {'cup': {'face': 'plain', 'slot': 'item', 'faces': ['plain']}, 'fan': {'face': 'plain', 'slot': 'item', 'faces': ['plain']},"
        + "'book': {'face': 'plain', 'slot': 'desk', 'faces': ['plain'], 'layer': 450}}}"

    def jsonOf(text: String): Json = DocJson.parse(String.replace(src = "'", dst = "\"", text)) |> Option.getWithDefault(Json.JNull)

    def configWith(narration: String): Portraits.Config = Portraits.configOr(Portraits.defaultConfig(), jsonOf(configText(narration)))

    def config(): Portraits.Config = configWith("brighten")

    def t(seconds: Float64): Clock.Time[Story] = Clock.after(seconds, Clock.zero())

    def command(name: String, args: List[String]): Yarn.Command =
        { name = name, args = args, tags = Nil, source = { file = "test", line = 1 } }

    def specOf(name: String): YarnCommands.Spec = match name {
        case "show" => Portraits.showSpec("../novel.cast.json", Nil)
        case _      => Portraits.hideSpec("../novel.cast.json", Nil)
    }

    def argsOf(name: String, args: List[String]): Result[String, YarnCommands.Args] = YarnCommands.parse(specOf(name), command(name, args))

    /// コマンド（<<show …>>・<<hide …>>）から作った Cue の列。
    def cuesOf(name: String, args: List[String], delay: Float64): Result[String, List[Portraits.Cue]] =
        argsOf(name, args) |> Result.flatMap(a -> match name {
            case "show" => Portraits.showCueOfArgs(config(), a) |> Result.map(cue -> cue :: Nil)
            case _      => Portraits.hideCuesOfArgs(config(), a, delay)
        })

    def appliedAt(seconds: Float64, name: String, args: List[String], st: St): St =
        cuesOf(name, args, 0.0) |> Result.map(cues -> List.foldLeft((s, cue) -> Portraits.apply(t(seconds), cue, s), st, cues)) |> Result.getWithDefault(st)

    /// コマンドの列を 0 秒・1 秒・2 秒…の時刻で空の層へ順に当てる（読めないコマンドは飛ばす）。
    def played(cues: List[(String, List[String])]): St =
        cues |> List.zipWithIndex |> List.foldLeft((st, pair) -> {
            let (i, (name, args)) = pair;
            appliedAt(Int32.toFloat64(i), name, args, st)
        }, Portraits.empty())

    /// 重ねが全部終わった後（100 秒）の、出ている人物の (名前, 表情, 位置)。
    def castOf(st: St): List[(String, String, String)] =
        Portraits.view(t(100.0), config(), st) |> List.filter(p -> p#kind == Portraits.Kind.Character and not p#leaving)
            |> List.map(p -> (p#figure#name, p#figure#face, p#figure#slot))

    def propsOf(st: St): List[String] =
        Portraits.view(t(100.0), config(), st) |> List.filter(p -> p#kind == Portraits.Kind.Prop) |> List.map(p -> p#figure#name)

    /// 時刻 seconds に消えていく途中の物の名前。
    def leavingAt(seconds: Float64, st: St): List[String] =
        Portraits.view(t(seconds), config(), st) |> List.filter(p -> p#leaving) |> List.map(p -> p#figure#name)

    /// 時刻 seconds の、人物 name の見えている濃さ（下に敷いた形も含む最大）。
    def visibleAt(seconds: Float64, st: St): Float64 =
        Portraits.view(t(seconds), config(), st) |> List.map(p -> p#alpha) |> List.foldLeft(Float64.max, 0.0)

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 0.000001

    // ══ <<show>> の引数 ══

    @Test
    def testShowReadsFaceSecondAndPlaceAsAt(): Unit \ Assert =
        Assert.assertEq(expected = ("a", "smile", "left") :: Nil, castOf(played(("show", "a" :: "smile" :: "at=left" :: "time=1.5" :: Nil) :: Nil)))

    @Test
    def testShowTimeIsTheSecondsOfTheFade(): Unit \ Assert =
        // time=1.5 の出し入れは 1.5 秒かけて濃くなる（半分の 0.75 秒で濃さは途中）。
        let st = played(("show", "a" :: "time=1.5" :: Nil) :: Nil);
        let alpha = visibleAt(0.75, st);
        Assert.assertTrue(alpha > 0.0 and alpha < 1.0)

    @Test
    def testOmittedArgumentsComeFromTheDoc(): Unit \ Assert =
        // 省いた表情・位置は Doc の既定で出る。
        Assert.assertEq(expected = ("b", "plain", "left") :: Nil, castOf(played(("show", "b" :: Nil) :: Nil)))

    @Test
    def testOmittedArgumentsMarkTheCueAsKeepingTheShownForm(): Unit \ Assert =
        let kept = Portraits.showCue(config(), "b", None, None, None) |> Result.map(cue -> match cue {
            case Portraits.Cue.Show(c) => (c#keep#face, c#keep#slot, c#seconds)
            case _                     => (false, false, 0.0)
        });
        Assert.assertEq(expected = Ok((true, true, 0.5)), kept)

    @Test
    def testPropNamesShowAsProps(): Unit \ Assert =
        let st = played(("show", "cup" :: Nil) :: Nil);
        Assert.assertEq(expected = ("cup" :: Nil, Nil), (propsOf(st), castOf(st)))

    @Test
    def testUnknownNameIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("show", "zz" :: Nil, 0.0)))

    @Test
    def testUnknownFaceIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("show", "a" :: "angry" :: Nil, 0.0)))

    @Test
    def testUnknownSlotIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("show", "a" :: "at=top" :: Nil, 0.0)))

    @Test
    def testTimeThatIsNotANumberIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("show", "a" :: "time=soon" :: Nil, 0.0)))

    @Test
    def testHideOfAnUnknownNameIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("hide", "zz" :: Nil, 0.0)))

    @Test
    def testHideWithoutNameOrSlotIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cuesOf("hide", Nil, 0.0)))

    // ══ 出す・替える ══

    @Test
    def testAnotherPersonAtTheSameSlotSendsTheFirstAway(): Unit \ Assert =
        let st = played(("show", "a" :: "at=center" :: Nil) :: ("show", "b" :: "at=center" :: Nil) :: Nil);
        Assert.assertEq(expected = (("b", "plain", "center") :: Nil, "a" :: Nil), (castOf(st), leavingAt(1.1, st)))

    @Test
    def testReshowWithoutSlotKeepsTheSlotAndChangesTheFace(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "smile" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "smile", "left") :: Nil, castOf(st))

    @Test
    def testFaceChangeLaysTheOldFaceUnderneathUntilTheFadeEnds(): Unit \ Assert =
        // 表情を替えた直後は前の形が下に敷かれ（描く元が 2 つ）、替える秒の後は今の形だけ。
        let st = played(("show", "a" :: Nil) :: ("show", "a" :: "smile" :: Nil) :: Nil);
        let facesAt = (seconds: Float64) -> Portraits.view(t(seconds), config(), st) |> List.map(p -> p#figure#face);
        Assert.assertEq(expected = ("plain" :: "smile" :: Nil, "smile" :: Nil), (facesAt(1.1), facesAt(2.0)))

    @Test
    def testShowAtAnotherSlotAddsASecondOfTheSameName(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: Nil);
        Assert.assertEq(expected = (("a", "plain", "left") :: ("a", "plain", "right") :: Nil, Nil), (castOf(st), leavingAt(1.1, st)))

    @Test
    def testSecondOfTheSameNameIsATwinShow(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: Nil);
        Assert.assertEq(expected = Ok(true), cuesOf("show", "a" :: "at=right" :: Nil, 0.0) |> Result.map(cues -> List.exists(cue -> Portraits.isTwinShow(cue, st), cues)))

    @Test
    def testReshowAtTheSameSlotIsNotATwinShow(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: Nil);
        Assert.assertEq(expected = Ok(false), cuesOf("show", "a" :: "at=left" :: "smile" :: Nil, 0.0) |> Result.map(cues -> List.exists(cue -> Portraits.isTwinShow(cue, st), cues)))

    @Test
    def testShowAtTheSameSlotTwiceStaysOne(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=left" :: "smile" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "smile", "left") :: Nil, castOf(st))

    @Test
    def testShowWithoutSlotChangesEveryOneOfTheName(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("show", "a" :: "smile" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "smile", "left") :: ("a", "smile", "right") :: Nil, castOf(st))

    @Test
    def testSecondAtAnotherSlotKeepsTheFaceOfTheFirst(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: "smile" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "smile", "left") :: ("a", "smile", "right") :: Nil, castOf(st))

    @Test
    def testExclusiveSlotStillEvictsAnotherName(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("show", "b" :: "at=right" :: Nil) :: Nil);
        Assert.assertEq(expected = (("a", "plain", "left") :: ("b", "plain", "right") :: Nil, "a" :: Nil), (castOf(st), leavingAt(2.1, st)))

    @Test
    def testItemReplacesThePreviousProp(): Unit \ Assert =
        let st = played(("show", "cup" :: Nil) :: ("show", "fan" :: Nil) :: Nil);
        Assert.assertEq(expected = ("fan" :: Nil, "cup" :: Nil), (propsOf(st), leavingAt(1.1, st)))

    // ══ 消す ══

    @Test
    def testHideNameHidesEveryOneOfTheName(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("hide", "a" :: Nil) :: Nil);
        Assert.assertEq(expected = (Nil, "a" :: "a" :: Nil), (castOf(st), leavingAt(2.1, st)))

    @Test
    def testHideNameAtASlotHidesOnlyThatOne(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("hide", "a" :: "at=left" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "plain", "right") :: Nil, castOf(st))

    @Test
    def testHideAtASlotLeavesTheSameNameElsewhere(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("hide", "at=right" :: Nil) :: Nil);
        Assert.assertEq(expected = ("a", "plain", "left") :: Nil, castOf(st))

    @Test
    def testHideAtASlotHidesWhoStandsThere(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "b" :: "at=right" :: Nil) :: ("hide", "at=left" :: Nil) :: Nil);
        Assert.assertEq(expected = ("b", "plain", "right") :: Nil, castOf(st))

    @Test
    def testHideAllHidesEveryone(): Unit \ Assert =
        let st = played(("show", "a" :: Nil) :: ("show", "b" :: Nil) :: ("hide", "all" :: Nil) :: Nil);
        Assert.assertEq(expected = Nil, castOf(st))

    @Test
    def testHideNameKeepsTheOthers(): Unit \ Assert =
        let st = played(("show", "a" :: Nil) :: ("show", "b" :: Nil) :: ("hide", "a" :: Nil) :: Nil);
        Assert.assertEq(expected = ("b", "plain", "left") :: Nil, castOf(st))

    @Test
    def testHideAllAlsoHidesTheProp(): Unit \ Assert =
        let st = played(("show", "a" :: Nil) :: ("show", "cup" :: Nil) :: ("hide", "all" :: Nil) :: Nil);
        Assert.assertEq(expected = Nil, propsOf(st))

    @Test
    def testHideAtTheItemSlotHidesTheProp(): Unit \ Assert =
        let st = played(("show", "cup" :: Nil) :: ("hide", "at=item" :: Nil) :: Nil);
        Assert.assertEq(expected = Nil, propsOf(st))

    @Test
    def testHiddenNamesAreTheOnesThatAreShown(): Unit \ Assert =
        let st = played(("show", "a" :: "at=left" :: Nil) :: ("show", "a" :: "at=right" :: Nil) :: ("show", "b" :: Nil) :: Nil);
        Assert.assertEq(expected = Ok("a" :: Nil), cuesOf("hide", "a" :: Nil, 0.0) |> Result.map(cues -> Portraits.hiddenNamesOf(cues, st)))

    // ══ 濃さの流れ ══

    @Test
    def testHideWithDelayKeepsTheAlphaUntilTheDelayEnds(): Unit \ Assert =
        // 0.5 秒の delay の間は濃さが変わらず、その後から消え始める（<<move to=>> が端まで動かしてから消す使い方）。
        let shown = played(("show", "a" :: "time=0" :: Nil) :: Nil);
        let st = cuesOf("hide", "a" :: "time=1" :: Nil, 0.5) |> Result.map(cues -> List.foldLeft((s, cue) -> Portraits.apply(t(1.0), cue, s), shown, cues)) |> Result.getWithDefault(shown);
        Assert.assertEq(expected = (true, true), (near(visibleAt(1.4, st), 1.0), visibleAt(1.75, st) < 1.0))

    @Test
    def testHideWithoutDelayStartsFadingAtOnce(): Unit \ Assert =
        let shown = played(("show", "a" :: "time=0" :: Nil) :: Nil);
        let st = appliedAt(1.0, "hide", "a" :: "time=1" :: Nil, shown);
        Assert.assertTrue(visibleAt(1.5, st) < 1.0)

    @Test
    def testFaceChangeWhileFadingInNeverBrightens(): Unit \ Assert =
        // 出してすぐ（fadeSeconds の 2 割の所）で表情を替えても、替えたコマの濃さは前のコマより上がらない。
        let shown = played(("show", "a" :: Nil) :: Nil);
        let changed = appliedAt(0.1, "show", "a" :: "smile" :: Nil, shown);
        Assert.assertTrue(visibleAt(0.1, changed) <= visibleAt(0.1, shown) + 0.000001)

    @Test
    def testHidingWhileFadingInStartsFromTheVisibleAlpha(): Unit \ Assert =
        let shown = played(("show", "a" :: Nil) :: Nil);
        let off = appliedAt(0.15, "hide", "a" :: Nil, shown);
        Assert.assertTrue(visibleAt(0.15, off) <= visibleAt(0.15, shown) + 0.000001)

    @Test
    def testSettleEndsCrossfadesAndLeaving(): Unit \ Assert =
        let st = Portraits.settle(played(("show", "a" :: Nil) :: ("show", "a" :: "smile" :: Nil) :: ("show", "b" :: "at=center" :: Nil) :: Nil));
        Assert.assertEq(expected = (("b", "plain", "center") :: Nil, Nil), (Portraits.view(t(2.1), config(), st) |> List.map(p -> (p#figure#name, p#figure#face, p#figure#slot)), leavingAt(2.1, st)))

    // ══ 話し手 ══

    def spoken(name: String): St = Portraits.withSpeaker(t(10.0), config(), Some(name), played(("show", "a" :: Nil) :: ("show", "b" :: Nil) :: Nil))

    def placedOf(name: String, st: St): Option[Portraits.Placed] =
        Portraits.view(t(20.0), config(), st) |> List.find(p -> p#figure#name == name)

    @Test
    def testTheSpeakerIsInFrontAndFullyLit(): Unit \ Assert =
        let st = spoken("b");
        Assert.assertEq(expected = Some((1.0, true)), placedOf("b", st) |> Option.map(p -> (p#focus, Option.exists(a -> p#order > a#order, placedOf("a", st)))))

    @Test
    def testTheListenerIsDimmedByTheDocAmount(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), placedOf("a", spoken("b")) |> Option.map(p -> near(p#focus, 0.6)))

    @Test
    def testTheListenerCarriesTheTintOfTheDoc(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), placedOf("a", spoken("b")) |> Option.map(p -> Option.nonEmpty(p#tint)))

    @Test
    def testAPropIsNeverDimmedOrTinted(): Unit \ Assert =
        let st = Portraits.withSpeaker(t(10.0), config(), Some("b"), played(("show", "b" :: Nil) :: ("show", "cup" :: Nil) :: Nil));
        Assert.assertEq(expected = Some((1.0, true)), placedOf("cup", st) |> Option.map(p -> (p#focus, Option.isEmpty(p#tint))))

    @Test
    def testDimmingIsHalfwayAtHalfTheSeconds(): Unit \ Assert =
        // 話し手が a から b へ替わると、a は seconds の半分で dim の半分だけ暗い。
        let st = played(("show", "a" :: Nil) :: ("show", "b" :: Nil) :: Nil)
            |> Portraits.withSpeaker(t(5.0), config(), Some("a")) |> Portraits.withSpeaker(t(10.0), config(), Some("b"));
        Assert.assertEq(expected = Some(true), Portraits.view(t(10.25), config(), st) |> List.find(p -> p#figure#name == "a") |> Option.map(p -> near(p#focus, 0.8)))

    @Test
    def testAVoiceWithoutAPictureDimsTheOthers(): Unit \ Assert =
        let st = Portraits.withSpeaker(t(10.0), config(), Some("whale"), played(("show", "a" :: Nil) :: Nil));
        Assert.assertEq(expected = Some(true), placedOf("a", st) |> Option.map(p -> near(p#focus, 0.6)))

    @Test
    def testASpeakerNeitherShownNorAVoiceDimsNoOne(): Unit \ Assert =
        let st = Portraits.withSpeaker(t(10.0), config(), Some("nobody"), played(("show", "a" :: Nil) :: Nil));
        Assert.assertEq(expected = Some(1.0), placedOf("a", st) |> Option.map(p -> p#focus))

    @Test
    def testNarrationBrightensEveryoneByDefault(): Unit \ Assert =
        let st = Portraits.withSpeaker(t(20.0), config(), None, spoken("b"));
        Assert.assertEq(expected = Some(1.0), Portraits.view(t(30.0), config(), st) |> List.find(p -> p#figure#name == "a") |> Option.map(p -> p#focus))

    @Test
    def testNarrationKeepsTheSpeakerWhenTheDocSaysKeep(): Unit \ Assert =
        let keep = configWith("keep");
        let st = Portraits.withSpeaker(t(20.0), keep, None, spoken("b"));
        Assert.assertEq(expected = Some(true), Portraits.view(t(30.0), keep, st) |> List.find(p -> p#figure#name == "a") |> Option.map(p -> near(p#focus, 0.6)))

    @Test
    def testTheSameSpeakerIsNotWrittenAgain(): Unit \ Assert =
        // 同じ話し手を書き直しても、明るさのつなぎをやり直さない（やり直すと 30.25 秒で聞き手が 0.8 へ戻る）。
        let again = Portraits.withSpeaker(t(30.0), config(), Some("b"), spoken("b"));
        Assert.assertEq(expected = Some(true), Portraits.view(t(30.25), config(), again) |> List.find(p -> p#figure#name == "a") |> Option.map(p -> near(p#focus, 0.6)))

    @Test
    def testALowerLayerStaysBehindEvenWhileSpeaking(): Unit \ Assert =
        // book は layer 450 なので、話している a（500）より後ろ。
        let st = Portraits.withSpeaker(t(10.0), config(), Some("a"), played(("show", "a" :: Nil) :: ("show", "book" :: Nil) :: Nil));
        Assert.assertEq(expected = Some(true), placedOf("book", st) |> Option.map(p -> Option.exists(a -> p#order < a#order, placedOf("a", st))))

    // ══ 置き場所 ══

    @Test
    def testTheRectStandsOnTheFootAndFitsTheScreen(): Unit \ Assert =
        let slot = Map.get("center", config()#slots) |> Option.getWithDefault({ x = 0.5, bottom = 1.0, height = 0.9, exclusive = true });
        let entry = Map.get("a", config()#characters) |> Option.getWithDefault({ label = "", aspect = 0.5, scale = 1.0, face = "", slot = "", faces = Nil, layer = 0 });
        let r = Portraits.rectOf({ w = 960.0, h = 540.0 }, slot, entry);
        Assert.assertEq(expected = (true, true), (near(r#position#y + r#size#y, 540.0), near(r#position#x + r#size#x / 2.0, 480.0)))

    // ══ セーブの Json ══

    def mark(): St = played(("show", "a" :: "smile" :: Nil) :: ("show", "b" :: "at=right" :: Nil) :: ("show", "cup" :: Nil) :: Nil)

    @Test
    def testMarkSurvivesJson(): Unit \ Assert =
        Assert.assertEq(expected = Ok(castOf(mark())), Portraits.markFromJson(Portraits.markToJson(mark())) |> Result.map(castOf))

    @Test
    def testMarkSurvivesJsonWithTheProp(): Unit \ Assert =
        Assert.assertEq(expected = Ok("cup" :: Nil), Portraits.markFromJson(Portraits.markToJson(mark())) |> Result.map(propsOf))

    @Test
    def testMarkReadsTheOldSinglePropForm(): Unit \ Assert =
        let old = jsonOf("{'characters': [], 'prop': {'name': 'cup', 'face': 'plain', 'slot': 'item'}}");
        Assert.assertEq(expected = Ok("cup" :: Nil), Portraits.markFromJson(old) |> Result.map(propsOf))

    @Test
    def testMarkWithANullPropIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Nil), Portraits.markFromJson(jsonOf("{'characters': [], 'prop': null}")) |> Result.map(propsOf))

    @Test
    def testMarkOfTheWrongShapeIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Portraits.markFromJson(jsonOf("{'characters': 3}")) |> Result.map(castOf)))

    @Test
    def testMarkWithoutAFieldOfTheFigureIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Portraits.markFromJson(jsonOf("{'characters': [{'name': 'a'}]}")) |> Result.map(castOf)))

    // ══ Doc の標準の欄 ══

    @Test
    def testConfigReadsTheStandardFields(): Unit \ Assert =
        let c = config();
        Assert.assertEq(expected = (0.5, 2, 3, true), (c#fadeSeconds, Map.size(c#characters), Map.size(c#props), near(c#highlight#dim, 0.4)))

    @Test
    def testConfigFillsMissingFieldsWithTheDefault(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Portraits.defaultConfig()#fadeSeconds), Portraits.configOf(jsonOf("{}")) |> Result.map(c -> c#fadeSeconds))

    @Test
    def testConfigRoundsAnUnknownDefaultFaceIntoFaces(): Unit \ Assert =
        // 既定の表情が faces に無ければ faces の頭へ丸める（書き損じで人が見えなくならない）。
        let read = Portraits.configOf(jsonOf("{'cast': {'x': {'face': 'angry', 'faces': ['plain', 'smile']}}}"))
            |> Result.map(c -> Map.get("x", c#characters) |> Option.map(e -> e#face));
        Assert.assertEq(expected = Ok(Some("plain")), read)

    @Test
    def testConfigWithAWrongShapedFieldIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Portraits.configOf(jsonOf("{'fadeSeconds': 'long'}"))))

    @Test
    def testConfigWithAnUnknownNarrationIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Portraits.configOf(jsonOf("{'highlight': {'narration': 'sometimes'}}"))))

    @Test
    def testNamesFixedByReportsAnUnknownDefaultFace(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(Portraits.namesFixedBy(jsonOf("{'cast': {'x': {'face': 'angry', 'faces': ['plain', 'smile']}}}"))))

    @Test
    def testNamesFixedByIsEmptyForAKnownDoc(): Unit \ Assert =
        Assert.assertEq(expected = Nil, Portraits.namesFixedBy(jsonOf(configText("brighten"))))

    @Test
    def testEntryOfFindsACharacterByKind(): Unit \ Assert =
        Assert.assertTrue(Option.nonEmpty(Portraits.entryOf(config(), Portraits.Kind.Character, "a")))

    @Test
    def testEntryOfDoesNotFindACharacterAmongProps(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(Portraits.entryOf(config(), Portraits.Kind.Prop, "a")))

    @Test
    def testHideAllWithASlotIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(cuesOf("hide", "all" :: "at=left" :: Nil, 0.0)))

    // ══ スライド入退場・move・rectWithPose ══

    def moveCueOf(args: List[String]): Result[String, Portraits.Cue] =
        let cmd = { name = "move", args = args, tags = Nil, source = { file = "test", line = 1 } };
        YarnCommands.parse(Portraits.moveSpec("../novel.cast.json", Nil), cmd) |> Result.flatMap(a -> Portraits.moveCueOfArgs(config(), a))

    @Test
    def testShowFromLeftStartsShiftedLeft(): Unit \ Assert =
        let st = appliedAt(0.0, "show", "a" :: "plain" :: "time=1" :: "from=left" :: Nil, Portraits.empty());
        let x0 = List.head(Portraits.view(t(0.0), config(), st)) |> Option.map(p -> p#pose#x) |> Option.getWithDefault(0.0);
        Assert.assertTrue(x0 < -0.3)

    @Test
    def testShowFromLeftSettlesAtZero(): Unit \ Assert =
        let st = appliedAt(0.0, "show", "a" :: "plain" :: "time=1" :: "from=left" :: Nil, Portraits.empty());
        let x1 = List.head(Portraits.view(t(1.0), config(), st)) |> Option.map(p -> p#pose#x) |> Option.getWithDefault(1.0);
        Assert.assertTrue(Float64.abs(x1) < 0.000001)

    @Test
    def testHideToRightSlidesRightWhileLeaving(): Unit \ Assert =
        let s0 = appliedAt(0.0, "show", "a" :: "plain" :: "time=0" :: Nil, Portraits.empty());
        let s1 = appliedAt(1.0, "hide", "a" :: "time=1" :: "to=right" :: Nil, s0);
        let xMid = List.head(Portraits.view(t(1.5), config(), s1)) |> Option.map(p -> p#pose#x) |> Option.getWithDefault(0.0);
        Assert.assertTrue(xMid > 0.1)

    @Test
    def testMoveInterpolatesX(): Unit \ Assert =
        let s0 = appliedAt(0.0, "show", "a" :: "plain" :: "time=0" :: Nil, Portraits.empty());
        let s1 = moveCueOf("a" :: "x=0.2" :: "scale=1.2" :: "time=1" :: "ease=linear" :: Nil)
            |> Result.map(c -> Portraits.apply(t(1.0), c, s0)) |> Result.getWithDefault(s0);
        let pose = List.head(Portraits.view(t(1.5), config(), s1)) |> Option.map(p -> p#pose) |> Option.getWithDefault(Portraits.defaultPose());
        Assert.assertTrue(near(0.1, pose#x))

    @Test
    def testMoveInterpolatesScale(): Unit \ Assert =
        let s0 = appliedAt(0.0, "show", "a" :: "plain" :: "time=0" :: Nil, Portraits.empty());
        let s1 = moveCueOf("a" :: "x=0.2" :: "scale=1.2" :: "time=1" :: "ease=linear" :: Nil)
            |> Result.map(c -> Portraits.apply(t(1.0), c, s0)) |> Result.getWithDefault(s0);
        let pose = List.head(Portraits.view(t(1.5), config(), s1)) |> Option.map(p -> p#pose) |> Option.getWithDefault(Portraits.defaultPose());
        Assert.assertTrue(near(1.1, pose#scale))

    @Test
    def testRectWithPoseShiftsHorizontally(): Unit \ Assert =
        let slot = Map.get("center", config()#slots) |> Option.getWithDefault({ x = 0.5, bottom = 1.0, height = 0.9, exclusive = true });
        let entry = Portraits.entryOf(config(), Portraits.Kind.Character, "a") |> Option.getWithDefault({ label = "", aspect = 0.5, scale = 1.0, face = "plain", slot = "center", faces = Nil, layer = 500 });
        let base = Portraits.rectOf({ w = 1000.0, h = 1000.0 }, slot, entry);
        let moved = Portraits.rectWithPose({ w = 1000.0, h = 1000.0 }, slot, entry, { x = 0.1, y = 0.0, scale = 1.0 });
        Assert.assertTrue(near(base#position#x + 100.0, moved#position#x))

    @Test
    def testRectWithPoseScalesHeight(): Unit \ Assert =
        let slot = Map.get("center", config()#slots) |> Option.getWithDefault({ x = 0.5, bottom = 1.0, height = 0.9, exclusive = true });
        let entry = Portraits.entryOf(config(), Portraits.Kind.Character, "a") |> Option.getWithDefault({ label = "", aspect = 0.5, scale = 1.0, face = "plain", slot = "center", faces = Nil, layer = 500 });
        let base = Portraits.rectOf({ w = 1000.0, h = 1000.0 }, slot, entry);
        let moved = Portraits.rectWithPose({ w = 1000.0, h = 1000.0 }, slot, entry, { x = 0.0, y = 0.0, scale = 1.2 });
        Assert.assertTrue(moved#size#y > base#size#y)

    @Test
    def testMarkRoundTripKeepsMovedPose(): Unit \ Assert =
        let s0 = appliedAt(0.0, "show", "a" :: "plain" :: "time=0" :: Nil, Portraits.empty());
        let moved = moveCueOf("a" :: "x=0.25" :: "scale=1.3" :: "time=0" :: Nil)
            |> Result.map(c -> Portraits.apply(t(1.0), c, s0)) |> Result.getWithDefault(s0);
        let restoredX = Portraits.markFromJson(Portraits.markToJson(moved))
            |> Result.map(st -> List.head(Portraits.view(t(2.0), config(), st)) |> Option.map(p -> p#pose#x));
        Assert.assertEq(expected = Ok(Some(0.25)), restoredX)

    @Test
    def testConfigReadsSlideDistance(): Unit \ Assert =
        Assert.assertEq(expected = Ok(0.5), Portraits.configOf(jsonOf("{'slideDistance': 0.5}")) |> Result.map(c -> c#slideDistance))
}
