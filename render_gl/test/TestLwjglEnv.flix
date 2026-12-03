// TestLwjglEnv — 実機の窓が読む環境変数の読み方と、1 コマの dt の決め方（GL を呼ばない純粋な部分）を具体値で固定する。

mod TestLwjglEnv {

    // ── 環境変数の表を読む ─────────────────────────────────────────

    /// 何も置かなければ全部切れている（デスクトップの本番の起動は変わらない）。
    @Test
    def testEmptyEnvTurnsEverythingOff(): Unit \ Assert =
        let s = LwjglEnv.fromMap(Map.empty());
        Assert.assertEq(expected = (false, false, false, None, None, None),
                        (s#hidden, s#muted, s#frameStats, s#frameShotDir, s#splashShotPath, s#fixedDt))

    /// FLIX_GE_NO_VSYNC は置けば値を問わず入り、置かなければ切れている。
    @Test
    def testNoVsyncIsSetByPresence(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, false),
                        (LwjglEnv.fromMap(Map#{"FLIX_GE_NO_VSYNC" => "1"})#noVsync, LwjglEnv.fromMap(Map#{"FLIX_GE_NO_VSYNC" => ""})#noVsync,
                         LwjglEnv.fromMap(Map.empty())#noVsync))

    /// 旗ごとの値の読み方: HIDDEN は置けば値を問わず入る・MUTE は "0" と空で切れる・FRAME_STATS は空だけで切れる。
    @Test
    def testFlagsReadTheirOwnOffValues(): Unit \ Assert =
        let readFlags = env -> { let s = LwjglEnv.fromMap(env); (s#hidden, s#muted, s#frameStats) };
        Assert.assertEq(expected = ((true, false, true), (true, true, true)),
                        (readFlags(Map#{"FLIX_GE_HIDDEN" => "0", "FLIX_GE_MUTE" => "0", "FLIX_GE_FRAME_STATS" => "0"}),
                         readFlags(Map#{"FLIX_GE_HIDDEN" => "", "FLIX_GE_MUTE" => "1", "FLIX_GE_FRAME_STATS" => "1"})))

    /// 毎秒の FPS の旗は空でない時だけ入り、FRAME_STATS とは別に読む。
    @Test
    def testFpsEverySecondFlagIsSeparateFromFrameStats(): Unit \ Assert =
        let read = env -> { let s = LwjglEnv.fromMap(env); (s#fpsEverySecond, s#frameStats) };
        Assert.assertEq(expected = ((true, false), (false, false), (false, true)),
                        (read(Map#{"FLIX_GE_FPS_EVERY_SECOND" => "1"}), read(Map.empty()), read(Map#{"FLIX_GE_FRAME_STATS" => "1"})))

    /// 撮る口のパスと dt の秒はそのまま値になる。
    @Test
    def testPathsAndFixedDtAreRead(): Unit \ Assert =
        let s = LwjglEnv.fromMap(Map#{"FLIX_GE_FRAME_SHOT" => "out/gl", "FLIX_GE_SPLASH_SHOT" => "out/splash.png",
                                      "FLIX_GE_FIXED_DT" => "0.5"});
        Assert.assertEq(expected = (Some("out/gl"), Some("out/splash.png"), Some(0.5)),
                        (s#frameShotDir, s#splashShotPath, s#fixedDt))

    /// 読めない FLIX_GE_FIXED_DT は実時間のまま続ける（起動を止めない）。
    @Test
    def testBadFixedDtFallsBackToRealTime(): Unit \ Assert =
        Assert.assertEq(expected = None, LwjglEnv.fromMap(Map#{"FLIX_GE_FIXED_DT" => "fast"})#fixedDt)

    /// 空の値は置いていないのと同じ（撮る口のパスも dt も無し）。
    @Test
    def testEmptyValuesAreUnset(): Unit \ Assert =
        let s = LwjglEnv.fromMap(Map#{"FLIX_GE_FRAME_SHOT" => "", "FLIX_GE_SPLASH_SHOT" => "", "FLIX_GE_FIXED_DT" => ""});
        Assert.assertEq(expected = (None, None, None), (s#frameShotDir, s#splashShotPath, s#fixedDt))

    // ── FLIX_GE_FIXED_DT の字 ─────────────────────────────────────

    /// 小数と分数を受ける。1/60 は割り算の値そのもの（画面なしの描き手の 1.0 / 60.0 と同じ数）。
    @Test
    def testParseFixedDtAcceptsDecimalAndFraction(): Unit \ Assert =
        Assert.assertEq(expected = (Ok(0.25), Ok(1.0 / 60.0), Ok(0.5)),
                        (LwjglEnv.parseFixedDt("0.25"), LwjglEnv.parseFixedDt("1/60"), LwjglEnv.parseFixedDt(" 1 / 2 ")))

    /// 0・負・0 で割った値・字は受けない。
    @Test
    def testParseFixedDtRejectsNonPositiveAndText(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, true, true),
                        (Result.isErr(LwjglEnv.parseFixedDt("0")), Result.isErr(LwjglEnv.parseFixedDt("-0.5")),
                         Result.isErr(LwjglEnv.parseFixedDt("1/0")), Result.isErr(LwjglEnv.parseFixedDt("abc"))))

    // ── 1 コマの dt ─────────────────────────────────────────────

    /// 固定が無ければ実時間（0.5 秒 = 500,000,000 ns）、有ればかかった時間に関わらずその値。
    @Test
    def testFrameDtUsesFixedValueOverElapsed(): Unit \ Assert =
        Assert.assertEq(expected = (0.5, 0.25),
                        (LwjglEnv.frameDt(None, 1.0, 500_000_000i64),
                         LwjglEnv.frameDt(Some(0.25), 1.0, 500_000_000i64)))

    /// 実時間も固定の値も maxDeltaTime（ここでは 0.1 秒）で切る。
    @Test
    def testFrameDtIsCappedByMaxDeltaTime(): Unit \ Assert =
        Assert.assertEq(expected = (0.1, 0.1),
                        (LwjglEnv.frameDt(None, 0.1, 500_000_000i64),
                         LwjglEnv.frameDt(Some(0.5), 0.1, 0i64)))

    // ── 縦の起動（FLIX_GE_PORTRAIT）──────────────────────────────

    /// "1" は既定の縦のスマホの大きさ、"<幅>x<高さ>" はその大きさ。
    @Test
    def testParsePortraitViewAcceptsOneAndSize(): Unit \ Assert =
        let xy = (v: Vec2.Vec2) -> (v#x, v#y);
        Assert.assertEq(expected = (Ok((390.0, 844.0)), Ok((360.0, 800.0))),
                        (LwjglEnv.parsePortraitView("1") |> Result.map(xy), LwjglEnv.parsePortraitView(" 360x800 ") |> Result.map(xy)))

    /// 横長・0・字は受けない。
    @Test
    def testParsePortraitViewRejectsLandscapeAndText(): Unit \ Assert =
        Assert.assertEq(expected = (true, true, true),
                        (Result.isErr(LwjglEnv.parsePortraitView("844x390")), Result.isErr(LwjglEnv.parsePortraitView("0x800")),
                         Result.isErr(LwjglEnv.parsePortraitView("tall"))))

    /// 置いていない・"0" なら縦にしない。
    @Test
    def testPortraitViewAbsentOrZeroIsNone(): Unit \ Assert =
        Assert.assertEq(expected = (true, true),
                        (Option.isEmpty(LwjglEnv.fromMap(Map.empty())#portraitView),
                         Option.isEmpty(LwjglEnv.fromMap(Map#{ "FLIX_GE_PORTRAIT" => "0" })#portraitView)))

    // ── 描く道（FLIX_GE_BACKEND）─────────────────────────────────────────

    /// 置かない・空は WebGPU・"gl" は GL・"webgpu" は大文字小文字と前後の空白を問わず WebGPU。
    @Test
    def testBackendReadsGlAndWebGpu(): Unit \ Assert =
        let read = env -> LwjglEnv.fromMap(env)#backend;
        Assert.assertEq(expected = (LwjglEnv.Backend.WebGpu, LwjglEnv.Backend.WebGpu, LwjglEnv.Backend.Gl, LwjglEnv.Backend.WebGpu),
                        (read(Map.empty()), read(Map#{"FLIX_GE_BACKEND" => ""}), read(Map#{"FLIX_GE_BACKEND" => " GL "}),
                         read(Map#{"FLIX_GE_BACKEND" => " WebGPU "})))

    /// 知らない値は既定の WebGPU で起動する（起動を止めない。知らせは load が出す）。
    @Test
    def testUnknownBackendFallsBackToWebGpu(): Unit \ Assert =
        Assert.assertEq(expected = LwjglEnv.Backend.WebGpu, LwjglEnv.fromMap(Map#{"FLIX_GE_BACKEND" => "vulkan"})#backend)

    /// FLIX_GE_BACKEND を置かずに FLIX_GE_GL_LOG を置いたら GL・両方置いたら FLIX_GE_BACKEND が勝つ。
    @Test
    def testGlLogPicksGlUnlessBackendIsSet(): Unit \ Assert =
        let read = env -> LwjglEnv.fromMap(env)#backend;
        Assert.assertEq(expected = (LwjglEnv.Backend.Gl, LwjglEnv.Backend.WebGpu),
                        (read(Map#{"FLIX_GE_GL_LOG" => "debug/gl.log"}),
                         read(Map#{"FLIX_GE_GL_LOG" => "debug/gl.log", "FLIX_GE_BACKEND" => "webgpu"})))

    /// FLIX_GE_WINDOW_SIZE は "<幅>x<高さ>" の正の 2 つの数だけを受ける。
    @Test
    def testWindowSizeOfReadsWidthByHeight(): Unit \ Assert =
        Assert.assertEq(expected = (Some((960, 540)), None, None),
                        (LwjglEnv.windowSizeOf(" 960x540 "), LwjglEnv.windowSizeOf("0x540"), LwjglEnv.windowSizeOf("960")))

    /// 隠し窓の描き先の大きさは HIDDEN と WINDOW_SIZE が両方ある時だけ入る。
    @Test
    def testHiddenSizeNeedsBothFlags(): Unit \ Assert =
        let read = env -> LwjglEnv.fromMap(env)#hiddenSize;
        Assert.assertEq(expected = (Some((1920, 1080)), None, None),
                        (read(Map#{"FLIX_GE_HIDDEN" => "1", "FLIX_GE_WINDOW_SIZE" => "1920x1080"}),
                         read(Map#{"FLIX_GE_HIDDEN" => "1"}), read(Map#{"FLIX_GE_WINDOW_SIZE" => "1920x1080"})))
}
