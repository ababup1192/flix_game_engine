// TestNamedItems — 名前つきの描画物: 描く列は並べた順のまま・1 回の named が 1 つの範囲になる・
// 同じ名前を 2 回使えば、項目は 1 つで範囲は 2 つ・空の部品と名前なしは範囲に出ない・名前なしは何かごとに数える・描いた場所と違う部品が分かる。
mod TestNamedItems {
    pub enum Part with Eq, ToString { case Hp, case Log }

    instance GameCatalog.Entry[Part] {
        pub def section(_: Part): String = "部品"
        pub def all(): List[Part] = Part.Hp :: Part.Log :: Nil
        pub def label(k: Part): GameCatalog.Label = match k {
            case Part.Hp  => { name = "体力", group = "常時" }
            case Part.Log => { name = "ログ", group = "常時" }
        }
    }

    def box(x: Float64, y: Float64): Render.PlacedItem = { at = { x = x, y = y }, item = RawDraw.box({ x = 10.0, y = 10.0 }, Color.rgb(1.0, 1.0, 1.0), 0) }

    def rectsOf(id: String, groups: List[NamedItems.Group]): List[(Float64, Float64)] =
        NamedItems.boundsOf(_ -> None, groups) |> List.filter(p -> p#id == id) |> List.flatMap(p -> p#rects) |> List.map(r -> (r#position#x, r#size#x))

    @Test
    def testItemsKeepTheOrderTheyWereWritten(): Unit \ Assert =
        let groups = NamedItems.named(Part.Log, box(5.0, 0.0) :: Nil) :: NamedItems.unnamed("幕", box(1.0, 0.0) :: Nil) :: NamedItems.named(Part.Hp, box(3.0, 0.0) :: Nil) :: Nil;
        Assert.assertEq(expected = 5.0 :: 1.0 :: 3.0 :: Nil, NamedItems.itemsOf(groups) |> List.map(i -> i#at#x))

    @Test
    def testOneGroupIsOneRect(): Unit \ Assert =
        Assert.assertEq(expected = (0.0, 40.0) :: Nil, rectsOf("部品/Hp", NamedItems.named(Part.Hp, box(0.0, 0.0) :: box(30.0, 0.0) :: Nil) :: Nil))

    @Test
    def testFarRectsStayApartUnderOneName(): Unit \ Assert =
        let groups = NamedItems.named(Part.Hp, box(0.0, 0.0) :: Nil) :: NamedItems.named(Part.Hp, box(100.0, 0.0) :: Nil) :: Nil;
        Assert.assertEq(expected = (0.0, 10.0) :: (100.0, 10.0) :: Nil, rectsOf("部品/Hp", groups))

    @Test
    def testEmptyPartIsNotOnTheScreen(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(NamedItems.boundsOf(_ -> None, NamedItems.named(Part.Hp, Nil) :: NamedItems.unnamed("幕", box(0.0, 0.0) :: Nil) :: Nil)))

    @Test
    def testFadedOutPartIsNotOnTheScreen(): Unit \ Assert =
        Assert.assertEq(expected = Nil, rectsOf("部品/Hp", NamedItems.named(Part.Hp, Render.fadeAll(0.0, box(0.0, 0.0) :: Nil)) :: Nil))

    @Test
    def testUnnamedItemsAreCountedByWhatTheyAre(): Unit \ Assert =
        let one = NamedItems.unnamed("幕", box(0.0, 0.0) :: Nil);
        let groups = one :: NamedItems.unnamed("点", box(1.0, 0.0) :: box(2.0, 0.0) :: Nil) :: NamedItems.named(Part.Hp, box(3.0, 0.0) :: Nil) :: one :: NamedItems.unnamed("空", Nil) :: Nil;
        Assert.assertEq(expected = ("幕", 2) :: ("点", 2) :: Nil, NamedItems.unnamedCountsOf(groups))

    def misplaced(drawn: List[Render.PlacedItem]): List[String] =
        let groups = NamedItems.named(Part.Hp, box(0.0, 0.0) :: box(5.0, 0.0) :: Nil) :: NamedItems.named(Part.Log, Nil) :: NamedItems.unnamed("幕", box(9.0, 0.0) :: Nil) :: Nil;
        NamedItems.misplacedIn(drawn, _ -> None, groups)

    @Test
    def testPartDrawnElsewhereIsMisplaced(): Unit \ Assert =
        Assert.assertEq(expected = "部品/Hp" :: Nil, misplaced(box(100.0, 0.0) :: box(105.0, 0.0) :: Nil))

    @Test
    def testPartDrawnWhereItWasMeasuredIsInPlace(): Unit \ Assert =
        Assert.assertEq(expected = Nil, misplaced(box(5.0, 0.0) :: Nil))
}
