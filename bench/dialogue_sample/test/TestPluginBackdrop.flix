// Plugin.Backdrop の規則のテスト（ゲームの Mod と Doc ファイルを引かない。背景の名前は下の Json の文字列から読む）。
mod TestPluginBackdrop {

    use fge::{Clock, DocJson, Yarn, YarnCommands}
    use Plugin.Backdrop
    use Util.Json.Json

    pub enum Story

    type alias St = Backdrop.State[Story]

    def configText(): String =
        "{'seconds': 2.0, 'names': ['harbor', 'town', 'attic'], 'grades': ['morning', 'night']}"

    def jsonOf(text: String): Json = DocJson.parse(String.replace(src = "'", dst = "\"", text)) |> Option.getWithDefault(Json.JNull)

    def config(): Backdrop.Config = Backdrop.configOr(Backdrop.defaultConfig(), jsonOf(configText()))

    def t(seconds: Float64): Clock.Time[Story] = Clock.after(seconds, Clock.zero())

    def command(args: List[String]): Yarn.Command =
        { name = "bg", args = args, tags = Nil, source = { file = "test", line = 1 } }

    def cueOf(args: List[String]): Result[String, Backdrop.Cue] =
        YarnCommands.parse(Backdrop.bgSpec("../novel.backdrop.json", Nil), command(args)) |> Result.flatMap(a -> Backdrop.cueOfArgs(config(), a))

    /// コマンドを時刻 seconds で層へ当てる（読めないコマンドは飛ばす）。
    def shownAt(seconds: Float64, args: List[String], st: St): St =
        cueOf(args) |> Result.map(cue -> Backdrop.apply(t(seconds), cue, st)) |> Result.getWithDefault(st)

