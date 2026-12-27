// TestCatalogOut — 一覧の書き出し: 組めない場面は、組めた物があっても全部の理由で断る・名前の無い描画物を数える・3D の世界は数えない・
// カメラで動く層に置いた部品は場所が違うと分かる・素材の見本は、子に形があれば作れて、形の無い node では作らない。
mod TestCatalogOut {
    pub enum Part with Eq, ToString { case Hp }

    instance GameCatalog.Entry[Part] {
        pub def section(_: Part): String = "部品"
        pub def all(): List[Part] = Part.Hp :: Nil
        pub def label(_: Part): GameCatalog.Label = { name = "体力", group = "常時" }
    }

    def design(): Vec2.Vec2 = { x = 100.0, y = 100.0 }

    def ctx(): App.ViewCtx =
        App.viewCtxOf({ textureName = "font", fontSize = 16.0, textureSize = 256.0, effectRange = 0.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, glyphs = Map.empty() }, design())

    def box(x: Float64): Render.PlacedItem = { at = { x = x, y = 0.0 }, item = RawDraw.box({ x = 10.0, y = 10.0 }, Color.rgb(1.0, 1.0, 1.0), 0) }

    def world(): Render.PlacedItem = { at = Vec2.zero(), item = Render.Item.Scene3d(Scene3d.scene(CatalogOut.ModelShot.farCamera(), design())) }

    def shot(name: String, built: Result[String, Int32]): App.Start[Int32] = { name = name, doc = "", args = Map.empty(), build = (_, _) -> built }

    def app(shots: List[App.Start[Int32]]): App.App[Int32, {}] =
        App.make(0) |> App.withView((_, n) -> box(Int32.toFloat64(n)) :: box(50.0) :: world() :: Nil) |> App.withShots(shots)

    def groups(n: Int32): List[NamedItems.Group] = NamedItems.named(Part.Hp, box(Int32.toFloat64(n)) :: Nil) :: Nil

    def measure(app: App.App[Int32, {}], shots: List[String]): Result[List[String], List[GameCatalog.Measured]] \ IO =
        let empty = GameCatalog.detail(GameCatalog.onScreen(), "");
        let book = { title = "", overview = { pitch = "", camera = empty, pacing = empty, controls = empty, winCondition = empty, loseCondition = empty },
            sections = Nil, screens = shots |> List.map(s -> { name = s, howToOpen = "", shot = s }), clips = Nil };
        CatalogOut.measureShots(book, (_, n) -> groups(n), app, design(), ctx(), _ -> None)

    @Test
    def testEveryShotThatCannotBeBuiltIsReported(): Unit \ {Assert, IO} =
        let shots = shot("good", Ok(3)) :: shot("bad", Err("鍵が無い")) :: shot("worse", Err("階が無い")) :: Nil;
        let lines = match measure(app(shots), "good" :: "bad" :: "worse" :: Nil) {
            case Ok(_)   => Nil
            case Err(xs) => xs
        };
        Assert.assertEq(expected = (true, true, 2),
            (List.exists(String.contains(substr = "鍵が無い"), lines), List.exists(String.contains(substr = "階が無い"), lines), List.length(lines)))

