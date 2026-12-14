// App.withGeneratedTextures・withSpriteAtlases の絵の寿命（App.Internal.Paint.renderFrame）:
// 今のコマに無い名前だけを捨て、載せたことの無い名前（manifest の絵・ensureTexture を直に呼んだ絵）は捨てず、
// key が毎コマ変わり続けたら 1 度だけ知らせる。

mod TestGeneratedTextures {

    def image(): ImageData.ImageData = { width = 1, height = 1, argb = Vector#{ 0 } }

    def texture(name: String, key: String): App.GeneratedTexture = { name = name, key = key, image = image() }

    def viewing(app: App[Int32, {}]): App[Int32, {}] =
        app |> App.withView((_ctx, _world) -> checked_ecast(Nil))

    /// worlds の順に 1 コマずつ流し、コマごとの描き手への頼みと、知らせの行を返す。
    def run1(app: App[Int32, {}], worlds: List[Int32]): (List[List[RenderStub.RenderOp]], List[String]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Static, Nil);
        let warn = WarnSink.collecting(buffer);
        let (_, frames) = List.foldLeft((acc, world) -> {
            let (cache, done) = acc;
            let (next, ops) = RenderStub.frame(app, Display.desktop(RenderStub.design()), world, cache, Scene3d.noPreload(),
                                               warn);
            (next, ops :: done)
        }, (App.Internal.Paint.freshTileCache(), Nil), worlds);
        (List.reverse(frames), WarnSink.collected(buffer))
    }

    /// コマごとの dropTexture の名前。
    def dropsOf(frames: List[List[RenderStub.RenderOp]]): List[List[String]] =
        frames |> List.map(ops -> ops |> List.filterMap(op -> match op {
            case RenderStub.RenderOp.Drop(name) => Some(name)
            case _                              => None
        }))

    /// 世界 0 では a と b、世界 1 では a だけを載せる App。
    def twoThenOne(): App[Int32, {}] =
        App.make(0) |> viewing |> App.withGeneratedTextures(world ->
            if (world == 0) texture("a", "k1") :: texture("b", "k1") :: Nil else texture("a", "k1") :: Nil)

    /// 今のコマの一覧に無い名前だけを、そのコマで捨てる（残る名前は捨てない）。
    @Test
    def testNameMissingFromTheFrameIsDropped(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Nil :: ("b" :: Nil) :: Nil, dropsOf(fst(run1(twoThenOne(), 0 :: 1 :: Nil))))

    /// 捨てた名前が戻れば、また上げる（捨てた名前を覚え続けない）。
    @Test
    def testDroppedNameIsEnsuredAgainWhenItReturns(): Unit \ {Assert, IO} =
        let ensured = fst(run1(twoThenOne(), 0 :: 1 :: 0 :: Nil)) |> List.flatMap(ops -> ops |> List.filter(op -> op == RenderStub.RenderOp.Ensure("b", "k1")));
        Assert.assertEq(expected = 2, List.length(ensured))

    /// withSpriteAtlases で載せた絵も同じ寿命で捨てる。
    @Test
    def testSpriteAtlasIsDroppedWhenItLeavesTheList(): Unit \ {Assert, IO} =
        let baked = { side = 1, regions = Map.empty(), pixels = Vector#{ 0 } };
        let app = App.make(0) |> viewing |> App.withSpriteAtlases(world ->
            if (world == 0) { texture = "atlas", key = "k1", baked = baked } :: Nil else Nil);
        Assert.assertEq(expected = Nil :: ("atlas" :: Nil) :: Nil, dropsOf(fst(run1(app, 0 :: 1 :: Nil))))

    /// 一覧に載せたことの無い名前（manifest の絵・ensureTexture を直に呼んだ絵）は、一覧が空でも捨てない。
    @Test
    def testNamesNeverListedAreNeverDropped(): Unit \ {Assert, IO} =
        let app = App.make(0) |> viewing |> App.withGeneratedTextures(_ -> Nil);
        Assert.assertEq(expected = Nil :: Nil :: Nil, dropsOf(fst(run1(app, 0 :: 1 :: Nil))))

    /// key が毎コマ変わる絵は、30 コマ続けて変わった時に 1 度だけ知らせる（29 コマ続いただけでは黙る）。
    @Test
    def testKeyChangingEveryFrameWarnsOnce(): Unit \ {Assert, IO} =
        let app = App.make(0) |> viewing |> App.withGeneratedTextures(world -> texture("a", "k${world}") :: Nil);
        let frames = n -> List.range(0, n);
        Assert.assertEq(expected = (0, 1, 1),
                        (List.length(snd(run1(app, frames(30)))), List.length(snd(run1(app, frames(31)))), List.length(snd(run1(app, frames(60))))))

    /// key が変わらない絵は、何コマ続けても知らせない。
    @Test
    def testStableKeyNeverWarns(): Unit \ {Assert, IO} =
        let app = App.make(0) |> viewing |> App.withGeneratedTextures(_ -> texture("a", "k1") :: Nil);
        Assert.assertEq(expected = 0, List.length(snd(run1(app, List.range(0, 60)))))
}