    def nameOf(shot: Option[Backdrop.Shot]): Option[String] = shot |> Option.map(s -> s#name)

    def gradeOf(shot: Option[Backdrop.Shot]): Option[String] = shot |> Option.map(s -> s#grade)

    def near(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 0.000001

    /// 0 秒に harbor（morning）を出し、10 秒に town を 2 秒で重ね始めた層。
    def fading(): St = shownAt(10.0, "town" :: "time=2" :: Nil, shownAt(0.0, "harbor" :: "grade=morning" :: Nil, Backdrop.empty()))

    // ══ <<bg>> の引数 ══

    @Test
    def testBgNameIsTheCurrentShot(): Unit \ Assert =
        Assert.assertEq(expected = Some("harbor"), nameOf(Backdrop.view(t(0.0), config(), shownAt(0.0, "harbor" :: Nil, Backdrop.empty()))#current))

    @Test
    def testBgGradeIsTheCurrentGrade(): Unit \ Assert =
        Assert.assertEq(expected = Some("morning"), gradeOf(Backdrop.view(t(0.0), config(), shownAt(0.0, "harbor" :: "grade=morning" :: Nil, Backdrop.empty()))#current))

    @Test
    def testOmittedTimeIsTheDocSeconds(): Unit \ Assert =
        Assert.assertEq(expected = Ok(2.0), cueOf("harbor" :: Nil) |> Result.map(c -> c#seconds))

    @Test
    def testTimeInTheCommandWinsOverTheDoc(): Unit \ Assert =
        Assert.assertEq(expected = Ok(0.5), cueOf("harbor" :: "time=0.5" :: Nil) |> Result.map(c -> c#seconds))

    @Test
    def testUnknownNameIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cueOf("zz" :: Nil)))

    @Test
    def testUnknownGradeIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cueOf("harbor" :: "grade=noon" :: Nil)))

    @Test
    def testTimeThatIsNotANumberIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cueOf("harbor" :: "time=soon" :: Nil)))

    @Test
    def testBgWithoutANameIsAnError(): Unit \ Assert = Assert.assertTrue(Result.isErr(cueOf("grade=night" :: Nil)))

    @Test
    def testAnyNameIsKnownWhenTheDocListsNone(): Unit \ Assert =
        Assert.assertTrue(Result.isOk(Backdrop.cue(Backdrop.defaultConfig(), "anywhere", Some("any"), None)))

    // ══ 重ね ══

    @Test
    def testFirstShotDoesNotFade(): Unit \ Assert =
        Assert.assertFalse(Backdrop.isFading(t(0.0), shownAt(0.0, "harbor" :: Nil, Backdrop.empty())))

    @Test
    def testSecondShotFades(): Unit \ Assert = Assert.assertTrue(Backdrop.isFading(t(11.0), fading()))

    @Test
    def testFadeKeepsTheOldShotUnderneath(): Unit \ Assert =
        Assert.assertEq(expected = Some("harbor"), nameOf(Backdrop.view(t(11.0), config(), fading())#previous))

    @Test
    def testFadeStartsAtZero(): Unit \ Assert = Assert.assertTrue(near(0.0, Backdrop.view(t(10.0), config(), fading())#t))

    @Test
    def testFadeIsHalfwayAtHalfTheSeconds(): Unit \ Assert = Assert.assertTrue(near(0.5, Backdrop.view(t(11.0), config(), fading())#t))

    @Test
    def testFadeEndsAtOneWithoutThePreviousShot(): Unit \ Assert =
        Assert.assertEq(expected = (None, 1.0), (nameOf(Backdrop.view(t(12.0), config(), fading())#previous), Backdrop.view(t(12.0), config(), fading())#t))

    @Test
    def testZeroSecondsDoesNotFade(): Unit \ Assert =
        Assert.assertFalse(Backdrop.isFading(t(10.0), shownAt(10.0, "town" :: "time=0" :: Nil, shownAt(0.0, "harbor" :: Nil, Backdrop.empty()))))

    @Test
    def testZeroSecondsShowsTheNewShotAtOnce(): Unit \ Assert =
        Assert.assertEq(expected = Some("town"), nameOf(Backdrop.view(t(10.0), config(), shownAt(10.0, "town" :: "time=0" :: Nil, shownAt(0.0, "harbor" :: Nil, Backdrop.empty())))#current))

    @Test
    def testOmittedGradeKeepsTheCurrentGrade(): Unit \ Assert =
        Assert.assertEq(expected = Some("morning"), gradeOf(Backdrop.view(t(12.0), config(), fading())#current))

    @Test
    def testGradeInTheCommandReplacesTheCurrentGrade(): Unit \ Assert =
        Assert.assertEq(expected = Some("night"), gradeOf(Backdrop.view(t(12.0), config(), shownAt(10.0, "town" :: "grade=night" :: Nil, shownAt(0.0, "harbor" :: "grade=morning" :: Nil, Backdrop.empty())))#current))

    @Test
    def testSwitchingBeforeHalfwayKeepsTheOldPreviousShot(): Unit \ Assert =
        Assert.assertEq(expected = Some("harbor"), nameOf(Backdrop.view(t(10.5), config(), shownAt(10.5, "attic" :: Nil, fading()))#previous))

    @Test
    def testSwitchingAfterHalfwayPutsTheNewestShotUnderneath(): Unit \ Assert =
        Assert.assertEq(expected = Some("town"), nameOf(Backdrop.view(t(11.5), config(), shownAt(11.5, "attic" :: Nil, fading()))#previous))

    @Test
    def testSettleEndsTheFade(): Unit \ Assert = Assert.assertFalse(Backdrop.isFading(t(10.0), Backdrop.settle(fading())))

    @Test
    def testSettleKeepsTheCurrentShot(): Unit \ Assert =
        Assert.assertEq(expected = Some("town"), nameOf(Backdrop.view(t(10.0), config(), Backdrop.settle(fading()))#current))

    @Test
    def testEmptyHasNoShot(): Unit \ Assert = Assert.assertEq(expected = None, nameOf(Backdrop.view(t(0.0), config(), Backdrop.empty())#current))

    // ══ セーブ ══

    @Test
    def testMarkSurvivesJson(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some("town")), Backdrop.markFromJson(Backdrop.markToJson(fading())) |> Result.map(st -> nameOf(Backdrop.view(t(10.0), config(), st)#current)))

    @Test
    def testMarkKeepsTheGrade(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some("morning")), Backdrop.markFromJson(Backdrop.markToJson(fading())) |> Result.map(st -> gradeOf(Backdrop.view(t(10.0), config(), st)#current)))

    @Test
    def testMarkComesBackWithoutAFade(): Unit \ Assert =
        Assert.assertEq(expected = Ok(false), Backdrop.markFromJson(Backdrop.markToJson(fading())) |> Result.map(st -> Backdrop.isFading(t(10.0), st)))

    @Test
    def testMarkOfNoShotIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = Ok(None), Backdrop.markFromJson(jsonOf("{'current': null}")) |> Result.map(st -> nameOf(Backdrop.view(t(0.0), config(), st)#current)))

    @Test
    def testMarkWithoutAGradeReadsAnEmptyGrade(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some("")), Backdrop.markFromJson(jsonOf("{'current': {'name': 'harbor'}}")) |> Result.map(st -> gradeOf(Backdrop.view(t(0.0), config(), st)#current)))

    @Test
    def testMarkOfTheWrongShapeIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.markFromJson(jsonOf("{'current': 3}")) |> Result.map(st -> nameOf(Backdrop.view(t(0.0), config(), st)#current))))

    @Test
    def testMarkWithoutANameIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.markFromJson(jsonOf("{'current': {'grade': 'night'}}")) |> Result.map(st -> nameOf(Backdrop.view(t(0.0), config(), st)#current))))

    @Test
    def testMarkOrReadsAValidJson(): Unit \ Assert =
        Assert.assertEq(expected = Some("town"), nameOf(Backdrop.view(t(10.0), config(), Backdrop.markOr(Backdrop.empty(), Backdrop.markToJson(fading())))#current))

    // ══ Doc ══

    @Test
    def testConfigReadsTheSeconds(): Unit \ Assert = Assert.assertTrue(near(2.0, config()#seconds))

    @Test
    def testDefaultSecondsComeFromTheDefaultConfig(): Unit \ Assert =
        Assert.assertTrue(near(Backdrop.defaultConfig()#seconds, Backdrop.configOr(Backdrop.defaultConfig(), jsonOf("{}"))#seconds))

    @Test
    def testConfigWithAWrongShapedFieldIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.configOf(jsonOf("{'seconds': 'long'}"))))

    @Test
    def testConfigWithAnUnknownEaseIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.configOf(jsonOf("{'ease': 'wobbly'}"))))

    @Test
    def testConfigWithANonListNamesIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.configOf(jsonOf("{'names': 'harbor'}"))))

    // ══ 切り替えの種類・曲線 ══

    @Test
    def testTransitionDefaultsToFade(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Backdrop.Transition.Fade), cueOf("harbor" :: Nil) |> Result.map(c -> c#transition))

    @Test
    def testTransitionInCommandReachesView(): Unit \ Assert =
        let st = shownAt(10.0, "town" :: "time=2" :: "transition=wipe" :: Nil, shownAt(0.0, "harbor" :: Nil, Backdrop.empty()));
        Assert.assertEq(expected = Backdrop.Transition.Wipe, Backdrop.view(t(11.0), config(), st)#transition)

    @Test
    def testCutTransitionSwitchesWithoutFading(): Unit \ Assert =
        let st = shownAt(10.0, "town" :: "time=2" :: "transition=cut" :: Nil, shownAt(0.0, "harbor" :: Nil, Backdrop.empty()));
        Assert.assertFalse(Backdrop.isFading(t(10.0), st))

    @Test
    def testCommandEaseOverridesDocEase(): Unit \ Assert =
        let st = shownAt(10.0, "town" :: "time=2" :: "ease=inQuad" :: Nil, shownAt(0.0, "harbor" :: Nil, Backdrop.empty()));
        Assert.assertTrue(near(0.25, Backdrop.view(t(11.0), config(), st)#t))

    @Test
    def testConfigReadsDefaultTransition(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Backdrop.Transition.Black), Backdrop.configOf(jsonOf("{'transition': 'black'}")) |> Result.map(c -> c#transition))

    @Test
    def testConfigWithAnUnknownTransitionIsAnError(): Unit \ Assert =
        Assert.assertTrue(Result.isErr(Backdrop.configOf(jsonOf("{'transition': 'spiral'}"))))

    // ══ トランジション描画パラメータ（frameOf）══

    def midView(tr: Backdrop.Transition, prog: Float64): Backdrop.View =
        { current = Some({ name = "town", grade = "" }), previous = Some({ name = "harbor", grade = "" }), t = prog, transition = tr }

    @Test
    def testFrameOfFadeUsesTAsCurrentAlpha(): Unit \ Assert =
        Assert.assertTrue(near(0.5, Backdrop.frameOf(midView(Backdrop.Transition.Fade, 0.5))#currentAlpha))

    @Test
    def testFrameOfBlackFirstHalfKeepsPreviousUnderDarkness(): Unit \ Assert =
        let f = Backdrop.frameOf(midView(Backdrop.Transition.Black, 0.25));
        Assert.assertTrue(near(0.0, f#currentAlpha) and near(0.5, f#blackAlpha))

    @Test
    def testFrameOfBlackSecondHalfShowsCurrentUnderLiftingDarkness(): Unit \ Assert =
        let f = Backdrop.frameOf(midView(Backdrop.Transition.Black, 0.75));
        Assert.assertTrue(near(1.0, f#currentAlpha) and near(0.5, f#blackAlpha))

    @Test
    def testFrameOfWipeSetsClipRatio(): Unit \ Assert =
        Assert.assertTrue(near(0.4, Backdrop.frameOf(midView(Backdrop.Transition.Wipe, 0.4))#clipRatio))

    @Test
    def testFrameOfSlideOffsetsCurrentFromRight(): Unit \ Assert =
        Assert.assertTrue(near(0.75, Backdrop.frameOf(midView(Backdrop.Transition.Slide, 0.25))#slideOffsetX))
}
