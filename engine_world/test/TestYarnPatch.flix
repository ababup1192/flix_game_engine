// YarnPatch（台詞の直し）のテスト。見本のシナリオは TestYarnLines.programText（行の番号はそこに書いてある）。
mod TestYarnPatch {

    def hash(text: String): String = YarnLines.textHashOf(text)

    def program(): Yarn.Program = TestYarnLines.program()

    def patchOf(args: Map[String, String]): YarnPatch.Patch = YarnPatch.fromArgs("t.yarn", program(), args)

    /// 直した版の、行番号の行の文。
    def textAt(line: Int32, shown: Yarn.Program): Option[String] =
        YarnLines.fileRowsOf("t.yarn", shown) |> List.find(r -> r#line == line) |> Option.map(r -> r#text)

    def speakerAt(line: Int32, shown: Yarn.Program): Option[String] =
        YarnLines.fileRowsOf("t.yarn", shown) |> List.find(r -> r#line == line) |> Option.flatMap(r -> r#say) |> Option.map(l -> l#speaker)

    def appliedText(line: Int32, args: Map[String, String]): Option[String] =
        textAt(line, YarnPatch.applyTo(patchOf(args), program()))

    // ── fromArgs ──

    @Test
    def testEditIsAppliedWhenWasMatches(): Unit \ Assert =
        Assert.assertEq(expected = Some("直した二つ目"), appliedText(11, Map#{"edit.11" => "直した二つ目", "was.11" => hash("二つ目の行")}))

    @Test
    def testEditIsNotAppliedWhenWasDiffers(): Unit \ Assert =
        Assert.assertEq(expected = Some("二つ目の行"), appliedText(11, Map#{"edit.11" => "直した二つ目", "was.11" => hash("前の文")}))

    @Test
    def testEditWithoutWasIsNotApplied(): Unit \ Assert =
        Assert.assertEq(expected = Some("二つ目の行"), appliedText(11, Map#{"edit.11" => "直した二つ目"}))

    @Test
    def testMismatchedEditIsCountedAsSkipped(): Unit \ Assert =
        Assert.assertEq(expected = 1, YarnPatch.skippedOf(patchOf(Map#{"edit.11" => "x", "was.11" => hash("前の文")})))

    @Test
    def testAppliedEditIsNotCountedAsSkipped(): Unit \ Assert =
        Assert.assertEq(expected = 0, YarnPatch.skippedOf(patchOf(Map#{"edit.11" => "x", "was.11" => hash("二つ目の行")})))

    @Test
    def testEditOfACommandRowIsSkipped(): Unit \ Assert =
        Assert.assertEq(expected = 1, YarnPatch.skippedOf(patchOf(Map#{"edit.12" => "x", "was.12" => hash("<<audio se se_slap>>")})))

    @Test
    def testEditWithFileGoesToThatFile(): Unit \ Assert =
        Assert.assertEq(expected = Some("直した野原"), appliedText(23, Map#{"edit.23@t.yarn" => "直した野原", "was.23@t.yarn" => hash("野原の行")}))

    @Test
    def testEditWithoutFileGoesToTheStartFile(): Unit \ Assert =
        Assert.assertEq(expected = Some("直した二つ目"), appliedText(11, Map#{"edit.11" => "直した二つ目", "was.11" => hash("二つ目の行"), "edit.10@u.yarn" => "x", "was.10@u.yarn" => hash("こいつを持っていきな")}))

    @Test
    def testEditOfAFileWithNoRowsIsSkipped(): Unit \ Assert =
        Assert.assertEq(expected = 1, YarnPatch.skippedOf(patchOf(Map#{"edit.23@u.yarn" => "x", "was.23@u.yarn" => hash("野原の行")})))

    @Test
    def testSpeakerIsReplacedWhenWasMatches(): Unit \ Assert =
        let args = Map#{"edit.18" => "最後", "was.18" => hash("最後"), "spk.18" => "minato"};
        Assert.assertEq(expected = Some("minato"), speakerAt(18, YarnPatch.applyTo(patchOf(args), program())))

    @Test
    def testSpeakerIsKeptWhenWasDiffers(): Unit \ Assert =
        let args = Map#{"edit.18" => "最後", "was.18" => hash("違う文"), "spk.18" => "minato"};
        Assert.assertEq(expected = Some("chinatsu"), speakerAt(18, YarnPatch.applyTo(patchOf(args), program())))

    @Test
    def testNarrationGetsNoSpeaker(): Unit \ Assert =
        let args = Map#{"edit.10" => "こいつを持っていきな", "was.10" => hash("こいつを持っていきな"), "spk.10" => "minato"};
        Assert.assertEq(expected = Some(""), speakerAt(10, YarnPatch.applyTo(patchOf(args), program())))

    @Test
    def testBannerOffIsQuiet(): Unit \ Assert =
        Assert.assertTrue(YarnPatch.isQuiet(patchOf(Map#{"banner" => "off"})))

    @Test
    def testWithoutBannerKeyIsNotQuiet(): Unit \ Assert =
        Assert.assertFalse(YarnPatch.isQuiet(patchOf(Map.empty())))

    @Test
    def testEditKeyMakesItEdited(): Unit \ Assert =
        Assert.assertTrue(YarnPatch.isEdited(patchOf(Map#{"edit.11" => "x", "was.11" => hash("違う")})))

    @Test
    def testNoEditKeyIsNotEdited(): Unit \ Assert =
        Assert.assertFalse(YarnPatch.isEdited(patchOf(Map#{"talk" => "Station", "line" => "11"})))

    @Test
    def testUnknownKeysAreIgnored(): Unit \ Assert =
        let patch = patchOf(Map#{"r" => "1", "ed" => "x", "name" => "n", "talk" => "Station", "line" => "11", "at" => "ab"});
        Assert.assertEq(expected = (false, 0), (YarnPatch.isEdited(patch), YarnPatch.skippedOf(patch)))

    @Test
    def testNoneChangesNothing(): Unit \ Assert =
        Assert.assertEq(expected = Some("二つ目の行"), textAt(11, YarnPatch.applyTo(YarnPatch.none(), program())))

    // ── 2 回続けて当てる（元の Program から作り直す決まり）──

    @Test
    def testSecondPatchFromTheOriginalProgramIsNotSkipped(): Unit \ Assert =
        let first = patchOf(Map#{"edit.11" => "1 回目", "was.11" => hash("二つ目の行")});
        let second = patchOf(Map#{"edit.11" => "2 回目", "was.11" => hash("二つ目の行")});
        Assert.assertEq(expected = (0, 0), (YarnPatch.skippedOf(first), YarnPatch.skippedOf(second)))

    @Test
    def testSecondPatchShowsTheSecondText(): Unit \ Assert =
        let first = YarnPatch.applyTo(patchOf(Map#{"edit.11" => "1 回目", "was.11" => hash("二つ目の行")}), program());
        let second = YarnPatch.applyTo(patchOf(Map#{"edit.11" => "2 回目", "was.11" => hash("二つ目の行")}), program());
        Assert.assertEq(expected = (Some("1 回目"), Some("2 回目")), (textAt(11, first), textAt(11, second)))

    // ── applyLine・applyTo ──

    def lineOf(line: Int32): Yarn.Line =
        YarnLines.fileRowsOf("t.yarn", program()) |> List.find(r -> r#line == line) |> Option.flatMap(r -> r#say)
            |> Option.getWithDefault({ speaker = "", text = "", parts = Nil, tags = Nil, source = { file = "t.yarn", line = line } })

    @Test
    def testApplyLineReplacesTheTextAndParts(): Unit \ Assert =
        let patch = patchOf(Map#{"edit.11" => "後の文", "was.11" => hash("二つ目の行")});
        let line = YarnPatch.applyLine(patch, lineOf(11));
        Assert.assertEq(expected = ("後の文", Yarn.plainTextOf(line#parts)), (line#text, "後の文"))

    @Test
    def testApplyLineKeepsALineWithoutAPatch(): Unit \ Assert =
        let patch = patchOf(Map#{"edit.11" => "後の文", "was.11" => hash("二つ目の行")});
        Assert.assertEq(expected = lineOf(10)#text, YarnPatch.applyLine(patch, lineOf(10))#text)

    @Test
    def testApplyToReachesIfBranchAndChoices(): Unit \ Assert =
        let args = Map#{"edit.14" => "直した枝", "was.14" => hash("枝の中の行"), "edit.16" => "直した選択肢", "was.16" => hash("選ぶ")};
        let shown = YarnPatch.applyTo(patchOf(args), program());
        Assert.assertEq(expected = (Some("直した枝"), Some("直した選択肢")), (textAt(14, shown), textAt(16, shown)))

    @Test
    def testApplyToKeepsTheOriginalProgram(): Unit \ Assert =
        let original = program();
        let shown = YarnPatch.applyTo(patchOf(Map#{"edit.11" => "x", "was.11" => hash("二つ目の行")}), original);
        Assert.assertEq(expected = (Some("x"), Some("二つ目の行")), (textAt(11, shown), textAt(11, original)))
}
