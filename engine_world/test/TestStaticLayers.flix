// App.withStaticLayers / withStaticLayer: 宣言した層が、1 コマの renderCommands の第 4 チャンネルへどう渡るか（App.Internal.Paint.renderFrame）。

mod TestStaticLayers {

    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.System

    def design(): Vec2.Vec2 = { x = 8.0, y = 8.0 }

    def drawing(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withView((_ctx, _world) -> checked_ecast(Nil))

    /// 四角 1 つの PlacedItem（多角形チャンネルへ行く）。
    def square(): List[Render.PlacedItem] =
        { at = Vec2.zero(),
          item = RawDraw.polygon({ x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 4.0, y = 4.0 } :: Nil, Color.rgb(1.0, 1.0, 1.0), 0) } :: Nil

    /// world の 1 コマを流し、描き手が受けた静的層の依頼（id・key）と、知らせの並びを返す。
    def layersOf(app: App[Int32, {}], world: Int32): (List[(String, String)], List[String]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let ops = snd(RenderStub.frame(app, Display.desktop(design()), world, App.Internal.Paint.freshTileCache(), Scene3d.noPreload(),
                                       WarnSink.collecting(buffer)));
        let got = ops
            |> List.filterMap(op -> match op {
                case RenderStub.RenderOp.Render(layers) => Some(layers)
                case _                                  => None
            })
            |> List.last |> Option.getWithDefault(Nil);
        (got, WarnSink.collected(buffer))
    }

    /// withStaticLayer は id "" の層 1 つとして渡る。
    @Test
    def testSingleLayerHasEmptyId(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing |> App.withStaticLayer(w -> "floor-${Int32.toString(w)}", _ -> square());
        Assert.assertEq(expected = ("", "floor-3") :: Nil, fst(layersOf(app, 3)))

    /// withStaticLayers は宣言の並びのまま id と key を渡す。
    @Test
    def testLayersKeepDeclaredOrder(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing |> App.withStaticLayers(w ->
            { id = "b", key = "kb${Int32.toString(w)}", items = () -> square() } ::
            { id = "a", key = "ka", items = () -> square() } :: Nil);
        Assert.assertEq(expected = ("b", "kb1") :: ("a", "ka") :: Nil, fst(layersOf(app, 1)))

    /// 1 コマを流しても items は呼ばない（作り直すかは描き手が key で決める）。
    @Test
    def testItemsAreNotBuiltBySubmit(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing |> App.withStaticLayers(_ ->
            { id = "a", key = "k", items = () -> bug!("items は描き手が作り直す時だけ呼ぶ") } :: Nil);
        Assert.assertEq(expected = ("a", "k") :: Nil, fst(layersOf(app, 0)))

    /// 同じ id が 2 度並ぶと知らせる。
    @Test
    def testDuplicateIdWarns(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing |> App.withStaticLayers(_ ->
            { id = "a", key = "k1", items = () -> square() } ::
            { id = "a", key = "k2", items = () -> square() } :: Nil);
        Assert.assertEq(expected = 1, List.length(snd(layersOf(app, 0))))

    /// 後に呼んだ withStaticLayer が withStaticLayers を置き換える。
    @Test
    def testLaterDeclarationWins(): Unit \ {Assert, IO} =
        let app = App.make(0) |> drawing
                  |> App.withStaticLayers(_ -> { id = "a", key = "k", items = () -> square() } :: Nil)
                  |> App.withStaticLayer(_ -> "only", _ -> square());
        Assert.assertEq(expected = ("", "only") :: Nil, fst(layersOf(app, 0)))

    /// 静的層は Sprite を焼けないので外す（fit や切り出しつきでも止まらない）。
    @Test
    def testSpritesAreLeftOutOfAStaticLayer(): Unit \ {Assert, IO} =
        let fitted = Render.fitted({ x = 3.0, y = 3.0 }, Render.sprite("icon", 0));
        let region1 = Render.spriteRegion("icon", { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } }, 0);
        let clip = { position = { x = 0.0, y = 0.0 }, size = { x = 8.0, y = 8.0 } };
        let items = { at = Vec2.zero(), item = fitted } :: { at = Vec2.zero(), item = Render.clipped(clip, region1) } :: square();
        let app = App.make(0) |> drawing |> App.withStaticLayer(_ -> "k", _ -> items);
        let old = System.err;
        let buf = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buf, true));
        let counts = polyCountsOf(app);
        System.setErr(old);
        Assert.assertEq(expected = (1 :: Nil, true), (counts, String.contains(substr = "Sprite 2 個", buf.toString())))

    def polyCountsOf(app: App[Int32, {}]): List[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let statics = Ref.fresh(Global, Nil);
        discard RenderStub.frameKeeping(statics, app, Display.desktop(design()), 0, App.Internal.Paint.freshTileCache(),
                                        Scene3d.noPreload(), WarnSink.collecting(Ref.fresh(Global, Nil)));
        List.map(layer -> List.length(layer#polys()), Ref.get(statics))
    }
}