    @Test
    def testItemsOutsideTheNamedListAreCountedWithoutTheWorld(): Unit \ {Assert, IO} =
        let outside = measure(app(shot("main", Ok(3)) :: Nil), "main" :: Nil) |> Result.map(List.map(m -> (m#shot, m#outside, m#misplaced)));
        Assert.assertEq(expected = Ok(("main", 1, Nil) :: Nil), outside)

    @Test
    def testPartInALayerMovedByTheCameraIsMisplaced(): Unit \ {Assert, IO} =
        let moved = app(shot("main", Ok(3)) :: Nil) |> App.withCamera(_ -> { x = 500.0, y = 0.0 });
        Assert.assertEq(expected = Ok(("部品/Hp" :: Nil) :: Nil), measure(moved, "main" :: Nil) |> Result.map(List.map(m -> m#misplaced)))

    def withPanel(name: Ui.Node[Unit] -> Ui.Node[Unit]): App.App[Int32, {}] =
        app(shot("main", Ok(3)) :: Nil)
            |> App.withUi({ view = _ -> name(Ui.panel(Ui.Surface.Window, Ui.spacer()) |> Ui.width(Ui.Size.Px(20.0)) |> Ui.height(Ui.Size.Px(10.0))), update = (_, w) -> w })

    def measureUi(name: Ui.Node[Unit] -> Ui.Node[Unit]): Result[List[String], List[(List[String], Bool)]] \ IO =
        let empty = GameCatalog.detail(GameCatalog.onScreen(), "");
        let book = { title = "", overview = { pitch = "", camera = empty, pacing = empty, controls = empty, winCondition = empty, loseCondition = empty },
            sections = GameCatalog.section((_: Part) -> empty) :: Nil, screens = { name = "main", howToOpen = "", shot = "main" } :: Nil, clips = Nil };
        CatalogOut.measureShots(book, (_, _) -> NamedItems.unnamed("箱", box(3.0) :: box(50.0) :: Nil) :: Nil, withPanel(name), design(), ctx(), _ -> None)
            |> Result.map(List.map(m -> (m#parts |> List.map(p -> p#id), m#outside > 0)))

    @Test
    def testDrawingDoesNotShowTheUiOfTheGame(): Unit \ Assert =
        let shown = CatalogOut.drawingApp({ x = 20.0, y = 20.0 }, _ -> box(3.0) :: Nil, withPanel(identity));
        Assert.assertEq(expected = 0, List.length(App.buildUiParts(shown, design(), ctx(), 0)#items))

    @Test
    def testUiPartWithANameIsMeasuredAndNotCountedAsOutside(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Ok(("部品/Hp" :: Nil, false) :: Nil), measureUi(NamedItems.withUiName(Part.Hp)))

    @Test
    def testUiWithoutAnyNameIsOutside(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Ok((Nil, true) :: Nil), measureUi(n -> n))

    /// root の子に、形のある node（shoe）と形の無い node（bone）がある。
    def model(): Model3d.Model3d =
        let mesh = Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 2.0, 3.0), Color.rgb(1.0, 1.0, 1.0)));
        let node = (name, parent, parts) -> { name = name, parent = parent, local = Mat4.identity(), world = Mat4.identity(), localBounds = None, parts = parts };
        { mesh = mesh, skin = None, clips = Map.empty(), textures = Nil,
          parts = { mesh = mesh, material = None, node = Some(1), gltfMaterial = None } :: Nil,
          nodes = node("root", None, Nil) :: node("shoe", Some(0), 0 :: Nil) :: node("bone", Some(0), Nil) :: Nil }

    def countOf(node: String): Option[Int32] = CatalogOut.ModelShot.sceneOf(node, model()) |> Option.map(s -> List.length(s#instances))

    @Test
    def testParentIsShownWithTheShapesOfItsChildren(): Unit \ Assert =
        Assert.assertEq(expected = (Some(1), Some(1)), (countOf("root"), countOf("shoe")))

    @Test
    def testNodeWithoutAShapeHasNoPicture(): Unit \ Assert =
        Assert.assertEq(expected = (None, None), (countOf("bone"), countOf("無い node")))

    def framesOf(clip: GameCatalog.Clip[Int32]): Result[String, List[Int32]] \ IO = CatalogOut.framesOf(design(), app(Nil), clip)

    @Test
    def testClipIsPaintedEveryThreeStepsFromTheFirstWorld(): Unit \ {Assert, IO} =
        let clip = GameCatalog.stepClip({ name = "count", seconds = 0.2, first = () -> 100, next = (tick, w) -> w + tick });
        Assert.assertEq(expected = Ok(100 :: 103 :: 115 :: 136 :: Nil), framesOf(clip))

    @Test
    def testClipLongerThanTheLimitIsRefused(): Unit \ {Assert, IO} =
        let clip = GameCatalog.stepClip({ name = "long", seconds = GameCatalog.maxClipSeconds() + 1.0, first = () -> 0, next = (_, w) -> w });
        Assert.assertTrue(Result.isErr(framesOf(clip)))

    @Test
    def testModelWithoutAShapeHasNoPicture(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(CatalogOut.ModelShot.sceneOfParts(GameCatalog.modelParts())))

    @Test
    def testLiftedClipMovesTheWorldAndKeepsTheResources(): Unit \ Assert =
        let clip = GameCatalog.stepClip({ name = "count", seconds = 0.2, first = () -> 100, next = (tick, w) -> w + tick });
        let shown = match Resources.liftClip("描く元", clip) {
            case GameCatalog.ClipData.Steps(c)       => let last = c#next(3, c#first()); (last#resources, last#world)
            case GameCatalog.ClipData.FlowFile(_, _) => ("", 0)
        };
        Assert.assertEq(expected = ("描く元", 103), shown)
}
