// App.withUi を別のゲームから使って見つかった事の確かめ。

mod TestUiAppReview {
    use GameEngine.Key

    def size(): Vec2.Vec2 = { x = 1280.0, y = 720.0 }
    def press(k: Key): App.Frame = { down = Set#{k}, justPressed = Set#{k}, viewport = size(), dt = 0.016 | App.emptyFrame() }
    def idle(): App.Frame = { viewport = size(), dt = 0.016 | App.emptyFrame() }
    def moveTo(x: Float64, y: Float64): App.Frame = { cursor = { x = x, y = y }, mouseMoved = true, viewport = size(), dt = 0.016 | App.emptyFrame() }
    def after(app: App.App[w, {}], frames: List[App.Frame], w0: w): w =
        App.trace(app, frames, w0) |> List.foldLeft((_, s) -> s#after, w0)

    pub enum M with Eq, ToString { case A, case B, case Del, case Yes, case No, case Row(Int32) }

    // 消す/もどる の窓から確認の窓へ移ると、初めの選びは「いいえ」のはず
    def menu(isAsking: Bool): Ui.Node[M] =
        if (isAsking) Ui.confirm({ question = "本当に消しますか", yes = ("消す", M.Yes), no = ("やめる", M.No) })
        else Ui.panel(Ui.Surface.Window, Ui.column(Ui.text(Ui.Role.Body, "記録 1") ::
                Ui.row(Ui.button("消す", M.Del) :: Ui.button("もどる", M.B) :: Nil) :: Nil))
    def menuApp(): App.App[(Bool, List[M]), {}] =
        App.make((false, Nil)) |> App.withUi({ view = w -> menu(fst(w)), update = (m, w) -> (m == M.Del or fst(w), m :: snd(w)) })

    @Test
    def test01ConfirmStartsOnNoAfterAWindow(): Unit \ Assert =
        Assert.assertEq(expected = "No :: Del :: Nil", "${snd(after(menuApp(), press(Key.Down) :: press(Key.Enter) :: idle() :: press(Key.Enter) :: Nil, (false, Nil)))}")

    // Esc で閉じる窓と、Esc で窓を開く系を一緒に置く
    @Test
    def test02EscClosesWhenASystemOpensWithEsc(): Unit \ Assert =
        let app = App.make(true)
            |> App.withUi({ view = w -> if (w) Ui.confirm({ question = "q", yes = ("y", M.Yes), no = ("n", M.No) }) else Ui.none(),
                            update = (_, _) -> false })
            |> App.addSystem((f, w) -> if (App.justPressed(Key.Escape, f) and not w) true else w);
        Assert.assertEq(expected = false, after(app, press(Key.Escape) :: Nil, true))

    // 窓の Z が、同じコマで遊びの系（Z = 跳ぶ）にも届くか
    @Test
    def test03ConfirmKeyDoesNotReachTheGame(): Unit \ Assert =
        let app = App.make((true, 0))
            |> App.withUi({ view = w -> if (fst(w)) Ui.confirm({ question = "q", yes = ("y", M.Yes), no = ("n", M.No) }) else Ui.none(),
                            update = (_, w) -> (false, snd(w)) })
            |> App.addSystem((f, w) -> let (open, jumps) = w; if (App.justPressed(Key.Z, f) and not open) (open, jumps + 1) else w);
        Assert.assertEq(expected = (false, 0), after(app, press(Key.Z) :: Nil, (true, 0)))

    // 行の中にボタンのある一覧（店）を矢印で下へ
    def shop(): App.App[List[M], {}] =
        App.make(Nil) |> App.withUi({ update = (m, w) -> m :: w, view = _ ->
            Ui.list("shop", 40, i -> Ui.row(Ui.text(Ui.Role.Body, "品${i}") :: Ui.spacer() :: Ui.button("買う", M.Row(i)) :: Nil)) })
    @Test
    def test04ListOfButtonsScrolls(): Unit \ Assert =
        Assert.assertEq(expected = "Row(29) :: Nil", "${after(shop(), List.append(List.repeat(30, press(Key.Down)), press(Key.Enter) :: Nil), Nil)}")

    // 同じ鍵のボタン 2 つ: 下を選んで押す
    @Test
    def test05SameKeyTwice(): Unit \ Assert =
        let b = (m, s) -> Ui.button(s, m) |> Ui.key(Ui.Key.Name("go"));
        let app = App.make(Nil) |> App.withUi({ update = (m, w) -> m :: w, view = _ -> Ui.column(b(M.A, "上") :: b(M.B, "下") :: Nil) });
        Assert.assertEq(expected = "B :: Nil", "${after(app, press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: Nil, Nil)}")
    // 同じ字のボタン 2 つ（鍵なし）
    @Test
    def test06SameLabelTwice(): Unit \ Assert =
        let app = App.make(Nil) |> App.withUi({ update = (m, w) -> m :: w, view = _ -> Ui.column(Ui.button("買う", M.A) :: Ui.button("買う", M.B) :: Nil) });
        Assert.assertEq(expected = "B :: Nil", "${after(app, press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: Nil, Nil)}")

    // 一覧: 0 件・1 件・減った時
    def bag(): App.App[(Int32, List[M]), {}] =
        App.make((0, Nil)) |> App.withUi({ update = (m, w) -> (fst(w) - 1, m :: snd(w)),
            view = w -> Ui.list("bag", fst(w), i -> Ui.text(Ui.Role.Body, "品${i}") |> Ui.onPress(M.Row(i))) })
    @Test
    def test07EmptyList(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(snd(after(bag(), press(Key.Down) :: press(Key.Enter) :: Nil, (0, Nil)))))
    @Test
    def test08OneRow(): Unit \ Assert =
        Assert.assertEq(expected = "Row(0) :: Nil", "${snd(after(bag(), press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: Nil, (1, Nil)))}")
    // 3 件の一番下を使って 2 件になった後、もう一度押すと隣（一番下）が選ばれているはず
    @Test
    def test09SelectionStaysAfterLastRowIsUsed(): Unit \ Assert =
        Assert.assertEq(expected = "Row(1) :: Row(2) :: Nil",
            "${snd(after(bag(), press(Key.Down) :: press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: press(Key.Enter) :: Nil, (3, Nil)))}")

    // キーで選んだ後、何も無い所でマウスが少し動く
    @Test
    def test10MouseNudgeKeepsKeySelection(): Unit \ Assert =
        let app = App.make(Nil) |> App.withUi({ update = (m, w) -> m :: w, view = _ -> Ui.column(Ui.button("上", M.A) :: Ui.button("下", M.B) :: Nil) });
        Assert.assertEq(expected = "B :: Nil", "${after(app, press(Key.Down) :: press(Key.Down) :: moveTo(2.0, 2.0) :: press(Key.Enter) :: Nil, Nil)}")

    // 記録した World を後から順に描く（動画・テープの道）: 選択の印の場所がコマごとに違うはず
    def atlas(): FontAtlas = { textureName = "a", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() }
    def drawn(app: App.App[w, {}], session: UiHost.UiSession, world: w): String =
        let ctx = { warnOnce = WarnSink.quiet() | App.viewCtxOf(atlas(), size()) };
        let layers = App.Internal.Paint.sceneLayers(app, size(), ctx, session, world, (_, _) -> Nil);
        layers#hud |> List.map(i -> "${i#at#x},${i#at#y}") |> List.join(" ")
    @Test
    def test11ReplayedFramesShowTheirOwnSelection(): Unit \ Assert =
        let app = App.make(0) |> App.withUi({ update = (_, w) -> w, view = _ -> Ui.column(Ui.button("上", M.A) :: Ui.button("下", M.B) :: Nil) });
        // 全部流してから描く。
        let (first, one) = App.traceFrame(app, press(Key.Down), App.freshStepState(), 0);
        let (second, two) = App.traceFrame(app, press(Key.Down), one, first#after);
        let shots = drawn(app, one#ui, first#after) :: drawn(app, two#ui, second#after) :: Nil;
        Assert.assertEq(expected = 2, List.length(List.distinct(shots)))

    // 閉じた後に元の選びへ戻るか
    @Test
    def test12SelectionReturnsAfterClosing(): Unit \ Assert =
        let app = App.make((false, Nil)) |> App.withUi({
            view = w -> if (fst(w)) Ui.confirm({ question = "q", yes = ("y", M.Yes), no = ("n", M.No) })
                        else Ui.column(Ui.button("上", M.A) :: Ui.button("下", M.B) :: Nil),
            update = (m, w) -> (m == M.B, m :: snd(w)) });
        Assert.assertEq(expected = "B :: No :: B :: Nil",
            "${snd(after(app, press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: press(Key.Enter) :: press(Key.Enter) :: Nil, (false, Nil)))}")

    // モーダルの後ろに書いた部品（兄弟）は押せないはず
    @Test
    def test13SiblingAfterModalIsBlocked(): Unit \ Assert =
        let app = App.make(Nil) |> App.withUi({ update = (m, w) -> m :: w, view = _ ->
            Ui.column(Ui.confirm({ question = "q", yes = ("y", M.Yes), no = ("n", M.No) }) :: Ui.button("外", M.A) :: Nil) });
        Assert.assertEq(expected = "No :: Nil", "${after(app, press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: Nil, Nil)}")

    // ---- 1 コマを組む所（実機と GPU の描き出しが通る道） ----

    /// atlas の textureName に引いた名前を入れる描き手の偽物で、world の 1 コマの絵を組む。
    def built(app: App.App[w, {}], world: w): List[Render.PlacedItem] \ IO =
        let found = run {
            App.Internal.Paint.buildPainted(app, WarnSink.quiet(), None, size(), Display.desktop(size()), world,
                                            App.Internal.Paint.plainLook(Nil), App.Internal.Paint.freshTileCache())
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(_name, _key, _w, _h, _argb, k) = k(())
            def dropTexture(_name, k) = k(())
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(name, k) = k({ textureName = name | atlas() })
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        Option.map(b -> b#items, found) |> Option.getWithDefault(Nil)

    def atlasesOf(items: List[Render.PlacedItem], text: String): List[String] =
        items |> List.filterMap(i -> TestUiKit.glyphsOf(i#item)
            |> Option.filter(g -> fst(g) == text) |> Option.map(snd))

    def onlyUi(): App.App[Int32, {}] =
        App.make(0) |> App.withUi({ view = _ -> Ui.text(Ui.Role.Heading, "題名"), update = (_: M, n) -> n })

    @Test
    def testAppWithoutViewDrawsItsUi(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 1, List.length(atlasesOf(built(onlyUi(), 0), "題名")))

    @Test
    def testThemeFontIsDrawnWithoutWithFonts(): Unit \ {Assert, IO} =
        let theme = UiTheme.custom("default", 20.0, TestUiKit.palette()) |> UiTheme.withFont(Ui.Role.Heading, "mincho");
        let app = onlyUi() |> App.withView((_, _) -> Nil) |> App.withUiTheme(_ -> theme);
        Assert.assertEq(expected = "mincho" :: Nil, atlasesOf(built(app, 0), "題名"))

    // ---- UI が使った入力 ----

    def filteredPresses(app: App.App[w, {}], frame: App.Frame, world: w): Set[Key] =
        App.Internal.Frame.uiFiltered(app, frame, App.freshStepState(), world)#justPressed

    /// 終了の判定は World を進める前に、抜いた後の frame を読む。
    @Test
    def testModalTakesEscapeFromTheQuitCheck(): Unit \ Assert =
        Assert.assertEq(expected = Set#{}, filteredPresses(menuApp(), press(Key.Escape), (true, Nil)))

    @Test
    def testHudOnlyScreenTakesNothing(): Unit \ Assert =
        let app = App.make(0) |> App.withUi({ view = _ -> Ui.text(Ui.Role.Body, "HP"), update = (_: M, n) -> n });
        Assert.assertEq(expected = Set#{Key.Escape}, filteredPresses(app, press(Key.Escape), 0))

    /// modal でない画面は、何も動かさなかった矢印と Enter を遊びへ渡す。
    @Test
    def testUnusedKeysReachTheGame(): Unit \ Assert =
        Assert.assertEq(expected = Set#{Key.Enter}, filteredPresses(shop(), press(Key.Enter), Nil))

    // ---- modal ----

    /// 木の奥に書いた窓でも、暗い面は画面全体を覆う。
    @Test
    def testDeepModalDimsTheWholeScreen(): Unit \ {Assert, IO} =
        let window = Ui.confirm({ question = "q", yes = ("y", M.Yes), no = ("n", M.No) });
        let app = App.make(0) |> App.withUi({ update = (_, n) -> n,
            view = _ -> Ui.column(Ui.row(Ui.text(Ui.Role.Body, "題名") :: Ui.panel(Ui.Surface.Card, window) :: Nil) :: Nil) });
        let isWholeScreen = i -> match i#item {
            case Render.Item.Box(b) => (i#at#x, i#at#y, b#size#x, b#size#y) == (0.0, 0.0, size()#x, size()#y)
            case _ => false
        };
        Assert.assertEq(expected = 1, List.count(isWholeScreen, built(app, 0)))

    /// 続けて出た別の問いの窓は、初めの選びが「いいえ」。
    @Test
    def testNextQuestionStartsOnNo(): Unit \ Assert =
        let ask = w -> Ui.confirm({ question = "${fst(w)} 件目を消しますか", yes = ("消す", M.Yes), no = ("やめる", M.No) });
        let app = App.make((1, Nil)) |> App.withUi({ view = ask, update = (m, w) -> (fst(w) + 1, m :: snd(w)) });
        Assert.assertEq(expected = "No :: Yes :: Nil",
            "${snd(after(app, press(Key.Left) :: press(Key.Enter) :: press(Key.Enter) :: Nil, (1, Nil)))}")

    // ---- Ui.map ----

    pub enum Screen with Eq, ToString { case Title(M) }

    @Test
    def testMappedScreenSendsTheWrappedMessage(): Unit \ Assert =
        let inner = Ui.list("items", 3, i -> Ui.text(Ui.Role.Body, "品${i}") |> Ui.onPress(M.Row(i)));
        let app = App.make(Nil) |> App.withUi({ view = _ -> Ui.map(m -> Screen.Title(m), inner), update = (m, w) -> m :: w });
        Assert.assertEq(expected = "Title(Row(1)) :: Nil",
            "${after(app, press(Key.Down) :: press(Key.Down) :: press(Key.Enter) :: Nil, Nil)}")

    // ---- 知らせ ----

    def warned(app: App.App[Int32, {}]): List[String] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let warn = WarnSink.collecting(buffer);
        // WhyNot: 結果を discard しない — 副作用の型が無い式は省かれ、知らせが 1 件も出ない。
        let built = run {
            App.Internal.Paint.buildPainted(app, warn, None, size(), Display.desktop(size()), 0,
                                            App.Internal.Paint.plainLook(Nil), App.Internal.Paint.freshTileCache())
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(_name, _key, _w, _h, _argb, k) = k(())
            def dropTexture(_name, k) = k(())
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(name, k) = k({ textureName = name | atlas() })
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        if (Option.isEmpty(built)) Nil else WarnSink.collected(buffer)
    }

    def countOf(word: String, lines: List[String]): Int32 = List.count(String.contains(substr = word), lines)

    @Test
    def testUnknownFontNameIsReported(): Unit \ {Assert, IO} =
        let text = (ctx, name) -> TextDraw.left({ text = "a", atlas = (ctx#fontOf)(name), size = 16.0, color = Color.rgb(1.0, 1.0, 1.0), z = 0, x = 0.0, y = 0.0 });
        // "default" は宣言が無くても知らせない。
        let app = App.make(0) |> App.withView((ctx, _) -> text(ctx, "default") :: text(ctx, "tegaki") :: Nil);
        Assert.assertEq(expected = (1, 1), (countOf("tegaki", warned(app)), countOf("ctx#fontOf", warned(app))))

    @Test
    def testCanvasInWithUiIsReported(): Unit \ {Assert, IO} =
        let app = App.make(0) |> App.withUi({ update = (_: M, n) -> n,
            view = _ -> Ui.canvas(Ui.Key.Name("meter"), { x = 100.0, y = 100.0 }) });
        Assert.assertEq(expected = 1, countOf("Ui.canvas", warned(app)))
}
